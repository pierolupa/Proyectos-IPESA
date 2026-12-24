import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ipesa_guias/screens/admin/admin_dashboard_screen.dart';
import 'package:ipesa_guias/screens/comercial/rastreo_screen.dart';
import 'package:ipesa_guias/screens/login_screen.dart';
import 'package:ipesa_guias/screens/tercero/tercero_screen.dart';
import 'package:ipesa_guias/screens/transportista/task_list_screen.dart';
import 'package:ipesa_guias/services/guias_api.dart';
import 'package:ipesa_guias/state/app_state.dart';
import 'package:ipesa_guias/widgets/qr_tercero.dart';

void main() {
  Future<void> abrir(WidgetTester tester, Widget pantalla, Size tamano) async {
    tester.view.physicalSize = tamano;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final client = MockClient(
      (r) async => http.Response(
        r.url.path.endsWith('/kilometraje') ? '{"aplica":false}' : '[]',
        200,
      ),
    );
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => AppState(api: GuiasApi(client: client)),
        child: MaterialApp(home: pantalla),
      ),
    );
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  for (final (nombre, pantalla) in [
    ('transportistas y almaceneros', const TaskListScreen()),
    ('comercial', const RastreoScreen()),
    ('administradores', const AdminDashboardScreen()),
  ]) {
    for (final (equipo, tamano) in [
      ('celular', const Size(400, 850)),
      ('computadora', const Size(1300, 800)),
    ]) {
      testWidgets('$nombre lo tienen y se agranda en $equipo', (tester) async {
        await abrir(tester, pantalla, tamano);
        // En el celular está en el menú, al costado de "Cerrar sesión".
        if (equipo == 'celular') {
          expect(find.byType(BotonQrTercero), findsNothing);
          final menu = find.byTooltip('Menú');
          await tester.tap(
            menu.evaluate().isEmpty ? find.byTooltip('Opciones') : menu,
          );
          await tester.pump();
          await tester.pump(const Duration(seconds: 1));
          expect(find.text('Cerrar sesión'), findsOneWidget);
        }
        await tester.tap(find.byType(BotonQrTercero));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(find.text('Cerrar sesión'), findsNothing);
        expect(find.byType(PantallaQrTercero), findsOneWidget);
        expect(tester.getSize(find.byType(PantallaQrTercero)), tamano);
        await tester.tap(find.byTooltip('Cerrar'));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(find.byType(PantallaQrTercero), findsNothing);
      });
    }
  }

  testWidgets('el enlace del QR abre directo la pantalla del tercero', (
    tester,
  ) async {
    await abrir(tester, const LoginScreen(tercero: true), const Size(400, 850));
    expect(find.byType(TerceroScreen), findsOneWidget);
    expect(find.text('¿Con qué placa vas?'), findsOneWidget);
  });
}
