import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ipesa_guias/services/guias_api.dart';
import 'package:ipesa_guias/state/app_state.dart';

Map<String, dynamic> _guia(String numero, String transportista) => {
  'numero_guia': numero,
  'estado': 'en_ruta',
  'tipo_entrega': 'cliente_final',
  'origen': 'Almacén Callao',
  'destino': 'Av. Principal 123',
  'transportista': transportista,
  'destinatario': 'Cliente',
  'fecha_creacion': DateTime.now().toUtc().toIso8601String(),
  'fecha_actualizacion': DateTime.now().toUtc().toIso8601String(),
  'fecha_cierre': '',
  'corregido_por_admin': false,
};

void main() {
  test('el transportista busca en Rastrear en toda la base', () async {
    SharedPreferences.setMockInitialValues({
      'sesion_nombre': 'Juan Pérez',
      'sesion_rol': 'transportista',
      'sesion_token': 't',
    });
    final pedidos = <Uri>[];
    final client = MockClient((request) async {
      pedidos.add(request.url);
      if (!request.url.path.endsWith('/guias')) {
        return http.Response('[]', 200);
      }
      final rastreo = request.url.queryParameters['rastreo'] == '1';
      return http.Response(
        jsonEncode([
          _guia('PROPIA-1', 'Juan Pérez'),
          if (rastreo) _guia('AJENA-1', 'Diego Ríos'),
        ]),
        200,
      );
    });
    final appState = AppState(api: GuiasApi(client: client));
    await appState.restaurarSesion();
    expect(appState.guias.map((g) => g.numeroGuia), ['PROPIA-1']);

    final hoy = DateTime.now();
    await appState.asegurarRangoTareas(
      hoy.subtract(const Duration(days: 9)),
      hoy,
    );
    expect(pedidos.last.queryParameters, containsPair('rastreo', '1'));
    expect(pedidos.last.queryParameters.containsKey('desde'), isTrue);
    expect(appState.todasLasGuias.map((g) => g.numeroGuia).toSet(), {
      'PROPIA-1',
      'AJENA-1',
    });
    // Sus tareas siguen siendo solo las suyas.
    expect(appState.guias.map((g) => g.numeroGuia), ['PROPIA-1']);
  });
}
