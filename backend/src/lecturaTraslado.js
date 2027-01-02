/**
 * Lectura de las guías de "Traslado proveedor" con IA: los datos de la guía y
 * el peso, los bultos y el volumen anotados a mano. Son las reglas del sistema anterior
 * ("Registro de Guías"): dos lecturas a la vez (la segunda relee solo el
 * número) y, después, validaciones fijas. Ante la duda, el dato queda vacío o
 * se pide repetir la foto: nunca se guarda uno equivocado.
 */
const { getClient, MODELO, RUC_IPESA, jsonDeLaIA, claveGuia } = require('./ocrAgente');
const { bultosDe, pesoDe, volumenDe } = require('./despachos');

// Los dos pedidos del sistema anterior, tal cual (el volumen, con la "V").
const PROMPT_EXTRACCION = `Eres un extractor de datos de Guías de Remisión Electrónicas peruanas (formato SUNAT).
REGLA CRÍTICA: NUNCA inventes ni completes datos que no se lean con total claridad en la imagen. Ante cualquier duda, devuelve cadena vacía. Es preferible un campo vacío a un dato incorrecto.
ORIENTACIÓN: la imagen puede llegar rotada 180° (boca abajo) o girada 90°, especialmente si viene de un escáner o fax. ANTES de leer cualquier campo, identifica la orientación correcta usando el encabezado "GUÍA DE REMISIÓN ELECTRÓNICA" y el logo "IPESA" como referencia, y lee el documento mentalmente ya orientado. Nunca transcribas texto tal como aparece en pantalla si está invertido: primero reorienta, luego lee.
PRIORIDAD ABSOLUTA — nro_guia: este es el dato más crítico del documento. Está en el recuadro superior derecho, bajo "GUÍA DE REMISIÓN ELECTRÓNICA". Léelo con este ritual: (a) identifica la serie de 4 caracteres antes del guion (T001, T028, T101, etc.); (b) lee cada dígito del correlativo, UNO por UNO, de izquierda a derecha; (c) cuenta los dígitos que leíste; (d) revisa mentalmente si cada uno lo tienes 100% seguro. Se imprime en fuente de matriz de puntos que confunde 8/6, 8/9, 9/6, 2/0, 5/6, 1/7 con facilidad. Si CUALQUIER carácter te genera duda tras la revisión, devuelve cadena vacía — es infinitamente peor guardar un número equivocado que dejarlo pendiente de corrección manual.
CEROS A LA IZQUIERDA (MUY IMPORTANTE): en la sección "Datos adicionales" estos números vienen impresos CON ceros de relleno al inicio, por ejemplo "Pedido:0188169878" y "Entrega:0080213036". Debes IGNORAR esos ceros iniciales y reportar el número sin ellos: "0188169878" → "188169878", "0080213036" → "80213036". Las reglas de longitud y prefijo que siguen se aplican DESPUÉS de quitar los ceros iniciales, nunca sobre el texto impreso tal cual. Nunca devuelvas el campo vacío solo porque el texto impreso tenga ceros delante — quítalos y reporta el número.
PATRONES DE AUTOVERIFICACIÓN (úsalos como pista para detectar una mala lectura, no los inventes si no calzan). Aplican al número YA SIN ceros a la izquierda:
  · "entrega" tiene 8 dígitos y arranca con 80, 81 o 72.
  · "pedido" tiene 9 dígitos si empieza con 18, o 10 dígitos si empieza con 49. Un pedido nunca tiene 10 dígitos empezando con 18 — si te sale "3188171675" o similar (10 dígitos empezando con algo distinto a 49, pero cuyos dígitos 2-3 son "18"), casi seguro estás leyendo un dígito fantasma al inicio: relee el borde izquierdo del número con cuidado.
  · Los dos campos están CORRELACIONADOS: si el pedido empieza con 18, la entrega arranca con 80; si el pedido empieza con 49, la entrega arranca con 81.
Antes de dar tu respuesta final: quita los ceros iniciales, cuenta los dígitos, verifica el prefijo y el emparejamiento cruzado. Si algo no calza, es señal de que confundiste un dígito — vuelve a leer ESE número dígito por dígito. Este proceso es una ayuda de lectura, NO una excusa para devolver vacío: si el número se lee con claridad en la imagen, repórtalo aunque no calce perfecto con los patrones. Solo devuelve vacío cuando realmente no puedas leer los caracteres.
Analiza la imagen y devuelve SOLO un objeto JSON válido, sin markdown ni texto adicional, con esta estructura exacta:
{
  "nro_guia": "serie y correlativo, ej. T001-89376. Recuadro superior derecho bajo GUÍA DE REMISIÓN ELECTRÓNICA (ya reorientado si la imagen estaba rotada). Si no se lee con total claridad cada carácter, cadena vacía.",
  "cliente": "razón social del DESTINATARIO (campo Señor(es) en Datos del Destinatario). NO uses IPESA S.A.C., que es el remitente.",
  "ruc": "RUC del DESTINATARIO (11 dígitos, en Datos del Destinatario). NO el RUC del remitente IPESA (20101639275).",
  "punto_partida": "dirección completa del Punto de Partida tal como aparece",
  "punto_llegada": "dirección completa del Punto de Llegada tal como aparece",
  "pedido": "número que sigue a Pedido: en la sección Datos adicionales / Documentos. Viene con ceros de relleno al inicio (ej. 'Pedido:0188169878'): quítalos y devuelve solo 188169878. Solo dígitos. Si no existe o realmente no se lee, cadena vacía.",
  "entrega": "número que sigue a Entrega: en la sección Datos adicionales / Documentos. Viene con ceros de relleno al inicio (ej. 'Entrega:0080213036'): quítalos y devuelve solo 80213036. Solo dígitos. Si no existe o realmente no se lee, cadena vacía.",
  "peso": "SOLO la anotación ESCRITA A MANO tipo P=25Kg (número en kg). NO el Peso Bruto impreso. Si no hay o no se lee, cadena vacía.",
  "bultos": "SOLO la anotación ESCRITA A MANO tipo B=1 (entero). NO el Nro. de Bultos impreso. Si no hay o no se lee, cadena vacía.",
  "volumen": "SOLO la anotación ESCRITA A MANO tipo V=1.5 o V=0.08 (metros cúbicos, puede tener decimales con punto o coma). NO confundir con la P del peso ni con la B de bultos. Si no hay o no se lee, cadena vacía.",
  "confianza": "número entero 0-100: qué tan legible es el NÚMERO DE GUÍA en esta imagen. 100 = cada carácter perfectamente nítido; 50 = parcialmente legible; 0 = ilegible o borroso. Si la imagen está rotada, borrosa, movida, o cualquier dígito del número de guía generó duda durante la doble revisión, reporta menos de 50."
}`;

const PROMPT_VERIFICACION = `Tu ÚNICA tarea es leer el número de la Guía de Remisión Electrónica peruana (recuadro superior derecho, formato tipo T001-89376: 4 caracteres, guion, correlativo numérico). Este es el dato más crítico del documento — dedícale toda tu atención.

PROCESO (síguelo en orden, no lo saltes):
1. Localiza el recuadro superior derecho. Si la imagen está rotada 180° o 90°, identifica primero la orientación correcta usando el encabezado "GUÍA DE REMISIÓN ELECTRÓNICA" y el logo IPESA.
2. Lee la SERIE (los 4 primeros caracteres, tipo T001, T028, T101, etc.) carácter por carácter.
3. Lee el CORRELATIVO (los dígitos después del guion) UN dígito a la vez, de izquierda a derecha. Estas guías se imprimen en fuente de matriz de puntos que confunde fácilmente: 8 vs 6, 8 vs 9, 9 vs 6, 2 vs 0, 5 vs 6, 1 vs 7.
4. Cuenta cuántos dígitos leíste en el correlativo. Revisa mentalmente si cada uno lo tienes 100% seguro.
5. Si CUALQUIER carácter te generó la más mínima duda tras esa revisión, responde solo con la palabra ILEGIBLE.

FORMATO DE RESPUESTA: solo el número exacto (ej. "T001-92853"), sin texto extra, sin markdown, sin explicación. O solo la palabra ILEGIBLE. Nada más. NUNCA adivines un dígito para completar el número.`;

// Se agrega al primero: el sello de IPESA también vale, y la IA dice si está
// segura (si no, lo escribe la persona mirando la foto).
const PROMPT_MEDIDAS = `Sobre "peso" y "bultos": el almacén los anota A MANO junto a las letras "P" (peso, en kg) y "B" (bultos). Pueden estar de dos formas, y las dos valen igual:
1. En el sello de tinta "IPESA S.A.C. CARGO DISTRIBUCIÓN": trae impresas la "P" y la "B", y el número va escrito a mano al lado.
2. SIN sello: la persona escribió ella misma, con lapicero o plumón, la letra y el número en cualquier espacio de la hoja (ej. "P: 0.3  B: 1", "P=12.5 B=2", "P 140 / B 3", "Peso 8 kg", "2 bultos"). Busca en toda la hoja: abajo, en los márgenes, sobre el texto impreso o de lado.
Junto a ellas a veces anotan también la "V" (volumen, en m³; ej. "V: 0.5", "V=1,2 m3"). El sello no la trae impresa: la letra y el número van escritos a mano. Muchas guías no la tienen: no la busques en otros números ni la calcules.
Mira con cuidado el punto decimal del peso y del volumen, que puede ser muy pequeño, y no cambies uno por otro. No uses otras anotaciones a mano (fechas, horas, DNI, placas, teléfonos, firmas).

Un "pedido" también puede empezar con 46 y tener 10 dígitos. NUNCA pongas en "pedido" el número que sigue a "Orden de Compra:", que es del cliente.

Agrega al mismo JSON estos campos:
  "peso_seguro": true SOLO si el número del peso se ve con total claridad y no podría ser otro; false si dudas de algún dígito, del punto decimal o de cuál letra le corresponde,
  "bultos_seguro": lo mismo para los bultos,
  "hay_volumen": true si en la hoja hay una "V" de volumen escrita a mano, aunque no se lea bien el número; false si no hay,
  "volumen_seguro": lo mismo que peso_seguro para el volumen,
  "orden_compra": "número que sigue a Orden de Compra:, solo dígitos; cadena vacía si no hay"`;

const CONFIANZA_MINIMA = 80;
const FORMATO_GUIA = /^[A-Z0-9]{4}-\d{1,8}$/;

const digitos = (v) => String(v ?? '').replace(/\D/g, '');
const texto = (v) => String(v ?? '').replace(/\s+/g, ' ').trim();
const numeroLimpio = (v) => String(v ?? '').toUpperCase().replace(/N[°º]|\s/g, '');
const esSi = (v) => String(v).toLowerCase() === 'true';

/** 8 dígitos que empiezan con 80, 81 o 72; sin el dígito de más del inicio. */
function entregaDe(valor) {
  const n = digitos(valor).replace(/^0+/, '');
  const vale = (x) => /^(80|81|72)\d{6}$/.test(x);
  if (vale(n)) return n;
  return n.length === 9 && vale(n.slice(1)) ? n.slice(1) : '';
}

/** "18" con 9 dígitos, o "49" y "46" con 10; si no, vacío. */
function pedidoDe(valor) {
  let n = digitos(valor).replace(/^0+/, '');
  if (n.length === 10 && !/^4[69]/.test(n) && n.slice(1, 3) === '18') n = n.slice(1);
  return /^(18\d{7}|4[69]\d{8})$/.test(n) ? n : '';
}

/** El 18 va con 80 y el 49 con 81: si no calzan, no se sabe cuál está mal. */
const calzan = (pedido, entrega) => !pedido || !entrega
  || !((pedido.startsWith('18') && !entrega.startsWith('80'))
    || (pedido.startsWith('49') && !entrega.startsWith('81')));

const FALLAS = {
  sinNumero: ['Sin nro guía', 'No se leyó el número. Repite la foto con el recuadro completo.'],
  borrosa: ['Borrosa', 'El número no se ve claro. Repite la foto.'],
  invalido: ['Nro inválido', 'Lo que se leyó no es un número de guía. Repite la foto.'],
  dudosa: ['Lectura dudosa', 'Repite la foto.'],
};

/**
 * Lo que leyó la IA → los datos limpios, o además `error` ({ motivo, msg,
 * lecturas }) si la guía no se puede guardar. `verificacion` es la segunda
 * lectura del número: solo bloquea si leyó otro distinto.
 */
function validarLectura(leido, verificacion) {
  const numero = numeroLimpio(leido?.nro_guia);
  let pedido = pedidoDe(leido?.pedido);
  let entrega = entregaDe(leido?.entrega);
  // Hay clientes cuya orden de compra también empieza con 46.
  if (pedido.startsWith('46') && pedido === digitos(leido?.orden_compra).replace(/^0+/, '')) pedido = '';
  if (!calzan(pedido, entrega)) {
    pedido = '';
    entrega = '';
  }
  const ruc = digitos(leido?.ruc);
  const datos = {
    numero_guia: numero,
    cliente: texto(leido?.cliente),
    ruc: ruc.length === 11 && ruc !== RUC_IPESA ? ruc : '',
    partida: texto(leido?.punto_partida),
    destino: texto(leido?.punto_llegada),
    numero_pedido: pedido,
    numero_entrega: entrega,
    peso: esSi(leido?.peso_seguro) ? pesoDe(leido.peso) : null,
    bultos: esSi(leido?.bultos_seguro) ? bultosDe(leido.bultos) : null,
    volumen: esSi(leido?.volumen_seguro) ? volumenDe(leido.volumen) : null,
  };
  // Es opcional: si lo anotaron y no se lee, solo se avisa.
  datos.volumen_dudoso = datos.volumen === null && esSi(leido?.hay_volumen);
  const segunda = numeroLimpio(verificacion);
  const confianza = Number(leido?.confianza);
  let falla = null;
  if (!numero) falla = FALLAS.sinNumero;
  else if (!(confianza >= CONFIANZA_MINIMA)) falla = FALLAS.borrosa;
  else if (!FORMATO_GUIA.test(numero)) falla = FALLAS.invalido;
  else if (segunda && segunda !== 'ILEGIBLE' && claveGuia(segunda) !== claveGuia(numero)) {
    falla = FALLAS.dudosa;
  }
  if (!falla) return datos;
  return {
    ...datos,
    error: {
      motivo: falla[0],
      msg: falla[1],
      lecturas: falla === FALLAS.dudosa ? [numero, segunda] : [],
    },
  };
}

// ── Las llamadas a la IA ───────────────────────────────────────────────
const TRANSITORIOS = new Set([429, 500, 502, 503, 504]);
const ESPERAS_MS = [0, 3000, 7000];
const MODELO_RESPALDO = 'gemini-flash-latest';
const TIEMPO_POR_LECTURA_MS = 20 * 1000;
// Vercel corta a los 60 s: pasado este tiempo no se empieza otro intento.
const LIMITE_REINTENTOS_MS = 35 * 1000;

const esperar = (ms) => new Promise((listo) => { setTimeout(listo, ms); });

/** Un fallo de la IA con el mensaje corto para quien está escaneando. */
class FalloLectura extends Error {
  constructor(status, mensaje, causa) {
    super(mensaje);
    this.status = status;
    this.cause = causa;
  }
}

const sinCreditos = (err) => err?.status === 402
  || /credits? (are|is|have been)? ?(depleted|exhausted)|prepay/i.test(String(err?.message));

function falloDe(err) {
  if (sinCreditos(err)) {
    return new FalloLectura(402, 'Sin créditos en Google: avisa al administrador.', err);
  }
  if (err?.status === 429) return new FalloLectura(429, 'Servicio ocupado: se reintentará en unos segundos.', err);
  if (err?.status === 503) return new FalloLectura(503, 'Google congestionado. Reintenta.', err);
  if (err?.status === 504) return new FalloLectura(504, 'Sin respuesta. Reintenta.', err);
  return new FalloLectura(502, 'La IA falló. Reintenta.', err);
}

let pensarAceptado = true;

async function pedir(modelo, imagen, prompt, json) {
  const config = {
    temperature: 0,
    ...(json && { responseMimeType: 'application/json' }),
    ...(pensarAceptado && { thinkingConfig: { thinkingLevel: 'low' } }),
  };
  let reloj;
  const tarde = new Promise((_, rechazar) => {
    reloj = setTimeout(
      () => rechazar(Object.assign(new Error('La IA no respondió a tiempo.'), { status: 504 })),
      TIEMPO_POR_LECTURA_MS,
    );
  });
  try {
    return await Promise.race([
      getClient().models.generateContent({
        model: modelo, contents: [{ inlineData: imagen }, { text: prompt }], config,
      }),
      tarde,
    ]);
  } catch (err) {
    // El modelo de GEMINI_MODEL puede no aceptar ese ajuste.
    if (pensarAceptado && err?.status === 400 && /think/i.test(String(err.message))) {
      pensarAceptado = false;
      return pedir(modelo, imagen, prompt, json);
    }
    throw err;
  } finally {
    clearTimeout(reloj);
  }
}

async function extraer(imagen, esperas) {
  const inicio = Date.now();
  let ultimo;
  for (let i = 0; i < esperas.length; i += 1) {
    if (i > 0) {
      if (Date.now() - inicio > LIMITE_REINTENTOS_MS) break;
      await esperar(esperas[i] + Math.random() * esperas[i] * 0.2);
    }
    const respaldo = i === esperas.length - 1 && ultimo?.status === 503;
    try {
      const respuesta = await pedir(
        respaldo ? MODELO_RESPALDO : MODELO,
        imagen,
        `${PROMPT_EXTRACCION}\n\n${PROMPT_MEDIDAS}`,
        true,
      );
      try {
        const datos = jsonDeLaIA(respuesta);
        if (datos && typeof datos === 'object' && !Array.isArray(datos)) return datos;
        throw new Error('La IA respondió vacío.');
      } catch (err) {
        throw Object.assign(err, { status: 502 });
      }
    } catch (err) {
      ultimo = err;
      if (sinCreditos(err) || !TRANSITORIOS.has(err?.status)) break;
    }
  }
  throw falloDe(ultimo);
}

/**
 * Lee la foto de una guía. Devuelve los datos ya validados (ver
 * validarLectura) o lanza un FalloLectura si la que falló fue la IA.
 */
async function leerTraslado(imagenBase64, mediaType, { esperas = ESPERAS_MS } = {}) {
  const imagen = { mimeType: mediaType, data: imagenBase64 };
  const [leido, verificacion] = await Promise.all([
    extraer(imagen, esperas),
    // Si la segunda lectura falla no bloquea: las demás reglas siguen.
    pedir(MODELO, imagen, PROMPT_VERIFICACION, false)
      .then((r) => r.text || '')
      .catch((err) => {
        console.error('No se pudo verificar el número de guía:', err?.message);
        return '';
      }),
  ]);
  return validarLectura(leido, verificacion);
}

module.exports = { leerTraslado, validarLectura, FORMATO_GUIA, FalloLectura };
