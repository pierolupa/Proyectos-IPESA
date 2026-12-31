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

    final envios = a.total.envios;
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
  });

  /// Va arriba de todo (el selector de vistas del Dashboard).
  final Widget cabecera;

  /// El mismo periodo de las otras vistas del Dashboard.
  final PeriodoResumen periodo;
  final ValueChanged<PeriodoResumen> onPeriodo;

  @override
  State<VistaAnalisisProveedor> createState() => _VistaAnalisisProveedorState();
}

class _VistaAnalisisProveedorState extends State<VistaAnalisisProveedor> {
  FiltrosProveedor _filtros = const FiltrosProveedor();
  OrdenProveedor _orden = OrdenProveedor.guias;

  /// Lo leído para [_periodoLeido] (con el anterior, para comparar).
  List<Despacho>? _traslados;
  PeriodoResumen? _periodoLeido;
  String? _error;
  Timer? _reloj;

  @override
  void initState() {
    super.initState();
    _cargar();
    _reloj = Timer.periodic(const Duration(minutes: 1), (_) => _cargar());
  }

  @override
  void didUpdateWidget(VistaAnalisisProveedor anterior) {
    super.didUpdateWidget(anterior);
    if (anterior.periodo != widget.periodo) {
      _error = null;
      _cargar();
    }
  }

  @override
  void dispose() {
    _reloj?.cancel();
    super.dispose();
  }

  Future<void> _cargar() async {
    final periodo = widget.periodo;
    final ahora = DateTime.now();
    final (_, hasta) = periodo.dias(ahora);
    final (desde, _) = periodoAnterior(periodo, ahora).dias(ahora);
    try {
      final lista = await context.read<AppState>().listarTraslados(
        desde,
        DateTime(hasta.year, hasta.month, hasta.day + 1),
      );
      if (!mounted || periodo != widget.periodo) return;
      setState(() {
        _traslados = lista;
        _periodoLeido = periodo;
        _error = null;
      });
    } catch (e) {
      if (mounted && periodo == widget.periodo) setState(() => _error = '$e');
    }
  }

  void _filtrar(FiltrosProveedor f) => setState(() => _filtros = f);

  /// Tocar una fila filtra por ella (o quita el filtro).
  Set<String> _alternar(Set<String> elegidos, String valor) =>
      elegidos.length == 1 && elegidos.contains(valor) ? {} : {valor};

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
    final leido = _periodoLeido == widget.periodo;
    final a = AnalisisProveedor.calcular(
      leido ? _traslados! : const [],
      widget.periodo,
      ahora: DateTime.now(),
      filtros: _filtros,
      orden: _orden,
    );
    const sep = 16.0;
    return RefreshIndicator(
      onRefresh: _cargar,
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
                  child: _error == null
                      ? const CircularProgressIndicator()
                      : Column(
                          children: [
                            Text(
                              'No se pudo cargar: $_error',
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 12),
                            FilledButton(
                              onPressed: () {
                                setState(() => _error = null);
                                _cargar();
                              },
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
      subtitulo: 'Quién lo registró',
      filas: a.usuarios,
      elegidos: a.filtros.usuarios,
      onElegir: (n) => _filtrar(
        _filtros.copyWith(usuarios: _alternar(_filtros.usuarios, n)),
      ),
    );
    final destinos = _BarrasEnvios(
      titulo: 'Por destino',
      subtitulo: 'Hasta dónde lo lleva el proveedor',
      filas: a.destinos,
      elegidos: a.filtros.destinos,
      onElegir: (n) => _filtrar(
        _filtros.copyWith(destinos: _alternar(_filtros.destinos, n)),
      ),
    );
    return [
      Wrap(
        spacing: sep,
        runSpacing: sep,
        children: [
          for (final cifra in _cifras(a, () => ver(a.total, 'Envíos')))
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
                ' · toca uno para ver sus envíos',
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

/// Usuarios o destinos, con sus guías; tocar uno filtra por él.
class _BarrasEnvios extends StatelessWidget {
  const _BarrasEnvios({
    required this.titulo,
    required this.subtitulo,
    required this.filas,
    required this.elegidos,
    required this.onElegir,
  });

  final String titulo;
  final String subtitulo;
  final List<SumaEnvios> filas;
  final Set<String> elegidos;
  final ValueChanged<String> onElegir;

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
                    onTap: () => onElegir(f.nombre),
                    child: _FilaBarra(
                      nombre: f.nombre,
                      elegido: elegidos.contains(f.nombre),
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

/// Los envíos detrás de un número, del más reciente al más antiguo.
void _mostrarEnvios(
  BuildContext context,
  String titulo,
  SumaEnvios suma,
  String periodo,
) {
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
            child: suma.envios.isEmpty
                ? const Center(
                    child: Text(
                      'Sin envíos.',
                      style: TextStyle(color: Ipesa.textoSuave),
                    ),
                  )
                : ListView.separated(
                    controller: scroll,
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                    itemCount: suma.envios.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (_, i) => _TarjetaEnvio(envio: suma.envios[i]),
                  ),
          ),
        ],
      ),
    ),
  );
}

class _TarjetaEnvio extends StatelessWidget {
  const _TarjetaEnvio({required this.envio});

  final EnvioProveedor envio;

  @override
  Widget build(BuildContext context) {
    final e = envio;
    const suave = TextStyle(fontSize: 13, color: Ipesa.textoSuave);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: Ipesa.borde),
        borderRadius: BorderRadius.circular(Ipesa.radio),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  e.guias.map((g) => g.numeroGuia).join(', '),
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: Ipesa.texto,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Text(
                e.flete == null ? 'Sin flete' : soles(e.flete!),
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: e.flete == null ? Ipesa.atencion : Ipesa.texto,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            {
              for (final g in e.guias)
                if (g.cliente.isNotEmpty) g.cliente,
            }.join(', '),
            style: const TextStyle(fontSize: 14, color: Ipesa.texto),
          ),
          const SizedBox(height: 4),
          Text(
            '${e.proveedor} · ${sedeDe(e.usuario)} → ${e.destino}',
            style: suave,
          ),
          Text(
            [
              DateFormat('dd/MM/yyyy HH:mm').format(e.fecha.toLocal()),
              if (e.hoja.isNotEmpty) e.hoja,
              if (e.consolidado.isNotEmpty) e.consolidado,
              if (textoMedidas(e.bultos, e.peso, e.volumen) case final m
                  when m.isNotEmpty)
                m,
            ].join(' · '),
            style: suave,
          ),
        ],
      ),
    );
  }
}
