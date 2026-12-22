/*
 * Hoja externa "Despachos Ate" (lógica pura, sin llamar a Google).
 *
 * Es el registro de lo que sale del Almacén Ate, que lleva otra persona. La
 * app solo la lee, nunca escribe en ella, y de cada fila toma lo mínimo:
 * guía, cliente, fecha, pedido y entrega. Las guías que ya están en la base
 * de la app no se repiten.
 */

// Se puede cambiar con DESPACHOS_SHEET_ID (no es un secreto: solo el ID).
const DESPACHOS_SHEET_ID_POR_DEFECTO = '1YZtXTL1eb1enoiTUMR5BQ8VrWhlpx2lqnteMS5a_RhY';
const DESPACHOS_PESTANA = 'Base de datos';

function despachosSheetId() {
  return process.env.DESPACHOS_SHEET_ID || DESPACHOS_SHEET_ID_POR_DEFECTO;
}

/**
 * Las hojas externas de despachos que lee la app (solo lectura). De Ate
 * salen solo las guías que no están en la app (y las de algunos
 * transportes); de Santa Clara ("Despachos escaneos SANTA CLARA"), todas, de
 * todos los transportes. La pestaña de Santa Clara se busca por su gid.
 */
const FUENTES_DESPACHOS = Object.freeze([
  Object.freeze({
    id: 'ate',
    nombre: 'Despachos Ate',
    almacen: 'Almacen Ate',
    sheetId: () => despachosSheetId(),
    pestana: DESPACHOS_PESTANA,
    todos: false,
  }),
  Object.freeze({
    id: 'santa_clara',
    nombre: 'Despacho Santa Clara',
    almacen: 'Almacen Santa Clara',
    sheetId: () => process.env.DESPACHOS_SC_SHEET_ID || '1EuyAXTnmmGdL5G9Gs-2kZNBGDexyBtCn9TMqbHRmPHk',
    gid: () => Number(process.env.DESPACHOS_SC_GID || 2110343510),
    todos: true,
  }),
]);

const fuenteDespachos = (id) => FUENTES_DESPACHOS.find((f) => f.id === id) || FUENTES_DESPACHOS[0];

const normalizar = (t) =>
  String(t ?? '')
    .normalize('NFD')
    .replace(/[̀-ͯ]/g, '')
    .trim()
    .toLowerCase();

/** Dónde está cada dato en la fila de encabezados (por nombre, no posición). */
function columnasDespachos(encabezado, hoja = 'Despachos Ate', pestana = DESPACHOS_PESTANA) {
  const buscar = (...nombres) =>
    encabezado.findIndex((h) => nombres.some((n) => normalizar(h).startsWith(n)));
  const cols = {
    fecha: buscar('fecha de extraccion', 'fecha de despacho', 'fecha de escaneo', 'fecha'),
    hora: buscar('hora'),
    guia: buscar('nro de guia', 'nro. de guia', 'numero de guia', 'n° de guia', 'guia'),
    cliente: buscar('cliente'),
    pedido: buscar('pedido'),
    entrega: buscar('entrega'),
    // En la hoja se llama "Surcusal ipesa" (informativo).
    sucursal: buscar('surcusal', 'sucursal'),
    transporte: buscar('transporte'),
  };
  // Si a la columna de fechas le borraron el encabezado, es la que está sin
  // nombre justo antes de "Hora" (o la A, si es la que quedó vacía).
  if (cols.fecha < 0) {
    const sinNombre = (i) => i >= 0 && normalizar(encabezado[i]) === '';
    if (cols.hora > 0 && sinNombre(cols.hora - 1)) cols.fecha = cols.hora - 1;
    else if (sinNombre(0) && cols.guia !== 0) cols.fecha = 0;
  }
  if (cols.fecha < 0 || cols.guia < 0) {
    throw new Error(
      `La hoja ${hoja} no tiene las columnas "Fecha" y "Nro de guia" en la fila 1 `
      + `de la pestaña "${pestana}".`,
    );
  }
  return cols;
}

// Perú está en UTC-5 todo el año.
const DESFASE_PERU_MS = 5 * 60 * 60 * 1000;
const DIA_MS = 24 * 60 * 60 * 1000;
// Las fechas de Sheets (SERIAL_NUMBER) cuentan días desde el 30/12/1899.
const SERIAL_EPOCA_MS = Date.UTC(1899, 11, 30);

/**
 * Una fecha de la hoja como serial de Sheets (días desde el 30/12/1899, con
 * la hora como fracción). Acepta el número que da Sheets o un texto como
 * "10/12/2026", "10/12/2026 14:35" o "2026-12-10 14:35:00". null si no es
 * una fecha.
 */
function serialDe(valor) {
  if (typeof valor === 'number') return Number.isFinite(valor) ? valor : null;
  const t = String(valor ?? '').trim();
  if (!t) return null;
  let m = /^(\d{1,2})[/.-](\d{1,2})[/.-](\d{2,4})(?:[ T,]+(\d{1,2}):(\d{2})(?::(\d{2}))?)?/.exec(t);
  let anio;
  let mes;
  let dia;
  if (m) {
    [dia, mes, anio] = [+m[1], +m[2], +m[3]];
    if (anio < 100) anio += 2000;
  } else {
    m = /^(\d{4})-(\d{1,2})-(\d{1,2})(?:[ T]+(\d{1,2}):(\d{2})(?::(\d{2}))?)?/.exec(t);
    if (!m) return null;
    [anio, mes, dia] = [+m[1], +m[2], +m[3]];
  }
  if (mes < 1 || mes > 12 || dia < 1 || dia > 31) return null;
  const horas = (+(m[4] || 0)) / 24 + (+(m[5] || 0)) / 1440 + (+(m[6] || 0)) / 86400;
  return (Date.UTC(anio, mes - 1, dia) - SERIAL_EPOCA_MS) / DIA_MS + horas;
}

/** Fecha (y hora) de la hoja, en hora de Perú → instante en ms (UTC). */
function instanteDe(fecha, hora) {
  const serial = serialDe(fecha);
  if (serial === null) return null;
  const dia = Math.floor(serial);
  const horaSerial = hora === null || hora === undefined || hora === '' ? null : serialDe(hora)
    ?? (/^\d{1,2}:\d{2}/.test(String(hora).trim()) ? serialDe(`01/01/2000 ${String(hora).trim()}`) : null);
  const fraccion = horaSerial !== null ? horaSerial % 1 : serial % 1;
  return SERIAL_EPOCA_MS + Math.round((dia + fraccion) * DIA_MS) + DESFASE_PERU_MS;
}

/** Un número de la hoja como texto: 4900107659 → "4900107659". */
function textoDe(valor) {
  if (valor === null || valor === undefined) return '';
  if (typeof valor === 'number') return Number.isInteger(valor) ? String(valor) : String(valor);
  return String(valor).trim();
}

/**
 * Las filas leídas → despachos { numero_guia, cliente, fecha, numero_pedido,
 * numero_entrega, sucursal, transporte }.
 */
function filasADespachos(filas, cols, origen = 'ate') {
  const lista = [];
  for (const f of filas) {
    const numero = textoDe(f[cols.guia]);
    const t = instanteDe(f[cols.fecha], cols.hora >= 0 ? f[cols.hora] : null);
    if (!numero || t === null) continue;
    lista.push({
      numero_guia: numero,
      cliente: cols.cliente >= 0 ? textoDe(f[cols.cliente]) : '',
      fecha: new Date(t).toISOString(),
      numero_pedido: cols.pedido >= 0 ? textoDe(f[cols.pedido]) : '',
      numero_entrega: cols.entrega >= 0 ? textoDe(f[cols.entrega]) : '',
      sucursal: cols.sucursal >= 0 ? textoDe(f[cols.sucursal]) : '',
      transporte: cols.transporte >= 0 ? textoDe(f[cols.transporte]) : '',
      origen,
    });
  }
  return lista;
}

/** El día (serial de Sheets) de un instante, en hora de Perú. */
function serialDeDia(ms) {
  return Math.floor((ms - DESFASE_PERU_MS - SERIAL_EPOCA_MS) / DIA_MS);
}

/**
 * Posiciones de la primera y la última fila cuyo día cae en [desde, hasta),
 * a partir de la columna de fechas (serial). null si ninguna.
 */
function filasDelRango(seriales, desdeMs, hastaMs) {
  const desde = Number.isFinite(desdeMs) ? serialDeDia(desdeMs) : -Infinity;
  // `hasta` es exclusivo: el día de un instante justo a medianoche no entra.
  const hasta = Number.isFinite(hastaMs) ? serialDeDia(hastaMs - 1) : Infinity;
  let primera = -1;
  let ultima = -1;
  seriales.forEach((valor, i) => {
    const s = serialDe(valor);
    if (s === null) return;
    const dia = Math.floor(s);
    if (dia < desde || dia > hasta) return;
    if (primera === -1) primera = i;
    ultima = i;
  });
  return primera === -1 ? null : { primera, ultima };
}

const claveGuia = (numero) => String(numero).replace(/\s+/g, '').toUpperCase();

/**
 * Empresas de transporte cuyas guías salen siempre, aunque la guía también
 * esté en la base de la app (la app las une en una sola tarjeta).
 */
const TRANSPORTES_SIEMPRE = new Set(['toscano', 'log', 'aval', 'amazon']);

const siempreSale = (d) => TRANSPORTES_SIEMPRE.has(normalizar(d.transporte));

/**
 * Los despachos en [desde, hasta) que NO están en la base de la app
 * (`numerosEnApp`: los números de guía de la app), más los de Toscano, Log,
 * Aval y Amazon aunque estén. Una guía repetida en la hoja sale una vez.
 */
function despachosNuevos(despachos, numerosEnApp, desdeMs, hastaMs, { todos = false } = {}) {
  const enApp = new Set([...numerosEnApp].map(claveGuia));
  const vistos = new Set();
  return despachos
    .filter((d) => {
      const t = Date.parse(d.fecha);
      if (Number.isFinite(desdeMs) && t < desdeMs) return false;
      if (Number.isFinite(hastaMs) && t >= hastaMs) return false;
      const clave = claveGuia(d.numero_guia);
      if (vistos.has(clave)) return false;
      if (!todos && enApp.has(clave) && !siempreSale(d)) return false;
      vistos.add(clave);
      return true;
    })
    .sort((a, b) => b.fecha.localeCompare(a.fecha));
}

module.exports = {
  DESPACHOS_PESTANA,
  FUENTES_DESPACHOS,
  fuenteDespachos,
  serialDe,
  despachosSheetId,
  columnasDespachos,
  filasADespachos,
  filasDelRango,
  despachosNuevos,
  claveGuia,
  instanteDe,
};
