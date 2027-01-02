jest.mock('./sheetsRepository');

process.env.AUTH_SECRET = 'clave-solo-para-pruebas-0123456789abcdef';
const supertest = require('supertest');
const auth = require('./auth');
const repo = require('./sheetsRepository');
const { ROLES } = require('./columns');
const { nombreDeTransporte, enCamino } = require('./transporteCarga');
const { revisarGuia } = require('./tercero');
const app = require('./app');

const cabecera = (sesion) => ['Authorization', `Bearer ${auth.crearToken(sesion).token}`];
const almacen = { nombre: 'Almacen Chiclayo', rol: ROLES.TRANSPORTISTA, almacenero: true };
const chofer = { nombre: 'Luis Demo', rol: ROLES.TRANSPORTISTA };
const admin = { nombre: 'Admin Demo', rol: ROLES.ADMINISTRADOR };
const despachar = (cuerpo, sesion = almacen) =>
  supertest(app).post('/despachos-transporte').set(...cabecera(sesion)).send({ hoja: 'hoja-0001', ...cuerpo });
let serie = 0;
const datos = (numeroGuia, mas = {}) => ({
  escaneo: `foto-${numeroGuia.replace(/\W/g, '-')}-${(serie += 1)}`, numeroGuia, cliente: 'Cliente Demo SAC', ruc: '20123456789',
  partida: 'Chiclayo', destino: 'Arequipa', bultos: 2, peso: 25, ...mas,
});
const traslado = (mas = {}) => ({
  numero_guia: 'T001-1', cliente: 'Cliente Demo SAC', fecha: new Date().toISOString(), numero_pedido: '',
  numero_entrega: '', sucursal: '', transporte: 'X1', origen: 'traslado', bultos: 2, peso: 15,
  destino: 'Arequipa', almacen: 'Almacen Chiclayo', ...mas,
});
const abierta = (mas = {}) => ({
  numero_guia: 'T001-1', estado: 'en_ruta', tipo_entrega: 'cliente_final', transportista: 'Almacen Chiclayo',
  origen: 'Chiclayo', destino: 'Arequipa', destinatario: 'Cliente Demo SAC', geo_lat: -6.77, geo_lng: -79.84,
  fecha_creacion: new Date().toISOString(), fecha_actualizacion: new Date().toISOString(), _row: 9, ...mas,
});

beforeEach(() => {
  jest.resetAllMocks();
  repo.listarGuias.mockResolvedValue([]);
  repo.listarSucursales.mockResolvedValue([]);
  repo.listarTransportes.mockResolvedValue(['Cargo Demo S.A.C.']);
  repo.listarDespachos.mockResolvedValue([]);
  repo.listarHojasDespacho.mockResolvedValue([]);
  repo.crearHojaDespacho.mockResolvedValue('DESP-0001');
});

describe('despacho con transporte de carga', () => {
  it('con un transporte que tiene tarifas, no va sin la ruta del flete', async () => {
    const uno = { transporte: 'Cargo Demo S.A.C.', guias: [datos('T001-1'), datos('T001-2', { flete: { desde: 'Chiclayo', hasta: 'Lima' } })] };
    repo.listarFletes.mockResolvedValue([{ transporte: 'Otro', origen: 'LIMA', destino: 'ICA' }]);
    expect((await despachar(uno)).body.resultados.map((r) => r.error)).toEqual([undefined, undefined]);
    repo.listarFletes.mockResolvedValue([{ transporte: 'CARGO DEMO SAC', origen: 'LIMA', destino: 'ICA' }]);
    const res = await despachar(uno);
    expect(res.body.resultados).toEqual([
      { error: expect.stringContaining('Falta la ruta del flete') }, { numero_guia: 'T001-2' },
    ]);
    expect(repo.crearTraslados.mock.calls[1][0]).toHaveLength(1);
    // Un consolidado va completo o no va.
    const lote = await despachar({ ...uno, consolidado: { id: 'lote-0001', bultos: 2, peso: 10 } });
    expect(lote.body.hoja).toBeNull();
    expect(repo.crearConsolidado).not.toHaveBeenCalled();
  });

  it('individual: quedan en Traslados con sus bultos y su peso, no en la hoja de guías', async () => {
    const res = await despachar({ transporte: 'cargo demo sac', guias: [datos('T001-1'), datos('t001 - 2', { peso: '0,3', volumen: '0,5' })] });
    expect(res.status).toBe(200);
    const [[nuevos]] = repo.crearTraslados.mock.calls;
    expect(nuevos[0]).toMatchObject({
      numero_guia: 'T001-1', transporte: 'Cargo Demo S.A.C.', hoja: 'DESP-0001', bultos: 2, peso: 25, reescaneo: '',
      almacen: 'Almacen Chiclayo', cliente: 'Cliente Demo SAC', destino: 'Arequipa',
    });
    expect(nuevos[1]).toMatchObject({ numero_guia: 'T001-2', peso: 0.3, volumen: 0.5 });
    expect(res.body).toEqual({
      hoja: null, codigo: null, cerradas: [],
      resultados: [{ numero_guia: 'T001-1' }, { numero_guia: 'T001-2' }],
    });
    expect(repo.crearGuias).not.toHaveBeenCalled();
    expect(repo.actualizarGuias).not.toHaveBeenCalled();
  });

  it('con el flete: hasta dónde lo lleva y cuánto cuesta; en Rastrear no sale el monto', async () => {
    const flete = { desde: 'Piura', hasta: 'Lima', monto: 36 };
    await despachar({ transporte: 'Cargo Demo SAC', guias: [datos('T001-1', { flete }), datos('T001-2')] });
    const [[[una, otra]]] = repo.crearTraslados.mock.calls;
    expect(una).toMatchObject({ flete_desde: 'Piura', flete_hasta: 'Lima', flete: 36, destino: 'Arequipa' });
    expect(otra).toMatchObject({ flete_desde: '', flete_hasta: '', flete: null });
    repo.crearConsolidado.mockResolvedValue('CONS-0001');
    await despachar({
      transporte: 'Cargo Demo SAC', guias: [datos('T001-3', { flete })],
      consolidado: { id: 'lote-0001', bultos: 5, peso: 48, flete: { ...flete, monto: 90 } },
    });
    const [[lote, [suya]]] = repo.crearConsolidado.mock.calls;
    expect(lote.flete).toBe(90);
    expect(suya).toMatchObject({ flete_hasta: 'Lima', flete: null });

    repo.listarDespachos.mockImplementation(async ({ fuente }) => (fuente === 'traslado'
      ? [traslado({ flete: 36, flete_hasta: 'Lima' })] : []));
    const { body } = await supertest(app).get('/despachos?desde=2026-01-01T00:00:00Z').set(...cabecera(chofer));
    expect(body[0].flete_hasta).toBe('Lima');
    expect(body[0]).not.toHaveProperty('flete');
  });

  it('individual sin peso o bultos: no se guarda esa', async () => {
    const res = await despachar({
      transporte: 'Cargo Demo SAC',
      guias: [
        datos('T001-1', { peso: '' }), datos('T001-2', { bultos: 1.5 }), datos('T001-3', { peso: 0, bultos: null }),
        datos('T001-4'), datos('T01'),
      ],
    });
    expect(res.body.resultados.map((r) => r.error)).toEqual([
      'Falta peso', 'Faltan bultos', 'Falta P y B', undefined, 'Nro inválido',
    ]);
    expect(repo.crearTraslados.mock.calls[0][0]).toHaveLength(1);
  });

  it('consolidado: un solo peso para todas y un código', async () => {
    repo.crearConsolidado.mockResolvedValue('CONS-0001');
    const lote = { id: 'lote-0001', bultos: 5, peso: 48, volumen: 1.25, flete: null };
    const guias = ['T001-1', 'T001-2', 'T001-3'].map((n) => datos(n, { peso: undefined, bultos: undefined }));
    const res = await despachar({ transporte: 'Cargo Demo SAC', consolidado: lote, guias });
    expect(res.body.codigo).toBe('CONS-0001');
    expect(repo.crearConsolidado).toHaveBeenCalledWith(lote, expect.arrayContaining([expect.objectContaining({ peso: null })]));
    expect(repo.crearTraslados).not.toHaveBeenCalled();
    // Sin el total no va, y con una guía mala tampoco: completo o nada.
    repo.crearConsolidado.mockClear();
    expect((await despachar({ transporte: 'Cargo Demo SAC', consolidado: { ...lote, peso: '' }, guias })).status).toBe(400);
    const mala = await despachar({ transporte: 'Cargo Demo SAC', consolidado: lote, guias: [datos('T001-1'), datos('x')] });
    expect(mala.body.resultados).toEqual([{ error: null }, { error: 'Nro inválido' }]);
    expect(repo.crearConsolidado).not.toHaveBeenCalled();
  });

  it('el mismo escaneo enviado dos veces no se guarda dos veces', async () => {
    repo.listarDespachos.mockResolvedValue([traslado({ escaneo: 'foto-T001-1', consolidado: 'CONS-0004' })]);
    const res = await despachar({ transporte: 'Cargo Demo SAC', guias: [datos('T001-1', { escaneo: 'foto-T001-1' })] });
    expect(res.body).toMatchObject({ codigo: 'CONS-0004', resultados: [{ numero_guia: 'T001-1' }] });
    expect(repo.crearTraslados).not.toHaveBeenCalled();
  });

  it('un consolidado ya guardado no se mezcla con guías nuevas', async () => {
    repo.listarDespachos.mockResolvedValue([traslado({ escaneo: 'foto-T001-1', consolidado: 'CONS-0004' })]);
    const res = await despachar({
      transporte: 'Cargo Demo SAC',
      consolidado: { id: 'lote-0001', bultos: 5, peso: 48 },
      guias: [datos('T001-1', { escaneo: 'foto-T001-1' }), datos('T001-2')],
    });
    expect(res.status).toBe(409);
    expect(res.body.error).toMatch('CONS-0004');
    expect(repo.crearConsolidado).not.toHaveBeenCalled();
  });

  it('una guía ya escaneada se guarda otra vez, con el aviso y la nota', async () => {
    repo.listarDespachos.mockResolvedValue([traslado({ fecha: '2026-12-24T15:05:09.000Z' })]);
    const res = await despachar({ transporte: 'Cargo Demo SAC', guias: [datos('T001-1'), datos('T001-2'), datos('T001-2')] });
    expect(res.body.resultados[0].aviso).toBe(
      'La guía T001-1 ya se había escaneado 1 vez (última: 24/12/2026 10:05 por Almacen Chiclayo). Se registró DE NUEVO.',
    );
    expect(repo.crearTraslados.mock.calls[0][0][0].reescaneo)
      .toBe('Escaneo #2 · anterior: 24/12/2026 10:05:09 (Almacen Chiclayo)');
    expect(res.body.resultados[2].error).toMatch('dos veces');
  });

  it('cierra además la que ya tenía pendiente ese almacén; la de otro no se toca', async () => {
    repo.listarGuias.mockResolvedValue([
      abierta({ eliminacion: 'pendiente', transbordo_estado: 'pendiente', transbordo_a: 'Luis' }),
      abierta({ numero_guia: 'T001-2', transportista: 'Luis Demo' }),
    ]);
    const res = await despachar({ transporte: 'Cargo Demo SAC', guias: [datos('T001-1'), datos('T001-2')] });
    const [[cerradas]] = repo.actualizarGuias.mock.calls;
    expect(cerradas).toHaveLength(1);
    expect(cerradas[0]).toMatchObject({
      _row: 9, estado: 'finalizado', transporte_carga: 'Cargo Demo S.A.C.', eliminacion: '', transbordo_estado: '',
    });
    expect(res.body.cerradas[0]).not.toHaveProperty('_row');
  });

  it('sin transporte de la lista, sin guías o con la app vieja no despacha', async () => {
    const con = (mas) => despachar({ transporte: 'Cargo Demo SAC', guias: [datos('T001-1')], ...mas });
    expect((await con({ transporte: 'Norte Carga' })).status).toBe(400);
    expect((await con({ transporte: ' ' })).status).toBe(400);
    expect((await con({ guias: [] })).status).toBe(400);
    expect((await con({ guias: [datos('T001-1', { escaneo: undefined })] })).body.error).toMatch('versión nueva');
    expect((await con({ guias: Array.from({ length: 51 }, (_, i) => datos(`T001-${i}`)) })).status).toBe(400);
    expect(repo.crearTraslados).not.toHaveBeenCalled();
  });

  it('solo los almaceneros: ni transportistas ni administradores', async () => {
    for (const sesion of [chofer, admin]) {
      const c = cabecera(sesion);
      const pedidos = [
        despachar({ transporte: 'Cargo Demo SAC', guias: [datos('T001-1')] }, sesion),
        supertest(app).get('/transportes').set(...c),
        supertest(app).get('/hojas-despacho?dia=2026-12-24').set(...c),
        supertest(app).post('/hojas-despacho/DESP-0001/anular').set(...c),
        supertest(app).post('/ocr/leer-traslado').set(...c).send({ imagenBase64: 'x' }),
      ];
      for (const p of pedidos) expect((await p).status).toBe(403);
    }
  });

  it('si el administrador le cambia el estado, deja de ser un despacho', async () => {
    repo.buscarPorNumero.mockResolvedValue(abierta({ estado: 'finalizado', transporte_carga: 'X1' }));
    repo.buscarGuia?.mockResolvedValue?.(abierta({ estado: 'finalizado', transporte_carga: 'X1' }));
    const res = await supertest(app).patch('/guias/T001-1/estado').set(...cabecera(admin))
      .send({ estado: 'en_ruta', porAdmin: true });
    expect(res.status).toBe(200);
    expect(res.body).toMatchObject({ estado: 'en_ruta', transporte_carga: '' });
  });
});

test('el nombre del transporte: solo los de la lista', () => {
  expect(nombreDeTransporte('expréso  del norte', ['Expreso del Norte'])).toBe('Expreso del Norte');
  expect(nombreDeTransporte('expreso sur', ['Expreso del Norte'])).toBe('');
  expect(nombreDeTransporte('', ['-'])).toBe('');
});

test('un tercero no puede volver a tomar una que ya salió con un transporte', () => {
  const guias = [abierta({ estado: 'finalizado', transporte_carga: 'X1' })];
  const r = revisarGuia(guias, { numero: 'T001-1', sucursales: [{ nombre: 'Arequipa' }], esAlmacen: () => true });
  expect(r.situacion).toBe('ocupada');
});

test('una guía que va con un traslado sigue ocupada hasta que la reciben', () => {
  const d = traslado({ fecha: '2026-12-24T15:00:00Z' });
  expect(enCamino([d, { ...d, origen: 'ate' }], [])).toHaveLength(1);
  const [enViaje] = enCamino([d], [abierta({ fecha_creacion: '2026-12-24T12:00:00Z' })]);
  expect(enViaje).toMatchObject({ estado: 'finalizado', transporte_carga: 'X1', transportista: 'Almacen Chiclayo' });
  expect(enCamino([d], [abierta({ fecha_creacion: '2026-12-24T12:00:00Z', recepcion_fecha: '2026-12-25T15:00:00Z' })])).toEqual([]);
});

describe('se lee como una hoja de despachos más', () => {
  it('Rastrear la muestra y no repite lo que el almacén anotó en su hoja', async () => {
    const d = traslado({ almacen: 'Almacen Ate', transporte: 'Toscano' });
    repo.listarDespachos.mockImplementation(async ({ fuente }) => ({
      traslado: [d],
      ate: [{ ...d, origen: 'ate', almacen: undefined, bultos: undefined }],
      santa_clara: [],
    })[fuente]);
    repo.infoArchivo.mockResolvedValue({ pestanas: [], corte: null });
    const res = await supertest(app).get('/despachos').query({ desde: new Date(Date.now() - 86400000).toISOString() })
      .set(...cabecera(almacen));
    expect(res.status).toBe(200);
    expect(res.body).toHaveLength(1);
    expect(res.body[0]).toMatchObject({ origen: 'traslado', bultos: 2, peso: 15 });
  });

  it('el almacén que la recibe continúa esa misma guía', async () => {
    const d = traslado({ fecha: new Date(Date.now() - 86400000).toISOString() });
    repo.buscarDespachos.mockResolvedValue([d]);
    repo.infoArchivo.mockResolvedValue({ pestanas: [], corte: null });
    const res = await supertest(app).post('/recepciones')
      .set(...cabecera({ ...almacen, nombre: 'Almacen Arequipa' })).send({ numeroGuia: 'T001-1' });
    expect(res.status).toBe(201);
    expect(res.body.guia).toMatchObject({
      origen: 'Chiclayo', destino: 'Arequipa', fecha_creacion: d.fecha, recepcion_por: 'Almacen Arequipa',
    });
  });
});

describe('traslados con su flete, para el panel', () => {
  const pedir = (sesion, query = { desde: '2026-12-24T05:00:00Z', hasta: '2026-12-25T05:00:00Z' }) =>
    supertest(app).get('/traslados').query(query).set(...cabecera(sesion));
  beforeEach(() => repo.listarDespachos.mockResolvedValue([
    traslado({ fecha: '2026-12-24T15:00:00.000Z', flete: 36 }),
    traslado({ numero_guia: 'T001-2', fecha: '2026-12-24T16:00:00.000Z', almacen: 'Almacen Piura' }),
    traslado({ numero_guia: 'T001-3', fecha: '2026-12-25T06:00:00.000Z' }),
  ]));

  it('el administrador ve los de todos los almacenes en esas fechas', async () => {
    const res = await pedir(admin);
    expect(res.status).toBe(200);
    expect(res.body.map((d) => d.numero_guia)).toEqual(['T001-1', 'T001-2']);
    expect(res.body[0].flete).toBe(36);
    expect(repo.listarDespachos).toHaveBeenCalledWith(expect.objectContaining({ fuente: 'traslado' }));
    expect((await pedir(admin, { desde: '2026-12-24T05:00:00Z' })).status).toBe(400);
  });

  it('el sub administrador, solo los de los almacenes de su equipo; los demás, ninguno', async () => {
    repo.listarUsuarios.mockResolvedValue([
      { nombre: 'Almacen Piura', encargado: 'Encargado Demo' }, { nombre: 'Almacen Chiclayo', encargado: 'Otro Demo' },
    ]);
    const res = await pedir({ nombre: 'Encargado Demo', rol: ROLES.SUB_ADMINISTRADOR });
    expect(res.body.map((d) => d.numero_guia)).toEqual(['T001-2']);
    for (const sesion of [almacen, chofer, { nombre: 'Comercial', rol: ROLES.COMERCIAL }]) {
      expect((await pedir(sesion)).status).toBe(403);
    }
  });
});

describe('de qué almacén es cada usuario, para el panel', () => {
  const pedir = (sesion) => supertest(app).get('/almaceneros').set(...cabecera(sesion));
  beforeEach(() => repo.listarUsuarios.mockResolvedValue([
    { nombre: 'Almacen Piura', pin: '1', activo: true, almacenero: true, provincia: 'Piura', encargado: 'Encargado Demo' },
    { nombre: 'Despacho Demo ', pin: '2', activo: true, almacenero: true, provincia: 'Lima', encargado: 'Otro Demo' },
    { nombre: 'Almacen Cerrado', pin: '3', activo: false, almacenero: true, provincia: 'Ica', encargado: 'Otro Demo' },
    { nombre: 'Luis Demo', pin: '4', activo: true, almacenero: false, provincia: 'Lima', encargado: 'Otro Demo' },
  ]));

  it('solo los almaceneros activos, sin su PIN', async () => {
    const res = await pedir(admin);
    expect(res.body).toEqual([
      { nombre: 'Almacen Piura', almacen: 'Piura' }, { nombre: 'Despacho Demo', almacen: 'Lima' },
    ]);
  });

  it('el sub administrador ve su equipo; los demás perfiles, nada', async () => {
    const res = await pedir({ nombre: 'Encargado Demo', rol: ROLES.SUB_ADMINISTRADOR });
    expect(res.body).toEqual([{ nombre: 'Almacen Piura', almacen: 'Piura' }]);
    for (const sesion of [almacen, chofer, { nombre: 'Comercial', rol: ROLES.COMERCIAL }]) {
      expect((await pedir(sesion)).status).toBe(403);
    }
  });
});
