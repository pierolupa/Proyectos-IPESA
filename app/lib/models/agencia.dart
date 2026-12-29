/// Una agencia de transporte o encomiendas, de referencia en el mapa general
/// (pestaña "Agencias" de la base).
class Agencia {
  const Agencia({
    required this.nombre,
    required this.lat,
    required this.lng,
    this.direccion = '',
    this.distrito = '',
  });

  final String nombre;
  final String direccion;
  final String distrito;
  final double lat;
  final double lng;

  /// "Av. México 333, La Victoria".
  String get donde =>
      [direccion, distrito].where((t) => t.isNotEmpty).join(', ');

  factory Agencia.fromJson(Map<String, dynamic> json) => Agencia(
    nombre: json['nombre'] as String,
    direccion: json['direccion'] as String? ?? '',
    distrito: json['distrito'] as String? ?? '',
    lat: (json['lat'] as num).toDouble(),
    lng: (json['lng'] as num).toDouble(),
  );
}
