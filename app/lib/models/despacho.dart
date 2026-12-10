/// Una guía de una hoja externa de despachos: "Despachos Ate" (solo las que
/// no están en la app) o "Despacho Santa Clara" (todas). Solo se sabe que
/// salió del almacén (no hay seguimiento de la entrega).
class Despacho {
  const Despacho({
    required this.numeroGuia,
    required this.cliente,
    required this.fecha,
    required this.numeroPedido,
    required this.numeroEntrega,
    this.sucursal = '',
    this.transporte = '',
    this.origen = 'ate',
  });

  final String numeroGuia;
  final String cliente;

  /// Fecha y hora en que se registró el despacho.
  final DateTime fecha;
  final String numeroPedido;
  final String numeroEntrega;

  /// Columna "Surcusal ipesa" de la hoja (informativa).
  final String sucursal;

  /// Empresa de transporte a la que se entregó (Natale, Toscano, Amazon...).
  final String transporte;

  /// De qué hoja viene: 'ate' o 'santa_clara'.
  final String origen;

  bool get esSantaClara => origen == 'santa_clara';

  /// Nombre de la hoja, para mostrarlo ("Despacho Santa Clara").
  String get hoja => esSantaClara ? 'Despacho Santa Clara' : 'Despachos Ate';

  /// Si la hoja trajo la hora (sin hora llega a las 00:00:00 de Perú).
  bool get tieneHora {
    final peru = fecha.toUtc().subtract(const Duration(hours: 5));
    return peru.hour != 0 || peru.minute != 0 || peru.second != 0;
  }

  /// El almacén del que salió.
  String get almacen => esSantaClara ? 'Almacen Santa Clara' : 'Almacen Ate';

  factory Despacho.fromJson(Map<String, dynamic> json) => Despacho(
    numeroGuia: json['numero_guia'] as String? ?? '',
    cliente: json['cliente'] as String? ?? '',
    fecha: DateTime.parse(json['fecha'] as String),
    numeroPedido: json['numero_pedido'] as String? ?? '',
    numeroEntrega: json['numero_entrega'] as String? ?? '',
    sucursal: json['sucursal'] as String? ?? '',
    transporte: json['transporte'] as String? ?? '',
    origen: json['origen'] as String? ?? 'ate',
  );
}
