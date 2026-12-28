// Las pestañas "Traslados", "Consolidados" y "Despachos" contra una hoja
// simulada: guarda de verdad lo que se escribe y lo devuelve al leer.
const mockHoja = { pestanas: new Map(), demora: null };
const mockCelda = ({ userEnteredValue: v = {} }) => v.numberValue ?? v.stringValue ?? '';
const mockValores = {
  get: jest.fn(async ({ range }) => {
    const [, titulo, a1, b1] = /^'(.+)'!([A-Z]*\d+):([A-Z]*\d*)$/.exec(range);
    const p = [...mockHoja.pestanas.values()].find((x) => x.titulo === titulo);
    if (!p) throw new Error(`Unable to parse range: ${range}`);
    const desde = Number(/\d+/.exec(a1)[0]);
    const hasta = Number(/\d+$/.exec(b1)?.[0] ?? p.filas.length);
    return { data: { values: p.filas.slice(desde - 1, hasta).map((f) => [...f]) } };
  }),
};
const mockHojas = {
  get: jest.fn(async () => ({
    data: { sheets: [...mockHoja.pestanas].map(([sheetId, p]) => ({ properties: { sheetId, title: p.titulo } })) },
  })),
  batchUpdate: jest.fn(async ({ requestBody: { requests } }) => {
    for (const { addSheet, appendCells, updateCells } of requests) {
      if (addSheet) mockHoja.pestanas.set(addSheet.properties.sheetId, { titulo: addSheet.properties.title, filas: [] });
      if (appendCells) mockHoja.pestanas.get(appendCells.sheetId).filas.push(...appendCells.rows.map((r) => r.values.map(mockCelda)));
      if (updateCells) {
        const { sheetId, startRowIndex: f, startColumnIndex: c } = updateCells.range;
        mockHoja.pestanas.get(sheetId).filas[f][c] = mockCelda(updateCells.rows[0].values[0]);
      }
    }
    return { data: {} };
  }),
};

jest.mock('googleapis', () => ({
  google: { sheets: () => ({ spreadsheets: { values: mockValores, ...mockHojas } }) },
}));
jest.mock('google-auth-library', () => ({
  GoogleAuth: jest.fn().mockImplementation(() => ({ getClient: async () => ({}) })),
}));

const { bultosDe, pesoDe, volumenDe, distritoDe, sucursalIpesa } = require('./despachos');
const { guiasEnCorto, codigoDeFila, filasDeHoja, hojaConFilas, totales } = require('./hojaDespacho');

const FECHA = '2026-12-24T15:05:09.000Z';
const traslado = (n, mas = {}) => ({
  fecha: FECHA, numero_guia: `T001-${100200 + n}`, transporte: 'Cargo Demo', bultos: 2, peso: 0.3, volumen: 0.5,
  cliente: 'Cliente Demo', ruc: '20123456789', partida: 'Chiclayo', destino: 'AV. UNO 1, CAYMA - AREQUIPA - AREQUIPA',
  numero_pedido: '188169878', numero_entrega: '80213036', almacen: 'Almacen Chiclayo', hoja: 'DESP-0001', reescaneo: '',
  lat: -6.77, lng: -79.84, escaneo: `escaneo-${n}`, flete_desde: 'Chiclayo', flete_hasta: 'Lima', flete: 36, ...mas,
});
const suelto = (n) => traslado(n, { bultos: null, peso: null, volumen: null, flete: null });
const filasDe = (titulo) => [...mockHoja.pestanas.values()].find((p) => p.titulo === titulo)?.filas.slice(1) ?? [];

describe('pestañas de Traslado proveedor', () => {
  let repo;
  const hoy = (mas) => repo.listarDespachos({ desde: Date.parse('2026-12-24T05:00:00Z'), fuente: 'traslado', ...mas });
  const hoja = (id) => ({ id, fecha: FECHA, transporte: 'Cargo Demo', almacen: 'Almacen Chiclayo' });
  beforeEach(() => {
    jest.resetModules();
    process.env.SHEET_ID = 'hoja-de-prueba';
    mockHoja.pestanas.clear();
    repo = require('./sheetsRepository');
  });

  it('sin la pestaña todavía no hay ninguno; el primero la crea y se lee igual', async () => {
    expect(await hoy()).toEqual([]);
    await repo.crearTraslados([traslado(1), traslado(2)]);
    expect(filasDe('Traslados')[0].slice(0, 4)).toEqual(['24/12/2026', '10:05:09', 'T001-100201', 'Cliente Demo']);
    const { lat, lng, ruc, partida, reescaneo, ...leido } = traslado(1);
    const [uno, dos] = await hoy();
    expect(uno).toEqual({ ...leido, sucursal: '', origen: 'traslado', consolidado: '' });
    expect(dos.numero_guia).toBe('T001-100202');
  });

  it('consolidado de 3 guías: 3 filas con "Conso" y una CONS con el total', async () => {
    const lote = { id: 'lote-0001', bultos: 5, peso: 48, volumen: 1.2, flete: 90.5 };
    expect(await repo.crearConsolidado(lote, [suelto(1), suelto(2), suelto(3)])).toBe('CONS-0001');
    expect(filasDe('Traslados').map((f) => [f[9], f[10], f[14], ...f.slice(20)]))
      .toEqual(Array(3).fill(['Conso', 'Conso', 'CONS-0001', 'Conso', 'Chiclayo', 'Lima', 'Conso']));
    expect(filasDe('Consolidados')[0].slice(-4)).toEqual([1.2, 'Chiclayo', 'Lima', 90.5]);
    expect(filasDe('Consolidados')).toHaveLength(1);
    expect(filasDe('Consolidados')[0]).toEqual(expect.arrayContaining([
      'CONS-0001', 'T001-100201 / T001-100202 / T001-100203', 5, 48,
    ]));
    expect((await hoy())[2]).toMatchObject({ consolidado: 'CONS-0001', bultos: 5, peso: 48, volumen: 1.2, flete: 90.5, flete_hasta: 'Lima', guias_lote: 3 });
    // El mismo lote otra vez (se perdió la respuesta): nada nuevo.
    expect(await repo.crearConsolidado(lote, [suelto(1)])).toBe('CONS-0001');
    expect(filasDe('Traslados')).toHaveLength(3);
    // Si se corta a la mitad, al reintentar se completa la misma fila.
    mockHojas.batchUpdate.mockImplementationOnce(mockHojas.batchUpdate.getMockImplementation())
      .mockRejectedValueOnce(new Error('cuota'));
    const otro = { id: 'lote-0002', bultos: 1, peso: 2 };
    await expect(repo.crearConsolidado(otro, [suelto(4)])).rejects.toThrow('cuota');
    expect(await repo.crearConsolidado(otro, [suelto(4)])).toBe('CONS-0002');
    expect(filasDe('Consolidados')).toHaveLength(2);
    expect(filasDe('Traslados')).toHaveLength(4);
  });

  it('a las pestañas de antes les pone los títulos que faltan y sus filas se leen igual', async () => {
    const { volumen, ...sinVolumen } = traslado(1);
    await repo.crearHojaDespacho(hoja('hoja-0001'));
    await repo.crearConsolidado({ id: 'lote-0001', bultos: 5, peso: 48 }, [suelto(3)]);
    // Como estaban antes del volumen y del flete.
    for (const p of mockHoja.pestanas.values()) {
      const antes = p.filas[0].indexOf('Volumen (m3)');
      p.filas = p.filas.map((f) => f.slice(0, antes));
    }
    jest.resetModules();
    repo = require('./sheetsRepository');
    expect((await hoy())[0]).toMatchObject({ consolidado: 'CONS-0001', peso: 48, volumen: null, flete: null });
    await repo.crearTraslados([sinVolumen, traslado(2)]);
    expect(await repo.crearHojaDespacho(hoja('hoja-0002'))).toBe('DESP-0002');
    expect(await repo.crearHojaDespacho(hoja('hoja-0001'))).toBe('DESP-0001');
    await repo.crearConsolidado({ id: 'lote-0002', bultos: 1, peso: 2, volumen: 3 }, [suelto(4)]);
    for (const p of mockHoja.pestanas.values()) {
      expect(p.filas[0].filter((t) => t === 'Volumen (m3)')).toHaveLength(1);
      expect(p.filas[0].at(-1)).toBe('Flete (S/)');
    }
    expect((await hoy()).map((d) => d.volumen)).toEqual([null, null, 0.5, 3]);
    expect((await hoy()).map((d) => d.flete)).toEqual([null, 36, 36, null]);
  });

  it('dos consolidados a la vez: cada uno con su código', async () => {
    await repo.crearConsolidado({ id: 'lote-0000', bultos: 1, peso: 1 }, [suelto(9)]);
    const codigos = await Promise.all([1, 2].map(
      (n) => repo.crearConsolidado({ id: `lote-000${n}`, bultos: 1, peso: 1 }, [suelto(n)]),
    ));
    expect([...codigos].sort()).toEqual(['CONS-0002', 'CONS-0003']);
  });

  it('hoja de despacho: su código, sus totales en el Excel y, al anularla, sus guías ya no salen', async () => {
    expect(await repo.crearHojaDespacho(hoja('hoja-0001'))).toBe('DESP-0001');
    // Un reintento usa la misma; otra es otro registro.
    expect(await repo.crearHojaDespacho(hoja('hoja-0001'))).toBe('DESP-0001');
    expect(await repo.crearHojaDespacho(hoja('hoja-0002'))).toBe('DESP-0002');
    await repo.crearTraslados([traslado(1), traslado(2), traslado(3, { hoja: 'DESP-0002' })]);
    const [h] = await repo.listarHojasDespacho({ fresco: true });
    const completa = hojaConFilas(h, await hoy({ fresco: true }));
    expect(completa).toMatchObject({ id: 'hoja-0001', codigo: 'DESP-0001', dia: '2026-12-24', fecha: FECHA });
    expect(completa.filas.map((f) => f.texto)).toEqual(['T001-100201', 'T001-100202']);
    await repo.actualizarHojaDespacho(completa, completa.filas);
    expect(filasDe('Despachos')[0]).toEqual([
      'DESP-0001', '24/12/2026', '10:05:09', 'Cargo Demo', 'Almacen Chiclayo', 'T001-100201 / T001-100202',
      2, 4, 0.6, '', 'hoja-0001', 1, 72,
    ]);
    await repo.anularHojaDespacho('DESP-0001', 'ANULADO 24/12/2026 11:00 por Almacen Chiclayo');
    expect((await hoy()).map((d) => d.numero_guia)).toEqual(['T001-100203']);
    expect(filasDe('Traslados')).toHaveLength(3);
  });
});

describe('la hoja impresa', () => {
  it('un consolidado es una sola fila y se cuenta una vez', () => {
    const lote = { consolidado: 'CONS-0001', bultos: 5, peso: 48.123, volumen: 0.125 };
    const filas = filasDeHoja([traslado(1), traslado(5, lote), traslado(6, lote), traslado(7, lote)]);
    expect(filas).toHaveLength(2);
    expect(filas[1]).toMatchObject({ texto: 'T001-100205 - 100206 - 100207', codigo: 'CONS-0001', distrito: 'CAYMA', bultos: 5 });
    expect(totales(filas)).toEqual({ guias: 4, bultos: 7, peso: 48.42, volumen: 0.625, flete: 72 });
  });

  it('si va a una sucursal de IPESA, el cliente dice a cuál', () => {
    const [fila] = filasDeHoja([traslado(1, { cliente: 'IPESA S.A.C.', destino: 'AV. 1, VIRU - VIRU - LA LIBERTAD' })]);
    expect(fila).toMatchObject({ cliente: 'IPESA → VIRU - VIRU - LA LIBERTAD', distrito: '' });
  });

  it('las guías en corto', () => {
    expect(guiasEnCorto(['T001-132834', 'T001-132871', 'T001-133818', 'T028-5', 'T028-77']))
      .toBe('T001-132834 - 132871 - 133818 - T028-5 - 77');
  });

  it('el distrito y la sucursal de llegada', () => {
    expect(distritoDe('CAR.PANAMERICANA SUR KM. 30.5 LOTE. B-28, LURIN - LIMA - LIMA')).toBe('LURIN');
    expect(distritoDe('X, 26 DE OCTUBRE - PIURA - PIURA')).toBe('26 DE OCTUBRE');
    expect(distritoDe('Almacen Arequipa')).toBe('');
    expect(distritoDe('CALLE UNO MZ: J LOTE: 1A - LURIGANCHO - LIMA')).toBe('');
    expect(sucursalIpesa('IPESA S.A.C.', 'AV. 1, SANTA ANITA - LIMA - LIMA')).toBe('SANTA ANITA - LIMA - LIMA');
    expect(sucursalIpesa('Cliente', 'AV. 1, SANTA ANITA - LIMA - LIMA')).toBe('');
  });

  it('el código sigue al mayor, aunque borren filas', () => {
    expect(codigoDeFila([['CONS-0007'], [''], ['']], 2, 'CONS')).toBe('CONS-0009');
    expect(codigoDeFila([['']], 0, 'DESP')).toBe('DESP-0001');
  });
});

test('volumen como lo escriben', () => {
  expect(['0.5', '1,200', '0.08 m3', '2m³', '.5', 1.2345].map(volumenDe)).toEqual([0.5, 1.2, 0.08, 2, 0.5, 1.235]);
  expect(['', null, '0', 'V', '30x20', 5000].map(volumenDe)).toEqual(Array(6).fill(null));
});

test('peso y bultos como los escriben', () => {
  expect(['0.3', '0,3', '12.5 kg', '1,200', '.5', 140].map(pesoDe)).toEqual([0.3, 0.3, 12.5, 1200, 0.5, 140]);
  expect(['', null, '0', '1/2', 'P', '-3', '999999'].map(pesoDe)).toEqual(Array(7).fill(null));
  expect(['1', '02', '3 bultos', 4, '1.5', '1/2'].map(bultosDe)).toEqual([1, 2, 3, 4, null, null]);
});
