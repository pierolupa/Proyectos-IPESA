import 'estado_guia.dart';
import 'tipo_entrega.dart';

/// Modelo de una guía de despacho, equivalente a una fila de la hoja de
/// tareas descrita en ARCHITECTURE.md (sección 3).
class Guia {
  final String numeroGuia;
  final EstadoGuia estado;
  final TipoEntrega tipoEntrega;
  final String origen;
  final String destino;
  final String transportista;
  final String destinatario;
  final DateTime fechaActualizacion;

  /// Cuándo se asignó (salió del almacén). Si la hoja no la tiene, se usa
  /// la fecha de actualización.
  final DateTime fechaCreacion;
  final bool corregidoPorAdmin;
  final String numeroPedido;
  final String numeroEntrega;

  /// Ubicación del último evento registrado (asignación o entrega).
  final double? ultimaLat;
  final double? ultimaLng;

  /// Dónde y cuándo el transportista cerró la guía (entregado/finalizado).
  /// Null si sigue abierta o si la cerró un administrador a mano.
  final double? cierreLat;
  final double? cierreLng;
  final DateTime? fechaCierre;

  /// Dónde quedó la foto de la entrega en el almacenamiento privado (vacío
  /// si no hay). La app no la abre directo: usa `urlFotoEntrega`, que pasa
  /// por el backend.
  final String fotoEntregaUrl;

  /// Por qué el transportista rechazó la tarea (vacío si no la rechazó).
  final String motivoRechazo;

  /// El transportista pidió borrar la tarea: 'pendiente' mientras el
  /// administrador decide, 'rechazada' si no lo aprobó; vacío si no.
  final String eliminacion;
  final String motivoEliminacion;

  /// Transbordo a otro transportista: 'pendiente' mientras [transbordoA]
  /// decide, 'rechazado' si no la aceptó (sigue con quien la envió),
  /// 'aceptado' si la tomó ([transbordoDe] es quien se la pasó); vacío si no.
  final String transbordoEstado;
  final String transbordoA;
  final String transbordoDe;

  /// Código del Despacho Corte en que salió (ej. DC-261001-1542-K7); vacío
  /// si es una tarea suelta. Las de un mismo corte llegan juntas.
  final String despachoCorte;

  /// El comprobante de la agencia de transporte pegado en la guía (leído
  /// por la IA de la foto): quién lo emitió, su RUC y el total pagado.
  /// Vacíos (y monto null) si no hubo.
  final String agenciaRazonSocial;
  final String agenciaRuc;
  final double? agenciaMonto;

  /// Número del comprobante de la agencia (ej. F017-0034441): si el mismo
  /// comprobante está en varias guías, su monto se cuenta una vez.
  final String agenciaComprobante;

  /// Quién paga la agencia: 'Emisor' o 'Receptor' (vacío si no se preguntó).
  final String agenciaPaga;

  /// Cuándo el transportista dejó la guía en custodia: se quedó con la
  /// mercadería y la entrega directo al día siguiente (null si no).
  final DateTime? custodiaDesde;

  /// Foto del documento del cliente al entregar (MIGO, H.E.S; ver
  /// DocumentoCliente): dónde quedó, o 'correo' si no lo dieron en físico.
  final String docCliente;

  /// Lo que el transportista anotó al entregar (opcional; vacío si nada).
  final String observacionEntrega;

  /// Cuándo y qué almacén (el nombre de su usuario) recibió la guía (null y
  /// vacío si no la recepcionaron). No cambia el estado: es solo la constancia de que
  /// llegó.
  final DateTime? recepcionFecha;
  final String recepcionPor;

  /// El transporte de carga con el que la despachó el almacén (vacío si no
  /// salió así). Esa guía termina ahí: su estado es [EstadoGuia.despachado].
  final String transporteCarga;

  const Guia({
    required this.numeroGuia,
    required this.estado,
    required this.tipoEntrega,
    required this.origen,
    required this.destino,
    required this.transportista,
    required this.destinatario,
    required this.fechaActualizacion,
    DateTime? fechaCreacion,
    this.corregidoPorAdmin = false,
    this.numeroPedido = '',
    this.numeroEntrega = '',
    this.ultimaLat,
    this.ultimaLng,
    this.cierreLat,
    this.cierreLng,
    this.fechaCierre,
    this.fotoEntregaUrl = '',
    this.motivoRechazo = '',
    this.eliminacion = '',
    this.motivoEliminacion = '',
    this.transbordoEstado = '',
    this.transbordoA = '',
    this.transbordoDe = '',
    this.despachoCorte = '',
    this.agenciaRazonSocial = '',
    this.agenciaRuc = '',
    this.agenciaMonto,
    this.agenciaComprobante = '',
    this.agenciaPaga = '',
    this.custodiaDesde,
    this.docCliente = '',
    this.observacionEntrega = '',
    this.recepcionFecha,
    this.recepcionPor = '',
    this.transporteCarga = '',
  }) : fechaCreacion = fechaCreacion ?? fechaActualizacion;

  /// En custodia mientras sigue en ruta: al entregarla, el dato queda solo
  /// como historia.
  bool get enCustodia => custodiaDesde != null && estado == EstadoGuia.enRuta;

  bool get tieneFotoEntrega => fotoEntregaUrl.isNotEmpty;

  /// Un almacén la recibió (sea cual sea su estado).
  bool get recepcionada => recepcionFecha != null;

  /// Existe solo porque un almacén la recibió: nadie la escaneó al salir,
  /// así que no tiene transportista ni es tarea de nadie.
  bool get soloRecepcion =>
      recepcionada &&
      estado == EstadoGuia.recepcionSucursal &&
      transportista.trim().isEmpty;

  /// Nadie la escaneó al salir ni está en las hojas de despachos: la
  /// primera noticia es la recepción. (Si salió por una de esas hojas,
  /// [fechaCreacion] es la del despacho y [origen], su almacén.)
  bool get sinSalida =>
      soloRecepcion && !fechaCreacion.isBefore(recepcionFecha!);

  /// El documento del cliente no se dio en físico: lo envían por correo.
  bool get docClientePorCorreo => docCliente == 'correo';

  bool get tieneFotoDocCliente => docCliente.isNotEmpty && !docClientePorCorreo;

  bool get enDespachoCorte => despachoCorte.isNotEmpty;

  bool get tieneObservacionEntrega => observacionEntrega.isNotEmpty;

  bool get tieneComprobanteAgencia =>
      agenciaRazonSocial.isNotEmpty ||
      agenciaRuc.isNotEmpty ||
      agenciaMonto != null ||
      agenciaComprobante.isNotEmpty;

  /// El comprobante de agencia en una línea (vacío si no hay), ej.
  /// "PALOMINO S.A.C. · RUC 20515659324 · S/ 70.00".
  String get resumenComprobanteAgencia => [
    if (agenciaRazonSocial.isNotEmpty) agenciaRazonSocial,
    if (agenciaComprobante.isNotEmpty) 'N° $agenciaComprobante',
    if (agenciaRuc.isNotEmpty) 'RUC $agenciaRuc',
    if (agenciaMonto case final m?) 'S/ ${m.toStringAsFixed(2)}',
  ].join(' · ');

  /// De dónde salió, para mostrarlo: si la despachó un usuario de almacén
  /// ("Almacen Chocope"), de su sede ("Chocope"); si no, [origen] (la
  /// sucursal donde se escaneó o la dirección leída de la guía).
  String get salioDe => almacenQueDespacho ?? origen.trim();

  /// "Chocope" si la despachó "Almacen Chocope"; null si fue un
  /// transportista. En un transbordo cuenta quien la tenía al salir.
  String? get almacenQueDespacho {
    final quien = transbordoAceptado && transbordoDe.trim().isNotEmpty
        ? transbordoDe
        : transportista;
    return RegExp(
      r'^\s*almac[eé]n\s+(\S.*?)\s*$',
      caseSensitive: false,
    ).firstMatch(quien)?.group(1);
  }

  bool get eliminacionPendiente => eliminacion == 'pendiente';
  bool get eliminacionRechazada => eliminacion == 'rechazada';

  bool get transbordoPendiente => transbordoEstado == 'pendiente';
  bool get transbordoRechazado => transbordoEstado == 'rechazado';
  bool get transbordoAceptado => transbordoEstado == 'aceptado';

  /// El transbordo en una línea, para el administrador y el rastreo (vacío
  /// si no hubo).
  String get resumenTransbordo {
    if (transbordoPendiente) {
      return 'Transbordo a $transbordoA · esperando que acepte';
    }
    if (transbordoRechazado) return '$transbordoA no aceptó el transbordo';
    if (transbordoAceptado && transbordoDe.isNotEmpty) {
      return 'Transbordo: $transbordoDe → $transportista';
    }
    return '';
  }

  /// Otro transportista le quiere pasar esta tarea a [nombre].
  bool esTransbordoPara(String nombre) =>
      transbordoPendiente &&
      transbordoA.trim().toLowerCase() == nombre.trim().toLowerCase();

  /// Solo una tarea en ruta se puede borrar (o cambiar de tipo).
  bool get esEditablePorTransportista => estado == EstadoGuia.enRuta;

  /// Identifica este registro aunque el mismo número de guía se haya
  /// registrado más de una vez (otro viaje u otro transportista).
  String get clave => '$numeroGuia|${fechaCreacion.toUtc().toIso8601String()}';

  bool get tieneUbicacionCierre => cierreLat != null && cierreLng != null;

  String get ultimosCuatroDigitos {
    final soloDigitos = numeroGuia.replaceAll(RegExp(r'[^0-9]'), '');
    if (soloDigitos.length <= 4) return soloDigitos;
    return soloDigitos.substring(soloDigitos.length - 4);
  }

  /// Parsea la respuesta JSON de la API (ver backend/src/app.js).
  factory Guia.fromJson(Map<String, dynamic> json) {
    final estado = estadoGuiaDesdeApi(json['estado'] as String);
    final transporte = '${json['transporte_carga'] ?? ''}'.trim();
    return Guia(
      numeroGuia: json['numero_guia'] as String,
      estado: estado.esFinal && transporte.isNotEmpty
          ? EstadoGuia.despachado
          : estado,
      tipoEntrega: tipoEntregaDesdeApi(json['tipo_entrega'] as String),
      origen: json['origen'] as String,
      destino: json['destino'] as String,
      transportista: json['transportista'] as String,
      destinatario: json['destinatario'] as String,
      fechaActualizacion: DateTime.parse(json['fecha_actualizacion'] as String),
      fechaCreacion: DateTime.tryParse(json['fecha_creacion'] as String? ?? ''),
      corregidoPorAdmin: json['corregido_por_admin'] == true,
      numeroPedido: json['numero_pedido'] as String? ?? '',
      numeroEntrega: json['numero_entrega'] as String? ?? '',
      ultimaLat: _coordenada(json['geo_lat']),
      ultimaLng: _coordenada(json['geo_lng']),
      cierreLat: _coordenada(json['cierre_lat']),
      cierreLng: _coordenada(json['cierre_lng']),
      fechaCierre: DateTime.tryParse(json['fecha_cierre'] as String? ?? ''),
      fotoEntregaUrl: json['foto_entrega_url'] as String? ?? '',
      motivoRechazo: json['motivo_rechazo'] as String? ?? '',
      eliminacion: (json['eliminacion'] as String? ?? '').trim(),
      motivoEliminacion: json['motivo_eliminacion'] as String? ?? '',
      transbordoEstado: (json['transbordo_estado'] as String? ?? '').trim(),
      transbordoA: (json['transbordo_a'] as String? ?? '').trim(),
      transbordoDe: (json['transbordo_de'] as String? ?? '').trim(),
      despachoCorte: (json['despacho_corte'] as String? ?? '').trim(),
      agenciaRazonSocial: '${json['agencia_razon_social'] ?? ''}'.trim(),
      agenciaRuc: '${json['agencia_ruc'] ?? ''}'.trim(),
      agenciaMonto: _coordenada(json['agencia_monto']),
      agenciaComprobante: '${json['agencia_comprobante'] ?? ''}'.trim(),
      agenciaPaga: '${json['agencia_paga'] ?? ''}'.trim(),
      custodiaDesde: DateTime.tryParse('${json['custodia_desde'] ?? ''}'),
      docCliente: '${json['doc_cliente'] ?? ''}'.trim(),
      observacionEntrega: '${json['observacion_entrega'] ?? ''}'.trim(),
      recepcionFecha: DateTime.tryParse('${json['recepcion_fecha'] ?? ''}'),
      recepcionPor: '${json['recepcion_por'] ?? ''}'.trim(),
      transporteCarga: transporte,
    );
  }

  // Sheets devuelve los números como texto formateado, y según el idioma de
  // la hoja puede usar coma decimal ("-12,05").
  static double? _coordenada(Object? valor) {
    if (valor is num) return valor.toDouble();
    if (valor is! String || valor.trim().isEmpty) return null;
    return double.tryParse(valor.trim().replaceAll(',', '.'));
  }

  Guia copyWith({
    String? numeroGuia,
    EstadoGuia? estado,
    TipoEntrega? tipoEntrega,
    String? origen,
    String? destino,
    String? transportista,
    String? destinatario,
    DateTime? fechaActualizacion,
    bool? corregidoPorAdmin,
    String? numeroPedido,
    String? numeroEntrega,
    String? observacionEntrega,
    String? agenciaPaga,
  }) {
    return Guia(
      numeroGuia: numeroGuia ?? this.numeroGuia,
      estado: estado ?? this.estado,
      tipoEntrega: tipoEntrega ?? this.tipoEntrega,
      origen: origen ?? this.origen,
      destino: destino ?? this.destino,
      transportista: transportista ?? this.transportista,
      destinatario: destinatario ?? this.destinatario,
      fechaActualizacion: fechaActualizacion ?? this.fechaActualizacion,
      fechaCreacion: fechaCreacion,
      corregidoPorAdmin: corregidoPorAdmin ?? this.corregidoPorAdmin,
      numeroPedido: numeroPedido ?? this.numeroPedido,
      numeroEntrega: numeroEntrega ?? this.numeroEntrega,
      ultimaLat: ultimaLat,
      ultimaLng: ultimaLng,
      cierreLat: cierreLat,
      cierreLng: cierreLng,
      fechaCierre: fechaCierre,
      fotoEntregaUrl: fotoEntregaUrl,
      motivoRechazo: motivoRechazo,
      eliminacion: eliminacion,
      motivoEliminacion: motivoEliminacion,
      transbordoEstado: transbordoEstado,
      transbordoA: transbordoA,
      transbordoDe: transbordoDe,
      despachoCorte: despachoCorte,
      agenciaRazonSocial: agenciaRazonSocial,
      agenciaRuc: agenciaRuc,
      agenciaMonto: agenciaMonto,
      agenciaComprobante: agenciaComprobante,
      agenciaPaga: agenciaPaga ?? this.agenciaPaga,
      custodiaDesde: custodiaDesde,
      docCliente: docCliente,
      observacionEntrega: observacionEntrega ?? this.observacionEntrega,
      recepcionFecha: recepcionFecha,
      recepcionPor: recepcionPor,
      transporteCarga: transporteCarga,
    );
  }
}
