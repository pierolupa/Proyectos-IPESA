import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Adornos de temporada de la vista comercial (Rastrear guía). Se prenden
/// solos del 30 de noviembre al 6 de enero y se apagan el resto del año.
class Temporada {
  Temporada._();

  /// Los tests (y las capturas) lo cambian para ver otra fecha.
  static DateTime Function() reloj = DateTime.now;

  static bool get navidad {
    final hoy = reloj();
    return (hoy.month == 11 && hoy.day == 30) ||
        hoy.month == 12 ||
        (hoy.month == 1 && hoy.day <= 6);
  }
}

/// Colores de los foquitos: los de la marca y los clásicos de Navidad.
const lucesNavidad = [
  Color(0xFFE53935),
  Color(0xFFFFC94A),
  Color(0xFF22C55E),
  Color(0xFF38BDF8),
];
const rojoNavidad = Color(0xFFC62828);

/// Guirnalda fina: un cable verde con hojitas y foquitos de colores. Va
/// en el borde de arriba de la tarjeta y en la franja de la guía.
class GuirnaldaNavidad extends StatelessWidget {
  const GuirnaldaNavidad({super.key, this.alto = 14, this.fondo});

  final double alto;

  /// Color de fondo de la franja (null: transparente).
  final Color? fondo;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox(
      height: alto,
      width: double.infinity,
      child: CustomPaint(painter: _PintorGuirnalda(fondo)),
    ),
  );
}

class _PintorGuirnalda extends CustomPainter {
  const _PintorGuirnalda(this.fondo);

  final Color? fondo;

  @override
  void paint(Canvas canvas, Size size) {
    if (fondo case final f?) {
      canvas.drawRect(Offset.zero & size, Paint()..color = f);
    }
    // Todo crece con el alto de la franja.
    final e = size.height / 14;
    final paso = 26.0 * e;
    final y0 = size.height * .3;
    final caida = size.height * .38;
    final cable = Path()..moveTo(0, y0);
    for (var x = 0.0; x < size.width; x += paso) {
      cable.quadraticBezierTo(x + paso / 2, y0 + caida, x + paso, y0);
    }
    canvas.drawPath(
      cable,
      Paint()
        ..color = const Color(0xFF14532D)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6 * e,
    );
    final hoja = Paint()..color = const Color(0xFF15803D);
    var k = 0;
    for (var x = 0.0; x < size.width; x += paso) {
      // Hojitas en la unión y el foquito colgando en lo más bajo.
      canvas.save();
      canvas.translate(x, y0);
      for (final giro in const [-.6, .6]) {
        canvas.save();
        canvas.rotate(giro);
        canvas.drawOval(Rect.fromLTWH(-2 * e, -7 * e, 4 * e, 7 * e), hoja);
        canvas.restore();
      }
      canvas.restore();
      final foco = Offset(x + paso / 2, y0 + caida / 2 + 3 * e);
      final color = lucesNavidad[k++ % lucesNavidad.length];
      canvas.drawCircle(
        foco,
        4.6 * e,
        Paint()..color = color.withValues(alpha: .3),
      );
      canvas.drawCircle(foco, 2.8 * e, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_PintorGuirnalda anterior) => anterior.fondo != fondo;
}

/// Ramita de acebo: dos hojas y tres bolitas rojas (sobre el sello).
class AceboNavidad extends StatelessWidget {
  const AceboNavidad({super.key, this.tamano = 34});

  final double tamano;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox(
      width: tamano,
      height: tamano * .7,
      child: const CustomPaint(painter: _PintorAcebo()),
    ),
  );
}

class _PintorAcebo extends CustomPainter {
  const _PintorAcebo();

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height * .62);
    final e = size.width / 34;
    void hoja(double giro, Color color) {
      canvas.save();
      canvas.translate(c.dx, c.dy);
      canvas.rotate(giro);
      // Hoja con el borde en picos.
      final p = Path()..moveTo(0, 0);
      const picos = 4;
      for (var i = 1; i <= picos; i++) {
        final x = 15 * e * i / picos;
        p.lineTo(x - 2 * e, -5.5 * e);
        p.lineTo(x, -2.5 * e * (1 - i / picos) - .5 * e);
      }
      for (var i = picos; i >= 1; i--) {
        final x = 15 * e * (i - 1) / picos;
        p.lineTo(x + 2 * e, 4 * e);
        p.lineTo(x, 1.5 * e * (1 - i / picos));
      }
      p.close();
      canvas.drawPath(p, Paint()..color = color);
      canvas.drawLine(
        Offset.zero,
        Offset(14 * e, -1 * e),
        Paint()
          ..color = const Color(0xFF0B3D24)
          ..strokeWidth = .8 * e,
      );
      canvas.restore();
    }

    hoja(math.pi + .35, const Color(0xFF15803D));
    hoja(-.35, const Color(0xFF166534));
    for (final (dx, dy) in const [(-3.2, -1.0), (3.2, -1.0), (0.0, -5.0)]) {
      final b = c + Offset(dx * e, dy * e);
      canvas.drawCircle(b, 3.4 * e, Paint()..color = rojoNavidad);
      canvas.drawCircle(
        b + Offset(-1 * e, -1 * e),
        1 * e,
        Paint()..color = Colors.white.withValues(alpha: .6),
      );
    }
  }

  @override
  bool shouldRepaint(_PintorAcebo anterior) => false;
}

/// Pinito con estrella para el saludo de temporada.
class PinitoNavidad extends StatelessWidget {
  const PinitoNavidad({super.key, this.tamano = 18});

  final double tamano;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox(
      width: tamano,
      height: tamano,
      child: const CustomPaint(painter: _PintorPinito()),
    ),
  );
}

class _PintorPinito extends CustomPainter {
  const _PintorPinito();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    canvas.drawRect(
      Rect.fromLTWH(w * .44, h * .82, w * .12, h * .18),
      Paint()..color = const Color(0xFF7A5634),
    );
    final verde = Paint()..color = const Color(0xFF16A34A);
    for (var i = 0; i < 3; i++) {
      final base = h * (.86 - i * .22);
      final ancho = w * (.9 - i * .22);
      canvas.drawPath(
        Path()
          ..moveTo(w / 2 - ancho / 2, base)
          ..lineTo(w / 2, base - h * .34)
          ..lineTo(w / 2 + ancho / 2, base)
          ..close(),
        verde,
      );
    }
    for (final (x, y, c) in [
      (.36, .74, lucesNavidad[0]),
      (.62, .58, lucesNavidad[1]),
      (.42, .44, lucesNavidad[3]),
    ]) {
      canvas.drawCircle(Offset(w * x, h * y), w * .055, Paint()..color = c);
    }
    _estrella(canvas, Offset(w / 2, h * .1), w * .13);
  }

  @override
  bool shouldRepaint(_PintorPinito anterior) => false;
}

void _estrella(Canvas canvas, Offset c, double r) {
  final p = Path();
  for (var i = 0; i < 10; i++) {
    final radio = i.isEven ? r : r * .45;
    final a = -math.pi / 2 + i * math.pi / 5;
    final punto = c + Offset(math.cos(a) * radio, math.sin(a) * radio);
    i == 0 ? p.moveTo(punto.dx, punto.dy) : p.lineTo(punto.dx, punto.dy);
  }
  canvas.drawPath(p..close(), Paint()..color = const Color(0xFFFFC94A));
}

/// Estrella amarilla (la punta de los pinos de la escena).
void estrellaNavidad(Canvas canvas, Offset c, double r) =>
    _estrella(canvas, c, r);

/// El saludo de temporada: una pastilla roja con el pinito, que resalta
/// sobre el cielo de día y de noche.
class SaludoNavidad extends StatelessWidget {
  const SaludoNavidad({super.key});

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: Container(
      padding: const EdgeInsets.fromLTRB(8, 6, 14, 6),
      decoration: BoxDecoration(
        color: rojoNavidad,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: const Color(0xFFFFC94A), width: 1.5),
        boxShadow: const [
          BoxShadow(
            color: Color(0x40C62828),
            blurRadius: 14,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
            ),
            child: Padding(
              padding: EdgeInsets.all(3),
              child: PinitoNavidad(tamano: 20),
            ),
          ),
          SizedBox(width: 8),
          Flexible(
            child: Text(
              '¡Felices fiestas! Te desea el equipo de Distribución',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Nieve que cae sin parar sobre el cielo de Rastrear (detrás de la
/// tarjeta), de día y de noche.
class NieveNavidad extends StatefulWidget {
  const NieveNavidad({super.key});

  /// Los tests la dejan quieta: si no, `pumpAndSettle` no terminaría.
  static bool animar = true;

  @override
  State<NieveNavidad> createState() => _NieveNavidadState();
}

class _NieveNavidadState extends State<NieveNavidad>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 14),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final quieta =
        !NieveNavidad.animar || MediaQuery.of(context).disableAnimations;
    if (quieta) {
      _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ExcludeSemantics(
      child: RepaintBoundary(
        child: CustomPaint(size: Size.infinite, painter: _PintorNieve(_c)),
      ),
    ),
  );
}

class _PintorNieve extends CustomPainter {
  _PintorNieve(this.tiempo) : super(repaint: tiempo);

  final Animation<double> tiempo;

  static final _copos = List.generate(170, (i) {
    final r = math.Random(i * 6151);
    return (
      x: r.nextDouble(),
      y: r.nextDouble(),
      vel: 1 + r.nextDouble() * 2,
      tam: 2 + r.nextDouble() * 3.6,
      fase: r.nextDouble() * 2 * math.pi,
    );
  });

  @override
  void paint(Canvas canvas, Size size) {
    final t = tiempo.value;
    final sombra = Paint()..color = const Color(0x470F4C5C);
    final blanco = Paint()..color = Colors.white;
    for (final c in _copos) {
      final y = (c.y + t * c.vel) % 1 * (size.height + 20) - 10;
      final x =
          (c.x * size.width + math.sin(c.fase + t * 2 * math.pi * 3) * 18) %
          size.width;
      // Un borde oscuro suave para que se vea también sobre el cielo
      // claro del día.
      canvas.drawCircle(Offset(x, y), c.tam + 1.1, sombra);
      canvas.drawCircle(Offset(x, y), c.tam, blanco);
    }
  }

  @override
  bool shouldRepaint(_PintorNieve anterior) => false;
}

/// Lluvia corta de nieve y confeti (2,8 s) al abrir la guía; no tapa los
/// toques y no se repite.
class LluviaNavidad extends StatefulWidget {
  const LluviaNavidad({super.key});

  /// Los tests la apagan: no hace falta esperarla.
  static bool animar = true;

  @override
  State<LluviaNavidad> createState() => _LluviaNavidadState();
}

class _LluviaNavidadState extends State<LluviaNavidad>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2800),
  );
  final _piezas = List.generate(90, (i) {
    final r = math.Random(i * 7919);
    return (
      x: r.nextDouble(),
      retraso: r.nextDouble() * .35,
      vel: .75 + r.nextDouble() * .5,
      vaiven: r.nextDouble() * 2 * math.pi,
      tam: 3 + r.nextDouble() * 4,
      color: i % 3 == 0 ? Colors.white : [...lucesNavidad, rojoNavidad][i % 5],
    );
  });

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (LluviaNavidad.animar && !MediaQuery.of(context).disableAnimations) {
      _c.forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ExcludeSemantics(
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) => _c.isAnimating
            ? CustomPaint(
                size: Size.infinite,
                painter: _PintorLluvia(_c.value, _piezas),
              )
            : const SizedBox.shrink(),
      ),
    ),
  );
}

class _PintorLluvia extends CustomPainter {
  _PintorLluvia(this.t, this.piezas);

  final double t;
  final List<
    ({
      double x,
      double retraso,
      double vel,
      double vaiven,
      double tam,
      Color color,
    })
  >
  piezas;

  @override
  void paint(Canvas canvas, Size size) {
    // Se desvanece al final.
    final alfa = t < .75 ? 1.0 : (1 - t) / .25;
    for (final p in piezas) {
      final avance = ((t - p.retraso) / (1 - p.retraso)).clamp(0.0, 1.0);
      if (avance <= 0) continue;
      final y = -10 + avance * p.vel * (size.height * .8);
      final x = p.x * size.width + math.sin(p.vaiven + avance * 9) * 14;
      final pintura = Paint()..color = p.color.withValues(alpha: alfa * .95);
      if (p.color == Colors.white) {
        canvas.drawCircle(
          Offset(x, y),
          p.tam,
          Paint()..color = const Color(0x330F4C5C).withValues(alpha: alfa * .3),
        );
        canvas.drawCircle(Offset(x, y), p.tam * .8, pintura);
      } else {
        canvas.save();
        canvas.translate(x, y);
        canvas.rotate(p.vaiven + avance * 8);
        canvas.drawRect(
          Rect.fromCenter(
            center: Offset.zero,
            width: p.tam * 1.6,
            height: p.tam,
          ),
          pintura,
        );
        canvas.restore();
      }
    }
  }

  @override
  bool shouldRepaint(_PintorLluvia anterior) => anterior.t != t;
}
