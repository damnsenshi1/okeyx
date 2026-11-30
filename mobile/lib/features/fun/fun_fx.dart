import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'fun_art.dart';

/// Tek seferlik parçacık patlaması: kalp, kırıntı, köpük, damla, parıltı, altın,
/// jeton, tüy. Kendi denetleyicisiyle oynar, bitince [onDone] çağrılır.
class FunParticles extends StatefulWidget {
  const FunParticles({super.key, required this.kind, this.count = 14, this.spread = 1, this.duration = const Duration(milliseconds: 1300), this.onDone});
  final String kind;
  final int count;
  final double spread;
  final Duration duration;
  final VoidCallback? onDone;

  @override
  State<FunParticles> createState() => _FunParticlesState();
}

class _FunParticlesState extends State<FunParticles> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: widget.duration);
  late final int _seed = math.Random().nextInt(1 << 20);

  @override
  void initState() {
    super.initState();
    _c.forward().whenComplete(() {
      if (mounted) widget.onDone?.call();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: RepaintBoundary(child: CustomPaint(painter: _ParticlePainter(_c, widget.kind, widget.count, widget.spread, _seed))),
      );
}

class _ParticlePainter extends CustomPainter {
  _ParticlePainter(this.anim, this.kind, this.count, this.spread, this.seed) : super(repaint: anim);
  final Animation<double> anim;
  final String kind;
  final int count;
  final double spread;
  final int seed;

  @override
  void paint(Canvas c, Size s) {
    final t = anim.value;
    final rnd = math.Random(seed);
    final ctr = Offset(s.width / 2, s.height / 2);
    final unit = math.min(s.width, s.height) * spread;
    for (var i = 0; i < count; i++) {
      final a = rnd.nextDouble() * math.pi * 2;
      final sp = .25 + rnd.nextDouble() * .3;
      final delay = rnd.nextDouble() * .25;
      final lt = ((t - delay) / (1 - delay)).clamp(0.0, 1.0);
      if (lt <= 0) continue;
      final fade = (1 - lt).clamp(0.0, 1.0);
      final size = unit * (.05 + rnd.nextDouble() * .05);
      final wob = math.sin(lt * math.pi * 3 + i) * unit * .04;
      switch (kind) {
        case 'hearts':
          final p = ctr + Offset(math.cos(a) * unit * .22 * lt + wob, -unit * .55 * lt - rnd.nextDouble() * unit * .1);
          paintHeart(c, p, size * (.6 + .5 * Curves.elasticOut.transform(lt.clamp(0, .6) / .6)), const Color(0xFFFF4D7A), alpha: fade);
        case 'bubbles':
          final p = ctr + Offset(math.cos(a) * unit * .35 * lt + wob, -unit * .45 * lt);
          final r = size * (1 + lt * .6);
          c.drawCircle(p, r, Paint()..color = const Color(0xFFBFE8FF).withValues(alpha: .35 * fade));
          c.drawCircle(p, r, Paint()..style = PaintingStyle.stroke..strokeWidth = 1.4..color = Colors.white.withValues(alpha: .85 * fade));
          c.drawCircle(p + Offset(-r * .35, -r * .35), r * .22, Paint()..color = Colors.white.withValues(alpha: .9 * fade));
        case 'crumbs':
          final p = ctr + Offset(math.cos(a) * unit * sp * lt, -unit * .25 * lt + unit * .9 * lt * lt);
          c.drawOval(Rect.fromCenter(center: p, width: size * .8, height: size * .6), Paint()..color = Color.lerp(const Color(0xFFE5A867), const Color(0xFF7A431C), rnd.nextDouble())!.withValues(alpha: fade));
        case 'drops':
          final p = ctr + Offset(math.cos(a) * unit * .3 * lt, -unit * .2 * lt + unit * .8 * lt * lt);
          final dr = size * .7;
          final path = Path()
            ..moveTo(p.dx, p.dy - dr * 1.6)
            ..quadraticBezierTo(p.dx + dr, p.dy, p.dx, p.dy + dr)
            ..quadraticBezierTo(p.dx - dr, p.dy, p.dx, p.dy - dr * 1.6)
            ..close();
          c.drawPath(path, Paint()..color = const Color(0xFF5CC8FF).withValues(alpha: fade));
          c.drawCircle(p + Offset(-dr * .3, -dr * .1), dr * .25, Paint()..color = Colors.white.withValues(alpha: .8 * fade));
        case 'feathers':
          final p = ctr + Offset(math.cos(a) * unit * .4 * lt + wob * 2, -unit * .2 * lt + unit * .5 * lt * lt);
          c.save();
          c.translate(p.dx, p.dy);
          c.rotate(a + lt * 3);
          c.drawOval(Rect.fromCenter(center: Offset.zero, width: size * .7, height: size * 1.8), Paint()..color = Colors.white.withValues(alpha: .9 * fade));
          c.restore();
        case 'coins':
        case 'chips':
          final p = ctr + Offset(math.cos(a) * unit * sp * Curves.easeOut.transform(lt), math.sin(a) * unit * sp * .6 * lt - unit * .3 * lt + unit * .9 * lt * lt);
          final cr = size * .9;
          final gold = kind == 'coins';
          c.drawCircle(p, cr, Paint()..color = (gold ? const Color(0xFFF2B630) : const Color(0xFF8E5CF7)).withValues(alpha: fade));
          c.drawCircle(p - Offset(cr * .25, cr * .25), cr * .55, Paint()..color = (gold ? const Color(0xFFFFF1A8) : const Color(0xFFE9DCFF)).withValues(alpha: fade));
        default: // sparkles
          final p = ctr + Offset(math.cos(a) * unit * sp * Curves.easeOut.transform(lt), math.sin(a) * unit * sp * Curves.easeOut.transform(lt));
          paintSparkle(c, p, size * (1 - lt * .5), const Color(0xFFFFE27A), alpha: fade);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _ParticlePainter old) => false;
}

/// Yükselip kaybolan yazı ("+1.200 jeton", "+1 yem"…).
class FunFloater extends StatefulWidget {
  const FunFloater({super.key, required this.text, this.color = const Color(0xFFFFD86A), this.icon, this.onDone, this.size = 22});
  final String text;
  final Color color;
  final String? icon;
  final VoidCallback? onDone;
  final double size;

  @override
  State<FunFloater> createState() => _FunFloaterState();
}

class _FunFloaterState extends State<FunFloater> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500));

  @override
  void initState() {
    super.initState();
    _c.forward().whenComplete(() {
      if (mounted) widget.onDone?.call();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, child) {
            final t = _c.value;
            final pop = Curves.elasticOut.transform((t / .4).clamp(0.0, 1.0));
            return Transform.translate(
              offset: Offset(0, -60 * Curves.easeOut.transform(t)),
              child: Opacity(opacity: t < .7 ? 1 : (1 - (t - .7) / .3).clamp(0.0, 1.0), child: Transform.scale(scale: .5 + .5 * pop, child: child)),
            );
          },
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (widget.icon != null) ...[FunArt(widget.icon!, size: widget.size * 1.2), const SizedBox(width: 3)],
            Text(
              widget.text,
              style: TextStyle(
                fontFamily: 'NunitoBlack',
                fontSize: widget.size,
                color: widget.color,
                shadows: const [Shadow(color: Colors.black, blurRadius: 6), Shadow(color: Colors.black54, offset: Offset(0, 2), blurRadius: 2)],
              ),
            ),
          ]),
        ),
      );
}
