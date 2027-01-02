const express = require('express');
const cors = require('cors');
const {
  ESTADOS,
  ESTADOS_FINALES,
  ESTADOS_CERRADOS,
  ELIMINACION,
  TIPOS_ENTREGA,
  pagadorAgencia,
  ROLES,
  TRANSBORDO,
} = require('./columns');
const repo = require('./sheetsRepository');
const {
  leerGuiaConIA,
  esGuiaDeIpesa,
  leerNumeroGuia,
  leerComprobante,
  comprobanteDe,
  hayComprobante,
} = require('./ocrAgente');
const fotos = require('./fotos');
const { documentoCliente, DOC_POR_CORREO } = require('./documentoCliente');
const { hacenFaltaArchivo, corteMaximo } = require('./archivo');
const {
  claveGuia,
  despachosNuevos,
  sinRepetirTraslados,
  almacenDeDespacho,
  bultosDe,
  pesoDe,
  volumenDe,
  partesPeru,
  FUENTES_DESPACHOS,
} = require('./despachos');
const { soloRecibida, revisarRecepcion, despachoQueLlega } = require('./recepcion');
const auth = require('./auth');
const tercero = require('./tercero');
const kilometraje = require('./kilometraje');
const transporteCarga = require('./transporteCarga');
const hojaDespacho = require('./hojaDespacho');
const { tarifarioDe, fleteDe } = require('./fletes');
const { leerTraslado } = require('./lecturaTraslado');
const avisos = require('./avisos');

const app = express();
// Sin decir qué servidor es, y sin que el navegador adivine el tipo de lo
// que se le manda.
app.disable('x-powered-by');
app.use((_req, res, next) => {
  res.set('X-Content-Type-Options', 'nosniff');
  next();
});
// maxAge: el navegador recuerda el permiso (OPTIONS) de cada consulta en vez
// de pedirlo antes de cada una; sin esto era la mitad de las consultas. Cada
// navegador lo recorta a su máximo (Chrome, 2 horas).
app.use(cors({ origin: true, maxAge: 86400 }));
// Límite alto: el body incluye la foto en base64 (/ocr/leer-guia, y la foto
// de la entrega al cliente que se guarda). Vercel corta en 4,5 MB.
app.use(express.json({ limit: '8mb' }));

// Rutas que no piden sesión: el login, el chequeo de salud y el archivo
// automático (que tiene su propia clave, CRON_SECRET). Las del transporte
// tercero no tienen cuenta: ven y tocan solo sus guías (ver tercero.js).
const RUTAS_PUBLICAS = new Set([
  '/health',
  '/auth/login',
  '/cron/archivo',
  '/cron/recordatorio',
  '/tercero/leer',
  '/tercero/guias',
  '/tercero/pendientes',
  '/tercero/entregar',
]);

// Toda otra ruta exige el token del login (ver auth.js). El equipo
// comercial solo consulta: no puede cambiar nada.
app.use((req, res, next) => {
  if (req.method === 'OPTIONS' || RUTAS_PUBLICAS.has(req.path)) return next();
  const [tipo, token] = String(req.headers.authorization || '').split(' ');
  const usuario = tipo === 'Bearer' ? auth.leerToken(token) : null;
  if (!usuario) {
    return res.status(401).json({ error: 'Tu sesión venció. Ingresa de nuevo.' });
  }
  if (usuario.rol === ROLES.COMERCIAL && req.method !== 'GET') {
    return res.status(403).json({ error: 'Tu cuenta solo puede consultar guías.' });
  }
  req.usuario = usuario;
  next();
});

/** Para las rutas que solo puede usar el administrador. */
function soloAdministrador(req, res, next) {
  if (req.usuario?.rol === ROLES.ADMINISTRADOR) return next();
  res.status(403).json({ error: 'Solo el administrador puede hacer esto.' });
}

// Administrador y sub administrador (al sub administrador, el middleware de
// abajo ya lo limita a las guías de sus transportistas).
const ROLES_ADMIN = new Set([ROLES.ADMINISTRADOR, ROLES.SUB_ADMINISTRADOR]);
const esAdmin = (req) => ROLES_ADMIN.has(req.usuario?.rol);
const esTransportista = (req) => req.usuario?.rol === ROLES.TRANSPORTISTA;

/** Para las rutas de corrección del panel (administrador o sub administrador). */
function soloAdministradores(req, res, next) {
  if (esAdmin(req)) return next();
  res.status(403).json({ error: 'Solo el administrador puede hacer esto.' });
}

/**
 * ¿Puede cambiar esta guía? El transportista, solo las suyas: el nombre
 * sale de su sesión, nunca de lo que mande la app.
 */
function puedeTocar(req, guia) {
  if (esAdmin(req)) return true;
  return esTransportista(req) && mismoNombre(guia.transportista, req.usuario.nombre);
}

const NO_ES_TUYA = { error: 'Esta guía no es tuya.' };

/** Las guías que registra un transportista van a su nombre (el de la sesión). */
function aSuNombre(req, guias) {
  if (!esTransportista(req) || !Array.isArray(guias)) return;
  for (const g of guias) {
    if (g && typeof g === 'object') g.transportista = req.usuario.nombre;
  }
}

// El sub administrador hace lo mismo que el administrador con las guías,
// pero solo con las de sus transportistas. Lo demás (registrar, sucursales,
// archivo, regularización, fotos) no le toca. Ver solo, sí: Rastrear busca
// cualquier guía. Los comunicados del equipo comercial sí los maneja (el
// Encargado Lima los publica).
const RUTA_GUIA = /^\/guias\/([^/]+)(?:\/|$)/;
const NO_SON_GUIAS = new Set(['lote', 'regularizar', 'transportista']);
app.use(async (req, res, next) => {
  if (req.usuario?.rol !== ROLES.SUB_ADMINISTRADOR || req.method === 'GET') return next();
  if (/^\/comunicados(\/|$)/.test(req.path)) return next();
  try {
    const ruta = RUTA_GUIA.exec(req.path);
    const numero = ruta ? decodeURIComponent(ruta[1]) : null;
    if (!numero || NO_SON_GUIAS.has(numero)) {
      return res.status(403).json({ error: 'Tu cuenta no puede hacer esto.' });
    }
    const guias = (await repo.listarGuias()).filter((g) => g.numero_guia === numero);
    if (guias.length === 0) {
      const archivada = await buscarRegistro(numero);
      if (archivada) guias.push(archivada);
    }
    // Si no existe, la ruta responde que no la encontró.
    if (guias.length === 0) return next();
    const equipo = await equipoDe(req.usuario.nombre);
    if (!guias.some((g) => equipo.some((n) => mismoNombre(n, g.transportista)))) {
      return res.status(403).json({
        error: 'Esta guía es de un transportista que no está a tu cargo.',
      });
    }
    next();
  } catch (err) {
    next(err);
  }
});

const ESTADOS_VALIDOS = new Set(Object.values(ESTADOS));
// "Entre sucursales" ya no se ofrece: la sucursal se detecta sola por GPS
// (origen al registrar, destino al entregar). Las guías antiguas de ese tipo
// se siguen leyendo y se pueden terminar, pero no se crean nuevas.
const TIPOS_VALIDOS = new Set(
  Object.values(TIPOS_ENTREGA).filter((t) => t !== TIPOS_ENTREGA.ENTRE_SUCURSALES),
);
const AVISO_SIN_TRASLADOS =
  'Ya no se registran traslados entre sucursales: elige cliente final o agencia.';
function tipoInvalido(tipoEntrega) {
  return tipoEntrega === TIPOS_ENTREGA.ENTRE_SUCURSALES
    ? AVISO_SIN_TRASLADOS
    : `tipoEntrega inválido: ${tipoEntrega}`;
}
const ROLES_VALIDOS = new Set(Object.values(ROLES));

// Perú está en UTC-5 todo el año (sin horario de verano).
const DESFASE_PERU_MS = 5 * 60 * 60 * 1000;

// El mismo transportista que vuelve a registrar una guía suya el mismo día
// (o antes de estos minutos, si cambió el día) tiene que confirmarlo.
const ESPERA_REGISTRO_MS = 20 * 60 * 1000;
// Código del error de guía repetida: la app pregunta si registrarla igual.
const CODIGO_REPETIDA = 'repetida_hoy';

/** "2026-11-08": el día en Perú de ese instante. */
function diaPeru(ms) {
  return new Date(ms - DESFASE_PERU_MS).toISOString().slice(0, 10);
}

/** "14:35" en hora de Perú (el servidor corre en UTC). */
function horaPeru(ms) {
  return new Date(ms).toLocaleTimeString('es-PE', {
    timeZone: 'America/Lima',
    hour: '2-digit',
    minute: '2-digit',
    hour12: false,
  });
}

/**
 * NOTA DE SEGURIDAD: /auth/login compara nombre + PIN contra la hoja
 * "Usuarios" (el PIN está en texto plano en la hoja) y entrega un token
 * firmado que vence en 12 horas (ver auth.js). Todas las demás rutas,
 * salvo /health y el archivo automático, exigen ese token; algunas,
 * además, el rol de administrador. Tras varios PIN equivocados seguidos,
 * ese nombre queda bloqueado unos minutos.
 */

function distanciaMetros(lat1, lng1, lat2, lng2) {
  const rad = (g) => (g * Math.PI) / 180;
  const dLat = rad(lat2 - lat1);
  const dLng = rad(lng2 - lng1);
  const a =
    Math.sin(dLat / 2) ** 2 +
    Math.cos(rad(lat1)) * Math.cos(rad(lat2)) * Math.sin(dLng / 2) ** 2;
  return 2 * 6371000 * Math.asin(Math.sqrt(a));
}

/** La sucursal cuyo perímetro contiene el punto (la más cercana si hay varias). */
function sucursalEnPunto(sucursales, lat, lng) {
  let mejor = null;
  let menor = Infinity;
  for (const s of sucursales || []) {
    if (typeof s.lat !== 'number' || typeof s.lng !== 'number' || !s.radio_m) continue;
    const d = distanciaMetros(lat, lng, s.lat, s.lng);
    if (d <= s.radio_m && d < menor) {
      mejor = s;
      menor = d;
    }
  }
  return mejor;
}

function buscarSucursal(sucursales, nombre) {
  const clave = String(nombre).trim().toLowerCase();
  return sucursales.find((s) => s.nombre.toLowerCase() === clave) || null;
}

/**
 * El registro de una guía. Si viene `fechaCreacion` (la app la manda) se
 * busca ese registro exacto; si no, el más reciente con ese número.
 */
async function buscarRegistro(numeroGuia, fechaCreacion) {
  const fecha = Date.parse(fechaCreacion);
  const esEse = (g) => g.numero_guia === numeroGuia && Date.parse(g.fecha_creacion) === fecha;
  // Puede estar archivada, aunque en la hoja activa haya otro registro con el
  // mismo número (por ejemplo, un rechazo anterior a la entrega).
  const enArchivo = async (rango) => {
    const { pestanas } = await repo.infoArchivo();
    return pestanas.length === 0 ? [] : repo.listarGuiasArchivadas(pestanas, rango);
  };
  if (Number.isFinite(fecha)) {
    const exacta = (await repo.listarGuias({ fresco: true })).find(esEse)
      || (await enArchivo({ desde: fecha, hasta: fecha + 1 })).find(esEse);
    if (exacta) return exacta;
  }
  const activa = await repo.buscarPorNumero(numeroGuia, { fresco: true });
  if (activa || fechaCreacion) return activa || null;
  const archivadas = (await enArchivo()).filter((g) => g.numero_guia === numeroGuia);
  if (archivadas.length === 0) return null;
  return archivadas.reduce((a, b) =>
    Date.parse(b.fecha_creacion) > Date.parse(a.fecha_creacion) ? b : a,
  );
}

function motivoValido(motivo) {
  const limpio = String(motivo ?? '').trim();
  if (limpio.length < 3) return { error: 'Indica el motivo.' };
  if (limpio.length > 300) return { error: 'El motivo es muy largo (máx. 300 caracteres).' };
  return { motivo: limpio };
}

/** Quita un transbordo pendiente o rechazado; el aceptado queda como historia. */
function limpiarTransbordoAbierto(guia) {
  if (guia.transbordo_estado && guia.transbordo_estado !== TRANSBORDO.ACEPTADO) {
    guia.transbordo_estado = '';
    guia.transbordo_a = '';
  }
}

const mismoNombre = (a, b) =>
  String(a ?? '').trim().toLowerCase() === String(b ?? '').trim().toLowerCase();

/** Los transportistas (activos o no) a cargo de este sub administrador. */
async function equipoDe(encargado) {
  const usuarios = await repo.listarUsuarios();
  return usuarios
    .filter(
      (u) => u.rol === ROLES.TRANSPORTISTA && u.nombre.trim() && mismoNombre(u.encargado, encargado),
    )
    .map((u) => u.nombre.trim())
    .sort((a, b) => a.localeCompare(b, 'es'));
}

/** Transportistas activos de la hoja "Usuarios" (solo el nombre, nunca el PIN). */
async function transportistasActivos() {
  const usuarios = await repo.listarUsuarios();
  return usuarios
    .filter((u) => u.activo && u.rol === ROLES.TRANSPORTISTA && u.nombre.trim())
    .map((u) => u.nombre.trim())
    .sort((a, b) => a.localeCompare(b, 'es'));
}

function sinCamposInternos(guia) {
  const { _row, _fila, _archivo, ...resto } = guia;
  return resto;
}

/**
 * Lo que cuesta el flete solo lo ven el almacén, en su hoja de despacho, y el
 * administrador, en "Análisis por proveedor"; Rastrear lo ven todos.
 */
function sinFlete({ flete, ...despacho }) {
  return despacho;
}

/**
 * Guarda la foto si vino en el body. Nunca lanza: si falla, devuelve el
 * aviso para la app y la guía se registra igual (ver fotos.js).
 */
async function intentarGuardarFoto(numeroGuia, foto) {
  if (!fotos.esFotoValida(foto)) return { url: null, aviso: null };
  try {
    return { url: await fotos.guardarFoto(numeroGuia, foto), aviso: null };
  } catch (err) {
    console.error(err);
    return { url: null, aviso: `La foto no se pudo guardar: ${err.message}` };
  }
}

app.get('/health', (_req, res) => res.json({ ok: true }));

/**
 * Responde un fallo de la IA con el mensaje real (a diferencia del resto de
 * rutas, que usan el manejador genérico) porque este proyecto de Vercel no
 * tiene acceso a runtime logs (403) — sin esto, un fallo de la IA es
 * indiagnosticable desde afuera. No es información sensible: es un error de
 * la librería de Gemini, no un dato de la guía ni la API key.
 */
function responderFalloIA(res, err) {
  console.error(err);
  // Límite por minuto de la IA (varios transportistas leyendo fotos a la
  // vez): 429 para que la app espere y vuelva a intentar esa foto.
  if (err.status === 429 || /RESOURCE_EXHAUSTED|\b429\b/.test(String(err.message))) {
    return res.status(429).json({
      error: 'La IA está ocupada en este momento; se reintentará en unos segundos.',
    });
  }
  res.status(500).json({ error: `Fallo al leer la guía con IA: ${err.message}` });
}

// Lee la foto de una guía con IA (Gemini, con visión) y devuelve los datos
// extraídos, incluido el comprobante de agencia si viene pegado. Ver
// ocrAgente.js; requiere GEMINI_API_KEY (ver README.md).
app.post('/ocr/leer-guia', async (req, res) => {
  try {
    const { imagenBase64, mediaType } = req.body || {};
    if (!imagenBase64) {
      return res.status(400).json({ error: 'Falta imagenBase64.' });
    }
    const datos = await leerGuiaConIA(imagenBase64, mediaType || 'image/jpeg');
    res.json(datos);
  } catch (err) {
    responderFalloIA(res, err);
  }
});

// Entrega inteligente: solo el número de guía de una foto de entrega, que
// se compara (sin ceros ni espacios) con las guías en ruta del
// transportista (candidatos), que no se le pasan a la IA.
const MAX_CANDIDATOS = 300;
app.post('/ocr/numero-guia', async (req, res) => {
  try {
    const { imagenBase64, mediaType, candidatos } = req.body || {};
    if (!imagenBase64) {
      return res.status(400).json({ error: 'Falta imagenBase64.' });
    }
    const lista = Array.isArray(candidatos)
      ? [...new Set(candidatos.filter((c) => typeof c === 'string' && c.trim()).map((c) => c.trim()))]
          .slice(0, MAX_CANDIDATOS)
      : [];
    const datos = await leerNumeroGuia(imagenBase64, mediaType || 'image/jpeg', lista);
    res.json(datos);
  } catch (err) {
    responderFalloIA(res, err);
  }
});

/** La IP real del que se conecta (Vercel la pone primera). */
function ipDe(req) {
  return String(req.headers['x-forwarded-for'] || req.ip || '').split(',')[0].trim();
}

// Login simple contra la hoja "Usuarios" (ver nota de seguridad arriba).
app.post('/auth/login', async (req, res, next) => {
  try {
    const { nombre, pin } = req.body || {};
    if (!nombre || !pin) {
      return res.status(400).json({ error: 'Faltan nombre y/o pin.' });
    }
    const ip = ipDe(req);
    const demasiados = () =>
      res.status(429).json({
        error: 'Demasiados intentos con un PIN equivocado. Espera 15 minutos.',
      });
    // (El usuario comercial nunca queda bloqueado por nombre: no se le cuentan.)
    if (auth.loginBloqueado(nombre)) return demasiados();

    const usuarios = await repo.listarUsuarios();
    const usuario = usuarios.find(
      (u) => u.nombre.trim().toLowerCase() === String(nombre).trim().toLowerCase(),
    );
    // El usuario comercial lo abren varios asesores a la vez y solo consulta
    // (Rastrear): a él no se le pone freno de intentos, ni por nombre ni por
    // conexión, para que un error de uno no deje fuera a los demás.
    const esComercial = usuario?.rol === ROLES.COMERCIAL;
    if (!esComercial && auth.ipBloqueada(ip)) return demasiados();

    if (!usuario || !usuario.activo || String(usuario.pin) !== String(pin)) {
      if (!esComercial) auth.registrarFallo(nombre, Date.now(), ip);
      return res.status(401).json({ error: 'Nombre o PIN incorrecto.' });
    }
    if (!ROLES_VALIDOS.has(usuario.rol)) {
      return res.status(500).json({ error: `Rol inválido en la hoja de usuarios: ${usuario.rol}` });
    }
    auth.limpiarFallos(nombre);

    const sesion = {
      nombre: usuario.nombre,
      rol: usuario.rol,
      ...(usuario.almacenero && { almacenero: true }),
    };
    res.json({ ...sesion, ...auth.crearToken(sesion) });
  } catch (err) {
    next(err);
  }
});

// Perímetros de sucursal (los marca el administrador en el mapa).
app.get('/sucursales', async (_req, res, next) => {
  try {
    const sucursales = await repo.listarSucursales();
    res.json(sucursales.map(sinCamposInternos));
  } catch (err) {
    next(err);
  }
});

// Agencias de transporte, de referencia en el mapa general.
app.get('/agencias', soloAdministradores, async (_req, res, next) => {
  try {
    res.json(await repo.listarAgencias());
  } catch (err) {
    next(err);
  }
});

app.put('/sucursales/:nombre', soloAdministrador, async (req, res, next) => {
  try {
    const nombre = String(req.params.nombre).trim();
    const { lat, lng, radioM } = req.body || {};
    if (!nombre) {
      return res.status(400).json({ error: 'Falta el nombre de la sucursal.' });
    }
    if (typeof lat !== 'number' || typeof lng !== 'number') {
      return res.status(400).json({ error: 'Marca el centro de la sucursal en el mapa.' });
    }
    if (typeof radioM !== 'number' || radioM < 20 || radioM > 5000) {
      return res.status(400).json({ error: 'El radio debe estar entre 20 y 5000 metros.' });
    }
    const sucursal = { nombre, lat, lng, radio_m: radioM };
    await repo.guardarSucursal(sucursal);
    res.json(sucursal);
  } catch (err) {
    next(err);
  }
});

app.delete('/sucursales/:nombre', soloAdministrador, async (req, res, next) => {
  try {
    const sucursal = buscarSucursal(await repo.listarSucursales(), req.params.nombre);
    if (!sucursal) {
      return res.status(404).json({ error: `Sucursal no encontrada: ${req.params.nombre}` });
    }
    await repo.eliminarSucursal(sucursal._row);
    res.status(204).end();
  } catch (err) {
    next(err);
  }
});

// Comunicados para el equipo comercial (imágenes en Drive, datos en la
// hoja "Comunicados"). Los publica y borra el administrador o el sub
// administrador (Encargado); los demás solo ven los vigentes.
const DIA_ISO = /^\d{4}-\d{2}-\d{2}$/;

/** ¿Se sigue mostrando hoy (en Perú)? Sin "hasta", siempre. */
function comunicadoVigente(c, ahora = Date.now()) {
  return !c.hasta || c.hasta >= diaPeru(ahora);
}

function comunicadoPublico(c) {
  return {
    id: c.id,
    publicado_por: c.publicado_por,
    fecha_publicacion: c.fecha_publicacion,
    hasta: c.hasta,
    vigente: comunicadoVigente(c),
  };
}

app.get('/comunicados', async (req, res, next) => {
  try {
    const todos = await repo.listarComunicados();
    // El panel ve también los vencidos (para borrarlos); el resto, no.
    const lista = esAdmin(req) ? todos : todos.filter((c) => comunicadoVigente(c));
    res.json(lista.map(comunicadoPublico));
  } catch (err) {
    next(err);
  }
});

app.get('/comunicados/:id/imagen', async (req, res, next) => {
  try {
    const c = (await repo.listarComunicados()).find((x) => x.id === req.params.id);
    if (!c || (!esAdmin(req) && !comunicadoVigente(c))) {
      return res.status(404).json({ error: 'Ese comunicado ya no está publicado.' });
    }
    await fotos.enviarFoto(c.imagen_url, res);
  } catch (err) {
    next(err);
  }
});

app.post('/comunicados', soloAdministradores, async (req, res, next) => {
  try {
    const { imagen, hasta } = req.body || {};
    if (!fotos.esFotoValida(imagen)) {
      return res.status(400).json({ error: 'Falta la imagen del comunicado.' });
    }
    const hastaLimpio = String(hasta ?? '').trim();
    if (hastaLimpio && !DIA_ISO.test(hastaLimpio)) {
      return res.status(400).json({ error: 'La fecha "hasta" no es válida.' });
    }
    const id = `${Date.now().toString(36)}${Math.random().toString(36).slice(2, 6)}`;
    let url;
    try {
      url = await fotos.guardarFoto(`COMUNICADO_${id}`, imagen);
    } catch (err) {
      console.error(err);
      return res.status(503).json({
        error: 'No se pudo guardar la imagen en Google Drive. Inténtalo de nuevo.',
      });
    }
    const comunicado = {
      id,
      imagen_url: url,
      publicado_por: req.usuario?.nombre || '',
      fecha_publicacion: new Date().toISOString(),
      hasta: hastaLimpio,
    };
    await repo.agregarComunicado(comunicado);
    res.status(201).json(comunicadoPublico(comunicado));
  } catch (err) {
    next(err);
  }
});

app.delete('/comunicados/:id', soloAdministradores, async (req, res, next) => {
  try {
    const c = (await repo.listarComunicados()).find((x) => x.id === req.params.id);
    if (!c) return res.status(404).json({ error: 'Ese comunicado ya no existe.' });
    await repo.eliminarComunicado(c._row);
    // La imagen va a la papelera de Drive; si falla, el comunicado igual
    // queda quitado.
    await fotos.eliminarFoto(c.imagen_url).catch((err) => console.error(err));
    res.status(204).end();
  } catch (err) {
    next(err);
  }
});

// Lista de guías, con filtros opcionales: estado, y desde/hasta (fechas
// ISO) sobre la fecha de la tarea (fecha_creacion): desde <= f < hasta.
// El equipo comercial pide solo el rango que está buscando.
// Lista de guías. Filtros opcionales:
// - estado; desde/hasta: fecha de registro en [desde, hasta).
// - vigentes=<ISO>: las que siguen abiertas (en ruta, trasbordo...) más
//   las registradas o modificadas desde ese momento. La app la usa para
//   cargar lo reciente y, cada pocos segundos, para traer solo lo que
//   cambió (las abiertas van siempre: son las que se siguen en el día, y
//   así la app nota también las que se borraron).
app.get('/guias', async (req, res, next) => {
  try {
    const { estado, desde, hasta, vigentes, rastreo } = req.query;
    let guias = await repo.listarGuias();
    // Fechas que pueden estar archivadas: también se mira el archivo por año
    // (solo los años y filas del rango). El refresco cada 15 s pide desde
    // hace segundos, así que nunca llega a leerlo.
    const inicioConsulta = Date.parse(desde ?? vigentes);
    if (Number.isFinite(inicioConsulta)) {
      const info = await repo.infoArchivo();
      if (hacenFaltaArchivo(inicioConsulta, info)) {
        guias = [
          ...guias,
          ...(await repo.listarGuiasArchivadas(info.pestanas, {
            desde: inicioConsulta,
            hasta: hasta ? Date.parse(hasta) : null,
          })),
        ];
      }
    }
    if (vigentes !== undefined) {
      const desdeVigentes = Date.parse(vigentes);
      if (Number.isNaN(desdeVigentes)) {
        return res.status(400).json({ error: 'Fecha inválida en vigentes (usa formato ISO).' });
      }
      guias = guias.filter((g) => {
        // Las que solo tienen la recepción no son tarea de nadie: como cerradas.
        if (!ESTADOS_CERRADOS.has(g.estado) && !soloRecibida(g)) return true;
        const cambio = Math.max(
          Date.parse(g.recepcion_fecha) || 0,
          Date.parse(g.fecha_actualizacion) || 0,
          Date.parse(g.fecha_creacion) || 0,
        );
        return cambio >= desdeVigentes;
      });
    }
    if (estado) {
      if (!ESTADOS_VALIDOS.has(estado)) {
        return res.status(400).json({ error: `Estado inválido: ${estado}` });
      }
      guias = guias.filter((g) => g.estado === estado);
    }
    const inicio = desde ? Date.parse(desde) : null;
    const fin = hasta ? Date.parse(hasta) : null;
    if (Number.isNaN(inicio) || Number.isNaN(fin)) {
      return res.status(400).json({ error: 'Fechas inválidas (usa formato ISO).' });
    }
    if (inicio !== null || fin !== null) {
      guias = guias.filter((g) => {
        const t = Date.parse(g.fecha_creacion || g.fecha_actualizacion);
        if (Number.isNaN(t)) return false;
        return (inicio === null || t >= inicio) && (fin === null || t < fin);
      });
    }
    // Un transportista solo recibe sus guías, las que le quieren pasar y las
    // que él pasó a otro (para ver si las aceptaron). En Rastrear
    // (`rastreo` con `desde`) busca en toda la base, como los demás perfiles.
    const paraRastreo = rastreo !== undefined && desde !== undefined;
    if (esTransportista(req) && !paraRastreo) {
      const yo = req.usuario.nombre;
      guias = guias.filter(
        (g) =>
          mismoNombre(g.transportista, yo)
          || mismoNombre(g.transbordo_a, yo)
          || mismoNombre(g.transbordo_de, yo),
      );
    }
    res.json(guias.map(sinCamposInternos));
  } catch (err) {
    next(err);
  }
});

// Archivo por año (ver README, "Archivo por año"). `hasta` = AAAA-MM-01:
// se archivan las guías cerradas registradas antes de ese día. Nunca el mes
// en curso.
function corteValido(hasta) {
  const maximo = corteMaximo();
  const corte = String(hasta ?? maximo);
  if (!/^\d{4}-\d{2}-01$/.test(corte) || Number.isNaN(Date.parse(corte))) {
    return { error: 'Fecha de corte inválida (usa el día 1 de un mes: AAAA-MM-01).' };
  }
  if (corte > maximo) return { error: 'No se puede archivar el mes en curso.' };
  return { corte };
}

// Simulación: cuántas guías se moverían. Solo lee.
app.get('/archivo', soloAdministrador, async (req, res, next) => {
  try {
    const { corte, error } = corteValido(req.query.hasta);
    if (error) return res.status(400).json({ error });
    const plan = await repo.archivarGuias(corte, { ejecutar: false });
    res.json({ hasta: corte, maximo: corteMaximo(), ...plan });
  } catch (err) {
    next(err);
  }
});

// Archiva de verdad. Pide el nombre y PIN de un administrador activo.
app.post('/archivo', soloAdministrador, async (req, res, next) => {
  try {
    const { nombre, pin, hasta } = req.body || {};
    if (!nombre || !pin) {
      return res.status(400).json({ error: 'Faltan nombre y/o PIN del administrador.' });
    }
    const usuarios = await repo.listarUsuarios();
    const admin = usuarios.find((u) => mismoNombre(u.nombre, nombre));
    if (
      !admin
      || !admin.activo
      || admin.rol !== ROLES.ADMINISTRADOR
      || String(admin.pin) !== String(pin)
    ) {
      return res.status(403).json({ error: 'PIN incorrecto o el usuario no es administrador.' });
    }
    const { corte, error } = corteValido(hasta);
    if (error) return res.status(400).json({ error });
    const resultado = await repo.archivarGuias(corte, { ejecutar: true });
    res.json({ hasta: corte, ...resultado });
  } catch (err) {
    next(err);
  }
});

// Archivo automático: Vercel lo llama cada madrugada (vercel.json, "crons").
// Archiva lo cerrado antes del día 1 del mes en curso; si no hay nada, no
// escribe. Con CRON_SECRET configurado exige ese token (Vercel lo envía
// solo); sin él, solo corre de madrugada en hora de Perú (0 a 5 a. m.), y
// lo que hace es lo mismo que haría el automático esa noche.
app.get('/cron/archivo', async (req, res, next) => {
  try {
    const secreto = process.env.CRON_SECRET;
    if (secreto) {
      if (req.headers.authorization !== `Bearer ${secreto}`) {
        return res.status(401).json({ error: 'No autorizado.' });
      }
    } else if (new Date(Date.now() - DESFASE_PERU_MS).getUTCHours() >= 5) {
      return res.status(403).json({ error: 'El archivo automático solo corre de madrugada.' });
    }
    const corte = corteMaximo();
    const plan = await repo.archivarGuias(corte, { ejecutar: false });
    let resultado = plan;
    if (plan.total > 0) {
      resultado = await repo.archivarGuias(corte, { ejecutar: true });
      console.log(`Archivo automático: ${resultado.total} guías antes de ${corte}.`);
    }
    // De paso, las fotos que Drive guardó tarde y quedaron sin anotar.
    let fotosRecuperadas = 0;
    try {
      fotosRecuperadas = (await recuperarFotosPerdidas()).recuperadas;
    } catch (err) {
      console.error(err);
    }
    res.json({ hasta: corte, ...resultado, fotosRecuperadas });
  } catch (err) {
    next(err);
  }
});

// ── Recordatorio de las 6 p. m. en el celular ──────────────────────────
// La app pide la clave pública, suscribe el celular (Web Push) y lo manda
// aquí; Vercel llama a /cron/recordatorio todos los días a las 18:00 de
// Perú (vercel.json) y cada transportista con tareas por cerrar, que no
// dejó en custodia, recibe un aviso que suena aunque la app esté cerrada.

app.get('/avisos/clave', (_req, res, next) => {
  try {
    res.json({ clave: avisos.clavesVapid().publica });
  } catch (err) {
    next(err);
  }
});

const textoCorto = (v, max) => typeof v === 'string' && v.length > 0 && v.length <= max;

app.post('/avisos/suscripcion', async (req, res, next) => {
  try {
    const { endpoint, keys } = req.body || {};
    let url;
    try {
      url = new URL(endpoint);
    } catch {
      url = null;
    }
    if (
      !url
      || url.protocol !== 'https:'
      || !textoCorto(endpoint, 1000)
      || !textoCorto(keys?.p256dh, 200)
      || !textoCorto(keys?.auth, 100)
    ) {
      return res.status(400).json({ error: 'Suscripción de avisos inválida.' });
    }
    await repo.guardarSuscripcion({
      nombre: req.usuario.nombre,
      endpoint,
      p256dh: keys.p256dh,
      auth: keys.auth,
    });
    res.status(204).end();
  } catch (err) {
    next(err);
  }
});

// Al cerrar sesión: ese celular deja de recibir avisos (solo el propio).
app.delete('/avisos/suscripcion', async (req, res, next) => {
  try {
    const { endpoint } = req.body || {};
    if (!textoCorto(endpoint, 1000)) {
      return res.status(400).json({ error: 'Falta el celular a quitar.' });
    }
    const suyo = (await repo.listarSuscripciones()).some(
      (a) => a.endpoint === endpoint && mismoNombre(a.nombre, req.usuario.nombre),
    );
    if (suyo) await repo.quitarSuscripciones([endpoint]);
    res.status(204).end();
  } catch (err) {
    next(err);
  }
});

// El administrador avisa a todos los celulares con avisos activados que hay
// una versión nueva: para los que siguen con una de antes de que la app se
// reiniciara sola.
app.post('/avisos/version', soloAdministrador, async (_req, res, next) => {
  try {
    const personas = new Set();
    const vencidas = [];
    await Promise.all((await repo.listarSuscripciones()).map(async (s) => {
      const resultado = await avisos.enviar(s, avisos.MENSAJE_VERSION);
      if (resultado === 'ok') personas.add(avisos.claveNombre(s.nombre));
      else if (resultado === 'vencida') vencidas.push(s.endpoint);
    }));
    if (vencidas.length > 0) await repo.quitarSuscripciones(vencidas);
    res.json({ personas: personas.size });
  } catch (err) {
    next(err);
  }
});

// El día (en Perú) del último recordatorio enviado por esta instancia: si
// alguien llama de nuevo el mismo día, no se repite.
let ultimoRecordatorio = null;

app.get('/cron/recordatorio', async (req, res, next) => {
  try {
    const secreto = process.env.CRON_SECRET;
    const ahora = Date.now();
    if (secreto) {
      if (req.headers.authorization !== `Bearer ${secreto}`) {
        return res.status(401).json({ error: 'No autorizado.' });
      }
    } else {
      // Sin clave, solo corre a su hora: de 17:55 a 18:59 de Perú.
      const peru = new Date(ahora - DESFASE_PERU_MS);
      const minutos = peru.getUTCHours() * 60 + peru.getUTCMinutes();
      if (minutos < 17 * 60 + 55 || minutos >= 19 * 60) {
        return res.status(403).json({ error: 'El recordatorio solo sale a las 6 p. m.' });
      }
    }
    const dia = diaPeru(ahora);
    if (ultimoRecordatorio === dia) return res.json({ enviados: 0, repetido: true });
    ultimoRecordatorio = dia;

    const pendientes = avisos.pendientesPorTransportista(await repo.listarGuias({ fresco: true }));
    const suscripciones = await repo.listarSuscripciones();
    const vencidas = [];
    let enviados = 0;
    const avisados = new Set();
    await Promise.all(suscripciones.map(async (s) => {
      const suyas = pendientes.get(avisos.claveNombre(s.nombre));
      if (!suyas || suyas.length === 0) return;
      const resultado = await avisos.enviar(s, avisos.mensajeRecordatorio(suyas));
      if (resultado === 'ok') {
        enviados += 1;
        avisados.add(avisos.claveNombre(s.nombre));
      } else if (resultado === 'vencida') {
        vencidas.push(s.endpoint);
      }
    }));
    if (vencidas.length > 0) await repo.quitarSuscripciones(vencidas);
    const sinAviso = [...pendientes.keys()].filter((k) => !avisados.has(k)).length;
    console.log(`Recordatorio 6 p. m.: ${enviados} avisos, ${sinAviso} transportistas sin avisos activados.`);
    res.json({ enviados, transportistas: pendientes.size, sinAviso, vencidas: vencidas.length });
  } catch (err) {
    next(err);
  }
});

/** Solo para pruebas: olvida el último recordatorio enviado. */
app.olvidarKilometrajes = () => conKilometraje.clear();
app.olvidarRecordatorio = () => { ultimoRecordatorio = null; };

// Guías de las hojas externas de despachos (solo lectura): de "Despachos
// Ate", las que NO están en la base de la app (las repetidas se omiten); de
// "Despachos escaneos SANTA CLARA", todas, de todos los transportes. Cada una
// dice de qué hoja salió (`origen`). Requiere `desde` (ISO) y acepta `hasta`
// (exclusivo). Si una hoja no se puede leer, salen las de la otra.
app.get('/despachos', async (req, res, next) => {
  try {
    const desde = Date.parse(req.query.desde);
    const hasta = req.query.hasta ? Date.parse(req.query.hasta) : null;
    if (!Number.isFinite(desde) || Number.isNaN(hasta)) {
      return res.status(400).json({ error: 'Fechas inválidas (usa formato ISO; desde es obligatorio).' });
    }
    const leidas = await Promise.allSettled(
      FUENTES_DESPACHOS.map((f) => repo.listarDespachos({ desde, hasta, fuente: f.id })),
    );
    const fallas = [];
    const porFuente = [];
    leidas.forEach((r, i) => {
      const fuente = FUENTES_DESPACHOS[i];
      if (r.status === 'fulfilled') porFuente.push({ fuente, despachos: r.value || [] });
      else {
        console.error(r.reason);
        fallas.push({ fuente, err: r.reason });
      }
    });
    if (porFuente.length === 0) {
      const { fuente, err } = fallas[0];
      // Un encabezado que falta se dice tal cual: no es un problema de permisos.
      const deEncabezado = String(err?.message).startsWith(`La hoja ${fuente.nombre} no tiene`);
      return res.status(503).json({
        error: deEncabezado
          ? err.message
          : `No se pudo leer la hoja ${fuente.nombre} (¿está compartida con la cuenta de la app?).`,
      });
    }
    // Los números de guía de la app solo hacen falta para las hojas que
    // omiten las guías ya registradas.
    let numeros = null;
    const numerosEnApp = async () => {
      if (numeros) return numeros;
      // (Una que solo tiene la recepción no dice cuándo ni con quién salió:
      // el despacho de la hoja se sigue mostrando.)
      numeros = (await repo.listarGuias())
        .filter((g) => !soloRecibida(g))
        .map((g) => g.numero_guia);
      // También las archivadas de esas fechas (con un margen de una semana:
      // la guía pudo registrarse en la app unos días antes o después).
      const info = await repo.infoArchivo();
      const SEMANA_MS = 7 * 24 * 60 * 60 * 1000;
      if (hacenFaltaArchivo(desde - SEMANA_MS, info)) {
        const archivadas = await repo.listarGuiasArchivadas(info.pestanas, {
          desde: desde - SEMANA_MS,
          hasta: hasta === null ? null : hasta + SEMANA_MS,
        });
        numeros.push(...archivadas.filter((g) => !soloRecibida(g)).map((g) => g.numero_guia));
      }
      return numeros;
    };
    const todos = [];
    for (const { fuente, despachos } of porFuente) {
      if (despachos.length === 0) continue;
      const enApp = fuente.todos ? [] : await numerosEnApp();
      todos.push(...despachosNuevos(despachos, enApp, desde, hasta, { todos: fuente.todos }));
    }
    res.json(sinRepetirTraslados(todos).map(sinFlete).sort((a, b) => b.fecha.localeCompare(a.fecha)));
  } catch (err) {
    next(err);
  }
});

// Regularización (solo la app del administrador): una entrega que el
// transportista no registró. Se crea ya entregada, con la foto de la
// entrega, sin GPS y sin la regla de un registro por día. Queda marcada
// como corregida por el administrador.
app.post('/guias/regularizar', soloAdministrador, async (req, res, next) => {
  try {
    const {
      transportista,
      numeroGuia,
      origen,
      destino,
      destinatario,
      numeroPedido,
      numeroEntrega,
      foto,
    } = req.body || {};
    if (!numeroGuia || !transportista || !origen || !destino || !destinatario) {
      return res.status(400).json({ error: 'Faltan campos obligatorios.' });
    }
    if (!fotos.esFotoValida(foto)) {
      return res.status(400).json({ error: 'Falta la foto de la entrega.' });
    }

    const [fotoEntrega, comprobante] = await Promise.all([
      intentarGuardarFoto(String(numeroGuia).trim(), foto),
      comprobanteDeEntrega(req.body, foto),
    ]);
    const ahora = new Date().toISOString();
    const guia = {
      numero_guia: String(numeroGuia).trim(),
      estado: comprobante ? ESTADOS.FINALIZADO : ESTADOS.ENTREGADO,
      tipo_entrega: comprobante ? TIPOS_ENTREGA.AGENCIA : TIPOS_ENTREGA.CLIENTE_FINAL,
      origen,
      destino,
      transportista: String(transportista).trim(),
      destinatario,
      corregido_por_admin: true,
      fecha_creacion: ahora,
      fecha_actualizacion: ahora,
      fecha_cierre: ahora,
      numero_pedido: numeroPedido || '',
      numero_entrega: numeroEntrega || '',
      foto_entrega_url: fotoEntrega.url || '',
      ...columnasComprobante(comprobante),
    };
    await repo.crearGuias([guia]);
    res.status(201).json({
      ...guia,
      numeroGuia: guia.numero_guia,
      aviso_foto: fotoEntrega.aviso,
    });
  } catch (err) {
    next(err);
  }
});

// Transportista: sus tareas asignadas.
app.get('/guias/transportista/:nombre', async (req, res, next) => {
  try {
    const { nombre } = req.params;
    // Un transportista solo ve sus propias tareas.
    if (
      req.usuario.rol === ROLES.TRANSPORTISTA
      && !mismoNombre(nombre, req.usuario.nombre)
    ) {
      return res.status(403).json({ error: 'Solo puedes ver tus propias tareas.' });
    }
    const guias = await repo.listarGuias();
    // Sus tareas y las que otro transportista le quiere pasar (transbordo
    // pendiente de su respuesta).
    const propias = guias.filter(
      (g) =>
        g.transportista === nombre
        || (g.transbordo_estado === TRANSBORDO.PENDIENTE && g.transbordo_a === nombre),
    );
    res.json(propias.map(sinCamposInternos));
  } catch (err) {
    next(err);
  }
});

// Guías que se pueden registrar de una vez (carga masiva desde la galería).
const MAX_GUIAS_POR_LOTE = 30;
// Traslado proveedor: fotos a la vez, una por una o en un consolidado.
const MAX_TRASLADOS = 50;
const MAX_CONSOLIDADO = 25;

/**
 * Valida los datos de una guía por registrar y arma su fila, o devuelve
 * { status, error }. `existentes` son las guías de la hoja (y las ya
 * aceptadas en el mismo lote); `sucursales`, las de la hoja.
 */
function prepararGuia(datos, existentes, sucursales) {
  const {
    numeroGuia,
    tipoEntrega,
    origen,
    destino,
    transportista,
    destinatario,
    geo,
    numeroPedido,
    numeroEntrega,
    comprobante,
    confirmarRepetida,
  } = datos || {};

  if (!numeroGuia || !origen || !destino || !transportista || !destinatario) {
    return { status: 400, error: 'Faltan campos obligatorios.' };
  }
  // El transportista ya no elige el tipo: es cliente final salvo que la IA
  // vea un comprobante de agencia (aquí o al entregar). Si la app aún lo
  // manda, se valida.
  if (tipoEntrega !== undefined && !TIPOS_VALIDOS.has(tipoEntrega)) {
    return { status: 400, error: tipoInvalido(tipoEntrega) };
  }
  if (!geo || typeof geo.lat !== 'number' || typeof geo.lng !== 'number') {
    return {
      status: 400,
      error: 'GPS obligatorio: no se puede registrar una guía sin geolocalización.',
    };
  }

  // Un mismo número de guía se puede volver a registrar: otro
  // transportista que la lleva en el siguiente tramo, en cualquier
  // momento. El mismo transportista, si ya la registró hoy (o hace menos
  // de ESPERA_REGISTRO_MS), solo si lo confirma: la app le avisa que se
  // está repitiendo y él decide (`confirmarRepetida`). Un registro
  // rechazado no cuenta: esa tarea nunca se hizo.
  const suyas = existentes.filter(
    (g) =>
      g.numero_guia === numeroGuia
      && g.estado !== ESTADOS.RECHAZADO
      && mismoNombre(g.transportista, transportista),
  );
  const registrada = Math.max(
    ...suyas.map((g) => Date.parse(g.fecha_creacion || g.fecha_actualizacion) || 0),
    0,
  );
  const ahoraMs = Date.now();
  const repetida = registrada > 0
    && (diaPeru(registrada) === diaPeru(ahoraMs) || ahoraMs < registrada + ESPERA_REGISTRO_MS);
  if (repetida && confirmarRepetida !== true) {
    return {
      status: 409,
      codigo: CODIGO_REPETIDA,
      registradaA: horaPeru(registrada),
      error: `Ya registraste la guía ${numeroGuia} hoy a las ${horaPeru(registrada)}.`,
    };
  }

  // Si se registra dentro del perímetro de una sucursal, sale de ahí.
  const aqui = sucursalEnPunto(sucursales, geo.lat, geo.lng);

  const ahora = new Date().toISOString();
  return {
    guia: {
      numero_guia: numeroGuia,
      estado: ESTADOS.EN_RUTA,
      tipo_entrega: tipoSegunComprobante(tipoEntrega, comprobante),
      origen: aqui ? aqui.nombre : origen,
      destino,
      transportista,
      destinatario,
      geo_lat: geo.lat,
      geo_lng: geo.lng,
      corregido_por_admin: false,
      fecha_creacion: ahora,
      fecha_actualizacion: ahora,
      // Leídos por OCR de la sección "Datos adicionales" de la guía;
      // opcionales porque el OCR no siempre los encuentra.
      numero_pedido: numeroPedido || '',
      numero_entrega: numeroEntrega || '',
      ...columnasComprobante(comprobante),
    },
  };
}

/** El resultado de una guía que no se registró, para la carga masiva. */
function errorDeRegistro({ error, codigo, registradaA }) {
  return codigo ? { error, codigo, registradaA } : { error };
}

/**
 * Tipo de la guía nueva: agencia si en la foto vino el comprobante de una
 * agencia; si no, el que mandó la app o cliente final.
 */
function tipoSegunComprobante(tipoEntrega, comprobante) {
  const c = columnasComprobante(comprobante);
  if (c.agencia_razon_social || c.agencia_ruc || c.agencia_monto !== '' || c.agencia_comprobante) {
    return TIPOS_ENTREGA.AGENCIA;
  }
  return tipoEntrega || TIPOS_ENTREGA.CLIENTE_FINAL;
}

/**
 * El comprobante de agencia que manda la app ({ razonSocial, ruc, monto },
 * leído por la IA de la foto) en las columnas de la hoja; vacías si no hay.
 */
function columnasComprobante(comprobante) {
  const c = comprobanteDe({
    agencia_razon_social: comprobante?.razonSocial,
    agencia_ruc: comprobante?.ruc,
    agencia_monto: comprobante?.monto,
    agencia_comprobante: comprobante?.numero,
  });
  return {
    agencia_razon_social: c.agencia_razon_social || '',
    agencia_ruc: c.agencia_ruc || '',
    agencia_monto: c.agencia_monto ?? '',
    agencia_comprobante: c.agencia_comprobante || '',
  };
}

// Lo que se espera a la IA por el comprobante al entregar: si tarda más,
// la entrega se guarda igual, sin esos datos.
const ESPERA_COMPROBANTE_MS = 15000;

/**
 * El comprobante de agencia de la foto de entrega: el que ya leyó la app
 * (Entrega inteligente lo manda en `comprobante`) o, si no vino, el que lee
 * ahora la IA. Nunca hace fallar la entrega: ante un error o demora, null.
 */
async function comprobanteDeEntrega(body, foto) {
  if (body && Object.prototype.hasOwnProperty.call(body, 'comprobante')) {
    const c = columnasComprobante(body.comprobante);
    return c.agencia_razon_social || c.agencia_ruc || c.agencia_monto !== '' || c.agencia_comprobante
      ? c
      : null;
  }
  if (!fotos.esFotoValida(foto)) return null;
  let espera;
  try {
    const leido = await Promise.race([
      leerComprobante(foto.base64, foto.mediaType || 'image/jpeg'),
      new Promise((resolve) => {
        espera = setTimeout(() => resolve(null), ESPERA_COMPROBANTE_MS);
      }),
    ]);
    if (!hayComprobante(leido)) return null;
    return {
      agencia_razon_social: leido.agencia_razon_social || '',
      agencia_ruc: leido.agencia_ruc || '',
      agencia_monto: leido.agencia_monto ?? '',
      agencia_comprobante: leido.agencia_comprobante || '',
    };
  } catch (err) {
    console.error(err);
    return null;
  } finally {
    clearTimeout(espera);
  }
}

// Las sucursales para el punto de partida; si no se pueden leer, la guía
// se registra igual con el punto de partida que vino.
async function sucursalesParaRegistro() {
  try {
    return await repo.listarSucursales();
  } catch (err) {
    console.error(err);
    return [];
  }
}

// Quién ya puso su km inicial y qué día: así registrar varias guías en el
// día no vuelve a leer la hoja.
const conKilometraje = new Map(); // nombre → día

/**
 * El transportista no registra guías sin su kilometraje del día (ver
 * kilometraje.js). Si la hoja no se puede leer, no lo deja parado: la app se
 * lo pide igual.
 */
async function exigirKilometraje(req, res, next) {
  if (!kilometraje.seLePide(req.usuario)) return next();
  const nombre = req.usuario.nombre.trim().toLowerCase();
  const hoy = kilometraje.diaDe(Date.now());
  if (conKilometraje.get(nombre) === hoy) return next();
  let falta;
  try {
    falta = kilometraje.queFalta(
      kilometraje.situacion(await repo.listarKilometrajes(), nombre, hoy),
    );
  } catch (err) {
    console.error(err);
    return next();
  }
  if (falta) {
    return res.status(409).json({
      error: `Primero pon tu kilometraje ${falta === 'final' ? 'final del día anterior' : 'inicial de hoy'}. `
        + 'Si la app no te lo pide, ciérrala por completo y vuelve a abrirla.',
      codigo: kilometraje.CODIGO_FALTA,
    });
  }
  conKilometraje.set(nombre, hoy);
  next();
}

// Asignación: crea una guía "en ruta" a partir del número leído por OCR.
// GPS obligatorio (ARCHITECTURE.md, sección 5).
app.post('/guias', exigirKilometraje, async (req, res, next) => {
  try {
    // El transportista registra a su nombre, diga lo que diga la app.
    if (esTransportista(req) && req.body && typeof req.body === 'object') {
      req.body.transportista = req.usuario.nombre;
    }
    const existentes = await repo.listarGuias({ fresco: true });
    const sucursales = await sucursalesParaRegistro();
    const {
      guia: nueva, status, error, codigo, registradaA,
    } = prepararGuia(req.body, existentes, sucursales);
    if (error) return res.status(status).json({ error, codigo, registradaA });
    await repo.crearGuias([nueva]);

    // La guía completa: la app la agrega a su lista sin volver a pedirlas
    // todas.
    res.status(201).json({ ...nueva, numeroGuia: nueva.numero_guia });
  } catch (err) {
    next(err);
  }
});

// Carga masiva: hasta MAX_GUIAS_POR_LOTE guías de una vez, con una sola
// lectura y una sola escritura en la hoja (así 30 guías no gastan la cuota
// de Google Sheets que comparten todos los transportistas). Cada guía se
// valida por separado: las que fallan vuelven con su error y las demás se
// registran igual. Responde { resultados: [{ guia } | { error }] } en el
// mismo orden.
app.post('/guias/lote', exigirKilometraje, async (req, res, next) => {
  try {
    const { guias } = req.body || {};
    aSuNombre(req, guias);
    if (!Array.isArray(guias) || guias.length === 0) {
      return res.status(400).json({ error: 'Faltan las guías a registrar.' });
    }
    if (guias.length > MAX_GUIAS_POR_LOTE) {
      return res.status(400).json({
        error: `Máximo ${MAX_GUIAS_POR_LOTE} guías por carga.`,
      });
    }
    const existentes = await repo.listarGuias({ fresco: true });
    const sucursales = await sucursalesParaRegistro();
    const resultados = [];
    const nuevas = [];
    for (const datos of guias) {
      // Las ya aceptadas en este lote cuentan: la misma guía dos veces en
      // la misma carga se registra una sola vez.
      const preparada = prepararGuia(datos, [...existentes, ...nuevas], sucursales);
      if (preparada.error) {
        resultados.push(errorDeRegistro(preparada));
      } else {
        nuevas.push(preparada.guia);
        resultados.push({ guia: preparada.guia });
      }
    }
    if (nuevas.length > 0) await repo.crearGuias(nuevas);
    res.json({ resultados });
  } catch (err) {
    next(err);
  }
});

/**
 * Código de un Despacho Corte: DC-AAMMDD-HHMM-XX (hora de Perú y dos
 * caracteres al azar para que dos cortes del mismo minuto no choquen).
 */
function nuevoCodigoCorte(ahora = new Date()) {
  const p = Object.fromEntries(
    new Intl.DateTimeFormat('en-GB', {
      timeZone: 'America/Lima',
      year: '2-digit',
      month: '2-digit',
      day: '2-digit',
      hour: '2-digit',
      minute: '2-digit',
      hour12: false,
    })
      .formatToParts(ahora)
      .map((x) => [x.type, x.value]),
  );
  const azar = Math.random().toString(36).slice(2, 4).toUpperCase().padEnd(2, '0');
  return `DC-${p.year}${p.month}${p.day}-${p.hour}${p.minute}-${azar}`;
}

/** Las guías de un corte que siguen en camino (no cerradas). */
function abiertasDelCorte(guias, codigo) {
  return guias.filter(
    (g) => g.despacho_corte === codigo && !ESTADOS_CERRADOS.has(g.estado),
  );
}

// Despacho Corte: como la carga masiva (POST /guias/lote), pero todas las
// guías quedan unidas en un corte con un mismo código; salen juntas y
// llegan juntas (POST /despachos-corte/:codigo/llegada). Con
// `despachoCorte` (el código de uno que sigue en camino) las suma a ese
// corte en vez de crear otro. Responde { despacho_corte, resultados }.
app.post('/despachos-corte', exigirKilometraje, async (req, res, next) => {
  try {
    const { guias, despachoCorte } = req.body || {};
    aSuNombre(req, guias);
    if (!Array.isArray(guias) || guias.length === 0) {
      return res.status(400).json({ error: 'Faltan las guías del despacho.' });
    }
    if (guias.length > MAX_GUIAS_POR_LOTE) {
      return res.status(400).json({
        error: `Máximo ${MAX_GUIAS_POR_LOTE} guías por despacho.`,
      });
    }
    const existentes = await repo.listarGuias({ fresco: true });
    if (
      despachoCorte
      && !abiertasDelCorte(existentes, despachoCorte).some((g) =>
        mismoNombre(g.transportista, guias[0] && guias[0].transportista))
    ) {
      return res.status(409).json({
        error: `El despacho ${despachoCorte} ya llegó o no es tuyo.`,
      });
    }
    const codigo = despachoCorte || nuevoCodigoCorte();
    const sucursales = await sucursalesParaRegistro();
    const resultados = [];
    const nuevas = [];
    for (const datos of guias) {
      const preparada = prepararGuia(datos, [...existentes, ...nuevas], sucursales);
      if (preparada.error) {
        resultados.push(errorDeRegistro(preparada));
      } else {
        preparada.guia.despacho_corte = codigo;
        nuevas.push(preparada.guia);
        resultados.push({ guia: preparada.guia });
      }
    }
    if (nuevas.length > 0) await repo.crearGuias(nuevas);
    res.json({ despacho_corte: nuevas.length > 0 ? codigo : null, resultados });
  } catch (err) {
    next(err);
  }
});

// Llegada del Despacho Corte: todas las guías del corte que siguen en
// camino pasan a "entregado" a la vez, sin foto, con la hora y el GPS de
// la llegada. Las quitadas o rechazadas antes no se tocan.
app.post('/despachos-corte/:codigo/llegada', async (req, res, next) => {
  try {
    const { codigo } = req.params;
    const { geo } = req.body || {};
    const transportista = esTransportista(req) ? req.usuario.nombre : req.body?.transportista;
    if (!geo || typeof geo.lat !== 'number' || typeof geo.lng !== 'number') {
      return res.status(400).json({ error: 'GPS obligatorio para registrar la llegada.' });
    }
    const guias = abiertasDelCorte(await repo.listarGuias({ fresco: true }), codigo);
    if (guias.length === 0) {
      return res.status(404).json({
        error: `El despacho ${codigo} no tiene guías en camino.`,
      });
    }
    if (transportista && guias.some((g) => !mismoNombre(g.transportista, transportista))) {
      return res.status(403).json({ error: 'Este despacho es de otro transportista.' });
    }
    const ahora = new Date().toISOString();
    for (const guia of guias) {
      guia.estado = ESTADOS.ENTREGADO;
      guia.fecha_actualizacion = ahora;
      guia.fecha_cierre = ahora;
      // geo_* se queda donde se recogió; la llegada va en cierre_*.
      guia.cierre_lat = geo.lat;
      guia.cierre_lng = geo.lng;
      guia.eliminacion = '';
      guia.motivo_eliminacion = '';
      limpiarTransbordoAbierto(guia);
    }
    await repo.actualizarGuias(guias);
    res.json({ despacho_corte: codigo, guias: guias.map(sinCamposInternos) });
  } catch (err) {
    next(err);
  }
});

// Quita una guía de su Despacho Corte (por ejemplo, mal escaneada): sigue
// como una tarea normal del transportista, que puede entregarla aparte o
// pedir que se elimine.
app.post('/despachos-corte/:codigo/quitar', async (req, res, next) => {
  try {
    const { codigo } = req.params;
    const { numeroGuia, fechaCreacion } = req.body || {};
    if (!numeroGuia) return res.status(400).json({ error: 'Falta numeroGuia.' });
    const guia = await buscarRegistro(numeroGuia, fechaCreacion);
    if (!guia || guia.despacho_corte !== codigo) {
      return res.status(404).json({
        error: `La guía ${numeroGuia} no está en el despacho ${codigo}.`,
      });
    }
    if (!puedeTocar(req, guia)) return res.status(403).json(NO_ES_TUYA);
    if (ESTADOS_CERRADOS.has(guia.estado)) {
      return res.status(409).json({ error: 'La guía ya está cerrada.' });
    }
    guia.despacho_corte = '';
    await repo.actualizarGuia(guia._row, guia);
    res.json(sinCamposInternos(guia));
  } catch (err) {
    next(err);
  }
});

// Actualiza el estado de una guía (entrega, trasbordo, recepción, o
// corrección manual de administrador). GPS obligatorio salvo cuando lo
// hace un administrador desde el panel (porAdmin: true).
app.patch('/guias/:numeroGuia/estado', async (req, res, next) => {
  try {
    const { numeroGuia } = req.params;
    const { estado, geo, foto, fechaCreacion } = req.body || {};
    // Lo que el transportista anotó al entregar (opcional).
    const observacion = String(req.body?.observacion ?? '').trim();
    if (observacion.length > 300) {
      return res.status(400).json({ error: 'La observación es muy larga (máx. 300 caracteres).' });
    }
    // Quién paga la agencia. Es opcional: una app sin actualizar no lo manda.
    const agenciaPaga = pagadorAgencia(req.body?.agenciaPaga);
    if (req.body?.agenciaPaga && !agenciaPaga) {
      return res.status(400).json({ error: 'Indica si la agencia la paga el emisor o el receptor.' });
    }
    // Solo un administrador corrige desde el panel (sin GPS ni fotos).
    const porAdmin = Boolean(req.body?.porAdmin)
      && [ROLES.ADMINISTRADOR, ROLES.SUB_ADMINISTRADOR].includes(req.usuario?.rol);

    if (!ESTADOS_VALIDOS.has(estado)) {
      return res.status(400).json({ error: `Estado inválido: ${estado}` });
    }
    if (!porAdmin && estado === ESTADOS.RECHAZADO) {
      return res.status(400).json({
        error: 'Para rechazar una tarea usa POST /guias/:numeroGuia/rechazo con el motivo.',
      });
    }
    if (!porAdmin && (!geo || typeof geo.lat !== 'number' || typeof geo.lng !== 'number')) {
      return res.status(400).json({
        error: 'GPS obligatorio para registrar este evento.',
      });
    }

    const guia = await buscarRegistro(numeroGuia, fechaCreacion);
    if (!guia) {
      return res.status(404).json({ error: `Guía no encontrada: ${numeroGuia}` });
    }
    if (!puedeTocar(req, guia)) return res.status(403).json(NO_ES_TUYA);

    // Reintento de una entrega que ya quedó registrada (la respuesta no
    // llegó al celular): se responde lo que hay, sin volver a subir la foto
    // ni mover la hora de cierre.
    if (
      !porAdmin
      && ESTADOS_FINALES.has(estado)
      && ESTADOS_FINALES.has(guia.estado)
      && guia.foto_entrega_url
    ) {
      return res.json(sinCamposInternos(guia));
    }

    // Geocerca: la llegada a la sucursal solo cuenta dentro de su perímetro.
    if (!porAdmin && estado === ESTADOS.RECEPCION_SUCURSAL) {
      const sucursal = buscarSucursal(await repo.listarSucursales(), guia.destino);
      if (!sucursal) {
        return res.status(409).json({
          error: `La sucursal "${guia.destino}" no tiene perímetro en el mapa. Pide al administrador que lo marque.`,
        });
      }
      const distancia = distanciaMetros(geo.lat, geo.lng, sucursal.lat, sucursal.lng);
      if (distancia > sucursal.radio_m) {
        return res.status(403).json({
          error: `Estás a ${Math.round(distancia)} m de ${sucursal.nombre}; debes estar dentro de ${sucursal.radio_m} m para registrar la llegada.`,
        });
      }
    }

    // Mota-Engil (MIGO) y SK Rental (H.E.S): además de la guía, la foto de
    // su documento, o la marca de que lo envían por correo al asesor.
    const documento = !porAdmin && estado === ESTADOS.ENTREGADO
      ? documentoCliente(guia)
      : null;
    const docPorCorreo = req.body?.docPorCorreo === true;
    if (documento && !docPorCorreo && !fotos.esFotoValida(req.body?.docCliente)) {
      return res.status(400).json({
        error: `Falta la foto del ${documento.nombre}. Si no te lo dieron en `
          + 'físico, marca que lo envían por correo al asesor.',
      });
    }

    // Solo se guarda la foto de la entrega final (guía firmada por el
    // cliente, o comprobante de agencia) — no la de pasos intermedios.
    const entregaFinal = !porAdmin && ESTADOS_FINALES.has(estado);
    // Una entrega del transportista nunca se cierra sin su foto guardada
    // (salvo la llegada de un trasbordo, que se marca con el GPS).
    const pideFoto = entregaFinal && guia.estado !== ESTADOS.EN_PROCESO_TRASBORDO;
    if (pideFoto && !fotos.esFotoValida(foto)) {
      return res.status(400).json({ error: 'Falta la foto de la entrega.' });
    }
    // La foto se guarda y, a la vez, la IA busca un comprobante de agencia.
    // La del documento del cliente se guarda tal cual (sin IA).
    const [fotoEntrega, comprobante, fotoDocumento] = entregaFinal
      ? await Promise.all([
          intentarGuardarFoto(guia.numero_guia, foto),
          comprobanteDeEntrega(req.body, foto),
          documento && !docPorCorreo
            ? intentarGuardarFoto(`${guia.numero_guia}_${documento.nombre}`, req.body?.docCliente)
            : { url: null, aviso: null },
        ])
      : [{ url: null, aviso: null }, null, { url: null, aviso: null }];
    // Si Drive no la guardó, la tarea sigue abierta: la app reintenta sola
    // (503) y, si no puede, pide volver a entregarla. Nunca queda una
    // entrega cerrada sin su foto.
    const sinGuardar = (pideFoto && !fotoEntrega.url)
      || (documento && !docPorCorreo && !fotoDocumento.url);
    if (sinGuardar) {
      return res.status(503).json({
        error: fotos.almacenamientoConfigurado()
          ? 'No se pudo guardar la foto en Google Drive, así que la entrega '
            + 'todavía no se registró. Se volverá a intentar.'
          : 'Las fotos no se pueden guardar porque Google Drive no está '
            + 'conectado. Avisa al administrador.',
      });
    }
    if (fotoEntrega.url) guia.foto_entrega_url = fotoEntrega.url;
    if (documento) guia.doc_cliente = docPorCorreo ? DOC_POR_CORREO : fotoDocumento.url || '';
    const avisoFoto = [
      fotoEntrega.aviso,
      fotoDocumento.aviso && documento
        ? fotoDocumento.aviso.replace('La foto', `La foto del ${documento.nombre}`)
        : null,
    ].filter(Boolean).join(' ');
    if (comprobante) {
      Object.assign(guia, comprobante);
      // La IA vio el comprobante de una agencia: la entrega fue en agencia.
      guia.tipo_entrega = TIPOS_ENTREGA.AGENCIA;
    }

    // Entrega en agencia: queda finalizada (aunque la app pidiera
    // "entregado", porque no sabía que era agencia).
    guia.estado =
      estado === ESTADOS.ENTREGADO && comprobante ? ESTADOS.FINALIZADO : estado;
    // Con otro estado ya no es un despacho con transporte de carga.
    guia.transporte_carga = '';
    guia.fecha_actualizacion = new Date().toISOString();
    // Si ya avanzó, un pedido de eliminación pendiente deja de valer, y un
    // transbordo sin aceptar también (el aceptado queda como historia).
    if (estado !== ESTADOS.EN_RUTA) {
      guia.eliminacion = '';
      guia.motivo_eliminacion = '';
      limpiarTransbordoAbierto(guia);
    }
    const cierra = !porAdmin && ESTADOS_FINALES.has(estado);
    // Al entregar, geo_* se queda donde se recogió (para el mapa del
    // recorrido) y el punto de entrega va en cierre_*.
    if (geo && !cierra) {
      guia.geo_lat = geo.lat;
      guia.geo_lng = geo.lng;
    }
    if (porAdmin) {
      guia.corregido_por_admin = true;
    } else if (cierra) {
      if (observacion) guia.observacion_entrega = observacion;
      if (guia.tipo_entrega === TIPOS_ENTREGA.AGENCIA && agenciaPaga) {
        guia.agencia_paga = agenciaPaga;
      }
      guia.cierre_lat = geo.lat;
      guia.cierre_lng = geo.lng;
      guia.fecha_cierre = guia.fecha_actualizacion;
      // Entregada dentro del perímetro de una sucursal: quedó ahí.
      try {
        const aqui = sucursalEnPunto(await repo.listarSucursales(), geo.lat, geo.lng);
        if (aqui) guia.destino = aqui.nombre;
      } catch (err) {
        console.error(err);
      }
    }
    await repo.actualizarGuia(guia._row, guia);

    res.json({
      ...sinCamposInternos(guia),
      ...(avisoFoto && { aviso_foto: avisoFoto }),
    });
  } catch (err) {
    next(err);
  }
});

// El transportista rechaza una tarea abierta; el motivo es obligatorio y
// queda en la hoja (motivo_rechazo). El GPS se guarda si viene, pero no se
// exige: el rechazo no debe bloquearse por no tener señal.
app.post('/guias/:numeroGuia/rechazo', async (req, res, next) => {
  try {
    const { numeroGuia } = req.params;
    const { motivo, geo, fechaCreacion } = req.body || {};
    const motivoLimpio = String(motivo ?? '').trim();
    if (motivoLimpio.length < 3) {
      return res.status(400).json({ error: 'Indica el motivo del rechazo.' });
    }
    if (motivoLimpio.length > 300) {
      return res.status(400).json({ error: 'El motivo es muy largo (máx. 300 caracteres).' });
    }

    const guia = await buscarRegistro(numeroGuia, fechaCreacion);
    if (!guia) {
      return res.status(404).json({ error: `Guía no encontrada: ${numeroGuia}` });
    }
    if (!puedeTocar(req, guia)) return res.status(403).json(NO_ES_TUYA);
    if (ESTADOS_CERRADOS.has(guia.estado)) {
      return res.status(409).json({
        error: `La guía ${numeroGuia} ya está cerrada (${guia.estado}); no se puede rechazar.`,
      });
    }

    guia.estado = ESTADOS.RECHAZADO;
    guia.motivo_rechazo = motivoLimpio;
    guia.eliminacion = '';
    guia.motivo_eliminacion = '';
    limpiarTransbordoAbierto(guia);
    guia.fecha_actualizacion = new Date().toISOString();
    if (geo && typeof geo.lat === 'number' && typeof geo.lng === 'number') {
      guia.geo_lat = geo.lat;
      guia.geo_lng = geo.lng;
    }
    await repo.actualizarGuia(guia._row, guia);

    res.json(sinCamposInternos(guia));
  } catch (err) {
    next(err);
  }
});

// ¿Se están guardando las fotos? El panel del admin avisa si no.
app.get('/fotos/estado', (_req, res) => {
  res.json({ configurado: fotos.almacenamientoConfigurado() });
});

// Pasa las fotos que quedaron en Vercel Blob (entrega y documento del
// cliente, de la hoja activa y del archivo) a Google Drive, de a pocas por
// llamada para no pasar el tiempo de Vercel: la app la llama hasta que no
// queden. Cada foto se copia, se anota `drive:<id>` en su fila y recién
// entonces se borra de Blob, así nunca queda una guía sin su foto.
const MIGRAR_POR_LLAMADA = 20;
const MIGRAR_A_LA_VEZ = 4;
const MIGRAR_TIEMPO_MS = 35 * 1000;

app.post('/fotos/migrar', soloAdministrador, async (req, res, next) => {
  try {
    if (!fotos.driveConfigurado()) {
      return res.status(409).json({ error: 'Primero conecta Google Drive (DRIVE_FOTOS_URL y DRIVE_FOTOS_CLAVE).' });
    }
    const { pestanas } = await repo.infoArchivo();
    const guias = [
      ...(await repo.listarGuias({ fresco: true })),
      ...(pestanas.length > 0 ? await repo.listarGuiasArchivadas(pestanas) : []),
    ];
    const pendientes = [];
    for (const guia of guias) {
      for (const campo of ['foto_entrega_url', 'doc_cliente']) {
        if (fotos.estaEnBlob(guia[campo])) pendientes.push({ guia, campo, anterior: guia[campo] });
      }
    }
    // Se copian a Drive de a varias a la vez.
    const lote = pendientes.slice(0, MIGRAR_POR_LLAMADA);
    const inicio = Date.now();
    const errores = [];
    const copiadas = [];
    let siguiente = 0;
    const copiar = async () => {
      while (siguiente < lote.length && Date.now() - inicio < MIGRAR_TIEMPO_MS) {
        const item = lote[siguiente++];
        const { guia, campo, anterior } = item;
        const nombre = campo === 'doc_cliente'
          ? `${guia.numero_guia}_${documentoCliente(guia)?.nombre || 'documento'}`
          : guia.numero_guia;
        const fecha = String(guia.fecha_cierre || guia.fecha_creacion || '').slice(0, 10) || 'sin-fecha';
        try {
          item.nueva = await fotos.copiarADrive(anterior, nombre, fecha);
          copiadas.push(item);
        } catch (err) {
          errores.push({ numero_guia: guia.numero_guia, error: err.message });
        }
      }
    };
    await Promise.all(Array.from({ length: MIGRAR_A_LA_VEZ }, copiar));

    // Se anotan en la hoja: las activas en una sola escritura, las
    // archivadas en su pestaña. Solo se borra de Blob lo ya anotado.
    for (const { guia, campo, nueva } of copiadas) guia[campo] = nueva;
    const anotadas = new Set();
    const activas = [...new Set(copiadas.map((c) => c.guia).filter((g) => !g._archivo))];
    if (activas.length > 0) {
      await repo.actualizarGuias(activas);
      activas.forEach((g) => anotadas.add(g));
    }
    for (const guia of new Set(copiadas.map((c) => c.guia).filter((g) => g._archivo))) {
      try {
        await repo.actualizarGuia(guia._row, guia);
        anotadas.add(guia);
      } catch (err) {
        errores.push({ numero_guia: guia.numero_guia, error: err.message });
      }
    }
    const movidas = copiadas.filter((c) => anotadas.has(c.guia));
    // Ya está en Drive y anotada: si borrarla de Blob falla, solo ocupa
    // espacio (la guía ya no la usa).
    await Promise.all(movidas.map((c) => fotos.eliminarFoto(c.anterior).catch((err) => console.error(err))));
    res.json({ movidas: movidas.length, pendientes: pendientes.length - movidas.length, errores });
  } catch (err) {
    next(err);
  }
});

// ── Fotos que Drive guardó tarde ───────────────────────────────────────
// Si el Apps Script tarda más de lo que espera el backend, la tarea se
// cierra sin foto pero Drive termina de guardarla. Esto la busca por su
// nombre (número de guía y día) y hora, y la anota en la guía. Solo
// tareas que cerró el transportista (las del admin no llevan foto) en los
// últimos días, de a pocas para no pasar el tiempo de Vercel.
const RECUPERAR_DIAS = 10;
const RECUPERAR_POR_LLAMADA = 30;
const RECUPERAR_A_LA_VEZ = 4;
const RECUPERAR_TIEMPO_MS = 30 * 1000;

async function recuperarFotosPerdidas() {
  if (!fotos.driveConfigurado()) {
    return {
      revisadas: 0,
      recuperadas: 0,
      errorDrive: 'Google Drive no está conectado (faltan DRIVE_FOTOS_URL o DRIVE_FOTOS_CLAVE en Vercel).',
    };
  }
  // ¿Drive responde? Si no, los transportistas no pueden cerrar entregas
  // (la foto es obligatoria): el admin tiene que enterarse ya.
  try {
    await fotos.buscarFoto('prueba-de-conexion.');
  } catch (err) {
    return { revisadas: 0, recuperadas: 0, errorDrive: err.message };
  }
  const limite = Date.now() - RECUPERAR_DIAS * 24 * 3600 * 1000;
  const candidatas = (await repo.listarGuias({ fresco: true }))
    .filter((g) => {
      const cierre = Date.parse(g.fecha_cierre);
      return ESTADOS_FINALES.has(g.estado)
        && !g.foto_entrega_url
        && !transporteCarga.despachada(g)
        && !g.corregido_por_admin
        && Number.isFinite(cierre)
        && cierre >= limite;
    })
    .slice(0, RECUPERAR_POR_LLAMADA);
  const inicio = Date.now();
  const halladas = [];
  let siguiente = 0;
  const buscar = async () => {
    while (siguiente < candidatas.length && Date.now() - inicio < RECUPERAR_TIEMPO_MS) {
      const guia = candidatas[siguiente++];
      const cierre = Date.parse(guia.fecha_cierre);
      // La subida empezó antes del cierre y Drive pudo terminar después.
      const desde = new Date(cierre - 3 * 60 * 1000).toISOString();
      const hasta = new Date(cierre + 15 * 60 * 1000).toISOString();
      try {
        const url = await fotos.buscarFoto(fotos.prefijoFoto(guia.numero_guia, desde), { desde, hasta })
          || await fotos.buscarFoto(fotos.prefijoFoto(guia.numero_guia, guia.fecha_cierre), { desde, hasta });
        if (url) {
          guia.foto_entrega_url = url;
          halladas.push(guia);
        }
      } catch (err) {
        console.error(err);
      }
    }
  };
  await Promise.all(Array.from({ length: RECUPERAR_A_LA_VEZ }, buscar));
  if (halladas.length > 0) {
    await repo.actualizarGuias(halladas);
    console.log(`Fotos recuperadas de Drive: ${halladas.map((g) => g.numero_guia).join(', ')}.`);
  }
  return { revisadas: candidatas.length, recuperadas: halladas.length };
}

// El admin la dispara al entrar (además del archivo de cada madrugada).
app.post('/fotos/recuperar', soloAdministrador, async (_req, res, next) => {
  try {
    res.json(await recuperarFotosPerdidas());
  } catch (err) {
    next(err);
  }
});

// ── Línea de tiempo de una guía ────────────────────────────────────────
// Todo lo que hay con ese número, sin importar las fechas que se buscaron:
// cada tarea (tras un rechazo la misma guía se registra otra vez), también
// las archivadas, y sus salidas en las hojas de despachos (GET /despachos
// omite las de Ate que ya están en la app; aquí van todas).
const DIA_MS = 24 * 60 * 60 * 1000;
const HISTORIA_MS = 90 * DIA_MS;
const TTL_HISTORIA_MS = 10 * 60 * 1000;
let archivoReciente = null; // { vence, guias: Promise }

function archivadasRecientes(info) {
  if (archivoReciente && archivoReciente.vence > Date.now()) return archivoReciente.guias;
  const guias = repo.listarGuiasArchivadas(info.pestanas, { desde: Date.now() - HISTORIA_MS });
  const entrada = { vence: Date.now() + TTL_HISTORIA_MS, guias };
  archivoReciente = entrada;
  guias.catch(() => {
    if (archivoReciente === entrada) archivoReciente = null;
  });
  return guias;
}

app.get('/guias/:numeroGuia/historia', async (req, res, next) => {
  try {
    const numero = String(req.params.numeroGuia).trim();
    const clave = claveGuia(numero);
    // `fecha`: la de la guía que se abrió. Si es antigua, se busca alrededor
    // de ese día y no en lo reciente.
    const pedida = Date.parse(req.query.fecha);
    const antigua = Number.isFinite(pedida) && pedida < Date.now() - 25 * DIA_MS;

    const deArchivo = async () => {
      const info = await repo.infoArchivo();
      const desde = (antigua ? pedida : Date.now()) - HISTORIA_MS;
      if (!hacenFaltaArchivo(desde, info)) return [];
      return antigua
        ? repo.listarGuiasArchivadas(info.pestanas, { desde, hasta: pedida + HISTORIA_MS })
        : archivadasRecientes(info);
    };
    const deHojas = async () => {
      if (!antigua) return (await repo.buscarDespachos(numero)) || [];
      const leidas = await Promise.allSettled(
        FUENTES_DESPACHOS.map((f) => repo.listarDespachos({
          desde: pedida - 30 * DIA_MS,
          hasta: pedida + 30 * DIA_MS,
          fuente: f.id,
        })),
      );
      return leidas.flatMap((r) => (r.status === 'fulfilled' ? r.value || [] : []));
    };
    // Si el archivo o las hojas no se pueden leer, sale lo demás.
    const oVacio = (promesa) => promesa.catch((err) => {
      console.error(err);
      return [];
    });
    const [activas, archivadas, despachos] = await Promise.all([
      repo.listarGuias(), oVacio(deArchivo()), oVacio(deHojas()),
    ]);
    res.json({
      guias: [...activas, ...archivadas]
        .filter((g) => claveGuia(g.numero_guia) === clave)
        .map(sinCamposInternos),
      despachos: sinRepetirTraslados(
        despachos.filter((d) => claveGuia(d.numero_guia) === clave),
      ).map(sinFlete),
    });
  } catch (err) {
    next(err);
  }
});

// Foto de la entrega de una guía. Las fotos son privadas en Vercel Blob:
// solo se ven pasando por aquí.
app.get('/guias/:numeroGuia/foto', async (req, res, next) => {
  try {
    const { numeroGuia } = req.params;
    const { fechaCreacion } = req.query;
    // Con `fechaCreacion`, la foto de esa tarea: una misma guía puede tener
    // varias (un tramo hasta la sucursal y otro hasta el cliente).
    let guia = fechaCreacion
      ? (await repo.listarGuias()).find(
          (g) => g.numero_guia === numeroGuia
            && Date.parse(g.fecha_creacion) === Date.parse(fechaCreacion),
        )
      : await repo.buscarPorNumero(numeroGuia);
    // No está en la lista guardada (o está archivada), o apunta a Vercel
    // Blob y puede que recién la hayan pasado a Drive (POST /fotos/migrar):
    // se lee la hoja sin caché para no pedir una foto que ya se movió.
    if (!guia || fotos.estaEnBlob(guia.foto_entrega_url)) {
      guia = (await buscarRegistro(numeroGuia, fechaCreacion)) || guia;
    }
    if (!guia) {
      return res.status(404).json({ error: `Guía no encontrada: ${req.params.numeroGuia}` });
    }
    if (!guia.foto_entrega_url) {
      return res.status(404).json({ error: 'Esta guía no tiene foto de entrega.' });
    }
    await fotos.enviarFoto(guia.foto_entrega_url, res);
  } catch (err) {
    next(err);
  }
});

// ── Recepción en almacén (ver recepcion.js) ────────────────────────────
// Solo los usuarios con rol "Almacenero" en la hoja.
function soloAlmaceneros(req, res, next) {
  if (req.usuario?.almacenero) return next();
  res.status(403).json({ error: 'Solo un almacenero puede hacer esto.' });
}

// ── Traslado proveedor (ver transporteCarga.js, hojaDespacho.js y fletes.js) ──
const inicioDelDia = (dia) => Date.parse(`${dia}T00:00:00-05:00`);
const deAlmacen = (lista, almacen) => (lista || []).filter((d) => mismoNombre(d.almacen, almacen));

/** Lo que [almacen] mandó ese día ("2026-12-24"), en orden. */
async function trasladosDelDia(almacen, dia) {
  const desde = inicioDelDia(dia);
  return deAlmacen(await repo.listarDespachos({
    desde, hasta: desde + DIA_MS, fuente: 'traslado', fresco: true,
  }), almacen);
}

// Lee la foto de una guía para un traslado: dos lecturas y las validaciones
// (ver lecturaTraslado.js). Si hay que repetir la foto, viene en `error`.
app.post('/ocr/leer-traslado', soloAlmaceneros, async (req, res) => {
  const { imagenBase64, mediaType } = req.body || {};
  if (!imagenBase64) return res.status(400).json({ error: 'Falta imagenBase64.' });
  try {
    return res.json(await leerTraslado(imagenBase64, mediaType || 'image/jpeg'));
  } catch (err) {
    console.error(err.cause || err);
    return res.status(err.status || 500).json({
      error: err.status ? err.message : 'Error del sistema. Reintenta.',
    });
  }
});

// Las tarifas de un transporte (pestaña "Fletes"): con ellas la app calcula
// el flete. Sin tarifas, `rutas` viene vacío. `origen`: de dónde sale lo que
// manda este almacén (su "Provincia" en Usuarios), no lo que diga la guía.
app.get('/fletes', soloAlmaceneros, async (req, res, next) => {
  try {
    const [fletes, transportes, usuarios] = await Promise.all([
      repo.listarFletes(), repo.listarTarifasTransporte(), repo.listarUsuarios(),
    ]);
    const suyo = (usuarios || []).find((u) => mismoNombre(u.nombre, req.usuario.nombre));
    res.json({
      origen: String(suyo?.provincia ?? '').trim(),
      ...tarifarioDe(String(req.query.transporte ?? ''), fletes, transportes),
    });
  } catch (err) {
    next(err);
  }
});

app.get('/transportes', soloAlmaceneros, async (req, res, next) => {
  try {
    res.json({ transportes: await repo.listarTransportes() });
  } catch (err) {
    next(err);
  }
});

// Más atrás no se mira si una guía ya se había escaneado.
const REESCANEO_MS = 90 * DIA_MS;

// El almacén despacha varias guías con un transporte: quedan en la pestaña
// "Traslados", una fila por guía, en la hoja de despacho `hoja` (su id): si no
// existe se crea; si existe, se le agregan. Con `consolidado` ({ id, bultos, peso, volumen, flete })
// van todas juntas, con un solo peso. Cada foto trae su código (`escaneo`): si
// la app repite el pedido porque no le llegó la respuesta, no se guarda dos
// veces. Si alguna estaba pendiente a nombre de ese almacén, además se cierra
// esa tarea. Responde { hoja, codigo, resultados, cerradas }.
app.post('/despachos-transporte', soloAlmaceneros, async (req, res, next) => {
  try {
    const { guias, consolidado } = req.body || {};
    if (!Array.isArray(guias) || guias.length === 0) {
      return res.status(400).json({ error: 'Faltan las guías a despachar.' });
    }
    const maximo = consolidado ? MAX_CONSOLIDADO : MAX_TRASLADOS;
    if (guias.length > maximo) {
      return res.status(400).json({ error: `Máximo ${maximo} guías a la vez.` });
    }
    if (guias.some((g) => !transporteCarga.ESCANEO.test(String(g?.escaneo ?? '')))) {
      return res.status(400).json({ error: 'Cierra la app y vuelve a abrirla: hay una versión nueva.' });
    }
    const lote = consolidado && {
      id: String(consolidado.id ?? ''),
      bultos: bultosDe(consolidado.bultos),
      peso: pesoDe(consolidado.peso),
      volumen: volumenDe(consolidado.volumen),
      flete: fleteDe(consolidado.flete).flete,
    };
    if (lote && (lote.bultos === null || lote.peso === null || !transporteCarga.ESCANEO.test(lote.id))) {
      return res.status(400).json({ error: 'Escribe los bultos y el peso de todo el consolidado.' });
    }
    const quien = req.usuario.nombre;
    const idHoja = String(req.body.hoja ?? '');
    if (!transporteCarga.ESCANEO.test(idHoja)) {
      return res.status(400).json({ error: 'Falta la hoja de despacho.' });
    }
    const [fletes, lista, enHoja, previos, hojas] = await Promise.all([
      repo.listarFletes(),
      repo.listarTransportes(),
      repo.listarGuias({ fresco: true }),
      repo.listarDespachos({ desde: Date.now() - REESCANEO_MS, fuente: 'traslado', fresco: true }),
      repo.listarHojasDespacho({ fresco: true }),
    ]);
    const hoja = deAlmacen(hojas, quien).find((h) => h.id === idHoja && h.codigo);
    if (hoja && !hojaDespacho.vigente(hoja)) {
      return res.status(409).json({ error: `La hoja ${hoja.codigo} está anulada.` });
    }
    if (hoja && hoja.dia !== diaPeru(Date.now())) {
      return res.status(409).json({ error: `La hoja ${hoja.codigo} es de otro día. Haz una nueva.` });
    }
    const transporte = hoja?.transporte || transporteCarga.nombreDeTransporte(req.body.transporte, lista);
    if (!transporte) return res.status(400).json({ error: 'Elige el transporte de la lista.' });

    // Con un transporte que tiene tarifas no se despacha sin decir la ruta
    // (de ahí sale el flete): la app no las cargó o es una versión anterior.
    const conTarifas = tarifarioDe(transporte, fletes || [], []).rutas.length > 0;
    const fecha = new Date().toISOString();
    const vistas = new Set();
    const traslados = [];
    let codigo = null;
    const resultados = guias.map((datos) => {
      const ya = (previos || []).find((d) => d.escaneo === datos.escaneo);
      if (ya) {
        codigo = codigo || ya.consolidado || null;
        return { numero_guia: ya.numero_guia };
      }
      const { traslado, error } = transporteCarga.trasladoDe(datos, {
        transporte, almacen: quien, fecha, enConsolidado: Boolean(lote),
      });
      if (error) return { error };
      if (conTarifas && !traslado.flete_hasta) {
        return { error: 'Falta la ruta del flete. Cierra la app y vuelve a abrirla.' };
      }
      const clave = claveGuia(traslado.numero_guia);
      if (vistas.has(clave)) return { error: 'Esta guía está dos veces en la lista.' };
      vistas.add(clave);
      const antes = hojaDespacho.reescaneo(traslado.numero_guia, previos || []);
      traslados.push({ ...traslado, reescaneo: antes?.nota || '' });
      return { numero_guia: traslado.numero_guia, ...(antes && { aviso: antes.aviso }) };
    });
    // Ya se guardó (la app no recibió la respuesta) y le sumaron otras: su
    // peso y sus bultos son los de antes, esas van aparte.
    if (lote && codigo && traslados.length > 0) {
      return res.status(409).json({
        error: `Las primeras ya se guardaron en ${codigo}. Quita esas y registra las nuevas en otro consolidado.`,
      });
    }
    // Un consolidado va completo o no va.
    if (lote && resultados.some((r) => r.error)) {
      return res.json({
        hoja: null, codigo: null, cerradas: [], resultados: resultados.map(({ error }) => ({ error: error || null })),
      });
    }
    const suyas = enHoja.filter((g) => vistas.has(claveGuia(g.numero_guia))
      && mismoNombre(g.transportista, quien) && !ESTADOS_CERRADOS.has(g.estado));
    // Primero el traslado: si falla al cerrar la tarea, sigue pendiente a la
    // vista del almacén.
    if (traslados.length > 0) {
      const codigoHoja = hoja?.codigo
        || await repo.crearHojaDespacho({ id: idHoja, fecha, transporte, almacen: quien });
      for (const t of traslados) t.hoja = codigoHoja;
      if (lote) codigo = await repo.crearConsolidado(lote, traslados);
      else await repo.crearTraslados(traslados);
    }
    for (const g of suyas) {
      Object.assign(g, transporteCarga.cierreConTransporte(transporte, fecha), {
        eliminacion: '', motivo_eliminacion: '',
      });
      limpiarTransbordoAbierto(g);
    }
    if (suyas.length > 0) await repo.actualizarGuias(suyas);
    // Lo despachado ya está guardado: si esto falla, la app vuelve a leerlo.
    const completa = await hojaAlDia(quien, idHoja, traslados.length > 0).catch((err) => {
      console.error(err);
      return null;
    });
    return res.json({ hoja: completa, codigo, resultados, cerradas: suyas.map(sinCamposInternos) });
  } catch (err) {
    return next(err);
  }
});

// Los traslados en [desde, hasta) con su flete, para "Análisis por proveedor".
// Los de hojas anuladas no salieron: no vienen. El sub administrador ve solo
// los de los almacenes de su equipo.
app.get('/traslados', soloAdministradores, async (req, res, next) => {
  try {
    const desde = Date.parse(req.query.desde);
    const hasta = Date.parse(req.query.hasta);
    if (!Number.isFinite(desde) || !Number.isFinite(hasta)) {
      return res.status(400).json({ error: 'Fechas inválidas (usa formato ISO; desde y hasta son obligatorios).' });
    }
    const esSub = req.usuario.rol === ROLES.SUB_ADMINISTRADOR;
    const [traslados, usuarios] = await Promise.all([
      repo.listarDespachos({ desde, hasta, fuente: 'traslado' }),
      esSub ? repo.listarUsuarios() : [],
    ]);
    const deSuEquipo = (almacen) => !esSub || usuarios.some(
      (u) => mismoNombre(u.nombre, almacen) && mismoNombre(u.encargado, req.usuario.nombre),
    );
    return res.json((traslados || []).filter((d) => {
      // La hoja se lee por días completos.
      const t = Date.parse(d.fecha);
      return t >= desde && t < hasta && deSuEquipo(d.almacen);
    }));
  } catch (err) {
    return next(err);
  }
});

// De qué almacén es cada usuario almacenero (su Provincia), para "Por almacén"
// del panel. El sub administrador, solo los de su equipo.
app.get('/almaceneros', soloAdministradores, async (req, res, next) => {
  try {
    const esSub = req.usuario.rol === ROLES.SUB_ADMINISTRADOR;
    return res.json((await repo.listarUsuarios())
      .filter((u) => u.almacenero && u.activo && u.nombre.trim()
        && (!esSub || mismoNombre(u.encargado, req.usuario.nombre)))
      .map((u) => ({ nombre: u.nombre.trim(), almacen: String(u.provincia ?? '').trim() })));
  } catch (err) {
    return next(err);
  }
});

const DIA = /^\d{4}-\d{2}-\d{2}$/;

/** Las hojas vigentes de [almacen] ese día, con sus guías; la última primero. */
async function hojasDelDia(almacen, dia) {
  const [traslados, hojas] = await Promise.all([
    trasladosDelDia(almacen, dia), repo.listarHojasDespacho({ fresco: true }),
  ]);
  return deAlmacen(hojas, almacen)
    .filter((h) => h.codigo && h.dia === dia && hojaDespacho.vigente(h))
    .map((h) => hojaDespacho.hojaConFilas(h, traslados))
    // Se cortó antes de guardar sus guías: al reintentar se usa la misma.
    .filter((h) => h.filas.length > 0)
    .reverse();
}

/** La hoja de hoy con ese id; con [guardar], pone al día sus totales en el Excel. */
async function hojaAlDia(almacen, id, guardar) {
  const hoja = (await hojasDelDia(almacen, diaPeru(Date.now()))).find((h) => h.id === id) || null;
  if (hoja && guardar) await repo.actualizarHojaDespacho(hoja, hoja.filas).catch(console.error);
  return hoja;
}

// Las hojas de despacho de ese almacén en un día ("2026-12-24"), con lo que
// va en cada una como sale impreso.
app.get('/hojas-despacho', soloAlmaceneros, async (req, res, next) => {
  try {
    const dia = String(req.query.dia ?? '');
    if (!DIA.test(dia) || Number.isNaN(inicioDelDia(dia))) {
      return res.status(400).json({ error: 'Falta el día de las hojas.' });
    }
    return res.json({ hojas: await hojasDelDia(req.usuario.nombre, dia) });
  } catch (err) {
    return next(err);
  }
});

// Anula una hoja: sus guías dejan de figurar como despachadas (las filas
// siguen en el Excel).
app.post('/hojas-despacho/:codigo/anular', soloAlmaceneros, async (req, res, next) => {
  try {
    const quien = req.usuario.nombre;
    const hoja = deAlmacen(await repo.listarHojasDespacho({ fresco: true }), quien)
      .find((h) => h.codigo && h.codigo === req.params.codigo);
    if (!hoja) return res.status(404).json({ error: 'No se encontró esa hoja.' });
    if (hojaDespacho.vigente(hoja)) {
      const { dia, hora } = partesPeru(new Date().toISOString());
      await repo.anularHojaDespacho(hoja.codigo, `ANULADO ${dia} ${hora.slice(0, 5)} por ${quien}`);
    }
    return res.json({ ok: true });
  } catch (err) {
    return next(err);
  }
});

// Cuánto hacia atrás se mira el archivo: una guía entregada en agencia a fin
// de mes puede llegar al almacén cuando ya está archivada.
const RECEPCION_ARCHIVO_MS = 90 * 24 * 60 * 60 * 1000;

/**
 * revisarRecepcion con la hoja activa; si ahí no está, con el archivo; y si
 * tampoco, con las hojas de despachos (Ate y Santa Clara): entonces es
 * { situacion: 'existe', despacho }.
 */
async function situacionDeRecepcion(numero, quien, opciones) {
  let guias = await repo.listarGuias(opciones);
  let r = revisarRecepcion(guias, numero, quien);
  if (r.situacion === 'nueva') {
    const desde = Date.now() - RECEPCION_ARCHIVO_MS;
    const info = await repo.infoArchivo();
    if (hacenFaltaArchivo(desde, info)) {
      guias = [...guias, ...(await repo.listarGuiasArchivadas(info.pestanas, { desde }))];
      r = revisarRecepcion(guias, numero, quien);
    }
  }
  if (r.situacion === 'existe' || r.deOtro) return r;
  const despacho = despachoQueLlega(
    (await repo.buscarDespachos(numero)) || [], guias, numero, quien,
  );
  return despacho ? { situacion: 'existe', despacho } : r;
}

/** El registro de una guía que salió por una hoja de despachos. */
const guiaDeDespacho = (d) => ({
  numero_guia: d.numero_guia,
  estado: ESTADOS.RECEPCION_SUCURSAL,
  tipo_entrega: TIPOS_ENTREGA.CLIENTE_FINAL,
  origen: d.origen === 'traslado'
    ? almacenDeDespacho(d).replace(/^\s*almac[eé]n\s+/i, '')
    : almacenDeDespacho(d),
  destino: d.sucursal || d.destino || '',
  transportista: '',
  destinatario: d.cliente,
  corregido_por_admin: false,
  // La fecha en que salió: así continúa el despacho en Rastrear.
  fecha_creacion: d.fecha,
  fecha_actualizacion: d.fecha,
  numero_pedido: d.numero_pedido,
  numero_entrega: d.numero_entrega,
});

const yaRecibida = ({ guia, deOtro }) => {
  const cuando = Date.parse(guia.recepcion_fecha);
  const fecha = Number.isFinite(cuando)
    ? ` el ${diaPeru(cuando).split('-').reverse().join('/')} a las ${horaPeru(cuando)}`
    : '';
  return {
    codigo: 'ya_recibida',
    error: deOtro
      ? `La guía ${guia.numero_guia} ya la recepcionó ${guia.recepcion_por}${fecha}.`
      : `Ya recepcionaste la guía ${guia.numero_guia}${fecha}.`,
    guia: sinCamposInternos(guia),
  };
};

// Antes de confirmar: si la guía ya está en la app, es nueva o ese almacén
// ya la recibió.
app.get('/recepciones/revisar', soloAlmaceneros, async (req, res, next) => {
  try {
    const numero = String(req.query.numero ?? '').trim();
    if (!numero) return res.status(400).json({ error: 'Falta el número de guía.' });
    const { situacion, guia, despacho } = await situacionDeRecepcion(numero, req.usuario.nombre);
    const conocida = guia || (despacho && guiaDeDespacho(despacho));
    res.json({ situacion, guia: conocida ? sinCamposInternos(conocida) : null });
  } catch (err) {
    next(err);
  }
});

// Recepciona una guía. Es solo informativo: la foto se usa en la app para
// leer el número y no se guarda.
app.post('/recepciones', soloAlmaceneros, async (req, res, next) => {
  try {
    const {
      destinatario, origen, destino, numeroPedido, numeroEntrega,
    } = req.body || {};
    const numero = String(req.body?.numeroGuia ?? '').trim();
    if (!numero) return res.status(400).json({ error: 'Falta el número de guía.' });
    const quien = req.usuario.nombre;
    const ahora = new Date().toISOString();
    // El usuario dice dónde (cada almacén tiene el suyo): no usa el GPS.
    const recepcion = { recepcion_fecha: ahora, recepcion_por: quien };

    const r = await situacionDeRecepcion(numero, quien, { fresco: true });
    // El mismo almacén puede recibirla otra vez si dice que es una
    // regularización; la de otro almacén, nunca.
    const regularizacion = r.situacion === 'ya_recibida' && !r.deOtro
      && req.body.regularizacion === true;
    if (r.situacion === 'ya_recibida' && !regularizacion) {
      return res.status(409).json(yaRecibida(r));
    }
    const { situacion, guia, despacho } = regularizacion ? { situacion: 'nueva' } : r;
    if (guia) {
      Object.assign(guia, recepcion);
      await repo.anotarRecepcion(guia);
      return res.json({ situacion, guia: sinCamposInternos(guia) });
    }
    const limpio = (v) => String(v ?? '').trim();
    const nueva = {
      numero_guia: numero,
      estado: ESTADOS.RECEPCION_SUCURSAL,
      tipo_entrega: TIPOS_ENTREGA.CLIENTE_FINAL,
      origen: limpio(origen),
      destino: limpio(destino),
      transportista: '',
      destinatario: limpio(destinatario),
      corregido_por_admin: false,
      fecha_creacion: ahora,
      fecha_actualizacion: ahora,
      numero_pedido: limpio(numeroPedido),
      numero_entrega: limpio(numeroEntrega),
      ...recepcion,
    };
    if (despacho) {
      // Lo que dice la hoja manda; lo que no trae queda como lo leyó la IA.
      const datos = Object.entries(guiaDeDespacho(despacho)).filter(([, v]) => v !== '');
      Object.assign(nueva, Object.fromEntries(datos), { fecha_actualizacion: ahora });
    }
    await repo.crearGuias([nueva]);
    res.status(201).json({ situacion, guia: nueva });
  } catch (err) {
    next(err);
  }
});

// Foto del documento del cliente (MIGO, H.E.S) de una entrega; privada
// como la de la entrega.
app.get('/guias/:numeroGuia/doc-cliente', async (req, res, next) => {
  try {
    const guia = await buscarRegistro(req.params.numeroGuia, req.query.fechaCreacion);
    if (!guia) {
      return res.status(404).json({ error: `Guía no encontrada: ${req.params.numeroGuia}` });
    }
    if (!guia.doc_cliente || guia.doc_cliente === DOC_POR_CORREO) {
      return res.status(404).json({ error: 'Esta guía no tiene foto del documento del cliente.' });
    }
    await fotos.enviarFoto(guia.doc_cliente, res);
  } catch (err) {
    next(err);
  }
});

// Corrección manual del número de guía (solo administrador — ver nota de
// seguridad al inicio de este archivo).
app.patch('/guias/:numeroGuia/numero', soloAdministradores, async (req, res, next) => {
  try {
    const { numeroGuia } = req.params;
    const { numeroNuevo, fechaCreacion } = req.body || {};
    if (!numeroNuevo) {
      return res.status(400).json({ error: 'Falta numeroNuevo.' });
    }

    const guia = await buscarRegistro(numeroGuia, fechaCreacion);
    if (!guia) {
      return res.status(404).json({ error: `Guía no encontrada: ${numeroGuia}` });
    }

    const duplicado = await repo.buscarPorNumero(numeroNuevo, { fresco: true });
    if (duplicado && !ESTADOS_CERRADOS.has(duplicado.estado)) {
      return res.status(409).json({ error: `Ya existe una guía activa con el número ${numeroNuevo}.` });
    }

    guia.numero_guia = numeroNuevo;
    guia.corregido_por_admin = true;
    guia.fecha_actualizacion = new Date().toISOString();
    await repo.actualizarGuia(guia._row, guia);

    res.json(sinCamposInternos(guia));
  } catch (err) {
    next(err);
  }
});

// Cambia el tipo de entrega. El transportista solo puede mientras la guía
// está en ruta (antes de iniciar un traslado o entregarla); el
// administrador (porAdmin: true), siempre.
app.patch('/guias/:numeroGuia/tipo', async (req, res, next) => {
  try {
    const { numeroGuia } = req.params;
    const { tipoEntrega, destino, fechaCreacion } = req.body || {};
    // Solo el panel corrige una guía que ya no está en ruta.
    const porAdmin = Boolean(req.body?.porAdmin) && esAdmin(req);
    if (!TIPOS_VALIDOS.has(tipoEntrega)) {
      return res.status(400).json({ error: tipoInvalido(tipoEntrega) });
    }
    const guia = await buscarRegistro(numeroGuia, fechaCreacion);
    if (!guia) {
      return res.status(404).json({ error: `Guía no encontrada: ${numeroGuia}` });
    }
    if (!puedeTocar(req, guia)) return res.status(403).json(NO_ES_TUYA);
    if (!porAdmin && guia.estado !== ESTADOS.EN_RUTA) {
      return res.status(409).json({
        error: 'Solo se puede cambiar el tipo de entrega mientras la guía está en ruta.',
      });
    }

    const destinoPedido = String(destino ?? '').trim();
    if (destinoPedido) guia.destino = destinoPedido;
    // Deja de ser agencia (la IA la marcó por error): fuera los datos del
    // comprobante y, si estaba cerrada, queda "entregado" (no "finalizado").
    if (guia.tipo_entrega === TIPOS_ENTREGA.AGENCIA && tipoEntrega !== TIPOS_ENTREGA.AGENCIA) {
      guia.agencia_razon_social = '';
      guia.agencia_ruc = '';
      guia.agencia_monto = '';
      guia.agencia_comprobante = '';
      guia.agencia_paga = '';
      if (guia.estado === ESTADOS.FINALIZADO && !transporteCarga.despachada(guia)) {
        guia.estado = ESTADOS.ENTREGADO;
      }
    }
    guia.tipo_entrega = tipoEntrega;
    guia.fecha_actualizacion = new Date().toISOString();
    if (porAdmin) guia.corregido_por_admin = true;
    await repo.actualizarGuia(guia._row, guia);
    res.json(sinCamposInternos(guia));
  } catch (err) {
    next(err);
  }
});

// El transportista pide borrar una tarea que se asignó (solo en ruta). No se
// borra todavía: el administrador la ve como novedad y decide.
app.post('/guias/:numeroGuia/solicitud-eliminacion', async (req, res, next) => {
  try {
    const { numeroGuia } = req.params;
    const { motivo, fechaCreacion } = req.body || {};
    const validado = motivoValido(motivo);
    if (validado.error) return res.status(400).json({ error: validado.error });

    const guia = await buscarRegistro(numeroGuia, fechaCreacion);
    if (!guia) {
      return res.status(404).json({ error: `Guía no encontrada: ${numeroGuia}` });
    }
    if (!puedeTocar(req, guia)) return res.status(403).json(NO_ES_TUYA);
    if (guia.estado !== ESTADOS.EN_RUTA) {
      return res.status(409).json({
        error: 'Solo se puede pedir eliminar una tarea que está en ruta.',
      });
    }
    guia.eliminacion = ELIMINACION.PENDIENTE;
    guia.motivo_eliminacion = validado.motivo;
    await repo.actualizarGuia(guia._row, guia);
    res.json(sinCamposInternos(guia));
  } catch (err) {
    next(err);
  }
});

/**
 * La guía en custodia: el transportista se queda con la mercadería y la
 * entrega directo al día siguiente. Solo una guía en ruta, y solo su
 * transportista (o el administrador). La guía sigue en ruta: se entrega con
 * el flujo de siempre.
 */
async function guiaParaCustodia(req, res) {
  const { numeroGuia } = req.params;
  const fechaCreacion = req.body?.fechaCreacion || req.query.fechaCreacion;
  const guia = await buscarRegistro(numeroGuia, fechaCreacion);
  if (!guia) {
    res.status(404).json({ error: `Guía no encontrada: ${numeroGuia}` });
    return null;
  }
  if (
    req.usuario.rol === ROLES.TRANSPORTISTA
    && !mismoNombre(guia.transportista, req.usuario.nombre)
  ) {
    res.status(403).json({ error: 'Solo su transportista puede dejarla en custodia.' });
    return null;
  }
  if (guia.estado !== ESTADOS.EN_RUTA) {
    res.status(409).json({ error: 'Solo una guía en ruta puede quedar en custodia.' });
    return null;
  }
  return guia;
}

app.post('/guias/:numeroGuia/custodia', async (req, res, next) => {
  try {
    const guia = await guiaParaCustodia(req, res);
    if (!guia) return;
    const ahora = new Date().toISOString();
    guia.custodia_desde = ahora;
    guia.fecha_actualizacion = ahora;
    await repo.actualizarGuia(guia._row, guia);
    res.json(sinCamposInternos(guia));
  } catch (err) {
    next(err);
  }
});

// Se marcó por error: la guía vuelve a estar en ruta normal.
app.delete('/guias/:numeroGuia/custodia', async (req, res, next) => {
  try {
    const guia = await guiaParaCustodia(req, res);
    if (!guia) return;
    guia.custodia_desde = '';
    guia.fecha_actualizacion = new Date().toISOString();
    await repo.actualizarGuia(guia._row, guia);
    res.json(sinCamposInternos(guia));
  } catch (err) {
    next(err);
  }
});

// El transportista retira su pedido de eliminación.
app.delete('/guias/:numeroGuia/solicitud-eliminacion', async (req, res, next) => {
  try {
    const { numeroGuia } = req.params;
    const guia = await buscarRegistro(numeroGuia, req.query.fechaCreacion);
    if (!guia) {
      return res.status(404).json({ error: `Guía no encontrada: ${numeroGuia}` });
    }
    if (!puedeTocar(req, guia)) return res.status(403).json(NO_ES_TUYA);
    guia.eliminacion = '';
    guia.motivo_eliminacion = '';
    await repo.actualizarGuia(guia._row, guia);
    res.json(sinCamposInternos(guia));
  } catch (err) {
    next(err);
  }
});

// El administrador no aprueba borrar la tarea: sigue como estaba y el
// transportista ve que se rechazó.
app.post('/guias/:numeroGuia/solicitud-eliminacion/rechazo', soloAdministradores, async (req, res, next) => {
  try {
    const { numeroGuia } = req.params;
    const guia = await buscarRegistro(numeroGuia, (req.body || {}).fechaCreacion);
    if (!guia) {
      return res.status(404).json({ error: `Guía no encontrada: ${numeroGuia}` });
    }
    if (guia.eliminacion !== ELIMINACION.PENDIENTE) {
      return res.status(409).json({ error: 'Esta guía no tiene un pedido de eliminación pendiente.' });
    }
    guia.eliminacion = ELIMINACION.RECHAZADA;
    await repo.actualizarGuia(guia._row, guia);
    res.json(sinCamposInternos(guia));
  } catch (err) {
    next(err);
  }
});

// Los transportistas activos, para elegir a quién pasar una tarea.
// Los transportistas a cargo del sub administrador (para mostrarle solo lo
// suyo). A los demás, todos los activos.
app.get('/transportistas/equipo', async (req, res, next) => {
  try {
    const nombres = req.usuario.rol === ROLES.SUB_ADMINISTRADOR
      ? await equipoDe(req.usuario.nombre)
      : await transportistasActivos();
    res.json(nombres.map((nombre) => ({ nombre })));
  } catch (err) {
    next(err);
  }
});

app.get('/transportistas', async (_req, res, next) => {
  try {
    res.json((await transportistasActivos()).map((nombre) => ({ nombre })));
  } catch (err) {
    next(err);
  }
});

// Transbordo: el transportista pasa una tarea en ruta a otro transportista.
// No cambia de dueño hasta que el otro acepte; mientras tanto sigue en la
// lista de quien la envió, que puede cancelarlo o entregarla él mismo.
app.post('/guias/:numeroGuia/transbordo', async (req, res, next) => {
  try {
    const { numeroGuia } = req.params;
    const { fechaCreacion, de, a } = req.body || {};
    if (!String(a ?? '').trim()) {
      return res.status(400).json({ error: 'Elige a qué transportista pasar la tarea.' });
    }
    const guia = await buscarRegistro(numeroGuia, fechaCreacion);
    if (!guia) {
      return res.status(404).json({ error: `Guía no encontrada: ${numeroGuia}` });
    }
    if (guia.estado !== ESTADOS.EN_RUTA) {
      return res.status(409).json({
        error: 'Solo se puede hacer transbordo de una tarea que está en ruta.',
      });
    }
    if ((de && !mismoNombre(de, guia.transportista)) || !puedeTocar(req, guia)) {
      return res.status(403).json({ error: 'Esta tarea no es tuya.' });
    }
    if (guia.transbordo_estado === TRANSBORDO.PENDIENTE) {
      return res.status(409).json({
        error: `Ya estás esperando que ${guia.transbordo_a} acepte esta tarea.`,
      });
    }
    const destino = (await transportistasActivos()).find((n) => mismoNombre(n, a));
    if (!destino) {
      return res.status(400).json({ error: `"${a}" no es un transportista activo.` });
    }
    if (mismoNombre(destino, guia.transportista)) {
      return res.status(400).json({ error: 'No puedes pasarte la tarea a ti mismo.' });
    }
    guia.transbordo_estado = TRANSBORDO.PENDIENTE;
    guia.transbordo_a = destino;
    await repo.actualizarGuia(guia._row, guia);
    res.json(sinCamposInternos(guia));
  } catch (err) {
    next(err);
  }
});

// Quien envió el transbordo lo cancela antes de que el otro responda.
app.delete('/guias/:numeroGuia/transbordo', async (req, res, next) => {
  try {
    const { numeroGuia } = req.params;
    const guia = await buscarRegistro(numeroGuia, req.query.fechaCreacion);
    if (!guia) {
      return res.status(404).json({ error: `Guía no encontrada: ${numeroGuia}` });
    }
    if (!puedeTocar(req, guia)) return res.status(403).json(NO_ES_TUYA);
    if (guia.transbordo_estado !== TRANSBORDO.PENDIENTE) {
      return res.status(409).json({ error: 'Esta tarea no tiene un transbordo pendiente.' });
    }
    guia.transbordo_estado = '';
    guia.transbordo_a = '';
    await repo.actualizarGuia(guia._row, guia);
    res.json(sinCamposInternos(guia));
  } catch (err) {
    next(err);
  }
});

// El transportista que recibe el transbordo lo acepta (la tarea pasa a ser
// suya; sale de donde salió originalmente) o lo rechaza (vuelve a quien la
// envió, que ve que no la aceptó).
app.post('/guias/:numeroGuia/transbordo/respuesta', async (req, res, next) => {
  try {
    const { numeroGuia } = req.params;
    const { fechaCreacion, quien, acepta } = req.body || {};
    if (typeof acepta !== 'boolean') {
      return res.status(400).json({ error: 'Indica si aceptas o rechazas el transbordo.' });
    }
    const guia = await buscarRegistro(numeroGuia, fechaCreacion);
    if (!guia) {
      return res.status(404).json({ error: `Guía no encontrada: ${numeroGuia}` });
    }
    if (guia.transbordo_estado !== TRANSBORDO.PENDIENTE) {
      return res.status(409).json({
        error: 'Este transbordo ya no está pendiente (lo cancelaron o ya se respondió).',
      });
    }
    // Quién responde sale de la sesión, no de lo que mande la app.
    const responde = esTransportista(req) ? req.usuario.nombre : quien;
    if (!mismoNombre(responde, guia.transbordo_a)) {
      return res.status(403).json({ error: 'Este transbordo no es para ti.' });
    }
    if (guia.estado !== ESTADOS.EN_RUTA) {
      limpiarTransbordoAbierto(guia);
      await repo.actualizarGuia(guia._row, guia);
      return res.status(409).json({ error: 'Esta tarea ya no está en ruta.' });
    }
    if (acepta) {
      guia.transbordo_de = guia.transportista;
      guia.transportista = guia.transbordo_a;
      guia.transbordo_estado = TRANSBORDO.ACEPTADO;
      guia.transbordo_a = '';
      // El pedido de eliminación era de quien la envió.
      guia.eliminacion = '';
      guia.motivo_eliminacion = '';
      // Ya no viaja en el Despacho Corte de quien la envió.
      guia.despacho_corte = '';
      // La custodia era de quien la envió; quien la recibe la lleva hoy.
      guia.custodia_desde = '';
      guia.fecha_actualizacion = new Date().toISOString();
    } else {
      guia.transbordo_estado = TRANSBORDO.RECHAZADO;
    }
    await repo.actualizarGuia(guia._row, guia);
    res.json(sinCamposInternos(guia));
  } catch (err) {
    next(err);
  }
});

// Borra la tarea por completo de la hoja (solo administrador; por ejemplo al
// aprobar el pedido del transportista). Solo mientras está en ruta: una
// guía entregada o en trasbordo ya es historia y no se borra (el
// administrador puede corregir datos o quitar la foto).
app.delete('/guias/:numeroGuia', soloAdministradores, async (req, res, next) => {
  try {
    const { numeroGuia } = req.params;
    const guia = await buscarRegistro(numeroGuia, req.query.fechaCreacion);
    if (!guia) {
      return res.status(404).json({ error: `Guía no encontrada: ${numeroGuia}` });
    }
    if (guia.estado !== ESTADOS.EN_RUTA) {
      return res.status(409).json({
        error:
          'Solo se pueden eliminar tareas en ruta. En una guía cerrada puedes '
          + 'corregir los datos o quitar la foto.',
      });
    }
    await repo.eliminarGuia(guia);
    res.json({ eliminada: true, numero_guia: guia.numero_guia });
  } catch (err) {
    next(err);
  }
});

// Quita la foto de la entrega (solo administrador). La guía sigue igual.
app.delete('/guias/:numeroGuia/foto', soloAdministradores, async (req, res, next) => {
  try {
    const { numeroGuia } = req.params;
    const guia = await buscarRegistro(numeroGuia, req.query.fechaCreacion);
    if (!guia) {
      return res.status(404).json({ error: `Guía no encontrada: ${numeroGuia}` });
    }
    if (!guia.foto_entrega_url) {
      return res.status(404).json({ error: 'Esta guía no tiene foto de entrega.' });
    }
    let aviso = null;
    try {
      await fotos.eliminarFoto(guia.foto_entrega_url);
    } catch (err) {
      console.error(err);
      aviso = `Se quitó de la guía, pero el archivo no se pudo borrar: ${err.message}`;
    }
    guia.foto_entrega_url = '';
    guia.corregido_por_admin = true;
    guia.fecha_actualizacion = new Date().toISOString();
    await repo.actualizarGuia(guia._row, guia);
    res.json({ ...sinCamposInternos(guia), ...(aviso && { aviso_foto: aviso }) });
  } catch (err) {
    next(err);
  }
});

/*
 * Transporte tercero (ver tercero.js): sin cuenta ni sesión. Estas rutas
 * solo muestran y tocan guías de terceros.
 */

/** Tope de pedidos por conexión y hora, porque cualquiera puede entrar. */
const conTope = (tipo) => (req, res, next) => {
  if (tercero.permitido(tipo, ipDe(req))) return next();
  res.status(403).json({ error: 'Demasiados intentos seguidos. Espera un rato o avisa al almacén.' });
};

/** Lo único que el tercero ve de una guía. */
const guiaParaTercero = (g) => ({
  numero_guia: g.numero_guia,
  destinatario: g.destinatario,
  destino: g.destino,
});

/** Qué pasa con [numero] si se lo lleva un tercero (ver revisarGuia). */
async function situacionTercero(numero) {
  const [guias, sucursales, usuarios, despachos] = await Promise.all([
    repo.listarGuias({ fresco: true }),
    sucursalesParaRegistro(),
    repo.listarUsuarios(),
    repo.buscarDespachos(numero),
  ]);
  const almacenes = usuarios.filter((u) => u.almacenero).map((u) => u.nombre);
  // También las que van en camino con un traslado (no están en la hoja).
  const conTraslados = [...guias, ...transporteCarga.enCamino(despachos || [], guias)];
  return tercero.revisarGuia(conTraslados, {
    numero,
    sucursales,
    // Lo que escanea una cuenta de almacén al despachar lo lleva otro.
    esAlmacen: (nombre) => /^\s*almac[eé]n\s/i.test(String(nombre ?? ''))
      || almacenes.some((a) => mismoNombre(a, nombre)),
  });
}

const avisoOcupada = (guia) => ({
  error: transporteCarga.despachada(guia)
    ? `La guía ${guia.numero_guia} ya salió con ${guia.transporte_carga}. Avisa al almacén.`
    : ESTADOS_FINALES.has(guia.estado)
    ? `La guía ${guia.numero_guia} ya figura entregada. Avisa al almacén.`
    : `La guía ${guia.numero_guia} ya la tiene otro transportista. Avisa al almacén.`,
});

/** Quién es, según lo que escribió: { nombre } o { error } si falta algo. */
function quienTercero(cuerpo) {
  const nombre = tercero.limpio(cuerpo?.nombre, 60);
  if (nombre.length < 3) return { error: 'Escribe tu nombre.' };
  const placa = tercero.placaLimpia(cuerpo?.placa);
  if (!placa) return { error: 'Escribe la placa completa. Por ejemplo: ABC-123.' };
  return { nombre: tercero.nombreTercero(nombre, placa) };
}

// Recoger, paso 1: la IA comprueba que sea una guía de IPESA y la lee.
// Todavía no registra nada: devuelve los datos y el pase para registrarla.
app.post('/tercero/leer', conTope('leer'), async (req, res, next) => {
  const { imagenBase64, mediaType } = req.body || {};
  if (typeof imagenBase64 !== 'string' || !imagenBase64) {
    return res.status(400).json({ error: 'Falta la foto.' });
  }
  let esGuia;
  let datos;
  try {
    const tipo = mediaType || 'image/jpeg';
    [esGuia, datos] = await Promise.all([
      esGuiaDeIpesa(imagenBase64, tipo),
      leerGuiaConIA(imagenBase64, tipo),
    ]);
  } catch (err) {
    return responderFalloIA(res, err);
  }
  if (!esGuia) {
    return res.status(422).json({
      error: 'Esa foto no es de una guía de IPESA. Toma la foto a la guía completa.',
    });
  }
  const numero = tercero.numeroLimpio(datos.numero_guia);
  if (!numero) {
    return res.status(422).json({
      error: 'No se ve bien el número de la guía. Acércate y toma otra foto.',
    });
  }
  try {
    const r = await situacionTercero(numero);
    if (r.situacion === 'ocupada') return res.status(409).json(avisoOcupada(r.guia));
    res.json({
      ...guiaParaTercero({ ...datos, ...(r.guia || {}), numero_guia: numero }),
      pase: tercero.crearPase({ ...datos, numero_guia: numero }),
    });
  } catch (err) {
    next(err);
  }
});

// Recoger, paso 2: la registra "en ruta" a su nombre, sin ubicación.
app.post('/tercero/guias', async (req, res, next) => {
  try {
    const datos = tercero.leerPase(req.body?.pase);
    if (!datos) return res.status(400).json({ error: 'Vuelve a tomar la foto de la guía.' });
    const { nombre: transportista, error } = quienTercero(req.body);
    if (error) return res.status(400).json({ error });

    const { situacion, guia } = await situacionTercero(datos.numero_guia);
    if (situacion === 'ocupada') return res.status(409).json(avisoOcupada(guia));
    const ahora = new Date().toISOString();
    // Ya estaba registrada: es esa misma fila, a nombre de quien la tiene.
    if (situacion === 'suya') {
      if (tercero.pasarA(guia, transportista)) {
        guia.fecha_actualizacion = ahora;
        await repo.actualizarGuia(guia._row, guia);
      }
      return res.json(guiaParaTercero(guia));
    }
    if (situacion === 'tomar') {
      // El almacén ya la había escaneado: es esa misma, que ahora lleva él.
      Object.assign(guia, {
        transbordo_estado: TRANSBORDO.ACEPTADO,
        transbordo_a: '',
        transbordo_de: guia.transportista,
        transportista,
        fecha_actualizacion: ahora,
      });
      await repo.actualizarGuia(guia._row, guia);
      return res.status(201).json(guiaParaTercero(guia));
    }
    const comprobante = {
      razonSocial: datos.agencia_razon_social,
      ruc: datos.agencia_ruc,
      monto: datos.agencia_monto,
      numero: datos.agencia_comprobante,
    };
    const nueva = {
      numero_guia: datos.numero_guia,
      estado: ESTADOS.EN_RUTA,
      tipo_entrega: tipoSegunComprobante(undefined, comprobante),
      origen: datos.origen || 'Sin leer',
      destino: datos.destino || 'Sin leer',
      transportista,
      destinatario: datos.destinatario || 'Sin leer',
      geo_lat: '',
      geo_lng: '',
      corregido_por_admin: false,
      fecha_creacion: ahora,
      fecha_actualizacion: ahora,
      numero_pedido: datos.numero_pedido || '',
      numero_entrega: datos.numero_entrega || '',
      ...columnasComprobante(comprobante),
    };
    await repo.crearGuias([nueva]);
    res.status(201).json(guiaParaTercero(nueva));
  } catch (err) {
    next(err);
  }
});

// Entregar, paso 1: las de su placa (y las que recogió con ese celular), o el
// buscador.
app.post('/tercero/pendientes', conTope('buscar'), async (req, res, next) => {
  try {
    const { buscar, numeros, placa } = req.body || {};
    const guias = tercero.buscarPendientes(await repo.listarGuias(), { buscar, numeros, placa });
    res.json({ guias: guias.map(guiaParaTercero) });
  } catch (err) {
    next(err);
  }
});

// Entregar, paso 2: la cierra con la foto que tenga (la guía firmada o el
// comprobante). No se compara con nada ni se pide la ubicación.
app.post('/tercero/entregar', conTope('entregar'), async (req, res, next) => {
  try {
    const { numeroGuia, foto } = req.body || {};
    const suyas = (await repo.listarGuias({ fresco: true })).filter(
      (g) => g.numero_guia === String(numeroGuia ?? '').trim() && tercero.esDeTercero(g),
    );
    const guia = suyas.find((g) => !ESTADOS_CERRADOS.has(g.estado));
    if (!guia) {
      // Reintento: ya había quedado cerrada (la respuesta no llegó).
      const cerrada = suyas.find((g) => ESTADOS_FINALES.has(g.estado) && g.foto_entrega_url);
      if (cerrada) return res.json(guiaParaTercero(cerrada));
      return res.status(404).json({ error: 'Esa guía ya no está pendiente.' });
    }
    if (!fotos.esFotoValida(foto)) {
      return res.status(400).json({ error: 'Falta la foto de la entrega.' });
    }
    // Si es el comprobante de una agencia, la entrega dice "en agencia".
    const [guardada, comprobante] = await Promise.all([
      intentarGuardarFoto(guia.numero_guia, foto),
      comprobanteDeEntrega(null, foto),
    ]);
    if (!guardada.url) {
      return res.status(503).json({ error: 'No se pudo guardar la foto. Vuelve a intentarlo.' });
    }
    if (comprobante) {
      Object.assign(guia, comprobante, { tipo_entrega: TIPOS_ENTREGA.AGENCIA });
    }
    // La buscó por número y estaba con otra placa: queda a nombre de quien
    // la entregó.
    const { nombre: quien } = quienTercero(req.body);
    if (quien) tercero.pasarA(guia, quien);
    guia.foto_entrega_url = guardada.url;
    guia.estado = comprobante ? ESTADOS.FINALIZADO : ESTADOS.ENTREGADO;
    guia.fecha_actualizacion = new Date().toISOString();
    guia.fecha_cierre = guia.fecha_actualizacion;
    guia.eliminacion = '';
    guia.motivo_eliminacion = '';
    limpiarTransbordoAbierto(guia);
    await repo.actualizarGuia(guia._row, guia);
    res.json(guiaParaTercero(guia));
  } catch (err) {
    next(err);
  }
});

// ── Kilometraje diario (ver kilometraje.js) ─────────────────────────────

const kmParaApp = (r) => r && {
  dia: r.dia,
  transportista: r.transportista,
  km_inicial: r.km_inicial,
  hora_inicial: r.hora_inicial,
  km_final: r.km_final,
  hora_final: r.hora_final,
  corregido_por: r.corregido_por || '',
};
const jornadaParaApp = ({ hoy, pendiente, ultimo }, dia) => ({
  aplica: true,
  dia,
  hoy: kmParaApp(hoy),
  pendiente: kmParaApp(pendiente),
  ultimo,
});

/** Solo para las cuentas a las que se les pide. */
function conductor(req, res, next) {
  if (kilometraje.seLePide(req.usuario)) return next();
  res.status(403).json({ error: 'A tu cuenta no se le pide kilometraje.' });
}

// Cómo va el transportista hoy: la app sabe si le falta algo.
app.get('/kilometraje', async (req, res, next) => {
  try {
    if (!kilometraje.seLePide(req.usuario)) return res.json({ aplica: false });
    const dia = kilometraje.diaDe(Date.now());
    const registros = await repo.listarKilometrajes();
    res.json(jornadaParaApp(kilometraje.situacion(registros, req.usuario.nombre, dia), dia));
  } catch (err) {
    next(err);
  }
});

const KM_INVALIDO = { error: 'Escribe el número que marca el tablero, sin letras ni decimales.' };

app.post('/kilometraje/inicial', conductor, async (req, res, next) => {
  try {
    const km = kilometraje.kmValido(req.body?.km);
    if (km === null) return res.status(400).json(KM_INVALIDO);
    const ahora = Date.now();
    const dia = kilometraje.diaDe(ahora);
    const { nombre } = req.usuario;
    const actual = kilometraje.situacion(await repo.listarKilometrajes(), nombre, dia);
    // Ya lo puso (reintento, u otro celular): vale el primero.
    if (actual.hoy) return res.json(jornadaParaApp(actual, dia));
    if (actual.pendiente) {
      return res.status(409).json({
        error: 'Primero pon el kilometraje final del último día que trabajaste.',
        codigo: kilometraje.CODIGO_FALTA,
      });
    }
    const duda = kilometraje.dudaInicial(km, actual.ultimo);
    if (duda && req.body?.confirmado !== true) {
      return res.status(409).json({ error: duda, codigo: kilometraje.CODIGO_CONFIRMAR });
    }
    const hoy = {
      dia,
      transportista: nombre,
      km_inicial: km,
      hora_inicial: kilometraje.horaDe(ahora),
      km_final: null,
      hora_final: '',
    };
    await repo.crearKilometraje(hoy);
    res.status(201).json(jornadaParaApp({ ...actual, hoy }, dia));
  } catch (err) {
    next(err);
  }
});

// `dia`: el de hoy, o el día anterior que quedó sin cerrar.
app.post('/kilometraje/final', conductor, async (req, res, next) => {
  try {
    const km = kilometraje.kmValido(req.body?.km);
    if (km === null) return res.status(400).json(KM_INVALIDO);
    const ahora = Date.now();
    const hoy = kilometraje.diaDe(ahora);
    const { nombre } = req.usuario;
    const registros = await repo.listarKilometrajes();
    const actual = kilometraje.situacion(registros, nombre, hoy);
    const dia = req.body?.dia ?? hoy;
    const registro = [actual.hoy, actual.pendiente].find((r) => r?.dia === dia);
    if (!registro) {
      // Reintento de un día que ya quedó cerrado.
      const cerrado = registros.some(
        (r) => r.dia === dia && dia < hoy && kilometraje.mismo(r.transportista, nombre),
      );
      if (cerrado) return res.json(jornadaParaApp(actual, hoy));
      return res.status(409).json({
        error: 'Ese día no tiene kilometraje inicial.',
        codigo: kilometraje.CODIGO_FALTA,
      });
    }
    const minimo = registro.km_final ?? registro.km_inicial;
    if (km < minimo) {
      return res.status(400).json({
        error: registro.km_final === null
          ? `El final no puede ser menor que el inicial (${kilometraje.conMiles(minimo)} km).`
          : `Ya pusiste ${kilometraje.conMiles(minimo)} km: solo puede subir. Si te equivocaste, avisa al administrador.`,
      });
    }
    const duda = kilometraje.dudaFinal(km, registro.km_inicial);
    if (duda && req.body?.confirmado !== true) {
      return res.status(409).json({ error: duda, codigo: kilometraje.CODIGO_CONFIRMAR });
    }
    registro.km_final = km;
    const hora = kilometraje.horaDe(ahora);
    registro.hora_final = dia === hoy
      ? hora
      : `${kilometraje.diaParaHoja(hoy)} ${hora}`;
    await repo.actualizarKilometraje(registro);
    res.json(jornadaParaApp(kilometraje.situacion(registros, nombre, hoy), hoy));
  } catch (err) {
    next(err);
  }
});

// Los kilometrajes de un día, para el panel. `sin_empezar`: los
// transportistas activos que aún no ponen el inicial. El sub administrador
// ve solo los de su equipo.
app.get('/kilometrajes', soloAdministradores, async (req, res, next) => {
  try {
    const dia = req.query.dia ?? kilometraje.diaDe(Date.now());
    if (!kilometraje.DIA_ISO.test(dia)) {
      return res.status(400).json({ error: 'Día inválido (usa AAAA-MM-DD).' });
    }
    const [registros, usuarios] = await Promise.all([
      repo.listarKilometrajes(),
      repo.listarUsuarios(),
    ]);
    const deSuEquipo = (nombre) => req.usuario.rol !== ROLES.SUB_ADMINISTRADOR
      || usuarios.some(
        (u) => mismoNombre(u.nombre, nombre) && mismoNombre(u.encargado, req.usuario.nombre),
      );
    const delDia = registros.filter(
      (r) => r.dia === dia && r.km_inicial !== null && deSuEquipo(r.transportista),
    );
    const orden = (a, b) => a.localeCompare(b, 'es');
    res.json({
      dia,
      registros: delDia
        .map(kmParaApp)
        .sort((a, b) => orden(a.transportista, b.transportista)),
      sin_empezar: usuarios
        .filter((u) => u.activo && u.nombre.trim() && kilometraje.seLePide(u))
        .map((u) => u.nombre.trim())
        .filter((n) => deSuEquipo(n) && !delDia.some((r) => mismoNombre(r.transportista, n)))
        .sort(orden),
    });
  } catch (err) {
    next(err);
  }
});

// Corrección del administrador. `km_final` null = lo deja pendiente.
app.patch('/kilometrajes', soloAdministrador, async (req, res, next) => {
  try {
    const { transportista, dia } = req.body || {};
    const inicial = kilometraje.kmValido(req.body?.km_inicial);
    const final = req.body?.km_final === null ? null : kilometraje.kmValido(req.body?.km_final);
    if (inicial === null || (final === null && req.body?.km_final !== null)) {
      return res.status(400).json(KM_INVALIDO);
    }
    if (final !== null && final < inicial) {
      return res.status(400).json({ error: 'El final no puede ser menor que el inicial.' });
    }
    const registro = (await repo.listarKilometrajes()).find(
      (r) => r.dia === dia && mismoNombre(r.transportista, transportista),
    );
    if (!registro) return res.status(404).json({ error: 'No hay kilometraje de ese día.' });
    registro.km_inicial = inicial;
    if (final === null) registro.hora_final = '';
    registro.km_final = final;
    registro.corregido_por = req.usuario.nombre;
    await repo.actualizarKilometraje(registro);
    res.json(kmParaApp(registro));
  } catch (err) {
    next(err);
  }
});

// eslint-disable-next-line no-unused-vars
app.use((err, _req, res, _next) => {
  console.error(err);
  // Un error de Google (trae `response`) sale como 502 con su mensaje, que
  // sirve para diagnosticar. Nunca con su propio código: un 401 de Google
  // (credencial inválida) haría creer a la app que venció la sesión y
  // sacaría a todos al ingreso.
  if (err.response) {
    return res.status(502).json({ error: `Google respondió con un error: ${err.message}` });
  }
  if (err.status) return res.status(err.status).json({ error: err.message });
  res.status(500).json({ error: 'Error interno del servidor.' });
});

module.exports = app;
