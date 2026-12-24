import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../models/despacho.dart';
import '../../state/app_state.dart';
import '../../theme.dart';
import '../../widgets/barra_ipesa.dart';
import 'capture_flow_screen.dart';

String _guias(int n) => n == 1 ? '1 guía hoy' : '$n guías hoy';

/// Transporte de carga (solo los almaceneros): lo que se lleva un transporte
/// de fuera. Eligen con cuál se va, fotografían las guías (con sus bultos y
/// su peso) y ahí termina: no hay entrega ni queda nada pendiente.
class TransporteCargaScreen extends StatefulWidget {
  const TransporteCargaScreen({super.key});

  @override
  State<TransporteCargaScreen> createState() => _TransporteCargaScreenState();
}

class _TransporteCargaScreenState extends State<TransporteCargaScreen> {
  List<String> _transportes = const [];
  List<Despacho> _despachadas = const [];
  bool _cargando = true;
  bool _fallo = false;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    setState(() {
      _cargando = _transportes.isEmpty;
      _fallo = false;
    });
    try {
      final lista = await context.read<AppState>().transportesDeCarga();
      if (mounted) {
        setState(() {
          _transportes = lista.transportes;
          _despachadas = lista.hoy;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _fallo = _transportes.isEmpty);
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
  }

  Future<void> _fotografiar(String transporte) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CaptureFlowScreen(transporteCarga: transporte),
      ),
    );
    // Si era nuevo, ya está en la lista.
    if (mounted) await _cargar();
  }

  Future<void> _otro() async {
    final nombre = await showDialog<String>(
      context: context,
      builder: (_) => const _OtroTransporte(),
    );
    if (nombre != null && mounted) await _fotografiar(nombre);
  }

  @override
  Widget build(BuildContext context) {
    final despachadas = _despachadas;
    int cuantas(String t) => despachadas
        .where((g) => g.transporte.toLowerCase() == t.toLowerCase())
        .length;

    return Scaffold(
      backgroundColor: Ipesa.fondo,
      appBar: const BarraIpesa(title: Text('Traslado proveedor')),
      body: AnchoComodo(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 32),
          children: [
            Text(
              '¿Con qué transporte se van?',
              style: Ipesa.titulo(20, color: Ipesa.texto),
            ),
            const SizedBox(height: 4),
            const Text(
              'Elígelo y toma foto a las guías. Ahí termina: no te quedan '
              'pendientes.',
              style: TextStyle(fontSize: 15, color: Ipesa.textoSuave),
            ),
            const SizedBox(height: 16),
            if (_cargando)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 20),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_fallo)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text('No se pudo cargar la lista de transportes.'),
                    ),
                    TextButton(
                      onPressed: _cargar,
                      child: const Text('Reintentar'),
                    ),
                  ],
                ),
              ),
            for (final t in _transportes)
              _Fila(
                icono: Icons.local_shipping_outlined,
                titulo: t,
                detalle: cuantas(t) == 0 ? null : _guias(cuantas(t)),
                onTap: () => _fotografiar(t),
              ),
            _Fila(icono: Icons.add, titulo: 'Otro transporte', onTap: _otro),
            if (despachadas.isNotEmpty) ...[
              const SizedBox(height: 20),
              Text(
                'Despachadas hoy · ${despachadas.length}',
                style: Ipesa.titulo(16, color: Ipesa.texto),
              ),
              const SizedBox(height: 8),
              for (final g in despachadas) _Despachada(g),
            ],
          ],
        ),
      ),
    );
  }
}

class _Fila extends StatelessWidget {
  const _Fila({
    required this.icono,
    required this.titulo,
    required this.onTap,
    this.detalle,
  });

  final IconData icono;
  final String titulo;
  final String? detalle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        side: const BorderSide(color: Ipesa.borde),
        borderRadius: BorderRadius.circular(Ipesa.radio),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 16, 10, 16),
          child: Row(
            children: [
              Icon(icono, color: Ipesa.negro),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(titulo, style: Ipesa.titulo(16, color: Ipesa.texto)),
                    if (detalle case final d?)
                      Text(
                        d,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: Ipesa.verdeTexto,
                        ),
                      ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: Ipesa.textoSuave),
            ],
          ),
        ),
      ),
    ),
  );
}

class _Despachada extends StatelessWidget {
  const _Despachada(this.guia);

  final Despacho guia;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(vertical: 10),
    decoration: const BoxDecoration(
      border: Border(bottom: BorderSide(color: Ipesa.borde)),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                guia.numeroGuia,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: Ipesa.texto,
                ),
              ),
              Text(
                '${guia.cliente} · ${guia.transporte}',
                style: const TextStyle(fontSize: 13, color: Ipesa.textoSuave),
              ),
              if (guia.medidas.isNotEmpty)
                Text(
                  guia.medidas,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: Ipesa.etiqueta,
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Text(
          DateFormat('HH:mm').format(guia.fecha.toLocal()),
          style: const TextStyle(fontSize: 13, color: Ipesa.textoSuave),
        ),
      ],
    ),
  );
}

/// Escribir uno que no está en la lista; al despachar queda en ella.
class _OtroTransporte extends StatefulWidget {
  const _OtroTransporte();

  @override
  State<_OtroTransporte> createState() => _OtroTransporteState();
}

class _OtroTransporteState extends State<_OtroTransporte> {
  final _nombre = TextEditingController();

  @override
  void dispose() {
    _nombre.dispose();
    super.dispose();
  }

  String get _limpio =>
      _nombre.text.replaceAll(RegExp(r'\s+'), ' ').trim().toUpperCase();

  bool get _vale => _limpio.replaceAll(RegExp(r'[^A-ZÑ0-9]'), '').length >= 2;

  void _seguir() {
    if (_vale) Navigator.of(context).pop(_limpio);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Otro transporte'),
    content: TextField(
      controller: _nombre,
      autofocus: true,
      maxLength: 60,
      textCapitalization: TextCapitalization.characters,
      onChanged: (_) => setState(() {}),
      onSubmitted: (_) => _seguir(),
      decoration: const InputDecoration(
        labelText: 'Nombre del transporte',
        helperText: 'Quedará en la lista para la próxima vez.',
        counterText: '',
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancelar'),
      ),
      FilledButton(
        onPressed: _vale ? _seguir : null,
        child: const Text('Tomar fotos'),
      ),
    ],
  );
}
