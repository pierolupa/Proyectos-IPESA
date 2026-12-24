/// El peso en kg como lo escriben: "0.3", "0,3", "1,200" (mil doscientos).
/// null si no es un número mayor que cero.
double? pesoEscrito(String texto) {
  var t = texto.trim().toLowerCase();
  t = t.replaceFirst(RegExp(r'\s*(kgs?|kilos?)\.?$'), '');
  t = RegExp(r'^[1-9]\d{0,2}(,\d{3})+(\.\d+)?$').hasMatch(t)
      ? t.replaceAll(',', '')
      : t.replaceFirst(',', '.');
  if (!RegExp(r'^(\d+(\.\d+)?|\.\d+)$').hasMatch(t)) return null;
  final n = double.parse(t);
  return n >= 0.001 && n <= 99999 ? n : null;
}

/// Los bultos: un entero mayor que cero; null si no lo es.
int? bultosEscritos(String texto) {
  final n = pesoEscrito(texto);
  return n != null && n == n.roundToDouble() && n <= 9999 ? n.toInt() : null;
}

/// "0.3", "15": sin decimales de más.
String numeroCorto(num n) => n == n.roundToDouble() ? '${n.toInt()}' : '$n';

/// Una guía de una hoja de despachos: "Despachos Ate" (solo las que no están
/// en la app), "Despacho Santa Clara" (todas) o los traslados que cada
/// almacén manda con un transporte de fuera ("Traslado proveedor"). Solo se sabe que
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
    this.bultos,
    this.peso,
    this.destino = '',
    this.almacenTraslado = '',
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

  /// De qué hoja viene: 'ate', 'santa_clara' o 'traslado'.
  final String origen;

  /// Solo en los traslados: lo anotado en la guía (B y P); null si no se
  /// puso.
  final int? bultos;
  final double? peso;

  /// Solo en los traslados: el punto de llegada.
  final String destino;

  /// Solo en los traslados: la cuenta que lo mandó ("Almacen Chiclayo").
  final String almacenTraslado;

  bool get esSantaClara => origen == 'santa_clara';
  bool get esTraslado => origen == 'traslado';

  String get bultosTexto => switch (bultos) {
    null => '',
    1 => '1 bulto',
    final n => '$n bultos',
  };
  String get pesoTexto => peso == null ? '' : '${numeroCorto(peso!)} kg';

  /// "2 bultos · 15 kg" (lo que se tenga).
  String get medidas =>
      [bultosTexto, pesoTexto].where((t) => t.isNotEmpty).join(' · ');

  /// Nombre de la hoja, para mostrarlo ("Despacho Santa Clara").
  String get hoja => esTraslado
      ? 'Traslado proveedor'
      : esSantaClara
      ? 'Despacho Santa Clara'
      : 'Despachos Ate';

  /// Si la hoja trajo la hora (sin hora llega a las 00:00:00 de Perú).
  bool get tieneHora {
    final peru = fecha.toUtc().subtract(const Duration(hours: 5));
    return peru.hour != 0 || peru.minute != 0 || peru.second != 0;
  }

  /// El almacén del que salió (en los traslados, su sede: "Chiclayo").
  String get almacen => esTraslado
      ? almacenTraslado.trim().replaceFirst(
          RegExp(r'^almac[eé]n\s+', caseSensitive: false),
          '',
        )
      : esSantaClara
      ? 'Almacen Santa Clara'
      : 'Almacen Ate';

  factory Despacho.fromJson(Map<String, dynamic> json) => Despacho(
    numeroGuia: json['numero_guia'] as String? ?? '',
    cliente: json['cliente'] as String? ?? '',
    fecha: DateTime.parse(json['fecha'] as String),
    numeroPedido: json['numero_pedido'] as String? ?? '',
    numeroEntrega: json['numero_entrega'] as String? ?? '',
    sucursal: json['sucursal'] as String? ?? '',
    transporte: json['transporte'] as String? ?? '',
    origen: json['origen'] as String? ?? 'ate',
    bultos: (json['bultos'] as num?)?.toInt(),
    peso: (json['peso'] as num?)?.toDouble(),
    destino: json['destino'] as String? ?? '',
    almacenTraslado: json['almacen'] as String? ?? '',
  );
}
