/**
 * Recepción de guías en un almacén: el almacenero fotografía cada guía que
 * le llega, para validar que la mercadería llegó. Es opcional y no cambia
 * el estado de la guía ni cierra la tarea de nadie: solo queda anotado
 * cuándo y qué almacén (columnas recepcion_*).
 *
 * Si la guía no estaba en la app (nadie la escaneó al salir), se crea un
 * registro solo con la recepción: sin transportista, así no es tarea de
 * nadie ni cuenta como pendiente. Si salió por una de las hojas externas de
 * despachos (Ate, Santa Clara), ese registro continúa el despacho: lleva su
 * fecha y sus datos, y Rastrear los muestra como una sola guía.
 */
const { ESTADOS } = require('./columns');
const { claveGuia, fuenteDespachos } = require('./despachos');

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
 * - { situacion: 'ya_recibida', guia, deOtro }: ya se recepcionó. Una guía la
 *   recibe un solo almacén: si fue otro (deOtro), no se puede, aunque la
 *   hayan vuelto a despachar. El mismo almacén sí puede recibirla otra vez
 *   si es una regularización (sale de nuevo con el mismo número).
 * - { situacion: 'existe', guia }: se anota en ese registro, el despacho más
 *   reciente sin recibir (si hay de otro, no en uno del propio almacén);
 *   después de una recepción propia, solo los despachos posteriores.
 * - { situacion: 'nueva' }: no está en la app.
 * Las rechazadas no cuentan: ese despacho no se hizo.
 */
function revisarRecepcion(guias, numero, quien) {
  const clave = claveGuia(numero);
  const registros = guias
    .filter((g) => claveGuia(g.numero_guia) === clave && g.estado !== ESTADOS.RECHAZADO)
    .sort((a, b) => (Date.parse(b.fecha_creacion) || 0) - (Date.parse(a.fecha_creacion) || 0));
  const recibidas = registros
    .filter(recibida)
    .sort((a, b) => (Date.parse(b.recepcion_fecha) || 0) - (Date.parse(a.recepcion_fecha) || 0));
  const ajena = recibidas.find((g) => !mismo(g.recepcion_por, quien));
  if (ajena) return { situacion: 'ya_recibida', guia: ajena, deOtro: true };
  const [propia] = recibidas;
  const desde = propia ? Date.parse(propia.recepcion_fecha) || 0 : -Infinity;
  const libres = registros
    .filter((g) => !recibida(g) && (Date.parse(g.fecha_creacion) || 0) > desde);
  const guia = libres.find((g) => !mismo(g.transportista, quien)) || libres[0];
  if (guia) return { situacion: 'existe', guia };
  return propia
    ? { situacion: 'ya_recibida', guia: propia, deOtro: false }
    : { situacion: 'nueva' };
}

/**
 * El despacho de una hoja externa que [numero] continúa al recibirse: el más
 * reciente (si hay de otro, no el del propio almacén). Si ya se recepcionó
 * antes, solo uno posterior a esa recepción.
 */
function despachoQueLlega(despachos, guias, numero, quien, ahoraMs = Date.now()) {
  const clave = claveGuia(numero);
  const recibido = Math.max(
    -Infinity,
    ...guias
      .filter((g) => claveGuia(g.numero_guia) === clave && recibida(g))
      .map((g) => Date.parse(g.recepcion_fecha) || 0),
  );
  const posibles = despachos
    .filter((d) => {
      const t = Date.parse(d.fecha);
      return t <= ahoraMs && t > recibido;
    })
    .sort((a, b) => b.fecha.localeCompare(a.fecha));
  return posibles.find((d) => !mismo(fuenteDespachos(d.origen).almacen, quien))
    || posibles[0] || null;
}

module.exports = { soloRecibida, revisarRecepcion, despachoQueLlega };
