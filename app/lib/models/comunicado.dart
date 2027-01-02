/// Un comunicado para el equipo comercial: una imagen (anuncio) que el
/// administrador o el encargado publican en Rastrear guía. Puede haber
/// varios o ninguno.
class Comunicado {
  const Comunicado({
    required this.id,
    this.publicadoPor = '',
    this.fechaPublicacion,
    this.hasta = '',
    this.vigente = true,
  });

  final String id;
  final String publicadoPor;
  final DateTime? fechaPublicacion;

  /// Último día en que se muestra ("2026-12-31"); vacío: sin fecha de fin.
  final String hasta;

  /// false si ya pasó su fecha "hasta" (solo el panel los ve).
  final bool vigente;

  factory Comunicado.fromJson(Map<String, dynamic> json) => Comunicado(
    id: '${json['id'] ?? ''}',
    publicadoPor: '${json['publicado_por'] ?? ''}',
    fechaPublicacion: DateTime.tryParse('${json['fecha_publicacion'] ?? ''}'),
    hasta: '${json['hasta'] ?? ''}',
    vigente: json['vigente'] != false,
  );
}
