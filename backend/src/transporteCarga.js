/**
 * Transporte de carga: el almacén manda guías con un transporte de fuera
 * (por ejemplo, todo lo de Chiclayo que se va a Arequipa). El almacenero
 * elige el transporte, fotografía las guías (una por una o en un consolidado,
 * ver hojaDespacho.js) y ahí termina: no hay entrega, ni foto de entrega, ni
 * tarea pendiente para nadie. Las fotos no se guardan.
 *
 * Se guardan aparte, en la pestaña "Traslados", para que la hoja de guías
 * (que se lee en cada pantalla) no pese más. Rastrear y la recepción la leen
 * como una hoja de despachos más (ver despachos.js, fuente "traslado").
 *
 * Solo si el almacén ya tenía esa guía pendiente en la hoja de guías, esa
 * tarea se cierra ("finalizado") con el nombre del transporte en la columna
 * transporte_carga: ese nombre es lo que dice que no se entregó a un
 * cliente. No se usa un estado nuevo para que las apps que no se han vuelto
 * a abrir la sigan leyendo.
 */
const { ESTADOS } = require('./columns');
const {
  bultosDe, pesoDe, volumenDe, claveGuia,
} = require('./despachos');
const { FORMATO_GUIA } = require('./lecturaTraslado');
const { fleteDe } = require('./fletes');

const texto = (v) => String(v ?? '').replace(/\s+/g, ' ').trim();
const clave = (v) => texto(v).normalize('NFD').replace(/[\u0300-\u036f.]/g, '').toUpperCase();

/** ¿Salió con un transporte de carga? */
const despachada = (g) => texto(g?.transporte_carga) !== '';

const mismoTransporte = (a, b) => clave(a) !== '' && clave(a) === clave(b);

/** El transporte elegido, tal como está en la lista (pestaña "Transportes"); '' si no está. */
const nombreDeTransporte = (escrito, lista = []) =>
  lista.find((t) => mismoTransporte(t, escrito)) || '';

/** Lo que cambia en una guía al despacharla con un transporte. */
function cierreConTransporte(transporte, geo, ahora) {
  return {
    estado: ESTADOS.FINALIZADO,
    transporte_carga: transporte,
    cierre_lat: geo.lat,
    cierre_lng: geo.lng,
    fecha_cierre: ahora,
    fecha_actualizacion: ahora,
  };
}

const ESCANEO = /^[\w-]{8,40}$/;
const recortar = (v, max = 300) => texto(v).slice(0, max);

/**
 * Lo que manda la app de una guía → el traslado para guardar, o { error }.
 * En un consolidado, los bultos, el peso y el volumen son los de todo el lote.
 * El volumen es opcional, y también el flete (hasta dónde lo lleva el
 * transporte y cuánto cuesta): lo calcula la app con el tarifario.
 */
function trasladoDe(datos, { transporte, almacen, fecha, enConsolidado }) {
  const numero = String(datos?.numeroGuia ?? '').replace(/\s/g, '').toUpperCase();
  if (!FORMATO_GUIA.test(numero)) return { error: 'Nro inválido' };
  const { geo } = datos;
  if (typeof geo?.lat !== 'number' || typeof geo?.lng !== 'number') {
    return { error: 'Activa el GPS para despachar.' };
  }
  const bultos = enConsolidado ? null : bultosDe(datos.bultos);
  const peso = enConsolidado ? null : pesoDe(datos.peso);
  if (!enConsolidado && (bultos === null || peso === null)) {
    return {
      error: bultos === null && peso === null ? 'Falta P y B' : peso === null ? 'Falta peso' : 'Faltan bultos',
    };
  }
  return {
    traslado: {
      fecha,
      numero_guia: numero,
      cliente: recortar(datos.cliente),
      ruc: recortar(datos.ruc, 11),
      partida: recortar(datos.partida),
      destino: recortar(datos.destino),
      numero_pedido: recortar(datos.numeroPedido, 20),
      numero_entrega: recortar(datos.numeroEntrega, 20),
      bultos,
      peso,
      volumen: enConsolidado ? null : volumenDe(datos.volumen),
      ...fleteDe(datos.flete),
      ...(enConsolidado && { flete: null }),
      transporte,
      almacen,
      lat: geo.lat,
      lng: geo.lng,
      escaneo: datos.escaneo,
    },
  };
}

/** Un traslado como registro de guía ya despachada, para las reglas que miran guías. */
const comoGuia = (d) => ({
  numero_guia: d.numero_guia,
  estado: ESTADOS.FINALIZADO,
  transportista: d.almacen,
  transporte_carga: d.transporte,
  destinatario: d.cliente,
  destino: d.destino,
  fecha_creacion: d.fecha,
  fecha_actualizacion: d.fecha,
});

/**
 * Los traslados que siguen en camino, como guías: los que no tienen en
 * [guias] nada posterior con ese número (que la recibieran o volviera a
 * salir).
 */
function enCamino(despachos, guias) {
  return despachos
    .filter((d) => d.origen === 'traslado' && !guias.some(
      (g) => claveGuia(g.numero_guia) === claveGuia(d.numero_guia)
        && [g.fecha_creacion, g.recepcion_fecha].some((f) => Date.parse(f) > Date.parse(d.fecha)),
    ))
    .map(comoGuia);
}

module.exports = {
  despachada, nombreDeTransporte, mismoTransporte, cierreConTransporte, trasladoDe, enCamino, ESCANEO,
};
