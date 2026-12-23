// La pestaña "Kilometraje" contra una hoja simulada.
const mockValores = { get: jest.fn(), update: jest.fn() };
const mockHojas = { get: jest.fn(), batchUpdate: jest.fn() };

jest.mock('googleapis', () => ({
  google: { sheets: () => ({ spreadsheets: { values: mockValores, ...mockHojas } }) },
}));
jest.mock('google-auth-library', () => ({
  GoogleAuth: jest.fn().mockImplementation(() => ({ getClient: async () => ({}) })),
}));

const registro = {
  dia: '2026-12-23', transportista: 'Oscar Demo', km_inicial: 84320, hora_inicial: '07:42', km_final: null, hora_final: '',
};

describe('pestaña Kilometraje', () => {
  let repo;
  let pestanas;

  beforeEach(() => {
    jest.resetModules();
    process.env.SHEET_ID = 'hoja-de-prueba';
    pestanas = [{ properties: { title: 'Kilometraje', sheetId: 7 } }];
    mockValores.get.mockReset();
    mockValores.update.mockReset().mockResolvedValue({});
    mockHojas.get.mockReset().mockImplementation(async () => ({ data: { sheets: pestanas } }));
    mockHojas.batchUpdate.mockReset().mockResolvedValue({ data: {} });
    repo = require('./sheetsRepository');
  });

  it('sin pestaña no hay kilometrajes', async () => {
    mockValores.get.mockRejectedValue(new Error('Unable to parse range: Kilometraje'));
    expect(await repo.listarKilometrajes()).toEqual([]);
  });

  it('otro error sí se avisa', async () => {
    mockValores.get.mockRejectedValue(new Error('Quota exceeded'));
    await expect(repo.listarKilometrajes()).rejects.toThrow('Quota');
  });

  it('lee números, textos con miles y fechas que Sheets convirtió', async () => {
    mockValores.get.mockResolvedValue({
      data: {
        values: [
          ['23/12/2026', 'Oscar Demo', 84320, '07:42', '', '', ''],
          [],
          [46379, 'Luis Demo', '51 008', '08:00', 51096, '18:00', 88, 'Admin'],
        ],
      },
    });
    expect(await repo.listarKilometrajes()).toEqual([
      { ...registro, corregido_por: '', _row: 2 },
      {
        dia: '2026-12-23', transportista: 'Luis Demo', km_inicial: 51008, hora_inicial: '08:00',
        km_final: 51096, hora_final: '18:00', corregido_por: 'Admin', _row: 4,
      },
    ]);
  });

  it('la primera vez crea la pestaña con sus encabezados en un solo paso', async () => {
    pestanas = [];
    await repo.crearKilometraje(registro);
    const [crear, agregar] = mockHojas.batchUpdate.mock.calls.map((c) => c[0].requestBody.requests);
    expect(crear.map((r) => Object.keys(r)[0])).toEqual(['addSheet', 'appendCells']);
    expect(crear[1].appendCells.rows[0].values.map((v) => v.userEnteredValue.stringValue)).toEqual([
      'fecha', 'transportista', 'km_inicial', 'hora_inicial', 'km_final', 'hora_final', 'recorrido', 'corregido_por',
    ]);
    expect(agregar[0].appendCells.rows[0].values.slice(0, 3).map((v) => v.userEnteredValue)).toEqual([
      { stringValue: '23/12/2026' }, { stringValue: 'Oscar Demo' }, { numberValue: 84320 },
    ]);
  });

  it('si otro la creó en ese momento, usa esa', async () => {
    pestanas = [];
    mockHojas.batchUpdate.mockImplementationOnce(async () => {
      pestanas = [{ properties: { title: 'Kilometraje', sheetId: 20261223 } }];
      throw new Error('already exists');
    });
    await repo.crearKilometraje(registro);
    expect(mockHojas.batchUpdate).toHaveBeenCalledTimes(2);
  });

  it('al cerrar escribe el recorrido en su fila', async () => {
    await repo.actualizarKilometraje({ ...registro, km_final: 84467, hora_final: '18:10', _row: 9 });
    const pedido = mockValores.update.mock.calls[0][0];
    expect(pedido.range).toBe("'Kilometraje'!A9:H9");
    expect(pedido.requestBody.values[0]).toEqual([
      '23/12/2026', 'Oscar Demo', 84320, '07:42', 84467, '18:10', 147, '',
    ]);
  });
});
