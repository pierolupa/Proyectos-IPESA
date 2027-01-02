import 'package:flutter/material.dart';

import '../theme.dart';

/// En qué orden se ven las fotos: cuando terminan de leerse, primero las que
/// hay que revisar. No cambia después, para que no se muevan mientras se
/// corrigen.
class OrdenRevision<T> {
  var _orden = <T>[];
  bool _pendiente = false;

  /// Hay fotos nuevas: se vuelve a ordenar cuando terminen de leerse.
  void alAgregar() => _pendiente = true;

  void ordenar(
    List<T> fotos, {
    required bool leyendo,
    required bool Function(T) revisar,
  }) {
    if (!_pendiente || leyendo) return;
    _pendiente = false;
    // Ya está escribiendo en una: que no se le mueva.
    if (FocusManager.instance.primaryFocus?.context?.widget is EditableText) {
      return;
    }
    final primero = {
      for (final f in fotos)
        if (revisar(f)) f,
    };
    _orden = [
      ...primero,
      for (final f in fotos)
        if (!primero.contains(f)) f,
    ];
  }

  /// [fotos] en ese orden. Las nuevas, donde estaban: al final o, si
  /// [nuevasPrimero], arriba.
  List<T> ver(List<T> fotos, {bool nuevasPrimero = false}) {
    final nuevas = [
      for (final f in fotos)
        if (!_orden.contains(f)) f,
    ];
    return [
      if (nuevasPrimero) ...nuevas,
      for (final f in _orden)
        if (fotos.contains(f)) f,
      if (!nuevasPrimero) ...nuevas,
    ];
  }
}

/// Terminadas las fotos, todo lo que falta de una vez: "Revisa 2 de 5" y por
/// qué. No se muestra si no hay nada que revisar.
class ResumenRevisar extends StatelessWidget {
  const ResumenRevisar({super.key, required this.motivos, required this.de});

  /// Uno por foto: null si está bien.
  final Iterable<String?> motivos;
  final int de;

  @override
  Widget build(BuildContext context) {
    final cuantos = <String, int>{};
    for (final m in motivos.nonNulls) {
      cuantos[m] = (cuantos[m] ?? 0) + 1;
    }
    if (cuantos.isEmpty) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: Ipesa.segmento),
        borderRadius: BorderRadius.circular(Ipesa.radio),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.error_outline, size: 20, color: Ipesa.atencion),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Revisa ${cuantos.values.reduce((a, b) => a + b)} de $de',
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: Ipesa.texto,
                  ),
                ),
              ),
            ],
          ),
          for (final MapEntry(key: motivo, value: n) in cuantos.entries)
            Padding(
              padding: const EdgeInsets.only(top: 3, left: 28),
              child: Text(
                '$n $motivo',
                style: const TextStyle(fontSize: 15, color: Ipesa.textoSuave),
              ),
            ),
        ],
      ),
    );
  }
}
