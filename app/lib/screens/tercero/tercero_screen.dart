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

/// El ambiente del transporte tercero: alguien ajeno a la empresa que se
/// lleva una, dos o tres guías. Sin cuenta, sin códigos y sin ubicación, y
/// no ve nada de la operación. Solo dos opciones: recoger (foto de la guía,
/// que la IA lee) y entregar (busca su guía y la cierra con una foto).
class TerceroScreen extends StatelessWidget {
  const TerceroScreen({super.key});

  /// Las pruebas los reemplazan (ahí no hay cámara ni galería).
  @visibleForTesting
  static Future<Uint8List?> Function() tomarFoto = () =>
      _abrirFoto(ImageSource.camera);
  @visibleForTesting
  static Future<Uint8List?> Function() elegirFoto = () =>
      _abrirFoto(ImageSource.gallery);

  @override
  Widget build(BuildContext context) {
    void ir(Widget pantalla) =>
        Navigator.of(context)
            .push(MaterialPageRoute<void>(builder: (_) => pantalla));
    return _Marco(
      hijos: [
        Text('Transporte tercero', style: Ipesa.titulo(28)),
        const SizedBox(height: 4),
        const Text(
          '¿Qué vas a hacer?',
          style: TextStyle(fontSize: 18, color: Ipesa.etiqueta),
        ),
        const SizedBox(height: 22),
        _Opcion(
          icono: Icons.photo_camera,
          titulo: 'Recoger',
          detalle: 'Toma foto a la guía que te llevas',
          onTap: () => ir(const RecogerTercero()),
        ),
        const SizedBox(height: 14),
        _Opcion(
          icono: Icons.where_to_vote,
          titulo: 'Entregar',
          detalle: 'Busca tu guía y ciérrala con una foto',
          verde: true,
          onTap: () => ir(const EntregarTercero()),
        ),
      ],
    );
  }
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

  static Future<(String, String)> quien() async {
    try {
      final p = await SharedPreferences.getInstance();
      return (p.getString(_nombre) ?? '', p.getString(_placa) ?? '');
    } catch (_) {
      return ('', '');
    }
  }

  static Future<void> guardarQuien(String nombre, String placa) async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_nombre, nombre);
      await p.setString(_placa, placa);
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

/// Recoger: su nombre (una vez) y una foto por cada guía. La IA la lee,
/// confirma con un toque y queda registrada.
class RecogerTercero extends StatefulWidget {
  const RecogerTercero({super.key});

  @override
  State<RecogerTercero> createState() => _RecogerTerceroState();
}

class _RecogerTerceroState extends State<RecogerTercero> {
  final _nombre = TextEditingController();
  final _placa = TextEditingController();
  final List<GuiaTercero> _recogidas = [];

  /// Ya dijo quién es: falta la foto.
  bool _conNombre = false;
  String? _ocupado = 'Abriendo…';
  String? _error;

  GuiasApi get _api => context.read<AppState>().api;

  @override
  void initState() {
    super.initState();
    _Memoria.quien().then((q) {
      if (!mounted) return;
      _nombre.text = q.$1;
      _placa.text = q.$2;
      setState(() {
        _conNombre = q.$1.isNotEmpty;
        _ocupado = null;
      });
    });
  }

  @override
  void dispose() {
    _nombre.dispose();
    _placa.dispose();
    super.dispose();
  }

  void _confirmarNombre() {
    final nombre = _nombre.text.trim();
    if (nombre.length < 3) {
      setState(() => _error = 'Escribe tu nombre y apellido.');
      return;
    }
    _Memoria.guardarQuien(nombre, _placa.text.trim());
    setState(() {
      _conNombre = true;
      _error = null;
    });
  }

  /// Foto → la IA la lee → "¿Es esta guía?" → queda registrada.
  Future<void> _foto(Future<Uint8List?> Function() abrir) async {
    setState(() => _error = null);
    try {
      final foto = await abrir();
      if (foto == null || !mounted) return;
      setState(() => _ocupado = 'Leyendo la guía…');
      final leida = await _leer(foto);
      if (!mounted) return;
      setState(() => _ocupado = null);
      final laLleva = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (_) => _ConfirmarGuia(guia: leida.guia),
      );
      if (!mounted || laLleva == null) return;
      if (!laLleva) {
        await _foto(TerceroScreen.tomarFoto);
        return;
      }
      setState(() => _ocupado = 'Registrando…');
      final guia = await _api.registrarGuiaTercero(
        leida.pase,
        nombre: _nombre.text.trim(),
        placa: _placa.text.trim(),
      );
      await _Memoria.recogio(guia.numero);
      if (!mounted) return;
      setState(() {
        _recogidas
          ..removeWhere((g) => g.numero == guia.numero)
          ..add(guia);
      });
    } catch (e) {
      if (mounted) setState(() => _error = _mensaje(e));
    } finally {
      if (mounted) setState(() => _ocupado = null);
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

  @override
  Widget build(BuildContext context) =>
      _Marco(ocupado: _ocupado, hijos: _conNombre ? _fotos() : _quien());

  List<Widget> _quien() => [
    Text('¿Quién lleva la mercadería?', style: Ipesa.titulo(26)),
    const SizedBox(height: 20),
    TextField(
      controller: _nombre,
      textCapitalization: TextCapitalization.words,
      autofillHints: const [AutofillHints.name],
      style: const TextStyle(fontSize: 19),
      decoration: const InputDecoration(labelText: 'Tu nombre y apellido'),
    ),
    const SizedBox(height: 14),
    TextField(
      controller: _placa,
      textCapitalization: TextCapitalization.characters,
      style: const TextStyle(fontSize: 19),
      decoration: const InputDecoration(labelText: 'Placa (si la sabes)'),
      onSubmitted: (_) => _confirmarNombre(),
    ),
    _Error(_error),
    const SizedBox(height: 18),
    _BotonGrande('Continuar', onTap: _confirmarNombre),
  ];

  List<Widget> _fotos() {
    final nada = _recogidas.isEmpty;
    return [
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
      _Error(_error),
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
        const SizedBox(height: 22),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Flexible(
              child: Text(
                [
                  _nombre.text.trim(),
                  _placa.text.trim().toUpperCase(),
                ].where((t) => t.isNotEmpty).join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Ipesa.textoSuave),
              ),
            ),
            TextButton(
              onPressed: () => setState(() => _conNombre = false),
              child: const Text('Cambiar'),
            ),
          ],
        ),
      ] else
        _BotonGrande('Terminar', onTap: () => Navigator.of(context).pop()),
    ];
  }
}

/// Entregar: las que recogió con este celular y un buscador por número; solo
/// salen las pendientes de terceros.
class EntregarTercero extends StatefulWidget {
  const EntregarTercero({super.key});

  @override
  State<EntregarTercero> createState() => _EntregarTerceroState();
}

class _EntregarTerceroState extends State<EntregarTercero> {
  final _campo = TextEditingController();
  List<GuiaTercero> _mias = [];

  /// Lo que encontró la última búsqueda (null: todavía no busca).
  List<GuiaTercero>? _encontradas;
  bool _buscando = false;
  String? _error;
  int _turno = 0;

  GuiasApi get _api => context.read<AppState>().api;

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
    final numeros = await _Memoria.guias();
    if (numeros.isEmpty || !mounted) return;
    try {
      final mias = await _api.pendientesTercero(numeros: numeros);
      if (mounted) setState(() => _mias = mias);
    } catch (_) {
      // Igual puede buscarla por número.
    }
  }

  Future<void> _buscar(String texto) async {
    final turno = ++_turno;
    final digitos = texto.replaceAll(RegExp(r'\D'), '');
    if (digitos.length < 4) {
      setState(() {
        _encontradas = null;
        _buscando = false;
        _error = null;
      });
      return;
    }
    setState(() {
      _buscando = true;
      _error = null;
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
      setState(() => _error = _mensaje(e));
    } finally {
      if (mounted && turno == _turno) setState(() => _buscando = false);
    }
  }

  Future<void> _abrir(GuiaTercero guia) async {
    FocusScope.of(context).unfocus();
    final entregada = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => _EntregarGuia(
          guia: guia,
          enviar: (foto) => _api.entregarTercero(guia.numero, foto),
        ),
      ),
    );
    if (entregada != true || !mounted) return;
    setState(() {
      _mias = [
        for (final g in _mias)
          if (g.numero != guia.numero) g,
      ];
      _encontradas = null;
      _campo.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final encontradas = _encontradas;
    return _Marco(
      entregando: true,
      hijos: [
        Text('Busca tu guía', style: Ipesa.titulo(28)),
        const SizedBox(height: 4),
        const Text(
          'Escribe los últimos números de la guía o de la entrega.',
          style: TextStyle(fontSize: 17, color: Ipesa.etiqueta),
        ),
        const SizedBox(height: 18),
        TextField(
          controller: _campo,
          keyboardType: TextInputType.number,
          style: Ipesa.titulo(24),
          decoration: InputDecoration(
            hintText: 'Ej. 100123',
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
        _Error(_error),
        const SizedBox(height: 20),
        if (encontradas != null) ...[
          if (encontradas.isEmpty)
            const Text(
              'No hay una guía pendiente con esos números. Revísalos o llama '
              'al almacén.',
              style: TextStyle(fontSize: 17),
            ),
          for (final g in encontradas) ...[
            _TarjetaGuia(guia: g, onEntregar: () => _abrir(g)),
            const SizedBox(height: 10),
          ],
        ] else if (_mias.isNotEmpty) ...[
          Text('Las que recogiste', style: Ipesa.titulo(18)),
          const SizedBox(height: 10),
          for (final g in _mias) ...[
            _TarjetaGuia(guia: g, onEntregar: () => _abrir(g)),
            const SizedBox(height: 10),
          ],
        ],
      ],
    );
  }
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

/// Lo que leyó la IA: true si se la lleva, false para tomar otra foto.
class _ConfirmarGuia extends StatelessWidget {
  const _ConfirmarGuia({required this.guia});

  final GuiaTercero guia;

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
        _BotonGrande(
          'Sí, la llevo',
          onTap: () => Navigator.of(context).pop(true),
        ),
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
  const _EntregarGuia({required this.guia, required this.enviar});

  final GuiaTercero guia;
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
      const Text(
        'Toma foto a la guía firmada o al comprobante, lo que tengas.',
        style: TextStyle(fontSize: 19, height: 1.35),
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
