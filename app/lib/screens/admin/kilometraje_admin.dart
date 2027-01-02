import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/kilometraje.dart';
import '../../state/app_state.dart';
import '../../theme.dart';
import '../../widgets/kilometraje.dart';

/// Pestaña "Kilometraje" del panel: de cada transportista, con cuánto
/// empezó y terminó el día, cuánto recorrió y a quién le falta. Al tocar
/// una fila, el administrador la corrige.
class PestanaKilometraje extends StatefulWidget {
  const PestanaKilometraje({super.key});

  @override
  State<PestanaKilometraje> createState() => _PestanaKilometrajeState();
}

class _PestanaKilometrajeState extends State<PestanaKilometraje> {
  String _dia = diaPeru(DateTime.now());
  DiaKm? _datos;
  String? _error;
  Timer? _reloj;

  bool get _esHoy => _dia == diaPeru(DateTime.now());

  @override
  void initState() {
    super.initState();
    _cargar();
    _reloj = Timer.periodic(const Duration(minutes: 1), (_) {
      if (_esHoy) _cargar();
    });
  }

  @override
  void dispose() {
    _reloj?.cancel();
    super.dispose();
  }

  Future<void> _cargar() async {
    final dia = _dia;
    try {
      final datos = await context.read<AppState>().kilometrajesDelDia(dia);
      if (mounted && dia == _dia) {
        setState(() {
          _datos = datos;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted && dia == _dia) setState(() => _error = '$e');
    }
  }

  void _irA(String dia) {
    setState(() {
      _dia = dia;
      _datos = null;
      _error = null;
    });
    _cargar();
  }

  void _mover(int dias) => _irA(
    DateTime.parse('${_dia}T00:00:00Z')
        .add(Duration(days: dias))
        .toIso8601String()
        .substring(0, 10),
  );

  Future<void> _elegirDia() async {
    final hoy = DateTime.parse(diaPeru(DateTime.now()));
    final f = await showDatePicker(
      context: context,
      initialDate: DateTime.parse(_dia),
      firstDate: DateTime(2026, 12),
      lastDate: hoy,
      helpText: 'Kilometraje del día',
    );
    if (f != null) {
      _irA(
        DateTime.utc(f.year, f.month, f.day).toIso8601String().substring(0, 10),
      );
    }
  }

  Future<void> _corregir(RegistroKm r) async {
    final listo = await showDialog<bool>(
      context: context,
      builder: (_) => _DialogoCorregir(registro: r),
    );
    if (listo != true || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Kilometraje de ${r.transportista} corregido.')),
    );
    await _cargar();
  }

  @override
  Widget build(BuildContext context) {
    final datos = _datos;
    final corrige = !context.select<AppState, bool>(
      (a) => a.esSubAdministrador,
    );
    return RefreshIndicator(
      onRefresh: _cargar,
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
            children: [
              _SelectorDia(
                dia: _dia,
                esHoy: _esHoy,
                onAnterior: () => _mover(-1),
                onSiguiente: _esHoy ? null : () => _mover(1),
                onElegir: _elegirDia,
              ),
              const SizedBox(height: 12),
              if (_error != null && datos == null)
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    children: [
                      Text(
                        'No se pudo cargar: $_error',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: _cargar,
                        child: const Text('Reintentar'),
                      ),
                    ],
                  ),
                )
              else if (datos == null)
                const Padding(
                  padding: EdgeInsets.all(48),
                  child: Center(child: CircularProgressIndicator()),
                )
              else ...[
                _Total(datos: datos),
                const SizedBox(height: 12),
                if (datos.registros.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 28),
                    child: Text(
                      'Nadie puso su kilometraje este día.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 15, color: Ipesa.textoSuave),
                    ),
                  )
                else
                  _Tabla(
                    registros: datos.registros,
                    esHoy: _esHoy,
                    onCorregir: corrige ? _corregir : null,
                  ),
                if (corrige && datos.registros.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  const Text(
                    'Toca una fila para corregirla.',
                    style: TextStyle(fontSize: 14, color: Ipesa.textoSuave),
                  ),
                ],
                if (datos.sinEmpezar.isNotEmpty) ...[
                  const SizedBox(height: 22),
                  Text(
                    _esHoy
                        ? 'Aún no empiezan · ${datos.sinEmpezar.length}'
                        : 'Sin kilometraje · ${datos.sinEmpezar.length}',
                    style: Ipesa.titulo(16),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    datos.sinEmpezar.join(' · '),
                    style: const TextStyle(
                      fontSize: 15,
                      height: 1.5,
                      color: Ipesa.etiqueta,
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _SelectorDia extends StatelessWidget {
  const _SelectorDia({
    required this.dia,
    required this.esHoy,
    required this.onAnterior,
    required this.onSiguiente,
    required this.onElegir,
  });

  final String dia;
  final bool esHoy;
  final VoidCallback onAnterior;
  final VoidCallback? onSiguiente;
  final VoidCallback onElegir;

  @override
  Widget build(BuildContext context) {
    final [a, m, d] = dia.split('-');
    final nombre = nombreDia(dia).split(' ').first;
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(Ipesa.radio),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Día anterior',
            onPressed: onAnterior,
            icon: const Icon(Icons.chevron_left_rounded, size: 28),
          ),
          Expanded(
            child: InkWell(
              onTap: onElegir,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '${esHoy ? 'Hoy' : '${nombre[0].toUpperCase()}${nombre.substring(1)}'}'
                    ' · $d/$m/$a',
                    style: Ipesa.titulo(17),
                  ),
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Día siguiente',
            onPressed: onSiguiente,
            icon: const Icon(Icons.chevron_right_rounded, size: 28),
          ),
        ],
      ),
    );
  }
}

class _Total extends StatelessWidget {
  const _Total({required this.datos});

  final DiaKm datos;

  @override
  Widget build(BuildContext context) {
    final cerrados = datos.registros.where((r) => r.finalKm != null).length;
    final n = datos.registros.length;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Ipesa.negro,
        borderRadius: BorderRadius.circular(Ipesa.radio),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'RECORRIDO DEL DÍA',
                  style: TextStyle(
                    fontSize: 12.5,
                    letterSpacing: 1.2,
                    color: Ipesa.suaveSobreNegro,
                  ),
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '${conMiles(datos.total)} km',
                    style: Ipesa.titulo(32, color: Ipesa.verde),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(
            '$cerrados de $n\ncerraron su día',
            textAlign: TextAlign.right,
            style: const TextStyle(fontSize: 14, color: Colors.white),
          ),
        ],
      ),
    );
  }
}

class _Tabla extends StatelessWidget {
  const _Tabla({
    required this.registros,
    required this.esHoy,
    required this.onCorregir,
  });

  final List<RegistroKm> registros;
  final bool esHoy;
  final ValueChanged<RegistroKm>? onCorregir;

  static Widget _fila(List<Widget> celdas) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    child: Row(
      children: [
        for (final (i, c) in celdas.indexed) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(flex: i == 0 ? 14 : 9, child: c),
        ],
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    Widget titulo(String t, {bool derecha = true}) => Text(
      t,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: derecha ? TextAlign.right : TextAlign.left,
      style: const TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w700,
        color: Ipesa.textoSuave,
      ),
    );
    Widget numero(String t, {bool fuerte = false}) => Align(
      alignment: Alignment.centerRight,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          t,
          style: TextStyle(
            fontSize: 15,
            fontWeight: fuerte ? FontWeight.w700 : FontWeight.w400,
          ),
        ),
      ),
    );
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(Ipesa.radio),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          _fila([
            titulo('Transportista', derecha: false),
            titulo('Inicial'),
            titulo('Final'),
            titulo('Recorrió'),
          ]),
          for (final r in registros) ...[
            const Divider(height: 1),
            InkWell(
              onTap: onCorregir == null ? null : () => onCorregir!(r),
              child: _fila([
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      r.transportista,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      r.corregidoPor.isEmpty ? r.horaInicial : 'Corregido',
                      style: const TextStyle(
                        fontSize: 13,
                        color: Ipesa.textoSuave,
                      ),
                    ),
                  ],
                ),
                numero(conMiles(r.inicial)),
                r.finalKm != null
                    ? numero(conMiles(r.finalKm!))
                    : esHoy
                    ? numero('En ruta')
                    : const _Falta(),
                numero(
                  r.recorrido == null ? '—' : '${conMiles(r.recorrido!)} km',
                  fuerte: true,
                ),
              ]),
            ),
          ],
        ],
      ),
    );
  }
}

class _Falta extends StatelessWidget {
  const _Falta();

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerRight,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        border: Border.all(color: Ipesa.negro, width: 1.5),
        borderRadius: BorderRadius.circular(Ipesa.radio),
      ),
      child: const Text(
        'Falta',
        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
      ),
    ),
  );
}

class _DialogoCorregir extends StatefulWidget {
  const _DialogoCorregir({required this.registro});

  final RegistroKm registro;

  @override
  State<_DialogoCorregir> createState() => _DialogoCorregirState();
}

class _DialogoCorregirState extends State<_DialogoCorregir> {
  late final _inicial = TextEditingController(
    text: conMiles(widget.registro.inicial),
  );
  late final _final = TextEditingController(
    text: widget.registro.finalKm == null
        ? ''
        : conMiles(widget.registro.finalKm!),
  );
  String? _error;
  bool _guardando = false;

  @override
  void dispose() {
    _inicial.dispose();
    _final.dispose();
    super.dispose();
  }

  Future<void> _guardar() async {
    final inicial = leerKm(_inicial.text);
    final finalKm = leerKm(_final.text);
    if (inicial == null) {
      setState(() => _error = 'Falta el kilometraje inicial.');
      return;
    }
    if (finalKm != null && finalKm < inicial) {
      setState(() => _error = 'El final no puede ser menor que el inicial.');
      return;
    }
    setState(() {
      _guardando = true;
      _error = null;
    });
    try {
      await context.read<AppState>().corregirKm(
        widget.registro,
        inicial,
        finalKm,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _guardando = false;
          _error = '$e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget campo(String etiqueta, TextEditingController c, {String? ayuda}) =>
        TextField(
          controller: c,
          enabled: !_guardando,
          keyboardType: TextInputType.number,
          inputFormatters: const [FormatoKm()],
          decoration: InputDecoration(
            labelText: etiqueta,
            suffixText: 'km',
            helperText: ayuda,
          ),
        );
    return AlertDialog(
      title: Text(widget.registro.transportista),
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 8),
              campo('Kilometraje inicial', _inicial),
              const SizedBox(height: 16),
              campo(
                'Kilometraje final',
                _final,
                ayuda: 'Vacío: se lo pedirá al transportista.',
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _guardando ? null : () => Navigator.pop(context, false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: _guardando ? null : _guardar,
          child: const Text('Guardar'),
        ),
      ],
    );
  }
}
