// La pestaña "Transportes" contra una hoja simulada.
const mockValores = { get: jest.fn(), batchUpdate: jest.fn() };
const mockHojas = { get: jest.fn(), batchUpdate: jest.fn() };

jest.mock('googleapis', () => ({
  google: { sheets: () => ({ spreadsheets: { values: mockValores, ...mockHojas } }) },
}));
jest.mock('google-auth-library', () => ({
  GoogleAuth: jest.fn().mockImplementation(() => ({ getClient: async () => ({}) })),
}));

describe('pestaña Transportes', () => {
  let repo;
  beforeEach(() => {
    jest.resetModules();
    process.env.SHEET_ID = 'hoja-de-prueba';
    mockValores.get.mockReset();
    mockHojas.get.mockReset().mockResolvedValue({ data: { sheets: [] } });
    mockHojas.batchUpdate.mockReset().mockResolvedValue({ data: {} });
    repo = require('./sheetsRepository');
  });

  it('lee los nombres sin vacíos ni repetidos; sin pestaña, ninguno', async () => {
    mockValores.get.mockResolvedValueOnce({ data: { values: [['Cargo  Uno '], [], ['Cargo Dos'], ['Cargo Uno']] } });
    expect(await repo.listarTransportes()).toEqual(['Cargo Uno', 'Cargo Dos']);
    mockValores.get.mockRejectedValueOnce(new Error('Unable to parse range: Transportes'));
    expect(await repo.listarTransportes()).toEqual([]);
  });

  it('lee el tarifario y los kilos por m³; sin la pestaña, sin rutas', async () => {
    mockValores.get.mockResolvedValueOnce({ data: { values: [
      ['Transporte', 'Origen', 'Destino', 'Tarifa por kg'], ['Uno', 'LIMA', 'Ica', 2],
    ] } });
    expect(await repo.listarFletes()).toEqual([expect.objectContaining({ destino: 'Ica', tramos: [{ porKg: 2 }] })]);
    mockValores.get.mockRejectedValueOnce(new Error('Unable to parse range: Fletes'));
    expect(await repo.listarFletes()).toEqual([]);
    mockValores.get.mockResolvedValueOnce({ data: { values: [['Uno', 250], ['Dos']] } });
    expect(await repo.listarTarifasTransporte()).toEqual([
      { nombre: 'Uno', terrestre: 250, aereo: null }, { nombre: 'Dos', terrestre: null, aereo: null },
    ]);
  });

  it('queda creada, para llenarla a mano, al agregar la columna a la hoja de guías', async () => {
    mockValores.batchUpdate.mockReset().mockResolvedValue({});
    const { COLUMNS } = require('./columns');
    mockValores.get.mockResolvedValue({ data: { values: [COLUMNS.slice(0, COLUMNS.indexOf('transporte_carga'))] } });
    await repo.listarGuias({ fresco: true });
    const creadas = () => mockHojas.batchUpdate.mock.calls
      .flatMap((c) => c[0].requestBody.requests).filter((r) => r.addSheet);
    expect(creadas().map((r) => r.addSheet.properties.title)).toEqual(['Transportes']);
    // Con la columna ya puesta no se vuelve a mirar.
    mockHojas.batchUpdate.mockClear();
    mockValores.get.mockResolvedValue({ data: { values: [COLUMNS] } });
    await repo.listarGuias({ fresco: true });
    expect(creadas()).toEqual([]);
  });
});
