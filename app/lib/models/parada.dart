import 'estado_guia.dart';
import 'guia.dart';

/// Unos 40 m: dos puntos así de cerca son el mismo sitio.
const _cerca = 0.0004;

bool mismoSitio(double lat1, double lng1, double lat2, double lng2) =>
    (lat1 - lat2).abs() < _cerca && (lng1 - lng2).abs() < _cerca;

/// Un sitio donde un transportista cerró guías (entregadas o rechazadas).
class Parada {
  Parada._(this.numero, this.guias);

  /// El orden en que llegó, el mismo en el mapa y en la lista. Null si sus
  /// guías se cerraron sin ubicación: no sale en el mapa.
  final int? numero;

  /// De la primera que cerró ahí a la última.
  final List<Guia> guias;

  double get lat => guias.first.cierreLat!;
  double get lng => guias.first.cierreLng!;

  DateTime get desde => cuandoCerro(guias.first);
  DateTime get hasta => cuandoCerro(guias.last);

  /// A quiénes, sin repetir.
  List<String> get clientes => {
    for (final g in guias)
      if (g.destinatario.trim().isNotEmpty) g.destinatario.trim(),
  }.toList();
}

DateTime cuandoCerro(Guia g) => g.fechaCierre ?? g.fechaActualizacion;

/// Las paradas de un transportista en orden de llegada, una por sitio; al
/// final, las que no tienen ubicación (una por cliente).
List<Parada> paradasDe(Iterable<Guia> guias) {
  final cerradas =
      guias
          .where((g) => g.estado.esCerrada && g.estado != EstadoGuia.despachado)
          .toList()
        ..sort((a, b) => cuandoCerro(a).compareTo(cuandoCerro(b)));
  final sitios = <List<Guia>>[];
  final sinUbicacion = <String, List<Guia>>{};
  for (final g in cerradas) {
    if (!g.tieneUbicacionCierre) {
      sinUbicacion.putIfAbsent(g.destinatario.trim(), () => []).add(g);
      continue;
    }
    final sitio = sitios.where((s) {
      final p = s.first;
      return mismoSitio(p.cierreLat!, p.cierreLng!, g.cierreLat!, g.cierreLng!);
    }).firstOrNull;
    sitio == null ? sitios.add([g]) : sitio.add(g);
  }
  return [
    for (final (i, s) in sitios.indexed) Parada._(i + 1, s),
    for (final s in sinUbicacion.values) Parada._(null, s),
  ];
}
