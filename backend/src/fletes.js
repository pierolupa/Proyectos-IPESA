/**
 * Tarifario de fletes (lógica pura, sin llamar a Google). Está en la pestaña
 * "Fletes" de la base, una fila por ruta de cada transporte, y se edita a
 * mano. Aquí cada fila se convierte en una sola forma para que la app
 * calcule (ver app/lib/models/flete.dart):
 *
 * { origen, destino, servicio, base, minimo, tramos }
 *
 * - `tramos`: { hasta | menosDe, fijo | porKg, porBulto }. El primero en el que
 *   cae el peso cobrado; sin precio en ese tramo no hay tarifa.
 * - `fijo`: ese es el flete (con `porBulto`, por cada bulto).
 * - `porKg`: peso × tarifa + base, y nunca menos que el mínimo.
 * - `base`: [{ hasta, monto }] según el peso; el último va sin `hasta`.
 *
 * Cómo cobra cada uno se sabe por las columnas que tiene llenas, no por el
 * nombre: un transporte nuevo solo se agrega en la hoja.
 */
const COLUMNAS_FLETE = Object.freeze([
  'Transporte', 'Origen', 'Destino', 'Tipo de servicio', 'Tarifa por kg',
  '1 a 15 kg (fijo por bulto)', '16 a 299 kg (por kg)', '300 kg a más (por kg)',
  'Hasta 1000 kg (por kg)', '1000 a 2000 kg (por kg)', '2000 kg a más (por kg)',
  '1 a 5 kg (fijo)', '5 a 999 kg (por kg)', '1000 kg a más (por kg)',
  'Aéreo 1 a 7 kg (fijo)', 'Aéreo 7 a 300 kg (por kg)',
  'Tarifa base', 'Tarifa mínima', 'Días', 'Revisar',
]);

/** Las de "Transportes": los kilos que cobra cada uno por 1 m³. */
const COLUMNAS_TRANSPORTE = Object.freeze(['nombre', 'Kg por m³ (terrestre)', 'Kg por m³ (aéreo)']);

const texto = (v) => String(v ?? '').replace(/\s+/g, ' ').trim();
const clave = (v) => texto(v).normalize('NFD').replace(/[\u0300-\u036f.]/g, '').toLowerCase();

/** Un precio: 1.2, "S/ 1,20"; null si está vacío, es 0 o no es un número. */
function precio(valor) {
  const n = typeof valor === 'number'
    ? valor
    : Number(texto(valor).replace(/^s\/\.?\s*/i, '').replace(',', '.') || NaN);
  return Number.isFinite(n) && n > 0 ? n : null;
}

/** "7.2", o por peso: "30 hasta 15 kg / 60 hasta 210 kg / 200 más". */
function leerBase(valor) {
  const unico = precio(valor);
  if (unico !== null) return [{ monto: unico }];
  return texto(valor).split('/').flatMap((parte) => {
    const [monto, hasta] = (parte.match(/\d+(?:[.,]\d+)?/g) || []).map((n) => Number(n.replace(',', '.')));
    if (monto === undefined) return [];
    return [{ monto, ...(hasta !== undefined && { hasta }) }];
  });
}

function tramosDe(p) {
  const hay = (...nombres) => nombres.some((n) => p[n] !== null);
  if (hay('kg15', 'kg16', 'kg300')) {
    return [
      { hasta: 15, fijo: p.kg15, porBulto: true },
      { menosDe: 300, porKg: p.kg16 },
      { porKg: p.kg300 },
    ];
  }
  if (hay('hasta1000', 'hasta2000', 'mas2000')) {
    return [
      { hasta: 1000, porKg: p.hasta1000 }, { hasta: 2000, porKg: p.hasta2000 }, { porKg: p.mas2000 },
    ];
  }
  if (hay('kg5', 'kg999', 'kg1000')) {
    return [{ hasta: 5, fijo: p.kg5 }, { menosDe: 1000, porKg: p.kg999 }, { porKg: p.kg1000 }];
  }
  if (hay('aereo7', 'aereo300')) return [{ hasta: 7, fijo: p.aereo7 }, { hasta: 300, porKg: p.aereo300 }];
  return p.kg === null ? [] : [{ porKg: p.kg }];
}

// En el orden de COLUMNAS_FLETE, desde "Tarifa por kg".
const PRECIOS = [
  'kg', 'kg15', 'kg16', 'kg300', 'hasta1000', 'hasta2000', 'mas2000', 'kg5', 'kg999', 'kg1000', 'aereo7', 'aereo300',
];

/**
 * Las filas de la pestaña (con la de encabezados) → las rutas. Las columnas
 * se buscan por su nombre: se pueden mover o agregar otras.
 */
function leerFletes([encabezado = [], ...filas]) {
  const titulos = encabezado.map(clave);
  const cols = COLUMNAS_FLETE.map((c) => titulos.indexOf(clave(c)));
  const faltan = COLUMNAS_FLETE.slice(0, 3).filter((_, i) => cols[i] < 0);
  if (faltan.length > 0) throw new Error(`A la pestaña "Fletes" le falta la columna ${faltan.join(', ')}.`);
  const de = (f, nombre) => f[cols[COLUMNAS_FLETE.indexOf(nombre)]];
  return filas.flatMap((f) => {
    const [transporte, origen, destino, servicio] = COLUMNAS_FLETE.slice(0, 4).map((c) => texto(de(f, c)));
    if (!transporte || !origen || !destino) return [];
    const p = Object.fromEntries(PRECIOS.map((n, i) => [n, precio(de(f, COLUMNAS_FLETE[4 + i]))]));
    const fijo = p.kg15 ?? p.kg5 ?? p.aereo7;
    return [{
      transporte,
      origen,
      destino,
      servicio: servicio || 'Terrestre',
      tramos: tramosDe(p),
      base: leerBase(de(f, 'Tarifa base')),
      // Pesar más no puede costar menos que la tarifa fija.
      minimo: Math.max(precio(de(f, 'Tarifa mínima')) ?? 0, fijo ?? 0),
    }];
  });
}

/** Las filas de "Transportes" → { nombre, terrestre, aereo }: los kg por m³ (null: el volumen no cuenta). */
const leerTransportes = (filas) => filas
  .map((f) => ({ nombre: texto(f[0]), terrestre: precio(f[1]), aereo: precio(f[2]) }))
  .filter((t) => t.nombre);

/**
 * Los que cobran por el mayor entre el peso y el volumen tal como están
 * anotados, sin convertir: 0.4 de peso y 20 de volumen se cobran como 20. Es
 * la fórmula del tarifario original: MAX(PESO, VOLUMEN).
 */
const COBRAN_EL_MAYOR = new Set(['log', 'toscano']);

/**
 * Las rutas de un transporte y cuántos kilos cobra por cada unidad de volumen
 * (1: el volumen se compara directo con el peso).
 */
function tarifarioDe(transporte, fletes, transportes) {
  const suyo = (nombre) => clave(nombre) === clave(transporte);
  const { terrestre, aereo } = transportes.find((t) => suyo(t.nombre)) || {};
  const directo = COBRAN_EL_MAYOR.has(clave(transporte)) ? 1 : null;
  return {
    kg_por_m3: { terrestre: terrestre ?? directo, aereo: aereo ?? directo },
    rutas: fletes.filter((r) => suyo(r.transporte)).map(({ transporte: _, ...ruta }) => ruta),
  };
}

const MAX_FLETE = 999999;

/** Lo que mandó la app del flete: { flete_desde, flete_hasta, flete }. */
function fleteDe(datos) {
  const ciudad = (v) => texto(v).slice(0, 60);
  const monto = precio(datos?.monto);
  return {
    flete_desde: ciudad(datos?.desde),
    flete_hasta: ciudad(datos?.hasta),
    flete: monto !== null && monto <= MAX_FLETE ? Math.round(monto * 100) / 100 : null,
  };
}

module.exports = {
  COLUMNAS_FLETE, COLUMNAS_TRANSPORTE, leerFletes, leerTransportes, tarifarioDe, fleteDe, precio,
};
