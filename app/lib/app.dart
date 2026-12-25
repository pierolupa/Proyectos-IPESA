import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';

import 'screens/login_screen.dart';
import 'state/app_state.dart';
import 'theme.dart';
import 'widgets/version_nueva.dart';

final _avisos = GlobalKey<ScaffoldMessengerState>();

class IpesaGuiasApp extends StatefulWidget {
  const IpesaGuiasApp({super.key, this.appState});

  /// Inyectable para tests; en la app real se crea uno propio.
  final AppState? appState;

  @override
  State<IpesaGuiasApp> createState() => _IpesaGuiasAppState();
}

class _IpesaGuiasAppState extends State<IpesaGuiasApp> {
  final _pantallas = PantallasAbiertas();

  /// En su pantalla principal (el ingreso queda debajo), sin ventanas
  /// abiertas y sin nada enviándose: se puede reiniciar.
  bool _libre(AppState app) =>
      _pantallas.cuantas <= (app.rolActual == null ? 1 : 2) && !app.ocupada;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => (widget.appState ?? AppState())
        // Avisos que llegan cuando ya se cerró la pantalla (p. ej. una
        // entrega que no se pudo enviar).
        ..avisar = (mensaje) => _avisos.currentState?.showSnackBar(
          SnackBar(
            content: Text(mensaje),
            duration: const Duration(seconds: 8),
          ),
        ),
      child: MaterialApp(
        scaffoldMessengerKey: _avisos,
        navigatorObservers: [_pantallas],
        builder: (context, child) => VersionNueva(
          libre: () => _libre(context.read<AppState>()),
          child: child!,
        ),
        title: 'RPA · Registro de Pedidos Atendidos',
        debugShowCheckedModeBanner: false,
        theme: buildAppTheme(),
        // Calendarios y textos de Material (p. ej. el selector de fechas
        // del rastreo) en español.
        locale: const Locale('es', 'PE'),
        supportedLocales: const [Locale('es', 'PE'), Locale('es')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        // El QR del transporte tercero abre la app con «?tercero».
        home: LoginScreen(
          tercero: Uri.base.queryParameters.containsKey('tercero'),
        ),
      ),
    );
  }
}
