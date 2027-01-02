import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../models/comunicado.dart';
import '../../state/app_state.dart';
import '../../theme.dart';
import '../../widgets/comunicados.dart';

final _picker = ImagePicker();
final _fecha = DateFormat('dd/MM/yyyy');

/// Pestaña "Comunicados" del panel: los anuncios que ve el equipo comercial
/// en Rastrear guía. Se publican (una imagen, con fecha de fin opcional) y
/// se eliminan; puede haber varios o ninguno.
class PestanaComunicados extends StatefulWidget {
  const PestanaComunicados({super.key});

  @override
  State<PestanaComunicados> createState() => _PestanaComunicadosState();
}

class _PestanaComunicadosState extends State<PestanaComunicados> {
  List<Comunicado>? _lista;
  String? _error;
  bool _publicando = false;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    try {
      final lista = await context.read<AppState>().listarComunicados();
      if (mounted) {
        setState(() {
          _lista = lista;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  Future<void> _publicar() => context.read<AppState>().mientras(_subir);

  Future<void> _subir() async {
    final archivo = await _picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 2000,
      imageQuality: 88,
    );
    if (archivo == null || !mounted) return;
    final bytes = await archivo.readAsBytes();
    if (!mounted) return;
    final hasta = await showDialog<({bool ok, DateTime? hasta})>(
      context: context,
      builder: (_) => _DialogoPublicar(imagen: bytes),
    );
    if (hasta == null || !hasta.ok || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _publicando = true);
    try {
      await context.read<AppState>().publicarComunicado(
        bytes,
        hasta: hasta.hasta == null
            ? null
            : DateFormat('yyyy-MM-dd').format(hasta.hasta!),
      );
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Comunicado publicado: el equipo comercial ya lo ve.'),
        ),
      );
      await _cargar();
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('$e')));
    } finally {
      if (mounted) setState(() => _publicando = false);
    }
  }

  Future<void> _eliminar(Comunicado c) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('¿Eliminar este comunicado?'),
        content: const Text('El equipo comercial dejará de verlo.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: rojoComunicado,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await context.read<AppState>().eliminarComunicado(c.id);
      setState(() => _lista = [...?_lista]..removeWhere((x) => x.id == c.id));
      messenger.showSnackBar(
        const SnackBar(content: Text('Comunicado eliminado.')),
      );
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final lista = _lista;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          alignment: WrapAlignment.spaceBetween,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: const Text(
                'Los anuncios que ve el equipo comercial al entrar a Rastrear '
                'guía. Puedes tener varios o ninguno.',
                style: TextStyle(color: Ipesa.textoSuave, fontSize: 15),
              ),
            ),
            FilledButton.icon(
              onPressed: _publicando ? null : _publicar,
              icon: _publicando
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2.4),
                    )
                  : const Icon(Icons.add_photo_alternate_outlined),
              label: Text(_publicando ? 'Publicando…' : 'Publicar comunicado'),
            ),
          ],
        ),
        const SizedBox(height: 20),
        if (_error case final e? when lista == null)
          Text(e, style: const TextStyle(color: rojoComunicado))
        else if (lista == null)
          const Center(child: CircularProgressIndicator())
        else if (lista.isEmpty)
          const _SinComunicados()
        else
          Wrap(
            spacing: 16,
            runSpacing: 16,
            children: [
              for (final (i, c) in lista.indexed)
                _TarjetaAdmin(
                  comunicado: c,
                  onVer: () => verComunicados(context, lista, inicio: i),
                  onEliminar: () => _eliminar(c),
                ),
            ],
          ),
      ],
    );
  }
}

class _SinComunicados extends StatelessWidget {
  const _SinComunicados();

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(28),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(Ipesa.radio),
      border: Border.all(color: Ipesa.borde),
    ),
    child: const Column(
      children: [
        Icon(Icons.campaign_outlined, size: 40, color: Ipesa.textoSuave),
        SizedBox(height: 8),
        Text(
          'No hay comunicados publicados.',
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
        ),
        SizedBox(height: 4),
        Text(
          'El equipo comercial no ve ningún anuncio.',
          style: TextStyle(color: Ipesa.textoSuave),
        ),
      ],
    ),
  );
}

class _TarjetaAdmin extends StatelessWidget {
  const _TarjetaAdmin({
    required this.comunicado,
    required this.onVer,
    required this.onEliminar,
  });

  final Comunicado comunicado;
  final VoidCallback onVer;
  final VoidCallback onEliminar;

  @override
  Widget build(BuildContext context) {
    final c = comunicado;
    final hasta = DateTime.tryParse(c.hasta);
    return Container(
      width: 250,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(Ipesa.radio),
        border: Border.all(color: Ipesa.borde),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: onVer,
            child: AspectRatio(
              aspectRatio: 1,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ImagenComunicado(id: c.id),
                  if (!c.vigente)
                    Positioned(
                      left: 8,
                      top: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: .7),
                          borderRadius: BorderRadius.circular(Ipesa.radio),
                        ),
                        child: const Text(
                          'Vencido · ya no se muestra',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        [
                          if (c.publicadoPor.isNotEmpty) c.publicadoPor,
                          if (c.fechaPublicacion case final f?)
                            _fecha.format(f.toLocal()),
                        ].join(' · '),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      Text(
                        hasta == null
                            ? 'Sin fecha de fin'
                            : 'Hasta el ${_fecha.format(hasta)}',
                        style: const TextStyle(color: Ipesa.textoSuave),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Eliminar comunicado',
                  onPressed: onEliminar,
                  icon: const Icon(Icons.delete_outline, color: rojoComunicado),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Vista previa antes de publicar, con la fecha de fin opcional.
class _DialogoPublicar extends StatefulWidget {
  const _DialogoPublicar({required this.imagen});

  final Uint8List imagen;

  @override
  State<_DialogoPublicar> createState() => _DialogoPublicarState();
}

class _DialogoPublicarState extends State<_DialogoPublicar> {
  DateTime? _hasta;

  Future<void> _elegirFecha() async {
    final hoy = DateTime.now();
    final f = await showDatePicker(
      context: context,
      initialDate: _hasta ?? hoy.add(const Duration(days: 7)),
      firstDate: DateTime(hoy.year, hoy.month, hoy.day),
      lastDate: hoy.add(const Duration(days: 365)),
      helpText: 'Mostrar hasta el',
    );
    if (f != null) setState(() => _hasta = f);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Publicar comunicado'),
    content: SizedBox(
      width: 420,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 380),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(Ipesa.radio),
              child: Image.memory(widget.imagen, fit: BoxFit.contain),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              const Icon(Icons.event_outlined, color: Ipesa.textoSuave),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _hasta == null
                      ? 'Se muestra hasta que lo elimines'
                      : 'Se muestra hasta el ${_fecha.format(_hasta!)}',
                ),
              ),
              if (_hasta != null)
                IconButton(
                  tooltip: 'Sin fecha de fin',
                  onPressed: () => setState(() => _hasta = null),
                  icon: const Icon(Icons.close),
                ),
              TextButton(
                onPressed: _elegirFecha,
                child: Text(_hasta == null ? 'Poner fecha' : 'Cambiar'),
              ),
            ],
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancelar'),
      ),
      FilledButton.icon(
        onPressed: () => Navigator.pop(context, (ok: true, hasta: _hasta)),
        icon: const Icon(Icons.campaign_outlined),
        label: const Text('Publicar'),
      ),
    ],
  );
}
