import 'package:flutter/material.dart';

import '../models/estado_guia.dart';
import '../theme.dart';

/// El estado de una guía: siempre negro con el texto en blanco; lo único
/// que cambia es el nombre.
class EtiquetaEstado extends StatelessWidget {
  const EtiquetaEstado(this.texto, {super.key});

  final String texto;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
    decoration: BoxDecoration(
      color: Ipesa.negro,
      borderRadius: BorderRadius.circular(Ipesa.radio),
    ),
    child: Text(
      texto,
      style: const TextStyle(
        color: Colors.white,
        fontWeight: FontWeight.w700,
        fontSize: 12.5,
      ),
    ),
  );
}

class EstadoBadge extends StatelessWidget {
  const EstadoBadge({super.key, required this.estado, this.custodia = false});

  final EstadoGuia estado;

  /// En ruta pero en custodia del transportista (ver Guia.enCustodia).
  final bool custodia;

  @override
  // Align evita que se estire a todo el ancho dentro de listas.
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    widthFactor: 1,
    heightFactor: 1,
    child: EtiquetaEstado(custodia ? 'En custodia' : estado.etiqueta),
  );
}
