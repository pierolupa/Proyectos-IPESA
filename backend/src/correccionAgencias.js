const { createHash } = require('crypto');
const { COLUMNS } = require('./columns');

/**
 * TEMPORAL: corrección única de las entregas marcadas como cliente cuya foto
 * muestra el comprobante de una agencia. Se quita cuando la hoja ya esté
 * corregida.
 *
 * La lista no va en el código (el repositorio es público) sino en la
 * variable CORRECCION_AGENCIAS: "agencia|RUC=guía|final de la foto|
 * comprobante|monto ..." separadas por ";". Si no es exactamente la lista
 * revisada (HUELLA), no se corrige nada.
 */
const HUELLA = '475a0c7a9febda3c4b13cede33f69ffd515fb6046ea2e85f89e5495cffa784be';
const COL = Object.fromEntries(COLUMNS.map((nombre, i) => [nombre, i]));
const INDICE_ESTADO = COL.estado;
const INDICE_AGENCIA = COL.agencia_razon_social;
const LARGO_FOTO = 7;

const texto = (valor) => String(valor ?? '').trim();

function leerLista(crudo, huella = HUELLA) {
  const lista = new Map();
  if (!texto(crudo)) return lista;
  if (createHash('sha256').update(texto(crudo)).digest('hex') !== huella) {
    console.error('CORRECCION_AGENCIAS no es la lista revisada: no se corrige nada.');
    return lista;
  }
  for (const grupo of texto(crudo).split(';')) {
    const [agencia, entregas] = grupo.split('=');
    const [razonSocial, ruc] = agencia.split('|');
    for (const entrega of entregas.split(' ')) {
      const [guia, foto, comprobante, monto] = entrega.split('|');
      lista.set(`${guia}|${foto}`, [razonSocial, ruc, monto, comprobante]);
    }
  }
  return lista;
}

let lista = null;

/**
 * Pasa a agencia las filas de la lista, solo si siguen entregadas al cliente
 * con la misma foto y sin datos de agencia. Devuelve las celdas que cambió:
 * [{ fila, columna, valores }] (índices desde 0).
 */
function corregirAgencias(filas, correcciones = (lista ??= leerLista(process.env.CORRECCION_AGENCIAS))) {
  const cambios = [];
  if (correcciones.size === 0) return cambios;
  filas.forEach((fila, i) => {
    const foto = texto(fila[COL.foto_entrega_url]).slice(-LARGO_FOTO);
    const datos = correcciones.get(`${texto(fila[0])}|${foto}`);
    if (!datos) return;
    if (texto(fila[INDICE_ESTADO]) !== 'entregado') return;
    if (texto(fila[COL.tipo_entrega]) !== 'cliente_final') return;
    if (datos.some((_, n) => texto(fila[INDICE_AGENCIA + n]))) return;
    const celdas = [[INDICE_ESTADO, ['finalizado', 'agencia']], [INDICE_AGENCIA, datos]];
    for (const [columna, valores] of celdas) {
      while (fila.length < columna + valores.length) fila.push('');
      fila.splice(columna, valores.length, ...valores);
      cambios.push({ fila: i, columna, valores });
    }
  });
  return cambios;
}

module.exports = { corregirAgencias, leerLista };
