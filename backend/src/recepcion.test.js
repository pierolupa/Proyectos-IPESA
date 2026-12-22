const { revisarRecepcion, soloRecibida, despachoQueLlega } = require('./recepcion');
const { pendientesPorTransportista } = require('./avisos');
const { seleccionarParaArchivar } = require('./archivo');

const g = (fecha, transportista, extra = {}) => ({
  numero_guia: 'T001-1',
  estado: 'en_ruta',
  transportista,
  fecha_creacion: `2026-12-${fecha}T10:00:00.000Z`,
  ...extra,
});
const recibida = (por) => ({ recepcion_fecha: '2026-12-10T10:00:00.000Z', recepcion_por: por });

describe('revisarRecepcion', () => {
  it('no está en la app: es nueva', () => {
    expect(revisarRecepcion([g('01', 'Luis')], 'T001-2', 'Almacen Viru')).toEqual({ situacion: 'nueva' });
  });

  it('usa el despacho más reciente, sin importar espacios ni mayúsculas', () => {
    const r = revisarRecepcion([g('01', 'Luis'), g('02', 'Rosa')], ' t001-1', 'Almacen Viru');
    expect(r.situacion).toBe('existe');
    expect(r.guia.transportista).toBe('Rosa');
  });

  it('prefiere el despacho de otro antes que la tarea del mismo almacén', () => {
    const guias = [g('01', 'Luis'), g('02', 'Almacen Viru')];
    expect(revisarRecepcion(guias, 'T001-1', 'almacen viru').guia.transportista).toBe('Luis');
    expect(revisarRecepcion([guias[1]], 'T001-1', 'Almacen Viru').situacion).toBe('existe');
  });

  it('el mismo almacén no la recibe dos veces, salvo que la despachen de nuevo', () => {
    const primera = g('01', 'Luis', recibida('Almacen Viru'));
    expect(revisarRecepcion([primera], 'T001-1', 'almacen viru '))
      .toEqual({ situacion: 'ya_recibida', guia: primera, deOtro: false });
    // Un despacho anterior a esa recepción no cuenta; uno posterior, sí.
    expect(revisarRecepcion([g('00', 'Ana'), primera], 'T001-1', 'Almacen Viru').situacion)
      .toBe('ya_recibida');
    expect(revisarRecepcion([primera, g('11', 'Rosa')], 'T001-1', 'Almacen Viru').guia.transportista)
      .toBe('Rosa');
  });

  it('la que recibió otro almacén no se puede, aunque la despachen de nuevo', () => {
    const deAte = g('01', 'Luis', recibida('Almacen Ate'));
    for (const guias of [[deAte], [deAte, g('11', 'Rosa')]]) {
      expect(revisarRecepcion(guias, 'T001-1', 'Almacen Viru'))
        .toEqual({ situacion: 'ya_recibida', guia: deAte, deOtro: true });
    }
  });

  it('una rechazada no cuenta', () => {
    expect(revisarRecepcion([g('01', 'Luis', { estado: 'rechazado' })], 'T001-1', 'V').situacion)
      .toBe('nueva');
  });
});

describe('una guía que solo tiene la recepción', () => {
  const sola = g('01', '', { estado: 'recepcion_sucursal', ...recibida('Almacen Viru') });

  it('se distingue de una guía de un transportista recibida', () => {
    expect(soloRecibida(sola)).toBe(true);
    expect(soloRecibida(g('01', 'Luis', recibida('Almacen Viru')))).toBe(false);
    expect(soloRecibida(g('01', 'Luis', { estado: 'recepcion_sucursal' }))).toBe(false);
  });

  it('no es pendiente de nadie y se archiva como las cerradas', () => {
    expect(pendientesPorTransportista([sola]).size).toBe(0);
    expect(seleccionarParaArchivar([sola, g('01', 'Luis')], '2027-01-01')).toEqual([sola]);
  });
});

describe('el despacho de otra hoja que continúa la recepción', () => {
  const d = (fecha, origen = 'ate') => ({ numero_guia: 'T001-1', fecha: `2026-12-${fecha}:00:00.000Z`, origen });
  const ahora = Date.parse('2026-12-20T00:00:00Z');
  const elegir = (lista, guias = [], quien = 'Almacen Viru') =>
    despachoQueLlega(lista, guias, 'T001-1', quien, ahora);

  it('el más reciente; de preferencia no el del propio almacén', () => {
    const ate = d('08T10');
    const sc = d('09T10', 'santa_clara');
    expect(elegir([ate, sc])).toBe(sc);
    expect(elegir([ate, sc], [], 'Almacen Santa Clara')).toBe(ate);
    expect(elegir([])).toBeNull();
  });

  it('uno que ya se recibió no se repite; uno posterior sí vale', () => {
    // Recibida el 10/12 a las 10:00.
    const antes = [g('08', '', { estado: 'recepcion_sucursal', ...recibida('Almacen Santa Clara') })];
    expect(elegir([d('08T10')], antes)).toBeNull();
    const sigue = d('11T10', 'santa_clara');
    expect(elegir([d('08T10'), sigue], antes)).toBe(sigue);
  });
});
