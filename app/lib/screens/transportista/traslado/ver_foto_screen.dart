import 'package:flutter/material.dart';

import '../../../theme.dart';
import '../../../widgets/barra_ipesa.dart';
import 'foto_traslado.dart';
import 'piezas.dart';

/// La foto en grande, para leer el peso y los bultos en ella y escribirlos
/// ahí mismo, sin buscar la guía en papel. Al guardar pasa a la siguiente a
/// la que le falte algo.
class VerFotoScreen extends StatefulWidget {
  const VerFotoScreen({
    super.key,
    required this.fotos,
    required this.inicial,
    this.conMedidas = true,
  });

  final List<FotoTraslado> fotos;
  final int inicial;

  /// false en un consolidado: el peso es de todo el lote.
  final bool conMedidas;

  @override
  State<VerFotoScreen> createState() => _VerFotoScreenState();
}

class _VerFotoScreenState extends State<VerFotoScreen> {
  late int _i = widget.inicial;
  final _zoom = TransformationController();

  @override
  void dispose() {
    _zoom.dispose();
    super.dispose();
  }

  /// La siguiente a la que le falta algo, dando la vuelta.
  int? get _siguiente {
    final n = widget.fotos.length;
    for (var paso = 1; paso < n; paso++) {
      final j = (_i + paso) % n;
      final f = widget.fotos[j];
      if (f.falta != null || f.volumenPorVer) return j;
    }
    return null;
  }

  void _guardar() {
    final sig = _siguiente;
    if (sig == null) {
      Navigator.of(context).pop();
      return;
    }
    _zoom.value = Matrix4.identity();
    setState(() => _i = sig);
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.fotos[_i];
    final falta = f.falta;
    final sinPosicion = widget.fotos.length < 2;
    return Scaffold(
      backgroundColor: Ipesa.fondo,
      appBar: AppBar(
        backgroundColor: Ipesa.negro,
        foregroundColor: Colors.white,
        toolbarHeight: 60,
        leading: const CloseButton(),
        titleSpacing: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              f.leida ? f.lectura.numero : 'Foto',
              style: Ipesa.titulo(17, color: Colors.white),
            ),
            if (f.leida && f.lectura.cliente.isNotEmpty)
              Text(
                f.lectura.cliente,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: Ipesa.fuenteTexto,
                  fontWeight: FontWeight.w400,
                  fontSize: 13,
                  color: Ipesa.suaveSobreNegro,
                ),
              ),
          ],
        ),
        actions: [
          if (!sinPosicion)
            Center(
              child: Padding(
                padding: const EdgeInsets.only(right: 16),
                child: Text(
                  '${_i + 1} de ${widget.fotos.length}',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: ColoredBox(
              color: const Color(0xFF2A2E2C),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  InteractiveViewer(
                    transformationController: _zoom,
                    maxScale: 6,
                    child: Image.memory(
                      f.bytes,
                      key: ValueKey(f.escaneo),
                      fit: BoxFit.contain,
                      semanticLabel: 'Foto de la guía ${f.lectura.numero}',
                      errorBuilder: (_, _, _) => const Center(
                        child: Text(
                          'No se puede mostrar esta foto.',
                          style: TextStyle(color: Colors.white),
                        ),
                      ),
                    ),
                  ),
                  const Positioned(
                    left: 0,
                    right: 0,
                    bottom: 10,
                    child: IgnorePointer(
                      child: Center(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: Color(0xB3111312),
                            borderRadius: BorderRadius.all(Radius.circular(4)),
                          ),
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            child: Text(
                              'Pellizca para acercar',
                              style: TextStyle(
                                fontSize: 13,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          AnchoComodo(
            abajo: true,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (widget.conMedidas && f.leida) ...[
                      Text(
                        falta == null && !f.volumenPorVer
                            ? 'Revisa que coincidan con la foto.'
                            : 'Mira la foto y escribe lo que falta.',
                        style: const TextStyle(
                          fontSize: 14,
                          color: Ipesa.etiqueta,
                        ),
                      ),
                      const SizedBox(height: 14),
                      CamposMedidas(
                        key: ValueKey(f.id),
                        bultos: f.bultos,
                        peso: f.peso,
                        volumen: f.volumen,
                        volumenPorVer: f.volumenPorVer,
                        enfocar: true,
                        onCambio: () => setState(() => f.error = null),
                      ),
                      const SizedBox(height: 14),
                      FilledButton.icon(
                        onPressed: falta == null ? _guardar : null,
                        icon: const Icon(Icons.check),
                        label: Text(
                          _siguiente == null
                              ? 'Guardar'
                              : 'Guardar y ver la siguiente',
                        ),
                      ),
                    ] else ...[
                      if (f.titulo.isNotEmpty) ...[
                        Text(
                          '${f.titulo}: ${f.mensaje}',
                          style: const TextStyle(
                            fontSize: 14,
                            color: Ipesa.etiqueta,
                          ),
                        ),
                        const SizedBox(height: 14),
                      ],
                      OutlinedButton(
                        onPressed: () => Navigator.of(context).pop(),
                        child: const Text('Cerrar'),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
