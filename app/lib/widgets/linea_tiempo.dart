import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/guia.dart';
import '../models/linea_tiempo.dart';
import '../services/guias_api.dart';
import '../state/app_state.dart';
import '../theme.dart';

final _dia = DateFormat('dd/MM/yyyy');
final _diaHora = DateFormat('dd/MM/yyyy HH:mm');

IconData _icono(TipoPaso tipo) => switch (tipo) {
  TipoPaso.despacho => Icons.local_shipping_outlined,
  TipoPaso.salida => Icons.outbox_outlined,
  TipoPaso.transbordo => Icons.swap_horiz,
  TipoPaso.custodia => Icons.lock_outline,
  TipoPaso.trasbordo => Icons.sync_alt,
  TipoPaso.sucursal => Icons.warehouse_outlined,
  TipoPaso.recepcion => Icons.move_to_inbox_outlined,
  TipoPaso.rechazo => Icons.close,
  TipoPaso.entrega => Icons.check,
  TipoPaso.porEntregar => Icons.more_horiz,
};

/// Todo lo que pasó con la guía. Al tocar un paso se ve su detalle. A lo
/// ancho y centrada (si son muchos pasos, en varias filas); en el celular, de
/// arriba hacia abajo. Cada foto va en el paso donde se tomó: al tocarla, [alVerFoto].
class LineaTiempo extends StatefulWidget {
  const LineaTiempo({super.key, required this.pasos, required this.alVerFoto});

  final List<PasoGuia> pasos;
  final void Function(PasoGuia paso) alVerFoto;

  @override
  State<LineaTiempo> createState() => _LineaTiempoState();
}

class _LineaTiempoState extends State<LineaTiempo> {
  int? _abierto;

  void _tocar(int i) => setState(() => _abierto = _abierto == i ? null : i);

  Widget? _foto(PasoGuia p) => switch (p.foto) {
    final g? => _FotoPaso(
      key: ValueKey(urlFotoEntrega(g)),
      guia: g,
      onTap: () => widget.alVerFoto(p),
    ),
    null => null,
  };

  @override
  Widget build(BuildContext context) {
    final pasos = widget.pasos;
    final abierto = _abierto;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Línea de tiempo',
          textAlign: TextAlign.center,
          style: Ipesa.titulo(16),
        ),
        const Text(
          'Toca un paso para ver el detalle.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, color: Ipesa.textoSuave),
        ),
        const SizedBox(height: 18),
        LayoutBuilder(
          builder: (context, c) {
            if (c.maxWidth < 700) {
              return Column(
                children: [
                  for (final (i, p) in pasos.indexed)
                    _PasoVertical(
                      paso: p,
                      foto: _foto(p),
                      ultimo: i == pasos.length - 1,
                      haciaPendiente:
                          i + 1 < pasos.length && pasos[i + 1].pendiente,
                      abierto: abierto == i,
                      onTap: p.pendiente ? null : () => _tocar(i),
                    ),
                ],
              );
            }
            // Pocos pasos: juntos y al centro, no de extremo a extremo.
            final filas = _filas(pasos.length, c.maxWidth ~/ _anchoMinimo);
            final ancho = math.min(_anchoMaximo, c.maxWidth / filas.first.$2);
            return Column(
              children: [
                for (final (n, (desde, cuantos)) in filas.indexed) ...[
                  if (n > 0) const SizedBox(height: 22),
                  _fila(desde, cuantos, ancho),
                  if (abierto != null &&
                      abierto >= desde &&
                      abierto < math.min(desde + cuantos, pasos.length)) ...[
                    const SizedBox(height: 14),
                    _Detalle(paso: pasos[abierto]),
                  ],
                ],
              ],
            );
          },
        ),
      ],
    );
  }

  static const _anchoMinimo = 150.0;
  static const _anchoMaximo = 270.0;

  /// Reparte los pasos en filas parejas (nueve: cinco y cuatro), cada una
  /// (desde, cuántos). Si entran todos, una sola.
  static List<(int, int)> _filas(int total, int caben) {
    if (total == 0) return const [(0, 1)];
    final n = (total / caben).ceil();
    final filas = <(int, int)>[];
    var desde = 0;
    for (var f = 0; f < n; f++) {
      final cuantos = ((total - desde) / (n - f)).ceil();
      filas.add((desde, cuantos));
      desde += cuantos;
    }
    return filas;
  }

  Widget _fila(int desde, int cuantos, double ancho) {
    final pasos = widget.pasos;
    final hasta = math.min(desde + cuantos, pasos.length);
    final hayFotos = pasos.getRange(desde, hasta).any((p) => p.foto != null);
    Color? tramo(int i) => i < 1 || i >= pasos.length
        ? null
        : pasos[i].pendiente
        ? Ipesa.borde
        : Ipesa.negro;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = desde; i < hasta; i++)
          SizedBox(
            width: ancho,
            child: Column(
              children: [
                // La foto, arriba del paso donde se tomó.
                if (hayFotos)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: SizedBox(
                      height: _FotoPaso.alto,
                      child: _foto(pasos[i]),
                    ),
                  ),
                _PasoHorizontal(
                  paso: pasos[i],
                  antes: tramo(i),
                  despues: tramo(i + 1),
                  abierto: _abierto == i,
                  onTap: pasos[i].pendiente ? null : () => _tocar(i),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _Punto extends StatelessWidget {
  const _Punto({required this.paso, required this.abierto});

  final PasoGuia paso;
  final bool abierto;

  static const lado = 34.0;

  @override
  Widget build(BuildContext context) => Container(
    width: lado,
    height: lado,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: paso.pendiente
          ? Colors.white
          : abierto
          ? Ipesa.verde
          : Ipesa.negro,
      border: paso.pendiente ? Border.all(color: Ipesa.borde, width: 2) : null,
    ),
    child: Icon(
      _icono(paso.tipo),
      size: 18,
      color: paso.pendiente
          ? Ipesa.textoSuave
          : abierto
          ? Ipesa.negro
          : Colors.white,
    ),
  );
}

/// La foto de un paso, en pequeño; al tocarla se abre.
class _FotoPaso extends StatefulWidget {
  const _FotoPaso({super.key, required this.guia, required this.onTap});

  final Guia guia;
  final VoidCallback onTap;

  static const alto = 76.0;

  @override
  State<_FotoPaso> createState() => _FotoPasoState();
}

class _FotoPasoState extends State<_FotoPaso> {
  late final Future<Uint8List> _bytes = context.read<AppState>().fotoEntrega(
    widget.guia,
  );

  @override
  Widget build(BuildContext context) => Tooltip(
    message: 'Ver foto',
    child: Material(
      color: Ipesa.fondo,
      shape: RoundedRectangleBorder(
        side: const BorderSide(color: Ipesa.negro, width: 2),
        borderRadius: BorderRadius.circular(Ipesa.radio),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: widget.onTap,
        child: SizedBox(
          width: 100,
          height: _FotoPaso.alto,
          child: FutureBuilder<Uint8List>(
            future: _bytes,
            builder: (context, foto) => Stack(
              fit: StackFit.expand,
              children: [
                if (foto.data case final bytes?)
                  Image.memory(
                    bytes,
                    fit: BoxFit.cover,
                    // Se ve en pequeño: no hace falta abrirla entera.
                    cacheWidth: 320,
                    errorBuilder: (_, _, _) => const _FotoIcono(),
                  )
                else if (foto.hasError)
                  // Al tocarla se vuelve a pedir.
                  const _FotoIcono()
                else
                  const Center(
                    child: SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                const Positioned(
                  right: 0,
                  bottom: 0,
                  child: ColoredBox(
                    color: Ipesa.negro,
                    child: Padding(
                      padding: EdgeInsets.all(3),
                      child: Icon(Icons.zoom_in, size: 16, color: Colors.white),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _FotoIcono extends StatelessWidget {
  const _FotoIcono();

  @override
  Widget build(BuildContext context) =>
      const Icon(Icons.photo_camera_outlined, color: Ipesa.textoSuave);
}

class _Textos extends StatelessWidget {
  const _Textos(this.paso, {this.centrado = false});

  final PasoGuia paso;
  final bool centrado;

  @override
  Widget build(BuildContext context) {
    final fecha = paso.fecha?.toLocal();
    final lado = centrado ? TextAlign.center : TextAlign.start;
    return Column(
      crossAxisAlignment: centrado
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      children: [
        Text(
          paso.titulo,
          textAlign: lado,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: paso.pendiente ? Ipesa.textoSuave : Ipesa.texto,
          ),
        ),
        if (fecha != null)
          Text(
            (paso.conHora ? _diaHora : _dia).format(fecha),
            textAlign: lado,
            style: const TextStyle(fontSize: 13, color: Ipesa.etiqueta),
          ),
        if (paso.resumen.isNotEmpty)
          Text(
            paso.resumen,
            textAlign: lado,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 13, color: Ipesa.textoSuave),
          ),
      ],
    );
  }
}

class _PasoHorizontal extends StatelessWidget {
  const _PasoHorizontal({
    required this.paso,
    required this.antes,
    required this.despues,
    required this.abierto,
    required this.onTap,
  });

  final PasoGuia paso;

  /// El color de la línea a cada lado (null: no hay nada de ese lado).
  final Color? antes;
  final Color? despues;
  final bool abierto;
  final VoidCallback? onTap;

  static Widget _linea(Color? color) => Expanded(
    child: SizedBox(
      height: 3,
      child: color == null ? null : ColoredBox(color: color),
    ),
  );

  @override
  Widget build(BuildContext context) => Semantics(
    button: onTap != null,
    expanded: onTap == null ? null : abierto,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(Ipesa.radio),
      child: Column(
        children: [
          Row(
            children: [
              _linea(antes),
              _Punto(paso: paso, abierto: abierto),
              _linea(despues),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 8, 6, 4),
            child: _Textos(paso, centrado: true),
          ),
        ],
      ),
    ),
  );
}

class _PasoVertical extends StatelessWidget {
  const _PasoVertical({
    required this.paso,
    required this.foto,
    required this.ultimo,
    required this.haciaPendiente,
    required this.abierto,
    required this.onTap,
  });

  final PasoGuia paso;
  final Widget? foto;
  final bool ultimo;
  final bool haciaPendiente;
  final bool abierto;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: onTap != null,
    expanded: onTap == null ? null : abierto,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(Ipesa.radio),
      child: Stack(
        children: [
          if (!ultimo)
            Positioned(
              left: _Punto.lado / 2 - 1.5,
              top: _Punto.lado,
              bottom: 0,
              width: 3,
              child: ColoredBox(
                color: haciaPendiente ? Ipesa.borde : Ipesa.negro,
              ),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Punto(paso: paso, abierto: abierto),
              const SizedBox(width: 12),
              Expanded(
                child: Padding(
                  padding: EdgeInsets.only(top: 6, bottom: ultimo ? 0 : 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: _Textos(paso)),
                          ?foto,
                        ],
                      ),
                      if (abierto) ...[
                        const SizedBox(height: 8),
                        _Detalle(paso: paso),
                      ],
                    ],
                  ),
                ),
              ),
              if (onTap != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Icon(
                    abierto ? Icons.expand_less : Icons.expand_more,
                    color: Ipesa.textoSuave,
                  ),
                ),
            ],
          ),
        ],
      ),
    ),
  );
}

/// Lo que se abre al tocar un paso.
class _Detalle extends StatelessWidget {
  const _Detalle({required this.paso});

  final PasoGuia paso;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: const BoxDecoration(
      color: Ipesa.fondo,
      border: Border(left: BorderSide(color: Ipesa.verde, width: 4)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 36,
          runSpacing: 10,
          children: [
            for (final (etiqueta, valor) in paso.datos)
              if (valor.isNotEmpty)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      etiqueta,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Ipesa.textoSuave,
                      ),
                    ),
                    Text(
                      valor,
                      style: const TextStyle(fontSize: 15, color: Ipesa.texto),
                    ),
                  ],
                ),
          ],
        ),
        if (paso.nota.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(
            paso.nota,
            style: const TextStyle(fontSize: 14, color: Ipesa.etiqueta),
          ),
        ],
        if (paso.fecha == null)
          const Padding(
            padding: EdgeInsets.only(top: 10),
            child: Text(
              'La hora de este paso no se guarda.',
              style: TextStyle(fontSize: 13, color: Ipesa.textoSuave),
            ),
          ),
      ],
    ),
  );
}
