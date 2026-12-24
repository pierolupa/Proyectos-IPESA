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
    var (:guias, :despachos) = filtros
        .conGrupo(null)
        .buscar(appState.todasLasGuias, appState.despachos);
    final total = guias.length + despachos.length;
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
        despachos = const [];
      case _Recepcion.sinRecepcionar:
        guias = guias.where((g) => !g.recepcionada).toList();
    }
    final ver = recibidas.isEmpty ? _Recepcion.todas : _ver;
    final ancho = MediaQuery.sizeOf(context).width;
    final n = guias.length + despachos.length;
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
                    despachos: despachos,
                    total: n,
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

void _abrirDespacho(BuildContext context, Despacho d) =>
    abrirDespachoRastreo(context, d);

void _abrirGuia(BuildContext context, Guia guia) =>
    abrirGuiaRastreo(context, guia);

final _hora = DateFormat('HH:mm');
final _dia = DateFormat('dd/MM');
final _diaHora = DateFormat('dd/MM HH:mm');
const _dias = ['Lun', 'Mar', 'Mié', 'Jue', 'Vie', 'Sáb', 'Dom'];

/// Un resultado de la línea de tiempo: una guía de la app o un despacho de
/// una hoja de despachos, con lo que se muestra de cada uno.
class _Evento {
  _Evento.guia(BuildContext context, Guia g, List<Despacho> salidas)
    : fecha = g.fechaCreacion.toLocal(),
      numero = g.numeroGuia,
      cliente = g.destinatario,
      estado = g.soloRecepcion
          ? 'Recepcionada'
          : g.enCustodia
          ? 'En custodia'
          : entregadaEnAgencia(context, g)
          ? 'Entregado en agencia'
          : g.estado.etiqueta,
      pasos = [
        // Si nadie la escaneó en la app, el despacho ya es el detalle.
        for (final d in g.soloRecepcion ? salidas.skip(1) : salidas)
          if (d != trasladoDe(g, salidas))
            (Icons.local_shipping_outlined, _despacho(d)),
        if (g.recepcionFecha case final f?)
          (
            Icons.move_to_inbox_outlined,
            'Recepcionada en ${g.recepcionPor} · '
                '${_diaHora.format(f.toLocal())}',
          ),
      ],
      detalle = g.soloRecepcion && salidas.isNotEmpty
          ? _salida(salidas.first)
          : switch (trasladoDe(g, salidas)) {
              final d? => _salida(d),
              null => _detalleGuia(context, g),
            },
      numeros = _numeros(g.numeroPedido, g.numeroEntrega),
      abrir = ((c) => _abrirGuia(c, g));

  _Evento.despacho(Despacho d)
    : fecha = d.fecha.toLocal(),
      numero = d.numeroGuia,
      cliente = d.cliente,
      estado = d.esTraslado
          ? EstadoGuia.despachado.etiqueta
          : d.esSantaClara
          ? d.hoja
          : 'Despachado',
      pasos = const [],
      detalle = _salida(d),
      numeros = _numeros(d.numeroPedido, d.numeroEntrega),
      abrir = ((c) => _abrirDespacho(c, d));

  final DateTime fecha;
  final String numero;
  final String cliente;
  final String estado;
  final String detalle;

  /// Lo que siguió, en orden: otros despachos y "Recepcionada en … · 22/12
  /// 10:05" (vacío si no la recibió un almacén).
  final List<(IconData, String)> pasos;

  /// "Pedido … · Entrega …" (lo que se tenga).
  final String numeros;
  final void Function(BuildContext) abrir;

  static String _numeros(String pedido, String entrega) => [
    if (pedido.isNotEmpty) 'Pedido $pedido',
    if (entrega.isNotEmpty) 'Entrega $entrega',
  ].join(' · ');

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

  static String _detalleGuia(BuildContext context, Guia g) {
    if (g.sinSalida) return 'No se escaneó al salir';
    final recojo = sucursalDeRecojo(context, g);
    final salida = [
      'Salió ${_hora.format(g.fechaCreacion.toLocal())}',
      if (recojo != null) 'de $recojo',
    ].join(' ');
    final String fin;
    if (g.estado.esFinal) {
      final lugar = lugarDeEntrega(context, g);
      final cuando = fechaDeCierre(g);
      fin = [
        'Entregada',
        if (cuando != null) _hora.format(cuando),
        if (lugar != null) lugar == 'Cliente' ? 'al cliente' : 'en $lugar',
      ].join(' ');
    } else if (g.estado == EstadoGuia.despachado) {
      fin = 'Con ${g.transporteCarga}';
    } else if (g.estado == EstadoGuia.rechazado) {
      fin = g.motivoRechazo.isEmpty
          ? 'No se entregó'
          : 'Rechazada: ${g.motivoRechazo}';
    } else if (g.enCustodia) {
      fin = 'En custodia de ${g.transportista}';
    } else {
      fin = g.transportista;
    }
    return [salida, if (fin.isNotEmpty) fin].join(' · ');
  }
}

class _Resultados extends StatelessWidget {
  const _Resultados({
    required this.guias,
    this.despachos = const [],
    required this.total,
    required this.cargando,
    required this.error,
    required this.ancha,
  });

  final List<Guia> guias;
  final List<Despacho> despachos;
  final int total;
  final bool cargando;
  final String? error;

  /// En la PC el día va a la izquierda; en el celular, arriba.
  final bool ancha;

  @override
  Widget build(BuildContext context) {
    if (cargando) return const Center(child: CircularProgressIndicator());
    if (error != null && total == 0) {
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
    if (guias.isEmpty && despachos.isEmpty) {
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

    // Los despachos de otras hojas que cada guía continúa.
    final app = context.read<AppState>();
    final salidas = unirDespachos(app.todasLasGuias, app.despachos).deGuia;
    // Por día de salida, del más reciente al más antiguo.
    final eventos = [
      for (final g in guias)
        _Evento.guia(context, g, salidas[g.clave] ?? const []),
      for (final d in despachos) _Evento.despacho(d),
    ]..sort((a, b) => b.fecha.compareTo(a.fecha));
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
        onTap: () => e.abrir(context),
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
