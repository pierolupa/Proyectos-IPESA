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
    Tarifario desde(String origen) => Tarifario(
      origen: origen,
      kgPorM3Aereo: 200,
      rutas: [
        _ruta('LIMA', 'Arequipa'),
        _ruta('LIMA', 'Iquitos (Aéreo)', servicio: 'Aereo'),
        _ruta('LIMA', 'Iquitos (Fluvial)'),
        _ruta('LIMA', 'Tacna', tramos: const [TramoFlete()]),
        _ruta('Lima', 'TACNA'),
        _ruta('PIURA', 'LIMA'),
        _ruta('PIURA', 'TRUJILLO'),
        _ruta('VIRU', 'TRUJILLO'),
      ],
    );
    FleteGuia flete(String origen, List<String> destinos, [RutaElegida? e]) =>
        FleteGuia.de(
          desde(origen),
          destinos: destinos,
          almacen: 'Piura',
          elegida: e,
          peso: 10,
        );
    const arequipa = 'CAYMA - AREQUIPA - AREQUIPA';
    const trujillo = 'JR. 2 - TRUJILLO - TRUJILLO - LA LIBERTAD';

    test('sale de la provincia del usuario; por provincia y por tierra', () {
      expect(flete('Lima', [arequipa]).ruta, 'Lima → Arequipa');
      final f = flete('Lima', ['PUNCHANA - MAYNAS - LORETO']);
      expect(f.ruta, 'Lima → Iquitos · Fluvial');
      expect((f.quedaAntes, f.reembarca), (true, false));
      expect(desde('Lima').destinosDesde('Lima').map((d) => d.etiqueta), [
        'Arequipa',
        'Iquitos · Fluvial',
        'Iquitos · Aéreo',
        'Tacna',
      ]);
      // Repetida: la que tiene precio.
      expect(flete('Lima', ['TACNA - TACNA - TACNA']).cuenta!.total, 20);
      // Sin provincia en Usuarios, la ciudad del almacén.
      expect(flete('', [trujillo]).ruta, 'Piura → Trujillo');
      expect(flete('Virú', [trujillo]).ruta, 'Viru → Trujillo');
    });

    test('si no llega ahí va a Lima, donde se reembarca', () {
      final f = flete('Piura', [arequipa]);
      expect((f.faltaElegir, f.reembarca), (false, true));
      expect(f.destinoGuia, 'Arequipa');
      expect(f.toJson(), {'desde': 'Piura', 'hasta': 'Lima', 'monto': 20});
      // A Lima misma no hay nada que reembarcar.
      expect(flete('Piura', ['CALLAO - CALLAO - CALLAO']).reembarca, isFalse);
    });

    test('elegida o escrita a mano, vale esa', () {
      final e = flete('Piura', [
        arequipa,
      ], const RutaElegida(hasta: 'Trujillo'));
      expect((e.quedaAntes, e.reembarca), (true, false));
      expect(e.toJson(), {'desde': 'Piura', 'hasta': 'Trujillo', 'monto': 20});
      final escrita = flete('Piura', [
        arequipa,
      ], const RutaElegida(hasta: 'Paita'));
      expect(escrita.faltaElegir, isFalse);
      expect(escrita.toJson(), {'desde': 'Piura', 'hasta': 'Paita'});
    });

    test('se pregunta si no hay cómo saberlo', () {
      for (final (origen, destino) in [
        ('Lima', 'CUSCO - CUSCO - CUSCO'),
        ('Viru', arequipa),
        ('Piura', 'PIURA - PIURA - PIURA'),
        ('Piura', ''),
      ]) {
        final f = flete(origen, [destino]);
        expect((f.faltaElegir, f.toJson()), (true, null), reason: destino);
      }
    });

    test('de una ciudad sin tarifas va directo y sin flete', () {
      final f = flete('Huancayo', [arequipa]);
      expect((f.faltaElegir, f.reembarca, f.cuenta), (false, false, null));
      expect(f.toJson(), {'desde': 'Huancayo', 'hasta': 'Arequipa'});
    });

    test('consolidado: una sola ruta, o hay que elegirla', () {
      expect(
        flete('Lima', [arequipa, 'YURA - AREQUIPA - AREQUIPA']).ruta,
        'Lima → Arequipa',
      );
      final f = flete('Lima', [arequipa, 'TACNA - TACNA - TACNA']);
      expect((f.faltaElegir, f.destinoGuia), (true, 'Arequipa y Tacna'));
      // Las dos se reembarcan en Lima.
      expect(
        flete('Piura', [arequipa, 'TACNA - TACNA - TACNA']).ruta,
        'Piura → Lima',
      );
      expect(flete('Piura', [arequipa, trujillo]).faltaElegir, isTrue);
    });
  });
}
