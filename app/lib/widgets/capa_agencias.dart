import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../models/agencia.dart';
import '../state/app_state.dart';
import '../theme.dart';

/// Las agencias de transporte como casitas pequeñas, para saber cuáles hay
/// cerca. Van debajo de las guías; al tocar una (o pasar el mouse) sale su
/// nombre y dirección, y de cerca el nombre se lee sin tocarlo. Las que
/// quedarían encimadas se juntan en un círculo con cuántas son: al tocarlo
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
    final tamano = cuantas < 10 ? 24.0 : 30.0;
    return Tooltip(
      message: [
        '$cuantas agencias',
        for (final a in agencias.take(8)) a.nombre,
        if (cuantas > 8) '… y ${cuantas - 8} más',
      ].join('\n'),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _verAgencias(context, agencias),
        child: Center(
          child: Container(
            width: tamano,
            height: tamano,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: PuntoAgencia.color,
              shape: BoxShape.circle,
              border: Border.all(color: Ipesa.negro, width: 1.5),
            ),
            child: Text(
              '$cuantas',
              style: const TextStyle(
                fontSize: 12,
                height: 1,
                fontWeight: FontWeight.w800,
                color: Ipesa.negro,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Las agencias de un círculo, con su dirección.
void _verAgencias(BuildContext context, List<Agencia> agencias) {
  final orden = [...agencias]
    ..sort((a, b) => a.nombre.toLowerCase().compareTo(b.nombre.toLowerCase()));
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (hoja) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              '${orden.length} agencias en esta zona',
              style: Theme.of(hoja).textTheme.titleMedium,
            ),
          ),
          for (final a in orden)
            ListTile(
              dense: true,
              minLeadingWidth: 24,
              leading: const PuntoAgencia(tamano: 24),
              title: Text(
                a.nombre,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: a.donde.isEmpty ? null : Text(a.donde),
            ),
        ],
      ),
    ),
  );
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
      ].where((t) => t.isNotEmpty).join('\n'),
      triggerMode: TooltipTriggerMode.tap,
      showDuration: const Duration(seconds: 4),
      child: SizedBox.square(
        dimension: zona,
        child: Center(child: PuntoAgencia(tamano: tamano)),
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

/// La marca de una agencia, en el mapa y en su leyenda: una tiendita.
class PuntoAgencia extends StatelessWidget {
  const PuntoAgencia({super.key, this.tamano = 16});

  /// Ámbar: no se confunde con los almacenes (blanco), las guías (blanco y
  /// negro) ni las unidades (verde).
  static const color = Color(0xFFFFB938);

  final double tamano;

  @override
  Widget build(BuildContext context) => Container(
    width: tamano,
    height: tamano,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(tamano * .22),
      border: Border.all(color: Ipesa.negro, width: tamano < 18 ? 0 : 1),
    ),
    child: Icon(
      Icons.storefront_rounded,
      size: tamano * .72,
      color: Ipesa.negro,
    ),
  );
}
