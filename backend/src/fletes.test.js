jest.mock('./sheetsRepository');

process.env.AUTH_SECRET = 'clave-solo-para-pruebas-0123456789abcdef';
const supertest = require('supertest');
const auth = require('./auth');
const repo = require('./sheetsRepository');
const { ROLES } = require('./columns');
const { COLUMNAS_FLETE, leerFletes, leerTransportes, tarifarioDe, fleteDe } = require('./fletes');
const app = require('./app');

/** Una fila del tarifario (precios de ejemplo). */
const fila = (transporte, origen, destino, datos = {}) =>
  COLUMNAS_FLETE.map((c, i) => [transporte, origen, destino][i] ?? datos[c] ?? '');
const leer = (...filas) => leerFletes([[...COLUMNAS_FLETE], ...filas]);

describe('tarifario', () => {
  it('cada forma de cobrar sale de las columnas que tiene llenas', () => {
    const [porKg, fijoPorBulto, porTramos, terrestre, aereo] = leer(
      fila('Uno', 'LIMA', 'Piura', { 'Tarifa por kg': 2, 'Tarifa base': 5, 'Tarifa mínima': 20 }),
      fila('Dos', 'LIMA', 'Viru', {
        '1 a 15 kg (fijo por bulto)': 10, '16 a 299 kg (por kg)': 0.5, '300 kg a más (por kg)': 0.4,
      }),
      fila('Tres', 'LIMA', 'Tacna', {
        'Hasta 1000 kg (por kg)': 0.9, '1000 a 2000 kg (por kg)': 0.8, '2000 kg a más (por kg)': 0.7, 'Tarifa mínima': 40,
      }),
      fila('Cuatro', 'LIMA', 'Pucallpa', {
        '1 a 5 kg (fijo)': 12, '5 a 999 kg (por kg)': 3, '1000 kg a más (por kg)': 2,
        'Tarifa base': '30 hasta 15 kg / 60 hasta 210 kg / 200 más',
      }),
      fila('Cuatro', 'LIMA', 'Pucallpa', {
        'Tipo de servicio': 'Aereo', 'Aéreo 1 a 7 kg (fijo)': 70, 'Aéreo 7 a 300 kg (por kg)': '9,5',
      }),
    );
    expect(porKg).toEqual({
      transporte: 'Uno', origen: 'LIMA', destino: 'Piura', servicio: 'Terrestre',
      tramos: [{ porKg: 2 }], base: [{ monto: 5 }], minimo: 20,
    });
    expect(fijoPorBulto).toMatchObject({
      tramos: [{ hasta: 15, fijo: 10, porBulto: true }, { menosDe: 300, porKg: 0.5 }, { porKg: 0.4 }], base: [], minimo: 10,
    });
    expect(porTramos).toMatchObject({
      tramos: [{ hasta: 1000, porKg: 0.9 }, { hasta: 2000, porKg: 0.8 }, { porKg: 0.7 }], minimo: 40,
    });
    expect(terrestre).toMatchObject({
      tramos: [{ hasta: 5, fijo: 12 }, { menosDe: 1000, porKg: 3 }, { porKg: 2 }], minimo: 12,
      base: [{ monto: 30, hasta: 15 }, { monto: 60, hasta: 210 }, { monto: 200 }],
    });
    expect(aereo).toMatchObject({ servicio: 'Aereo', tramos: [{ hasta: 7, fijo: 70 }, { hasta: 300, porKg: 9.5 }] });
  });

  it('se pueden mover las columnas; sin una de la ruta, se dice cuál', () => {
    const orden = [...COLUMNAS_FLETE].reverse();
    const f = Object.fromEntries(fila('Uno', 'LIMA', 'Piura', { 'Tarifa por kg': 2 }).map((v, i) => [COLUMNAS_FLETE[i], v]));
    expect(leerFletes([orden, orden.map((c) => f[c]), []])).toHaveLength(1);
    expect(() => leerFletes([['Transporte', 'Origen']])).toThrow('le falta la columna Destino');
  });

  it('las rutas de un transporte, con sus kilos por m³', () => {
    const fletes = leer(fila('Cargo Uno', 'LIMA', 'Piura', { 'Tarifa por kg': 2 }), fila('Dos', 'LIMA', 'Ica', {}));
    const transportes = leerTransportes([['cargo uno', 250, ''], [], ['Dos']]);
    const t = tarifarioDe('CARGO UNO', fletes, transportes);
    expect(t.kg_por_m3).toEqual({ terrestre: 250, aereo: null });
    expect(t.rutas).toEqual([expect.objectContaining({ destino: 'Piura' })]);
    expect(t.rutas[0]).not.toHaveProperty('transporte');
    expect(tarifarioDe('Otro', fletes, transportes)).toEqual({ kg_por_m3: { terrestre: null, aereo: null }, rutas: [] });
  });

  it('Log y Toscano comparan el volumen directo con el peso', () => {
    const transportes = leerTransportes([['Log'], ['Toscano', '', ''], ['Aval']]);
    for (const t of ['Log', 'TOSCANO']) {
      expect(tarifarioDe(t, [], transportes).kg_por_m3).toEqual({ terrestre: 1, aereo: 1 });
    }
    expect(tarifarioDe('Aval', [], transportes).kg_por_m3).toEqual({ terrestre: null, aereo: null });
    // Si algún día se llena en la hoja, vale lo de la hoja.
    expect(tarifarioDe('Log', [], leerTransportes([['Log', 250]])).kg_por_m3).toEqual({ terrestre: 250, aereo: 1 });
  });

  it('del flete que manda la app se guarda solo lo válido', () => {
    expect(fleteDe({ desde: ' Piura ', hasta: 'Lima', monto: 36.004 }))
      .toEqual({ flete_desde: 'Piura', flete_hasta: 'Lima', flete: 36 });
    for (const x of [undefined, {}, { monto: -1 }, { monto: 'x' }, { monto: 1e9 }]) {
      expect(fleteDe(x)).toEqual({ flete_desde: '', flete_hasta: '', flete: null });
    }
  });
});

describe('GET /fletes', () => {
  const pedir = (sesion) => supertest(app).get('/fletes?transporte=Uno')
    .set('Authorization', `Bearer ${auth.crearToken(sesion).token}`);
  it('solo para almaceneros', async () => {
    repo.listarFletes.mockResolvedValue(leer(fila('Uno', 'LIMA', 'Piura', { 'Tarifa por kg': 2 })));
    repo.listarTarifasTransporte.mockResolvedValue([{ nombre: 'Uno', terrestre: 250, aereo: null }]);
    repo.listarUsuarios.mockResolvedValue([
      { nombre: 'Otro', provincia: 'Lima' }, { nombre: 'ALMACEN DEMO', provincia: ' Trujillo ' },
    ]);
    const res = await pedir({ nombre: 'Almacen Demo', rol: ROLES.TRANSPORTISTA, almacenero: true });
    expect(res.body.rutas).toHaveLength(1);
    // De dónde sale: la provincia de quien pregunta.
    expect(res.body.origen).toBe('Trujillo');
    expect(res.body.kg_por_m3.terrestre).toBe(250);
    expect((await pedir({ nombre: 'Luis Demo', rol: ROLES.TRANSPORTISTA })).status).toBe(403);
  });
});
