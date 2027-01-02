import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../models/despacho.dart';
import '../../models/estado_guia.dart';
import '../../models/filtros_rastreo.dart';
import '../../models/guia.dart';
import '../../models/linea_tiempo.dart';
import '../../state/app_state.dart';
import '../../theme.dart';
import '../../widgets/barra_ipesa.dart';
import '../../widgets/estado_badge.dart';
import '../../widgets/lugares_sucursal.dart';
import '../../widgets/volver_con_esc.dart';
import 'abrir_guia.dart';

final _fecha = DateFormat('dd/MM/yyyy');

/// Resultados de una búsqueda del comercial cuando coincide más de una
/// guía: cuántas son y qué se buscó en la portada negra, y las tarjetas por
/// día, cada una con su estado. Tocar una abre la guía. Se actualiza con la
/// pantalla de búsqueda de abajo.
class RastreoResultadosScreen extends StatefulWidget {
  const RastreoResultadosScreen({super.key, required this.filtros});

  final FiltrosRastreo filtros;

  @override
  State<RastreoResultadosScreen> createState() =>
      _RastreoResultadosScreenState();
}

/// Ver todas, las que un almacén ya recibió o las que todavía no.
enum _Recepcion { todas, recepcionadas, sinRecepcionar }

class _RastreoResultadosScreenState extends State<RastreoResultadosScreen> {
  _Recepcion _ver = _Recepcion.todas;

  FiltrosRastreo get filtros => widget.filtros;

  /// Qué se buscó, en palabras, para mostrarlo arriba de la lista.
  String get _resumen {
    final f = filtros;
    String rango() {
      if (DateUtils.isSameDay(f.desde, f.hasta)) {
        return DateUtils.isSameDay(f.desde, DateTime.now())
            ? 'hoy'
            : _fecha.format(f.desde!);
      }
      return '${_fecha.format(f.desde!)} – ${_fecha.format(f.hasta!)}';
    }

    return [
      if (f.numeroGuia.trim().isNotEmpty) 'Guía: ${f.numeroGuia.trim()}',
      if (f.cliente.trim().isNotEmpty) 'Cliente: ${f.cliente.trim()}',
      if (f.numeroPedido.trim().isNotEmpty) 'Pedido: ${f.numeroPedido.trim()}',
      if (f.numeroEntrega.trim().isNotEmpty)
        'Entrega: ${f.numeroEntrega.trim()}',
      if (f.tieneRango) 'Tareas de ${rango()}',
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    var guias = filtros
        .conGrupo(null)
        .buscar(
          appState.todasLasGuias,
          appState.despachos,
          llegoAlCliente: appState.llegoAlCliente,
        );
    final total = guias.length;
    final recibidas = guias.where((g) => g.recepcionada).toList();
    final cuentas = {
      _Recepcion.todas: total,
      _Recepcion.recepcionadas: recibidas.length,
      _Recepcion.sinRecepcionar: total - recibidas.length,
    };
    // Sin ninguna recepcionada no hay nada que filtrar.
    switch (recibidas.isEmpty ? _Recepcion.todas : _ver) {
      case _Recepcion.todas:
        break;
      case _Recepcion.recepcionadas:
        guias = recibidas;
      case _Recepcion.sinRecepcionar:
        guias = guias.where((g) => !g.recepcionada).toList();
    }
    final ver = recibidas.isEmpty ? _Recepcion.todas : _ver;
    final ancho = MediaQuery.sizeOf(context).width;
    final n = guias.length;
    final maximo = BoxConstraints(maxWidth: ancho >= 1000 ? 1200 : 560);

    return VolverConEsc(
      child: Scaffold(
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            BarraMarca(
              inicio: [
                BotonBarra(
                  ayuda: 'Nueva búsqueda',
                  icono: Icons.arrow_back,
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
              ],
            ),
            ColoredBox(
              color: Ipesa.negro,
              child: Center(
                child: ConstrainedBox(
                  constraints: maximo,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          n == 1 ? '1 guía' : '$n guías',
                          style: Ipesa.titulo(28, color: Colors.white),
                        ),
                        if (_resumen.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            _resumen,
                            style: const TextStyle(
                              fontSize: 14,
                              color: Ipesa.suaveSobreNegro,
                            ),
                          ),
                        ],
                        if (recibidas.isNotEmpty) ...[
                          const SizedBox(height: 14),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final (opcion, texto) in const [
                                (_Recepcion.todas, 'Todas'),
                                (_Recepcion.recepcionadas, 'Recepcionadas'),
                                (_Recepcion.sinRecepcionar, 'Sin recepcionar'),
                              ])
                                _Opcion(
                                  texto: '$texto ${cuentas[opcion]}',
                                  elegida: ver == opcion,
                                  onTap: () => setState(() => _ver = opcion),
                                ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: maximo,
                  child: _Resultados(
                    guias: guias,
                    cargando:
                        appState.cargando && appState.todasLasGuias.isEmpty,
                    error: appState.error,
                    ancha: ancho >= 700,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Un filtro de la lista, sobre la portada negra.
class _Opcion extends StatelessWidget {
  const _Opcion({
    required this.texto,
    required this.elegida,
    required this.onTap,
  });

  final String texto;
  final bool elegida;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: elegida,
    child: Material(
      color: elegida ? Ipesa.verde : Colors.white,
      borderRadius: BorderRadius.circular(Ipesa.radio),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(Ipesa.radio),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
          child: Text(
            texto,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: Ipesa.negro,
            ),
          ),
        ),
      ),
    ),
  );
}

final _hora = DateFormat('HH:mm');
final _dia = DateFormat('dd/MM');
final _diaHora = DateFormat('dd/MM HH:mm');
const _dias = ['Lun', 'Mar', 'Mié', 'Jue', 'Vie', 'Sáb', 'Dom'];

/// Un resultado de la lista: la guía una sola vez, con su estado de ahora y
/// lo que se muestra de sus viajes.
class _Evento {
  factory _Evento(BuildContext context, GuiaEncontrada e) {
    final base = e.guia != null
        ? _Evento._deGuia(context, e)
        : _Evento._deDespacho(e);
    return e.varias ? base._conViajes(context) : base;
  }

  _Evento._({
    required this.encontrada,
    required this.cliente,
    required this.estado,
    required this.detalle,
    required this.numeros,
    this.pasos = const [],
  });

  factory _Evento._deGuia(BuildContext context, GuiaEncontrada e) {
    final g = e.guia!;
    final salidas = e.salidasDe(g);
    return _Evento._(
      encontrada: e,
      cliente: g.destinatario,
      estado: g.soloRecepcion
          ? 'Recepcionada'
          : g.enCustodia
          ? 'En custodia'
          : entregadaEnAgencia(context, g)
          ? 'Entregado en agencia'
          : g.estado.etiqueta,
      pasos: [
        for (final (_, icono, texto) in _pasosDe(g, salidas)) (icono, texto),
      ],
      detalle: g.soloRecepcion && salidas.isNotEmpty
          ? _salida(salidas.first)
          : switch (trasladoDe(g, salidas)) {
              final d? => _salida(d),
              null => _unir([
                _salioGuia(context, g, _soloHora),
                _finGuia(context, g, _soloHora),
              ]),
            },
      numeros: _numeros(g.numeroPedido, g.numeroEntrega),
    );
  }

  factory _Evento._deDespacho(GuiaEncontrada e) {
    final d = e.despacho!;
    return _Evento._(
      encontrada: e,
      cliente: d.cliente,
      estado: d.esTraslado
          ? EstadoGuia.despachado.etiqueta
          : d.esSantaClara
          ? d.hoja
          : 'Despachado',
      detalle: _salida(d),
      numeros: _numeros(d.numeroPedido, d.numeroEntrega),
    );
  }

  /// Varios viajes: de dónde salió la primera vez y cómo terminó el último.
  /// Lo de en medio está en su línea de tiempo.
  _Evento _conViajes(BuildContext context) {
    final e = encontrada;
    // La hora sola si fue el día con el que sale en la lista.
    String cuando(DateTime f) =>
        (DateUtils.isSameDay(f, fecha) ? _hora : _diaHora).format(f);
    String salio(Despacho d) =>
        'Salió ${d.tieneHora ? cuando(d.fecha.toLocal()) : _dia.format(d.fecha.toLocal())} '
        'de ${d.almacen}';

    final primera = e.tareas.firstOrNull;
    // El despacho con el que empezó, si fue antes que cualquier tarea.
    final apertura = switch (e.sueltos.firstOrNull) {
      final d?
          when primera == null || d.fecha.isBefore(primera.fechaCreacion) =>
        d,
      _ => null,
    };
    final String inicio;
    if (primera == null || apertura != null) {
      inicio = salio(apertura!);
    } else {
      final salidas = e.salidasDe(primera);
      final d = primera.soloRecepcion
          ? salidas.firstOrNull
          : trasladoDe(primera, salidas);
      inicio = d != null ? salio(d) : _salioGuia(context, primera, cuando);
    }
    final fin = switch (e.guia) {
      final g? when g.soloRecepcion => '',
      final g? => _finGuia(context, g, cuando),
      // El último despacho ya sale abajo, con su hora y su transporte.
      null => '',
    };
    final pasos = [
      for (final g in e.tareas) ..._pasosDe(g, e.salidasDe(g)),
      for (final d in e.sueltos)
        if (d != apertura)
          (d.fecha, Icons.local_shipping_outlined, _despacho(d)),
    ]..sort((a, b) => a.$1.compareTo(b.$1));

    // Lo que el último viaje no trae, del más reciente que lo tenga.
    String dato(String Function(Guia) deTarea, String Function(Despacho) de) =>
        [
          if (e.guia case final g?) deTarea(g),
          if (e.despacho case final d?) de(d),
          ...e.tareas.reversed.map(deTarea),
          ...e.sueltos.reversed.map(de),
        ].firstWhere((v) => v.isNotEmpty, orElse: () => '');
    return _Evento._(
      encontrada: e,
      cliente: dato((g) => g.destinatario, (d) => d.cliente),
      estado: estado,
      detalle: _unir([inicio, fin]),
      pasos: [for (final (_, icono, texto) in pasos) (icono, texto)],
      numeros: _unir([
        if (e.viajes > 1) '${e.viajes} viajes',
        _numeros(
          dato((g) => g.numeroPedido, (d) => d.numeroPedido),
          dato((g) => g.numeroEntrega, (d) => d.numeroEntrega),
        ),
      ]),
    );
  }

  final GuiaEncontrada encontrada;
  final String cliente;
  final String estado;
  final String detalle;

  /// Lo que siguió, en orden: otros despachos y "Recepcionada en … · 22/12
  /// 10:05" (vacío si no la recibió un almacén).
  final List<(IconData, String)> pasos;

  /// "Pedido … · Entrega …" (lo que se tenga).
  final String numeros;

  DateTime get fecha => encontrada.fecha.toLocal();
  String get numero =>
      encontrada.guia?.numeroGuia ?? encontrada.despacho!.numeroGuia;

  static String _soloHora(DateTime f) => _hora.format(f);

  static String _unir(List<String> partes) =>
      partes.where((p) => p.isNotEmpty).join(' · ');

  static String _numeros(String pedido, String entrega) => _unir([
    if (pedido.isNotEmpty) 'Pedido $pedido',
    if (entrega.isNotEmpty) 'Entrega $entrega',
  ]);

  static Iterable<(DateTime, IconData, String)> _pasosDe(
    Guia g,
    List<Despacho> salidas,
  ) sync* {
    // Si nadie la escaneó en la app, el despacho ya es el detalle.
    for (final d in g.soloRecepcion ? salidas.skip(1) : salidas) {
      if (d != trasladoDe(g, salidas)) {
        yield (d.fecha, Icons.local_shipping_outlined, _despacho(d));
      }
    }
    if (g.recepcionFecha case final f?) {
      yield (
        f,
        Icons.move_to_inbox_outlined,
        'Recepcionada en ${g.recepcionPor} · ${_diaHora.format(f.toLocal())}',
      );
    }
  }

  static String _salida(Despacho d) => [
    d.tieneHora
        ? 'Salió ${_hora.format(d.fecha.toLocal())} de ${d.almacen}'
        : 'Salió de ${d.almacen}',
    if (d.transporte.isNotEmpty)
      d.esTraslado ? 'Con ${d.transporte}' : 'Entregada a ${d.transporte}',
    if (d.medidas.isNotEmpty) d.medidas,
    if (d.sucursal.isNotEmpty) d.sucursal,
  ].join(' · ');

  static String _despacho(Despacho d) => [
    'Despachada de ${d.almacen}',
    (d.tieneHora ? _diaHora : _dia).format(d.fecha.toLocal()),
    if (d.transporte.isNotEmpty) d.transporte,
    if (d.medidas.isNotEmpty) d.medidas,
  ].join(' · ');

  static String _salioGuia(
    BuildContext context,
    Guia g,
    String Function(DateTime) cuando,
  ) {
    if (g.sinSalida) return 'No se escaneó al salir';
    final recojo = sucursalDeRecojo(context, g);
    return [
      'Salió ${cuando(g.fechaCreacion.toLocal())}',
      if (recojo != null) 'de $recojo',
    ].join(' ');
  }

  static String _finGuia(
    BuildContext context,
    Guia g,
    String Function(DateTime) cuando,
  ) {
    if (g.sinSalida) return '';
    if (g.estado.esFinal) {
      final lugar = lugarDeEntrega(context, g);
      final cierre = fechaDeCierre(g);
      return [
        'Entregada',
        if (cierre != null) cuando(cierre),
        if (lugar != null) lugar == 'Cliente' ? 'al cliente' : 'en $lugar',
      ].join(' ');
    }
    if (g.estado == EstadoGuia.despachado) return 'Con ${g.transporteCarga}';
    if (g.estado == EstadoGuia.rechazado) {
      return g.motivoRechazo.isEmpty
          ? 'No se entregó'
          : 'Rechazada: ${g.motivoRechazo}';
    }
    if (g.enCustodia) return 'En custodia de ${g.transportista}';
    return g.transportista;
  }
}

class _Resultados extends StatelessWidget {
  const _Resultados({
    required this.guias,
    required this.cargando,
    required this.error,
    required this.ancha,
  });

  final List<GuiaEncontrada> guias;
  final bool cargando;
  final String? error;

  /// En la PC el día va a la izquierda; en el celular, arriba.
  final bool ancha;

  @override
  Widget build(BuildContext context) {
    if (cargando) return const Center(child: CircularProgressIndicator());
    if (error != null && guias.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'No se pudieron cargar las guías: $error',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Ipesa.texto),
          ),
        ),
      );
    }
    if (guias.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Ninguna guía coincide con los filtros.',
            style: TextStyle(color: Ipesa.textoSuave),
          ),
        ),
      );
    }

    // Por día de salida, del más reciente al más antiguo.
    final eventos = [for (final g in guias) _Evento(context, g)];
    final dias = <DateTime, List<_Evento>>{};
    for (final e in eventos) {
      dias.putIfAbsent(DateUtils.dateOnly(e.fecha), () => []).add(e);
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: [
        for (final MapEntry(key: dia, value: lista) in dias.entries)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: _Dia(
              dia: dia,
              eventos: lista,
              ancha: ancha,
              // Con un solo día, el total ya está en la portada.
              conTotal: dias.length > 1,
            ),
          ),
      ],
    );
  }
}

/// Un día de la línea de tiempo: la fecha con su total y sus guías.
class _Dia extends StatelessWidget {
  const _Dia({
    required this.dia,
    required this.eventos,
    required this.ancha,
    required this.conTotal,
  });

  final DateTime dia;
  final List<_Evento> eventos;
  final bool ancha;
  final bool conTotal;

  @override
  Widget build(BuildContext context) {
    final hoy = DateUtils.dateOnly(DateTime.now());
    final titulo = DateUtils.isSameDay(dia, hoy)
        ? 'Hoy ${DateFormat('dd/MM').format(dia)}'
        : '${_dias[dia.weekday - 1]} ${DateFormat('dd/MM').format(dia)}'
              '${dia.year != hoy.year ? '/${dia.year}' : ''}';
    final cabecera = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(titulo, style: Ipesa.titulo(16)),
        if (conTotal)
          Text(
            eventos.length == 1 ? '1 guía' : '${eventos.length} guías',
            style: const TextStyle(fontSize: 13, color: Ipesa.textoSuave),
          ),
      ],
    );
    // En la PC, de dos en dos: así entran el doble en la pantalla.
    final porFila = MediaQuery.sizeOf(context).width >= 1000 ? 2 : 1;
    final lista = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: porFila == 1 ? 8 : 12,
      children: [
        for (var i = 0; i < eventos.length; i += porFila)
          porFila == 1
              ? _FilaEvento(evento: eventos[i])
              : IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 12,
                    children: [
                      Expanded(child: _FilaEvento(evento: eventos[i])),
                      Expanded(
                        child: i + 1 < eventos.length
                            ? _FilaEvento(evento: eventos[i + 1])
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ),
                ),
      ],
    );
    if (ancha) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 128,
            child: Padding(
              padding: const EdgeInsets.only(top: 10),
              child: cabecera,
            ),
          ),
          Expanded(child: lista),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(padding: const EdgeInsets.only(bottom: 8), child: cabecera),
        lista,
      ],
    );
  }
}

/// Una guía de la lista: número y estado, cliente, y el detalle de salida,
/// recepción y entrega.
class _FilaEvento extends StatelessWidget {
  const _FilaEvento({required this.evento});

  final _Evento evento;

  @override
  Widget build(BuildContext context) {
    final e = evento;
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(Ipesa.radio),
      child: InkWell(
        borderRadius: BorderRadius.circular(Ipesa.radio),
        onTap: () => abrirEncontrada(context, e.encontrada),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Un estado largo ("En proceso de trasbordo") baja a la línea
              // siguiente en vez de apretar el número.
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 6,
                children: [
                  Text(e.numero, style: Ipesa.titulo(18)),
                  EtiquetaEstado(e.estado),
                ],
              ),
              if (e.cliente.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  e.cliente,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: Ipesa.texto,
                  ),
                ),
              ],
              const SizedBox(height: 3),
              Text(
                e.detalle,
                style: const TextStyle(fontSize: 13, color: Ipesa.textoSuave),
              ),
              for (final (icono, texto) in e.pasos)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Row(
                    children: [
                      Icon(icono, size: 15, color: Ipesa.negro),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          texto,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: Ipesa.texto,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              if (e.numeros.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Text(
                    e.numeros,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: Ipesa.etiqueta,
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
