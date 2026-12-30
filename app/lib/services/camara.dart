import 'dart:typed_data';

import 'package:flutter/widgets.dart';

import 'camara/camara_stub.dart'
    if (dart.library.js_interop) 'camara/camara_web.dart'
    as plataforma;

/// La cámara de atrás en vivo, dentro de la app: se queda abierta y cada foto
/// sale al instante, sin pasar por la cámara del celular.
abstract interface class Camara {
  factory Camara() => plataforma.crear();

  /// Pide permiso y la enciende. Falla si no hay cámara o no dieron permiso.
  Future<void> abrir();

  /// Lo que se está viendo. Solo después de [abrir].
  Widget vista();

  /// La foto (JPEG) de lo que se ve ahora; null si todavía no hay imagen.
  Future<Uint8List?> foto({required int ladoMaximo});

  /// Al volver a la app: el celular la apaga mientras está en segundo plano.
  /// false: hay que volver a [abrir]la.
  Future<bool> reanudar();

  void cerrar();
}
