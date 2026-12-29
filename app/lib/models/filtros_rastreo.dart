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

  /// Lo que encuentra la búsqueda, una vez cada guía aunque haya hecho varios
  /// viajes (la llevaron a un almacén y de ahí al cliente, volvió a salir
  /// tras un rechazo…), de la más reciente a la más antigua. Basta que
  /// coincida uno de sus viajes; el estado es el del último. [llegoAlCliente]
  /// dice si una tarea ya terminó fuera de nuestros almacenes.
  List<GuiaEncontrada> buscar(
    Iterable<Guia> guias,
    Iterable<Despacho> despachos, {
    required bool Function(Guia) llegoAlCliente,
  }) {
    final union = unirDespachos(guias, despachos);
    final viajes = conGrupo(null);
    // Por número, la salida más reciente de las que coinciden.
    final fechas = <String, DateTime>{};
    void coincide(String numero, DateTime fecha) {
      final antes = fechas[numero];
      if (antes == null || fecha.isAfter(antes)) fechas[numero] = fecha;
    }

    for (final g in guias) {
      // También la guía cuyo despacho es el que coincide.
      if (viajes.acepta(g) ||
          (union.deGuia[g.clave]?.any(viajes.aceptaDespacho) ?? false)) {
        coincide(numeroComparable(g.numeroGuia), g.fechaCreacion);
      }
    }
    for (final d in union.sueltos.where(viajes.aceptaDespacho)) {
      coincide(numeroComparable(d.numeroGuia), d.fecha);
    }

    final tareas = <String, List<Guia>>{};
    for (final g in guias) {
      final n = numeroComparable(g.numeroGuia);
      if (fechas.containsKey(n)) (tareas[n] ??= []).add(g);
    }
    final sueltos = <String, List<Despacho>>{};
    for (final d in union.sueltos) {
      final n = numeroComparable(d.numeroGuia);
      if (fechas.containsKey(n)) (sueltos[n] ??= []).add(d);
    }
    return [
        for (final MapEntry(key: n, value: fecha) in fechas.entries)
          GuiaEncontrada(
            fecha: fecha,
            tareas: tareas[n] ?? [],
            sueltos: sueltos[n] ?? [],
            deGuia: union.deGuia,
            llegoAlCliente: llegoAlCliente,
          ),
      ].where((e) => grupo == null || e.guia?.estado.grupo == grupo).toList()
      ..sort((a, b) => b.fecha.compareTo(a.fecha));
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

/// Una guía que encontró la búsqueda, con todos sus viajes.
class GuiaEncontrada {
  GuiaEncontrada({
    required this.fecha,
    required this.tareas,
    required this.sueltos,
    required this.deGuia,
    required bool Function(Guia) llegoAlCliente,
  }) {
    tareas.sort((a, b) => a.fechaCreacion.compareTo(b.fechaCreacion));
    sueltos.sort((a, b) => a.fecha.compareTo(b.fecha));
    final tarea = tareas.lastOrNull;
    final suelto = sueltos.lastOrNull;
    // Lo último que pasó. Si ya la tiene el cliente, una hoja de despachos
    // anotada después no la pone otra vez en camino.
    final manda =
        suelto != null &&
        (tarea == null ||
            (!suelto.fecha.isBefore(tarea.fechaCreacion) &&
                !llegoAlCliente(tarea)));
    guia = manda ? null : tarea;
    despacho = manda ? suelto : null;
  }

  /// La salida más reciente de las que coinciden con la búsqueda.
  final DateTime fecha;

  /// Las veces que se registró en la app, en orden.
  final List<Guia> tareas;

  /// Los despachos de otras hojas que nadie registró después, en orden.
  final List<Despacho> sueltos;

  /// Los despachos de otras hojas que continúa cada tarea, por [Guia.clave].
  final Map<String, List<Despacho>> deGuia;

  /// Cómo está ahora: su última tarea o, si salió después por una hoja de
  /// despachos, ese despacho. Siempre hay uno de los dos.
  late final Guia? guia;
  late final Despacho? despacho;

  /// Los despachos de otras hojas que la tarea [g] continúa.
  List<Despacho> salidasDe(Guia g) => deGuia[g.clave] ?? const [];

  bool get recepcionada => tareas.any((g) => g.recepcionada);

  /// Cuántas veces salió (una recepción sin salida no es un viaje).
  int get viajes => tareas.where((g) => !g.sinSalida).length + sueltos.length;

  /// ¿Hay algo más que contar que su último movimiento?
  bool get varias => tareas.length + sueltos.length > 1;
}
