const { google } = require('googleapis');
const { GoogleAuth } = require('google-auth-library');
const {
  COLUMNS,
  ELIMINACION,
  ESTADOS,
  ESTADOS_FINALES,
  SHEET_NAME,
  TRANSBORDO,
  USUARIOS_COLUMNS,
  USUARIOS_DATA_RANGE,
  SUCURSALES_COLUMNS,
  SUCURSALES_SHEET_NAME,
  SUCURSALES_DATA_RANGE,
  COMUNICADOS_COLUMNS,
  COMUNICADOS_SHEET_NAME,
  COMUNICADOS_DATA_RANGE,
  COLUMNS_RECEPCION,
  ROLES,
  ROL_ALMACENERO,
  letraColumna,
} = require('./columns');

const SCOPES = ['https://www.googleapis.com/auth/spreadsheets'];

let sheetsClientPromise = null;

/**
 * Cliente autenticado de la API de Sheets.
 *
 * Vercel no es Google Cloud, así que no hay una identidad automática:
 * la cuenta de servicio se pasa completa (JSON) en la variable de entorno
 * GOOGLE_SERVICE_ACCOUNT_KEY. Si esa variable no está (por ejemplo,
 * corriendo dentro de Google Cloud), se usan las credenciales por defecto
 * del entorno (Application Default Credentials) como respaldo.
 */
function getAuthOptions(scopes = SCOPES) {
  const rawKey = process.env.GOOGLE_SERVICE_ACCOUNT_KEY;
  if (!rawKey) {
    return { scopes };
  }
  let credentials;
  try {
    credentials = JSON.parse(rawKey);
  } catch (err) {
    throw new Error(
      'GOOGLE_SERVICE_ACCOUNT_KEY no es un JSON válido. Debe ser el contenido completo del archivo de la cuenta de servicio.',
    );
  }
  return { credentials, scopes };
}

function getSheetsClient() {
  if (!sheetsClientPromise) {
    const auth = new GoogleAuth(getAuthOptions());
    sheetsClientPromise = auth.getClient().then(
      (authClient) => google.sheets({ version: 'v4', auth: authClient }),
    );
  }
  return sheetsClientPromise;
}

function requireSheetId() {
  const sheetId = process.env.SHEET_ID;
  if (!sheetId) {
    throw new Error(
      'Falta la variable de entorno SHEET_ID (ID de la hoja de cálculo de guías).',
    );
  }
  return sheetId;
}

/*
 * Columnas de la hoja de guías: posición fija, la del arreglo COLUMNS.
 * A..S son las columnas de siempre y se leen por posición, se llame como se
 * llame su encabezado ("Nro Pedido", "Foto"...): esos encabezados nunca se
 * tocan. Las que se agregaron después van a continuación de la S (T..AJ), y
 * el servidor solo escribe esos encabezados. Lo que haya después de la AK
 * se reescribe tal cual estaba.
 */
const ULTIMA_COLUMNA = 'ZZ';
const ANCHO = COLUMNS.length;
const PRIMERA_NUEVA = COLUMNS.indexOf('eliminacion'); // T
const POSICION = Object.fromEntries(COLUMNS.map((col, i) => [col, i]));
const TRANSBORDOS_VALIDOS = new Set(Object.values(TRANSBORDO));
const ELIMINACIONES_VALIDAS = new Set(Object.values(ELIMINACION));
const ESTADOS_VALIDOS = new Set(Object.values(ESTADOS));
const CONOCIDAS = new Set(COLUMNS);
// Columnas que existieron un tiempo y ya no se usan: su lugar se reutiliza.
const RETIRADAS = new Set(['salida_lat', 'salida_lng']);

const {
  pestanaDeAnio,
  esPestanaArchivo,
  seleccionarParaArchivar,
  agruparPorAnio,
  anioDePestana,
  anioEnRango,
  rangoDeFilas,
} = require('./archivo');
const {
  FUENTES_DESPACHOS,
  claveGuia: claveNumero,
  fuenteDespachos,
  COLUMNAS_TRASLADO,
  columnasDespachos,
  columnasTraslados,
  filaDeTraslado,
  filasADespachos,
  filasDelRango,
} = require('./despachos');
const {
  COLUMNAS_CONSOLIDADO,
  COLUMNAS_HOJA,
  COL_ESTADO_HOJA,
  codigoDeFila,
  filaDeConsolidado,
  leerConsolidado,
  filaDeHoja,
  leerHoja,
  completarTraslados,
} = require('./hojaDespacho');
const {
  COLUMNAS_AGENCIA, AGENCIAS_INICIALES, completarAgencias, leerAgencias,
} = require('./agencias');
const { COLUMNAS_TRANSPORTE, leerFletes, leerTransportes } = require('./fletes');
const { corregirFletes } = require('./correccionFletes');
const LETRA_FECHA_CREACION = letraColumna(COLUMNS.indexOf('fecha_creacion') + 1);

const normalizar = (texto) => String(texto ?? '').trim().toLowerCase();
const vacia = (valor) => normalizar(valor) === '';
const celda = (fila, i) => (fila[i] === undefined || fila[i] === null ? '' : fila[i]);

const DESFASE_PERU_MS = 5 * 60 * 60 * 1000; // Perú: UTC-5 todo el año

/** El momento de la recepción (ISO) como va en la hoja: fecha y hora. */
function recepcionACeldas(iso) {
  const ms = Date.parse(iso);
  if (Number.isNaN(ms)) return { recepcion_fecha: iso ?? '', recepcion_hora: '' };
  const [dia, hora] = new Date(ms - DESFASE_PERU_MS).toISOString().split('T');
  return {
    recepcion_fecha: dia.split('-').reverse().join('/'),
    recepcion_hora: hora.slice(0, 5),
  };
}

/**
 * El momento (ISO) que dicen las celdas de fecha y hora. Si la fecha no
 * tiene esa forma (ya es el momento completo, o la escribieron de otra
 * manera), se devuelve tal cual.
 */
function recepcionDeCeldas(fecha, hora) {
  const f = /^(\d{1,2})\/(\d{1,2})\/(\d{4})$/.exec(String(fecha ?? '').trim());
  if (!f) return fecha;
  const h = /^(\d{1,2}):(\d{2})/.exec(String(hora ?? '').trim()) || [0, 0, 0];
  const ms = Date.UTC(+f[3], +f[2] - 1, +f[1], +h[1], +h[2]) + DESFASE_PERU_MS;
  return new Date(ms).toISOString();
}

function rowToGuia(row, rowNumber) {
  const guia = {};
  COLUMNS.forEach((col, i) => {
    guia[col] = celda(row, i);
  });
  // Ver el comentario equivalente en rowToUsuario: Sheets puede devolver
  // "TRUE"/"FALSE" en mayúsculas para valores que reconoce como booleanos.
  guia.corregido_por_admin =
    guia.corregido_por_admin === true ||
    String(guia.corregido_por_admin).trim().toLowerCase() === 'true';
  guia.recepcion_fecha = recepcionDeCeldas(guia.recepcion_fecha, guia.recepcion_hora);
  delete guia.recepcion_hora;
  guia.estado = String(guia.estado).trim();
  guia.numero_guia = String(guia.numero_guia).trim();
  // Un valor que no es de transbordo (por ejemplo, un dato viejo en esa
  // columna) no cuenta como transbordo.
  const transbordo = normalizar(guia.transbordo_estado);
  guia.transbordo_estado = TRANSBORDOS_VALIDOS.has(transbordo) ? transbordo : '';
  if (!guia.transbordo_estado) {
    guia.transbordo_a = '';
    guia.transbordo_de = '';
  }
  guia._row = rowNumber; // fila real en la hoja (1-indexed), uso interno
  // La fila tal cual, para no borrar lo que haya después de la X
  // (uso interno, como _row: la API no la devuelve).
  guia._fila = row;
  return guia;
}

/** La fila a escribir: la original con A..X al día. */
function guiaToRow(guia) {
  const fila = [...(guia._fila || [])];
  while (fila.length < ANCHO) fila.push('');
  const datos = { ...guia, ...recepcionACeldas(guia.recepcion_fecha) };
  COLUMNS.forEach((col, i) => {
    const value = datos[col];
    fila[i] = value === undefined || value === null ? '' : value;
  });
  return fila.map((v) => (v === undefined || v === null ? '' : v));
}

/**
 * Los encabezados de T en adelante como deben quedar: T..X con su nombre
 * (si están vacíos o tienen el nombre de otra columna del sistema) y,
 * después de la X, sin los nombres de columnas del sistema que una versión
 * anterior agregó ahí. Devuelve { desde, valores } o null si ya están bien.
 * A..S no se tocan nunca.
 */
function encabezadosCorregidos(encabezados) {
  const actuales = (encabezados || []).map((v) => (v === undefined || v === null ? '' : v));
  const nuevos = [...actuales];
  while (nuevos.length < ANCHO) nuevos.push('');
  for (let i = PRIMERA_NUEVA; i < nuevos.length; i++) {
    const nombre = normalizar(nuevos[i]);
    if (i < ANCHO) {
      if (nombre === '' || CONOCIDAS.has(nombre) || RETIRADAS.has(nombre)) {
        nuevos[i] = COLUMNS[i];
      }
    } else if (CONOCIDAS.has(nombre)) {
      nuevos[i] = '';
    }
  }
  const cambiadas = [];
  for (let i = PRIMERA_NUEVA; i < nuevos.length; i++) {
    if (String(nuevos[i]) !== String(actuales[i] ?? '')) cambiadas.push(i);
  }
  if (cambiadas.length === 0) return null;
  const desde = cambiadas[0];
  const hasta = cambiadas[cambiadas.length - 1];
  return { desde, valores: nuevos.slice(desde, hasta + 1) };
}

/**
 * Columnas del sistema cuyo encabezado está (de T en adelante) en otra
 * posición que la suya: así las dejó una versión anterior que leía por
 * nombre de encabezado y agregó T..AE con numero_pedido, numero_entrega...
 * Devuelve { columna: posición }; vacío si la hoja está en orden.
 */
function columnasMovidas(encabezados) {
  const movidas = {};
  (encabezados || []).forEach((valor, i) => {
    const nombre = normalizar(valor);
    if (i < PRIMERA_NUEVA || !CONOCIDAS.has(nombre)) return;
    if (POSICION[nombre] !== i && movidas[nombre] === undefined) movidas[nombre] = i;
  });
  return movidas;
}

/**
 * ¿El valor de la celda `i` es del dato que va en esa posición? Solo se
 * pregunta por T..X, donde la versión anterior escribió otros datos
 * (pedido, entrega, coordenadas y fecha de cierre).
 */
function esDeSuColumna(fila, i) {
  const valor = normalizar(fila[i]);
  switch (COLUMNS[i]) {
    case 'eliminacion':
      return ELIMINACIONES_VALIDAS.has(valor);
    case 'motivo_eliminacion':
      return ELIMINACIONES_VALIDAS.has(normalizar(fila[POSICION.eliminacion]));
    case 'transbordo_estado':
      return TRANSBORDOS_VALIDOS.has(valor);
    case 'transbordo_a':
    case 'transbordo_de':
      return TRANSBORDOS_VALIDOS.has(normalizar(fila[POSICION.transbordo_estado]));
    case 'despacho_corte':
      return valor === '' || valor.startsWith('dc-');
    // Z..AB (comprobante de agencia) se agregaron cuando ya no había hojas
    // con el orden anterior: lo que esté ahí bajo el encabezado de otra
    // columna es de esa otra columna.
    case 'agencia_razon_social':
    case 'agencia_ruc':
    case 'agencia_monto':
    case 'agencia_comprobante':
    case 'custodia_desde':
    case 'doc_cliente':
    case 'observacion_entrega':
    case 'recepcion_fecha':
    case 'recepcion_por':
    case 'recepcion_hora':
    case 'transporte_carga':
    case 'agencia_paga':
      return false;
    default:
      return true;
  }
}

/** Los datos movidos que de verdad están en la fila: { columna: valor }. */
function datosMovidos(fila, movidas) {
  const datos = {};
  for (const [col, i] of Object.entries(movidas)) {
    if (i < ANCHO && esDeSuColumna(fila, i)) continue;
    datos[col] = celda(fila, i);
  }
  // Coordenadas de cierre sin fecha de cierre no son de una entrega (por
  // ejemplo, restos de una columna retirada).
  if (vacia(datos.fecha_cierre)) {
    delete datos.cierre_lat;
    delete datos.cierre_lng;
  }
  return datos;
}

/**
 * La fila con cada dato movido de vuelta en su columna (A..X) y las celdas
 * donde estaba, vacías. Un dato movido reemplaza al de su columna solo si
 * no está vacío.
 */
function filaEnOrden(fila, movidas) {
  const datos = {};
  COLUMNS.forEach((col, i) => {
    datos[col] = celda(fila, i);
  });
  const movidos = datosMovidos(fila, movidas);
  for (const col of Object.keys(movidos)) {
    const i = movidas[col];
    if (i < ANCHO) datos[COLUMNS[i]] = '';
  }
  for (const [col, valor] of Object.entries(movidos)) {
    if (!vacia(valor)) datos[col] = valor;
  }
  if (!ELIMINACIONES_VALIDAS.has(normalizar(datos.eliminacion))) {
    datos.eliminacion = '';
    datos.motivo_eliminacion = '';
  }
  if (!TRANSBORDOS_VALIDOS.has(normalizar(datos.transbordo_estado))) {
    datos.transbordo_estado = '';
    datos.transbordo_a = '';
    datos.transbordo_de = '';
  }
  const nueva = fila.map((v) => (v === undefined || v === null ? '' : v));
  while (nueva.length < ANCHO) nueva.push('');
  COLUMNS.forEach((col, i) => {
    nueva[i] = datos[col];
  });
  for (const i of Object.values(movidas)) {
    if (i >= ANCHO && i < nueva.length) nueva[i] = '';
  }
  return nueva;
}

/**
 * Una guía que quedó corrida a la derecha (por ejemplo, desde la columna V
 * en vez de la A): la fila está vacía hasta donde empieza, ahí está el
 * número de guía y en la celda siguiente un estado válido. Devuelve cuántas
 * columnas está corrida, o 0 si la fila está bien.
 */
function desplazamiento(fila) {
  if (!vacia(fila[0])) return 0;
  const inicio = fila.findIndex((v) => !vacia(v));
  if (inicio <= 0) return 0;
  return ESTADOS_VALIDOS.has(normalizar(fila[inicio + 1])) ? inicio : 0;
}

/** La fila corrida, desde la columna A (las celdas donde estaba, vacías). */
function filaDesdeA(fila, corrida) {
  return [...fila.slice(corrida), ...Array(corrida).fill('')];
}

function mismaFila(a, b) {
  const largo = Math.max(a.length, b.length);
  for (let i = 0; i < largo; i++) {
    if (String(a[i] ?? '') !== String(b[i] ?? '')) return false;
  }
  return true;
}

/**
 * Restos sueltos de una entrega (coordenadas, fecha y foto, sin número de
 * guía) que la versión anterior escribió en una fila vacía: se pasan a la
 * guía entregada sin foto cuya última actualización es esa misma fecha de
 * cierre, si hay exactamente una. Si no, la fila queda como está.
 */
function unirRestoDeEntrega(filas, k, movidas) {
  const movidos = datosMovidos(filas[k], movidas);
  const fecha = String(movidos.fecha_cierre ?? '').trim();
  if (fecha === '' || vacia(movidos.foto_entrega_url)) return false;
  const candidatas = [];
  filas.forEach((fila, i) => {
    if (i === k || vacia(fila[0])) return;
    const entregada = ESTADOS_FINALES.has(normalizar(fila[POSICION.estado]));
    const sinFoto = vacia(fila[POSICION.foto_entrega_url]);
    const mismaFecha = [fila[POSICION.fecha_actualizacion], fila[POSICION.fecha_cierre]]
      .some((v) => String(v ?? '').trim() === fecha);
    if (entregada && sinFoto && mismaFecha) candidatas.push(i);
  });
  if (candidatas.length !== 1) return false;
  const destino = [...filas[candidatas[0]]];
  while (destino.length < ANCHO) destino.push('');
  for (const col of ['cierre_lat', 'cierre_lng', 'fecha_cierre', 'foto_entrega_url']) {
    const valor = movidos[col];
    if (valor !== undefined && !vacia(valor) && vacia(destino[POSICION[col]])) {
      destino[POSICION[col]] = valor;
    }
  }
  filas[candidatas[0]] = destino;
  const resto = [...filas[k]];
  for (const col of Object.keys(movidos)) resto[movidas[col]] = '';
  filas[k] = resto;
  return true;
}

/**
 * Pone la hoja en orden: guías corridas a la derecha de vuelta a la
 * columna A y, si una versión anterior dejó datos en otras columnas (ver
 * columnasMovidas), cada uno de vuelta en la suya. Devuelve las filas en
 * orden, los índices de las que cambiaron y los encabezados a corregir.
 */
function ordenarHoja(encabezados, filasLeidas) {
  const movidas = columnasMovidas(encabezados);
  const hayMovidas = Object.keys(movidas).length > 0;
  const filas = filasLeidas.map((f) => [...(f || [])]);
  const sueltas = [];
  filas.forEach((fila, i) => {
    let nueva = fila;
    const corrida = desplazamiento(nueva);
    if (corrida > 0) nueva = filaDesdeA(nueva, corrida);
    if (hayMovidas) {
      if (vacia(nueva[0])) {
        sueltas.push(i);
        return;
      }
      nueva = filaEnOrden(nueva, movidas);
    }
    filas[i] = nueva;
  });
  for (const i of sueltas) unirRestoDeEntrega(filas, i, movidas);
  const cambiadas = [];
  filas.forEach((fila, i) => {
    if (!mismaFila(fila, filasLeidas[i] || [])) cambiadas.push(i);
  });
  return { filas, cambiadas, encabezados: encabezadosCorregidos(encabezados) };
}

/**
 * Lee todas las guías directamente de la hoja (sin caché). Si la hoja no
 * está en orden (ver ordenarHoja), la ordena con una sola escritura. Las
 * filas sin número de guía (vacías o a medio llenar) se saltan.
 */
async function leerGuiasDeHoja() {
  const sheets = await getSheetsClient();
  const spreadsheetId = requireSheetId();
  await corregirFletes(sheets, spreadsheetId);
  const res = await sheets.spreadsheets.values.get({
    spreadsheetId,
    range: `${SHEET_NAME}!A1:${ULTIMA_COLUMNA}`,
  });
  const valores = res.data.values || [];
  const [encabezados = [], ...filasLeidas] = valores;

  const orden = ordenarHoja(encabezados, filasLeidas);
  const data = orden.cambiadas.map((i) => {
    const numeroDeFila = i + 2; // por el encabezado
    const fila = orden.filas[i];
    return {
      range: `${SHEET_NAME}!A${numeroDeFila}:${letraColumna(fila.length)}${numeroDeFila}`,
      values: [fila],
    };
  });
  if (orden.encabezados) {
    const { desde, valores: nombres } = orden.encabezados;
    data.push({
      range: `${SHEET_NAME}!${letraColumna(desde + 1)}1:${letraColumna(desde + nombres.length)}1`,
      values: [nombres],
    });
  }
  if (data.length > 0) {
    try {
      // Columnas recién agregadas al sistema: puede que la hoja no las tenga.
      if (orden.encabezados) await asegurarAncho(sheets, spreadsheetId, SHEET_NAME);
      await sheets.spreadsheets.values.batchUpdate({
        spreadsheetId,
        requestBody: { valueInputOption: 'RAW', data },
      });
      // La primera vez que la hoja tiene la columna del transporte de carga,
      // queda lista la pestaña para que el administrador escriba la lista.
      if (orden.encabezados?.valores.includes('transporte_carga')) {
        await pestanaTransportes(sheets, spreadsheetId);
      }
      if (orden.cambiadas.length > 0) {
        console.log(
          `Hoja de guías ordenada: filas ${orden.cambiadas.map((i) => i + 2).join(', ')}.`,
        );
      }
    } catch (err) {
      console.error('No se pudo ordenar la hoja de guías:', err.message);
    }
  }

  const guias = [];
  orden.filas.forEach((fila, i) => {
    const guia = rowToGuia(fila, i + 2);
    if (guia.numero_guia !== '') guias.push(guia);
  });
  return guias;
}

/*
 * Caché corta de la hoja de guías. Cada celular pide la lista cada 15-60 s
 * y Google Sheets permite ~60 lecturas por minuto a la cuenta de servicio:
 * sin caché, cada pedido era una lectura. Con ella, la hoja se lee como
 * mucho una vez cada TTL_CACHE_MS por instancia del servidor, y los pedidos
 * que llegan juntos comparten la misma lectura. Cualquier escritura desde
 * esta instancia la borra. Las rutas que escriben (asignar, cambiar estado,
 * rechazar, corregir) leen con { fresco: true }: nunca deciden ni
 * sobrescriben una fila con datos de hace unos segundos.
 */
const TTL_CACHE_MS = 10000;
let cacheGuias = null; // { guias, vence }
let lecturaEnCurso = null;

// Copias: quien llama puede modificar la guía antes de guardarla.
function copiar(guias) {
  return guias.map((g) => ({ ...g }));
}

/** Lee todas las guías (de la caché si es reciente, salvo `fresco`). */
async function listarGuias({ fresco = false } = {}) {
  if (!fresco && cacheGuias && Date.now() < cacheGuias.vence) {
    return copiar(cacheGuias.guias);
  }
  if (!fresco && lecturaEnCurso) return copiar(await lecturaEnCurso);
  const lectura = leerGuiasDeHoja();
  if (!fresco) lecturaEnCurso = lectura;
  try {
    const guias = await lectura;
    cacheGuias = { guias, vence: Date.now() + TTL_CACHE_MS };
    return copiar(guias);
  } finally {
    if (lecturaEnCurso === lectura) lecturaEnCurso = null;
  }
}

function invalidarCacheGuias() {
  cacheGuias = null;
}

function momentoDeRegistro(guia) {
  const t = Date.parse(guia.fecha_creacion || guia.fecha_actualizacion);
  return Number.isNaN(t) ? 0 : t;
}

/**
 * La guía con ese número. Un mismo número puede registrarse más de una
 * vez (con 2 horas de diferencia, ver app.js): se devuelve el registro
 * más reciente.
 */
async function buscarPorNumero(numeroGuia, opciones) {
  const guias = (await listarGuias(opciones)).filter(
    (g) => g.numero_guia === numeroGuia,
  );
  if (guias.length === 0) return null;
  return guias.reduce((a, b) =>
    momentoDeRegistro(b) > momentoDeRegistro(a) ||
    (momentoDeRegistro(b) === momentoDeRegistro(a) && b._row > a._row)
      ? b
      : a,
  );
}

/** Una celda para appendCells, con el mismo tipo que escribiría 'RAW'. */
function celdaNueva(valor) {
  if (typeof valor === 'number' && Number.isFinite(valor)) {
    return { userEnteredValue: { numberValue: valor } };
  }
  if (typeof valor === 'boolean') return { userEnteredValue: { boolValue: valor } };
  return { userEnteredValue: { stringValue: String(valor ?? '') } };
}

/** La fila de una guía nueva: hasta la última celda que tiene algo. */
function filaNueva(guia) {
  const fila = guiaToRow(guia);
  const ultima = fila.findLastIndex((v, i) => i >= POSICION.recepcion_fecha && !vacia(v));
  return fila.slice(0, ultima === -1 ? POSICION.recepcion_fecha : ultima + 1);
}

/**
 * La fila de una guía que se actualiza. Las celdas de recepción van en null
 * (Sheets las deja como están): solo las escribe anotarRecepcion, y así una
 * entrega que tarda en guardarse no borra la recepción que se anotó
 * mientras tanto.
 */
function filaActualizada(guia) {
  const fila = guiaToRow(guia);
  for (const col of COLUMNS_RECEPCION) fila[POSICION[col]] = null;
  // Tampoco se escriben al final las celdas que ya estaban vacías: una
  // pestaña de año puede ser más angosta que la hoja.
  const antes = guia._fila || [];
  while (
    fila.length > POSICION.recepcion_fecha
    && (fila[fila.length - 1] === null
      || (vacia(fila[fila.length - 1]) && vacia(antes[fila.length - 1])))
  ) fila.pop();
  return fila;
}

// El id (gid) de la pestaña de guías, que no cambia.
let idPestanaGuias = null;

/**
 * Agrega guías nuevas en las filas siguientes a la última con datos de la
 * hoja, siempre desde la columna A, con una sola escritura. Usa
 * appendCells: Google lo hace de una vez en su lado, así que las guías que
 * registran varios transportistas al mismo tiempo (desde distintas
 * instancias del servidor) quedan cada una en su fila. (No se calcula la
 * fila libre aquí: dos instancias calculaban la misma y una guía pisaba a
 * la otra. Tampoco se usa values.append: adivina dónde está la tabla y,
 * con datos sueltos a la derecha, pegaba la fila corrida.)
 */
async function crearGuias(guias) {
  if (guias.length === 0) return;
  const sheets = await getSheetsClient();
  const spreadsheetId = requireSheetId();
  if (idPestanaGuias === null) {
    idPestanaGuias = await idDePestana(sheets, spreadsheetId, SHEET_NAME);
  }
  await sheets.spreadsheets.batchUpdate({
    spreadsheetId,
    requestBody: {
      requests: [
        {
          appendCells: {
            sheetId: idPestanaGuias,
            rows: guias.map((guia) => ({ values: filaNueva(guia).map(celdaNueva) })),
            fields: 'userEnteredValue',
          },
        },
      ],
    },
  }).finally(invalidarCacheGuias);
}

function crearGuia(guia) {
  return crearGuias([guia]);
}

/**
 * Sobrescribe varias guías existentes con una sola escritura (cada una
 * en su fila, como actualizarGuia).
 */
async function actualizarGuias(guias) {
  if (guias.length === 0) return;
  const sheets = await getSheetsClient();
  const spreadsheetId = requireSheetId();
  const data = guias.map((guia) => {
    const fila = filaActualizada(guia);
    return {
      range: `${SHEET_NAME}!A${guia._row}:${letraColumna(fila.length)}${guia._row}`,
      values: [fila],
    };
  });
  await sheets.spreadsheets.values.batchUpdate({
    spreadsheetId,
    requestBody: { valueInputOption: 'RAW', data },
  }).finally(invalidarCacheGuias);
}

/**
 * Sobrescribe la fila de una guía existente: A..X con sus datos, las
 * columnas siguientes con lo que ya tenían.
 */
async function actualizarGuia(rowNumber, guia) {
  const sheets = await getSheetsClient();
  const spreadsheetId = requireSheetId();
  const fila = filaActualizada(guia);
  // Una guía archivada se corrige en su pestaña de año, no en la hoja activa.
  const pestana = guia._archivo || SHEET_NAME;
  await sheets.spreadsheets.values.update({
    spreadsheetId,
    range: `'${pestana}'!A${rowNumber}:${letraColumna(fila.length)}${rowNumber}`,
    valueInputOption: 'RAW',
    requestBody: { values: [fila] },
  }).finally(invalidarCacheGuias);
}

/**
 * Anota en la hoja que un almacén recibió la guía (columnas recepcion_*),
 * sin tocar el resto de la fila: el transportista puede estar entregándola
 * en ese mismo momento.
 */
async function anotarRecepcion(guia) {
  const sheets = await getSheetsClient();
  const spreadsheetId = requireSheetId();
  const pestana = guia._archivo || SHEET_NAME;
  // Una pestaña de año creada antes de que hubiera recepciones es más angosta.
  if (guia._archivo) await asegurarAncho(sheets, spreadsheetId, pestana);
  const celdas = { ...guia, ...recepcionACeldas(guia.recepcion_fecha) };
  const desde = letraColumna(POSICION.recepcion_fecha + 1);
  const hasta = letraColumna(POSICION.recepcion_fecha + COLUMNS_RECEPCION.length);
  await sheets.spreadsheets.values.update({
    spreadsheetId,
    range: `'${pestana}'!${desde}${guia._row}:${hasta}${guia._row}`,
    valueInputOption: 'RAW',
    requestBody: { values: [COLUMNS_RECEPCION.map((c) => celdas[c] ?? '')] },
  }).finally(invalidarCacheGuias);
}

function rowToUsuario(row) {
  const usuario = {};
  USUARIOS_COLUMNS.forEach((col, i) => {
    usuario[col] = row[i] ?? '';
  });
  // Google Sheets autoformatea "true"/"false" escrito a mano como
  // "TRUE"/"FALSE" (mayúsculas) al mostrarlo, y la API de Sheets devuelve
  // ese mismo texto formateado — de ahí la comparación insensible a
  // mayúsculas en vez de solo 'true'.
  usuario.activo =
    usuario.activo === true ||
    String(usuario.activo).trim().toLowerCase() === 'true';
  // "Sub administrador" → "sub_administrador".
  usuario.rol = String(usuario.rol).trim().toLowerCase().replace(/\s+/g, '_');
  // "Almacenero": hace lo mismo que un transportista y además recepciona.
  usuario.almacenero = usuario.rol === ROL_ALMACENERO;
  if (usuario.almacenero) usuario.rol = ROLES.TRANSPORTISTA;
  return usuario;
}

// Pestaña "Avisos": un celular por fila, para mandarle recordatorios
// aunque la app esté cerrada. La crea el servidor la primera vez.
const AVISOS_PESTANA = 'Avisos';
const AVISOS_COLUMNAS = ['nombre', 'endpoint', 'p256dh', 'auth', 'actualizado'];

async function leerAvisos(sheets, spreadsheetId) {
  try {
    const res = await sheets.spreadsheets.values.get({
      spreadsheetId,
      range: `'${AVISOS_PESTANA}'!A2:E`,
    });
    return (res.data.values || []).map((f) => ({
      nombre: String(f[0] ?? '').trim(),
      endpoint: String(f[1] ?? '').trim(),
      p256dh: String(f[2] ?? '').trim(),
      auth: String(f[3] ?? '').trim(),
      actualizado: String(f[4] ?? ''),
    }));
  } catch (err) {
    // Sin pestaña todavía: nadie activó los avisos.
    if (err && (err.code === 400 || err.status === 400)) return [];
    throw err;
  }
}

/** Los celulares con avisos activados: [{ nombre, endpoint, p256dh, auth }]. */
async function listarSuscripciones() {
  const sheets = await getSheetsClient();
  const avisos = await leerAvisos(sheets, requireSheetId());
  return avisos.filter((a) => a.endpoint && a.p256dh && a.auth);
}

async function escribirAvisos(sheets, spreadsheetId, filas) {
  await sheets.spreadsheets.values.clear({
    spreadsheetId,
    range: `'${AVISOS_PESTANA}'!A2:E`,
  });
  await sheets.spreadsheets.values.update({
    spreadsheetId,
    range: `'${AVISOS_PESTANA}'!A1:E${filas.length + 1}`,
    valueInputOption: 'RAW',
    requestBody: {
      values: [
        AVISOS_COLUMNAS,
        ...filas.map((a) => [a.nombre, a.endpoint, a.p256dh, a.auth, a.actualizado]),
      ],
    },
  });
}

/**
 * Guarda (o renueva) el celular de [nombre]. Un mismo celular (endpoint)
 * queda una sola vez, a nombre de quien entró último en él.
 */
async function guardarSuscripcion({ nombre, endpoint, p256dh, auth }) {
  const sheets = await getSheetsClient();
  const spreadsheetId = requireSheetId();
  await asegurarPestana(sheets, spreadsheetId, AVISOS_PESTANA);
  const otras = (await leerAvisos(sheets, spreadsheetId)).filter(
    (a) => a.endpoint && a.endpoint !== endpoint,
  );
  otras.push({ nombre, endpoint, p256dh, auth, actualizado: new Date().toISOString() });
  await escribirAvisos(sheets, spreadsheetId, otras);
}

/** Borra esos celulares (se dieron de baja o cerraron sesión). */
async function quitarSuscripciones(endpoints) {
  const fuera = new Set(endpoints);
  if (fuera.size === 0) return;
  const sheets = await getSheetsClient();
  const spreadsheetId = requireSheetId();
  const avisos = await leerAvisos(sheets, spreadsheetId);
  const quedan = avisos.filter((a) => a.endpoint && !fuera.has(a.endpoint));
  if (quedan.length === avisos.length) return;
  await escribirAvisos(sheets, spreadsheetId, quedan);
}

// Pestaña "Kilometraje": una fila por transportista y día (ver
// kilometraje.js). La crea el servidor la primera vez, con sus encabezados
// en el mismo paso: si dos transportistas la estrenan a la vez, el id fijo
// hace que solo una de las dos creaciones pase.
const KM_PESTANA = 'Kilometraje';
const KM_ID = 20261223;
const KM_COLUMNAS = [
  'fecha', 'transportista', 'km_inicial', 'hora_inicial', 'km_final', 'hora_final',
  'recorrido', 'corregido_por',
];

const esSinPestana = (err) => String(err?.message).includes('Unable to parse range');

/** "23/12/2026" (o la fecha que Sheets convirtió a número) → "2026-12-23". */
function diaDeCelda(valor) {
  if (typeof valor === 'number') {
    return new Date(Date.UTC(1899, 11, 30) + Math.floor(valor) * 86400000)
      .toISOString().slice(0, 10);
  }
  const m = /^\s*(\d{1,2})\/(\d{1,2})\/(\d{4})\s*$/.exec(String(valor ?? ''));
  return m ? `${m[3]}-${m[2].padStart(2, '0')}-${m[1].padStart(2, '0')}` : '';
}

function kmDeCelda(valor) {
  if (typeof valor === 'number') return Math.round(valor);
  const cifras = String(valor ?? '').replace(/\D/g, '');
  return cifras ? Number(cifras) : null;
}

/** Los kilometrajes: [{ dia, transportista, km_inicial, ..., _row }]. */
async function listarKilometrajes() {
  const sheets = await getSheetsClient();
  let res;
  try {
    res = await sheets.spreadsheets.values.get({
      spreadsheetId: requireSheetId(),
      range: `'${KM_PESTANA}'!A2:H`,
      valueRenderOption: 'UNFORMATTED_VALUE',
    });
  } catch (err) {
    if (esSinPestana(err)) return []; // Nadie lo puso todavía.
    throw err;
  }
  return (res.data.values || [])
    .map((f, i) => ({
      dia: diaDeCelda(f[0]),
      transportista: String(f[1] ?? '').trim(),
      km_inicial: kmDeCelda(f[2]),
      hora_inicial: String(f[3] ?? ''),
      km_final: kmDeCelda(f[4]),
      hora_final: String(f[5] ?? ''),
      corregido_por: String(f[7] ?? ''),
      _row: i + 2,
    }))
    .filter((r) => r.dia && r.transportista);
}

function filaDeKilometraje(r) {
  const [a, m, d] = r.dia.split('-');
  const recorrido = r.km_final === null ? '' : r.km_final - r.km_inicial;
  return [
    `${d}/${m}/${a}`, r.transportista, r.km_inicial, r.hora_inicial,
    r.km_final ?? '', r.hora_final || '', recorrido, r.corregido_por || '',
  ];
}

const conEncabezados = new Set(); // pestañas ya revisadas

/**
 * A una pestaña que se creó antes de que hubiera una columna nueva (siempre
 * van al final) le escribe el encabezado que le falta.
 */
async function completarEncabezados(sheets, spreadsheetId, sheetId, { titulo, columnas }) {
  if (conEncabezados.has(titulo)) return;
  const { data } = await sheets.spreadsheets.values.get({ spreadsheetId, range: `'${titulo}'!A1:1` });
  const desde = data.values?.[0]?.length ?? 0;
  if (desde > 0 && desde < columnas.length) {
    await sheets.spreadsheets.batchUpdate({
      spreadsheetId,
      requestBody: {
        requests: columnas.slice(desde).map((nombre, i) => escribirCelda(sheetId, 0, desde + i, nombre)),
      },
    });
  }
  conEncabezados.add(titulo);
}

/** El id de una pestaña del servidor; si no existe, la crea (con `filas`, si trae). */
async function idDePestanaPropia(sheets, spreadsheetId, pestana) {
  const { titulo, id: idNuevo, columnas, filas = [] } = pestana;
  const buscar = async () => {
    const res = await sheets.spreadsheets.get({
      spreadsheetId,
      fields: 'sheets.properties(sheetId,title)',
    });
    return (res.data.sheets || []).find((s) => s.properties?.title === titulo)
      ?.properties.sheetId;
  };
  const existente = await buscar();
  if (existente !== undefined) {
    // Que falte un título no impide guardar.
    await completarEncabezados(sheets, spreadsheetId, existente, pestana).catch(console.error);
    return existente;
  }
  try {
    await sheets.spreadsheets.batchUpdate({
      spreadsheetId,
      requestBody: {
        requests: [
          {
            addSheet: {
              properties: {
                sheetId: idNuevo,
                title: titulo,
                gridProperties: { frozenRowCount: 1 },
              },
            },
          },
          {
            appendCells: {
              sheetId: idNuevo,
              rows: [columnas, ...filas].map((f) => ({ values: f.map(celdaNueva) })),
              fields: 'userEnteredValue',
            },
          },
        ],
      },
    });
    return idNuevo;
  } catch (err) {
    // Otra persona la creó en ese mismo momento.
    const id = await buscar();
    if (id === undefined) throw err;
    return id;
  }
}

/** Agrega la fila del día, al final. */
async function crearKilometraje(registro) {
  const sheets = await getSheetsClient();
  const spreadsheetId = requireSheetId();
  const sheetId = await idDePestanaPropia(sheets, spreadsheetId, {
    titulo: KM_PESTANA, id: KM_ID, columnas: KM_COLUMNAS,
  });
  await sheets.spreadsheets.batchUpdate({
    spreadsheetId,
    requestBody: {
      requests: [
        {
          appendCells: {
            sheetId,
            rows: [{ values: filaDeKilometraje(registro).map(celdaNueva) }],
            fields: 'userEnteredValue',
          },
        },
      ],
    },
  });
}

/** Sobrescribe la fila de un registro leído con listarKilometrajes. */
async function actualizarKilometraje(registro) {
  const sheets = await getSheetsClient();
  await sheets.spreadsheets.values.update({
    spreadsheetId: requireSheetId(),
    range: `'${KM_PESTANA}'!A${registro._row}:H${registro._row}`,
    valueInputOption: 'RAW',
    requestBody: { values: [filaDeKilometraje(registro)] },
  });
}

// Pestaña "Transportes": los transportes de carga que elige el almacenero,
// uno por fila (ver transporteCarga.js). Se puede editar a mano.
const TRANSPORTES_PESTANA = 'Transportes';
const TRANSPORTES_ID = 20261224;

const pestanaTransportes = (sheets, spreadsheetId) => idDePestanaPropia(sheets, spreadsheetId, {
  titulo: TRANSPORTES_PESTANA, id: TRANSPORTES_ID, columnas: COLUMNAS_TRANSPORTE,
});

/** Las filas de una pestaña que se llena a mano; ninguna si no existe. */
async function filasAMano(rango) {
  const sheets = await getSheetsClient();
  try {
    return (await sheets.spreadsheets.values.get({
      spreadsheetId: requireSheetId(), range: rango, valueRenderOption: 'UNFORMATTED_VALUE',
    })).data.values || [];
  } catch (err) {
    if (esSinPestana(err)) return [];
    throw err;
  }
}

// Pestaña "Fletes": el tarifario, que se edita a mano (ver fletes.js).
const FLETES_PESTANA = 'Fletes';

/** Las rutas de todos los transportes, con sus tarifas. */
async function listarFletes() {
  const filas = await filasAMano(`'${FLETES_PESTANA}'!A1:AZ`);
  return filas.length === 0 ? [] : leerFletes(filas);
}

/** Cuántos kilos cobra cada transporte por 1 m³. */
const listarTarifasTransporte = async () => leerTransportes(await filasAMano(`'${TRANSPORTES_PESTANA}'!A2:C`));

/** Los nombres de los transportes, en el orden de la hoja y sin repetir. */
async function listarTransportes() {
  const sheets = await getSheetsClient();
  let res;
  try {
    res = await sheets.spreadsheets.values.get({
      spreadsheetId: requireSheetId(),
      range: `'${TRANSPORTES_PESTANA}'!A2:A`,
    });
  } catch (err) {
    if (esSinPestana(err)) return []; // Todavía no se usó ninguno.
    throw err;
  }
  const nombres = (res.data.values || [])
    .map((f) => String(f[0] ?? '').replace(/\s+/g, ' ').trim())
    .filter(Boolean);
  return [...new Set(nombres)];
}

// Pestaña "Agencias": las que salen en el mapa general (ver agencias.js). Se
// edita a mano; si se borran filas no vuelven, solo se llena al crearla.
const AGENCIAS = {
  titulo: 'Agencias', id: 20261229, columnas: COLUMNAS_AGENCIA, filas: AGENCIAS_INICIALES,
};

let completandoAgencias = null; // Dos pedidos a la vez no la completan dos veces.

/** Agrega teléfono y destinos a una pestaña de la primera versión. */
async function completarPestanaAgencias(sheets, spreadsheetId, [encabezado, ...filas]) {
  const { cambios, nuevas } = completarAgencias(filas);
  const sheetId = await idDePestanaPropia(sheets, spreadsheetId, {
    ...AGENCIAS, columnas: encabezado,
  });
  const requests = [
    ...COLUMNAS_AGENCIA.slice(encabezado.length)
      .map((nombre, i) => escribirCelda(sheetId, 0, encabezado.length + i, nombre)),
    ...cambios.flatMap(({ fila, datos }) =>
      datos.map((valor, i) => escribirCelda(sheetId, fila - 1, i, valor))),
  ];
  if (nuevas.length > 0) {
    requests.push({
      appendCells: {
        sheetId,
        rows: nuevas.map((f) => ({ values: f.map(celdaNueva) })),
        fields: 'userEnteredValue',
      },
    });
  }
  await sheets.spreadsheets.batchUpdate({ spreadsheetId, requestBody: { requests } });
}

async function listarAgencias() {
  const sheets = await getSheetsClient();
  const spreadsheetId = requireSheetId();
  const leer = async () => (await sheets.spreadsheets.values.get({
    spreadsheetId, range: `'${AGENCIAS.titulo}'!A1:F`,
  })).data.values || [];
  let filas;
  try {
    filas = await leer();
  } catch (err) {
    if (!esSinPestana(err)) throw err;
    await idDePestanaPropia(sheets, spreadsheetId, AGENCIAS);
    filas = await leer();
  }
  if (filas[0]?.length === 4) {
    try {
      completandoAgencias ??= completarPestanaAgencias(sheets, spreadsheetId, filas);
      await completandoAgencias;
      filas = await leer();
    } catch (err) {
      console.error(err); // El mapa sale con lo que ya había.
    } finally {
      completandoAgencias = null;
    }
  }
  return leerAgencias(filas.slice(1));
}

/** Lee todos los usuarios de la hoja "Usuarios" (login simple). */
async function listarUsuarios() {
  const sheets = await getSheetsClient();
  const spreadsheetId = requireSheetId();
  const res = await sheets.spreadsheets.values.get({
    spreadsheetId,
    range: USUARIOS_DATA_RANGE,
  });
  const rows = res.data.values || [];
  return rows.map(rowToUsuario);
}

function numeroDeHoja(valor) {
  if (typeof valor === 'number') return valor;
  const n = Number(String(valor).trim().replace(',', '.'));
  return Number.isFinite(n) ? n : null;
}

function rowToSucursal(row, rowNumber) {
  const [nombre = '', lat = '', lng = '', radio = ''] = row;
  return {
    nombre: String(nombre).trim(),
    lat: numeroDeHoja(lat),
    lng: numeroDeHoja(lng),
    radio_m: numeroDeHoja(radio),
    _row: rowNumber,
  };
}

// La pestaña "Sucursales" se crea sola la primera vez, para no pedirle al
// usuario un paso manual más en la hoja.
async function crearHojaSucursales(sheets, spreadsheetId) {
  await sheets.spreadsheets.batchUpdate({
    spreadsheetId,
    requestBody: {
      requests: [{ addSheet: { properties: { title: SUCURSALES_SHEET_NAME } } }],
    },
  });
  await sheets.spreadsheets.values.update({
    spreadsheetId,
    range: `${SUCURSALES_SHEET_NAME}!A1`,
    valueInputOption: 'RAW',
    requestBody: { values: [SUCURSALES_COLUMNS] },
  });
}

/** Lee las sucursales (omite filas borradas/vacías). */
async function listarSucursales() {
  const sheets = await getSheetsClient();
  const spreadsheetId = requireSheetId();
  let res;
  try {
    res = await sheets.spreadsheets.values.get({
      spreadsheetId,
      range: SUCURSALES_DATA_RANGE,
    });
  } catch (err) {
    if (!String(err.message).includes('Unable to parse range')) throw err;
    await crearHojaSucursales(sheets, spreadsheetId);
    return [];
  }
  const rows = res.data.values || [];
  return rows
    .map((row, i) => rowToSucursal(row, i + 2))
    .filter((s) => s.nombre && s.lat !== null && s.lng !== null && s.radio_m !== null);
}

function sucursalToRow(sucursal) {
  return [sucursal.nombre, sucursal.lat, sucursal.lng, sucursal.radio_m];
}

/** Crea la sucursal o, si ya existe una con ese nombre, la reemplaza. */
async function guardarSucursal(sucursal) {
  const sheets = await getSheetsClient();
  const spreadsheetId = requireSheetId();
  const existentes = await listarSucursales();
  const existente = existentes.find(
    (s) => s.nombre.toLowerCase() === sucursal.nombre.toLowerCase(),
  );
  if (existente) {
    await sheets.spreadsheets.values.update({
      spreadsheetId,
      range: `${SUCURSALES_SHEET_NAME}!A${existente._row}:D${existente._row}`,
      valueInputOption: 'RAW',
      requestBody: { values: [sucursalToRow({ ...sucursal, nombre: existente.nombre })] },
    });
    return;
  }
  await sheets.spreadsheets.values.append({
    spreadsheetId,
    range: SUCURSALES_DATA_RANGE,
    valueInputOption: 'RAW',
    insertDataOption: 'INSERT_ROWS',
    requestBody: { values: [sucursalToRow(sucursal)] },
  });
}

/** Borra el contenido de la fila (la fila vacía se ignora al listar). */
/** El id numérico (gid) de una pestaña, necesario para borrar filas. */
async function idDePestana(sheets, spreadsheetId, titulo) {
  const res = await sheets.spreadsheets.get({
    spreadsheetId,
    fields: 'sheets.properties(sheetId,title)',
  });
  const pestana = (res.data.sheets || []).find(
    (s) => s.properties && s.properties.title === titulo,
  );
  if (!pestana) throw new Error(`No existe la pestaña "${titulo}".`);
  return pestana.properties.sheetId;
}

/**
 * Borra de la hoja la fila de una guía (las de abajo suben). Antes vuelve a
 * leer esa fila y confirma que sigue siendo la misma guía: si alguien
 * agregó o borró filas entre medio, no borra la equivocada.
 */
async function eliminarGuia(guia) {
  const sheets = await getSheetsClient();
  const spreadsheetId = requireSheetId();
  const rowNumber = guia._row;
  const actual = await sheets.spreadsheets.values.get({
    spreadsheetId,
    range: `${SHEET_NAME}!A${rowNumber}:${ULTIMA_COLUMNA}${rowNumber}`,
  });
  const fila = rowToGuia(((actual.data.values || [])[0]) || [], rowNumber);
  if (
    fila.numero_guia !== guia.numero_guia ||
    fila.fecha_creacion !== guia.fecha_creacion
  ) {
    invalidarCacheGuias();
    throw Object.assign(new Error('La hoja cambió mientras se borraba; inténtalo de nuevo.'), {
      status: 409,
    });
  }
  const sheetId = await idDePestana(sheets, spreadsheetId, SHEET_NAME);
  await sheets.spreadsheets.batchUpdate({
    spreadsheetId,
    requestBody: {
      requests: [
        {
          deleteDimension: {
            range: {
              sheetId,
              dimension: 'ROWS',
              startIndex: rowNumber - 1,
              endIndex: rowNumber,
            },
          },
        },
      ],
    },
  }).finally(invalidarCacheGuias);
}

async function eliminarSucursal(rowNumber) {
  const sheets = await getSheetsClient();
  const spreadsheetId = requireSheetId();
  await sheets.spreadsheets.values.clear({
    spreadsheetId,
    range: `${SUCURSALES_SHEET_NAME}!A${rowNumber}:D${rowNumber}`,
  });
}

// La pestaña "Comunicados" también se crea sola la primera vez.
async function crearHojaComunicados(sheets, spreadsheetId) {
  await sheets.spreadsheets.batchUpdate({
    spreadsheetId,
    requestBody: {
      requests: [{ addSheet: { properties: { title: COMUNICADOS_SHEET_NAME } } }],
    },
  });
  await sheets.spreadsheets.values.update({
    spreadsheetId,
    range: `${COMUNICADOS_SHEET_NAME}!A1`,
    valueInputOption: 'RAW',
    requestBody: { values: [COMUNICADOS_COLUMNS] },
  });
}

/** Los comunicados publicados, del más nuevo al más antiguo. */
async function listarComunicados() {
  const sheets = await getSheetsClient();
  const spreadsheetId = requireSheetId();
  let res;
  try {
    res = await sheets.spreadsheets.values.get({
      spreadsheetId,
      range: COMUNICADOS_DATA_RANGE,
    });
  } catch (err) {
    if (!String(err.message).includes('Unable to parse range')) throw err;
    await crearHojaComunicados(sheets, spreadsheetId);
    return [];
  }
  return (res.data.values || [])
    .map((row, i) => {
      const [id = '', imagenUrl = '', por = '', fecha = '', hasta = ''] = row;
      return {
        id: String(id).trim(),
        imagen_url: String(imagenUrl).trim(),
        publicado_por: String(por).trim(),
        fecha_publicacion: String(fecha).trim(),
        hasta: String(hasta).trim(),
        _row: i + 2,
      };
    })
    .filter((c) => c.id && c.imagen_url)
    .sort((a, b) => b.fecha_publicacion.localeCompare(a.fecha_publicacion));
}

async function agregarComunicado(c) {
  const sheets = await getSheetsClient();
  const spreadsheetId = requireSheetId();
  // Que la pestaña exista antes de agregar la fila.
  await listarComunicados();
  await sheets.spreadsheets.values.append({
    spreadsheetId,
    range: COMUNICADOS_DATA_RANGE,
    valueInputOption: 'RAW',
    insertDataOption: 'INSERT_ROWS',
    requestBody: {
      values: [[c.id, c.imagen_url, c.publicado_por, c.fecha_publicacion, c.hasta || '']],
    },
  });
}

/** Vacía la fila del comunicado (las filas vacías no se listan). */
async function eliminarComunicado(rowNumber) {
  const sheets = await getSheetsClient();
  const spreadsheetId = requireSheetId();
  await sheets.spreadsheets.values.clear({
    spreadsheetId,
    range: `${COMUNICADOS_SHEET_NAME}!A${rowNumber}:E${rowNumber}`,
  });
}

/**
 * Lee las guías de las pestañas de archivo (solo lectura). Cada una tiene la
 * misma estructura que "Guias"; las guías devueltas llevan `_archivo` para
 * que nunca se confundan con las de la hoja activa (no se escriben).
 */
async function listarGuiasArchivadas(titulos, { desde = null, hasta = null } = {}) {
  const sheets = await getSheetsClient();
  const spreadsheetId = requireSheetId();
  const guias = [];
  for (const titulo of titulos) {
    // Solo los años que tocan el rango pedido.
    if (!anioEnRango(anioDePestana(titulo), desde, hasta)) continue;
    // Primero una sola columna (la fecha) para saber qué filas hacen falta.
    const fechas = (
      await sheets.spreadsheets.values.get({
        spreadsheetId,
        range: `'${titulo}'!${LETRA_FECHA_CREACION}2:${LETRA_FECHA_CREACION}`,
      })
    ).data.values || [];
    const lista = fechas.map((f) => (f && f[0]) || '');
    const span = rangoDeFilas(lista, desde, hasta);
    if (span === null) continue;
    // Después solo esas filas, de corrido.
    const res = await sheets.spreadsheets.values.get({
      spreadsheetId,
      range: `'${titulo}'!A${span.primera + 2}:${ULTIMA_COLUMNA}${span.ultima + 2}`,
    });
    (res.data.values || []).forEach((fila, i) => {
      const guia = rowToGuia(fila, span.primera + i + 2);
      if (guia.numero_guia !== '') guias.push({ ...guia, _archivo: titulo });
    });
  }
  return guias;
}

/**
 * Qué hay archivado: { pestanas, ultima }. Las pestañas se reconocen por el
 * nombre ("Guías 2026"); `ultima` es la fecha de la guía archivada más
 * reciente, para no leer el archivo en consultas que empiezan después.
 * Se guarda unos minutos (solo cambia al archivar, y eso la invalida).
 */
const TTL_INFO_ARCHIVO_MS = 10 * 60 * 1000;
let cacheInfoArchivo = null; // { info, vence }

async function infoArchivo() {
  if (cacheInfoArchivo && cacheInfoArchivo.vence > Date.now()) return cacheInfoArchivo.info;
  const sheets = await getSheetsClient();
  const spreadsheetId = requireSheetId();
  const res = await sheets.spreadsheets.get({
    spreadsheetId,
    fields: 'sheets.properties.title',
  });
  const pestanas = (res.data.sheets || [])
    .map((s) => s.properties.title)
    .filter(esPestanaArchivo)
    .sort();
  let ultima = null;
  if (pestanas.length > 0) {
    // La del año más reciente tiene la última guía archivada.
    const fechas = (
      await sheets.spreadsheets.values.get({
        spreadsheetId,
        range: `'${pestanas[pestanas.length - 1]}'!${LETRA_FECHA_CREACION}2:${LETRA_FECHA_CREACION}`,
      })
    ).data.values || [];
    for (const f of fechas) {
      const t = Date.parse((f && f[0]) || '');
      if (Number.isFinite(t) && (ultima === null || t > ultima)) ultima = t;
    }
  }
  const info = { pestanas, ultima };
  cacheInfoArchivo = { info, vence: Date.now() + TTL_INFO_ARCHIVO_MS };
  return info;
}

function invalidarInfoArchivo() {
  cacheInfoArchivo = null;
}

async function asegurarPestana(sheets, spreadsheetId, titulo) {
  const res = await sheets.spreadsheets.get({
    spreadsheetId,
    fields: 'sheets.properties(sheetId,title,gridProperties(rowCount,columnCount))',
  });
  const existente = (res.data.sheets || []).find((s) => s.properties?.title === titulo);
  if (existente) return existente.properties;
  const nueva = await sheets.spreadsheets.batchUpdate({
    spreadsheetId,
    requestBody: { requests: [{ addSheet: { properties: { title: titulo } } }] },
  });
  return nueva.data?.replies?.[0]?.addSheet?.properties;
}

// Filas de más al agrandar una pestaña de año, para no hacerlo cada noche.
const FILAS_DE_MAS = 1000;

/**
 * Google Sheets no deja escribir fuera de la cuadrícula de la pestaña (al
 * crearla trae 1000 filas y 26 columnas): si lo que se va a copiar no
 * entra, primero le agrega filas o columnas al final.
 */
async function agrandarSiHaceFalta(sheets, spreadsheetId, props, filas, columnas) {
  const grid = props?.gridProperties;
  if (props?.sheetId == null || !grid) return;
  const requests = [];
  if (filas > (grid.rowCount ?? 0)) {
    requests.push({
      appendDimension: {
        sheetId: props.sheetId,
        dimension: 'ROWS',
        length: filas - (grid.rowCount ?? 0) + FILAS_DE_MAS,
      },
    });
  }
  if (columnas > (grid.columnCount ?? 0)) {
    requests.push({
      appendDimension: {
        sheetId: props.sheetId,
        dimension: 'COLUMNS',
        length: columnas - (grid.columnCount ?? 0),
      },
    });
  }
  if (requests.length) {
    await sheets.spreadsheets.batchUpdate({ spreadsheetId, requestBody: { requests } });
  }
}

/** Que la pestaña tenga todas las columnas del sistema (Sheets no la agranda sola). */
async function asegurarAncho(sheets, spreadsheetId, titulo) {
  const res = await sheets.spreadsheets.get({
    spreadsheetId,
    fields: 'sheets.properties(sheetId,title,gridProperties(rowCount,columnCount))',
  });
  const props = (res.data.sheets || []).find((s) => s.properties?.title === titulo)?.properties;
  await agrandarSiHaceFalta(sheets, spreadsheetId, props, 0, ANCHO);
}

const claveGuia = (numero, fecha) => `${numero}|${fecha}`;

/** Filas a borrar → rangos de filas seguidas, de abajo hacia arriba. */
function rangosParaBorrar(filas) {
  const orden = [...new Set(filas)].sort((a, b) => b - a);
  const rangos = [];
  for (const fila of orden) {
    const ultimo = rangos[rangos.length - 1];
    if (ultimo && ultimo.inicio === fila + 1) ultimo.inicio = fila;
    else rangos.push({ inicio: fila, fin: fila });
  }
  return rangos;
}

/**
 * Pasa a las pestañas de año las guías cerradas anteriores a `hasta`
 * (AAAA-MM-DD). Sin `ejecutar` solo cuenta lo que movería.
 *
 * Con ejecutar: copia las filas a "Guías AAAA" (las que ya estaban copiadas
 * de un intento anterior no se repiten), vuelve a leer la hoja activa y solo
 * entonces borra esas filas. Si entre medio la hoja cambió (alguien
 * registró, editó o borró), no borra nada y avisa: se puede repetir sin
 * duplicar. Conviene hacerlo de noche, sin nadie usando la app.
 */
async function archivarGuias(hasta, { ejecutar = false } = {}) {
  const sheets = await getSheetsClient();
  const spreadsheetId = requireSheetId();
  const seleccion = seleccionarParaArchivar(await listarGuias({ fresco: true }), hasta);
  const grupos = agruparPorAnio(seleccion);
  const plan = Object.fromEntries(
    Object.entries(grupos).map(([anio, lista]) => [pestanaDeAnio(anio), lista.length]),
  );
  if (!ejecutar) return { ejecutar: false, total: seleccion.length, porPestana: plan };
  if (seleccion.length === 0) return { ejecutar: true, total: 0, porPestana: plan };

  const comprobar = async () => {
    const actuales = new Map(
      (await listarGuias({ fresco: true })).map((g) => [g._row, g]),
    );
    for (const g of seleccion) {
      const ahora = actuales.get(g._row);
      if (!ahora || ahora.numero_guia !== g.numero_guia || ahora.fecha_creacion !== g.fecha_creacion) {
        throw Object.assign(
          new Error('La hoja cambió mientras se archivaba; no se borró nada. Vuelve a intentarlo.'),
          { status: 409 },
        );
      }
    }
  };

  await comprobar();
  const encabezado = (
    await sheets.spreadsheets.values.get({
      spreadsheetId,
      range: `${SHEET_NAME}!A1:${ULTIMA_COLUMNA}1`,
    })
  ).data.values?.[0] || [];

  for (const [anio, lista] of Object.entries(grupos)) {
    const titulo = pestanaDeAnio(anio);
    const props = await asegurarPestana(sheets, spreadsheetId, titulo);
    const usadas = (
      await sheets.spreadsheets.values.get({
        spreadsheetId,
        range: `'${titulo}'!A:${LETRA_FECHA_CREACION}`,
      })
    ).data.values || [];
    // Las que ya se copiaron en un intento anterior no se repiten.
    const yaCopiadas = new Set(
      usadas.map((f) => claveGuia(f[0], f[COLUMNS.indexOf('fecha_creacion')])),
    );
    const filas = lista
      .filter((g) => !yaCopiadas.has(claveGuia(g.numero_guia, g.fecha_creacion)))
      .map((g) => filaNueva(g));
    const datos = [];
    if (usadas.length === 0) datos.push(encabezado);
    datos.push(...filas);
    if (datos.length === 0) continue;
    const ancho = Math.max(...datos.map((f) => f.length));
    const pad = (f) => [...f, ...Array(ancho - f.length).fill('')];
    const primera = usadas.length + 1;
    await agrandarSiHaceFalta(
      sheets,
      spreadsheetId,
      props,
      primera + datos.length - 1,
      ancho,
    );
    await sheets.spreadsheets.values.update({
      spreadsheetId,
      range: `'${titulo}'!A${primera}:${letraColumna(ancho)}${primera + datos.length - 1}`,
      valueInputOption: 'RAW',
      requestBody: { values: datos.map(pad) },
    });
  }
  invalidarInfoArchivo();

  // Antes de borrar, la hoja activa tiene que seguir igual que al copiar.
  await comprobar();
  const idHoja = await idDePestana(sheets, spreadsheetId, SHEET_NAME);
  const requests = rangosParaBorrar(seleccion.map((g) => g._row)).map(({ inicio, fin }) => ({
    deleteDimension: {
      range: { sheetId: idHoja, dimension: 'ROWS', startIndex: inicio - 1, endIndex: fin },
    },
  }));
  await sheets.spreadsheets.batchUpdate({ spreadsheetId, requestBody: { requests } })
    .finally(invalidarCacheGuias);
  return { ejecutar: true, total: seleccion.length, porPestana: plan };
}

/**
 * Despachos de la hoja externa "Despachos Ate" registrados entre `desde` y
 * `hasta` (ms). Solo lectura. Primero la columna de fechas (guardada unos
 * minutos) para saber qué filas hacen falta; luego solo esas filas.
 */
/**
 * Despachos de la hoja externa "Despachos Ate" registrados entre `desde` y
 * `hasta` (ms). Solo lectura. Lee la columna de fechas y después solo las
 * filas del rango. La columna de fechas y el encabezado se guardan un rato
 * para no leer dos veces en cada búsqueda: una fila nueva puede tardar hasta
 * TTL_FECHAS_DESPACHOS_MS en aparecer.
 */
// Por hoja (Ate, Santa Clara): el encabezado y la columna de fechas, para no
// leerlos en cada búsqueda.
const cacheDespachos = new Map(); // id → { pestana, cols, vence, fechas, fechasVencen }
const TTL_ENCABEZADO_MS = 10 * 60 * 1000;
const TTL_FECHAS_DESPACHOS_MS = 60 * 1000;

/** El nombre de la pestaña con ese gid (el número tras "gid=" en el enlace). */
async function pestanaPorGid(sheets, spreadsheetId, gid) {
  const res = await sheets.spreadsheets.get({
    spreadsheetId,
    fields: 'sheets.properties(sheetId,title)',
  });
  const hoja = (res.data.sheets || []).find((h) => h.properties?.sheetId === gid);
  if (!hoja) throw new Error(`No se encontró la pestaña (gid ${gid}) de la hoja de despachos.`);
  return hoja.properties.title;
}

async function listarDespachos(opciones = {}) {
  try {
    const lista = await leerDespachos(opciones);
    if (!fuenteDespachos(opciones.fuente).propia || lista.length === 0) return lista;
    // Lo de su consolidado, y sin los de hojas anuladas; si eso no se puede
    // leer, salen como están.
    const oVacio = (promesa) => promesa.catch((err) => {
      console.error(err);
      return [];
    });
    const [consolidados, hojas] = await Promise.all([
      lista.some((d) => d.consolidado) ? oVacio(listarConsolidados(opciones)) : [],
      oVacio(listarHojasDespacho(opciones)),
    ]);
    return completarTraslados(lista, consolidados, hojas);
  } catch (err) {
    // La pestaña "Traslados" la crea el primer traslado.
    if (fuenteDespachos(opciones.fuente).propia && esSinPestana(err)) return [];
    throw err;
  }
}

async function leerDespachos({ desde = null, hasta = null, fuente = 'ate', fresco = false } = {}) {
  const sheets = await getSheetsClient();
  const origen = fuenteDespachos(fuente);
  const spreadsheetId = origen.sheetId();
  const opciones = { valueRenderOption: 'UNFORMATTED_VALUE', dateTimeRenderOption: 'SERIAL_NUMBER' };
  let cache = cacheDespachos.get(origen.id);
  if (!cache || cache.vence <= Date.now()) {
    const titulo = origen.gid ? await pestanaPorGid(sheets, spreadsheetId, origen.gid()) : origen.pestana;
    const encabezado = (
      await sheets.spreadsheets.values.get({ spreadsheetId, range: `'${titulo}'!1:1` })
    ).data.values?.[0] || [];
    cache = {
      pestana: `'${titulo}'`,
      cols: origen.propia
        ? columnasTraslados(encabezado)
        : columnasDespachos(encabezado, origen.nombre, titulo),
      vence: Date.now() + TTL_ENCABEZADO_MS,
    };
    cacheDespachos.set(origen.id, cache);
  }
  const { cols, pestana } = cache;
  if (fresco || !cache.fechas || cache.fechasVencen <= Date.now()) {
    const letra = letraColumna(cols.fecha + 1);
    const leidas = (
      await sheets.spreadsheets.values.get({
        spreadsheetId,
        range: `${pestana}!${letra}2:${letra}`,
        ...opciones,
      })
    ).data.values || [];
    cache.fechas = leidas.map((f) => (f && f[0]) ?? '');
    cache.fechasVencen = Date.now() + TTL_FECHAS_DESPACHOS_MS;
  }
  const span = filasDelRango(cache.fechas, desde, hasta);
  if (span === null) return [];
  const ultimaCol = letraColumna(Math.max(...Object.values(cols)) + 1);
  const res = await sheets.spreadsheets.values.get({
    spreadsheetId,
    range: `${pestana}!A${span.primera + 2}:${ultimaCol}${span.ultima + 2}`,
    ...opciones,
  });
  // Dentro del tramo puede quedar alguna fila de otro día: se descarta.
  return filasADespachos(res.data.values || [], cols, origen.id).filter((d) => {
    const t = Date.parse(d.fecha);
    return (desde === null || t >= desde) && (hasta === null || t < hasta);
  });
}

// Los despachos recientes por número de guía, para la recepción: una lista
// por hoja, que se lee una sola vez para todas las guías que se recepcionan
// en ese rato.
const DESPACHOS_RECIENTES_MS = 30 * 24 * 60 * 60 * 1000;
const TTL_INDICE_DESPACHOS_MS = 5 * 60 * 1000;
const TRASLADOS_ID = 20261225;
const indiceDespachos = new Map(); // id → { vence, porNumero: Promise<Map> }

function despachosPorNumero(fuente) {
  const guardado = indiceDespachos.get(fuente);
  if (guardado && guardado.vence > Date.now()) return guardado.porNumero;
  const porNumero = listarDespachos({ desde: Date.now() - DESPACHOS_RECIENTES_MS, fuente })
    .then((lista) => {
      const mapa = new Map();
      for (const d of lista) {
        const clave = claveNumero(d.numero_guia);
        if (mapa.has(clave)) mapa.get(clave).push(d);
        else mapa.set(clave, [d]);
      }
      return mapa;
    });
  const entrada = { vence: Date.now() + TTL_INDICE_DESPACHOS_MS, porNumero };
  indiceDespachos.set(fuente, entrada);
  // Si falló, la próxima vez se intenta de nuevo.
  porNumero.catch(() => {
    if (indiceDespachos.get(fuente) === entrada) indiceDespachos.delete(fuente);
  });
  return porNumero;
}

const olvidarTraslados = () => {
  cacheDespachos.delete('traslado');
  indiceDespachos.delete('traslado');
  cacheRegistros.clear();
};

const pestanaTraslados = (sheets, spreadsheetId) => idDePestanaPropia(sheets, spreadsheetId, {
  titulo: fuenteDespachos('traslado').pestana, id: TRASLADOS_ID, columnas: COLUMNAS_TRASLADO,
});

const agregarFilas = (sheetId, filas) => ({
  appendCells: {
    sheetId, rows: filas.map((f) => ({ values: f.map(celdaNueva) })), fields: 'userEnteredValue',
  },
});

const escribirCelda = (sheetId, fila, columna, valor) => ({
  updateCells: {
    range: {
      sheetId, startRowIndex: fila, endRowIndex: fila + 1, startColumnIndex: columna, endColumnIndex: columna + 1,
    },
    rows: [{ values: [celdaNueva(valor)] }],
    fields: 'userEnteredValue',
  },
});

/** Guarda los traslados al final de su pestaña (la crea si hace falta). */
async function crearTraslados(traslados) {
  const sheets = await getSheetsClient();
  const spreadsheetId = requireSheetId();
  const sheetId = await pestanaTraslados(sheets, spreadsheetId);
  await sheets.spreadsheets.batchUpdate({
    spreadsheetId, requestBody: { requests: [agregarFilas(sheetId, traslados.map(filaDeTraslado))] },
  }).finally(olvidarTraslados);
}

// Las pestañas con código correlativo (ver hojaDespacho.js). Se leen enteras:
// son pocas filas (una por consolidado o por hoja impresa).
const CONSOLIDADOS = {
  titulo: 'Consolidados', id: 20261226, columnas: COLUMNAS_CONSOLIDADO, prefijo: 'CONS',
};
const HOJAS_DESPACHO = { titulo: 'Despachos', id: 20261227, columnas: COLUMNAS_HOJA, prefijo: 'DESP' };
const TTL_REGISTROS_MS = 60 * 1000;
const cacheRegistros = new Map(); // título → { vence, filas }

async function filasDeRegistro({ titulo, columnas }, { fresco = false } = {}) {
  const guardado = cacheRegistros.get(titulo);
  if (!fresco && guardado && guardado.vence > Date.now()) return guardado.filas;
  const sheets = await getSheetsClient();
  let filas = [];
  try {
    filas = (await sheets.spreadsheets.values.get({
      spreadsheetId: requireSheetId(),
      range: `'${titulo}'!A2:${letraColumna(columnas.length)}`,
      valueRenderOption: 'UNFORMATTED_VALUE',
      dateTimeRenderOption: 'SERIAL_NUMBER',
    })).data.values || [];
  } catch (err) {
    if (!esSinPestana(err)) throw err; // La crea el primero.
  }
  cacheRegistros.set(titulo, { vence: Date.now() + TTL_REGISTROS_MS, filas });
  return filas;
}

const listarConsolidados = async (opciones) =>
  (await filasDeRegistro(CONSOLIDADOS, opciones)).map(leerConsolidado);
const listarHojasDespacho = async (opciones) =>
  (await filasDeRegistro(HOJAS_DESPACHO, opciones)).map(leerHoja);

/**
 * Agrega una fila y le da su código correlativo, sin candado: primero se
 * agrega (Google pone cada una en su fila aunque lleguen dos a la vez) y el
 * código sale de la posición. El código se escribe junto con [cambios], en
 * una sola escritura: una fila con código está completa. Con un [id] que ya
 * lo tiene (un reintento) no se repite nada. [cambios] recibe
 * { sheetId, codigo, filas, i } y devuelve los pedidos.
 */
async function registrarConCodigo(registro, id, fila, cambios) {
  const sheets = await getSheetsClient();
  const spreadsheetId = requireSheetId();
  const buscar = async () => {
    const filas = await filasDeRegistro(registro, { fresco: true });
    return { filas, i: filas.findIndex((f) => String(f[registro.columnas.indexOf('Id')] ?? '') === id) };
  };
  let { filas, i } = await buscar();
  if (i >= 0 && filas[i][0]) return filas[i][0];
  const sheetId = await idDePestanaPropia(sheets, spreadsheetId, registro);
  if (i < 0) {
    await sheets.spreadsheets.batchUpdate({
      spreadsheetId, requestBody: { requests: [agregarFilas(sheetId, [fila])] },
    });
    ({ filas, i } = await buscar());
    if (i < 0) throw new Error(`No se guardó la fila en "${registro.titulo}".`);
  }
  const codigo = codigoDeFila(filas, i, registro.prefijo);
  try {
    const otros = await cambios({ sheetId, codigo, filas, i });
    await sheets.spreadsheets.batchUpdate({
      spreadsheetId,
      // La fila 0 es la de encabezados.
      requestBody: { requests: [escribirCelda(sheetId, i + 1, 0, codigo), ...otros] },
    });
  } finally {
    olvidarTraslados();
  }
  return codigo;
}

/** Guarda un consolidado con todas sus guías. Devuelve su código. */
async function crearConsolidado(lote, traslados) {
  return registrarConCodigo(
    CONSOLIDADOS, lote.id, filaDeConsolidado(lote, traslados),
    async ({ codigo }) => {
      const sheetId = await pestanaTraslados(await getSheetsClient(), requireSheetId());
      return [agregarFilas(sheetId, traslados.map((t) => filaDeTraslado({ ...t, consolidado: codigo })))];
    },
  );
}

/** Crea una hoja de despacho, todavía sin guías. Devuelve su código. */
const crearHojaDespacho = (hoja) =>
  registrarConCodigo(HOJAS_DESPACHO, hoja.id, filaDeHoja(hoja), async () => []);

/** Escribe en celdas de la fila de una hoja: [[columna, valor], ...]. */
async function escribirEnHoja(codigo, celdas) {
  const hojas = await listarHojasDespacho({ fresco: true });
  const i = hojas.findIndex((h) => h.codigo === codigo);
  if (i < 0) throw new Error(`No existe la hoja ${codigo}.`);
  const sheets = await getSheetsClient();
  const spreadsheetId = requireSheetId();
  const sheetId = await idDePestanaPropia(sheets, spreadsheetId, HOJAS_DESPACHO);
  await sheets.spreadsheets.batchUpdate({
    spreadsheetId,
    requestBody: { requests: celdas.map(([columna, valor]) => escribirCelda(sheetId, i + 1, columna, valor)) },
  }).finally(olvidarTraslados);
}

/** Pone al día la hora, las guías y los totales de una hoja (las que se ven en el Excel). */
const actualizarHojaDespacho = (hoja, filas) => escribirEnHoja(
  hoja.codigo,
  // Ni el código, ni el estado, ni el id.
  filaDeHoja(hoja, filas).map((valor, columna) => [columna, valor])
    .filter(([columna]) => columna > 0 && !['Estado', 'Id'].includes(COLUMNAS_HOJA[columna])),
);

/** Marca una hoja como anulada: sus guías dejan de contar como despachadas. */
const anularHojaDespacho = (codigo, estado) => escribirEnHoja(codigo, [[COL_ESTADO_HOJA, estado]]);

/**
 * Los despachos de una guía en las hojas de despachos (Ate, Santa Clara y
 * los traslados) de los últimos 30 días. Si una hoja no se puede leer, salen los de la otra.
 */
async function buscarDespachos(numero) {
  const clave = claveNumero(numero);
  const leidas = await Promise.allSettled(FUENTES_DESPACHOS.map((f) => despachosPorNumero(f.id)));
  return leidas.flatMap((r) => {
    if (r.status === 'fulfilled') return r.value.get(clave) || [];
    console.error(r.reason);
    return [];
  });
}

module.exports = {
  getAuthOptions,
  buscarDespachos,
  listarDespachos,
  crearTraslados,
  crearConsolidado,
  listarFletes,
  listarTarifasTransporte,
  listarHojasDespacho,
  crearHojaDespacho,
  actualizarHojaDespacho,
  anularHojaDespacho,
  listarGuiasArchivadas,
  infoArchivo,
  archivarGuias,
  rangosParaBorrar,
  agrandarSiHaceFalta,
  listarSucursales,
  guardarSucursal,
  eliminarSucursal,
  listarComunicados,
  agregarComunicado,
  eliminarComunicado,
  rowToSucursal,
  listarGuias,
  invalidarCacheGuias,
  buscarPorNumero,
  crearGuia,
  crearGuias,
  actualizarGuia,
  actualizarGuias,
  anotarRecepcion,
  eliminarGuia,
  listarUsuarios,
  listarSuscripciones,
  guardarSuscripcion,
  quitarSuscripciones,
  listarKilometrajes,
  crearKilometraje,
  actualizarKilometraje,
  listarTransportes,
  listarAgencias,
  // Exportadas además para poder testear el parseo sin credenciales reales.
  rowToUsuario,
  rowToGuia,
  guiaToRow,
  ordenarHoja,
  letraColumna,
};
