import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' hide Path;
import 'package:provider/provider.dart';

import '../models/agencia.dart';
import '../state/app_state.dart';
import '../theme.dart';
import 'agencias_sheet.dart';

/// Las agencias de transporte como casitas pequeñas, para saber cuáles hay
/// cerca. Van debajo de las guías; al tocar una sale su ficha (dirección,
/// teléfono y destinos), y de cerca el nombre se lee sin tocarla. Las que
/// quedarían encimadas se juntan en una casa con cuántas son: al tocarla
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
              width: _Grupo.zona,
              height: _Grupo.zona,
              child: _Grupo(g.agencias),
            )
          else
            Marker(
              point: LatLng(g.agencias.single.lat, g.agencias.single.lng),
              width: _conNombre.contains(g) ? 130 : _Punto.zona,
              height: _conNombre.contains(g) ? 56 : _Punto.zona,
              child: _Punto(
                agencia: g.agencias.single,
                // De lejos, más chico.
                tamano: camara.zoom < 14 ? 18 : 22,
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
                  PuntoAgencia(tamano: 20),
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
  double distancia = 36,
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

  static const double zona = 36;

  @override
  Widget build(BuildContext context) {
    final cuantas = agencias.length;
    final tamano = cuantas < 10 ? 28.0 : 34.0;
    return Tooltip(
      message: [
        '$cuantas agencias',
        for (final a in agencias.take(8)) a.nombre,
        if (cuantas > 8) '… y ${cuantas - 8} más',
      ].join('\n'),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => verAgencias(context, agencias),
        child: Center(
          child: PuntoAgencia(tamano: tamano, cantidad: cuantas),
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

  /// Lo que se puede tocar: más que el punto, para el dedo.
  static const double zona = 32;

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
          child: Center(child: PuntoAgencia(tamano: tamano)),
        ),
      ),
    );
    if (!conNombre) return punto;
    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.center,
      children: [
        punto,
        Positioned(
          top: 41,
          child: IgnorePointer(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 130),
              child: Text(
                agencia.nombre,
                maxLines: 1,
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
        ),
      ],
    );
  }
}

/// La marca de una agencia, en el mapa y en su leyenda: una casita ámbar. Si
/// son varias juntas, lleva cuántas en vez de la puerta.
class PuntoAgencia extends StatelessWidget {
  const PuntoAgencia({super.key, this.tamano = 16, this.cantidad = 1});

  /// Ámbar: no se confunde con los almacenes (blanco), las guías (blanco y
  /// negro) ni las unidades (verde).
  static const color = Color(0xFFFFB938);

  final double tamano;
  final int cantidad;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: tamano,
    child: CustomPaint(
      painter: _Casa(conPuerta: cantidad < 2),
      child: cantidad < 2
          ? null
          : Align(
              // En el cuerpo de la casa, debajo del techo.
              alignment: const Alignment(0, .52),
              child: Text(
                '$cantidad',
                style: const TextStyle(
                  fontSize: 12.5,
                  height: 1,
                  fontWeight: FontWeight.w800,
                  color: Ipesa.negro,
                ),
              ),
            ),
    ),
  );
}

class _Casa extends CustomPainter {
  const _Casa({required this.conPuerta});

  final bool conPuerta;

  @override
  void paint(Canvas canvas, Size size) {
    final (w, h) = (size.width, size.height);
    final casa = Path()
      ..moveTo(w * .5, h * .04)
      ..lineTo(w * .98, h * .45)
      ..lineTo(w * .86, h * .45)
      ..lineTo(w * .86, h * .97)
      ..lineTo(w * .14, h * .97)
      ..lineTo(w * .14, h * .45)
      ..lineTo(w * .02, h * .45)
      ..close();
    final borde = Paint()
      ..color = Ipesa.negro
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 3;
    // El borde va por detrás: separa la casa del mapa sin achicarla.
    canvas
      ..drawPath(casa, borde)
      ..drawPath(casa, Paint()..color = PuntoAgencia.color);
    if (!conPuerta) return;
    canvas.drawRect(
      Rect.fromLTRB(w * .39, h * .58, w * .61, h * .97),
      Paint()..color = Ipesa.negro,
    );
  }

  @override
  bool shouldRepaint(_Casa anterior) => anterior.conPuerta != conPuerta;
}
