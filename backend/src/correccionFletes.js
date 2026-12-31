const { createHash } = require('crypto');
const { precio } = require('./fletes');

/**
 * TEMPORAL: corrección única del flete de unos traslados que se guardaron sin
 * ruta o con el origen de la guía. Se quita cuando la hoja ya esté corregida.
 *
 * La lista no va en el código (el repositorio es público) sino en la variable
 * CORRECCION_FLETES: "escaneo u hoja|flete de antes|desde|hasta|flete;...". Si
 * no es exactamente la lista revisada (HUELLA), no se corrige nada.
 */
const HUELLA = 'b611369109df91a4b4874e1dd5a6439ecc4f7dff4544f41a7d06de01783c83af';

const texto = (v) => String(v ?? '').trim();

function leerLista(crudo, huella = HUELLA) {
  if (!texto(crudo)) return [];
  if (createHash('sha256').update(texto(crudo)).digest('hex') !== huella) {
    console.error('CORRECCION_FLETES no es la lista revisada: no se corrige nada.');
    return [];
  }
  return texto(crudo).split(';').map((c) => {
    const [clave, antes, desde, hasta, flete] = c.split('|');
    return { clave, antes: precio(antes), desde, hasta, flete: Number(flete) };
  });
}

/**
 * Las celdas que cambian, solo donde el flete sigue siendo el de antes.
 * [traslados] son las columnas T:X de esa pestaña y [hojas], las A:M de
 * "Despachos", desde la fila 1.
 */
function cambiosDeFletes(lista, traslados, hojas) {
  return lista.flatMap(({ clave, antes, desde, hasta, flete }) => {
    const esHoja = !hasta;
    const [filas, columna] = esHoja ? [hojas, 12] : [traslados, 4];
    const i = filas.findIndex((f) => texto(f[0]) === clave);
    if (i < 0 || precio(filas[i][columna]) !== antes) return [];
    return [esHoja
      ? { range: `Despachos!M${i + 1}`, values: [[flete]] }
      : { range: `Traslados!V${i + 1}:X${i + 1}`, values: [[desde, hasta, flete]] }];
  });
}

let hecha = false;

/** Una vez por instancia; si falla, no afecta a nadie. */
async function corregirFletes(sheets, spreadsheetId) {
  if (hecha) return;
  hecha = true;
  const lista = leerLista(process.env.CORRECCION_FLETES);
  if (lista.length === 0) return;
  try {
    const { data } = await sheets.spreadsheets.values.batchGet({
      spreadsheetId, ranges: ['Traslados!T1:X', 'Despachos!A1:M'], valueRenderOption: 'UNFORMATTED_VALUE',
    });
    const [traslados, hojas] = data.valueRanges.map((r) => r.values || []);
    const cambios = cambiosDeFletes(lista, traslados, hojas);
    if (cambios.length > 0) {
      await sheets.spreadsheets.values.batchUpdate({
        spreadsheetId, requestBody: { valueInputOption: 'RAW', data: cambios },
      });
    }
    console.log(`Fletes corregidos: ${cambios.length} de ${lista.length}.`);
  } catch (err) {
    console.error('No se pudieron corregir los fletes:', err.message);
  }
}

module.exports = { corregirFletes, cambiosDeFletes, leerLista };
