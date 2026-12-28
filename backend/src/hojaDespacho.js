/**
 * Hojas de despacho y consolidados de "Traslado proveedor" (lógica pura, sin
 * llamar a Google). Cada guía escaneada es una fila de "Traslados" y va en
 * una hoja de despacho ("Despachos"): la crea el primer envío, y después se le
 * pueden agregar más guías ese mismo día. Varias guías se pueden unir en un
 * consolidado, con un solo peso, bultos y volumen ("Consolidados"), que en la hoja es
 * una sola fila.
 */
const {
  instanteDe, claveGuia, distritoDe, sucursalIpesa, partesPeru,
} = require('./despachos');

const COLUMNAS_CONSOLIDADO = Object.freeze([
  'Código', 'Fecha', 'Hora', 'Guías', 'Cliente', 'RUC', 'Partida', 'Destino', 'Pedidos',
  'Entregas', 'Bultos', 'Peso (kg)', 'Transporte', 'Almacén', 'Id', 'Volumen (m3)',
  'Flete desde', 'Flete hasta', 'Flete (S/)',
]);
const COLUMNAS_HOJA = Object.freeze([
  'Código', 'Fecha', 'Hora', 'Transporte', 'Almacén', 'Guías', 'Cant. guías', 'Bultos', 'Peso (kg)',
  'Estado', 'Id', 'Volumen (m3)', 'Flete (S/)',
]);
const COL_ESTADO_HOJA = COLUMNAS_HOJA.indexOf('Estado');

const texto = (v) => String(v ?? '').trim();
const unir = (lista) => lista.filter(Boolean).join(' / ');
const separar = (v) => texto(v).split(/\s*\/\s*/).filter(Boolean);
const numeroONulo = (v) => (Number(v) > 0 ? Number(v) : null);

/**
 * El código de la fila [i] ("CONS-0007"): sigue al mayor de las de arriba.
 * Las de arriba que aún no lo tienen (otra persona guardando en ese momento)
 * cuentan: cada una calcula lo mismo y ninguna se repite.
 */
function codigoDeFila(filas, i, prefijo) {
  let n = 0;
  for (let j = 0; j <= i; j += 1) {
    const suyo = j < i ? Number(/(\d+)\s*$/.exec(texto(filas[j]?.[0]))?.[1]) : NaN;
    n = Number.isFinite(suyo) ? Math.max(n, suyo) : n + 1;
  }
  return `${prefijo}-${String(n).padStart(4, '0')}`;
}

/** La fila de un consolidado (el código se pone después). */
function filaDeConsolidado({ id, bultos, peso, volumen, flete }, traslados) {
  const [t] = traslados;
  const { dia, hora } = partesPeru(t.fecha);
  return [
    '', dia, hora, unir(traslados.map((x) => x.numero_guia)), t.cliente, t.ruc, t.partida, t.destino,
    unir(traslados.map((x) => x.numero_pedido)), unir(traslados.map((x) => x.numero_entrega)),
    bultos, peso, t.transporte, t.almacen, id, volumen,
    t.flete_desde || '', t.flete_hasta || '', flete,
  ];
}

const leerConsolidado = (f) => ({
  codigo: texto(f[0]),
  guias: separar(f[3]),
  bultos: numeroONulo(f[10]),
  peso: numeroONulo(f[11]),
  volumen: numeroONulo(f[COLUMNAS_CONSOLIDADO.indexOf('Volumen (m3)')]),
  flete: numeroONulo(f[COLUMNAS_CONSOLIDADO.indexOf('Flete (S/)')]),
});

/**
 * La fila de una hoja de despacho (el código se pone después). La fecha y la
 * hora son las de la última guía que entró.
 */
function filaDeHoja({ id, fecha, transporte, almacen }, filas = []) {
  const { dia, hora } = partesPeru(fecha);
  const t = totales(filas);
  return [
    '', dia, hora, transporte, almacen, unir(filas.map((f) => (f.codigo ? `${f.codigo}: ${f.texto}` : f.texto))),
    t.guias, t.bultos, t.peso, '', id, t.volumen || '', t.flete || '',
  ];
}

const leerHoja = (f) => {
  const cuando = instanteDe(f[1], f[2]);
  return {
    codigo: texto(f[0]),
    fecha: cuando === null ? '' : new Date(cuando).toISOString(),
    dia: cuando === null ? '' : partesPeru(new Date(cuando).toISOString()).iso,
    transporte: texto(f[3]),
    almacen: texto(f[4]),
    estado: texto(f[COL_ESTADO_HOJA]),
    id: texto(f[COLUMNAS_HOJA.indexOf('Id')]),
  };
};

const vigente = (hoja) => hoja.estado === '';

/** "T028-139101 - 139094": las que siguen con la misma serie van solo con el número. */
function guiasEnCorto(numeros) {
  const serie = (n) => n?.split('-')[0];
  return numeros.map((n, i) => (i > 0 && serie(n) === serie(numeros[i - 1]) ? n.slice(n.indexOf('-') + 1) : n))
    .join(' - ');
}

const normal = (t) => texto(t).normalize('NFD').replace(/[\u0300-\u036f]/g, '').toUpperCase();

/**
 * Los traslados como filas de la hoja: una por guía y una sola por
 * consolidado (sus medidas y su flete son los del lote), en orden de escaneo.
 */
function filasDeHoja(traslados) {
  const grupos = new Map();
  for (const t of [...traslados].sort((a, b) => a.fecha.localeCompare(b.fecha))) {
    const clave = t.consolidado || t.escaneo;
    if (grupos.has(clave)) grupos.get(clave).push(t);
    else grupos.set(clave, [t]);
  }
  return [...grupos.values()].map((grupo) => {
    const [t] = grupo;
    const distrito = distritoDe(t.destino);
    // Entre sucursales el cliente es siempre IPESA: lo que importa es a cuál va.
    const sucursal = sucursalIpesa(t.cliente, t.destino);
    const cliente = sucursal ? `IPESA → ${sucursal}` : t.cliente;
    return {
      codigo: t.consolidado || '',
      cliente,
      distrito: normal(cliente).includes(normal(distrito)) ? '' : distrito,
      guias: grupo.map((x) => x.numero_guia),
      texto: guiasEnCorto(grupo.map((x) => x.numero_guia)),
      bultos: t.bultos,
      peso: t.peso,
      volumen: t.volumen ?? null,
      flete_desde: t.flete_desde || '',
      flete_hasta: t.flete_hasta || '',
      flete: t.flete ?? null,
    };
  });
}

function totales(filas) {
  const suma = (campo) => filas.reduce((n, f) => n + (f[campo] || 0), 0);
  return {
    guias: filas.reduce((n, f) => n + f.guias.length, 0),
    bultos: suma('bultos'),
    peso: Math.round(suma('peso') * 100) / 100,
    volumen: Math.round(suma('volumen') * 1000) / 1000,
    flete: Math.round(suma('flete') * 100) / 100,
  };
}

/** Una hoja con sus guías, como la ve la app: la fecha es la de la última que entró. */
function hojaConFilas({ id, codigo, fecha, dia, transporte, almacen }, traslados) {
  const suyos = traslados.filter((t) => t.hoja === codigo);
  return {
    id,
    codigo,
    dia,
    transporte,
    almacen,
    fecha: suyos.reduce((ultima, t) => (t.fecha > ultima ? t.fecha : ultima), '') || fecha,
    filas: filasDeHoja(suyos),
  };
}

/**
 * A cada traslado, lo de su consolidado (peso, bultos, volumen y flete del lote y cuántas
 * guías lleva). Los de una hoja anulada no salieron: se quitan.
 */
function completarTraslados(traslados, consolidados, hojas) {
  const lotes = new Map(consolidados.filter((c) => c.codigo).map((c) => [c.codigo, c]));
  const anuladas = new Set(hojas.filter((h) => h.codigo && !vigente(h)).map((h) => h.codigo));
  return traslados.filter((t) => !anuladas.has(t.hoja)).map((t) => {
    if (!t.consolidado) return t;
    const lote = lotes.get(t.consolidado);
    return {
      ...t,
      bultos: lote?.bultos ?? null,
      peso: lote?.peso ?? null,
      volumen: lote?.volumen ?? null,
      flete: lote?.flete ?? null,
      guias_lote: lote?.guias.length ?? null,
    };
  });
}

/** Lo que se anota en un reescaneo y el aviso para quien escanea; null si es la primera vez. */
function reescaneo(numero, traslados) {
  const antes = traslados.filter((t) => claveGuia(t.numero_guia) === claveGuia(numero))
    .sort((a, b) => a.fecha.localeCompare(b.fecha));
  if (antes.length === 0) return null;
  const ultimo = antes[antes.length - 1];
  const { dia, hora } = partesPeru(ultimo.fecha);
  const veces = antes.length === 1 ? '1 vez' : `${antes.length} veces`;
  return {
    nota: `Escaneo #${antes.length + 1} · anterior: ${dia} ${hora} (${ultimo.almacen})`,
    aviso: `La guía ${numero} ya se había escaneado ${veces} (última: ${dia} ${hora.slice(0, 5)} por `
      + `${ultimo.almacen}). Se registró DE NUEVO.`,
  };
}

module.exports = {
  COLUMNAS_CONSOLIDADO,
  COLUMNAS_HOJA,
  COL_ESTADO_HOJA,
  codigoDeFila,
  filaDeConsolidado,
  leerConsolidado,
  filaDeHoja,
  leerHoja,
  vigente,
  guiasEnCorto,
  filasDeHoja,
  totales,
  hojaConFilas,
  completarTraslados,
  reescaneo,
};
