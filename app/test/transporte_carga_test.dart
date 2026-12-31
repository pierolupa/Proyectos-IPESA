import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ipesa_guias/models/despacho.dart';
import 'package:ipesa_guias/models/estado_guia.dart';
import 'package:ipesa_guias/models/filtros_rastreo.dart';
import 'package:ipesa_guias/models/guia.dart';
import 'package:ipesa_guias/models/hoja_impresa.dart';
import 'package:ipesa_guias/models/linea_tiempo.dart';
import 'package:ipesa_guias/models/traslado.dart';
import 'package:ipesa_guias/screens/admin/dashboard.dart';
import 'package:ipesa_guias/screens/admin/transportistas.dart';
import 'package:ipesa_guias/screens/transportista/task_list_screen.dart';
import 'package:ipesa_guias/screens/transportista/camara_guias_screen.dart';
import 'package:ipesa_guias/screens/transportista/traslado/captura_traslado_screen.dart';
import 'package:ipesa_guias/screens/transportista/traslado/hoja_despacho_screen.dart';
import 'package:ipesa_guias/services/guias_api.dart';
import 'package:ipesa_guias/services/nitidez.dart';
import 'package:ipesa_guias/services/ubicacion.dart';
import 'package:ipesa_guias/state/app_state.dart';

import 'camara_de_prueba.dart';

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
  'volumen': datos['volumen'],
  'destino': 'Arequipa',
  'almacen': 'Almacen Chiclayo',
};

/// Un servidor de mentira: guarda las hojas que se van despachando.
class _Servidor {
  var transportes = ['CARGO DEMO', 'EXPRESO EJEMPLO'];
  final enHoja = [_guia('T100')];
  final despachos = <Map<String, dynamic>>[];
  final hojas = <Map<String, dynamic>>[];

  /// Lo que lee la IA de cada foto, en orden.
  final lecturas = <Map<String, dynamic>>[];

  /// El tarifario del transporte; null: no se puede leer.
  Map<String, dynamic>? fletes = {'rutas': <Object>[]};
  var caida = false;

  static http.Response json(Object o, [int codigo = 200]) =>
      http.Response.bytes(
        utf8.encode(jsonEncode(o)),
        codigo,
        headers: {'content-type': 'application/json'},
      );

  Future<http.Response> responder(http.Request r) async {
    final ruta = r.url.path;
    if (caida) return json({'error': 'cuota'}, 500);
    if (ruta.endsWith('/transportes')) {
      return json({'transportes': transportes});
    }
    if (ruta.endsWith('/fletes')) {
      return json(fletes ?? {'error': 'cuota'}, fletes == null ? 500 : 200);
    }
    if (ruta.endsWith('/ocr/leer-traslado')) return json(lecturas.removeAt(0));
    if (ruta.endsWith('/anular')) {
      hojas.removeWhere((h) => ruta.contains(h['codigo'] as String));
      return json({'ok': true});
    }
    if (ruta.endsWith('/hojas-despacho')) {
      return json({
        'hojas': r.url.queryParameters['dia'] == hoyEnPeru()
            ? hojas.reversed.toList()
            : <Object>[],
      });
    }
    if (ruta.endsWith('/despachos-transporte')) {
      return json(_despachar(jsonDecode(r.body) as Map<String, dynamic>));
    }
    if (ruta.endsWith('/kilometraje')) return json({'aplica': false});
    if (ruta.endsWith('/guias')) return json(enHoja);
    return json(<Object>[]);
  }

  Map<String, dynamic> _despachar(Map<String, dynamic> cuerpo) {
    despachos.add(cuerpo);
    final guias = (cuerpo['guias'] as List).cast<Map<String, dynamic>>();
    final lote = cuerpo['consolidado'] as Map<String, dynamic>?;
    var hoja = hojas.where((h) => h['id'] == cuerpo['hoja']).firstOrNull;
    if (hoja == null) {
      hoja = {
        'id': cuerpo['hoja'],
        'codigo': 'DESP-000${hojas.length + 1}',
        'dia': hoyEnPeru(),
        'transporte': cuerpo['transporte'],
        'almacen': 'Almacen Chiclayo',
        'filas': <Map<String, dynamic>>[],
      };
      hojas.add(hoja);
    }
    hoja['fecha'] = DateTime.now().toUtc().toIso8601String();
    Map<String, dynamic> fila(List<Map<String, dynamic>> gs, Map m) => {
      'codigo': lote == null ? '' : 'CONS-0001',
      'cliente': gs.first['cliente'],
      'distrito': 'CAYMA',
      'guias': [for (final g in gs) g['numeroGuia']],
      'texto': [for (final g in gs) g['numeroGuia']].join(' - '),
      'bultos': m['bultos'],
      'peso': m['peso'],
      'volumen': m['volumen'],
      'flete_hasta': (m['flete'] as Map?)?['hasta'],
      'flete': (m['flete'] as Map?)?['monto'],
    };
    (hoja['filas'] as List<Map<String, dynamic>>).addAll([
      if (lote != null)
        fila(guias, lote)
      else
        for (final g in guias) fila([g], g),
    ]);
    return {
      'hoja': hoja,
      'codigo': lote == null ? null : 'CONS-0001',
      'resultados': [
        for (final g in guias)
          {
            'numero_guia': g['numeroGuia'],
            if (g['numeroGuia'] == 'T001-9') 'aviso': 'Se registró DE NUEVO.',
          },
      ],
      'cerradas': <Object>[],
    };
  }
}

Map<String, dynamic> _lectura(
  String numero, {
  int? bultos,
  double? peso,
  double? volumen,
  bool volumenDudoso = false,
  String ruc = '20123456789',
  String destino = 'Arequipa',
  Map<String, dynamic>? error,
}) => {
  'numero_guia': numero,
  'cliente': 'Cliente Demo',
  'ruc': ruc,
  'partida': 'Chiclayo',
  'destino': destino,
  'numero_pedido': '',
  'numero_entrega': '',
  'bultos': bultos,
  'peso': peso,
  'volumen': volumen,
  'volumen_dudoso': volumenDudoso,
  'error': ?error,
};

/// Precios de ejemplo: de Chiclayo no llega a Arequipa. El almacén está en
/// [origen], diga lo que diga la guía.
Map<String, dynamic> _fletes({String origen = 'Chiclayo'}) => {
  'origen': origen,
  'kg_por_m3': {'terrestre': null, 'aereo': null},
  'rutas': [
    for (final (destino, porKg) in [('LIMA', 2), ('TRUJILLO', 1)])
      {
        'origen': 'CHICLAYO',
        'destino': destino,
        'servicio': 'Terrestre',
        'tramos': [
          {'porKg': porKg},
        ],
        'base': [
          {'monto': 5},
        ],
        'minimo': 10,
      },
  ],
};

void main() {
  late _Servidor servidor;

  /// Cuántas fotos da la galería y la cámara.
  late int fotos;

  late CamaraDePrueba camara;
  setUp(() {
    servidor = _Servidor();
    camara = CamaraDePrueba();
    CamaraGuiasScreen.crear = () => camara;
    fotos = 2;
    Ubicacion.olvidarUltima();
    // Sin GPS: aquí no se pide.
    Ubicacion.permisoConcedido = () async => false;
    Ubicacion.leer = () async => throw StateError('No debe pedir el GPS');
    Nitidez.medir = (_) async => 500;
    CapturaTrasladoScreen.elegirFotos = () async => [
      for (var i = 0; i < fotos; i++) Uint8List.fromList(_png),
    ];
    CapturaTrasladoScreen.tomarFoto = () async => [Uint8List.fromList(_png)];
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
    final appState = AppState(
      api: GuiasApi(client: MockClient(servidor.responder)),
    );
    await appState.restaurarSesion();
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: appState,
        child: const MaterialApp(home: TaskListScreen()),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tocar(WidgetTester tester, Finder f) async {
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  /// Está solo en el menú, no en la pantalla principal.
  Future<void> abrirTraslado(WidgetTester tester) async {
    expect(find.text(_opcion), findsNothing);
    await tocar(tester, find.byTooltip('Menú'));
    await tocar(tester, find.text(_opcion));
  }

  /// De la lista de tareas hasta las fotos de una hoja nueva.
  Future<void> nuevaHoja(
    WidgetTester tester, {
    bool consolidado = false,
    String transporte = 'CARGO DEMO',
  }) async {
    await tocar(tester, find.text('Nueva hoja de despacho'));
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Empezar a escanear'),
          )
          .onPressed,
      isNull,
    );
    await tocar(tester, find.byType(DropdownMenu<String>));
    await tocar(tester, find.text(transporte).last);
    if (consolidado) await tocar(tester, find.text('Consolidado'));
    await tocar(tester, find.text('Empezar a escanear'));
  }

  Finder campo(String etiqueta, [int i = 0]) =>
      find.widgetWithText(TextField, etiqueta).at(i);

  testWidgets('hoja nueva, abrirla y agregarle guías', (tester) async {
    servidor.lecturas.addAll([
      _lectura('T001-1', bultos: 1, peso: 0.3),
      _lectura('T001-2', bultos: 3, peso: 12.5),
      _lectura('T001-3', bultos: 1, peso: 2),
    ]);
    await abrir(tester);
    expect(find.text('Pendientes · 1'), findsOneWidget);
    await abrirTraslado(tester);
    expect(find.textContaining('Todavía no hay ninguna'), findsOneWidget);
    await nuevaHoja(tester);
    expect(find.text('Se van con'), findsOneWidget);
    expect(find.textContaining('GPS'), findsNothing);
    await tocar(tester, find.text('Galería · 0/50'));
    await tocar(tester, find.text('Despachar 2 guías'));

    final d = servidor.despachos.single;
    expect(d['transporte'], 'CARGO DEMO');
    final guias = (d['guias'] as List).cast<Map>();
    expect(
      [for (final g in guias) (g['bultos'], g['peso'])],
      [(1, 0.3), (3, 12.5)],
    );
    // Queda abierta su hoja.
    expect(find.text('Van en esta hoja'), findsOneWidget);
    expect(find.text('4 bultos · 12.8 kg'), findsOneWidget);

    // Sale, y al entrar está en la lista: la abre y le agrega otra.
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('2 guías · 4 bultos · 12.8 kg'), findsOneWidget);
    await tocar(tester, find.text('CARGO DEMO'));
    await tocar(tester, find.text('Agregar guías'));
    expect(find.text('DESP-0001 · CARGO DEMO'), findsOneWidget);
    await tocar(tester, find.text('Empezar a escanear'));
    expect(find.text('Se agregan a DESP-0001'), findsOneWidget);
    await tocar(tester, find.text('Tomar foto'));
    await tocar(tester, disparador());
    await tocar(tester, find.text('Listo'));
    await tocar(tester, find.text('Despachar 1 guía'));
    expect(servidor.despachos.last['hoja'], d['hoja']);
    expect(find.text('3 guías'), findsOneWidget);
    expect(find.text('DESP-0001'), findsOneWidget);

    // Otro escaneo es otra hoja, aunque sea el mismo transporte.
    servidor.lecturas.add(_lectura('T001-4', bultos: 1, peso: 1));
    await tester.pageBack();
    await tester.pumpAndSettle();
    await nuevaHoja(tester);
    await tocar(tester, find.text('Tomar foto'));
    await tocar(tester, disparador());
    await tocar(tester, find.text('Listo'));
    await tocar(tester, find.text('Despachar 1 guía'));
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('CARGO DEMO'), findsNWidgets(2));

    // Lo normal sigue igual: ni pendientes ni entregadas de más.
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Pendientes · 1'), findsOneWidget);
    expect(find.text('Entregadas hoy · 0'), findsOneWidget);
  });

  for (final consolidado in [false, true]) {
    testWidgets(
      'fotos seguidas, ${consolidado ? 'consolidado' : 'individual'}',
      (tester) async {
        servidor.lecturas.addAll([
          for (final n in ['T1', 'T2', 'T3', 'T4'])
            _lectura(n, bultos: 1, peso: 1),
        ]);
        await abrir(tester);
        await abrirTraslado(tester);
        await nuevaHoja(tester, consolidado: consolidado);
        await tocar(tester, find.text('Tomar foto'));
        expect(find.text('Foto 1'), findsOneWidget);
        // Una tras otra, sin nada en medio.
        for (var i = 0; i < 4; i++) {
          await tester.tap(disparador());
          await tester.pump();
        }
        await tester.pumpAndSettle();
        expect(find.text('Foto 5'), findsOneWidget);
        await tocar(tester, find.text('Listo'));
        expect(camara.cerrada, isTrue);
        expect(
          find.text('Galería · 4/${consolidado ? 25 : 50}'),
          findsOneWidget,
        );
      },
    );
  }

  testWidgets('en la cámara no avisa nada; al final, todo lo que falta', (
    tester,
  ) async {
    servidor.lecturas.addAll([
      _lectura('T1', bultos: 1, peso: 1),
      _lectura('T1', bultos: 1, peso: 1),
      _lectura('T2', bultos: 2),
      _lectura('T3', bultos: 1, peso: 1),
    ]);
    await abrir(tester);
    await abrirTraslado(tester);
    await nuevaHoja(tester);
    await tocar(tester, find.text('Tomar foto'));
    for (var i = 0; i < 3; i++) {
      await tocar(tester, disparador());
    }
    Nitidez.medir = (_) async => 1;
    await tocar(tester, disparador());
    Nitidez.medir = (_) async => 500;
    expect(find.text('Foto 5'), findsOneWidget);
    expect(find.textContaining('orrosa'), findsNothing);
    expect(find.textContaining('T1'), findsNothing);
    await tocar(tester, find.text('Listo'));

    expect(find.text('Revisa 3 de 4'), findsOneWidget);
    expect(find.text('1 repetida'), findsOneWidget);
    expect(find.text('1 sin peso o bultos'), findsOneWidget);
    expect(find.text('1 para tomar otra vez'), findsOneWidget);
    // Primero las que hay que revisar, después la que está bien.
    double y(Finder f) => tester.getTopLeft(f).dy;
    expect(y(find.text('Foto borrosa')), lessThan(y(find.text('T1').last)));
    expect(y(find.text('T2')), lessThan(y(find.text('Foto borrosa'))));

    // Al escribir el peso no se mueve de su sitio.
    await tester.enterText(campo('Peso kg'), '3');
    await tester.pumpAndSettle();
    expect(find.text('Revisa 2 de 4'), findsOneWidget);
    expect(y(find.text('T2')), lessThan(y(find.text('Foto borrosa'))));

    await tocar(tester, find.text('Quitar'));
    await tocar(tester, find.text('Repetir foto'));
    expect(find.text('Tómala otra vez'), findsOneWidget);
    await tocar(tester, disparador());
    expect(find.textContaining('Revisa'), findsNothing);
    await tocar(tester, find.text('Despachar 3 guías'));
    expect(
      [
        for (final g in servidor.despachos.single['guias'] as List)
          (g as Map)['numeroGuia'],
      ],
      ['T1', 'T2', 'T3'],
    );
  });

  testWidgets('sin permiso, queda la cámara del celular', (tester) async {
    camara.permiso = false;
    servidor.lecturas.add(_lectura('T1', bultos: 1, peso: 1));
    await abrir(tester);
    await abrirTraslado(tester);
    await nuevaHoja(tester);
    await tocar(tester, find.text('Tomar foto'));
    expect(find.text('No se pudo usar la cámara'), findsOneWidget);
    await tocar(tester, find.text('Usar la cámara del celular'));
    expect(find.text('Despachar 1 guía'), findsOneWidget);
  });

  testWidgets('sin peso o bultos claros, los escribe mirando la foto', (
    tester,
  ) async {
    fotos = 3;
    servidor.lecturas.addAll([
      _lectura('T001-1', bultos: 1, peso: 0.3),
      _lectura('T001-2', bultos: 2),
      _lectura('T001-3'),
    ]);
    await abrir(tester);
    await abrirTraslado(tester);
    await nuevaHoja(tester);
    await tocar(tester, find.text('Galería · 0/50'));
    expect(find.text('Lista para despachar'), findsOneWidget);
    expect(find.textContaining('Falta el peso: toca la foto'), findsOneWidget);
    expect(find.textContaining('Faltan bultos y peso'), findsOneWidget);
    // Puede mandar las que están y seguir con las demás.
    expect(find.text('Despachar 1 guía'), findsOneWidget);

    // Las que faltan salen primero, una tras otra.
    await tocar(tester, find.byIcon(Icons.zoom_in).first);
    expect(find.text('1 de 3'), findsOneWidget);
    final guardar = find.text('Guardar y ver la siguiente');
    await tocar(tester, guardar);
    expect(find.text('1 de 3'), findsOneWidget, reason: 'falta el peso');
    await tester.enterText(campo('Peso kg'), '12,5');
    await tester.pump();
    await tocar(tester, guardar);
    expect(find.text('2 de 3'), findsOneWidget);
    await tester.enterText(campo('Bultos'), '4');
    await tester.enterText(campo('Peso kg'), '7x');
    await tester.pump();
    await tocar(tester, find.text('Guardar'));
    expect(find.text('2 de 3'), findsOneWidget, reason: 'no es un número');
    await tester.enterText(campo('Peso kg'), '7');
    await tester.pump();
    await tocar(tester, find.text('Guardar'));
    await tocar(tester, find.text('Despachar 3 guías'));
    final guias = (servidor.despachos.single['guias'] as List).cast<Map>();
    expect(
      [for (final g in guias) (g['bultos'], g['peso'])],
      [(1, 0.3), (2, 12.5), (4, 7)],
    );
  });

  testWidgets('flete: sale solo, y si no llega a la ciudad va por Lima', (
    tester,
  ) async {
    fotos = 3;
    servidor.fletes = _fletes();
    servidor.lecturas.addAll([
      _lectura('T001-1', bultos: 1, peso: 20, destino: 'Trujillo'),
      _lectura('T001-2', bultos: 1, peso: 10),
      _lectura('T001-3', bultos: 1, peso: 30),
    ]);
    await abrir(tester);
    await abrirTraslado(tester);
    await nuevaHoja(tester);
    await tocar(tester, find.text('Galería · 0/50'));
    expect(find.text('Flete · Chiclayo → Trujillo'), findsOneWidget);
    // Las de Arequipa van a Lima, y de ahí se reembarcan.
    expect(find.text('Flete · Chiclayo → Lima'), findsNWidgets(2));
    expect(
      find.text(
        'CARGO DEMO no llega a Arequipa: va a Lima y de ahí se reembarca.',
      ),
      findsNWidgets(2),
    );
    expect(find.text('S/ 115.00'), findsOneWidget, reason: 'el total');

    // Se ve de dónde sale, y se cambia solo esa a una que no está.
    await tocar(tester, find.text('S/ 65.00'));
    expect(find.text('Flete de T001-3'), findsOneWidget);
    expect(find.text('30 kg × S/ 2.00'), findsOneWidget);
    await tocar(tester, find.text('Cambiar ruta'));
    expect(find.text('Sale de Chiclayo'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'tru');
    await tester.pump();
    expect(find.text('Lima'), findsNothing);
    await tocar(tester, find.text('No está en la lista'));
    await tester.enterText(find.byType(TextField).last, 'casma');
    await tester.pump();
    await tocar(tester, find.text('Usar para todas las que van a Arequipa'));
    await tocar(tester, find.text('Guardar'));
    expect(find.text('Flete · Chiclayo → Casma'), findsOneWidget);
    expect(find.text('Flete · Chiclayo → Lima'), findsOneWidget);

    await tocar(tester, find.text('Despachar 3 guías'));
    final guias = (servidor.despachos.single['guias'] as List).cast<Map>();
    expect(
      [for (final g in guias) g['flete']],
      [
        {'desde': 'Chiclayo', 'hasta': 'Trujillo', 'monto': 25},
        {'desde': 'Chiclayo', 'hasta': 'Lima', 'monto': 25},
        {'desde': 'Chiclayo', 'hasta': 'Casma'},
      ],
    );
    expect(
      [for (final g in guias) g['destino']],
      ['Trujillo', 'Arequipa', 'Arequipa'],
    );
    // En la hoja, con el total; en la impresa no.
    expect(find.text('S/ 50.00'), findsOneWidget);
    expect(find.text('Sin tarifa'), findsOneWidget);
    String? impresa;
    HojaDespachoScreen.imprimir = (html) {
      impresa = html;
      return true;
    };
    await tocar(tester, find.text('Imprimir'));
    expect(impresa, isNot(contains('S/')));
  });

  testWidgets('flete del consolidado: uno solo por todo', (tester) async {
    servidor.fletes = _fletes();
    servidor.lecturas.addAll([
      _lectura('T001-1', destino: 'Trujillo'),
      _lectura('T001-2'),
    ]);
    await abrir(tester);
    await abrirTraslado(tester);
    await nuevaHoja(tester, consolidado: true);
    await tocar(tester, find.text('Galería · 0/25'));
    await tester.enterText(campo('Bultos'), '5');
    await tester.enterText(campo('Peso kg'), '48');
    await tester.pump();
    expect(
      find.text('Elige hasta dónde lo lleva para registrar.'),
      findsOneWidget,
    );
    await tocar(tester, find.text('Elige el destino'));
    expect(find.textContaining('Usar para todas'), findsNothing);
    await tocar(tester, find.text('Lima'));
    await tocar(tester, find.text('Guardar'));
    expect(find.text('S/ 101.00'), findsOneWidget);
    await tocar(tester, find.text('Registrar consolidado'));
    final d = servidor.despachos.single;
    expect((d['consolidado'] as Map)['flete'], {
      'desde': 'Chiclayo',
      'hasta': 'Lima',
      'monto': 101,
    });
  });

  testWidgets('sin las tarifas no se despacha hasta que carguen', (
    tester,
  ) async {
    fotos = 1;
    servidor.fletes = null;
    servidor.lecturas.add(_lectura('T001-1', bultos: 1, peso: 20));
    await abrir(tester);
    await abrirTraslado(tester);
    await nuevaHoja(tester);
    await tocar(tester, find.text('Galería · 0/50'));
    expect(find.textContaining('No se cargaron las tarifas'), findsOneWidget);
    expect(find.text('Faltan cargar las tarifas'), findsOneWidget);
    expect(find.text('Despachar 1 guía'), findsNothing);
    servidor.fletes = _fletes();
    await tocar(tester, find.text('Reintentar'));
    expect(find.text('Flete · Chiclayo → Lima'), findsOneWidget);
    expect(find.text('Despachar 1 guía'), findsOneWidget);
  });

  testWidgets('un transporte sin tarifas se despacha sin flete', (
    tester,
  ) async {
    fotos = 1;
    servidor.lecturas.add(_lectura('T001-1', bultos: 1, peso: 20));
    await abrir(tester);
    await abrirTraslado(tester);
    await nuevaHoja(tester);
    await tocar(tester, find.text('Galería · 0/50'));
    expect(find.textContaining('Flete'), findsNothing);
    await tocar(tester, find.text('Despachar 1 guía'));
    expect(servidor.despachos, hasLength(1));
  });

  testWidgets('de Lima no se reembarca: pregunta hasta dónde lo lleva', (
    tester,
  ) async {
    fotos = 2;
    servidor.fletes = _fletes(origen: 'Lima')
      ..['rutas'] = [
        for (final r in _fletes()['rutas'] as List)
          {...r as Map<String, dynamic>, 'origen': 'LIMA'},
      ];
    servidor.lecturas.addAll([
      _lectura('T001-1', bultos: 1, peso: 20, destino: 'Trujillo'),
      _lectura('T001-2', bultos: 1, peso: 10),
    ]);
    await abrir(tester);
    await abrirTraslado(tester);
    await nuevaHoja(tester);
    await tocar(tester, find.text('Galería · 0/50'));
    expect(find.text('Flete · Lima → Trujillo'), findsOneWidget);
    expect(
      find.text('CARGO DEMO no llega a Arequipa. ¿Hasta dónde lo lleva?'),
      findsOneWidget,
    );
    // Esa espera; la otra puede ir.
    expect(find.text('Despachar 1 guía'), findsOneWidget);
    expect(find.text('Falta elegir hasta dónde va 1 guía.'), findsOneWidget);
  });

  testWidgets('volumen: opcional; si la V no se lee bien, avisa', (
    tester,
  ) async {
    fotos = 3;
    servidor.lecturas.addAll([
      _lectura('T001-1', bultos: 1, peso: 2, volumen: 0.5),
      _lectura('T001-2', bultos: 1, peso: 3),
      _lectura('T001-3', bultos: 1, peso: 4, volumenDudoso: true),
    ]);
    await abrir(tester);
    await abrirTraslado(tester);
    await nuevaHoja(tester);
    await tocar(tester, find.text('Galería · 0/50'));
    expect(find.text('Lista para despachar'), findsNWidgets(2));
    expect(find.textContaining('Trae volumen (V)'), findsOneWidget);
    // Es opcional: no la frena.
    expect(find.text('Despachar 3 guías'), findsOneWidget);
    await tocar(tester, find.byIcon(Icons.zoom_in).first);
    await tester.enterText(campo('Vol. m³'), 'x');
    await tester.pump();
    await tocar(tester, find.text('Guardar'));
    expect(find.text('1 de 3'), findsOneWidget, reason: 'no es un número');
    await tester.enterText(campo('Vol. m³'), '1,2');
    await tester.pump();
    await tocar(tester, find.text('Guardar'));
    expect(find.text('Lista para despachar'), findsNWidgets(3));
    await tocar(tester, find.text('Despachar 3 guías'));
    final guias = (servidor.despachos.single['guias'] as List).cast<Map>();
    expect([for (final g in guias) g['volumen']], [0.5, null, 1.2]);
    expect(find.text('3 bultos · 9 kg · 1.7 m³'), findsOneWidget);
  });

  testWidgets(
    'borrosa, número dudoso y repetida: se repite la foto o se quita',
    (tester) async {
      fotos = 4;
      var n = 0;
      Nitidez.medir = (_) async => n++ == 0 ? 12 : 500;
      servidor.lecturas.addAll([
        _lectura(
          'T001-2',
          error: {
            'motivo': 'Lectura dudosa',
            'msg': 'Repite la foto.',
            'lecturas': ['T001-2', 'T001-7'],
          },
        ),
        _lectura('T001-3', bultos: 1, peso: 1),
        _lectura('T001-3', bultos: 1, peso: 1),
      ]);
      await abrir(tester);
      await abrirTraslado(tester);
      await nuevaHoja(tester);
      await tocar(tester, find.text('Galería · 0/50'));
      expect(find.text('Foto borrosa'), findsOneWidget);
      expect(find.text('Número dudoso'), findsOneWidget);
      expect(find.text('Una lectura dice T001-2 y la otra T001-7'), findsOne);
      expect(find.text('Está dos veces en esta lista.'), findsOneWidget);
      expect(find.text('Despachar 1 guía'), findsOneWidget);

      servidor.lecturas.add(_lectura('T001-9', bultos: 1, peso: 1));
      await tocar(tester, find.text('Repetir foto').first);
      await tocar(tester, disparador());
      expect(find.text('Foto borrosa'), findsNothing);
      expect(find.text('Despachar 2 guías'), findsOneWidget);
      await tocar(tester, find.text('Quitar'));
      await tocar(tester, find.text('Despachar 2 guías'));
      // Una ya se había escaneado: se guarda y se avisa.
      expect(find.text('Guía repetida'), findsOneWidget);
      await tocar(tester, find.text('Entendido'));
      // Queda la dudosa; al salir pregunta, y la hoja se abre igual.
      expect(find.text('Número dudoso'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tocar(tester, find.text('Salir'));
      expect(find.text('Van en esta hoja'), findsOneWidget);
    },
  );

  testWidgets('si falla la conexión no se culpa a la foto', (tester) async {
    fotos = 1;
    await abrir(tester);
    await abrirTraslado(tester);
    await nuevaHoja(tester);
    servidor.caida = true;
    await tocar(tester, find.text('Galería · 0/50'));
    expect(find.text('No se pudo leer'), findsOneWidget);
    expect(find.text('Repetir foto'), findsNothing);
    servidor.caida = false;
    servidor.lecturas.add(_lectura('T001-1', bultos: 1, peso: 1));
    await tocar(tester, find.text('Reintentar'));
    servidor.caida = true;
    await tocar(tester, find.text('Despachar 1 guía'));
    // Sigue ahí, con el mismo código: reintentar no la guarda dos veces.
    expect(find.text('T001-1'), findsOneWidget);
    servidor.caida = false;
    await tester.pump(const Duration(seconds: 5));
    await tocar(tester, find.text('Despachar 1 guía'));
    expect(find.text('Van en esta hoja'), findsOneWidget);
  });

  testWidgets('consolidado: un solo total, y todas las fotos bien', (
    tester,
  ) async {
    servidor.lecturas.addAll([
      _lectura('T001-5', bultos: 9, peso: 9),
      _lectura(
        'T001-6',
        ruc: '20999999999',
        error: {
          'motivo': 'Borrosa',
          'msg': 'El número no se ve claro.',
          'lecturas': <String>[],
        },
      ),
    ]);
    await abrir(tester);
    await abrirTraslado(tester);
    await nuevaHoja(tester, consolidado: true);
    await tocar(tester, find.text('Galería · 0/25'));
    await tester.enterText(campo('Bultos'), '5');
    await tester.enterText(campo('Peso kg'), '48');
    await tester.enterText(campo('Vol. m³'), '1.5');
    await tester.pump();
    await tocar(tester, find.text('Registrar consolidado'));
    expect(servidor.despachos, isEmpty);
    servidor.lecturas.add(_lectura('T001-6', ruc: '20999999999'));
    await tocar(tester, find.text('Repetir foto'));
    await tocar(tester, disparador());
    expect(find.textContaining('más de un RUC'), findsOneWidget);
    await tocar(tester, find.text('Registrar consolidado'));
    final d = servidor.despachos.single;
    expect(d['consolidado'], containsPair('peso', 48));
    expect(d['consolidado'], containsPair('volumen', 1.5));
    // El de cada guía no va: se escribe una sola vez.
    expect((d['guias'] as List).first, isNot(contains('peso')));
    expect(find.text('T001-5 - T001-6'), findsOneWidget);
    expect(find.text('5 bultos · 48 kg · 1.5 m³'), findsNWidgets(2));
  });

  testWidgets('imprimir y anular la hoja', (tester) async {
    final impresas = <String>[];
    HojaDespachoScreen.imprimir = (html) {
      impresas.add(html);
      return true;
    };
    servidor.lecturas.add(_lectura('T001-1', bultos: 1, peso: 1));
    await abrir(tester);
    await abrirTraslado(tester);
    await nuevaHoja(tester);
    await tocar(tester, find.text('Tomar foto'));
    await tocar(tester, disparador());
    await tocar(tester, find.text('Listo'));
    await tocar(tester, find.text('Despachar 1 guía'));
    await tocar(tester, find.text('Imprimir'));
    expect(impresas.single, contains('DESP-0001'));
    await tocar(tester, find.text('Anular hoja'));
    expect(find.textContaining('deja de figurar'), findsOneWidget);
    await tocar(tester, find.text('Anular hoja').last);
    expect(find.textContaining('Todavía no hay ninguna'), findsOneWidget);
  });

  testWidgets('sin conexión se puede reintentar', (tester) async {
    await abrir(tester);
    servidor.caida = true;
    await abrirTraslado(tester);
    servidor.caida = false;
    await tocar(tester, find.text('Reintentar'));
    expect(find.textContaining('Todavía no hay ninguna'), findsOneWidget);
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
    expect(find.text('Hojas de despacho'), findsOneWidget);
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
    final suelto = const FiltrosRastreo().buscar(const [], [
      d,
      d,
    ], llegoAlCliente: (_) => false);
    expect(suelto.single.despacho, d);
    expect(d.medidas, '2 bultos · 15 kg');
  });

  test('un consolidado en Rastrear: sin la hoja ni el peso del lote', () {
    final d = Despacho.fromJson({
      ..._traslado('T1', 'CARGO DEMO', {'bultos': 5, 'peso': 48}),
      'consolidado': 'CONS-0001',
      'guias_lote': 3,
      'hoja': 'DESP-0002',
      'numero_pedido': '188169878',
    });
    expect(d.medidas, 'CONS-0001: 5 bultos · 48 kg');
    final paso = pasosDeGuia(
      'T1',
      const [],
      [d],
      lugarEntrega: (_) => '',
      enAgencia: (_) => false,
    ).single;
    // Ni la hoja, ni el consolidado, ni lo que pesa todo el lote.
    expect(
      paso.datos.where((d) => d.$2.isNotEmpty).map((d) => d.$1),
      unorderedEquals(['Salió de', 'Transporte', 'Destino', 'Registrada en']),
    );
    // El pedido se busca con o sin los ceros con que está impreso.
    for (final buscado in ['188169878', '0188169878']) {
      final f = FiltrosRastreo(numeroPedido: buscado);
      expect(f.aplicarDespachos([d]), [d]);
    }
  });

  test('la hoja impresa: un consolidado en una fila y todo escapado', () {
    const fila = FilaHoja(
      codigo: 'CONS-0001',
      cliente: 'A & <B>',
      distrito: 'CAYMA',
      guias: ['T001-5', 'T001-6'],
      texto: 'T001-5 - 6',
      bultos: 5,
      peso: 48.5,
      volumen: 0.75,
    );
    final html = htmlDeHoja(
      HojaDespacho(
        id: 'x',
        codigo: 'DESP-0002',
        fecha: DateTime.utc(2026, 12, 25, 2, 30),
        dia: '2026-12-24',
        transporte: 'CARGO DEMO',
        almacen: 'Almacen Chiclayo',
        filas: [fila],
      ),
    );
    expect(html, contains('A &amp; &lt;B&gt;<small>CAYMA</small>'));
    expect(html, contains('T001-5 - 6'));
    expect(html, contains('Sucursal Chiclayo'));
    // En hora de Perú, aunque el equipo tenga otra.
    expect(html, contains('24/12/2026'));
    expect(html, contains('21:30'));
    expect(html, contains('TOTAL · 2 guías'));
    expect(html, contains('48.50'));
    expect(html, contains('>M3</th>'));
    expect('<td class="n">0.75</td>'.allMatches(html), hasLength(2));
    // El código del consolidado se queda en la app.
    expect(html, isNot(contains('CONS')));
    expect('<td class="n">25</td>'.allMatches(html), hasLength(1));
  });

  test('nitidez: lisa no pasa, con bordes sí', () {
    Uint8List imagen(int Function(int x, int y) gris) => Uint8List.fromList([
      for (var y = 0; y < 20; y++)
        for (var x = 0; x < 20; x++) ...[
          for (var c = 0; c < 3; c++) gris(x, y),
          255,
        ],
    ]);
    expect(Nitidez.varianza(imagen((x, _) => x * 5), 20, 20), lessThan(1));
    expect(
      Nitidez.varianza(imagen((x, y) => (x + y).isEven ? 255 : 0), 20, 20),
      greaterThan(Nitidez.minima),
    );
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
