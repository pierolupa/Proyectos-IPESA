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
  // "Traslado proveedor" (ver transporteCarga.js): lo que cada almacén manda
  // con un transporte de fuera. Es una pestaña de la propia base, aparte de
  // la de guías para que esa no pese más, y aquí sí escribe la app. El
  // almacén va en cada fila.
  Object.freeze({
    id: 'traslado',
    nombre: 'Traslado proveedor',
    almacen: '',
    sheetId: () => process.env.SHEET_ID,
    pestana: 'Traslados',
    propia: true,
    todos: true,
  }),
]);

/** Las columnas de la pestaña "Traslados", en orden. */
const COLUMNAS_TRASLADO = Object.freeze([
  'Fecha', 'Hora', 'Guía', 'Cliente', 'RUC', 'Partida', 'Destino', 'Pedido', 'Entrega',
  'Bultos', 'Peso (kg)', 'Transporte', 'Almacén', 'Hoja', 'Consolidado', 'Sucursal IPESA', 'Reescaneo',
  'Latitud', 'Longitud', 'Escaneo', 'Volumen (m3)',
  'Flete desde', 'Flete hasta', 'Flete (S/)',
]);

/** Lo que va en bultos, peso, volumen y flete de una guía de un consolidado (el total está en "Consolidados"). */
const EN_CONSOLIDADO = 'Conso';

const fuenteDespachos = (id) => FUENTES_DESPACHOS.find((f) => f.id === id) || FUENTES_DESPACHOS[0];

/** El almacén del que salió un despacho. */
const almacenDeDespacho = (d) => d.almacen || fuenteDespachos(d.origen).almacen;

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

/** Las de "Traslados": las de siempre y además bultos, peso, volumen, destino y almacén. */
function columnasTraslados(encabezado) {
  const { nombre, pestana } = fuenteDespachos('traslado');
  const buscar = (n) => encabezado.findIndex((h) => normalizar(h).startsWith(n));
  return {
    ...columnasDespachos(encabezado, nombre, pestana),
    bultos: buscar('bultos'),
    peso: buscar('peso'),
    volumen: buscar('volumen'),
    fleteDesde: buscar('flete desde'),
    fleteHasta: buscar('flete hasta'),
    flete: buscar('flete (s/)'),
    destino: buscar('destino'),
    almacen: buscar('almacen'),
    consolidado: buscar('consolidado'),
    hoja: buscar('hoja'),
    escaneo: buscar('escaneo'),
    reescaneo: buscar('reescaneo'),
  };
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
 * Un peso o una cantidad de bultos: 0.3, "0,3", "12 kg", "1,200" (mil
 * doscientos). null si no es un número mayor que cero.
 */
function medida(valor) {
  if (typeof valor === 'number') return Number.isFinite(valor) && valor > 0 ? valor : null;
  let t = String(valor ?? '').trim().toLowerCase().replace(/\s*(kgs?|kilos?|bultos?|m3|m³)\.?$/, '');
  t = /^[1-9]\d{0,2}(,\d{3})+(\.\d+)?$/.test(t) ? t.replace(/,/g, '') : t.replace(',', '.');
  if (!/^(\d+(\.\d+)?|\.\d+)$/.test(t)) return null;
  const n = Number(t);
  return n > 0 ? n : null;
}

const MAX_BULTOS = 9999;
const MAX_PESO_KG = 99999;
const MAX_VOLUMEN = 99999;

/** Los bultos: un entero; null si no se sabe. */
function bultosDe(valor) {
  const n = medida(valor);
  return n !== null && Number.isInteger(n) && n <= MAX_BULTOS ? n : null;
}

/** El peso en kg, hasta con 3 decimales; null si no se sabe. */
function pesoDe(valor) {
  const n = medida(valor);
  return n !== null && n <= MAX_PESO_KG ? Math.round(n * 1000) / 1000 || null : null;
}

/** El volumen en m³, hasta con 3 decimales ("1,200" es 1.2); null si no se sabe. */
function volumenDe(valor) {
  const n = medida(typeof valor === 'string' ? valor.replace(',', '.') : valor);
  return n !== null && n <= MAX_VOLUMEN ? Math.round(n * 1000) / 1000 || null : null;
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
      ...(origen === 'traslado' && {
        bultos: cols.bultos >= 0 ? medida(f[cols.bultos]) : null,
        peso: cols.peso >= 0 ? medida(f[cols.peso]) : null,
        volumen: cols.volumen >= 0 ? volumenDe(f[cols.volumen]) : null,
        flete_desde: cols.fleteDesde >= 0 ? textoDe(f[cols.fleteDesde]) : '',
        flete_hasta: cols.fleteHasta >= 0 ? textoDe(f[cols.fleteHasta]) : '',
        flete: cols.flete >= 0 ? medida(f[cols.flete]) : null,
        destino: cols.destino >= 0 ? textoDe(f[cols.destino]) : '',
        almacen: cols.almacen >= 0 ? textoDe(f[cols.almacen]) : '',
        consolidado: cols.consolidado >= 0 ? textoDe(f[cols.consolidado]) : '',
        hoja: cols.hoja >= 0 ? textoDe(f[cols.hoja]) : '',
        reescaneo: cols.reescaneo >= 0 ? textoDe(f[cols.reescaneo]) : '',
        // Una fila agregada a mano no trae código de escaneo.
        escaneo: (cols.escaneo >= 0 && textoDe(f[cols.escaneo])) || `${claveGuia(numero)}@${t}`,
      }),
    });
  }
  return lista;
}

/** Un instante en hora de Perú: { dia: "24/12/2026", hora: "10:05:09", iso: "2026-12-24" }. */
function partesPeru(fecha) {
  const peru = new Date(Date.parse(fecha) - DESFASE_PERU_MS).toISOString();
  const iso = peru.slice(0, 10);
  return { iso, dia: iso.split('-').reverse().join('/'), hora: peru.slice(11, 19) };
}

/** Los tres tramos "DISTRITO - PROVINCIA - DEPARTAMENTO" del final de una dirección, o null. */
function ubigeoDe(direccion) {
  const m = /([^,-]+?)\s+-\s+([^,-]+?)\s+-\s+([^,-]+)$/.exec(String(direccion ?? '').trim());
  if (!m || /[:.#]|\b(MZ|LT|LOTE|NRO|KM|INT)\b/i.test(m[1])) return null;
  return [m[1], m[2], m[3]].map((x) => x.replace(/\s+/g, ' ').trim());
}

const distritoDe = (direccion) => ubigeoDe(direccion)?.[0] || '';

/** Solo si la guía va a una sucursal de IPESA: a cuál ("SANTA ANITA - LIMA - LIMA"). */
const sucursalIpesa = (cliente, destino) =>
  (/^\s*ipesa\b/i.test(cliente) && ubigeoDe(destino)?.join(' - ')) || '';

/** La fila de un traslado, en el orden de COLUMNAS_TRASLADO. */
function filaDeTraslado(t) {
  const { dia, hora } = partesPeru(t.fecha);
  return [
    dia, hora, t.numero_guia, t.cliente, t.ruc, t.partida, t.destino, t.numero_pedido,
    t.numero_entrega, t.consolidado ? EN_CONSOLIDADO : t.bultos, t.consolidado ? EN_CONSOLIDADO : t.peso,
    t.transporte, t.almacen, t.hoja, t.consolidado || '', sucursalIpesa(t.cliente, t.destino),
    // Latitud y Longitud: ya no se pide el GPS, quedan vacías.
    t.reescaneo || '', '', '', t.escaneo, t.consolidado ? EN_CONSOLIDADO : t.volumen,
    t.flete_desde || '', t.flete_hasta || '', t.consolidado ? EN_CONSOLIDADO : t.flete,
  ];
}

/**
 * Los despachos sin los que un mismo almacén anotó también en su hoja
 * externa: si ese día ya está como traslado, sale solo el traslado.
 */
function sinRepetirTraslados(despachos) {
  const dia = (d) => serialDeDia(Date.parse(d.fecha));
  const claveDe = (d) => [claveGuia(d.numero_guia), dia(d), normalizar(almacenDeDespacho(d))].join('|');
  const traslados = new Set(despachos.filter((d) => d.origen === 'traslado').map(claveDe));
  return despachos.filter((d) => d.origen === 'traslado' || !traslados.has(claveDe(d)));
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
  COLUMNAS_TRASLADO,
  almacenDeDespacho,
  columnasDespachos,
  columnasTraslados,
  filaDeTraslado,
  partesPeru,
  distritoDe,
  sucursalIpesa,
  sinRepetirTraslados,
  bultosDe,
  pesoDe,
  volumenDe,
  filasADespachos,
  filasDelRango,
  despachosNuevos,
  claveGuia,
  instanteDe,
};
