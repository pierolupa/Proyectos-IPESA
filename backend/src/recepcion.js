/**
 * Recepción de guías en un almacén: el almacenero fotografía cada guía que
 * le llega, para validar que la mercadería llegó. Es opcional y no cambia
 * el estado de la guía ni cierra la tarea de nadie: solo queda anotado
 * cuándo, quién, dónde y la foto (columnas recepcion_*).
 *
 * Si la guía no estaba en la app (nadie la escaneó al salir), se crea un
 * registro solo con la recepción: sin transportista, así no es tarea de
 * nadie ni cuenta como pendiente.
 */
const { ESTADOS } = require('./columns');
const { claveGuia } = require('./despachos');

const texto = (v) => String(v ?? '').trim();
const mismo = (a, b) => texto(a).toLowerCase() === texto(b).toLowerCase();
const recibida = (g) => texto(g.recepcion_fecha) !== '';

/** ¿Este registro existe solo porque un almacén la recibió? */
function soloRecibida(g) {
  return Boolean(g)
    && g.estado === ESTADOS.RECEPCION_SUCURSAL
    && recibida(g)
    && texto(g.transportista) === '';
}

/**
 * Qué pasa si [quien] recibe la guía [numero]:
 * - { situacion: 'ya_recibida', guia }: ese almacén ya la recibió.
 * - { situacion: 'existe', guia }: se anota en ese registro, el despacho más
 *   reciente que nadie ha recibido (si hay de otro, no en uno del propio
 *   almacén).
 * - { situacion: 'nueva' }: no está en la app, o ya la recibió otro almacén
 *   y este es el siguiente tramo.
 * Las rechazadas no cuentan: ese despacho no se hizo.
 */
function revisarRecepcion(guias, numero, quien) {
  const clave = claveGuia(numero);
  const registros = guias
    .filter((g) => claveGuia(g.numero_guia) === clave && g.estado !== ESTADOS.RECHAZADO)
    .sort((a, b) => (Date.parse(b.fecha_creacion) || 0) - (Date.parse(a.fecha_creacion) || 0));
  const propia = registros.find((g) => recibida(g) && mismo(g.recepcion_por, quien));
  if (propia) return { situacion: 'ya_recibida', guia: propia };
  // Los despachos posteriores a la última recepción (de otro almacén).
  const ultima = registros.findIndex(recibida);
  const libres = ultima === -1 ? registros : registros.slice(0, ultima);
  const guia = libres.find((g) => !mismo(g.transportista, quien)) || libres[0];
  return guia ? { situacion: 'existe', guia } : { situacion: 'nueva' };
}

module.exports = { soloRecibida, revisarRecepcion };
