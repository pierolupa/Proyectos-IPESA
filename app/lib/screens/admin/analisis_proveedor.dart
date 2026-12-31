part of 'dashboard.dart';

// Análisis por proveedor: lo que los almacenes mandaron con un transporte de
// fuera ("Traslado proveedor"): cuántas guías, bultos, peso y volumen, y
// cuánto costó el flete. Un consolidado es un solo envío: sus medidas y su
// flete son los de todo el lote y se cuentan una vez.

/// Lo que se cobra una vez: una guía suelta o un consolidado.
class EnvioProveedor {
  EnvioProveedor(this.guias);

  /// En el orden en que se escanearon.
  final List<Despacho> guias;

  Despacho get _una => guias.first;
  String get consolidado => _una.consolidado;
  String get hoja => _una.hojaDespacho;
  DateTime get fecha => _una.fecha;
  int? get bultos => _una.bultos;
  double? get peso => _una.peso;
  double? get volumen => _una.volumen;
  double? get flete => _una.flete;

  String get proveedor => _sinEspacios(_una.transporte).isEmpty
      ? 'Sin proveedor'
      : _sinEspacios(_una.transporte);

  /// La cuenta que lo registró ("Almacen Chiclayo").
  String get usuario => _sinEspacios(_una.almacenTraslado).isEmpty
      ? 'Sin usuario'
      : _sinEspacios(_una.almacenTraslado);

  /// Hasta dónde lo lleva el proveedor; si no se anotó, la ciudad de la guía.
  String get destino {
    for (final g in guias) {
      final lugar = g.loLlevaHasta.isNotEmpty
          ? nombreLugar(g.loLlevaHasta)
          : ciudadDe(g.destino);
      if (lugar.isNotEmpty) return lugar;
    }
    return 'Sin destino';
  }

  /// Cada guía suelta y cada consolidado, del más reciente al más antiguo.
  static List<EnvioProveedor> agrupar(Iterable<Despacho> traslados) {
    final grupos = <Object, List<Despacho>>{};
    final enOrden = [...traslados]..sort((a, b) => a.fecha.compareTo(b.fecha));
    for (final t in enOrden) {
      final clave = t.consolidado.isEmpty ? t : t.consolidado;
      grupos.putIfAbsent(clave, () => []).add(t);
    }
    return [for (final g in grupos.values.toList().reversed) EnvioProveedor(g)];
  }
}

/// La suma de varios envíos: de un proveedor, un usuario o un destino.
class SumaEnvios {
  SumaEnvios(this.nombre, this.envios);

  final String nombre;
  final List<EnvioProveedor> envios;

  double _suma(double? Function(EnvioProveedor) de) =>
      envios.fold(0.0, (s, e) => s + (de(e) ?? 0));

  late final int guias = envios.fold(0, (s, e) => s + e.guias.length);
  late final int bultos = envios.fold(0, (s, e) => s + (e.bultos ?? 0));
  late final double peso = _suma((e) => e.peso);
  late final double volumen = _suma((e) => e.volumen);
  late final double flete = _suma((e) => e.flete);
  late final int consolidados = envios
      .where((e) => e.consolidado.isNotEmpty)
      .length;

  /// Envíos sin flete anotado: el total no los incluye.
  late final int sinFlete = envios.where((e) => e.flete == null).length;

  /// Lo que costó cada kilo, solo de los envíos que tienen flete y peso.
  late final double? fletePorKg = () {
    var monto = 0.0, kilos = 0.0;
    for (final e in envios) {
      if (e.flete == null || e.peso == null) continue;
      monto += e.flete!;
      kilos += e.peso!;
    }
    return kilos == 0 ? null : monto / kilos;
  }();

  DateTime? get ultimo => envios.isEmpty
      ? null
      : envios.map((e) => e.fecha).reduce((a, b) => a.isAfter(b) ? a : b);
}

/// Filtros de la vista; un conjunto vacío es "todos".
class FiltrosProveedor {
  const FiltrosProveedor({
    this.proveedores = const {},
    this.usuarios = const {},
    this.destinos = const {},
  });

  final Set<String> proveedores;
  final Set<String> usuarios;
  final Set<String> destinos;

  bool get vacios =>
      proveedores.isEmpty && usuarios.isEmpty && destinos.isEmpty;

  bool incluye(EnvioProveedor e) =>
      _pasa(proveedores, e.proveedor) &&
      _pasa(usuarios, e.usuario) &&
      _pasa(destinos, e.destino);

  static bool _pasa(Set<String> elegidos, String valor) =>
      elegidos.isEmpty ||
      elegidos.any((e) => e.toLowerCase() == valor.toLowerCase());

  FiltrosProveedor copyWith({
    Set<String>? proveedores,
    Set<String>? usuarios,
    Set<String>? destinos,
  }) => FiltrosProveedor(
    proveedores: proveedores ?? this.proveedores,
    usuarios: usuarios ?? this.usuarios,
    destinos: destinos ?? this.destinos,
  );
}

/// Qué se mide en los gráficos.
enum MedidaProveedor {
  guias('Guías'),
  flete('Flete'),
  peso('Peso');

  const MedidaProveedor(this.nombre);
  final String nombre;

  double de(SumaEnvios s) => switch (this) {
    guias => s.guias.toDouble(),
    flete => s.flete,
    peso => s.peso,
  };

  String texto(double n) => switch (this) {
    guias => _plural(n.round(), 'guía'),
    flete => soles(n),
    peso => '${_cantidad(n)} kg',
  };
}

enum OrdenProveedor { guias, peso, flete, nombre }

class AnalisisProveedor {
  AnalisisProveedor._(this.periodo, this.filtros, this.total, this.anterior);

  /// [traslados]: los del periodo y los del periodo anterior de igual largo.
  factory AnalisisProveedor.calcular(
    Iterable<Despacho> traslados,
    PeriodoResumen periodo, {
    required DateTime ahora,
    FiltrosProveedor filtros = const FiltrosProveedor(),
    OrdenProveedor orden = OrdenProveedor.guias,
  }) {
    final todos = EnvioProveedor.agrupar(traslados);
    List<EnvioProveedor> del(PeriodoResumen p) {
      final (desde, hasta) = p.dias(ahora);
      final fin = DateTime(hasta.year, hasta.month, hasta.day + 1);
      return [
        for (final e in todos)
          if (!e.fecha.isBefore(desde) && e.fecha.isBefore(fin)) e,
      ];
    }

    final delPeriodo = del(periodo);
    final a = AnalisisProveedor._(
      periodo,
      filtros,
      SumaEnvios('Todos', delPeriodo.where(filtros.incluye).toList()),
      SumaEnvios(
        'Antes',
        del(periodoAnterior(periodo, ahora)).where(filtros.incluye).toList(),
      ),
    );
    List<String> opciones(String Function(EnvioProveedor) de) =>
        [for (final s in _agrupar(delPeriodo, de)) s.nombre]
          ..sort((x, y) => x.toLowerCase().compareTo(y.toLowerCase()));
    a.opcionesProveedor = opciones((e) => e.proveedor);
    a.opcionesUsuario = opciones((e) => e.usuario);
    a.opcionesDestino = opciones((e) => e.destino);

    // Los que más pesan en alguna de las medidas, con o sin filtros: así cada
    // uno conserva su color en el gráfico.
    final todo = SumaEnvios('Todos', delPeriodo);
    double mayorParte(SumaEnvios s) => MedidaProveedor.values
        .map((m) => m.de(todo) == 0 ? 0.0 : m.de(s) / m.de(todo))
        .reduce(math.max);
    a.principales = [
      for (final s in _agrupar(
        delPeriodo,
        (e) => e.proveedor,
      )..sort((x, y) => mayorParte(y).compareTo(mayorParte(x))))
        s.nombre.toLowerCase(),
    ].take(coloresProveedor.length).toList();

    final envios = a.total.envios;
    final (tramos, indice) = _tramosDe(
      periodo,
      ahora,
      envios.map((e) => e.fecha.toLocal()),
    );
    final porTramo = [for (final _ in tramos) <EnvioProveedor>[]];
    for (final e in envios) {
      final i = indice(e.fecha.toLocal());
      if (i >= 0 && i < porTramo.length) porTramo[i].add(e);
    }
    a.serie = [
      for (final (i, (etiqueta, detalle)) in tramos.indexed)
        (etiqueta, SumaEnvios(detalle, porTramo[i])),
    ];
    a.proveedores = _agrupar(envios, (e) => e.proveedor);
    _ordenar(a.proveedores, orden);
    a.usuarios = _agrupar(envios, (e) => e.usuario);
    a.destinos = _agrupar(envios, (e) => e.destino);
    _ordenar(a.usuarios, OrdenProveedor.guias);
    _ordenar(a.destinos, OrdenProveedor.guias);
    return a;
  }

  final PeriodoResumen periodo;
  final FiltrosProveedor filtros;
  final SumaEnvios total;

  /// Lo mismo en el periodo anterior de igual largo.
  final SumaEnvios anterior;

  /// Los que llevan color propio en el gráfico (en minúsculas), en orden.
  List<String> principales = [];

  /// Por hora, día o mes: la etiqueta de la columna y lo que se envió.
  List<(String, SumaEnvios)> serie = [];
  List<SumaEnvios> proveedores = [];
  List<SumaEnvios> usuarios = [];
  List<SumaEnvios> destinos = [];
  List<String> opcionesProveedor = [];
  List<String> opcionesUsuario = [];
  List<String> opcionesDestino = [];

  /// "LOG" y "Log" son el mismo: queda el nombre del más reciente.
  static List<SumaEnvios> _agrupar(
    List<EnvioProveedor> envios,
    String Function(EnvioProveedor) de,
  ) {
    final grupos = <String, List<EnvioProveedor>>{};
    for (final e in envios) {
      grupos.putIfAbsent(de(e).toLowerCase(), () => []).add(e);
    }
    return [for (final g in grupos.values) SumaEnvios(de(g.first), g)];
  }

  static void _ordenar(List<SumaEnvios> filas, OrdenProveedor orden) =>
      filas.sort((a, b) {
        final c = switch (orden) {
          OrdenProveedor.guias => b.guias.compareTo(a.guias),
          OrdenProveedor.peso => b.peso.compareTo(a.peso),
          OrdenProveedor.flete => b.flete.compareTo(a.flete),
          OrdenProveedor.nombre => 0,
        };
        return c != 0
            ? c
            : a.nombre.toLowerCase().compareTo(b.nombre.toLowerCase());
      });
}

/// "1,234.5": hasta con [decimales], sin ceros de más.
String _cantidad(num n, [int decimales = 1]) =>
    NumberFormat('#,##0.${'#' * decimales}').format(n);

/// Todas las guías como hoja de cálculo (Excel), una por fila. De un
/// consolidado, los bultos, el peso, el volumen y el flete van solo en su
/// primera guía: así la suma de cada columna es la correcta.
Uint8List hojaProveedor(AnalisisProveedor a) {
  final dia = DateFormat('dd/MM/yyyy');
  final hora = DateFormat('HH:mm');
  // Excel le quita los ceros de adelante a un número: va como texto.
  String numero(String n) => RegExp(r'^0\d+$').hasMatch(n) ? '="$n"' : n;
  return hojaDeCalculo([
    [
      'Fecha',
      'Hora',
      'Proveedor',
      'Usuario',
      'Hoja de despacho',
      'Consolidado',
      'Guía',
      'Cliente',
      'Destino de la guía',
      'Pedido',
      'Entrega',
      'Bultos',
      'Peso (kg)',
      'Volumen (m³)',
      'Flete desde',
      'Flete hasta',
      'Flete (S/)',
      'Reescaneo',
    ],
    for (final e in a.total.envios)
      for (final (i, g) in e.guias.indexed)
        [
          dia.format(g.fecha.toLocal()),
          hora.format(g.fecha.toLocal()),
          e.proveedor,
          e.usuario,
          g.hojaDespacho,
          g.consolidado,
          g.numeroGuia,
          g.cliente,
          g.destino,
          numero(g.numeroPedido),
          numero(g.numeroEntrega),
          if (i == 0) ...[
            e.bultos,
            e.peso == null ? '' : numeroCorto(e.peso!),
            e.volumen == null ? '' : numeroCorto(e.volumen!),
          ] else ...[
            '',
            '',
            '',
          ],
          g.loLlevaDesde,
          g.loLlevaHasta,
          if (i == 0) e.flete?.toStringAsFixed(2) else '',
          g.reescaneo,
        ],
  ]);
}

// ---------------------------------------------------------------------------
// Vista

/// "Análisis por proveedor", dentro de Dashboard.
class VistaAnalisisProveedor extends StatefulWidget {
  const VistaAnalisisProveedor({
    super.key,
    required this.cabecera,
    required this.periodo,
    required this.onPeriodo,
    required this.traslados,
    required this.error,
    required this.onCargar,
  });

  /// Va arriba de todo (el selector de vistas del Dashboard).
  final Widget cabecera;

  /// El mismo periodo de las otras vistas del Dashboard.
  final PeriodoResumen periodo;
  final ValueChanged<PeriodoResumen> onPeriodo;

  /// Los del periodo y el anterior; null si aún no se leen.
  final List<Despacho>? traslados;
  final String? error;
  final Future<void> Function() onCargar;

  @override
  State<VistaAnalisisProveedor> createState() => _VistaAnalisisProveedorState();
}

class _VistaAnalisisProveedorState extends State<VistaAnalisisProveedor> {
  FiltrosProveedor _filtros = const FiltrosProveedor();
  OrdenProveedor _orden = OrdenProveedor.guias;
  MedidaProveedor _medida = MedidaProveedor.guias;

  void _filtrar(FiltrosProveedor f) => setState(() => _filtros = f);

  Future<void> _exportar(AnalisisProveedor a) async {
    final mensajero = ScaffoldMessenger.of(context);
    final (desde, hasta) = a.periodo.dias(DateTime.now());
    final f = DateFormat('yyyy-MM-dd');
    try {
      await descargarArchivo(
        hojaProveedor(a),
        'proveedores_${f.format(desde)}_${f.format(hasta)}.csv',
        'text/csv',
      );
    } catch (_) {
      mensajero.showSnackBar(
        const SnackBar(content: Text('No se pudo descargar el archivo.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final leido = widget.traslados != null;
    final a = AnalisisProveedor.calcular(
      widget.traslados ?? const [],
      widget.periodo,
      ahora: DateTime.now(),
      filtros: _filtros,
      orden: _orden,
    );
    const sep = 16.0;
    return RefreshIndicator(
      onRefresh: widget.onCargar,
      child: LayoutBuilder(
        builder: (context, c) => ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
          children: [
            widget.cabecera,
            const SizedBox(height: sep),
            _FiltrosProveedor(
              periodo: widget.periodo,
              onPeriodo: widget.onPeriodo,
              analisis: a,
              onFiltros: _filtrar,
              onExportar: a.total.envios.isEmpty ? null : () => _exportar(a),
            ),
            const SizedBox(height: sep),
            if (leido)
              ..._contenido(a, c.maxWidth, sep)
            else
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 64),
                child: Center(
                  child: widget.error == null
                      ? const CircularProgressIndicator()
                      : Column(
                          children: [
                            Text(
                              'No se pudo cargar: ${widget.error}',
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 12),
                            FilledButton(
                              onPressed: widget.onCargar,
                              child: const Text('Reintentar'),
                            ),
                          ],
                        ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  List<Widget> _contenido(AnalisisProveedor a, double ancho, double sep) {
    void ver(SumaEnvios s, [String? titulo]) =>
        _mostrarEnvios(context, titulo ?? s.nombre, s, a.periodo.etiqueta);
    final ancha = ancho >= 1000;
    // Las 6 cifras en una fila en pantallas grandes.
    final columnas = ancho >= 1300 ? 6 : (ancha ? 3 : 2);
    final anchoCifra = (ancho - 48 - sep * (columnas - 1)) / columnas;
    final usuarios = _BarrasEnvios(
      titulo: 'Por usuario',
      subtitulo: 'Quién lo registró · toca uno para ver sus guías',
      filas: a.usuarios,
      onVer: ver,
    );
    final destinos = _BarrasEnvios(
      titulo: 'Por destino',
      subtitulo: 'Hasta dónde lo lleva · toca uno para ver sus guías',
      filas: a.destinos,
      onVer: ver,
    );
    // Los dos gráficos van uno al lado del otro: del mismo alto.
    final alto = math.max(
      _Columnas.altoTotal,
      _partesDeProveedores(a).length * _AnilloProveedores.altoFila,
    );
    final enElTiempo = _EnviosEnElTiempo(
      analisis: a,
      medida: _medida,
      onVer: ver,
      alto: ancha ? alto : _Columnas.altoTotal,
    );
    final reparto = _RepartoProveedores(
      analisis: a,
      medida: _medida,
      onVer: ver,
      alto: ancha ? alto : 0,
    );
    return [
      Wrap(
        spacing: sep,
        runSpacing: sep,
        children: [
          for (final cifra in _cifras(a, () => ver(a.total, 'Guías enviadas')))
            SizedBox(width: anchoCifra, child: cifra),
        ],
      ),
      SizedBox(height: sep),
      _TablaProveedor(
        analisis: a,
        orden: _orden,
        onOrden: (o) => setState(() => _orden = o),
        onVer: ver,
      ),
      SizedBox(height: sep),
      Align(
        alignment: Alignment.centerLeft,
        child: _Segmentos(
          opciones: [for (final m in MedidaProveedor.values) m.nombre],
          elegido: _medida.index,
          onCambio: (i) => setState(() => _medida = MedidaProveedor.values[i]),
        ),
      ),
      const SizedBox(height: 10),
      if (ancha)
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: 58, child: enElTiempo),
            SizedBox(width: sep),
            Expanded(flex: 42, child: reparto),
          ],
        )
      else ...[
        enElTiempo,
        SizedBox(height: sep),
        reparto,
      ],
      SizedBox(height: sep),
      if (ancha)
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: usuarios),
              SizedBox(width: sep),
              Expanded(child: destinos),
            ],
          ),
        )
      else ...[
        usuarios,
        SizedBox(height: sep),
        destinos,
      ],
    ];
  }

  List<Widget> _cifras(AnalisisProveedor a, VoidCallback ver) {
    final t = a.total;
    return [
      _Cifra(
        onTap: ver,
        etiqueta: 'Flete total',
        valor: soles(t.flete),
        // Sin esto, el total parecería completo.
        detalle: t.sinFlete == 0
            ? _variacion(t.flete, a.anterior.flete, a)
            : '${_plural(t.sinFlete, 'envío')} sin flete',
      ),
      _Cifra(
        onTap: ver,
        etiqueta: 'Guías enviadas',
        valor: '${t.guias}',
        detalle: _variacion(t.guias, a.anterior.guias, a),
      ),
      _Cifra(
        onTap: ver,
        etiqueta: 'Envíos',
        valor: '${t.envios.length}',
        detalle: _plural(t.consolidados, 'consolidado'),
      ),
      _Cifra(
        onTap: ver,
        etiqueta: 'Bultos',
        valor: _cantidad(t.bultos),
        detalle: 'en total',
      ),
      _Cifra(
        onTap: ver,
        etiqueta: 'Peso',
        valor: '${_cantidad(t.peso)} kg',
        detalle: t.volumen == 0
            ? 'sin volumen anotado'
            : '${_cantidad(t.volumen, 2)} m³ de volumen',
      ),
      _Cifra(
        onTap: ver,
        etiqueta: 'Flete por kilo',
        valor: t.fletePorKg == null ? '—' : soles(t.fletePorKg!),
        detalle: 'flete entre peso',
      ),
    ];
  }

  static String _variacion(num actual, num anterior, AnalisisProveedor a) {
    if (anterior == 0) {
      return actual == 0 ? 'igual que antes' : 'antes: sin envíos';
    }
    final cambio = ((actual - anterior) / anterior * 100).round();
    if (cambio == 0) return 'igual que antes';
    final (desde, hasta) = a.periodo.dias(DateTime.now());
    final dias = hasta.difference(desde).inDays + 1;
    return '${cambio > 0 ? '▲' : '▼'} ${cambio.abs()}% vs. '
        '${dias == 1 ? 'día previo' : '$dias días antes'}';
  }
}

/// Fechas, filtros y exportar.
class _FiltrosProveedor extends StatelessWidget {
  const _FiltrosProveedor({
    required this.periodo,
    required this.onPeriodo,
    required this.analisis,
    required this.onFiltros,
    required this.onExportar,
  });

  final PeriodoResumen periodo;
  final ValueChanged<PeriodoResumen> onPeriodo;
  final AnalisisProveedor analisis;
  final ValueChanged<FiltrosProveedor> onFiltros;
  final VoidCallback? onExportar;

  @override
  Widget build(BuildContext context) {
    final f = analisis.filtros;
    Widget filtro(
      String etiqueta,
      String titulo,
      List<String> opciones,
      Set<String> elegidos,
      FiltrosProveedor Function(Set<String>) aplicar,
    ) => _BotonFiltro(
      etiqueta: etiqueta,
      todos: 'Todos',
      elegidos: elegidos,
      onTap: () async {
        final nuevos = await _elegirVarios(context, titulo, opciones, elegidos);
        if (nuevos != null) onFiltros(aplicar(nuevos));
      },
    );
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        _PeriodoRapido(periodo: periodo, onPeriodo: onPeriodo),
        filtro(
          'Proveedor',
          'Proveedores',
          analisis.opcionesProveedor,
          f.proveedores,
          (s) => f.copyWith(proveedores: s),
        ),
        filtro(
          'Usuario',
          'Usuario que lo registró',
          analisis.opcionesUsuario,
          f.usuarios,
          (s) => f.copyWith(usuarios: s),
        ),
        filtro(
          'Destino',
          'Hasta dónde lo lleva',
          analisis.opcionesDestino,
          f.destinos,
          (s) => f.copyWith(destinos: s),
        ),
        if (!f.vacios)
          TextButton.icon(
            onPressed: () => onFiltros(const FiltrosProveedor()),
            icon: const Icon(Icons.filter_alt_off_outlined, size: 18),
            label: const Text('Limpiar'),
          ),
        _BotonExportar(onPressed: onExportar),
      ],
    );
  }
}

/// Todos los proveedores, con sus números del periodo.
class _TablaProveedor extends StatelessWidget {
  const _TablaProveedor({
    required this.analisis,
    required this.orden,
    required this.onOrden,
    required this.onVer,
  });

  final AnalisisProveedor analisis;
  final OrdenProveedor orden;
  final ValueChanged<OrdenProveedor> onOrden;
  final ValueChanged<SumaEnvios> onVer;

  // Ancho de cada columna numérica; el nombre toma el resto.
  static const _columnas = <(String, double, OrdenProveedor?)>[
    ('Guías', 76, OrdenProveedor.guias),
    ('Envíos', 72, null),
    ('Bultos', 76, null),
    ('Peso (kg)', 104, OrdenProveedor.peso),
    ('Vol. (m³)', 84, null),
    ('Flete', 120, OrdenProveedor.flete),
    ('Por kilo', 88, null),
    ('Último envío', 116, null),
  ];
  static const _anchoNombre = 200.0;
  static double get _anchoMinimo =>
      _anchoNombre + _columnas.fold(0.0, (s, c) => s + c.$2);

  @override
  Widget build(BuildContext context) {
    final filas = analisis.proveedores;
    final maximo = filas.fold(0, (m, f) => math.max(m, f.guias));
    return _Tarjeta(
      titulo: 'Todos los proveedores',
      subtitulo: filas.isEmpty
          ? 'Lo que se registra en Traslado proveedor'
          : '${filas.length == 1 ? '1 proveedor' : '${filas.length} proveedores'}'
                ' · toca uno para ver sus guías',
      child: filas.isEmpty
          ? const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(
                child: Text(
                  'No hay envíos con proveedores en este periodo.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Ipesa.textoSuave),
                ),
              ),
            )
          : LayoutBuilder(
              builder: (context, c) {
                // En celular: una fila por proveedor, con lo principal.
                if (c.maxWidth < 640) {
                  return Column(
                    children: [
                      for (final f in filas)
                        _Tocable(
                          onTap: () => onVer(f),
                          child: _FilaBarra(
                            nombre: f.nombre,
                            derecha: _plural(f.guias, 'guía'),
                            detalle: _detalleDe(f),
                            fraccion: f.guias / maximo,
                          ),
                        ),
                    ],
                  );
                }
                final tabla = SizedBox(
                  width: math.max(c.maxWidth, _anchoMinimo),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _encabezado(),
                      const Divider(height: 1, color: Ipesa.borde),
                      for (final f in filas) _fila(f, maximo),
                    ],
                  ),
                );
                return c.maxWidth >= _anchoMinimo
                    ? tabla
                    : SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: tabla,
                      );
              },
            ),
    );
  }

  Widget _encabezado() {
    Widget celda(String texto, double? ancho, OrdenProveedor? o) {
      final activo = o != null && o == orden;
      final contenido = Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
        child: Text(
          activo ? '$texto ↓' : texto,
          textAlign: ancho == null ? TextAlign.start : TextAlign.end,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: activo ? Ipesa.negro : Ipesa.textoSuave,
          ),
        ),
      );
      final tocable = o == null
          ? contenido
          : InkWell(
              onTap: () => onOrden(o),
              borderRadius: BorderRadius.circular(6),
              child: contenido,
            );
      return ancho == null
          ? Expanded(child: tocable)
          : SizedBox(width: ancho, child: tocable);
    }

    return Row(
      children: [
        celda('Proveedor', null, OrdenProveedor.nombre),
        for (final (t, w, o) in _columnas) celda(t, w, o),
      ],
    );
  }

  Widget _fila(SumaEnvios f, int maximo) {
    final valores = [
      '${f.guias}',
      '${f.envios.length}',
      _cantidad(f.bultos),
      _cantidad(f.peso),
      f.volumen == 0 ? '—' : _cantidad(f.volumen, 2),
      f.flete == 0 ? '—' : soles(f.flete),
      f.fletePorKg == null ? '—' : soles(f.fletePorKg!),
      DateFormat('dd/MM HH:mm').format(f.ultimo!.toLocal()),
    ];
    return InkWell(
      onTap: () => onVer(f),
      child: Container(
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: Ipesa.borde)),
        ),
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      f.nombre,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        color: Ipesa.texto,
                      ),
                    ),
                    const SizedBox(height: 5),
                    _BarraAvance(f.guias / maximo),
                  ],
                ),
              ),
            ),
            for (final (i, (titulo, ancho, orden)) in _columnas.indexed)
              SizedBox(
                width: ancho,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        valores[i],
                        textAlign: TextAlign.end,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: orden == null
                              ? FontWeight.w500
                              : FontWeight.w700,
                          color: Ipesa.texto,
                        ),
                      ),
                      if (titulo == 'Flete' && f.sinFlete > 0)
                        Text(
                          '${f.sinFlete} sin flete',
                          style: const TextStyle(
                            fontSize: 12,
                            color: Ipesa.atencion,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// "S/ 120.00 · 12 bultos · 340 kg · 2 sin flete".
String _detalleDe(SumaEnvios f) => [
  if (f.flete > 0) soles(f.flete),
  if (f.bultos > 0) _plural(f.bultos, 'bulto'),
  if (f.peso > 0) '${_cantidad(f.peso)} kg',
  if (f.sinFlete > 0) '${f.sinFlete} sin flete',
].join(' · ');

/// Usuarios o destinos; tocar uno abre sus guías.
class _BarrasEnvios extends StatelessWidget {
  const _BarrasEnvios({
    required this.titulo,
    required this.subtitulo,
    required this.filas,
    required this.onVer,
  });

  final String titulo;
  final String subtitulo;
  final List<SumaEnvios> filas;
  final ValueChanged<SumaEnvios> onVer;

  @override
  Widget build(BuildContext context) {
    final maximo = filas.fold(0, (m, f) => math.max(m, f.guias));
    return _Tarjeta(
      titulo: titulo,
      subtitulo: subtitulo,
      child: filas.isEmpty
          ? const Text(
              'Sin envíos en este periodo.',
              style: TextStyle(color: Ipesa.textoSuave),
            )
          : Column(
              children: [
                for (final f in filas)
                  _Tocable(
                    onTap: () => onVer(f),
                    child: _FilaBarra(
                      nombre: f.nombre,
                      derecha: _plural(f.guias, 'guía'),
                      detalle: _detalleDe(f),
                      fraccion: f.guias / maximo,
                    ),
                  ),
              ],
            ),
    );
  }
}

/// En General: lo gastado en proveedores ("Traslado proveedor"), por usuario.
class _GastoProveedores extends StatelessWidget {
  const _GastoProveedores({
    required this.traslados,
    required this.error,
    required this.periodo,
    required this.onReintentar,
    required this.onAnalisis,
  });

  /// Null si aún no se leen.
  final List<Despacho>? traslados;
  final String? error;
  final PeriodoResumen periodo;
  final VoidCallback onReintentar;

  /// Abre "Análisis por proveedor".
  final VoidCallback onAnalisis;

  @override
  Widget build(BuildContext context) {
    final leidos = traslados;
    if (leidos == null) {
      return _Tarjeta(
        titulo: 'Gasto en proveedores',
        subtitulo: 'Traslado proveedor, por usuario',
        child: error == null
            ? const Text('Cargando…', style: TextStyle(color: Ipesa.textoSuave))
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('No se pudo cargar: $error'),
                  TextButton(
                    onPressed: onReintentar,
                    child: const Text('Reintentar'),
                  ),
                ],
              ),
      );
    }
    final a = AnalisisProveedor.calcular(
      leidos,
      periodo,
      ahora: DateTime.now(),
    );
    final usuarios = [...a.usuarios]
      ..sort((x, y) {
        final c = y.flete.compareTo(x.flete);
        return c != 0 ? c : y.guias.compareTo(x.guias);
      });
    final maximo = usuarios.fold<double>(0, (m, u) => math.max(m, u.flete));
    void ver(SumaEnvios s) =>
        _mostrarEnvios(context, s.nombre, s, periodo.etiqueta);
    Widget parte(String nombre, Widget child) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          nombre,
          style: const TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
            color: Ipesa.textoSuave,
          ),
        ),
        const SizedBox(height: 10),
        child,
      ],
    );
    final barras = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final u in usuarios)
          _Tocable(
            onTap: () => ver(u),
            child: _FilaBarra(
              nombre: u.nombre,
              derecha: soles(u.flete),
              detalle: [
                _plural(u.guias, 'guía'),
                if (u.peso > 0) '${_cantidad(u.peso)} kg',
                if (u.sinFlete > 0) '${u.sinFlete} sin flete',
              ].join(' · '),
              fraccion: maximo == 0 ? 0 : u.flete / maximo,
            ),
          ),
      ],
    );
    // En qué proveedor se fue; sin ningún flete no hay qué repartir.
    final anillo = a.total.flete == 0
        ? null
        : _AnilloProveedores(
            analisis: a,
            medida: MedidaProveedor.flete,
            onVer: ver,
          );
    return _Tarjeta(
      titulo: 'Gasto en proveedores',
      subtitulo: anillo == null
          ? 'Total: ${soles(a.total.flete)} · por usuario'
          : 'Total: ${soles(a.total.flete)}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (usuarios.isEmpty)
            const Text(
              'Sin envíos con proveedor en este periodo.',
              style: TextStyle(color: Ipesa.textoSuave),
            )
          else if (anillo == null)
            barras
          else
            LayoutBuilder(
              builder: (context, c) => c.maxWidth >= 900
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: parte('Por proveedor', anillo)),
                        const SizedBox(width: 48),
                        Expanded(child: parte('Por usuario', barras)),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        parte('Por proveedor', anillo),
                        const SizedBox(height: 20),
                        parte('Por usuario', barras),
                      ],
                    ),
            ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: onAnalisis,
              iconAlignment: IconAlignment.end,
              icon: const Icon(Icons.arrow_forward_rounded, size: 18),
              label: const Text('Ver análisis por proveedor'),
            ),
          ),
        ],
      ),
    );
  }
}

/// Las guías detrás de un número, de la más reciente a la más antigua.
void _mostrarEnvios(
  BuildContext context,
  String titulo,
  SumaEnvios suma,
  String periodo,
) {
  final guias = [
    for (final e in suma.envios)
      for (final g in e.guias.reversed) (e, g),
  ];
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Ipesa.fondo,
    constraints: const BoxConstraints(maxWidth: 760),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(Ipesa.radio)),
    ),
    builder: (context) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      builder: (context, scroll) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 8, 12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(titulo, style: Ipesa.titulo(19, color: Ipesa.texto)),
                      Text(
                        [
                          _plural(suma.guias, 'guía'),
                          if (suma.flete > 0) soles(suma.flete),
                          periodo,
                        ].join(' · '),
                        style: const TextStyle(
                          fontSize: 13.5,
                          color: Ipesa.textoSuave,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Cerrar',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
          ),
          Expanded(
            child: guias.isEmpty
                ? const Center(
                    child: Text(
                      'Sin guías.',
                      style: TextStyle(color: Ipesa.textoSuave),
                    ),
                  )
                : ListView.separated(
                    controller: scroll,
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                    itemCount: guias.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (_, i) => _TarjetaGuiaProveedor(
                      envio: guias[i].$1,
                      guia: guias[i].$2,
                    ),
                  ),
          ),
        ],
      ),
    ),
  );
}

/// Una guía enviada con un proveedor; al tocarla se ve su línea de tiempo.
class _TarjetaGuiaProveedor extends StatelessWidget {
  const _TarjetaGuiaProveedor({required this.envio, required this.guia});

  final EnvioProveedor envio;
  final Despacho guia;

  @override
  Widget build(BuildContext context) {
    final e = envio;
    final junta = e.consolidado.isNotEmpty;
    const suave = TextStyle(fontSize: 13, color: Ipesa.textoSuave);
    final medidas = textoMedidas(e.bultos, e.peso, e.volumen);
    final flete = e.flete == null ? 'Sin flete' : soles(e.flete!);
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(Ipesa.radio),
      child: InkWell(
        borderRadius: BorderRadius.circular(Ipesa.radio),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => RastreoDetalleScreen.despacho(guia),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(guia.numeroGuia, style: Ipesa.titulo(15)),
                  ),
                  const SizedBox(width: 12),
                  // El de un consolidado es de todo el lote: va abajo.
                  Text(
                    junta ? e.consolidado : flete,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: !junta && e.flete == null
                          ? Ipesa.atencion
                          : Ipesa.texto,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              if (guia.cliente.isNotEmpty)
                Text(
                  guia.cliente,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              Text(
                '${e.proveedor} · ${sedeDe(e.usuario)} → ${e.destino}',
                style: suave,
              ),
              Text(
                [
                  DateFormat('dd/MM/yyyy HH:mm').format(guia.fecha.toLocal()),
                  if (e.hoja.isNotEmpty) e.hoja,
                  if (!junta && medidas.isNotEmpty) medidas,
                ].join(' · '),
                style: suave,
              ),
              if (junta)
                Text(
                  [
                    'Entre ${_plural(e.guias.length, 'guía')}',
                    if (medidas.isNotEmpty) medidas,
                    flete,
                  ].join(' · '),
                  style: suave,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Los colores de los proveedores en el gráfico, en este orden (vecinos que
/// se distinguen también con daltonismo); los demás van en gris.
const coloresProveedor = [
  Color(0xFF12A150),
  Color(0xFF1F4E9E),
  Color(0xFFF0A020),
  Color(0xFFB0306A),
  Color(0xFF5AA9E6),
];
const _colorOtros = Color(0xFF9AA19D);

/// Guías, flete o peso por hora, día o mes.
class _EnviosEnElTiempo extends StatelessWidget {
  const _EnviosEnElTiempo({
    required this.analisis,
    required this.medida,
    required this.onVer,
    required this.alto,
  });

  final AnalisisProveedor analisis;
  final MedidaProveedor medida;
  final ValueChanged<SumaEnvios> onVer;
  final double alto;

  @override
  Widget build(BuildContext context) => _Tarjeta(
    titulo: '${medida.nombre} por ${_unidadDe(analisis.periodo)}',
    subtitulo: 'Toca una columna para ver sus guías',
    child: _Columnas([
      for (final (etiqueta, s) in analisis.serie)
        (
          etiqueta: etiqueta,
          mensaje: s.guias == 0
              ? '${s.nombre}\nSin envíos'
              : [
                  s.nombre,
                  for (final m in MedidaProveedor.values) m.texto(m.de(s)),
                ].join('\n'),
          valor: medida.de(s),
          onTap: s.guias == 0 ? null : () => onVer(s),
        ),
    ], alto: alto),
  );
}

/// Qué parte se lleva cada proveedor (los que no tienen color propio, juntos
/// en gris), con su color.
List<(Color, SumaEnvios)> _partesDeProveedores(AnalisisProveedor a) {
  final resto = <SumaEnvios>[];
  final conColor = <int, SumaEnvios>{};
  for (final p in a.proveedores) {
    final i = a.principales.indexOf(p.nombre.toLowerCase());
    if (i < 0) {
      resto.add(p);
    } else {
      conColor[i] = p;
    }
  }
  return [
    for (var i = 0; i < coloresProveedor.length; i++)
      if (conColor[i] case final p?) (coloresProveedor[i], p),
    if (resto.length == 1) (_colorOtros, resto.single),
    if (resto.length > 1)
      (
        _colorOtros,
        SumaEnvios('Otros ${resto.length}', [
          for (final p in resto) ...p.envios,
        ]),
      ),
  ];
}

/// "Guías por proveedor", junto a las columnas en el tiempo: [alto] es el de
/// su contenido, para que las dos tarjetas queden parejas.
class _RepartoProveedores extends StatelessWidget {
  const _RepartoProveedores({
    required this.analisis,
    required this.medida,
    required this.onVer,
    this.alto = 0,
  });

  final AnalisisProveedor analisis;
  final MedidaProveedor medida;
  final ValueChanged<SumaEnvios> onVer;
  final double alto;

  @override
  Widget build(BuildContext context) => _Tarjeta(
    titulo: '${medida.nombre} por proveedor',
    subtitulo: 'Toca uno para ver sus guías',
    child: ConstrainedBox(
      constraints: BoxConstraints(minHeight: alto),
      child: analisis.proveedores.isEmpty
          ? const Text(
              'Sin envíos en este periodo.',
              style: TextStyle(color: Ipesa.textoSuave),
            )
          : _AnilloProveedores(
              analisis: analisis,
              medida: medida,
              onVer: onVer,
            ),
    ),
  );
}

/// El anillo con su leyenda: se dibuja al abrir y se acomoda al cambiar de
/// medida o de periodo. Con el mouse encima de un proveedor (en el anillo o
/// en la leyenda), el resto se apaga y su número sale en el centro.
class _AnilloProveedores extends StatefulWidget {
  const _AnilloProveedores({
    required this.analisis,
    required this.medida,
    required this.onVer,
  });

  final AnalisisProveedor analisis;
  final MedidaProveedor medida;
  final ValueChanged<SumaEnvios> onVer;

  /// Lo que ocupa cada proveedor en la leyenda.
  static const altoFila = 42.0;

  @override
  State<_AnilloProveedores> createState() => _AnilloProveedoresState();
}

class _AnilloProveedoresState extends State<_AnilloProveedores> {
  static const _lado = 196.0;
  static const _grosor = 28.0;

  /// El que está bajo el mouse.
  Color? _elegido;

  void _elegir(Color? color) {
    if (color != _elegido) setState(() => _elegido = color);
  }

  @override
  Widget build(BuildContext context) {
    final medida = widget.medida;
    final total = medida.de(widget.analisis.total);
    final partes = _partesDeProveedores(widget.analisis);
    double fraccion(SumaEnvios p) => total == 0 ? 0 : medida.de(p) / total;
    final cuantos = widget.analisis.proveedores.length;
    final elegido = partes.where((p) => p.$1 == _elegido).firstOrNull;

    /// La parte del anillo en ese punto, si hay.
    (Color, SumaEnvios)? enPunto(Offset punto) {
      final d = punto - const Offset(_lado / 2, _lado / 2);
      if (d.distance > _lado / 2 || d.distance < _lado / 2 - _grosor - 8) {
        return null;
      }
      var resto =
          (math.atan2(d.dy, d.dx) + math.pi / 2) % (2 * math.pi) / 2 / math.pi;
      for (final p in partes) {
        resto -= fraccion(p.$2);
        if (resto < 0) return p;
      }
      return null;
    }

    final anillo = MouseRegion(
      cursor: elegido == null
          ? SystemMouseCursors.basic
          : SystemMouseCursors.click,
      onHover: (e) => _elegir(enPunto(e.localPosition)?.$1),
      onExit: (_) => _elegir(null),
      child: GestureDetector(
        onTapUp: (e) {
          final parte = enPunto(e.localPosition);
          if (parte != null) widget.onVer(parte.$2);
        },
        child: TweenAnimationBuilder<_Giros>(
          tween: _GirosTween(
            begin: const _Giros({}, {}),
            end: _Giros(
              {for (final (color, p) in partes) color: fraccion(p)},
              {
                for (final (color, _) in partes)
                  color: elegido == null ? 0 : (elegido.$1 == color ? 1 : -1),
              },
            ),
          ),
          duration: _duracion(context, elegido == null ? 800 : 220),
          curve: Curves.easeOutCubic,
          builder: (context, giros, centro) => CustomPaint(
            size: const Size.square(_lado),
            painter: _PintorAnillo(giros, _grosor),
            child: centro,
          ),
          child: SizedBox.square(
            dimension: _lado,
            child: Center(
              child: SizedBox(
                width: _lado - 2 * _grosor - 34,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        elegido?.$2.nombre ?? 'Total',
                        style: const TextStyle(
                          fontSize: 13,
                          color: Ipesa.textoSuave,
                        ),
                      ),
                    ),
                    const SizedBox(height: 2),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: _NumeroQueSube(
                        elegido == null ? total : medida.de(elegido.$2),
                        texto: (n) => medida.texto(n),
                        estilo: Ipesa.titulo(18, color: Ipesa.texto),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      elegido == null
                          ? cuantos == 1
                                ? '1 proveedor'
                                : '$cuantos proveedores'
                          : _porcentaje(fraccion(elegido.$2)),
                      maxLines: 1,
                      style: const TextStyle(
                        fontSize: 13,
                        color: Ipesa.textoSuave,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final leyenda = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (color, p) in partes)
          MouseRegion(
            onEnter: (_) => _elegir(color),
            onExit: (_) => _elegir(null),
            child: _Tocable(
              onTap: () => widget.onVer(p),
              child: AnimatedOpacity(
                opacity: elegido == null || elegido.$1 == color ? 1 : .45,
                duration: _duracion(context, 180),
                child: _filaLeyenda(color, p, fraccion(p), total == 0),
              ),
            ),
          ),
      ],
    );
    return LayoutBuilder(
      builder: (context, c) => c.maxWidth < 420
          ? Column(
              children: [
                Center(child: anillo),
                const SizedBox(height: 16),
                leyenda,
              ],
            )
          : Row(
              children: [
                anillo,
                const SizedBox(width: 24),
                Expanded(child: leyenda),
              ],
            ),
    );
  }

  Widget _filaLeyenda(
    Color color,
    SumaEnvios p,
    double parte,
    bool sinDato,
  ) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: _AnilloProveedores.altoFila),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                p.nombre,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                  color: Ipesa.texto,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              widget.medida == MedidaProveedor.guias
                  ? '${p.guias}'
                  : widget.medida == MedidaProveedor.flete && p.flete == 0
                  ? 'Sin flete'
                  : widget.medida.texto(widget.medida.de(p)),
              style: const TextStyle(fontSize: 13.5, color: Ipesa.textoSuave),
            ),
            SizedBox(
              width: 46,
              child: Text(
                sinDato ? '—' : _porcentaje(parte),
                textAlign: TextAlign.end,
                style: const TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                  color: Ipesa.texto,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        _BarraAvance(parte, color: color, alto: 6),
      ],
    ),
  );
}

/// Un número que sube (o baja) hasta su valor.
class _NumeroQueSube extends StatelessWidget {
  const _NumeroQueSube(this.valor, {required this.texto, required this.estilo});

  final double valor;
  final String Function(double) texto;
  final TextStyle estilo;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: valor),
    duration: _duracion(context, 600),
    curve: Curves.easeOutCubic,
    builder: (context, n, _) => Text(texto(n), style: estilo),
  );
}

/// Cuánto ocupa cada color en el anillo (de 0 a 1) y si está encendido (1),
/// apagado (-1) o normal (0).
@immutable
class _Giros {
  const _Giros(this.fraccion, this.enfasis);

  final Map<Color, double> fraccion;
  final Map<Color, double> enfasis;

  @override
  bool operator ==(Object other) =>
      other is _Giros &&
      mapEquals(fraccion, other.fraccion) &&
      mapEquals(enfasis, other.enfasis);

  @override
  int get hashCode => Object.hashAll([...fraccion.values, ...enfasis.values]);
}

class _GirosTween extends Tween<_Giros> {
  _GirosTween({super.begin, super.end});

  @override
  _Giros lerp(double t) {
    // En el orden de los colores, para que ninguno salte de lugar.
    final colores = [
      for (final c in [...coloresProveedor, _colorOtros])
        if (begin!.fraccion.containsKey(c) || end!.fraccion.containsKey(c)) c,
    ];
    Map<Color, double> entre(Map<Color, double> a, Map<Color, double> b) => {
      for (final c in colores) c: (a[c] ?? 0) + ((b[c] ?? 0) - (a[c] ?? 0)) * t,
    };
    return _Giros(
      entre(begin!.fraccion, end!.fraccion),
      entre(begin!.enfasis, end!.enfasis),
    );
  }
}

class _PintorAnillo extends CustomPainter {
  _PintorAnillo(this.giros, this.grosor);

  final _Giros giros;
  final double grosor;

  @override
  void paint(Canvas canvas, Size size) {
    // Deja sitio para que la parte elegida crezca hacia afuera.
    final radio = (size.shortestSide - grosor) / 2 - 4;
    final arco = Rect.fromCircle(
      center: size.center(Offset.zero),
      radius: radio,
    );
    Paint trazo(Color color, double ancho) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = ancho
      ..color = color;
    final visibles = [
      for (final MapEntry(key: color, value: parte) in giros.fraccion.entries)
        if (parte > .0005) (color, parte),
    ];
    final suma = visibles.fold<double>(0, (s, p) => s + p.$2);
    if (suma < .999) {
      canvas.drawArc(
        arco,
        0,
        2 * math.pi,
        false,
        trazo(Ipesa.segmento, grosor),
      );
    }
    // 2 px de aire entre una parte y otra.
    final hueco = visibles.length < 2 ? 0.0 : 2 / radio;
    var inicio = -math.pi / 2;
    for (final (color, parte) in visibles) {
      final giro = 2 * math.pi * parte;
      final enfasis = giros.enfasis[color] ?? 0;
      canvas.drawArc(
        arco,
        inicio + hueco / 2,
        math.max(giro - hueco, .01),
        false,
        trazo(
          enfasis < 0 ? color.withValues(alpha: 1 + enfasis * .65) : color,
          grosor + math.max(enfasis, 0) * 8,
        ),
      );
      inicio += giro;
    }
  }

  @override
  bool shouldRepaint(_PintorAnillo anterior) =>
      anterior.giros != giros || anterior.grosor != grosor;
}
