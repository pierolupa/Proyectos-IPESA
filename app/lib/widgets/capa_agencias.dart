import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' hide Path;
import 'package:provider/provider.dart';

import '../models/agencia.dart';
import '../state/app_state.dart';
import '../theme.dart';
import 'agencias_sheet.dart';

/// Las agencias de transporte como pines naranjas, para saber cuáles hay
/// cerca: la punta señala el sitio. Van debajo de las guías; al tocar una sale su ficha (dirección,
/// teléfono y destinos), y de cerca el nombre se lee sin tocarla. Las que
/// quedarían encimadas se juntan en un pin con cuántas son: al tocarlo
/// sale la lista, y al acercar el mapa se van separando.
class CapaAgencias extends StatefulWidget {
  const CapaAgencias({super.key});

  @override
  State<CapaAgencias> createState() => _CapaAgenciasState();
}

class _CapaAgenciasState extends State<CapaAgencias> {
  /// Desde aquí hay sitio para los nombres.
  static const _zoomNombres = 16.5;

  List<Agencia>? _deAgencias;
  double? _deZoom;
  List<GrupoAgencias> _grupos = const [];
  Set<GrupoAgencias> _conNombre = const {};

  @override
  void initState() {
    super.initState();
    context.read<AppState>().cargarAgencias();
  }

  /// Mover el mapa no cambia los grupos: solo el zoom o la lista.
  void _agrupar(List<Agencia> agencias, MapCamera camara) {
    if (identical(agencias, _deAgencias) && camara.zoom == _deZoom) return;
    _deAgencias = agencias;
    _deZoom = camara.zoom;
    _grupos = agruparAgencias(
      agencias,
      (a) => camara.projectAtZoom(LatLng(a.lat, a.lng)),
    );
    _conNombre = {};
    if (camara.zoom < _zoomNombres) return;
    // Si dos nombres se encimarían, solo uno.
    for (final g in _grupos.where((g) => g.agencias.length == 1)) {
      final libre = _conNombre.every(
        (o) =>
            (o.centro.dx - g.centro.dx).abs() > 120 ||
            (o.centro.dy - g.centro.dy).abs() > 24,
      );
      if (libre) _conNombre.add(g);
    }
  }

  @override
  Widget build(BuildContext context) {
    final agencias = context.select((AppState app) => app.agencias);
    final camara = MapCamera.of(context);
    _agrupar(agencias, camara);
    return MarkerLayer(
      markers: [
        for (final g in _grupos)
          if (g.agencias.length > 1)
            Marker(
              point: camara.unprojectAtZoom(g.centro),
              alignment: Alignment.topCenter,
              width: _Grupo.zona,
              height: _Grupo.zona,
              child: _Grupo(g.agencias),
            )
          else
            Marker(
              point: LatLng(g.agencias.single.lat, g.agencias.single.lng),
              alignment: Alignment.topCenter,
              width: _Punto.zona,
              height: _Punto.zona,
              child: _Punto(
                agencia: g.agencias.single,
                // De lejos, más chico.
                tamano: camara.zoom < 14 ? 30 : 36,
                conNombre: _conNombre.contains(g),
              ),
            ),
      ],
    );
  }
}

/// El botón del mapa para buscar agencias por nombre o destino. La que se
/// elija queda al centro del mapa.
class BotonAgencias extends StatelessWidget {
  const BotonAgencias({super.key});

  @override
  Widget build(BuildContext context) {
    final agencias = context.select((AppState app) => app.agencias);
    if (agencias.isEmpty) return const SizedBox.shrink();
    return Align(
      alignment: Alignment.topRight,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Material(
          color: Ipesa.negro.withValues(alpha: .85),
          borderRadius: BorderRadius.circular(Ipesa.radio),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () async {
              final mapa = MapController.of(context);
              final a = await elegirAgencia(context, agencias);
              if (a != null && context.mounted) {
                mapa.move(LatLng(a.lat, a.lng), 18);
              }
            },
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  PuntoAgencia(tamano: 24),
                  SizedBox(width: 8),
                  Text(
                    'Buscar agencia',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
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
}

/// Agencias que en el mapa caen casi en el mismo sitio.
class GrupoAgencias {
  GrupoAgencias(this.agencias, this.centro);

  final List<Agencia> agencias;

  /// En píxeles del mapa, al zoom con el que se agrupó.
  final Offset centro;
}

/// Junta las que quedarían a menos de [distancia] píxeles, siempre los dos
/// grupos más cercanos primero, hasta que ninguno se encime con otro.
List<GrupoAgencias> agruparAgencias(
  List<Agencia> agencias,
  Offset Function(Agencia) enPixeles, {
  double distancia = 40,
}) {
  final grupos = [
    for (final a in agencias) GrupoAgencias([a], enPixeles(a)),
  ];
  while (true) {
    var menor = distancia;
    (int, int)? par;
    for (var i = 0; i < grupos.length; i++) {
      for (var j = i + 1; j < grupos.length; j++) {
        final d = (grupos[i].centro - grupos[j].centro).distance;
        if (d < menor) {
          menor = d;
          par = (i, j);
        }
      }
    }
    if (par == null) return grupos;
    final b = grupos.removeAt(par.$2), a = grupos[par.$1];
    final (na, nb) = (a.agencias.length, b.agencias.length);
    grupos[par.$1] = GrupoAgencias([
      ...a.agencias,
      ...b.agencias,
    ], (a.centro * na.toDouble() + b.centro * nb.toDouble()) / (na + nb + 0.0));
  }
}

/// Varias agencias juntas: cuántas son y, al tocar, cuáles.
class _Grupo extends StatelessWidget {
  const _Grupo(this.agencias);

  final List<Agencia> agencias;

  static const double zona = 44;

  @override
  Widget build(BuildContext context) {
    final cuantas = agencias.length;
    return Tooltip(
      message: [
        '$cuantas agencias',
        for (final a in agencias.take(8)) a.nombre,
        if (cuantas > 8) '… y ${cuantas - 8} más',
      ].join('\n'),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => verAgencias(context, agencias),
        child: Align(
          alignment: Alignment.bottomCenter,
          child: PuntoAgencia(tamano: 40, cantidad: cuantas),
        ),
      ),
    );
  }
}

class _Punto extends StatelessWidget {
  const _Punto({
    required this.agencia,
    required this.tamano,
    required this.conNombre,
  });

  final Agencia agencia;
  final double tamano;
  final bool conNombre;

  /// Lo que se puede tocar: más que el pin, para el dedo.
  static const double zona = 36;

  @override
  Widget build(BuildContext context) {
    final punto = Tooltip(
      message: [
        agencia.nombre,
        agencia.donde,
        if (agencia.destinos.isNotEmpty) 'Destinos: ${agencia.destinos}',
      ].where((t) => t.isNotEmpty).join('\n'),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => verAgencias(context, [agencia]),
        child: SizedBox.square(
          dimension: zona,
          child: Align(
            alignment: Alignment.bottomCenter,
            child: PuntoAgencia(tamano: tamano),
          ),
        ),
      ),
    );
    if (!conNombre) return punto;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        punto,
        // Debajo de la punta, más ancho que el pin.
        Positioned(
          top: zona + 3,
          left: (zona - 130) / 2,
          width: 130,
          child: IgnorePointer(
            child: Text(
              agencia.nombre,
              maxLines: 1,
              textAlign: TextAlign.center,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 11,
                height: 1.1,
                fontWeight: FontWeight.w600,
                color: PuntoAgencia.color,
                shadows: [
                  Shadow(color: Ipesa.negro, blurRadius: 3),
                  Shadow(color: Ipesa.negro, blurRadius: 3),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// La marca de una agencia, en el mapa y en su leyenda: un pin naranja con un
/// local adentro. Si son varias juntas, lleva cuántas en la esquina.
class PuntoAgencia extends StatelessWidget {
  const PuntoAgencia({super.key, this.tamano = 18, this.cantidad = 1});

  /// Naranja: no se confunde con los almacenes (blanco), las guías (blanco y
  /// negro) ni las unidades (verde).
  static const color = Color(0xFFFF9A2E);

  final double tamano;
  final int cantidad;

  @override
  Widget build(BuildContext context) {
    final pin = SizedBox.square(
      dimension: tamano,
      child: const CustomPaint(painter: _Pin()),
    );
    if (cantidad < 2) return pin;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        pin,
        Positioned(
          top: -2,
          left: tamano * .56,
          child: Container(
            height: 16,
            constraints: const BoxConstraints(minWidth: 16),
            padding: const EdgeInsets.symmetric(horizontal: 3),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: const Color(0xFFB83A00),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Colors.white, width: 1.5),
            ),
            child: Text(
              '$cantidad',
              style: const TextStyle(
                fontSize: 10.5,
                height: 1,
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// El pin, dibujado sobre un cuadro de 64 × 64 con la punta abajo al centro.
class _Pin extends CustomPainter {
  const _Pin();

  static final _globo = Path()
    ..moveTo(32, 63)
    ..cubicTo(28, 54, 8, 46, 8, 26)
    ..arcToPoint(const Offset(56, 26), radius: const Radius.circular(24))
    ..cubicTo(56, 46, 36, 54, 32, 63)
    ..close();

  static final _brillo = Path()
    ..moveTo(13, 22)
    ..arcToPoint(const Offset(41, 7), radius: const Radius.circular(20))
    ..arcToPoint(
      const Offset(13, 22),
      radius: const Radius.circular(28),
      clockwise: false,
    )
    ..close();

  static final _techo = Path()
    ..moveTo(32, 10.5)
    ..lineTo(49.5, 26)
    ..lineTo(48, 29)
    ..lineTo(16, 29)
    ..lineTo(14.5, 26)
    ..close();

  /// La mitad del techo que queda en sombra.
  static final _techoSombra = Path()
    ..moveTo(32, 10.5)
    ..lineTo(49.5, 26)
    ..lineTo(48, 29)
    ..lineTo(32, 29)
    ..close();

  static final _naranja = Paint()
    ..shader = const RadialGradient(
      center: Alignment(-.3, -.5),
      radius: .9,
      colors: [Color(0xFFFFC98A), PuntoAgencia.color, Color(0xFFE86500)],
      stops: [0, .45, 1],
    ).createShader(const Rect.fromLTRB(8, 2, 56, 63));

  static final _pared = Paint()
    ..shader = const LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [Colors.white, Color(0xFFFFE6CC)],
    ).createShader(const Rect.fromLTRB(19, 25, 45, 43));

  @override
  void paint(Canvas canvas, Size size) {
    final negro = Paint()..color = Ipesa.negro;
    canvas
      ..save()
      ..scale(size.width / 64, size.height / 64)
      // Sombra en el suelo.
      ..drawOval(
        Rect.fromCenter(center: const Offset(32, 61.5), width: 24, height: 7),
        Paint()..color = Colors.black.withValues(alpha: .4),
      )
      ..drawPath(
        _globo,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = 5,
      )
      ..drawPath(_globo, _naranja)
      ..drawPath(_brillo, Paint()..color = Colors.white.withValues(alpha: .5))
      // El costado del local.
      ..drawRect(
        const Rect.fromLTRB(45, 28, 48.5, 43),
        Paint()..color = const Color(0xFFB34A00),
      )
      ..drawRect(const Rect.fromLTRB(19, 25, 45, 43), _pared)
      ..drawPath(_techo, Paint()..color = const Color(0xFF2B3238))
      ..drawPath(_techoSombra, negro)
      ..drawRect(const Rect.fromLTRB(24.5, 32, 39.5, 43), negro);
    // La cortina de la puerta.
    final raya = Paint()
      ..color = const Color(0xFF8A949C)
      ..strokeWidth = 1;
    for (final y in const [35.5, 39.0]) {
      canvas.drawLine(Offset(24.5, y), Offset(39.5, y), raya);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Pin anterior) => false;
}
