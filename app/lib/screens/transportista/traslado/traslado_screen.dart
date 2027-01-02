import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../../models/despacho.dart';
import '../../../models/traslado.dart';
import '../../../services/guias_api.dart';
import '../../../state/app_state.dart';
import '../../../theme.dart';
import '../../../widgets/barra_ipesa.dart';
import 'hoja_despacho_screen.dart';
import 'nueva_hoja_screen.dart';

/// Traslado proveedor (solo los almaceneros): lo que se lleva un transporte
/// de fuera. Al entrar salen las hojas de despacho del día, una por cada
/// registro: se abre una para agregarle guías o imprimirla, o se empieza otra.
/// Lo despachado termina ahí: no queda nada pendiente.
class TrasladoScreen extends StatefulWidget {
  const TrasladoScreen({super.key});

  @override
  State<TrasladoScreen> createState() => _TrasladoScreenState();
}

class _TrasladoScreenState extends State<TrasladoScreen> {
  static final _dma = DateFormat('dd/MM/yyyy');

  String _dia = hoyEnPeru();
  List<HojaDespacho>? _hojas;
  String? _error;

  bool get _esHoy => _dia == hoyEnPeru();

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    final dia = _dia;
    setState(() => _error = null);
    try {
      final hojas = await context.read<AppState>().hojasDespacho(dia);
      if (mounted && dia == _dia) setState(() => _hojas = hojas);
    } catch (e) {
      if (!mounted || dia != _dia) return;
      setState(
        () => _error = e is ApiException
            ? e.mensaje
            : 'Sin conexión. Vuelve a intentarlo.',
      );
    }
  }

  Future<void> _elegirDia() async {
    final dia = await showDatePicker(
      context: context,
      initialDate: DateTime.parse(_dia),
      firstDate: DateTime(2026),
      lastDate: DateTime.parse(hoyEnPeru()),
    );
    if (dia == null || !mounted) return;
    setState(() {
      _dia = DateFormat('yyyy-MM-dd').format(dia);
      _hojas = null;
    });
    await _cargar();
  }

  Future<void> _abrir(HojaDespacho hoja) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => HojaDespachoScreen(hoja: hoja)),
    );
    if (mounted) await _cargar();
  }

  /// Escanea las primeras y, al terminar, queda abierta su hoja.
  Future<void> _nueva() async {
    final hoja = await Navigator.of(context).push(
      MaterialPageRoute<HojaDespacho>(builder: (_) => const NuevaHojaScreen()),
    );
    if (!mounted) return;
    // Pudo pasar la medianoche, o estar viendo otro día.
    if (!_esHoy) {
      setState(() {
        _dia = hoyEnPeru();
        _hojas = null;
      });
    }
    if (hoja == null) {
      await _cargar();
    } else {
      await _abrir(hoja);
    }
  }

  @override
  Widget build(BuildContext context) {
    final hojas = _hojas;
    return Scaffold(
      backgroundColor: Ipesa.fondo,
      appBar: const BarraIpesa(title: Text('Traslado proveedor')),
      bottomNavigationBar: AnchoComodo(
        abajo: true,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: FilledButton.icon(
              onPressed: _nueva,
              icon: const Icon(Icons.add),
              label: const Text('Nueva hoja de despacho'),
            ),
          ),
        ),
      ),
      body: AnchoComodo(
        child: RefreshIndicator(
          onRefresh: _cargar,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Hojas de despacho',
                      style: Ipesa.titulo(19, color: Ipesa.texto),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: _elegirDia,
                    style: TextButton.styleFrom(foregroundColor: Ipesa.negro),
                    icon: const Icon(Icons.calendar_today_outlined, size: 18),
                    label: Text(
                      _esHoy ? 'Hoy' : _dma.format(DateTime.parse(_dia)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (_error case final e? when hojas == null)
                Row(
                  children: [
                    Expanded(child: Text(e)),
                    TextButton(
                      onPressed: _cargar,
                      child: const Text('Reintentar'),
                    ),
                  ],
                )
              else if (hojas == null)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (hojas.isEmpty)
                Text(
                  _esHoy
                      ? 'Todavía no hay ninguna hoy. Empieza una nueva: eliges '
                            'el transporte y escaneas las guías.'
                      : 'Ese día no hubo ninguna.',
                  style: const TextStyle(fontSize: 15, color: Ipesa.textoSuave),
                )
              else
                for (final h in hojas) _TarjetaHoja(h, onTap: () => _abrir(h)),
            ],
          ),
        ),
      ),
    );
  }
}

class _TarjetaHoja extends StatelessWidget {
  const _TarjetaHoja(this.hoja, {required this.onTap});

  final HojaDespacho hoja;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = totalesDe(hoja.filas);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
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
            padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
            child: Row(
              children: [
                const Icon(Icons.description_outlined, color: Ipesa.negro),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        hoja.transporte,
                        style: Ipesa.titulo(16, color: Ipesa.texto),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${hoja.codigo} · '
                        '${DateFormat('HH:mm').format(hoja.fecha.toLocal())}',
                        style: const TextStyle(
                          fontSize: 13,
                          color: Ipesa.textoSuave,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${guiasTexto(t.guias)} · ${textoMedidas(t.bultos, t.peso, t.volumen)}',
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: Ipesa.texto,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(
                  Icons.chevron_right_rounded,
                  color: Ipesa.textoSuave,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
