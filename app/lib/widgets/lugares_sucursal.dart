import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/estado_guia.dart';
import '../models/guia.dart';
import '../models/tipo_entrega.dart';
import '../state/app_state.dart';
import '../theme.dart';

final _fechaHora = DateFormat('dd/MM/yyyy HH:mm');

/// Cuándo se cerró la guía (entregada o rechazada); null si sigue abierta.
DateTime? fechaDeCierre(Guia g) => g.estado.esCerrada
    ? (g.fechaCierre ?? g.fechaActualizacion).toLocal()
    : null;

/// "06/10/2026 10:15", la fecha y hora de cierre; '' si sigue abierta.
String textoFechaCierre(Guia g) {
  final f = fechaDeCierre(g);
  return f == null ? '' : _fechaHora.format(f);
}

/// El almacén que la despachó o, si no, la sucursal (de las marcadas en el
/// mapa) donde se recogió la guía.
String? sucursalDeRecojo(BuildContext context, Guia g) =>
    g.almacenQueDespacho ??
    context.read<AppState>().sucursalPorNombre(g.origen)?.nombre;

/// La sucursal donde se entregó la guía; null si no se entregó en una.
String? sucursalDeEntrega(BuildContext context, Guia g) => g.estado.esFinal
    ? context.read<AppState>().sucursalPorNombre(g.destino)?.nombre
    : null;

/// ¿Se entregó en una agencia de transporte? (Si fue en una sucursal
/// nuestra, no.)
bool entregadaEnAgencia(BuildContext context, Guia g) =>
    g.estado.esFinal &&
    g.tipoEntrega == TipoEntrega.agencia &&
    sucursalDeEntrega(context, g) == null;

/// Dónde se entregó la guía: la sucursal si fue en una de las nuestras;
/// si no, "Agencia" (con su nombre si se leyó el comprobante) o
/// "Cliente". null si todavía no se entregó.
String? lugarDeEntrega(BuildContext context, Guia g) {
  if (!g.estado.esFinal) return null;
  final sucursal = sucursalDeEntrega(context, g);
  if (sucursal != null) return sucursal;
  if (g.tipoEntrega == TipoEntrega.agencia) {
    final nombre = g.agenciaRazonSocial.trim();
    return nombre.isEmpty ? 'Agencia' : 'Agencia $nombre';
  }
  return 'Cliente';
}

/// Dónde se recogió y dónde se entregó la guía, solo cuando es una de
/// nuestras sucursales. Con [conCierre] agrega además la fecha y hora en
/// que se entregó o rechazó (en una sucursal o no).
class LugaresSucursal extends StatelessWidget {
  const LugaresSucursal({
    super.key,
    required this.guia,
    this.conCierre = false,
  });

  final Guia guia;
  final bool conCierre;

  @override
  Widget build(BuildContext context) {
    final recojo = sucursalDeRecojo(context, guia);
    final entrega = sucursalDeEntrega(context, guia);
    final fecha = conCierre ? textoFechaCierre(guia) : '';
    final rechazada = guia.estado == EstadoGuia.rechazado;

    final filas = <Widget>[
      if (recojo != null)
        _Fila(
          icono: Icons.warehouse_outlined,
          texto: 'Recogida en $recojo',
          color: Ipesa.negro,
        ),
      if (entrega != null)
        _Fila(
          icono: Icons.where_to_vote_outlined,
          texto: [
            'Entregada en $entrega',
            if (fecha.isNotEmpty) fecha,
          ].join(' · '),
          color: EstadoGuia.entregado.color,
        )
      else if (guia.estado == EstadoGuia.despachado)
        _Fila(
          icono: Icons.local_shipping_outlined,
          texto: [
            'Despachada con ${guia.transporteCarga}',
            if (fecha.isNotEmpty) fecha,
          ].join(' · '),
          color: Ipesa.negro,
        )
      else if (fecha.isNotEmpty)
        _Fila(
          icono: rechazada
              ? Icons.block_rounded
              : Icons.event_available_outlined,
          texto: rechazada
              ? 'Rechazada $fecha'
              : guia.tipoEntrega == TipoEntrega.agencia
              ? 'Entregada en agencia · $fecha'
              : 'Entregada al cliente · $fecha',
          color: guia.estado.color,
        ),
      if (guia.recepcionFecha case final f?)
        _Fila(
          icono: Icons.move_to_inbox_outlined,
          texto:
              'Recepcionada en ${guia.recepcionPor} · '
              '${_fechaHora.format(f.toLocal())}',
          color: colorRecepcion,
        ),
    ];
    if (filas.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 2,
        children: filas,
      ),
    );
  }
}

class _Fila extends StatelessWidget {
  const _Fila({required this.icono, required this.texto, required this.color});

  final IconData icono;
  final String texto;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(icono, size: 15, color: color),
        ),
        const SizedBox(width: 4),
        Expanded(
          child: Text(
            texto,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ),
      ],
    );
  }
}
