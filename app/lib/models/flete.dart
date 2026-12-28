import 'package:intl/intl.dart';

import 'despacho.dart' show numeroCorto;

/// El flete de "Traslado proveedor": con el tarifario del transporte (pestaña
/// "Fletes" del Excel, ver backend/src/fletes.js), hasta dónde lleva cada guía
/// y cuánto cuesta.

final _montoSoles = NumberFormat('#,##0.00', 'en_US');

/// "S/ 1,234.50".
String soles(double monto) => 'S/ ${_montoSoles.format(monto)}';

/// Una tarifa por kilo: con dos decimales, o hasta cuatro si los tiene.
String _tarifa(double n) =>
    'S/ ${n.toStringAsFixed(4).replaceFirst(RegExp(r'0{1,2}$'), '')}';

double _centavos(double n) => (n * 100).round() / 100;

/// "Piura (Aéreo)" → "PIURA": para comparar nombres de lugares.
String claveLugar(String texto) {
  const con = 'ÁÉÍÓÚÜÀÈÌÒÙ', sin = 'AEIOUUAEIOU';
  var t = texto.toUpperCase().replaceAll(RegExp(r'\(.*?\)'), ' ');
  for (var i = 0; i < con.length; i++) {
    t = t.replaceAll(con[i], sin[i]);
  }
  return t.replaceAll(RegExp(r'[^A-ZÑ0-9/]+'), ' ').trim();
}

/// "PUERTO MALDONADO" → "Puerto Maldonado"; sin lo que va entre paréntesis.
String nombreLugar(String texto) => texto
    .replaceAll(RegExp(r'\(.*?\)'), '')
    .trim()
    .toLowerCase()
    .replaceAllMapped(
      RegExp(r'(^|[\s/])(\S)'),
      (m) => '${m[1]}${m[2]!.toUpperCase()}',
    );

/// La ciudad con la que figura en un tarifario una provincia (o un almacén)
/// que se llama distinto.
const _otrosNombres = {
  'CALLAO': ['LIMA'],
  'ATE': ['LIMA'],
  'SANTA CLARA': ['LIMA'],
  'HUAURA': ['HUACHO'],
  'SANTA': ['CHIMBOTE'],
  'SAN ROMAN': ['JULIACA'],
  'MAYNAS': ['IQUITOS'],
  'CORONEL PORTILLO': ['PUCALLPA'],
  'TAMBOPATA': ['PUERTO MALDONADO', 'MADRE DIOS', 'MADRE DE DIOS'],
  'SAN MARTIN': ['TARAPOTO'],
  'HUAMANGA': ['AYACUCHO'],
  'PACASMAYO': ['PACASMA'],
};

/// Los tres tramos "DISTRITO - PROVINCIA - DEPARTAMENTO" con que termina una
/// dirección; si no los tiene, lo último que dice.
List<String> _tramosDe(String direccion) {
  final m = RegExp(r'([^,-]+?)\s*-\s*([^,-]+?)\s*-\s*([^,-]+)$')
      .firstMatch(direccion.trim());
  if (m != null) return [m[1]!.trim(), m[2]!.trim(), m[3]!.trim()];
  return [direccion.split(RegExp(r'\s+-\s+|,')).last.trim()];
}

/// Cómo se le dice al lugar de una dirección: "CAYMA - AREQUIPA - AREQUIPA" es
/// Arequipa, "MOLLENDO - ISLAY - AREQUIPA" es Mollendo.
String ciudadDe(String direccion) => switch (_tramosDe(direccion)) {
  [_, final provincia, final departamento]
      when claveLugar(provincia) == claveLugar(departamento) =>
    nombreLugar(provincia),
  [final distrito, ...] => nombreLugar(distrito),
  _ => '',
};

/// Con qué nombres puede estar esa dirección en el tarifario, del más preciso
/// al menos: el distrito, la provincia y la capital de la provincia. El
/// departamento no: sería otra ciudad.
List<String> _nombresDe(String direccion) {
  final [distrito, ...resto] = _tramosDe(direccion).map(claveLugar).toList();
  final provincia = resto.isEmpty ? distrito : resto.first;
  return [distrito, provincia, ...?_otrosNombres[provincia]];
}

/// "Chepén/Pacasmayo" sirve para las dos.
bool _seLlama(String enTarifario, String nombre) =>
    nombre.isNotEmpty &&
    claveLugar(enTarifario).split('/').any((n) => n.trim() == nombre);

/// Lo que se cobra hasta cierto peso.
class TramoFlete {
  const TramoFlete({
    this.hasta,
    this.menosDe,
    this.fijo,
    this.porKg,
    this.porBulto = false,
  });

  final double? hasta;
  final double? menosDe;

  /// Un monto fijo ([porBulto]: por cada bulto) o una tarifa por kilo; ninguno
  /// si en el tarifario falta ese precio.
  final double? fijo;
  final double? porKg;
  final bool porBulto;

  bool abarca(double kg) =>
      (hasta == null || kg <= hasta!) && (menosDe == null || kg < menosDe!);

  factory TramoFlete.fromJson(Map<String, dynamic> json) => TramoFlete(
    hasta: (json['hasta'] as num?)?.toDouble(),
    menosDe: (json['menosDe'] as num?)?.toDouble(),
    fijo: (json['fijo'] as num?)?.toDouble(),
    porKg: (json['porKg'] as num?)?.toDouble(),
    porBulto: json['porBulto'] == true,
  );
}

/// Una fila del tarifario.
class RutaFlete {
  const RutaFlete({
    required this.origen,
    required this.destino,
    this.servicio = 'Terrestre',
    this.tramos = const [],
    this.base = const [],
    this.minimo = 0,
  });

  final String origen;
  final String destino;
  final String servicio;
  final List<TramoFlete> tramos;

  /// El cargo base según el peso; el último va sin `hasta`.
  final List<({double? hasta, double monto})> base;
  final double minimo;

  bool get aerea => claveLugar(servicio).startsWith('AEREO');

  /// "Aéreo", "Fluvial"…; vacío si va por tierra, que es lo normal.
  String get modo {
    if (aerea) {
      return claveLugar(servicio).contains('URG') ? 'Aéreo urgente' : 'Aéreo';
    }
    final nota = RegExp(r'\((.*?)\)').firstMatch(destino)?[1] ?? '';
    if (nota.isNotEmpty) return nota;
    return claveLugar(servicio) == 'TERRESTRE' ? '' : servicio;
  }

  factory RutaFlete.fromJson(Map<String, dynamic> json) => RutaFlete(
    origen: json['origen'] as String,
    destino: json['destino'] as String,
    servicio: json['servicio'] as String? ?? 'Terrestre',
    tramos: [
      for (final t in (json['tramos'] as List).cast<Map<String, dynamic>>())
        TramoFlete.fromJson(t),
    ],
    base: [
      for (final b in (json['base'] as List).cast<Map<String, dynamic>>())
        (
          hasta: (b['hasta'] as num?)?.toDouble(),
          monto: (b['monto'] as num).toDouble(),
        ),
    ],
    minimo: (json['minimo'] as num?)?.toDouble() ?? 0,
  );

  /// null si a esta ruta le falta el precio para ese peso.
  CuentaFlete? cuenta(
    double peso, {
    int? bultos,
    double? volumen,
    double? kgPorM3,
  }) {
    final deVolumen = (volumen ?? 0) * (kgPorM3 ?? 0);
    final kg = peso > deVolumen ? peso : deVolumen;
    final porVolumen = deVolumen > peso;
    // A 1 el volumen se compara directo con el peso: no son kilos.
    final directo = porVolumen && kgPorM3 == 1;
    final cobrado = directo ? numeroCorto(_centavos(kg)) : _kilos(kg);
    final tramo = tramos.where((t) => t.abarca(kg)).firstOrNull;
    if (tramo?.fijo case final fijo?) {
      final veces = tramo!.porBulto && (bultos ?? 1) > 1 ? bultos! : 1;
      return CuentaFlete(
        kilos: cobrado,
        porVolumen: porVolumen,
        concepto: veces > 1
            ? '$veces bultos × ${soles(fijo)}'
            : 'Tarifa fija hasta ${_kilos(tramo.hasta ?? kg)}',
        subtotal: _centavos(fijo * veces),
        total: _centavos(fijo * veces),
      );
    }
    final porKg = tramo?.porKg;
    if (porKg == null) return null;
    final cargo =
        base
            .where((b) => b.hasta == null || kg <= b.hasta!)
            .firstOrNull
            ?.monto ??
        0;
    final suma = _centavos(kg * porKg + cargo);
    return CuentaFlete(
      kilos: cobrado,
      porVolumen: porVolumen,
      concepto: '$cobrado × ${_tarifa(porKg)}',
      subtotal: _centavos(kg * porKg),
      base: cargo,
      minimo: minimo,
      total: suma > minimo ? suma : _centavos(minimo),
    );
  }
}

/// "Ica", "Ica y Tacna", "Ica, Tacna y Cusco".
String _enumerar(List<String> nombres) => nombres.length < 2
    ? nombres.join()
    : '${nombres.sublist(0, nombres.length - 1).join(', ')} y ${nombres.last}';

String _kilos(double kg) {
  final n = _centavos(kg);
  return '${n == n.roundToDouble() ? n.toInt() : n} kg';
}

/// De dónde sale el flete.
class CuentaFlete {
  const CuentaFlete({
    required this.kilos,
    required this.concepto,
    required this.subtotal,
    required this.total,
    this.porVolumen = false,
    this.base = 0,
    this.minimo = 0,
  });

  /// Lo que se cobra: "15 kg" del peso o, si es más, del volumen llevado a
  /// kilos; "20" si el volumen se cobra tal cual.
  final String kilos;
  final bool porVolumen;

  /// "100 kg × S/ 0.82".
  final String concepto;
  final double subtotal;
  final double base;
  final double minimo;
  final double total;

  bool get cobraMinimo => minimo > _centavos(subtotal + base);
}

/// A dónde llega un transporte desde una ciudad, y cómo va. Si en el
/// tarifario está repetido, vale la primera fila que tenga precio.
class DestinoFlete {
  const DestinoFlete(this.filas);

  final List<RutaFlete> filas;

  String get nombre => nombreLugar(filas.first.destino);
  String get modo => filas.first.modo;
  String get etiqueta => modo.isEmpty ? nombre : '$nombre · $modo';
}

/// El tarifario de un transporte.
class Tarifario {
  Tarifario({this.rutas = const [], this.kgPorM3Terrestre, this.kgPorM3Aereo});

  final List<RutaFlete> rutas;

  /// Cuántos kilos cobra por 1 m³; null si el volumen no cuenta.
  final double? kgPorM3Terrestre;
  final double? kgPorM3Aereo;

  factory Tarifario.fromJson(Map<String, dynamic> json) {
    final kg = json['kg_por_m3'] as Map<String, dynamic>? ?? const {};
    return Tarifario(
      rutas: [
        for (final r in (json['rutas'] as List).cast<Map<String, dynamic>>())
          RutaFlete.fromJson(r),
      ],
      kgPorM3Terrestre: (kg['terrestre'] as num?)?.toDouble(),
      kgPorM3Aereo: (kg['aereo'] as num?)?.toDouble(),
    );
  }

  bool get vacio => rutas.isEmpty;

  /// Las ciudades de las que sale.
  late final List<String> origenes = <String>{
    for (final r in rutas) nombreLugar(r.origen),
  }.toList()..sort();

  final _destinos = <String, List<DestinoFlete>>{};

  String? _ciudadDeSalida(String direccion) {
    for (final n in _nombresDe(direccion)) {
      final o = origenes.where((o) => _seLlama(o, n)).firstOrNull;
      if (o != null) return o;
    }
    return null;
  }

  /// De dónde sale: la partida de la guía o, si de ahí el transporte no sale o
  /// no va a [llegada], la ciudad del almacén. null si no sale de ninguna.
  String? origenDe(String partida, String almacen, String llegada) {
    final salidas = [?_ciudadDeSalida(partida), ?_ciudadDeSalida(almacen)];
    return salidas.where((o) => destinoPara(o, llegada) != null).firstOrNull ??
        salidas.firstOrNull;
  }

  /// A dónde llega desde [origen], por orden alfabético y primero por tierra.
  List<DestinoFlete> destinosDesde(String origen) =>
      _destinos[claveLugar(origen)] ??= _agrupar(claveLugar(origen));

  List<DestinoFlete> _agrupar(String desde) {
    final grupos = <String, List<RutaFlete>>{};
    for (final r in rutas) {
      if (claveLugar(r.origen) != desde) continue;
      (grupos['${claveLugar(r.destino)}|${r.modo}'] ??= []).add(r);
    }
    return grupos.values.map(DestinoFlete.new).toList()..sort((a, b) {
      final c = claveLugar(a.nombre).compareTo(claveLugar(b.nombre));
      if (c != 0) return c;
      final aereas =
          (a.filas.first.aerea ? 1 : 0) - (b.filas.first.aerea ? 1 : 0);
      return aereas != 0 ? aereas : a.modo.compareTo(b.modo);
    });
  }

  /// Hasta dónde lleva algo que va a esa dirección; null si no llega ahí.
  DestinoFlete? destinoPara(String origen, String llegada) {
    final destinos = destinosDesde(origen);
    for (final n in _nombresDe(llegada)) {
      final d = destinos.where((d) => _seLlama(d.nombre, n)).firstOrNull;
      if (d != null) return d;
    }
    return null;
  }

  CuentaFlete? cuenta(
    DestinoFlete destino, {
    required double? peso,
    int? bultos,
    double? volumen,
  }) {
    if (peso == null) return null;
    for (final r in destino.filas) {
      final c = r.cuenta(
        peso,
        bultos: bultos,
        volumen: volumen,
        kgPorM3: r.aerea ? kgPorM3Aereo : kgPorM3Terrestre,
      );
      if (c != null) return c;
    }
    return null;
  }
}

/// La ruta elegida a mano: a un destino del tarifario o, si no está en la
/// lista, a una ciudad escrita (sin flete).
class RutaElegida {
  const RutaElegida({
    required this.origen,
    required this.hasta,
    this.modo = '',
  });

  final String origen;
  final String hasta;
  final String modo;
}

/// Cómo va una guía (o un consolidado): de dónde sale, hasta dónde la lleva el
/// transporte y cuánto cuesta.
class FleteGuia {
  const FleteGuia._({
    required this.destinoGuia,
    this.origen,
    this.destino,
    this.escrita = '',
    this.cuenta,
    this.peso,
  });

  /// [ciudades]: a dónde dicen las guías que van. [elegida]: lo que se cambió
  /// a mano, si se cambió.
  factory FleteGuia.de(
    Tarifario tarifario, {
    required List<({String partida, String destino})> guias,
    required String almacen,
    RutaElegida? elegida,
    int? bultos,
    double? peso,
    double? volumen,
  }) {
    final ciudades = <String>{for (final g in guias) ciudadDe(g.destino)}
      ..remove('');
    var origen = elegida?.origen;
    DestinoFlete? destino;
    var escrita = '';
    if (elegida != null) {
      destino = tarifario
          .destinosDesde(elegida.origen)
          .where((d) => d.nombre == elegida.hasta && d.modo == elegida.modo)
          .firstOrNull;
      if (destino == null) escrita = elegida.hasta;
    } else {
      final rutas = [
        for (final g in guias)
          (tarifario.origenDe(g.partida, almacen, g.destino), g.destino),
      ];
      final origenes = {for (final (o, _) in rutas) o};
      origen = origenes.length == 1 ? origenes.single : null;
      if (origen != null) {
        final destinos = {
          for (final (_, d) in rutas)
            tarifario.destinoPara(origen, d)?.etiqueta,
        };
        if (destinos.length == 1 && destinos.single != null) {
          destino = tarifario.destinoPara(origen, guias.first.destino);
        }
      }
    }
    return FleteGuia._(
      destinoGuia: _enumerar(ciudades.toList()),
      origen: origen,
      destino: destino,
      escrita: escrita,
      peso: peso,
      cuenta: destino == null
          ? null
          : tarifario.cuenta(
              destino,
              peso: peso,
              bultos: bultos,
              volumen: volumen,
            ),
    );
  }

  /// A dónde va según la guía.
  final String destinoGuia;

  /// null si el transporte no sale de ahí (según el tarifario).
  final String? origen;
  final DestinoFlete? destino;

  /// La ciudad escrita a mano, que no está en el tarifario.
  final String escrita;
  final CuentaFlete? cuenta;
  final double? peso;

  /// El transporte no llega a donde va la guía y nadie ha dicho hasta dónde
  /// la lleva: así no se despacha.
  bool get faltaElegir => origen != null && destino == null && escrita.isEmpty;

  String get hasta => destino?.nombre ?? escrita;
  String get ruta => '${origen ?? ''} → ${destino?.etiqueta ?? escrita}';

  /// Lo lleva a otra ciudad que la de la guía.
  bool get quedaAntes =>
      hasta.isNotEmpty &&
      destinoGuia.isNotEmpty &&
      !_nombresDe(destinoGuia).any((n) => _seLlama(hasta, n));

  Map<String, dynamic>? toJson() => hasta.isEmpty
      ? null
      : {'desde': ?origen, 'hasta': hasta, 'monto': ?cuenta?.total};
}
