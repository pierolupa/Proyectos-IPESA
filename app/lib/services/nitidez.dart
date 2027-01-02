import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

/// Si una foto está borrosa, medido en el celular: así no se gasta una
/// lectura de la IA. Es la varianza del Laplaciano sobre una copia chica (una
/// foto nítida tiene bordes fuertes), como en el sistema anterior.
class Nitidez {
  static const _ancho = 320;
  static const minima = 35.0;

  /// Los tests lo reemplazan (ahí las imágenes no se abren solas).
  @visibleForTesting
  static Future<double?> Function(Uint8List foto) medir = _medir;

  /// Una imagen que no se puede abrir aquí no se bloquea: la ve la IA.
  static Future<bool> borrosa(Uint8List foto) async {
    final n = await medir(foto);
    return n != null && n < minima;
  }

  static Future<double?> _medir(Uint8List foto) async {
    try {
      final codec = await ui.instantiateImageCodec(foto, targetWidth: _ancho);
      final imagen = (await codec.getNextFrame()).image;
      codec.dispose();
      final datos = await imagen.toByteData();
      final (w, h) = (imagen.width, imagen.height);
      imagen.dispose();
      return datos == null ? null : varianza(datos.buffer.asUint8List(), w, h);
    } catch (_) {
      return null;
    }
  }

  /// [rgba]: 4 bytes por punto.
  @visibleForTesting
  static double? varianza(Uint8List rgba, int w, int h) {
    if (w < 3 || h < 3) return null;
    final gris = Float32List(w * h);
    for (var i = 0; i < gris.length; i++) {
      gris[i] =
          0.299 * rgba[4 * i] +
          0.587 * rgba[4 * i + 1] +
          0.114 * rgba[4 * i + 2];
    }
    var suma = 0.0, cuadrados = 0.0;
    for (var y = 1; y < h - 1; y++) {
      for (var x = 1; x < w - 1; x++) {
        final i = y * w + x;
        final l =
            gris[i - 1] + gris[i + 1] + gris[i - w] + gris[i + w] - 4 * gris[i];
        suma += l;
        cuadrados += l * l;
      }
    }
    final n = (w - 2) * (h - 2);
    final media = suma / n;
    return cuadrados / n - media * media;
  }
}
