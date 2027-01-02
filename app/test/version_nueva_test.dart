import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ipesa_guias/widgets/version_nueva.dart';

void main() {
  late String publicada;
  late bool libre;
  late List<String> reinicios;

  Future<void> abrir(WidgetTester tester) async {
    publicada = 'v1';
    libre = true;
    reinicios = [];
    await tester.pumpWidget(
      MaterialApp(
        builder: (_, child) => VersionNueva(
          libre: () => libre,
          abierta: () async => 'v1',
          publicada: () async => publicada,
          reiniciar: (v) {
            reinicios.add(v);
            return true;
          },
          child: child!,
        ),
        home: const Scaffold(body: TextField()),
      ),
    );
    await tester.pump();
  }

  /// Deja correr el reloj de a poco, como pasa de verdad.
  Future<void> pasar(WidgetTester tester, Duration cuanto) async {
    for (var i = 0; i < cuanto.inSeconds; i += 5) {
      await tester.pump(const Duration(seconds: 5));
    }
  }

  void estado(WidgetTester tester, List<AppLifecycleState> estados) =>
      estados.forEach(tester.binding.handleAppLifecycleStateChanged);

  const irse = [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
  ];
  const volver = [
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ];

  testWidgets('Se reinicia sola cuando se publica una versión nueva', (
    tester,
  ) async {
    await abrir(tester);
    await pasar(tester, const Duration(minutes: 12));
    expect(reinicios, isEmpty);
    publicada = 'v2';
    await pasar(tester, const Duration(minutes: 5));
    expect(reinicios, ['v2']);
  });

  testWidgets('Espera a que termine lo que está haciendo', (tester) async {
    await abrir(tester);
    publicada = 'v2';
    libre = false;
    await pasar(tester, const Duration(minutes: 15));
    expect(reinicios, isEmpty);
    libre = true;
    await pasar(tester, const Duration(seconds: 5));
    expect(reinicios, ['v2']);
  });

  testWidgets('Espera si está tocando la pantalla o escribiendo', (
    tester,
  ) async {
    await abrir(tester);
    publicada = 'v2';
    for (var i = 0; i < 40; i++) {
      await tester.tapAt(const Offset(400, 500));
      await pasar(tester, const Duration(seconds: 10));
    }
    expect(reinicios, isEmpty);
    await tester.tap(find.byType(TextField));
    await pasar(tester, const Duration(minutes: 4));
    expect(reinicios, isEmpty);
    await pasar(tester, const Duration(minutes: 1));
    expect(reinicios, ['v2']);
  });

  testWidgets('Oculta no se reinicia; al volver, enseguida', (tester) async {
    await abrir(tester);
    publicada = 'v2';
    estado(tester, irse);
    await pasar(tester, const Duration(minutes: 20));
    expect(reinicios, isEmpty);
    estado(tester, volver);
    await tester.pump();
    await tester.pump();
    expect(reinicios, ['v2']);
  });

  testWidgets('Cuenta las pantallas y ventanas abiertas', (tester) async {
    final pantallas = PantallasAbiertas();
    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [pantallas],
        home: const Scaffold(body: Text('Inicio')),
      ),
    );
    expect(pantallas.cuantas, 1);
    final contexto = tester.element(find.text('Inicio'));
    showDialog<void>(
      context: contexto,
      builder: (_) => const AlertDialog(title: Text('Ventana')),
    );
    await tester.pumpAndSettle();
    expect(pantallas.cuantas, 2);
    Navigator.of(contexto).pop();
    await tester.pumpAndSettle();
    expect(pantallas.cuantas, 1);
  });
}
