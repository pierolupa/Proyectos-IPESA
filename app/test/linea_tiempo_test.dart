import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';

import 'package:ipesa_guias/models/despacho.dart';
import 'package:ipesa_guias/models/guia.dart';
import 'package:ipesa_guias/models/linea_tiempo.dart';
import 'package:ipesa_guias/models/tipo_entrega.dart';
import 'package:ipesa_guias/services/guias_api.dart';
import 'package:ipesa_guias/state/app_state.dart';
import 'package:ipesa_guias/widgets/linea_tiempo.dart';

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
);

String _f(int dia, int hora) =>
    DateTime.utc(2026, 12, dia, hora).toIso8601String();

Guia _guia(String estado, int dia, [Map<String, dynamic> mas = const {}]) =>
    Guia.fromJson({
      'numero_guia': 'T001-1',
      'estado': estado,
      'tipo_entrega': 'cliente_final',
      'origen': 'Almacen Ate',
      'destino': 'Lima',
      'transportista': 'Ana',
      'destinatario': 'Cliente',
      'fecha_creacion': _f(dia, 14),
      'fecha_actualizacion': _f(dia, 20),
      'corregido_por_admin': false,
      ...mas,
    });

final _despacho = Despacho.fromJson({
  'numero_guia': 'T001-1',
  'cliente': 'Cliente',
  'fecha': _f(1, 13),
  'transporte': 'Natale',
  'origen': 'ate',
});

List<PasoGuia> _pasos(List<Guia> guias, [List<Despacho> d = const []]) =>
    pasosDeGuia(
      'T001-1',
      guias,
      d,
      lugarEntrega: (_) => 'Cliente',
      enAgencia: (g) => g.tipoEntrega == TipoEntrega.agencia,
    );

List<String> _titulos(List<PasoGuia> p) => [for (final x in p) x.titulo];

final _rechazada = _guia('rechazado', 1, {'motivo_rechazo': 'Cliente cerrado'});

void main() {
  group('unirDespachos', () {
    Guia tarea(String estado, int dia, int hora, {int? cierre}) =>
        _guia(estado, dia, {
          'fecha_creacion': _f(dia, hora),
          if (cierre != null) 'fecha_cierre': _f(dia, cierre),
        });

    test('T029-7194: el despacho y la tarea que siguió son una sola guía', () {
      final g = tarea('finalizado', 1, 17, cierre: 18);
      final u = unirDespachos([g], [_despacho]);
      expect(u.sueltos, isEmpty);
      expect(u.deGuia[g.clave], [_despacho]);
    });

    test('Sin tarea en la app, o de otra guía, queda suelto', () {
      final otra = _guia('entregado', 1, {'numero_guia': 'T001-2'});
      expect(unirDespachos([otra], [_despacho]).sueltos, [_despacho]);
    });

    test('Tras un rechazo, va con la primera salida después del despacho', () {
      final primera = tarea('rechazado', 1, 14, cierre: 20);
      final segunda = tarea('entregado', 2, 14, cierre: 20);
      final u = unirDespachos([segunda, primera], [_despacho]);
      expect(u.deGuia.keys, [primera.clave]);
    });

    test('La que se escaneó un poco antes de anotarla también se une', () {
      final g = tarea('entregado', 1, 12, cierre: 18);
      expect(unirDespachos([g], [_despacho]).deGuia.keys, [g.clave]);
    });

    test('Una tarea ya cerrada antes del despacho no lo tapa', () {
      // La llevaron a Santa Clara y de ahí salió otra vez.
      final g = tarea('entregado', 1, 10, cierre: 12);
      expect(unirDespachos([g], [_despacho]).sueltos, [_despacho]);
    });
  });

  test(
    'todo el flujo en orden, aunque se registre de nuevo tras un rechazo',
    () {
      final entregada = _guia('entregado', 2, {
        'custodia_desde': _f(2, 15),
        'recepcion_fecha': _f(2, 16),
        'recepcion_por': 'Almacen Viru',
        'observacion_entrega': 'Falta un bulto',
      });
      final pasos = _pasos([entregada, _rechazada], [_despacho]);
      expect(_titulos(pasos), [
        'Despachada',
        'Salió',
        'Rechazada',
        'Salió',
        'En custodia',
        'Recepcionada',
        'Entregada',
      ]);
      expect(pasos[2].datos.first, ('Motivo', 'Cliente cerrado'));
      expect(pasos.last.nota, 'Observación: Falta un bulto');
    },
  );

  test(
    'en ruta termina en «Por entregar»; el transbordo no inventa la hora',
    () {
      final pasos = _pasos([
        _guia('en_ruta', 1, {
          'transbordo_estado': 'aceptado',
          'transbordo_de': 'Luis',
        }),
      ]);
      expect(_titulos(pasos), ['Salió', 'Transbordo', 'Por entregar']);
      expect(pasos.first.resumen, 'Luis');
      expect(pasos[1].fecha, isNull);
      expect(pasos[1].resumen, 'A Ana');
    },
  );

  test('una recepción sin tarea no repite la salida del despacho', () {
    final pasos = _pasos(
      [
        _guia('recepcion_sucursal', 1, {
          'transportista': '',
          'fecha_creacion': _f(1, 13),
          'recepcion_fecha': _f(1, 18),
          'recepcion_por': 'Almacen Viru',
        }),
      ],
      [_despacho],
    );
    // Sin tarea no se sabe si falta entregarla: no se supone.
    expect(_titulos(pasos), ['Despachada', 'Recepcionada']);
  });

  test('la entrega en agencia lo dice, con su nombre', () {
    final paso = _pasos([
      _guia('finalizado', 1, {
        'tipo_entrega': 'agencia',
        'agencia_razon_social': 'SHALOM',
      }),
    ]).last;
    expect(paso.titulo, 'Entregada en agencia');
    expect(paso.resumen, 'SHALOM');
  });

  test('dos tramos: cada entrega lleva su propia foto', () {
    final aSucursal = _guia('entregado', 1, {'foto_entrega_url': 'drive:a'});
    final alCliente = _guia('entregado', 2, {'foto_entrega_url': 'drive:b'});
    final pasos = _pasos([alCliente, aSucursal]);
    expect(_titulos(pasos), ['Salió', 'Entregada', 'Salió', 'Entregada']);
    expect(
      [for (final p in pasos) p.foto?.fotoEntregaUrl],
      [null, 'drive:a', null, 'drive:b'],
    );
  });

  for (final ancho in [380.0, 1100.0]) {
    testWidgets('cada foto se pide y se abre por separado (ancho $ancho)', (
      tester,
    ) async {
      final pedidas = <String?>[];
      final app = AppState(
        api: GuiasApi(
          client: MockClient((r) async {
            if (r.url.path.endsWith('/foto')) {
              pedidas.add(r.url.queryParameters['fechaCreacion']);
              return http.Response.bytes(_png, 200);
            }
            return http.Response('[]', 200);
          }),
        ),
      );
      final abiertas = <String>[];
      tester.view.physicalSize = Size(ancho, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: app,
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: LineaTiempo(
                  pasos: _pasos([
                    _guia('entregado', 1, {'foto_entrega_url': 'drive:a'}),
                    _guia('entregado', 2, {'foto_entrega_url': 'drive:b'}),
                  ]),
                  alVerFoto: (p) => abiertas.add(p.foto!.fotoEntregaUrl),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(pedidas.toSet(), {
        DateTime.utc(2026, 12, 1, 14).toIso8601String(),
        DateTime.utc(2026, 12, 2, 14).toIso8601String(),
      });
      await tester.tap(find.byTooltip('Ver foto').first);
      await tester.tap(find.byTooltip('Ver foto').last);
      expect(abiertas, ['drive:a', 'drive:b']);
      expect(tester.takeException(), isNull);
    });
  }

  for (final ancho in [380.0, 1100.0]) {
    testWidgets('al tocar el rechazo se ve el motivo (ancho $ancho)', (
      tester,
    ) async {
      tester.view.physicalSize = Size(ancho, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: LineaTiempo(
                pasos: _pasos([_rechazada]),
                alVerFoto: (_) {},
              ),
            ),
          ),
        ),
      );
      expect(find.text('Cliente cerrado'), findsNothing);
      await tester.tap(find.text('Rechazada'));
      await tester.pumpAndSettle();
      expect(find.text('Cliente cerrado'), findsOneWidget);
      await tester.tap(find.text('Rechazada'));
      await tester.pumpAndSettle();
      expect(find.text('Cliente cerrado'), findsNothing);
    });
  }

  for (final viajes in [1, 2, 3, 5, 8]) {
    testWidgets('en la PC, ${viajes * 2} pasos: centrados y todos entran', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1116, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MediaQuery.withClampedTextScaling(
              minScaleFactor: 1.2,
              child: SingleChildScrollView(
                child: LineaTiempo(
                  pasos: _pasos([
                    for (var d = 1; d <= viajes; d++)
                      _guia('rechazado', d, {'motivo_rechazo': 'Motivo $d'}),
                  ]),
                  alVerFoto: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      final porFila = <double, List<double>>{};
      for (final titulo in ['Salió', 'Rechazada']) {
        for (final e in find.text(titulo).evaluate()) {
          final c = tester.getCenter(find.byWidget(e.widget));
          porFila.putIfAbsent(c.dy, () => []).add(c.dx);
        }
      }
      expect(porFila.values.expand((x) => x), hasLength(viajes * 2));
      for (final x in porFila.values) {
        x.sort();
        // El medio de cada fila es el medio de la hoja.
        expect((x.first + x.last) / 2, closeTo(558, 1));
        expect(x.first, greaterThan(60));
      }
      expect(porFila.length, viajes * 2 <= 7 ? 1 : (viajes * 2 / 7).ceil());
      await tester.ensureVisible(find.text('Rechazada').last);
      await tester.tap(find.text('Rechazada').last);
      await tester.pumpAndSettle();
      expect(find.text('Motivo $viajes'), findsOneWidget);
    });
  }
}
