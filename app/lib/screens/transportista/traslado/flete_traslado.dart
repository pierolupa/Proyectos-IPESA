import 'package:flutter/material.dart';

import '../../../models/flete.dart';
import '../../../theme.dart';
import 'piezas.dart';

/// El flete en "Traslado proveedor": lo que se ve en la tarjeta, de dónde sale
/// y elegir hasta dónde lo lleva el transporte.

const _suave = TextStyle(fontSize: 14, color: Ipesa.textoSuave);

/// La ruta y el flete de una guía (o de un consolidado); al tocarlo se ve de
/// dónde sale. Si el transporte no llega a esa ciudad, pregunta hasta dónde.
class FilaFlete extends StatelessWidget {
  const FilaFlete({
    super.key,
    required this.flete,
    required this.transporte,
    required this.onTap,
    this.varias = false,
  });

  final FleteGuia flete;
  final String transporte;
  final VoidCallback? onTap;

  /// Es de un consolidado.
  final bool varias;

  String get _va => varias ? 'Las guías van' : 'La guía va';

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SizedBox(height: 12),
      const Divider(height: 1, color: Ipesa.borde),
      if (flete.faltaElegir) ..._preguntar() else _monto(),
    ],
  );

  List<Widget> _preguntar() {
    final a = flete.destinoGuia;
    return [
      const SizedBox(height: 10),
      if (a.isNotEmpty) Text('$_va de ${flete.origen} a $a', style: _suave),
      const SizedBox(height: 2),
      Text(
        '${a.isEmpty || (varias && a.contains(' y ')) ? '' : '$transporte no llega a $a. '}'
        '¿Hasta dónde lo lleva?',
        style: const TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w700,
          color: colorAviso,
        ),
      ),
      const SizedBox(height: 8),
      OutlinedButton(
        onPressed: onTap,
        style: OutlinedButton.styleFrom(
          backgroundColor: Colors.white,
          foregroundColor: Ipesa.textoSuave,
          side: const BorderSide(color: colorAviso, width: 1.5),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          minimumSize: const Size.fromHeight(48),
          textStyle: const TextStyle(
            fontFamily: Ipesa.fuenteTexto,
            fontSize: 15,
            fontWeight: FontWeight.w400,
          ),
        ),
        child: const Row(
          children: [
            Expanded(child: Text('Elige el destino')),
            Icon(Icons.expand_more, color: Ipesa.negro),
          ],
        ),
      ),
    ];
  }

  Widget _monto() {
    final cuenta = flete.cuenta;
    final sinOrigen = flete.origen == null;
    final sinPrecio = flete.destino != null && flete.peso != null;
    final (texto, bien) = cuenta != null
        ? (soles(cuenta.total), true)
        : sinOrigen
        ? ('Sin tarifa: elige la ruta', false)
        : flete.escrita.isNotEmpty
        ? ('Sin tarifa: va sin flete', false)
        : sinPrecio
        ? ('Sin tarifa para ese peso', false)
        : ('Falta el peso', false);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.only(top: 10, bottom: 2),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    sinOrigen
                        ? 'Flete${flete.destinoGuia.isEmpty ? '' : ' · a ${flete.destinoGuia}'}'
                        : 'Flete · ${flete.ruta}',
                    style: _suave,
                  ),
                  Text(
                    texto,
                    style: TextStyle(
                      fontSize: bien ? 17 : 14,
                      fontWeight: FontWeight.w700,
                      color: bien ? Ipesa.texto : colorAviso,
                    ),
                  ),
                  if (flete.quedaAntes)
                    Text('Destino final: ${flete.destinoGuia}', style: _suave),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded, color: Ipesa.negro),
          ],
        ),
      ),
    );
  }
}

/// El total de lo que está listo, encima del botón de despachar.
class TotalFlete extends StatelessWidget {
  const TotalFlete(this.total, {super.key});

  final double total;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      children: [
        const Expanded(
          child: Text(
            'Flete aproximado',
            style: TextStyle(fontSize: 15, color: Ipesa.texto),
          ),
        ),
        Text(soles(total), style: Ipesa.titulo(21, color: Ipesa.texto)),
      ],
    ),
  );
}

Future<T?> _hoja<T>(BuildContext context, Widget hija) =>
    showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      builder: (context) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: hija,
      ),
    );

/// De dónde sale el flete. Devuelve true si se quiere cambiar la ruta.
Future<bool> verFlete(
  BuildContext context,
  FleteGuia flete, {
  required String titulo,
  required String transporte,
}) async =>
    await _hoja<bool>(
      context,
      _DetalleFlete(flete: flete, titulo: titulo, transporte: transporte),
    ) ??
    false;

class _DetalleFlete extends StatelessWidget {
  const _DetalleFlete({
    required this.flete,
    required this.titulo,
    required this.transporte,
  });

  final FleteGuia flete;
  final String titulo;
  final String transporte;

  @override
  Widget build(BuildContext context) {
    final c = flete.cuenta!;
    Widget dato(String nombre, String valor) => Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: Ipesa.borde)),
      ),
      child: Row(
        children: [
          Expanded(child: Text(nombre, style: const TextStyle(fontSize: 15))),
          Text(
            valor,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
    final modo = flete.destino!.modo;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Flete de $titulo', style: Ipesa.titulo(20, color: Ipesa.texto)),
          const SizedBox(height: 4),
          Text(
            '$transporte · ${flete.origen} → ${flete.hasta} · '
            '${modo.isEmpty ? 'Terrestre' : modo}',
            style: _suave,
          ),
          const SizedBox(height: 10),
          dato(
            c.porVolumen ? 'Volumen cobrado (más que el peso)' : 'Peso cobrado',
            c.kilos,
          ),
          dato(c.concepto, soles(c.subtotal)),
          if (c.base > 0) dato('Cargo base', soles(c.base)),
          if (c.minimo > 0)
            dato(
              c.cobraMinimo
                  ? 'Mínimo de la ruta (se cobra este)'
                  : 'Mínimo de la ruta',
              soles(c.minimo),
            ),
          const SizedBox(height: 14),
          TotalFlete(c.total),
          const SizedBox(height: 8),
          const Text(
            'Sale de tu tarifario. Lo que cobra el transporte puede variar.',
            style: _suave,
          ),
          const SizedBox(height: 16),
          _Botones(
            otro: 'Cambiar ruta',
            onOtro: () => Navigator.of(context).pop(true),
            principal: 'Entendido',
            onPrincipal: () => Navigator.of(context).pop(false),
          ),
        ],
      ),
    );
  }
}

class _Botones extends StatelessWidget {
  const _Botones({
    required this.otro,
    required this.onOtro,
    required this.principal,
    required this.onPrincipal,
  });

  final String otro;
  final VoidCallback onOtro;
  final String principal;
  final VoidCallback? onPrincipal;

  @override
  Widget build(BuildContext context) {
    Widget texto(String t) => FittedBox(fit: BoxFit.scaleDown, child: Text(t));
    return Row(
      children: [
        Expanded(
          child: OutlinedButton(
            onPressed: onOtro,
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 10),
            ),
            child: texto(otro),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: FilledButton(onPressed: onPrincipal, child: texto(principal)),
        ),
      ],
    );
  }
}

/// Elige hasta dónde lo lleva el transporte: de la lista de su tarifario o, si
/// no está, escribiéndolo. Con [paraTodas] se ofrece usarla para las demás que
/// van a la misma ciudad.
Future<({RutaElegida ruta, bool todas})?> elegirRuta(
  BuildContext context, {
  required Tarifario tarifario,
  required String transporte,
  required String titulo,
  required FleteGuia flete,
  required CuentaFlete? Function(DestinoFlete) cuenta,
  bool paraTodas = true,
}) => _hoja(
  context,
  _ElegirRuta(
    tarifario: tarifario,
    transporte: transporte,
    titulo: titulo,
    flete: flete,
    cuenta: cuenta,
    paraTodas: paraTodas && flete.destinoGuia.isNotEmpty,
  ),
);

class _ElegirRuta extends StatefulWidget {
  const _ElegirRuta({
    required this.tarifario,
    required this.transporte,
    required this.titulo,
    required this.flete,
    required this.cuenta,
    required this.paraTodas,
  });

  final Tarifario tarifario;
  final String transporte;
  final String titulo;
  final FleteGuia flete;
  final CuentaFlete? Function(DestinoFlete) cuenta;
  final bool paraTodas;

  @override
  State<_ElegirRuta> createState() => _ElegirRutaState();
}

class _ElegirRutaState extends State<_ElegirRuta> {
  late final _texto = TextEditingController(text: widget.flete.escrita);
  late String? _origen = widget.flete.origen;
  late String? _elegida = widget.flete.destino?.etiqueta;
  late bool _aMano = widget.flete.escrita.isNotEmpty;

  /// Al cambiar una que ya se reconoció, lo normal es que sea solo esa.
  late bool _todas = widget.flete.faltaElegir;

  @override
  void dispose() {
    _texto.dispose();
    super.dispose();
  }

  List<DestinoFlete> get _destinos =>
      _origen == null ? const [] : widget.tarifario.destinosDesde(_origen!);

  RutaElegida? get _ruta {
    final origen = _origen;
    if (origen == null) return null;
    if (_aMano) {
      final ciudad = _texto.text.trim();
      if (claveLugar(ciudad).length < 3) return null;
      return RutaElegida(origen: origen, hasta: nombreLugar(ciudad));
    }
    final d = _destinos.where((d) => d.etiqueta == _elegida).firstOrNull;
    return d == null
        ? null
        : RutaElegida(origen: origen, hasta: d.nombre, modo: d.modo);
  }

  @override
  Widget build(BuildContext context) {
    final ruta = _ruta;
    final a = widget.flete.destinoGuia;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '¿Hasta dónde lo lleva ${widget.transporte}?',
            style: Ipesa.titulo(20, color: Ipesa.texto),
          ),
          const SizedBox(height: 4),
          Text(
            '${widget.titulo}${a.isEmpty ? '' : ' · la guía va a $a'}',
            style: _suave,
          ),
          const SizedBox(height: 6),
          _saleDe(),
          const SizedBox(height: 6),
          TextField(
            controller: _texto,
            onChanged: (_) => setState(() {}),
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(
              hintText: _aMano ? 'Escribe la ciudad' : 'Escribe o elige',
              prefixIcon: Icon(
                _aMano ? Icons.edit_outlined : Icons.search,
                color: Ipesa.negro,
              ),
            ),
          ),
          if (_aMano)
            const Padding(
              padding: EdgeInsets.only(top: 8, bottom: 4),
              child: Text(
                'No está en el tarifario: se despacha sin flete.',
                style: _suave,
              ),
            )
          else
            Flexible(child: _lista()),
          if (widget.paraTodas)
            CheckboxListTile(
              value: _todas,
              onChanged: (v) => setState(() => _todas = v ?? false),
              controlAffinity: ListTileControlAffinity.leading,
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text(
                'Usar para todas las que van a $a',
                style: const TextStyle(fontSize: 15, color: Ipesa.texto),
              ),
            )
          else
            const SizedBox(height: 12),
          const SizedBox(height: 4),
          _Botones(
            otro: _aMano ? 'Ver la lista' : 'No está en la lista',
            onOtro: () => setState(() {
              _aMano = !_aMano;
              if (!_aMano) _texto.clear();
            }),
            principal: 'Guardar',
            onPrincipal: ruta == null
                ? null
                : () =>
                      Navigator.of(context)
                          .pop((ruta: ruta, todas: widget.paraTodas && _todas)),
          ),
        ],
      ),
    );
  }

  Widget _saleDe() => Row(
    children: [
      const Text('Sale de', style: TextStyle(fontSize: 15)),
      const SizedBox(width: 10),
      Expanded(
        child: DropdownButtonHideUnderline(
          child: DropdownButton<String>(
            value: _origen,
            isExpanded: true,
            hint: const Text('Elige de dónde'),
            icon: const Icon(Icons.expand_more, color: Ipesa.negro),
            style: const TextStyle(
              fontFamily: Ipesa.fuenteTexto,
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: Ipesa.texto,
            ),
            items: [
              for (final o in widget.tarifario.origenes)
                DropdownMenuItem(value: o, child: Text(o)),
            ],
            onChanged: (o) => setState(() => _origen = o),
          ),
        ),
      ),
    ],
  );

  Widget _lista() {
    final busca = claveLugar(_texto.text);
    final salen = [
      for (final d in _destinos)
        if (claveLugar(d.etiqueta).contains(busca)) d,
    ];
    return Container(
      margin: const EdgeInsets.only(top: 6),
      constraints: const BoxConstraints(maxHeight: 290),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        border: Border.all(color: Ipesa.borde),
        borderRadius: BorderRadius.circular(Ipesa.radio),
      ),
      child: salen.isEmpty
          ? Padding(
              padding: const EdgeInsets.all(14),
              child: Text(
                _origen == null
                    ? 'Elige primero de dónde sale.'
                    : 'No hay ninguna ciudad con ese nombre.',
                style: _suave,
              ),
            )
          : Material(
              color: Colors.white,
              child: ListView.separated(
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                itemCount: salen.length,
                separatorBuilder: (_, _) =>
                    const Divider(height: 1, color: Ipesa.borde),
                itemBuilder: (_, i) => _opcion(salen[i]),
              ),
            ),
    );
  }

  Widget _opcion(DestinoFlete d) {
    final cuenta = widget.cuenta(d);
    final esta = d.etiqueta == _elegida;
    return InkWell(
      onTap: () => setState(() => _elegida = d.etiqueta),
      child: Semantics(
        selected: esta,
        child: Container(
          color: esta ? Ipesa.verdeClaro : null,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  d.etiqueta,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: Ipesa.texto,
                  ),
                ),
              ),
              if (cuenta != null) Text(soles(cuenta.total), style: _suave),
              if (esta) ...[
                const SizedBox(width: 8),
                const Icon(Icons.check, size: 20, color: Ipesa.verdeTexto),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
