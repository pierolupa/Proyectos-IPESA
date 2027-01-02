import 'comunicados_admin.dart';
import 'kilometraje_admin.dart';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../../models/estado_guia.dart';
import '../../models/guia.dart';
import '../../models/parada.dart';
import '../../services/notificador.dart';
import '../../state/app_state.dart';
import '../../theme.dart';
import '../../widgets/capa_agencias.dart';
import '../../widgets/qr_tercero.dart';
import '../../widgets/marca_rpa.dart';
import '../../widgets/actualizacion_automatica.dart';
import '../../widgets/avisos_novedades.dart';
import '../../widgets/barra_ipesa.dart';
import '../../widgets/carrusel_marcas.dart';
import '../../widgets/custodia.dart';
import '../../widgets/estado_badge.dart';
import '../../widgets/lugares_sucursal.dart';
import '../../widgets/mapa_ubicacion.dart';
import '../../widgets/seccion_ubicacion.dart';
import '../../widgets/migrar_fotos.dart';
import '../comercial/rastreo_screen.dart';
import 'admin_guia_edit_screen.dart';
import 'archivo_screen.dart';
import 'regularizacion_screen.dart';
import 'ruta_transportista.dart';
import 'dashboard.dart';
import 'sucursal_edit_screen.dart';
import 'transportistas.dart';

const _anchoEscritorio = 900.0;

class AdminDashboardScreen extends StatefulWidget {
  const AdminDashboardScreen({super.key});

  @override
  State<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends State<AdminDashboardScreen> {
  int _pestana = 0;
  final _scaffold = GlobalKey<ScaffoldState>();
  bool _notificacionesActivas = Notificador.permitido;
  final _novedades = CentroNovedades();

  @override
  void dispose() {
    _novedades.dispose();
    super.dispose();
  }

  static const _titulos = [
    'Operación',
    'Transportistas',
    'Dashboard',
    'Kilometraje',
    'Sucursales',
    'Comunicados',
  ];

  Future<void> _activarNotificaciones() async {
    final messenger = ScaffoldMessenger.of(context);
    if (!Notificador.soportado) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'Este navegador no permite notificaciones. Los avisos se '
            'mostrarán solo dentro de la app.',
          ),
        ),
      );
      return;
    }
    final ok = await Notificador.pedirPermiso();
    if (!mounted) return;
    setState(() => _notificacionesActivas = ok);
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? 'Notificaciones activadas: te avisaremos aunque tengas otra '
                    'pestaña abierta.'
              : 'El navegador bloqueó las notificaciones. Actívalas desde el '
                    'candado junto a la dirección de la página.',
        ),
      ),
    );
  }

  void _avisarCambios(List<CambioGuia> cambios) {
    _novedades.agregar(cambios);
    if (!Notificador.paginaOculta) return;
    // Con la pestaña en segundo plano, también el aviso del sistema.
    if (cambios.length == 1) {
      final c = cambios.first;
      Notificador.mostrar(
        '${c.titulo} · ${c.guia.numeroGuia}',
        c.detalle,
        tag: 'ipesa-${c.guia.numeroGuia}',
      );
      return;
    }
    final lineas = [
      for (final c in cambios.take(4)) '${c.titulo} · ${c.guia.numeroGuia}',
      if (cambios.length > 4) 'y ${cambios.length - 4} más',
    ];
    Notificador.mostrar(
      'IPESA · ${cambios.length} novedades',
      lineas.join('\n'),
    );
  }

  void _abrirNovedades() {
    mostrarPanelNovedades(
      context,
      centro: _novedades,
      onAbrirGuia: (g) => abrirGuiaAdmin(context, g),
      avisosDelNavegador: _notificacionesActivas || !Notificador.soportado,
      onActivarNavegador: _activarNotificaciones,
    );
  }

  void _cerrarSesion() {
    context.read<AppState>().cerrarSesion();
    Navigator.of(context).popUntil((r) => r.isFirst);
  }

  /// Para los celulares que siguen con una versión de antes de que la app
  /// se reiniciara sola (ver VersionNueva).
  Future<void> _avisarVersion() async {
    final app = context.read<AppState>();
    final messenger = ScaffoldMessenger.of(context);
    final si = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('¿Avisar que hay una versión nueva?'),
        content: const Text(
          'A los transportistas y almaceneros que activaron los avisos les '
          'llega al celular: «Hay una versión nueva. Cierra la app y vuelve '
          'a abrirla».',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Enviar aviso'),
          ),
        ],
      ),
    );
    if (si != true) return;
    String texto;
    try {
      texto = switch (await app.avisarVersion()) {
        0 => 'Nadie tiene los avisos activados.',
        1 => 'El aviso le llegó a 1 persona.',
        final n => 'El aviso les llegó a $n personas.',
      };
    } catch (e) {
      texto = '$e';
    }
    messenger.showSnackBar(SnackBar(content: Text(texto)));
  }

  /// La misma búsqueda del equipo comercial.
  void _abrirRastreo() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const RastreoScreen(desdeAdmin: true)),
    );
  }

  @override
  Widget build(BuildContext context) {
    // El sub administrador ve lo suyo, sin archivo, regularización ni
    // cambios en las sucursales.
    final subAdmin = context.select<AppState, bool>(
      (a) => a.esSubAdministrador,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final ancha = constraints.maxWidth >= _anchoEscritorio;
        final contenido = ActualizacionAutomatica(
          intervalo: const Duration(seconds: 15),
          // Con la pestaña oculta sigue, más espaciado, para las
          // notificaciones del navegador.
          intervaloOculta: const Duration(seconds: 60),
          onCambios: _avisarCambios,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Cabecera(
                titulo: _titulos[_pestana],
                novedades: _novedades,
                onNovedades: _abrirNovedades,
                onMenu: () => _scaffold.currentState?.openDrawer(),
                onRastrear: _abrirRastreo,
              ),
              // Trayendo guías de fechas más antiguas que las cargadas.
              Selector<AppState, bool>(
                selector: (_, a) => a.cargandoHistorial,
                builder: (_, cargando, _) => cargando
                    ? const LinearProgressIndicator(minHeight: 3)
                    : const SizedBox(height: 3),
              ),
              Expanded(
                child: switch (_pestana) {
                  0 => _PestanaGuias(ancha: ancha),
                  1 => const PestanaTransportistas(),
                  2 => const _PestanaDashboard(),
                  3 => const PestanaKilometraje(),
                  4 => const _PestanaSucursales(),
                  _ => const PestanaComunicados(),
                },
              ),
            ],
          ),
        );

        // "Atrás" nunca cierra la sesión: solo "Cerrar sesión".
        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            if (_scaffold.currentState?.isDrawerOpen ?? false) {
              _scaffold.currentState?.closeDrawer();
            }
          },
          child: CapaAvisos(
            centro: _novedades,
            onAbrirGuia: (g) => abrirGuiaAdmin(context, g),
            onVerTodas: _abrirNovedades,
            child: Scaffold(
              key: _scaffold,
              // Las secciones van en el menú ☰, para que el contenido use
              // toda la pantalla.
              drawer: _MenuAdmin(
                subAdmin: subAdmin,
                seleccionado: _pestana,
                onSeleccion: (i) => setState(() => _pestana = i),
                onArchivo: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const ArchivoScreen()),
                ),
                onRegularizacion: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const RegularizacionScreen(),
                  ),
                ),
                onMigrarFotos: () => mostrarMigrarFotos(context),
                onAvisarVersion: _avisarVersion,
                onCerrarSesion: _cerrarSesion,
              ),
              floatingActionButton: _pestana == 4 && !subAdmin
                  ? FloatingActionButton.extended(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const SucursalEditScreen(),
                        ),
                      ),
                      icon: const Icon(Icons.add_location_alt_outlined),
                      label: const Text('Nueva sucursal'),
                    )
                  : null,
              bottomNavigationBar: ancha ? null : const BandaMarcas(),
              body: SafeArea(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (context.watch<AppState>().avisoDrive case final aviso?)
                      _AvisoDrive(texto: aviso),
                    Expanded(child: contenido),
                    if (ancha) const BandaMarcas(),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

void abrirGuiaAdmin(BuildContext context, Guia guia) {
  Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => AdminGuiaEditScreen(
        numeroGuia: guia.numeroGuia,
        fechaCreacion: guia.fechaCreacion,
      ),
    ),
  );
}

String haceCuanto(DateTime fecha) {
  final diff = DateTime.now().difference(fecha.toLocal());
  if (diff.inMinutes < 1) return 'hace un momento';
  if (diff.inMinutes < 60) return 'hace ${diff.inMinutes} min';
  if (diff.inHours < 24) return 'hace ${diff.inHours} h';
  final dias = diff.inDays;
  return dias == 1 ? 'hace 1 día' : 'hace $dias días';
}

/// Las secciones del menú, en el orden de las pestañas.
const _secciones = [
  (Icons.description_sharp, 'Guías'),
  (Icons.local_shipping_sharp, 'Transportistas'),
  (Icons.bar_chart_sharp, 'Dashboard'),
  (Icons.speed_rounded, 'Kilometraje'),
  (Icons.store_sharp, 'Sucursales'),
  (Icons.campaign_outlined, 'Comunicados'),
];

/// Menú lateral del administrador (se abre con ☰ en la cabecera y se
/// esconde al elegir una opción).
class _MenuAdmin extends StatelessWidget {
  const _MenuAdmin({
    required this.subAdmin,
    required this.seleccionado,
    required this.onSeleccion,
    required this.onArchivo,
    required this.onRegularizacion,
    required this.onMigrarFotos,
    required this.onAvisarVersion,
    required this.onCerrarSesion,
  });

  final bool subAdmin;
  final int seleccionado;
  final ValueChanged<int> onSeleccion;
  final VoidCallback onArchivo;
  final VoidCallback onRegularizacion;
  final VoidCallback onMigrarFotos;
  final VoidCallback onAvisarVersion;
  final VoidCallback onCerrarSesion;

  @override
  Widget build(BuildContext context) {
    // Cierra el menú y luego abre la opción.
    VoidCallback cerrarY(VoidCallback accion) => () {
      Navigator.of(context).pop();
      accion();
    };
    Widget opcion(
      IconData icono,
      String etiqueta,
      VoidCallback onTap, {
      bool activo = false,
    }) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
      child: Material(
        color: activo ? Ipesa.fondo : Colors.transparent,
        borderRadius: BorderRadius.circular(Ipesa.radio),
        child: ListTile(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(Ipesa.radio),
          ),
          contentPadding: const EdgeInsets.symmetric(horizontal: 8),
          // El ícono en su cuadro verde, como en el menú de los
          // transportistas; el de la sección abierta, en negro.
          leading: Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: activo ? Ipesa.negro : Ipesa.verdeClaro,
              borderRadius: BorderRadius.circular(Ipesa.radio),
            ),
            child: Icon(icono, color: activo ? Ipesa.verde : Ipesa.negro),
          ),
          title: Text(etiqueta, style: Ipesa.titulo(16, color: Ipesa.texto)),
          onTap: cerrarY(onTap),
        ),
      ),
    );

    return Drawer(
      backgroundColor: Colors.white,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const CabeceraMenu(),
          // En un celular bajo no entran todas: se desliza.
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: 12),
              children: [
                for (final (i, (icono, etiqueta)) in _secciones.indexed)
                  opcion(
                    icono,
                    etiqueta,
                    () => onSeleccion(i),
                    activo: i == seleccionado,
                  ),
                if (!subAdmin) ...[
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                    child: Divider(height: 1),
                  ),
                  opcion(
                    Icons.inventory_2_outlined,
                    'Archivo de guías',
                    onArchivo,
                  ),
                  opcion(
                    Icons.fact_check_outlined,
                    'Regularización',
                    onRegularizacion,
                  ),
                  opcion(
                    Icons.drive_folder_upload_outlined,
                    'Pasar fotos a Drive',
                    onMigrarFotos,
                  ),
                  opcion(
                    Icons.system_update_outlined,
                    'Avisar versión nueva',
                    onAvisarVersion,
                  ),
                ],
              ],
            ),
          ),
          PieMenu(
            nombre: context.read<AppState>().transportistaActual,
            cargo: subAdmin ? 'Sub administrador' : 'Administrador',
            onCerrarSesion: cerrarY(onCerrarSesion),
          ),
        ],
      ),
    );
  }
}

/// Los botones de la portada negra.
final _cuadrado = RoundedRectangleBorder(
  borderRadius: BorderRadius.circular(Ipesa.radio),
);

class _Cabecera extends StatelessWidget {
  const _Cabecera({
    required this.titulo,
    required this.novedades,
    required this.onNovedades,
    required this.onMenu,
    required this.onRastrear,
  });

  final String titulo;
  final CentroNovedades novedades;
  final VoidCallback onNovedades;
  final VoidCallback onMenu;
  final VoidCallback onRastrear;

  @override
  Widget build(BuildContext context) {
    final angosta = MediaQuery.sizeOf(context).width < 600;
    Widget boton(String tooltip, IconData icono, VoidCallback? onPressed) =>
        Padding(
          padding: EdgeInsets.only(left: angosta ? 6 : 8),
          child: IconButton(
            tooltip: tooltip,
            onPressed: onPressed,
            style: IconButton.styleFrom(
              fixedSize: Size.square(angosta ? 40 : 44),
              backgroundColor: Colors.white,
              shape: _cuadrado,
            ),
            icon: Icon(icono, color: Ipesa.negro, size: 20),
          ),
        );

    // En celular, dos filas: arriba el menú y las marcas (como la de los
    // transportistas); abajo la sección y sus botones.
    final textos = Column(
      crossAxisAlignment: angosta
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.end,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: angosta ? Alignment.centerLeft : Alignment.centerRight,
          child: Text(
            titulo,
            maxLines: 1,
            style: Ipesa.titulo(26, color: Colors.white),
          ),
        ),
        Text(
          angosta ? 'Se actualiza cada 15 s' : 'Se actualiza solo cada 15 s',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 14, color: Ipesa.suaveSobreNegro),
        ),
      ],
    );
    final botones = [
      Padding(
        padding: EdgeInsets.only(left: angosta ? 6 : 8),
        child: BotonNovedades(
          centro: novedades,
          onPressed: onNovedades,
          tamano: angosta ? 40 : 44,
        ),
      ),
      // En escritorio, con texto: es la búsqueda que más se usa. En
      // celular y tablet, solo el ícono para que quepa el título.
      if (MediaQuery.sizeOf(context).width < _anchoEscritorio)
        boton('Rastrear guía', Icons.manage_search, onRastrear)
      else
        Padding(
          padding: const EdgeInsets.only(left: 8),
          child: FilledButton.icon(
            onPressed: onRastrear,
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 44),
              padding: const EdgeInsets.symmetric(horizontal: 16),
            ),
            icon: const Icon(Icons.manage_search, size: 20),
            label: const Text('Rastrear guía'),
          ),
        ),
    ];

    if (angosta) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BarraMarca(
            conQr: true,
            inicio: [
              BotonBarra(
                ayuda: 'Menú',
                icono: Icons.menu_rounded,
                onPressed: onMenu,
              ),
            ],
          ),
          Container(
            color: Ipesa.negro,
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
            child: Row(
              children: [
                Expanded(child: textos),
                const SizedBox(width: 6),
                ...botones,
              ],
            ),
          ),
        ],
      );
    }

    // Más ancho: el menú y la marca (logo, nombre y eslogan) a la
    // izquierda; el título de la sección y los botones a la derecha.
    return Container(
      color: Ipesa.negro,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
      child: Row(
        children: [
          Padding(
            padding: const EdgeInsets.only(right: 14),
            child: IconButton(
              tooltip: 'Menú',
              onPressed: onMenu,
              style: IconButton.styleFrom(fixedSize: const Size.square(44)),
              icon: const Icon(Icons.menu_rounded, color: Colors.white),
            ),
          ),
          // La marca toma el espacio libre; si no alcanza, se achica (y
          // sin el eslogan en pantallas medianas).
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: MarcaRpa(
                tamano: 44,
                claro: true,
                conEslogan: MediaQuery.sizeOf(context).width >= 1100,
              ),
            ),
          ),
          Flexible(flex: 0, child: textos),
          const SizedBox(width: 10),
          const BotonQrTercero(),
          ...botones,
        ],
      ),
    );
  }
}

Widget _conCarga(BuildContext context, AppState appState, Widget contenido) {
  if (appState.cargando && appState.guias.isEmpty) {
    return const Center(child: CircularProgressIndicator());
  }
  if (appState.error != null && appState.guias.isEmpty) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_off, color: Ipesa.textoSuave, size: 40),
            const SizedBox(height: 12),
            Text(
              'No se pudo cargar: ${appState.error}',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () => context.read<AppState>().cargarGuias(),
              child: const Text('Reintentar'),
            ),
          ],
        ),
      ),
    );
  }
  return contenido;
}

class _PestanaGuias extends StatefulWidget {
  const _PestanaGuias({required this.ancha});

  final bool ancha;

  @override
  State<_PestanaGuias> createState() => _PestanaGuiasState();
}

enum _Periodo { hoy, fechas }

class _PestanaGuiasState extends State<_PestanaGuias> {
  GrupoEstado? _filtro;
  String _busqueda = '';
  _Periodo _periodo = _Periodo.hoy;
  DateTimeRange? _fechas;

  static DateTime _dia(DateTime f) => DateTime(f.year, f.month, f.day);

  /// Días de la tarea (fecha de registro) que se muestran, inclusive.
  (DateTime, DateTime) get _rango {
    final hoy = _dia(DateTime.now());
    return switch (_periodo) {
      _Periodo.hoy => (hoy, hoy),
      _Periodo.fechas => (
        _dia(_fechas?.start ?? hoy),
        _dia(_fechas?.end ?? hoy),
      ),
    };
  }

  bool _enRango(Guia g) {
    final (desde, hasta) = _rango;
    final dia = _dia(g.fechaCreacion.toLocal());
    return !dia.isBefore(desde) && !dia.isAfter(hasta);
  }

  bool _coincide(Guia g) {
    if (_filtro != null && g.estado.grupo != _filtro) return false;
    final q = _busqueda.trim().toLowerCase();
    if (q.isEmpty) return true;
    return g.numeroGuia.toLowerCase().contains(q) ||
        g.destinatario.toLowerCase().contains(q) ||
        g.transportista.toLowerCase().contains(q);
  }

  Future<void> _elegirFechas() async {
    final hoy = _dia(DateTime.now());
    final elegido = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2024),
      lastDate: hoy,
      initialDateRange: _fechas ?? DateTimeRange(start: hoy, end: hoy),
      helpText: 'Fechas de las tareas',
      saveText: 'Ver',
    );
    if (elegido == null) return;
    setState(() {
      _fechas = elegido;
      _periodo = _Periodo.fechas;
    });
    if (mounted) context.read<AppState>().asegurarDesde(elegido.start);
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final todas = appState.guias.where(_enRango).toList();
    final guias = todas.where(_coincide).toList()
      ..sort((a, b) => b.fechaActualizacion.compareTo(a.fechaActualizacion));
    final formato = DateFormat('dd/MM');
    final etiquetaFechas = _periodo == _Periodo.fechas && _fechas != null
        ? (_dia(_fechas!.start) == _dia(_fechas!.end)
              ? formato.format(_fechas!.start)
              : '${formato.format(_fechas!.start)} – '
                    '${formato.format(_fechas!.end)}')
        : 'Fechas';

    Widget segmento(
      String texto,
      bool activo,
      VoidCallback onTap, {
      IconData? icono,
    }) => Material(
      color: activo ? Ipesa.negro : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icono != null) ...[
                Icon(
                  icono,
                  size: 16,
                  color: activo ? Colors.white : Ipesa.etiqueta,
                ),
                const SizedBox(width: 6),
              ],
              Text(
                texto,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: activo ? FontWeight.w700 : FontWeight.w600,
                  color: activo ? Colors.white : Ipesa.etiqueta,
                ),
              ),
            ],
          ),
        ),
      ),
    );

    final periodo = Container(
      height: 42,
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: Ipesa.borde),
        borderRadius: BorderRadius.circular(Ipesa.radio),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          segmento(
            'Hoy',
            _periodo == _Periodo.hoy,
            () => setState(() => _periodo = _Periodo.hoy),
          ),
          const VerticalDivider(width: 1, color: Ipesa.borde),
          segmento(
            etiquetaFechas,
            _periodo == _Periodo.fechas,
            _elegirFechas,
            icono: Icons.calendar_month_outlined,
          ),
        ],
      ),
    );

    // Estado: lista desplegable con cuántas hay de cada uno. El trasbordo
    // no se filtra aparte (sus guías siguen en "Todas").
    final opcionesEstado = <(String, String, Color)>[
      ('todas', 'Todas · ${todas.length}', Ipesa.negro),
      for (final grupo in GrupoEstado.values)
        if (grupo != GrupoEstado.trasbordo)
          (
            grupo.name,
            '${grupo.etiqueta} · '
                '${todas.where((g) => g.estado.grupo == grupo).length}',
            _estadoDeGrupo(grupo).color,
          ),
    ];
    final estados = Container(
      height: 42,
      padding: const EdgeInsets.only(left: 12, right: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: Ipesa.borde),
        borderRadius: BorderRadius.circular(Ipesa.radio),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          key: const ValueKey('filtro_estado'),
          value: _filtro?.name ?? 'todas',
          borderRadius: BorderRadius.circular(Ipesa.radio),
          icon: const Icon(Icons.expand_more_rounded, color: Ipesa.etiqueta),
          items: [
            for (final (valor, texto, color) in opcionesEstado)
              DropdownMenuItem(
                value: valor,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 9,
                      height: 9,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      texto,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: Ipesa.texto,
                      ),
                    ),
                  ],
                ),
              ),
          ],
          onChanged: (v) => setState(
            () => _filtro = GrupoEstado.values
                .where((g) => g.name == v)
                .firstOrNull,
          ),
        ),
      ),
    );

    final filtros = Padding(
      // En el celular, justo para que los dos entren en una fila.
      padding: widget.ancha
          ? const EdgeInsets.fromLTRB(24, 4, 24, 12)
          : const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Wrap(
        spacing: 10,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [periodo, estados],
      ),
    );

    final buscador = TextField(
      onChanged: (v) => setState(() => _busqueda = v),
      decoration: const InputDecoration(
        hintText: 'Buscar guía, cliente o transportista',
        prefixIcon: Icon(Icons.search),
        contentPadding: EdgeInsets.symmetric(vertical: 12),
      ),
    );
    final mapa = MapaGuias(
      guias: guias,
      // Al buscar a un transportista, su ruta.
      recorrido: _busqueda.trim().isNotEmpty && _deUnSoloTransportista(guias),
      esquinas: widget.ancha,
    );
    // En el celular el mapa y la lista se desplazan juntos, para no
    // quitarle espacio a las guías.
    final margen = widget.ancha ? 0.0 : 16.0;
    final lista = RefreshIndicator(
      onRefresh: () => context.read<AppState>().cargarGuias(),
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          if (!widget.ancha) ...[
            SliverToBoxAdapter(child: filtros),
            SliverToBoxAdapter(child: SizedBox(height: 320, child: mapa)),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(margen, 14, margen, 10),
              sliver: SliverToBoxAdapter(child: buscador),
            ),
          ],
          if (guias.isEmpty)
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(24, 60, 24, 60),
                child: Text(
                  'No hay guías en estas fechas con este filtro.',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          else
            SliverPadding(
              padding: EdgeInsets.fromLTRB(margen, 0, margen, 24),
              sliver: SliverList.separated(
                itemCount: guias.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (context, i) => TarjetaGuiaAdmin(guia: guias[i]),
              ),
            ),
        ],
      ),
    );

    return _conCarga(
      context,
      appState,
      !widget.ancha
          ? lista
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                filtros,
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(
                          width: 400,
                          child: Column(
                            children: [
                              buscador,
                              const SizedBox(height: 10),
                              Expanded(child: lista),
                            ],
                          ),
                        ),
                        const SizedBox(width: 18),
                        Expanded(child: mapa),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  static bool _deUnSoloTransportista(List<Guia> guias) =>
      {for (final g in guias) g.transportista.trim()}.length == 1;

  static EstadoGuia _estadoDeGrupo(GrupoEstado g) => switch (g) {
    GrupoEstado.enRuta => EstadoGuia.enRuta,
    GrupoEstado.trasbordo => EstadoGuia.enProcesoTrasbordo,
    GrupoEstado.entregado => EstadoGuia.entregado,
    GrupoEstado.despachado => EstadoGuia.despachado,
    GrupoEstado.rechazado => EstadoGuia.rechazado,
  };
}

/// Una guía en las listas del administrador; tocarla abre su detalle.
class TarjetaGuiaAdmin extends StatelessWidget {
  const TarjetaGuiaAdmin({
    super.key,
    required this.guia,
    this.mostrarTransportista = true,
  });

  final Guia guia;

  /// En el desglose de un transportista su nombre sobra.
  final bool mostrarTransportista;

  @override
  Widget build(BuildContext context) {
    // La sucursal y la fecha de entrega van en sus propias líneas
    // (LugaresSucursal); aquí solo cuánto hace.
    final enSucursal = sucursalDeEntrega(context, guia) != null;
    final detalle = enSucursal
        ? haceCuanto(guia.fechaActualizacion)
        : guia.estado.esFinal && guia.tieneUbicacionCierre
        ? 'cerrada ${haceCuanto(guia.fechaActualizacion)} · ver en el mapa'
        : haceCuanto(guia.fechaActualizacion);
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(Ipesa.radio),
      child: InkWell(
        borderRadius: BorderRadius.circular(Ipesa.radio),
        onTap: () => abrirGuiaAdmin(context, guia),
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
                  EstadoBadge(estado: guia.estado, custodia: guia.enCustodia),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                guia.destinatario,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                mostrarTransportista
                    ? '${guia.transportista} · $detalle'
                    : detalle,
                style: const TextStyle(fontSize: 13, color: Ipesa.textoSuave),
              ),
              LugaresSucursal(guia: guia, conCierre: true),
              if (guia.enDespachoCorte)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.inventory_2_outlined,
                        size: 15,
                        color: Ipesa.negro,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'Despacho Corte ${guia.despachoCorte}',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: Ipesa.negro,
                        ),
                      ),
                    ],
                  ),
                ),
              if (guia.enCustodia)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.inventory_2_outlined,
                        size: 15,
                        color: colorCustodia,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'En custodia · ${desdeCustodia(guia)}',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: colorCustodia,
                        ),
                      ),
                    ],
                  ),
                ),
              if (guia.tieneComprobanteAgencia || guia.agenciaPaga.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.receipt_long_outlined,
                        size: 15,
                        color: Ipesa.negro,
                      ),
                      const SizedBox(width: 4),
                      Expanded(child: _LineasComprobante(guia: guia)),
                    ],
                  ),
                ),
              if (guia.resumenTransbordo.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Row(
                    children: [
                      Icon(
                        Icons.swap_horiz_rounded,
                        size: 16,
                        color: guia.transbordoRechazado
                            ? EstadoGuia.rechazado.color
                            : EstadoGuia.enRuta.color,
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          guia.resumenTransbordo,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: guia.transbordoRechazado
                                ? EstadoGuia.rechazado.color
                                : EstadoGuia.enRuta.color,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              if (guia.eliminacionPendiente)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    'Pide eliminarla'
                    '${guia.motivoEliminacion.trim().isEmpty ? '' : ': ${guia.motivoEliminacion.trim()}'}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: EstadoGuia.rechazado.color,
                    ),
                  ),
                ),
              if (guia.estado == EstadoGuia.rechazado &&
                  guia.motivoRechazo.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    'Motivo: ${guia.motivoRechazo}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: EstadoGuia.rechazado.color,
                    ),
                  ),
                ),
              if (guia.estado.esFinal && guia.tieneObservacionEntrega)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    'Con observación: ${guia.observacionEntrega}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF8A4F00),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Mapa con la última ubicación de cada guía (o donde se cerró) y el
/// perímetro de las sucursales. Con [recorrido] (las guías de un solo
/// transportista) une esos puntos en orden de hora, numera sus paradas (ver
/// [paradasDe]) y marca en verde la última posición.
class MapaGuias extends StatelessWidget {
  const MapaGuias({
    super.key,
    required this.guias,
    this.recorrido = false,
    this.esquinas = true,
  });

  final List<Guia> guias;
  final bool recorrido;

  /// Redondeadas; de lado a lado de la pantalla, no.
  final bool esquinas;

  static LatLng? _punto(Guia g) {
    if (g.tieneUbicacionCierre) return LatLng(g.cierreLat!, g.cierreLng!);
    if (g.ultimaLat != null && g.ultimaLng != null) {
      return LatLng(g.ultimaLat!, g.ultimaLng!);
    }
    return null;
  }

  /// Dónde se recogió una guía ya entregada (ver [puntoDeCarga]).
  static LatLng? _recojo(Guia g, AppState app) =>
      puntoDeCarga(g, app.sucursalPorNombre(g.origen));

  /// Por dónde pasó el transportista, del punto más antiguo al último:
  /// dónde recogió cada guía y dónde la entregó.
  static List<LatLng> _camino(AppState app, List<Guia> guias) {
    final eventos = <(DateTime, LatLng)>[
      for (final g in guias) ...[
        if (_recojo(g, app) case final p?) (g.fechaCreacion, p),
        if (_punto(g) case final p?)
          (g.tieneUbicacionCierre ? cuandoCerro(g) : g.fechaActualizacion, p),
      ],
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    final camino = <LatLng>[];
    for (final (_, p) in eventos) {
      if (camino.isEmpty || camino.last != p) camino.add(p);
    }
    return camino;
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final sucursales = app.sucursales;
    final conAgencias = !recorrido && app.agencias.isNotEmpty;
    final conPunto = [
      for (final g in guias)
        if (_punto(g) case final p?) (g, p),
    ];
    final recojos = [
      for (final g in guias)
        if (_recojo(g, app) case final p?) (g, p),
    ];
    final puntos = [
      for (final (_, p) in conPunto) p,
      for (final (_, p) in recojos) p,
    ];
    // Varias guías recogidas o entregadas en el mismo sitio van en un solo
    // marcador con su número (si no, quedan una encima de otra y no se ven).
    final lugares = _agrupar([
      for (final (g, p) in recojos) (g, p, _Que.recogida),
      for (final (g, p) in conPunto)
        if (!g.tieneUbicacionCierre)
          (g, p, _Que.abierta)
        else if (!recorrido)
          (g, p, _Que.entrega),
    ]);
    final camino = recorrido ? _camino(app, guias) : const <LatLng>[];

    // En la vista general, cada transportista en su última posición
    // conocida: el punto de su guía con el movimiento más reciente.
    final unidades = <String, (Guia, LatLng)>{};
    if (!recorrido) {
      for (final (g, p) in conPunto) {
        final nombre = g.transportista.trim();
        if (nombre.isEmpty) continue;
        final actual = unidades[nombre];
        if (actual == null ||
            g.fechaActualizacion.isAfter(actual.$1.fechaActualizacion)) {
          unidades[nombre] = (g, p);
        }
      }
    }

    final opciones = puntos.length >= 2
        ? MapOptions(
            initialCameraFit: CameraFit.coordinates(
              coordinates: puntos,
              // Arriba más aire: la etiqueta de la unidad (nombre y hora)
              // va sobre su punto y no debe cortarse en el borde.
              // En el recorrido, arriba va el selector de fechas y abajo
              // la leyenda.
              padding: recorrido
                  ? const EdgeInsets.fromLTRB(36, 86, 36, 62)
                  : const EdgeInsets.fromLTRB(56, 100, 56, 84),
              maxZoom: 15,
            ),
            backgroundColor: fondoMapa,
          )
        : MapOptions(
            initialCenter: puntos.isEmpty
                ? const LatLng(-12.0464, -77.0428)
                : puntos.first,
            initialZoom: puntos.isEmpty ? 11 : 14,
            backgroundColor: fondoMapa,
          );

    return ClipRRect(
      borderRadius: BorderRadius.circular(esquinas ? Ipesa.radio : 0),
      child: Stack(
        children: [
          FlutterMap(
            key: ValueKey((puntos.length, recorrido)),
            options: opciones,
            children: [
              ...capasBaseMapa(gris: true),
              for (final s in sucursales) capaPerimetro(s),
              if (!recorrido) const CapaAgencias(),
              if (camino.length >= 2)
                PolylineLayer(
                  polylines: [
                    Polyline(
                      points: camino,
                      strokeWidth: 3.5,
                      color: Ipesa.verde,
                    ),
                  ],
                ),
              MarkerLayer(
                markers: [
                  if (recorrido)
                    ..._marcadoresRuta(
                      context,
                      guias,
                      lugares,
                      camino.lastOrNull,
                    )
                  else
                    ..._marcadoresGenerales(context, lugares, unidades),
                ],
              ),
              atribucionMapa,
              if (!recorrido) const BotonAgencias(),
            ],
          ),
          Positioned(
            left: 12,
            // Que no tape los créditos del mapa.
            right: 84,
            bottom: 12,
            child: Align(
              alignment: Alignment.bottomLeft,
              child: _LeyendaMapa([
                if (!recorrido) ...const [
                  (_Circulo(claro: true, tamano: 14), 'En ruta'),
                  (_Circulo(tamano: 14), 'Entregado'),
                ],
                if (recojos.isNotEmpty || (recorrido && lugares.isNotEmpty))
                  const (_PuntoAlmacen(tamano: 16), 'Recogida'),
                (
                  const CircleAvatar(radius: 6, backgroundColor: Ipesa.verde),
                  recorrido ? 'Última posición' : 'Unidad (última posición)',
                ),
                if (conAgencias) const (PuntoAgencia(), 'Agencia'),
              ]),
            ),
          ),
        ],
      ),
    );
  }
}

/// Qué pasó con una guía en un punto del mapa.
enum _Que { recogida, abierta, entrega }

/// Un sitio del mapa (unos 40 m) con lo que pasó ahí: guías recogidas,
/// guías aún abiertas en ese punto y guías entregadas.
class _Lugar {
  _Lugar(this.punto);

  final LatLng punto;
  final recogidas = <Guia>[];
  final abiertas = <Guia>[];
  final entregadas = <Guia>[];

  /// Las que salieron de aquí (recogidas, entregadas después o no).
  List<Guia> get salieron => [...recogidas, ...abiertas];

  List<Guia> get todas => [...salieron, ...entregadas];

  /// Cuántas guías distintas hay en el sitio.
  int get cantidad => {for (final g in todas) g.clave}.length;
}

bool _juntos(LatLng a, LatLng b) =>
    mismoSitio(a.latitude, a.longitude, b.latitude, b.longitude);

List<_Lugar> _agrupar(List<(Guia, LatLng, _Que)> eventos) {
  final lugares = <_Lugar>[];
  for (final (g, p, que) in eventos) {
    var lugar = lugares.cast<_Lugar?>().firstWhere(
      (l) => _juntos(l!.punto, p),
      orElse: () => null,
    );
    if (lugar == null) {
      lugar = _Lugar(p);
      lugares.add(lugar);
    }
    switch (que) {
      case _Que.recogida:
        lugar.recogidas.add(g);
      case _Que.abierta:
        lugar.abiertas.add(g);
      case _Que.entrega:
        lugar.entregadas.add(g);
    }
  }
  return lugares;
}

String _hora(DateTime f) => DateFormat('HH:mm').format(f.toLocal());

/// "08:37" o "08:37–08:39": de la primera a la última.
String _horas(Iterable<DateTime> fechas) {
  final lista = fechas.toList()..sort();
  if (lista.isEmpty) return '';
  final desde = _hora(lista.first), hasta = _hora(lista.last);
  return desde == hasta ? desde : '$desde–$hasta';
}

/// Lo que dice la etiqueta del sitio: "Recogió 6 · 08:37–08:39",
/// "Entregó 2 · 10:37".
List<String> _resumenLugar(_Lugar l) => [
  if (l.salieron.isNotEmpty)
    'Recogió ${l.salieron.length} · '
        '${_horas(l.salieron.map((g) => g.fechaCreacion))}',
  if (l.entregadas.isNotEmpty)
    'Entregó ${l.entregadas.length} · '
        '${_horas(l.entregadas.map(cuandoCerro))}',
];

/// Qué pasó en el sitio y con qué guías, al pasar el mouse.
String _mensajeLugar(_Lugar l) => [
  ..._resumenLugar(l),
  for (final g in l.todas.take(8)) '${g.numeroGuia} · ${g.destinatario}',
  if (l.todas.length > 8) '… y ${l.todas.length - 8} más',
].join('\n');

void _abrirLugar(BuildContext context, _Lugar l) => l.cantidad == 1
    ? abrirGuiaAdmin(context, l.todas.first)
    : _verLugar(context, l);

/// La última posición conocida, si es en una de sus paradas.
Parada? ultimaParada(
  BuildContext context,
  List<Guia> guias,
  List<Parada> paradas,
) {
  final fin = MapaGuias._camino(context.read<AppState>(), guias).lastOrNull;
  if (fin == null) return null;
  return paradas
      .where((p) => p.numero != null && _juntos(LatLng(p.lat, p.lng), fin))
      .firstOrNull;
}

/// El recorrido de un transportista: cada parada con su número y, donde
/// solo recogió, un almacén. La última posición, en verde y encima.
List<Marker> _marcadoresRuta(
  BuildContext context,
  List<Guia> guias,
  List<_Lugar> recojos,
  LatLng? fin,
) {
  final libres = [...recojos];
  final sitios = <(LatLng, _Lugar, int?)>[];
  for (final p in paradasDe(guias)) {
    if (p.numero == null) continue;
    final punto = LatLng(p.lat, p.lng);
    final lugar = _Lugar(punto)..entregadas.addAll(p.guias);
    // Si ahí también recogió, va en el mismo punto.
    for (final r in recojos.where((r) => _juntos(r.punto, punto))) {
      if (!libres.remove(r)) continue;
      lugar.recogidas.addAll(r.recogidas);
      lugar.abiertas.addAll(r.abiertas);
    }
    sitios.add((punto, lugar, p.numero));
  }
  sitios.insertAll(0, [for (final r in libres) (r.punto, r, null)]);
  bool esUltimo(LatLng p) => fin != null && _juntos(p, fin);
  Marker marcador((LatLng, _Lugar, int?) sitio) {
    final (punto, lugar, numero) = sitio;
    final ultimo = esUltimo(punto);
    return Marker(
      point: punto,
      width: 40,
      height: 40,
      child: Tooltip(
        message: [
          if (ultimo) 'Última posición',
          if (numero != null) 'Parada $numero',
          _mensajeLugar(lugar),
        ].join('\n'),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _abrirLugar(context, lugar),
          child: Center(
            child: numero == null
                ? _PuntoAlmacen(ultimo: ultimo)
                : NumeroParada(numero: numero, ultima: ultimo, enMapa: true),
          ),
        ),
      ),
    );
  }

  return [
    for (final s in sitios)
      if (!esUltimo(s.$1)) marcador(s),
    for (final s in sitios)
      if (esUltimo(s.$1)) marcador(s),
  ];
}

/// Dónde recogió, en el mapa del recorrido.
class _PuntoAlmacen extends StatelessWidget {
  const _PuntoAlmacen({this.ultimo = false, this.tamano = 28});

  final bool ultimo;
  final double tamano;

  @override
  Widget build(BuildContext context) => Container(
    width: tamano,
    height: tamano,
    decoration: BoxDecoration(
      color: ultimo ? Ipesa.verde : Colors.white,
      borderRadius: BorderRadius.circular(Ipesa.radio),
      border: Border.all(color: Ipesa.negro, width: tamano > 20 ? 2 : 0),
    ),
    child: Icon(Icons.warehouse_rounded, size: tamano * .6, color: Ipesa.negro),
  );
}

/// Qué es cada marca, sin tapar el mapa.
class _LeyendaMapa extends StatelessWidget {
  const _LeyendaMapa(this.marcas);

  final List<(Widget, String)> marcas;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: Ipesa.negro.withValues(alpha: .85),
      borderRadius: BorderRadius.circular(Ipesa.radio),
    ),
    child: Wrap(
      spacing: 14,
      runSpacing: 4,
      children: [
        for (final (marca, texto) in marcas)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              marca,
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  texto,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12.5, color: Colors.white),
                ),
              ),
            ],
          ),
      ],
    ),
  );
}

/// Un punto del mapa general: negro donde entregó y blanco si la guía sigue
/// en ruta, con cuántas guías hay si son varias. Chico, para que no compita
/// con las unidades ni con las agencias.
class _Circulo extends StatelessWidget {
  const _Circulo({this.claro = false, this.cantidad = 1, this.tamano = 20});

  final bool claro;
  final int cantidad;
  final double tamano;

  @override
  Widget build(BuildContext context) {
    final color = claro ? Ipesa.negro : Colors.white;
    return Container(
      width: tamano,
      height: tamano,
      padding: const EdgeInsets.all(1),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: claro ? Colors.white : Ipesa.negro,
        shape: BoxShape.circle,
        border: Border.all(color: color, width: 1.5),
      ),
      child: tamano < 20
          ? null
          : cantidad > 1
          ? FittedBox(
              fit: BoxFit.scaleDown,
              child: Text('$cantidad', style: Ipesa.titulo(10.5, color: color)),
            )
          : Icon(
              claro ? Icons.inventory_2_rounded : Icons.check_rounded,
              size: 12,
              color: color,
            ),
    );
  }
}

/// El mapa general: cada sitio con cuántas guías tiene y, encima, dónde
/// está cada transportista. Los que están en el mismo sitio van juntos.
List<Marker> _marcadoresGenerales(
  BuildContext context,
  List<_Lugar> lugares,
  Map<String, (Guia, LatLng)> unidades,
) {
  final porLugar = {
    for (final l in lugares)
      l: [
        for (final MapEntry(key: nombre, value: (g, p)) in unidades.entries)
          if (_juntos(l.punto, p)) (nombre, g),
      ],
  };
  return [
    for (final MapEntry(key: l, value: aqui) in porLugar.entries)
      if (aqui.isEmpty) _marcadorLugar(context, l),
    for (final MapEntry(key: l, value: aqui) in porLugar.entries)
      if (aqui.isNotEmpty) _marcadorUnidades(context, l, aqui),
  ];
}

/// Un número pequeño en la esquina de una marca.
Widget _conCantidad(Widget marca, int cantidad) => cantidad < 2
    ? marca
    : Stack(
        clipBehavior: Clip.none,
        children: [
          marca,
          Positioned(
            top: -9,
            right: -11,
            child: Container(
              constraints: const BoxConstraints(minWidth: 18),
              padding: const EdgeInsets.symmetric(horizontal: 4),
              height: 18,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: Ipesa.negro,
                borderRadius: BorderRadius.circular(Ipesa.radio),
                border: Border.all(color: Colors.white, width: 1.5),
              ),
              child: Text(
                '$cantidad',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                  height: 1,
                ),
              ),
            ),
          ),
        ],
      );

Marker _marcadorLugar(BuildContext context, _Lugar l) => Marker(
  point: l.punto,
  width: 40,
  height: 40,
  child: Tooltip(
    message: _mensajeLugar(l),
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _abrirLugar(context, l),
      child: Center(
        child: l.entregadas.isNotEmpty
            ? _Circulo(cantidad: l.cantidad)
            : l.abiertas.isNotEmpty
            ? _Circulo(claro: true, cantidad: l.cantidad)
            : _conCantidad(const _PuntoAlmacen(), l.cantidad),
      ),
    ),
  ),
);

/// Los transportistas cuya última posición es [l]: sus nombres arriba y el
/// camión justo sobre el punto. Tocarlo abre lo que hay en ese sitio.
Marker _marcadorUnidades(
  BuildContext context,
  _Lugar l,
  List<(String, Guia)> unidades,
) {
  const alto = 120.0, camion = 32.0;
  return Marker(
    point: l.punto,
    width: 170,
    height: alto,
    // El centro del camión, en el punto.
    alignment: const Alignment(0, camion / alto - 1),
    child: _Unidad(
      unidades: unidades,
      cantidad: l.cantidad,
      mensaje: [
        for (final (nombre, g) in unidades)
          '$nombre · última posición ${haceCuanto(g.fechaActualizacion)} · '
              '${g.numeroGuia}',
        _mensajeLugar(l),
      ].join('\n'),
      alTocar: () => _abrirLugar(context, l),
    ),
  );
}

/// Las guías de un sitio del mapa: qué pasó con cada una y a qué hora.
/// Tocar una la abre.
void _verLugar(BuildContext context, _Lugar l) {
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (hoja) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              _resumenLugar(l).join('   ·   '),
              style: Theme.of(hoja).textTheme.titleSmall,
            ),
          ),
          for (final (g, que, cuando) in [
            for (final g in l.salieron) (g, 'Recogida', g.fechaCreacion),
            for (final g in l.entregadas) (g, 'Entregada', cuandoCerro(g)),
          ])
            ListTile(
              dense: true,
              leading: Icon(
                que == 'Entregada'
                    ? Icons.check_circle_rounded
                    : Icons.inventory_2_rounded,
                color: Ipesa.negro,
              ),
              title: Text('${g.numeroGuia} · ${g.destinatario}'),
              subtitle: Text('$que ${_hora(cuando)} · ${g.estado.etiqueta}'),
              onTap: () {
                Navigator.of(hoja).pop();
                abrirGuiaAdmin(context, g);
              },
            ),
        ],
      ),
    ),
  );
}

/// Uno o más transportistas en el mapa: sus nombres arriba y el camión en
/// verde sobre su última posición. Solo se toca lo que se ve: el resto del
/// recuadro deja pasar el toque a lo que haya debajo.
class _Unidad extends StatelessWidget {
  const _Unidad({
    required this.unidades,
    required this.cantidad,
    required this.mensaje,
    required this.alTocar,
  });

  /// Cada transportista con la guía de su último movimiento.
  final List<(String, Guia)> unidades;

  /// Cuántas guías hay en ese sitio.
  final int cantidad;

  final String mensaje;
  final VoidCallback alTocar;

  Widget _tocable(Widget child, {bool repetido = false}) => Tooltip(
    message: mensaje,
    excludeFromSemantics: repetido,
    child: GestureDetector(
      onTap: alTocar,
      excludeFromSemantics: repetido,
      child: child,
    ),
  );

  static final _formato = DateFormat('dd/MM/yyyy HH:mm');

  static const _gris = TextStyle(
    fontSize: 11,
    fontWeight: FontWeight.w600,
    color: Ipesa.textoSuave,
  );

  @override
  Widget build(BuildContext context) {
    // Hasta tres líneas: si son más de tres, dos nombres y cuántos faltan.
    final visibles = unidades.length > 3 ? 2 : unidades.length;
    return Column(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        _tocable(
          repetido: true,
          Container(
            constraints: const BoxConstraints(maxWidth: 170),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(Ipesa.radio),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (nombre, _) in unidades.take(visibles))
                  Text(
                    nombre,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: Ipesa.negro,
                    ),
                  ),
                if (unidades.length > visibles)
                  Text('y ${unidades.length - visibles} más', style: _gris),
                if (unidades.length == 1)
                  Text(
                    _formato.format(
                      unidades.single.$2.fechaActualizacion.toLocal(),
                    ),
                    maxLines: 1,
                    style: _gris,
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 11),
        _tocable(
          _conCantidad(
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: Ipesa.verde,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 2),
              ),
              child: const Icon(
                Icons.local_shipping_rounded,
                size: 17,
                color: Ipesa.negro,
              ),
            ),
            cantidad,
          ),
        ),
      ],
    );
  }
}

class _PestanaDashboard extends StatelessWidget {
  const _PestanaDashboard();

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    return _conCarga(context, appState, const PestanaDashboard());
  }
}

class _PestanaSucursales extends StatelessWidget {
  const _PestanaSucursales();

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final sucursales = appState.sucursales;
    // Las sucursales las crea y cambia solo el administrador.
    final puedeEditar = !appState.esSubAdministrador;

    if (sucursales.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            puedeEditar
                ? 'Aún no hay sucursales. Crea una con "Nueva sucursal" y '
                      'marca su perímetro en el mapa: los traslados entre '
                      'sucursales solo pueden registrar su llegada dentro de '
                      'ese perímetro.'
                : 'Aún no hay sucursales. Las crea el administrador.',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Ipesa.textoSuave),
          ),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 96),
      itemCount: sucursales.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, i) {
        final s = sucursales[i];
        return Material(
          color: Colors.white,
          borderRadius: BorderRadius.circular(Ipesa.radio),
          child: ListTile(
            leading: Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: Ipesa.verdeClaro,
                borderRadius: BorderRadius.circular(Ipesa.radio),
              ),
              child: const Icon(Icons.storefront, color: Ipesa.negro),
            ),
            title: Text(s.nombre, style: Ipesa.titulo(16)),
            subtitle: Text('Perímetro de ${s.radioM.round()} m'),
            trailing: puedeEditar
                ? const Icon(Icons.chevron_right, color: Ipesa.textoSuave)
                : null,
            onTap: puedeEditar
                ? () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => SucursalEditScreen(sucursal: s),
                    ),
                  )
                : null,
          ),
        );
      },
    );
  }
}

/// El comprobante de agencia de la guía: primero el N° y el monto (lo que
/// se busca), debajo la agencia y su RUC.
class _LineasComprobante extends StatelessWidget {
  const _LineasComprobante({required this.guia});

  final Guia guia;

  @override
  Widget build(BuildContext context) {
    final principal = [
      if (guia.agenciaComprobante.isNotEmpty) 'N° ${guia.agenciaComprobante}',
      if (guia.agenciaMonto case final m?) 'S/ ${m.toStringAsFixed(2)}',
      if (guia.agenciaPaga.isNotEmpty) 'Paga: ${guia.agenciaPaga}',
    ];
    final agencia = [
      if (guia.agenciaRazonSocial.isNotEmpty) guia.agenciaRazonSocial,
      if (guia.agenciaRuc.isNotEmpty) 'RUC ${guia.agenciaRuc}',
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (principal.isNotEmpty)
          Text(
            principal.join(' · '),
            style: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: Ipesa.texto,
            ),
          ),
        if (agencia.isNotEmpty)
          Text(
            agencia.join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: Ipesa.etiqueta,
            ),
          ),
      ],
    );
  }
}

/// Google Drive no responde: sin fotos, los transportistas no pueden
/// cerrar entregas. Se queda arriba hasta que Drive vuelva a responder.
class _AvisoDrive extends StatelessWidget {
  const _AvisoDrive({required this.texto});

  final String texto;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: const Color(0xFFFDECEC),
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      child: Row(
        children: [
          const Icon(Icons.cloud_off_rounded, color: Color(0xFFB42318)),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              texto,
              style: const TextStyle(color: Color(0xFF7A1C14), height: 1.3),
            ),
          ),
        ],
      ),
    );
  }
}
