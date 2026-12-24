// La pestaña "Traslados" contra una hoja simulada.
const mockValores = { get: jest.fn() };
const mockHojas = { get: jest.fn(), batchUpdate: jest.fn() };

jest.mock('googleapis', () => ({
  google: { sheets: () => ({ spreadsheets: { values: mockValores, ...mockHojas } }) },
}));
jest.mock('google-auth-library', () => ({
  GoogleAuth: jest.fn().mockImplementation(() => ({ getClient: async () => ({}) })),
}));

const { COLUMNAS_TRASLADO, bultosDe, pesoDe } = require('./despachos');

const traslado = {
  fecha: '2026-12-24T15:05:09.000Z', numero_guia: 'T001-1', transporte: 'Cargo Demo', bultos: 2,
  peso: 0.3, cliente: 'Cliente Demo', destino: 'Arequipa', numero_pedido: '0180000001',
  numero_entrega: '0080000001', almacen: 'Almacen Chiclayo', lat: -6.77, lng: -79.84,
};

describe('pestaña Traslados', () => {
  let repo;
  beforeEach(() => {
    jest.resetModules();
    process.env.SHEET_ID = 'hoja-de-prueba';
    mockValores.get.mockReset();
    mockHojas.get.mockReset().mockResolvedValue({ data: { sheets: [] } });
    mockHojas.batchUpdate.mockReset().mockResolvedValue({ data: {} });
    repo = require('./sheetsRepository');
  });

  it('sin la pestaña todavía no hay ninguno', async () => {
    mockValores.get.mockRejectedValue(new Error("Unable to parse range: 'Traslados'!1:1"));
    expect(await repo.listarDespachos({ desde: 0, fuente: 'traslado' })).toEqual([]);
  });

  it('el primero crea la pestaña; lo guardado se lee igual y al momento', async () => {
    const filas = [];
    mockValores.get.mockImplementation(async ({ range }) => {
      if (range.endsWith('!1:1')) return { data: { values: [[...COLUMNAS_TRASLADO]] } };
      if (range.endsWith('!A2:A')) return { data: { values: filas.map((f) => [f[0]]) } };
      const [, a, b] = /!A(\d+):[A-Z]+(\d+)$/.exec(range);
      return { data: { values: filas.slice(+a - 2, +b - 1) } };
    });
    expect(await repo.listarDespachos({ desde: 0, fuente: 'traslado' })).toEqual([]);
    await repo.crearTraslados([traslado, { ...traslado, numero_guia: 'T001-2', bultos: null, peso: null }]);
    const [crear, agregar] = mockHojas.batchUpdate.mock.calls.map((c) => c[0].requestBody.requests);
    expect(crear[0].addSheet.properties.title).toBe('Traslados');
    for (const f of agregar[0].appendCells.rows) {
      filas.push(f.values.map(({ userEnteredValue: v }) => v.numberValue ?? v.stringValue));
    }
    expect(filas[0].slice(0, 6)).toEqual(['24/12/2026', '10:05:09', 'T001-1', 'Cargo Demo', 2, 0.3]);
    const { lat, lng, ...leido } = traslado;
    expect(await repo.listarDespachos({ desde: Date.parse('2026-12-24T05:00:00Z'), fuente: 'traslado' })).toEqual([
      { ...leido, sucursal: '', origen: 'traslado' },
      { ...leido, numero_guia: 'T001-2', bultos: null, peso: null, sucursal: '', origen: 'traslado' },
    ]);
  });
});

test('peso y bultos como los escriben', () => {
  expect(['0.3', '0,3', '12.5 kg', '1,200', '.5', 140].map(pesoDe)).toEqual([0.3, 0.3, 12.5, 1200, 0.5, 140]);
  expect(['', null, '0', '1/2', 'P', '-3', '999999'].map(pesoDe)).toEqual(Array(7).fill(null));
  expect(['1', '02', '3 bultos', 4, '1.5', '1/2'].map(bultosDe)).toEqual([1, 2, 3, 4, null, null]);
});
