import 'dart:math';

import 'despacho.dart';
import 'flete.dart';
import 'guia.dart';

/// Lo que manda la app de "Traslado proveedor" (ver backend/src/
/// transporteCarga.js y hojaDespacho.js).

/// Fotos a la vez: una por una, o en un consolidado.
const maxTraslados = 50;
const maxConsolidado = 25;

/// Un código único para una foto, un consolidado o una hoja: si el pedido se
/// repite porque no llegó la respuesta, el servidor no lo guarda dos veces.
String codigoUnico() {
  final azar = Random.secure();
  return '${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}-'
      '${[for (var i = 0; i < 10; i++) azar.nextInt(36).toRadixString(36)].join()}';
}

/// La foto no sirve y hay que repetirla: por qué.
class FallaLectura {
  const FallaLectura({
    required this.motivo,
    required this.mensaje,
    this.lecturas = const [],
  });

  /// "Borrosa", "Lectura dudosa", "Nro inválido", "Sin nro guía".
  final String motivo;
  final String mensaje;

  /// Las dos lecturas del número, cuando no coinciden.
  final List<String> lecturas;
}

/// Lo que la IA leyó de una guía.
class LecturaTraslado {
  const LecturaTraslado({
    this.numero = '',
    this.cliente = '',
    this.ruc = '',
    this.partida = '',
    this.destino = '',
    this.pedido = '',
    this.entrega = '',
    this.bultos,
    this.peso,
    this.volumen,
    this.volumenDudoso = false,
    this.falla,
  });

  final String numero;
  final String cliente;
  final String ruc;
  final String partida;
  final String destino;
  final String pedido;
  final String entrega;

  /// Lo anotado a mano (B, P y V); null si no se leyó con seguridad.
  final int? bultos;
  final double? peso;
  final double? volumen;

  /// Hay una V anotada, pero no se leyó con seguridad.
  final bool volumenDudoso;
  final FallaLectura? falla;

  factory LecturaTraslado.fromJson(Map<String, dynamic> json) {
    String texto(String campo) => json[campo] as String? ?? '';
    final error = json['error'] as Map<String, dynamic>?;
    return LecturaTraslado(
      numero: texto('numero_guia'),
      cliente: texto('cliente'),
      ruc: texto('ruc'),
      partida: texto('partida'),
      destino: texto('destino'),
      pedido: texto('numero_pedido'),
      entrega: texto('numero_entrega'),
      bultos: (json['bultos'] as num?)?.toInt(),
      peso: (json['peso'] as num?)?.toDouble(),
      volumen: (json['volumen'] as num?)?.toDouble(),
      volumenDudoso: json['volumen_dudoso'] == true,
      falla: error == null
          ? null
          : FallaLectura(
              motivo: error['motivo'] as String? ?? 'Repite la foto',
              mensaje: error['msg'] as String? ?? '',
              lecturas: [
                for (final l in error['lecturas'] as List? ?? const []) '$l',
              ],
            ),
    );
  }
}

/// Una guía por despachar.
class GuiaTraslado {
  const GuiaTraslado({
    required this.escaneo,
    required this.lectura,
    required this.lat,
    required this.lng,
    this.bultos,
    this.peso,
    this.volumen,
    this.flete,
  });

  final String escaneo;
  final LecturaTraslado lectura;
  final double lat;
  final double lng;

  /// null en un consolidado (ahí van los de todo el lote).
  final int? bultos;
  final double? peso;

  /// Opcional: no todas las guías lo traen.
  final double? volumen;

  /// Hasta dónde la lleva el transporte y cuánto cuesta, si está en el
  /// tarifario.
  final FleteGuia? flete;

  Map<String, dynamic> toJson() => {
    'escaneo': escaneo,
    'numeroGuia': lectura.numero,
    'cliente': lectura.cliente,
    'ruc': lectura.ruc,
    'partida': lectura.partida,
    'destino': lectura.destino,
    'numeroPedido': lectura.pedido,
    'numeroEntrega': lectura.entrega,
    'bultos': ?bultos,
    'peso': ?peso,
    'volumen': ?volumen,
    'flete': ?flete?.toJson(),
    'geo': {'lat': lat, 'lng': lng},
  };
}

/// Varias guías juntas: un solo peso, bultos y volumen para todas.
class Consolidado {
  const Consolidado({
    required this.id,
    required this.bultos,
    required this.peso,
    this.volumen,
    this.flete,
  });

  final String id;
  final int bultos;
  final double peso;
  final double? volumen;
  final FleteGuia? flete;

  Map<String, dynamic> toJson() => {
    'id': id,
    'bultos': bultos,
    'peso': peso,
    'volumen': ?volumen,
    'flete': ?flete?.toJson(),
  };
}

class ResultadoTraslado {
  const ResultadoTraslado({
    required this.hoja,
    required this.codigo,
    required this.guias,
    required this.cerradas,
  });

  /// La hoja con todas sus guías; null si se guardaron pero no se pudo leer.
  final HojaDespacho? hoja;

  /// "CONS-0001", si fue un consolidado.
  final String codigo;

  /// En el mismo orden en que se mandaron. `aviso`: ya se había escaneado.
  final List<({String? error, String? aviso, bool guardada})> guias;

  /// Las que además estaban pendientes como tarea de ese almacén.
  final List<Guia> cerradas;
}

/// Una fila de la hoja de despacho: una guía o un consolidado entero.
class FilaHoja {
  const FilaHoja({
    required this.codigo,
    required this.cliente,
    required this.distrito,
    required this.guias,
    required this.texto,
    required this.bultos,
    required this.peso,
    this.volumen,
    this.fleteHasta = '',
    this.flete,
  });

  /// "CONS-0001"; vacío si es una guía sola.
  final String codigo;
  final String cliente;
  final String distrito;
  final List<String> guias;

  /// "T001-100205 - 100206 - 100207".
  final String texto;
  final int? bultos;
  final double? peso;
  final double? volumen;

  /// Hasta dónde lo lleva el transporte y cuánto cuesta (null: sin tarifa).
  final String fleteHasta;
  final double? flete;

  String get medidas => textoMedidas(bultos, peso, volumen);

  factory FilaHoja.fromJson(Map<String, dynamic> json) => FilaHoja(
    codigo: json['codigo'] as String? ?? '',
    cliente: json['cliente'] as String? ?? '',
    distrito: json['distrito'] as String? ?? '',
    guias: [for (final g in json['guias'] as List) '$g'],
    texto: json['texto'] as String? ?? '',
    bultos: (json['bultos'] as num?)?.toInt(),
    peso: (json['peso'] as num?)?.toDouble(),
    volumen: (json['volumen'] as num?)?.toDouble(),
    fleteHasta: json['flete_hasta'] as String? ?? '',
    flete: (json['flete'] as num?)?.toDouble(),
  );

  static List<FilaHoja> lista(dynamic json) => [
    for (final f in (json as List).cast<Map<String, dynamic>>())
      FilaHoja.fromJson(f),
  ];
}

/// `volumen` y `flete` son null si ninguna los trae.
({int guias, int bultos, double peso, double? volumen, double? flete})
totalesDe(Iterable<FilaHoja> filas) {
  var guias = 0, bultos = 0;
  var peso = 0.0, volumen = 0.0, flete = 0.0;
  for (final f in filas) {
    guias += f.guias.length;
    bultos += f.bultos ?? 0;
    peso += f.peso ?? 0;
    volumen += f.volumen ?? 0;
    flete += f.flete ?? 0;
  }
  return (
    guias: guias,
    bultos: bultos,
    peso: (peso * 100).round() / 100,
    volumen: volumen == 0 ? null : (volumen * 1000).round() / 1000,
    flete: flete == 0 ? null : (flete * 100).round() / 100,
  );
}

/// Una hoja de despacho: lo que se lleva un transporte, para imprimir y
/// firmar. Ese día se le pueden agregar más guías.
class HojaDespacho {
  const HojaDespacho({
    required this.id,
    required this.codigo,
    required this.fecha,
    required this.dia,
    required this.transporte,
    required this.almacen,
    required this.filas,
  });

  final String id;

  /// "DESP-0001".
  final String codigo;

  /// Cuándo entró la última guía.
  final DateTime fecha;

  /// "2026-12-24", en Perú.
  final String dia;
  final String transporte;
  final String almacen;
  final List<FilaHoja> filas;

  factory HojaDespacho.fromJson(Map<String, dynamic> json) => HojaDespacho(
    id: json['id'] as String? ?? '',
    codigo: json['codigo'] as String? ?? '',
    fecha: DateTime.parse(json['fecha'] as String),
    dia: json['dia'] as String? ?? '',
    transporte: json['transporte'] as String? ?? '',
    almacen: json['almacen'] as String? ?? '',
    filas: FilaHoja.lista(json['filas']),
  );
}

/// El día de hoy en Perú, como lo usa el servidor ("2026-12-24").
String hoyEnPeru() => DateTime.now()
    .toUtc()
    .subtract(const Duration(hours: 5))
    .toIso8601String()
    .substring(0, 10);
