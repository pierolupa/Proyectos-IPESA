const { GoogleAuth } = require('google-auth-library');
const { getAuthOptions } = require('./sheetsRepository');

/**
 * Lee una foto de Drive directo con la cuenta de servicio de la hoja, sin
 * pasar por el Apps Script (que tarda varios segundos en responder).
 *
 * Solo funciona si la carpeta "Fotos RPA" está compartida como Lector con
 * esa cuenta y la API de Drive está activada en su proyecto de Google Cloud
 * (ver README.md, "Fotos más rápidas"). Si no, `leerDirecto` devuelve null y
 * quien llama usa el Apps Script, como siempre.
 */
const SCOPES = ['https://www.googleapis.com/auth/drive.readonly'];
const ESPERA_MS = 6 * 1000;
// Después de un fallo no se insiste por un rato: así, sin el permiso, las
// fotos no tardan más que antes.
const PAUSA_MS = 5 * 60 * 1000;

let auth = null;
let pausadoHasta = 0;

function conTope(promesa, ms) {
  let reloj;
  const tope = new Promise((_, rechazar) => {
    reloj = setTimeout(() => rechazar(new Error('tardó demasiado')), ms);
  });
  return Promise.race([promesa, tope]).finally(() => clearTimeout(reloj));
}

async function descargar(id) {
  auth ??= new GoogleAuth(getAuthOptions(SCOPES));
  const token = await auth.getAccessToken();
  const respuesta = await fetch(
    `https://www.googleapis.com/drive/v3/files/${encodeURIComponent(id)}?alt=media&supportsAllDrives=true`,
    {
      headers: { Authorization: `Bearer ${token}` },
      signal: AbortSignal.timeout(ESPERA_MS),
    },
  );
  if (!respuesta.ok) {
    const detalle = await respuesta.json().catch(() => null);
    throw new Error(`${respuesta.status} ${detalle?.error?.message || ''}`.trim());
  }
  const tipo = respuesta.headers.get('content-type') || '';
  if (!tipo.startsWith('image/')) throw new Error(`no es una imagen (${tipo})`);
  const datos = Buffer.from(await respuesta.arrayBuffer());
  if (datos.length === 0) throw new Error('llegó vacía');
  return { tipo, datos };
}

/** `{ tipo, datos }` de la foto, o null si no se pudo leer directo. */
async function leerDirecto(id) {
  if (!process.env.GOOGLE_SERVICE_ACCOUNT_KEY || Date.now() < pausadoHasta) return null;
  try {
    return await conTope(descargar(id), ESPERA_MS);
  } catch (err) {
    pausadoHasta = Date.now() + PAUSA_MS;
    console.warn(`Foto directa de Drive no disponible, se usa el Apps Script: ${err.message}`);
    return null;
  }
}

module.exports = { leerDirecto };
