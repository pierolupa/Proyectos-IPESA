import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ipesa_guias/models/agencia.dart';
import 'package:ipesa_guias/models/guia.dart';
import 'package:ipesa_guias/screens/admin/admin_dashboard_screen.dart';
import 'package:ipesa_guias/services/guias_api.dart';
import 'package:ipesa_guias/state/app_state.dart';
import 'package:ipesa_guias/widgets/capa_agencias.dart';

final _hoy = DateTime.now().copyWith(hour: 9, minute: 0);

Guia _guia(String numero, String transportista, int minutos, double lat) =>
    Guia.fromJson({
      'numero_guia': numero,
      'estado': 'en_ruta',
      'tipo_entrega': 'cliente_final',
      'origen': 'Almacén Callao',
      'destino': 'Lima',
      'transportista': transportista,
      'destinatario': 'Cliente $numero',
      'fecha_actualizacion': _hoy
          .add(Duration(minutes: minutos))
          .toUtc()
          .toIso8601String(),
      'corregido_por_admin': false,
      'geo_lat': lat,
      'geo_lng': -77.04,
    });

Future<void> _mapa(
  WidgetTester tester,
  List<Guia> guias, {
  bool recorrido = false,
  List<Map<String, dynamic>> agencias = const [],
}) async {
  final client = MockClient(
    (r) async => http.Response(
      jsonEncode(r.url.path.endsWith('/agencias') ? agencias : []),
      200,
    ),
  );
  final appState = AppState(api: GuiasApi(client: client));
  tester.view.physicalSize = const Size(900, 700);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ChangeNotifierProvider.value(
      value: appState,
      child: MaterialApp(
        home: Scaffold(
          body: MapaGuias(guias: guias, recorrido: recorrido),
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  final guias = [
    _guia('T1', 'Oscar Aspur', 0, -12.00),
    _guia('T2', 'Oscar Aspur', 90, -12.10),
    _guia('T3', 'Jaime Bravo', 30, -12.05),
  ];

  testWidgets('Cada transportista aparece una vez, con su nombre', (
    tester,
  ) async {
    await _mapa(tester, guias);
    expect(find.text('Oscar Aspur'), findsOneWidget);
    expect(find.text('Jaime Bravo'), findsOneWidget);
    expect(find.byIcon(Icons.local_shipping_rounded), findsNWidgets(2));
    expect(find.text('Unidad (última posición)'), findsOneWidget);
    // Con la fecha y hora de su última posición (T2 para Oscar).
    expect(
      find.text(
        DateFormat('dd/MM/yyyy HH:mm')
            .format(_hoy.add(const Duration(minutes: 90))),
      ),
      findsOneWidget,
    );
  });

  testWidgets('La unidad está en el punto de su último movimiento', (
    tester,
  ) async {
    await _mapa(tester, guias);
    // De sus dos guías, la unidad de Oscar va en la de T2 (la más reciente).
    final mensajes = tester
        .widgetList<Tooltip>(find.byType(Tooltip))
        .map((t) => t.message ?? '')
        .where((m) => m.startsWith('Oscar Aspur'));
    // El mismo aviso, en su nombre y en el camión.
    expect(mensajes.toSet().single, contains('T2'));
  });

  final agencias = [
    {
      'nombre': 'Agencia Demo',
      'direccion': 'Av. Prueba 1',
      'distrito': 'Ate',
      'telefono': '+51 900 000 001',
      'destinos': 'Cusco, Juliaca',
      'lat': -12.06,
      'lng': -77.0,
    },
  ];

  const aviso = 'Agencia Demo\nAv. Prueba 1, Ate\nDestinos: Cusco, Juliaca';

  testWidgets('Tocar una agencia abre su ficha', (tester) async {
    await _mapa(tester, guias, agencias: agencias);
    await tester.pumpAndSettle();
    expect(find.text('Agencia'), findsOneWidget);
    expect(find.text('Agencia Demo'), findsNothing);
    await tester.tap(find.byTooltip(aviso));
    await tester.pumpAndSettle();
    expect(find.text('Av. Prueba 1, Ate'), findsOneWidget);
    expect(find.text('+51 900 000 001'), findsOneWidget);
    expect(find.text('Destinos: Cusco, Juliaca'), findsOneWidget);
    expect(find.text('Google Maps'), findsOneWidget);
  });

  testWidgets('Una agencia pegada al camión se puede tocar', (tester) async {
    // Con el ancho del nombre, el recuadro del camión tapaba 85 a cada lado.
    await _mapa(tester, guias);
    await tester.pumpAndSettle();
    final camion = find.byIcon(Icons.local_shipping_rounded).last;
    final alLado = tester.getCenter(camion) + const Offset(50, 0);
    final sitio = MapCamera.of(tester.element(camion))
        .screenOffsetToLatLng(alLado);
    await tester.pumpWidget(const SizedBox());
    await _mapa(
      tester,
      guias,
      agencias: [
        {'nombre': 'Pegada', 'lat': sitio.latitude, 'lng': sitio.longitude},
      ],
    );
    await tester.pumpAndSettle();
    // El pin queda encima del sitio que señala su punta.
    await tester.tapAt(alLado - const Offset(0, 18));
    await tester.pumpAndSettle();
    expect(find.text('Pegada'), findsOneWidget);
  });

  testWidgets('Las que están muy juntas salen en un pin con su lista', (
    tester,
  ) async {
    await _mapa(
      tester,
      guias,
      agencias: [
        ...agencias,
        {
          'nombre': 'Cargo Ejemplo',
          'direccion': 'Av. Prueba 2',
          'distrito': 'Ate',
          'lat': -12.0601,
          'lng': -77.0001,
        },
        {'nombre': 'Lejana', 'lat': -12.02, 'lng': -77.0},
      ],
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('2'));
    await tester.pumpAndSettle();
    expect(find.text('2 agencias en esta zona'), findsOneWidget);
    expect(find.text('Agencia Demo'), findsOneWidget);
    expect(find.text('Av. Prueba 2, Ate'), findsOneWidget);
    expect(find.text('Lejana'), findsNothing);
  });

  test('Ningún grupo queda encimado con otro ni se pierde una agencia', () {
    final lista = [
      for (var i = 0; i < 60; i++)
        Agencia(nombre: '$i', lat: i * 7.0 % 90, lng: i * 13.0 % 110),
    ];
    final grupos = agruparAgencias(lista, (a) => Offset(a.lng, a.lat));
    expect(grupos.expand((g) => g.agencias).toSet(), lista.toSet());
    for (final a in grupos) {
      for (final b in grupos.where((b) => b != a)) {
        expect((a.centro - b.centro).distance, greaterThanOrEqualTo(36));
      }
    }
  });

  testWidgets('Se busca por destino y la elegida queda al centro', (
    tester,
  ) async {
    await _mapa(
      tester,
      guias,
      agencias: [
        ...agencias,
        {
          'nombre': 'Nacional',
          'distrito': 'San Luis',
          'destinos': 'Todo el país',
          'lat': -12.03,
          'lng': -77.0,
        },
        {'nombre': 'Otra', 'distrito': 'San Luis', 'lat': -12.02, 'lng': -77.0},
      ],
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Buscar agencia'));
    await tester.pumpAndSettle();
    expect(find.text('3 agencias'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'cúsco');
    await tester.pumpAndSettle();
    expect(find.text('1 agencia'), findsOneWidget);
    expect(find.text('Agencia Demo'), findsOneWidget);
    expect(find.text('Nacional'), findsOneWidget);
    expect(find.text('Otra'), findsNothing);
    await tester.tap(find.widgetWithText(ChoiceChip, 'San Luis'));
    await tester.pumpAndSettle();
    expect(find.text('Agencia Demo'), findsNothing);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Todos'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ver en el mapa').first);
    await tester.pumpAndSettle();
    final centro = MapCamera.of(tester.element(find.byType(CapaAgencias)))
        .center;
    expect(centro.latitude, closeTo(-12.06, .0001));
    expect(centro.longitude, closeTo(-77.0, .0001));
  });

  test('Buscar por nombre no trae las que van a todo el país', () {
    const lista = [
      Agencia(nombre: 'Molina', lat: 0, lng: 0, destinos: 'Ayacucho'),
      Agencia(nombre: 'Grande', lat: 0, lng: 0, destinos: 'Red nacional'),
    ];
    expect(buscarAgencias(lista, 'molina').aTodoElPais, isEmpty);
    expect(buscarAgencias(lista, 'Ayacucho').aTodoElPais, [lista[1]]);
    expect(buscarAgencias(lista, 'Tumbes').encontradas, isEmpty);
    expect(buscarAgencias(lista, 'Tumbes').aTodoElPais, [lista[1]]);
  });

  test('El enlace a Google Maps y la llamada', () {
    const a = Agencia(
      nombre: 'A',
      lat: -12.05,
      lng: -76.96,
      telefono: '+51 900 000 001',
    );
    expect('${a.llamada}', 'tel:+51900000001');
    expect(a.enGoogleMaps.queryParameters['query'], '-12.05,-76.96');
  });

  testWidgets('Sin agencias, o en el recorrido de uno solo, no salen', (
    tester,
  ) async {
    await _mapa(tester, guias);
    await tester.pumpAndSettle();
    expect(find.text('Agencia'), findsNothing);
    await _mapa(tester, guias, recorrido: true, agencias: agencias);
    await tester.pumpAndSettle();
    expect(find.byTooltip(aviso), findsNothing);
  });

  testWidgets('Los que están en el mismo sitio van juntos', (tester) async {
    await _mapa(tester, [
      _guia('T1', 'Oscar Aspur', 0, -12.00),
      _guia('T2', 'Jaime Bravo', 5, -12.00),
      _guia('T3', 'Oscar Aspur', -20, -12.10),
    ]);
    // Un solo camión con los dos nombres y las guías de ese sitio.
    expect(find.byIcon(Icons.local_shipping_rounded), findsOneWidget);
    expect(find.text('Oscar Aspur'), findsOneWidget);
    expect(find.text('Jaime Bravo'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('En el recorrido de un transportista no se repite su nombre', (
    tester,
  ) async {
    await _mapa(tester, guias.take(2).toList(), recorrido: true);
    expect(find.text('Oscar Aspur'), findsNothing);
  });

  Guia entregada({
    required double geoLat,
    String origen = 'Almacén Callao',
    String numero = 'T9',
  }) => Guia.fromJson({
    'numero_guia': numero,
    'estado': 'entregado',
    'tipo_entrega': 'cliente_final',
    'origen': origen,
    'destino': 'Lima',
    'transportista': 'Oscar Aspur',
    'destinatario': 'Cliente T9',
    'fecha_creacion': _hoy.toUtc().toIso8601String(),
    'fecha_actualizacion': _hoy
        .add(const Duration(hours: 2))
        .toUtc()
        .toIso8601String(),
    'fecha_cierre': _hoy
        .add(const Duration(hours: 2))
        .toUtc()
        .toIso8601String(),
    'corregido_por_admin': false,
    'geo_lat': geoLat,
    'geo_lng': -77.04,
    'cierre_lat': -12.20,
    'cierre_lng': -77.04,
  });

  testWidgets(
    'Una guía entregada muestra dónde se recogió y dónde se entregó',
    (tester) async {
      await _mapa(tester, [entregada(geoLat: -12.00)], recorrido: true);
      final mensajes = tester
          .widgetList<Tooltip>(find.byType(Tooltip))
          .map((t) => t.message ?? '')
          .toList();
      expect(mensajes.where((m) => m.contains('Recogió 1')), hasLength(1));
      expect(mensajes.where((m) => m.contains('Entregó 1')), hasLength(1));
      expect(find.text('Recogida'), findsOneWidget);
      // El recorrido va del punto de recojo al de entrega.
      final linea = tester
          .widget<PolylineLayer>(find.byType(PolylineLayer))
          .polylines
          .single;
      expect(linea.points.first.latitude, -12.00);
      expect(linea.points.last.latitude, -12.20);
    },
  );

  testWidgets('Sin punto de recojo distinto ni sucursal, no se inventa uno', (
    tester,
  ) async {
    // Entregada antes del cambio: geo_* quedó igual al punto de entrega.
    await _mapa(tester, [entregada(geoLat: -12.20)], recorrido: true);
    expect(find.text('Recogida'), findsNothing);
    expect(find.byType(PolylineLayer), findsNothing);
  });

  testWidgets('Varias guías en el mismo sitio son una sola parada numerada', (
    tester,
  ) async {
    // Recogió 3 en el almacén (una sigue en ruta) y entregó 2 en el mismo
    // cliente: antes quedaban una encima de otra y no se veían.
    await _mapa(tester, [
      entregada(geoLat: -12.00, numero: 'T1'),
      entregada(geoLat: -12.00, numero: 'T2'),
      _guia('T3', 'Oscar Aspur', 0, -12.00),
    ], recorrido: true);
    expect(find.text('1'), findsOneWidget);
    expect(find.text('2'), findsNothing);
    final mensajes = tester
        .widgetList<Tooltip>(find.byType(Tooltip))
        .map((t) => t.message ?? '');
    expect(mensajes.where((m) => m.contains('Recogió 3')), hasLength(1));
    final parada = mensajes.where((m) => m.contains('Entregó 2')).single;
    expect(parada, startsWith('Última posición\nParada 1'));
  });
}
