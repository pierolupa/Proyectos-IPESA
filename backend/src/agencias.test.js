// La pestaña "Agencias" contra una hoja simulada, y quién puede verla.
const mockValores = { get: jest.fn() };
const mockHojas = { get: jest.fn(), batchUpdate: jest.fn() };
jest.mock('googleapis', () => ({
  google: { sheets: () => ({ spreadsheets: { values: mockValores, ...mockHojas } }) },
}));
jest.mock('google-auth-library', () => ({
  GoogleAuth: jest.fn().mockImplementation(() => ({ getClient: async () => ({}) })),
}));

process.env.SHEET_ID = 'hoja-de-prueba';
process.env.AUTH_SECRET = 'clave-solo-para-pruebas-0123456789abcdef';
const request = require('supertest');
const app = require('./app');
const auth = require('./auth');
const { ROLES } = require('./columns');
const { AGENCIAS_INICIALES, COLUMNAS_AGENCIA, leerAgencias, leerUbicacion } = require('./agencias');

const pedir = (rol) => request(app).get('/agencias')
  .set('Authorization', `Bearer ${auth.crearToken({ nombre: 'Ana', rol }).token}`);

beforeEach(() => {
  mockValores.get.mockReset();
  mockHojas.get.mockReset().mockResolvedValue({ data: { sheets: [] } });
  mockHojas.batchUpdate.mockReset().mockResolvedValue({ data: {} });
});

describe('agencias', () => {
  it('la ubicación se pega tal como la da Google Maps', () => {
    const punto = { lat: -12.0542, lng: -76.96 };
    for (const v of ['-12.0542, -76.9600', ' -12.0542,-76.96 ', '(-12.0542, -76.96)']) {
      expect(leerUbicacion(v)).toEqual(punto);
    }
    for (const v of ['', undefined, 'Av. México 333', '-12.05', '12.0542, 76.96', '-76.96, -12.0542']) {
      expect(leerUbicacion(v)).toBeNull();
    }
  });

  it('se saltan las filas sin nombre o sin ubicación', () => {
    expect(leerAgencias([['Demo ', 'Av. 1', 'Ate', '-12.05, -76.96'], [], ['Sin punto', 'Av. 2'], ['', '', '', '-12, -77']]))
      .toEqual([{ nombre: 'Demo', direccion: 'Av. 1', distrito: 'Ate', lat: -12.05, lng: -76.96 }]);
  });

  it('la lista inicial se puede ubicar entera y no se repite', () => {
    const lista = leerAgencias(AGENCIAS_INICIALES);
    expect(lista).toHaveLength(AGENCIAS_INICIALES.length);
    expect(new Set(AGENCIAS_INICIALES.map((f) => f[3])).size).toBe(lista.length);
    expect(new Set(lista.map((a) => a.distrito))).toEqual(new Set(['La Victoria', 'San Luis', 'Ate', 'Santa Anita']));
  });

  it('la primera vez crea la pestaña con la lista; después solo la lee', async () => {
    mockValores.get.mockRejectedValueOnce(new Error('Unable to parse range: Agencias'))
      .mockResolvedValue({ data: { values: [['Demo', 'Av. 1', 'Ate', '-12.05, -76.96']] } });
    const res = await pedir(ROLES.ADMINISTRADOR);
    expect(res.body).toEqual([{ nombre: 'Demo', direccion: 'Av. 1', distrito: 'Ate', lat: -12.05, lng: -76.96 }]);
    const [crear, llenar] = mockHojas.batchUpdate.mock.calls[0][0].requestBody.requests;
    expect(crear.addSheet.properties.title).toBe('Agencias');
    const filas = llenar.appendCells.rows.map((f) => f.values.map((c) => c.userEnteredValue.stringValue));
    expect(filas).toEqual([COLUMNAS_AGENCIA, ...AGENCIAS_INICIALES]);
    await pedir(ROLES.SUB_ADMINISTRADOR);
    expect(mockHojas.batchUpdate).toHaveBeenCalledTimes(1);
  });

  it('solo para quienes ven el mapa general', async () => {
    expect((await pedir(ROLES.TRANSPORTISTA)).status).toBe(403);
    expect((await pedir(ROLES.COMERCIAL)).status).toBe(403);
    expect(mockValores.get).not.toHaveBeenCalled();
  });
});
