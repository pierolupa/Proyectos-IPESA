/**
 * Temporal: carga la pestaña "Fletes" la primera vez. Los precios no van en
 * el repositorio (es público): vienen en TARIFARIO_INICIAL, comprimidos. Si la
 * pestaña ya existe no se toca. Se quita cuando esté cargada.
 */
const zlib = require('zlib');
const { COLUMNAS_FLETE } = require('./fletes');

const TITULO = 'Fletes';
const ID = 20261228;
const ANCHOS = { Transporte: 100, Origen: 100, Destino: 140, 'Tarifa base': 170, Revisar: 420 };
let revisado = false;

/** Los pedidos que crean la pestaña con sus filas: todo o nada. */
function pedidos(filas, celda) {
  const datos = [COLUMNAS_FLETE, ...filas];
  return [
    {
      addSheet: {
        properties: {
          sheetId: ID,
          title: TITULO,
          gridProperties: { rowCount: datos.length + 200, columnCount: COLUMNAS_FLETE.length, frozenRowCount: 1, frozenColumnCount: 3 },
        },
      },
    },
    {
      appendCells: {
        sheetId: ID,
        rows: datos.map((f) => ({ values: f.map((v) => (v === '' ? {} : celda(v))) })),
        fields: 'userEnteredValue',
      },
    },
    {
      repeatCell: {
        range: { sheetId: ID, startRowIndex: 0, endRowIndex: 1 },
        cell: { userEnteredFormat: { textFormat: { bold: true }, wrapStrategy: 'WRAP', verticalAlignment: 'MIDDLE' } },
        fields: 'userEnteredFormat(textFormat.bold,wrapStrategy,verticalAlignment)',
      },
    },
    ...COLUMNAS_FLETE.map((nombre, i) => ({
      updateDimensionProperties: {
        range: { sheetId: ID, dimension: 'COLUMNS', startIndex: i, endIndex: i + 1 },
        properties: { pixelSize: ANCHOS[nombre] || 95 },
        fields: 'pixelSize',
      },
    })),
  ];
}

async function cargarTarifarioInicial(sheets, spreadsheetId, { celda, ponerColumnas }) {
  if (revisado || !process.env.TARIFARIO_INICIAL) return;
  revisado = true;
  const { data } = await sheets.spreadsheets.get({ spreadsheetId, fields: 'sheets.properties(sheetId,title)' });
  if ((data.sheets || []).some((s) => s.properties?.title === TITULO)) return;
  const filas = JSON.parse(zlib.gunzipSync(Buffer.from(process.env.TARIFARIO_INICIAL, 'base64')).toString('utf8'));
  await sheets.spreadsheets.batchUpdate({ spreadsheetId, requestBody: { requests: pedidos(filas, celda) } });
  await ponerColumnas();
  console.log(`Tarifario cargado: ${filas.length} rutas.`);
}

module.exports = { cargarTarifarioInicial };
