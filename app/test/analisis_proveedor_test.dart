import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'package:ipesa_guias/models/despacho.dart';
import 'package:ipesa_guias/screens/admin/dashboard.dart';
import 'package:ipesa_guias/screens/admin/transportistas.dart';
import 'package:ipesa_guias/screens/comercial/rastreo_detalle_screen.dart';
import 'package:ipesa_guias/services/guias_api.dart';
import 'package:ipesa_guias/state/app_state.dart';

Map<String, dynamic> _traslado(
  String guia,
  DateTime fecha, {
  String transporte = 'Cargo Demo',
  String almacen = 'Almacen Chiclayo',
  String consolidado = '',
  String destino = 'AV. UNO 1 - CAYMA - AREQUIPA - AREQUIPA',
  String hasta = '',
  int? bultos = 2,
  double? peso = 10,
  double? flete = 20,
  String entrega = '',
}) => {
  'numero_guia': guia,
  'cliente': 'Cliente Demo SAC',
  'fecha': fecha.toUtc().toIso8601String(),
  'numero_entrega': entrega,
  'transporte': transporte,
  'origen': 'traslado',
  'bultos': bultos,
  'peso': peso,
  'volumen': null,
  'flete_desde': 'Chiclayo',
  'flete_hasta': hasta,
  'flete': flete,
  'destino': destino,
  'almacen': almacen,
  'consolidado': consolidado,
  'hoja': 'DESP-0001',
};

final _dia = DateTime(2026, 9, 9);
DateTime _a(int hora, [int minuto = 0]) => DateTime(2026, 9, 9, hora, minuto);

final _datos = [
  _traslado('T001-1', _a(9), hasta: 'LIMA', entrega: '0080236321'),
  // Un consolidado de dos: 5 bultos, 48 kg y S/ 90 entre las dos.
  for (final (i, n) in ['T001-2', 'T001-3'].indexed)
    _traslado(
      n,
      _a(10, i),
      transporte: 'CARGO DEMO',
      consolidado: 'CONS-0001',
      bultos: 5,
      peso: 48,
      flete: 90,
    ),
  _traslado(
    'T001-4',
    _a(11),
    transporte: 'Otro Demo',
    almacen: 'Almacen Piura',
    flete: null,
  ),
  // El día anterior: solo para comparar.
  _traslado('T001-5', DateTime(2026, 9, 8, 10)),
];

AnalisisProveedor _calcular({
  FiltrosProveedor filtros = const FiltrosProveedor(),
  OrdenProveedor orden = OrdenProveedor.guias,
}) => AnalisisProveedor.calcular(
  [for (final j in _datos) Despacho.fromJson(j)],
  PeriodoResumen.fechas(_dia, _dia),
  ahora: DateTime(2026, 9, 20, 12),
  filtros: filtros,
  orden: orden,
);

void main() {
  test('Un consolidado cuenta sus guías, pero su peso y su flete una vez', () {
    final a = _calcular();
    expect(a.total.guias, 4);
    expect(a.total.envios, hasLength(3));
    expect(a.total.consolidados, 1);
    expect(a.total.bultos, 9);
    expect(a.total.peso, 68);
    expect(a.total.flete, 110);
    expect(a.anterior.guias, 1);
  });

  test('El flete por kilo no mezcla los envíos sin flete', () {
    final a = _calcular();
    expect(a.total.sinFlete, 1);
    // (20 + 90) / (10 + 48): los 10 kg sin flete no entran.
    expect(a.total.fletePorKg, closeTo(110 / 58, 1e-9));
  });

  test('Junta el mismo proveedor escrito distinto y ordena', () {
    final a = _calcular();
    expect(a.proveedores.map((p) => (p.nombre, p.guias)), [
      ('CARGO DEMO', 3),
      ('Otro Demo', 1),
    ]);
    expect(
      _calcular(orden: OrdenProveedor.nombre).proveedores.last.nombre,
      'Otro Demo',
    );
  });

  test('El destino es hasta dónde lo lleva; si no se sabe, la ciudad', () {
    expect(_calcular().destinos.map((d) => (d.nombre, d.guias)), [
      ('Arequipa', 3),
      ('Lima', 1),
    ]);
  });

  test('Filtra por proveedor, usuario y destino', () {
    int guias(FiltrosProveedor f) => _calcular(filtros: f).total.guias;
    expect(guias(const FiltrosProveedor(proveedores: {'cargo demo'})), 3);
    expect(guias(const FiltrosProveedor(usuarios: {'Almacen Piura'})), 1);
    expect(guias(const FiltrosProveedor(destinos: {'Lima'})), 1);
    // Las opciones no dependen del filtro.
    expect(
      _calcular(filtros: const FiltrosProveedor(destinos: {'Lima'}))
          .opcionesDestino,
      ['Arequipa', 'Lima'],
    );
  });

  test('Los gráficos: por hora y con el color fijo de cada proveedor', () {
    final a = _calcular();
    expect(
      [
        for (final (hora, s) in a.serie)
          if (s.guias > 0) (hora, s.guias, s.flete),
      ],
      [('9 h', 1, 20.0), ('10 h', 2, 90.0), ('11 h', 1, 0.0)],
    );
    // Los colores salen de todo el periodo: filtrar no los cambia.
    expect(a.principales, ['cargo demo', 'otro demo']);
    expect(
      _calcular(filtros: const FiltrosProveedor(proveedores: {'Otro Demo'}))
          .principales,
      a.principales,
    );
  });

  test('El Excel lleva una fila por guía y cada columna suma bien', () {
    final bytes = hojaProveedor(_calcular());
    final texto = String.fromCharCodes(
      bytes.buffer.asUint16List(bytes.offsetInBytes + 2),
    );
    final [titulos, ...filas] = [
      for (final f in texto.split('\r\n')) f.split('\t'),
    ];
    expect(filas, hasLength(4));
    expect(filas.every((f) => f.length == titulos.length), isTrue);
    double suma(String columna) => filas.fold(
      0,
      (s, f) => s + (double.tryParse(f[titulos.indexOf(columna)]) ?? 0),
    );
    expect(suma('Bultos'), 9);
    expect(suma('Peso (kg)'), 68);
    expect(suma('Flete (S/)'), 110);
    // La entrega conserva sus ceros de adelante.
    expect(filas.last[titulos.indexOf('Entrega')], '="0080236321"');
  });

  for (final (pantalla, ancho) in [
    ('computadora', 1400.0),
    ('celular', 400.0),
  ]) {
    testWidgets('Desde Dashboard se abre el análisis por proveedor '
        '($pantalla)', (tester) async {
      var falla = true;
      final client = MockClient((request) async {
        if (!request.url.path.endsWith('/traslados')) {
          return http.Response('[]', 200);
        }
        if (falla) return http.Response('{"error":"Sin conexión"}', 503);
        return http.Response.bytes(
          utf8.encode(
            jsonEncode([
              _traslado('T001-1', DateTime.now()),
              _traslado('T001-2', DateTime.now(), flete: null),
            ]),
          ),
          200,
        );
      });
      tester.view.physicalSize = Size(ancho, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final appState = AppState(api: GuiasApi(client: client));
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: appState,
          child: const MaterialApp(home: Scaffold(body: PestanaDashboard())),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Análisis por proveedor'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Análisis por proveedor'));
      await tester.pumpAndSettle();

      // Si no se pudo leer, no se muestran ceros: se puede reintentar.
      expect(find.textContaining('No se pudo cargar'), findsOneWidget);
      expect(find.text('Flete total'), findsNothing);
      falla = false;
      await tester.tap(find.text('Reintentar'));
      await tester.pumpAndSettle();
      expect(find.text('Todos los proveedores'), findsOneWidget);
      expect(find.text('1 envío sin flete'), findsOneWidget);
      expect(find.text('Exportar a Excel'), findsOneWidget);
      expect(find.text('Usuario: '), findsOneWidget);

      // Los gráficos cambian de medida.
      expect(find.text('Guías por hora'), findsOneWidget);
      await tester.ensureVisible(find.text('Peso').last);
      await tester.tap(find.text('Peso').last);
      await tester.pumpAndSettle();
      expect(find.text('Peso por hora'), findsOneWidget);
      expect(find.text('Peso por proveedor'), findsOneWidget);

      // Tocar un usuario abre sus guías, y una guía su línea de tiempo.
      await tester.scrollUntilVisible(
        find.text('Almacen Chiclayo'),
        200,
        scrollable: find
            .byWidgetPredicate(
              (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
            )
            .first,
      );
      await tester.tap(find.text('Almacen Chiclayo'));
      await tester.pumpAndSettle();
      expect(find.text('T001-2'), findsOneWidget);
      expect(find.text('Sin flete'), findsOneWidget);
      await tester.tap(find.text('T001-1'));
      await tester.pumpAndSettle();
      expect(find.byType(RastreoDetalleScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
