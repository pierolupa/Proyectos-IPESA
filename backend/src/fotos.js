const { Readable } = require('node:stream');
const { put, get, del } = require('@vercel/blob');
const { leerDirecto } = require('./driveDirecto');

/**
 * Foto de la entrega al cliente (guía firmada), guardada en PRIVADO: no se
 * puede abrir directo, solo a través de GET /guias/:numeroGuia/foto de
 * este backend. Así la foto de una guía firmada no queda expuesta.
 *
 * Dos lugares posibles (ver README.md, "Fotos"):
 * - Google Drive, en una carpeta de la cuenta de IPESA, a través de un
 *   Apps Script propio (apps-script/fotos-drive.gs). Se usa si están
 *   DRIVE_FOTOS_URL y DRIVE_FOTOS_CLAVE. En la hoja queda `drive:<id>`.
 * - Vercel Blob (BLOB_READ_WRITE_TOKEN, que Vercel pone solo al conectar
 *   el Blob store). En la hoja queda la URL privada del blob.
 *
 * Sin ninguno (o si Drive falla) la foto no se guarda y la entrega del
 * transportista NO se cierra: el backend responde 503 y la app la reintenta
 * sola. Nunca queda una entrega cerrada sin su foto.
 */

const PREFIJO_DRIVE = 'drive:';

function driveConfigurado() {
  return Boolean(process.env.DRIVE_FOTOS_URL && process.env.DRIVE_FOTOS_CLAVE);
}

function blobConfigurado() {
  return Boolean(process.env.BLOB_READ_WRITE_TOKEN || process.env.BLOB_STORE_ID);
}

/** Llama al Apps Script de Drive y devuelve su respuesta JSON. */
async function llamarDrive(datos, esperaMs = 25000) {
  let respuesta;
  try {
    respuesta = await fetch(process.env.DRIVE_FOTOS_URL, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ ...datos, clave: process.env.DRIVE_FOTOS_CLAVE }),
      redirect: 'follow',
      signal: AbortSignal.timeout(esperaMs),
    });
  } catch (err) {
    throw new Error(`No se pudo conectar con Google Drive (${err.message}).`);
  }
  let json;
  try {
    json = await respuesta.json();
  } catch {
    // Si el script no está publicado para "Cualquier persona", Google
    // responde con una página de inicio de sesión en vez de JSON.
    throw new Error(
      'Google Drive no respondió como se esperaba: revisa que el Apps Script '
      + 'esté implementado como aplicación web con acceso "Cualquier persona".',
    );
  }
  if (json.error) throw new Error(`Google Drive: ${json.error}`);
  return json;
}

// Guardar en Drive a veces tarda: se espera bastante (la función de
// Vercel tiene 60 s y la IA corre a la vez) y, si aun así no responde, se
// busca la foto, porque el Apps Script suele terminar de guardarla igual.
const ESPERA_GUARDAR_MS = 35 * 1000;
const ESPERA_BUSCAR_MS = 10 * 1000;

const MEDIA_TYPES = new Set(['image/jpeg', 'image/png', 'image/webp']);

function almacenamientoConfigurado() {
  return driveConfigurado() || blobConfigurado();
}

function nombreSeguro(texto) {
  return String(texto).replace(/[^A-Za-z0-9_-]/g, '_').slice(0, 60) || 'guia';
}

/**
 * Sube la foto y devuelve dónde quedó (`drive:<id>` o la URL privada del
 * blob). Lanza un Error con un mensaje legible si no se pudo — quien llama
 * decide si eso bloquea o no.
 */
async function guardarFoto(numeroGuia, foto) {
  if (!almacenamientoConfigurado()) {
    throw new Error('El almacenamiento de fotos no está configurado.');
  }
  const mediaType = MEDIA_TYPES.has(foto.mediaType) ? foto.mediaType : 'image/jpeg';
  const extension = mediaType.split('/')[1].replace('jpeg', 'jpg');
  const datos = Buffer.from(String(foto.base64), 'base64');
  if (datos.length === 0) throw new Error('La foto llegó vacía.');

  if (driveConfigurado()) {
    const inicio = new Date();
    const nombre = `${prefijoFoto(numeroGuia, inicio.toISOString())}${extension}`;
    try {
      const { id } = await llamarDrive({
        accion: 'guardar',
        nombre,
        tipo: mediaType,
        base64: datos.toString('base64'),
      }, ESPERA_GUARDAR_MS);
      if (!id) throw new Error('Google Drive no devolvió el archivo guardado.');
      return `${PREFIJO_DRIVE}${id}`;
    } catch (err) {
      // No respondió a tiempo, pero puede haberla guardado igual.
      const hallada = await buscarFoto(nombre, {
        desde: new Date(inicio.getTime() - 60 * 1000).toISOString(),
      }).catch(() => null);
      if (hallada) return hallada;
      throw err;
    }
  }

  const blob = await put(
    `entregas/${nombreSeguro(numeroGuia)}.${extension}`,
    datos,
    { access: 'private', contentType: mediaType, addRandomSuffix: true },
  );
  return blob.url;
}

/**
 * Cómo empieza el nombre de la foto de entrega de [numeroGuia] subida en
 * [fechaIso] (`T001-98390_2026-11-19.`; sigue la extensión). El documento
 * del cliente lleva otro nombre (`T001-98390_MIGO_…`), así no se confunden.
 */
function prefijoFoto(numeroGuia, fechaIso) {
  return `${nombreSeguro(numeroGuia)}_${String(fechaIso).slice(0, 10)}.`;
}

/**
 * Busca en la carpeta de Drive la foto más reciente cuyo nombre empieza
 * con [prefijo] y que se creó entre [desde] y [hasta] (ISO, opcionales).
 * Devuelve `drive:<id>` o null si no hay. Necesita la acción `buscar` del
 * Apps Script (apps-script/fotos-drive.gs).
 */
async function buscarFoto(prefijo, { desde, hasta } = {}) {
  if (!driveConfigurado()) return null;
  const { id } = await llamarDrive(
    { accion: 'buscar', prefijo, desde, hasta },
    ESPERA_BUSCAR_MS,
  );
  return id ? `${PREFIJO_DRIVE}${id}` : null;
}

/** Envía la foto guardada en `url` como respuesta HTTP. */
async function enviarFoto(url, res) {
  if (url.startsWith(PREFIJO_DRIVE)) {
    const id = url.slice(PREFIJO_DRIVE.length);
    let foto = await leerDirecto(id);
    if (!foto) {
      const { base64, tipo } = await llamarDrive({ accion: 'leer', id });
      foto = { tipo, datos: Buffer.from(base64, 'base64') };
    }
    res.set('Content-Type', foto.tipo || 'image/jpeg');
    res.set('Cache-Control', 'private, max-age=86400');
    return res.send(foto.datos);
  }
  const resultado = await get(url, { access: 'private' });
  if (!resultado || !resultado.stream) {
    return res.status(404).json({ error: 'La foto ya no existe.' });
  }
  res.set('Content-Type', resultado.blob.contentType || 'image/jpeg');
  res.set('Cache-Control', 'private, max-age=86400');
  Readable.fromWeb(resultado.stream).pipe(res);
}

/**
 * Borra la foto guardada en `url` (en Drive va a la papelera). Lanza un
 * Error legible si no se pudo.
 */
async function eliminarFoto(url) {
  if (url.startsWith(PREFIJO_DRIVE)) {
    await llamarDrive({ accion: 'eliminar', id: url.slice(PREFIJO_DRIVE.length) });
    return;
  }
  await del(url);
}

/** true si `url` es una foto guardada en Vercel Blob (no en Drive). */
function estaEnBlob(url) {
  return /^https:\/\/[^/]+\.blob\.vercel-storage\.com\//.test(String(url || ''));
}

/**
 * Copia a Drive una foto que está en Vercel Blob y devuelve `drive:<id>`.
 * No la borra de Blob: quien llama la borra cuando ya guardó la nueva
 * referencia. `fecha` (YYYY-MM-DD) va en el nombre del archivo.
 */
async function copiarADrive(url, nombre, fecha) {
  if (!driveConfigurado()) throw new Error('Google Drive no está configurado.');
  const resultado = await get(url, { access: 'private' });
  if (!resultado || !resultado.stream) throw new Error('La foto ya no existe en Blob.');
  const tipo = MEDIA_TYPES.has(resultado.blob.contentType)
    ? resultado.blob.contentType
    : 'image/jpeg';
  const extension = tipo.split('/')[1].replace('jpeg', 'jpg');
  const datos = Buffer.from(await new Response(resultado.stream).arrayBuffer());
  if (datos.length === 0) throw new Error('La foto de Blob está vacía.');
  const { id } = await llamarDrive({
    accion: 'guardar',
    nombre: `${nombreSeguro(nombre)}_${fecha}.${extension}`,
    tipo,
    base64: datos.toString('base64'),
  });
  if (!id) throw new Error('Google Drive no devolvió el archivo guardado.');
  return `${PREFIJO_DRIVE}${id}`;
}

/** true si el body trae una foto con forma válida ({base64, mediaType?}). */
function esFotoValida(foto) {
  return Boolean(foto && typeof foto.base64 === 'string' && foto.base64.length > 0);
}

module.exports = {
  almacenamientoConfigurado,
  driveConfigurado,
  estaEnBlob,
  copiarADrive,
  guardarFoto,
  buscarFoto,
  prefijoFoto,
  enviarFoto,
  eliminarFoto,
  esFotoValida,
};
