import 'despacho.dart';
import 'guia.dart';

String _numero(String numero) =>
    numero.replaceAll(RegExp(r'\s+'), '').toUpperCase();

/// Une cada despacho de las hojas externas (Ate, Santa Clara) con la guía
/// que un almacén recepcionó después, para mostrarlos como una sola guía
/// que continúa y no como dos: `deGuia` va por [Guia.clave]. Los que nadie
/// ha recepcionado quedan en `sueltos`.
({Map<String, List<Despacho>> deGuia, List<Despacho> sueltos}) unirDespachos(
  Iterable<Guia> guias,
  Iterable<Despacho> despachos,
) {
  final recibidas = <String, List<Guia>>{};
  for (final g in guias) {
    if (g.recepcionada) (recibidas[_numero(g.numeroGuia)] ??= []).add(g);
  }
  for (final lista in recibidas.values) {
    lista.sort((a, b) => a.recepcionFecha!.compareTo(b.recepcionFecha!));
  }
  final deGuia = <String, List<Despacho>>{};
  final sueltos = <Despacho>[];
  for (final d in despachos) {
    // La primera recepción después de ese despacho.
    final llegada = recibidas[_numero(d.numeroGuia)]
        ?.where((g) => !g.recepcionFecha!.isBefore(d.fecha))
        .firstOrNull;
    if (llegada == null) {
      sueltos.add(d);
    } else {
      (deGuia[llegada.clave] ??= []).add(d);
    }
  }
  for (final lista in deGuia.values) {
    lista.sort((a, b) => a.fecha.compareTo(b.fecha));
  }
  return (deGuia: deGuia, sueltos: sueltos);
}
