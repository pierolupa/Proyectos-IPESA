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

/// El volumen en m³: "0.5", "1,2", "0.08 m3"; null si no es un número.
double? volumenEscrito(String texto) {
  final n = pesoEscrito(
    texto
        .trim()
        .toLowerCase()
        .replaceFirst(RegExp(r'\s*(m3|m³)$'), '')
        .replaceFirst(',', '.'),
  );
  return n != null && n <= 99999 ? n : null;
}

/// "0.3", "15": sin decimales de más.
String numeroCorto(num n) => n == n.roundToDouble() ? '${n.toInt()}' : '$n';

String textoBultos(int? n) => switch (n) {
  null => '',
  1 => '1 bulto',
  _ => '$n bultos',
};

String textoPeso(double? kg) => kg == null ? '' : '${numeroCorto(kg)} kg';

String textoVolumen(double? m3) => m3 == null ? '' : '${numeroCorto(m3)} m³';

/// "2 bultos · 15 kg · 0.5 m³".
String textoMedidas(int? bultos, double? peso, [double? volumen]) => [
  textoBultos(bultos),
  textoPeso(peso),
  textoVolumen(volumen),
].where((t) => t.isNotEmpty).join(' · ');

String guiasTexto(int n) => n == 1 ? '1 guía' : '$n guías';

/// La sede de una cuenta de almacén: "Almacen Chiclayo" → "Chiclayo".
String sedeDe(String cuenta) => cuenta.trim().replaceFirst(
  RegExp(r'^almac[eé]n\s+', caseSensitive: false),
  '',
);

/// Una guía de una hoja de despachos: "Despachos Ate" (solo las que no están
/// en la app), "Despacho Santa Clara" (todas) o los traslados que cada
/// almacén manda con un transporte de fuera ("Traslado proveedor"). Solo se
/// sabe que salió del almacén (no hay seguimiento de la entrega).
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
    this.volumen,
    this.destino = '',
    this.loLlevaHasta = '',
    this.almacenTraslado = '',
    this.consolidado = '',
    this.guiasLote,
    this.hojaDespacho = '',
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

  /// Solo en los traslados: los de la guía o, si va en un [consolidado],
  /// los de todo el lote.
  final int? bultos;
  final double? peso;
  final double? volumen;

  /// Solo en los traslados: el punto de llegada.
  final String destino;

  /// Solo en los traslados: hasta dónde lo lleva el transporte, que puede no
  /// ser el destino de la guía.
  final String loLlevaHasta;

  /// Solo en los traslados: la cuenta que lo mandó ("Almacen Chiclayo").
  final String almacenTraslado;

  /// El consolidado en el que va ("CONS-0001"; vacío si va sola) y cuántas
  /// guías lleva.
  final String consolidado;
  final int? guiasLote;

  /// La hoja de despacho en la que salió ("DESP-0001").
  final String hojaDespacho;

  /// Los bultos, el peso y el volumen son del lote entero si va en un consolidado.
  String get etiquetaBultos =>
      consolidado.isEmpty ? 'Bultos' : 'Bultos del lote';
  String get etiquetaPeso => consolidado.isEmpty ? 'Peso' : 'Peso del lote';
  String get etiquetaVolumen =>
      consolidado.isEmpty ? 'Volumen' : 'Volumen del lote';

  /// "CONS-0001 (3 guías)".
  String get consolidadoTexto => consolidado.isEmpty || guiasLote == null
      ? consolidado
      : '$consolidado (${guiasTexto(guiasLote!)})';

  bool get esSantaClara => origen == 'santa_clara';
  bool get esTraslado => origen == 'traslado';

  String get bultosTexto => textoBultos(bultos);
  String get pesoTexto => textoPeso(peso);
  String get volumenTexto => textoVolumen(volumen);

  /// "2 bultos · 15 kg" (lo que se tenga); de un consolidado, se dice que es
  /// el total del lote.
  String get medidas => switch (textoMedidas(bultos, peso, volumen)) {
    '' => '',
    final m when consolidado.isNotEmpty => '$consolidado: $m',
    final m => m,
  };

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
      ? sedeDe(almacenTraslado)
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
    volumen: (json['volumen'] as num?)?.toDouble(),
    destino: json['destino'] as String? ?? '',
    loLlevaHasta: json['flete_hasta'] as String? ?? '',
    almacenTraslado: json['almacen'] as String? ?? '',
    consolidado: json['consolidado'] as String? ?? '',
    guiasLote: (json['guias_lote'] as num?)?.toInt(),
    hojaDespacho: json['hoja'] as String? ?? '',
  );
}
