import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../models/traslado.dart';
import '../../../state/app_state.dart';
import '../../../theme.dart';
import '../../../widgets/barra_ipesa.dart';
import 'captura_traslado_screen.dart';
import 'piezas.dart';

/// Empieza una hoja de despacho: con qué transporte (de la pestaña
/// "Transportes" del Excel) y cómo se van las guías. Con [hoja], se le agregan a
/// esa: el transporte ya está. Devuelve la hoja como quedó.
class NuevaHojaScreen extends StatefulWidget {
  const NuevaHojaScreen({super.key, this.hoja});

  final HojaDespacho? hoja;

  @override
  State<NuevaHojaScreen> createState() => _NuevaHojaScreenState();
}

class _NuevaHojaScreenState extends State<NuevaHojaScreen> {
  late final _id = widget.hoja?.id ?? codigoUnico();
  late String? _transporte = widget.hoja?.transporte;
  List<String> _transportes = const [];
  bool _consolidado = false;
  bool _cargando = false;
  bool _fallo = false;

  @override
  void initState() {
    super.initState();
    if (widget.hoja == null) _cargar();
  }

  Future<void> _cargar() async {
    setState(() {
      _cargando = true;
      _fallo = false;
    });
    try {
      final lista = await context.read<AppState>().transportesDeCarga();
      if (mounted) setState(() => _transportes = lista);
    } catch (_) {
      if (mounted) setState(() => _fallo = true);
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
  }

  Future<void> _escanear() async {
    final hoja = await Navigator.of(context).push(
      MaterialPageRoute<HojaDespacho>(
        builder: (_) => CapturaTrasladoScreen(
          hoja: _id,
          codigo: widget.hoja?.codigo ?? '',
          transporte: _transporte!,
          consolidado: _consolidado,
        ),
      ),
    );
    if (hoja != null && mounted) Navigator.of(context).pop(hoja);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Ipesa.fondo,
    appBar: BarraIpesa(
      title: Text(widget.hoja == null ? 'Nueva hoja' : 'Agregar guías'),
    ),
    bottomNavigationBar: AnchoComodo(
      abajo: true,
      child: BotonAbajo(
        texto: 'Empezar a escanear',
        icono: Icons.photo_camera_outlined,
        onPressed: _transporte == null ? null : _escanear,
      ),
    ),
    body: AnchoComodo(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
        children: [
          if (widget.hoja case final h?)
            Text(
              '${h.codigo} · ${h.transporte}',
              style: Ipesa.titulo(19, color: Ipesa.texto),
            )
          else ...[
            Text('Transporte', style: Ipesa.titulo(19, color: Ipesa.texto)),
            const SizedBox(height: 12),
            _elegirTransporte(),
          ],
          const SizedBox(height: 26),
          Text(
            '¿Cómo se van las guías?',
            style: Ipesa.titulo(19, color: Ipesa.texto),
          ),
          const SizedBox(height: 12),
          _Segmentos(
            consolidado: _consolidado,
            onCambio: (v) => setState(() => _consolidado = v),
          ),
          const SizedBox(height: 8),
          Text(
            _consolidado
                ? 'Varias guías juntas, con un solo total de bultos, peso y '
                      'volumen.'
                : 'Cada guía con sus propios bultos, peso y volumen.',
            style: const TextStyle(fontSize: 14, color: Ipesa.textoSuave),
          ),
        ],
      ),
    ),
  );

  Widget _elegirTransporte() {
    if (_cargando) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_fallo) {
      return Row(
        children: [
          const Expanded(
            child: Text('No se pudo cargar la lista de transportes.'),
          ),
          TextButton(onPressed: _cargar, child: const Text('Reintentar')),
        ],
      );
    }
    if (_transportes.isEmpty) {
      return const Text(
        'Todavía no hay transportes: se agregan en la pestaña '
        '"Transportes" del Excel.',
        style: TextStyle(fontSize: 14, color: Ipesa.textoSuave),
      );
    }
    return _ListaDesplegable(
      opciones: _transportes,
      elegida: _transporte,
      onElegir: (t) => setState(() => _transporte = t),
    );
  }
}

/// Elegir uno de una lista que se abre debajo.
class _ListaDesplegable extends StatelessWidget {
  const _ListaDesplegable({
    required this.opciones,
    required this.elegida,
    required this.onElegir,
  });

  final List<String> opciones;
  final String? elegida;
  final ValueChanged<String> onElegir;

  static final _borde = OutlineInputBorder(
    borderRadius: BorderRadius.circular(Ipesa.radio),
    borderSide: const BorderSide(color: Ipesa.negro, width: 1.5),
  );

  @override
  Widget build(BuildContext context) => DropdownMenu<String>(
    initialSelection: elegida,
    onSelected: (t) {
      if (t != null) onElegir(t);
    },
    expandedInsets: EdgeInsets.zero,
    requestFocusOnTap: false,
    enableSearch: false,
    menuHeight: 340,
    leadingIcon: const Icon(Icons.local_shipping_outlined, color: Ipesa.negro),
    trailingIcon: const Icon(Icons.expand_more, color: Ipesa.negro),
    selectedTrailingIcon: const Icon(Icons.expand_less, color: Ipesa.negro),
    hintText: 'Selecciona el transporte',
    textStyle: const TextStyle(
      fontSize: 16,
      fontWeight: FontWeight.w700,
      color: Ipesa.texto,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      hintStyle: const TextStyle(
        fontWeight: FontWeight.w400,
        color: Ipesa.textoSuave,
      ),
      border: _borde,
      enabledBorder: _borde,
      focusedBorder: _borde,
    ),
    menuStyle: MenuStyle(
      backgroundColor: const WidgetStatePropertyAll(Colors.white),
      surfaceTintColor: const WidgetStatePropertyAll(Colors.white),
      padding: const WidgetStatePropertyAll(EdgeInsets.zero),
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Ipesa.radio),
          side: const BorderSide(color: Ipesa.negro, width: 1.5),
        ),
      ),
    ),
    dropdownMenuEntries: [
      for (final t in opciones)
        DropdownMenuEntry(
          value: t,
          label: t,
          style: const ButtonStyle(
            minimumSize: WidgetStatePropertyAll(Size.fromHeight(50)),
            foregroundColor: WidgetStatePropertyAll(Ipesa.texto),
            textStyle: WidgetStatePropertyAll(
              TextStyle(
                fontFamily: Ipesa.fuenteTexto,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
    ],
  );
}

class _Segmentos extends StatelessWidget {
  const _Segmentos({required this.consolidado, required this.onCambio});

  final bool consolidado;
  final ValueChanged<bool> onCambio;

  @override
  Widget build(BuildContext context) {
    Widget opcion(String texto, bool valor) {
      final activa = consolidado == valor;
      return Expanded(
        child: Semantics(
          button: true,
          selected: activa,
          child: Material(
            color: activa ? Ipesa.negro : Colors.transparent,
            borderRadius: BorderRadius.circular(3),
            child: InkWell(
              borderRadius: BorderRadius.circular(3),
              onTap: () => onCambio(valor),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  texto,
                  textAlign: TextAlign.center,
                  style: Ipesa.titulo(
                    14,
                    color: activa ? Colors.white : Ipesa.etiqueta,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: Ipesa.segmento,
        borderRadius: BorderRadius.circular(Ipesa.radio),
      ),
      child: Row(
        children: [opcion('Individual', false), opcion('Consolidado', true)],
      ),
    );
  }
}
