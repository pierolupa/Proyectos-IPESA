import 'package:flutter/material.dart';

import '../../../models/despacho.dart';
import '../../../theme.dart';

/// Lo que comparten las pantallas de "Traslado proveedor".

/// Una caja blanca con su título.
class Caja extends StatelessWidget {
  const Caja({super.key, required this.titulo, required this.children});

  final String titulo;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(top: 12),
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: Ipesa.segmento),
      borderRadius: BorderRadius.circular(Ipesa.radio),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(titulo, style: Ipesa.titulo(15, color: Ipesa.texto)),
        ...children,
      ],
    ),
  );
}

/// Un renglón de una lista: título, detalle y algo a cada lado.
class Renglon extends StatelessWidget {
  const Renglon({
    super.key,
    required this.titulo,
    required this.detalle,
    this.inicio,
    this.fin,
    this.ultimo = false,
    this.onTap,
  });

  final String titulo;
  final String detalle;
  final Widget? inicio;
  final Widget? fin;
  final bool ultimo;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: ultimo
          ? null
          : const BoxDecoration(
              border: Border(bottom: BorderSide(color: Ipesa.borde)),
            ),
      child: Row(
        children: [
          if (inicio case final w?) ...[w, const SizedBox(width: 10)],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  titulo,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: Ipesa.texto,
                  ),
                ),
                if (detalle.isNotEmpty)
                  Text(
                    detalle,
                    style: const TextStyle(
                      fontSize: 13,
                      color: Ipesa.textoSuave,
                    ),
                  ),
              ],
            ),
          ),
          if (fin case final w?) ...[const SizedBox(width: 10), w],
        ],
      ),
    ),
  );
}

/// El botón verde de abajo, siempre a la vista.
class BotonAbajo extends StatelessWidget {
  const BotonAbajo({
    super.key,
    required this.texto,
    required this.icono,
    required this.onPressed,
    this.ocupado = false,
    this.nota,
    this.encima,
  });

  final String texto;
  final IconData icono;
  final VoidCallback? onPressed;
  final bool ocupado;
  final String? nota;
  final Widget? encima;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ?encima,
          if (nota case final n?)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                n,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Ipesa.textoSuave),
              ),
            ),
          FilledButton.icon(
            onPressed: ocupado ? null : onPressed,
            icon: ocupado
                ? const SizedBox.square(
                    dimension: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Ipesa.negro,
                    ),
                  )
                : Icon(icono),
            label: Text(texto),
          ),
        ],
      ),
    ),
  );
}

/// Bultos, peso y volumen. El que falta va marcado; el volumen, solo si la
/// guía lo trae y no se leyó.
class CamposMedidas extends StatelessWidget {
  const CamposMedidas({
    super.key,
    required this.bultos,
    required this.peso,
    required this.volumen,
    required this.onCambio,
    this.volumenPorVer = false,
    this.marcarFaltantes = true,
    this.enfocar = false,
    this.activos = true,
  });

  final TextEditingController bultos;
  final TextEditingController peso;
  final TextEditingController volumen;
  final bool volumenPorVer;
  final VoidCallback onCambio;
  final bool marcarFaltantes;

  /// Abre el teclado en el primero que falta.
  final bool enfocar;
  final bool activos;

  @override
  Widget build(BuildContext context) {
    final faltanBultos = bultosEscritos(bultos.text) == null;
    final faltaPeso = pesoEscrito(peso.text) == null;
    final volumenMal =
        volumen.text.trim().isNotEmpty && volumenEscrito(volumen.text) == null;
    Widget campo(
      String etiqueta,
      TextEditingController c, {
      required bool falta,
      required bool decimal,
      required bool foco,
    }) => Expanded(
      child: TextField(
        controller: c,
        enabled: activos,
        autofocus: foco,
        keyboardType: TextInputType.numberWithOptions(decimal: decimal),
        onChanged: (_) => onCambio(),
        style: const TextStyle(fontSize: 16),
        decoration: InputDecoration(
          // En pantallas angostas se achica en vez de cortarse ("Peso …").
          label: FittedBox(fit: BoxFit.scaleDown, child: Text(etiqueta)),
          floatingLabelBehavior: FloatingLabelBehavior.always,
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 8,
            vertical: 13,
          ),
          enabledBorder: falta && marcarFaltantes
              ? OutlineInputBorder(
                  borderRadius: BorderRadius.circular(Ipesa.radio),
                  borderSide: const BorderSide(color: colorAviso, width: 1.5),
                )
              : null,
        ),
      ),
    );
    return Row(
      children: [
        campo(
          'Bultos',
          bultos,
          falta: faltanBultos,
          decimal: false,
          foco: enfocar && faltanBultos,
        ),
        const SizedBox(width: 8),
        campo(
          'Peso kg',
          peso,
          falta: faltaPeso,
          decimal: true,
          foco: enfocar && !faltanBultos && faltaPeso,
        ),
        const SizedBox(width: 8),
        campo(
          'Vol. m³',
          volumen,
          falta: volumenPorVer || volumenMal,
          decimal: true,
          foco: enfocar && !faltanBultos && !faltaPeso && volumenPorVer,
        ),
      ],
    );
  }
}

const colorAviso = Color(0xFF8A4F00);

/// Qué falta en bultos y peso (null si están bien). El volumen puede ir
/// vacío, pero no mal escrito.
String? faltaMedidas(String bultos, String peso, String volumen) {
  final sinBultos = bultos.trim().isEmpty, sinPeso = peso.trim().isEmpty;
  if (sinBultos && sinPeso) return 'Faltan bultos y peso';
  if (sinBultos) return 'Faltan los bultos';
  if (sinPeso) return 'Falta el peso';
  if (bultosEscritos(bultos) == null) return 'Revisa los bultos';
  if (pesoEscrito(peso) == null) return 'Revisa el peso';
  if (volumen.trim().isNotEmpty && volumenEscrito(volumen) == null) {
    return 'Revisa el volumen';
  }
  return null;
}
