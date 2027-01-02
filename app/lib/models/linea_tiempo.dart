import 'despacho.dart';
import 'estado_guia.dart';
import 'guia.dart';

/// El número de guía sin espacios y en mayúsculas, para comparar.
String numeroComparable(String numero) =>
    numero.replaceAll(RegExp(r'\s+'), '').toUpperCase();

/// Une cada despacho de las hojas externas (Ate, Santa Clara) con la tarea
/// de la app que lo continúa (el transportista la escaneó o un almacén la
/// recepcionó), para mostrarlos como una sola guía y no como dos: `deGuia`
/// va por [Guia.clave]. Los que nadie registró después quedan en `sueltos`.
({Map<String, List<Despacho>> deGuia, List<Despacho> sueltos}) unirDespachos(
  Iterable<Guia> guias,
  Iterable<Despacho> despachos,
) {
  final numeros = {for (final d in despachos) numeroComparable(d.numeroGuia)};
  final tareas = <String, List<Guia>>{};
  for (final g in guias) {
    final n = numeroComparable(g.numeroGuia);
    if (numeros.contains(n)) (tareas[n] ??= []).add(g);
  }
  final deGuia = <String, List<Despacho>>{};
  final sueltos = <Despacho>[];
  for (final d in despachos) {
    final g = _tareaDe(d, tareas[numeroComparable(d.numeroGuia)] ?? const []);
    if (g == null) {
      sueltos.add(d);
    } else {
      (deGuia[g.clave] ??= []).add(d);
    }
  }
  for (final lista in deGuia.values) {
    lista.sort((a, b) => a.fecha.compareTo(b.fecha));
  }
  return (deGuia: deGuia, sueltos: sueltos);
}

/// La tarea que continúa el despacho [d], entre las de su mismo número.
Guia? _tareaDe(Despacho d, List<Guia> tareas) {
  // La que el almacén tenía pendiente y cerró con ese mismo traslado.
  for (final g in tareas) {
    if (_cerradaPor(g, d)) return g;
  }
  // La primera que salió o se recepcionó después del despacho (tras un
  // rechazo la guía vuelve a salir: cada despacho va con su salida).
  Guia? siguiente;
  DateTime? cuando;
  for (final g in tareas) {
    for (final f in [g.fechaCreacion, ?g.recepcionFecha]) {
      if (f.isBefore(d.fecha)) continue;
      if (cuando == null || f.isBefore(cuando)) {
        siguiente = g;
        cuando = f;
      }
    }
  }
  if (siguiente != null) return siguiente;
  // O la que el transportista escaneó ese día un poco antes de que el
  // almacén la anotara, si aún no se cerraba.
  for (final g in tareas) {
    final cierre =
        g.fechaCierre ?? (g.estado.esCerrada ? g.fechaActualizacion : null);
    if (_diaPeru(g.fechaCreacion) != _diaPeru(d.fecha)) continue;
    if (cierre != null && cierre.isBefore(d.fecha)) continue;
    if (siguiente == null || g.fechaCreacion.isAfter(siguiente.fechaCreacion)) {
      siguiente = g;
    }
  }
  return siguiente;
}

/// ¿El traslado [d] es el que cerró la tarea [g]? (Se guardan a la vez.)
bool _cerradaPor(Guia g, Despacho d) =>
    d.esTraslado &&
    g.estado == EstadoGuia.despachado &&
    (g.fechaCierre ?? g.fechaActualizacion).difference(d.fecha).abs() <
        const Duration(minutes: 2);

/// El traslado con el que se cerró la tarea [g], si está en [salidas].
Despacho? trasladoDe(Guia g, Iterable<Despacho> salidas) {
  for (final d in salidas) {
    if (_cerradaPor(g, d)) return d;
  }
  return null;
}

DateTime _diaPeru(DateTime f) {
  final peru = f.toUtc().subtract(const Duration(hours: 5));
  return DateTime.utc(peru.year, peru.month, peru.day);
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
  final n = numeroComparable(numero);
  final salidas = despachos
      .where((d) => numeroComparable(d.numeroGuia) == n)
      .toList();
  final tareas = guias.where((g) => numeroComparable(g.numeroGuia) == n);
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
            if (d.esTraslado) ...[
              // En un consolidado son del lote entero, no de esta guía.
              if (d.consolidado.isEmpty) ...[
                ('Bultos', d.bultosTexto),
                ('Peso', d.pesoTexto),
                ('Volumen', d.volumenTexto),
              ],
              ('Destino', d.destino),
              ('Lo lleva hasta', d.loLlevaHasta),
            ],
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
  final despachada = g.estado == EstadoGuia.despachado;
  // Una recepción sin tarea toma la fecha del despacho: ese paso ya está.
  final repetida =
      g.soloRecepcion &&
      salidas.any((d) => d.fecha.isAtSameMomentAs(g.fechaCreacion));
  if (!g.sinSalida && !repetida && !despachada) {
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
            if (enAgencia(g) && g.agenciaPaga.isNotEmpty)
              ('Paga la agencia', g.agenciaPaga),
            ('Transportista', g.transportista),
            if (foto == null) ('Foto', 'Esta entrega no tiene foto guardada'),
          ],
          nota: g.observacionEntrega.isEmpty
              ? ''
              : 'Observación: ${g.observacionEntrega}',
        ),
      );
    case EstadoGuia.despachado:
      // Ya está el paso del traslado, con sus bultos y su peso.
      if (trasladoDe(g, salidas) != null) return;
      yield (
        cierre,
        PasoGuia(
          tipo: TipoPaso.despacho,
          titulo: 'Despachada',
          fecha: cierre,
          resumen: 'Con ${g.transporteCarga}',
          datos: [
            ('Salió de', origen),
            ('Transporte', g.transporteCarga),
            ('Destino', g.destino),
            ('Despachó', g.transportista),
          ],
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
