// Las hojas de despacho de "Traslado proveedor".
jest.mock('./sheetsRepository');

process.env.AUTH_SECRET = 'clave-solo-para-pruebas-0123456789abcdef';
const supertest = require('supertest');
const auth = require('./auth');
const repo = require('./sheetsRepository');
const { ROLES } = require('./columns');
const app = require('./app');

const quien = { nombre: 'Almacen Chiclayo', rol: ROLES.TRANSPORTISTA, almacenero: true };
const cabecera = ['Authorization', `Bearer ${auth.crearToken(quien).token}`];
const DIA = new Date(Date.now() - 5 * 3600e3).toISOString().slice(0, 10);
const AYER = new Date(Date.now() - 29 * 3600e3).toISOString().slice(0, 10);
const t = (n, mas = {}) => ({
  numero_guia: `T001-${n}`, cliente: 'Cliente Demo', fecha: `${DIA}T15:0${n}:00.000Z`, transporte: 'Cargo Demo',
  origen: 'traslado', bultos: 1, peso: 2, destino: 'Arequipa', almacen: 'Almacen Chiclayo', escaneo: `escaneo-${n}`,
  consolidado: '', hoja: 'DESP-0001', ...mas,
});
const hoja = (n, mas = {}) => ({
  codigo: `DESP-000${n}`, id: `hoja-000${n}`, fecha: `${DIA}T15:00:00.000Z`, dia: DIA, transporte: 'Cargo Demo',
  almacen: 'Almacen Chiclayo', estado: '', ...mas,
});
let guardados;
const despachar = (idHoja, guias, mas = {}) => supertest(app).post('/despachos-transporte').set(...cabecera).send({
  hoja: idHoja, transporte: 'Cargo Demo', ...mas,
  guias: guias.map((n) => ({
    escaneo: `escaneo-${n}`, numeroGuia: `T001-${n}`, bultos: 1, peso: 2, geo: { lat: -6.77, lng: -79.84 },
  })),
});

beforeEach(() => {
  jest.resetAllMocks();
  guardados = [t(1), t(2, { hoja: 'DESP-0002' }), t(3, { almacen: 'Almacen Ate', hoja: 'DESP-0003' })];
  repo.listarGuias.mockResolvedValue([]);
  repo.listarTransportes.mockResolvedValue(['Cargo Demo', 'Otro']);
  repo.listarDespachos.mockImplementation(async () => guardados);
  repo.listarHojasDespacho.mockResolvedValue([
    hoja(1), hoja(2, { transporte: 'Otro' }), hoja(3, { almacen: 'Almacen Ate' }), hoja(4, { estado: 'ANULADO' }), hoja(5),
  ]);
  repo.crearTraslados.mockImplementation(async (lista) => { guardados = [...guardados, ...lista]; });
  repo.actualizarHojaDespacho.mockResolvedValue();
});

it('las del día de ese almacén, con sus guías, la última primero', async () => {
  const ver = (dia) => supertest(app).get('/hojas-despacho').query({ dia }).set(...cabecera);
  const { body } = await ver(DIA);
  // Ni las de otro almacén, ni las anuladas, ni una que quedó sin guías.
  expect(body.hojas.map((h) => [h.codigo, h.filas.map((f) => f.texto)])).toEqual([
    ['DESP-0002', ['T001-2']], ['DESP-0001', ['T001-1']],
  ]);
  expect((await ver(AYER)).body.hojas).toEqual([]);
  expect((await ver('hoy')).status).toBe(400);
});

it('abrir una hoja y agregarle guías: sigue siendo la misma', async () => {
  const res = await despachar('hoja-0001', [5, 6], { transporte: 'Otro' });
  expect(repo.crearHojaDespacho).not.toHaveBeenCalled();
  // El transporte es el de la hoja.
  expect(repo.crearTraslados.mock.calls[0][0]).toEqual([
    expect.objectContaining({ hoja: 'DESP-0001', transporte: 'Cargo Demo' }), expect.objectContaining({ hoja: 'DESP-0001' }),
  ]);
  expect(res.body.hoja).toMatchObject({ codigo: 'DESP-0001' });
  expect(res.body.hoja.filas).toHaveLength(3);
  expect(repo.actualizarHojaDespacho).toHaveBeenCalledWith(res.body.hoja, res.body.hoja.filas);
});

it('otro escaneo con el mismo transporte es otra hoja', async () => {
  repo.crearHojaDespacho.mockResolvedValue('DESP-0006');
  await despachar('hoja-0006', [7]);
  expect(repo.crearHojaDespacho).toHaveBeenCalledWith(expect.objectContaining({
    id: 'hoja-0006', transporte: 'Cargo Demo', almacen: 'Almacen Chiclayo',
  }));
  expect(repo.crearTraslados.mock.calls[0][0][0].hoja).toBe('DESP-0006');
});

it('si fallan los totales del Excel, lo despachado vale igual', async () => {
  jest.spyOn(console, 'error').mockImplementation(() => {});
  repo.actualizarHojaDespacho.mockRejectedValue(new Error('cuota'));
  const res = await despachar('hoja-0001', [5]);
  expect(res.status).toBe(200);
  expect(res.body.hoja.filas).toHaveLength(2);
});

it('a una anulada o de otro día no se le agrega', async () => {
  expect((await despachar('hoja-0004', [5])).status).toBe(409);
  repo.listarHojasDespacho.mockResolvedValue([hoja(1, { dia: AYER })]);
  expect((await despachar('hoja-0001', [5])).body.error).toMatch('otro día');
  expect((await despachar('', [5])).status).toBe(400);
  expect(repo.crearTraslados).not.toHaveBeenCalled();
});

it('anular: solo las suyas', async () => {
  const anular = (c) => supertest(app).post(`/hojas-despacho/${c}/anular`).set(...cabecera);
  expect((await anular('DESP-0001')).status).toBe(200);
  expect(repo.anularHojaDespacho).toHaveBeenCalledWith('DESP-0001', expect.stringMatching(/^ANULADO .+ por Almacen Chiclayo$/));
  expect((await anular('DESP-0003')).status).toBe(404);
  expect((await anular('DESP-0004')).status).toBe(200);
  expect(repo.anularHojaDespacho).toHaveBeenCalledTimes(1);
});
