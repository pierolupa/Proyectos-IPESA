import 'despacho.dart';
import 'estado_guia.dart';
import 'guia.dart';
import 'linea_tiempo.dart';

/// Sobre qué fecha se aplica el rango del rastreo.
enum CampoFecha {
  salida('Fecha de salida'),
  entrega('Fecha de entrega');

  const CampoFecha(this.etiqueta);
  final String etiqueta;
}

/// Filtros de la vista "Rastreo de guías" del equipo comercial. Los textos
/// se buscan sin importar mayúsculas ni espacios; las fechas son días
/// completos (desde el inicio de `desde` hasta el final de `hasta`).
class FiltrosRastreo {
  const FiltrosRastreo({
    this.numeroGuia = '',
    this.cliente = '',
    this.numeroEntrega = '',
    this.numeroPedido = '',
    this.grupo,
    this.campoFecha = CampoFecha.salida,
    this.desde,
    this.hasta,
  });

  final String numeroGuia;
  final String cliente;
  final String numeroEntrega;
  final String numeroPedido;
  final GrupoEstado? grupo;
  final CampoFecha campoFecha;
  final DateTime? desde;
  final DateTime? hasta;

  bool get tieneRango => desde != null && hasta != null;

  /// Los mismos filtros con otro estado (null = todos).
  FiltrosRastreo conGrupo(GrupoEstado? nuevo) => FiltrosRastreo(
    numeroGuia: numeroGuia,
    cliente: cliente,
    numeroEntrega: numeroEntrega,
    numeroPedido: numeroPedido,
    grupo: nuevo,
    campoFecha: campoFecha,
    desde: desde,
    hasta: hasta,
  );

  static String _normalizar(String texto) =>
      texto.toLowerCase().replaceAll(RegExp(r'\s+'), '');

  /// Los pedidos y entregas se imprimen con ceros de relleno ("0188169878")
  /// y en unas hojas se guardan sin ellos: se buscan sin los ceros.
  static String _sinCeros(String buscado) =>
      buscado.trim().replaceFirst(RegExp(r'^0+(?=\d)'), '');

  static bool _contiene(String valor, String buscado) =>
      buscado.trim().isEmpty ||
      _normalizar(valor).contains(_normalizar(buscado));

  /// La fecha de la guía que se compara con el rango (en hora local), o
  /// null si no tiene (p. ej. "fecha de entrega" de una guía aún en ruta).
  DateTime? fechaDe(Guia guia) {
    switch (campoFecha) {
      case CampoFecha.salida:
        return guia.fechaCreacion.toLocal();
      case CampoFecha.entrega:
        if (guia.fechaCierre != null) return guia.fechaCierre!.toLocal();
        return guia.estado.esFinal ? guia.fechaActualizacion.toLocal() : null;
    }
  }

  bool acepta(Guia guia) {
    if (!_contiene(guia.numeroGuia, numeroGuia)) return false;
    if (!_contiene(guia.destinatario, cliente)) return false;
    if (!_contiene(guia.numeroEntrega, _sinCeros(numeroEntrega))) return false;
    if (!_contiene(guia.numeroPedido, _sinCeros(numeroPedido))) return false;
    if (grupo != null && guia.estado.grupo != grupo) return false;
    if (tieneRango) {
      final fecha = fechaDe(guia);
      if (fecha == null) return false;
      final inicio = DateTime(desde!.year, desde!.month, desde!.day);
      final fin = DateTime(hasta!.year, hasta!.month, hasta!.day + 1);
      if (fecha.isBefore(inicio) || !fecha.isBefore(fin)) return false;
    }
    return true;
  }

  /// Un despacho (Ate o Santa Clara) pasa los filtros de texto y la fecha de
  /// salida (no tiene estado ni entrega: con un estado elegido no entra).
  bool aceptaDespacho(Despacho d) {
    if (!_contiene(d.numeroGuia, numeroGuia)) return false;
    if (!_contiene(d.cliente, cliente)) return false;
    if (!_contiene(d.numeroEntrega, _sinCeros(numeroEntrega))) return false;
    if (!_contiene(d.numeroPedido, _sinCeros(numeroPedido))) return false;
    if (grupo != null || campoFecha != CampoFecha.salida) return false;
    if (tieneRango) {
      final fecha = d.fecha.toLocal();
      final inicio = DateTime(desde!.year, desde!.month, desde!.day);
      final fin = DateTime(hasta!.year, hasta!.month, hasta!.day + 1);
      if (fecha.isBefore(inicio) || !fecha.isBefore(fin)) return false;
    }
    return true;
  }

  /// Despachos que pasan los filtros, del más reciente al más antiguo.
  List<Despacho> aplicarDespachos(Iterable<Despacho> despachos) =>
      despachos.where(aceptaDespacho).toList()
        ..sort((a, b) => b.fecha.compareTo(a.fecha));

  /// Lo que encuentra la búsqueda: las guías y los despachos sueltos. Un
  /// despacho que siguió en la app cuenta como esa guía, no aparte.
  ({List<Guia> guias, List<Despacho> despachos}) buscar(
    Iterable<Guia> guias,
    Iterable<Despacho> despachos,
  ) {
    final union = unirDespachos(guias, despachos);
    final encontradas = aplicar(guias);
    final claves = {for (final g in encontradas) g.clave};
    // También la guía cuyo despacho es el que coincide.
    for (final g in guias) {
      if (!claves.contains(g.clave) &&
          (union.deGuia[g.clave]?.any(aceptaDespacho) ?? false)) {
        encontradas.add(g);
      }
    }
    // Una guía que salió por dos hojas es una sola: la última salida (las
    // demás están en su línea de tiempo).
    final vistas = <String>{};
    return (
      guias: encontradas,
      despachos: [
        for (final d in aplicarDespachos(union.sueltos))
          if (vistas.add(d.numeroGuia.trim().toUpperCase())) d,
      ],
    );
  }

  /// Guías que pasan los filtros, de la más reciente a la más antigua.
  List<Guia> aplicar(Iterable<Guia> guias) {
    final lista = guias.where(acepta).toList();
    lista.sort((a, b) {
      final fa = fechaDe(a) ?? a.fechaActualizacion;
      final fb = fechaDe(b) ?? b.fechaActualizacion;
      return fb.compareTo(fa);
    });
    return lista;
  }
}
