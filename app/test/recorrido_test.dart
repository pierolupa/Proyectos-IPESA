import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ipesa_guias/models/estado_guia.dart';
import 'package:ipesa_guias/models/guia.dart';
import 'package:ipesa_guias/models/tipo_entrega.dart';
import 'package:ipesa_guias/screens/admin/dashboard.dart';
import 'package:ipesa_guias/screens/admin/transportistas.dart';
import 'package:ipesa_guias/services/guias_api.dart';
import 'package:ipesa_guias/state/app_state.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _ahora = DateTime(2026, 12, 22, 16);
DateTime _hora(int h, {int dia = 22}) => DateTime(2026, 12, dia, h);

Guia _guia(
  String numero,
  EstadoGuia estado, {
  DateTime? salio,
  DateTime? cerro,
  DateTime? recibida,
  String almacen = '',
  String transportista = 'Juan',
}) => Guia(
  numeroGuia: numero,
  estado: estado,
  tipoEntrega: TipoEntrega.clienteFinal,
  origen: '',
  destino: '',
  transportista: transportista,
  destinatario: 'Cliente',
  fechaCreacion: salio ?? _hora(8),
  fechaActualizacion: cerro ?? recibida ?? salio ?? _hora(8),
  fechaCierre: cerro,
  recepcionFecha: recibida,
  recepcionPor: almacen,
);

Guia _soloRecepcion(String numero, String almacen, DateTime cuando) => _guia(
  numero,
  EstadoGuia.recepcionSucursal,
  salio: cuando.subtract(const Duration(hours: 20)),
  recibida: cuando,
  almacen: almacen,
  transportista: '',
);

RecorridoGuias _calcular(List<Guia> guias, [PeriodoResumen? periodo]) =>
    RecorridoGuias.calcular(
      guias,
      periodo ?? PeriodoResumen.hoy,
      ahora: _ahora,
    );

void main() {
  test('Cada guía cuenta en un solo paso y todos suman lo que salió', () {
    final r = _calcular([
      _guia('1', EstadoGuia.enRuta),
      _guia('2', EstadoGuia.enRuta, salio: _hora(9, dia: 20)),
      _guia('3', EstadoGuia.enRuta, recibida: _hora(10), almacen: 'Viru'),
      _guia('4', EstadoGuia.entregado, cerro: _hora(11)),
      _guia(
        '5',
        EstadoGuia.finalizado,
        cerro: _hora(12),
        recibida: _hora(10),
        almacen: 'Viru',
      ),
      _guia('6', EstadoGuia.rechazado, cerro: _hora(12)),
      _soloRecepcion('7', 'Piura', _hora(9)),
    ]);
    expect(r.enRuta.map((g) => g.numeroGuia), ['1', '2']);
    expect(r.recepcionadas.map((g) => g.numeroGuia), ['3', '7']);
    expect(r.entregadas.length, 2);
    expect(r.rechazadas.length, 1);
    expect(
      r.enRuta.length +
          r.recepcionadas.length +
          r.entregadas.length +
          r.rechazadas.length,
      r.guias.length,
    );
    expect(r.atrasadas, 1);
    // La 2 salió el 20 y la 7, el 21.
    expect(r.deAntes, 2);

    final viru = r.almacenes.firstWhere((a) => a.nombre == 'Viru');
    expect((viru.recepcionadas, viru.entregadas, viru.porEntregar), (2, 1, 1));
  });

  test('Una recepción de otro día no se queda en Hoy', () {
    final guias = [_soloRecepcion('7', 'Piura', _hora(9, dia: 20))];
    expect(_calcular(guias).guias, isEmpty);
    final dia20 = PeriodoResumen.fechas(_hora(0, dia: 20), _hora(0, dia: 20));
    expect(_calcular(guias, dia20).almacenes.single.recepcionadas, 1);
  });

  test('Si el almacén la registra para entregarla, es la misma guía', () {
    final r = _calcular([
      _soloRecepcion('T001-7', 'Piura', _hora(9)),
      _guia(
        't001-7',
        EstadoGuia.entregado,
        salio: _hora(10),
        cerro: _hora(12),
        transportista: 'Almacen Piura',
      ),
    ]);
    expect(r.guias.length, 1);
    expect(r.recepcionadas, isEmpty);
    expect(r.almacenes.single.nombre, 'Piura');
    expect(r.almacenes.single.entregadas, 1);
    expect(r.almacenes.single.porEntregar, 0);
  });

  test('Una regularización no cuenta dos veces', () {
    final r = _calcular([
      _soloRecepcion('T001-7', 'Piura', _hora(9)),
      _soloRecepcion('T001-7', 'Piura', _hora(11)),
    ]);
    expect(r.guias.length, 1);
    expect(r.almacenes.single.recepcionadas, 1);
  });

  test('La que despacha un almacén salió de su sede', () {
    Guia de(String quien, {String antes = ''}) => Guia(
      numeroGuia: '1',
      estado: EstadoGuia.enRuta,
      tipoEntrega: TipoEntrega.clienteFinal,
      origen: 'C.P. CHOCOPE MZ 17',
      destino: '',
      transportista: quien,
      destinatario: '',
      fechaActualizacion: _ahora,
      transbordoEstado: antes.isEmpty ? '' : 'aceptado',
      transbordoDe: antes,
    );
    expect(de('Almacen Chocope').salioDe, 'Chocope');
    expect(de('Almacén Nueva Cajamarca ').salioDe, 'Nueva Cajamarca');
    expect(de('Oscar').salioDe, 'C.P. CHOCOPE MZ 17');
    // En un transbordo cuenta quien la tenía al salir.
    expect(de('Oscar', antes: 'Almacen Chocope').salioDe, 'Chocope');
    expect(de('Almacen Viru', antes: 'Oscar').salioDe, 'C.P. CHOCOPE MZ 17');
  });

  test('Dos usuarios del mismo almacén suman en uno y se ven por separado', () {
    final r = RecorridoGuias.calcular(
      [
        _soloRecepcion('A', 'Despacho Uno', _hora(9)),
        _soloRecepcion('B', 'Despacho Dos', _hora(10)),
        _guia(
          'C',
          EstadoGuia.entregado,
          recibida: _hora(9),
          cerro: _hora(12),
          almacen: 'DESPACHO DOS',
        ),
        // Uno que ya no está en la lista: sale de su nombre.
        _soloRecepcion('D', 'Almacen Ica', _hora(11)),
      ],
      PeriodoResumen.hoy,
      ahora: _ahora,
      almaceneros: const {
        'Despacho Uno': 'Lima',
        'Despacho Dos': 'Lima',
        'Almacen Piura': 'Piura',
        'Almacen Cusco': 'Cusco',
      },
    );
    String ver(FilaAlmacen a) =>
        '${a.nombre} ${a.recepcionadas}/${a.entregadas}/${a.porEntregar}';
    expect(r.almacenes.map(ver), ['Lima 3/1/2', 'Ica 1/0/1']);
    expect(r.almacenes.first.usuarios.map(ver), [
      'Despacho Dos 2/1/1',
      'Despacho Uno 1/0/1',
    ]);
    expect(r.sinRecepcion, ['Cusco', 'Piura']);
  });

  for (final (pantalla, ancho) in [
    ('computadora', 1366.0),
    ('celular', 390.0),
  ]) {
    testWidgets('La tabla de almacenes entra completa ($pantalla)', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final ahora = DateTime.now().toUtc().toIso8601String();
      final client = MockClient(
        (r) async => http.Response(
          r.url.path.endsWith('/guias')
              ? jsonEncode([
                  for (var i = 0; i < 13; i++)
                    {
                      'numero_guia': 'T001-$i',
                      'estado': 'recepcion_sucursal',
                      'tipo_entrega': 'cliente_final',
                      'origen': 'Almacen Ate',
                      'destino': '',
                      'transportista': '',
                      'destinatario': 'Cliente',
                      'fecha_creacion': ahora,
                      'fecha_actualizacion': ahora,
                      'corregido_por_admin': false,
                      'recepcion_fecha': ahora,
                      'recepcion_por': 'Almacen $i',
                    },
                ])
              : '[]',
          200,
        ),
      );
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
      expect(find.text('en 13 almacenes'), findsOneWidget);
      // Es la última tarjeta: todas sus filas quedan dentro de ella.
      final titulo = find.text('Por almacén');
      expect(
        tester.getTopLeft(titulo).dy,
        greaterThan(
          tester.getTopLeft(find.text('Ranking de transportistas')).dy,
        ),
      );
      final tarjeta = tester.getRect(
        find.ancestor(of: titulo, matching: find.byType(Container)).first,
      );
      for (var i = 0; i < 13; i++) {
        final fila = tester.getRect(find.text('Almacen $i'));
        expect(fila.bottom, lessThan(tarjeta.bottom));
        expect(fila.right, lessThan(tarjeta.right));
      }
      await tester.tap(find.text('Almacen 3'));
      await tester.pumpAndSettle();
      expect(find.text('1 guía · Hoy'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
