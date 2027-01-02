jest.mock('./sheetsRepository');
process.env.AUTH_SECRET = 'clave-solo-para-pruebas-0123456789abcdef';
const supertest = require('supertest');
const auth = require('./auth');
const repo = require('./sheetsRepository');
const { ROLES } = require('./columns');
const app = require('./app');

// 23/12/2026 07:42 en Perú.
const AHORA = Date.parse('2026-12-23T12:42:00.000Z');
const como = (sesion) => {
  const { token } = auth.crearToken(sesion);
  return (metodo, ruta, cuerpo) =>
    supertest(app)[metodo](ruta).set('Authorization', `Bearer ${token}`).send(cuerpo);
};
const oscar = () => como({ nombre: 'Oscar Demo', rol: ROLES.TRANSPORTISTA });
const admin = () => como({ nombre: 'Admin', rol: ROLES.ADMINISTRADOR });

let hoja;
const fila = (dia, km_inicial, km_final = null, transportista = 'Oscar Demo') => ({
  dia,
  transportista,
  km_inicial,
  hora_inicial: '07:00',
  km_final,
  hora_final: km_final === null ? '' : '18:00',
  corregido_por: '',
  _row: hoja.length + 2,
});
const poner = (...f) => hoja.push(fila(...f));

beforeEach(() => {
  jest.resetAllMocks();
  jest.spyOn(Date, 'now').mockReturnValue(AHORA);
  app.olvidarKilometrajes();
  hoja = [];
  repo.listarKilometrajes.mockImplementation(async () => hoja.map((r) => ({ ...r })));
  repo.crearKilometraje.mockImplementation(async (r) => {
    hoja.push({ ...r, _row: hoja.length + 2 });
  });
  repo.actualizarKilometraje.mockImplementation(async (r) => {
    hoja[r._row - 2] = { ...r };
  });
  repo.listarGuias.mockResolvedValue([]);
  repo.listarSucursales.mockResolvedValue([]);
  repo.listarUsuarios.mockResolvedValue([]);
});
afterEach(() => jest.restoreAllMocks());

const GUIA = {
  numeroGuia: 'T001-100123',
  tipoEntrega: 'cliente_final',
  origen: 'Lima',
  destino: 'Av. Demo 1',
  transportista: 'Oscar Demo',
  destinatario: 'CLIENTE DEMO',
  geo: { lat: -12, lng: -77 },
};

describe('es obligatorio para registrar guías', () => {
  it('sin el km inicial de hoy no registra, ni una ni varias', async () => {
    const una = await oscar()('post', '/guias', GUIA);
    const varias = await oscar()('post', '/guias/lote', { guias: [GUIA] });
    expect([una.status, varias.status]).toEqual([409, 409]);
    expect(una.body.codigo).toBe('falta_kilometraje');
    expect(repo.crearGuias).not.toHaveBeenCalled();
  });

  it('con el km inicial registra, y no vuelve a leer la hoja ese día', async () => {
    await oscar()('post', '/kilometraje/inicial', { km: 84320 });
    repo.listarKilometrajes.mockClear();
    expect((await oscar()('post', '/guias', GUIA)).status).toBe(201);
    expect((await oscar()('post', '/guias', { ...GUIA, numeroGuia: 'T001-100124' })).status).toBe(201);
    expect(repo.listarKilometrajes).toHaveBeenCalledTimes(1);
  });

  it('al día siguiente lo vuelve a pedir', async () => {
    poner('2026-12-23', 100, 200);
    expect((await oscar()('post', '/guias', GUIA)).status).toBe(201);
    Date.now.mockReturnValue(AHORA + 24 * 3600 * 1000);
    expect((await oscar()('post', '/guias', GUIA)).status).toBe(409);
  });

  it('a un almacén o al administrador no se les pide', async () => {
    const almacenero = como({ nombre: 'Chiclayo', rol: ROLES.TRANSPORTISTA, almacenero: true });
    const almacen = como({ nombre: 'Almacen Chocope', rol: ROLES.TRANSPORTISTA });
    for (const quien of [almacenero, almacen, admin()]) {
      expect((await quien('get', '/kilometraje')).body).toEqual({ aplica: false });
      expect((await quien('post', '/kilometraje/inicial', { km: 1 })).status).toBe(403);
      expect((await quien('post', '/guias', GUIA)).status).toBe(201);
    }
  });

  it('si la hoja no se puede leer, no lo deja parado', async () => {
    jest.spyOn(console, 'error').mockImplementation(() => {});
    repo.listarKilometrajes.mockRejectedValue(new Error('cuota'));
    expect((await oscar()('post', '/guias', GUIA)).status).toBe(201);
  });
});

describe('km inicial', () => {
  it('lo guarda con su nombre y su hora de Perú, sin placa', async () => {
    const res = await oscar()('post', '/kilometraje/inicial', { km: 84320, transportista: 'Otro' });
    expect(res.status).toBe(201);
    expect(hoja[0]).toMatchObject({
      dia: '2026-12-23', transportista: 'Oscar Demo', km_inicial: 84320, hora_inicial: '07:42', km_final: null,
    });
    expect(res.body.hoy.km_inicial).toBe(84320);
  });

  it('una sola vez al día: el reintento no lo cambia', async () => {
    poner('2026-12-23', 100);
    const res = await oscar()('post', '/kilometraje/inicial', { km: 999 });
    expect(res.status).toBe(200);
    expect(res.body.hoy.km_inicial).toBe(100);
    expect(repo.crearKilometraje).not.toHaveBeenCalled();
  });

  it.each([[''], ['abc'], [12.5], [-1], [null], [99999999]])('no acepta %p', async (km) => {
    expect((await oscar()('post', '/kilometraje/inicial', { km })).status).toBe(400);
  });

  it('si no cuadra con el último, pide confirmarlo', async () => {
    poner('2026-12-22', 84000, 84320);
    for (const km of [8432, 99000]) {
      const res = await oscar()('post', '/kilometraje/inicial', { km });
      expect([res.status, res.body.codigo]).toEqual([409, 'confirmar_km']);
    }
    // Otro carro: lo confirma y pasa.
    const ok = await oscar()('post', '/kilometraje/inicial', { km: 8432, confirmado: true });
    expect(ok.status).toBe(201);
  });
});

describe('km final', () => {
  it('si faltó el de un día anterior, lo pide antes del inicial de hoy', async () => {
    poner('2026-12-19', 84000);
    const estado = (await oscar()('get', '/kilometraje')).body;
    expect(estado).toMatchObject({ aplica: true, hoy: null, pendiente: { dia: '2026-12-19', km_inicial: 84000 } });
    expect((await oscar()('post', '/kilometraje/inicial', { km: 84200 })).status).toBe(409);

    const cierre = await oscar()('post', '/kilometraje/final', { km: 84150, dia: '2026-12-19' });
    expect(cierre.body).toMatchObject({ pendiente: null, ultimo: { dia: '2026-12-19', km: 84150 } });
    expect(hoja[0].hora_final).toBe('23/12/2026 07:42');
    expect((await oscar()('post', '/kilometraje/inicial', { km: 84150 })).status).toBe(201);
  });

  it('no puede ser menor que el inicial, y uno rarísimo se confirma', async () => {
    poner('2026-12-23', 84320);
    expect((await oscar()('post', '/kilometraje/final', { km: 84319 })).status).toBe(400);
    const raro = await oscar()('post', '/kilometraje/final', { km: 844670 });
    expect([raro.status, raro.body.codigo]).toEqual([409, 'confirmar_km']);
    expect((await oscar()('post', '/kilometraje/final', { km: 84467 })).body.hoy.km_final).toBe(84467);
  });

  it('si siguió manejando lo puede subir, nunca bajar', async () => {
    poner('2026-12-23', 100, 200);
    expect((await oscar()('post', '/kilometraje/final', { km: 180 })).status).toBe(400);
    expect((await oscar()('post', '/kilometraje/final', { km: 230 })).body.hoy.km_final).toBe(230);
  });

  it('no toca los días ya cerrados ni los de otros', async () => {
    poner('2026-12-21', 100, 200);
    poner('2026-12-22', 200, 300);
    poner('2026-12-23', 50, null, 'Luis Demo');
    await oscar()('post', '/kilometraje/final', { km: 900, dia: '2026-12-21' });
    expect((await oscar()('post', '/kilometraje/final', { km: 900 })).status).toBe(409);
    expect(repo.actualizarKilometraje).not.toHaveBeenCalled();
  });
});

describe('panel', () => {
  const usuarios = [
    { nombre: 'Oscar Demo', rol: 'transportista', activo: true, encargado: 'Encargado Demo', pin: '1' },
    { nombre: 'Luis Demo', rol: 'transportista', activo: true, encargado: '', pin: '1' },
    { nombre: 'Ana Demo', rol: 'transportista', activo: true, encargado: 'Encargado Demo', pin: '1' },
    { nombre: 'Baja Demo', rol: 'transportista', activo: false, encargado: '', pin: '1' },
    { nombre: 'Almacen Piura', rol: 'transportista', activo: true, encargado: '', pin: '1' },
  ];
  beforeEach(() => repo.listarUsuarios.mockResolvedValue(usuarios));

  it('muestra los del día y quién no empezó', async () => {
    poner('2026-12-23', 10, 60);
    poner('2026-12-22', 5, 10);
    const res = await admin()('get', '/kilometrajes?dia=2026-12-23');
    expect(res.body.registros.map((r) => r.transportista)).toEqual(['Oscar Demo']);
    expect(res.body.sin_empezar).toEqual(['Ana Demo', 'Luis Demo']);
    expect(JSON.stringify(res.body)).not.toContain('pin');
  });

  it('el encargado ve solo su equipo y no corrige; el transportista no entra', async () => {
    poner('2026-12-23', 10, 60);
    poner('2026-12-23', 10, 60, 'Luis Demo');
    const sub = como({ nombre: 'Encargado Demo', rol: ROLES.SUB_ADMINISTRADOR });
    const res = await sub('get', '/kilometrajes?dia=2026-12-23');
    expect(res.body.registros.map((r) => r.transportista)).toEqual(['Oscar Demo']);
    expect(res.body.sin_empezar).toEqual(['Ana Demo']);
    const cambio = { transportista: 'Oscar Demo', dia: '2026-12-23', km_inicial: 1, km_final: 2 };
    expect((await sub('patch', '/kilometrajes', cambio)).status).toBe(403);
    expect((await oscar()('patch', '/kilometrajes', cambio)).status).toBe(403);
    expect((await oscar()('get', '/kilometrajes')).status).toBe(403);
  });

  it('el administrador corrige y queda anotado quién fue', async () => {
    poner('2026-12-23', 10, 60);
    const c = { transportista: 'Oscar Demo', dia: '2026-12-23' };
    expect((await admin()('patch', '/kilometrajes', { ...c, km_inicial: 90, km_final: 60 })).status).toBe(400);
    expect((await admin()('patch', '/kilometrajes', { ...c, km_inicial: 90 })).status).toBe(400);
    expect((await admin()('patch', '/kilometrajes', { ...c, dia: '2026-01-01', km_inicial: 1, km_final: 2 })).status).toBe(404);
    const res = await admin()('patch', '/kilometrajes', { ...c, km_inicial: 20, km_final: null });
    expect(res.body).toMatchObject({ km_inicial: 20, km_final: null, hora_final: '', corregido_por: 'Admin' });
  });
});
