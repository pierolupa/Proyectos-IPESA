jest.mock('./sheetsRepository');

process.env.AUTH_SECRET = 'clave-solo-para-pruebas-0123456789abcdef';
const supertest = require('supertest');
const auth = require('./auth');
const repo = require('./sheetsRepository');
const { ROLES } = require('./columns');
const { nombreDeTransporte } = require('./transporteCarga');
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
});

describe('despacho con transporte de carga', () => {
  it('las guías quedan cerradas con el nombre del transporte', async () => {
    const res = await despachar({ transporte: 'cargo demo sac', guias: [datos('T001-1'), datos('T001-2')] });
    expect(res.status).toBe(200);
    expect(res.body.transporte).toBe('Cargo Demo S.A.C.');
    const [[nuevas]] = repo.crearGuias.mock.calls;
    expect(nuevas).toHaveLength(2);
    expect(nuevas[0]).toMatchObject({
      numero_guia: 'T001-1', estado: 'finalizado', transporte_carga: 'Cargo Demo S.A.C.',
      transportista: 'Almacen Chiclayo', cierre_lat: -6.77, fecha_cierre: nuevas[0].fecha_creacion,
    });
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

  it('cierra la que ya tenía pendiente ese almacén, sin duplicarla', async () => {
    repo.listarGuias.mockResolvedValue([abierta({ eliminacion: 'pendiente', transbordo_estado: 'pendiente', transbordo_a: 'Luis' })]);
    const res = await despachar({ transporte: 'Cargo Demo SAC', guias: [datos('T001-1')] });
    expect(repo.crearGuias).not.toHaveBeenCalled();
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
    expect(repo.crearGuias).toHaveBeenCalled();
  });

  it('si ya la despachó hoy, avisa; y no acepta la misma dos veces', async () => {
    repo.listarGuias.mockResolvedValue([abierta({ estado: 'finalizado', transporte_carga: 'X1' })]);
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
    expect(repo.crearGuias).not.toHaveBeenCalled();
  });

  it('solo los almaceneros: ni transportistas ni administradores', async () => {
    for (const sesion of [chofer, admin]) {
      const res = await despachar({ transporte: 'Cargo Demo SAC', guias: [datos('T001-1')] }, sesion);
      expect(res.status).toBe(403);
      expect((await supertest(app).get('/transportes').set(...cabecera(sesion))).status).toBe(403);
    }
    const lista = await supertest(app).get('/transportes').set(...cabecera(almacen));
    expect(lista.body).toEqual({ transportes: ['Cargo Demo S.A.C.'] });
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
