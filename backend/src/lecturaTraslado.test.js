const mockGenerar = jest.fn();
jest.mock('@google/genai', () => ({
  GoogleGenAI: jest.fn().mockImplementation(() => ({ models: { generateContent: mockGenerar } })),
}));
process.env.GEMINI_API_KEY = 'clave-de-prueba';
const { leerTraslado, validarLectura } = require('./lecturaTraslado');

const leido = (mas = {}) => ({
  nro_guia: 'T001-100201', cliente: 'CLIENTE DEMO S.A.C.', ruc: '20123456789', punto_partida: 'CHICLAYO',
  punto_llegada: 'AV. PRUEBA 1, CAYMA - AREQUIPA - AREQUIPA', pedido: '0188169878', entrega: '0080213036',
  peso: '25', bultos: '2', peso_seguro: true, bultos_seguro: true, confianza: 95, orden_compra: '', ...mas,
});
const numeros = (mas) => {
  const d = validarLectura(leido(mas), 'T001-100201');
  return [d.numero_pedido, d.numero_entrega];
};
const sinEspera = { esperas: [0, 0, 0] };
const error = (status, mensaje = 'x') => Object.assign(new Error(mensaje), { status });
/** Responde la extracción con [extraccion] (en orden) y la verificación aparte. */
const responder = (extraccion, verificacion = 'T001-100201') => {
  const cola = [...extraccion];
  mockGenerar.mockImplementation(async ({ config }) => {
    const r = config.responseMimeType ? cola.shift() : verificacion;
    if (r instanceof Error) throw r;
    return { text: typeof r === 'string' ? r : JSON.stringify(r) };
  });
};

beforeEach(() => mockGenerar.mockReset());

describe('validaciones', () => {
  it('pedido y entrega sin los ceros de relleno', () => {
    expect(numeros({})).toEqual(['188169878', '80213036']);
    expect(numeros({ pedido: '4912345678', entrega: '81213036' })).toEqual(['4912345678', '81213036']);
    expect(numeros({ pedido: '4612345678', entrega: '81213036' })).toEqual(['4612345678', '81213036']);
  });

  it('si no calzan entre sí, los dos vacíos', () => {
    expect(numeros({ entrega: '81213036' })).toEqual(['', '']);
    expect(numeros({ pedido: '4912345678' })).toEqual(['', '']);
    expect(numeros({ pedido: '' })).toEqual(['', '80213036']);
  });

  it('quita el dígito fantasma; lo demás queda vacío', () => {
    expect(numeros({ pedido: '3188171675', entrega: '980213036' })).toEqual(['188171675', '80213036']);
    expect(numeros({ pedido: '18816987', entrega: '90213036' })).toEqual(['', '']);
    expect(numeros({ pedido: '491234567', entrega: '' })).toEqual(['', '']);
    // La orden de compra del cliente no es el pedido.
    expect(numeros({ pedido: '4500039967', entrega: '' })).toEqual(['', '']);
    expect(numeros({ pedido: '4600151077', orden_compra: '4600151077', entrega: '' })).toEqual(['', '']);
  });

  it('volumen: el de la V; si está y no se lee, solo avisa', () => {
    const v = (mas) => validarLectura(leido(mas), '');
    expect(v({})).toMatchObject({ volumen: null, volumen_dudoso: false });
    expect(v({ volumen: '1,200 m3', volumen_seguro: true, hay_volumen: true }))
      .toMatchObject({ volumen: 1.2, volumen_dudoso: false });
    const dudoso = v({ volumen: '0.8', volumen_seguro: false, hay_volumen: true });
    expect(dudoso).toMatchObject({ volumen: null, volumen_dudoso: true, peso: 25, bultos: 2 });
    expect(dudoso.error).toBeUndefined();
  });

  it('peso y bultos: como los escriben, y solo si la IA está segura', () => {
    expect(validarLectura(leido({ peso: '25,5', bultos: '02' }), '')).toMatchObject({ peso: 25.5, bultos: 2 });
    expect(validarLectura(leido({ peso_seguro: false, bultos: '' }), '')).toMatchObject({ peso: null, bultos: null });
  });

  it('nunca el RUC de IPESA', () => {
    expect(validarLectura(leido({ ruc: '20101639275' }), '').ruc).toBe('');
  });

  it.each([
    [{ nro_guia: '' }, '', 'Sin nro guía'],
    [{ confianza: 79 }, '', 'Borrosa'],
    [{ confianza: undefined }, '', 'Borrosa'],
    [{ nro_guia: 'T01-55' }, '', 'Nro inválido'],
    [{}, 'T001-100264', 'Lectura dudosa'],
  ])('bloquea %j con segunda lectura "%s": %s', (mas, segunda, motivo) => {
    expect(validarLectura(leido(mas), segunda).error.motivo).toBe(motivo);
  });

  it('la segunda lectura ilegible, vacía o con ceros de más no bloquea', () => {
    for (const v of ['ILEGIBLE', '', 't001 - 0100201']) {
      expect(validarLectura(leido(), v).error).toBeUndefined();
    }
    expect(validarLectura(leido(), 'T001-100264').error.lecturas).toEqual(['T001-100201', 'T001-100264']);
  });
});

describe('llamadas a la IA', () => {
  beforeEach(() => jest.spyOn(console, 'error').mockImplementation(() => {}));

  it('dos lecturas a la vez, con temperatura 0', async () => {
    responder([leido()]);
    expect(await leerTraslado('foto', 'image/jpeg', sinEspera)).toMatchObject({ numero_guia: 'T001-100201', peso: 25 });
    expect(mockGenerar).toHaveBeenCalledTimes(2);
    expect(mockGenerar.mock.calls.every(([c]) => c.config.temperature === 0)).toBe(true);
  });

  it('reintenta solo la extracción; con Google congestionado, al final el modelo de respaldo', async () => {
    responder([error(503), error(503), leido()]);
    await leerTraslado('foto', 'image/jpeg', sinEspera);
    const extracciones = mockGenerar.mock.calls.filter(([c]) => c.config.responseMimeType);
    expect(extracciones.map(([c]) => c.model)).toEqual([
      expect.not.stringMatching('latest'), expect.not.stringMatching('latest'), 'gemini-flash-latest',
    ]);
    expect(mockGenerar).toHaveBeenCalledTimes(4);
  });

  it('un JSON roto se reintenta; si la verificación falla no bloquea', async () => {
    responder(['no es json', leido()], error(500));
    expect((await leerTraslado('foto', 'image/jpeg', sinEspera)).error).toBeUndefined();
  });

  it('sin créditos no reintenta y lo dice', async () => {
    responder([error(402)]);
    await expect(leerTraslado('foto', 'image/jpeg', sinEspera)).rejects.toMatchObject({
      status: 402, message: expect.stringMatching('Sin créditos'),
    });
    expect(mockGenerar).toHaveBeenCalledTimes(2);
  });

  it('ocupada tres veces: 429, para que la app espere', async () => {
    responder([error(429), error(429), error(429)]);
    await expect(leerTraslado('foto', 'image/jpeg', sinEspera)).rejects.toMatchObject({ status: 429 });
  });
});
