import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/version.dart';

/// Cuántas pantallas y ventanas hay abiertas, una sobre otra.
class PantallasAbiertas extends NavigatorObserver {
  int cuantas = 0;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      cuantas++;

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => cuantas--;

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      cuantas--;
}

/// Reinicia la app sola cuando se publica una versión nueva: los celulares y
/// las computadoras la dejan abierta por días, y así nadie se queda con la
/// anterior. Mira al abrir, cada [cadaCuanto] y al volver a la app.
///
/// Nunca corta a nadie a la mitad: espera a que [libre] diga que está en su
/// pantalla principal sin nada enviándose, a que pasen [quieto] sin tocar la
/// pantalla y a que no esté escribiendo.
class VersionNueva extends StatefulWidget {
  const VersionNueva({
    super.key,
    required this.libre,
    required this.child,
    this.abierta = VersionApp.abierta,
    this.publicada = VersionApp.publicada,
    this.reiniciar = VersionApp.reiniciar,
  });

  final bool Function() libre;
  final Widget child;

  /// Inyectables para tests.
  final Future<String?> Function() abierta;
  final Future<String?> Function() publicada;
  final bool Function(String version) reiniciar;

  static const cadaCuanto = Duration(minutes: 5);
  static const quieto = Duration(seconds: 20);

  /// Si dejó el cursor en un buscador y se fue, ya no está escribiendo.
  static const quietoEscribiendo = Duration(minutes: 5);

  @override
  State<VersionNueva> createState() => _VersionNuevaState();
}

class _VersionNuevaState extends State<VersionNueva> {
  static const _paso = Duration(seconds: 5);

  late final AppLifecycleListener _ciclo;
  Timer? _reloj;
  String? _abierta;
  String? _nueva;
  bool _mirando = false;
  bool _visible = true;
  // En pasos del reloj: cuánto hace que miró y cuánto que nadie la toca.
  Duration _desdeQueMiro = Duration.zero;
  Duration _sinTocar = Duration.zero;

  @override
  void initState() {
    super.initState();
    _ciclo = AppLifecycleListener(onStateChange: _cambioDeEstado);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_toco);
    HardwareKeyboard.instance.addHandler(_tecla);
    _reloj = Timer.periodic(_paso, (_) => _pasar());
    _mirar();
  }

  @override
  void dispose() {
    _reloj?.cancel();
    _ciclo.dispose();
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_toco);
    HardwareKeyboard.instance.removeHandler(_tecla);
    super.dispose();
  }

  void _toco(PointerEvent _) => _sinTocar = Duration.zero;

  bool _tecla(KeyEvent _) {
    _sinTocar = Duration.zero;
    return false;
  }

  void _cambioDeEstado(AppLifecycleState estado) {
    final visible =
        estado == AppLifecycleState.resumed ||
        estado == AppLifecycleState.inactive;
    if (visible == _visible) return;
    _visible = visible;
    // Vuelve a la app: es el mejor momento, todavía no empezó nada.
    if (visible) _mirar(alVolver: true);
  }

  void _pasar() {
    // Oculta no se toca: puede estar en la cámara o eligiendo una foto.
    if (!_visible) return;
    _sinTocar += _paso;
    _desdeQueMiro += _paso;
    if (_nueva != null) {
      _intentar();
    } else if (_desdeQueMiro >= VersionNueva.cadaCuanto) {
      _mirar();
    }
  }

  Future<void> _mirar({bool alVolver = false}) async {
    if (_mirando) return;
    _mirando = true;
    _desdeQueMiro = Duration.zero;
    final antes = _sinTocar;
    try {
      _abierta ??= await widget.abierta();
      final publicada = await widget.publicada();
      if (!mounted || _abierta == null || publicada == null) return;
      _nueva = publicada == _abierta ? null : publicada;
    } finally {
      _mirando = false;
    }
    // Recién volvió y no ha tocado nada: no hace falta esperar.
    _intentar(yaQuieto: alVolver && _sinTocar >= antes);
  }

  void _intentar({bool yaQuieto = false}) {
    final nueva = _nueva;
    if (nueva == null || !_visible || !widget.libre()) return;
    final escribiendo =
        FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<EditableText>() !=
        null;
    if (escribiendo) {
      if (_sinTocar < VersionNueva.quietoEscribiendo) return;
    } else if (!yaQuieto && _sinTocar < VersionNueva.quieto) {
      return;
    }
    // Si no se pudo, no insiste hasta la próxima versión.
    if (!widget.reiniciar(nueva)) _abierta = nueva;
    _nueva = null;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
