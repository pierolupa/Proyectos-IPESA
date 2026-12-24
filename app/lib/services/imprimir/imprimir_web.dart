import 'dart:js_interop';

import 'package:web/web.dart' as web;

/// Abre [html] en otra pestaña y la manda a imprimir. false si el navegador
/// no dejó abrirla. Se llama en el mismo toque: si no, la bloquea.
bool imprimirHtml(String html) {
  final pestana = web.window.open('', '_blank');
  if (pestana == null) return false;
  pestana.document
    ..write(html.toJS)
    ..close();
  pestana.focus();
  pestana.print();
  return true;
}
