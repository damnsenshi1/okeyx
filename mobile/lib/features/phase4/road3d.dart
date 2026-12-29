import 'dart:math' as math;

import 'package:flutter/material.dart';

/// VIP ve Okey Pass ekranlarının ortak 3 boyutlu hareket parçaları.
/// Tek saat bütün ekranı sürer; "hareketi azalt" açıksa her şey sabit durur.
mixin RoadPulse<T extends StatefulWidget> on State<T>, SingleTickerProviderStateMixin<T> {
  late final AnimationController pulse = AnimationController(vsync: this, duration: const Duration(seconds: 6));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      pulse.stop();
      pulse.value = 0;
    } else if (!pulse.isAnimating) {
      pulse.repeat();
    }
  }

  @override
  void dispose() {
    pulse.dispose();
    super.dispose();
  }
}

double _wave(double t, [double times = 1, double phase = 0]) => math.sin((t * times + phase) * math.pi * 2);

/// Kayan yolda derinlik: ortadaki basamak öne gelir, kenardakiler dönüp geriye çekilir.
class Depth3D extends StatelessWidget {
  const Depth3D({super.key, required this.scroll, required this.center, required this.child});
  final ScrollController scroll;
  final double center;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: scroll,
        child: RepaintBoundary(child: child),
        builder: (context, child) {
          var d = 0.0;
          if (scroll.hasClients && scroll.position.hasContentDimensions && scroll.position.hasViewportDimension) {
            final view = scroll.position.viewportDimension;
            d = ((center - scroll.offset - view / 2) / (view / 2)).clamp(-1.0, 1.0);
          }
          final away = d.abs();
          final k = 1.06 - .20 * away * away;
          return Transform(
            alignment: Alignment.bottomCenter,
            transform: Matrix4.identity()
              ..setEntry(3, 2, .0022)
              ..rotateY(-d * .62)
              ..scaleByDouble(k, k, 1, 1),
            child: child,
          );
        },
      );
}

/// Alınmayı bekleyen ya da seçili nesne: hafifçe yükselip iner, altında ışık nefes alır.
class Bobbing extends StatelessWidget {
  const Bobbing({super.key, required this.pulse, required this.child, this.active = true, this.phase = 0, this.glow});
  final Animation<double> pulse;
  final Widget child;
  final bool active;
  final double phase;
  final Color? glow;

  @override
  Widget build(BuildContext context) => !active
      ? child
      : AnimatedBuilder(
          animation: pulse,
          child: child,
          builder: (_, child) {
            final up = (_wave(pulse.value, 3, phase) + 1) / 2;
            return Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
              if (glow != null)
                Positioned.fill(
                  left: -14,
                  right: -14,
                  top: -12,
                  bottom: -8,
                  child: DecoratedBox(decoration: BoxDecoration(gradient: RadialGradient(colors: [glow!.withValues(alpha: .30 + .28 * up), glow!.withValues(alpha: 0)]))),
                ),
              Transform.translate(offset: Offset(0, -3.5 * up), child: child),
            ]);
          },
        );
}

/// Kürsüdeki büyük nesne: perspektifle sağa sola döner, süzülür, üstünden ışık
/// geçer ve çevresinde kıvılcımlar yanar.
class Living3D extends StatelessWidget {
  const Living3D({super.key, required this.pulse, required this.glow, required this.child, this.quiet = false, this.turn = .30});
  final Animation<double> pulse;
  final Color glow;
  final Widget child;
  final bool quiet;
  final double turn;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: AnimatedBuilder(
          animation: pulse,
          child: child,
          builder: (_, child) {
            final t = pulse.value;
            final sweep = (t * 2 % 1) * 3.4 - 1.2;
            Widget face = child!;
            if (!quiet) {
              face = ShaderMask(
                blendMode: BlendMode.srcATop,
                shaderCallback: (r) => LinearGradient(
                  begin: Alignment(sweep * 2 - 1.6, -1),
                  end: Alignment(sweep * 2 - .6, 1),
                  colors: const [Color(0x00FFFFFF), Color(0x73FFFFFF), Color(0x00FFFFFF)],
                  stops: const [.36, .5, .64],
                ).createShader(r),
                child: face,
              );
            }
            return CustomPaint(
              painter: quiet ? null : _Halo(t, glow),
              foregroundPainter: quiet ? null : _Sparks(t, glow),
              child: Transform(
                alignment: Alignment.center,
                transform: Matrix4.identity()
                  ..setEntry(3, 2, .0016)
                  ..translateByDouble(0, -2.5 - 2.5 * _wave(t, 2), 0, 1)
                  ..rotateX(.05 * _wave(t, 1, .25))
                  ..rotateY((quiet ? .4 : 1) * turn * _wave(t)),
                child: face,
              ),
            );
          },
        ),
      );
}

class _Halo extends CustomPainter {
  _Halo(this.t, this.color);
  final double t;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero), r = size.longestSide * .72;
    final paint = Paint()..shader = RadialGradient(colors: [color.withValues(alpha: .34), color.withValues(alpha: 0)]).createShader(Rect.fromCircle(center: c, radius: r));
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(t * math.pi * 2 / 12);
    canvas.translate(-c.dx, -c.dy);
    for (var i = 0; i < 12; i++) {
      final a = i * math.pi / 6;
      canvas.drawPath(
        Path()
          ..moveTo(c.dx, c.dy)
          ..lineTo(c.dx + math.cos(a - .09) * r, c.dy + math.sin(a - .09) * r)
          ..lineTo(c.dx + math.cos(a + .09) * r, c.dy + math.sin(a + .09) * r)
          ..close(),
        paint,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Halo old) => old.t != t || old.color != color;
}

class _Sparks extends CustomPainter {
  _Sparks(this.t, this.color);
  final double t;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rnd = math.Random(11);
    final paint = Paint();
    for (var i = 0; i < 9; i++) {
      final a = rnd.nextDouble() * math.pi * 2, far = .40 + rnd.nextDouble() * .16, big = 2.4 + rnd.nextDouble() * 2.6;
      final life = math.max(0.0, _wave(t, 2, rnd.nextDouble()));
      if (life <= 0) continue;
      final p = size.center(Offset(math.cos(a) * size.width * far, math.sin(a) * size.height * far));
      final r = big * life;
      paint.color = Color.lerp(Colors.white, color, .25)!.withValues(alpha: life);
      canvas.drawPath(
        Path()
          ..moveTo(p.dx, p.dy - r * 1.7)
          ..quadraticBezierTo(p.dx, p.dy, p.dx + r * 1.7, p.dy)
          ..quadraticBezierTo(p.dx, p.dy, p.dx, p.dy + r * 1.7)
          ..quadraticBezierTo(p.dx, p.dy, p.dx - r * 1.7, p.dy)
          ..quadraticBezierTo(p.dx, p.dy, p.dx, p.dy - r * 1.7),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_Sparks old) => old.t != t;
}

class RoadConfetti extends CustomPainter {
  RoadConfetti(this.run) : super(repaint: run);
  final Animation<double> run;
  static const _colors = [Color(0xFFFFD978), Color(0xFFE7BE70), Color(0xFFC3202F), Color(0xFF1FA06F), Color(0xFFFFFDF4)];

  @override
  void paint(Canvas canvas, Size size) {
    if (run.value >= 1) return;
    final rnd = math.Random(7);
    final paint = Paint();
    for (var i = 0; i < 70; i++) {
      final x = rnd.nextDouble() * size.width, delay = rnd.nextDouble() * .35, speed = .75 + rnd.nextDouble() * .5, spin = rnd.nextDouble() * 9, big = 5 + rnd.nextDouble() * 5;
      final t = ((run.value - delay) / (1 - delay)).clamp(0.0, 1.0) * speed;
      if (t <= 0) continue;
      canvas.save();
      canvas.translate(x + math.sin(t * 7 + i) * 14, -14 + t * (size.height + 40));
      canvas.rotate(spin * t);
      paint.color = _colors[i % 5].withValues(alpha: (1 - run.value).clamp(0.0, .25) * 4);
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: big, height: big * 1.6), const Radius.circular(1.5)), paint);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(RoadConfetti old) => false;
}
