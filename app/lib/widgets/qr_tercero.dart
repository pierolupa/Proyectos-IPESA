import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';
import 'marca_rpa.dart';

/// Lo que abre el QR: la app, directo en la pantalla del transporte tercero
/// (ver LoginScreen.tercero).
const enlaceTercero = 'https://distribucion-ipesa-app.vercel.app/?tercero';

/// El QR de [enlaceTercero], ya calculado (nivel Q: se lee aunque la
/// pantalla tenga reflejos). Si cambia el enlace, hay que generarlo de nuevo.
const _qr = [
  '1111111011010101110011101110101111111',
  '1000001001011101001001100011101000001',
  '1011101001110101011111001001001011101',
  '1011101001101111101010101100001011101',
  '1011101011011010010110111000001011101',
  '1000001010001000100001101001101000001',
  '1111111010101010101010101010101111111',
  '0000000000001000011011101010100000000',
  '0111111101111001110100101000000110001',
  '0111010100101100001110011111100101000',
  '1111111100100110111110100110001011101',
  '1101100101101011001001101010101000001',
  '0000101001110010000100000110011111101',
  '1110000010001011110010110000110101110',
  '1111011010000110000100100001110101011',
  '1111100110101010100100011001110100000',
  '0100011000100110011111101111011010101',
  '0111100010100011000111000100100100000',
  '0111111110100101111110011111101100011',
  '1100100110010001110101010001100010000',
  '0000111011100001001000110110011111101',
  '1100110010011000001111010100000100110',
  '0100001011010111101001001111010001111',
  '0011010111010100100101101100010100011',
  '0110101010110000000000101010001110111',
  '1100100010110001011110110001001101010',
  '1001001111000101000110100011001100111',
  '1000110111011100001001111001010100001',
  '1010101000101001111010100111111111101',
  '0000000010010100000001110001100010000',
  '1111111011111100010111000010101011011',
  '1000001011011111010101101010100010011',
  '1011101011101011001001010111111110100',
  '1011101010001100100011101010101011010',
  '1011101010010011100101100001010100101',
  '1000001011110110011111001011110010001',
  '1111111000110010111100100111000101111',
];

/// El QR para el transporte tercero, en chico: en el celular va en el menú,
/// al costado de "Cerrar sesión"; en pantallas más anchas, en la barra. Al tocarlo ocupa toda la pantalla para que el tercero
/// lo escanee con su celular.
class BotonQrTercero extends StatelessWidget {
  const BotonQrTercero({super.key, this.enMenu = false});

  /// Sobre blanco, y al abrirlo se cierra el menú.
  final bool enMenu;

  static bool vaEnMenu(BuildContext context) =>
      MediaQuery.sizeOf(context).width < 600;

  void _abrir(BuildContext context) {
    final navegador = Navigator.of(context);
    if (enMenu) navegador.pop();
    navegador.push(
      PageRouteBuilder<void>(
        pageBuilder: (_, _, _) => const PantallaQrTercero(),
        transitionsBuilder: (_, animacion, _, child) =>
            FadeTransition(opacity: animacion, child: child),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Tooltip(
    message: 'QR para transporte tercero',
    child: Semantics(
      button: true,
      label: 'QR para transporte tercero',
      child: InkWell(
        borderRadius: BorderRadius.circular(Ipesa.radio),
        onTap: () => _abrir(context),
        child: Padding(
          padding: const EdgeInsets.all(3),
          child: Container(
            width: 42,
            height: 42,
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: Colors.white,
              border: enMenu ? Border.all(color: Ipesa.borde) : null,
              borderRadius: BorderRadius.circular(Ipesa.radio),
            ),
            child: const CustomPaint(painter: _PintorQr()),
          ),
        ),
      ),
    ),
  );
}

/// El QR a toda la pantalla. Se cierra tocando donde sea.
class PantallaQrTercero extends StatelessWidget {
  const PantallaQrTercero({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.white,
    body: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => Navigator.of(context).pop(),
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 8, 0),
              child: Row(
                children: [
                  const MarcaRpa(tamano: 40),
                  const Spacer(),
                  IconButton(
                    tooltip: 'Cerrar',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close, size: 30),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Text(
                'Transporte tercero',
                textAlign: TextAlign.center,
                style: Ipesa.titulo(28),
              ),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 20),
              child: Text(
                'Escanéalo con la cámara de tu celular',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 17, color: Ipesa.etiqueta),
              ),
            ),
            // Lo más grande que entre, con su margen blanco (lo necesita la
            // cámara para reconocerlo).
            const Expanded(
              child: Padding(
                padding: EdgeInsets.all(28),
                child: Center(
                  child: AspectRatio(
                    aspectRatio: 1,
                    child: CustomPaint(painter: _PintorQr()),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _PintorQr extends CustomPainter {
  const _PintorQr();

  @override
  void paint(Canvas canvas, Size size) {
    final lado = math.min(size.width, size.height) / _qr.length;
    final negro = Paint()
      ..color = Colors.black
      ..isAntiAlias = false;
    // Un solo trazo: sin rayas blancas entre un cuadro y el siguiente.
    final cuadros = Path();
    for (final (y, fila) in _qr.indexed) {
      for (var x = 0; x < fila.length; x++) {
        if (fila[x] == '1') {
          cuadros.addRect(Rect.fromLTWH(x * lado, y * lado, lado, lado));
        }
      }
    }
    canvas.drawPath(cuadros, negro);
  }

  @override
  bool shouldRepaint(_PintorQr anterior) => false;
}
