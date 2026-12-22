const { createHash } = require('crypto');
const { COLUMNS } = require('./columns');

/**
 * TEMPORAL: corrección única de los pedidos antiguos en los que se guardó
 * la orden de compra. Se quita cuando la hoja ya esté corregida.
 *
 * La lista no va en el código (el repositorio es público) sino en la
 * variable CORRECCION_PEDIDOS: "guía|entrega|pedido actual|pedido correcto"
 * separadas por espacios. Si no es exactamente la lista revisada (HUELLA),
 * no se corrige nada.
 */
const HUELLA = 'c7ac62432bc958d9266cb80c96b31e117613b3c4162e9ec6beaeacdc9aab2659';
const INDICE_PEDIDO = COLUMNS.indexOf('numero_pedido');
const INDICE_ENTREGA = COLUMNS.indexOf('numero_entrega');

const texto = (valor) => String(valor ?? '').trim();

function leerLista(crudo, huella = HUELLA) {
  const lineas = texto(crudo).split(/\s+/).filter(Boolean);
  if (lineas.length === 0) return new Map();
  if (createHash('sha256').update(lineas.join(' ')).digest('hex') !== huella) {
    console.error('CORRECCION_PEDIDOS no es la lista revisada: no se corrige nada.');
    return new Map();
  }
  return new Map(lineas.map((linea) => {
    const corte = linea.lastIndexOf('|');
    return [linea.slice(0, corte), linea.slice(corte + 1)];
  }));
}

let lista = null;

/**
 * Pone el pedido correcto en las filas de la lista (solo si la guía, la
 * entrega y el pedido equivocado siguen siendo los mismos) y devuelve
 * cuáles cambió.
 */
function corregirPedidos(filas, correcciones = (lista ??= leerLista(process.env.CORRECCION_PEDIDOS))) {
  const cambiadas = [];
  if (correcciones.size === 0) return cambiadas;
  filas.forEach((fila, i) => {
    const clave = [fila[0], fila[INDICE_ENTREGA], fila[INDICE_PEDIDO]].map(texto).join('|');
    const correcto = correcciones.get(clave);
    if (!correcto) return;
    fila[INDICE_PEDIDO] = correcto;
    cambiadas.push(i);
  });
  return cambiadas;
}

module.exports = { corregirPedidos, leerLista, INDICE_PEDIDO };
