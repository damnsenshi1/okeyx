// Animasyonlu çıkartma / ifade (sahip bildirimi 20.12.2026: "animasyonlu
// emojiler çalışmıyor"). Görsel sohbete, masadaki balona ya da seçim
// ızgarasına "pat" diye zıplayarak girer (elastik büyüme + dönüş + parlama),
// sonra birkaç saniye canlı kalır (sallanma, nefes, etrafında yıldızlar) ve
// pil için durgunlaşır. Hareketleri azalt açıkken sabit çizilir.
import 'dart:math' as math;

import 'package:flutter/material.dart';

class AnimatedSticker extends StatefulWidget {
  final String asset;
  final double size;
  /// Girişten sonra canlı kalma süresi; null → hep canlı (seçim ızgarası).
  final Duration? liveFor;
  final bool reduced;
  final bool sparkles;
  const AnimatedSticker({super.key, required this.asset, required this.size, this.liveFor = const Duration(seconds: 5), this.reduced = false, this.sparkles = true});

  @override
  State<AnimatedSticker> createState() => _AnimatedStickerState();
}

class _AnimatedStickerState extends State<AnimatedSticker> with TickerProviderStateMixin {
  late final AnimationController _enter = AnimationController(vsync: this, duration: const Duration(milliseconds: 620));
  late final AnimationController _loop = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500));
  late final double _phase = (widget.asset.hashCode % 100) / 100;

  @override
  void initState() {
    super.initState();
    if (widget.reduced) {
      _enter.value = 1;
      return;
    }
    _enter.forward().whenComplete(() {
      if (!mounted) return;
      _loop.repeat();
      final live = widget.liveFor;
      if (live != null) {
        Future<void>.delayed(live, () {
          if (mounted) _loop.animateTo(1, duration: const Duration(milliseconds: 300)).whenComplete(() {
            if (mounted) _loop.stop();
          });
        });
      }
    });
  }

  @override
  void dispose() {
    _enter.dispose();
    _loop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    final img = Image.asset(widget.asset, width: s, height: s, fit: BoxFit.contain, filterQuality: FilterQuality.medium, cacheWidth: (s * 3).round(), errorBuilder: (_, __, ___) => SizedBox(width: s, height: s));
    if (widget.reduced) return img;
    // Kendi katmanında: çıkartma kareleri sohbet/masayı yeniden çizdirmez.
    return RepaintBoundary(child: SizedBox(
      width: s,
      height: s,
      child: AnimatedBuilder(
        animation: Listenable.merge([_enter, _loop]),
        builder: (context, child) {
          final e = _enter.value;
          final pop = Curves.elasticOut.transform(e);
          final looping = _loop.isAnimating;
          final l = looping ? _loop.value : 0.0;
          final w = math.sin((l + _phase) * math.pi * 2);
          final scale = (.2 + .8 * pop) * (1 + (looping ? w * .05 : 0));
          final rot = (1 - pop) * -.5 + (looping ? math.sin((l + _phase) * math.pi * 4) * .07 : 0);
          final dy = looping ? -w.abs() * s * .06 : 0.0;
          final glow = (1 - e).clamp(0.0, 1.0) * .8 + (looping ? (.25 + .2 * w) : 0);
          return Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
            if (glow > 0.02)
              IgnorePointer(
                child: Container(
                  width: s * 1.1,
                  height: s * 1.1,
                  decoration: BoxDecoration(shape: BoxShape.circle, gradient: RadialGradient(colors: [const Color(0xFFFFE08A).withValues(alpha: .55 * glow), const Color(0x00FFE08A)])),
                ),
              ),
            Transform.translate(offset: Offset(0, dy), child: Transform.rotate(angle: rot, child: Transform.scale(scale: scale, child: child))),
            if (widget.sparkles && (looping || e < 1))
              IgnorePointer(child: CustomPaint(size: Size(s, s), painter: _SparklePainter(t: looping ? l : e, burst: e < 1 ? e : null))),
          ]);
        },
        child: img,
      ),
    ));
  }
}

class _SparklePainter extends CustomPainter {
  final double t;
  final double? burst;
  _SparklePainter({required this.t, this.burst});

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width * .55;
    const colors = [Color(0xFFFFE08A), Color(0xFFFFFFFF), Color(0xFFFF9EC7), Color(0xFF8BE9FF)];
    if (burst != null) {
      // Giriş patlaması: dışa saçılan ışık noktaları.
      final b = burst!;
      for (var i = 0; i < 10; i++) {
        final a = i * math.pi * 2 / 10;
        final p = c + Offset(math.cos(a), math.sin(a)) * r * (.4 + b * .9);
        canvas.drawCircle(p, size.width * .035 * (1 - b), Paint()..color = colors[i % 4].withValues(alpha: (1 - b)));
      }
      return;
    }
    for (var i = 0; i < 3; i++) {
      final a = t * math.pi * 2 + i * math.pi * 2 / 3;
      final p = c + Offset(math.cos(a) * r, math.sin(a) * r * .8);
      final tw = (math.sin(t * math.pi * 6 + i) + 1) / 2;
      _star(canvas, p, size.width * (.05 + .03 * tw), colors[i].withValues(alpha: .5 + .5 * tw));
    }
  }

  void _star(Canvas canvas, Offset c, double r, Color color) {
    final path = Path();
    for (var i = 0; i < 8; i++) {
      final rr = i.isEven ? r : r * .35;
      final a = -math.pi / 2 + i * math.pi / 4;
      final p = c + Offset(math.cos(a) * rr, math.sin(a) * rr);
      i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(path..close(), Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _SparklePainter old) => old.t != t || old.burst != burst;
}
