/**
 * Transporte tercero: alguien ajeno a la empresa que se lleva una, dos o
 * tres guías en un servicio exclusivo. No tiene cuenta, no da su ubicación
 * ni ve la operación. Solo dos cosas:
 * - Recoger: fotografía la guía. La IA comprueba que sea una guía de
 *   remisión de IPESA y la lee; queda como tarea "en ruta" a nombre de
 *   "Tercero · Juan Quispe · ABC-123".
 * - Entregar: con su placa ve las que tiene pendientes, o busca la guía por
 *   los números (solo salen las pendientes de terceros), y la cierra con una
 *   foto. Si no la encuentra, le toma foto y la cierra ahí mismo: si el
 *   número ya existía, es esa misma fila y pasa a nombre de quien la entrega.
 *
 * Como cualquiera puede entrar: solo se registra lo que la IA leyó en este
 * servidor (el "pase"), no se puede listar todo sin placa ni números, y cada
 * conexión tiene un tope de pedidos por hora.
 */
const crypto = require('crypto');
const auth = require('./auth');
const { ESTADOS, ESTADOS_CERRADOS, ESTADOS_FINALES, TRANSBORDO } = require('./columns');
const { despachada } = require('./transporteCarga');
const { claveGuia } = require('./ocrAgente');

const PREFIJO = 'Tercero · ';
const PASE_MS = 30 * 60 * 1000;
const MIN_DIGITOS = 4;
const MAX_RESULTADOS = 8;
const MAX_PLACA = 50;
const HORA_MS = 60 * 60 * 1000;
const TOPES = { leer: 40, buscar: 300, entregar: 40 };

const texto = (v) => String(v ?? '').trim();
const digitos = (v) => String(v ?? '').replace(/\D/g, '');
const mismo = (a, b) => texto(a).toLowerCase() === texto(b).toLowerCase();

/** ¿La lleva (o la llevó) un transporte tercero? */
const esDeTercero = (g) => texto(g.transportista).startsWith(PREFIJO);

/** Texto escrito por la persona: en una línea y sin pasarse de largo. */
function limpio(valor, maximo) {
  return typeof valor === 'string' ? valor.replace(/\s+/g, ' ').trim().slice(0, maximo) : '';
}

/** Solo letras y números: "abc 123" y "ABC-123" son la misma placa. */
const clavePlaca = (v) => String(v ?? '').toUpperCase().replace(/[^A-Z0-9]/g, '');

/**
 * La placa como se escribe ("ABC-123"; las de moto, "1234-AB"), o '' si no
 * parece una placa.
 */
function placaLimpia(valor) {
  const p = typeof valor === 'string' ? clavePlaca(valor) : '';
  if (!/^(?=.*\d)[A-Z0-9]{5,8}$/.test(p)) return '';
  if (p.length !== 6) return p;
  const corte = /^\d{4}/.test(p) ? 4 : 3;
  return `${p.slice(0, corte)}-${p.slice(corte)}`;
}

/** "Tercero · Juan Quispe · ABC-123": así sale en la app, como transportista. */
function nombreTercero(nombre, placa) {
  return PREFIJO + [nombre.replace(/·/g, ' ').trim(), placa].filter(Boolean).join(' · ');
}

/** La placa de quien lleva la guía ('' si no la dio). */
const placaDe = (g) => (esDeTercero(g)
  ? clavePlaca(texto(g.transportista).slice(PREFIJO.length).split(' · ')[1])
  : '');

/**
 * La guía pasa a [quien], el tercero que la tiene ahora. Con la misma placa
 * no cambia nada; si no, queda anotado de quién venía.
 */
function pasarA(guia, quien) {
  if (clavePlaca(placaDe(guia)) === clavePlaca(placaDe({ transportista: quien }))) return false;
  // Si antes la despachó un almacén, ese dato se conserva.
  if (!texto(guia.transbordo_de)) guia.transbordo_de = guia.transportista;
  guia.transbordo_estado = TRANSBORDO.ACEPTADO;
  guia.transbordo_a = '';
  guia.transportista = quien;
  return true;
}

/** "T001-0100123" → tal cual, si tiene forma de número de guía; si no, ''. */
function numeroLimpio(valor) {
  const n = texto(valor).toUpperCase().replace(/N[°º]|\s/g, '');
  return /^[A-Z]\d{3}-\d{3,10}$/.test(n) ? n : '';
}

const firma = (cuerpo) =>
  crypto.createHmac('sha256', auth.derivarClave('pase-tercero')).update(cuerpo).digest('base64url');

/** Lo que leyó la IA, firmado: es lo único que después se puede registrar. */
function crearPase(datos, ahora = Date.now()) {
  const cuerpo = Buffer.from(JSON.stringify({ ...datos, exp: ahora + PASE_MS })).toString('base64url');
  return `${cuerpo}.${firma(cuerpo)}`;
}

/** Los datos del pase, o null si no es auténtico o ya venció. */
function leerPase(pase, ahora = Date.now()) {
  const [cuerpo, recibida] = String(pase ?? '').split('.');
  if (!cuerpo || !recibida) return null;
  const a = Buffer.from(firma(cuerpo));
  const b = Buffer.from(recibida);
  if (a.length !== b.length || !crypto.timingSafeEqual(a, b)) return null;
  const { exp, ...datos } = JSON.parse(Buffer.from(cuerpo, 'base64url').toString('utf8'));
  return exp > ahora ? datos : null;
}

/** La guía llegó a un almacén: puede volver a salir. */
function estaEnAlmacen(g, sucursales) {
  if (texto(g.recepcion_fecha)) return true;
  if (despachada(g)) return false; // Va en camino con un transporte de carga.
  return (ESTADOS_FINALES.has(g.estado) || g.estado === ESTADOS.RECEPCION_SUCURSAL)
    && (sucursales || []).some((s) => mismo(s.nombre, g.destino));
}

/**
 * Una guía se registra una sola vez. Qué hacer con [numero]:
 * - { situacion: 'nueva' }: no está en la app (o llegó a un almacén y sale
 *   de nuevo).
 * - { situacion: 'suya', guia }: ya está pendiente con un tercero: es esa.
 * - { situacion: 'tomar', guia }: la escaneó el almacén al despacharla; se
 *   usa ese mismo registro, a nombre del tercero.
 * - { situacion: 'ocupada', guia }: la lleva otro o ya se entregó.
 */
function revisarGuia(guias, { numero, sucursales, esAlmacen }) {
  const buscada = claveGuia(numero);
  const registros = guias.filter(
    (g) => claveGuia(g.numero_guia) === buscada
      && g.estado !== ESTADOS.RECHAZADO
      && !estaEnAlmacen(g, sucursales),
  );
  const abiertas = registros.filter((g) => !ESTADOS_CERRADOS.has(g.estado));
  const suya = abiertas.find(esDeTercero);
  if (suya) return { situacion: 'suya', guia: suya };
  const delAlmacen = abiertas.find((g) => esAlmacen(g.transportista));
  const otra = registros.find((g) => g !== delAlmacen);
  if (otra) return { situacion: 'ocupada', guia: otra };
  return delAlmacen ? { situacion: 'tomar', guia: delAlmacen } : { situacion: 'nueva' };
}

/** Las que un tercero tiene por entregar. */
const pendientesDeTerceros = (guias) =>
  guias.filter((g) => esDeTercero(g) && !ESTADOS_CERRADOS.has(g.estado));

/**
 * Las pendientes de terceros cuyo número de guía o de entrega tiene los
 * dígitos de [buscar] (desde MIN_DIGITOS), sean de la placa que sean. Sin
 * buscar: las de su [placa] y las de [numeros] (las que se recogieron con
 * ese mismo celular).
 */
function buscarPendientes(guias, { buscar, numeros, placa } = {}) {
  const pendientes = pendientesDeTerceros(guias);
  const d = digitos(buscar);
  if (texto(buscar)) {
    if (d.length < MIN_DIGITOS) return [];
    return pendientes
      .filter((g) => digitos(g.numero_guia).includes(d) || digitos(g.numero_entrega).includes(d))
      .slice(0, MAX_RESULTADOS);
  }
  const propias = new Set((Array.isArray(numeros) ? numeros : []).slice(0, 20).map(claveGuia));
  const suya = clavePlaca(placaLimpia(placa));
  return pendientes
    .filter((g) => (suya && placaDe(g) === suya) || propias.has(claveGuia(g.numero_guia)))
    .slice(0, MAX_PLACA);
}

const pedidos = new Map(); // "leer|ip" → { n, desde }

/** Cuenta un pedido de esta conexión; false si ya pasó el tope de la hora. */
function permitido(tipo, ip, ahora = Date.now()) {
  const clave = `${tipo}|${ip}`;
  if (pedidos.size > 5000) pedidos.clear();
  let p = pedidos.get(clave);
  if (!p || ahora - p.desde > HORA_MS) {
    p = { n: 0, desde: ahora };
    pedidos.set(clave, p);
  }
  p.n += 1;
  return p.n <= TOPES[tipo];
}

/** Solo para las pruebas. */
const olvidar = () => pedidos.clear();

module.exports = {
  TOPES,
  PASE_MS,
  esDeTercero,
  limpio,
  nombreTercero,
  placaLimpia,
  pasarA,
  numeroLimpio,
  crearPase,
  leerPase,
  revisarGuia,
  buscarPendientes,
  permitido,
  olvidar,
};
