import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../models/guia.dart';
import '../../services/guias_api.dart';
import '../../state/app_state.dart';
import '../../widgets/barra_ipesa.dart';
import '../../theme.dart';
import '../../widgets/aviso_sucursal.dart';
import '../../widgets/revisar_fotos.dart';
import 'camara_guias_screen.dart';
import 'capture_flow_screen.dart'
    show esperasIAOcupada, fotoDeCamara, fotosDeGaleria;

/// Cuántas fotos se leen (o se envían) a la vez.
const _aLaVez = 3;

/// Lo que se espera desde que deja de escribir un número para revisarlo.
const _pausaRevision = Duration(milliseconds: 700);

const _verde = Color(0xFF1D6B41);
const _azul = Color(0xFF2459A8);
const _ambar = Color(0xFF8A4F00);
const _rojo = Color(0xFFB42318);

/// Una guía que llegó: su foto, el número leído y qué pasa con ella.
class _Llegada {
  _Llegada(this.foto, this.id);

  final Uint8List foto;
  final int id;
  final numero = TextEditingController();

  /// Lo que leyó la IA (cliente, destino…): se usa si la guía es nueva.
  DatosGuiaLeida? datos;
  bool enCola = true;
  bool leyendo = false;
  String? aviso;

  /// El número que se revisó y el resultado (null si no se pudo revisar:
  /// se decide al confirmar).
  String? revisado;
  bool revisando = false;
  RevisionRecepcion? revision;
  Timer? pausa;

  bool enviando = false;
  bool recibida = false;

  /// La recepcionó otro almacén y se le avisa al cerrar la cámara.
  bool porAvisar = false;
  String? error;

  /// El almacenero dijo que llegó de nuevo con el mismo número: se
  /// recepciona otra vez (solo si la primera vez también fue suya).
  bool regularizacion = false;

  bool get yaRecibida => revision?.situacion == SituacionRecepcion.yaRecibida;

  /// La recepcionó otro almacén: quién (null si no).
  String? recibidaPorOtro(String yo) {
    final por = revision?.guia?.recepcionPor ?? '';
    return yaRecibida && por.toLowerCase() != yo.trim().toLowerCase()
        ? por
        : null;
  }

  void dispose() {
    pausa?.cancel();
    numero.dispose();
  }
}

/// Recepción de guías en un almacén: el almacenero fotografía cada guía que
/// le llega (una tras otra, o de la galería), la IA lee el número y al
/// confirmar quedan como "Recepcionadas". Si la guía no estaba en la app
/// (nadie la escaneó al salir), se registra en ese momento. No cambia las
/// tareas de nadie ni guarda las fotos: es solo informativo.
/// Dónde se recibió lo dice el usuario (cada almacén tiene el suyo), no el
/// GPS.
class RecepcionScreen extends StatefulWidget {
  const RecepcionScreen({super.key});

  /// Los tests los reemplazan (no hay cámara ahí).
  @visibleForTesting
  static Future<List<Uint8List>> Function() tomarFoto = fotoDeCamara;
  @visibleForTesting
  static Future<List<Uint8List>> Function() elegirFotos = fotosDeGaleria;

  @override
  State<RecepcionScreen> createState() => _RecepcionScreenState();
}

class _RecepcionScreenState extends State<RecepcionScreen> {
  final _llegadas = <_Llegada>[];
  final _cola = <_Llegada>[];
  int _leyendoAhora = 0;
  int _siguienteId = 0;
  bool _abriendoFotos = false;
  bool _confirmando = false;
  bool _enCamara = false;
  final _orden = OrdenRevision<_Llegada>();

  @override
  void dispose() {
    for (final l in _llegadas) {
      l.dispose();
    }
    super.dispose();
  }

  bool _sigue(_Llegada l) => mounted && _llegadas.contains(l);

  int get _porConfirmar => _llegadas
      .where((l) => !l.recibida && (!l.yaRecibida || l.regularizacion))
      .length;

  /// La cámara se queda abierta para tomarlas una tras otra.
  Future<void> _camara() async {
    _enCamara = true;
    final laDelCelular = await CamaraGuiasScreen.abrir(
      context,
      hay: _porConfirmar,
      ultima: _porConfirmar == 0 ? null : _llegadas.firstOrNull?.foto,
      maximo: maxGuiasPorCarga,
      alTomar: (foto) => _recibir([foto]),
    );
    _enCamara = false;
    if (!mounted) return;
    if (laDelCelular) return _agregarFotos(RecepcionScreen.tomarFoto);
    // Lo que se guardó para no interrumpir las fotos.
    for (final l in _llegadas.reversed.where((l) => l.porAvisar).toList()) {
      await _avisarSiEsDeOtro(l);
      if (!mounted) return;
    }
  }

  void _recibir(List<Uint8List> fotos) {
    setState(() {
      for (final foto in fotos) {
        final l = _Llegada(foto, _siguienteId++);
        // La última foto, arriba.
        _llegadas.insert(0, l);
        _cola.add(l);
      }
      _orden.alAgregar();
    });
    _leerSiguientes();
  }

  Future<void> _agregarFotos(Future<List<Uint8List>> Function() origen) async {
    setState(() => _abriendoFotos = true);
    try {
      final elegidas = await origen();
      if (!mounted || elegidas.isEmpty) return;
      final espacio = maxGuiasPorCarga - _porConfirmar;
      final fotos = elegidas.take(espacio < 0 ? 0 : espacio).toList();
      if (fotos.length < elegidas.length) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Máximo $maxGuiasPorCarga guías a la vez: confirma estas y '
              'luego carga el resto.',
            ),
          ),
        );
      }
      _recibir(fotos);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('No se pudo abrir la foto: $e')));
    } finally {
      if (mounted) setState(() => _abriendoFotos = false);
    }
  }

  void _leerSiguientes() {
    while (_leyendoAhora < _aLaVez && _cola.isNotEmpty) {
      final l = _cola.removeAt(0);
      if (!_llegadas.contains(l)) continue;
      _leyendoAhora++;
      _leer(l).whenComplete(() {
        _leyendoAhora--;
        if (mounted) _leerSiguientes();
      });
    }
  }

  Future<void> _leer(_Llegada l) async {
    setState(() {
      l.enCola = false;
      l.leyendo = true;
    });
    final appState = context.read<AppState>();
    try {
      for (var intento = 0; ; intento++) {
        try {
          l.datos = await appState.leerGuiaConIA(l.foto);
          break;
        } on ApiException catch (e) {
          if (!e.esLimiteTemporal || intento >= esperasIAOcupada.length) {
            rethrow;
          }
        }
        if (!_sigue(l)) return;
        setState(() => l.aviso = 'La IA está ocupada: reintentando…');
        await Future<void>.delayed(esperasIAOcupada[intento]);
        if (!_sigue(l)) return;
      }
      l.aviso = l.datos?.numeroGuia == null
          ? 'No se leyó el número: escríbelo.'
          : null;
      if (!_sigue(l)) return;
      if (l.numero.text.trim().isEmpty) {
        l.numero.text = l.datos?.numeroGuia ?? '';
      }
    } catch (_) {
      l.aviso = 'No se pudo leer la foto: escribe el número.';
    } finally {
      if (_sigue(l)) {
        setState(() => l.leyendo = false);
        unawaited(
          _revisar(l).whenComplete(() {
            if (mounted) setState(_ordenarSiTermino);
          }),
        );
      }
    }
  }

  void _alEscribir(_Llegada l) {
    l.pausa?.cancel();
    setState(() {
      l.error = null;
      l.aviso = null;
      l.revision = null;
      l.regularizacion = false;
      l.revisado = null;
    });
    l.pausa = Timer(_pausaRevision, () => _revisar(l));
  }

  /// Pregunta al servidor si la guía ya existe, es nueva o ya se recibió.
  Future<void> _revisar(_Llegada l) async {
    final numero = l.numero.text.trim();
    if (!_sigue(l) || numero.isEmpty || l.revisado == numero) return;
    setState(() => l.revisando = true);
    RevisionRecepcion? revision;
    try {
      revision = await context.read<AppState>().revisarRecepcion(numero);
    } catch (_) {
      // Sin conexión: el servidor decide al confirmar.
    }
    // Si mientras tanto cambió el número, ya hay otra revisión en camino.
    if (!_sigue(l)) return;
    setState(() {
      l.revisando = false;
      if (l.numero.text.trim() != numero || l.recibida) return;
      l.revisado = numero;
      l.revision = revision;
    });
    _avisarSiEsDeOtro(l);
  }

  bool _avisando = false;

  /// La alerta de que otro almacén ya recepcionó esa guía, con quién y
  /// cuándo, para poder reclamarle. Si ya hay una abierta, la siguiente se
  /// ve en su tarjeta.
  Future<void> _avisarSiEsDeOtro(_Llegada l) async {
    final quien = l.recibidaPorOtro(
      context.read<AppState>().transportistaActual,
    );
    l.porAvisar = quien != null && _enCamara;
    if (quien == null || _avisando || _enCamara) return;
    _avisando = true;
    final fecha = l.revision!.guia!.recepcionFecha;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.warning_amber_rounded, color: _rojo, size: 36),
        title: const Text('Guía ya recepcionada'),
        content: Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: 'La guía ${l.numero.text.trim()} ya la recepcionó ',
              ),
              TextSpan(
                text: quien,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              if (fecha != null)
                TextSpan(
                  text:
                      ' el ${DateFormat("dd/MM/yyyy 'a las' HH:mm").format(fecha.toLocal())}',
                ),
              const TextSpan(
                text:
                    '.\n\nNo la puedes recepcionar tú: consúltalo con ese '
                    'almacén.',
              ),
            ],
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Entendido'),
          ),
        ],
      ),
    );
    _avisando = false;
  }

  void _quitar(_Llegada l) {
    setState(() {
      _llegadas.remove(l);
      _cola.remove(l);
    });
    l.dispose();
  }

  /// ¿La misma guía está en otra foto tomada antes?
  bool _repetida(_Llegada l) {
    final numero = l.numero.text.trim();
    return _llegadas.any((o) => o.id < l.id && o.numero.text.trim() == numero);
  }

  /// Por qué hay que mirar una guía ya leída; null si está lista.
  String? _porRevisar(_Llegada l) {
    if (l.enCola || l.leyendo || l.revisando || l.recibida || l.enviando) {
      return null;
    }
    if (l.error != null) return 'sin poder recepcionarse';
    if (l.numero.text.trim().isEmpty) return 'sin número legible';
    if (_repetida(l)) return 'repetida';
    if (l.yaRecibida && !l.regularizacion) return 'ya recepcionada';
    return null;
  }

  bool get _leyendoAlguna =>
      _llegadas.any((l) => l.enCola || l.leyendo || l.revisando);

  void _ordenarSiTermino() => _orden.ordenar(
    _llegadas,
    leyendo: _leyendoAlguna,
    revisar: (l) => _porRevisar(l) != null,
  );

  bool _lista(_Llegada l) =>
      !l.enCola &&
      !l.leyendo &&
      !l.revisando &&
      !l.enviando &&
      !l.recibida &&
      (!l.yaRecibida || l.regularizacion) &&
      l.numero.text.trim().isNotEmpty &&
      !_repetida(l);

  Future<void> _confirmar() async {
    final listas = _llegadas.where(_lista).toList();
    if (listas.isEmpty) return;
    FocusScope.of(context).unfocus();
    final appState = context.read<AppState>();
    setState(() {
      _confirmando = true;
      for (final l in listas) {
        l.enviando = true;
        l.error = null;
      }
    });
    // Cada guía va en su propio pedido, de a pocas.
    final pendientes = [...listas];
    Future<void> enviar() async {
      while (pendientes.isNotEmpty) {
        final l = pendientes.removeAt(0);
        RevisionRecepcion? r;
        String? error;
        try {
          r = await appState.recepcionar(
            numeroGuia: l.numero.text.trim(),
            regularizacion: l.regularizacion,
            datos: l.datos,
          );
        } catch (e) {
          error = e is ApiException
              ? e.mensaje
              : 'Sin conexión: vuelve a confirmar.';
        }
        if (!mounted) return;
        setState(() {
          l.enviando = false;
          l.error = error;
          if (r != null) {
            l.revision = r;
            l.recibida = r.situacion != SituacionRecepcion.yaRecibida;
            if (!l.recibida) l.regularizacion = false;
          }
        });
        if (r != null) unawaited(_avisarSiEsDeOtro(l));
      }
    }

    await Future.wait([for (var i = 0; i < _aLaVez; i++) enviar()]);
    if (!mounted) return;
    setState(() => _confirmando = false);
    final ok = listas.where((l) => l.recibida).length;
    final fallidas = listas.where((l) => l.error != null).length;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          [
            if (ok > 0)
              ok == 1 ? '1 guía recepcionada' : '$ok guías recepcionadas',
            if (fallidas > 0)
              fallidas == 1
                  ? '1 no se pudo recepcionar'
                  : '$fallidas no se pudieron recepcionar',
            if (ok == 0 && fallidas == 0) 'Ya estaban recepcionadas',
          ].join(' · '),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final listas = _llegadas.where(_lista).length;
    final recibidas = _llegadas.where((l) => l.recibida).length;
    final puedeFotografiar =
        !_abriendoFotos && _porConfirmar < maxGuiasPorCarga;

    return Scaffold(
      appBar: BarraIpesa(title: const Text('Recepcionar guías')),
      bottomNavigationBar: _porConfirmar == 0
          ? null
          : AnchoComodo(
              abajo: true,
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: FilledButton.icon(
                    onPressed: listas > 0 && !_confirmando ? _confirmar : null,
                    icon: _confirmando
                        ? const SizedBox.square(
                            dimension: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Ipesa.negro,
                            ),
                          )
                        : const Icon(Icons.check_circle),
                    label: Text(
                      _confirmando
                          ? 'Confirmando…'
                          : listas == 0
                          ? 'Confirmar recepción'
                          : 'Confirmar recepción ($listas)',
                    ),
                  ),
                ),
              ),
            ),
      body: AnchoComodo(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            AvisoSucursal(
              titulo: 'Recepcionas como ${appState.transportistaActual}',
              detalle: 'Las guías quedan recepcionadas en este almacén.',
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: puedeFotografiar ? _camara : null,
                    icon: const Icon(Icons.camera_alt),
                    label: Text(_llegadas.isEmpty ? 'Tomar foto' : 'Otra foto'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: puedeFotografiar
                        ? () => _agregarFotos(RecepcionScreen.elegirFotos)
                        : null,
                    icon: const Icon(Icons.photo_library_outlined),
                    label: const Text('Galería'),
                  ),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                recibidas > 0
                    ? recibidas == 1
                          ? '1 guía recepcionada ahora.'
                          : '$recibidas guías recepcionadas ahora.'
                    : 'Una foto por guía, no por bulto. Solo se usa para leer '
                          'el número: no se guarda.',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: recibidas > 0 ? FontWeight.w700 : null,
                  color: recibidas > 0 ? _verde : Ipesa.textoSuave,
                ),
              ),
            ),
            if (!_leyendoAlguna)
              ResumenRevisar(
                motivos: _llegadas.map(_porRevisar),
                de: _llegadas.where((l) => !l.recibida).length,
              ),
            for (final l in _orden.ver(_llegadas, nuevasPrimero: true))
              Padding(
                key: ValueKey(l.id),
                padding: const EdgeInsets.only(top: 12),
                child: _TarjetaLlegada(
                  llegada: l,
                  repetida: l.numero.text.trim().isNotEmpty && _repetida(l),
                  yo: appState.transportistaActual,
                  onEscribir: () => _alEscribir(l),
                  onRegularizar: () => setState(() => l.regularizacion = true),
                  onQuitar: l.enviando || l.recibida ? null : () => _quitar(l),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Una guía de la lista: la foto, el número (editable) y su situación.
class _TarjetaLlegada extends StatelessWidget {
  const _TarjetaLlegada({
    required this.llegada,
    required this.repetida,
    required this.yo,
    required this.onEscribir,
    required this.onRegularizar,
    required this.onQuitar,
  });

  final _Llegada llegada;
  final bool repetida;

  /// El almacén que está recepcionando.
  final String yo;
  final VoidCallback onEscribir;
  final VoidCallback onRegularizar;
  final VoidCallback? onQuitar;

  static final _fechaHora = DateFormat('dd/MM HH:mm');

  void _verFoto(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (_) => Dialog(
        insetPadding: const EdgeInsets.all(12),
        clipBehavior: Clip.antiAlias,
        child: InteractiveViewer(
          maxScale: 5,
          child: Image.memory(llegada.foto, fit: BoxFit.contain),
        ),
      ),
    );
  }

  /// El estado en pocas palabras, su color y el detalle de abajo.
  (String, Color, String) _estado() {
    final l = llegada;
    final guia = l.revision?.guia;
    final cliente = guia?.destinatario ?? l.datos?.destinatario ?? '';
    if (l.enCola) return ('En espera…', Ipesa.textoSuave, '');
    if (l.leyendo) {
      return (l.aviso ?? 'Leyendo con IA…', Ipesa.negro, '');
    }
    if (l.enviando) return ('Recepcionando…', Ipesa.negro, cliente);
    if (l.recibida) return ('Recepcionada', _verde, cliente);
    if (l.error != null) return (l.error!, _rojo, cliente);
    if (l.numero.text.trim().isEmpty) {
      return (l.aviso ?? 'Escribe el número de guía.', _ambar, '');
    }
    if (repetida) return ('Está en otra foto de esta lista', _ambar, cliente);
    if (l.revisando) return ('Buscando la guía…', Ipesa.negro, cliente);
    if (l.regularizacion) {
      return ('Lista: regularización', _verde, cliente);
    }
    final otro = l.recibidaPorOtro(yo);
    return switch (l.revision?.situacion) {
      SituacionRecepcion.existe => (
        'Lista',
        _verde,
        [cliente, _despacho(guia!)].where((t) => t.isNotEmpty).join('\n'),
      ),
      SituacionRecepcion.nueva => (
        'Nueva: nadie la escaneó al salir',
        _azul,
        [cliente, 'Se registra ahora'].where((t) => t.isNotEmpty).join('\n'),
      ),
      SituacionRecepcion.yaRecibida => (
        otro == null ? 'Ya la recepcionaste' : 'Ya la recepcionó $otro',
        otro == null ? _ambar : _rojo,
        [
          cliente,
          if (guia?.recepcionFecha case final f?)
            'El ${_fechaHora.format(f.toLocal())}',
        ].where((t) => t.isNotEmpty).join('\n'),
      ),
      null => ('Lista', _verde, cliente),
    };
  }

  static String _despacho(Guia g) =>
      'Despachada ${_fechaHora.format(g.fechaCreacion.toLocal())}'
      ' · ${g.transportista.isEmpty ? g.origen : g.transportista}';

  @override
  Widget build(BuildContext context) {
    final l = llegada;
    final (estado, color, detalle) = _estado();
    final girando = l.enCola || l.leyendo || l.revisando || l.enviando;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            GestureDetector(
              onTap: () => _verFoto(context),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(Ipesa.radio),
                child: Image.memory(
                  l.foto,
                  width: 66,
                  height: 88,
                  fit: BoxFit.cover,
                  semanticLabel: 'Foto de la guía',
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (girando)
                        const Padding(
                          padding: EdgeInsets.only(right: 6),
                          child: SizedBox.square(
                            dimension: 12,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        )
                      else if (l.recibida)
                        const Padding(
                          padding: EdgeInsets.only(right: 4),
                          child: Icon(
                            Icons.check_circle,
                            size: 16,
                            color: _verde,
                          ),
                        ),
                      Expanded(
                        child: Text(
                          estado,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: color,
                          ),
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: l.recibida ? 4 : 12),
                  if (l.recibida)
                    Text(l.numero.text.trim(), style: Ipesa.titulo(17))
                  else
                    TextField(
                      controller: l.numero,
                      enabled: !l.enCola && !l.leyendo && !l.enviando,
                      onChanged: (_) => onEscribir(),
                      textCapitalization: TextCapitalization.characters,
                      decoration: const InputDecoration(
                        labelText: 'Número de guía',
                        isDense: true,
                      ),
                    ),
                  if (detalle.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        detalle,
                        style: const TextStyle(
                          fontSize: 13,
                          color: Ipesa.textoSuave,
                        ),
                      ),
                    ),
                  // Llegó otra vez con el mismo número: solo si la primera
                  // también la recibió este almacén.
                  if (l.yaRecibida &&
                      !l.regularizacion &&
                      !girando &&
                      !repetida &&
                      l.recibidaPorOtro(yo) == null)
                    TextButton.icon(
                      onPressed: onRegularizar,
                      style: TextButton.styleFrom(
                        padding: EdgeInsets.zero,
                        alignment: Alignment.centerLeft,
                      ),
                      icon: const Icon(Icons.replay, size: 18),
                      label: const Text('Es una regularización'),
                    ),
                ],
              ),
            ),
            if (onQuitar == null)
              const SizedBox(width: 12)
            else
              IconButton(
                tooltip: 'Quitar esta foto',
                onPressed: onQuitar,
                icon: const Icon(Icons.close),
              ),
          ],
        ),
      ),
    );
  }
}
