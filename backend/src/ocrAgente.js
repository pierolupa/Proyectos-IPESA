const { GoogleGenAI } = require('@google/genai');
const { bultosDe, pesoDe } = require('./despachos');

let cliente = null;

function getClient() {
  if (!cliente) {
    const apiKey = process.env.GEMINI_API_KEY;
    if (!apiKey) {
      throw new Error('Falta la variable de entorno GEMINI_API_KEY.');
    }
    cliente = new GoogleGenAI({ apiKey });
  }
  return cliente;
}

// Google retira modelos viejos para claves nuevas (gemini-2.5-flash ya
// respondía 404); GEMINI_MODEL permite cambiarlo desde Vercel sin tocar código.
const MODELO = process.env.GEMINI_MODEL || 'gemini-3.1-flash-lite';

// Comprobante de la agencia de transporte (boleta, factura, vale de
// encomienda u orden de traslado) que a veces se pega sobre la guía.
const RUC_IPESA = '20101639275';
const INSTRUCCIONES_COMPROBANTE = `A veces sobre la guía hay pegado (o al \
lado) un comprobante pequeño de una AGENCIA de transporte o encomiendas \
(boleta, factura, "vale de encomienda", "orden de traslado", "orden de \
servicio", "guía de envío", "guía transportista electrónica"; ej. Palomino, \
Señor de Luren, ITTSA, GH Bus, Shalom, Marvisur, Express Union, Antezana, \
Perú Bus). Si lo hay, lee de ESE comprobante, aunque la guía no diga que es \
una entrega en agencia.

Casi siempre es una tira angosta y larga engrapada sobre el lado IZQUIERDO \
de la guía: tapa el logo de IPESA, los nombres de los campos y la razón \
social del transportista. Si el lado izquierdo de la guía está tapado por \
otro papel impreso, ese papel es el comprobante.

OJO: la empresa de transporte que figura DENTRO de la guía (en "Datos del \
Transporte" o "Información del Transportista", ej. "TRANSPORTE NATALE \
S.A.C." con su RUC y N° MTC) NO es un comprobante de agencia: es quien \
lleva la carga. Solo cuenta un comprobante aparte (otro papel, pegado o \
al lado) emitido por la agencia. Tampoco es comprobante el sello de IPESA \
"CARGO DISTRIBUCIÓN" (con P = peso y B = bultos) ni otros sellos de \
recibido o entregado. Si no ves ese papel aparte, todo null.

- agencia_razon_social: la razón social de la empresa que EMITE el \
  comprobante (la agencia, la del logo/encabezado), copiada tal cual está \
  impresa (ej. "SHALOM EMPRESARIAL S.A.C."). NO es IPESA ni el cliente ni \
  el consignado.
- agencia_ruc: el RUC de esa agencia (11 dígitos, solo números). NO el RUC \
  de IPESA (${RUC_IPESA}) ni el del cliente.
- agencia_monto: el importe TOTAL pagado (con IGV), como número con punto \
  decimal, sin "S/" (ej. 70.00). Si hay subtotal, IGV y total, es el total.
- agencia_comprobante: el número propio de ESE comprobante: su serie y \
  número (ej. "F017-0034441", "G003-0072373", "FV54-00000936", \
  "0059-00136016"). Si es un ticket sin serie y número de boleta o factura, \
  usa su número de orden o de ticket (ej. en Shalom, "NRO. ORDEN: 98678356" \
  → "98678356"). Si el papel se llama "guía transportista" o "guía de \
  envío", su propio número (V…, GE…) también vale. NUNCA el número de la \
  guía de IPESA (T001-..., T028-...), ni la guía que el ticket solo \
  menciona (GRR, "guías remitente", "guía de remisión", ej. \
  "GRR: 001-0095448"), ni el código o la clave de seguridad.
- agencia_guia_referida: la guía de remisión que el comprobante menciona \
  (GRR o similar), tal cual; null si no menciona ninguna. Sirve para no \
  confundirla con el número del comprobante.

- transportista_guia: la razón social de la empresa de transporte que \
  figura DENTRO de la guía de IPESA ("Información del Transportista"), tal \
  cual; null si no se ve o si el comprobante la tapa. NUNCA pongas aquí la \
  agencia que emite el comprobante.
- transportista_guia_ruc: el RUC de esa empresa de transporte de la guía \
  (11 dígitos); null si no se ve o si está tapado.
- rucs_de_la_guia: TODOS los RUC impresos en la guía de IPESA misma \
  (remitente, destinatario, transportista), como lista de textos; [] si \
  no se ven. No incluyas el RUC del comprobante pegado.
- hay_comprobante_agencia: true SOLO si ves un papel aparte (ticket, \
  boleta, factura o guía de la agencia), pegado o al lado de la guía; \
  false si solo están la guía, firmas o sellos.

Si no hay comprobante de agencia en la foto, usa null en los 5 campos de \
la agencia (los del transportista y los RUC de la guía igual léelos).`;

const CAMPOS_COMPROBANTE =
  '"agencia_razon_social": string|null, "agencia_ruc": string|null, '
  + '"agencia_monto": number|null, "agencia_comprobante": string|null, '
  + '"agencia_guia_referida": string|null, "transportista_guia": string|null, '
  + '"transportista_guia_ruc": string|null, "rucs_de_la_guia": string[], '
  + '"hay_comprobante_agencia": boolean';

// Empresas que nunca son una agencia: el transportista con el que IPESA
// mueve su carga (figura dentro de las guías).
const NUNCA_AGENCIA = { rucs: ['20613317997'], nucleos: ['NATALE'] };

/** "TRANSPORTES NATALE S.A.C." y "Transporte Natale SAC" → "NATALE". */
function nucleoEmpresa(nombre) {
  return String(nombre ?? '')
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .toUpperCase()
    .replace(/\b(S\.?\s?A\.?\s?C|S\.?\s?A|E\.?\s?I\.?\s?R\.?\s?L|S\.?\s?R\.?\s?L)\b\.?/g, ' ')
    .replace(/\b(EMPRESA|EMPRESAS|TRANSPORTES?|DE|DEL|LA|LOS|Y)\b/g, ' ')
    .replace(/[^A-Z0-9]/g, '');
}

const promptGuia = (medidas) => `Esta es una foto de una guía de remisión electrónica peruana \
(formato SUNAT), emitida por la empresa IPESA. Lee la foto con cuidado y \
extrae estos campos:

- numero_guia: el número de la guía, arriba a la derecha, formato \
  "serie-correlativo" (una letra + 3 dígitos + guion + dígitos), ej. \
  "T028-130133".
- destinatario: el campo "Señor(es)" dentro de "Datos del Destinatario".
- destino: el campo "Punto de Llegada" dentro de "Datos del Destinatario".
- origen: el campo "Punto de Partida" (la dirección desde donde sale la \
  mercadería; suele estar en "Datos del Traslado" o junto al remitente).
- documentos: la línea "Documentos" de "Datos adicionales" COMPLETA, copiada \
  tal cual (ej. "Orden de Compra:4500039967;Pedido:0188199471;N° \
  Bultos:1;Entrega:0080249582").
- numero_pedido: en esa línea, SOLO el número que va justo después de la \
  palabra "Pedido:" (en el ejemplo, "0188199471"). Tiene 10 dígitos y \
  empieza con "018", "49" o "46". NUNCA el de "Orden de Compra:" (en el \
  ejemplo, "4500039967"), que suele ir antes y es del cliente. Si la guía \
  no trae "Pedido:", null.
- numero_entrega: el valor de "Entrega" en esa misma línea de "Documentos".

${INSTRUCCIONES_COMPROBANTE}
${medidas ? `\n${INSTRUCCIONES_MEDIDAS}\n` : ''}
Responde ÚNICAMENTE con un objeto JSON válido, sin texto adicional, sin \
explicaciones y sin bloques de código markdown, con exactamente esta forma:

{"numero_guia": string|null, "destinatario": string|null, "destino": string|null, "origen": string|null, "documentos": string|null, "numero_pedido": string|null, "numero_entrega": string|null, ${CAMPOS_COMPROBANTE}${medidas ? ', "peso_a_mano": string|null, "peso_seguro": boolean, "bultos_a_mano": string|null, "bultos_seguro": boolean' : ''}}

Si no puedes leer un campo con confianza, usa null para ese campo en vez de \
inventar un valor.`;

// Solo en "Traslado proveedor": el peso y los bultos que el almacén anota a
// mano en la guía, en el sello de IPESA o sin él.
const INSTRUCCIONES_MEDIDAS = `Además, busca el PESO y los BULTOS que el \
almacén anotó A MANO en la guía, junto a las letras "P" (peso) y "B" \
(bultos). Pueden estar de dos formas, y las dos valen igual:
1. En el sello de tinta "IPESA S.A.C. CARGO DISTRIBUCIÓN": trae impresas \
   la "P" y la "B", y el número va escrito a mano al lado.
2. SIN sello: la persona escribió ella misma, con lapicero o plumón, la \
   letra y el número en cualquier espacio de la hoja (ej. "P: 0.3  B: 1", \
   "P=12.5 B=2", "P 140 / B 3", "Peso 8 kg", "2 bultos"), una junto a la \
   otra o una debajo de la otra. Busca en toda la hoja: abajo, en los \
   márgenes, sobre el texto impreso o de lado.

- peso_a_mano: el número escrito a mano junto a la "P" (kg), tal cual, con \
  su punto o coma decimal (ej. "0.3", "12.5", "140").
- bultos_a_mano: el número escrito a mano junto a la "B" (ej. "1").
- peso_seguro y bultos_seguro: true SOLO si ese número se ve con total \
  claridad y no podría ser otro; false si dudas de algún dígito, del punto \
  decimal o de cuál letra le corresponde.

Mira con cuidado el punto decimal del peso, que puede ser muy pequeño, y no \
cambies uno por otro: la P es el peso y la B, los bultos. NO uses el "Peso \
Bruto" ni el "N° Bultos" impresos, ni otras anotaciones a mano (fechas, \
horas, DNI, placas, teléfonos, firmas). Si no hay ninguna P o B escrita, o \
si el número está tapado, borroso o dudas, null: la persona lo escribirá.`;

const PROMPT = promptGuia(false);
const PROMPT_CON_MEDIDAS = promptGuia(true);

/**
 * El peso y los bultos anotados a mano, limpios. null si no se leyeron o si
 * la IA no está segura: mejor que la persona lo escriba.
 */
const medidasDe = (datos) => {
  const seguro = (v) => String(v).toLowerCase() === 'true';
  return {
    peso: seguro(datos?.peso_seguro) ? pesoDe(datos.peso_a_mano) : null,
    bultos: seguro(datos?.bultos_seguro) ? bultosDe(datos.bultos_a_mano) : null,
  };
};

/**
 * Manda la foto a Gemini (con visión) para extraer los datos de la guía.
 * Gemini tiene un nivel gratis con cuota diaria que alcanza de sobra para
 * el volumen de IPESA — requiere GEMINI_API_KEY configurada en Vercel (ver
 * backend/README.md). Con [medidas], también lee el peso (P) y los
 * bultos (B) anotados a mano, con el sello de IPESA o sin él.
 */
async function leerGuiaConIA(imagenBase64, mediaType, { medidas = false } = {}) {
  const client = getClient();
  const respuesta = await client.models.generateContent({
    model: MODELO,
    contents: [
      { inlineData: { mimeType: mediaType, data: imagenBase64 } },
      { text: medidas ? PROMPT_CON_MEDIDAS : PROMPT },
    ],
    config: { responseMimeType: 'application/json' },
  });

  const texto = respuesta.text || '';
  const jsonLimpio = texto.replace(/```json\s*|```\s*/g, '').trim();

  let datos;
  try {
    datos = JSON.parse(jsonLimpio);
  } catch (err) {
    throw new Error(`La IA no devolvió un JSON válido: ${texto}`);
  }

  const [numeroPedido, comprobante] = await Promise.all([
    confirmarPedido(imagenBase64, mediaType, datos),
    confirmarComprobante(imagenBase64, mediaType, comprobanteDeLaIA(datos)),
  ]);
  return {
    numero_guia: datos.numero_guia || null,
    destinatario: datos.destinatario || null,
    destino: datos.destino || null,
    origen: datos.origen || null,
    numero_pedido: numeroPedido,
    numero_entrega: datos.numero_entrega || null,
    ...comprobante,
    ...(medidas && medidasDe(datos)),
  };
}

/**
 * Un número de pedido de IPESA (10 dígitos: "018…", "49…" o "46…"), o null si no
 * lo es. Así nunca pasa la orden de compra del cliente (4500039967,
 * 83322103, P16965…) ni un pedido al que le falta o le sobra un dígito.
 */
function pedidoValido(valor) {
  const texto = String(valor ?? '').replace(/\s/g, '');
  if (!/^\d+$/.test(texto)) return null;
  const numero = texto.replace(/^0+/, '');
  if (/^18\d{7}$/.test(numero)) return `0${numero}`;
  return /^4[69]\d{8}$/.test(numero) ? numero : null;
}

/** El número que sigue a "Orden de Compra:" en la línea "Documentos", o null. */
function ordenDeCompraDe(datos) {
  const enLinea = String(datos?.documentos ?? '').match(/compra\s*:\s*([^;,|]*)/i);
  return enLinea ? enLinea[1].replace(/\s/g, '') : null;
}

/**
 * El pedido de lo que leyó la IA: primero el que sigue a "Pedido:" en la
 * línea "Documentos" copiada tal cual; si no se ve ahí, el que ella separó.
 * Los "46…" solo valen si siguen a "Pedido:": hay clientes cuya orden de
 * compra también empieza así (4600151077).
 */
function pedidoDe(datos) {
  const enLinea = String(datos?.documentos ?? '').match(/pedido\s*:\s*([^;,|]*)/i);
  const separado = pedidoValido(datos?.numero_pedido);
  return pedidoValido(enLinea?.[1]) ?? (separado?.startsWith('46') ? null : separado);
}

const PROMPT_VERIFICAR_PEDIDO = `En esta foto de una guía de remisión de \
IPESA busca la sección "Datos adicionales", línea "Documentos". Suele decir \
"Orden de Compra:…;Pedido:…;N° Bultos:…;Entrega:…".

Copia SOLO el número que va justo después de "Pedido:", dígito por dígito. \
Tiene exactamente 10 dígitos y empieza con "018", "49" o "46". NO es la orden \
de compra (va después de "Orden de Compra:") ni la entrega. Si no lo ves \
con claridad o está tapado, usa null: no lo completes ni lo supongas. En \
orden_compra copia aparte lo que va después de "Orden de Compra:", o null.

Responde ÚNICAMENTE con un objeto JSON válido, sin texto adicional: \
{"numero_pedido": string|null, "orden_compra": string|null}.`;

/**
 * El número de pedido. Si la primera lectura trajo otra cosa (la orden de
 * compra, o un pedido incompleto), se vuelve a leer solo ese dato; si
 * tampoco sale uno válido, queda vacío antes que equivocado. Las guías sin
 * pedido (traslados) no gastan la segunda lectura.
 */
async function confirmarPedido(imagenBase64, mediaType, datos) {
  const pedido = pedidoDe(datos);
  if (pedido) return pedido;
  if (!datos?.numero_pedido && !/pedido|compra/i.test(String(datos?.documentos ?? ''))) return null;
  try {
    const respuesta = await getClient().models.generateContent({
      model: MODELO,
      contents: [
        { inlineData: { mimeType: mediaType, data: imagenBase64 } },
        { text: PROMPT_VERIFICAR_PEDIDO },
      ],
      config: { responseMimeType: 'application/json' },
    });
    const segunda = jsonDeLaIA(respuesta);
    const leido = pedidoValido(segunda?.numero_pedido);
    // Un "46…" igual a la orden de compra es la orden de compra.
    const compras = [ordenDeCompraDe(datos), String(segunda?.orden_compra ?? '').replace(/\s/g, '')];
    return leido?.startsWith('46') && compras.includes(leido) ? null : leido;
  } catch (err) {
    console.error('No se pudo confirmar el número de pedido:', err);
    return null;
  }
}

/** El monto como número (acepta "S/ 70.00", "70,00", 70). */
function montoDe(valor) {
  if (typeof valor === 'number') return Number.isFinite(valor) && valor > 0 ? valor : null;
  const texto = String(valor ?? '').replace(/s\/|soles|\s/gi, '');
  if (!texto) return null;
  // "1.234,50" o "1,234.50" → 1234.50; "70,00" → 70.00
  const decimal = texto.match(/[.,](\d{1,2})$/);
  const entero = (decimal ? texto.slice(0, -decimal[0].length) : texto).replace(/[.,]/g, '');
  const numero = Number(decimal ? `${entero}.${decimal[1]}` : entero);
  return Number.isFinite(numero) && numero > 0 ? numero : null;
}

const SIN_COMPROBANTE = {
  agencia_razon_social: null,
  agencia_ruc: null,
  agencia_monto: null,
  agencia_comprobante: null,
};

/**
 * Lo que respondió la IA: solo hay comprobante si ella misma confirma que
 * ve un papel aparte de una agencia (hay_comprobante_agencia). Así una
 * guía con solo firmas y sellos nunca se marca como agencia.
 */
function comprobanteDeLaIA(datos) {
  const confirma = datos?.hay_comprobante_agencia === true
    || String(datos?.hay_comprobante_agencia).toLowerCase() === 'true';
  if (!confirma) return { ...SIN_COMPROBANTE };
  const comprobante = comprobanteDe(datos);
  if (hayComprobante(comprobante)) return comprobante;
  // El comprobante suele tapar al transportista y los RUC de la guía, y la
  // IA los "completa" con los de la agencia: parecería que la agencia es el
  // transportista de la guía. Si el papel tiene su propio número (el
  // transportista de la guía no tiene uno) se deja como dudoso (también si
  // repitió ese número como "guía que menciona"), y solo vale
  // si la segunda lectura encuentra ese mismo número.
  const dudoso = comprobanteDe({
    ...datos,
    transportista_guia: null,
    transportista_guia_ruc: null,
    rucs_de_la_guia: [],
    agencia_guia_referida: null,
  });
  return dudoso.agencia_comprobante ? { ...dudoso, dudoso: true } : comprobante;
}

/**
 * Los datos del comprobante de agencia leídos por la IA, limpios: el RUC
 * solo si tiene 11 dígitos y no es el de IPESA. Todo null si no hay.
 */
function comprobanteDe(datos) {
  const razon = String(datos?.agencia_razon_social ?? '').trim();
  const ruc = String(datos?.agencia_ruc ?? '').replace(/\D/g, '');
  const monto = montoDe(datos?.agencia_monto);
  const rucValido = ruc.length === 11 && ruc !== RUC_IPESA ? ruc : null;
  const esIpesa = /^ipesa\b/i.test(razon);
  // "N° F017 - 0034441" → "F017-0034441"; nunca el número de la guía.
  const limpio = (v) => String(v ?? '').toUpperCase().replace(/N[°º]|\s/g, '');
  const numero = limpio(datos?.agencia_comprobante);
  // Ni la guía de IPESA ni la guía que el ticket solo menciona (GRR).
  const referida = limpio(datos?.agencia_guia_referida).replace(/^GRR:?/, '');
  const esGuia = /^T\d{3}-/.test(numero)
    || /^GRR/.test(numero)
    || (referida !== '' && numero === referida);
  // Un número de comprobante real tiene serie y correlativo, o un número de
  // orden largo (F017-0034441, 98678356): con menos de 6 dígitos es otra
  // cosa (los bultos o el peso de un sello, por ejemplo "2").
  const digitos = numero.replace(/\D/g, '').length;
  const comprobante = numero && !esGuia && digitos >= 6 ? numero : null;
  // La empresa de transporte que figura en la propia guía (el que lleva la
  // carga, ej. Transporte Natale con su RUC) no es una agencia.
  const rucTransportista = String(datos?.transportista_guia_ruc ?? '').replace(/\D/g, '');
  const nucleoTransportista = nucleoEmpresa(datos?.transportista_guia);
  const nucleoRazon = nucleoEmpresa(razon);
  const esElTransportista = (rucValido && rucValido === rucTransportista)
    || (nucleoTransportista !== '' && nucleoRazon === nucleoTransportista);
  // Ni un RUC que está impreso en la propia guía (remitente, destinatario,
  // transportista), ni las empresas que nunca son agencia.
  const rucsGuia = (Array.isArray(datos?.rucs_de_la_guia) ? datos.rucs_de_la_guia : [])
    .map((r) => String(r ?? '').replace(/\D/g, ''));
  const esDeLaGuia = Boolean(rucValido) && rucsGuia.includes(rucValido);
  const nuncaAgencia = (rucValido && NUNCA_AGENCIA.rucs.includes(rucValido))
    || NUNCA_AGENCIA.nucleos.some((n) => nucleoRazon.includes(n));
  if (esElTransportista || esDeLaGuia || nuncaAgencia) return { ...SIN_COMPROBANTE };
  // Sin número de comprobante ni RUC de la agencia no es un comprobante de
  // verdad: suele ser el transportista que figura en la propia guía o un
  // sello de IPESA (con un monto inventado). Así no se marca como agencia
  // un pedido normal.
  if (!comprobante && !rucValido) return { ...SIN_COMPROBANTE };
  return {
    agencia_razon_social: razon && !esIpesa ? razon : null,
    agencia_ruc: rucValido,
    agencia_monto: monto,
    agencia_comprobante: comprobante,
  };
}

const PROMPT_VERIFICAR_COMPROBANTE = `Revisa esta foto con mucha atención. \
¿Hay un comprobante de una AGENCIA de transporte o encomiendas (ticket, \
boleta, factura, vale de encomienda, orden de traslado o de servicio, guía \
de envío, guía transportista electrónica) como un PAPEL APARTE, pegado o al \
lado de la guía de remisión de IPESA? Suele ser una tira angosta sobre el \
lado izquierdo, que tapa el logo de IPESA.

NO cuentan: la guía de IPESA misma (sus recuadros, la empresa de transporte \
que figura dentro de la guía, sus RUC), los sellos de recibido o entregado, \
las firmas ni las anotaciones a mano.

Si ese papel aparte está en la foto, copia EXACTAMENTE lo que está impreso \
en él: el RUC de la agencia que lo emite (11 dígitos), su número de \
comprobante (serie y número; no el de la guía T… que menciona) y su razón \
social. El RUC del remitente (IPESA) o del destinatario no es el de la \
agencia: si el papel no trae el suyo, null. Si no ves ese papel con \
claridad, responde hay_comprobante_agencia: false y todo null. No completes \
ni supongas ningún dato.

Responde ÚNICAMENTE con un objeto JSON válido, sin texto adicional, con \
esta forma: {"hay_comprobante_agencia": boolean, "agencia_ruc": \
string|null, "agencia_comprobante": string|null, "agencia_razon_social": \
string|null}.`;

/** El número de comprobante para comparar: sin espacios, guiones ni ceros a la izquierda. */
function claveComprobante(numero) {
  return String(numero ?? '')
    .toUpperCase()
    .replace(/[^A-Z0-9-]/g, '')
    .split('-')
    .map((parte) => parte.replace(/^0+(?=\d)/, ''))
    .join('');
}

/**
 * Segunda lectura, solo cuando la primera vio un comprobante de agencia: la
 * IA lo vuelve a buscar con un pedido aparte y con calma (sin el modo
 * rápido). Solo se acepta si las dos lecturas dan el mismo RUC o el mismo
 * número de comprobante; si no, o si la segunda falla, no hay comprobante
 * (la IA a veces "inventaba" uno, con una agencia real de otras guías).
 */
async function confirmarComprobante(imagenBase64, mediaType, leida) {
  const { dudoso, ...primera } = leida;
  if (!hayComprobante(primera)) return primera;
  let segunda;
  try {
    const respuesta = await getClient().models.generateContent({
      model: MODELO,
      contents: [
        { inlineData: { mimeType: mediaType, data: imagenBase64 } },
        { text: PROMPT_VERIFICAR_COMPROBANTE },
      ],
      config: { responseMimeType: 'application/json' },
    });
    segunda = comprobanteDeLaIA(jsonDeLaIA(respuesta));
  } catch (err) {
    console.error('No se pudo confirmar el comprobante de agencia:', err);
    return { ...SIN_COMPROBANTE };
  }
  const mismoRuc = Boolean(primera.agencia_ruc) && primera.agencia_ruc === segunda.agencia_ruc;
  const mismoNumero = Boolean(primera.agencia_comprobante)
    && claveComprobante(primera.agencia_comprobante) === claveComprobante(segunda.agencia_comprobante);
  if (!mismoNumero && (dudoso || !mismoRuc)) {
    console.warn('Comprobante de agencia descartado: las dos lecturas no coinciden.');
    return { ...SIN_COMPROBANTE };
  }
  // Un RUC dudoso podría ser el del cliente: vale el de la segunda lectura.
  if (dudoso && !mismoRuc) primera.agencia_ruc = null;
  return {
    agencia_razon_social: primera.agencia_razon_social ?? segunda.agencia_razon_social,
    agencia_ruc: primera.agencia_ruc ?? segunda.agencia_ruc,
    agencia_monto: primera.agencia_monto,
    agencia_comprobante: primera.agencia_comprobante ?? segunda.agencia_comprobante,
  };
}

/** true si se leyó algo del comprobante. */
function hayComprobante(c) {
  return Boolean(
    c && (c.agencia_razon_social || c.agencia_ruc || c.agencia_monto || c.agencia_comprobante),
  );
}

// Leer un número o un comprobante no necesita que la IA "piense": con el
// razonamiento al mínimo responde bastante antes. Si el modelo configurado
// en GEMINI_MODEL no acepta ese ajuste, se repite sin él (y ya no se pide).
let pensarPocoAceptado = true;

async function generarRapido(contents) {
  const client = getClient();
  const config = { responseMimeType: 'application/json' };
  if (pensarPocoAceptado) {
    try {
      return await client.models.generateContent({
        model: MODELO,
        contents,
        config: { ...config, thinkingConfig: { thinkingLevel: 'minimal' } },
      });
    } catch (err) {
      if (err?.status !== 400) throw err;
      if (/think/i.test(err.message || '')) pensarPocoAceptado = false;
    }
  }
  return client.models.generateContent({ model: MODELO, contents, config });
}

function jsonDeLaIA(respuesta) {
  const texto = respuesta.text || '';
  try {
    return JSON.parse(texto.replace(/```json\s*|```\s*/g, '').trim());
  } catch (err) {
    throw new Error(`La IA no devolvió un JSON válido: ${texto}`);
  }
}

/**
 * Lee solo el comprobante de agencia de una foto de entrega (la que se
 * sube al entregar). Devuelve los 3 campos (null si no hay comprobante).
 */
async function leerComprobante(imagenBase64, mediaType) {
  const respuesta = await generarRapido([
    { inlineData: { mimeType: mediaType, data: imagenBase64 } },
    {
      text: `Esta es la foto de la entrega de una guía de remisión de IPESA.

${INSTRUCCIONES_COMPROBANTE}

Responde ÚNICAMENTE con un objeto JSON válido, sin texto adicional, con \
esta forma: {${CAMPOS_COMPROBANTE}}. No inventes valores.`,
    },
  ]);
  return confirmarComprobante(imagenBase64, mediaType, comprobanteDeLaIA(jsonDeLaIA(respuesta)));
}

const PROMPT_NUMERO = `Esta es una foto tomada al entregar una guía de \
remisión electrónica peruana (formato SUNAT) de la empresa IPESA. La foto \
puede estar de lado o girada, movida, cortada, doblada, con firma, sello o \
dedos encima. Solo necesito UN dato: el número de la guía.

El número de guía es el texto más grande y legible del recuadro de arriba \
a la derecha (junto a "GUÍA DE REMISIÓN ELECTRÓNICA REMITENTE" y el RUC). \
Tiene el formato serie-correlativo: una letra + 3 dígitos, un guion y el \
correlativo, ej. "T028-130133" o "T001-0093506". Puede aparecer con "N°", \
espacios o ceros a la izquierda en el correlativo. No lo confundas con el \
RUC, el número de pedido, de entrega ni de factura.`;

/** El correlativo sin ceros a la izquierda, para comparar números. */
function claveGuia(numero) {
  const limpio = String(numero || '')
    .toUpperCase()
    .replace(/N[°º]/g, '')
    .replace(/[^A-Z0-9]/g, '');
  const m = limpio.match(/^([A-Z])([0-9OIL]{3})0*(\d+)$/);
  if (!m) return limpio;
  const serie = m[2].replace(/O/g, '0').replace(/[IL]/g, '1');
  return `${m[1]}${serie}-${m[3]}`;
}

/**
 * Lee solo el número de guía de una foto de entrega (Entrega inteligente).
 * La IA lee el número tal cual está impreso, SIN la lista de guías en ruta:
 * con la lista tendía a "elegir" una de ellas aunque la foto fuera de otra
 * guía (mismo cliente, misma orden de compra). La comparación con
 * [candidatos] se hace aquí, sin ceros a la izquierda ni confusiones O/0 o
 * I/1, y solo para devolver el número como está en la lista.
 */
async function leerNumeroGuia(imagenBase64, mediaType, candidatos = []) {
  const respuesta = await generarRapido([
    { inlineData: { mimeType: mediaType, data: imagenBase64 } },
    {
      text: `${PROMPT_NUMERO}

Cópialo tal cual lo ves impreso en la foto, sin \
suponer ni completar dígitos.

Además: ${INSTRUCCIONES_COMPROBANTE}

Responde ÚNICAMENTE con un objeto JSON válido, sin texto adicional, con \
esta forma: {"numero_guia": string|null, ${CAMPOS_COMPROBANTE}}. Si no se \
ve el número de guía con confianza, usa null en vez de inventarlo.`,
    },
  ]);

  const datos = jsonDeLaIA(respuesta);
  const comprobante = await confirmarComprobante(imagenBase64, mediaType, comprobanteDeLaIA(datos));
  const leido = typeof datos.numero_guia === 'string' ? datos.numero_guia.trim() : '';
  if (!leido) return { numero_guia: null, ...comprobante };
  const clave = claveGuia(leido);
  const igual = candidatos.find((c) => claveGuia(c) === clave);
  return { numero_guia: igual || leido, ...comprobante };
}

const PROMPT_ES_GUIA = `Mira esta foto. ¿Es una GUÍA DE REMISIÓN (guía de \
traslado de mercadería, formato SUNAT) emitida por la empresa IPESA (RUC \
${RUC_IPESA})? El emisor es el del logo de arriba y el RUC del recuadro de \
arriba a la derecha, junto a "GUÍA DE REMISIÓN ELECTRÓNICA". No vale si IPESA \
solo aparece como cliente o destinatario, ni una factura, una boleta, el \
comprobante de una agencia, la guía de otra empresa u otra cosa.

Responde ÚNICAMENTE con un objeto JSON válido, sin texto adicional: \
{"es_guia_de_remision": boolean, "emisor": string|null, "emisor_ruc": \
string|null}. En emisor y emisor_ruc copia lo que está impreso; si no se \
ve, null.`;

/**
 * ¿La foto es de una guía de remisión emitida por IPESA? Para el transporte
 * tercero, que no tiene cuenta: solo puede registrar esas.
 */
async function esGuiaDeIpesa(imagenBase64, mediaType) {
  const datos = jsonDeLaIA(await generarRapido([
    { inlineData: { mimeType: mediaType, data: imagenBase64 } },
    { text: PROMPT_ES_GUIA },
  ]));
  if (datos?.es_guia_de_remision !== true) return false;
  const ruc = String(datos.emisor_ruc ?? '').replace(/\D/g, '');
  return ruc === RUC_IPESA || /\bipesa\b/i.test(String(datos.emisor ?? ''));
}

module.exports = {
  leerGuiaConIA,
  esGuiaDeIpesa,
  pedidoValido,
  leerNumeroGuia,
  leerComprobante,
  claveGuia,
  comprobanteDe,
  hayComprobante,
};
