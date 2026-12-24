const mockGenerateContent = jest.fn();
jest.mock('@google/genai', () => ({
  GoogleGenAI: jest.fn().mockImplementation(() => ({ models: { generateContent: mockGenerateContent } })),
}));

process.env.GEMINI_API_KEY = 'prueba';
const {
  leerGuiaConIA, pedidoValido, leerNumeroGuia, leerComprobante, claveGuia, comprobanteDe, hayComprobante,
} = require('./ocrAgente');

const responde = (json) => mockGenerateContent.mockResolvedValueOnce({ text: JSON.stringify(json) });

describe('claveGuia', () => {
  it('ignora ceros a la izquierda, espacios, N° y confusiones O/0 e I/1 de la serie', () => {
    const clave = claveGuia('T001-93506');
    for (const leido of ['T001-0093506', 't001 - 93506', 'T001 N° 0093506', 'TOO1-93506', 'TO01-93506']) {
      expect(claveGuia(leido)).toBe(clave);
    }
    expect(claveGuia('T001-93507')).not.toBe(clave);
    expect(claveGuia('T002-93506')).not.toBe(clave);
  });
});

describe('leerNumeroGuia', () => {
  beforeEach(() => mockGenerateContent.mockReset());

  it('no le pasa la lista a la IA (que lea el número tal cual)', async () => {
    responde({ numero_guia: 'T001-93506' });
    const r = await leerNumeroGuia('ZmFrZQ==', 'image/jpeg', ['T001-93506', 'T001-93507']);
    expect(r).toEqual({ numero_guia: 'T001-93506', agencia_razon_social: null, agencia_ruc: null, agencia_monto: null, agencia_comprobante: null });
    const prompt = mockGenerateContent.mock.calls[0][0].contents[1].text;
    expect(prompt).not.toContain('T001-93507');
    expect(prompt).not.toContain('T001-93506');
  });

  it('si la IA lo lee con ceros u otra forma, lo cambia por el de la lista', async () => {
    responde({ numero_guia: 'TOO1 - 0093507' });
    const r = await leerNumeroGuia('ZmFrZQ==', 'image/jpeg', ['T001-93506', 'T001-93507']);
    expect(r).toEqual({ numero_guia: 'T001-93507', agencia_razon_social: null, agencia_ruc: null, agencia_monto: null, agencia_comprobante: null });
  });

  it('si no es de la lista devuelve lo leído, y null si no se ve', async () => {
    responde({ numero_guia: 'X999-1' });
    expect(await leerNumeroGuia('ZmFrZQ==', 'image/jpeg', ['T001-1'])).toEqual({ numero_guia: 'X999-1', agencia_razon_social: null, agencia_ruc: null, agencia_monto: null, agencia_comprobante: null });
    responde({ numero_guia: null });
    expect(await leerNumeroGuia('ZmFrZQ==', 'image/jpeg', [])).toEqual({ numero_guia: null, agencia_razon_social: null, agencia_ruc: null, agencia_monto: null, agencia_comprobante: null });
  });
});

describe('comprobante de agencia', () => {
  beforeEach(() => mockGenerateContent.mockReset());

  it('limpia lo que lee la IA: RUC de 11 dígitos, sin el de IPESA, y el total como número', () => {
    expect(
      comprobanteDe({
        agencia_razon_social: ' TURISMO INTERNACIONAL PALOMINO S.A.C. ',
        agencia_ruc: '20515659324',
        agencia_monto: 'S/ 70.00',
      }),
    ).toEqual({
      agencia_razon_social: 'TURISMO INTERNACIONAL PALOMINO S.A.C.',
      agencia_ruc: '20515659324',
      agencia_monto: 70,
      agencia_comprobante: null,
    });
    expect(comprobanteDe({ agencia_ruc: '20101639275', agencia_razon_social: 'IPESA S.A.C.' })).toEqual({
      agencia_razon_social: null,
      agencia_ruc: null,
      agencia_monto: null,
      agencia_comprobante: null,
    });
    // El número del comprobante, limpio; nunca el número de la guía.
    expect(comprobanteDe({ agencia_comprobante: 'N° g003 - 0072373' }).agencia_comprobante).toBe('G003-0072373');
    expect(comprobanteDe({ agencia_comprobante: 'T001-95178' }).agencia_comprobante).toBeNull();
    // Ticket de Shalom: la GRR que menciona no es su número; su N° de orden sí.
    expect(comprobanteDe({ agencia_comprobante: '001-0095448', agencia_guia_referida: 'GRR: 001-0095448' }).agencia_comprobante).toBeNull();
    expect(comprobanteDe({ agencia_comprobante: 'GRR: 001-0095448' }).agencia_comprobante).toBeNull();
    expect(comprobanteDe({ agencia_comprobante: '98678356', agencia_guia_referida: '001-0095448' }).agencia_comprobante).toBe('98678356');
    const ruc = '20601857457';
    expect(comprobanteDe({ agencia_ruc: ruc, agencia_monto: '1.234,50' }).agencia_monto).toBe(1234.5);
    expect(comprobanteDe({ agencia_ruc: ruc, agencia_monto: '13,00' }).agencia_monto).toBe(13);
    expect(comprobanteDe({ agencia_ruc: '2060185745' }).agencia_ruc).toBeNull();
  });

  it('no inventa una agencia: sin número de comprobante ni RUC, no hay comprobante', () => {
    const nada = {
      agencia_razon_social: null,
      agencia_ruc: null,
      agencia_monto: null,
      agencia_comprobante: null,
    };
    // T001-98855: el transportista de la propia guía, con un monto inventado.
    expect(comprobanteDe({ agencia_razon_social: 'Transportes Natale', agencia_monto: 180 })).toEqual(nada);
    // T001-98931: el sello "CARGO DISTRIBUCIÓN" de IPESA (P = 1.0, B = 1).
    expect(comprobanteDe({ agencia_comprobante: '2', agencia_monto: 1 })).toEqual(nada);
    expect(hayComprobante(comprobanteDe({ agencia_comprobante: '2', agencia_monto: 1 }))).toBe(false);
    // T001-97753: el transportista de la guía, con su RUC real y un "3".
    expect(comprobanteDe({
      agencia_razon_social: 'TRANSPORTES NATALE S.A.C.',
      agencia_ruc: '20613317997',
      agencia_comprobante: '3',
      agencia_monto: 60,
      transportista_guia: 'TRANSPORTE NATALE S.A.C',
      transportista_guia_ruc: '20613317997',
    })).toEqual(nada);
    // Aunque la IA no copie el RUC, el nombre del transportista basta.
    expect(comprobanteDe({
      agencia_razon_social: 'Transportes Natale',
      agencia_ruc: '20613317997',
      transportista_guia: 'TRANSPORTE NATALE S.A.C',
    })).toEqual(nada);
    // Una agencia distinta del transportista de la guía sí vale.
    expect(comprobanteDe({
      agencia_razon_social: 'SHALOM EMPRESARIAL S.A.C.',
      agencia_ruc: '20512528458',
      transportista_guia: 'TRANSPORTE NATALE S.A.C',
      transportista_guia_ruc: '20613317997',
    }).agencia_ruc).toBe('20512528458');
    // Uno de verdad sigue valiendo, aunque no se lea el RUC.
    expect(comprobanteDe({ agencia_comprobante: 'F017-0034441', agencia_monto: 70 }).agencia_monto).toBe(70);
  });

  it('solo hay agencia si la IA confirma un papel aparte, y nunca con un RUC de la propia guía', async () => {
    const nada = {
      agencia_razon_social: null,
      agencia_ruc: null,
      agencia_monto: null,
      agencia_comprobante: null,
    };
    const shalom = {
      agencia_razon_social: 'SHALOM EMPRESARIAL S.A.C.',
      agencia_ruc: '20512528458',
      agencia_comprobante: '98678356',
      agencia_monto: 25,
    };
    // Sin confirmar el papel aparte (o diciendo que no), no hay agencia.
    responde(shalom);
    expect(await leerComprobante('ZmFrZQ==', 'image/jpeg')).toEqual(nada);
    responde({ ...shalom, hay_comprobante_agencia: false });
    expect(await leerComprobante('ZmFrZQ==', 'image/jpeg')).toEqual(nada);
    responde({ ...shalom, hay_comprobante_agencia: true });
    responde({ ...shalom, hay_comprobante_agencia: true }); // la segunda lectura
    expect((await leerComprobante('ZmFrZQ==', 'image/jpeg')).agencia_ruc).toBe('20512528458');
    // El RUC del destinatario (impreso en la guía) no es una agencia.
    expect(comprobanteDe({ ...shalom, rucs_de_la_guia: ['20101639275', '20512528458'] })).toEqual(nada);
    // Transporte Natale nunca es agencia, aunque no se lea el transportista.
    expect(comprobanteDe({ agencia_razon_social: 'TRANSPORTES NATALE S.A.C.', agencia_comprobante: 'F001-123456' })).toEqual(nada);
    expect(comprobanteDe({ agencia_ruc: '20613317997', agencia_comprobante: 'F001-123456' })).toEqual(nada);
  });

  it('lee el comprobante de la foto de entrega', async () => {
    responde({
      agencia_razon_social: 'SEÑOR DE LUREN EXPRESS E.I.R.L.',
      agencia_ruc: '20601857457',
      agencia_monto: 13,
      agencia_comprobante: 'G003-0072373',
      hay_comprobante_agencia: true,
    });
    // La segunda lectura lo confirma (mismo número, con otros ceros).
    responde({ agencia_comprobante: 'G003 - 72373', hay_comprobante_agencia: true });
    expect(await leerComprobante('ZmFrZQ==', 'image/jpeg')).toEqual({
      agencia_razon_social: 'SEÑOR DE LUREN EXPRESS E.I.R.L.',
      agencia_ruc: '20601857457',
      agencia_monto: 13,
      agencia_comprobante: 'G003-0072373',
    });
  });

  it('el número de guía también trae el comprobante si lo hay', async () => {
    responde({ numero_guia: 'T028-132601', agencia_razon_social: 'ITTSA', agencia_ruc: '20132272418', agencia_monto: 24, hay_comprobante_agencia: true });
    responde({ agencia_ruc: '20132272418', hay_comprobante_agencia: true });
    const r = await leerNumeroGuia('ZmFrZQ==', 'image/jpeg', ['T028-132601']);
    expect(r).toEqual({
      numero_guia: 'T028-132601',
      agencia_razon_social: 'ITTSA',
      agencia_ruc: '20132272418',
      agencia_monto: 24,
      agencia_comprobante: null,
    });
  });
});

describe('segunda lectura del comprobante de agencia', () => {
  beforeEach(() => mockGenerateContent.mockReset());
  const nada = {
    agencia_razon_social: null, agencia_ruc: null, agencia_monto: null, agencia_comprobante: null,
  };
  const tarapoto = {
    numero_guia: 'T030-6229',
    agencia_razon_social: 'TARAPOTO COURIER S.A.C.',
    agencia_ruc: '20572139060',
    agencia_monto: 33,
    agencia_comprobante: 'FF21-00001193',
    hay_comprobante_agencia: true,
  };

  it('si la segunda no ve el comprobante, no hay agencia (era inventado)', async () => {
    responde(tarapoto);
    responde({ hay_comprobante_agencia: false });
    expect(await leerNumeroGuia('ZmFrZQ==', 'image/jpeg', [])).toEqual({ numero_guia: 'T030-6229', ...nada });
    // La segunda va con calma (sin el modo rápido) y con su propio pedido.
    const segunda = mockGenerateContent.mock.calls[1][0];
    expect(segunda.config.thinkingConfig).toBeUndefined();
    expect(segunda.contents[1].text).toContain('PAPEL APARTE');
  });

  it('si la segunda lee otro RUC y otro número, tampoco', async () => {
    responde(tarapoto);
    responde({ hay_comprobante_agencia: true, agencia_ruc: '20512528458', agencia_comprobante: '98678356' });
    expect(await leerComprobante('ZmFrZQ==', 'image/jpeg')).toEqual(nada);
  });

  it('si la segunda falla, no hay agencia', async () => {
    responde(tarapoto);
    mockGenerateContent.mockRejectedValueOnce(new Error('503'));
    jest.spyOn(console, 'error').mockImplementation(() => {});
    expect(await leerComprobante('ZmFrZQ==', 'image/jpeg')).toEqual(nada);
    console.error.mockRestore();
  });

  // T001-100536: el ticket tapa al transportista de la guía y la IA lo
  // completa con la agencia.
  const union = {
    numero_guia: 'T001-100536',
    agencia_razon_social: 'TRANSPORTES DE CARGA UNION EXPRESS S.A.C.',
    agencia_ruc: null,
    agencia_monto: 60,
    agencia_comprobante: 'V319-0035191',
    agencia_guia_referida: 'T001-100536',
    transportista_guia: 'TRANSPORTES DE CARGA UNION EXPRESS S.A.C.',
    hay_comprobante_agencia: true,
  };

  it('T001-100536: es agencia aunque la IA la anote como transportista de la guía', async () => {
    responde(union);
    responde({ hay_comprobante_agencia: true, agencia_comprobante: 'V319-0035191' });
    expect(await leerNumeroGuia('ZmFrZQ==', 'image/jpeg', [])).toEqual({
      numero_guia: 'T001-100536',
      agencia_razon_social: 'TRANSPORTES DE CARGA UNION EXPRESS S.A.C.',
      agencia_ruc: null,
      agencia_monto: 60,
      agencia_comprobante: 'V319-0035191',
    });
  });

  it('también si puso el RUC de la agencia entre los de la guía (T001-100538)', async () => {
    const antezana = {
      agencia_razon_social: 'LOGISTICA ANTEZANA S.A.C.', agencia_ruc: '20613706306',
      agencia_monto: 12, agencia_comprobante: 'GE01-00125067',
    };
    responde({ ...antezana, rucs_de_la_guia: ['20101639275', '20613706306'], hay_comprobante_agencia: true });
    responde({ ...antezana, hay_comprobante_agencia: true });
    expect(await leerComprobante('ZmFrZQ==', 'image/jpeg')).toEqual(antezana);
  });

  it('en ese caso el mismo RUC no basta: tiene que coincidir el número', async () => {
    const dudosa = { ...union, agencia_ruc: '20603848141', transportista_guia_ruc: '20603848141' };
    jest.spyOn(console, 'warn').mockImplementation(() => {});
    responde(dudosa);
    responde({ hay_comprobante_agencia: true, agencia_ruc: '20603848141', agencia_comprobante: null });
    expect(await leerComprobante('ZmFrZQ==', 'image/jpeg')).toEqual(nada);
    // Y un RUC que la segunda no confirma (podría ser el del cliente) no se guarda.
    responde(dudosa);
    responde({ hay_comprobante_agencia: true, agencia_comprobante: 'V319-35191' });
    const r = await leerComprobante('ZmFrZQ==', 'image/jpeg');
    expect([r.agencia_comprobante, r.agencia_ruc]).toEqual(['V319-0035191', null]);
    console.warn.mockRestore();
  });

  it('Transporte Natale sigue sin ser agencia, y sin número propio tampoco', async () => {
    responde({ ...union, agencia_razon_social: 'TRANSPORTE NATALE S.A.C', transportista_guia: 'TRANSPORTE NATALE S.A.C' });
    expect(await leerComprobante('ZmFrZQ==', 'image/jpeg')).toEqual(nada);
    responde({ ...union, agencia_ruc: '20603848141', agencia_comprobante: '3' });
    expect(await leerComprobante('ZmFrZQ==', 'image/jpeg')).toEqual(nada);
    expect(mockGenerateContent).toHaveBeenCalledTimes(2); // sin segunda lectura
  });

  it('sin comprobante no hace la segunda lectura', async () => {
    responde({ numero_guia: 'T001-1', hay_comprobante_agencia: false });
    await leerNumeroGuia('ZmFrZQ==', 'image/jpeg', []);
    expect(mockGenerateContent).toHaveBeenCalledTimes(1);
  });
});

describe('número de pedido', () => {
  beforeEach(() => mockGenerateContent.mockReset());
  const leer = async () => (await leerGuiaConIA('ZmFrZQ==', 'image/jpeg')).numero_pedido;

  it('solo vale con 10 dígitos y si empieza con 018, 49 o 46', () => {
    expect(pedidoValido('0188199471')).toBe('0188199471');
    expect(pedidoValido('188199471')).toBe('0188199471'); // sin el cero
    expect(pedidoValido(' 4900119229 ')).toBe('4900119229');
    expect(pedidoValido('4600000506')).toBe('4600000506');
    // Órdenes de compra reales que se colaron, y pedidos incompletos.
    for (const malo of ['4500033967', '83322103', '6000184342', '4510119137', 'P16965', '0080249582',
      '018818594', '01881494989', '49000117185', '0004957OCM26', '', null]) {
      expect(pedidoValido(malo)).toBeNull();
    }
  });

  it('T013-29150: toma el que sigue a "Pedido:", no la orden de compra', async () => {
    responde({
      numero_guia: 'T013-29150',
      documentos: 'Orden de Compra:4500039967;Pedido:0188199471;N° Bultos:1;Entrega:0080249582',
      numero_pedido: '4500039967',
      numero_entrega: '0080249582',
    });
    expect(await leer()).toBe('0188199471');
    expect(mockGenerateContent).toHaveBeenCalledTimes(1);
  });

  it('aunque la orden de compra también empiece con 49', async () => {
    responde({ documentos: 'Orden de Compra:4900000001;Pedido:0188199471', numero_pedido: '4900000001' });
    expect(await leer()).toBe('0188199471');
  });

  it('T001-99771: un traslado con pedido "46…"', async () => {
    responde({ documentos: ';Pedido:4600000506;N° Bultos:1;Entrega:0081124684', numero_pedido: '4600000506' });
    expect(await leer()).toBe('4600000506');
    expect(mockGenerateContent).toHaveBeenCalledTimes(1);
  });

  it('T009-36561: una orden de compra "46…" no pasa por pedido', async () => {
    responde({ documentos: 'Orden de Compra:4600151077;Pedido:0188196747', numero_pedido: '4600151077' });
    expect(await leer()).toBe('0188196747');
    // Sin la línea completa, el "46…" se confirma con la segunda lectura.
    responde({ numero_pedido: '4600151077' });
    responde({ numero_pedido: '0188196747', orden_compra: '4600151077' });
    expect(await leer()).toBe('0188196747');
    responde({ numero_pedido: '4600151077' });
    responde({ numero_pedido: '4600151077', orden_compra: '4600151077' });
    expect(await leer()).toBeNull();
    responde({ documentos: 'Orden de Compra:4600151077;Ped', numero_pedido: '4600151077' });
    responde({ numero_pedido: '4600151077', orden_compra: null });
    expect(await leer()).toBeNull();
    // Un traslado leído sin la línea sí se acepta.
    responde({ numero_pedido: '4600000506' });
    responde({ numero_pedido: '4600000506', orden_compra: null });
    expect(await leer()).toBe('4600000506');
  });

  it('si solo leyó la orden de compra, vuelve a leer el pedido', async () => {
    responde({ numero_pedido: '83322103' });
    responde({ numero_pedido: '0188199623' });
    expect(await leer()).toBe('0188199623');
    expect(mockGenerateContent.mock.calls[1][0].contents[1].text).toContain('Pedido:');
  });

  it('si tampoco sale o la segunda lectura falla, queda vacío', async () => {
    responde({ numero_pedido: '83322103' });
    responde({ numero_pedido: '83322103' });
    expect(await leer()).toBeNull();
    responde({ numero_guia: 'T001-1', numero_pedido: '018818594' });
    mockGenerateContent.mockRejectedValueOnce(new Error('503'));
    jest.spyOn(console, 'error').mockImplementation(() => {});
    expect(await leerGuiaConIA('ZmFrZQ==', 'image/jpeg')).toMatchObject({ numero_guia: 'T001-1', numero_pedido: null });
    console.error.mockRestore();
  });

  it('una guía sin pedido no gasta la segunda lectura', async () => {
    responde({ documentos: 'N° Bultos:1;Entrega:0072122706', numero_pedido: null });
    expect(await leer()).toBeNull();
    expect(mockGenerateContent).toHaveBeenCalledTimes(1);
  });
});

describe('lectura rápida', () => {
  beforeEach(() => mockGenerateContent.mockReset());

  it('pide a la IA el razonamiento mínimo', async () => {
    responde({ numero_guia: 'T001-1' });
    await leerNumeroGuia('ZmFrZQ==', 'image/jpeg', ['T001-1']);
    expect(mockGenerateContent.mock.calls[0][0].config.thinkingConfig).toEqual({ thinkingLevel: 'minimal' });
  });

  it('si el modelo no acepta ese ajuste, repite sin él y ya no lo pide', async () => {
    mockGenerateContent.mockRejectedValueOnce(
      Object.assign(new Error('thinking_level is not supported by this model'), { status: 400 }),
    );
    responde({ agencia_razon_social: null });
    expect(await leerComprobante('ZmFrZQ==', 'image/jpeg')).toMatchObject({ agencia_razon_social: null });
    expect(mockGenerateContent.mock.calls[1][0].config.thinkingConfig).toBeUndefined();

    responde({ numero_guia: 'T001-1' });
    await leerNumeroGuia('ZmFrZQ==', 'image/jpeg', []);
    expect(mockGenerateContent).toHaveBeenCalledTimes(3);
    expect(mockGenerateContent.mock.calls[2][0].config.thinkingConfig).toBeUndefined();
  });
});

describe('esGuiaDeIpesa (transporte tercero)', () => {
  const { esGuiaDeIpesa } = require('./ocrAgente');
  const responde = (datos) => mockGenerateContent.mockResolvedValue({ text: JSON.stringify(datos) });

  it('solo acepta guías de remisión que emite IPESA', async () => {
    responde({ es_guia_de_remision: true, emisor: null, emisor_ruc: '20101639275' });
    expect(await esGuiaDeIpesa('AA', 'image/jpeg')).toBe(true);
    responde({ es_guia_de_remision: true, emisor: 'IPESA S.A.C.', emisor_ruc: null });
    expect(await esGuiaDeIpesa('AA', 'image/jpeg')).toBe(true);
    responde({ es_guia_de_remision: true, emisor: 'OTRA EMPRESA S.A.', emisor_ruc: '20000000001' });
    expect(await esGuiaDeIpesa('AA', 'image/jpeg')).toBe(false);
    responde({ es_guia_de_remision: false, emisor: 'IPESA S.A.C.', emisor_ruc: '20101639275' });
    expect(await esGuiaDeIpesa('AA', 'image/jpeg')).toBe(false);
  });
});

describe('peso y bultos anotados a mano', () => {
  beforeEach(() => mockGenerateContent.mockReset());
  const responde = (datos) => mockGenerateContent.mockResolvedValue({ text: JSON.stringify(datos) });
  const pedido = () => mockGenerateContent.mock.calls[0][0].contents[1].text;

  it('se piden con sello o sin él, y salen como números', async () => {
    responde({ numero_guia: 'T001-1', peso_a_mano: '0,3', peso_seguro: true, bultos_a_mano: '1', bultos_seguro: true });
    expect(await leerGuiaConIA('ZmFrZQ==', 'image/jpeg', { medidas: true })).toMatchObject({ peso: 0.3, bultos: 1 });
    expect(pedido()).toMatch('SIN sello');
    expect(pedido()).toMatch('"bultos_a_mano": string|null');
  });

  it('lo que no se lee bien, o si duda, queda vacío para escribirlo', async () => {
    const leer = () => leerGuiaConIA('ZmFrZQ==', 'image/jpeg', { medidas: true });
    responde({ numero_guia: 'T001-1', peso_a_mano: 'ilegible', peso_seguro: true, bultos_a_mano: null, bultos_seguro: true });
    expect(await leer()).toMatchObject({ peso: null, bultos: null });
    responde({ numero_guia: 'T001-1', peso_a_mano: '7', peso_seguro: false, bultos_a_mano: '2', bultos_seguro: true });
    expect(await leer()).toMatchObject({ peso: null, bultos: 2 });
  });

  it('en las demás pantallas no se piden', async () => {
    responde({ numero_guia: 'T001-1', peso_a_mano: '3' });
    expect(await leerGuiaConIA('ZmFrZQ==', 'image/jpeg')).not.toHaveProperty('peso');
    expect(pedido()).not.toMatch('peso_a_mano');
  });
});
