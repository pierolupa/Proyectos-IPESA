import 'package:flutter/material.dart';

import '../../theme.dart';
import '../../widgets/barra_ipesa.dart';

/// "¿Cómo se hace?": los pasos con dibujos, para quien no usa mucho el
/// celular. Cada tema se despliega al tocarlo.
class AyudaTercero extends StatelessWidget {
  const AyudaTercero({super.key, this.entregando = false});

  /// Ya tiene guías: se abre primero lo de entregar.
  final bool entregando;

  static Future<void> abrir(BuildContext context, {bool entregando = false}) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => AyudaTercero(entregando: entregando),
        ),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: const BarraIpesa(title: Text('¿Cómo se hace?')),
    body: AnchoComodo(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _Tema(
            'Al recoger',
            abierto: !entregando,
            pasos: const [
              (_Dibujo.placa, 'Escribe la placa de tu carro y tu nombre.'),
              (_Dibujo.boton, 'Toca «Recoger».'),
              (_Dibujo.guia, 'Pon la guía sobre una mesa, con buena luz.'),
              (_Dibujo.foto, 'Toma la foto. Que se vea la hoja completa.'),
              (
                _Dibujo.listo,
                'Revisa el número y toca «Sí, la llevo». Una foto por cada '
                    'guía.',
              ),
            ],
          ),
          _Tema(
            'Al entregar',
            abierto: entregando,
            pasos: const [
              (_Dibujo.firma, 'El cliente firma o sella la guía.'),
              (
                _Dibujo.lista,
                'Toca «Entregar»: salen las guías de tu placa. Toca «Entregar '
                    'esta» en la tuya.',
              ),
              (
                _Dibujo.foto,
                'Toma la foto de la guía firmada o del comprobante de la '
                    'agencia.',
              ),
              (_Dibujo.listo, 'Toca «Entregar» y listo.'),
            ],
          ),
          _Tema(
            'Si no encuentras tu guía',
            abierto: entregando,
            pasos: const [
              (_Dibujo.buscar, 'Escribe los últimos números de la guía.'),
              (_Dibujo.guia, 'Si no sale, toca «Subir la guía» y tómale foto.'),
              (
                _Dibujo.foto,
                'Después toma la foto de la guía firmada o del comprobante.',
              ),
              (_Dibujo.listo, 'Toca «Entregar» y queda cerrada.'),
            ],
          ),
          const _Tema(
            'Si la foto sale mal',
            pasos: [
              (_Dibujo.luz, 'Busca más luz y que no haya sombra encima.'),
              (_Dibujo.foto, 'Toca «Tomar otra foto» las veces que quieras.'),
            ],
          ),
          const _Tema(
            'Si el cliente no recibe o te sale un aviso',
            pasos: [
              (
                _Dibujo.llamar,
                'Llama al almacén donde recogiste: ellos te dicen qué hacer.',
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

class _Tema extends StatelessWidget {
  const _Tema(this.titulo, {required this.pasos, this.abierto = false});

  final String titulo;
  final bool abierto;
  final List<(_Dibujo, String)> pasos;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 10),
    clipBehavior: Clip.antiAlias,
    child: ExpansionTile(
      initiallyExpanded: abierto,
      shape: const Border(),
      collapsedShape: const Border(),
      iconColor: Ipesa.negro,
      collapsedIconColor: Ipesa.negro,
      title: Text(titulo, style: Ipesa.titulo(18)),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      children: [
        for (final (i, (dibujo, texto)) in pasos.indexed) ...[
          if (i > 0) const SizedBox(height: 12),
          Row(
            children: [
              _Cuadro(dibujo),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  pasos.length == 1 ? texto : '${i + 1}. $texto',
                  style: const TextStyle(fontSize: 16, height: 1.35),
                ),
              ),
            ],
          ),
        ],
      ],
    ),
  );
}

enum _Dibujo {
  placa,
  boton,
  lista,
  buscar,
  guia,
  foto,
  listo,
  firma,
  luz,
  llamar,
}

class _Cuadro extends StatelessWidget {
  const _Cuadro(this.dibujo);

  final _Dibujo dibujo;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: 104,
      height: 92,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Ipesa.segmento,
        borderRadius: BorderRadius.circular(Ipesa.radio),
      ),
      child: CustomPaint(painter: _PintorDibujo(dibujo)),
    ),
  );
}

/// Los dibujos, en un lienzo de 104 × 92.
class _PintorDibujo extends CustomPainter {
  const _PintorDibujo(this.dibujo);

  final _Dibujo dibujo;

  static final _negro = Paint()..color = Ipesa.negro;
  static final _blanco = Paint()..color = Colors.white;
  static final _verde = Paint()..color = Ipesa.verde;
  static Paint _linea(Color c, double ancho) => Paint()
    ..color = c
    ..style = PaintingStyle.stroke
    ..strokeWidth = ancho
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  static RRect _caja(double x, double y, double w, double h, double r) =>
      RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, h), Radius.circular(r));

  void _hoja(Canvas c, double x, double y, double w, double h) {
    c.drawRRect(_caja(x, y, w, h, 2), _blanco);
    c.drawRRect(_caja(x, y, w, h, 2), _linea(Ipesa.negro, 2));
    c.drawRect(Rect.fromLTWH(x + 6, y + 6, w * .4, 5), _negro);
    final renglon = _linea(const Color(0xFF9AA19D), 2);
    for (var ry = y + 18; ry < y + h - 16; ry += 7) {
      c.drawLine(Offset(x + 6, ry), Offset(x + w - 6, ry), renglon);
    }
  }

  void _celular(Canvas c, double x, double y, double w, double h) {
    c.drawRRect(_caja(x, y, w, h, 6), _negro);
    c.drawRRect(_caja(x + 4, y + 7, w - 8, h - 16, 2), _blanco);
    c.drawCircle(Offset(x + w / 2, y + h - 4.5), 2, _blanco);
  }

  void _visto(Canvas c, Offset centro, double r) {
    c.drawCircle(centro, r, _verde);
    c.drawPath(
      Path()
        ..moveTo(centro.dx - r * .45, centro.dy + r * .02)
        ..lineTo(centro.dx - r * .1, centro.dy + r * .38)
        ..lineTo(centro.dx + r * .5, centro.dy - r * .34),
      _linea(Ipesa.negro, r * .22),
    );
  }

  @override
  void paint(Canvas c, Size size) {
    c.scale(size.width / 104, size.height / 92);
    switch (dibujo) {
      case _Dibujo.placa:
        c.drawRRect(_caja(12, 26, 80, 40, 5), _blanco);
        c.drawRRect(_caja(12, 26, 80, 40, 5), _linea(Ipesa.negro, 3));
        c.drawRect(const Rect.fromLTWH(16, 30, 72, 7), _verde);
        final letras = TextPainter(
          text: TextSpan(text: 'ABC-123', style: Ipesa.titulo(15)),
          textDirection: TextDirection.ltr,
        )..layout();
        letras.paint(c, Offset(52 - letras.width / 2, 50 - letras.height / 2));
      case _Dibujo.lista:
        _celular(c, 31, 8, 42, 76);
        for (final y in [20.0, 38.0, 56.0]) {
          c.drawRRect(_caja(37, y, 30, 14, 2), _linea(Ipesa.negro, 1.4));
          c.drawRect(Rect.fromLTWH(40, y + 3, 14, 2.4), _negro);
          c.drawRRect(_caja(40, y + 7.5, 24, 4, 1), _verde);
        }
      case _Dibujo.boton:
        _celular(c, 31, 8, 42, 76);
        c.drawRRect(_caja(38, 26, 28, 13, 2), _verde);
        c.drawRRect(_caja(38, 44, 28, 13, 2), _linea(Ipesa.negro, 1.6));
        // El dedo que toca el de arriba.
        c.drawCircle(const Offset(62, 36), 9, _linea(Ipesa.negro, 2));
        c.drawRRect(_caja(57, 34, 11, 34, 5.5), _blanco);
        c.drawRRect(_caja(57, 34, 11, 34, 5.5), _linea(Ipesa.negro, 2));
      case _Dibujo.buscar:
        _celular(c, 24, 8, 42, 76);
        c.drawRRect(_caja(31, 22, 28, 11, 2), _linea(Ipesa.negro, 1.6));
        c.drawRRect(_caja(31, 40, 28, 14, 2), _verde);
        c.drawCircle(const Offset(74, 34), 12, _blanco);
        c.drawCircle(const Offset(74, 34), 12, _linea(Ipesa.negro, 3.4));
        c.drawLine(
          const Offset(83, 43),
          const Offset(92, 53),
          _linea(Ipesa.negro, 5),
        );
      case _Dibujo.guia:
        c.drawRect(const Rect.fromLTWH(0, 66, 104, 26), _linea2);
        _hoja(c, 30, 14, 44, 60);
        _sol(c, const Offset(88, 16), 7);
      case _Dibujo.foto:
        _hoja(c, 10, 18, 46, 62);
        _celular(c, 52, 8, 40, 70);
        _hoja(c, 60, 22, 24, 34);
        final marco = _linea(Ipesa.verde, 3);
        for (final (x, y, dx, dy) in [
          (5.0, 13.0, 1, 1),
          (61.0, 13.0, -1, 1),
          (5.0, 85.0, 1, -1),
        ]) {
          c.drawLine(Offset(x, y), Offset(x + 9 * dx, y), marco);
          c.drawLine(Offset(x, y), Offset(x, y + 9 * dy), marco);
        }
      case _Dibujo.listo:
        _celular(c, 26, 8, 42, 76);
        c.drawRect(const Rect.fromLTWH(34, 24, 26, 5), _negro);
        c.drawRRect(_caja(34, 54, 26, 11, 2), _verde);
        _visto(c, const Offset(70, 32), 15);
      case _Dibujo.firma:
        _hoja(c, 18, 10, 54, 72);
        c.drawPath(
          Path()
            ..moveTo(28, 70)
            ..cubicTo(34, 54, 38, 82, 44, 66)
            ..cubicTo(48, 58, 50, 78, 60, 66),
          _linea(Ipesa.verdeTexto, 3),
        );
        // El lapicero.
        c.save();
        c.translate(60, 66);
        c.rotate(-.75);
        c.drawPath(
          Path()
            ..moveTo(0, 0)
            ..lineTo(7, -4)
            ..lineTo(7, 4)
            ..close(),
          _negro,
        );
        c.drawRRect(_caja(7, -4, 34, 8, 2), _verde);
        c.drawRRect(_caja(7, -4, 34, 8, 2), _linea(Ipesa.negro, 1.6));
        c.restore();
      case _Dibujo.luz:
        _hoja(c, 14, 18, 44, 62);
        _sol(c, const Offset(80, 32), 11);
      case _Dibujo.llamar:
        _celular(c, 26, 8, 42, 76);
        c.drawCircle(const Offset(47, 38), 12, _verde);
        for (final r in [8.0, 15.0, 22.0]) {
          c.drawArc(
            Rect.fromCircle(center: const Offset(70, 38), radius: r),
            -.8,
            1.6,
            false,
            _linea(Ipesa.negro, 3),
          );
        }
    }
  }

  static final _linea2 = Paint()..color = const Color(0xFFC9CFCB);

  void _sol(Canvas c, Offset o, double r) {
    c.drawCircle(o, r, _verde);
    final rayo = _linea(Ipesa.negro, 2);
    for (var i = 0; i < 8; i++) {
      final d = Offset.fromDirection(i * 3.14159 / 4);
      c.drawLine(o + d * (r + 3), o + d * (r + 7), rayo);
    }
  }

  @override
  bool shouldRepaint(_PintorDibujo anterior) => anterior.dibujo != dibujo;
}
