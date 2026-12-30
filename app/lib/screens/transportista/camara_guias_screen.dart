import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/camara.dart';
import '../../theme.dart';

/// La cámara de las guías: se queda abierta y cada toque del botón es una
/// foto, una tras otra. Se van leyendo solas, pero aquí no se avisa nada para
/// no frenar: lo que falte se ve después, en la lista.
class CamaraGuiasScreen extends StatefulWidget {
  const CamaraGuiasScreen._({
    required this.hay,
    required this.ultima,
    required this.maximo,
    required this.ladoMaximo,
    required this.repetir,
    required this.alTomar,
  });

  final int hay;
  final Uint8List? ultima;
  final int maximo;
  final int ladoMaximo;
  final bool repetir;
  final ValueChanged<Uint8List> alTomar;

  /// Abre la cámara y espera a que la cierren. [hay] son las fotos que ya
  /// están en la lista y [ultima], la más reciente. Con [repetir] es para
  /// tomar una sola otra vez: al tomarla se cierra. Devuelve true si hay que
  /// usar la cámara del celular (no dieron permiso).
  static Future<bool> abrir(
    BuildContext context, {
    required int hay,
    required Uint8List? ultima,
    required int maximo,
    required ValueChanged<Uint8List> alTomar,
    int ladoMaximo = 1920,
    bool repetir = false,
  }) async =>
      await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) => CamaraGuiasScreen._(
            hay: hay,
            ultima: ultima,
            maximo: maximo,
            ladoMaximo: ladoMaximo,
            repetir: repetir,
            alTomar: alTomar,
          ),
        ),
      ) ??
      false;

  /// Los tests la reemplazan (no hay cámara ahí).
  @visibleForTesting
  static Camara Function() crear = Camara.new;

  @override
  State<CamaraGuiasScreen> createState() => _CamaraGuiasScreenState();
}

class _CamaraGuiasScreenState extends State<CamaraGuiasScreen> {
  late final AppLifecycleListener _ciclo;
  late int _hay = widget.hay;
  late Uint8List? _ultima = widget.ultima;
  Camara? _camara;
  bool _lista = false;
  bool _abriendo = false;
  bool _sinCamara = false;
  bool _tomando = false;
  bool _destello = false;
  Timer? _apagarDestello;

  @override
  void initState() {
    super.initState();
    _ciclo = AppLifecycleListener(onResume: _volver);
    _abrir();
  }

  @override
  void dispose() {
    _apagarDestello?.cancel();
    _ciclo.dispose();
    _camara?.cerrar();
    super.dispose();
  }

  Future<void> _abrir() async {
    if (_abriendo) return;
    _abriendo = true;
    try {
      final camara = _camara ??= CamaraGuiasScreen.crear();
      await camara.abrir();
      if (mounted) setState(() => _lista = true);
    } catch (_) {
      if (mounted) setState(() => _sinCamara = true);
    } finally {
      _abriendo = false;
    }
  }

  Future<void> _volver() async {
    if (!_lista || _sinCamara) return;
    if (await _camara!.reanudar() || !mounted) return;
    await _abrir();
  }

  Future<void> _tomar() async {
    if (_tomando || !_lista) return;
    _tomando = true;
    try {
      final foto = await _camara!.foto(ladoMaximo: widget.ladoMaximo);
      if (!mounted || foto == null) return;
      unawaited(HapticFeedback.mediumImpact());
      widget.alTomar(foto);
      if (widget.repetir) return Navigator.of(context).pop();
      setState(() {
        _hay++;
        _ultima = foto;
        _destello = true;
      });
      _apagarDestello?.cancel();
      _apagarDestello = Timer(const Duration(milliseconds: 90), () {
        if (mounted) setState(() => _destello = false);
      });
    } catch (_) {
      // No salió: se toca otra vez.
    } finally {
      _tomando = false;
    }
  }

  @override
  Widget build(BuildContext context) => AnnotatedRegion(
    value: SystemUiOverlayStyle.light,
    // Los avisos de la app salen abajo y taparían el disparador: aquí no.
    child: ScaffoldMessenger(
      child: Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: _sinCamara
              ? const _SinCamara()
              : Column(
                  children: [
                    _arriba(),
                    Expanded(child: _visor()),
                    _abajo(),
                  ],
                ),
        ),
      ),
    ),
  );

  Widget _arriba() => Padding(
    padding: const EdgeInsets.symmetric(vertical: 14),
    child: Text(
      widget.repetir
          ? 'Tómala otra vez'
          : _hay >= widget.maximo
          ? 'Máximo ${widget.maximo} fotos'
          : 'Foto ${_hay + 1}',
      style: Ipesa.titulo(20, color: Colors.white),
    ),
  );

  Widget _visor() => Stack(
    fit: StackFit.expand,
    children: [
      if (_lista)
        _camara!.vista()
      else
        const Center(child: CircularProgressIndicator(color: Colors.white)),
      if (_destello) const ColoredBox(color: Colors.white),
    ],
  );

  Widget _abajo() {
    final puede = _lista && (widget.repetir || _hay < widget.maximo);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Row(
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: switch (_ultima) {
                final foto? => _Miniatura(foto, cuantas: _hay),
                null => null,
              },
            ),
          ),
          _Disparador(onTap: puede ? _tomar : null),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: _hay == 0 || widget.repetir
                  ? TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white,
                      ),
                      child: const Text('Cancelar'),
                    )
                  : FilledButton(
                      onPressed: () => Navigator.of(context).pop(),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 52),
                        padding: const EdgeInsets.symmetric(horizontal: 22),
                      ),
                      child: const Text('Listo'),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Disparador extends StatelessWidget {
  const _Disparador({required this.onTap});

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    enabled: onTap != null,
    label: 'Tomar foto',
    onTap: onTap,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      // Al apoyar el dedo, no al soltarlo: la foto sale en el momento.
      onTapDown: onTap == null ? null : (_) => onTap!(),
      child: Container(
        width: 78,
        height: 78,
        padding: const EdgeInsets.all(5),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: onTap == null ? Colors.white30 : Colors.white,
            width: 4,
          ),
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: onTap == null ? Colors.white30 : Colors.white,
          ),
        ),
      ),
    ),
  );
}

class _Miniatura extends StatelessWidget {
  const _Miniatura(this.foto, {required this.cuantas});

  final Uint8List foto;
  final int cuantas;

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Image.memory(
          foto,
          width: 47,
          height: 60,
          cacheWidth: 160,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          excludeFromSemantics: true,
        ),
      ),
      Positioned(
        right: -11,
        top: -9,
        child: Container(
          constraints: const BoxConstraints(minWidth: 26),
          height: 26,
          padding: const EdgeInsets.symmetric(horizontal: 7),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: Ipesa.verde,
            borderRadius: BorderRadius.circular(13),
          ),
          child: Text(
            '$cuantas',
            style: const TextStyle(
              color: Ipesa.negro,
              fontSize: 14,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ),
    ],
  );
}

/// No dieron permiso o no hay: se sigue con la cámara del celular.
class _SinCamara extends StatelessWidget {
  const _SinCamara();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(28),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'No se pudo usar la cámara',
          textAlign: TextAlign.center,
          style: Ipesa.titulo(22, color: Colors.white),
        ),
        const SizedBox(height: 8),
        const Text(
          'Para tomar varias fotos seguidas, permite la cámara cuando el '
          'celular lo pregunte.',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.white70, fontSize: 16),
        ),
        const SizedBox(height: 24),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Usar la cámara del celular'),
        ),
        const SizedBox(height: 8),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          style: TextButton.styleFrom(foregroundColor: Colors.white),
          child: const Text('Volver'),
        ),
      ],
    ),
  );
}
