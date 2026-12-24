import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../models/despacho.dart';
import '../../models/sucursal.dart';
import '../../models/tipo_entrega.dart';
import '../../services/guias_api.dart';
import '../../services/ubicacion.dart';
import '../../state/app_state.dart';
import '../../widgets/barra_ipesa.dart';
import '../../theme.dart';
import '../../widgets/aviso_sucursal.dart';
import '../../widgets/gps_transportista.dart';
import '../../widgets/pasos_registro.dart';

/// Cuántas fotos lee la IA a la vez (el resto espera su turno).
const _lecturasSimultaneas = 3;

/// Esperas antes de reintentar una foto si la IA está ocupada (límite por
/// minuto, por ejemplo con varios transportistas cargando a la vez).
const esperasIAOcupada = [
  Duration(seconds: 5),
  Duration(seconds: 10),
  Duration(seconds: 20),
  Duration(seconds: 30),
  Duration(seconds: 45),
];

/// Cuánto se ve el paso "Registrada" antes de que la tarjeta salga.
const _pausaRegistrada = Duration(milliseconds: 1200);

final _picker = ImagePicker();

/// Una foto con la cámara (vacío si canceló).
Future<List<Uint8List>> fotoDeCamara() async {
  final archivo = await _picker.pickImage(
    source: ImageSource.camera,
    maxWidth: 1600,
    imageQuality: 90,
  );
  return archivo == null ? const [] : [await archivo.readAsBytes()];
}

/// Varias fotos de la galería.
Future<List<Uint8List>> fotosDeGaleria() async {
  final archivos = await _picker.pickMultiImage(
    maxWidth: 1600,
    imageQuality: 90,
    limit: maxGuiasPorCarga,
  );
  return [for (final a in archivos) await a.readAsBytes()];
}

/// Una guía por registrar: su foto y los datos que leyó la IA (editables).
class _Borrador {
  _Borrador(this.foto, this.id);

  final Uint8List foto;
  final int id;
  final numero = TextEditingController();
  final destinatario = TextEditingController();
  final destino = TextEditingController();
  final origen = TextEditingController();
  final pedido = TextEditingController();
  final entrega = TextEditingController();

  /// Solo en "Traslado proveedor": lo anotado a mano en la guía (B y P).
  final bultos = TextEditingController();
  final peso = TextEditingController();

  bool get sinMedidas => bultos.text.trim().isEmpty || peso.text.trim().isEmpty;

  /// Lo que está mal escrito en los bultos o el peso (vacíos no es error).
  String? get errorMedidas {
    if (bultos.text.trim().isNotEmpty && bultosEscritos(bultos.text) == null) {
      return 'Revisa los bultos: solo un número entero.';
    }
    if (peso.text.trim().isNotEmpty && pesoEscrito(peso.text) == null) {
      return 'Revisa el peso: solo el número, en kg.';
    }
    return null;
  }

  /// El comprobante de agencia pegado en la guía, si la IA lo encontró.
  ComprobanteAgencia? comprobante;

  /// El transportista no lo elige: agencia si la IA vio el comprobante de
  /// una agencia en la foto; si no, cliente final (al entregar se vuelve a
  /// mirar).
  TipoEntrega get tipo =>
      comprobante != null ? TipoEntrega.agencia : TipoEntrega.clienteFinal;
  bool enCola = true;
  bool leyendo = false;
  String? avisoLectura;
  bool enviando = false;
  String? error;

  /// Ya la registró hoy y dijo que sí la registra otra vez.
  bool repetidaConfirmada = false;

  /// El servidor no la registró porque ya la tenía hoy: la hora de ese
  /// registro ("09:14").
  String? repetidaA;

  // Cuándo pasó cada paso (se muestra debajo de cada uno).
  final tomada = DateTime.now();
  DateTime? leida;
  bool lecturaFallida = false;
  DateTime? verificada;
  DateTime? registrada;

  void dispose() {
    for (final c in [
      numero,
      destinatario,
      destino,
      origen,
      pedido,
      entrega,
      bultos,
      peso,
    ]) {
      c.dispose();
    }
  }
}

/// Flujo de "Asignación" (ARCHITECTURE.md, sección 4.1): el transportista
/// fotografía las guías antes de salir. Puede tomar o elegir VARIAS fotos
/// seguidas: cada una queda como una tarjeta que la IA va llenando en
/// paralelo (Gemini con visión, vía backend/src/ocrAgente.js) mientras él
/// sigue fotografiando. Revisa y corrige lo que haga falta, y registra
/// todas las que estén listas de una vez. El GPS es obligatorio. Un
/// transportista no registra el mismo número dos veces dentro de 20
/// minutos (otro transportista sí puede).
class CaptureFlowScreen extends StatefulWidget {
  const CaptureFlowScreen({
    super.key,
    this.despachoCorte = false,
    this.codigoCorte,
    this.transporteCarga,
  });

  /// Despacho Corte: las guías se registran igual, pero unidas en un solo
  /// despacho que sale y llega junto (sin foto al llegar).
  final bool despachoCorte;

  /// Para sumar guías a un Despacho Corte que ya está en camino.
  final String? codigoCorte;

  /// Solo los almaceneros: las guías se van con este transporte de carga y
  /// quedan cerradas al registrarlas.
  final String? transporteCarga;

  /// Los tests los reemplazan (no hay cámara ahí). El GPS, en
  /// `Ubicacion.leer`.
  @visibleForTesting
  static Future<List<Uint8List>> Function() tomarFoto = fotoDeCamara;
  @visibleForTesting
  static Future<List<Uint8List>> Function() elegirFotos = fotosDeGaleria;

  @override
  State<CaptureFlowScreen> createState() => _CaptureFlowScreenState();
}

class _CaptureFlowScreenState extends State<CaptureFlowScreen>
    with GpsTransportista {
  bool _abriendoFotos = false;
  bool _registrando = false;
  final _borradores = <_Borrador>[];
  final _cola = <_Borrador>[];
  int _leyendoAhora = 0;
  int _siguienteId = 0;

  /// El código del Despacho Corte una vez creado: si registra más guías
  /// desde esta misma pantalla, se suman al mismo corte.
  late String? _codigoCorte = widget.codigoCorte;

  @override
  void dispose() {
    for (final b in _borradores) {
      b.dispose();
    }
    super.dispose();
  }

  /// La sucursal donde está el transportista (por el GPS), si hay.
  /// Con una ubicación aproximada no se sabe: no se adivina.
  Sucursal? _sucursalAqui(AppState appState) =>
      gpsActivo && !gpsAproximado && lat != null && lng != null
      ? appState.sucursalEnPunto(lat!, lng!)
      : null;

  /// Se van con un transporte de carga.
  bool get _conTransporte => widget.transporteCarga != null;

  /// Ubicación aproximada: se pide confirmar antes de registrar, porque
  /// las guías quedarían marcadas lejos de donde se recogieron.
  Future<bool> _confirmarAproximada() async {
    if (!gpsAproximado) return true;
    final precision = Ubicacion.textoPrecision(posicionGps!);
    final seguir = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Ubicación aproximada'),
        content: Text(
          'Tu celular da una ubicación con un error de $precision. Las '
          'guías quedarán marcadas en ese punto y no en la sucursal o lugar '
          'donde las recoges.\n\nActiva la ubicación precisa o lee de '
          'nuevo antes de registrar.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Registrar igual'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Corregir ubicación'),
          ),
        ],
      ),
    );
    return seguir ?? false;
  }

  /// Con un transporte: lo que la IA no leyó con seguridad se pide aquí,
  /// todo junto (pueden ser 30 fotos). false si cerró sin despachar.
  Future<bool> _confirmarSinMedidas(List<_Borrador> listas) async {
    if (!_conTransporte) return true;
    final faltan = [
      for (final b in listas)
        if (b.sinMedidas) b,
    ];
    if (faltan.isEmpty) return true;
    final seguir = await showDialog<bool>(
      context: context,
      builder: (_) => _CompletarMedidas(faltan),
    );
    if (mounted) setState(() {});
    return seguir ?? false;
  }

  Future<void> _agregarFotos(Future<List<Uint8List>> Function() origen) async {
    setState(() => _abriendoFotos = true);
    try {
      final elegidas = await origen();
      if (!mounted || elegidas.isEmpty) return;
      final espacio = maxGuiasPorCarga - _borradores.length;
      final fotos = elegidas.take(espacio < 0 ? 0 : espacio).toList();
      if (fotos.length < elegidas.length) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Máximo $maxGuiasPorCarga guías por carga: '
              '${fotos.isEmpty ? 'no se agregó ninguna' : 'se agregaron las primeras ${fotos.length}'}. '
              'Registra estas y luego carga el resto.',
            ),
          ),
        );
      }
      if (fotos.isEmpty) return;
      setState(() {
        for (final foto in fotos) {
          final b = _Borrador(foto, _siguienteId++);
          _borradores.add(b);
          _cola.add(b);
        }
      });
      _leerSiguientes();
      // Cada tanda de fotos lleva la ubicación del momento.
      refrescarGps();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('No se pudo abrir la foto: $e')));
    } finally {
      if (mounted) setState(() => _abriendoFotos = false);
    }
  }

  /// Lee con IA hasta [_lecturasSimultaneas] fotos a la vez.
  void _leerSiguientes() {
    while (_leyendoAhora < _lecturasSimultaneas && _cola.isNotEmpty) {
      final b = _cola.removeAt(0);
      if (!_borradores.contains(b)) continue;
      _leyendoAhora++;
      _leer(b).whenComplete(() {
        _leyendoAhora--;
        if (mounted) _leerSiguientes();
      });
    }
  }

  Future<void> _leer(_Borrador b) async {
    setState(() {
      b.enCola = false;
      b.leyendo = true;
    });
    try {
      final appState = context.read<AppState>();
      final datos = await _leerConReintentos(appState, b);
      if (datos == null || !mounted || !_borradores.contains(b)) return;
      setState(() {
        b.avisoLectura = null;
        void llenar(TextEditingController c, String? valor) {
          if (valor != null && c.text.trim().isEmpty) c.text = valor;
        }

        llenar(b.numero, datos.numeroGuia);
        llenar(b.destinatario, datos.destinatario);
        llenar(b.destino, datos.destino);
        llenar(b.origen, datos.origen);
        llenar(b.pedido, datos.numeroPedido);
        llenar(b.entrega, datos.numeroEntrega);
        if (_conTransporte) {
          llenar(b.bultos, datos.bultos?.toString());
          llenar(b.peso, datos.peso == null ? null : numeroCorto(datos.peso!));
        }
        b.comprobante ??= datos.comprobante;
        if (datos.numeroGuia == null) {
          b.avisoLectura = 'No se leyó el número: escríbelo.';
        }
      });
    } catch (e) {
      if (!mounted || !_borradores.contains(b)) return;
      setState(() {
        b.avisoLectura = 'No se pudo leer la foto: completa los datos.';
        b.lecturaFallida = true;
      });
    } finally {
      if (mounted && _borradores.contains(b)) {
        setState(() {
          b.leyendo = false;
          b.leida = DateTime.now();
        });
      }
    }
  }

  /// Lee la foto; si la IA está ocupada, espera y lo vuelve a intentar
  /// (ver [esperasIAOcupada]). null si quitaron la foto mientras tanto.
  Future<DatosGuiaLeida?> _leerConReintentos(
    AppState appState,
    _Borrador b,
  ) async {
    for (var intento = 0; ; intento++) {
      try {
        return await appState.leerGuiaConIA(b.foto, medidas: _conTransporte);
      } on ApiException catch (e) {
        if (!e.esLimiteTemporal || intento >= esperasIAOcupada.length) {
          rethrow;
        }
      }
      if (!mounted || !_borradores.contains(b)) return null;
      setState(() => b.avisoLectura = 'La IA está ocupada: reintentando…');
      await Future<void>.delayed(esperasIAOcupada[intento]);
      if (!mounted || !_borradores.contains(b)) return null;
    }
  }

  void _quitar(_Borrador b) {
    setState(() {
      _borradores.remove(b);
      _cola.remove(b);
    });
    b.dispose();
  }

  /// Por qué este borrador no se puede registrar todavía (null = listo).
  String? _falta(_Borrador b, AppState appState) {
    if (b.registrada != null) return 'Registrada';
    if (b.enCola || b.leyendo) return 'Leyendo…';
    final numero = b.numero.text.trim();
    if (numero.isEmpty) return 'Falta el número de guía.';
    final repetida = _borradores.any(
      (o) => o != b && o.id < b.id && o.numero.text.trim() == numero,
    );
    if (repetida) return 'Esta guía ya está en otra foto de esta lista.';
    if (b.destinatario.text.trim().isEmpty) return 'Falta el destinatario.';
    if (b.origen.text.trim().isEmpty && _sucursalAqui(appState) == null) {
      return 'Falta el punto de partida.';
    }
    if (b.destino.text.trim().isEmpty) return 'Falta el destino.';
    return b.errorMedidas;
  }

  /// Registra a la vez todas las que están listas; las que fallan se
  /// quedan en la lista con su error.
  Future<void> _registrarListas() async {
    final appState = context.read<AppState>();
    final listas = [
      for (final b in _borradores)
        if (!b.enviando && _falta(b, appState) == null) b,
    ];
    if (listas.isEmpty || !gpsActivo) return;
    if (!await _confirmarAproximada() || !mounted) return;
    if (!await _confirmarSinMedidas(listas) || !mounted) return;
    // ¿Alguna ya la registró hoy? Que él decida si la repite.
    // Con transporte de carga lo decide el servidor: una que ya tenía
    // pendiente no se repite, se despacha esa misma.
    if (!_conTransporte &&
        (!await _decidirRepetidas(listas, _repetidasDe(appState, listas)) ||
            !mounted)) {
      return;
    }
    if (listas.isEmpty) return;
    setState(() {
      _registrando = true;
      for (final b in listas) {
        b.enviando = true;
        b.error = null;
      }
    });
    await _registrar(appState, listas);
    if (!mounted) return;
    // Si su lista estaba atrasada, el servidor es el que avisa: se le
    // pregunta igual y, si dice que sí, se registran.
    final delServidor = {
      for (final b in listas)
        if (b.registrada == null &&
            b.repetidaA != null &&
            !b.repetidaConfirmada)
          b: 'ya la registraste hoy${b.repetidaA!.isEmpty ? '' : ' a las ${b.repetidaA}'}',
    };
    if (delServidor.isNotEmpty) {
      setState(() => _registrando = false);
      await _decidirRepetidas(listas, delServidor);
      if (!mounted || _borradores.isEmpty) return;
      final reintentar = [
        for (final b in delServidor.keys)
          if (b.repetidaConfirmada && _borradores.contains(b)) b,
      ];
      if (reintentar.isNotEmpty) {
        setState(() {
          _registrando = true;
          for (final b in reintentar) {
            b.enviando = true;
            b.error = null;
          }
        });
        await _registrar(appState, reintentar);
        if (!mounted) return;
      }
    }
    final enviadas = listas.where(_borradores.contains).toList();
    final ok = enviadas.where((b) => b.registrada != null).length;
    final fallidas = enviadas.length - ok;
    setState(() => _registrando = false);
    if (enviadas.isEmpty) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          [
            if (ok > 0 && widget.despachoCorte)
              'Despacho Corte $_codigoCorte · '
                  '${ok == 1 ? '1 guía' : '$ok guías'} en ruta'
            else if (ok > 0 && _conTransporte)
              '${ok == 1 ? '1 guía despachada' : '$ok guías despachadas'} '
                  'con ${widget.transporteCarga}'
            else if (ok > 0)
              ok == 1
                  ? '1 guía asignada · en ruta'
                  : '$ok guías asignadas · en ruta',
            if (fallidas > 0)
              fallidas == 1
                  ? '1 no se pudo registrar'
                  : '$fallidas no se pudieron registrar',
          ].join(' · '),
        ),
      ),
    );
    // Se ve el paso "Registrada" un momento y luego salen de la lista.
    if (ok == 0) return;
    await Future<void>.delayed(_pausaRegistrada);
    if (!mounted) return;
    setState(() {
      for (final b in _borradores.where((b) => b.registrada != null).toList()) {
        _borradores.remove(b);
        b.dispose();
      }
    });
    if (_borradores.isEmpty) Navigator.of(context).pop();
  }

  /// Las que ya registró hoy (según su lista), con el motivo para el aviso.
  Map<_Borrador, String> _repetidasDe(
    AppState appState,
    List<_Borrador> listas,
  ) {
    final repetidas = <_Borrador, String>{};
    for (final b in listas) {
      if (b.repetidaConfirmada) continue;
      final previa = appState.registradaHoy(b.numero.text.trim());
      if (previa != null) {
        repetidas[b] =
            'ya la registraste hoy a las '
            '${DateFormat('HH:mm').format(previa.toLocal())}';
      }
    }
    return repetidas;
  }

  /// Avisa que se está repitiendo la tarea. Si dice que sí, quedan
  /// confirmadas; si no, salen de [listas] y de la pantalla. Devuelve false
  /// si cerró el aviso sin elegir (no se registra nada).
  Future<bool> _decidirRepetidas(
    List<_Borrador> listas,
    Map<_Borrador, String> repetidas,
  ) async {
    if (repetidas.isEmpty) return true;
    final registrar = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(
          Icons.content_copy_rounded,
          color: Color(0xFFB45309),
          size: 32,
        ),
        title: Text(
          repetidas.length == 1 ? 'Tarea repetida' : 'Tareas repetidas',
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final e in repetidas.entries)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: e.key.numero.text.trim(),
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      TextSpan(text: ' · ${e.value}'),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 4),
            Text(
              repetidas.length == 1
                  ? '¿La registras de nuevo?'
                  : '¿Las registras de nuevo?',
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('No registrar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Sí, registrar'),
          ),
        ],
      ),
    );
    if (registrar == null || !mounted) return false;
    setState(() {
      for (final b in repetidas.keys) {
        if (registrar) {
          b.repetidaConfirmada = true;
          b.repetidaA = null;
          b.error = null;
        } else {
          listas.remove(b);
          _borradores.remove(b);
          b.dispose();
        }
      }
    });
    if (_borradores.isEmpty) Navigator.of(context).pop();
    return true;
  }

  /// Registra todas con un solo pedido (carga masiva): las que se crean
  /// salen de la lista y las que no se quedan con su error. Devuelve si
  /// cada una se registró.
  Future<List<bool>> _registrar(
    AppState appState,
    List<_Borrador> listas,
  ) async {
    // Dentro del perímetro de una sucursal, salen de ahí.
    final sucursal = _sucursalAqui(appState)?.nombre;
    try {
      final carga = await appState.asignarLote(
        despachoCorte: widget.despachoCorte,
        codigoCorte: _codigoCorte,
        transporteCarga: widget.transporteCarga,
        [
          for (final b in listas)
            GuiaNueva(
              numeroGuia: b.numero.text.trim(),
              tipoEntrega: b.tipo,
              origen: sucursal ?? b.origen.text.trim(),
              destino: b.destino.text.trim(),
              transportista: appState.transportistaActual,
              destinatario: b.destinatario.text.trim(),
              lat: lat!,
              lng: lng!,
              numeroPedido: b.pedido.text.trim(),
              numeroEntrega: b.entrega.text.trim(),
              comprobante: b.comprobante,
              confirmarRepetida: b.repetidaConfirmada,
              bultos: bultosEscritos(b.bultos.text),
              peso: pesoEscrito(b.peso.text),
            ),
        ],
      );
      final resultados = carga.resultados;
      _codigoCorte ??= carga.despachoCorte;
      if (mounted) {
        setState(() {
          for (var i = 0; i < listas.length; i++) {
            final b = listas[i];
            final error = i < resultados.length
                ? resultados[i].error
                : 'No se pudo registrar.';
            b.enviando = false;
            if (error == null) {
              b.registrada = DateTime.now();
            } else {
              b.error = error;
              b.repetidaA = i < resultados.length
                  ? resultados[i].repetidaA
                  : null;
            }
          }
        });
      }
      return [
        for (var i = 0; i < listas.length; i++)
          i < resultados.length && resultados[i].guia != null,
      ];
    } catch (e) {
      final mensaje = e is ApiException ? e.mensaje : 'Error de conexión: $e';
      if (mounted) {
        setState(() {
          for (final b in listas) {
            b.enviando = false;
            b.error = mensaje;
          }
        });
      }
      return [for (final _ in listas) false];
    }
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    // La hora de "Verificada": cuando quedó con todos los datos.
    for (final b in _borradores) {
      if (b.registrada != null) continue;
      if (_falta(b, appState) == null) {
        b.verificada ??= DateTime.now();
      } else {
        b.verificada = null;
      }
    }
    final listas = _borradores
        .where((b) => !b.enviando && _falta(b, appState) == null)
        .length;
    final leyendo = _borradores.where((b) => b.enCola || b.leyendo).length;
    final puedeFotografiar =
        gpsActivo && !_abriendoFotos && _borradores.length < maxGuiasPorCarga;

    return Scaffold(
      appBar: BarraIpesa(
        title: Text(
          _conTransporte
              ? 'Traslado proveedor'
              : widget.despachoCorte
              ? 'Despacho Corte${_codigoCorte == null ? '' : ' · $_codigoCorte'}'
              : 'Nuevas guías · Asignación',
        ),
      ),
      bottomNavigationBar: _borradores.isEmpty
          ? null
          : AnchoComodo(
              abajo: true,
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (leyendo > 0)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Text(
                            leyendo == 1
                                ? 'La IA está leyendo 1 foto…'
                                : 'La IA está leyendo $leyendo fotos…',
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Ipesa.textoSuave),
                          ),
                        ),
                      FilledButton.icon(
                        onPressed: listas > 0 && gpsActivo && !_registrando
                            ? _registrarListas
                            : null,
                        icon: _registrando
                            ? const SizedBox.square(
                                dimension: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Ipesa.negro,
                                ),
                              )
                            : const Icon(Icons.check_circle),
                        label: Text(
                          _registrando
                              ? (_conTransporte
                                    ? 'Despachando…'
                                    : 'Registrando…')
                              : listas <= 1
                              ? (widget.despachoCorte || _conTransporte
                                    ? 'Despachar guía'
                                    : 'Registrar guía')
                              : (widget.despachoCorte || _conTransporte
                                    ? 'Despachar $listas guías'
                                    : 'Registrar $listas guías'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
      body: AnchoComodo(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          children: [
            if (widget.transporteCarga case final t?) ...[
              _TransporteElegido(nombre: t),
              const SizedBox(height: 10),
            ],
            tarjetaGps(
              textoActivo: 'Ubicación disponible: se adjuntará a cada guía.',
              textoApagado: 'Obligatorio: sin GPS no se puede subir ningún registro fotográfico.',
            ),
            if (_sucursalAqui(appState) case final aqui?) ...[
              const SizedBox(height: 10),
              AvisoSucursal(
                nombre: aqui.nombre,
                detalle: 'Será el punto de partida de las guías que registres.',
              ),
            ],
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: puedeFotografiar
                        ? () => _agregarFotos(CaptureFlowScreen.tomarFoto)
                        : null,
                    icon: const Icon(Icons.camera_alt),
                    label: Text(
                      _borradores.isEmpty ? 'Tomar foto' : 'Otra foto',
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: puedeFotografiar
                        ? () => _agregarFotos(CaptureFlowScreen.elegirFotos)
                        : null,
                    icon: const Icon(Icons.photo_library_outlined),
                    label: Text(
                      _borradores.isEmpty
                          ? 'Galería'
                          : 'Galería · ${_borradores.length}/$maxGuiasPorCarga',
                    ),
                  ),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                gpsActivo
                    ? 'Puedes tomar varias fotos seguidas o elegir hasta '
                          '$maxGuiasPorCarga de la galería: la IA las lee '
                          'mientras sigues.'
                    : 'Activa el GPS para habilitar la cámara.',
                style: TextStyle(
                  color: gpsActivo ? Ipesa.textoSuave : Colors.red,
                  fontSize: 13,
                ),
              ),
            ),
            for (final b in _borradores) ...[
              const SizedBox(height: 14),
              _TarjetaBorrador(
                key: ValueKey(b.id),
                borrador: b,
                falta: _falta(b, appState),
                conTransporte: _conTransporte,
                sucursalAqui: _sucursalAqui(appState)?.nombre,
                onCambio: () => setState(() {}),
                onQuitar: b.enviando || b.registrada != null
                    ? null
                    : () => _quitar(b),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Con qué transporte de carga se van las guías de esta pantalla.
class _TransporteElegido extends StatelessWidget {
  const _TransporteElegido({required this.nombre});

  final String nombre;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
    decoration: BoxDecoration(
      color: Ipesa.negro,
      borderRadius: BorderRadius.circular(Ipesa.radio),
    ),
    child: Row(
      children: [
        const Icon(Icons.local_shipping_outlined, color: Ipesa.verde),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Se van con',
                style: TextStyle(fontSize: 13, color: Ipesa.suaveSobreNegro),
              ),
              Text(nombre, style: Ipesa.titulo(17, color: Colors.white)),
            ],
          ),
        ),
        TextButton(
          style: TextButton.styleFrom(foregroundColor: Colors.white),
          onPressed: () => Navigator.of(context).maybePop(),
          child: const Text('Cambiar'),
        ),
      ],
    ),
  );
}

void _verFoto(BuildContext context, Uint8List foto) => showDialog<void>(
  context: context,
  builder: (_) => Dialog(
    insetPadding: const EdgeInsets.all(12),
    clipBehavior: Clip.antiAlias,
    child: InteractiveViewer(
      maxScale: 5,
      child: Image.memory(foto, fit: BoxFit.contain),
    ),
  ),
);

/// Los bultos (B) y el peso (P) de una guía, uno al lado del otro.
class _CamposMedidas extends StatelessWidget {
  const _CamposMedidas({
    required this.borrador,
    required this.activo,
    required this.onCambio,
  });

  final _Borrador borrador;
  final bool activo;
  final VoidCallback onCambio;

  @override
  Widget build(BuildContext context) {
    Widget campo(TextEditingController c, String etiqueta, bool decimal) =>
        Expanded(
          child: TextField(
            controller: c,
            enabled: activo,
            keyboardType: TextInputType.numberWithOptions(decimal: decimal),
            textInputAction: TextInputAction.next,
            onChanged: (_) => onCambio(),
            decoration: InputDecoration(labelText: etiqueta, isDense: true),
          ),
        );
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: [
          campo(borrador.bultos, 'Bultos', false),
          const SizedBox(width: 8),
          campo(borrador.peso, 'Peso kg', true),
        ],
      ),
    );
  }
}

/// Antes de despachar: las guías a las que les falta el peso o los bultos,
/// juntas, para escribirlos mirando cada foto.
class _CompletarMedidas extends StatefulWidget {
  const _CompletarMedidas(this.guias);

  final List<_Borrador> guias;

  @override
  State<_CompletarMedidas> createState() => _CompletarMedidasState();
}

class _CompletarMedidasState extends State<_CompletarMedidas> {
  @override
  Widget build(BuildContext context) {
    final guias = widget.guias;
    final malos = guias.any((b) => b.errorMedidas != null);
    final completas = !malos && !guias.any((b) => b.sinMedidas);
    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      contentPadding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
      title: const Text('Completa bultos y peso'),
      content: SizedBox(
        width: 480,
        child: ListView(
          shrinkWrap: true,
          children: [
            Text(
              guias.length == 1
                  ? 'En esta guía no se leyeron con seguridad.'
                  : 'En estas ${guias.length} guías no se leyeron con '
                        'seguridad.',
              style: const TextStyle(color: Ipesa.textoSuave),
            ),
            for (final b in guias)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Row(
                  children: [
                    Semantics(
                      button: true,
                      label: 'Ver la foto de ${b.numero.text.trim()}',
                      child: GestureDetector(
                        onTap: () => _verFoto(context, b.foto),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(Ipesa.radio),
                          child: Image.memory(
                            b.foto,
                            width: 56,
                            height: 76,
                            fit: BoxFit.cover,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            b.numero.text.trim(),
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          _CamposMedidas(
                            borrador: b,
                            activo: true,
                            onCambio: () => setState(() {}),
                          ),
                          if (b.errorMedidas case final e?)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                e,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: Colors.red[700],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: malos ? null : () => Navigator.of(context).pop(true),
          child: const Text('Dejar vacío'),
        ),
        FilledButton(
          onPressed: completas ? () => Navigator.of(context).pop(true) : null,
          child: const Text('Despachar'),
        ),
      ],
    );
  }
}

class _TarjetaBorrador extends StatelessWidget {
  const _TarjetaBorrador({
    super.key,
    required this.borrador,
    required this.falta,
    required this.conTransporte,
    required this.sucursalAqui,
    required this.onCambio,
    required this.onQuitar,
  });

  final _Borrador borrador;
  final String? falta;
  final bool conTransporte;

  /// Si está dentro de una sucursal, ese es el punto de partida.
  final String? sucursalAqui;
  final VoidCallback onCambio;
  final VoidCallback? onQuitar;

  /// Foto → Leída por IA → Verificada → Registrada.
  List<PasoRegistro> _pasos() {
    final b = borrador;
    final leyendo = b.enCola || b.leyendo;
    return [
      PasoRegistro(
        'Foto',
        Icons.description_outlined,
        EstadoPaso.hecho,
        hora: b.tomada,
      ),
      PasoRegistro(
        'Leída por IA',
        Icons.auto_awesome_outlined,
        b.leyendo
            ? EstadoPaso.activo
            : b.enCola
            ? EstadoPaso.pendiente
            : b.lecturaFallida
            ? EstadoPaso.aviso
            : EstadoPaso.hecho,
        hora: b.leida,
      ),
      PasoRegistro(
        'Verificada',
        Icons.verified_user_outlined,
        leyendo
            ? EstadoPaso.pendiente
            : b.registrada != null || falta == null
            ? EstadoPaso.hecho
            : EstadoPaso.aviso,
        hora: b.verificada,
      ),
      PasoRegistro(
        conTransporte ? 'Despachada' : 'Registrada',
        Icons.cloud_done_outlined,
        b.registrada != null
            ? EstadoPaso.hecho
            : b.enviando
            ? EstadoPaso.activo
            : b.error != null
            ? EstadoPaso.aviso
            : EstadoPaso.pendiente,
        hora: b.registrada,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final b = borrador;
    final ocupado = b.enCola || b.leyendo || b.enviando || b.registrada != null;
    final rojo = Colors.red[700]!;

    Widget campo(TextEditingController c, String etiqueta) => Padding(
      padding: const EdgeInsets.only(top: 8),
      child: TextField(
        controller: c,
        enabled: !ocupado,
        onChanged: (_) => onCambio(),
        decoration: InputDecoration(labelText: etiqueta, isDense: true),
      ),
    );

    final String estado;
    final Color colorEstado;
    if (b.registrada != null) {
      estado = conTransporte ? 'Despachada' : 'Registrada · en ruta';
      colorEstado = const Color(0xFF1D6B41);
    } else if (b.enviando) {
      estado = conTransporte ? 'Despachando…' : 'Registrando…';
      colorEstado = Ipesa.negro;
    } else if (b.enCola) {
      estado = 'En espera para leer…';
      colorEstado = Ipesa.textoSuave;
    } else if (b.leyendo) {
      estado = b.avisoLectura ?? 'Leyendo con IA…';
      colorEstado = Ipesa.negro;
    } else if (b.error != null) {
      estado = b.error!;
      colorEstado = rojo;
    } else if (falta != null) {
      estado = falta!;
      colorEstado = const Color(0xFF8A4F00);
    } else {
      estado =
          b.avisoLectura ??
          (conTransporte ? 'Lista para despachar' : 'Lista para registrar');
      colorEstado = const Color(0xFF1D6B41);
    }

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                GestureDetector(
                  onTap: () => _verFoto(context, b.foto),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(Ipesa.radio),
                    child: Image.memory(
                      b.foto,
                      width: 72,
                      height: 96,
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
                          if (b.enCola || b.leyendo || b.enviando)
                            const Padding(
                              padding: EdgeInsets.only(right: 6),
                              child: SizedBox.square(
                                dimension: 12,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                            ),
                          Expanded(
                            child: Text(
                              estado,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: colorEstado,
                              ),
                            ),
                          ),
                        ],
                      ),
                      campo(b.numero, 'Número de guía'),
                      campo(b.destinatario, 'Destinatario'),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Quitar esta foto',
                  onPressed: onQuitar,
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(0, 12, 8, 4),
              child: PasosRegistro(pasos: _pasos()),
            ),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (conTransporte) ...[
                    _CamposMedidas(
                      borrador: b,
                      activo: !ocupado,
                      onCambio: onCambio,
                    ),
                    if (!ocupado && b.sinMedidas)
                      Padding(
                        padding: const EdgeInsets.only(top: 6, bottom: 4),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.edit_outlined,
                              size: 16,
                              color: Color(0xFF8A4F00),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                b.bultos.text.trim().isNotEmpty
                                    ? 'Falta el peso: tócalo y escríbelo.'
                                    : b.peso.text.trim().isNotEmpty
                                    ? 'Faltan los bultos: tócalo y escríbelo.'
                                    : 'Faltan bultos y peso: tócalos y '
                                          'escríbelos.',
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF8A4F00),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                  if (sucursalAqui != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.storefront_outlined,
                            size: 18,
                            color: Ipesa.verdeTexto,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Punto de partida: $sucursalAqui',
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                color: Ipesa.negro,
                              ),
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    campo(b.origen, 'Punto de partida'),
                  campo(b.destino, 'Destino'),
                  Row(
                    children: [
                      Expanded(child: campo(b.pedido, 'N° pedido')),
                      const SizedBox(width: 8),
                      Expanded(child: campo(b.entrega, 'N° entrega')),
                    ],
                  ),
                  if (b.comprobante case final c?)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.receipt_long_outlined,
                            size: 18,
                            color: Ipesa.negro,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Comprobante de agencia: ${c.resumen}',
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: Ipesa.etiqueta,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
