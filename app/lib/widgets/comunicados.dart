import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/comunicado.dart';
import '../state/app_state.dart';
import '../theme.dart';

/// Rojo de los comunicados (el de los avisos importantes).
const rojoComunicado = Color(0xFFC62828);

/// Las imágenes ya traídas, para no pedirlas otra vez al pasar de una a
/// otra o al abrirlas en grande.
final _imagenes = <String, Future<Uint8List>>{};

Future<Uint8List> _imagenDe(BuildContext context, String id) =>
    _imagenes.putIfAbsent(id, () {
      final f = context.read<AppState>().imagenComunicado(id);
      // Si falla, la próxima vez se vuelve a pedir.
      f.catchError((Object _) {
        _imagenes.remove(id);
        return Uint8List(0);
      });
      return f;
    });

/// La imagen de un comunicado (se trae de la API la primera vez).
class ImagenComunicado extends StatelessWidget {
  const ImagenComunicado({
    super.key,
    required this.id,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.topCenter,
  });

  final String id;
  final BoxFit fit;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List>(
    future: _imagenDe(context, id),
    builder: (context, snap) {
      final bytes = snap.data;
      if (bytes != null && bytes.isNotEmpty) {
        return Image.memory(
          bytes,
          fit: fit,
          alignment: alignment,
          gaplessPlayback: true,
          semanticLabel: 'Comunicado',
          errorBuilder: (_, _, _) => const ColoredBox(
            color: Ipesa.menta,
            child: Center(
              child: Icon(Icons.broken_image_outlined, color: Ipesa.textoSuave),
            ),
          ),
        );
      }
      return ColoredBox(
        color: Ipesa.menta,
        child: Center(
          child: snap.hasError
              ? const Icon(Icons.broken_image_outlined, color: Ipesa.textoSuave)
              : const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                ),
        ),
      );
    },
  );
}

const _claveVistos = 'comunicados_vistos';

/// Comunicados importantes para el comercial, en Rastrear guía: la tarjeta
/// con la imagen (o, [compacta], una franja) que al tocarla se abre en
/// grande. Si no hay ninguno, no ocupa lugar.
class TarjetaComunicados extends StatefulWidget {
  const TarjetaComunicados({
    super.key,
    this.compacta = false,
    this.margen = EdgeInsets.zero,
  });

  final bool compacta;

  /// Espacio alrededor (solo si hay comunicados que mostrar).
  final EdgeInsets margen;

  @override
  State<TarjetaComunicados> createState() => _TarjetaComunicadosState();
}

class _TarjetaComunicadosState extends State<TarjetaComunicados> {
  List<Comunicado> _lista = const [];
  Set<String> _vistos = {};
  int _actual = 0;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    try {
      final lista = await context.read<AppState>().listarComunicados();
      Set<String> vistos = {};
      try {
        final prefs = await SharedPreferences.getInstance();
        vistos = (prefs.getStringList(_claveVistos) ?? const []).toSet();
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _lista = lista.where((c) => c.vigente && c.id.isNotEmpty).toList();
        _vistos = vistos;
        _actual = 0;
      });
    } catch (_) {
      // Sin comunicados (o sin conexión): la pantalla sigue igual.
    }
  }

  bool get _hayNuevo => _lista.any((c) => !_vistos.contains(c.id));

  Future<void> _abrir() async {
    final ids = _lista.map((c) => c.id).toSet();
    setState(() => _vistos = {..._vistos, ...ids});
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_claveVistos, ids.toList());
    } catch (_) {}
    if (!mounted) return;
    await verComunicados(context, _lista, inicio: _actual);
  }

  void _mover(int paso) =>
      setState(() => _actual = (_actual + paso) % _lista.length);

  @override
  Widget build(BuildContext context) {
    if (_lista.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: widget.margen,
      child: widget.compacta ? _franja() : _tarjeta(),
    );
  }

  Widget _encabezado({double tamano = 15, bool conNuevo = true}) => Row(
    children: [
      Container(
        padding: EdgeInsets.all(tamano * .36),
        decoration: const BoxDecoration(
          color: rojoComunicado,
          shape: BoxShape.circle,
        ),
        child: Icon(
          Icons.campaign_rounded,
          color: Colors.white,
          size: tamano + 1,
        ),
      ),
      SizedBox(width: tamano * .5),
      Flexible(
        child: Text(
          _lista.length > 1
              ? 'Comunicados importantes'
              : 'Comunicado importante',
          style: Ipesa.titulo(tamano, color: rojoComunicado),
        ),
      ),
      if (_hayNuevo && conNuevo) ...[const SizedBox(width: 8), const _Nuevo()],
    ],
  );

  Widget _tarjeta() {
    final c = _lista[_actual];
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: rojoComunicado.withValues(alpha: .35)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x1A0F4C5C),
            blurRadius: 24,
            offset: Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          _encabezado(tamano: 12, conNuevo: false),
          const SizedBox(height: 6),
          Semantics(
            button: true,
            label: 'Ver el comunicado en grande',
            child: InkWell(
              onTap: _abrir,
              borderRadius: BorderRadius.circular(10),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: AspectRatio(
                  aspectRatio: 4 / 4.4,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ImagenComunicado(key: ValueKey(c.id), id: c.id),
                      if (_hayNuevo)
                        const Positioned(left: 6, top: 6, child: _Nuevo()),
                      const Positioned(
                        right: 6,
                        bottom: 6,
                        child: _PastillaVer(),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (_lista.length > 1) ...[
            const SizedBox(height: 2),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  tooltip: 'Anterior',
                  visualDensity: VisualDensity.compact,
                  iconSize: 18,
                  onPressed: () => _mover(-1),
                  icon: const Icon(Icons.chevron_left),
                ),
                Text(
                  '${_actual + 1} de ${_lista.length}',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Ipesa.textoSuave,
                  ),
                ),
                IconButton(
                  tooltip: 'Siguiente',
                  visualDensity: VisualDensity.compact,
                  iconSize: 18,
                  onPressed: () => _mover(1),
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _franja() {
    final c = _lista[_actual];
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      elevation: 0,
      child: InkWell(
        onTap: _abrir,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: rojoComunicado.withValues(alpha: .35)),
          ),
          padding: const EdgeInsets.all(6),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: 40,
                  height: 40,
                  child: ImagenComunicado(key: ValueKey(c.id), id: c.id),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _encabezado(tamano: 12),
                    const SizedBox(height: 2),
                    Text(
                      _lista.length > 1
                          ? 'Toca para ver los ${_lista.length}'
                          : 'Toca para verlo en grande',
                      style: const TextStyle(
                        fontSize: 12,
                        color: Ipesa.textoSuave,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: Ipesa.textoSuave),
            ],
          ),
        ),
      ),
    );
  }
}

class _Nuevo extends StatelessWidget {
  const _Nuevo();

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    decoration: BoxDecoration(
      color: rojoComunicado,
      borderRadius: BorderRadius.circular(999),
    ),
    child: const Text(
      'Nuevo',
      style: TextStyle(
        color: Colors.white,
        fontSize: 11,
        fontWeight: FontWeight.w800,
      ),
    ),
  );
}

class _PastillaVer extends StatelessWidget {
  const _PastillaVer();

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
    decoration: BoxDecoration(
      color: Colors.black.withValues(alpha: .66),
      borderRadius: BorderRadius.circular(999),
    ),
    child: const Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.zoom_in, color: Colors.white, size: 14),
        SizedBox(width: 3),
        Text(
          'Ver',
          style: TextStyle(
            color: Colors.white,
            fontSize: 11,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    ),
  );
}

/// Abre los comunicados en grande, a pantalla completa: se pasan con las
/// flechas (o deslizando) y se acercan con zoom. Se cierra con la X o Esc.
Future<void> verComunicados(
  BuildContext context,
  List<Comunicado> lista, {
  int inicio = 0,
}) => showDialog<void>(
  context: context,
  barrierColor: Colors.black.withValues(alpha: .88),
  builder: (_) => _VisorComunicados(lista: lista, inicio: inicio),
);

class _VisorComunicados extends StatefulWidget {
  const _VisorComunicados({required this.lista, required this.inicio});

  final List<Comunicado> lista;
  final int inicio;

  @override
  State<_VisorComunicados> createState() => _VisorComunicadosState();
}

class _VisorComunicadosState extends State<_VisorComunicados> {
  late final _paginas = PageController(initialPage: widget.inicio);
  late int _actual = widget.inicio;

  @override
  void dispose() {
    _paginas.dispose();
    super.dispose();
  }

  void _ir(int i) {
    if (i < 0 || i >= widget.lista.length) return;
    _paginas.animateToPage(
      i,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    final varios = widget.lista.length > 1;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
            _ir(_actual - 1),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
            _ir(_actual + 1),
      },
      child: Focus(
        autofocus: true,
        child: Dialog.fullscreen(
          backgroundColor: Colors.transparent,
          child: Stack(
            children: [
              PageView.builder(
                controller: _paginas,
                itemCount: widget.lista.length,
                onPageChanged: (i) => setState(() => _actual = i),
                itemBuilder: (_, i) => InteractiveViewer(
                  maxScale: 5,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 64, 16, 56),
                    child: ImagenComunicado(
                      id: widget.lista[i].id,
                      fit: BoxFit.contain,
                      alignment: Alignment.center,
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 12,
                left: 16,
                right: 12,
                child: SafeArea(
                  child: Row(
                    children: [
                      const Icon(
                        Icons.campaign_rounded,
                        color: Colors.white,
                        size: 22,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          varios
                              ? 'Comunicado ${_actual + 1} de '
                                    '${widget.lista.length}'
                              : 'Comunicado importante',
                          style: Ipesa.titulo(18, color: Colors.white),
                        ),
                      ),
                      IconButton.filled(
                        tooltip: 'Cerrar',
                        style: IconButton.styleFrom(
                          backgroundColor: Colors.white,
                          foregroundColor: Ipesa.petroleo,
                        ),
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                ),
              ),
              if (varios && _actual > 0)
                Align(
                  alignment: Alignment.centerLeft,
                  child: _Flecha(
                    icono: Icons.chevron_left,
                    tooltip: 'Anterior',
                    onPressed: () => _ir(_actual - 1),
                  ),
                ),
              if (varios && _actual < widget.lista.length - 1)
                Align(
                  alignment: Alignment.centerRight,
                  child: _Flecha(
                    icono: Icons.chevron_right,
                    tooltip: 'Siguiente',
                    onPressed: () => _ir(_actual + 1),
                  ),
                ),
              const Positioned(
                left: 0,
                right: 0,
                bottom: 18,
                child: Text(
                  'Acerca con dos dedos o la rueda del mouse',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white70, fontSize: 13),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Flecha extends StatelessWidget {
  const _Flecha({
    required this.icono,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icono;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(8),
    child: IconButton.filled(
      tooltip: tooltip,
      iconSize: 30,
      style: IconButton.styleFrom(
        backgroundColor: Colors.white.withValues(alpha: .9),
        foregroundColor: Ipesa.petroleo,
      ),
      onPressed: onPressed,
      icon: Icon(icono),
    ),
  );
}
