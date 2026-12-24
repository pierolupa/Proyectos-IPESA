jest.mock('@vercel/blob', () => ({ put: jest.fn(), get: jest.fn() }));
jest.mock('google-auth-library', () => ({
  GoogleAuth: jest.fn(() => ({ getAccessToken: async () => 'token-de-prueba' })),
}));

const entornoOriginal = { ...process.env };
let fotos;

function deDrive(texto, { estado = 200, tipo = 'image/jpeg' } = {}) {
  return new Response(texto, { status: estado, headers: { 'content-type': tipo } });
}

const delScript = () => ({
  json: async () => ({ tipo: 'image/png', base64: Buffer.from('script').toString('base64') }),
});

async function ver() {
  const res = { set: jest.fn(), send: jest.fn() };
  await fotos.enviarFoto('drive:abc123', res);
  return { res, cuerpo: res.send.mock.calls[0][0].toString() };
}

const pedidas = () => global.fetch.mock.calls.map(([url]) => new URL(url).host);

describe('lectura directa de Drive', () => {
  beforeEach(() => {
    jest.resetModules();
    process.env.DRIVE_FOTOS_URL = 'https://script.google.com/macros/s/X/exec';
    process.env.DRIVE_FOTOS_CLAVE = 'clave-de-prueba';
    process.env.GOOGLE_SERVICE_ACCOUNT_KEY = '{"client_email":"x@y.z","private_key":"k"}';
    global.fetch = jest.fn();
    jest.spyOn(console, 'warn').mockImplementation(() => {});
    fotos = require('./fotos');
  });

  afterEach(() => jest.restoreAllMocks());
  afterAll(() => {
    process.env = entornoOriginal;
  });

  it('sirve la foto sin llamar al Apps Script', async () => {
    global.fetch.mockResolvedValue(deDrive('directa'));
    const { res, cuerpo } = await ver();
    expect(cuerpo).toBe('directa');
    expect(res.set).toHaveBeenCalledWith('Content-Type', 'image/jpeg');
    expect(pedidas()).toEqual(['www.googleapis.com']);
    const [url, opciones] = global.fetch.mock.calls[0];
    expect(url).toContain('/files/abc123?alt=media');
    expect(opciones.headers.Authorization).toBe('Bearer token-de-prueba');
  });

  it.each([
    ['la carpeta no está compartida', () => deDrive('{}', { estado: 404 })],
    ['la API no está activada', () => deDrive('{}', { estado: 403 })],
    ['lo que llega no es una imagen', () => deDrive('<html>', { tipo: 'text/html' })],
    ['llega vacía', () => deDrive('')],
  ])('si %s, usa el Apps Script', async (_, respuesta) => {
    global.fetch.mockResolvedValueOnce(respuesta()).mockResolvedValueOnce(delScript());
    expect((await ver()).cuerpo).toBe('script');
    expect(pedidas()).toEqual(['www.googleapis.com', 'script.google.com']);
  });

  it('después de un fallo no insiste, y a los 5 minutos vuelve a probar', async () => {
    global.fetch.mockRejectedValueOnce(new Error('sin red'));
    global.fetch.mockResolvedValueOnce(delScript()).mockResolvedValueOnce(delScript());
    await ver();
    await ver();
    expect(pedidas()).toEqual(['www.googleapis.com', 'script.google.com', 'script.google.com']);

    const luego = Date.now() + 5 * 60 * 1000 + 1;
    jest.spyOn(Date, 'now').mockReturnValue(luego);
    global.fetch.mockResolvedValueOnce(deDrive('directa'));
    expect((await ver()).cuerpo).toBe('directa');
  });

  it('sin la cuenta de servicio usa el Apps Script', async () => {
    delete process.env.GOOGLE_SERVICE_ACCOUNT_KEY;
    global.fetch.mockResolvedValue(delScript());
    expect((await ver()).cuerpo).toBe('script');
    expect(pedidas()).toEqual(['script.google.com']);
  });
});
