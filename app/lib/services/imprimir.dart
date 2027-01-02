// Imprimir una página: implementación real solo en web; en los tests (VM) no
// hace nada.
export 'imprimir/imprimir_stub.dart'
    if (dart.library.js_interop) 'imprimir/imprimir_web.dart';
