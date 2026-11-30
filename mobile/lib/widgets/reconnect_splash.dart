import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/app_theme.dart';

enum ReconnectKind { reconnecting, weak, finished, joining }

/// Ekranın ortasında duran, animasyonlu "yeniden bağlanıyor" kartı.
/// Arkadaki oyunu tamamen kapatmaz; yarı saydam bir perde üstünde durur.
class ReconnectSplash extends StatefulWidget {
  const ReconnectSplash({
    super.key,
    required this.kind,
    this.title,
    this.detail,
    this.attempt = 0,
    this.onLeave,
    this.dim = true,
  });

  final ReconnectKind kind;
  final String? title;
  final String? detail;
  final int attempt;
  final VoidCallback? onLeave;
  final bool dim;

  @override
  State<ReconnectSplash> createState() => _ReconnectSplashState();
}

class _ReconnectSplashState extends State<ReconnectSplash> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  String get _title {
    if (widget.title != null) return widget.title!;
    switch (widget.kind) {
      case ReconnectKind.reconnecting:
        return 'YENİDEN BAĞLANILIYOR';
      case ReconnectKind.weak:
        return 'BAĞLANTI ZAYIF';
      case ReconnectKind.finished:
        return 'OYUN BİTTİ';
      case ReconnectKind.joining:
        return 'MASANA BAĞLANIYOR';
    }
  }

  String get _detail {
    if (widget.detail != null) return widget.detail!;
    switch (widget.kind) {
      case ReconnectKind.reconnecting:
        return 'Bağlantı koptu. Yerin korunuyor, otomatik geri dönüyorsun.';
      case ReconnectKind.weak:
        return 'Hamleler gecikebilir. Yeniden bağlanılıyor…';
      case ReconnectKind.finished:
        return 'Sen yokken maç tamamlandı. Lobiye dönülüyor…';
      case ReconnectKind.joining:
        return 'Süren maçın bulundu, kaldığın yerden devam ediyorsun.';
    }
  }

  Color get _accent => widget.kind == ReconnectKind.finished
      ? OkeyXColors.gold
      : widget.kind == ReconnectKind.weak
          ? OkeyXColors.amber
          : OkeyXColors.neon;

  @override
  Widget build(BuildContext context) {
    final card = ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 360),
      child: Container(
        margin: const EdgeInsets.all(18),
        padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
        decoration: BoxDecoration(
          gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xF51B2D6C), Color(0xF50C1641), Color(0xF5080F2E)]),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: const Color(0xCCE7B54C), width: 2),
          boxShadow: [
            BoxShadow(color: _accent.withValues(alpha: .18), blurRadius: 30, spreadRadius: 1),
            const BoxShadow(color: Colors.black87, blurRadius: 26, offset: Offset(0, 12)),
          ],
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(width: 92, height: 70, child: AnimatedBuilder(animation: _c, builder: (_, __) => CustomPaint(painter: _TilesPainter(_c.value, _accent, widget.kind == ReconnectKind.finished)))),
          const SizedBox(height: 12),
          Text(_title, textAlign: TextAlign.center, style: OkxText.display.copyWith(fontSize: 20, color: _accent)),
          const SizedBox(height: 7),
          Text(_detail, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12.5, height: 1.45, color: OkeyXColors.cream, fontWeight: FontWeight.w600)),
          if (widget.attempt > 1) ...[
            const SizedBox(height: 6),
            Text('Deneme ${widget.attempt}', style: const TextStyle(fontSize: 10.5, color: OkeyXColors.muted, fontWeight: FontWeight.w700)),
          ],
          if (widget.onLeave != null) ...[
            const SizedBox(height: 14),
            TextButton.icon(
              onPressed: widget.onLeave,
              icon: const Icon(Icons.home_rounded, size: 16, color: OkeyXColors.muted),
              label: const Text('LOBİYE DÖN', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 11.5, color: OkeyXColors.muted, letterSpacing: .5)),
            ),
          ],
        ]),
      ),
    );
    return IgnorePointer(
      ignoring: false,
      child: Container(
        color: widget.dim ? const Color(0x99000000) : Colors.transparent,
        alignment: Alignment.center,
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: .86, end: 1),
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutBack,
          builder: (_, s, child) => Opacity(opacity: ((s - .86) / .14).clamp(0, 1).toDouble(), child: Transform.scale(scale: s, child: child)),
          child: Material(type: MaterialType.transparency, child: card),
        ),
      ),
    );
  }
}

/// Üç okey taşı sırayla zıplar; altında dönen bir halka.
class _TilesPainter extends CustomPainter {
  _TilesPainter(this.t, this.accent, this.done);
  final double t;
  final Color accent;
  final bool done;

  static const _cols = [OkeyXColors.tileRed, OkeyXColors.tileYellow, OkeyXColors.tileBlue];

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..color = accent.withValues(alpha: .85);
    final rect = Rect.fromCenter(center: Offset(cx, size.height - 8), width: 86, height: 14);
    if (!done) canvas.drawArc(rect, t * math.pi * 2, math.pi * 1.1, false, ring);
    for (var i = 0; i < 3; i++) {
      final phase = (t - i * .16) % 1.0;
      final hop = done ? 0.0 : math.max(0.0, math.sin(phase * math.pi * 2)) * 14;
      final x = cx + (i - 1) * 26.0;
      final r = RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(x, size.height / 2 - 4 - hop), width: 20, height: 28), const Radius.circular(4));
      canvas.drawRRect(r.shift(const Offset(0, 2)), Paint()..color = Colors.black54);
      canvas.drawRRect(r, Paint()..color = const Color(0xFFF7F1E3));
      final dot = Paint()..color = _cols[i];
      canvas.drawCircle(Offset(x, size.height / 2 - 6 - hop), 4.2, dot);
    }
  }

  @override
  bool shouldRepaint(covariant _TilesPainter old) => old.t != t || old.accent != accent || old.done != done;
}
