import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ipesa_guias/models/filtros_rastreo.dart';
import 'package:ipesa_guias/screens/comercial/rastreo_detalle_screen.dart';
import 'package:ipesa_guias/screens/comercial/rastreo_resultados_screen.dart';
import 'package:ipesa_guias/screens/transportista/recepcion_screen.dart';
import 'package:ipesa_guias/screens/transportista/task_list_screen.dart';
import 'package:ipesa_guias/services/guias_api.dart';
import 'package:ipesa_guias/state/app_state.dart';

import 'camara_de_prueba.dart';

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
);
final _ahora = DateTime.now().toUtc();

Map<String, dynamic> _guia(
  String numero, {
  String transportista = 'Luis',
  String estado = 'en_ruta',
  bool recibida = false,
}) => {
  'numero_guia': numero,
  'estado': estado,
  'tipo_entrega': 'cliente_final',
  'origen': 'Almacen Ate',
  'destino': 'Viru',
  'transportista': transportista,
  'destinatario': 'Cliente $numero',
  'fecha_creacion': _ahora.toIso8601String(),
  'fecha_actualizacion': _ahora.toIso8601String(),
  'corregido_por_admin': false,
  if (recibida) ...{
    'recepcion_fecha': _ahora.toIso8601String(),
    'recepcion_por': 'Almacen Viru',
  },
};

void main() {
  late List<String> leidas;
  late List<Map<String, dynamic>> recibidas;
  late Map<String, http.Response> respuestas;
  late List<Map<String, dynamic>> base;
  late List<Map<String, dynamic>> despachos;

  setUp(() {
    leidas = ['T-LISTA', 'T-NUEVA', 'T-YA'];
    recibidas = [];
    respuestas = {};
    base = [];
    despachos = [];
    RecepcionScreen.elegirFotos = () async => [
      for (final _ in leidas) Uint8List.fromList(_png),
    ];
  });

  Future<AppState> entrar({bool almacenero = true}) async {
    SharedPreferences.setMockInitialValues({
      'sesion_nombre': almacenero ? 'Almacen Viru' : 'Luis',
      'sesion_rol': 'transportista',
      'sesion_almacenero': almacenero,
    });
    var foto = 0;
    final client = MockClient((r) async {
      final ruta = r.url.path;
      http.Response json(Object o, [int codigo = 200]) =>
          http.Response(jsonEncode(o), codigo);
      if (ruta.endsWith('/sucursales')) {
        return json([
          {'nombre': 'Almacen Viru', 'lat': -8.4, 'lng': -78.7, 'radio_m': 100},
        ]);
      }
      if (ruta.endsWith('/ocr/leer-guia')) {
        final numero = leidas[foto++];
        return json({'numero_guia': numero, 'destinatario': 'Cliente $numero'});
      }
      if (ruta.endsWith('/recepciones/revisar')) {
        final n = r.url.queryParameters['numero']!;
        return json({
          'situacion': n == 'T-LISTA'
              ? 'existe'
              : n == 'T-YA' || n == 'T-OTRO'
              ? 'ya_recibida'
              : 'nueva',
          'guia': n == 'T-LISTA'
              ? _guia(n)
              : n == 'T-YA'
              ? _guia(n, recibida: true)
              : n == 'T-OTRO'
              ? {..._guia(n, recibida: true), 'recepcion_por': 'Almacen Piura'}
              : null,
        });
      }
      if (ruta.endsWith('/recepciones')) {
        final cuerpo = jsonDecode(r.body) as Map<String, dynamic>;
        final n = cuerpo['numeroGuia'] as String;
        recibidas.add(cuerpo);
        return respuestas.remove(n) ??
            json({
              'situacion': n == 'T-LISTA' ? 'existe' : 'nueva',
              'guia': _guia(n, recibida: true),
            });
      }
      if (ruta.endsWith('/despachos')) return json(despachos);
      if (r.url.queryParameters['rastreo'] == '1') return json(base);
      return json([]);
    });
    final app = AppState(api: GuiasApi(client: client));
    await app.restaurarSesion();
    return app;
  }

  Future<void> mostrar(WidgetTester tester, AppState app, Widget vista) async {
    tester.view.physicalSize = const Size(420, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: app,
        child: MaterialApp(home: vista),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('fotos seguidas: en la cámara no avisa; al cerrarla, todo', (
    tester,
  ) async {
    leidas = ['T-LISTA', 'T-OTRO', 'T-LISTA', '', 'T-NUEVA'];
    await mostrar(tester, await entrar(), const RecepcionScreen());
    await tomarSeguidas(tester, 5, listo: false);
    // La de otro almacén espera: no corta las fotos.
    expect(find.text('Guía ya recepcionada'), findsNothing);
    expect(find.text('Foto 6'), findsOneWidget);
    await tester.tap(find.text('Listo'));
    await tester.pumpAndSettle();
    expect(find.text('Guía ya recepcionada'), findsOneWidget);
    await tester.tap(find.text('Entendido'));
    await tester.pumpAndSettle();
    expect(find.text('Guía ya recepcionada'), findsNothing);

    expect(find.text('Revisa 3 de 5'), findsOneWidget);
    expect(find.text('1 sin número legible'), findsOneWidget);
    expect(find.text('1 repetida'), findsOneWidget);
    expect(find.text('1 ya recepcionada'), findsOneWidget);
    // Primero las que hay que revisar.
    double y(String t) => tester.getTopLeft(find.text(t)).dy;
    expect(
      y('Ya la recepcionó Almacen Piura'),
      lessThan(y('Nueva: nadie la escaneó al salir')),
    );
    await tester.tap(find.text('Confirmar recepción (2)'));
    await tester.pumpAndSettle();
    expect(recibidas, hasLength(2));
    expect(find.text('Revisa 3 de 3'), findsOneWidget);
  });

  testWidgets('"Recepcionar guías" está en el menú solo del almacenero', (
    tester,
  ) async {
    await mostrar(tester, await entrar(), const TaskListScreen());
    expect(find.text('Recepcionar guías'), findsNothing);
    tester.state<ScaffoldState>(find.byType(Scaffold).first).openDrawer();
    await tester.pumpAndSettle();
    expect(find.textContaining('Almacenero'), findsOneWidget);
    // Despacho Corte ya no está.
    expect(find.text('Despacho Corte'), findsNothing);
    await tester.tap(find.text('Recepcionar guías'));
    await tester.pumpAndSettle();
    expect(find.byType(RecepcionScreen), findsOneWidget);
  });

  testWidgets('un transportista no la ve', (tester) async {
    final app = await entrar(almacenero: false);
    await mostrar(tester, app, const TaskListScreen());
    tester.state<ScaffoldState>(find.byType(Scaffold).first).openDrawer();
    await tester.pumpAndSettle();
    expect(find.textContaining('· Transportista'), findsOneWidget);
    expect(find.text('Entrega inteligente'), findsOneWidget);
    expect(find.text('Recepcionar guías'), findsNothing);
  });

  testWidgets('lee, dice qué pasa con cada una y recepciona las que tocan', (
    tester,
  ) async {
    await mostrar(tester, await entrar(), const RecepcionScreen());
    // El almacén es el del usuario: no pide GPS.
    expect(find.text('Recepcionas como Almacen Viru'), findsOneWidget);
    expect(find.textContaining('GPS'), findsNothing);
    await tester.tap(find.text('Galería'));
    await tester.pumpAndSettle();

    expect(find.text('Lista'), findsOneWidget);
    expect(find.textContaining('Despachada'), findsOneWidget);
    expect(find.text('Nueva: nadie la escaneó al salir'), findsOneWidget);
    expect(find.text('Ya la recepcionaste'), findsOneWidget);

    await tester.tap(find.text('Confirmar recepción (2)'));
    await tester.pumpAndSettle();
    expect(recibidas.map((r) => r['numeroGuia']).toSet(), {
      'T-LISTA',
      'T-NUEVA',
    });
    expect(recibidas.first.containsKey('geo'), isFalse);
    // La foto solo sirve para leer el número: no se envía.
    expect(recibidas.first.containsKey('foto'), isFalse);
    expect(
      recibidas.firstWhere((r) => r['numeroGuia'] == 'T-NUEVA')['destinatario'],
      'Cliente T-NUEVA',
    );
    expect(find.text('Recepcionada'), findsNWidgets(2));
    expect(find.text('2 guías recepcionadas ahora.'), findsOneWidget);
  });

  testWidgets('si una falla se queda en la lista y se puede reintentar', (
    tester,
  ) async {
    leidas = ['T-LISTA'];
    respuestas['T-LISTA'] = http.Response(
      jsonEncode({'error': 'Google Sheets no responde.'}),
      503,
    );
    await mostrar(tester, await entrar(), const RecepcionScreen());
    await tester.tap(find.text('Galería'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirmar recepción (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Google Sheets no responde.'), findsOneWidget);
    await tester.tap(find.text('Confirmar recepción (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Recepcionada'), findsOneWidget);
    expect(find.textContaining('Confirmar recepción'), findsNothing);
  });

  testWidgets('la misma guía en dos fotos se recepciona una vez; y al '
      'corregir el número se vuelve a revisar', (tester) async {
    leidas = ['T-LISTA', 'T-LISTA'];
    await mostrar(tester, await entrar(), const RecepcionScreen());
    await tester.tap(find.text('Galería'));
    await tester.pumpAndSettle();
    expect(find.text('Está en otra foto de esta lista'), findsOneWidget);
    expect(find.text('Confirmar recepción (1)'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'T-OTRA');
    await tester.pumpAndSettle(const Duration(seconds: 1));
    expect(find.text('Nueva: nadie la escaneó al salir'), findsOneWidget);
    expect(find.text('Confirmar recepción (2)'), findsOneWidget);
  });

  testWidgets('la que recibió otro almacén: alerta con quién, y no se puede', (
    tester,
  ) async {
    leidas = ['T-OTRO'];
    await mostrar(tester, await entrar(), const RecepcionScreen());
    await tester.tap(find.text('Galería'));
    await tester.pumpAndSettle();
    expect(find.text('Guía ya recepcionada'), findsOneWidget);
    expect(find.textContaining('Almacen Piura el '), findsOneWidget);
    await tester.tap(find.text('Entendido'));
    await tester.pumpAndSettle();
    expect(find.text('Ya la recepcionó Almacen Piura'), findsOneWidget);
    expect(find.text('Es una regularización'), findsNothing);
    expect(find.textContaining('Confirmar recepción'), findsNothing);
  });

  testWidgets('la propia se puede recepcionar de nuevo si es regularización', (
    tester,
  ) async {
    leidas = ['T-YA'];
    await mostrar(tester, await entrar(), const RecepcionScreen());
    await tester.tap(find.text('Galería'));
    await tester.pumpAndSettle();
    expect(find.text('Guía ya recepcionada'), findsNothing);
    expect(find.textContaining('Confirmar recepción'), findsNothing);
    await tester.tap(find.text('Es una regularización'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirmar recepción (1)'));
    await tester.pumpAndSettle();
    expect(recibidas.single['regularizacion'], isTrue);
    expect(find.text('Recepcionada'), findsOneWidget);
  });

  testWidgets('en Rastrear sale la recepción y se puede filtrar', (
    tester,
  ) async {
    base = [
      _guia('T-1', recibida: true),
      _guia(
        'T-2',
        transportista: '',
        estado: 'recepcion_sucursal',
        recibida: true,
      ),
      _guia('T-3'),
    ];
    final app = await entrar();
    final hoy = DateTime.now();
    await app.asegurarRangoTareas(hoy, hoy);
    // Ninguna es tarea suya ni del panel.
    expect(app.guias, isEmpty);
    await mostrar(
      tester,
      app,
      RastreoResultadosScreen(
        filtros: FiltrosRastreo(cliente: 'Cliente', desde: hoy, hasta: hoy),
      ),
    );
    expect(
      find.textContaining('Recepcionada en Almacen Viru'),
      findsNWidgets(2),
    );
    // La que nadie escaneó al salir solo tiene la recepción.
    expect(find.text('Recepcionada'), findsOneWidget);
    expect(find.text('No se escaneó al salir'), findsOneWidget);

    await tester.tap(find.text('Sin recepcionar 1'));
    await tester.pumpAndSettle();
    expect(find.text('T-3'), findsOneWidget);
    expect(find.text('T-1'), findsNothing);
    await tester.tap(find.text('Recepcionadas 2'));
    await tester.pumpAndSettle();
    expect(find.text('T-3'), findsNothing);
    expect(find.text('T-1'), findsOneWidget);
  });

  testWidgets('el detalle de una guía ajena abre y muestra la recepción', (
    tester,
  ) async {
    base = [_guia('T-1', recibida: true)];
    final app = await entrar();
    final hoy = DateTime.now();
    await app.asegurarRangoTareas(hoy, hoy);
    await mostrar(
      tester,
      app,
      RastreoDetalleScreen(
        numeroGuia: 'T-1',
        fechaCreacion: app.todasLasGuias.single.fechaCreacion,
      ),
    );
    expect(find.text('Guía no encontrada.'), findsNothing);
    expect(find.text('EN RUTA'), findsOneWidget);
    expect(find.text('Recepcionada'), findsOneWidget);
    expect(find.text('Almacen Viru'), findsOneWidget);
  });

  testWidgets('en la lista, la entregada en agencia lo dice', (tester) async {
    base = [
      {..._guia('T-1', estado: 'finalizado'), 'tipo_entrega': 'agencia'},
      _guia('T-2', estado: 'entregado'),
    ];
    final app = await entrar();
    final hoy = DateTime.now();
    await app.asegurarRangoTareas(hoy, hoy);
    await mostrar(
      tester,
      app,
      RastreoResultadosScreen(
        filtros: FiltrosRastreo(cliente: 'Cliente', desde: hoy, hasta: hoy),
      ),
    );
    expect(find.text('Entregado en agencia'), findsOneWidget);
    expect(find.text('Entregado'), findsOneWidget);
    expect(find.text('Finalizado'), findsNothing);
  });

  testWidgets('el despacho de otra hoja y su recepción son una sola guía', (
    tester,
  ) async {
    final salio = _ahora.subtract(const Duration(hours: 2)).toIso8601String();
    Map<String, dynamic> despacho(String numero, String origen) => {
      'numero_guia': numero,
      'cliente': 'Cliente $numero',
      'fecha': salio,
      'numero_pedido': '',
      'numero_entrega': '',
      'transporte': 'Natale',
      'origen': origen,
    };
    base = [
      {
        ..._guia(
          'T-1',
          transportista: '',
          estado: 'recepcion_sucursal',
          recibida: true,
        ),
        'fecha_creacion': salio,
      },
    ];
    despachos = [despacho('T-1', 'ate'), despacho('T-5', 'santa_clara')];
    final app = await entrar();
    final hoy = DateTime.now();
    final ayer = hoy.subtract(const Duration(days: 1));
    await app.asegurarRangoTareas(ayer, hoy);
    await app.asegurarDespachos(ayer, hoy);
    await mostrar(
      tester,
      app,
      RastreoResultadosScreen(
        filtros: FiltrosRastreo(cliente: 'Cliente', desde: ayer, hasta: hoy),
      ),
    );
    expect(find.text('2 guías'), findsOneWidget);
    expect(find.text('T-1'), findsOneWidget);
    expect(find.textContaining('Entregada a Natale'), findsNWidgets(2));
    expect(find.text('Sin recepcionar 1'), findsOneWidget);

    await mostrar(
      tester,
      app,
      RastreoDetalleScreen(
        numeroGuia: 'T-1',
        fechaCreacion: app.todasLasGuias.single.fechaCreacion,
      ),
    );
    expect(find.text('Recogida en'), findsOneWidget);
    expect(find.text('Almacen Ate'), findsOneWidget);
    expect(find.text('Natale'), findsOneWidget);
    expect(find.text('Recepcionada'), findsOneWidget);
    expect(find.text('Almacen Viru'), findsOneWidget);
    expect(find.text('No se escaneó al salir'), findsNothing);
    // En la línea de tiempo, el despacho va una sola vez.
    expect(find.text('Con Natale'), findsOneWidget);
  });
}
