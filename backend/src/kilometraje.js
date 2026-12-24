/**
 * Kilometraje diario del transportista (pestaña "Kilometraje" de la hoja,
 * una fila por transportista y día).
 *
 * Es obligatorio: sin el km inicial de hoy no puede registrar guías, y si
 * un día anterior quedó sin km final, primero tiene que poner ese. No se
 * pide placa: quién es sale de su sesión. A los almaceneros y al transporte
 * tercero no se les pide.
 *
 * El transportista pone cada dato una vez; el km final de hoy lo puede subir
 * si siguió manejando, nunca bajarlo. Lo demás lo corrige el administrador.
 */
const DESFASE_PERU_MS = 5 * 60 * 60 * 1000; // Perú: UTC-5 todo el año
const DIA_ISO = /^\d{4}-\d{2}-\d{2}$/;

// Un odómetro de 7 cifras: más es un error al escribir.
const KM_MAXIMO = 9999999;
// Más que esto en un día (o entre un día y el siguiente) se confirma.
const KM_RARO = 1000;

// Códigos que la app entiende.
const CODIGO_CONFIRMAR = 'confirmar_km';
const CODIGO_FALTA = 'falta_kilometraje';

const mismo = (a, b) =>
  String(a ?? '').trim().toLowerCase() === String(b ?? '').trim().toLowerCase();

/** "2026-12-23": el día en Perú de ese instante. */
const diaDe = (ms) => new Date(ms - DESFASE_PERU_MS).toISOString().slice(0, 10);
/** "07:42" en Perú. */
const horaDe = (ms) => new Date(ms - DESFASE_PERU_MS).toISOString().slice(11, 16);
/** "2026-12-23" → "23/12/2026", como lo lee una persona en la hoja. */
const diaParaHoja = (dia) => dia.split('-').reverse().join('/');

/** 84320 si es un kilometraje válido; si no, null. */
function kmValido(valor) {
  const n = typeof valor === 'string' && /^\d+$/.test(valor.trim()) ? Number(valor) : valor;
  return Number.isInteger(n) && n >= 0 && n <= KM_MAXIMO ? n : null;
}

const conMiles = (n) => String(n).replace(/\B(?=(\d{3})+(?!\d))/g, ' ');

/** ¿A esta cuenta se le pide? Solo a quien maneja, no a un almacén. */
function seLePide(usuario) {
  return usuario?.rol === 'transportista'
    && !usuario.almacenero
    && !/^almac[eé]n/i.test(String(usuario.nombre ?? '').trim());
}

/**
 * Cómo va [nombre] hoy:
 * - hoy: su fila de hoy, o null si aún no pone el km inicial.
 * - pendiente: el último día anterior que quedó sin km final, o null.
 * - ultimo: el último km final que puso antes de hoy ({ dia, km }), o null.
 */
function situacion(registros, nombre, dia) {
  const suyos = registros
    .filter((r) => mismo(r.transportista, nombre) && r.km_inicial !== null)
    .sort((a, b) => b.dia.localeCompare(a.dia));
  const anteriores = suyos.filter((r) => r.dia < dia);
  const [previo] = anteriores;
  const cerrado = anteriores.find((r) => r.km_final !== null);
  return {
    hoy: suyos.find((r) => r.dia === dia) || null,
    pendiente: previo && previo.km_final === null ? previo : null,
    ultimo: cerrado ? { dia: cerrado.dia, km: cerrado.km_final } : null,
  };
}

/** Qué le falta para trabajar hoy: 'final', 'inicial' o null. */
function queFalta({ hoy, pendiente }) {
  if (hoy) return null;
  return pendiente ? 'final' : 'inicial';
}

/** Aviso si el km inicial no cuadra con el último que puso; si no, null. */
function dudaInicial(km, ultimo) {
  if (!ultimo) return null;
  if (km < ultimo.km) {
    return `Es menos que tu último kilometraje (${conMiles(ultimo.km)} km).`;
  }
  if (km - ultimo.km > KM_RARO) {
    return `Son ${conMiles(km - ultimo.km)} km más que tu último kilometraje (${conMiles(ultimo.km)} km).`;
  }
  return null;
}

/** Aviso si el recorrido es demasiado para un día; si no, null. */
function dudaFinal(km, inicial) {
  return km - inicial > KM_RARO
    ? `Serían ${conMiles(km - inicial)} km en un solo día.`
    : null;
}

module.exports = {
  DIA_ISO,
  KM_RARO,
  CODIGO_CONFIRMAR,
  CODIGO_FALTA,
  diaDe,
  horaDe,
  diaParaHoja,
  kmValido,
  conMiles,
  seLePide,
  situacion,
  queFalta,
  dudaInicial,
  dudaFinal,
  mismo,
};
