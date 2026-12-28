import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../../models/despacho.dart';
import '../../../models/flete.dart';
import '../../../models/hoja_impresa.dart';
import '../../../models/traslado.dart';
import '../../../services/guias_api.dart';
import '../../../services/imprimir.dart';
import '../../../state/app_state.dart';
import '../../../theme.dart';
import '../../../widgets/barra_ipesa.dart';
import 'flete_traslado.dart';
import 'nueva_hoja_screen.dart';
import 'piezas.dart';

/// Una hoja de despacho: lo que va en ella, para imprimirla (las veces que
/// haga falta), agregarle guías el mismo día o anularla.
class HojaDespachoScreen extends StatefulWidget {
  const HojaDespachoScreen({super.key, required this.hoja});

  final HojaDespacho hoja;

  /// Los tests lo reemplazan (ahí no hay navegador).
  @visibleForTesting
  static bool Function(String html) imprimir = imprimirHtml;

  @override
  State<HojaDespachoScreen> createState() => _HojaDespachoScreenState();
}

class _HojaDespachoScreenState extends State<HojaDespachoScreen> {
  late HojaDespacho _hoja = widget.hoja;
  bool _anulando = false;

  void _avisar(String texto) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(texto)));

  Future<void> _agregar() async {
    final hoja = await Navigator.of(context).push(
      MaterialPageRoute<HojaDespacho>(
        builder: (_) => NuevaHojaScreen(hoja: _hoja),
      ),
    );
    if (hoja != null && mounted) setState(() => _hoja = hoja);
  }

  void _imprimir() {
    if (HojaDespachoScreen.imprimir(htmlDeHoja(_hoja))) return;
    _avisar(
      'El navegador no dejó abrir la hoja: permite las ventanas emergentes '
      'de esta página.',
    );
  }

  Future<void> _anular() async {
    final guias = totalesDe(_hoja.filas).guias;
    final si = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('¿Anular ${_hoja.codigo}?'),
        content: Text(
          '${guias == 1 ? 'Su guía deja' : 'Sus $guias guías dejan'} de figurar '
          'como despachadas. Si salen con otro transporte, se escanean de '
          'nuevo.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Anular hoja'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('No anular'),
          ),
        ],
      ),
    );
    if (!(si ?? false) || !mounted) return;
    setState(() => _anulando = true);
    try {
      await context.read<AppState>().anularHojaDespacho(_hoja.codigo);
      if (!mounted) return;
      _avisar('${_hoja.codigo} anulada');
      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      _avisar(e is ApiException ? e.mensaje : 'No se pudo anular. Reintenta.');
      setState(() => _anulando = false);
    }
  }

  /// Los bultos, el peso y el volumen y, si lo tiene, el flete.
  Widget _medidas(FilaHoja f) => Column(
    crossAxisAlignment: CrossAxisAlignment.end,
    children: [
      Text(
        f.medidas,
        style: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: Ipesa.texto,
        ),
      ),
      if (f.flete != null || f.fleteHasta.isNotEmpty)
        Text(
          f.flete == null ? 'Sin tarifa' : soles(f.flete!),
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: f.flete == null ? colorAviso : Ipesa.texto,
          ),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final t = totalesDe(_hoja.filas);
    const negrita = TextStyle(
      fontSize: 15,
      fontWeight: FontWeight.w700,
      color: Ipesa.texto,
    );
    return Scaffold(
      backgroundColor: Ipesa.fondo,
      appBar: BarraIpesa(title: Text(_hoja.codigo)),
      bottomNavigationBar: AnchoComodo(
        abajo: true,
        child: BotonAbajo(
          texto: 'Imprimir',
          icono: Icons.print_outlined,
          onPressed: _anulando ? null : _imprimir,
        ),
      ),
      body: AnchoComodo(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
          children: [
            Text(_hoja.transporte, style: Ipesa.titulo(21, color: Ipesa.texto)),
            const SizedBox(height: 2),
            Text(
              DateFormat('dd/MM/yyyy HH:mm').format(_hoja.fecha.toLocal()),
              style: const TextStyle(fontSize: 14, color: Ipesa.textoSuave),
            ),
            if (_hoja.dia == hoyEnPeru()) ...[
              const SizedBox(height: 14),
              OutlinedButton.icon(
                onPressed: _anulando ? null : _agregar,
                icon: const Icon(Icons.add),
                label: const Text('Agregar guías'),
              ),
            ],
            Caja(
              titulo: 'Van en esta hoja',
              children: [
                for (final f in _hoja.filas)
                  Renglon(
                    titulo: f.texto,
                    detalle: [
                      if (f.codigo.isNotEmpty) f.codigo,
                      if (f.cliente.isNotEmpty) f.cliente,
                      if (f.fleteHasta.isNotEmpty) 'hasta ${f.fleteHasta}',
                    ].join(' · '),
                    fin: _medidas(f),
                  ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Text(guiasTexto(t.guias), style: negrita),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        textoMedidas(t.bultos, t.peso, t.volumen),
                        textAlign: TextAlign.end,
                        style: negrita,
                      ),
                    ),
                  ],
                ),
                if (t.flete case final total?) ...[
                  const SizedBox(height: 14),
                  TotalFlete(total),
                ],
              ],
            ),
            if (t.flete != null)
              const Padding(
                padding: EdgeInsets.only(top: 10),
                child: Text(
                  'El flete solo se ve en la app: no sale en la hoja que '
                  'firma el transporte.',
                  style: TextStyle(fontSize: 14, color: Ipesa.textoSuave),
                ),
              ),
            const SizedBox(height: 10),
            TextButton(
              onPressed: _anulando ? null : _anular,
              style: TextButton.styleFrom(foregroundColor: colorAviso),
              child: Text(_anulando ? 'Anulando…' : 'Anular hoja'),
            ),
          ],
        ),
      ),
    );
  }
}
