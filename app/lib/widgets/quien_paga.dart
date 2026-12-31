import 'package:flutter/material.dart';

import '../theme.dart';

/// Quién paga el envío por agencia, tal como se guarda en la hoja: el
/// emisor (quien envía, y lo paga al dejarlo) o el receptor (quien recibe).
const pagadoresAgencia = ['Emisor', 'Receptor'];

/// "¿Quién paga la agencia?": un toque en Emisor o Receptor.
class QuienPaga extends StatelessWidget {
  const QuienPaga({
    super.key,
    required this.elegido,
    required this.onElegir,
    this.compacto = false,
  });

  /// Vacío si aún no responde.
  final String elegido;

  /// Null: no se puede cambiar (se está enviando).
  final ValueChanged<String>? onElegir;

  /// Más bajo, para la lista de Entrega inteligente.
  final bool compacto;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '¿Quién paga la agencia?',
          style: TextStyle(
            fontSize: compacto ? 13.5 : 15.5,
            fontWeight: FontWeight.w700,
            color: Ipesa.texto,
          ),
        ),
        SizedBox(height: compacto ? 6 : 8),
        Row(
          children: [
            for (final (i, quien) in pagadoresAgencia.indexed) ...[
              if (i > 0) const SizedBox(width: 10),
              Expanded(child: _boton(quien)),
            ],
          ],
        ),
      ],
    );
  }

  Widget _boton(String quien) {
    final si = quien == elegido;
    return Semantics(
      selected: si,
      child: OutlinedButton(
        onPressed: onElegir == null ? null : () => onElegir!(quien),
        style: OutlinedButton.styleFrom(
          minimumSize: Size.fromHeight(compacto ? 50 : 56),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          backgroundColor: si ? Ipesa.negro : Colors.white,
          foregroundColor: si ? Colors.white : Ipesa.texto,
          disabledBackgroundColor: si ? Ipesa.negro : null,
          disabledForegroundColor: si ? Colors.white : null,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(quien),
            Text(
              quien == pagadoresAgencia.first
                  ? 'Paga quien envía'
                  : 'Paga quien recibe',
              style: const TextStyle(
                fontFamily: Ipesa.fuenteTexto,
                fontSize: 12.5,
                fontWeight: FontWeight.w400,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
