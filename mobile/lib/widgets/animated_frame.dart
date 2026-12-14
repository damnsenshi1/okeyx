import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Kenarında ışık dolaşan çerçeve. Tek denetleyici, tek CustomPaint:
/// çocuk widget yeniden kurulmaz (RepaintBoundary), yalnız kenar çizilir.
/// [pulse] açıksa kenar ayrıca nabız gibi parlar (aktif etkinlik vb.).
class AnimatedFrame extends StatefulWidget {
  const AnimatedFrame({
    super.key,
    required this.child,
    this.colors = const [Color(0xFFFFE08A), Color(0xFFE2B24A), Color(0xFF8A5A12)],
    this.radius = 20,
    this.width = 2.2,
    this.pulse = false,
    this.period = const Duration(seconds: 4),
    this.background,
    this.padding = EdgeInsets.zero,
    this.enabled = true,
  });

  final Widget child;
  final List<Color> colors;
  final double radius;
  final double width;
  final bool pulse;
  final Duration period;
  final Gradient? background;
  final EdgeInsets padding;
  final bool enabled;

  @override
  State<AnimatedFrame> createState() => _AnimatedFrameState();
}

class _AnimatedFrameState extends State<AnimatedFrame> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: widget.period);

  @override
  void initState() {
    super.initState();
    if (widget.enabled) _c.repeat();
  }

  @override
  void didUpdateWidget(covariant AnimatedFrame old) {
    super.didUpdateWidget(old);
    if (widget.enabled && !_c.isAnimating) _c.repeat();
    if (!widget.enabled && _c.isAnimating) _c.stop();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(child: _paintIsolated(context));

  // Sürekli oynayan animasyon kendi katmanında çizilir: her karede
  // bütün ekran değil yalnız bu parça boyanır (kasma/geç dokunma).
  Widget _paintIsolated(BuildContext context) {
    final calm = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (calm && _c.isAnimating) _c.stop();
    return CustomPaint(
      foregroundPainter: _FramePainter(_c, widget.colors, widget.radius, widget.width, widget.pulse),
      child: Container(
        padding: widget.padding,
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(widget.radius), gradient: widget.background),
        child: RepaintBoundary(child: widget.child),
      ),
    );
  }
}

class _FramePainter extends CustomPainter {
  _FramePainter(this.anim, this.colors, this.radius, this.width, this.pulse) : super(repaint: anim);
  final Animation<double> anim;
  final List<Color> colors;
  final double radius;
  final double width;
  final bool pulse;

  @override
  void paint(Canvas canvas, Size s) {
    final t = anim.value;
    final rect = (Offset.zero & s).deflate(width / 2);
    final rr = RRect.fromRectAndRadius(rect, Radius.circular(radius));
    final base = colors.length > 1 ? colors[1] : colors.first;
    // sabit ince kenar
    canvas.drawRRect(rr, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..color = base.withValues(alpha: .45));
    // dolaşan ışık
    final sweep = SweepGradient(
      colors: [Colors.transparent, ...colors, Colors.white, colors.first, Colors.transparent],
      stops: List<double>.generate(colors.length + 4, (i) => i / (colors.length + 3) * .42),
      transform: GradientRotation(t * math.pi * 2),
    );
    canvas.drawRRect(rr, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width * 1.6
      ..shader = sweep.createShader(rect));
    if (pulse) {
      final k = (math.sin(t * math.pi * 4) + 1) / 2;
      canvas.drawRRect(rr.inflate(1.5), Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4 + 3 * k
        ..color = base.withValues(alpha: .10 + .18 * k));
    }
    // köşe parıltıları
    final sp = Paint()..color = Colors.white.withValues(alpha: .35 + .35 * math.sin(t * math.pi * 2).abs());
    for (final o in [rect.topLeft + Offset(radius * .55, radius * .55), rect.bottomRight - Offset(radius * .55, radius * .55)]) {
      canvas.drawCircle(o, 1.6, sp);
    }
  }

  @override
  bool shouldRepaint(covariant _FramePainter old) => old.colors != colors || old.pulse != pulse || old.radius != radius;
}
