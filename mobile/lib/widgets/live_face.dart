import 'dart:math' as math;
import 'package:flutter/material.dart';

enum Expression {
  idle,
  thinking,
  excited,
  surprised,
  happy,
  sad,
  angry,
  victory,
  love,
  cream,
}

enum Persona { playful, serious, lively, shy, confident }

Persona personaFor(String id) =>
    Persona.values[id.codeUnits.fold<int>(0, (a, b) => (a * 31 + b) % 5)];

// Only explicit public events enter the animation layer. In particular, no
// draw payload, hand, opening preview or joker flag is accepted here.
Expression publicExpression({
  required bool active,
  String event = '',
  String gift = '',
  bool? winner,
}) {
  if (winner != null) return winner ? Expression.victory : Expression.sad;
  if (gift.isNotEmpty) {
    return switch (gift) {
      'pie' || 'cake' => Expression.cream,
      'rose' || 'kiss' || 'heart' || 'diamond_ring' => Expression.love,
      'bomb' || 'ghost' || 'lightning' || 'egg' => Expression.surprised,
      'slipper' || 'tomato' || 'mud' || 'fish' => Expression.angry,
      'party_popper' ||
      'confetti' ||
      'fireworks' ||
      'trophy' ||
      'crown' => Expression.victory,
      'rocket' || 'disco_ball' || 'halay' || 'davul' => Expression.excited,
      _ => Expression.happy,
    };
  }
  return switch (event) {
    'opened' => Expression.happy,
    'one_tile' => Expression.excited,
    'rule_penalty' => Expression.sad,
    _ => active ? Expression.thinking : Expression.idle,
  };
}

class LiveFace extends StatelessWidget {
  const LiveFace({
    super.key,
    required this.persona,
    required this.expression,
    required this.size,
    this.eventKey = '',
    this.reduced = false,
  });
  final Persona persona;
  final Expression expression;
  final String eventKey;
  final double size;
  final bool reduced;

  @override
  Widget build(BuildContext context) {
    final still = reduced || MediaQuery.disableAnimationsOf(context);
    Widget face(double t) => CustomPaint(
      size: Size.square(size),
      painter: _FacePainter(persona, expression, t),
    );
    return RepaintBoundary(
      child: still
          ? face(.55)
          : TweenAnimationBuilder<double>(
              key: ValueKey((expression, eventKey, persona)),
              tween: Tween(begin: 0, end: 1),
              duration: Duration(
                milliseconds: expression == Expression.cream ? 1800 : 1150,
              ),
              builder: (context, t, _) => face(t),
            ),
    );
  }
}

class _FacePainter extends CustomPainter {
  _FacePainter(this.persona, this.expression, this.t);
  final Persona persona;
  final Expression expression;
  final double t;
  @override
  void paint(Canvas c, Size size) {
    final i = persona.index;
    final pulse = math.sin(math.pi * t);
    final e = expression;
    final joy = [
      Expression.happy,
      Expression.victory,
      Expression.love,
      Expression.excited,
    ].contains(e);
    final surprise =
        e == Expression.surprised || (e == Expression.cream && t < .40);
    final sad = e == Expression.sad || e == Expression.angry;
    final lift = const [4.0, 1.0, 6.0, 1.5, 3.0][i];
    c.save();
    c.scale(size.width / 100);
    c.translate(
      50,
      50 +
          (joy
                  ? -lift
                  : persona == Persona.shy
                  ? 2
                  : 0) *
              pulse,
    );
    c.rotate(pulse * (i - 2) * .065 * (e == Expression.idle ? .35 : 1));
    final paint = Paint()..isAntiAlias = true;
    void dot(double x, double y, double r, Color color) {
      c.drawCircle(
        Offset(x, y),
        r,
        paint
          ..shader = null
          ..style = PaintingStyle.fill
          ..color = color,
      );
    }

    const ink = Color(0xff282035);
    const gold = Color(0xffffd870);
    const blush = Color(0xfffb867c);
    final base = const [
      Color(0xfff39b5b),
      Color(0xff62c3ca),
      Color(0xfff5bd43),
      Color(0xffe98bad),
      Color(0xffa78adc),
    ][i];
    dot(0, 1, 46, ink);
    c.drawCircle(
      Offset.zero,
      43,
      paint
        ..shader = RadialGradient(
          center: const Alignment(-.25, -.33),
          radius: .87,
          colors: [
            Color.lerp(base, Colors.white, .46)!,
            base,
            Color.lerp(base, ink, .48)!,
          ],
        ).createShader(const Rect.fromLTWH(-43, -43, 86, 86)),
    );
    void curve(
      double x,
      double y,
      double cx,
      double cy,
      double xx,
      double yy,
      double width,
      Color color,
    ) {
      c.drawPath(
        Path()
          ..moveTo(x, y)
          ..quadraticBezierTo(cx, cy, xx, yy),
        paint
          ..shader = null
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..strokeCap = StrokeCap.round,
      );
    }

    for (final side in [-1.0, 1.0]) {
      final x = side * 16;
      if (e == Expression.love || persona == Persona.shy)
        dot(side * 26, 8, 6, blush);
      if ((joy && pulse > .55 && persona != Persona.serious) ||
          (t > .75 && t < .81)) {
        curve(x - 6, -3, x, -12, x + 6, -3, 4, ink);
      } else {
        final look = e == Expression.thinking ? 4.0 : 0.0;
        dot(x + look, -5, surprise ? 9 : 6, ink);
        dot(x + look + 2, -7, 2, Colors.white);
      }
      if (sad || persona == Persona.serious || e == Expression.thinking) {
        curve(
          x - side * 6,
          e == Expression.angry ? -12 : -19,
          x,
          -17,
          x + side * 6,
          -16,
          3.4,
          ink,
        );
      }
      if (e == Expression.love) {
        dot(x - 3, -24, 4, Colors.pink);
        dot(x + 3, -24, 4, Colors.pink);
        c.drawPath(
          Path()
            ..moveTo(x - 7, -23)
            ..lineTo(x, -15)
            ..lineTo(x + 7, -23)
            ..close(),
          paint,
        );
      }
    }
    if (surprise) {
      dot(0, 15, 7, ink);
    } else {
      curve(
        -11,
        14,
        0,
        sad
            ? 4
            : e == Expression.thinking
            ? 13
            : joy || e == Expression.cream
            ? 32
            : 22,
        11,
        14,
        4,
        ink,
      );
    }
    if (e == Expression.victory) {
      c.drawPath(
        Path()
          ..moveTo(-19, -30)
          ..lineTo(-24, -46)
          ..lineTo(-10, -39)
          ..lineTo(0, -50)
          ..lineTo(10, -39)
          ..lineTo(24, -46)
          ..lineTo(19, -30)
          ..close(),
        paint
          ..color = gold
          ..style = PaintingStyle.fill,
      );
      dot(0, -38, 3, ink);
    }
    if (e == Expression.cream && t < .95) {
      final amount = (1 - (t - .55).clamp(0.0, .4) / .4);
      for (final x in [-22.0, -8.0, 7.0, 20.0]) {
        dot(x, -22 + 6 * math.sin(x), 12 * amount, Colors.white);
      }
      dot(5, 6, 7 * amount, Colors.white);
      if (t > .55) dot(70 * amount - 35, 0, 9, gold);
    }
    c.restore();
  }

  @override
  bool shouldRepaint(_FacePainter old) =>
      old.persona != persona || old.expression != expression || old.t != t;
}
