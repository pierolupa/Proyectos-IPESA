import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../models/kilometraje.dart';
import '../services/guias_api.dart';
import '../state/app_state.dart';
import '../theme.dart';

/// Escribe el número con sus miles separados: "84 320".
class FormatoKm extends TextInputFormatter {
  const FormatoKm();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue anterior,
    TextEditingValue nuevo,
  ) {
    final cifras = nuevo.text.replaceAll(RegExp(r'\D'), '');
    if (cifras.length > 7) return anterior;
    final texto = cifras.isEmpty ? '' : conMiles(int.parse(cifras));
    return TextEditingValue(
      text: texto,
      selection: TextSelection.collapsed(offset: texto.length),
    );
  }
}

int? leerKm(String texto) => int.tryParse(texto.replaceAll(' ', ''));

/// Pide un kilometraje: el inicial de hoy, el final de hoy o el final que
/// faltó un día anterior. Los dos últimos muestran cuánto recorrió.
class FormularioKm extends StatefulWidget {
  const FormularioKm({
    super.key,
    required this.paso,
    required this.jornada,
    this.sugerido,
    this.conPasos = false,
    this.guiasPendientes = 0,
    this.onListo,
    this.onAhoraNo,
  });

  final PasoKm paso;
  final JornadaKm jornada;

  /// Sale ya escrito: solo lo confirma.
  final int? sugerido;

  /// Muestra "1 Ayer · 2 Hoy": hoy le toca poner los dos.
  final bool conPasos;

  /// Guías que le quedan sin entregar al cerrar el día.
  final int guiasPendientes;
  final ValueChanged<int>? onListo;

  /// Solo el final de hoy se puede dejar para más tarde.
  final VoidCallback? onAhoraNo;

  @override
  State<FormularioKm> createState() => _FormularioKmState();
}

class _FormularioKmState extends State<FormularioKm> {
  late final _km = TextEditingController(
    text: widget.sugerido == null ? '' : conMiles(widget.sugerido!),
  );
  String? _error;
  bool _enviando = false;

  @override
  void dispose() {
    _km.dispose();
    super.dispose();
  }

  /// El día que se está cerrando (null si es el km inicial).
  RegistroKm? get _registro => switch (widget.paso) {
    PasoKm.finalPendiente => widget.jornada.pendiente,
    PasoKm.finalHoy => widget.jornada.hoy,
    PasoKm.inicial => null,
  };

  Future<void> _guardar({bool confirmado = false}) async {
    if (_enviando) return;
    final km = leerKm(_km.text);
    if (km == null) {
      setState(() => _error = 'Escribe el número que marca el tablero.');
      return;
    }
    final registro = _registro;
    final minimo = registro?.finalKm ?? registro?.inicial;
    if (minimo != null && km < minimo) {
      setState(
        () => _error = registro!.finalKm == null
            ? 'No puede ser menor que el inicial (${conMiles(minimo)} km).'
            : 'Ya pusiste ${conMiles(minimo)} km: solo puede subir. Si te '
                  'equivocaste, avisa al administrador.',
      );
      return;
    }
    setState(() {
      _enviando = true;
      _error = null;
    });
    final appState = context.read<AppState>();
    try {
      if (registro == null) {
        await appState.registrarKmInicial(km, confirmado: confirmado);
      } else {
        await appState.registrarKmFinal(
          registro.dia,
          km,
          confirmado: confirmado,
        );
      }
      widget.onListo?.call(km);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _enviando = false);
      if (e.clave == 'confirmar_km') {
        if (await _confirmar(km, e.mensaje) && mounted) {
          await _guardar(confirmado: true);
        }
        return;
      }
      setState(() => _error = e.mensaje);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'No se pudo guardar. Revisa tu señal e inténtalo '
              'de nuevo.',
        );
      }
    } finally {
      if (mounted && _enviando) setState(() => _enviando = false);
    }
  }

  Future<bool> _confirmar(int km, String motivo) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('¿Está bien ${conMiles(km)} km?'),
          content: Text('$motivo Revisa el tablero.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Corregir'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Sí, está bien'),
            ),
          ],
        ),
      ) ??
      false;

  @override
  Widget build(BuildContext context) {
    final j = widget.jornada;
    final registro = _registro;
    final hoy = nombreDia(j.dia);
    final pendiente = j.pendiente;
    final deAyer = pendiente != null && esAyer(pendiente.dia, j.dia);
    final km = leerKm(_km.text);
    final guias = widget.guiasPendientes;

    final (titulo, detalle, etiqueta, boton) = switch (widget.paso) {
      PasoKm.inicial => (
        'Kilometraje inicial',
        'Antes de tu primera guía de hoy, $hoy.',
        'KM DEL TABLERO',
        'Empezar mi día',
      ),
      PasoKm.finalPendiente => (
        deAyer
            ? 'Te faltó el km final de ayer'
            : 'Te faltó el km final del ${nombreDia(pendiente!.dia)}',
        'Empezaste en ${conMiles(pendiente.inicial)} km. Ponlo para empezar '
            'hoy.',
        deAyer ? 'KM FINAL DE AYER' : 'KM FINAL DE ESE DÍA',
        'Continuar',
      ),
      PasoKm.finalHoy => (
        'Kilometraje final',
        guias == 0
            ? '¡Entregaste todo! Anota cómo quedó el tablero.'
            : 'Te ${guias == 1 ? 'queda 1 guía' : 'quedan $guias guías'} sin '
                  'entregar: ${guias == 1 ? 'seguirá' : 'seguirán'} en tu '
                  'lista.',
        'KM DEL TABLERO',
        'Cerrar mi día',
      ),
    };

    final nota = switch (widget.paso) {
      PasoKm.inicial when widget.sugerido != null =>
        'Es el mismo de tu último día. Si el tablero marca otro, cámbialo.',
      PasoKm.inicial when j.ultimoKm != null =>
        '${esAyer(j.ultimoDia!, j.dia) ? 'Ayer' : 'El ${nombreDia(j.ultimoDia!)}'} '
            'terminaste en ${conMiles(j.ultimoKm!)} km',
      _ => null,
    };

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
          children: [
            if (widget.conPasos) ...[
              _Pasos(
                primero: _diaAnterior(pendiente?.dia ?? j.ultimoDia, j.dia),
                enElPrimero: widget.paso == PasoKm.finalPendiente,
              ),
              const SizedBox(height: 20),
            ],
            Text(titulo, style: Ipesa.titulo(26).copyWith(height: 1.15)),
            const SizedBox(height: 6),
            Text(
              detalle,
              style: const TextStyle(fontSize: 17, color: Ipesa.etiqueta),
            ),
            const SizedBox(height: 22),
            Text(
              etiqueta,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.3,
                color: Ipesa.textoSuave,
              ),
            ),
            const SizedBox(height: 6),
            TextField(
              controller: _km,
              enabled: !_enviando,
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.done,
              inputFormatters: const [FormatoKm()],
              style: Ipesa.titulo(28),
              onChanged: (_) => setState(() => _error = null),
              onSubmitted: (_) => _guardar(),
              decoration: InputDecoration(
                hintText: 'Ej. 84 320',
                hintStyle: Ipesa.titulo(28, color: const Color(0xFFA3AAA6)),
                suffixText: 'km',
                suffixStyle: const TextStyle(
                  fontFamily: Ipesa.fuenteTexto,
                  fontSize: 17,
                  color: Ipesa.textoSuave,
                ),
                errorText: _error,
                errorMaxLines: 4,
                errorStyle: const TextStyle(fontSize: 15),
                enabledBorder: const OutlineInputBorder(
                  borderRadius: BorderRadius.all(Radius.circular(Ipesa.radio)),
                  borderSide: BorderSide(color: Ipesa.negro, width: 1.5),
                ),
              ),
            ),
            if (nota != null) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  border: Border(
                    left: BorderSide(color: Ipesa.verde, width: 4),
                  ),
                ),
                child: Text(nota, style: const TextStyle(fontSize: 15.5)),
              ),
            ],
            if (registro != null && km != null && km >= registro.inicial) ...[
              const SizedBox(height: 16),
              _Recorrido(
                titulo: widget.paso == PasoKm.finalHoy
                    ? 'HOY RECORRISTE'
                    : 'ESE DÍA RECORRISTE',
                desde: registro.inicial,
                hasta: km,
              ),
            ],
            const SizedBox(height: 18),
            FilledButton(
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(60),
                textStyle: Ipesa.titulo(18),
              ),
              onPressed: _enviando ? null : _guardar,
              child: _enviando
                  ? const SizedBox.square(
                      dimension: 24,
                      child: CircularProgressIndicator(strokeWidth: 3),
                    )
                  : Text(boton),
            ),
            if (widget.onAhoraNo != null) ...[
              const SizedBox(height: 12),
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(60),
                  backgroundColor: Colors.white,
                  textStyle: Ipesa.titulo(18),
                ),
                onPressed: _enviando ? null : widget.onAhoraNo,
                child: const Text('Todavía no termino'),
              ),
            ],
            const SizedBox(height: 16),
            Text(
              widget.paso == PasoKm.finalHoy
                  ? 'Si no lo pones hoy, mañana te lo pedirá antes de empezar.'
                  : 'Es obligatorio: sin esto no puedes subir ni entregar '
                        'guías.',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 14.5, color: Ipesa.textoSuave),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Ayer", o "Viernes 19" si fue antes.
String _diaAnterior(String? dia, String hoy) {
  if (dia == null || esAyer(dia, hoy)) return 'Ayer';
  final nombre = nombreDia(dia);
  return nombre[0].toUpperCase() + nombre.substring(1);
}

/// "1 Ayer · 2 Hoy".
class _Pasos extends StatelessWidget {
  const _Pasos({required this.primero, required this.enElPrimero});

  final String primero;
  final bool enElPrimero;

  @override
  Widget build(BuildContext context) {
    Widget paso(String texto, bool activo) => Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: activo ? Ipesa.negro : Ipesa.borde,
          borderRadius: BorderRadius.circular(Ipesa.radio),
        ),
        child: Text(
          texto,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 14.5,
            fontWeight: FontWeight.w700,
            color: activo ? Colors.white : Ipesa.textoSuave,
          ),
        ),
      ),
    );
    return Row(
      children: [
        paso('1 · $primero', enElPrimero),
        const SizedBox(width: 8),
        paso('2 · Hoy', !enElPrimero),
      ],
    );
  }
}

class _Recorrido extends StatelessWidget {
  const _Recorrido({
    required this.titulo,
    required this.desde,
    required this.hasta,
  });

  final String titulo;
  final int desde;
  final int hasta;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: Ipesa.negro,
      borderRadius: BorderRadius.circular(Ipesa.radio),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          titulo,
          style: const TextStyle(
            fontSize: 12.5,
            letterSpacing: 1.2,
            color: Ipesa.suaveSobreNegro,
          ),
        ),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            '${conMiles(hasta - desde)} km',
            style: Ipesa.titulo(38, color: Ipesa.verde),
          ),
        ),
        Text(
          'De ${conMiles(desde)} a ${conMiles(hasta)}',
          style: const TextStyle(fontSize: 14, color: Ipesa.suaveSobreNegro),
        ),
      ],
    ),
  );
}

/// Debajo de la cabecera, durante el día: el km inicial y el botón para
/// cerrar; ya cerrado, cuánto recorrió.
class BarraKm extends StatelessWidget {
  const BarraKm({super.key, required this.hoy, required this.onCerrar});

  final RegistroKm hoy;
  final VoidCallback onCerrar;

  @override
  Widget build(BuildContext context) {
    final recorrido = hoy.recorrido;
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 10, 16, 10),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: Ipesa.borde)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  recorrido == null
                      ? 'KM INICIAL · ${hoy.horaInicial}'
                      : 'HOY RECORRISTE',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    letterSpacing: 1,
                    color: Ipesa.textoSuave,
                  ),
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    recorrido == null
                        ? conMiles(hoy.inicial)
                        : '${conMiles(recorrido)} km',
                    style: Ipesa.titulo(22),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          OutlinedButton(
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 46),
              padding: const EdgeInsets.symmetric(horizontal: 14),
            ),
            onPressed: onCerrar,
            // Cerró y siguió manejando: puede subir el final.
            child: Text(recorrido == null ? 'Cerrar mi día' : 'Actualizar'),
          ),
        ],
      ),
    );
  }
}
