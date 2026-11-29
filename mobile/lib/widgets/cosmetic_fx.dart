import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Bitiş (victory_fx) ve masa giriş (spawn_fx) efektleri. Masada ve
/// mağazadaki ÖNİZLE'de aynı çizim kullanılır: oyuncu ne gördüyse onu alır.
class CosmeticFxSpec {
  const CosmeticFxSpec(this.color, this.glyph, this.icon);
  final Color color;
  final String glyph;
  final IconData icon;

  static CosmeticFxSpec victory(String id) => switch (id) {
        'victory_fx_gold' => const CosmeticFxSpec(Color(0xFFFFC54D), '✦', Icons.emoji_events_rounded),
        'victory_fx_mint' => const CosmeticFxSpec(Color(0xFF74F1C2), '◆', Icons.emoji_events_rounded),
        'victory_fx_neon' => const CosmeticFxSpec(Color(0xFF66E8FF), '⚡', Icons.bolt_rounded),
        'victory_fx_rose' => const CosmeticFxSpec(Color(0xFFFF8FB5), '🌹', Icons.local_florist_rounded),
        'victory_fx_ice' => const CosmeticFxSpec(Color(0xFFA7EEFF), '❄', Icons.ac_unit_rounded),
        'victory_fx_ember' => const CosmeticFxSpec(Color(0xFFFF8955), '🔥', Icons.local_fire_department_rounded),
        'victory_fx_crown' => const CosmeticFxSpec(Color(0xFFFFD76A), '♛', Icons.workspace_premium_rounded),
        _ => const CosmeticFxSpec(Color(0xFFFFE08A), '✨', Icons.emoji_events_rounded),
      };

  static CosmeticFxSpec spawn(String id) => switch (id) {
        'spawn_fire' => const CosmeticFxSpec(Color(0xFFFF7A3D), '🔥', Icons.local_fire_department_rounded),
        'spawn_lightning' => const CosmeticFxSpec(Color(0xFF66E8FF), '⚡', Icons.bolt_rounded),
        'spawn_royal' => const CosmeticFxSpec(Color(0xFFE2B24A), '♛', Icons.workspace_premium_rounded),
        _ => const CosmeticFxSpec(Color(0xFF3DFF9A), '✦', Icons.login_rounded),
      };
}

class CosmeticFx extends StatefulWidget {
  const CosmeticFx({super.key, required this.kind, required this.id, this.duration = const Duration(milliseconds: 2200), this.reduced = false, this.onEnd});
  final String kind; // victory | spawn
  final String id;
  final Duration duration;
  final bool reduced;
  final VoidCallback? onEnd;

  @override
  State<CosmeticFx> createState() => _CosmeticFxState();
}

class _CosmeticFxState extends State<CosmeticFx> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: widget.reduced ? const Duration(milliseconds: 400) : widget.duration);

  @override
  void initState() {
    super.initState();
    _c.forward().whenComplete(() => widget.onEnd?.call());
  }

  @override
  void didUpdateWidget(covariant CosmeticFx old) {
    super.didUpdateWidget(old);
    if (old.id != widget.id || old.key != widget.key) _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final spec = widget.kind == 'spawn' ? CosmeticFxSpec.spawn(widget.id) : CosmeticFxSpec.victory(widget.id);
    return IgnorePointer(
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: _c,
          builder: (_, __) => CustomPaint(
            size: Size.infinite,
            painter: _CosmeticFxPainter(kind: widget.kind, spec: spec, t: _c.value, seed: widget.id.hashCode),
            child: Center(
              child: Opacity(
                opacity: (_c.value < .8 ? 1.0 : (1 - (_c.value - .8) / .2)).clamp(0.0, 1.0),
                child: Transform.scale(
                  scale: Curves.elasticOut.transform((_c.value / .45).clamp(0.0, 1.0)) * (widget.kind == 'spawn' ? .9 : 1.15),
                  child: Icon(spec.icon, size: 54, color: spec.color, shadows: [Shadow(color: spec.color.withValues(alpha: .7), blurRadius: 18)]),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CosmeticFxPainter extends CustomPainter {
  _CosmeticFxPainter({required this.kind, required this.spec, required this.t, required this.seed});
  final String kind;
  final CosmeticFxSpec spec;
  final double t;
  final int seed;

  static final Map<String, TextPainter> _cache = {};
  TextPainter _tp(String g, double size) => _cache.putIfAbsent('$g@${size.round()}', () => TextPainter(text: TextSpan(text: g, style: TextStyle(fontSize: size, color: spec.color)), textDirection: TextDirection.ltr)..layout());

  void _glyph(Canvas c, Offset at, double size, double alpha, double angle) {
    if (alpha <= .02) return;
    final tp = _tp(spec.glyph, size);
    c.save();
    c.translate(at.dx, at.dy);
    c.rotate(angle);
    c.saveLayer(Rect.fromCenter(center: Offset.zero, width: tp.width * 1.6, height: tp.height * 1.6), Paint()..color = Color.fromRGBO(0, 0, 0, alpha.clamp(0.0, 1.0)));
    tp.paint(c, Offset(-tp.width / 2, -tp.height / 2));
    c.restore();
    c.restore();
  }

  @override
  void paint(Canvas canvas, Size s) {
    final c = s.center(Offset.zero);
    final fade = (t < .78 ? 1.0 : (1 - (t - .78) / .22)).clamp(0.0, 1.0);
    final rnd = math.Random(seed);
    // Şok dalgaları
    for (var ring = 0; ring < 3; ring++) {
      final p = ((t - ring * .12) / .6).clamp(0.0, 1.0);
      if (p <= 0 || p >= 1) continue;
      canvas.drawCircle(c, 20 + p * s.shortestSide * (kind == 'spawn' ? .45 : .6),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3 * (1 - p) + .5
            ..color = spec.color.withValues(alpha: (1 - p) * .85));
    }
    if (kind == 'spawn') {
      // Giriş: kıvılcımlar merkezden dışarı fışkırır.
      for (var i = 0; i < 22; i++) {
        final a = i / 22 * math.pi * 2 + rnd.nextDouble() * .3;
        final sp = .6 + rnd.nextDouble() * .6;
        final p = Curves.easeOut.transform((t / .7).clamp(0.0, 1.0));
        final r = p * s.shortestSide * .42 * sp;
        _glyph(canvas, c + Offset(math.cos(a) * r, math.sin(a) * r), 14 + rnd.nextDouble() * 10, fade * (1 - p * .4), a);
      }
    } else {
      // Bitiş: yukarıdan parçacık yağmuru + merkez patlaması.
      for (var i = 0; i < 40; i++) {
        final x = rnd.nextDouble() * s.width;
        final delay = rnd.nextDouble() * .35;
        final sp = .75 + rnd.nextDouble() * .5;
        final size = 14 + rnd.nextDouble() * 14;
        final spin = (rnd.nextDouble() - .5) * 4;
        final p = ((t - delay) * sp / .7).clamp(0.0, 1.0);
        if (p <= 0) continue;
        _glyph(canvas, Offset(x + math.sin(p * 6 + i) * 14, -20 + p * (s.height + 40)), size, fade, spin * p);
      }
      for (var i = 0; i < 16; i++) {
        final a = i / 16 * math.pi * 2;
        final p = Curves.easeOut.transform((t / .5).clamp(0.0, 1.0));
        final r = p * s.shortestSide * .3;
        canvas.drawCircle(c + Offset(math.cos(a) * r, math.sin(a) * r), 3.5 * (1 - p) + 1, Paint()..color = spec.color.withValues(alpha: (1 - p) * fade));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _CosmeticFxPainter old) => old.t != t || old.spec != spec;
}
