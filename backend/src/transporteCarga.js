/**
 * Transporte de carga: el almacén manda guías con un transporte de fuera
 * (por ejemplo, todo lo de Chiclayo que se va a Arequipa). El almacenero
 * elige el transporte, fotografía las guías y ahí termina: no hay entrega,
 * ni foto de entrega, ni tarea pendiente para nadie.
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
const { bultosDe, pesoDe, claveGuia } = require('./despachos');

const MAX_NOMBRE = 60;
const texto = (v) => String(v ?? '').replace(/\s+/g, ' ').trim();
const clave = (v) => texto(v).normalize('NFD').replace(/[\u0300-\u036f.]/g, '').toUpperCase();

/** ¿Salió con un transporte de carga? */
const despachada = (g) => texto(g?.transporte_carga) !== '';

/**
 * El nombre del transporte como va en la hoja: si ya está en la lista, tal
 * como está ahí; si es nuevo, en mayúsculas. '' si no sirve.
 */
function nombreDeTransporte(escrito, lista = []) {
  const buscado = clave(escrito);
  if (!/[A-Z0-9].*[A-Z0-9]/.test(buscado) || texto(escrito).length > MAX_NOMBRE) return '';
  return lista.find((t) => clave(t) === buscado) || texto(escrito).toUpperCase();
}

const enLista = (nombre, lista) => lista.some((t) => clave(t) === clave(nombre));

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

/** El traslado de una guía que se va con un transporte, para guardarlo. */
function trasladoDe(guia, transporte, { bultos, peso }) {
  return {
    fecha: guia.fecha_creacion,
    numero_guia: guia.numero_guia,
    transporte,
    bultos: bultosDe(bultos),
    peso: pesoDe(peso),
    cliente: guia.destinatario,
    destino: guia.destino,
    numero_pedido: guia.numero_pedido,
    numero_entrega: guia.numero_entrega,
    almacen: guia.transportista,
    lat: guia.geo_lat,
    lng: guia.geo_lng,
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
  despachada, nombreDeTransporte, enLista, cierreConTransporte, trasladoDe, comoGuia, enCamino,
};
