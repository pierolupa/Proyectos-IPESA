import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../services/camara.dart';
import '../../../theme.dart';
import 'foto_traslado.dart';

/// La cámara de las guías: se queda abierta y cada toque del botón es una
/// foto, una tras otra. Se van leyendo solas, pero aquí no se avisa nada para
/// no frenar: lo que falte se ve después, en la lista. Devuelve true si
/// prefieren la cámara del celular.
class CamaraTrasladoScreen extends StatefulWidget {
  const CamaraTrasladoScreen({
    super.key,
    required this.fotos,
    required this.maximo,
    required this.alTomar,
    this.repetir,
  });

  /// La lista viva de la pantalla de abajo: [alTomar] la agrega ahí.
  final List<FotoTraslado> fotos;
  final int maximo;

  final void Function(Uint8List foto, {FotoTraslado? enLugarDe}) alTomar;

  /// Se abrió solo para tomar otra vez esta: al tomarla se cierra.
  final FotoTraslado? repetir;

  /// Suficiente para leer la guía, y pesa poco con los datos del celular.
  static const ladoMaximo = 1400;

  /// Los tests la reemplazan (no hay cámara ahí).
  @visibleForTesting
  static Camara Function() crear = Camara.new;

  @override
  State<CamaraTrasladoScreen> createState() => _CamaraTrasladoScreenState();
}

class _CamaraTrasladoScreenState extends State<CamaraTrasladoScreen> {
  late final AppLifecycleListener _ciclo;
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
      final camara = _camara ??= CamaraTrasladoScreen.crear();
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
      final foto = await _camara!.foto(
        ladoMaximo: CamaraTrasladoScreen.ladoMaximo,
      );
      if (!mounted || foto == null) return;
      unawaited(HapticFeedback.mediumImpact());
      widget.alTomar(foto, enLugarDe: widget.repetir);
      if (widget.repetir != null) return Navigator.of(context).pop();
      setState(() => _destello = true);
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

  Widget _arriba() {
    final tomadas = widget.fotos.length;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Text(
        widget.repetir != null
            ? 'Tómala otra vez'
            : tomadas >= widget.maximo
            ? 'Máximo ${widget.maximo} fotos'
            : 'Foto ${tomadas + 1}',
        style: Ipesa.titulo(20, color: Colors.white),
      ),
    );
  }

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
    final fotos = widget.fotos;
    final puede =
        _lista && (widget.repetir != null || fotos.length < widget.maximo);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Row(
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: fotos.isEmpty
                  ? null
                  : _Miniatura(fotos.last, cuantas: fotos.length),
            ),
          ),
          _Disparador(onTap: puede ? _tomar : null),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: fotos.isEmpty || widget.repetir != null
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

  final FotoTraslado foto;
  final int cuantas;

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Image.memory(
          foto.bytes,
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
