// Qué versión de la app está abierta y cuál está publicada: solo en web; en
// los tests (VM) se usa un stub que no hace nada.
export 'version/version_stub.dart'
    if (dart.library.js_interop) 'version/version_web.dart';
