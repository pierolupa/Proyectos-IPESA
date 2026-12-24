import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../models/filtros_rastreo.dart';
import '../../state/app_state.dart';
import '../../theme.dart';
import '../../widgets/qr_tercero.dart';
import '../../widgets/barra_ipesa.dart';
import '../../widgets/marca_rpa.dart';
import '../../widgets/actualizacion_automatica.dart';
import '../../widgets/escena_ruta.dart';
import '../../widgets/comunicados.dart';
import 'abrir_guia.dart';
import 'rastreo_resultados_screen.dart';

final _fecha = DateFormat('dd/MM/yyyy');

DateTime _hoy() => DateUtils.dateOnly(DateTime.now());

/// La búsqueda empieza siempre en los últimos 10 días (hoy incluido).
const _diasPorDefecto = diasRastreoPorDefecto;
DateTime _inicioPorDefecto() =>
    _hoy().subtract(const Duration(days: _diasPorDefecto - 1));

/// Inicio del equipo comercial: la marca RPA, el botón "Filtrar guías", los
/// comunicados y el paisaje animado con el camión IPESA al pie. El botón
/// abre los filtros (N° de guía, cliente, pedido, entrega y la fecha de la
/// tarea: los últimos 10 días, salvo que se elija otro rango). Solo se busca
/// dentro de esas fechas: al comercial el servidor le manda solo las guías
/// de ese rango. "Buscar" abre la guía encontrada (o la lista, si hay
/// varias).
class RastreoScreen extends StatefulWidget {
  const RastreoScreen({super.key, this.desdeAdmin = false});

  /// El administrador la abre desde su panel: vuelve con la flecha y la
  /// sesión se cierra desde el panel, no desde aquí.
  final bool desdeAdmin;

  @override
  State<RastreoScreen> createState() => _RastreoScreenState();
}

class _RastreoScreenState extends State<RastreoScreen> {
  final _guia = TextEditingController();
  final _cliente = TextEditingController();
  final _pedido = TextEditingController();
  final _entrega = TextEditingController();
  DateTime _desde = _inicioPorDefecto();
  DateTime _hasta = _hoy();

  List<TextEditingController> get _campos => [
    _guia,
    _cliente,
    _pedido,
    _entrega,
  ];

  @override
  void dispose() {
    for (final c in _campos) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _hayFiltros => _campos.any((c) => c.text.trim().isNotEmpty);

  /// Vacía los datos y vuelve a los últimos 10 días.
  void _limpiar() {
    for (final c in _campos) {
      c.clear();
    }
    _cambiarRango(_inicioPorDefecto(), _hoy());
  }

  /// Lo que quedó escrito en los filtros, para verlo sin abrirlos.
  String get _resumen {
    final datos = [
      for (final c in _campos)
        if (c.text.trim().isNotEmpty) c.text.trim(),
      if (!_esPorDefecto) '${_fecha.format(_desde)} – ${_fecha.format(_hasta)}',
    ];
    return datos.isEmpty
        ? 'Por guía, cliente, pedido, entrega o fechas'
        : datos.join(' · ');
  }

  @override
  void initState() {
    super.initState();
    // Siempre empieza en los últimos 10 días. Para el comercial, pide al
    // servidor solo las guías de esos días (si no son las que ya tiene).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        context.read<AppState>().asegurarRangoTareas(_desde, _hasta);
      }
    });
  }

  bool get _esPorDefecto => _desde == _inicioPorDefecto() && _hasta == _hoy();

  void _cambiarRango(DateTime desde, DateTime hasta) {
    setState(() {
      _desde = DateUtils.dateOnly(desde);
      _hasta = DateUtils.dateOnly(hasta);
    });
    // Se adelanta la carga; "Buscar" la espera si aún no terminó.
    context.read<AppState>().asegurarRangoTareas(_desde, _hasta);
  }

  /// Fecha inicio o fin de la tarea. Si quedan al revés, la otra se
  /// ajusta para que el rango siga siendo válido.
  Future<void> _elegirFecha({required bool inicio}) async {
    final elegida = await showDatePicker(
      context: context,
      initialDate: inicio ? _desde : _hasta,
      firstDate: DateTime(2024),
      lastDate: _hoy(),
      helpText: inicio ? 'Desde' : 'Hasta',
      // En computadora, una ventana del tamaño de un celular en vez de
      // ocupar toda la pantalla.
      builder: (context, child) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440, maxHeight: 680),
          child: child,
        ),
      ),
    );
    if (elegida == null || !mounted) return;
    final dia = DateUtils.dateOnly(elegida);
    if (inicio) {
      _cambiarRango(dia, _hasta.isBefore(dia) ? dia : _hasta);
    } else {
      _cambiarRango(_desde.isAfter(dia) ? dia : _desde, dia);
    }
  }

  /// Los filtros; al buscar se cierran y se abre lo encontrado.
  Future<void> _filtrar() async {
    Widget filtros(BuildContext _) => _HojaFiltros(
      guia: _guia,
      cliente: _cliente,
      pedido: _pedido,
      entrega: _entrega,
      rango: () => (_desde, _hasta),
      onFecha: _elegirFecha,
      onLimpiar: _limpiar,
      onBuscar: _buscar,
    );
    // En el celular suben desde abajo; en la PC, en una ventana al centro.
    final abrir = _esPc(context)
        ? await showDialog<VoidCallback>(
            context: context,
            builder: (context) => Dialog(
              constraints: const BoxConstraints(maxWidth: 600),
              child: filtros(context),
            ),
          )
        : await showModalBottomSheet<VoidCallback>(
            context: context,
            isScrollControlled: true,
            useSafeArea: true,
            constraints: const BoxConstraints(maxWidth: 560),
            builder: filtros,
          );
    if (!mounted) return;
    setState(() {}); // El resumen de los filtros.
    abrir?.call();
  }

  /// Una sola guía coincide: se abre de frente. Varias: la lista para
  /// elegir. Ninguna: el motivo, para decirlo en los filtros. Solo cuentan
  /// las tareas creadas en las fechas elegidas.
  Future<({String? error, VoidCallback? abrir})> _buscar() async {
    if (!_hayFiltros) {
      return (error: 'Escribe al menos un dato para buscar.', abrir: null);
    }
    final filtros = FiltrosRastreo(
      numeroGuia: _guia.text,
      cliente: _cliente.text,
      numeroEntrega: _entrega.text,
      numeroPedido: _pedido.text,
      campoFecha: CampoFecha.salida,
      desde: _desde,
      hasta: _hasta,
    );
    final appState = context.read<AppState>();
    await Future.wait([
      appState.asegurarRangoTareas(_desde, _hasta),
      appState.asegurarDespachos(_desde, _hasta),
    ]);
    final sinDatos = appState.todasLasGuias.isEmpty && appState.error != null;
    final (guias: encontradas, :despachos) = filtros.buscar(
      appState.todasLasGuias,
      appState.despachos,
    );
    if (!sinDatos && encontradas.isEmpty && despachos.isEmpty) {
      return (
        error: _esPorDefecto
            ? 'No encontramos ninguna guía de los últimos $_diasPorDefecto '
                  'días con esos datos. Si es más antigua, cambia las fechas.'
            : 'No encontramos ninguna guía con esos datos en esas fechas.',
        abrir: null,
      );
    }
    return (
      error: null,
      abrir: () {
        // Una sola: se abre con la ventana de los pasos. Varias: la lista,
        // directo (la ventana sale al abrir una).
        if (!sinDatos && encontradas.isEmpty && despachos.length == 1) {
          abrirDespachoRastreo(context, despachos.single);
        } else if (!sinDatos && encontradas.length == 1 && despachos.isEmpty) {
          abrirGuiaRastreo(context, encontradas.single);
        } else {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => RastreoResultadosScreen(filtros: filtros),
            ),
          );
        }
      },
    );
  }

  void _cerrarSesion() {
    context.read<AppState>().cerrarSesion();
    Navigator.of(context).popUntil((r) => r.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    final pc = _esPc(context);
    final altoEscena = pc ? 260.0 : 190.0;

    // Para el comercial es la pantalla de inicio: "Atrás" no cierra la
    // sesión. Desde el panel del administrador sí vuelve al panel.
    return PopScope(
      canPop: widget.desdeAdmin,
      child: Scaffold(
        body: ActualizacionAutomatica(
          intervalo: const Duration(seconds: 60),
          // Abierta desde el panel del administrador, el panel de abajo ya
          // actualiza.
          activa: !widget.desdeAdmin,
          child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: Stack(
                  children: [
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: EscenaRuta(alto: altoEscena),
                    ),
                    Padding(
                      padding: EdgeInsets.only(bottom: altoEscena),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          BarraMarca(
                            conRpa: false,
                            conQr: true,
                            inicio: _inicio(),
                          ),
                          _Portada(resumen: _resumen, onFiltrar: _filtrar),
                          // En la PC van al costado, en la portada.
                          if (!pc)
                            const _Centrado(
                              child: TarjetaComunicados(
                                compacta: true,
                                margen: EdgeInsets.fromLTRB(16, 16, 16, 0),
                              ),
                            ),
                        ],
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
  }

  /// Volver, si se abrió desde el panel o las tareas (el menú ya está
  /// allá); para el comercial, que empieza aquí, el menú.
  List<Widget> _inicio() => [
    if (widget.desdeAdmin)
      BotonBarra(
        ayuda: 'Volver al panel',
        icono: Icons.arrow_back,
        onPressed: () => Navigator.of(context).pop(),
      )
    else
      PopupMenuButton<VoidCallback>(
        tooltip: 'Opciones',
        icon: const Icon(Icons.menu_rounded, color: Colors.white, size: 26),
        position: PopupMenuPosition.under,
        onSelected: (accion) => accion(),
        itemBuilder: (_) => [
          PopupMenuItem(
            value: context.read<AppState>().cargarGuias,
            child: const ListTile(
              leading: Icon(Icons.refresh),
              title: Text('Actualizar'),
              contentPadding: EdgeInsets.zero,
            ),
          ),
          PopupMenuItem(
            value: _cerrarSesion,
            child: ListTile(
              leading: const Icon(Icons.logout),
              title: const Text('Cerrar sesión'),
              trailing: BotonQrTercero.vaEnMenu(context)
                  ? const BotonQrTercero(enMenu: true)
                  : null,
              contentPadding: EdgeInsets.zero,
            ),
          ),
        ],
      ),
  ];
}

bool _esPc(BuildContext context) => MediaQuery.sizeOf(context).width >= 1000;

/// En una tablet el contenido no se estira de lado a lado.
class _Centrado extends StatelessWidget {
  const _Centrado({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 560),
      child: child,
    ),
  );
}

/// La portada negra: la marca RPA en grande y el botón de los filtros. En la
/// PC, con los comunicados a la derecha.
class _Portada extends StatelessWidget {
  const _Portada({required this.resumen, required this.onFiltrar});

  final String resumen;
  final VoidCallback onFiltrar;

  @override
  Widget build(BuildContext context) {
    final pc = _esPc(context);
    final marca = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        MarcaRpa(tamano: pc ? 96 : 80, conDescripcion: true, claro: true),
        SizedBox(height: pc ? 34 : 24),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            '¿Dónde está tu guía?',
            style: Ipesa.titulo(pc ? 44 : 28, color: Colors.white),
          ),
        ),
        SizedBox(height: pc ? 22 : 14),
        FilledButton.icon(
          onPressed: onFiltrar,
          style: FilledButton.styleFrom(
            minimumSize: const Size(0, 58),
            textStyle: Ipesa.titulo(17),
          ),
          icon: const Icon(Icons.filter_alt_outlined, size: 26),
          label: const Text('Filtrar guías'),
        ),
        const SizedBox(height: 10),
        Text(
          resumen,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 14, color: Ipesa.suaveSobreNegro),
        ),
      ],
    );
    return ColoredBox(
      color: Ipesa.negro,
      child: pc
          ? Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1120),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(32, 20, 32, 44),
                  child: Row(
                    children: [
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 580),
                            child: marca,
                          ),
                        ),
                      ),
                      const SizedBox(width: 48),
                      const SizedBox(width: 270, child: TarjetaComunicados()),
                    ],
                  ),
                ),
              ),
            )
          : _Centrado(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 18, 16, 22),
                child: marca,
              ),
            ),
    );
  }
}

/// Los filtros de la búsqueda. Si no se encuentra nada, lo dice aquí mismo
/// para corregir el dato; si se encuentra, se cierra con lo que hay que
/// abrir.
class _HojaFiltros extends StatefulWidget {
  const _HojaFiltros({
    required this.guia,
    required this.cliente,
    required this.pedido,
    required this.entrega,
    required this.rango,
    required this.onFecha,
    required this.onLimpiar,
    required this.onBuscar,
  });

  final TextEditingController guia;
  final TextEditingController cliente;
  final TextEditingController pedido;
  final TextEditingController entrega;
  final (DateTime, DateTime) Function() rango;
  final Future<void> Function({required bool inicio}) onFecha;
  final VoidCallback onLimpiar;
  final Future<({String? error, VoidCallback? abrir})> Function() onBuscar;

  @override
  State<_HojaFiltros> createState() => _HojaFiltrosState();
}

class _HojaFiltrosState extends State<_HojaFiltros> {
  String? _error;
  bool _buscando = false;

  Future<void> _buscar() async {
    if (_buscando) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _buscando = true;
      _error = null;
    });
    ({String? error, VoidCallback? abrir})? r;
    try {
      r = await widget.onBuscar();
    } finally {
      if (mounted) {
        setState(() {
          _buscando = false;
          _error = r?.error;
        });
      }
    }
    if (mounted && r.abrir != null) Navigator.of(context).pop(r.abrir);
  }

  Future<void> _fechaDe({required bool inicio}) async {
    await widget.onFecha(inicio: inicio);
    if (mounted) setState(() => _error = null);
  }

  Widget _campo(TextEditingController c, String etiqueta) => TextField(
    controller: c,
    onChanged: (_) {
      if (_error != null) setState(() => _error = null);
    },
    onSubmitted: (_) => _buscar(),
    textInputAction: TextInputAction.search,
    decoration: InputDecoration(
      labelText: etiqueta,
      isDense: true,
      contentPadding: const EdgeInsets.fromLTRB(12, 15, 10, 15),
    ),
  );

  static Widget _dos(Widget a, Widget b) => Row(
    children: [
      Expanded(child: a),
      const SizedBox(width: 10),
      Expanded(child: b),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final (desde, hasta) = widget.rango();
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        18,
        10,
        18,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text('Filtros', style: Ipesa.titulo(22))),
              IconButton(
                tooltip: 'Cerrar filtros',
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close, size: 26, color: Ipesa.negro),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _dos(
            _campo(widget.guia, 'N° de guía'),
            _campo(widget.cliente, 'Cliente'),
          ),
          const SizedBox(height: 10),
          _dos(
            _campo(widget.pedido, 'N° pedido'),
            _campo(widget.entrega, 'N° entrega'),
          ),
          const SizedBox(height: 18),
          const Text('Fechas', style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          _dos(
            _CampoFecha(
              etiqueta: 'Desde',
              valor: _fecha.format(desde),
              onTap: () => _fechaDe(inicio: true),
            ),
            _CampoFecha(
              etiqueta: 'Hasta',
              valor: _fecha.format(hasta),
              onTap: () => _fechaDe(inicio: false),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: const TextStyle(color: Color(0xFFB42318))),
          ],
          const SizedBox(height: 20),
          Row(
            children: [
              Expanded(
                flex: 4,
                child: OutlinedButton(
                  onPressed: _buscando
                      ? null
                      : () {
                          widget.onLimpiar();
                          setState(() => _error = null);
                        },
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  child: const Text('Limpiar'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 7,
                child: FilledButton(
                  onPressed: _buscando ? null : _buscar,
                  child: Text(_buscando ? 'Buscando…' : 'Buscar'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Campo de fecha con el mismo aspecto que los de texto; tocarlo abre el
/// calendario.
class _CampoFecha extends StatelessWidget {
  const _CampoFecha({
    required this.etiqueta,
    required this.valor,
    required this.onTap,
  });

  final String etiqueta;
  final String valor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '$etiqueta: $valor',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(Ipesa.radio),
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: etiqueta,
            isDense: true,
            contentPadding: const EdgeInsets.fromLTRB(12, 15, 10, 15),
          ),
          child: Text(
            valor,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 16, color: Ipesa.texto),
          ),
        ),
      ),
    );
  }
}
