import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ipesa_guias/models/guia.dart';
import 'package:ipesa_guias/models/parada.dart';
import 'package:ipesa_guias/screens/admin/ruta_transportista.dart';
import 'package:ipesa_guias/screens/admin/transportistas.dart';
import 'package:ipesa_guias/services/guias_api.dart';
import 'package:ipesa_guias/state/app_state.dart';

final _hoy = DateTime.now().copyWith(hour: 0, minute: 1, second: 0);

Map<String, dynamic> _guia(
  String numero,
  String cliente,
  int minuto, {
  double? lat,
  String estado = 'entregado',
  String motivo = '',
}) {
  final cierre = _hoy.add(Duration(minutes: minuto)).toUtc().toIso8601String();
  return {
    'numero_guia': numero,
    'estado': estado,
    'tipo_entrega': 'cliente_final',
    'origen': 'Almacén Callao',
    'destino': 'Lima',
    'transportista': 'Oscar Demo',
    'destinatario': cliente,
    'fecha_creacion': _hoy.toUtc().toIso8601String(),
    'fecha_actualizacion': cierre,
    'fecha_cierre': estado == 'en_ruta' ? null : cierre,
    'motivo_rechazo': motivo,
    'corregido_por_admin': false,
    'geo_lat': -12.0,
    'geo_lng': -77.0,
    'cierre_lat': lat,
    'cierre_lng': lat == null ? null : -77.0,
  };
}

final _guias = [
  _guia('T-3', 'CLIENTE B', 30, lat: -12.2),
  _guia('T-1', 'CLIENTE A', 10, lat: -12.1),
  // En el mismo sitio de la primera (a unos 10 m), más tarde.
  _guia('T-2', 'CLIENTE A', 20, lat: -12.1001),
  _guia('T-4', 'CLIENTE C', 5, estado: 'rechazado', motivo: 'Cliente cerrado'),
  _guia('T-5', 'CLIENTE D', 0, estado: 'en_ruta'),
];

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('Una parada por sitio, en orden de llegada; sin ubicación al final', () {
    final paradas = paradasDe(_guias.map(Guia.fromJson));
    expect(
      [
        for (final p in paradas)
          (p.numero, p.guias.map((g) => g.numeroGuia).join('+')),
      ],
      [(1, 'T-1+T-2'), (2, 'T-3'), (null, 'T-4')],
    );
    expect(paradas.first.clientes, ['CLIENTE A']);
  });

  testWidgets('El mapa y la lista llevan los mismos números', (tester) async {
    tester.view.physicalSize = const Size(400, 1500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final appState = AppState(
      api: GuiasApi(
        client: MockClient(
          (r) async => http.Response(
            jsonEncode(r.url.path.endsWith('/guias') ? _guias : []),
            200,
          ),
        ),
      ),
    );
    await appState.cargarGuias();
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: appState,
        child: const MaterialApp(
          home: TransportistaDetalleScreen(nombre: 'Oscar Demo'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('3 de 5'), findsOneWidget);
    expect(find.text('60 %'), findsOneWidget);
    // Cada número, en el mapa y en la lista; la última, en verde en ambos.
    expect(find.text('1'), findsNWidgets(4)); // y 1 en ruta, 1 rechazada
    expect(find.text('2'), findsNWidgets(2));
    final verdes = tester
        .widgetList<NumeroParada>(find.byType(NumeroParada))
        .where((n) => n.ultima);
    expect(verdes.map((n) => n.numero), [2, 2]);
    expect(find.text('Rechazada · Cliente cerrado'), findsOneWidget);
    expect(find.text('Pendientes · 1'), findsOneWidget);

    // Con varias guías, tocarla las despliega.
    expect(find.text('T-2'), findsNothing);
    await tester.tap(find.text('CLIENTE A'));
    await tester.pumpAndSettle();
    expect(find.text('T-1'), findsOneWidget);
    expect(find.text('T-2'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
