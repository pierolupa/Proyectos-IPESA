import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ipesa_guias/models/kilometraje.dart';
import 'package:ipesa_guias/screens/admin/admin_dashboard_screen.dart';
import 'package:ipesa_guias/screens/transportista/task_list_screen.dart';
import 'package:ipesa_guias/services/guias_api.dart';
import 'package:ipesa_guias/state/app_state.dart';
import 'package:ipesa_guias/theme.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _ahora = DateTime.now();
final _hoy = diaPeru(_ahora);
String _hace(int dias) => diaPeru(_ahora.subtract(Duration(days: dias)));

Map<String, dynamic> _reg(
  String dia,
  int inicial, [
  int? fin,
  String quien = 'Oscar Demo',
]) => {
  'dia': dia,
  'transportista': quien,
  'km_inicial': inicial,
  'hora_inicial': '07:42',
  'km_final': fin,
  'hora_final': fin == null ? '' : '18:00',
  'corregido_por': '',
};

Map<String, dynamic> _guia(String numero, {String estado = 'en_ruta'}) => {
  'numero_guia': numero,
  'estado': estado,
  'tipo_entrega': 'cliente_final',
  'origen': 'Lima',
  'destino': 'Av. Demo 1',
  'transportista': 'Oscar Demo',
  'destinatario': 'CLIENTE DEMO',
  'fecha_creacion': _ahora.toUtc().toIso8601String(),
  'fecha_actualizacion': _ahora.toUtc().toIso8601String(),
  'corregido_por_admin': false,
};

class _Servidor {
  Map<String, dynamic>? hoy;
  Map<String, dynamic>? pendiente;
  Map<String, dynamic>? ultimo;
  bool caido = false;
  bool dudar = false;
  List<Map<String, dynamic>> guias = [];
  final pedidos = <(String, Map<String, dynamic>)>[];

  Map<String, dynamic> get _jornada => {
    'aplica': true,
    'dia': _hoy,
    'hoy': hoy,
    'pendiente': pendiente,
    'ultimo': ultimo,
  };

  late final client = MockClient((r) async {
    http.Response json(Object o, [int codigo = 200]) => http.Response.bytes(
      utf8.encode(jsonEncode(o)),
      codigo,
      headers: {'content-type': 'application/json'},
    );
    final ruta = r.url.path;
    final cuerpo = r.body.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(r.body) as Map<String, dynamic>;
    if (ruta.contains('/kilometraje')) {
      if (caido) return json({'error': 'cuota'}, 500);
      if (r.method != 'GET') pedidos.add((ruta.split('/').last, cuerpo));
      if (r.method == 'POST' && dudar && cuerpo['confirmado'] != true) {
        return json({
          'error': 'Es menos que tu último kilometraje.',
          'codigo': 'confirmar_km',
        }, 409);
      }
    }
    if (ruta.endsWith('/kilometraje')) return json(_jornada);
    if (ruta.endsWith('/kilometraje/inicial')) {
      hoy = _reg(_hoy, cuerpo['km'] as int);
      return json(_jornada, 201);
    }
    if (ruta.endsWith('/kilometraje/final')) {
      if (cuerpo['dia'] == _hoy) {
        hoy!['km_final'] = cuerpo['km'];
      } else {
        ultimo = {'dia': cuerpo['dia'], 'km': cuerpo['km']};
        pendiente = null;
      }
      return json(_jornada);
    }
    if (ruta.endsWith('/kilometrajes')) {
      if (r.method == 'PATCH') return json(_reg(_hoy, 1));
      final esHoy = r.url.queryParameters['dia'] == _hoy;
      return json({
        'dia': r.url.queryParameters['dia'],
        'registros': [
          _reg(_hoy, 84320, 84467),
          _reg(_hoy, 51008, null, 'Luis Demo'),
        ],
        'sin_empezar': esHoy ? ['Ana Demo'] : <String>[],
      });
    }
    if (ruta.endsWith('/guias')) return json(guias);
    return json(<Object>[]);
  });
}

Future<AppState> _entrar(
  WidgetTester tester,
  _Servidor s, {
  String rol = 'transportista',
  bool almacenero = false,
  Widget pantalla = const TaskListScreen(),
}) async {
  SharedPreferences.setMockInitialValues({
    'sesion_nombre': 'Oscar Demo',
    'sesion_rol': rol,
    'sesion_almacenero': almacenero,
  });
  final appState = AppState(api: GuiasApi(client: s.client));
  await appState.restaurarSesion();
  tester.view.physicalSize = const Size(400, 1100);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ChangeNotifierProvider.value(
      value: appState,
      child: MaterialApp(
        theme: buildAppTheme(),
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        supportedLocales: const [Locale('es')],
        home: pantalla,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return appState;
}

Future<void> _escribir(WidgetTester tester, String km, String boton) async {
  await tester.enterText(find.byType(TextField), km);
  await tester.pump();
  await tester.tap(find.text(boton));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Sin el km inicial no ve ni sube guías; con él, sigue', (
    tester,
  ) async {
    final s = _Servidor()..guias = [_guia('T001-1')];
    await _entrar(tester, s);
    expect(find.text('Kilometraje inicial'), findsOneWidget);
    expect(find.text('T001-1'), findsNothing);
    expect(find.text('Nueva guía'), findsNothing);
    // No se le pide la placa, y no hay cómo saltarlo.
    expect(find.textContaining('laca'), findsNothing);
    expect(find.text('Todavía no termino'), findsNothing);
    await tester.tap(find.byTooltip('Menú'));
    await tester.pumpAndSettle();
    expect(find.text('Entrega inteligente'), findsNothing);
    await tester.tapAt(const Offset(390, 500));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Empezar mi día'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Escribe el número'), findsOneWidget);
    expect(s.pedidos, isEmpty);

    await _escribir(tester, '84320', 'Empezar mi día');
    expect(s.pedidos.single.$2, {'km': 84320});
    expect(find.text('T001-1'), findsOneWidget);
    expect(find.text('Nueva guía'), findsOneWidget);
    expect(find.text('84 320'), findsOneWidget);
    expect(find.text('KM INICIAL · 07:42'), findsOneWidget);
  });

  testWidgets('Si faltó el final de ayer, lo pide antes del inicial', (
    tester,
  ) async {
    final s = _Servidor()..pendiente = _reg(_hace(1), 84320);
    await _entrar(tester, s);
    expect(find.text('Te faltó el km final de ayer'), findsOneWidget);

    await _escribir(tester, '84000', 'Continuar');
    expect(find.textContaining('No puede ser menor'), findsOneWidget);
    expect(s.pedidos, isEmpty);

    await _escribir(tester, '84467', 'Continuar');
    expect(s.pedidos.single.$1, 'final');
    expect(s.pedidos.single.$2, {'km': 84467, 'dia': _hace(1)});
    // El inicial sale con ese mismo número: solo confirma.
    expect(find.text('Kilometraje inicial'), findsOneWidget);
    expect(find.text('84 467'), findsOneWidget);
    await tester.tap(find.text('Empezar mi día'));
    await tester.pumpAndSettle();
    expect(s.pedidos.last.$1, 'inicial');
    expect(s.pedidos.last.$2, {'km': 84467});
    expect(find.text('Kilometraje inicial'), findsNothing);
  });

  testWidgets('Si el que faltó es de antes, dice qué día', (tester) async {
    final s = _Servidor()..pendiente = _reg(_hace(4), 84320);
    await _entrar(tester, s);
    expect(
      find.text('Te faltó el km final del ${nombreDia(_hace(4))}'),
      findsOneWidget,
    );
  });

  testWidgets('Un número que no cuadra se confirma', (tester) async {
    final s = _Servidor()
      ..dudar = true
      ..ultimo = {'dia': _hace(1), 'km': 84320};
    await _entrar(tester, s);
    expect(find.text('Ayer terminaste en 84 320 km'), findsOneWidget);
    await _escribir(tester, '8432', 'Empezar mi día');
    expect(find.text('¿Está bien 8 432 km?'), findsOneWidget);
    await tester.tap(find.text('Corregir'));
    await tester.pumpAndSettle();
    expect(find.text('Kilometraje inicial'), findsOneWidget);
    await _escribir(tester, '8432', 'Empezar mi día');
    await tester.tap(find.text('Sí, está bien'));
    await tester.pumpAndSettle();
    expect(s.pedidos.last.$2, {'km': 8432, 'confirmado': true});
    expect(find.text('Kilometraje inicial'), findsNothing);
  });

  testWidgets('Al entregar todo pide el final; puede dejarlo para después', (
    tester,
  ) async {
    final s = _Servidor()
      ..hoy = _reg(_hoy, 84320)
      ..guias = [_guia('T001-1', estado: 'entregado')];
    await _entrar(tester, s);
    expect(find.text('Kilometraje final'), findsOneWidget);
    await tester.tap(find.text('Todavía no termino'));
    await tester.pumpAndSettle();
    expect(find.text('RUTA COMPLETADA'), findsOneWidget);

    await tester.tap(find.text('Cerrar mi día'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '84467');
    await tester.pump();
    expect(find.text('147 km'), findsOneWidget);
    await tester.tap(find.text('Cerrar mi día'));
    await tester.pumpAndSettle();
    expect(s.pedidos.single.$1, 'final');
    expect(s.pedidos.single.$2, {'km': 84467, 'dia': _hoy});
    expect(find.text('RUTA COMPLETADA'), findsOneWidget);
    expect(find.text('HOY RECORRISTE'), findsOneWidget);
    expect(find.text('Actualizar'), findsOneWidget);
  });

  testWidgets('Al almacenero no se le pide, ni traba si el servidor falla', (
    tester,
  ) async {
    final s = _Servidor()..guias = [_guia('T001-1')];
    await _entrar(tester, s, almacenero: true);
    expect(find.text('T001-1'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());

    s.caido = true;
    final app = await _entrar(tester, s);
    expect(find.text('T001-1'), findsOneWidget);
    // Cuando vuelve, se lo pide.
    s.caido = false;
    await app.actualizarEnSegundoPlano();
    await tester.pumpAndSettle();
    expect(find.text('Kilometraje inicial'), findsOneWidget);
  });

  testWidgets('Panel: quién recorrió cuánto, quién falta, y corregir', (
    tester,
  ) async {
    final s = _Servidor();
    await _entrar(
      tester,
      s,
      rol: 'administrador',
      pantalla: const AdminDashboardScreen(),
    );
    await tester.tap(find.byTooltip('Menú'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kilometraje'));
    await tester.pumpAndSettle();
    expect(find.text('147 km'), findsNWidgets(2)); // total y fila
    expect(find.text('En ruta'), findsOneWidget);
    expect(find.text('Aún no empiezan · 1'), findsOneWidget);
    expect(find.text('Ana Demo'), findsOneWidget);

    await tester.tap(find.byTooltip('Día anterior'));
    await tester.pumpAndSettle();
    expect(find.text('Falta'), findsOneWidget);

    await tester.tap(find.text('Luis Demo'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '51096');
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(s.pedidos.single.$2, {
      'transportista': 'Luis Demo',
      'dia': _hoy,
      'km_inicial': 51008,
      'km_final': 51096,
    });
    await tester.pumpWidget(const SizedBox());
  });
}
