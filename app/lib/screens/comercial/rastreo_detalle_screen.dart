import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../models/despacho.dart';
import '../../models/documento_cliente.dart';
import '../../models/estado_guia.dart';
import '../../models/guia.dart';
import '../../models/linea_tiempo.dart';
import '../../models/tipo_entrega.dart';
import '../../services/guias_api.dart';
import '../../state/app_state.dart';
import '../../theme.dart';
import '../../widgets/escena_ruta.dart';
import '../../widgets/barra_ipesa.dart';
import '../../widgets/aviso_observacion.dart';
import '../../widgets/foto_entrega.dart';
import '../../widgets/linea_tiempo.dart';
import '../../widgets/lugares_sucursal.dart';
import '../../widgets/volver_con_esc.dart';
import '../../widgets/seccion_ubicacion.dart';

/// Desde aquí la guía se abre a lo ancho, en grande y al centro.
bool _enPc(BuildContext context) => MediaQuery.sizeOf(context).width >= 900;

final _fechaHora = DateFormat('dd/MM/yyyy HH:mm');
final _fechaSello = DateFormat('dd/MM/yyyy · HH:mm');

/// La guía que buscó el comercial, "de frente": el número en la portada
/// negra, una hoja con sus datos que se imprime, el sello con el estado y el
/// paisaje con el camión abajo. Solo lectura; se actualiza sola.
class RastreoDetalleScreen extends StatelessWidget {
  const RastreoDetalleScreen({
    super.key,
    required this.numeroGuia,
    this.fechaCreacion,
  }) : despacho = null;

  /// Una guía que solo está en la hoja Despachos Ate: el mismo boleto, con
  /// los datos que hay y el sello DESPACHADO (sin foto ni ubicación).
  RastreoDetalleScreen.despacho(Despacho this.despacho, {super.key})
    : numeroGuia = despacho.numeroGuia,
      fechaCreacion = null;

  final String numeroGuia;
  final Despacho? despacho;

  /// Cuál de las tareas con ese número (la misma guía puede registrarse de
  /// nuevo tras un rechazo).
  final DateTime? fechaCreacion;

  @override
  Widget build(BuildContext context) {
    final despacho = this.despacho;
    final guia = despacho != null
        ? null
        : context.watch<AppState>().buscarEnRastreo(
            numeroGuia,
            fechaCreacion: fechaCreacion,
          );
    final pc = _enPc(context);
    final altoEscena = MediaQuery.sizeOf(context).width < 600 ? 170.0 : 220.0;

    final contenido = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            numeroGuia,
            style: Ipesa.titulo(pc ? 44 : 28, color: Colors.white),
          ),
        ),
        Text(
          'Guía de remisión',
          style: TextStyle(
            fontSize: pc ? 17 : 14,
            color: Ipesa.suaveSobreNegro,
          ),
        ),
        SizedBox(height: pc ? 24 : 16),
        if (despacho != null)
          _Boleto.despacho(despacho)
        else if (guia == null)
          const _NoEncontrada()
        else
          _Boleto(guia: guia),
      ],
    );

    return VolverConEsc(
      child: Scaffold(
        body: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Stack(
                children: [
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: EscenaRuta(alto: altoEscena),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      BarraMarca(
                        inicio: [
                          BotonBarra(
                            ayuda: 'Nueva búsqueda',
                            icono: Icons.arrow_back,
                            onPressed: () => Navigator.of(context).maybePop(),
                          ),
                        ],
                      ),
                      // En la PC la guía queda al centro del espacio entre la
                      // barra y el paisaje, no pegada arriba.
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: pc
                              ? math.max(
                                  0,
                                  constraints.maxHeight -
                                      MediaQuery.paddingOf(context).top -
                                      BarraMarca.alto,
                                )
                              : 0,
                        ),
                        // Sin el recorte, el negro taparía la barra.
                        child: ClipRect(
                          child: Padding(
                            // Solo se reserva el suelo del paisaje: el camión
                            // queda siempre a la vista.
                            padding: EdgeInsets.only(
                              top: 12,
                              bottom: altoEscena - 10,
                            ),
                            child: Center(
                              heightFactor: pc ? null : 1,
                              child: _Portada(
                                alto: pc ? 190 : 114,
                                child: ConstrainedBox(
                                  constraints: BoxConstraints(
                                    maxWidth: pc ? 1180 : 480,
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                    ),
                                    child: contenido,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// El negro detrás del número: cubre todo el ancho desde la barra hasta
/// [alto] px dentro de [child] (un poco debajo del borde de la hoja).
class _Portada extends StatelessWidget {
  const _Portada({required this.alto, required this.child});

  final double alto;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(painter: _PintorPortada(alto), child: child);
}

class _PintorPortada extends CustomPainter {
  const _PintorPortada(this.alto);

  final double alto;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawRect(
    // Sobra hacia arriba y a los lados: lo recorta la pantalla.
    Rect.fromLTRB(-4000, -4000, size.width + 4000, alto),
    Paint()..color = Ipesa.negro,
  );

  @override
  bool shouldRepaint(_PintorPortada anterior) => anterior.alto != alto;
}

class _NoEncontrada extends StatelessWidget {
  const _NoEncontrada();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(Ipesa.radio),
      ),
      child: const Text(
        'Guía no encontrada.',
        textAlign: TextAlign.center,
        style: TextStyle(color: Ipesa.textoSuave),
      ),
    );
  }
}

/// Fecha del despacho, con la hora si la hoja la tiene.
String _salida(Despacho d) =>
    DateFormat(d.tieneHora ? 'dd/MM/yyyy HH:mm' : 'dd/MM/yyyy')
        .format(d.fecha.toLocal());

/// Lo que dice el sello según el estado de la guía.
(String, String) _textoSello(Guia guia) {
  String fecha(DateTime f) => _fechaSello.format(f.toLocal());
  if (guia.soloRecepcion) {
    return ('RECEPCIONADA', fecha(guia.recepcionFecha!));
  }
  if (guia.enCustodia) {
    return ('EN CUSTODIA', 'Desde ${fecha(guia.custodiaDesde!)}');
  }
  switch (guia.estado) {
    case EstadoGuia.enRuta:
      return ('EN RUTA', 'Desde ${fecha(guia.fechaActualizacion)}');
    case EstadoGuia.enProcesoTrasbordo:
      return ('EN TRASBORDO', 'Desde ${fecha(guia.fechaActualizacion)}');
    case EstadoGuia.recepcionSucursal:
      return ('EN SUCURSAL', 'Desde ${fecha(guia.fechaActualizacion)}');
    case EstadoGuia.entregado:
    case EstadoGuia.finalizado:
      return ('ENTREGADO', fecha(guia.fechaCierre ?? guia.fechaActualizacion));
    case EstadoGuia.despachado:
      return ('DESPACHADA', fecha(guia.fechaCierre ?? guia.fechaActualizacion));
    case EstadoGuia.rechazado:
      return ('RECHAZADA', fecha(guia.fechaActualizacion));
  }
}

/// La hoja de la guía: los datos y el sello del estado. Entra
/// "imprimiéndose" y luego cae el sello.
class _Boleto extends StatefulWidget {
  const _Boleto({required Guia this.guia}) : despacho = null;
  const _Boleto.despacho(Despacho this.despacho) : guia = null;

  final Guia? guia;
  final Despacho? despacho;

  @override
  State<_Boleto> createState() => _BoletoState();
}

class _BoletoState extends State<_Boleto> with SingleTickerProviderStateMixin {
  late final AnimationController _entrada = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  );

  late final Animation<double> _impresion = CurvedAnimation(
    parent: _entrada,
    curve: const Interval(0, 0.6, curve: Cubic(.3, .7, .2, 1)),
  );

  late final Animation<double> _escalaSello = TweenSequence([
    TweenSequenceItem(tween: Tween(begin: 1.8, end: 0.94), weight: 70),
    TweenSequenceItem(tween: Tween(begin: 0.94, end: 1.0), weight: 30),
  ]).animate(CurvedAnimation(parent: _entrada, curve: const Interval(0.55, 1)));

  late final Animation<double> _opacidadSello = CurvedAnimation(
    parent: _entrada,
    curve: const Interval(0.55, 0.75),
  );

  /// Lo que hubo antes con este número, aunque sea de otros días.
  HistoriaGuia? _historia;

  @override
  void initState() {
    super.initState();
    _traerHistoria();
  }

  Future<void> _traerHistoria() async {
    final historia = await context.read<AppState>().historiaGuia(
      widget.guia?.numeroGuia ?? widget.despacho!.numeroGuia,
      widget.guia?.fechaCreacion ?? widget.despacho!.fecha,
    );
    if (mounted && historia != null) setState(() => _historia = historia);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_entrada.isAnimating || _entrada.isCompleted) return;
    if (MediaQuery.of(context).disableAnimations) {
      _entrada.value = 1;
    } else {
      _entrada.forward();
    }
  }

  @override
  void dispose() {
    _entrada.dispose();
    super.dispose();
  }

  /// La foto de un paso, con dónde y cuándo se tomó.
  void _verFoto(PasoGuia paso) => _hoja(
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          [
            paso.titulo,
            if (paso.resumen.isNotEmpty) paso.resumen,
            if (paso.fecha case final f?) _fechaHora.format(f.toLocal()),
          ].join(' · '),
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        FotoEntrega(guia: paso.foto!),
      ],
    ),
  );

  void _verDocumento(DocumentoCliente documento) =>
      _hoja(FotoDocumentoCliente(guia: widget.guia!, documento: documento));

  void _verUbicacion() {
    final guia = widget.guia!;
    _hoja(
      SeccionUbicacion(
        guia: guia,
        perimetro: guia.tipoEntrega == TipoEntrega.entreSucursales
            ? context.read<AppState>().sucursalPorNombre(guia.destino)
            : null,
        sucursalOrigen: context.read<AppState>().sucursalPorNombre(guia.origen),
      ),
    );
  }

  void _hoja(Widget contenido) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (_) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
        child: contenido,
      ),
    );
  }

  /// El sello que cae sobre el talón, con su animación.
  Widget _selloAnimado(
    String texto,
    String fecha, {
    List<String> detalles = const [],
  }) => Center(
    child: FadeTransition(
      opacity: _opacidadSello,
      child: ScaleTransition(
        scale: _escalaSello,
        // Inclinado, sus esquinas salen de su caja: el margen vertical las
        // deja libres; y si el texto es largo (EN TRASBORDO) se achica para
        // caber.
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 14, 8, 14),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Transform.rotate(
              angle: -9 * math.pi / 180,
              child: MediaQuery.withClampedTextScaling(
                minScaleFactor: _enPc(context) ? 1.45 : 1,
                child: _Sello(texto: texto, fecha: fecha, detalles: detalles),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  TextStyle get _estiloCliente => TextStyle(
    fontSize: _enPc(context) ? 20 : 16,
    fontWeight: FontWeight.w700,
    color: Ipesa.texto,
  );

  /// Entre una fila de datos y la siguiente.
  Widget get _hueco => _enPc(context)
      ? const Divider(height: 29, color: Ipesa.segmento)
      : const SizedBox(height: 10);

  /// Una guía de una hoja de despachos (Ate o Santa Clara): lo que se sabe
  /// (guía, cliente, pedido, entrega, salida) y el sello DESPACHADO, sin foto
  /// ni ubicación.
  Widget _boletoDespacho(Despacho d) {
    final datos = Padding(
      padding: _enPc(context)
          ? const EdgeInsets.all(32)
          : const EdgeInsets.fromLTRB(20, 16, 20, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _Etiqueta('Cliente'),
          Text(d.cliente.isEmpty ? '—' : d.cliente, style: _estiloCliente),
          _hueco,
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _Dato('N° pedido', d.numeroPedido)),
              const SizedBox(width: 16),
              Expanded(child: _Dato('N° entrega', d.numeroEntrega)),
            ],
          ),
          _hueco,
          ..._datosDespacho(d),
        ],
      ),
    );
    final talon = Padding(
      padding: _enPc(context)
          ? const EdgeInsets.all(32)
          : const EdgeInsets.fromLTRB(20, 6, 20, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _selloAnimado('DESPACHADO', _salida(d)),
          const SizedBox(height: 10),
          Text(
            'Registrada en ${d.hoja}. Sin seguimiento de la entrega en '
            'la app.',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 13, color: Ipesa.textoSuave),
          ),
        ],
      ),
    );
    return _armar(datos, talon);
  }

  /// Dos datos, uno al lado del otro.
  Widget _par(Widget a, Widget b) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(child: a),
      const SizedBox(width: 16),
      Expanded(child: b),
    ],
  );

  /// Lo que dice la hoja de despachos de una guía.
  List<Widget> _datosDespacho(Despacho d) => [
    if (d.esTraslado) ...[
      _Dato('Destino', d.destino),
      _hueco,
      if (d.loLlevaHasta.isNotEmpty) ...[
        _Dato('Lo lleva hasta', d.loLlevaHasta),
        _hueco,
      ],
      if (d.consolidado.isNotEmpty || d.hojaDespacho.isNotEmpty) ...[
        _par(
          _Dato('Consolidado', d.consolidadoTexto),
          _Dato('Hoja de despacho', d.hojaDespacho),
        ),
        _hueco,
      ],
      _par(
        _Dato(d.etiquetaBultos, d.bultosTexto),
        _Dato(d.etiquetaPeso, d.pesoTexto),
      ),
      if (d.volumen != null) ...[
        _hueco,
        _Dato(d.etiquetaVolumen, d.volumenTexto),
      ],
    ] else
      _Dato('Sucursal IPESA', d.sucursal),
    _hueco,
    _par(_Dato('Recogida en', d.almacen), _Dato('Entregada a', d.transporte)),
    _hueco,
    _Dato('Salió', _salida(d)),
  ];

  /// Dónde se recogió y se entregó, cuándo salió y quién la lleva.
  List<Widget> _datosGuia(Guia g) {
    final recojo = sucursalDeRecojo(context, g);
    final salio = _Dato(
      'Salió',
      g.sinSalida
          ? 'No se escaneó al salir'
          : _fechaHora.format(g.fechaCreacion.toLocal()),
    );
    // Nadie la registró como tarea: no hay transportista ni entrega.
    if (g.soloRecepcion) {
      return [
        if (recojo != null) ...[_Dato('Recogida en', recojo), _hueco],
        salio,
      ];
    }
    if (g.estado == EstadoGuia.despachado) {
      return [
        _Dato('Despachada con', g.transporteCarga),
        _hueco,
        _par(salio, _Dato('Despachó', g.transportista)),
      ];
    }
    // Con el comprobante a la vista, el nombre de la agencia no se repite.
    final entrega =
        g.tieneComprobanteAgencia &&
            sucursalDeEntrega(context, g) == null &&
            g.tipoEntrega == TipoEntrega.agencia &&
            g.estado.esFinal
        ? 'Agencia'
        : lugarDeEntrega(context, g);
    final entregada = _Dato(
      'Entregada en',
      entrega ??
          (g.estado == EstadoGuia.rechazado ? 'No se entregó' : 'Aún en ruta'),
    );
    return [
      // El recojo, solo cuando fue en una de las nuestras.
      if (recojo != null)
        _par(_Dato('Recogida en', recojo), entregada)
      else
        entregada,
      _hueco,
      _par(
        salio,
        _Dato(
          'Transportista',
          g.transbordoAceptado && g.transbordoDe.isNotEmpty
              ? '${g.transportista} (transbordo de ${g.transbordoDe})'
              : g.transportista,
        ),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    if (widget.despacho case final d?) return _boletoDespacho(d);
    final guia = widget.guia!;
    final (sello, fechaSello) = _textoSello(guia);
    final app = context.watch<AppState>();
    // Si salió por una hoja de despachos (Ate, Santa Clara), también eso.
    final salidas =
        unirDespachos(app.todasLasGuias, app.despachos).deGuia[guia.clave] ??
        const <Despacho>[];
    // Lo que anotó el transportista al entregar: "Entregado con observación".
    final conObservacion = guia.estado.esFinal && guia.tieneObservacionEntrega;

    final datos = Padding(
      padding: _enPc(context)
          ? const EdgeInsets.all(32)
          : const EdgeInsets.fromLTRB(20, 16, 20, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _Etiqueta('Cliente'),
          Text(
            guia.destinatario.isEmpty ? '—' : guia.destinatario,
            style: _estiloCliente,
          ),
          _hueco,
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _Dato('N° pedido', guia.numeroPedido)),
              const SizedBox(width: 16),
              Expanded(child: _Dato('N° entrega', guia.numeroEntrega)),
            ],
          ),
          if (guia.tieneComprobanteAgencia) ...[
            SizedBox(height: _enPc(context) ? 20 : 12),
            _BloqueAgencia(guia: guia),
          ],
          _hueco,
          if (guia.soloRecepcion && salidas.isNotEmpty)
            ..._datosDespacho(salidas.first)
          else if (trasladoDe(guia, salidas) case final d?)
            ..._datosDespacho(d)
          else
            ..._datosGuia(guia),
        ],
      ),
    );

    final talon = Padding(
      padding: _enPc(context)
          ? const EdgeInsets.all(32)
          : const EdgeInsets.fromLTRB(20, 6, 20, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _selloAnimado(
            sello,
            fechaSello,
            detalles: [
              if (entregadaEnAgencia(context, guia)) 'EN AGENCIA',
              if (conObservacion) 'CON OBSERVACIÓN',
            ],
          ),
          if (conObservacion) ...[
            const SizedBox(height: 14),
            AvisoObservacion(texto: guia.observacionEntrega),
          ],
          if (guia.enCustodia) ...[
            const SizedBox(height: 14),
            Text(
              'La mercadería está en custodia de ${guia.transportista}. '
              'Se entrega al día siguiente.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: colorCustodia),
            ),
          ],
          if (guia.motivoRechazo.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(
              'Motivo: ${guia.motivoRechazo}',
              textAlign: TextAlign.center,
              style: TextStyle(color: guia.estado.color),
            ),
          ],
          SizedBox(height: _enPc(context) ? 28 : 14),
          Row(
            children: [
              // La recepción no guarda el GPS: no hay nada que mostrar.
              if (!guia.soloRecepcion)
                Expanded(
                  child: _BotonBoleto(
                    texto: 'Ubicación',
                    icono: Icons.place_outlined,
                    onPressed: _verUbicacion,
                  ),
                ),
            ],
          ),
          // Mota-Engil y SK Rental: su documento (MIGO, H.E.S).
          if (DocumentoCliente.de(guia) case final documento?) ...[
            const SizedBox(height: 10),
            _BotonBoleto(
              texto: documento.nombre,
              icono: Icons.description_outlined,
              onPressed: () => _verDocumento(documento),
            ),
          ],
        ],
      ),
    );

    return _armar(datos, talon);
  }

  /// Todo lo que pasó con la guía, debajo de sus datos.
  Widget _lineaTiempo() {
    final app = context.watch<AppState>();
    final guia = widget.guia;
    final despacho = widget.despacho;
    final historia = _historia;
    final pasos = pasosDeGuia(
      guia?.numeroGuia ?? despacho!.numeroGuia,
      // Lo que está en pantalla manda: se actualiza solo.
      {
        for (final g in historia?.guias ?? const <Guia>[]) g.clave: g,
        for (final g in app.todasLasGuias) g.clave: g,
        ?guia?.clave: ?guia,
      }.values,
      {
        for (final d in [...?historia?.despachos, ...app.despachos, ?despacho])
          (d.numeroGuia, d.origen, d.fecha.toUtc()): d,
      }.values,
      lugarEntrega: (g) => lugarDeEntrega(context, g) ?? '',
      enAgencia: (g) => entregadaEnAgencia(context, g),
    );
    return Padding(
      padding: _enPc(context)
          ? const EdgeInsets.fromLTRB(32, 0, 32, 28)
          : const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Divider(height: _enPc(context) ? 1 : 24),
          if (_enPc(context)) const SizedBox(height: 22),
          LineaTiempo(pasos: pasos, alVerFoto: _verFoto),
        ],
      ),
    );
  }

  /// La hoja: datos, sello y línea de tiempo; entra "imprimiéndose".
  Widget _armar(Widget datos, Widget talon) {
    final boleto = Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(Ipesa.radio),
      child: LayoutBuilder(
        builder: (context, c) => c.maxWidth >= 700
            // Ancho: el sello va al costado y la guía entra en una sola
            // vista.
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: datos),
                        const VerticalDivider(
                          width: 1,
                          indent: 32,
                          endIndent: 32,
                        ),
                        SizedBox(
                          width: 420,
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [talon],
                          ),
                        ),
                      ],
                    ),
                  ),
                  _lineaTiempo(),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [datos, const _Corte(), talon, _lineaTiempo()],
              ),
      ),
    );

    final hoja = _enPc(context)
        ? DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(Ipesa.radio),
              boxShadow: Ipesa.sombraSuave,
            ),
            // En la PC hay sitio: todo el texto de la hoja, más grande.
            child: MediaQuery.withClampedTextScaling(
              minScaleFactor: 1.2,
              child: boleto,
            ),
          )
        : boleto;

    // Se "imprime" de arriba hacia abajo mientras baja un poco.
    return AnimatedBuilder(
      animation: _impresion,
      builder: (context, hijo) => Transform.translate(
        offset: Offset(0, -20 * (1 - _impresion.value)),
        child: ClipRect(clipper: _Revelado(_impresion.value), child: hijo),
      ),
      child: hoja,
    );
  }
}

class _Revelado extends CustomClipper<Rect> {
  _Revelado(this.avance);

  final double avance;

  @override
  Rect getClip(Size size) =>
      // Un margen extra para no cortar la sombra al terminar.
      avance >= 1
      ? Rect.fromLTWH(-60, -60, size.width + 120, size.height + 120)
      : Rect.fromLTWH(-60, -60, size.width + 120, 60 + size.height * avance);

  @override
  bool shouldReclip(_Revelado anterior) => anterior.avance != avance;
}

/// El corte del boleto: línea punteada y una muesca a cada lado.
class _Corte extends StatelessWidget {
  const _Corte();

  static const _muesca = DecoratedBox(
    decoration: BoxDecoration(color: Ipesa.fondo, shape: BoxShape.circle),
    child: SizedBox.square(dimension: 20),
  );

  @override
  Widget build(BuildContext context) => const SizedBox(
    height: 20,
    child: Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          left: 20,
          right: 20,
          child: CustomPaint(painter: _LineaPunteada()),
        ),
        Positioned(left: -10, top: 0, child: _muesca),
        Positioned(right: -10, top: 0, child: _muesca),
      ],
    ),
  );
}

class _LineaPunteada extends CustomPainter {
  const _LineaPunteada();

  @override
  void paint(Canvas canvas, Size size) {
    final trazo = Paint()
      ..color = Ipesa.borde
      ..strokeWidth = 2;
    for (var x = 0.0; x < size.width; x += 12) {
      canvas.drawLine(
        Offset(x, size.height / 2),
        Offset(math.min(x + 7, size.width), size.height / 2),
        trazo,
      );
    }
  }

  @override
  bool shouldRepaint(_LineaPunteada anterior) => false;
}

class _Etiqueta extends StatelessWidget {
  const _Etiqueta(this.texto);

  final String texto;

  @override
  Widget build(BuildContext context) => Text(
    texto,
    style: const TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w600,
      color: Ipesa.textoSuave,
    ),
  );
}

class _Dato extends StatelessWidget {
  const _Dato(this.etiqueta, this.valor);

  final String etiqueta;
  final String valor;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _Etiqueta(etiqueta),
      Text(
        valor.isEmpty ? '—' : valor,
        style: const TextStyle(fontSize: 15, color: Ipesa.texto),
      ),
    ],
  );
}

/// Los datos del comprobante de agencia, juntos en un recuadro para que no
/// alarguen la guía.
class _BloqueAgencia extends StatelessWidget {
  const _BloqueAgencia({required this.guia});

  final Guia guia;

  @override
  Widget build(BuildContext context) {
    final pc = _enPc(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: Ipesa.fondo,
        borderRadius: BorderRadius.circular(Ipesa.radio),
        border: Border.all(color: Ipesa.borde),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.receipt_long_outlined,
                size: 16,
                color: Ipesa.negro,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  guia.agenciaRazonSocial.isEmpty
                      ? 'Comprobante de agencia'
                      : guia.agenciaRazonSocial,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: Ipesa.texto,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _Dato('N° comprobante', guia.agenciaComprobante)),
              const SizedBox(width: 12),
              Expanded(
                child: _Dato(
                  'Monto',
                  guia.agenciaMonto == null
                      ? ''
                      : 'S/ ${guia.agenciaMonto!.toStringAsFixed(2)}',
                ),
              ),
              if (pc) ...[
                const SizedBox(width: 12),
                Expanded(child: _Dato('RUC', guia.agenciaRuc)),
              ],
            ],
          ),
          if (!pc) ...[
            const SizedBox(height: 8),
            _Dato('RUC', guia.agenciaRuc),
          ],
        ],
      ),
    );
  }
}

/// Sello de goma: solo el borde y el texto, sin fondo.
class _Sello extends StatelessWidget {
  const _Sello({
    required this.texto,
    required this.fecha,
    required this.detalles,
  });

  final String texto;
  final String fecha;

  /// Líneas bajo el estado ("EN AGENCIA", "CON OBSERVACIÓN").
  final List<String> detalles;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
      decoration: BoxDecoration(
        border: Border.all(color: Ipesa.negro, width: 4),
        borderRadius: BorderRadius.circular(Ipesa.radio),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            texto,
            style: const TextStyle(
              fontFamily: Ipesa.fuenteTitulos,
              fontSize: 28,
              fontWeight: FontWeight.w800,
              letterSpacing: .5,
              color: Ipesa.negro,
            ),
          ),
          for (final d in detalles)
            Text(
              d,
              style: TextStyle(
                fontFamily: Ipesa.fuenteTitulos,
                fontSize: 15,
                fontWeight: FontWeight.w800,
                letterSpacing: 2,
                color: Ipesa.negro,
              ),
            ),
          Text(
            fecha,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              letterSpacing: 1,
              color: Ipesa.negro,
            ),
          ),
        ],
      ),
    );
  }
}

class _BotonBoleto extends StatelessWidget {
  const _BotonBoleto({
    required this.texto,
    required this.icono,
    required this.onPressed,
  });

  final String texto;
  final IconData icono;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 46),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        foregroundColor: Ipesa.negro,
      ),
      icon: Icon(icono, size: 18),
      label: Text(texto, overflow: TextOverflow.ellipsis),
    );
  }
}
