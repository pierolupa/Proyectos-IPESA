import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ipesa_guias/screens/login_screen.dart';
import 'package:ipesa_guias/screens/tercero/ayuda_tercero.dart';
import 'package:ipesa_guias/screens/tercero/tercero_screen.dart';
import 'package:ipesa_guias/services/guias_api.dart';
import 'package:ipesa_guias/state/app_state.dart';
import 'package:ipesa_guias/theme.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Un servidor de mentira con las guías pendientes de terceros.
class _Servidor {
  final pendientes = <String>[];

  /// Las de la placa ABC-123.
  final deLaPlaca = <String>{};
  final pedidos = <(String, Map<String, dynamic>)>[];

  /// Lo que responde la lectura (null: lee la guía T001-100123).
  http.Response? lectura;

  Map<String, dynamic> _guia(String n) => {
    'numero_guia': n,
    'destinatario': 'CLIENTE $n',
    'destino': 'Av. Demo 1',
  };

  late final client = MockClient((r) async {
    final cuerpo = r.body.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(r.body) as Map<String, dynamic>;
    final ruta = r.url.path.split('/').last;
    pedidos.add((ruta, cuerpo));
    http.Response ok(Object o) => http.Response.bytes(
      utf8.encode(jsonEncode(o)),
      200,
      headers: {'content-type': 'application/json'},
    );
    switch (ruta) {
      case 'leer':
        return lectura ?? ok({..._guia('T001-100123'), 'pase': 'p1'});
      case 'guias':
        if (!pendientes.contains('T001-100123')) {
          pendientes.add('T001-100123');
        }
        return ok(_guia('T001-100123'));
      case 'pendientes':
        final buscar = cuerpo['buscar'] as String;
        final numeros = (cuerpo['numeros'] as List).cast<String>();
        return ok({
          'guias': [
            for (final n in pendientes)
              if (buscar.isNotEmpty
                  ? n.contains(buscar)
                  : numeros.contains(n) ||
                        (cuerpo['placa'] == 'ABC-123' && deLaPlaca.contains(n)))
                _guia(n),
          ],
        });
      case 'entregar':
        pendientes.remove(cuerpo['numeroGuia']);
        return ok(_guia(cuerpo['numeroGuia'] as String));
    }
    return ok(<Object>[]);
  });
}

final _foto = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
);

/// Escribe su placa y su nombre.
Future<void> _entrar(WidgetTester tester, {String placa = 'abc 123'}) async {
  await tester.enterText(find.byType(TextField).first, placa);
  await tester.enterText(find.byType(TextField).last, 'Juan Quispe');
  await tester.tap(find.text('Continuar'));
  await tester.pumpAndSettle();
}

Future<void> _abrir(WidgetTester tester, _Servidor s, Widget pantalla) async {
  tester.view.physicalSize = const Size(400, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ChangeNotifierProvider(
      create: (_) => AppState(api: GuiasApi(client: s.client)),
      child: MaterialApp(theme: buildAppTheme(), home: pantalla),
    ),
  );
  await tester.pumpAndSettle();
}

const _juan = (nombre: 'Juan Quispe', placa: 'ABC-123');

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TerceroScreen.tomarFoto = () async => Uint8List.fromList(_foto);
    TerceroScreen.elegirFoto = () async => Uint8List.fromList(_foto);
  });

  testWidgets('se entra desde el ingreso, sin cuenta ni código', (
    tester,
  ) async {
    await _abrir(tester, _Servidor(), const LoginScreen());
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Soy transporte tercero'));
    await tester.pumpAndSettle();
    expect(find.text('¿Con qué placa vas?'), findsOneWidget);
    await _entrar(tester);
    expect(find.text('Recoger'), findsOneWidget);
    expect(find.text('Entregar'), findsOneWidget);
    expect(find.textContaining('código'), findsNothing);
  });

  testWidgets('recoge con una foto y después la entrega con otra', (
    tester,
  ) async {
    final s = _Servidor();
    await _abrir(tester, s, const TerceroScreen());
    // Sin una placa completa no sigue.
    await _entrar(tester, placa: '123');
    expect(find.textContaining('Escribe la placa completa'), findsOneWidget);
    await _entrar(tester);
    await tester.tap(find.text('Recoger'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Tomar foto'));
    await tester.pumpAndSettle();
    expect(find.text('¿Es esta guía?'), findsOneWidget);
    expect(find.text('T001-100123'), findsOneWidget);
    await tester.tap(find.text('Sí, la llevo'));
    await tester.pumpAndSettle();
    expect(find.text('Llevas 1 guía'), findsOneWidget);
    final (_, registro) = s.pedidos.firstWhere((p) => p.$1 == 'guias');
    expect(registro, {
      'pase': 'p1',
      'nombre': 'Juan Quispe',
      'placa': 'ABC-123',
    });
    await tester.tap(find.text('Terminar'));
    await tester.pumpAndSettle();

    // Al entregar, la suya ya está ahí sin buscarla.
    expect(find.text('Tienes 1 guía pendiente'), findsOneWidget);
    await tester.tap(find.text('Entregar'));
    await tester.pumpAndSettle();
    expect(find.text('Tienes 1 guía'), findsOneWidget);
    await tester.tap(find.text('Entregar esta'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tomar foto'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Entregar'));
    await tester.pumpAndSettle();
    expect(find.text('¡Entrega lista!'), findsOneWidget);
    final (_, entrega) = s.pedidos.firstWhere((p) => p.$1 == 'entregar');
    expect(
      entrega.keys,
      unorderedEquals(['numeroGuia', 'foto', 'nombre', 'placa']),
    );
    await tester.tap(find.text('Continuar'));
    await tester.pumpAndSettle();
    expect(find.text('T001-100123'), findsNothing);
  });

  testWidgets('con su placa ve sus pendientes desde cualquier celular', (
    tester,
  ) async {
    final s = _Servidor()
      ..pendientes.addAll(['T001-100123', 'T028-200456', 'T009-300789'])
      ..deLaPlaca.addAll(['T001-100123', 'T028-200456']);
    await _abrir(tester, s, const TerceroScreen());
    await _entrar(tester);
    expect(find.text('Tienes 2 guías pendientes'), findsOneWidget);
    await tester.tap(find.text('Entregar'));
    await tester.pumpAndSettle();
    expect(find.text('T001-100123'), findsOneWidget);
    expect(find.text('T028-200456'), findsOneWidget);
    expect(find.text('T009-300789'), findsNothing);

    // Por número sale también la que se registró con otra placa.
    s.pedidos.clear();
    await tester.enterText(find.byType(TextField), '300');
    await tester.pumpAndSettle(const Duration(seconds: 1));
    expect(s.pedidos, isEmpty);
    await tester.enterText(find.byType(TextField), '300789');
    await tester.pumpAndSettle(const Duration(seconds: 1));
    expect(find.text('T009-300789'), findsOneWidget);
    expect(find.text('T001-100123'), findsNothing);
  });

  testWidgets('con otra placa no ve las que recogió el anterior', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'tercero_nombre': 'Ana',
      'tercero_placa': 'XYZ-789',
      'tercero_guias': ['T009-300789'],
    });
    final s = _Servidor()..pendientes.add('T009-300789');
    await _abrir(tester, s, const TerceroScreen());
    expect(find.text('Tienes 1 guía pendiente'), findsOneWidget);
    await tester.tap(find.text('Cambiar'));
    await tester.pumpAndSettle();
    await _entrar(tester);
    expect(find.text('Tienes 1 guía pendiente'), findsNothing);
  });

  testWidgets('si no la encuentra, la sube y la cierra ahí mismo', (
    tester,
  ) async {
    final s = _Servidor();
    await _abrir(tester, s, const EntregarTercero(quien: _juan));
    expect(find.text('No hay guías pendientes con tu placa'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '999999');
    await tester.pumpAndSettle(const Duration(seconds: 1));
    expect(find.text('No encontramos esa guía'), findsOneWidget);

    await tester.tap(find.text('Subir la guía'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sí, es esta'));
    await tester.pumpAndSettle();
    expect(find.text('2 · Entrega'), findsOneWidget);

    // Si vuelve sin cerrarla, queda en su lista.
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(find.text('Tienes 1 guía'), findsOneWidget);
    await tester.tap(find.text('Entregar esta'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tomar foto'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Entregar'));
    await tester.pumpAndSettle();
    expect(find.text('¡Entrega lista!'), findsOneWidget);
    final (_, entrega) = s.pedidos.firstWhere((p) => p.$1 == 'entregar');
    expect(entrega['numeroGuia'], 'T001-100123');
    expect(entrega['placa'], 'ABC-123');
  });

  test('la placa se reconoce la escriba como la escriba', () {
    for (final p in ['ABC-123', 'abc123', ' Abc 123 ']) {
      expect(placaLimpia(p), 'ABC-123');
    }
    expect(placaLimpia('1234ab'), '1234-AB');
    for (final p in ['', '123', 'NOTENGO', 'ABC-123-4567']) {
      expect(placaLimpia(p), '');
    }
  });

  testWidgets('si la foto no es de una guía de IPESA, lo dice', (tester) async {
    final s = _Servidor()
      ..lectura = http.Response.bytes(
        utf8.encode(
          jsonEncode({'error': 'Esa foto no es de una guía de IPESA.'}),
        ),
        422,
        headers: {'content-type': 'application/json'},
      );
    await _abrir(tester, s, const RecogerTercero(quien: _juan));
    await tester.tap(find.text('Tomar foto'));
    await tester.pumpAndSettle();
    expect(find.text('Esa foto no es de una guía de IPESA.'), findsOneWidget);
    expect(find.text('Sí, la llevo'), findsNothing);
  });

  testWidgets('la ayuda se despliega con sus dibujos', (tester) async {
    await _abrir(tester, _Servidor(), const AyudaTercero());
    expect(find.textContaining('Escribe la placa'), findsOneWidget);
    expect(find.textContaining('Toca «Recoger»'), findsOneWidget);
    expect(find.textContaining('Busca más luz'), findsNothing);
    await tester.scrollUntilVisible(find.text('Si la foto sale mal'), 200);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Si la foto sale mal'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.textContaining('Busca más luz'), 100);
    expect(find.textContaining('Busca más luz'), findsOneWidget);
  });
}
