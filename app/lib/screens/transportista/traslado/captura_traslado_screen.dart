import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../../models/despacho.dart';
import '../../../models/flete.dart';
import '../../../models/traslado.dart';
import '../../../services/guias_api.dart';
import '../../../services/nitidez.dart';
import '../../../state/app_state.dart';
import '../../../theme.dart';
import '../../../widgets/barra_ipesa.dart';
import '../capture_flow_screen.dart' show esperasIAOcupada;
import 'flete_traslado.dart';
import 'foto_traslado.dart';
import 'piezas.dart';
import 'ver_foto_screen.dart';

/// Cuántas fotos se leen a la vez (el resto espera su turno).
const _lecturasSimultaneas = 3;

// Suficiente para leer la guía, y pesa poco con los datos del celular.
const _ladoMaximo = 1400.0;
const _calidad = 80;

final _picker = ImagePicker();

Future<List<Uint8List>> _deCamara() async {
  final archivo = await _picker.pickImage(
    source: ImageSource.camera,
    maxWidth: _ladoMaximo,
    maxHeight: _ladoMaximo,
    imageQuality: _calidad,
  );
  return archivo == null ? const [] : [await archivo.readAsBytes()];
}

Future<List<Uint8List>> _deGaleria() async {
  final archivos = await _picker.pickMultiImage(
    maxWidth: _ladoMaximo,
    maxHeight: _ladoMaximo,
    imageQuality: _calidad,
    limit: maxTraslados,
  );
  return [for (final a in archivos) await a.readAsBytes()];
}

/// Las fotos de las guías que se lleva un transporte. La IA lee cada una y,
/// si no está segura del peso o los bultos, la persona los escribe mirando
/// la foto. Individual: cada guía con los suyos, y se despachan las que estén
/// listas. Consolidado: todas juntas con un solo total. Si el transporte está
/// en el tarifario sale también el flete, y si no llega a la ciudad de la guía
/// hay que decir hasta dónde la lleva. Van a la hoja [hoja] (la
/// crea el primer envío) y al terminar devuelve cómo quedó. Las fotos no se
/// guardan.
class CapturaTrasladoScreen extends StatefulWidget {
  const CapturaTrasladoScreen({
    super.key,
    required this.hoja,
    required this.transporte,
    required this.consolidado,
    this.codigo = '',
  });

  /// El id de la hoja y su código, si ya existe ("DESP-0001").
  final String hoja;
  final String codigo;

  final String transporte;
  final bool consolidado;

  /// Los tests los reemplazan (no hay cámara ahí).
  @visibleForTesting
  static Future<List<Uint8List>> Function() tomarFoto = _deCamara;
  @visibleForTesting
  static Future<List<Uint8List>> Function() elegirFotos = _deGaleria;

  @override
  State<CapturaTrasladoScreen> createState() => _CapturaTrasladoScreenState();
}

class _CapturaTrasladoScreenState extends State<CapturaTrasladoScreen> {
  final _fotos = <FotoTraslado>[];
  final _bultos = TextEditingController();
  final _peso = TextEditingController();
  final _volumen = TextEditingController();
  bool _abriendo = false;
  bool _enviando = false;
  int _leyendo = 0;

  /// El código de este consolidado: el mismo si se reintenta tal cual, otro
  /// si cambió algo.
  String? _lote;

  /// Las tarifas del transporte; null mientras se cargan o si no se pudo.
  Tarifario? _tarifario;
  bool _sinTarifario = false;

  /// La ruta elegida para todas las que van a una ciudad (ver [_claveRuta]) y
  /// la del consolidado.
  final _rutas = <String, RutaElegida>{};
  RutaElegida? _rutaLote;

  /// Cómo quedó la hoja después del último envío.
  HojaDespacho? _hoja;

  /// Avisa a la ventana de las fotos seguidas, que va encima de esta pantalla.
  final _cambios = ValueNotifier(0);

  int get _maximo => widget.consolidado ? maxConsolidado : maxTraslados;

  @override
  void initState() {
    super.initState();
    _cargarTarifario();
  }

  /// Si no se puede, se despacha igual, sin flete.
  Future<void> _cargarTarifario() async {
    try {
      final t = await context.read<AppState>().tarifario(widget.transporte);
      if (mounted) setState(() => _tarifario = t);
    } catch (_) {
      if (mounted) setState(() => _sinTarifario = true);
    }
  }

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _cambios.value++;
  }

  @override
  void dispose() {
    for (final f in _fotos) {
      f.dispose();
    }
    _cambios.dispose();
    _bultos.dispose();
    _peso.dispose();
    _volumen.dispose();
    super.dispose();
  }

  void _avisar(String texto) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(texto)));

  /// Las fotos van seguidas: después de cada una se puede tomar otra ahí
  /// mismo, hasta que se toque "Terminar".
  Future<void> _tomarFotos() async {
    final antes = _fotos.length;
    await _agregar(CapturaTrasladoScreen.tomarFoto);
    if (!mounted || _fotos.length == antes) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      builder: (_) => ListenableBuilder(
        listenable: _cambios,
        builder: (_, _) => _FotosSeguidas(
          fotos: _fotos,
          maximo: _maximo,
          alTomarOtra: () => _agregar(CapturaTrasladoScreen.tomarFoto),
          alRepetir: () => _repetir(_fotos.last),
        ),
      ),
    );
  }

  /// Abre la cámara o la galería. Con [enLugarDe], la foto nueva reemplaza a
  /// esa.
  Future<void> _agregar(
    Future<List<Uint8List>> Function() origen, {
    FotoTraslado? enLugarDe,
  }) async {
    setState(() => _abriendo = true);
    try {
      final elegidas = await origen();
      if (!mounted || elegidas.isEmpty) return;
      if (enLugarDe != null) {
        if (!_fotos.contains(enLugarDe)) return;
        setState(() => enLugarDe.cambiar(elegidas.first));
      } else {
        final caben = elegidas.take(_maximo - _fotos.length).toList();
        if (caben.length < elegidas.length) {
          _avisar(
            'Máximo $_maximo guías a la vez: '
            '${caben.isEmpty ? 'no se agregó ninguna' : 'se agregaron las primeras ${caben.length}'}.',
          );
        }
        setState(() => _fotos.addAll(caben.map(FotoTraslado.new)));
      }
      _lote = null;
      _leerSiguientes();
    } catch (_) {
      if (mounted) _avisar('No se pudo abrir la foto. Intenta de nuevo.');
    } finally {
      if (mounted) setState(() => _abriendo = false);
    }
  }

  void _leerSiguientes() {
    while (_leyendo < _lecturasSimultaneas) {
      final f = _fotos.where((f) => f.estado == EstadoFoto.enCola).firstOrNull;
      if (f == null) return;
      f.estado = EstadoFoto.leyendo;
      _leyendo++;
      _leer(f).whenComplete(() {
        _leyendo--;
        if (mounted) {
          setState(() {});
          _leerSiguientes();
        }
      });
    }
  }

  Future<void> _leer(FotoTraslado f) async {
    final foto = f.bytes;
    // La quitaron o la cambiaron por otra mientras se leía.
    bool vale() => mounted && _fotos.contains(f) && identical(f.bytes, foto);
    void terminar(EstadoFoto estado, [String titulo = '', String msg = '']) {
      if (!vale()) return;
      setState(() {
        f.estado = estado;
        f.titulo = titulo;
        f.mensaje = msg;
      });
    }

    final appState = context.read<AppState>();
    try {
      if (await Nitidez.borrosa(foto)) {
        return terminar(
          EstadoFoto.repetir,
          'Foto borrosa',
          'No se envió a la IA. Tómala de nuevo.',
        );
      }
      for (var intento = 0; ; intento++) {
        if (!vale()) return;
        try {
          f.lectura = await appState.leerTraslado(foto);
          break;
        } on ApiException catch (e) {
          if (!e.esLimiteTemporal || intento >= esperasIAOcupada.length) {
            rethrow;
          }
          await Future<void>.delayed(esperasIAOcupada[intento]);
        }
      }
    } on ApiException catch (e) {
      return terminar(EstadoFoto.fallo, 'No se pudo leer', e.mensaje);
    } catch (_) {
      return terminar(
        EstadoFoto.fallo,
        'No se pudo leer',
        'Sin conexión. Reintenta.',
      );
    }
    if (!vale()) return;
    final leida = f.lectura;
    if (leida.falla case final falla?) {
      return switch (falla.lecturas) {
        [final a, final b] => terminar(
          EstadoFoto.repetir,
          'Número dudoso',
          'Una lectura dice $a y la otra $b',
        ),
        _ => terminar(EstadoFoto.repetir, falla.motivo, falla.mensaje),
      };
    }
    if (leida.bultos case final b?) f.bultos.text = '$b';
    if (leida.peso case final p?) f.peso.text = numeroCorto(p);
    if (leida.volumen case final v?) f.volumen.text = numeroCorto(v);
    terminar(EstadoFoto.leida);
  }

  void _quitar(FotoTraslado f) {
    setState(() {
      _fotos.remove(f);
      _lote = null;
    });
    // Después de este cuadro: sus campos todavía están en pantalla.
    WidgetsBinding.instance.addPostFrameCallback((_) => f.dispose());
  }

  void _repetir(FotoTraslado f) =>
      _agregar(CapturaTrasladoScreen.tomarFoto, enLugarDe: f);

  void _reintentar(FotoTraslado f) {
    setState(f.reiniciar);
    _leerSiguientes();
  }

  Future<void> _ver(FotoTraslado f) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => VerFotoScreen(
          fotos: List.of(_fotos),
          inicial: _fotos.indexOf(f),
          conMedidas: !widget.consolidado,
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  String _clave(FotoTraslado f) => f.lectura.numero.toUpperCase();

  /// Ya está en otra foto de la lista.
  bool _repetida(FotoTraslado f) =>
      f.leida &&
      _fotos
          .takeWhile((o) => o != f)
          .any((o) => o.leida && _clave(o) == _clave(f));

  /// Leída y sin problema (el peso se mira aparte).
  bool _buena(FotoTraslado f) => f.leida && !_repetida(f);

  List<FotoTraslado> get _listas => [
    for (final f in _fotos)
      if (_buena(f) &&
          (widget.consolidado ||
              (f.falta == null && !_cargandoTarifario && !_faltaRuta(f))))
        f,
  ];

  bool get _cargandoTarifario => _tarifario == null && !_sinTarifario;

  String get _almacen => sedeDe(context.read<AppState>().transportistaActual);

  /// Las que salen de la misma ciudad y van a la misma ciudad.
  String _claveRuta(FotoTraslado f) =>
      '${_tarifario?.origenDe(f.lectura.partida, _almacen, f.lectura.destino)}|'
      '${ciudadDe(f.lectura.destino)}';

  /// null si no hay tarifario de este transporte.
  FleteGuia? _flete(FotoTraslado f) {
    final t = _tarifario;
    if (t == null || t.vacio || !_buena(f)) return null;
    return FleteGuia.de(
      t,
      guias: [(partida: f.lectura.partida, destino: f.lectura.destino)],
      almacen: _almacen,
      elegida: f.ruta ?? _rutas[_claveRuta(f)],
      bultos: bultosEscritos(f.bultos.text),
      peso: pesoEscrito(f.peso.text),
      volumen: volumenEscrito(f.volumen.text),
    );
  }

  bool _faltaRuta(FotoTraslado f) => _flete(f)?.faltaElegir ?? false;

  FleteGuia? get _fleteLote {
    final t = _tarifario;
    final leidas = _fotos.where(_buena).toList();
    if (t == null || t.vacio || leidas.isEmpty) return null;
    return FleteGuia.de(
      t,
      guias: [
        for (final f in leidas)
          (partida: f.lectura.partida, destino: f.lectura.destino),
      ],
      almacen: _almacen,
      elegida: _rutaLote,
      bultos: bultosEscritos(_bultos.text),
      peso: pesoEscrito(_peso.text),
      volumen: volumenEscrito(_volumen.text),
    );
  }

  /// De dónde sale el flete y, si se quiere (o si falta), otra ruta. [f] es
  /// null en un consolidado.
  Future<void> _verFlete(FleteGuia flete, [FotoTraslado? f]) async {
    final titulo = f?.lectura.numero ?? guiasTexto(_fotos.length);
    if (flete.cuenta != null) {
      final cambiar = await verFlete(
        context,
        flete,
        titulo: titulo,
        transporte: widget.transporte,
      );
      if (!cambiar || !mounted) return;
    }
    final (b, p, v) = f == null
        ? (_bultos, _peso, _volumen)
        : (f.bultos, f.peso, f.volumen);
    final elegida = await elegirRuta(
      context,
      tarifario: _tarifario!,
      transporte: widget.transporte,
      titulo: titulo,
      flete: flete,
      paraTodas: f != null,
      cuenta: (d) => _tarifario!.cuenta(
        d,
        peso: pesoEscrito(p.text),
        bultos: bultosEscritos(b.text),
        volumen: volumenEscrito(v.text),
      ),
    );
    if (elegida == null || !mounted) return;
    setState(() {
      if (f == null) {
        _rutaLote = elegida.ruta;
        _lote = null;
      } else if (elegida.todas) {
        final clave = _claveRuta(f);
        _rutas[clave] = elegida.ruta;
        for (final otra in _fotos) {
          if (otra.leida && _claveRuta(otra) == clave) otra.ruta = null;
        }
      } else {
        f.ruta = elegida.ruta;
      }
    });
  }

  Future<void> _despachar() async {
    final listas = _listas;
    if (listas.isEmpty) return;
    setState(() {
      _enviando = true;
      for (final f in listas) {
        f.error = null;
      }
    });
    final appState = context.read<AppState>();
    final fleteLote = widget.consolidado ? _fleteLote : null;
    try {
      final r = await appState.despacharTraslado(
        [
          for (final f in listas)
            GuiaTraslado(
              escaneo: f.escaneo,
              lectura: f.lectura,
              bultos: widget.consolidado ? null : bultosEscritos(f.bultos.text),
              peso: widget.consolidado ? null : pesoEscrito(f.peso.text),
              volumen: widget.consolidado
                  ? null
                  : volumenEscrito(f.volumen.text),
              flete: widget.consolidado ? fleteLote : _flete(f),
            ),
        ],
        hoja: widget.hoja,
        transporte: widget.transporte,
        consolidado: widget.consolidado
            ? Consolidado(
                id: _lote ??= codigoUnico(),
                bultos: bultosEscritos(_bultos.text)!,
                peso: pesoEscrito(_peso.text)!,
                volumen: volumenEscrito(_volumen.text),
                flete: fleteLote,
              )
            : null,
      );
      if (!mounted) return;
      _hoja = r.hoja ?? _hoja;
      final despachadas = <FotoTraslado>[];
      final avisos = <String>[];
      setState(() {
        for (final (i, x) in r.guias.indexed) {
          final f = listas[i];
          if (x.guardada) {
            despachadas.add(f);
            if (x.aviso case final a?) avisos.add(a);
          } else {
            f.error = x.error;
          }
        }
        _fotos.removeWhere(despachadas.contains);
        _enviando = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        for (final f in despachadas) {
          f.dispose();
        }
      });
      if (avisos.isNotEmpty) {
        await _mostrarRepetidas(avisos);
        if (!mounted) return;
      }
      final ok = despachadas.length;
      final malas = r.guias.length - ok;
      _avisar(
        ok == 0
            ? 'No se despachó: revisa lo marcado.'
            : '${r.codigo.isEmpty ? '' : '${r.codigo} · '}'
                  '${ok == 1 ? '1 guía despachada' : '$ok guías despachadas'}'
                  '${_hoja == null ? '' : ' en ${_hoja!.codigo}'}'
                  '${malas == 0 ? '' : ' · $malas con error'}',
      );
      if (_fotos.isEmpty) Navigator.of(context).pop(_hoja);
    } catch (e) {
      if (!mounted) return;
      _avisar(
        e is ApiException
            ? e.mensaje
            : 'Sin conexión. Vuelve a intentarlo: no se guardará dos veces.',
      );
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  Future<void> _mostrarRepetidas(List<String> avisos) => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(avisos.length == 1 ? 'Guía repetida' : 'Guías repetidas'),
      content: SingleChildScrollView(child: Text(avisos.join('\n\n'))),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Entendido'),
        ),
      ],
    ),
  );

  Future<void> _confirmarSalida() async {
    final salir = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('¿Salir sin despachar?'),
        content: Text('Se pierden las fotos de ${guiasTexto(_fotos.length)}.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Salir'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Seguir aquí'),
          ),
        ],
      ),
    );
    if ((salir ?? false) && mounted) Navigator.of(context).pop(_hoja);
  }

  @override
  Widget build(BuildContext context) {
    final puede = !_abriendo && !_enviando;
    final cabe = _fotos.length < _maximo;
    return PopScope(
      canPop: _fotos.isEmpty,
      onPopInvokedWithResult: (salio, _) {
        if (!salio && !_enviando) _confirmarSalida();
      },
      child: Scaffold(
        backgroundColor: Ipesa.fondo,
        appBar: BarraIpesa(
          title: Text(widget.consolidado ? 'Consolidado' : 'Individual'),
        ),
        bottomNavigationBar: _fotos.isEmpty
            ? null
            : AnchoComodo(abajo: true, child: _botonDespachar()),
        body: AnchoComodo(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 24),
            children: [
              _TransporteElegido(widget.transporte, codigo: widget.codigo),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _BotonFoto(
                      icono: Icons.photo_camera_outlined,
                      texto: _fotos.isEmpty ? 'Tomar foto' : 'Otra foto',
                      onPressed: puede && cabe ? _tomarFotos : null,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _BotonFoto(
                      icono: Icons.photo_library_outlined,
                      texto: 'Galería · ${_fotos.length}/$_maximo',
                      onPressed: puede && cabe
                          ? () => _agregar(CapturaTrasladoScreen.elegirFotos)
                          : null,
                    ),
                  ),
                ],
              ),
              if (_fotos.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 10),
                  child: Text(
                    'Toma las fotos seguidas o elige varias de la galería: '
                    'se leen solas mientras sigues.',
                    style: TextStyle(fontSize: 14, color: Ipesa.textoSuave),
                  ),
                ),
              if (_sinTarifario && _fotos.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Row(
                    children: [
                      const Expanded(
                        child: _Estado(
                          'No se cargaron las tarifas: se despacha sin flete.',
                          bien: false,
                        ),
                      ),
                      TextButton(
                        onPressed: () {
                          setState(() => _sinTarifario = false);
                          _cargarTarifario();
                        },
                        child: const Text('Reintentar'),
                      ),
                    ],
                  ),
                ),
              if (widget.consolidado && _fotos.isNotEmpty)
                ..._cuerpoConsolidado()
              else
                for (final f in _fotos)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: _tarjeta(f),
                  ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _botonDespachar() {
    final leyendo = _fotos.where((f) => f.leyendose).length;
    final nota = leyendo == 0
        ? null
        : leyendo == 1
        ? 'Leyendo 1 foto…'
        : 'Leyendo $leyendo fotos…';
    if (widget.consolidado) {
      final flete = _fleteLote;
      final faltaRuta = flete?.faltaElegir ?? false;
      final completo =
          !_cargandoTarifario &&
          !faltaRuta &&
          _fotos.every(_buena) &&
          faltaMedidas(_bultos.text, _peso.text, _volumen.text) == null;
      return BotonAbajo(
        texto: _enviando ? 'Registrando…' : 'Registrar consolidado',
        icono: Icons.inventory_2_outlined,
        nota:
            nota ??
            (_fotos.every(_buena)
                ? faltaRuta
                      ? 'Elige hasta dónde lo lleva para registrar.'
                      : null
                : 'Repite o quita las fotos marcadas para registrar.'),
        ocupado: _enviando,
        onPressed: completo ? _despachar : null,
      );
    }
    final listas = _listas.length;
    final fletes = [for (final f in _listas) ?_flete(f)?.cuenta?.total];
    final sinRuta = _fotos.where(_faltaRuta).length;
    return BotonAbajo(
      texto: _enviando
          ? 'Despachando…'
          : listas == 0
          ? 'Despachar'
          : 'Despachar ${guiasTexto(listas)}',
      icono: Icons.check,
      encima: fletes.isEmpty
          ? null
          : TotalFlete(fletes.reduce((a, b) => a + b)),
      nota:
          nota ??
          (sinRuta == 0
              ? null
              : 'Falta elegir hasta dónde ${sinRuta == 1 ? 'va 1 guía' : 'van $sinRuta guías'}.'),
      ocupado: _enviando,
      onPressed: listas > 0 ? _despachar : null,
    );
  }

  /// Título, detalle y qué hacer con una foto que no está bien; null si está
  /// bien.
  ({String titulo, String detalle, Widget? boton})? _problema(FotoTraslado f) {
    Widget boton(String texto, void Function(FotoTraslado) alTocar) =>
        _BotonChico(texto, _enviando ? null : () => alTocar(f));
    if (f.leyendose) {
      return (
        titulo: f.estado == EstadoFoto.enCola ? 'En espera…' : 'Leyendo…',
        detalle: '',
        boton: null,
      );
    }
    return switch (f.estado) {
      EstadoFoto.repetir => (
        titulo: f.titulo,
        detalle: f.mensaje,
        boton: boton('Repetir foto', _repetir),
      ),
      EstadoFoto.fallo => (
        titulo: f.titulo,
        detalle: f.mensaje,
        boton: boton('Reintentar', _reintentar),
      ),
      _ when _repetida(f) => (
        titulo: f.lectura.numero,
        detalle: 'Está dos veces en esta lista.',
        boton: boton('Quitar', _quitar),
      ),
      _ => null,
    };
  }

  Widget _tarjeta(FotoTraslado f) {
    final problema = _problema(f);
    final falta = f.falta;
    final flete = _flete(f);
    return Container(
      key: ValueKey(f.id),
      padding: const EdgeInsets.fromLTRB(11, 11, 4, 11),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: Ipesa.segmento),
        borderRadius: BorderRadius.circular(Ipesa.radio),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Miniatura(foto: f, onTap: () => _ver(f)),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            problema?.titulo ?? f.lectura.numero,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: Ipesa.texto,
                            ),
                          ),
                          Text(
                            problema?.detalle ?? f.lectura.cliente,
                            style: const TextStyle(
                              fontSize: 13,
                              color: Ipesa.textoSuave,
                            ),
                          ),
                        ],
                      ),
                    ),
                    _Quitar(_enviando ? null : () => _quitar(f)),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(right: 7),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (problema?.boton case final b?) ...[
                        const SizedBox(height: 8),
                        b,
                      ],
                      if (problema == null) ...[
                        const SizedBox(height: 12),
                        CamposMedidas(
                          bultos: f.bultos,
                          peso: f.peso,
                          volumen: f.volumen,
                          volumenPorVer: f.volumenPorVer,
                          activos: !_enviando,
                          onCambio: () => setState(() => f.error = null),
                        ),
                        if (f.error != null ||
                            falta != null ||
                            f.volumenPorVer ||
                            !(flete?.faltaElegir ?? false)) ...[
                          const SizedBox(height: 7),
                          _Estado(
                            f.error ??
                                (falta != null
                                    ? '$falta: toca la foto para verlo'
                                    : f.volumenPorVer
                                    ? 'Trae volumen (V) y no se lee bien: toca '
                                          'la foto para verlo'
                                    : 'Lista para despachar'),
                            bien:
                                f.error == null &&
                                falta == null &&
                                !f.volumenPorVer,
                          ),
                        ],
                        if (flete != null)
                          FilaFlete(
                            flete: flete,
                            transporte: widget.transporte,
                            onTap: _enviando ? null : () => _verFlete(flete, f),
                          ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _cuerpoConsolidado() {
    final rucs = {
      for (final f in _fotos)
        if (f.leida && f.lectura.ruc.isNotEmpty) f.lectura.ruc,
    };
    return [
      Caja(
        titulo: 'Guías del consolidado · ${_fotos.length}',
        children: [
          for (final f in _fotos)
            _renglonConsolidado(f, ultimo: f == _fotos.last),
        ],
      ),
      if (rucs.length > 1)
        const Padding(
          padding: EdgeInsets.only(top: 10),
          child: _Estado('Ojo: hay guías de más de un RUC.', bien: false),
        ),
      Caja(
        titulo: 'Total de todo el consolidado',
        children: [
          const SizedBox(height: 14),
          CamposMedidas(
            bultos: _bultos,
            peso: _peso,
            volumen: _volumen,
            activos: !_enviando,
            marcarFaltantes: false,
            onCambio: () => setState(() => _lote = null),
          ),
          const SizedBox(height: 10),
          const Text(
            'Se escribe una sola vez, no por guía. El volumen es opcional.',
            style: TextStyle(fontSize: 14, color: Ipesa.textoSuave),
          ),
          if (_fleteLote case final flete?)
            FilaFlete(
              flete: flete,
              transporte: widget.transporte,
              varias: _fotos.length > 1,
              onTap: _enviando ? null : () => _verFlete(flete),
            ),
        ],
      ),
    ];
  }

  Widget _renglonConsolidado(FotoTraslado f, {required bool ultimo}) {
    final problema = _problema(f);
    return Column(
      key: ValueKey(f.id),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Renglon(
          titulo: problema?.titulo ?? f.lectura.numero,
          detalle: f.error ?? problema?.detalle ?? f.lectura.cliente,
          ultimo: ultimo || problema?.boton != null,
          onTap: () => _ver(f),
          inicio: f.leyendose
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Icon(
                  problema == null && f.error == null
                      ? Icons.check
                      : Icons.error_outline,
                  size: 20,
                  color: problema == null && f.error == null
                      ? Ipesa.verdeTexto
                      : colorAviso,
                ),
          fin: _Quitar(_enviando ? null : () => _quitar(f)),
        ),
        if (problema?.boton case final b?) ...[
          Padding(
            padding: const EdgeInsets.only(left: 30, bottom: 10),
            child: b,
          ),
          if (!ultimo) const Divider(height: 1, color: Ipesa.borde),
        ],
      ],
    );
  }
}

class _TransporteElegido extends StatelessWidget {
  const _TransporteElegido(this.nombre, {required this.codigo});

  final String nombre;
  final String codigo;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
    decoration: BoxDecoration(
      color: Ipesa.negro,
      borderRadius: BorderRadius.circular(Ipesa.radio),
    ),
    child: Row(
      children: [
        const Icon(Icons.local_shipping_outlined, color: Ipesa.verde),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                codigo.isEmpty ? 'Se van con' : 'Se agregan a $codigo',
                style: const TextStyle(
                  fontSize: 13,
                  color: Ipesa.suaveSobreNegro,
                ),
              ),
              Text(nombre, style: Ipesa.titulo(16, color: Colors.white)),
            ],
          ),
        ),
      ],
    ),
  );
}

/// La foto que se acaba de tomar y qué sigue: otra, repetirla o terminar.
class _FotosSeguidas extends StatelessWidget {
  const _FotosSeguidas({
    required this.fotos,
    required this.maximo,
    required this.alTomarOtra,
    required this.alRepetir,
  });

  final List<FotoTraslado> fotos;
  final int maximo;
  final VoidCallback alTomarOtra;
  final VoidCallback alRepetir;

  /// Cómo van las lecturas: lo que haya que repetir se sabe con la guía
  /// todavía a la mano.
  Widget _lecturas() {
    final leyendo = fotos.where((f) => f.leyendose).length;
    final leidas = fotos.where((f) => f.leida).length;
    final mal = fotos.length - leyendo - leidas;
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: [
              if (leidas > 0) leidas == 1 ? '1 leída' : '$leidas leídas',
              if (leyendo > 0) 'leyendo $leyendo…',
            ].join(' · '),
          ),
          if (mal > 0)
            TextSpan(
              text: '${mal < fotos.length ? ' · ' : ''}$mal por revisar',
              style: const TextStyle(
                color: colorAviso,
                fontWeight: FontWeight.w700,
              ),
            ),
        ],
      ),
      style: const TextStyle(fontSize: 14, color: Ipesa.textoSuave),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (fotos.isEmpty) return const SizedBox.shrink();
    final cabe = fotos.length < maximo;
    final ultima = fotos.last;
    final mala =
        ultima.estado == EstadoFoto.repetir ||
        ultima.estado == EstadoFoto.fallo;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Foto ${fotos.length}',
            style: Ipesa.titulo(22, color: Ipesa.texto),
          ),
          const SizedBox(height: 2),
          _lecturas(),
          const SizedBox(height: 14),
          Flexible(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(Ipesa.radio),
              child: ColoredBox(
                color: Ipesa.negro,
                child: Image.memory(
                  ultima.bytes,
                  height: MediaQuery.sizeOf(context).height * .46,
                  fit: BoxFit.contain,
                  cacheWidth: 900,
                  gaplessPlayback: true,
                  semanticLabel: 'La última foto',
                ),
              ),
            ),
          ),
          if (mala)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: _Estado(
                '${ultima.titulo}. ${ultima.mensaje}',
                bien: false,
              ),
            ),
          Align(
            child: TextButton.icon(
              onPressed: alRepetir,
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('Repetir esta foto'),
            ),
          ),
          const SizedBox(height: 4),
          FilledButton.icon(
            onPressed: cabe ? alTomarOtra : null,
            icon: const Icon(Icons.photo_camera_outlined),
            label: Text(cabe ? 'Tomar otra foto' : 'Máximo $maximo fotos'),
          ),
          const SizedBox(height: 10),
          OutlinedButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Terminar'),
          ),
        ],
      ),
    );
  }
}

class _BotonFoto extends StatelessWidget {
  const _BotonFoto({
    required this.icono,
    required this.texto,
    required this.onPressed,
  });

  final IconData icono;
  final String texto;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    onPressed: onPressed,
    style: OutlinedButton.styleFrom(
      padding: const EdgeInsets.symmetric(horizontal: 8),
    ),
    icon: Icon(icono, size: 20),
    label: FittedBox(fit: BoxFit.scaleDown, child: Text(texto)),
  );
}

class _BotonChico extends StatelessWidget {
  const _BotonChico(this.texto, this.onPressed);

  final String texto;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => FilledButton(
    onPressed: onPressed,
    style: FilledButton.styleFrom(
      backgroundColor: Ipesa.negro,
      foregroundColor: Colors.white,
      minimumSize: const Size(0, 40),
      padding: const EdgeInsets.symmetric(horizontal: 14),
      textStyle: const TextStyle(
        fontFamily: Ipesa.fuenteTexto,
        fontSize: 14,
        fontWeight: FontWeight.w700,
      ),
    ),
    child: Text(texto),
  );
}

class _Quitar extends StatelessWidget {
  const _Quitar(this.onPressed);

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    onPressed: onPressed,
    tooltip: 'Quitar',
    visualDensity: VisualDensity.compact,
    icon: const Icon(Icons.close, size: 20, color: Ipesa.textoSuave),
  );
}

class _Estado extends StatelessWidget {
  const _Estado(this.texto, {required this.bien});

  final String texto;
  final bool bien;

  @override
  Widget build(BuildContext context) => Text(
    texto,
    style: TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w700,
      color: bien ? Ipesa.verdeTexto : colorAviso,
    ),
  );
}

/// La foto en chico, con la lupa: al tocarla se abre en grande.
class _Miniatura extends StatelessWidget {
  const _Miniatura({required this.foto, required this.onTap});

  final FotoTraslado foto;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Ver foto',
    child: GestureDetector(
      onTap: onTap,
      child: SizedBox(
        width: 64,
        height: 82,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              width: 58,
              height: 76,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: Ipesa.fondo,
                borderRadius: BorderRadius.circular(3),
              ),
              foregroundDecoration: BoxDecoration(
                border: Border.all(color: Ipesa.borde),
                borderRadius: BorderRadius.circular(3),
              ),
              child: Image.memory(
                foto.bytes,
                fit: BoxFit.cover,
                cacheWidth: 180,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => const Icon(
                  Icons.description_outlined,
                  color: Ipesa.textoSuave,
                ),
              ),
            ),
            const Positioned(
              right: 0,
              bottom: 0,
              child: CircleAvatar(
                radius: 12,
                backgroundColor: Ipesa.negro,
                child: Icon(Icons.zoom_in, size: 16, color: Colors.white),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
