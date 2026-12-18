import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ipesa_guias/widgets/escena_ruta.dart';
import 'package:ipesa_guias/widgets/temporada.dart';

void main() {
  tearDown(() => Temporada.reloj = () => DateTime(2026, 9, 15, 12));

  test('la Navidad va del 30 de noviembre al 6 de enero', () {
    bool en(DateTime d) {
      Temporada.reloj = () => d;
      return Temporada.navidad;
    }

    expect(en(DateTime(2026, 11, 29)), isFalse);
    expect(en(DateTime(2026, 11, 30)), isTrue);
    expect(en(DateTime(2026, 12, 1)), isTrue);
    expect(en(DateTime(2026, 12, 25)), isTrue);
    expect(en(DateTime(2027, 1, 6)), isTrue);
    expect(en(DateTime(2027, 1, 7)), isFalse);
  });

  testWidgets('en Navidad el cielo de Rastrear lleva nieve; fuera, no', (
    tester,
  ) async {
    Widget cielo() => const MaterialApp(home: FondoCielo(child: EscenaRuta()));

    await tester.pumpWidget(cielo());
    expect(find.byType(NieveNavidad), findsNothing);

    Temporada.reloj = () => DateTime(2026, 12, 15, 12);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(cielo());
    expect(find.byType(NieveNavidad), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
