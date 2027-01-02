jest.mock('./sheetsRepository');
jest.mock('./ocrAgente', () => ({
  ...jest.requireActual('./ocrAgente'),
  leerGuiaConIA: jest.fn(),
  esGuiaDeIpesa: jest.fn(),
  leerComprobante: jest.fn(),
}));
jest.mock('./fotos', () => ({
  ...jest.requireActual('./fotos'),
  guardarFoto: jest.fn(),
}));

process.env.AUTH_SECRET = 'clave-solo-para-pruebas-0123456789abcdef';
const supertest = require('supertest');
const repo = require('./sheetsRepository');
const { leerGuiaConIA, esGuiaDeIpesa, leerComprobante } = require('./ocrAgente');
const fotos = require('./fotos');
const tercero = require('./tercero');
const { ESTADOS, TRANSBORDO } = require('./columns');
const app = require('./app');

const FOTO = { base64: 'AAAA', mediaType: 'image/jpeg' };
const JUAN = 'Tercero · Juan Quispe · ABC-123';
const post = (ruta, cuerpo) => supertest(app).post(`/tercero/${ruta}`).send(cuerpo);
const leer = () => post('leer', { imagenBase64: 'AAAA' });

let hoja;
const guia = (x = {}) => ({
  numero_guia: 'T001-100001',
  estado: ESTADOS.EN_RUTA,
  tipo_entrega: 'cliente_final',
  origen: 'Ate',
  destino: 'Av. Demo 1',
  transportista: 'Otro Chofer',
  destinatario: 'CLIENTE DEMO',
  numero_entrega: '0080555666',
  fecha_creacion: '2026-12-22T15:00:00.000Z',
  fecha_actualizacion: '2026-12-22T15:00:00.000Z',
  ...x,
});

beforeEach(() => {
  jest.resetAllMocks();
  tercero.olvidar();
  hoja = [];
  repo.listarGuias.mockImplementation(async () => hoja.map((g, i) => ({ ...g, _row: i + 2 })));
  repo.crearGuias.mockImplementation(async (nuevas) => { hoja.push(...nuevas); });
  repo.actualizarGuia.mockImplementation(async (fila, g) => { hoja[fila - 2] = g; });
  repo.listarSucursales.mockResolvedValue([{ nombre: 'Almacen Piura', lat: 1, lng: 1, radio_m: 100 }]);
  repo.listarUsuarios.mockResolvedValue([{ nombre: 'Deposito Sur', almacenero: true }]);
  fotos.guardarFoto.mockResolvedValue('drive:foto');
  leerComprobante.mockResolvedValue({});
  esGuiaDeIpesa.mockResolvedValue(true);
  leerGuiaConIA.mockResolvedValue({
    numero_guia: 'T001-100001',
    destinatario: 'CLIENTE DEMO',
    destino: 'Av. Demo 1',
    origen: 'Ate',
    numero_entrega: '0080555666',
  });
});

/** Toma la foto y la registra, como hace la app. */
async function recoger() {
  const { body } = await leer();
  return post('guias', { pase: body.pase, nombre: ' Juan  Quispe ', placa: 'abc-123' });
}

describe('recoger', () => {
  it('la foto se lee y queda en ruta a su nombre, sin cuenta ni ubicación', async () => {
    const leida = await leer();
    expect(leida.body).toMatchObject({ numero_guia: 'T001-100001', destinatario: 'CLIENTE DEMO' });
    expect(hoja).toHaveLength(0);
    const res = await recoger();
    expect(res.status).toBe(201);
    expect(res.body).toEqual({
      numero_guia: 'T001-100001', destinatario: 'CLIENTE DEMO', destino: 'Av. Demo 1',
    });
    expect(hoja).toHaveLength(1);
    expect(hoja[0]).toMatchObject({
      estado: ESTADOS.EN_RUTA, transportista: JUAN, geo_lat: '', numero_entrega: '0080555666',
    });
  });

  it('solo acepta guías de IPESA con el número a la vista', async () => {
    esGuiaDeIpesa.mockResolvedValue(false);
    const otra = await leer();
    expect(otra.status).toBe(422);
    expect(otra.body.error).toMatch(/no es de una guía de IPESA/);
    esGuiaDeIpesa.mockResolvedValue(true);
    leerGuiaConIA.mockResolvedValue({ numero_guia: 'F001' });
    expect((await leer()).status).toBe(422);
  });

  it('no se puede registrar nada que la IA no haya leído', async () => {
    const datos = { nombre: 'Juan Quispe' };
    expect((await post('guias', datos)).status).toBe(400);
    expect((await post('guias', { ...datos, pase: 'x.y' })).status).toBe(400);
    const { pase } = (await leer()).body;
    const [cuerpo, firma] = pase.split('.');
    const cambiado = Buffer.from(
      Buffer.from(cuerpo, 'base64url').toString().replace('100001', '999999'),
    ).toString('base64url');
    expect((await post('guias', { ...datos, pase: `${cambiado}.${firma}` })).status).toBe(400);
    expect(tercero.leerPase(pase, Date.now() + tercero.PASE_MS + 1000)).toBeNull();
    // Y siempre con un nombre.
    expect((await post('guias', { pase, nombre: ' ', placa: 'ABC-123' })).status).toBe(400);
    // Y con una placa que parezca placa.
    for (const placa of [undefined, '', '123', 'NOTENGO', 'ABC-123-4567', 5]) {
      expect((await post('guias', { pase, nombre: 'Juan Quispe', placa })).body.error).toMatch(/placa/);
    }
    expect(hoja).toHaveLength(0);
  });

  it('la misma guía otra vez no se duplica: queda la que existía', async () => {
    await recoger();
    leerGuiaConIA.mockResolvedValue({ numero_guia: 'T001-00100001' });
    expect((await recoger()).status).toBe(200);
    expect(hoja).toHaveLength(1);
  });

  it('si estaba con otra placa, es la misma fila y pasa a quien la tiene', async () => {
    hoja = [guia({ transportista: 'Tercero · Juan Quispe · ABC-132' })];
    expect((await recoger()).status).toBe(200);
    expect(hoja).toHaveLength(1);
    expect(hoja[0]).toMatchObject({
      transportista: JUAN,
      transbordo_estado: TRANSBORDO.ACEPTADO,
      transbordo_de: 'Tercero · Juan Quispe · ABC-132',
    });
    // Con la misma placa no se toca nada.
    repo.actualizarGuia.mockClear();
    await recoger();
    expect(repo.actualizarGuia).not.toHaveBeenCalled();
  });

  it('si la lleva otro transportista o ya se entregó, no se registra', async () => {
    hoja = [guia()];
    expect((await leer()).status).toBe(409);
    hoja = [guia({ estado: ESTADOS.ENTREGADO })];
    expect((await leer()).status).toBe(409);
    hoja = [guia({ estado: ESTADOS.ENTREGADO, transportista: JUAN })];
    expect((await leer()).status).toBe(409);
    // Si otro la registró entre la foto y el botón, tampoco.
    hoja = [];
    const { pase } = (await leer()).body;
    hoja = [guia()];
    expect((await post('guias', { pase, nombre: 'Juan Quispe', placa: 'ABC123' })).status).toBe(409);
    // Rechazada: ese viaje no se hizo.
    hoja = [guia({ estado: ESTADOS.RECHAZADO })];
    expect((await recoger()).status).toBe(201);
  });

  it.each(['Almacen Ate', 'Deposito Sur'])('si la escaneó %s al despachar, usa esa misma', async (quien) => {
    hoja = [guia({ transportista: quien, geo_lat: -12 })];
    expect((await recoger()).status).toBe(201);
    expect(hoja).toHaveLength(1);
    expect(hoja[0]).toMatchObject({
      transportista: JUAN,
      transbordo_estado: TRANSBORDO.ACEPTADO,
      transbordo_de: quien,
      geo_lat: -12,
    });
  });

  it('si llegó a un almacén, puede salir de nuevo', async () => {
    hoja = [guia({ estado: ESTADOS.ENTREGADO, destino: 'Almacen Piura' })];
    expect((await recoger()).status).toBe(201);
    hoja = [guia({ recepcion_fecha: '2026-12-22T20:00:00.000Z' })];
    expect((await recoger()).status).toBe(201);
    expect(hoja).toHaveLength(2);
  });

  it('tiene un tope de fotos por conexión', async () => {
    for (let i = 0; i < tercero.TOPES.leer; i++) tercero.permitido('leer', '1.2.3.4');
    const res = await post('leer', { imagenBase64: 'AAAA' }).set('x-forwarded-for', '1.2.3.4');
    expect(res.status).toBe(403);
    expect(leerGuiaConIA).not.toHaveBeenCalled();
    expect((await leer()).status).toBe(200);
  });
});

describe('buscar para entregar', () => {
  const buscar = async (x) =>
    (await post('pendientes', x)).body.guias.map((g) => g.numero_guia);

  beforeEach(() => {
    hoja = [
      guia({ transportista: JUAN }),
      guia({ numero_guia: 'T001-100002' }), // de un transportista de IPESA
      guia({ numero_guia: 'T028-100003', transportista: 'Tercero · Ana', numero_entrega: '' }),
      guia({ numero_guia: 'T001-100004', transportista: JUAN, estado: ESTADOS.ENTREGADO }),
    ];
  });

  it('salen solo las pendientes de terceros, por número de guía o de entrega', async () => {
    expect(await buscar({ buscar: '1000' })).toEqual(['T001-100001', 'T028-100003']);
    expect(await buscar({ buscar: 'T001-100001' })).toEqual(['T001-100001']);
    expect(await buscar({ buscar: '555666' })).toEqual(['T001-100001']);
    expect(await buscar({ buscar: '100002' })).toEqual([]);
    expect(await buscar({ buscar: '100004' })).toEqual([]);
  });

  it('con su placa ve las suyas, la escriba como la escriba', async () => {
    for (const placa of ['ABC-123', 'abc123', ' Abc 123 ']) {
      expect(await buscar({ placa })).toEqual(['T001-100001']);
    }
    expect(await buscar({ placa: 'ABC-124' })).toEqual([]);
    expect(await buscar({ placa: 'AB' })).toEqual([]);
    // Y por número encuentra también las de otra placa.
    expect(await buscar({ placa: 'ABC-123', buscar: '100003' })).toEqual(['T028-100003']);
    // Ana no dio su placa: nadie la ve por ese lado.
    expect(await buscar({ placa: 'Ana' })).toEqual([]);
  });

  it('sin al menos 4 números no muestra nada', async () => {
    expect(await buscar({ buscar: '100' })).toEqual([]);
    expect(await buscar({ buscar: 'CLIENTE' })).toEqual([]);
    expect(await buscar({})).toEqual([]);
  });

  it('las que recogió con ese celular salen sin buscar, y solo con lo necesario', async () => {
    const res = await post('pendientes', { numeros: ['T001-100001', 'T001-100002', 'T001-100004'] });
    expect(res.body.guias).toEqual([
      { numero_guia: 'T001-100001', destinatario: 'CLIENTE DEMO', destino: 'Av. Demo 1' },
    ]);
  });
});

describe('entregar', () => {
  const entregar = (x) => post('entregar', { numeroGuia: 'T001-100001', foto: FOTO, ...x });

  it('cierra la guía con la foto que tenga, sin comparar el número ni pedir ubicación', async () => {
    hoja = [guia({ transportista: JUAN })];
    expect((await entregar()).status).toBe(200);
    expect(leerGuiaConIA).not.toHaveBeenCalled();
    expect(hoja[0]).toMatchObject({ estado: ESTADOS.ENTREGADO, foto_entrega_url: 'drive:foto' });
    expect(hoja[0].fecha_cierre).toBeTruthy();
    // Otra vez (la respuesta no llegó): no sube la foto de nuevo.
    expect((await entregar()).status).toBe(200);
    expect(fotos.guardarFoto).toHaveBeenCalledTimes(1);
  });

  it('si estaba con otra placa, queda a nombre de quien la entregó', async () => {
    hoja = [guia({ transportista: 'Tercero · Ana', transbordo_de: 'Almacen Ate' })];
    await entregar({ nombre: 'Juan Quispe', placa: 'abc 123' });
    expect(hoja).toHaveLength(1);
    expect(hoja[0]).toMatchObject({
      estado: ESTADOS.ENTREGADO, transportista: JUAN, transbordo_de: 'Almacen Ate',
    });
  });

  it('con el comprobante de una agencia queda como entrega en agencia', async () => {
    hoja = [guia({ transportista: JUAN })];
    leerComprobante.mockResolvedValue({ agencia_razon_social: 'AGENCIA DEMO', agencia_monto: 20 });
    await entregar();
    expect(hoja[0]).toMatchObject({
      estado: ESTADOS.FINALIZADO, tipo_entrega: 'agencia', agencia_razon_social: 'AGENCIA DEMO',
    });
  });

  it('sin foto, o si no se pudo guardar, sigue abierta', async () => {
    jest.spyOn(console, 'error').mockImplementation(() => {});
    hoja = [guia({ transportista: JUAN })];
    expect((await entregar({ foto: null })).status).toBe(400);
    fotos.guardarFoto.mockRejectedValue(new Error('Drive'));
    expect((await entregar()).status).toBe(503);
    expect(hoja[0].estado).toBe(ESTADOS.EN_RUTA);
  });

  it('no toca una guía de los transportistas de IPESA', async () => {
    hoja = [guia()];
    expect((await entregar()).status).toBe(404);
    expect(repo.actualizarGuia).not.toHaveBeenCalled();
    expect((await supertest(app).get('/guias')).status).toBe(401);
  });
});
