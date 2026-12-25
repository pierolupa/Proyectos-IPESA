import 'dart:js_interop';

import 'package:web/web.dart' as web;

const _reiniciada = 'rpa_version_reiniciada';
const _avisar = 'rpa_version_avisar';

/// La versión es la huella (ETag) de main.dart.js, el programa de la app:
/// cambia solo cuando se publica una app distinta. No hay que numerar nada
/// al publicar.
class VersionApp {
  /// La que está abierta: la copia que guardó el navegador al cargarla.
  static Future<String?> abierta() => _huella('force-cache');

  /// La que tiene el servidor ahora.
  static Future<String?> publicada() => _huella('no-store');

  static Future<String?> _huella(String cache) async {
    try {
      final res = await web.window
          .fetch(
            'main.dart.js'.toJS,
            web.RequestInit(method: 'HEAD', cache: cache),
          )
          .toDart;
      if (!res.ok) return null;
      // Comprimido o no, es el mismo archivo: "W/" no cuenta.
      final huella = (res.headers.get('etag') ?? '')
          .replaceFirst('W/', '')
          .replaceAll('"', '');
      return huella.isEmpty ? null : huella;
    } catch (_) {
      // Sin señal: se mira en la próxima.
      return null;
    }
  }

  /// Vuelve a cargar la página para abrir [version]. Una sola vez por
  /// versión: si algo saliera mal, no se queda reiniciando sin parar.
  static bool reiniciar(String version) {
    try {
      final memoria = web.window.sessionStorage;
      if (memoria.getItem(_reiniciada) == version) return false;
      memoria.setItem(_reiniciada, version);
      memoria.setItem(_avisar, '1');
    } catch (_) {
      // Sin dónde anotarlo no hay cómo evitar repetirlo: no se reinicia.
      return false;
    }
    web.window.location.reload();
    return true;
  }

  /// ¿Se acaba de reiniciar por una versión nueva? Lo dice una sola vez.
  static bool recienActualizada() {
    try {
      final memoria = web.window.sessionStorage;
      if (memoria.getItem(_avisar) == null) return false;
      memoria.removeItem(_avisar);
      return true;
    } catch (_) {
      return false;
    }
  }
}
