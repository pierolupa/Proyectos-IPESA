import 'despacho.dart';
import 'estado_guia.dart';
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

enum TipoPaso {
  despacho,
  salida,
  transbordo,
  custodia,
  trasbordo,
  sucursal,
  recepcion,
  rechazo,
  entrega,
  porEntregar,
}

/// Un momento de la guía en su línea de tiempo.
class PasoGuia {
  const PasoGuia({
    required this.tipo,
    required this.titulo,
    this.fecha,
    this.conHora = true,
    this.resumen = '',
    this.datos = const [],
    this.nota = '',
    this.foto,
  });

  final TipoPaso tipo;
  final String titulo;

  /// null si no se guarda cuándo pasó (transbordo) o si todavía no pasa.
  final DateTime? fecha;
  final bool conHora;

  /// Lo que se lee sin abrirlo: dónde o quién.
  final String resumen;

  /// Lo que se ve al tocarlo: (etiqueta, valor).
  final List<(String, String)> datos;

  /// El motivo del rechazo, la observación de la entrega…
  final String nota;

  /// La tarea cuya foto se tomó en este paso (null si no tiene). Cada tramo
  /// guarda la suya: hasta la sucursal una y hasta el cliente otra.
  final Guia? foto;

  bool get pendiente => tipo == TipoPaso.porEntregar;
}

/// Todo lo que pasó con la guía [numero], en orden: lo que dicen las hojas
/// de despachos y cada tarea que se registró con ese número (tras un
/// rechazo, la misma guía se registra otra vez). Solo usa lo que está
/// guardado: nada se supone. [lugarEntrega] dice dónde se entregó y
/// [enAgencia], si fue en una agencia.
List<PasoGuia> pasosDeGuia(
  String numero,
  Iterable<Guia> guias,
  Iterable<Despacho> despachos, {
  required String Function(Guia) lugarEntrega,
  required bool Function(Guia) enAgencia,
}) {
  final n = _numero(numero);
  final salidas = despachos.where((d) => _numero(d.numeroGuia) == n).toList();
  final tareas = guias.where((g) => _numero(g.numeroGuia) == n);
  // (momento para ordenar, paso)
  final pasos = <(DateTime, PasoGuia)>[
    for (final d in salidas)
      (
        d.fecha,
        PasoGuia(
          tipo: TipoPaso.despacho,
          titulo: 'Despachada',
          fecha: d.fecha,
          conHora: d.tieneHora,
          resumen: d.transporte.isEmpty ? d.almacen : 'Con ${d.transporte}',
          datos: [
            ('Salió de', d.almacen),
            ('Transporte', d.transporte),
            ('Registrada en', d.hoja),
          ],
        ),
      ),
    for (final g in tareas)
      ..._pasosDeTarea(g, salidas, lugarEntrega, enAgencia),
  ];
  // Orden estable: a la misma hora, como se agregaron.
  final orden = List.generate(pasos.length, (i) => i)
    ..sort((a, b) {
      final c = pasos[a].$1.compareTo(pasos[b].$1);
      return c != 0 ? c : a - b;
    });
  final lista = [for (final i in orden) pasos[i].$2];
  // Lo que falta va siempre al final.
  return [
    ...lista.where((p) => !p.pendiente),
    ...lista.where((p) => p.pendiente).take(1),
  ];
}

Iterable<(DateTime, PasoGuia)> _pasosDeTarea(
  Guia g,
  List<Despacho> salidas,
  String Function(Guia) lugarEntrega,
  bool Function(Guia) enAgencia,
) sync* {
  final origen = g.salioDe;
  // Una recepción sin tarea toma la fecha del despacho: ese paso ya está.
  final repetida =
      g.soloRecepcion &&
      salidas.any((d) => d.fecha.isAtSameMomentAs(g.fechaCreacion));
  if (!g.sinSalida && !repetida) {
    final lleva = g.transbordoAceptado && g.transbordoDe.isNotEmpty
        ? g.transbordoDe
        : g.transportista;
    yield (
      g.fechaCreacion,
      PasoGuia(
        tipo: TipoPaso.salida,
        titulo: 'Salió',
        fecha: g.fechaCreacion,
        resumen: lleva,
        datos: [('Salió de', origen), ('Transportista', lleva)],
      ),
    );
  }
  if (g.transbordoAceptado && g.transbordoDe.isNotEmpty) {
    yield (
      g.fechaCreacion,
      PasoGuia(
        tipo: TipoPaso.transbordo,
        titulo: 'Transbordo',
        resumen: 'A ${g.transportista}',
        datos: [('La pasó', g.transbordoDe), ('La recibió', g.transportista)],
      ),
    );
  }
  if (g.custodiaDesde case final f?) {
    yield (
      f,
      PasoGuia(
        tipo: TipoPaso.custodia,
        titulo: 'En custodia',
        fecha: f,
        resumen: g.transportista,
        datos: [('La tiene', g.transportista)],
        nota: 'Se quedó con la mercadería para entregarla al día siguiente.',
      ),
    );
  }
  if (g.recepcionFecha case final f?) {
    yield (
      f,
      PasoGuia(
        tipo: TipoPaso.recepcion,
        titulo: 'Recepcionada',
        fecha: f,
        resumen: g.recepcionPor,
        datos: [('Almacén', g.recepcionPor)],
      ),
    );
  }
  final cierre = g.fechaCierre ?? g.fechaActualizacion;
  final foto = g.tieneFotoEntrega ? g : null;
  switch (g.estado) {
    case EstadoGuia.enProcesoTrasbordo:
      yield (
        g.fechaActualizacion,
        PasoGuia(
          tipo: TipoPaso.trasbordo,
          foto: foto,
          titulo: 'En trasbordo',
          fecha: g.fechaActualizacion,
          resumen: 'A ${g.destino}',
          datos: [('Destino', g.destino), ('Transportista', g.transportista)],
        ),
      );
    case EstadoGuia.recepcionSucursal:
      if (g.soloRecepcion) return;
      yield (
        g.fechaActualizacion,
        PasoGuia(
          tipo: TipoPaso.sucursal,
          foto: foto,
          titulo: 'En sucursal',
          fecha: g.fechaActualizacion,
          resumen: g.destino,
          datos: [('Sucursal', g.destino), ('Transportista', g.transportista)],
        ),
      );
    case EstadoGuia.rechazado:
      yield (
        cierre,
        PasoGuia(
          tipo: TipoPaso.rechazo,
          foto: foto,
          titulo: 'Rechazada',
          fecha: cierre,
          resumen: g.transportista,
          datos: [
            (
              'Motivo',
              g.motivoRechazo.isEmpty ? 'No se anotó' : g.motivoRechazo,
            ),
            ('Transportista', g.transportista),
          ],
        ),
      );
    case EstadoGuia.entregado || EstadoGuia.finalizado:
      yield (
        cierre,
        PasoGuia(
          tipo: TipoPaso.entrega,
          foto: foto,
          titulo: enAgencia(g) ? 'Entregada en agencia' : 'Entregada',
          fecha: cierre,
          resumen: enAgencia(g) ? g.agenciaRazonSocial : lugarEntrega(g),
          datos: [
            ('Entregada en', lugarEntrega(g)),
            ('Transportista', g.transportista),
            if (foto == null) ('Foto', 'Esta entrega no tiene foto guardada'),
          ],
          nota: g.observacionEntrega.isEmpty
              ? ''
              : 'Observación: ${g.observacionEntrega}',
        ),
      );
    case EstadoGuia.enRuta:
      break;
  }
  if (!g.estado.esCerrada) {
    yield (
      g.fechaActualizacion,
      const PasoGuia(
        tipo: TipoPaso.porEntregar,
        titulo: 'Por entregar',
        resumen: 'Aún en camino',
      ),
    );
  }
}
