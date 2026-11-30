import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ipesa_guias/screens/admin/comunicados_admin.dart';
import 'package:ipesa_guias/services/guias_api.dart';
import 'package:ipesa_guias/state/app_state.dart';
import 'package:ipesa_guias/widgets/comunicados.dart';

// Un PNG de 1×1.
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwAD'
  'hgGAWjR9awAAAABJRU5ErkJggg==',
);

Map<String, dynamic> _comunicado(String id, {bool vigente = true}) => {
  'id': id,
  'publicado_por': 'Administrador Ipesa',
  'fecha_publicacion': '2026-11-30T15:00:00.000Z',
  'hasta': vigente ? '' : '2026-11-01',
  'vigente': vigente,
};

Future<List<http.Request>> _montar(
  WidgetTester tester,
  List<Map<String, dynamic>> lista,
  Widget hijo,
) async {
  final pedidos = <http.Request>[];
  final client = MockClient((request) async {
    pedidos.add(request);
    if (request.url.path.endsWith('/imagen')) {
      return http.Response.bytes(_png, 200);
    }
    if (request.method == 'DELETE') return http.Response('', 204);
    return http.Response(jsonEncode(lista), 200);
  });
  final appState = AppState(api: GuiasApi(client: client));
  await tester.pumpWidget(
    ChangeNotifierProvider.value(
      value: appState,
      child: MaterialApp(home: Scaffold(body: hijo)),
    ),
  );
  await tester.pumpAndSettle();
  return pedidos;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('sin comunicados, Rastrear no muestra nada', (tester) async {
    await _montar(
      tester,
      [],
      const SizedBox(width: 300, child: TarjetaComunicados()),
    );
    expect(find.textContaining('Comunicado'), findsNothing);
  });

  testWidgets('el comercial ve los vigentes, los pasa y los abre en grande', (
    tester,
  ) async {
    await _montar(tester, [
      _comunicado('a'),
      _comunicado('b'),
      _comunicado('viejo', vigente: false),
    ], const SizedBox(width: 300, child: TarjetaComunicados()));

    expect(find.text('Comunicados importantes'), findsOneWidget);
    expect(find.text('Nuevo'), findsOneWidget);
    expect(find.text('1 de 2'), findsOneWidget);

    await tester.tap(find.byTooltip('Siguiente'));
    await tester.pump();
    expect(find.text('2 de 2'), findsOneWidget);

    await tester.tap(find.text('Toca para ver'));
    await tester.pumpAndSettle();
    expect(find.text('Comunicado 2 de 2'), findsOneWidget);

    await tester.tap(find.byTooltip('Cerrar'));
    await tester.pumpAndSettle();
    // Ya los vio: deja de decir "Nuevo".
    expect(find.text('Nuevo'), findsNothing);
  });

  testWidgets('en el panel se elimina un comunicado y queda sin ninguno', (
    tester,
  ) async {
    final pedidos = await _montar(tester, [
      _comunicado('panel'),
    ], const PestanaComunicados());
    expect(find.text('Publicar comunicado'), findsOneWidget);
    expect(find.text('Sin fecha de fin'), findsOneWidget);

    await tester.tap(find.byTooltip('Eliminar comunicado'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Eliminar'));
    await tester.pumpAndSettle();

    expect(
      pedidos.any(
        (r) =>
            r.method == 'DELETE' && r.url.path.endsWith('/comunicados/panel'),
      ),
      isTrue,
    );
    expect(find.text('No hay comunicados publicados.'), findsOneWidget);
  });
}
