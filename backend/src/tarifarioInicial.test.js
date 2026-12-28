const zlib = require('zlib');

const filas = [['Uno', 'LIMA', 'Ica', 'Terrestre', 2, '']];
const hoja = (titulos) => ({
  spreadsheets: {
    get: jest.fn().mockResolvedValue({ data: { sheets: titulos.map((title) => ({ properties: { title } })) } }),
    batchUpdate: jest.fn().mockResolvedValue({}),
  },
});

describe('tarifario inicial', () => {
  let cargar;
  const opciones = { celda: (v) => ({ v }), ponerColumnas: jest.fn() };
  beforeEach(() => {
    jest.resetModules();
    process.env.TARIFARIO_INICIAL = zlib.gzipSync(JSON.stringify(filas)).toString('base64');
    cargar = require('./tarifarioInicial').cargarTarifarioInicial;
  });
  afterAll(() => { delete process.env.TARIFARIO_INICIAL; });

  it('crea la pestaña con las filas, una sola vez', async () => {
    const s = hoja(['Guias']);
    await cargar(s, 'x', opciones);
    await cargar(s, 'x', opciones);
    expect(s.spreadsheets.batchUpdate).toHaveBeenCalledTimes(1);
    const [, { appendCells }] = s.spreadsheets.batchUpdate.mock.calls[0][0].requestBody.requests;
    expect(appendCells.rows[1].values.slice(3)).toEqual([{ v: 'Terrestre' }, { v: 2 }, {}]);
    expect(opciones.ponerColumnas).toHaveBeenCalledTimes(1);
  });

  it('si ya existe no la toca', async () => {
    const s = hoja(['Fletes']);
    await cargar(s, 'x', opciones);
    expect(s.spreadsheets.batchUpdate).not.toHaveBeenCalled();
  });
});
