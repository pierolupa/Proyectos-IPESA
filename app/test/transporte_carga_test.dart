import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ipesa_guias/models/despacho.dart';
import 'package:ipesa_guias/models/estado_guia.dart';
import 'package:ipesa_guias/models/filtros_rastreo.dart';
import 'package:ipesa_guias/models/guia.dart';
import 'package:ipesa_guias/models/linea_tiempo.dart';
import 'package:ipesa_guias/screens/admin/dashboard.dart';
import 'package:ipesa_guias/screens/admin/transportistas.dart';
import 'package:ipesa_guias/screens/transportista/capture_flow_screen.dart';
import 'package:ipesa_guias/screens/transportista/task_list_screen.dart';
import 'package:ipesa_guias/services/guias_api.dart';
import 'package:ipesa_guias/services/ubicacion.dart';
import 'package:ipesa_guias/state/app_state.dart';

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
);

const _opcion = 'Traslado proveedor';

Map<String, dynamic> _guia(String numero, {String transporte = ''}) {
  final ahora = DateTime.now().toUtc().toIso8601String();
  return {
    'numero_guia': numero,
    'estado': transporte.isEmpty ? 'en_ruta' : 'finalizado',
    'tipo_entrega': 'cliente_final',
    'origen': 'Chiclayo',
    'destino': 'Arequipa',
    'transportista': 'Almacen Chiclayo',
    'destinatario': 'Cliente Demo',
    'fecha_creacion': ahora,
    'fecha_actualizacion': ahora,
    if (transporte.isNotEmpty) ...{
      'fecha_cierre': ahora,
      'transporte_carga': transporte,
    },
  };
}

Map<String, dynamic> _traslado(
  String numero,
  String transporte, [
  Map<String, dynamic> datos = const {},
]) => {
  'numero_guia': numero,
  'cliente': 'Cliente Demo',
  'fecha': DateTime.now().toUtc().toIso8601String(),
  'numero_pedido': '',
  'numero_entrega': '',
  'sucursal': '',
  'transporte': transporte,
  'origen': 'traslado',
  'bultos': datos['bultos'],
  'peso': datos['peso'],
  'destino': 'Arequipa',
  'almacen': 'Almacen Chiclayo',
};

void main() {
  late List<String> transportes;
  late List<Map<String, dynamic>> despachos;
  late List<Map<String, dynamic>> enHoja;
  late List<String> leidas;
  late List<Map<String, dynamic>> hoy;
  late List<Map<String, dynamic>> medidas;
  var caida = false;

  setUp(() {
    transportes = ['CARGO DEMO'];
    despachos = [];
    enHoja = [_guia('T100')];
    leidas = ['T200', 'T201'];
    hoy = [];
    medidas = [
      {'bultos': 1, 'peso': 0.3},
      {'bultos': 3, 'peso': 12.5},
    ];
    caida = false;
    Ubicacion.olvidarUltima();
    Ubicacion.permisoConcedido = () async => false;
    Ubicacion.leer = () async => Position(
      latitude: -6.77,
      longitude: -79.84,
      timestamp: DateTime.now(),
      accuracy: 5,
      altitude: 0,
      altitudeAccuracy: 0,
      heading: 0,
      headingAccuracy: 0,
      speed: 0,
      speedAccuracy: 0,
    );
    CaptureFlowScreen.elegirFotos = () async => [
      for (final _ in leidas) Uint8List.fromList(_png),
    ];
  });

  final client = MockClient((r) async {
    http.Response json(Object o, [int codigo = 200]) => http.Response.bytes(
      utf8.encode(jsonEncode(o)),
      codigo,
      headers: {'content-type': 'application/json'},
    );
    final ruta = r.url.path;
    if (ruta.endsWith('/transportes')) {
      return caida
          ? json({'error': 'cuota'}, 500)
          : json({'transportes': transportes, 'hoy': hoy});
    }
    if (ruta.endsWith('/ocr/leer-guia')) {
      return json({
        'numero_guia': leidas.removeAt(0),
        'destinatario': 'Cliente Demo',
        'destino': 'Arequipa',
        'origen': 'Chiclayo',
        // Solo si la app los pide.
        if ((jsonDecode(r.body) as Map)['medidas'] == true)
          ...medidas.removeAt(0),
      });
    }
    if (ruta.endsWith('/despachos-transporte')) {
      final cuerpo = jsonDecode(r.body) as Map<String, dynamic>;
      despachos.add(cuerpo);
      final t = cuerpo['transporte'] as String;
      if (!transportes.contains(t)) transportes = [...transportes, t];
      for (final g in (cuerpo['guias'] as List).cast<Map<String, dynamic>>()) {
        hoy.insert(0, _traslado(g['numeroGuia'] as String, t, g));
      }
      return json({
        'transporte': t,
        'resultados': [
          for (final g in cuerpo['guias'] as List)
            {'guia': _guia((g as Map)['numeroGuia'] as String, transporte: t)},
        ],
      });
    }
    if (ruta.endsWith('/kilometraje')) return json({'aplica': false});
    if (ruta.endsWith('/guias')) return json(enHoja);
    return json(<Object>[]);
  });

  Future<void> abrir(WidgetTester tester, {bool almacenero = true}) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(500, 1600);
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({
      'sesion_nombre': 'Almacen Chiclayo',
      'sesion_rol': 'transportista',
      'sesion_almacenero': almacenero,
    });
    final appState = AppState(api: GuiasApi(client: client));
    await appState.restaurarSesion();
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: appState,
        child: const MaterialApp(home: TaskListScreen()),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('elige el transporte, fotografía las guías y ahí termina', (
    tester,
  ) async {
    await abrir(tester);
    expect(find.text('Pendientes · 1'), findsOneWidget);
    await tester.tap(find.text(_opcion));
    await tester.pumpAndSettle();
    await tester.tap(find.text('CARGO DEMO'));
    await tester.pumpAndSettle();
    expect(find.text('Se van con'), findsOneWidget);
    await tester.tap(find.text('GPS activo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Galería'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Despachar 2 guías'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();

    expect(despachos.single['transporte'], 'CARGO DEMO');
    final guias = (despachos.single['guias'] as List).cast<Map>();
    expect(
      [for (final g in guias) (g['bultos'], g['peso'])],
      [(1, 0.3), (3, 12.5)],
    );
    expect(find.text('1 bulto · 0.3 kg'), findsOneWidget);
    // Vuelve al ambiente, con lo que despachó hoy.
    expect(find.text('Despachadas hoy · 2'), findsOneWidget);
    expect(find.text('2 guías hoy'), findsOneWidget);
    expect(find.textContaining('despachadas con CARGO DEMO'), findsOneWidget);

    // Lo normal sigue igual: ni pendientes ni entregadas de más.
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Pendientes · 1'), findsOneWidget);
    expect(find.text('Entregadas hoy · 0'), findsOneWidget);
  });

  testWidgets('otro transporte: lo escribe y queda en la lista', (
    tester,
  ) async {
    leidas = ['T100'];
    medidas = [{}];
    await abrir(tester);
    await tester.tap(find.text(_opcion));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Otro transporte'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), ' norte  carga ');
    await tester.pump();
    await tester.tap(find.text('Tomar fotos'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('GPS activo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Galería'));
    await tester.pumpAndSettle();
    // La IA no leyó el peso ni los bultos: avisa y él los escribe.
    expect(find.textContaining('Faltan bultos y peso'), findsOneWidget);
    await tester.tap(find.text('Despachar guía'));
    await tester.pumpAndSettle();
    expect(find.text('Completa bultos y peso'), findsOneWidget);
    expect(despachos, isEmpty);
    Finder campo(String etiqueta) => find.descendant(
      of: find.byType(AlertDialog),
      matching: find.widgetWithText(TextField, etiqueta),
    );
    await tester.enterText(campo('Bultos'), '2');
    await tester.enterText(campo('Peso kg'), '4,x');
    await tester.pump();
    expect(find.textContaining('Revisa el peso'), findsWidgets);
    await tester.enterText(campo('Peso kg'), '4,5');
    await tester.pump();
    // Ya la tenía pendiente: no pregunta si la repite, la despacha.
    await tester.tap(find.widgetWithText(FilledButton, 'Despachar'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('Tarea repetida'), findsNothing);
    expect(despachos.single['transporte'], 'NORTE CARGA');
    final guia = (despachos.single['guias'] as List).single as Map;
    expect((guia['bultos'], guia['peso']), (2, 4.5));
    expect(find.text('NORTE CARGA'), findsOneWidget);
  });

  testWidgets('sin la lista igual puede escribir el transporte', (
    tester,
  ) async {
    caida = true;
    await abrir(tester);
    await tester.tap(find.text(_opcion));
    await tester.pumpAndSettle();
    expect(find.text('Reintentar'), findsOneWidget);
    expect(find.text('Otro transporte'), findsOneWidget);
  });

  Future<void> abrirMenu(WidgetTester tester) async {
    tester.state<ScaffoldState>(find.byType(Scaffold).first).openDrawer();
    await tester.pumpAndSettle();
  }

  testWidgets('también está en el menú', (tester) async {
    await abrir(tester);
    await abrirMenu(tester);
    await tester.tap(
      find.descendant(of: find.byType(Drawer), matching: find.text(_opcion)),
    );
    await tester.pumpAndSettle();
    expect(find.text('¿Con qué transporte se van?'), findsOneWidget);
  });

  testWidgets('a los transportistas no les sale', (tester) async {
    await abrir(tester, almacenero: false);
    expect(find.text(_opcion), findsNothing);
    await abrirMenu(tester);
    expect(find.text('Entrega inteligente'), findsOneWidget);
    expect(find.text(_opcion), findsNothing);
  });

  test('es una despachada: cerrada, pero no entregada a un cliente', () {
    final g = Guia.fromJson(_guia('T1', transporte: 'CARGO DEMO'));
    expect(g.estado, EstadoGuia.despachado);
    expect(g.estado.esCerrada, isTrue);
    expect(g.estado.esFinal, isFalse);
    final pasos = pasosDeGuia(
      'T1',
      [g],
      const [],
      lugarEntrega: (_) => 'Cliente',
      enAgencia: (_) => false,
    );
    expect(pasos.map((p) => p.titulo), ['Despachada']);
    expect(pasos.single.resumen, 'Con CARGO DEMO');

    final r = IndicadoresOperacion.calcular(
      [g, Guia.fromJson(_guia('T2'))],
      PeriodoResumen.hoy,
      ahora: DateTime.now(),
    );
    expect((r.total, r.entregadas, r.pendientes), (1, 0, 1));
  });

  test('el traslado y la tarea que cerró son una sola guía, un solo paso', () {
    final g = Guia.fromJson(_guia('T1', transporte: 'CARGO DEMO'));
    final d = Despacho.fromJson(
      _traslado('T1', 'CARGO DEMO', {'bultos': 2, 'peso': 15}),
    );
    final union = unirDespachos([g], [d]);
    expect(union.sueltos, isEmpty);
    expect(trasladoDe(g, union.deGuia[g.clave]!), same(d));
    final pasos = pasosDeGuia(
      'T1',
      [g],
      [d],
      lugarEntrega: (_) => 'Cliente',
      enAgencia: (_) => false,
    );
    expect(pasos.map((p) => p.titulo), ['Despachada']);
    expect(pasos.single.datos, contains(('Peso', '15 kg')));
    expect(pasos.single.datos, contains(('Salió de', 'Chiclayo')));
    // Sin tarea, sale sola en Rastrear.
    final suelto = const FiltrosRastreo().buscar(const [], [d, d]);
    expect(suelto.despachos, [d]);
    expect(d.medidas, '2 bultos · 15 kg');
  });

  test('peso y bultos como los escriben', () {
    expect(['0.3', '0,3', '12.5 kg', '1,200', '140'].map(pesoEscrito), [
      0.3,
      0.3,
      12.5,
      1200,
      140,
    ]);
    expect(['', '0', '1/2', 'P'].map(pesoEscrito), [null, null, null, null]);
    expect(['1', '02', '1.5'].map(bultosEscritos), [1, 2, null]);
  });
}
