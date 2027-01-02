/// Una agencia de transporte o encomiendas, de referencia en el mapa general
/// (pestaña "Agencias" de la base).
class Agencia {
  const Agencia({
    required this.nombre,
    required this.lat,
    required this.lng,
    this.direccion = '',
    this.distrito = '',
    this.telefono = '',
    this.destinos = '',
  });

  final String nombre;
  final String direccion;
  final String distrito;
  final String telefono;

  /// Las ciudades a las que lleva, como están escritas en la base.
  final String destinos;
  final double lat;
  final double lng;

  /// "Av. México 333, La Victoria".
  String get donde =>
      [direccion, distrito].where((t) => t.isNotEmpty).join(', ');

  /// Lleva a cualquier ciudad, aunque no las nombre.
  bool get aTodoElPais =>
      RegExp(r'todo el pais|red nacional').hasMatch(_plano(destinos));

  Uri get enGoogleMaps => Uri.https('www.google.com', '/maps/search/', {
    'api': '1',
    'query': '$lat,$lng',
  });

  Uri get llamada =>
      Uri(scheme: 'tel', path: telefono.replaceAll(RegExp(r'[^0-9+]'), ''));

  factory Agencia.fromJson(Map<String, dynamic> json) => Agencia(
    nombre: json['nombre'] as String,
    direccion: json['direccion'] as String? ?? '',
    distrito: json['distrito'] as String? ?? '',
    telefono: json['telefono'] as String? ?? '',
    destinos: json['destinos'] as String? ?? '',
    lat: (json['lat'] as num).toDouble(),
    lng: (json['lng'] as num).toDouble(),
  );
}

/// En minúsculas y sin tildes, para buscar.
String _plano(String texto) {
  const con = 'áéíóúüñ', sin = 'aeiouun';
  return texto.toLowerCase().split('').map((c) {
    final i = con.indexOf(c);
    return i < 0 ? c : sin[i];
  }).join();
}

/// Las agencias con [texto] en el nombre, la dirección o los destinos y,
/// aparte, las que van a todo el país: si se busca una ciudad también
/// sirven, aunque no la nombren.
({List<Agencia> encontradas, List<Agencia> aTodoElPais}) buscarAgencias(
  List<Agencia> agencias,
  String texto, {
  String? distrito,
}) {
  final q = _plano(texto.trim());
  final lista = [
    for (final a in agencias)
      if (distrito == null || a.distrito == distrito) a,
  ]..sort((a, b) => _plano(a.nombre).compareTo(_plano(b.nombre)));
  if (q.isEmpty) return (encontradas: lista, aTodoElPais: const []);
  final encontradas = [
    for (final a in lista)
      if (_plano('${a.nombre} ${a.direccion} ${a.destinos}').contains(q)) a,
  ];
  final esCiudad =
      agencias.any((a) => _plano(a.destinos).contains(q)) ||
      encontradas.isEmpty;
  return (
    encontradas: encontradas,
    aTodoElPais: [
      if (esCiudad)
        for (final a in lista)
          if (a.aTodoElPais && !encontradas.contains(a)) a,
    ],
  );
}
