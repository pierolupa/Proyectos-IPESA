import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ipesa_guias/models/despacho.dart';
import 'package:ipesa_guias/models/estado_guia.dart';
import 'package:ipesa_guias/models/filtros_rastreo.dart';
import 'package:ipesa_guias/models/guia.dart';
import 'package:ipesa_guias/screens/comercial/rastreo_resultados_screen.dart';
import 'package:ipesa_guias/services/guias_api.dart';
import 'package:ipesa_guias/state/app_state.dart';

Map<String, dynamic> _guia(
  String estado,
  DateTime salida, {
  String numero = 'T047-1',
  String origen = 'Almacen Ate',
  String destino = 'Av. Principal 123',
  DateTime? cierre,
  String pedido = '4900000001',
  Map<String, dynamic> mas = const {},
}) => {
  'numero_guia': numero,
  'estado': estado,
  'tipo_entrega': 'cliente_final',
  'origen': origen,
  'destino': destino,
  'transportista': 'Ana',
  'destinatario': 'Cliente Demo',
  'fecha_creacion': salida.toUtc().toIso8601String(),
  'fecha_actualizacion': (cierre ?? salida).toUtc().toIso8601String(),
  'fecha_cierre': cierre?.toUtc().toIso8601String() ?? '',
  'numero_pedido': pedido,
  'numero_entrega': '',
  'corregido_por_admin': false,
  ...mas,
};

Map<String, dynamic> _despacho(DateTime fecha, {String numero = 'T047-1'}) => {
  'numero_guia': numero,
  'cliente': 'Cliente Demo',
  'fecha': fecha.toUtc().toIso8601String(),
  'numero_pedido': '',
  'numero_entrega': '',
  'transporte': 'Natale',
  'origen': 'ate',
};

final _hoy = DateUtils.dateOnly(DateTime.now());
DateTime _a(int hora, [int minuto = 0, int dia = 0]) =>
    DateTime(_hoy.year, _hoy.month, _hoy.day + dia, hora, minuto);

/// La llevaron de Los Olivos al almacén y de ahí al cliente.
final _alAlmacen = _guia(
  'entregado',
  _a(1, 36),
  origen: 'Trp Los Olivos',
  destino: 'Almacen Ate',
  cierre: _a(5, 53),
);
final _alCliente = _guia('entregado', _a(6, 49), cierre: _a(8, 14), pedido: '');

bool _llego(Guia g) => g.estado.esFinal && !g.destino.startsWith('Almacen');

List<GuiaEncontrada> _buscar(
  List<Map<String, dynamic>> guias, {
  List<Map<String, dynamic>> despachos = const [],
  FiltrosRastreo filtros = const FiltrosRastreo(),
}) => filtros.buscar(
  guias.map(Guia.fromJson),
  despachos.map(Despacho.fromJson),
  llegoAlCliente: _llego,
);

Future<void> _mostrar(
  WidgetTester tester,
  List<Map<String, dynamic>> guias, {
  List<Map<String, dynamic>> despachos = const [],
}) async {
  tester.view.physicalSize = const Size(1200, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final app = AppState(
    api: GuiasApi(
      client: MockClient(
        (r) async => http.Response(
          jsonEncode(
            r.url.path.endsWith('/sucursales')
                ? [
                    for (final n in ['Almacen Ate', 'Trp Los Olivos'])
                      {'nombre': n, 'lat': -12.0, 'lng': -77.0, 'radio_m': 200},
                  ]
                : r.url.path.endsWith('/despachos')
                ? despachos
                : guias,
          ),
          200,
        ),
      ),
    ),
  );
  await app.cargarGuias();
  await app.asegurarRangoTareas(_a(0, 0, -3), _hoy);
  await app.asegurarDespachos(_a(0, 0, -3), _hoy);
  await tester.pumpWidget(
    ChangeNotifierProvider.value(
      value: app,
      child: MaterialApp(
        home: RastreoResultadosScreen(
          filtros: FiltrosRastreo(
            cliente: 'demo',
            desde: _a(0, 0, -3),
            hasta: _hoy,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('dos viajes son una guía, con el estado del último', () {
    // En cualquier orden que lleguen.
    for (final datos in [
      [_alAlmacen, _alCliente],
      [_alCliente, _alAlmacen],
    ]) {
      final e = _buscar(datos).single;
      expect(e.viajes, 2);
      expect(e.guia!.destino, 'Av. Principal 123');
    }
    final enCamino = _buscar([_alAlmacen, _guia('en_ruta', _a(6, 49))]);
    expect(enCamino.single.guia!.estado, EstadoGuia.enRuta);
  });

  test('el número con espacios o minúsculas es la misma guía', () {
    expect(
      _buscar([
        _alAlmacen,
        {..._alCliente, 'numero_guia': 't047 -1'},
      ]),
      hasLength(1),
    );
    expect(
      _buscar([
        _alAlmacen,
        {..._alCliente, 'numero_guia': 'T047-11'},
      ]),
      hasLength(2),
    );
  });

  test('basta que coincida un viaje; el estado es el de ahora', () {
    // El pedido solo se leyó en el primero.
    final e = _buscar([
      _alAlmacen,
      _alCliente,
    ], filtros: const FiltrosRastreo(numeroPedido: '4900000001')).single;
    expect(e.guia!.destino, 'Av. Principal 123');
    // Buscando el día del primer viaje, sale en ese día.
    final antes = _guia('rechazado', _a(9, 0, -2), cierre: _a(10, 0, -2));
    final dia = _buscar(
      [antes, _alCliente],
      filtros: FiltrosRastreo(desde: _a(0, 0, -2), hasta: _a(0, 0, -2)),
    ).single;
    expect(dia.fecha.toLocal(), _a(9, 0, -2));
    expect(dia.guia!.estado, EstadoGuia.entregado);
  });

  test('si salió después por una hoja de despachos, eso es lo último', () {
    final e = _buscar([_alAlmacen], despachos: [_despacho(_a(7))]).single;
    expect(e.guia, isNull);
    expect(e.despacho!.transporte, 'Natale');
    expect(e.viajes, 2);
    // Pero si ya la tiene el cliente, sigue entregada.
    final ya = _buscar([_alCliente], despachos: [_despacho(_a(9))]).single;
    expect(ya.despacho, isNull);
    expect(ya.guia!.estado, EstadoGuia.entregado);
  });

  testWidgets('una sola tarjeta con los dos viajes', (tester) async {
    await _mostrar(tester, [_alAlmacen, _alCliente]);
    expect(find.text('1 guía'), findsOneWidget);
    expect(find.text('T047-1'), findsOneWidget);
    expect(find.text('Entregado'), findsOneWidget);
    expect(
      find.text('Salió 01:36 de Trp Los Olivos · Entregada 08:14 al cliente'),
      findsOneWidget,
    );
    expect(find.text('2 viajes · Pedido 4900000001'), findsOneWidget);
  });

  testWidgets('si fueron días distintos, dice la fecha del primero', (
    tester,
  ) async {
    await _mostrar(tester, [
      _guia(
        'rechazado',
        _a(9, 0, -2),
        cierre: _a(10, 0, -2),
        mas: {'motivo_rechazo': 'Cerrado'},
      ),
      _alCliente,
    ]);
    final dia = DateFormat('dd/MM').format(_a(0, 0, -2));
    expect(
      find.text('Salió $dia 09:00 de Almacen Ate · Entregada 08:14 al cliente'),
      findsOneWidget,
    );
    expect(find.textContaining('Cerrado'), findsNothing);
  });

  testWidgets('la que hizo un solo viaje se ve como siempre', (tester) async {
    await _mostrar(tester, [_alAlmacen]);
    expect(
      find.text(
        'Salió 01:36 de Trp Los Olivos · Entregada 05:53 en Almacen Ate',
      ),
      findsOneWidget,
    );
    expect(find.text('Pedido 4900000001'), findsOneWidget);
    expect(find.textContaining('viaje'), findsNothing);
  });

  testWidgets('del almacén salió con un transporte: Despachado', (
    tester,
  ) async {
    await _mostrar(tester, [_alAlmacen], despachos: [_despacho(_a(7))]);
    expect(find.text('1 guía'), findsOneWidget);
    expect(find.text('Despachado'), findsOneWidget);
    expect(find.text('Salió 01:36 de Trp Los Olivos'), findsOneWidget);
    expect(find.textContaining('Natale'), findsOneWidget);
    expect(find.textContaining('Despachada de Almacen Ate'), findsOneWidget);
  });

  testWidgets('solo en hojas de despachos, dos veces: una tarjeta', (
    tester,
  ) async {
    await _mostrar(tester, [], despachos: [_despacho(_a(3)), _despacho(_a(7))]);
    expect(find.text('1 guía'), findsOneWidget);
    expect(find.text('Salió 03:00 de Almacen Ate'), findsOneWidget);
    expect(find.textContaining('Despachada de Almacen Ate'), findsOneWidget);
    expect(find.text('2 viajes'), findsOneWidget);
  });
}
