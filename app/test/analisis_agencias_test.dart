import 'dart:convert';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ipesa_guias/models/guia.dart';
import 'package:ipesa_guias/screens/admin/dashboard.dart';
import 'package:ipesa_guias/screens/admin/transportistas.dart';
import 'package:ipesa_guias/services/guias_api.dart';
import 'package:ipesa_guias/state/app_state.dart';

final _ahora = DateTime.now();
final _hoy = DateTime(_ahora.year, _ahora.month, _ahora.day);
final _soloHoy = PeriodoResumen.fechas(_hoy, _hoy);

Map<String, dynamic> _envio(
  String numero, {
  String cliente = 'CALIZA S.A.C.',
  String transportista = 'Oscar Aspur',
  String origen = 'Almacen Ate',
  String agencia = 'SHALOM EMPRESARIAL S.A.C.',
  String comprobante = '',
  Object? monto,
  int dias = 0,
  String tipo = 'agencia',
  bool conComprobante = true,
  String paga = '',
}) {
  final fecha = _hoy
      .add(const Duration(hours: 10))
      .subtract(Duration(days: dias))
      .toUtc()
      .toIso8601String();
  return {
    'numero_guia': numero,
    'estado': 'finalizado',
    'tipo_entrega': tipo,
    'origen': origen,
    'destino': 'Agencia',
    'transportista': transportista,
    'destinatario': cliente,
    'fecha_creacion': fecha,
    'fecha_actualizacion': fecha,
    'fecha_cierre': fecha,
    'corregido_por_admin': false,
    'agencia_paga': paga,
    if (conComprobante) ...{
      'agencia_razon_social': agencia,
      'agencia_comprobante': comprobante,
      'agencia_monto': monto,
    },
  };
}

List<Guia> _guias(List<Map<String, dynamic>> json) => [
  for (final j in json) Guia.fromJson(j),
];

final _datos = [
  // Un comprobante para dos guías de clientes distintos.
  _envio('T1', comprobante: 'B001-1', monto: 50),
  _envio('T2', cliente: 'UNIMAQ S.A.', comprobante: 'B001-1', monto: 50),
  _envio('T3', comprobante: 'B001-2', monto: 30),
  _envio(
    'T4',
    agencia: 'TRANSAMAZONICA CARGO',
    comprobante: 'F002-9',
    monto: 10,
    transportista: 'Jaime Bravo',
    origen: 'Av. Lima 123',
  ),
  // Marcada como agencia, sin comprobante leído.
  _envio('T5', conComprobante: false),
  // No es de agencia: cuenta solo en el total del periodo.
  _envio('T6', tipo: 'cliente_final', conComprobante: false),
  // Ayer: el periodo anterior.
  _envio('T7', comprobante: 'B001-0', monto: 40, dias: 1),
];

AnalisisAgencias _calcular(
  List<Map<String, dynamic>> json, {
  FiltrosAgencias filtros = const FiltrosAgencias(),
}) => AnalisisAgencias.calcular(
  _guias(json),
  _soloHoy,
  ahora: _ahora,
  filtros: filtros,
  sucursales: const ['Almacen Ate'],
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('Cuenta cada comprobante una vez aunque cubra varias guías', () {
    final a = _calcular(_datos);
    expect(a.guiasDelPeriodo, 6);
    expect(a.guias, hasLength(5));
    expect(a.comprobantes, hasLength(3));
    expect(a.guiasConComprobante, 4);
    expect(a.gasto, 90);
    expect(a.porComprobante, 30);
    expect(a.porGuia, 22.5);
    expect(a.guiasPorComprobante, closeTo(1.33, 0.01));
    expect(a.gastoAnterior, 40);

    final shalom = a.agencias.first;
    expect(shalom.nombre, 'SHALOM EMPRESARIAL S.A.C.');
    expect(
      (shalom.guias.length, shalom.comprobantes.length, shalom.costo),
      (3, 2, 80),
    );
    // El comprobante de 50 se reparte entre CALIZA y UNIMAQ.
    final caliza = a.clientes.firstWhere((f) => f.nombre == 'CALIZA S.A.C.');
    expect(caliza.costo, 65); // 25 (mitad de B001-1) + 30 + 10
    expect(a.clientes.firstWhere((f) => f.nombre == 'UNIMAQ S.A.').costo, 25);
    // Sucursal de salida: solo las marcadas.
    expect(a.salidas.map((f) => f.nombre), ['Almacen Ate', fueraDeSucursal]);
    expect(a.sinComprobante.map((g) => g.numeroGuia), ['T5']);
  });

  test('Los filtros recortan y reparten el monto del comprobante', () {
    final porCliente = _calcular(
      _datos,
      filtros: const FiltrosAgencias(clientes: {'UNIMAQ S.A.'}),
    );
    expect(porCliente.guias.map((g) => g.numeroGuia), ['T2']);
    expect(porCliente.comprobantes.single.guias, hasLength(1));
    expect(porCliente.comprobantes.single.todas, hasLength(2));
    expect(porCliente.gasto, 25);

    final porAgencia = _calcular(
      _datos,
      filtros: const FiltrosAgencias(agencias: {'TRANSAMAZONICA CARGO'}),
    );
    expect(porAgencia.gasto, 10);
    expect(porAgencia.sinComprobante, isEmpty);
    expect(porAgencia.opcionesAgencia, [
      'SHALOM EMPRESARIAL S.A.C.',
      'TRANSAMAZONICA CARGO',
    ]);
  });

  test('Avisa montos vacíos, raros o distintos en un mismo comprobante', () {
    final a = _calcular([
      _envio('A1', comprobante: 'B1', monto: 20),
      _envio('A2', comprobante: 'B2', monto: 22),
      _envio('A3', comprobante: 'B3', monto: 25),
      _envio('A4', comprobante: 'B4', monto: 90),
      _envio('A5', comprobante: 'B5', monto: 0),
      _envio('A6', comprobante: 'B6', monto: 15),
      _envio('A7', comprobante: 'B6', monto: 18),
    ]);
    expect(a.sinMonto.map((c) => c.numero), ['B5']);
    expect(a.montoInusual.map((c) => c.numero), ['B4']);
    expect(a.montosDistintos.map((c) => c.numero), ['B6']);
    expect(a.porRevisar, 3);
  });

  test('Exporta un comprobante por fila, legible en Excel', () {
    final bytes = hojaComprobantes(_calcular(_datos));
    expect(bytes.take(2), [0xFF, 0xFE]);
    final texto = String.fromCharCodes(
      bytes.buffer.asUint16List(bytes.offsetInBytes + 2),
    );
    final filas = texto.split('\r\n');
    expect(filas, hasLength(4));
    expect(filas.first.split('\t').take(5), [
      'Fecha',
      'Agencia',
      'RUC',
      'N° comprobante',
      'Monto (S/)',
    ]);
    final b1 = filas.firstWhere((f) => f.contains('B001-1')).split('\t');
    expect(b1[4], '50.00');
    expect(b1[5], '2');
    expect(b1[6], 'T1, T2');
    expect(b1[9], 'Almacen Ate');
  });

  testWidgets('Desde Dashboard se abre el análisis y se filtra por agencia', (
    tester,
  ) async {
    final client = MockClient((request) async {
      if (request.url.path.endsWith('/sucursales')) {
        return http.Response(jsonEncode([]), 200);
      }
      return http.Response(jsonEncode(_datos), 200);
    });
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final appState = AppState(api: GuiasApi(client: client));
    await appState.cargarGuias();
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: appState,
        child: const MaterialApp(home: Scaffold(body: PestanaDashboard())),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Análisis de agencias'));
    await tester.pumpAndSettle();
    expect(find.text('Gasto en agencias'), findsOneWidget);
    expect(find.text('Comprobantes'), findsWidgets);
    expect(find.text('Por revisar'), findsWidgets);
    expect(find.text('Sin comprobante leído'), findsOneWidget);
    expect(find.text('Exportar a Excel'), findsOneWidget);
    for (final rapido in ['Hoy', '7 días', 'Este mes']) {
      expect(find.text(rapido), findsOneWidget);
    }

    // Tocar una agencia del ranking filtra todo por ella.
    await tester.tap(find.text('TRANSAMAZONICA CARGO').first);
    await tester.pumpAndSettle();
    expect(find.text('Agencia: '), findsOneWidget);
    expect(find.text('Limpiar'), findsOneWidget);
    expect(find.text('S/ 10.00'), findsWidgets);
    expect(find.text('Sin comprobante leído'), findsNothing);

    await tester.tap(find.text('Limpiar'));
    await tester.pumpAndSettle();
    expect(find.text('Limpiar'), findsNothing);

    // Y se vuelve al resumen general.
    await tester.tap(find.text('General'));
    await tester.pumpAndSettle();
    expect(find.text('Gasto en agencias'), findsNothing);
    expect(find.text('El recorrido de las guías de hoy'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('Separa lo que paga el emisor, lo del receptor y lo no indicado', () {
    final a = AnalisisAgencias.calcular(
      _guias([
        // El mismo comprobante: basta con que una guía lo diga.
        _envio('P1', comprobante: 'B001-1', monto: 50, paga: 'Receptor'),
        _envio('P2', comprobante: 'B001-1', monto: 50),
        _envio('P3', comprobante: 'B001-2', monto: 30, paga: 'Emisor'),
        _envio('P4', conComprobante: false, paga: 'Emisor'),
        _envio('P5', comprobante: 'B001-3', monto: 10),
      ]),
      _soloHoy,
      ahora: _ahora,
    );
    expect(
      [for (final p in a.pagadores) (p.nombre, p.guias.length, p.costo)],
      [('Emisor', 2, 30.0), ('Receptor', 2, 50.0), ('', 1, 10.0)],
    );
  });

  for (final ancho in [1400.0, 400.0]) {
    testWidgets('General: quién paga las agencias y el gasto en proveedores '
        'por usuario ($ancho)', (tester) async {
      var falla = true;
      final client = MockClient((request) async {
        final ruta = request.url.path;
        if (ruta.endsWith('/sucursales')) return http.Response('[]', 200);
        if (ruta.endsWith('/traslados')) {
          if (falla) return http.Response('{"error":"Sin señal"}', 503);
          return http.Response(
            jsonEncode([
              for (final (i, u) in [
                'Almacen Uno',
                'Almacen Dos',
                'Almacen Uno',
              ].indexed)
                {
                  'numero_guia': 'T9-$i',
                  'cliente': 'Cliente Demo',
                  'fecha': DateTime.now().toUtc().toIso8601String(),
                  'transporte': ['Cargo Demo', 'Bus Demo', 'Sin Tarifa'][i],
                  'origen': 'traslado',
                  'bultos': 1,
                  'peso': 10,
                  'flete': i == 2 ? null : 20 + i * 15,
                  'almacen': u,
                },
            ]),
            200,
          );
        }
        return http.Response(
          jsonEncode([
            _envio('P1', comprobante: 'B001-1', monto: 51, paga: 'Receptor'),
            _envio('P2', comprobante: 'B001-2', monto: 32, paga: 'Emisor'),
          ]),
          200,
        );
      });
      tester.view.physicalSize = Size(ancho, 3200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final appState = AppState(api: GuiasApi(client: client));
      await appState.cargarGuias();
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: appState,
          child: const MaterialApp(home: Scaffold(body: PestanaDashboard())),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('S/ 32.00'), findsOneWidget);
      // Todas lo dicen: no hay "Sin indicar".
      expect(find.text('Sin indicar'), findsNothing);
      await tester.tap(find.text('Paga receptor'));
      await tester.pumpAndSettle();
      expect(find.text('P1'), findsOneWidget);
      expect(find.text('P2'), findsNothing);
      expect(find.textContaining('Paga: Receptor'), findsOneWidget);
      await tester.tap(find.byTooltip('Cerrar'));
      await tester.pumpAndSettle();

      // Sin los traslados no se muestran ceros: se puede reintentar.
      expect(find.text('Gasto en proveedores'), findsOneWidget);
      falla = false;
      await tester.tap(find.text('Reintentar'));
      await tester.pumpAndSettle();
      expect(find.text('Total: S/ 55.00'), findsOneWidget);
      // El de más gasto va primero.
      expect(
        tester.getTopLeft(find.text('Almacen Dos')).dy,
        lessThan(tester.getTopLeft(find.text('Almacen Uno')).dy),
      );
      await tester.tap(find.text('Almacen Dos'));
      await tester.pumpAndSettle();
      expect(find.text('T9-1'), findsOneWidget);
      expect(find.text('T9-0'), findsNothing);
      await tester.tap(find.byTooltip('Cerrar'));
      await tester.pumpAndSettle();

      // El anillo: con el mouse encima, el centro dice cuánto es de ese
      // proveedor; al tocarlo salen sus guías. El que no tiene tarifa no
      // sale con S/ 0.00.
      expect(find.text('Sin flete'), findsOneWidget);
      expect(find.text('3 proveedores'), findsOneWidget);
      expect(find.text('64%'), findsOneWidget);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(tester.getCenter(find.text('Bus Demo')));
      await tester.pumpAndSettle();
      expect(find.text('3 proveedores'), findsNothing);
      expect(find.text('64%'), findsNWidgets(2));
      await mouse.moveTo(Offset.zero);
      await tester.pumpAndSettle();
      final centro = tester.getCenter(find.text('S/ 55.00'));
      await tester.tapAt(centro + const Offset(80, 0));
      await tester.pumpAndSettle();
      expect(find.text('Cliente Demo'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('General y Análisis muestran lo mismo y comparten el periodo', (
    tester,
  ) async {
    final client = MockClient((request) async {
      if (request.url.path.endsWith('/sucursales')) {
        return http.Response(jsonEncode([]), 200);
      }
      return http.Response(jsonEncode(_datos), 200);
    });
    tester.view.physicalSize = const Size(1400, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final appState = AppState(api: GuiasApi(client: client));
    await appState.cargarGuias();
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: appState,
        child: const MaterialApp(home: Scaffold(body: PestanaDashboard())),
      ),
    );
    await tester.pumpAndSettle();

    // Hoy: SHALOM suma S/ 80 (el comprobante de ayer no entra).
    expect(find.text('3 guías · 2 comprobantes'), findsOneWidget);
    expect(find.text('S/ 80.00'), findsOneWidget);

    await tester.tap(find.text('Ver análisis de agencias'));
    await tester.pumpAndSettle();
    expect(find.text('Gasto en agencias'), findsOneWidget);
    expect(find.text('S/ 80.00'), findsWidgets);

    // Cambiar a 7 días en el análisis también cambia el resumen General.
    await tester.tap(find.text('7 días'));
    await tester.pumpAndSettle();
    expect(find.text('S/ 120.00'), findsWidgets);
    await tester.tap(find.text('General'));
    await tester.pumpAndSettle();
    expect(find.text('4 guías · 3 comprobantes'), findsOneWidget);
    expect(find.text('S/ 120.00'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('El General y el Análisis suman igual aunque el monto se leyera solo '
      'en una de las guías del comprobante', () {
    // La IA leyó el monto en la última de las 4 guías, no en la primera.
    final guias = _guias([
      _envio('A1', agencia: 'AREQUIPA EXPRESO MARVISUR', comprobante: 'F1-9'),
      _envio('A2', agencia: 'AREQUIPA EXPRESO MARVISUR', comprobante: 'F1-9'),
      _envio('A3', agencia: 'AREQUIPA EXPRESO MARVISUR', comprobante: 'F1-9'),
      _envio(
        'A4',
        agencia: 'AREQUIPA EXPRESO MARVISUR',
        comprobante: 'F1-9',
        monto: 1497,
      ),
      _envio('B1', comprobante: 'B001-1', monto: 25),
    ]);
    final general = IndicadoresOperacion.calcular(
      guias,
      _soloHoy,
      ahora: _ahora,
    );
    final analisis = AnalisisAgencias.calcular(guias, _soloHoy, ahora: _ahora);
    expect(general.costoAgencias, 1522);
    expect(general.comprobantes, 2);
    expect(analisis.gasto, general.costoAgencias);
    expect(ContadorComprobantes.total(guias).costo, 1522);
  });
}
