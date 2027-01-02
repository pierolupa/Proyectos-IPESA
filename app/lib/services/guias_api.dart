import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../models/agencia.dart';
import '../models/comunicado.dart';
import '../models/despacho.dart';
import '../models/estado_guia.dart';
import '../models/guia.dart';
import '../models/kilometraje.dart';
import '../models/rol_usuario.dart';
import '../models/sucursal.dart';
import '../models/tipo_entrega.dart';
import '../models/flete.dart';
import '../models/traslado.dart';

/// URL base del backend (ver ../../backend/README.md). Desplegado en
/// Vercel; toda la persistencia real vive en Google Sheets detrás de esta
/// API — la app nunca accede a Sheets directamente.
const apiBaseUrl = 'https://proyectos-ipesa-phi.vercel.app/api';

/// URL (del backend) para ver la foto de la entrega. Las fotos son
/// privadas: siempre pasan por la API. `v` cambia si la foto se reemplaza,
/// para que el navegador no muestre la anterior desde su caché.
String urlFotoEntrega(Guia guia) =>
    '$apiBaseUrl/guias/${Uri.encodeComponent(guia.numeroGuia)}/foto'
    '?fechaCreacion=${Uri.encodeQueryComponent(guia.fechaCreacion.toUtc().toIso8601String())}'
    '&v=${guia.fotoEntregaUrl.hashCode.toUnsigned(32)}';

/// Una tanda del paso de fotos de Vercel Blob a Drive: cuántas se movieron,
/// cuántas faltan y por qué falló alguna ("T001-1: motivo").
typedef ResultadoMigracion = ({
  int movidas,
  int pendientes,
  List<String> errores,
});

/// Lo que se manda del documento del cliente (MIGO, H.E.S) al entregar:
/// su foto, o que no lo dieron en físico y lo envían por correo.
typedef DocClienteEntrega = ({Uint8List? foto, bool porCorreo});

/// Tipo MIME de la foto según sus primeros bytes (la cámara da JPEG, pero
/// una imagen elegida de la galería puede ser PNG o WebP).
String tipoImagen(Uint8List bytes) {
  if (bytes.length > 3 && bytes[0] == 0x89 && bytes[1] == 0x50) {
    return 'image/png';
  }
  if (bytes.length > 11 &&
      String.fromCharCodes(bytes.sublist(0, 4)) == 'RIFF' &&
      String.fromCharCodes(bytes.sublist(8, 12)) == 'WEBP') {
    return 'image/webp';
  }
  return 'image/jpeg';
}

Map<String, String> _fotoJson(Uint8List foto) => {
  'base64': base64Encode(foto),
  'mediaType': tipoImagen(foto),
};

class ApiException implements Exception {
  ApiException(this.mensaje, {this.codigo, this.clave});
  final String mensaje;

  /// Qué pasó, cuando el servidor lo distingue (p. ej. 'confirmar_km').
  final String? clave;

  /// Código HTTP de la respuesta, si vino del servidor.
  final int? codigo;

  /// La IA está ocupada (límite por minuto): conviene esperar y reintentar.
  bool get esLimiteTemporal => codigo == 429;

  @override
  String toString() => mensaje;
}

/// Resultado de POST /auth/login. Login simple, sin token — ver la nota de
/// seguridad en backend/src/app.js y backend/README.md.
class SesionUsuario {
  const SesionUsuario({
    required this.nombre,
    required this.rol,
    this.token,
    this.almacenero = false,
  });

  final String nombre;
  final RolUsuario rol;

  /// Lo que el backend pide en cada pedido (vence a las 12 horas).
  final String? token;

  /// Transportista de un almacén: además puede recepcionar guías.
  final bool almacenero;

  factory SesionUsuario.fromJson(Map<String, dynamic> json) {
    return SesionUsuario(
      nombre: json['nombre'] as String,
      rol: rolUsuarioDesdeApi(json['rol'] as String),
      token: json['token'] as String?,
      almacenero: json['almacenero'] == true,
    );
  }
}

/// El comprobante de una agencia de transporte (boleta, factura o vale de
/// encomienda) pegado en la guía, leído por la IA de la foto.
class ComprobanteAgencia {
  const ComprobanteAgencia({
    this.razonSocial = '',
    this.ruc = '',
    this.monto,
    this.numero = '',
  });

  final String razonSocial;
  final String ruc;
  final double? monto;

  /// Serie y número del comprobante (ej. F017-0034441).
  final String numero;

  /// De la respuesta de la IA (agencia_*); null si no había comprobante.
  static ComprobanteAgencia? desdeIA(Map<String, dynamic> json) {
    final razon = '${json['agencia_razon_social'] ?? ''}'.trim();
    final ruc = '${json['agencia_ruc'] ?? ''}'.trim();
    final numero = '${json['agencia_comprobante'] ?? ''}'.trim();
    final valor = json['agencia_monto'];
    final monto = valor is num
        ? valor.toDouble()
        : double.tryParse('${valor ?? ''}'.trim());
    if (razon.isEmpty && ruc.isEmpty && monto == null && numero.isEmpty) {
      return null;
    }
    return ComprobanteAgencia(
      razonSocial: razon,
      ruc: ruc,
      monto: monto,
      numero: numero,
    );
  }

  Map<String, dynamic> toJson() => {
    'razonSocial': razonSocial,
    'ruc': ruc,
    'monto': monto,
    'numero': numero,
  };

  /// En una línea, ej. "PALOMINO S.A.C. · RUC 20515659324 · S/ 70.00".
  String get resumen => [
    if (razonSocial.isNotEmpty) razonSocial,
    if (numero.isNotEmpty) 'N° $numero',
    if (ruc.isNotEmpty) 'RUC $ruc',
    if (monto case final m?) 'S/ ${m.toStringAsFixed(2)}',
  ].join(' · ');
}

/// Lo que la IA lee de una foto de entrega: el número de guía y, si viene
/// pegado, el comprobante de la agencia.
typedef LecturaEntrega = ({String? numero, ComprobanteAgencia? comprobante});

/// Resultado de POST /ocr/leer-guia: los campos que la IA (Gemini, con
/// visión) extrae de la foto. Cualquiera puede salir null si no se pudo
/// leer con confianza — todos quedan en campos editables en la pantalla.
class DatosGuiaLeida {
  const DatosGuiaLeida({
    this.numeroGuia,
    this.destinatario,
    this.destino,
    this.origen,
    this.numeroPedido,
    this.numeroEntrega,
    this.comprobante,
  });

  /// El comprobante de agencia pegado en la guía (null si no hay).
  final ComprobanteAgencia? comprobante;

  final String? numeroGuia;
  final String? destinatario;
  final String? destino;

  /// El "Punto de partida" de la hoja.
  final String? origen;
  final String? numeroPedido;
  final String? numeroEntrega;

  factory DatosGuiaLeida.fromJson(Map<String, dynamic> json) {
    return DatosGuiaLeida(
      numeroGuia: json['numero_guia'] as String?,
      destinatario: json['destinatario'] as String?,
      destino: json['destino'] as String?,
      origen: json['origen'] as String?,
      numeroPedido: json['numero_pedido'] as String?,
      numeroEntrega: json['numero_entrega'] as String?,
      comprobante: ComprobanteAgencia.desdeIA(json),
    );
  }
}

/// Qué pasa con una guía al recepcionarla (GET /recepciones/revisar).
enum SituacionRecepcion {
  /// Ya está en la app: se le agrega la recepción.
  existe,

  /// Nadie la escaneó al salir: se registra ahora.
  nueva,

  /// Este almacén ya la recibió.
  yaRecibida,
}

/// La situación de una guía y, si está en la app, su registro.
typedef RevisionRecepcion = ({SituacionRecepcion situacion, Guia? guia});

/// Las tareas y las salidas de una misma guía.
typedef HistoriaGuia = ({List<Guia> guias, List<Despacho> despachos});

/// Lo que un transporte tercero ve de una guía.
class GuiaTercero {
  const GuiaTercero({
    required this.numero,
    required this.destinatario,
    required this.destino,
  });

  factory GuiaTercero.fromJson(Map<String, dynamic> json) => GuiaTercero(
    numero: json['numero_guia'] as String,
    destinatario: '${json['destinatario'] ?? ''}'.trim(),
    destino: '${json['destino'] ?? ''}'.trim(),
  );

  final String numero;
  final String destinatario;
  final String destino;
}

class GuiasApi {
  GuiasApi({http.Client? client}) {
    _client = _ClienteConSesion(client ?? http.Client(), this);
  }

  late final http.Client _client;

  /// El token de la sesión abierta; va en cada pedido.
  String? token;

  /// Cuántos envíos (todo lo que no es consultar) van en camino.
  int enviando = 0;

  /// Se llama cuando el servidor dice que la sesión venció: debe conseguir
  /// un token nuevo (o null si no se puede). Ver [_ClienteConSesion].
  Future<String?> Function()? alVencerSesion;

  Map<String, dynamic> _decodeBody(http.Response res) {
    if (res.body.isEmpty) return const {};
    return jsonDecode(res.body) as Map<String, dynamic>;
  }

  Never _lanzarError(http.Response res) {
    try {
      final body = _decodeBody(res);
      throw ApiException(
        body['error'] as String? ?? 'Error inesperado del servidor.',
        codigo: res.statusCode,
        clave: body['codigo'] as String?,
      );
    } on ApiException {
      rethrow;
    } catch (_) {
      throw ApiException(
        'Error inesperado del servidor (${res.statusCode}).',
        codigo: res.statusCode,
      );
    }
  }

  Future<SesionUsuario> login(String nombre, String pin) async {
    final res = await _client.post(
      Uri.parse('$apiBaseUrl/auth/login'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'nombre': nombre, 'pin': pin}),
    );
    if (res.statusCode != 200) _lanzarError(res);
    return SesionUsuario.fromJson(_decodeBody(res));
  }

  Future<List<Sucursal>> listarSucursales() async {
    final res = await _client.get(Uri.parse('$apiBaseUrl/sucursales'));
    if (res.statusCode != 200) _lanzarError(res);
    final lista = jsonDecode(res.body) as List<dynamic>;
    return lista
        .map((e) => Sucursal.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// Las agencias de transporte del mapa general.
  Future<List<Agencia>> listarAgencias() async {
    final res = await _client.get(Uri.parse('$apiBaseUrl/agencias'));
    if (res.statusCode != 200) _lanzarError(res);
    return [
      for (final e in jsonDecode(res.body) as List<dynamic>)
        Agencia.fromJson(e as Map<String, dynamic>),
    ];
  }

  Future<void> guardarSucursal(Sucursal sucursal) async {
    final res = await _client.put(
      Uri.parse(
        '$apiBaseUrl/sucursales/${Uri.encodeComponent(sucursal.nombre)}',
      ),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'lat': sucursal.lat,
        'lng': sucursal.lng,
        'radioM': sucursal.radioM,
      }),
    );
    if (res.statusCode != 200) _lanzarError(res);
  }

  Future<void> eliminarSucursal(String nombre) async {
    final res = await _client.delete(
      Uri.parse('$apiBaseUrl/sucursales/${Uri.encodeComponent(nombre)}'),
    );
    if (res.statusCode != 204) _lanzarError(res);
  }

  // ── Kilometraje diario ───────────────────────────────────────────────

  Future<JornadaKm> kilometraje() async {
    final res = await _client.get(Uri.parse('$apiBaseUrl/kilometraje'));
    if (res.statusCode != 200) _lanzarError(res);
    return JornadaKm.fromJson(_decodeBody(res));
  }

  /// [dia] null: el km inicial de hoy; si no, el final de ese día.
  /// [confirmado]: el transportista ya revisó un número que no cuadraba.
  Future<JornadaKm> registrarKm(
    int km, {
    String? dia,
    bool confirmado = false,
  }) async {
    final res = await _client.post(
      Uri.parse('$apiBaseUrl/kilometraje/${dia == null ? 'inicial' : 'final'}'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'km': km,
        'dia': ?dia,
        if (confirmado) 'confirmado': true,
      }),
    );
    if (res.statusCode != 200 && res.statusCode != 201) _lanzarError(res);
    return JornadaKm.fromJson(_decodeBody(res));
  }

  /// Los de todos en un día (administrador).
  Future<DiaKm> kilometrajesDelDia(String dia) async {
    final res = await _client.get(
      Uri.parse('$apiBaseUrl/kilometrajes?dia=$dia'),
    );
    if (res.statusCode != 200) _lanzarError(res);
    return DiaKm.fromJson(_decodeBody(res));
  }

  /// Corrige un día. [finalKm] null: queda pendiente.
  Future<void> corregirKm(RegistroKm r, int inicial, int? finalKm) async {
    final res = await _client.patch(
      Uri.parse('$apiBaseUrl/kilometrajes'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'transportista': r.transportista,
        'dia': r.dia,
        'km_inicial': inicial,
        'km_final': finalKm,
      }),
    );
    if (res.statusCode != 200) _lanzarError(res);
  }

  /// Los comunicados del equipo comercial (el comercial solo recibe los
  /// vigentes; el panel, también los vencidos).
  Future<List<Comunicado>> listarComunicados() async {
    final res = await _client.get(Uri.parse('$apiBaseUrl/comunicados'));
    if (res.statusCode != 200) _lanzarError(res);
    return (jsonDecode(res.body) as List<dynamic>)
        .whereType<Map<String, dynamic>>()
        .map(Comunicado.fromJson)
        .where((c) => c.id.isNotEmpty)
        .toList();
  }

  /// Los bytes de la imagen de un comunicado (es privada: pasa por la API).
  Future<Uint8List> imagenComunicado(String id) async {
    final res = await _client.get(
      Uri.parse('$apiBaseUrl/comunicados/${Uri.encodeComponent(id)}/imagen'),
    );
    if (res.statusCode != 200) _lanzarError(res);
    return res.bodyBytes;
  }

  /// Publica un comunicado nuevo. [hasta]: último día en que se muestra
  /// ("2026-12-31"), o null para que quede hasta que lo eliminen.
  Future<Comunicado> publicarComunicado(
    Uint8List imagen, {
    String? hasta,
  }) async {
    final res = await _client.post(
      Uri.parse('$apiBaseUrl/comunicados'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'imagen': _fotoJson(imagen), 'hasta': ?hasta}),
    );
    if (res.statusCode != 201) _lanzarError(res);
    return Comunicado.fromJson(_decodeBody(res));
  }

  Future<void> eliminarComunicado(String id) async {
    final res = await _client.delete(
      Uri.parse('$apiBaseUrl/comunicados/${Uri.encodeComponent(id)}'),
    );
    if (res.statusCode != 204) _lanzarError(res);
  }

  /// [desde]/[hasta]: solo las tareas creadas en ese lapso (desde
  /// incluido, hasta excluido).
  /// Las guías de una lista. Una fila de la hoja con datos incompletos o
  /// raros (sin estado, un tipo desconocido...) se salta: nunca impide ver
  /// las demás.
  static List<Guia> _guiasValidas(List<dynamic> lista) {
    final guias = <Guia>[];
    for (final e in lista) {
      try {
        guias.add(Guia.fromJson(e as Map<String, dynamic>));
      } catch (err) {
        debugPrint('Guía omitida por datos incompletos: $err · $e');
      }
    }
    return guias;
  }

  /// [vigentes]: solo las abiertas más las registradas o modificadas desde
  /// ese momento (ver GET /guias en el backend). [rastreo] (con [desde]):
  /// el transportista recibe toda la base, no solo las suyas.
  Future<List<Guia>> listarGuias({
    EstadoGuia? estado,
    DateTime? desde,
    DateTime? hasta,
    DateTime? vigentes,
    bool rastreo = false,
  }) async {
    final consulta = {
      if (rastreo) 'rastreo': '1',
      if (estado != null) 'estado': estado.valorApi,
      if (desde != null) 'desde': desde.toUtc().toIso8601String(),
      if (hasta != null) 'hasta': hasta.toUtc().toIso8601String(),
      if (vigentes != null) 'vigentes': vigentes.toUtc().toIso8601String(),
    };
    final uri = Uri.parse(apiBaseUrl).replace(
      path: '${Uri.parse(apiBaseUrl).path}/guias',
      queryParameters: consulta.isEmpty ? null : consulta,
    );
    final res = await _client.get(uri);
    if (res.statusCode != 200) _lanzarError(res);
    final lista = jsonDecode(res.body) as List<dynamic>;
    return _guiasValidas(lista);
  }

  /// Las guías de la hoja "Despachos Ate" registradas en [desde, hasta)
  /// que no están en la base de la app.
  Future<List<Despacho>> listarDespachos({
    required DateTime desde,
    required DateTime hasta,
  }) async {
    final uri = Uri.parse(apiBaseUrl).replace(
      path: '${Uri.parse(apiBaseUrl).path}/despachos',
      queryParameters: {
        'desde': desde.toUtc().toIso8601String(),
        'hasta': hasta.toUtc().toIso8601String(),
      },
    );
    final res = await _client.get(uri);
    if (res.statusCode != 200) _lanzarError(res);
    return _despachosValidos(jsonDecode(res.body) as List<dynamic>);
  }

  /// Lo que se mandó con un proveedor en [desde, hasta), con su flete
  /// (administrador).
  Future<List<Despacho>> listarTraslados(DateTime desde, DateTime hasta) async {
    final uri = Uri.parse('$apiBaseUrl/traslados').replace(
      queryParameters: {
        'desde': desde.toUtc().toIso8601String(),
        'hasta': hasta.toUtc().toIso8601String(),
      },
    );
    final res = await _client.get(uri);
    if (res.statusCode != 200) _lanzarError(res);
    return _despachosValidos(jsonDecode(res.body) as List<dynamic>);
  }

  /// De qué almacén es cada usuario almacenero (administrador).
  Future<Map<String, String>> listarAlmaceneros() async {
    final res = await _client.get(Uri.parse('$apiBaseUrl/almaceneros'));
    if (res.statusCode != 200) _lanzarError(res);
    return {
      for (final e in jsonDecode(res.body) as List<dynamic>)
        '${e['nombre']}': '${e['almacen']}',
    };
  }

  List<Despacho> _despachosValidos(List<dynamic> lista) {
    final despachos = <Despacho>[];
    for (final e in lista) {
      try {
        despachos.add(Despacho.fromJson(e as Map<String, dynamic>));
      } catch (err) {
        debugPrint('Despacho omitido por datos incompletos: $err · $e');
      }
    }
    return despachos;
  }

  /// Todo lo que hay con ese número de guía, para su línea de tiempo: cada
  /// tarea (también las archivadas) y sus salidas en las hojas de despachos.
  /// [fecha]: la de la guía que se abrió.
  Future<HistoriaGuia> historiaGuia(String numero, DateTime fecha) async {
    final uri = Uri.parse(
      '$apiBaseUrl/guias/${Uri.encodeComponent(numero)}/historia',
    ).replace(queryParameters: {'fecha': fecha.toUtc().toIso8601String()});
    final res = await _client.get(uri);
    if (res.statusCode != 200) _lanzarError(res);
    final cuerpo = jsonDecode(res.body) as Map<String, dynamic>;
    return (
      guias: _guiasValidas(cuerpo['guias'] as List<dynamic>),
      despachos: _despachosValidos(cuerpo['despachos'] as List<dynamic>),
    );
  }

  /// Simula el archivo por año: cuántas guías cerradas registradas antes de
  /// [hasta] (día 1 de un mes, `AAAA-MM-01`) se moverían. No mueve nada.
  Future<PlanArchivo> simularArchivo({String? hasta}) async {
    final uri = Uri.parse(apiBaseUrl).replace(
      path: '${Uri.parse(apiBaseUrl).path}/archivo',
      queryParameters: hasta == null ? null : {'hasta': hasta},
    );
    final res = await _client.get(uri);
    if (res.statusCode != 200) _lanzarError(res);
    return PlanArchivo.fromJson(_decodeBody(res));
  }

  /// Archiva de verdad; el backend pide el PIN de un administrador.
  Future<PlanArchivo> archivar({
    required String nombre,
    required String pin,
    required String hasta,
  }) async {
    final res = await _client.post(
      Uri.parse('$apiBaseUrl/archivo'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'nombre': nombre, 'pin': pin, 'hasta': hasta}),
    );
    if (res.statusCode != 200) _lanzarError(res);
    return PlanArchivo.fromJson(_decodeBody(res));
  }

  Future<List<Guia>> guiasDelTransportista(String nombre) async {
    final res = await _client.get(
      Uri.parse(
        '$apiBaseUrl/guias/transportista/${Uri.encodeComponent(nombre)}',
      ),
    );
    if (res.statusCode != 200) _lanzarError(res);
    final lista = jsonDecode(res.body) as List<dynamic>;
    return _guiasValidas(lista);
  }

  /// Manda la foto a la IA (backend → Claude con visión, ver
  /// backend/src/ocrAgente.js) para leer los datos de la guía. Reemplaza el
  /// OCR anterior en el navegador (Tesseract.js), que no leía de forma
  /// confiable un formulario denso con tablas.
  /// Los bytes de la foto de la entrega (para verla, descargarla,
  /// copiarla o compartirla sin bajarla dos veces).
  Future<Uint8List> fotoEntrega(Guia guia) async {
    final res = await _client.get(Uri.parse(urlFotoEntrega(guia)));
    if (res.statusCode != 200) _lanzarError(res);
    return res.bodyBytes;
  }

  RevisionRecepcion _revision(Map<String, dynamic> json) => (
    situacion: switch (json['situacion'] ?? json['codigo']) {
      'existe' => SituacionRecepcion.existe,
      'ya_recibida' => SituacionRecepcion.yaRecibida,
      _ => SituacionRecepcion.nueva,
    },
    guia: json['guia'] is Map<String, dynamic>
        ? Guia.fromJson(json['guia'] as Map<String, dynamic>)
        : null,
  );

  /// Almacenero: si la guía [numero] ya está en la app, es nueva o ya la
  /// recibió. No escribe nada.
  Future<RevisionRecepcion> revisarRecepcion(String numero) async {
    final res = await _client.get(
      Uri.parse('$apiBaseUrl/recepciones/revisar')
          .replace(queryParameters: {'numero': numero}),
    );
    if (res.statusCode != 200) _lanzarError(res);
    return _revision(_decodeBody(res));
  }

  /// Almacenero: recibe una guía con su foto. Si ya la había recibido no
  /// falla: vuelve como [SituacionRecepcion.yaRecibida].
  Future<RevisionRecepcion> recepcionar({
    required String numeroGuia,
    bool regularizacion = false,
    DatosGuiaLeida? datos,
  }) async {
    final res = await _client.post(
      Uri.parse('$apiBaseUrl/recepciones'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'numeroGuia': numeroGuia,
        if (regularizacion) 'regularizacion': true,
        'destinatario': ?datos?.destinatario,
        'origen': ?datos?.origen,
        'destino': ?datos?.destino,
        'numeroPedido': ?datos?.numeroPedido,
        'numeroEntrega': ?datos?.numeroEntrega,
      }),
    );
    final repetida =
        res.statusCode == 409 && _decodeBody(res)['codigo'] == 'ya_recibida';
    if (res.statusCode != 200 && res.statusCode != 201 && !repetida) {
      _lanzarError(res);
    }
    return _revision(_decodeBody(res));
  }

  /// Los bytes de la foto del documento del cliente (MIGO, H.E.S).
  Future<Uint8List> fotoDocCliente(Guia guia) async {
    final res = await _client.get(
      Uri.parse(_rutaGuia(guia, '/doc-cliente')).replace(
        queryParameters: {
          'fechaCreacion': _fechaCreacion(guia),
          'v': '${guia.docCliente.hashCode.toUnsigned(32)}',
        },
      ),
    );
    if (res.statusCode != 200) _lanzarError(res);
    return res.bodyBytes;
  }

  Future<DatosGuiaLeida> leerGuiaConIA(Uint8List fotoBytes) async {
    final res = await _client.post(
      Uri.parse('$apiBaseUrl/ocr/leer-guia'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'imagenBase64': base64Encode(fotoBytes),
        'mediaType': tipoImagen(fotoBytes),
      }),
    );
    if (res.statusCode != 200) _lanzarError(res);
    return DatosGuiaLeida.fromJson(_decodeBody(res));
  }

  /// Transporte tercero: sin sesión (ver TerceroScreen).
  Future<Map<String, dynamic>> _tercero(
    String ruta,
    Map<String, dynamic> cuerpo,
  ) async {
    final res = await _client.post(
      Uri.parse('$apiBaseUrl/tercero/$ruta'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(cuerpo),
    );
    if (res.statusCode >= 300) _lanzarError(res);
    return _decodeBody(res);
  }

  /// La IA comprueba que la foto sea de una guía de IPESA y la lee. No
  /// registra nada: el pase es para [registrarGuiaTercero].
  Future<({GuiaTercero guia, String pase})> leerGuiaTercero(
    Uint8List foto,
  ) async {
    final json = await _tercero('leer', {
      'imagenBase64': base64Encode(foto),
      'mediaType': tipoImagen(foto),
    });
    return (guia: GuiaTercero.fromJson(json), pase: json['pase'] as String);
  }

  /// Registra la guía que se lleva: queda en ruta a su nombre.
  Future<GuiaTercero> registrarGuiaTercero(
    String pase, {
    required String nombre,
    required String placa,
  }) async => GuiaTercero.fromJson(
    await _tercero('guias', {'pase': pase, 'nombre': nombre, 'placa': placa}),
  );

  /// Las pendientes de terceros cuyo número tiene los dígitos de [buscar]
  /// (4 o más); sin buscar, las de su [placa] y las de [numeros] que sigan
  /// pendientes.
  Future<List<GuiaTercero>> pendientesTercero({
    String buscar = '',
    String placa = '',
    List<String> numeros = const [],
  }) async {
    final json = await _tercero('pendientes', {
      'buscar': buscar,
      'placa': placa,
      'numeros': numeros,
    });
    return [
      for (final g in json['guias'] as List<dynamic>)
        GuiaTercero.fromJson(g as Map<String, dynamic>),
    ];
  }

  /// Cierra una guía con la foto que tenga; queda a nombre de quien la
  /// entrega.
  Future<void> entregarTercero(
    String numero,
    Uint8List foto, {
    required String nombre,
    required String placa,
  }) => _tercero('entregar', {
    'numeroGuia': numero,
    'foto': _fotoJson(foto),
    'nombre': nombre,
    'placa': placa,
  });

  /// Entrega inteligente: lee el número de guía de una foto de entrega (y
  /// el comprobante de agencia, si viene pegado). La IA lo compara con
  /// [candidatos] (sus guías en ruta) y, si es una de ellas, devuelve ese
  /// número tal cual.
  /// Regularización (administrador): una entrega que el transportista no
  /// registró. Se crea ya entregada, con la foto de la entrega, sin GPS.
  Future<(Guia, String?)> regularizarGuia({
    required String transportista,
    required String numeroGuia,
    required String origen,
    required String destino,
    required String destinatario,
    required Uint8List foto,
    String numeroPedido = '',
    String numeroEntrega = '',
  }) async {
    final res = await _client.post(
      Uri.parse('$apiBaseUrl/guias/regularizar'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'transportista': transportista,
        'numeroGuia': numeroGuia,
        'origen': origen,
        'destino': destino,
        'destinatario': destinatario,
        'numeroPedido': numeroPedido,
        'numeroEntrega': numeroEntrega,
        'foto': _fotoJson(foto),
      }),
    );
    if (res.statusCode != 201) _lanzarError(res);
    final json = _decodeBody(res);
    return (Guia.fromJson(json), json['aviso_foto'] as String?);
  }

  Future<LecturaEntrega> leerNumeroGuia(
    Uint8List fotoBytes, {
    List<String> candidatos = const [],
  }) async {
    final res = await _client.post(
      Uri.parse('$apiBaseUrl/ocr/numero-guia'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'imagenBase64': base64Encode(fotoBytes),
        'mediaType': tipoImagen(fotoBytes),
        'candidatos': candidatos,
      }),
    );
    if (res.statusCode != 200) _lanzarError(res);
    final json = _decodeBody(res);
    final numero = json['numero_guia'];
    return (
      numero: numero is String && numero.trim().isNotEmpty
          ? numero.trim()
          : null,
      comprobante: ComprobanteAgencia.desdeIA(json),
    );
  }

  /// Los transportes de carga del Excel (solo para los almaceneros).
  Future<List<String>> transportesDeCarga() async {
    final res = await _client.get(Uri.parse('$apiBaseUrl/transportes'));
    if (res.statusCode != 200) _lanzarError(res);
    return [
      for (final t in _decodeBody(res)['transportes'] as List<dynamic>) '$t',
    ];
  }

  /// Las tarifas de ese transporte (vacío si no está en el tarifario).
  Future<Tarifario> tarifario(String transporte) async {
    final res = await _client
        .get(
          Uri.parse(
            '$apiBaseUrl/fletes?transporte=${Uri.encodeQueryComponent(transporte)}',
          ),
        )
        .timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) _lanzarError(res);
    return Tarifario.fromJson(_decodeBody(res));
  }

  Future<http.Response> _enviar(String ruta, Map<String, dynamic> datos) async {
    final res = await _client.post(
      Uri.parse('$apiBaseUrl$ruta'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(datos),
    );
    if (res.statusCode != 200) _lanzarError(res);
    return res;
  }

  /// Lee la foto de una guía para "Traslado proveedor": con el peso y los
  /// bultos a mano, y si hay que repetir la foto.
  Future<LecturaTraslado> leerTraslado(Uint8List fotoBytes) async =>
      LecturaTraslado.fromJson(
        _decodeBody(
          await _enviar('/ocr/leer-traslado', {
            'imagenBase64': base64Encode(fotoBytes),
            'mediaType': tipoImagen(fotoBytes),
          }),
        ),
      );

  /// Despacha las guías con ese transporte, en la hoja de despacho [hoja] (su
  /// id): si no existe se crea; si existe, se le agregan. Con [consolidado],
  /// todas juntas con un solo peso.
  Future<ResultadoTraslado> despacharTraslado(
    List<GuiaTraslado> guias, {
    required String hoja,
    required String transporte,
    Consolidado? consolidado,
  }) async {
    final cuerpo = _decodeBody(
      await _enviar('/despachos-transporte', {
        'hoja': hoja,
        'transporte': transporte,
        'guias': [for (final g in guias) g.toJson()],
        'consolidado': ?consolidado?.toJson(),
      }),
    );
    final completa = cuerpo['hoja'] as Map<String, dynamic>?;
    return ResultadoTraslado(
      hoja: completa == null ? null : HojaDespacho.fromJson(completa),
      codigo: cuerpo['codigo'] as String? ?? '',
      guias: [
        for (final r
            in (cuerpo['resultados'] as List).cast<Map<String, dynamic>>())
          (
            error: r['error'] as String?,
            aviso: r['aviso'] as String?,
            guardada: r['numero_guia'] != null,
          ),
      ],
      cerradas: [
        for (final g
            in (cuerpo['cerradas'] as List).cast<Map<String, dynamic>>())
          Guia.fromJson(g),
      ],
    );
  }

  /// Las hojas de despacho de ese almacén en un día ("2026-12-24"), la última
  /// primero.
  Future<List<HojaDespacho>> hojasDespacho(String dia) async {
    final res = await _client.get(
      Uri.parse('$apiBaseUrl/hojas-despacho?dia=$dia'),
    );
    if (res.statusCode != 200) _lanzarError(res);
    return [
      for (final h
          in (_decodeBody(res)['hojas'] as List).cast<Map<String, dynamic>>())
        HojaDespacho.fromJson(h),
    ];
  }

  Future<void> anularHojaDespacho(String codigo) =>
      _enviar('/hojas-despacho/${Uri.encodeComponent(codigo)}/anular', {});

  /// Carga masiva: registra hasta [maxGuiasPorCarga] guías con un solo
  /// pedido. Devuelve, en el mismo orden, la guía creada o el error de
  /// cada una (las demás se registran igual). Con [despachoCorte] todas
  /// quedan unidas en un Despacho Corte, cuyo código va en
  /// [ResultadoCarga.despachoCorte].
  Future<ResultadoCarga> asignarLote(
    List<GuiaNueva> guias, {
    bool despachoCorte = false,
    String? codigoCorte,
  }) async {
    final res = await _client.post(
      Uri.parse(
        despachoCorte
            ? '$apiBaseUrl/despachos-corte'
            : '$apiBaseUrl/guias/lote',
      ),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'guias': [for (final g in guias) g.toJson()],
        if (despachoCorte && codigoCorte != null) 'despachoCorte': codigoCorte,
      }),
    );
    if (res.statusCode != 200) _lanzarError(res);
    final cuerpo = _decodeBody(res);
    final resultados = cuerpo['resultados'] as List<dynamic>;
    return ResultadoCarga(
      despachoCorte: cuerpo['despacho_corte'] as String?,
      resultados: [
        for (final r in resultados.cast<Map<String, dynamic>>())
          r['guia'] is Map<String, dynamic>
              ? ResultadoRegistro.guia(
                  Guia.fromJson(r['guia'] as Map<String, dynamic>),
                )
              : ResultadoRegistro.error(
                  r['error'] as String? ?? 'No se pudo registrar.',
                  repetidaA: r['codigo'] == 'repetida_hoy'
                      ? (r['registradaA'] as String? ?? '')
                      : null,
                ),
      ],
    );
  }

  /// Llegada de un Despacho Corte: todas sus guías en camino quedan
  /// entregadas a la vez (sin foto). Devuelve las guías actualizadas.
  Future<List<Guia>> llegadaDespachoCorte(
    String codigo, {
    required double lat,
    required double lng,
    required String transportista,
  }) async {
    final res = await _client.post(
      Uri.parse(
        '$apiBaseUrl/despachos-corte/${Uri.encodeComponent(codigo)}/llegada',
      ),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'geo': {'lat': lat, 'lng': lng},
        'transportista': transportista,
      }),
    );
    if (res.statusCode != 200) _lanzarError(res);
    return [
      for (final g
          in (_decodeBody(res)['guias'] as List<dynamic>)
              .cast<Map<String, dynamic>>())
        Guia.fromJson(g),
    ];
  }

  /// Saca una guía de su Despacho Corte: sigue como tarea normal.
  Future<Guia> quitarDeDespachoCorte(Guia guia) async {
    final res = await _client.post(
      Uri.parse(
        '$apiBaseUrl/despachos-corte/'
        '${Uri.encodeComponent(guia.despachoCorte)}/quitar',
      ),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'numeroGuia': guia.numeroGuia,
        'fechaCreacion': _fechaCreacion(guia),
      }),
    );
    if (res.statusCode != 200) _lanzarError(res);
    return Guia.fromJson(_decodeBody(res));
  }

  Future<Guia> asignarNuevaGuia({
    required String numeroGuia,
    required TipoEntrega tipoEntrega,
    required String origen,
    required String destino,
    required String transportista,
    required String destinatario,
    required double lat,
    required double lng,
    String? numeroPedido,
    String? numeroEntrega,
  }) async {
    final res = await _client.post(
      Uri.parse('$apiBaseUrl/guias'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'numeroGuia': numeroGuia,
        'tipoEntrega': tipoEntrega.valorApi,
        'origen': origen,
        'destino': destino,
        'transportista': transportista,
        'destinatario': destinatario,
        'geo': {'lat': lat, 'lng': lng},
        if (numeroPedido != null && numeroPedido.isNotEmpty)
          'numeroPedido': numeroPedido,
        if (numeroEntrega != null && numeroEntrega.isNotEmpty)
          'numeroEntrega': numeroEntrega,
      }),
    );
    if (res.statusCode != 201) _lanzarError(res);
    // El backend devuelve la guía completa; si es uno antiguo que solo
    // manda {numeroGuia, estado}, se recarga la lista para obtenerla.
    final cuerpo = jsonDecode(res.body);
    if (cuerpo is Map<String, dynamic> && cuerpo['numero_guia'] is String) {
      return Guia.fromJson(cuerpo);
    }
    final guia = await buscarGuiaExacta(numeroGuia);
    if (guia == null) {
      throw ApiException('La guía se creó pero no se pudo recargar.');
    }
    return guia;
  }

  /// El registro más reciente con ese número.
  Future<Guia?> buscarGuiaExacta(String numeroGuia) async {
    Guia? encontrada;
    for (final g in await listarGuias()) {
      if (g.numeroGuia == numeroGuia &&
          (encontrada == null ||
              !g.fechaCreacion.isBefore(encontrada.fechaCreacion))) {
        encontrada = g;
      }
    }
    return encontrada;
  }

  /// Devuelve la guía actualizada y el aviso del backend sobre la foto, si
  /// lo hay. Si la foto de una entrega no se pudo guardar, el backend no la
  /// cierra (responde 503) y esto lanza [ApiException].
  Future<(Guia, String?)> actualizarEstado(
    String numeroGuia,
    EstadoGuia nuevoEstado, {
    double? lat,
    double? lng,
    bool porAdmin = false,
    Uint8List? foto,
    DateTime? fechaCreacion,
    LecturaComprobante? comprobante,
    DocClienteEntrega? docCliente,
    String observacion = '',
    String agenciaPaga = '',
  }) => enviarEstado(
    numeroGuia,
    cuerpoEstado(
      nuevoEstado,
      lat: lat,
      lng: lng,
      porAdmin: porAdmin,
      foto: foto,
      fechaCreacion: fechaCreacion,
      comprobante: comprobante,
      docCliente: docCliente,
      observacion: observacion,
      agenciaPaga: agenciaPaga,
    ),
  );

  /// Lo que se manda para cambiar el estado de una guía. Se arma una vez y
  /// se puede guardar en el celular para reenviarlo tal cual.
  static Map<String, dynamic> cuerpoEstado(
    EstadoGuia nuevoEstado, {
    double? lat,
    double? lng,
    bool porAdmin = false,
    Uint8List? foto,
    DateTime? fechaCreacion,
    LecturaComprobante? comprobante,
    DocClienteEntrega? docCliente,
    String observacion = '',
    String agenciaPaga = '',
  }) {
    final fotoDoc = docCliente?.foto;
    return {
      'estado': nuevoEstado.valorApi,
      'porAdmin': porAdmin,
      if (fechaCreacion != null)
        'fechaCreacion': fechaCreacion.toUtc().toIso8601String(),
      if (lat != null && lng != null) 'geo': {'lat': lat, 'lng': lng},
      if (foto != null) 'foto': _fotoJson(foto),
      // Ya leído por la app (aunque no haya): el backend no lo vuelve a
      // pedir a la IA. Si no viene, lo lee él de la foto.
      if (comprobante != null) 'comprobante': comprobante.$1?.toJson(),
      if (docCliente?.porCorreo ?? false)
        'docPorCorreo': true
      else if (fotoDoc != null)
        'docCliente': _fotoJson(fotoDoc),
      if (observacion.trim().isNotEmpty) 'observacion': observacion.trim(),
      if (agenciaPaga.isNotEmpty) 'agenciaPaga': agenciaPaga,
    };
  }

  /// Envía un cambio de estado ya armado con [cuerpoEstado].
  Future<(Guia, String?)> enviarEstado(
    String numeroGuia,
    Map<String, dynamic> cuerpo,
  ) async {
    final res = await _client.patch(
      Uri.parse('$apiBaseUrl/guias/$numeroGuia/estado'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(cuerpo),
    );
    if (res.statusCode != 200) _lanzarError(res);
    final json = _decodeBody(res);
    return (Guia.fromJson(json), json['aviso_foto'] as String?);
  }

  /// Pasa una tanda de fotos viejas de Vercel Blob a Google Drive (solo
  /// administrador). Se llama hasta que no queden pendientes.
  Future<ResultadoMigracion> migrarFotos() async {
    final res = await _client.post(Uri.parse('$apiBaseUrl/fotos/migrar'));
    if (res.statusCode != 200) _lanzarError(res);
    final json = _decodeBody(res);
    return (
      movidas: (json['movidas'] as num?)?.toInt() ?? 0,
      pendientes: (json['pendientes'] as num?)?.toInt() ?? 0,
      errores: [
        for (final e in (json['errores'] as List? ?? const []))
          if (e is Map) '${e['numero_guia']}: ${e['error']}',
      ],
    );
  }

  /// Busca en Drive las fotos que se guardaron tarde (la tarea se cerró
  /// sin foto) y las anota en su guía. Devuelve cuántas recuperó y, si
  /// Google Drive no responde, por qué (sin Drive nadie puede entregar).
  Future<({int recuperadas, String? errorDrive})> recuperarFotos() async {
    final res = await _client.post(Uri.parse('$apiBaseUrl/fotos/recuperar'));
    if (res.statusCode != 200) _lanzarError(res);
    final json = _decodeBody(res);
    return (
      recuperadas: (json['recuperadas'] as num?)?.toInt() ?? 0,
      errorDrive: json['errorDrive'] as String?,
    );
  }

  /// Si el backend tiene conectado el almacenamiento de fotos.
  Future<bool> almacenamientoFotosConfigurado() async {
    final res = await _client.get(Uri.parse('$apiBaseUrl/fotos/estado'));
    if (res.statusCode != 200) _lanzarError(res);
    return _decodeBody(res)['configurado'] == true;
  }

  /// Clave pública del servidor para suscribir el celular a los avisos.
  Future<String> claveAvisos() async {
    final res = await _client.get(Uri.parse('$apiBaseUrl/avisos/clave'));
    if (res.statusCode != 200) _lanzarError(res);
    return _decodeBody(res)['clave'] as String;
  }

  /// Guarda este celular para el recordatorio de las 6 p. m.
  Future<void> guardarSuscripcionAvisos(
    Map<String, dynamic> suscripcion,
  ) async {
    final res = await _client.post(
      Uri.parse('$apiBaseUrl/avisos/suscripcion'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'endpoint': suscripcion['endpoint'],
        'keys': suscripcion['keys'],
      }),
    );
    if (res.statusCode != 204) _lanzarError(res);
  }

  /// Avisa a los celulares con avisos activados que hay una versión nueva.
  /// Devuelve a cuántas personas les llegó.
  Future<int> avisarVersion() async {
    final res = await _client.post(Uri.parse('$apiBaseUrl/avisos/version'));
    if (res.statusCode != 200) _lanzarError(res);
    return _decodeBody(res)['personas'] as int? ?? 0;
  }

  /// Este celular deja de recibir avisos (al cerrar sesión).
  Future<void> quitarSuscripcionAvisos(String endpoint) async {
    final res = await _client.delete(
      Uri.parse('$apiBaseUrl/avisos/suscripcion'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'endpoint': endpoint}),
    );
    if (res.statusCode != 204) _lanzarError(res);
  }

  /// El transportista rechaza una tarea abierta con un motivo. El GPS va si
  /// se pudo leer (no es obligatorio para rechazar).
  Future<Guia> rechazarGuia(
    String numeroGuia,
    String motivo, {
    double? lat,
    double? lng,
    DateTime? fechaCreacion,
  }) async {
    final res = await _client.post(
      Uri.parse('$apiBaseUrl/guias/${Uri.encodeComponent(numeroGuia)}/rechazo'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'motivo': motivo,
        if (fechaCreacion != null)
          'fechaCreacion': fechaCreacion.toUtc().toIso8601String(),
        if (lat != null && lng != null) 'geo': {'lat': lat, 'lng': lng},
      }),
    );
    if (res.statusCode != 200) _lanzarError(res);
    return Guia.fromJson(_decodeBody(res));
  }

  Future<Guia> corregirNumeroGuia(
    String numeroAnterior,
    String numeroNuevo,
  ) async {
    final res = await _client.patch(
      Uri.parse('$apiBaseUrl/guias/$numeroAnterior/numero'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'numeroNuevo': numeroNuevo}),
    );
    if (res.statusCode != 200) _lanzarError(res);
    return Guia.fromJson(_decodeBody(res));
  }

  /// Identifica el registro exacto aunque el número se repita.
  static String _fechaCreacion(Guia g) =>
      g.fechaCreacion.toUtc().toIso8601String();

  String _rutaGuia(Guia g, [String sufijo = '']) =>
      '$apiBaseUrl/guias/${Uri.encodeComponent(g.numeroGuia)}$sufijo';

  /// Cambia el tipo de entrega (el transportista, solo en ruta). Para
  /// "entre sucursales" [destino] es el nombre de la sucursal.
  Future<Guia> cambiarTipoEntrega(
    Guia guia,
    TipoEntrega tipo, {
    String? destino,
    bool porAdmin = false,
  }) async {
    final res = await _client.patch(
      Uri.parse(_rutaGuia(guia, '/tipo')),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'tipoEntrega': tipo.valorApi,
        'destino': ?destino,
        'porAdmin': porAdmin,
        'fechaCreacion': _fechaCreacion(guia),
      }),
    );
    if (res.statusCode != 200) _lanzarError(res);
    return Guia.fromJson(_decodeBody(res));
  }

  /// El transportista pide borrar la tarea; decide el administrador.
  Future<Guia> pedirEliminacion(Guia guia, String motivo) async {
    final res = await _client.post(
      Uri.parse(_rutaGuia(guia, '/solicitud-eliminacion')),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'motivo': motivo,
        'fechaCreacion': _fechaCreacion(guia),
      }),
    );
    if (res.statusCode != 200) _lanzarError(res);
    return Guia.fromJson(_decodeBody(res));
  }

  /// La guía queda en custodia: el transportista se queda con la mercadería
  /// y la entrega directo al día siguiente (sigue en ruta).
  Future<Guia> ponerEnCustodia(Guia guia) async {
    final res = await _client.post(
      Uri.parse(_rutaGuia(guia, '/custodia')),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'fechaCreacion': _fechaCreacion(guia)}),
    );
    if (res.statusCode != 200) _lanzarError(res);
    return Guia.fromJson(_decodeBody(res));
  }

  /// Quita la custodia (se marcó por error).
  Future<Guia> quitarCustodia(Guia guia) async {
    final res = await _client.delete(
      Uri.parse(_rutaGuia(guia, '/custodia'))
          .replace(queryParameters: {'fechaCreacion': _fechaCreacion(guia)}),
    );
    if (res.statusCode != 200) _lanzarError(res);
    return Guia.fromJson(_decodeBody(res));
  }

  /// El transportista retira su pedido de eliminación.
  Future<Guia> retirarPedidoEliminacion(Guia guia) async {
    final res = await _client.delete(
      Uri.parse(_rutaGuia(guia, '/solicitud-eliminacion'))
          .replace(queryParameters: {'fechaCreacion': _fechaCreacion(guia)}),
    );
    if (res.statusCode != 200) _lanzarError(res);
    return Guia.fromJson(_decodeBody(res));
  }

  /// El administrador no aprueba borrar la tarea.
  Future<Guia> rechazarEliminacion(Guia guia) async {
    final res = await _client.post(
      Uri.parse(_rutaGuia(guia, '/solicitud-eliminacion/rechazo')),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'fechaCreacion': _fechaCreacion(guia)}),
    );
    if (res.statusCode != 200) _lanzarError(res);
    return Guia.fromJson(_decodeBody(res));
  }

  /// Sub administrador: los transportistas a su cargo.
  Future<List<String>> listarEquipo() async {
    final res = await _client.get(
      Uri.parse('$apiBaseUrl/transportistas/equipo'),
    );
    if (res.statusCode != 200) _lanzarError(res);
    return [
      for (final t in jsonDecode(res.body) as List)
        (t as Map<String, dynamic>)['nombre'] as String,
    ];
  }

  /// Los transportistas activos (para elegir a quién pasar una tarea).
  Future<List<String>> listarTransportistas() async {
    final res = await _client.get(Uri.parse('$apiBaseUrl/transportistas'));
    if (res.statusCode != 200) _lanzarError(res);
    final lista = jsonDecode(res.body) as List<dynamic>;
    return [
      for (final e in lista) (e as Map<String, dynamic>)['nombre'] as String,
    ];
  }

  /// [de] pasa la tarea a [a]; queda pendiente hasta que [a] responda.
  Future<Guia> pedirTransbordo(
    Guia guia, {
    required String de,
    required String a,
  }) async {
    final res = await _client.post(
      Uri.parse(_rutaGuia(guia, '/transbordo')),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'de': de,
        'a': a,
        'fechaCreacion': _fechaCreacion(guia),
      }),
    );
    if (res.statusCode != 200) _lanzarError(res);
    return Guia.fromJson(_decodeBody(res));
  }

  /// Quien envió el transbordo lo cancela.
  Future<Guia> cancelarTransbordo(Guia guia) async {
    final res = await _client.delete(
      Uri.parse(_rutaGuia(guia, '/transbordo'))
          .replace(queryParameters: {'fechaCreacion': _fechaCreacion(guia)}),
    );
    if (res.statusCode != 200) _lanzarError(res);
    return Guia.fromJson(_decodeBody(res));
  }

  /// [quien] acepta o rechaza el transbordo que le enviaron.
  Future<Guia> responderTransbordo(
    Guia guia, {
    required String quien,
    required bool acepta,
  }) async {
    final res = await _client.post(
      Uri.parse(_rutaGuia(guia, '/transbordo/respuesta')),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'quien': quien,
        'acepta': acepta,
        'fechaCreacion': _fechaCreacion(guia),
      }),
    );
    if (res.statusCode != 200) _lanzarError(res);
    return Guia.fromJson(_decodeBody(res));
  }

  /// Borra la tarea de la hoja (administrador; solo en ruta).
  Future<void> eliminarGuia(Guia guia) async {
    final res = await _client.delete(
      Uri.parse(_rutaGuia(guia))
          .replace(queryParameters: {'fechaCreacion': _fechaCreacion(guia)}),
    );
    if (res.statusCode != 200) _lanzarError(res);
  }

  /// Quita la foto de la entrega (administrador). Devuelve la guía y, si el
  /// archivo no se pudo borrar, el aviso.
  Future<(Guia, String?)> eliminarFotoEntrega(Guia guia) async {
    final res = await _client.delete(
      Uri.parse(_rutaGuia(guia, '/foto'))
          .replace(queryParameters: {'fechaCreacion': _fechaCreacion(guia)}),
    );
    if (res.statusCode != 200) _lanzarError(res);
    final json = _decodeBody(res);
    return (Guia.fromJson(json), json['aviso_foto'] as String?);
  }
}

/// Guías que se pueden registrar de una vez (lo mismo valida el backend).
const maxGuiasPorCarga = 30;

/// Una guía por registrar en una carga masiva (POST /guias/lote).
/// Lo que movería (o movió) el archivo por año.
class PlanArchivo {
  const PlanArchivo({
    required this.hasta,
    required this.total,
    required this.porPestana,
    required this.ejecutado,
    this.maximo,
  });

  /// Día 1 del mes de corte (`AAAA-MM-01`): se archiva lo registrado antes.
  final String hasta;

  /// El corte más reciente permitido (el día 1 del mes en curso).
  final String? maximo;
  final int total;
  final Map<String, int> porPestana;
  final bool ejecutado;

  factory PlanArchivo.fromJson(Map<String, dynamic> json) => PlanArchivo(
    hasta: json['hasta'] as String? ?? '',
    maximo: json['maximo'] as String?,
    total: (json['total'] as num?)?.toInt() ?? 0,
    porPestana: {
      for (final e
          in ((json['porPestana'] as Map<String, dynamic>?) ?? const {})
              .entries)
        e.key: (e.value as num).toInt(),
    },
    ejecutado: json['ejecutar'] == true,
  );
}

class GuiaNueva {
  const GuiaNueva({
    required this.numeroGuia,
    required this.tipoEntrega,
    required this.origen,
    required this.destino,
    required this.transportista,
    required this.destinatario,
    required this.lat,
    required this.lng,
    this.numeroPedido = '',
    this.numeroEntrega = '',
    this.comprobante,
    this.confirmarRepetida = false,
  });

  final String numeroGuia;
  final TipoEntrega tipoEntrega;
  final String origen;
  final String destino;
  final String transportista;
  final String destinatario;
  final double lat;
  final double lng;
  final String numeroPedido;
  final String numeroEntrega;

  /// El comprobante de agencia leído de la foto (null si no hay).
  final ComprobanteAgencia? comprobante;

  /// Ya la registró hoy y confirmó que quiere registrarla otra vez.
  final bool confirmarRepetida;

  Map<String, dynamic> toJson() => {
    'numeroGuia': numeroGuia,
    'tipoEntrega': tipoEntrega.valorApi,
    'origen': origen,
    'destino': destino,
    'transportista': transportista,
    'destinatario': destinatario,
    'geo': {'lat': lat, 'lng': lng},
    if (numeroPedido.isNotEmpty) 'numeroPedido': numeroPedido,
    if (numeroEntrega.isNotEmpty) 'numeroEntrega': numeroEntrega,
    if (comprobante case final c?) 'comprobante': c.toJson(),
    if (confirmarRepetida) 'confirmarRepetida': true,
  };
}

/// El comprobante que la app ya leyó de una foto de entrega: `(null,)` si
/// la IA no encontró ninguno. Se manda para que el backend no lo vuelva a
/// leer.
typedef LecturaComprobante = (ComprobanteAgencia?,);

/// Resultado de una carga masiva: el de cada guía, en orden, y el código
/// del Despacho Corte si fue uno (null si ninguna se registró).
class ResultadoCarga {
  const ResultadoCarga({required this.resultados, this.despachoCorte});

  final List<ResultadoRegistro> resultados;
  final String? despachoCorte;
}

/// Lo que pasó con una guía de la carga masiva: creada o con su error.
class ResultadoRegistro {
  const ResultadoRegistro.guia(Guia this.guia) : error = null, repetidaA = null;
  const ResultadoRegistro.error(String this.error, {this.repetidaA})
    : guia = null;

  final Guia? guia;
  final String? error;

  /// Si no se registró porque ya la registró hoy: la hora ("09:14") de ese
  /// registro. La app pregunta si registrarla igual.
  final String? repetidaA;
}

/// Agrega el token de la sesión a cada pedido. Si el servidor responde 401
/// (la sesión venció), pide un token nuevo con [GuiasApi.alVencerSesion] y
/// repite el pedido una sola vez; así el usuario no nota el vencimiento.
class _ClienteConSesion extends http.BaseClient {
  _ClienteConSesion(this._interno, this._api);

  final http.Client _interno;
  final GuiasApi _api;

  void _ponerToken(http.BaseRequest request) {
    final token = _api.token;
    if (token != null) request.headers['Authorization'] = 'Bearer $token';
  }

  /// Copia de un pedido para repetirlo (uno ya enviado no se puede reusar).
  static http.Request? _copia(http.BaseRequest original) {
    if (original is! http.Request) return null;
    return http.Request(original.method, original.url)
      ..headers.addAll(original.headers)
      ..followRedirects = original.followRedirects
      ..bodyBytes = original.bodyBytes;
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (request.method == 'GET') return _enviar(request);
    _api.enviando++;
    try {
      return await _enviar(request);
    } finally {
      _api.enviando--;
    }
  }

  Future<http.StreamedResponse> _enviar(http.BaseRequest request) async {
    final esLogin = request.url.path.endsWith('/auth/login');
    if (esLogin) return _interno.send(request);
    final repetir = _copia(request);
    _ponerToken(request);
    final res = await _interno.send(request);
    final renovar = _api.alVencerSesion;
    if (res.statusCode != 401 || repetir == null || renovar == null) {
      return res;
    }
    final nuevo = await renovar();
    if (nuevo == null) return res;
    await res.stream.drain<void>();
    _ponerToken(repetir);
    return _interno.send(repetir);
  }

  @override
  void close() => _interno.close();
}
