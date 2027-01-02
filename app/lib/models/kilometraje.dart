/// El kilometraje de un transportista en un día (pestaña "Kilometraje" de
/// la hoja; ver backend/src/kilometraje.js).
class RegistroKm {
  const RegistroKm({
    required this.dia,
    required this.transportista,
    required this.inicial,
    this.horaInicial = '',
    this.finalKm,
    this.horaFinal = '',
    this.corregidoPor = '',
  });

  factory RegistroKm.fromJson(Map<String, dynamic> json) => RegistroKm(
    dia: json['dia'] as String,
    transportista: json['transportista'] as String? ?? '',
    inicial: (json['km_inicial'] as num).toInt(),
    horaInicial: json['hora_inicial'] as String? ?? '',
    finalKm: (json['km_final'] as num?)?.toInt(),
    horaFinal: json['hora_final'] as String? ?? '',
    corregidoPor: json['corregido_por'] as String? ?? '',
  );

  /// "2026-12-23", el día en Perú.
  final String dia;
  final String transportista;
  final int inicial;
  final String horaInicial;

  /// null: todavía no lo pone.
  final int? finalKm;
  final String horaFinal;
  final String corregidoPor;

  int? get recorrido => finalKm == null ? null : finalKm! - inicial;
}

/// Lo que la app le pide ahora.
enum PasoKm {
  /// El final de un día anterior que quedó sin cerrar: va primero.
  finalPendiente,

  /// El inicial de hoy.
  inicial,

  /// El final de hoy.
  finalHoy,
}

/// Cómo va el transportista hoy con su kilometraje.
class JornadaKm {
  const JornadaKm({
    required this.aplica,
    this.dia = '',
    this.hoy,
    this.pendiente,
    this.ultimoDia,
    this.ultimoKm,
  });

  factory JornadaKm.fromJson(Map<String, dynamic> json) {
    RegistroKm? registro(Object? r) =>
        r is Map<String, dynamic> ? RegistroKm.fromJson(r) : null;
    final ultimo = json['ultimo'] as Map<String, dynamic>?;
    return JornadaKm(
      aplica: json['aplica'] as bool,
      dia: json['dia'] as String? ?? '',
      hoy: registro(json['hoy']),
      pendiente: registro(json['pendiente']),
      ultimoDia: ultimo?['dia'] as String?,
      ultimoKm: (ultimo?['km'] as num?)?.toInt(),
    );
  }

  /// A esta cuenta se le pide (a los almaceneros, no).
  final bool aplica;
  final String dia;
  final RegistroKm? hoy;

  /// El día anterior que quedó sin kilometraje final.
  final RegistroKm? pendiente;

  final String? ultimoDia;
  final int? ultimoKm;

  /// Lo que tiene que poner antes de trabajar; null si no le falta nada.
  PasoKm? get falta => hoy != null
      ? null
      : pendiente != null
      ? PasoKm.finalPendiente
      : PasoKm.inicial;
}

/// Los kilometrajes de un día, para el administrador.
class DiaKm {
  const DiaKm({required this.registros, required this.sinEmpezar});

  factory DiaKm.fromJson(Map<String, dynamic> json) => DiaKm(
    registros: [
      for (final r in json['registros'] as List)
        RegistroKm.fromJson(r as Map<String, dynamic>),
    ],
    sinEmpezar: [for (final n in json['sin_empezar'] as List) n as String],
  );

  final List<RegistroKm> registros;

  /// Transportistas activos que ese día no pusieron el inicial.
  final List<String> sinEmpezar;

  int get total => registros.fold(0, (t, r) => t + (r.recorrido ?? 0));
}

/// 84320 → "84 320".
String conMiles(int n) =>
    '$n'.replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ' ');

/// El día de [momento] en Perú (UTC-5 todo el año): "2026-12-23".
String diaPeru(DateTime momento) => momento
    .toUtc()
    .subtract(const Duration(hours: 5))
    .toIso8601String()
    .substring(0, 10);

const _semana = [
  'lunes',
  'martes',
  'miércoles',
  'jueves',
  'viernes',
  'sábado',
  'domingo',
];

/// "2026-12-23" → "miércoles 23".
String nombreDia(String dia) {
  final f = DateTime.parse(dia);
  return '${_semana[f.weekday - 1]} ${f.day}';
}

/// ¿[dia] es el día antes de [hoy]?
bool esAyer(String dia, String hoy) =>
    DateTime.parse('${hoy}T00:00:00Z')
        .difference(DateTime.parse('${dia}T00:00:00Z'))
        .inDays ==
    1;
