/**
 * Transporte de carga: el almacén manda guías con un transporte de fuera
 * (por ejemplo, todo lo de Chiclayo que se va a Arequipa). El almacenero
 * elige el transporte, fotografía las guías y ahí termina: no hay entrega,
 * ni foto de entrega, ni tarea pendiente para nadie.
 *
 * En la hoja la guía queda cerrada ("finalizado") y con el nombre del
 * transporte en la columna transporte_carga: ese nombre es lo que dice que
 * no se entregó a un cliente, sino que se despachó con un transporte. No se
 * usa un estado nuevo para que las apps que no se han vuelto a abrir la
 * sigan leyendo.
 */
const { ESTADOS } = require('./columns');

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

module.exports = { despachada, nombreDeTransporte, enLista, cierreConTransporte };
