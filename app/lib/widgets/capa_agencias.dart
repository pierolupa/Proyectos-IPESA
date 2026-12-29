import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../models/agencia.dart';
import '../state/app_state.dart';
import '../theme.dart';

/// Las agencias de transporte como puntos pequeños, para saber cuáles hay
/// cerca. Van debajo de las guías; al tocar uno (o pasar el mouse) sale su
/// nombre y dirección, y de cerca el nombre se lee sin tocarlo.
class CapaAgencias extends StatefulWidget {
  const CapaAgencias({super.key});

  @override
  State<CapaAgencias> createState() => _CapaAgenciasState();
}

class _CapaAgenciasState extends State<CapaAgencias> {
  /// Desde aquí hay sitio para los nombres.
  static const _zoomNombres = 16.5;

  @override
  void initState() {
    super.initState();
    context.read<AppState>().cargarAgencias();
  }

  /// Las que muestran su nombre: si dos están pegadas, solo una, para que no
  /// se encimen (el otro sale al tocarla o al acercarse más).
  static Set<Agencia> _conNombre(List<Agencia> agencias, MapCamera camara) {
    final puestos = <Agencia, Offset>{};
    for (final a in agencias) {
      final p = camara.projectAtZoom(LatLng(a.lat, a.lng));
      final libre = puestos.values.every(
        (o) => (o.dx - p.dx).abs() > 120 || (o.dy - p.dy).abs() > 24,
      );
      if (libre) puestos[a] = p;
    }
    return puestos.keys.toSet();
  }

  @override
  Widget build(BuildContext context) {
    final agencias = context.select((AppState app) => app.agencias);
    final camara = MapCamera.of(context);
    final zoom = camara.zoom;
    final nombres = zoom < _zoomNombres
        ? const <Agencia>{}
        : _conNombre(agencias, camara);
    // De lejos más chicos, para que no se hagan una mancha.
    final tamano = zoom < 12 ? 6.0 : (zoom < 14 ? 8.0 : 11.0);
    return MarkerLayer(
      markers: [
        for (final a in agencias)
          Marker(
            point: LatLng(a.lat, a.lng),
            width: nombres.contains(a) ? 130 : _Punto.zona,
            height: nombres.contains(a) ? 44 : _Punto.zona,
            child: _Punto(
              agencia: a,
              tamano: tamano,
              conNombre: nombres.contains(a),
            ),
          ),
      ],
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
          top: 31,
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

/// La marca de una agencia, en el mapa y en su leyenda.
class PuntoAgencia extends StatelessWidget {
  const PuntoAgencia({super.key, this.tamano = 10});

  /// Ámbar: no se confunde con las guías (blanco y negro) ni con las
  /// unidades (verde).
  static const color = Color(0xFFFFB938);

  final double tamano;

  @override
  Widget build(BuildContext context) => Container(
    width: tamano,
    height: tamano,
    decoration: BoxDecoration(
      color: color,
      shape: BoxShape.circle,
      border: Border.all(color: Ipesa.negro, width: tamano < 8 ? .5 : 1.5),
    ),
  );
}
