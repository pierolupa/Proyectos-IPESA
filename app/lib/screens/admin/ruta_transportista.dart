import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../models/estado_guia.dart';
import '../../models/guia.dart';
import '../../models/parada.dart';
import '../../theme.dart';
import '../../widgets/estado_badge.dart';
import '../../widgets/lugares_sucursal.dart';
import 'admin_dashboard_screen.dart';
import 'transportistas.dart';

/// El avance del transportista, en negro debajo de su mapa: cuántas
/// entregó del total y cómo van las demás.
class AvanceTransportista extends StatelessWidget {
  const AvanceTransportista({super.key, required this.resumen});

  final ResumenTransportista resumen;

  @override
  Widget build(BuildContext context) {
    final total = resumen.guias.length;
    final entregadas = resumen.cuantas(GrupoEstado.entregado);
    final parte = total == 0 ? 0.0 : entregadas / total;
    const suave = TextStyle(fontSize: 14, color: Ipesa.suaveSobreNegro);
    Widget cifra(GrupoEstado grupo, String texto) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${resumen.cuantas(grupo)}',
          style: Ipesa.titulo(20, color: Colors.white),
        ),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(texto, style: suave),
        ),
      ],
    );
    const raya = SizedBox(
      height: 40,
      child: VerticalDivider(width: 25, color: Color(0xFF3A403D)),
    );
    return Container(
      color: Ipesa.negro,
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '$entregadas de $total',
                    style: Ipesa.titulo(34, color: Colors.white),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Text(
                '${(parte * 100).round()} %',
                style: Ipesa.titulo(24, color: Ipesa.verde),
              ),
            ],
          ),
          Text(
            'guías entregadas · última actividad '
            '${haceCuanto(resumen.ultimaActividad!)}',
            style: suave,
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: LinearProgressIndicator(
              value: parte,
              minHeight: 8,
              color: Ipesa.verde,
              backgroundColor: const Color(0xFF3A403D),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(child: cifra(GrupoEstado.enRuta, 'En ruta')),
              raya,
              Expanded(child: cifra(GrupoEstado.trasbordo, 'Trasbordo')),
              raya,
              Expanded(child: cifra(GrupoEstado.rechazado, 'Rechazadas')),
            ],
          ),
        ],
      ),
    );
  }
}

/// El número de una parada, igual en el mapa y en la lista. En verde, la
/// última posición conocida.
class NumeroParada extends StatelessWidget {
  const NumeroParada({
    super.key,
    required this.numero,
    this.ultima = false,
    this.enMapa = false,
  });

  /// Null si se cerró sin ubicación.
  final int? numero;
  final bool ultima;
  final bool enMapa;

  @override
  Widget build(BuildContext context) {
    final color = ultima ? Ipesa.negro : Colors.white;
    return Container(
      width: 30,
      height: 30,
      alignment: Alignment.center,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: ultima ? Ipesa.verde : Ipesa.negro,
        shape: BoxShape.circle,
        border: enMapa ? Border.all(color: Colors.white, width: 2) : null,
      ),
      child: numero == null
          ? Icon(Icons.location_off_outlined, size: 16, color: color)
          : FittedBox(
              fit: BoxFit.scaleDown,
              child: Text('$numero', style: Ipesa.titulo(13, color: color)),
            ),
    );
  }
}

/// Una parada: a quién, a qué hora y cuántas guías. Tocarla abre su guía o,
/// si son varias, las despliega.
class TarjetaParada extends StatefulWidget {
  const TarjetaParada({
    super.key,
    required this.parada,
    required this.conFecha,
    this.ultima = false,
  });

  final Parada parada;

  /// Con varios días en la lista, la hora sola no basta.
  final bool conFecha;
  final bool ultima;

  @override
  State<TarjetaParada> createState() => _TarjetaParadaState();
}

class _TarjetaParadaState extends State<TarjetaParada> {
  var _abierta = false;

  String _hora(DateTime f) =>
      DateFormat(widget.conFecha ? 'dd/MM HH:mm' : 'HH:mm').format(f.toLocal());

  @override
  Widget build(BuildContext context) {
    final p = widget.parada;
    final clientes = p.clientes;
    final varias = p.guias.length > 1;
    final desde = _hora(p.desde), hasta = _hora(p.hasta);
    final rechazadas = p.guias
        .where((g) => g.estado == EstadoGuia.rechazado)
        .toList();
    final motivos = {
      for (final g in rechazadas)
        if (g.motivoRechazo.trim().isNotEmpty) g.motivoRechazo.trim(),
    };
    final detalle = [
      desde == hasta ? desde : '$desde–$hasta',
      varias ? '${p.guias.length} guías' : p.guias.first.numeroGuia,
      if (p.guias.every((g) => entregadaEnAgencia(context, g))) 'En agencia',
      if (p.numero == null) 'Sin ubicación',
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(Ipesa.radio),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InkWell(
              onTap: varias
                  ? () => setState(() => _abierta = !_abierta)
                  : () => abrirGuiaAdmin(context, p.guias.first),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
                child: Row(
                  children: [
                    NumeroParada(numero: p.numero, ultima: widget.ultima),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            switch (clientes.length) {
                              0 => 'Sin destinatario',
                              1 => clientes.first,
                              final n => '${clientes.first} y ${n - 1} más',
                            },
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            detalle,
                            style: const TextStyle(
                              fontSize: 13.5,
                              color: Ipesa.textoSuave,
                            ),
                          ),
                          if (rechazadas.isNotEmpty)
                            Text(
                              [
                                varias
                                    ? rechazadas.length == 1
                                          ? '1 rechazada'
                                          : '${rechazadas.length} rechazadas'
                                    : 'Rechazada',
                                ...motivos,
                              ].join(' · '),
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                        ],
                      ),
                    ),
                    Icon(
                      !varias
                          ? Icons.chevron_right
                          : _abierta
                          ? Icons.expand_less
                          : Icons.expand_more,
                      color: Ipesa.negro,
                    ),
                  ],
                ),
              ),
            ),
            if (_abierta)
              for (final g in p.guias)
                _fila(g, conCliente: clientes.length > 1),
          ],
        ),
      ),
    );
  }

  Widget _fila(Guia g, {required bool conCliente}) => InkWell(
    onTap: () => abrirGuiaAdmin(context, g),
    child: Container(
      margin: const EdgeInsets.only(left: 56),
      padding: const EdgeInsets.fromLTRB(0, 10, 10, 10),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: Ipesa.segmento)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(g.numeroGuia, style: Ipesa.titulo(14)),
                Text(
                  [
                    _hora(cuandoCerro(g)),
                    if (conCliente) g.destinatario,
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, color: Ipesa.textoSuave),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          EstadoBadge(estado: g.estado),
          const Icon(Icons.chevron_right, color: Ipesa.negro),
        ],
      ),
    ),
  );
}
