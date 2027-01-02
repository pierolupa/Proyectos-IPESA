import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../services/guias_api.dart';
import '../../state/app_state.dart';
import '../../theme.dart';
import '../../widgets/barra_ipesa.dart';
import 'ayuda_tercero.dart';

/// Quién es el transporte tercero: la placa es lo que junta sus guías.
typedef QuienTercero = ({String nombre, String placa});

/// Solo letras y números, en mayúsculas.
String _clavePlaca(String v) =>
    v.toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');

/// La placa como se escribe ("ABC-123"; las de moto, "1234-AB"), o '' si no
/// parece una placa.
String placaLimpia(String v) {
  final p = _clavePlaca(v);
  if (!RegExp(r'^(?=.*\d)[A-Z0-9]{5,8}$').hasMatch(p)) return '';
  if (p.length != 6) return p;
  final corte = RegExp(r'^\d{4}').hasMatch(p) ? 4 : 3;
  return '${p.substring(0, corte)}-${p.substring(corte)}';
}

/// El ambiente del transporte tercero: alguien ajeno a la empresa que se
/// lleva una, dos o tres guías. Sin cuenta, sin códigos y sin ubicación, y
/// no ve nada de la operación. Dice su placa y su nombre (una vez) y tiene
/// solo dos opciones: recoger (foto de la guía, que la IA lee) y entregar
/// (ve las de su placa, o busca la suya, y la cierra con una foto).
class TerceroScreen extends StatefulWidget {
  const TerceroScreen({super.key});

  /// Las pruebas los reemplazan (ahí no hay cámara ni galería).
  @visibleForTesting
  static Future<Uint8List?> Function() tomarFoto = () =>
      _abrirFoto(ImageSource.camera);
  @visibleForTesting
  static Future<Uint8List?> Function() elegirFoto = () =>
      _abrirFoto(ImageSource.gallery);

  @override
  State<TerceroScreen> createState() => _TerceroScreenState();
}

class _TerceroScreenState extends State<TerceroScreen> {
  final _nombre = TextEditingController();
  final _placa = TextEditingController();

  /// null: todavía no dice quién es.
  QuienTercero? _quien;
  String? _ocupado = 'Abriendo…';
  String? _error;

  /// Cuántas tiene por entregar.
  int _pendientes = 0;

  @override
  void initState() {
    super.initState();
    _Memoria.quien().then((q) {
      if (!mounted) return;
      _nombre.text = q.nombre;
      _placa.text = q.placa;
      setState(() {
        _quien = q.nombre.isEmpty || q.placa.isEmpty ? null : q;
        _ocupado = null;
      });
      _contar();
    });
  }

  @override
  void dispose() {
    _nombre.dispose();
    _placa.dispose();
    super.dispose();
  }

  Future<void> _contar() async {
    final quien = _quien;
    if (quien == null) return;
    try {
      final suyas = await _pendientesDe(
        context.read<AppState>().api,
        quien.placa,
      );
      if (mounted && _quien == quien) {
        setState(() => _pendientes = suyas.length);
      }
    } catch (_) {
      // Las ve al entrar a «Entregar».
    }
  }

  Future<void> _confirmar() async {
    final placa = placaLimpia(_placa.text);
    final nombre = _nombre.text.trim();
    if (placa.isEmpty) {
      setState(() => _error = 'Escribe la placa completa. Ej. ABC-123.');
      return;
    }
    if (nombre.length < 3) {
      setState(() => _error = 'Escribe tu nombre y apellido.');
      return;
    }
    FocusScope.of(context).unfocus();
    _placa.text = placa;
    final quien = (nombre: nombre, placa: placa);
    await _Memoria.guardarQuien(quien);
    if (!mounted) return;
    setState(() {
      _quien = quien;
      _pendientes = 0;
      _error = null;
    });
    await _contar();
  }

  Future<void> _ir(Widget pantalla) async {
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => pantalla));
    if (mounted) await _contar();
  }

  @override
  Widget build(BuildContext context) => _Marco(
    ocupado: _ocupado,
    hijos: switch (_quien) {
      null => _preguntar(),
      final q => _opciones(q),
    },
  );

  List<Widget> _preguntar() => [
    Text('¿Con qué placa vas?', style: Ipesa.titulo(28)),
    const SizedBox(height: 4),
    const Text(
      'Así te mostramos las guías que tienes pendientes.',
      style: TextStyle(fontSize: 17, color: Ipesa.etiqueta),
    ),
    const SizedBox(height: 20),
    TextField(
      controller: _placa,
      textCapitalization: TextCapitalization.characters,
      autocorrect: false,
      textInputAction: TextInputAction.next,
      inputFormatters: [
        FilteringTextInputFormatter.allow(RegExp('[A-Za-z0-9 -]')),
        LengthLimitingTextInputFormatter(10),
        TextInputFormatter.withFunction(
          (_, v) => v.copyWith(text: v.text.toUpperCase()),
        ),
      ],
      style: Ipesa.titulo(24),
      decoration: const InputDecoration(
        labelText: 'Placa',
        hintText: 'ABC-123',
      ),
    ),
    const SizedBox(height: 14),
    TextField(
      controller: _nombre,
      textCapitalization: TextCapitalization.words,
      autofillHints: const [AutofillHints.name],
      style: const TextStyle(fontSize: 19),
      decoration: const InputDecoration(labelText: 'Tu nombre y apellido'),
      onSubmitted: (_) => _confirmar(),
    ),
    _Error(_error),
    const SizedBox(height: 18),
    _BotonGrande('Continuar', onTap: _confirmar),
    const SizedBox(height: 14),
    const Text(
      'Este celular lo recuerda para la próxima vez.',
      textAlign: TextAlign.center,
      style: TextStyle(color: Ipesa.textoSuave),
    ),
  ];

  List<Widget> _opciones(QuienTercero q) => [
    _Quien(q, onCambiar: () => setState(() => _quien = null)),
    const SizedBox(height: 20),
    Text('¿Qué vas a hacer?', style: Ipesa.titulo(28)),
    const SizedBox(height: 18),
    _Opcion(
      icono: Icons.photo_camera,
      titulo: 'Recoger',
      detalle: 'Toma foto a la guía que te llevas',
      onTap: () => _ir(RecogerTercero(quien: q)),
    ),
    const SizedBox(height: 14),
    _Opcion(
      icono: Icons.where_to_vote,
      titulo: 'Entregar',
      detalle: switch (_pendientes) {
        0 => 'Busca tu guía y ciérrala con una foto',
        1 => 'Tienes 1 guía pendiente',
        final n => 'Tienes $n guías pendientes',
      },
      verde: true,
      onTap: () => _ir(EntregarTercero(quien: q)),
    ),
  ];
}

/// Las de su placa y las que recogió con este celular.
Future<List<GuiaTercero>> _pendientesDe(GuiasApi api, String placa) async =>
    api.pendientesTercero(placa: placa, numeros: await _Memoria.guias());

/// Con qué placa está trabajando.
class _Quien extends StatelessWidget {
  const _Quien(this.quien, {this.onCambiar});

  final QuienTercero quien;
  final VoidCallback? onCambiar;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minHeight: 48),
    padding: const EdgeInsets.only(left: 14),
    decoration: const BoxDecoration(
      color: Colors.white,
      border: Border(left: BorderSide(color: Ipesa.verde, width: 4)),
    ),
    child: Row(
      children: [
        Expanded(
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: quien.placa,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                TextSpan(text: ' · ${quien.nombre}'),
              ],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 16),
          ),
        ),
        if (onCambiar case final cambiar?)
          TextButton(onPressed: cambiar, child: const Text('Cambiar')),
      ],
    ),
  );
}

Future<Uint8List?> _abrirFoto(ImageSource origen) async {
  final archivo = await ImagePicker().pickImage(
    source: origen,
    maxWidth: 1600,
    imageQuality: 80,
  );
  return archivo?.readAsBytes();
}

String _mensaje(Object e) => e is ApiException
    ? e.mensaje
    : 'No hay conexión. Revisa tu internet y vuelve a intentarlo.';

/// Lo que recuerda este celular: quién es y qué guías recogió (para
/// mostrárselas al entregar sin que las busque).
abstract final class _Memoria {
  static const _nombre = 'tercero_nombre';
  static const _placa = 'tercero_placa';
  static const _guias = 'tercero_guias';

  static Future<QuienTercero> quien() async {
    try {
      final p = await SharedPreferences.getInstance();
      return (
        nombre: p.getString(_nombre) ?? '',
        placa: placaLimpia(p.getString(_placa) ?? ''),
      );
    } catch (_) {
      return (nombre: '', placa: '');
    }
  }

  static Future<void> guardarQuien(QuienTercero q) async {
    try {
      final p = await SharedPreferences.getInstance();
      // Con otra placa es otro carro: las que recogió el anterior no son
      // suyas. (Sin placa guardada es quien ya usaba la app: siguen.)
      final antes = placaLimpia(p.getString(_placa) ?? '');
      if (antes.isNotEmpty && antes != q.placa) await p.remove(_guias);
      await p.setString(_nombre, q.nombre);
      await p.setString(_placa, q.placa);
    } catch (_) {
      // Sin almacenamiento, la próxima vez lo escribe de nuevo.
    }
  }

  static Future<List<String>> guias() async {
    try {
      final p = await SharedPreferences.getInstance();
      return p.getStringList(_guias) ?? const [];
    } catch (_) {
      return const [];
    }
  }

  static Future<void> recogio(String numero) async {
    try {
      final p = await SharedPreferences.getInstance();
      final antes = p.getStringList(_guias) ?? const [];
      await p.setStringList(
        _guias,
        [numero, ...antes.where((n) => n != numero)].take(20).toList(),
      );
    } catch (_) {
      // Las busca por número.
    }
  }
}

/// La barra, el contenido centrado y "¿Cómo se hace?" siempre abajo.
class _Marco extends StatelessWidget {
  const _Marco({required this.hijos, this.ocupado, this.entregando = false});

  final List<Widget> hijos;

  /// Qué se está haciendo (null: nada).
  final String? ocupado;
  final bool entregando;

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: ocupado == null,
    child: Scaffold(
      backgroundColor: Ipesa.fondo,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BarraMarca(
            inicio: [
              BotonBarra(
                ayuda: 'Volver',
                icono: Icons.arrow_back,
                onPressed: () => Navigator.of(context).maybePop(),
              ),
            ],
          ),
          Expanded(
            child: ocupado != null
                ? _Ocupado(ocupado!)
                : AnchoComodo(
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
                      children: hijos,
                    ),
                  ),
          ),
          if (ocupado == null)
            _BotonAyuda(
              onTap: () => AyudaTercero.abrir(context, entregando: entregando),
            ),
        ],
      ),
    ),
  );
}

/// Las dos opciones de la entrada, grandes.
class _Opcion extends StatelessWidget {
  const _Opcion({
    required this.icono,
    required this.titulo,
    required this.detalle,
    required this.onTap,
    this.verde = false,
  });

  final IconData icono;
  final String titulo;
  final String detalle;
  final VoidCallback onTap;
  final bool verde;

  @override
  Widget build(BuildContext context) {
    final sobre = verde ? Ipesa.negro : Colors.white;
    return Material(
      color: verde ? Ipesa.verde : Ipesa.negro,
      borderRadius: BorderRadius.circular(Ipesa.radio),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 30),
          child: Row(
            children: [
              Icon(icono, size: 52, color: verde ? Ipesa.negro : Ipesa.verde),
              const SizedBox(width: 18),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(titulo, style: Ipesa.titulo(28, color: sobre)),
                    const SizedBox(height: 2),
                    Text(detalle, style: TextStyle(fontSize: 16, color: sobre)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Lo que espera antes de volver a pedirle a la IA cuando está ocupada.
const _esperasIA = [Duration(seconds: 4), Duration(seconds: 10)];

/// Foto de una guía → la IA la lee → "¿Es esta guía?" → queda registrada a
/// su nombre. Lo usan recoger y, si no encuentra la suya, entregar.
mixin _RegistraGuia<T extends StatefulWidget> on State<T> {
  String? ocupado;
  String? error;

  QuienTercero get quien;
  GuiasApi get _api => context.read<AppState>().api;

  /// La guía registrada; null si no siguió o falló (ver [error]).
  Future<GuiaTercero?> registrar(
    Future<Uint8List?> Function() abrir, {
    required String si,
  }) async {
    setState(() => error = null);
    try {
      final foto = await abrir();
      if (foto == null || !mounted) return null;
      setState(() => ocupado = 'Leyendo la guía…');
      final leida = await _leer(foto);
      if (!mounted) return null;
      setState(() => ocupado = null);
      final esEsta = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (_) => _ConfirmarGuia(guia: leida.guia, si: si),
      );
      if (!mounted || esEsta == null) return null;
      if (!esEsta) return await registrar(TerceroScreen.tomarFoto, si: si);
      setState(() => ocupado = 'Registrando…');
      final guia = await _api.registrarGuiaTercero(
        leida.pase,
        nombre: quien.nombre,
        placa: quien.placa,
      );
      await _Memoria.recogio(guia.numero);
      return guia;
    } catch (e) {
      if (mounted) setState(() => error = _mensaje(e));
      return null;
    } finally {
      if (mounted) setState(() => ocupado = null);
    }
  }

  Future<({GuiaTercero guia, String pase})> _leer(Uint8List foto) async {
    for (var intento = 0; ; intento++) {
      try {
        return await _api.leerGuiaTercero(foto);
      } on ApiException catch (e) {
        if (!e.esLimiteTemporal || intento >= _esperasIA.length) rethrow;
      }
      await Future<void>.delayed(_esperasIA[intento]);
    }
  }
}

/// Recoger: una foto por cada guía. La IA la lee, confirma con un toque y
/// queda registrada.
class RecogerTercero extends StatefulWidget {
  const RecogerTercero({super.key, required this.quien});

  final QuienTercero quien;

  @override
  State<RecogerTercero> createState() => _RecogerTerceroState();
}

class _RecogerTerceroState extends State<RecogerTercero> with _RegistraGuia {
  final List<GuiaTercero> _recogidas = [];

  @override
  QuienTercero get quien => widget.quien;

  Future<void> _foto(Future<Uint8List?> Function() abrir) async {
    final guia = await registrar(abrir, si: 'Sí, la llevo');
    if (guia == null || !mounted) return;
    setState(() {
      _recogidas
        ..removeWhere((g) => g.numero == guia.numero)
        ..add(guia);
    });
  }

  @override
  Widget build(BuildContext context) =>
      _Marco(ocupado: ocupado, hijos: _fotos());

  List<Widget> _fotos() {
    final nada = _recogidas.isEmpty;
    return [
      _Quien(quien),
      const SizedBox(height: 20),
      Text(switch (_recogidas.length) {
        0 => 'Toma foto a la guía',
        1 => 'Llevas 1 guía',
        final n => 'Llevas $n guías',
      }, style: Ipesa.titulo(28)),
      const SizedBox(height: 4),
      Text(
        nada
            ? 'Que se vea la hoja completa. Una foto por cada guía.'
            : 'Ya quedaron registradas. Cuando las entregues, vuelve y toca '
                  '«Entregar».',
        style: const TextStyle(fontSize: 17, color: Ipesa.etiqueta),
      ),
      _Error(error),
      const SizedBox(height: 20),
      for (final g in _recogidas) ...[
        _TarjetaGuia(guia: g, lista: true),
        const SizedBox(height: 10),
      ],
      _BotonGrande(
        nada ? 'Tomar foto' : 'Agregar otra guía',
        icono: Icons.photo_camera,
        suave: !nada,
        onTap: () => _foto(TerceroScreen.tomarFoto),
      ),
      const SizedBox(height: 10),
      if (nada) ...[
        _BotonGrande(
          'Ya tengo la foto',
          icono: Icons.photo_library_outlined,
          suave: true,
          onTap: () => _foto(TerceroScreen.elegirFoto),
        ),
      ] else
        _BotonGrande('Terminar', onTap: () => Navigator.of(context).pop()),
    ];
  }
}

/// Entregar: las que tiene su placa y un buscador por número (solo salen las
/// pendientes de terceros). Si no la encuentra, la sube y la cierra ahí
/// mismo; el servidor las junta si el número ya existía.
class EntregarTercero extends StatefulWidget {
  const EntregarTercero({super.key, required this.quien});

  final QuienTercero quien;

  @override
  State<EntregarTercero> createState() => _EntregarTerceroState();
}

class _EntregarTerceroState extends State<EntregarTercero> with _RegistraGuia {
  final _campo = TextEditingController();

  /// null: cargando.
  List<GuiaTercero>? _mias;

  /// Lo que encontró la última búsqueda (null: todavía no busca).
  List<GuiaTercero>? _encontradas;
  bool _buscando = false;
  int _turno = 0;

  @override
  QuienTercero get quien => widget.quien;

  @override
  void initState() {
    super.initState();
    _cargarMias();
  }

  @override
  void dispose() {
    _campo.dispose();
    super.dispose();
  }

  Future<void> _cargarMias() async {
    try {
      final mias = await _pendientesDe(_api, quien.placa);
      if (mounted) setState(() => _mias = mias);
    } catch (e) {
      // Igual puede buscarla por número.
      if (!mounted) return;
      setState(() {
        _mias = const [];
        error = _mensaje(e);
      });
    }
  }

  Future<void> _buscar(String texto) async {
    final turno = ++_turno;
    final digitos = texto.replaceAll(RegExp(r'\D'), '');
    if (digitos.length < 4) {
      setState(() {
        _encontradas = null;
        _buscando = false;
        error = null;
      });
      return;
    }
    setState(() {
      _buscando = true;
      error = null;
    });
    // Espera a que termine de escribir.
    await Future<void>.delayed(const Duration(milliseconds: 400));
    if (!mounted || turno != _turno) return;
    try {
      final r = await _api.pendientesTercero(buscar: digitos);
      if (!mounted || turno != _turno) return;
      setState(() => _encontradas = r);
    } catch (e) {
      if (!mounted || turno != _turno) return;
      setState(() => error = _mensaje(e));
    } finally {
      if (mounted && turno == _turno) setState(() => _buscando = false);
    }
  }

  /// No la encontró: le toma foto a la guía y pasa de frente a cerrarla.
  Future<void> _subir(Future<Uint8List?> Function() abrir) async {
    FocusScope.of(context).unfocus();
    final guia = await registrar(abrir, si: 'Sí, es esta');
    if (guia == null || !mounted) return;
    // Si no termina de cerrarla, queda en su lista.
    setState(() {
      _mias = [
        guia,
        for (final g in _mias ?? const <GuiaTercero>[])
          if (g.numero != guia.numero) g,
      ];
      _encontradas = null;
      _campo.clear();
    });
    await _abrir(guia, recienSubida: true);
  }

  Future<void> _abrir(GuiaTercero guia, {bool recienSubida = false}) async {
    FocusScope.of(context).unfocus();
    final entregada = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => _EntregarGuia(
          guia: guia,
          recienSubida: recienSubida,
          enviar: (foto) => _api.entregarTercero(
            guia.numero,
            foto,
            nombre: quien.nombre,
            placa: quien.placa,
          ),
        ),
      ),
    );
    if (entregada != true || !mounted) return;
    setState(() {
      _mias = [
        for (final g in _mias ?? const <GuiaTercero>[])
          if (g.numero != guia.numero) g,
      ];
      _encontradas = null;
      _campo.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final mias = _mias;
    final encontradas = _encontradas;
    final lista = encontradas ?? mias ?? const <GuiaTercero>[];
    return _Marco(
      entregando: true,
      ocupado: ocupado ?? (mias == null ? 'Buscando tus guías…' : null),
      hijos: [
        _Quien(quien),
        const SizedBox(height: 20),
        Text(switch (encontradas != null ? 0 : mias?.length ?? 0) {
          0 => 'Busca tu guía',
          1 => 'Tienes 1 guía',
          final n => 'Tienes $n guías',
        }, style: Ipesa.titulo(28)),
        const SizedBox(height: 4),
        Text(
          lista.isNotEmpty
              ? 'Toca la que vas a entregar.'
              : 'Escribe los últimos números de la guía o de la entrega.',
          style: const TextStyle(fontSize: 17, color: Ipesa.etiqueta),
        ),
        const SizedBox(height: 18),
        TextField(
          controller: _campo,
          keyboardType: TextInputType.number,
          style: Ipesa.titulo(22),
          decoration: InputDecoration(
            hintText: 'Buscar por número',
            hintStyle: const TextStyle(
              fontFamily: Ipesa.fuenteTexto,
              fontSize: 18,
              fontWeight: FontWeight.w400,
              color: Ipesa.textoSuave,
            ),
            prefixIcon: const Icon(Icons.search, size: 30, color: Ipesa.negro),
            suffixIcon: _buscando
                ? const Padding(
                    padding: EdgeInsets.all(14),
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 3),
                    ),
                  )
                : null,
          ),
          onChanged: _buscar,
        ),
        _Error(error),
        const SizedBox(height: 16),
        for (final g in lista) ...[
          _TarjetaGuia(guia: g, onEntregar: () => _abrir(g)),
          const SizedBox(height: 10),
        ],
        if (lista.isEmpty && !_buscando)
          _NoEsta(busco: encontradas != null, onSubir: _subir),
      ],
    );
  }
}

/// No tiene guías con su placa o no la encontró: la sube y la cierra.
class _NoEsta extends StatelessWidget {
  const _NoEsta({required this.busco, required this.onSubir});

  final bool busco;
  final void Function(Future<Uint8List?> Function() abrir) onSubir;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            busco
                ? 'No encontramos esa guía'
                : 'No hay guías pendientes con tu placa',
            style: Ipesa.titulo(19),
          ),
          const SizedBox(height: 6),
          Text(
            busco
                ? 'Revisa el número. Si está bien, sube la guía y la cierras '
                      'ahora.'
                : 'Búscala por su número. Si no sale, sube la guía y la '
                      'cierras ahora.',
            style: const TextStyle(fontSize: 16, height: 1.35),
          ),
          const SizedBox(height: 16),
          _BotonGrande(
            'Subir la guía',
            icono: Icons.photo_camera,
            onTap: () => onSubir(TerceroScreen.tomarFoto),
          ),
          const SizedBox(height: 10),
          _BotonGrande(
            'Ya tengo la foto',
            icono: Icons.photo_library_outlined,
            suave: true,
            onTap: () => onSubir(TerceroScreen.elegirFoto),
          ),
        ],
      ),
    ),
  );
}

class _Ocupado extends StatelessWidget {
  const _Ocupado(this.texto);

  final String texto;

  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(
          width: 54,
          height: 54,
          child: CircularProgressIndicator(
            strokeWidth: 6,
            color: Ipesa.verde,
            backgroundColor: Ipesa.segmento,
          ),
        ),
        const SizedBox(height: 20),
        Text(texto, style: Ipesa.titulo(19)),
      ],
    ),
  );
}

class _Error extends StatelessWidget {
  const _Error(this.texto);

  final String? texto;

  @override
  Widget build(BuildContext context) => texto == null
      ? const SizedBox.shrink()
      : Container(
          margin: const EdgeInsets.only(top: 14),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border.all(color: Ipesa.negro, width: 1.5),
            borderRadius: BorderRadius.circular(Ipesa.radio),
          ),
          child: Row(
            children: [
              const Icon(Icons.error_outline, color: Ipesa.negro),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  texto!,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        );
}

/// Botones altos y con letra grande: para quien no usa mucho el celular.
class _BotonGrande extends StatelessWidget {
  const _BotonGrande(
    this.texto, {
    required this.onTap,
    this.icono,
    this.suave = false,
  });

  final String texto;
  final IconData? icono;
  final VoidCallback onTap;

  /// Blanco con borde, para lo que no es lo principal.
  final bool suave;

  @override
  Widget build(BuildContext context) {
    final contenido = Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (icono case final i?) ...[
          Icon(i, size: 28),
          const SizedBox(width: 12),
        ],
        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(texto, style: Ipesa.titulo(19)),
          ),
        ),
      ],
    );
    const alto = Size.fromHeight(64);
    return suave
        ? OutlinedButton(
            onPressed: onTap,
            style: OutlinedButton.styleFrom(
              minimumSize: alto,
              backgroundColor: Colors.white,
            ),
            child: contenido,
          )
        : FilledButton(
            onPressed: onTap,
            style: FilledButton.styleFrom(minimumSize: alto),
            child: contenido,
          );
  }
}

class _BotonAyuda extends StatelessWidget {
  const _BotonAyuda({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: Ipesa.negro,
    child: InkWell(
      onTap: onTap,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.help_outline, color: Ipesa.verde),
              const SizedBox(width: 10),
              Text(
                '¿Cómo se hace?',
                style: Ipesa.titulo(17, color: Colors.white),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Una guía: con el botón para entregarla o, recién recogida, con su visto.
class _TarjetaGuia extends StatelessWidget {
  const _TarjetaGuia({required this.guia, this.onEntregar, this.lista = false});

  final GuiaTercero guia;
  final VoidCallback? onEntregar;
  final bool lista;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(guia.numero, style: Ipesa.titulo(22))),
              if (lista)
                const Icon(
                  Icons.check_circle,
                  size: 30,
                  color: Ipesa.verdeTexto,
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(guia.destinatario, style: const TextStyle(fontSize: 17)),
          if (guia.destino.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              guia.destino,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Ipesa.textoSuave),
            ),
          ],
          if (onEntregar case final entregar?) ...[
            const SizedBox(height: 14),
            _BotonGrande('Entregar esta', onTap: entregar),
          ],
        ],
      ),
    ),
  );
}

/// Lo que leyó la IA: true si es esa, false para tomar otra foto.
class _ConfirmarGuia extends StatelessWidget {
  const _ConfirmarGuia({required this.guia, required this.si});

  final GuiaTercero guia;

  /// El botón para seguir.
  final String si;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(20, 26, 20, 20),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          '¿Es esta guía?',
          style: TextStyle(fontSize: 18, color: Ipesa.etiqueta),
        ),
        const SizedBox(height: 6),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(guia.numero, style: Ipesa.titulo(36)),
        ),
        if (guia.destinatario.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(guia.destinatario, style: const TextStyle(fontSize: 19)),
        ],
        if (guia.destino.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(
            guia.destino,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 16, color: Ipesa.textoSuave),
          ),
        ],
        const SizedBox(height: 24),
        _BotonGrande(si, onTap: () => Navigator.of(context).pop(true)),
        const SizedBox(height: 10),
        _BotonGrande(
          'Tomar otra foto',
          suave: true,
          onTap: () => Navigator.of(context).pop(false),
        ),
      ],
    ),
  );
}

/// Cerrar una guía: la foto que tenga (guía firmada o comprobante) y listo.
class _EntregarGuia extends StatefulWidget {
  const _EntregarGuia({
    required this.guia,
    required this.enviar,
    this.recienSubida = false,
  });

  final GuiaTercero guia;

  /// Acaba de subir la guía: falta la segunda foto.
  final bool recienSubida;
  final Future<void> Function(Uint8List foto) enviar;

  @override
  State<_EntregarGuia> createState() => _EntregarGuiaState();
}

class _EntregarGuiaState extends State<_EntregarGuia> {
  Uint8List? _foto;
  bool _enviando = false;
  bool _lista = false;
  String? _error;

  Future<void> _abrir(Future<Uint8List?> Function() abrir) async {
    try {
      final foto = await abrir();
      if (foto == null || !mounted) return;
      setState(() {
        _foto = foto;
        _error = null;
      });
    } catch (_) {
      if (mounted) setState(() => _error = 'No se pudo abrir la foto.');
    }
  }

  Future<void> _enviar() async {
    setState(() {
      _enviando = true;
      _error = null;
    });
    try {
      await widget.enviar(_foto!);
      if (mounted) setState(() => _lista = true);
    } catch (e) {
      if (!mounted) return;
      setState(
        () => _error = e is ApiException
            ? e.mensaje
            : 'No hay conexión. La foto sigue aquí: vuelve a tocar «Entregar».',
      );
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_lista,
    // Ya entregada: "atrás" también avisa que quedó cerrada.
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop && _lista) Navigator.of(context).pop(true);
    },
    child: _Marco(
      entregando: true,
      ocupado: _enviando ? 'Guardando la foto…' : null,
      hijos: _lista ? _entregada() : _pedirFoto(),
    ),
  );

  List<Widget> _pedirFoto() => [
    if (widget.recienSubida) ...[
      const Row(
        children: [
          _Paso('1 · Guía', listo: true),
          SizedBox(width: 8),
          _Paso('2 · Entrega'),
        ],
      ),
      const SizedBox(height: 20),
    ],
    Text(widget.guia.numero, style: Ipesa.titulo(30)),
    const SizedBox(height: 2),
    Text(widget.guia.destinatario, style: const TextStyle(fontSize: 18)),
    _Error(_error),
    const SizedBox(height: 20),
    if (_foto case final foto?) ...[
      ClipRRect(
        borderRadius: BorderRadius.circular(Ipesa.radio),
        child: Image.memory(
          foto,
          height: 320,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => const SizedBox(height: 120),
        ),
      ),
      const SizedBox(height: 18),
      _BotonGrande('Entregar', onTap: _enviar),
      const SizedBox(height: 10),
      _BotonGrande(
        'Tomar otra foto',
        suave: true,
        onTap: () => _abrir(TerceroScreen.tomarFoto),
      ),
    ] else ...[
      Text(
        '${widget.recienSubida ? 'Ahora toma' : 'Toma'} foto a la guía firmada '
        'o al comprobante, lo que tengas.',
        style: const TextStyle(fontSize: 19, height: 1.35),
      ),
      const SizedBox(height: 20),
      _BotonGrande(
        'Tomar foto',
        icono: Icons.photo_camera,
        onTap: () => _abrir(TerceroScreen.tomarFoto),
      ),
      const SizedBox(height: 10),
      _BotonGrande(
        'Ya tengo la foto',
        icono: Icons.photo_library_outlined,
        suave: true,
        onTap: () => _abrir(TerceroScreen.elegirFoto),
      ),
    ],
  ];

  List<Widget> _entregada() => [
    const SizedBox(height: 40),
    const Center(
      child: CircleAvatar(
        radius: 58,
        backgroundColor: Ipesa.verde,
        child: Icon(Icons.check_rounded, size: 78, color: Ipesa.negro),
      ),
    ),
    const SizedBox(height: 26),
    Text(
      '¡Entrega lista!',
      textAlign: TextAlign.center,
      style: Ipesa.titulo(30),
    ),
    const SizedBox(height: 8),
    Text(
      'La guía ${widget.guia.numero} quedó entregada.',
      textAlign: TextAlign.center,
      style: const TextStyle(fontSize: 18, color: Ipesa.etiqueta),
    ),
    const SizedBox(height: 30),
    _BotonGrande('Continuar', onTap: () => Navigator.of(context).pop(true)),
  ];
}

/// Los dos pasos de quien sube la guía al entregarla.
class _Paso extends StatelessWidget {
  const _Paso(this.texto, {this.listo = false});

  final String texto;
  final bool listo;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: listo ? Ipesa.segmento : Ipesa.negro,
        borderRadius: BorderRadius.circular(Ipesa.radio),
      ),
      child: Row(
        children: [
          Flexible(
            child: Text(
              texto,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: listo ? Ipesa.textoSuave : Colors.white,
              ),
            ),
          ),
          if (listo) ...[
            const SizedBox(width: 6),
            const Icon(Icons.check, size: 18, color: Ipesa.verdeTexto),
          ],
        ],
      ),
    ),
  );
}
