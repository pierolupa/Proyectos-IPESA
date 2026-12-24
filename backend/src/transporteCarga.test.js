jest.mock('./sheetsRepository');

process.env.AUTH_SECRET = 'clave-solo-para-pruebas-0123456789abcdef';
const supertest = require('supertest');
const auth = require('./auth');
const repo = require('./sheetsRepository');
const { ROLES } = require('./columns');
const { nombreDeTransporte, enCamino } = require('./transporteCarga');
const { revisarGuia } = require('./tercero');
const app = require('./app');

const cabecera = (sesion) => ['Authorization', `Bearer ${auth.crearToken(sesion).token}`];
const almacen = { nombre: 'Almacen Chiclayo', rol: ROLES.TRANSPORTISTA, almacenero: true };
const chofer = { nombre: 'Luis Demo', rol: ROLES.TRANSPORTISTA };
const admin = { nombre: 'Admin Demo', rol: ROLES.ADMINISTRADOR };
const despachar = (cuerpo, sesion = almacen) =>
  supertest(app).post('/despachos-transporte').set(...cabecera(sesion)).send(cuerpo);
const datos = (numeroGuia, mas = {}) => ({
  numeroGuia, origen: 'Chiclayo', destino: 'Arequipa', destinatario: 'Cliente Demo SAC',
  geo: { lat: -6.77, lng: -79.84 }, ...mas,
});
const traslado = (mas = {}) => ({
  numero_guia: 'T001-1', cliente: 'Cliente Demo SAC', fecha: new Date().toISOString(), numero_pedido: '',
  numero_entrega: '', sucursal: '', transporte: 'X1', origen: 'traslado', bultos: 2, peso: 15,
  destino: 'Arequipa', almacen: 'Almacen Chiclayo', ...mas,
});
const abierta = (mas = {}) => ({
  numero_guia: 'T001-1', estado: 'en_ruta', tipo_entrega: 'cliente_final', transportista: 'Almacen Chiclayo',
  origen: 'Chiclayo', destino: 'Arequipa', destinatario: 'Cliente Demo SAC', geo_lat: -6.77, geo_lng: -79.84,
  fecha_creacion: new Date().toISOString(), fecha_actualizacion: new Date().toISOString(), _row: 9, ...mas,
});

beforeEach(() => {
  jest.resetAllMocks();
  repo.listarGuias.mockResolvedValue([]);
  repo.listarSucursales.mockResolvedValue([]);
  repo.listarTransportes.mockResolvedValue(['Cargo Demo S.A.C.']);
  repo.listarDespachos.mockResolvedValue([]);
});

describe('despacho con transporte de carga', () => {
  it('las guías quedan en Traslados, no en la hoja de guías', async () => {
    const res = await despachar({ transporte: 'cargo demo sac', guias: [datos('T001-1', { bultos: 1, peso: 0.3 }), datos('T001-2')] });
    expect(res.status).toBe(200);
    expect(res.body.transporte).toBe('Cargo Demo S.A.C.');
    const [[nuevos]] = repo.crearTraslados.mock.calls;
    expect(nuevos).toHaveLength(2);
    expect(nuevos[0]).toMatchObject({
      numero_guia: 'T001-1', transporte: 'Cargo Demo S.A.C.', bultos: 1, peso: 0.3,
      almacen: 'Almacen Chiclayo', cliente: 'Cliente Demo SAC', destino: 'Arequipa', lat: -6.77,
    });
    expect(nuevos[1]).toMatchObject({ bultos: null, peso: null });
    expect(res.body.resultados[0].guia).toMatchObject({
      estado: 'finalizado', transporte_carga: 'Cargo Demo S.A.C.', bultos: 1, peso: 0.3,
    });
    expect(repo.crearGuias).not.toHaveBeenCalled();
    expect(repo.crearTransporte).not.toHaveBeenCalled();
    expect(repo.actualizarGuias).not.toHaveBeenCalled();
  });

  it('un transporte nuevo queda en la lista; si eso falla, el despacho vale igual', async () => {
    repo.crearTransporte.mockRejectedValue(new Error('cuota'));
    jest.spyOn(console, 'error').mockImplementation(() => {});
    const res = await despachar({ transporte: ' Norte  Carga ', guias: [datos('T001-1')] });
    expect(res.status).toBe(200);
    expect(repo.crearTransporte).toHaveBeenCalledWith('NORTE CARGA');
  });

  it('cierra además la que ya tenía pendiente ese almacén', async () => {
    repo.listarGuias.mockResolvedValue([abierta({ eliminacion: 'pendiente', transbordo_estado: 'pendiente', transbordo_a: 'Luis' })]);
    const res = await despachar({ transporte: 'Cargo Demo SAC', guias: [datos('T001-1')] });
    expect(repo.crearTraslados.mock.calls[0][0]).toHaveLength(1);
    const [[cerradas]] = repo.actualizarGuias.mock.calls;
    expect(cerradas[0]).toMatchObject({
      _row: 9, estado: 'finalizado', transporte_carga: 'Cargo Demo S.A.C.', eliminacion: '', transbordo_estado: '',
    });
    expect(res.body.resultados[0].guia).not.toHaveProperty('_row');
  });

  it('la tarea abierta de otro no se toca', async () => {
    repo.listarGuias.mockResolvedValue([abierta({ transportista: 'Luis Demo' })]);
    await despachar({ transporte: 'Cargo Demo SAC', guias: [datos('T001-1')] });
    expect(repo.actualizarGuias).not.toHaveBeenCalled();
    expect(repo.crearTraslados).toHaveBeenCalled();
  });

  it('si ya la despachó hoy, avisa; y no acepta la misma dos veces', async () => {
    repo.listarDespachos.mockResolvedValue([traslado(), traslado({ numero_guia: 'T001-2', almacen: 'Almacen Ate' })]);
    const res = await despachar({ transporte: 'Cargo Demo SAC', guias: [datos('T001-1'), datos('T001-2'), datos('T001-2')] });
    expect(res.body.resultados[0].codigo).toBe('repetida_hoy');
    expect(res.body.resultados[1].guia).toBeDefined();
    expect(res.body.resultados[2].error).toMatch('dos veces');
  });

  it('sin transporte, sin guías o sin GPS no despacha', async () => {
    expect((await despachar({ transporte: ' ', guias: [datos('T001-1')] })).status).toBe(400);
    expect((await despachar({ transporte: 'Cargo Demo SAC', guias: [] })).status).toBe(400);
    const res = await despachar({ transporte: 'Cargo Demo SAC', guias: [datos('T001-1', { geo: null })] });
    expect(res.body.resultados[0].error).toMatch('GPS');
    expect(repo.crearTraslados).not.toHaveBeenCalled();
  });

  it('bultos o peso que no son números: no la despacha', async () => {
    const res = await despachar({
      transporte: 'Cargo Demo SAC',
      guias: [datos('T001-1', { peso: 'x' }), datos('T001-2', { bultos: 1.5 }), datos('T001-3', { peso: '', bultos: '2' })],
    });
    expect(res.body.resultados.map((r) => Boolean(r.error))).toEqual([true, true, false]);
    expect(repo.crearTraslados.mock.calls[0][0]).toHaveLength(1);
  });

  it('la lista trae lo que ese almacén despachó hoy, lo último primero', async () => {
    repo.listarDespachos.mockResolvedValue([traslado(), traslado({ numero_guia: 'T001-2' }), traslado({ almacen: 'Almacen Ate' })]);
    const res = await supertest(app).get('/transportes').set(...cabecera(almacen));
    expect(res.body.hoy.map((d) => d.numero_guia)).toEqual(['T001-2', 'T001-1']);
  });

  it('solo los almaceneros: ni transportistas ni administradores', async () => {
    for (const sesion of [chofer, admin]) {
      const res = await despachar({ transporte: 'Cargo Demo SAC', guias: [datos('T001-1')] }, sesion);
      expect(res.status).toBe(403);
      expect((await supertest(app).get('/transportes').set(...cabecera(sesion))).status).toBe(403);
    }
    const lista = await supertest(app).get('/transportes').set(...cabecera(almacen));
    expect(lista.body).toEqual({ transportes: ['Cargo Demo S.A.C.'], hoy: [] });
  });

  it('si el administrador le cambia el estado, deja de ser un despacho', async () => {
    repo.buscarPorNumero.mockResolvedValue(abierta({ estado: 'finalizado', transporte_carga: 'X1' }));
    repo.buscarGuia?.mockResolvedValue?.(abierta({ estado: 'finalizado', transporte_carga: 'X1' }));
    const res = await supertest(app).patch('/guias/T001-1/estado').set(...cabecera(admin))
      .send({ estado: 'en_ruta', porAdmin: true });
    expect(res.status).toBe(200);
    expect(res.body).toMatchObject({ estado: 'en_ruta', transporte_carga: '' });
  });
});

test('el nombre del transporte: el de la lista, o en mayúsculas si es nuevo', () => {
  expect(nombreDeTransporte('expréso  del norte', ['Expreso del Norte'])).toBe('Expreso del Norte');
  expect(nombreDeTransporte('expreso sur', [])).toBe('EXPRESO SUR');
  expect(nombreDeTransporte('-', [])).toBe('');
  expect(nombreDeTransporte('x'.repeat(61), [])).toBe('');
});

test('un tercero no puede volver a tomar una que ya salió con un transporte', () => {
  const guias = [abierta({ estado: 'finalizado', transporte_carga: 'X1' })];
  const r = revisarGuia(guias, { numero: 'T001-1', sucursales: [{ nombre: 'Arequipa' }], esAlmacen: () => true });
  expect(r.situacion).toBe('ocupada');
});

test('una guía que va con un traslado sigue ocupada hasta que la reciben', () => {
  const d = traslado({ fecha: '2026-12-24T15:00:00Z' });
  expect(enCamino([d, { ...d, origen: 'ate' }], [])).toHaveLength(1);
  const [enViaje] = enCamino([d], [abierta({ fecha_creacion: '2026-12-24T12:00:00Z' })]);
  expect(enViaje).toMatchObject({ estado: 'finalizado', transporte_carga: 'X1', transportista: 'Almacen Chiclayo' });
  expect(enCamino([d], [abierta({ fecha_creacion: '2026-12-24T12:00:00Z', recepcion_fecha: '2026-12-25T15:00:00Z' })])).toEqual([]);
});

describe('se lee como una hoja de despachos más', () => {
  it('Rastrear la muestra y no repite lo que el almacén anotó en su hoja', async () => {
    const d = traslado({ almacen: 'Almacen Ate', transporte: 'Toscano' });
    repo.listarDespachos.mockImplementation(async ({ fuente }) => ({
      traslado: [d],
      ate: [{ ...d, origen: 'ate', almacen: undefined, bultos: undefined }],
      santa_clara: [],
    })[fuente]);
    repo.infoArchivo.mockResolvedValue({ pestanas: [], corte: null });
    const res = await supertest(app).get('/despachos').query({ desde: new Date(Date.now() - 86400000).toISOString() })
      .set(...cabecera(almacen));
    expect(res.status).toBe(200);
    expect(res.body).toHaveLength(1);
    expect(res.body[0]).toMatchObject({ origen: 'traslado', bultos: 2, peso: 15 });
  });

  it('el almacén que la recibe continúa esa misma guía', async () => {
    const d = traslado({ fecha: new Date(Date.now() - 86400000).toISOString() });
    repo.buscarDespachos.mockResolvedValue([d]);
    repo.infoArchivo.mockResolvedValue({ pestanas: [], corte: null });
    const res = await supertest(app).post('/recepciones')
      .set(...cabecera({ ...almacen, nombre: 'Almacen Arequipa' })).send({ numeroGuia: 'T001-1' });
    expect(res.status).toBe(201);
    expect(res.body.guia).toMatchObject({
      origen: 'Chiclayo', destino: 'Arequipa', fecha_creacion: d.fecha, recepcion_por: 'Almacen Arequipa',
    });
  });
});
