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
import '../../state/app_state.dart';
import '../../theme.dart';
import '../../widgets/escena_ruta.dart';
import '../../widgets/temporada.dart';
import '../../widgets/aviso_observacion.dart';
import '../../widgets/foto_entrega.dart';
import '../../widgets/lugares_sucursal.dart';
import '../../widgets/volver_con_esc.dart';
import '../../widgets/seccion_ubicacion.dart';

final _fechaHora = DateFormat('dd/MM/yyyy HH:mm');
final _fechaSello = DateFormat('dd/MM/yyyy · HH:mm');

/// La guía que buscó el comercial, "de frente": una guía de remisión IPESA
/// que se imprime sobre el paisaje (con el camión abajo) y un sello con el
/// estado. Solo lectura; se actualiza sola.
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
    final ancho = MediaQuery.sizeOf(context).width;
    final altoEscena = ancho < 600 ? 170.0 : 220.0;

    return VolverConEsc(
      child: FondoCielo(
        child: Scaffold(
          backgroundColor: Colors.transparent,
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
                    Padding(
                      // Solo se reserva el suelo del paisaje: el camión
                      // queda siempre a la vista, debajo de la guía.
                      padding: EdgeInsets.only(
                        bottom: math.max(altoEscena - 56, 112),
                      ),
                      child: SafeArea(
                        bottom: false,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const _BarraSuperior(),
                            Center(
                              child: ConstrainedBox(
                                // Con comprobante de agencia (más datos), en la
                                // PC la guía se abre a lo ancho (datos a la
                                // izquierda, sello a la derecha) para que todo
                                // entre en una sola vista; si no, como siempre.
                                constraints: BoxConstraints(
                                  maxWidth:
                                      ancho >= 900 &&
                                          (guia?.tieneComprobanteAgencia ??
                                              false)
                                      ? 880
                                      : 440,
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    20,
                                    4,
                                    20,
                                    16,
                                  ),
                                  child: despacho != null
                                      ? _Boleto.despacho(despacho)
                                      : guia == null
                                      ? const _NoEncontrada()
                                      : _Boleto(guia: guia),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    // En Navidad, al abrir la guía cae un poco de nieve y
                    // confeti.
                    if (Temporada.navidad)
                      const Positioned.fill(child: LluviaNavidad()),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BarraSuperior extends StatelessWidget {
  const _BarraSuperior();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      child: Row(
        children: [
          IconButton.filled(
            tooltip: 'Nueva búsqueda',
            onPressed: () => Navigator.of(context).maybePop(),
            style: IconButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: Ipesa.petroleo,
              fixedSize: const Size(44, 44),
              elevation: 2,
              shadowColor: const Color(0x330F4C5C),
            ),
            icon: const Icon(Icons.chevron_left, size: 26),
          ),
          Expanded(
            child: Text(
              'Tu guía',
              textAlign: TextAlign.center,
              style: Ipesa.titulo(
                17,
                color: FondoCielo.paletaDe(context).texto,
              ),
            ),
          ),
          const SizedBox(width: 44),
        ],
      ),
    );
  }
}

class _NoEncontrada extends StatelessWidget {
  const _NoEncontrada();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
      ),
      child: const Text(
        'Guía no encontrada.',
        textAlign: TextAlign.center,
        style: TextStyle(color: Ipesa.textoSuave),
      ),
    );
  }
}

/// El color del sello DESPACHADO (guías de Despachos Ate): el verde de
/// las entregadas.
const colorDespachado = Color(0xFF1D6B41);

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
    case EstadoGuia.rechazado:
      return ('RECHAZADA', fecha(guia.fechaActualizacion));
  }
}

/// La guía de remisión: cabecera negra IPESA, los datos, un corte de
/// boleto y el sello del estado. Entra "imprimiéndose" y luego cae el
/// sello.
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

  void _verFoto() => _hoja(FotoEntrega(guia: widget.guia!));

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
    String fecha,
    Color color, {
    String? detalle,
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
              child: _Sello(
                texto: texto,
                fecha: fecha,
                color: color,
                detalle: detalle,
              ),
            ),
          ),
        ),
      ),
    ),
  );

  /// Una guía de una hoja de despachos (Ate o Santa Clara): lo que se sabe
  /// (guía, cliente, pedido, entrega, salida) y el sello DESPACHADO, sin foto
  /// ni ubicación.
  Widget _boletoDespacho(Despacho d) {
    final datos = Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _Etiqueta('N° de guía'),
          Text(d.numeroGuia, style: Ipesa.titulo(30, color: Ipesa.texto)),
          const SizedBox(height: 10),
          const _Etiqueta('Cliente'),
          Text(
            d.cliente.isEmpty ? '—' : d.cliente,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: Ipesa.texto,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _Dato('N° pedido', d.numeroPedido)),
              const SizedBox(width: 16),
              Expanded(child: _Dato('N° entrega', d.numeroEntrega)),
            ],
          ),
          const SizedBox(height: 10),
          _Dato('Sucursal IPESA', d.sucursal),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _Dato('Recogida en', d.almacen)),
              const SizedBox(width: 16),
              Expanded(child: _Dato('Entregada a', d.transporte)),
            ],
          ),
          const SizedBox(height: 10),
          _Dato('Salió', _salida(d)),
        ],
      ),
    );
    final talon = Padding(
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _selloAnimado('DESPACHADO', _salida(d), colorDespachado),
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

  @override
  Widget build(BuildContext context) {
    if (widget.despacho case final d?) return _boletoDespacho(d);
    final guia = widget.guia!;
    final (sello, fechaSello) = _textoSello(guia);
    final recojo = sucursalDeRecojo(context, guia);
    // Con el comprobante a la vista, el nombre de la agencia no se repite.
    final entrega =
        guia.tieneComprobanteAgencia &&
            sucursalDeEntrega(context, guia) == null &&
            guia.tipoEntrega == TipoEntrega.agencia &&
            guia.estado.esFinal
        ? 'Agencia'
        : lugarDeEntrega(context, guia);
    final color = guia.soloRecepcion
        ? colorRecepcion
        : guia.enCustodia
        ? colorCustodia
        : guia.estado.color;
    // Lo que anotó el transportista al entregar: "Entregado con observación".
    final conObservacion = guia.estado.esFinal && guia.tieneObservacionEntrega;

    final datos = Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _Etiqueta('N° de guía'),
          Text(guia.numeroGuia, style: Ipesa.titulo(30, color: Ipesa.texto)),
          const SizedBox(height: 10),
          const _Etiqueta('Cliente'),
          Text(
            guia.destinatario.isEmpty ? '—' : guia.destinatario,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: Ipesa.texto,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _Dato('N° pedido', guia.numeroPedido)),
              const SizedBox(width: 16),
              Expanded(child: _Dato('N° entrega', guia.numeroEntrega)),
            ],
          ),
          if (guia.tieneComprobanteAgencia) ...[
            const SizedBox(height: 12),
            _BloqueAgencia(guia: guia),
          ],
          if (guia.recepcionada) ...[
            const SizedBox(height: 12),
            _LineaTiempo(guia: guia),
          ] else ...[
            if (recojo != null || entrega != null) ...[
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // El recojo solo cuando fue en una de las nuestras.
                  if (recojo != null) ...[
                    Expanded(child: _Dato('Recogida en', recojo)),
                    const SizedBox(width: 16),
                  ],
                  Expanded(
                    child: _Dato(
                      'Entregada en',
                      entrega ??
                          (guia.estado == EstadoGuia.rechazado
                              ? 'No se entregó'
                              : 'Aún en ruta'),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _Dato(
                    'Salió',
                    _fechaHora.format(guia.fechaCreacion.toLocal()),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: _Dato(
                    'Transportista',
                    guia.transbordoAceptado && guia.transbordoDe.isNotEmpty
                        ? '${guia.transportista} (transbordo de '
                              '${guia.transbordoDe})'
                        : guia.transportista,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );

    final talon = Padding(
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _selloAnimado(
            sello,
            fechaSello,
            color,
            detalle: conObservacion ? 'CON OBSERVACIÓN' : null,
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
              style: TextStyle(color: color),
            ),
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              if (guia.estado.esFinal) ...[
                Expanded(
                  child: _BotonBoleto(
                    texto: 'Ver foto',
                    icono: Icons.photo_camera_outlined,
                    onPressed: _verFoto,
                  ),
                ),
                const SizedBox(width: 10),
              ],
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

  /// El boleto: cabecera, datos, corte y talón; entra "imprimiéndose".
  Widget _armar(Widget datos, Widget talon) {
    final boleto = DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: const [
          BoxShadow(
            color: Color(0x2E0F4C5C),
            blurRadius: 48,
            offset: Offset(0, 22),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _Encabezado(),
            Container(height: 4, color: const Color(0xFF0E7A3A)),
            // En Navidad, de la franja cuelga una guirnalda.
            if (Temporada.navidad) const GuirnaldaNavidad(alto: 20),
            LayoutBuilder(
              builder: (context, c) => c.maxWidth >= 700
                  // Ancho: el talón con el sello va al costado, como el de
                  // un boleto, y la guía entra en una sola vista.
                  ? IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: datos),
                          const _CorteVertical(),
                          SizedBox(
                            width: 330,
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [talon],
                            ),
                          ),
                        ],
                      ),
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [datos, const _Corte(), talon],
                    ),
            ),
          ],
        ),
      ),
    );

    // Se "imprime" de arriba hacia abajo mientras baja un poco.
    return AnimatedBuilder(
      animation: _impresion,
      builder: (context, hijo) => Transform.translate(
        offset: Offset(0, -20 * (1 - _impresion.value)),
        child: ClipRect(clipper: _Revelado(_impresion.value), child: hijo),
      ),
      child: boleto,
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

/// El recorrido de una guía que recibió un almacén, de arriba abajo: de
/// dónde salió (en la app o en las hojas de despachos), dónde se recepcionó
/// y, si ya terminó, dónde se entregó.
class _LineaTiempo extends StatelessWidget {
  const _LineaTiempo({required this.guia});

  final Guia guia;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final salidas =
        unirDespachos(app.todasLasGuias, app.despachos).deGuia[guia.clave] ??
        const [];
    final g = guia;
    final recojo = sucursalDeRecojo(context, g) ?? g.origen;
    final pasos = <(DateTime, String, String, Color)>[
      for (final d in salidas)
        (
          d.fecha,
          'Salió de ${d.almacen}',
          [
            _salida(d),
            if (d.transporte.isNotEmpty) 'entregada a ${d.transporte}',
          ].join(' · '),
          colorDespachado,
        ),
      // De la hoja de despachos, si Rastrear no la tiene cargada, queda
      // lo que se anotó al recepcionar.
      if (!g.soloRecepcion || (salidas.isEmpty && !g.sinSalida))
        (
          g.fechaCreacion,
          recojo.isEmpty ? 'Salió' : 'Salió de $recojo',
          [
            _fechaHora.format(g.fechaCreacion.toLocal()),
            if (g.transbordoAceptado && g.transbordoDe.isNotEmpty)
              '${g.transportista} (transbordo de ${g.transbordoDe})'
            else if (g.transportista.isNotEmpty)
              g.transportista,
          ].join(' · '),
          Ipesa.petroleo,
        ),
      (
        g.recepcionFecha!,
        'Recepcionada en ${g.recepcionPor}',
        _fechaHora.format(g.recepcionFecha!.toLocal()),
        colorRecepcion,
      ),
      if (g.estado.esFinal)
        (
          g.fechaCierre ?? g.fechaActualizacion,
          'Entregada en ${lugarDeEntrega(context, g)}',
          textoFechaCierre(g),
          g.estado.color,
        ),
    ]..sort((a, b) => a.$1.compareTo(b.$1));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _Etiqueta('Recorrido'),
        const SizedBox(height: 4),
        if (g.sinSalida && salidas.isEmpty)
          const _Paso(
            titulo: 'No se escaneó al salir',
            detalle: '',
            color: Ipesa.textoSuave,
          ),
        for (final (i, (_, titulo, detalle, color)) in pasos.indexed)
          _Paso(
            titulo: titulo,
            detalle: detalle,
            color: color,
            ultimo: i == pasos.length - 1,
          ),
      ],
    );
  }
}

/// Un paso del recorrido: el punto, la línea hacia el siguiente y el texto.
class _Paso extends StatelessWidget {
  const _Paso({
    required this.titulo,
    required this.detalle,
    required this.color,
    this.ultimo = false,
  });

  final String titulo;
  final String detalle;
  final Color color;
  final bool ultimo;

  @override
  Widget build(BuildContext context) => IntrinsicHeight(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Column(
          children: [
            const SizedBox(height: 4),
            Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            if (!ultimo)
              Expanded(
                child: Container(width: 2, color: const Color(0xFFCFE0DD)),
              ),
          ],
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Padding(
            padding: EdgeInsets.only(bottom: ultimo ? 0 : 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  titulo,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: color,
                  ),
                ),
                if (detalle.isNotEmpty)
                  Text(
                    detalle,
                    style: const TextStyle(fontSize: 13, color: Ipesa.etiqueta),
                  ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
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

/// El corte del boleto: dos medias lunas del color del fondo y una línea
/// punteada.
class _Corte extends StatelessWidget {
  const _Corte();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 22,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            left: 20,
            right: 20,
            child: CustomPaint(painter: _LineaPunteada()),
          ),
          const Positioned(left: -11, top: 0, child: _MediaLuna()),
          const Positioned(right: -11, top: 0, child: _MediaLuna()),
        ],
      ),
    );
  }
}

class _MediaLuna extends StatelessWidget {
  const _MediaLuna();

  @override
  Widget build(BuildContext context) => Container(
    width: 22,
    height: 22,
    decoration: BoxDecoration(
      color: FondoCielo.paletaDe(context).medio,
      shape: BoxShape.circle,
    ),
  );
}

/// La franja negra de arriba, con el logo de IPESA.
class _Encabezado extends StatelessWidget {
  const _Encabezado();

  @override
  Widget build(BuildContext context) => Container(
    color: Colors.black,
    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
    child: Row(
      children: [
        Image.asset(
          'assets/brand/ipesa_blanco.png',
          height: 18,
          semanticLabel: 'IPESA',
        ),
        const SizedBox(width: 16),
        const Expanded(
          child: Text(
            'GUÍA DE REMISIÓN',
            textAlign: TextAlign.right,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: Color(0xFFC9CFCD),
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 2.4,
            ),
          ),
        ),
      ],
    ),
  );
}

/// Los datos del comprobante de agencia, juntos en un recuadro para que no
/// alarguen la guía.
class _BloqueAgencia extends StatelessWidget {
  const _BloqueAgencia({required this.guia});

  final Guia guia;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: Ipesa.fondo,
        borderRadius: BorderRadius.circular(12),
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
                color: Ipesa.petroleo,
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
              Expanded(
                flex: 4,
                child: _Dato('N° comprobante', guia.agenciaComprobante),
              ),
              const SizedBox(width: 10),
              Expanded(flex: 4, child: _Dato('RUC', guia.agenciaRuc)),
              const SizedBox(width: 10),
              Expanded(
                flex: 3,
                child: _Dato(
                  'Monto',
                  guia.agenciaMonto == null
                      ? ''
                      : 'S/ ${guia.agenciaMonto!.toStringAsFixed(2)}',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// El corte del boleto cuando el talón va al costado: línea punteada
/// vertical con las medias lunas arriba y abajo.
class _CorteVertical extends StatelessWidget {
  const _CorteVertical();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 22,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            top: 20,
            bottom: 20,
            child: CustomPaint(painter: _LineaPunteada(vertical: true)),
          ),
          const Positioned(top: -11, left: 0, child: _MediaLuna()),
          const Positioned(bottom: -11, left: 0, child: _MediaLuna()),
        ],
      ),
    );
  }
}

class _LineaPunteada extends CustomPainter {
  _LineaPunteada({this.vertical = false});

  final bool vertical;

  @override
  void paint(Canvas canvas, Size size) {
    final pintura = Paint()
      ..color = Ipesa.borde
      ..strokeWidth = 2;
    if (vertical) {
      final x = size.width / 2;
      for (var y = 0.0; y < size.height; y += 10) {
        canvas.drawLine(
          Offset(x, y),
          Offset(x, math.min(y + 5, size.height)),
          pintura,
        );
      }
      return;
    }
    final y = size.height / 2;
    for (var x = 0.0; x < size.width; x += 10) {
      canvas.drawLine(
        Offset(x, y),
        Offset(math.min(x + 5, size.width), y),
        pintura,
      );
    }
  }

  @override
  bool shouldRepaint(_LineaPunteada anterior) => anterior.vertical != vertical;
}

/// Sello de goma: solo el borde y el texto, sin fondo.
class _Sello extends StatelessWidget {
  const _Sello({
    required this.texto,
    required this.fecha,
    required this.color,
    this.detalle,
  });

  final String texto;
  final String fecha;
  final Color color;

  /// Una línea más bajo el estado ("CON OBSERVACIÓN").
  final String? detalle;

  @override
  Widget build(BuildContext context) {
    final sello = _marco();
    if (!Temporada.navidad) return sello;
    // En Navidad, una ramita de acebo en la esquina del sello.
    return Stack(
      clipBehavior: Clip.none,
      children: [
        sello,
        const Positioned(top: -30, left: -30, child: AceboNavidad(tamano: 70)),
      ],
    );
  }

  Widget _marco() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
      decoration: BoxDecoration(
        border: Border.all(color: color, width: 4),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            texto,
            style: TextStyle(
              fontFamily: Ipesa.fuenteTitulos,
              fontSize: 28,
              fontWeight: FontWeight.w800,
              letterSpacing: 3,
              color: color,
            ),
          ),
          if (detalle case final d?)
            Text(
              d,
              style: TextStyle(
                fontFamily: Ipesa.fuenteTitulos,
                fontSize: 15,
                fontWeight: FontWeight.w800,
                letterSpacing: 2,
                color: color,
              ),
            ),
          Text(
            fecha,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              letterSpacing: 1,
              color: color,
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
        foregroundColor: Ipesa.petroleo,
      ),
      icon: Icon(icono, size: 18),
      label: Text(texto, overflow: TextOverflow.ellipsis),
    );
  }
}
