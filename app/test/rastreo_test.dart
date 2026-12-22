import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ipesa_guias/models/estado_guia.dart';
import 'package:ipesa_guias/models/filtros_rastreo.dart';
import 'package:ipesa_guias/models/guia.dart';
import 'package:ipesa_guias/models/rol_usuario.dart';
import 'package:ipesa_guias/screens/comercial/rastreo_screen.dart';
import 'package:ipesa_guias/services/guias_api.dart';
import 'package:ipesa_guias/state/app_state.dart';
import 'package:ipesa_guias/widgets/escena_ruta.dart';
import 'package:ipesa_guias/widgets/ventana_busqueda.dart';

Map<String, dynamic> _guia(
  String numero,
  String estado,
  String cliente, {
  required DateTime salida,
  DateTime? cierre,
  String pedido = '',
  String entrega = '',
}) => {
  'numero_guia': numero,
  'estado': estado,
  'tipo_entrega': 'cliente_final',
  'origen': 'Almacén Callao',
  'destino': 'Av. Principal 123',
  'transportista': 'Juan Pérez',
  'destinatario': cliente,
  'fecha_creacion': salida.toUtc().toIso8601String(),
  'fecha_actualizacion': (cierre ?? salida).toUtc().toIso8601String(),
  'fecha_cierre': cierre?.toUtc().toIso8601String() ?? '',
  'numero_pedido': pedido,
  'numero_entrega': entrega,
  'corregido_por_admin': false,
};

final _datos = [
  _guia(
    'T028-130133',
    'entregado',
    'Genus SVC S.A.C.',
    salida: DateTime(2026, 9, 1, 9),
    cierre: DateTime(2026, 9, 3, 15),
    pedido: '0188169522',
    entrega: '0080209465',
  ),
  _guia(
    'T033-3455',
    'en_ruta',
    'Shougang Hierro Perú S.A.A.',
    salida: DateTime(2026, 9, 3, 8),
    pedido: '0188170001',
    entrega: '0080210000',
  ),
  _guia(
    'T041-2210',
    'en_proceso_trasbordo',
    'Ferretería Industrial Sur',
    salida: DateTime(2026, 9, 10, 11),
  ),
];

List<Guia> get _guias => [for (final j in _datos) Guia.fromJson(j)];

List<String> _numeros(List<Guia> guias) => [
  for (final g in guias) g.numeroGuia,
];

/// Las mismas guías, pero creadas hoy (la búsqueda empieza en "hoy").
List<Map<String, dynamic>> get _datosDeHoy {
  final hoy = DateUtils.dateOnly(DateTime.now());
  return [
    for (final (i, j) in _datos.indexed)
      {
        ...j,
        'fecha_creacion': hoy
            .add(Duration(hours: 1, minutes: i))
            .toUtc()
            .toIso8601String(),
      },
  ];
}

/// Abre los filtros con el botón del embudo.
Future<void> _abrirFiltros(WidgetTester tester) async {
  await tester.tap(find.text('Filtrar guías'));
  await tester.pumpAndSettle();
}

Future<void> _abrirRastreo(
  WidgetTester tester, {
  List<Map<String, dynamic>>? datos,
  List<Map<String, dynamic>> despachos = const [],
}) async {
  final client = MockClient(
    (request) async => request.url.path.endsWith('/sucursales')
        ? http.Response('[]', 200)
        : request.url.path.endsWith('/despachos')
        ? http.Response(jsonEncode(despachos), 200)
        : http.Response(jsonEncode(datos ?? _datosDeHoy), 200),
  );
  final appState = AppState(api: GuiasApi(client: client));
  await appState.cargarGuias();
  await tester.pumpWidget(
    ChangeNotifierProvider.value(
      value: appState,
      child: const MaterialApp(home: RastreoScreen()),
    ),
  );
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('FiltrosRastreo', () {
    test('sin filtros devuelve todas, de la más reciente a la más antigua', () {
      expect(_numeros(const FiltrosRastreo().aplicar(_guias)), [
        'T041-2210',
        'T033-3455',
        'T028-130133',
      ]);
    });

    test('filtra por número de guía, cliente, entrega y pedido', () {
      expect(
        _numeros(const FiltrosRastreo(numeroGuia: '3455').aplicar(_guias)),
        ['T033-3455'],
      );
      expect(_numeros(const FiltrosRastreo(cliente: 'genus').aplicar(_guias)), [
        'T028-130133',
      ]);
      expect(
        _numeros(
          const FiltrosRastreo(numeroEntrega: '0080210000').aplicar(_guias),
        ),
        ['T033-3455'],
      );
      expect(
        _numeros(const FiltrosRastreo(numeroPedido: '8169522').aplicar(_guias)),
        ['T028-130133'],
      );
    });

    test('filtra por rango de fecha de salida (días completos)', () {
      final filtros = FiltrosRastreo(
        desde: DateTime(2026, 9, 1),
        hasta: DateTime(2026, 9, 3),
      );
      expect(_numeros(filtros.aplicar(_guias)), ['T033-3455', 'T028-130133']);
    });

    test('por fecha de entrega solo cuenta guías ya entregadas', () {
      final filtros = FiltrosRastreo(
        campoFecha: CampoFecha.entrega,
        desde: DateTime(2026, 9, 3),
        hasta: DateTime(2026, 9, 3),
      );
      expect(_numeros(filtros.aplicar(_guias)), ['T028-130133']);
    });

    test('filtra por estado agrupado', () {
      expect(
        _numeros(
          const FiltrosRastreo(grupo: GrupoEstado.trasbordo).aplicar(_guias),
        ),
        ['T041-2210'],
      );
    });
  });

  test('el login reconoce el rol comercial', () {
    expect(rolUsuarioDesdeApi('comercial'), RolUsuario.comercial);
  });

  testWidgets('Una sola coincidencia abre la guía de frente, con su sello', (
    tester,
  ) async {
    await _abrirRastreo(tester);

    expect(find.text('¿Dónde está tu guía?'), findsOneWidget);
    expect(find.byType(EscenaRuta), findsOneWidget);
    await _abrirFiltros(tester);

    await tester.enterText(
      find.widgetWithText(TextField, 'Cliente'),
      'shougang',
    );
    await tester.pump();
    await tester.ensureVisible(find.text('Buscar'));
    await tester.tap(find.text('Buscar'));
    await tester.pumpAndSettle();

    // Sin lista de resultados: directo a la guía.
    expect(find.text('Resultados'), findsNothing);
    expect(find.text('Guía de remisión'), findsOneWidget);
    expect(find.text('T033-3455'), findsOneWidget);
    expect(find.text('0188170001'), findsOneWidget);
    expect(find.text('EN RUTA'), findsOneWidget);
    // El camión sigue abajo.
    expect(find.byType(EscenaRuta), findsOneWidget);
    // En ruta no hay foto que ver todavía.
    expect(find.byTooltip('Ver foto'), findsNothing);
    expect(find.text('Ubicación'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byTooltip('Nueva búsqueda'));
    await tester.pumpAndSettle();
    expect(find.text('¿Dónde está tu guía?'), findsOneWidget);
  });

  testWidgets('Al abrir la guía se ven los pasos y la foto queda lista', (
    tester,
  ) async {
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
    );
    var fotosPedidas = 0;
    final datos = [
      for (final j in _datosDeHoy)
        if (j['numero_guia'] == 'T028-130133')
          {...j, 'foto_entrega_url': 'drive:abc'}
        else
          j,
    ];
    final client = MockClient((request) async {
      final ruta = request.url.path;
      if (ruta.endsWith('/foto')) {
        fotosPedidas++;
        return http.Response.bytes(
          png,
          200,
          headers: {'content-type': 'image/png'},
        );
      }
      if (ruta.endsWith('/fotos/estado')) {
        return http.Response(jsonEncode({'configurado': true}), 200);
      }
      if (ruta.endsWith('/sucursales')) return http.Response('[]', 200);
      if (ruta.endsWith('/despachos')) return http.Response('[]', 200);
      return http.Response(jsonEncode(datos), 200);
    });
    final appState = AppState(api: GuiasApi(client: client));
    await appState.cargarGuias();
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: appState,
        child: const MaterialApp(home: RastreoScreen()),
      ),
    );

    await _abrirFiltros(tester);
    await tester.enterText(find.widgetWithText(TextField, 'Cliente'), 'genus');
    await tester.pump();
    await tester.ensureVisible(find.text('Buscar'));
    await tester.tap(find.text('Buscar'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(VentanaBusqueda), findsOneWidget);
    expect(find.text('Estamos buscando tu solicitud'), findsOneWidget);
    expect(find.text('Despachos IPESA'), findsOneWidget);
    // Sin el subrayado amarillo de Flutter (texto fuera de un Material).
    final estilo = DefaultTextStyle.of(
      tester.element(find.text('Esto toma solo unos segundos')),
    ).style;
    expect(estilo.decoration, isNot(TextDecoration.underline));

    await tester.pumpAndSettle();
    expect(find.text('Guía de remisión'), findsOneWidget);
    expect(find.text('Estamos buscando tu solicitud'), findsNothing);
    // La foto se pidió al buscar...
    expect(fotosPedidas, 1);

    // ...y al verla no se vuelve a pedir.
    await tester.ensureVisible(find.byTooltip('Ver foto'));
    await tester.tap(find.byTooltip('Ver foto'));
    await tester.pumpAndSettle();
    expect(find.text('Foto de la entrega'), findsOneWidget);
    expect(fotosPedidas, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Una guía que solo está en Despachos Ate también aparece', (
    tester,
  ) async {
    final hoy = DateUtils.dateOnly(DateTime.now());
    await _abrirRastreo(
      tester,
      despachos: [
        {
          'numero_guia': 'T001-95643',
          'cliente': 'Minera Arequipa S.A.',
          'fecha': hoy.add(const Duration(hours: 12)).toUtc().toIso8601String(),
          'numero_pedido': '4900109327',
          'numero_entrega': '81115782',
          'sucursal': 'CERRO COLORADO - AREQUIPA - AREQUIPA',
          'transporte': 'Amazon',
        },
      ],
    );
    await _abrirFiltros(tester);

    await tester.enterText(
      find.widgetWithText(TextField, 'N° pedido'),
      '4900109327',
    );
    await tester.pump();
    await tester.ensureVisible(find.text('Buscar'));
    await tester.tap(find.text('Buscar'));
    await tester.pumpAndSettle();

    // Una sola: se abre de frente, como las demás, con el sello DESPACHADO
    // y sin foto ni ubicación.
    expect(find.text('Guía de remisión'), findsOneWidget);
    expect(find.text('T001-95643'), findsOneWidget);
    expect(find.text('Minera Arequipa S.A.'), findsOneWidget);
    expect(find.text('4900109327'), findsOneWidget);
    expect(find.text('81115782'), findsOneWidget);
    expect(find.text('DESPACHADO'), findsOneWidget);
    expect(find.text('Almacen Ate'), findsOneWidget);
    expect(find.text('CERRO COLORADO - AREQUIPA - AREQUIPA'), findsOneWidget);
    expect(find.text('Amazon'), findsOneWidget);
    expect(find.byTooltip('Ver foto'), findsNothing);
    expect(find.text('Ubicación'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Guías de la app y de Despachos Ate juntas: la lista', (
    tester,
  ) async {
    final hoy = DateUtils.dateOnly(DateTime.now());
    await _abrirRastreo(
      tester,
      despachos: [
        {
          'numero_guia': 'T033-9999',
          'cliente': 'Otro cliente',
          'fecha': hoy.add(const Duration(hours: 12)).toUtc().toIso8601String(),
          'numero_pedido': '',
          'numero_entrega': '',
        },
      ],
    );
    await _abrirFiltros(tester);
    await tester.enterText(
      find.widgetWithText(TextField, 'N° de guía'),
      'T033',
    );
    await tester.pump();
    await tester.ensureVisible(find.text('Buscar'));
    await tester.tap(find.text('Buscar'));
    await tester.pumpAndSettle();

    expect(find.text('2 guías'), findsOneWidget);
    // Sin resumen por estado arriba de la lista.
    expect(find.text('1 despachada'), findsNothing);
    expect(find.text('Despachado'), findsOneWidget);
    await tester.tap(find.text('T033-9999'));
    await tester.pumpAndSettle();
    expect(find.text('DESPACHADO'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Las de Santa Clara dicen "Despacho Santa Clara"', (
    tester,
  ) async {
    final hoy = DateUtils.dateOnly(DateTime.now());
    String a(int h) => hoy.add(Duration(hours: h)).toUtc().toIso8601String();
    await _abrirRastreo(
      tester,
      despachos: [
        {
          'numero_guia': 'T044-1',
          'cliente': 'Cliente SC',
          'fecha': a(12),
          'numero_pedido': '',
          'numero_entrega': '',
          'transporte': 'Natale',
          'origen': 'santa_clara',
        },
        {
          'numero_guia': 'T044-2',
          'cliente': 'Cliente Ate',
          'fecha': a(11),
          'numero_pedido': '',
          'numero_entrega': '',
        },
      ],
    );
    await _abrirFiltros(tester);
    await tester.enterText(
      find.widgetWithText(TextField, 'N° de guía'),
      'T044',
    );
    await tester.pump();
    await tester.ensureVisible(find.text('Buscar'));
    await tester.tap(find.text('Buscar'));
    await tester.pumpAndSettle();

    expect(find.text('Despacho Santa Clara'), findsOneWidget);
    expect(find.text('Despachado'), findsOneWidget);
    final hora = DateFormat('HH:mm').format(hoy.add(const Duration(hours: 12)));
    expect(
      find.textContaining('Salió $hora de Almacen Santa Clara'),
      findsOneWidget,
    );
    await tester.tap(find.text('T044-1'));
    await tester.pumpAndSettle();
    expect(find.text('Almacen Santa Clara'), findsOneWidget);
    expect(
      find.textContaining('Registrada en Despacho Santa Clara'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Una guía entregada lleva el sello ENTREGADO y su foto', (
    tester,
  ) async {
    await _abrirRastreo(tester);
    await _abrirFiltros(tester);

    await tester.enterText(
      find.widgetWithText(TextField, 'N° de guía'),
      '130133',
    );
    await tester.pump();
    await tester.ensureVisible(find.text('Buscar'));
    await tester.tap(find.text('Buscar'));
    await tester.pumpAndSettle();

    expect(find.text('ENTREGADO'), findsOneWidget);
    // La foto va en la línea de tiempo, no junto al sello.
    expect(find.text('Entregada'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('La misma guía rechazada y luego entregada: cada tarjeta abre '
      'su propia tarea', (tester) async {
    final hoy = DateUtils.dateOnly(DateTime.now());
    await _abrirRastreo(
      tester,
      datos: [
        _guia(
          'T001-95221',
          'entregado',
          'ALTAVISTA INVERSIONES GLOBALES',
          salida: hoy.add(const Duration(hours: 2)),
          cierre: hoy.add(const Duration(hours: 3)),
        ),
        {
          ..._guia(
            'T001-95221',
            'rechazado',
            'ALTAVISTA INVERSIONES GLOBALES',
            salida: hoy.add(const Duration(hours: 1)),
          ),
          'motivo_rechazo': 'Cliente cerrado',
        },
      ],
    );
    await _abrirFiltros(tester);

    await tester.enterText(
      find.widgetWithText(TextField, 'N° de guía'),
      '95221',
    );
    await tester.pump();
    await tester.ensureVisible(find.text('Buscar'));
    await tester.tap(find.text('Buscar'));
    await tester.pumpAndSettle();
    expect(find.text('2 guías'), findsOneWidget);

    await tester.tap(find.text('Rechazada'));
    await tester.pumpAndSettle();
    expect(find.text('RECHAZADA'), findsOneWidget);
    expect(find.text('Motivo: Cliente cerrado'), findsOneWidget);
    expect(find.text('ENTREGADO'), findsNothing);
    expect(find.byTooltip('Ver foto'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Si nada coincide lo avisa sin salir de la búsqueda', (
    tester,
  ) async {
    await _abrirRastreo(tester);
    await _abrirFiltros(tester);

    await tester.enterText(
      find.widgetWithText(TextField, 'N° de guía'),
      'ZZZ-999',
    );
    await tester.pump();
    await tester.ensureVisible(find.text('Buscar'));
    await tester.tap(find.text('Buscar'));
    await tester.pumpAndSettle();

    expect(
      find.textContaining(
        'No encontramos ninguna guía de los últimos 10 días con esos datos',
      ),
      findsOneWidget,
    );
    expect(find.text('Guía de remisión'), findsNothing);
  });

  testWidgets('Sin datos no busca; varias guías se listan', (tester) async {
    await _abrirRastreo(tester);
    await _abrirFiltros(tester);

    expect(find.text('Ver todas las guías'), findsNothing);
    await tester.ensureVisible(find.text('Buscar'));
    await tester.tap(find.text('Buscar'));
    await tester.pumpAndSettle();
    expect(find.text('Escribe al menos un dato para buscar.'), findsOneWidget);
    expect(find.text('Resultados'), findsNothing);

    await tester.enterText(find.widgetWithText(TextField, 'N° pedido'), '0188');
    await tester.pump();
    await tester.ensureVisible(find.text('Buscar'));
    await tester.tap(find.text('Buscar'));
    await tester.pumpAndSettle();

    expect(find.text('2 guías'), findsOneWidget);
    // Sin chips ni resumen por estado: solo cuántas se encontraron.
    expect(find.byType(ChoiceChip), findsNothing);
    expect(find.text('1 en ruta'), findsNothing);
    expect(find.text('1 entregada'), findsNothing);
    expect(find.text('T028-130133'), findsOneWidget);
    expect(find.text('T033-3455'), findsOneWidget);
    // Con varias, la ventana de los pasos no sale al buscar...
    expect(find.byType(VentanaBusqueda), findsNothing);

    // ...sino al abrir una.
    await tester.tap(find.text('T033-3455'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(VentanaBusqueda), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('Guía de remisión'), findsOneWidget);
    expect(find.byType(VentanaBusqueda), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('El teclado no le quita el foco al campo de búsqueda', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await _abrirRastreo(tester);
    await _abrirFiltros(tester);

    await tester.tap(find.widgetWithText(TextField, 'N° de guía'));
    await tester.pump();
    tester.view.viewInsets = const FakeViewPadding(bottom: 320);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();

    final campo = tester.widget<EditableText>(
      find.descendant(
        of: find.widgetWithText(TextField, 'N° de guía'),
        matching: find.byType(EditableText),
      ),
    );
    expect(campo.focusNode.hasFocus, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('En pantalla ancha agrupa por día, con el día a la izquierda', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await _abrirRastreo(tester);
    await _abrirFiltros(tester);
    expect(tester.takeException(), isNull);

    await tester.enterText(find.widgetWithText(TextField, 'N° de guía'), 'T');
    await tester.pump();
    await tester.ensureVisible(find.text('Buscar'));
    await tester.tap(find.text('Buscar'));
    await tester.pumpAndSettle();

    // Las tres guías son de hoy: un solo día con sus 3 guías.
    expect(find.textContaining('Hoy '), findsOneWidget);
    expect(find.text('3 guías'), findsOneWidget);
    expect(find.textContaining('Pedido 0188170001'), findsOneWidget);
    // El estado va como texto, sin fondo ni ícono.
    expect(find.text('En ruta'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  // La fuente de los tests es más grande que la real (en el navegador entra
  // hasta en 360×640); por eso se prueba con celulares medianos.
  for (final tamano in const [Size(390, 780), Size(412, 820)]) {
    testWidgets('En un celular de $tamano todo entra sin deslizar', (
      tester,
    ) async {
      tester.view.physicalSize = tamano;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await _abrirRastreo(tester);

      final vertical = tester
          .stateList<ScrollableState>(find.byType(Scrollable))
          .where((s) => s.position.axis == Axis.vertical);
      for (final s in vertical) {
        expect(s.position.maxScrollExtent, 0);
      }
      expect(find.byType(EscenaRuta), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('La vista del comercial entra en un celular sin desbordes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await _abrirRastreo(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Busca en los últimos 10 días, salvo que se cambie', (
    tester,
  ) async {
    // Guías de hace semanas: en los últimos 10 días no aparecen.
    await _abrirRastreo(tester, datos: _datos);
    await _abrirFiltros(tester);

    // Desde hace 9 días hasta hoy.
    final ahora = DateTime.now();
    final formato = DateFormat('dd/MM/yyyy');
    expect(find.text('Desde'), findsOneWidget);
    expect(find.text('Hasta'), findsOneWidget);
    expect(
      find.text(formato.format(ahora.subtract(const Duration(days: 9)))),
      findsOneWidget,
    );
    expect(find.text(formato.format(ahora)), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'N° de guía'),
      'T033-3455',
    );
    await tester.pump();
    await tester.ensureVisible(find.text('Buscar'));
    await tester.tap(find.text('Buscar'));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('No encontramos ninguna guía de los últimos 10 días'),
      findsOneWidget,
    );
    expect(find.text('Guía de remisión'), findsNothing);
  });

  testWidgets('Al comercial el servidor le manda solo las guías del rango', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'sesion_nombre': 'Lucía Ramos',
      'sesion_rol': 'comercial',
    });
    final consultas = <Map<String, String>>[];
    final client = MockClient((request) async {
      if (request.url.path.endsWith('/sucursales')) {
        return http.Response('[]', 200);
      }
      consultas.add(request.url.queryParameters);
      return http.Response(jsonEncode(_datosDeHoy), 200);
    });
    final appState = AppState(api: GuiasApi(client: client));
    await appState.restaurarSesion();

    final hoy = DateUtils.dateOnly(DateTime.now());
    // Por defecto, los últimos 10 días (hoy incluido).
    expect(
      consultas.single['desde'],
      hoy.subtract(const Duration(days: 9)).toUtc().toIso8601String(),
    );
    expect(
      consultas.single['hasta'],
      hoy.add(const Duration(days: 1)).toUtc().toIso8601String(),
    );

    // Otro rango: se vuelve a pedir; el mismo rango, no.
    final ayer = hoy.subtract(const Duration(days: 1));
    await appState.asegurarRangoTareas(ayer, ayer);
    expect(consultas, hasLength(2));
    expect(consultas.last['desde'], ayer.toUtc().toIso8601String());
    await appState.asegurarRangoTareas(ayer, ayer);
    expect(consultas, hasLength(2));
  });

  testWidgets('El administrador que rastrea fechas antiguas las trae del '
      'servidor', (tester) async {
    SharedPreferences.setMockInitialValues({
      'sesion_nombre': 'Administrador',
      'sesion_rol': 'administrador',
    });
    final hoy = DateUtils.dateOnly(DateTime.now());
    final antigua = hoy.subtract(const Duration(days: 36));
    final consultas = <Map<String, String>>[];
    final client = MockClient((request) async {
      if (request.url.path.endsWith('/sucursales')) {
        return http.Response('[]', 200);
      }
      consultas.add(request.url.queryParameters);
      // Solo la consulta del rango antiguo trae la guía de hace 36 días.
      final viejas = request.url.queryParameters.containsKey('desde');
      return http.Response(
        jsonEncode([
          if (viejas)
            _guia(
              'T028-132956',
              'entregado',
              'MAPFRE PERU',
              salida: antigua.add(const Duration(hours: 10)),
              cierre: antigua.add(const Duration(hours: 12)),
            ),
        ]),
        200,
      );
    });
    final appState = AppState(api: GuiasApi(client: client));
    await appState.restaurarSesion();
    expect(appState.todasLasGuias, isEmpty);

    await appState.asegurarRangoTareas(
      hoy.subtract(const Duration(days: 40)),
      hoy,
    );
    expect(
      consultas.last['desde'],
      hoy.subtract(const Duration(days: 40)).toUtc().toIso8601String(),
    );
    final filtros = FiltrosRastreo(
      numeroGuia: 'T028-132956',
      desde: hoy.subtract(const Duration(days: 40)),
      hasta: hoy,
    );
    expect(_numeros(filtros.aplicar(appState.todasLasGuias)), ['T028-132956']);
  });
}
