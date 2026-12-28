import 'package:flutter_test/flutter_test.dart';
import 'package:ipesa_guias/models/flete.dart';

/// Precios y rutas de ejemplo.
RutaFlete _ruta(
  String origen,
  String destino, {
  String servicio = 'Terrestre',
  List<TramoFlete> tramos = const [TramoFlete(porKg: 2)],
  List<({double? hasta, double monto})> base = const [],
  double minimo = 0,
}) => RutaFlete(
  origen: origen,
  destino: destino,
  servicio: servicio,
  tramos: tramos,
  base: base,
  minimo: minimo,
);

void main() {
  test('por kilo, con cargo base y mínimo', () {
    final r = _ruta('LIMA', 'ICA', base: [(hasta: null, monto: 5)], minimo: 30);
    expect(r.cuenta(100)!.total, 205);
    expect(r.cuenta(100)!.concepto, '100 kg × S/ 2.00');
    expect(r.cuenta(100)!.cobraMinimo, isFalse);
    expect(r.cuenta(3)!.total, 30);
    expect(r.cuenta(3)!.cobraMinimo, isTrue);
  });

  test('fijo por bulto hasta 15 kg; después, por kilo y nunca menos', () {
    final r = _ruta(
      'LIMA',
      'VIRU',
      tramos: const [
        TramoFlete(hasta: 15, fijo: 20, porBulto: true),
        TramoFlete(menosDe: 300, porKg: 0.5),
        TramoFlete(),
      ],
      minimo: 20,
    );
    expect(r.cuenta(15)!.total, 20);
    expect(r.cuenta(15, bultos: 3)!.total, 60);
    expect(r.cuenta(16, bultos: 3)!.total, 20);
    expect(r.cuenta(299.5)!.total, 149.75);
    expect(r.cuenta(300), isNull, reason: 'falta ese precio');
  });

  test('el cargo base cambia con el peso', () {
    final r = _ruta(
      'LIMA',
      'PUCALLPA',
      tramos: const [
        TramoFlete(hasta: 5, fijo: 12),
        TramoFlete(menosDe: 1000, porKg: 3),
      ],
      base: [
        (hasta: 15, monto: 30),
        (hasta: 210, monto: 60),
        (hasta: null, monto: 200),
      ],
    );
    expect(r.cuenta(5)!.total, 12);
    expect(r.cuenta(10)!.total, 60);
    expect(r.cuenta(100)!.total, 360);
    expect(r.cuenta(500)!.total, 1700);
  });

  test('el volumen cuenta solo si pesa más y se sabe a cuántos kilos', () {
    final r = _ruta('LIMA', 'ICA');
    expect(r.cuenta(10, volumen: 1)!.total, 20);
    final c = r.cuenta(10, volumen: 1, kgPorM3: 250)!;
    expect((c.total, c.kilos, c.porVolumen), (500, '250 kg', true));
    expect(r.cuenta(300, volumen: 1, kgPorM3: 250)!.porVolumen, isFalse);
  });

  test('Log y Toscano: el volumen se compara directo con el peso', () {
    const r = RutaFlete(
      origen: 'LIMA',
      destino: 'ICA',
      tramos: [TramoFlete(porKg: 1.5)],
      base: [(hasta: null, monto: 5)],
      minimo: 20,
    );
    final c = r.cuenta(0.4, volumen: 20, kgPorM3: 1)!;
    expect(c.total, 35);
    expect(c.concepto, '20 × S/ 1.50');
    expect((c.kilos, c.porVolumen, c.cobraMinimo), ('20', true, false));
    // Con más peso que volumen, el peso.
    final p = r.cuenta(30, volumen: 20, kgPorM3: 1)!;
    expect((p.total, p.kilos, p.porVolumen), (50, '30 kg', false));
  });

  test('la ciudad de una dirección', () {
    expect(ciudadDe('AV. UNO 1, CAYMA - AREQUIPA - AREQUIPA'), 'Arequipa');
    expect(ciudadDe('AV. 1, MOLLENDO - ISLAY - AREQUIPA'), 'Mollendo');
    expect(ciudadDe('JR. 2 - TRUJILLO - TRUJILLO - LA LIBERTAD'), 'Trujillo');
    expect(ciudadDe('Chiclayo'), 'Chiclayo');
    expect(ciudadDe(''), '');
  });

  group('ruta', () {
    final t = Tarifario(
      kgPorM3Aereo: 200,
      rutas: [
        _ruta('LIMA', 'Arequipa'),
        _ruta('LIMA', 'Iquitos (Aéreo)', servicio: 'Aereo'),
        _ruta('LIMA', 'Iquitos (Fluvial)'),
        _ruta('LIMA', 'Tacna', tramos: const [TramoFlete()]),
        _ruta('Lima', 'TACNA'),
        _ruta('PIURA', 'LIMA'),
        _ruta('PIURA', 'TRUJILLO'),
      ],
    );
    FleteGuia flete(String partida, List<String> destinos, [RutaElegida? e]) =>
        FleteGuia.de(
          t,
          guias: [for (final d in destinos) (partida: partida, destino: d)],
          almacen: 'Piura',
          elegida: e,
          peso: 10,
        );
    const ate = 'AV. 1, ATE - LIMA - LIMA';
    const arequipa = 'CAYMA - AREQUIPA - AREQUIPA';

    test('sale de la dirección, por provincia y primero por tierra', () {
      expect(flete(ate, [arequipa]).ruta, 'Lima → Arequipa');
      final f = flete(ate, ['PUNCHANA - MAYNAS - LORETO']);
      expect(f.ruta, 'Lima → Iquitos · Fluvial');
      expect(f.quedaAntes, isTrue);
      expect(t.destinosDesde('Lima').map((d) => d.etiqueta), [
        'Arequipa',
        'Iquitos · Fluvial',
        'Iquitos · Aéreo',
        'Tacna',
      ]);
      // Repetida: la que tiene precio.
      expect(flete(ate, ['TACNA - TACNA - TACNA']).cuenta!.total, 20);
    });

    test('si no llega ahí, falta elegir; elegida o escrita, ya no', () {
      final f = flete('PIURA - PIURA - PIURA', [arequipa]);
      expect(
        (f.faltaElegir, f.origen, f.destinoGuia),
        (true, 'Piura', 'Arequipa'),
      );
      expect(f.toJson(), isNull);
      final e = flete('PIURA - PIURA - PIURA', [
        arequipa,
      ], const RutaElegida(origen: 'Piura', hasta: 'Lima'));
      expect((e.faltaElegir, e.quedaAntes), (false, true));
      expect(e.toJson(), {'desde': 'Piura', 'hasta': 'Lima', 'monto': 20});
      final escrita = flete('PIURA - PIURA - PIURA', [
        arequipa,
      ], const RutaElegida(origen: 'Piura', hasta: 'Paita'));
      expect(escrita.faltaElegir, isFalse);
      expect(escrita.toJson(), {'desde': 'Piura', 'hasta': 'Paita'});
    });

    test('lo que ya está en otro almacén sale desde ahí', () {
      expect(flete(ate, ['CALLAO - CALLAO - CALLAO']).ruta, 'Piura → Lima');
    });

    test('de una ciudad de la que no sale, no se obliga a elegir', () {
      final f = FleteGuia.de(
        t,
        guias: [(partida: 'ICA - ICA - ICA', destino: arequipa)],
        almacen: 'Chiclayo',
        peso: 10,
      );
      expect((f.origen, f.faltaElegir, f.toJson()), (null, false, null));
    });

    test('consolidado: una sola ruta, o hay que elegirla', () {
      expect(
        flete(ate, [arequipa, 'YURA - AREQUIPA - AREQUIPA']).ruta,
        'Lima → Arequipa',
      );
      final f = flete(ate, [arequipa, 'TACNA - TACNA - TACNA']);
      expect((f.faltaElegir, f.destinoGuia), (true, 'Arequipa y Tacna'));
    });
  });
}
