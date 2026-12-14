import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/app_theme.dart';

/// Sarı neon LED çerçeve: sıra sendeyken ıstakanın ve destenin etrafında
/// nefes alır gibi parlar. Kendi katmanında çizilir; ıstakayı yeniden çizdirmez.
class NeonFrame extends StatefulWidget {
  const NeonFrame({super.key, required this.active, this.radius = 14, this.color = const Color(0xFFFFD23A), this.reduced = false, this.thickness = 3});
  final bool active;
  final double radius;
  final Color color;
  final bool reduced;
  final double thickness;

  @override
  State<NeonFrame> createState() => _NeonFrameState();
}

class _NeonFrameState extends State<NeonFrame> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));

  @override
  void initState() {
    super.initState();
    _sync();
  }

  void _sync() {
    if (widget.active && !widget.reduced) {
      if (!_c.isAnimating) _c.repeat(reverse: true);
    } else {
      _c.stop();
    }
  }

  @override
  void didUpdateWidget(covariant NeonFrame old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.active) return const SizedBox.shrink();
    // Işık bir kez çizilir (önbellekte kalır); nefes alma yalnız saydamlıkla
    // yapılır. Her karede bulanıklık hesaplanmaz, telefon ısınmaz.
    final glow = RepaintBoundary(
      child: CustomPaint(
        painter: _NeonPainter(t: 1, radius: widget.radius, color: widget.color, thickness: widget.thickness),
      ),
    );
    return IgnorePointer(
      child: widget.reduced
          ? Opacity(opacity: .85, child: glow)
          : FadeTransition(
              opacity: Tween<double>(begin: .55, end: 1).animate(CurvedAnimation(parent: _c, curve: Curves.easeInOut)),
              child: glow,
            ),
    );
  }
}

class _NeonPainter extends CustomPainter {
  const _NeonPainter({required this.t, required this.radius, required this.color, required this.thickness});
  final double t, radius, thickness;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rr = RRect.fromRectAndRadius((Offset.zero & size).deflate(thickness / 2), Radius.circular(radius));
    // Dış hale (geniş, yumuşak) + parlak çekirdek çizgi + beyaz LED damarı.
    canvas.drawRRect(rr, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = thickness * 4.5
      ..color = color.withValues(alpha: .22 + .28 * t)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, 8 + 8 * t));
    canvas.drawRRect(rr, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = thickness
      ..color = color.withValues(alpha: .75 + .25 * t));
    canvas.drawRRect(rr, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1, thickness * .35)
      ..color = Colors.white.withValues(alpha: .35 + .45 * t));
  }

  @override
  bool shouldRepaint(covariant _NeonPainter old) => old.t != t || old.color != color;
}

/// Destedeki kalan taş: her zaman büyük. 10 ve altı turuncu, 4 ve altı kırmızı
/// nabız; son taşta "SON TAŞ" etiketi.
class StockCounter extends StatefulWidget {
  const StockCounter({super.key, required this.count, required this.size, this.reduced = false});
  final int count;
  final double size;
  final bool reduced;

  @override
  State<StockCounter> createState() => _StockCounterState();
}

class _StockCounterState extends State<StockCounter> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 650));

  @override
  void initState() {
    super.initState();
    _sync();
  }

  void _sync() {
    final hot = widget.count > 0 && widget.count <= 4 && !widget.reduced;
    if (hot && !_pulse.isAnimating) _pulse.repeat(reverse: true);
    if (!hot && _pulse.isAnimating) {
      _pulse.stop();
      _pulse.value = 0;
    }
  }

  @override
  void didUpdateWidget(covariant StockCounter old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(child: _paintIsolated(context));

  // Sürekli oynayan animasyon kendi katmanında çizilir: her karede
  // bütün ekran değil yalnız bu parça boyanır (kasma/geç dokunma).
  Widget _paintIsolated(BuildContext context) {
    final n = widget.count;
    final color = n <= 0
        ? OkeyXColors.dim
        : n <= 4
            ? const Color(0xFFFF4D5E)
            : n <= 10
                ? const Color(0xFFFF9F1C)
                : const Color(0xFFFFE7A0);
    final label = n == 1 ? 'SON TAŞ' : (n <= 0 ? 'BİTTİ' : 'DESTE');
    return AnimatedBuilder(
      animation: _pulse,
      builder: (context, _) {
        final p = _pulse.value;
        return Transform.scale(
          scale: 1 + .12 * p,
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: widget.size * .14, vertical: widget.size * .05),
            decoration: BoxDecoration(
              color: const Color(0xE60B0717),
              borderRadius: BorderRadius.circular(widget.size * .3),
              border: Border.all(color: color.withValues(alpha: .85), width: 1.6),
              boxShadow: [BoxShadow(color: color.withValues(alpha: .25 + .45 * p), blurRadius: 6 + 10 * p)],
            ),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                transitionBuilder: (c, a) => ScaleTransition(scale: Tween<double>(begin: 1.5, end: 1).animate(CurvedAnimation(parent: a, curve: Curves.easeOutBack)), child: FadeTransition(opacity: a, child: c)),
                child: Text('$n', key: ValueKey(n), style: TextStyle(fontFamily: OkeyXFonts.number, fontSize: widget.size * .58, height: 1, color: color, shadows: const [Shadow(color: Colors.black87, blurRadius: 4)])),
              ),
              Text(label, style: TextStyle(fontSize: widget.size * .17, fontWeight: FontWeight.w900, letterSpacing: 1.1, color: color.withValues(alpha: .9))),
            ]),
          ),
        );
      },
    );
  }
}

/// Çift açılış rozeti: aynı renkte iki küçük taş, ikisinin üstünde de çift sayısı.
class PairTilesTag extends StatelessWidget {
  const PairTilesTag({super.key, required this.pairs, this.height = 17});
  final int pairs;
  final double height;

  @override
  Widget build(BuildContext context) {
    Widget tile() => Container(
          width: height * .74,
          height: height,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(height * .16),
            gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFFFDF4), Color(0xFFE9DFC6)]),
            boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 2, offset: Offset(0, 1))],
          ),
          child: FittedBox(child: Padding(padding: const EdgeInsets.all(1), child: Text('$pairs', style: TextStyle(fontFamily: OkeyXFonts.number, fontSize: height * .62, height: 1, color: const Color(0xFF1E8A57))))),
        );
    return Row(mainAxisSize: MainAxisSize.min, children: [tile(), SizedBox(width: height * .1), tile()]);
  }
}

/// Elde biriken ceza: +101, +202… Her yeni cezada zıplar. El bitene kadar kalır.
class PenaltyBadge extends StatelessWidget {
  const PenaltyBadge({super.key, required this.amount, this.fontSize = 9.5});
  final int amount;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    if (amount <= 0) return const SizedBox.shrink();
    return TweenAnimationBuilder<double>(
      key: ValueKey('pen-$amount'),
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 520),
      builder: (context, v, child) {
        final bounce = v < 1 ? math.sin(v * math.pi) * (1 - v) * 1.4 : 0.0;
        return Transform.scale(scale: 1 + .45 * bounce, child: child);
      },
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: fontSize * .6, vertical: fontSize * .15),
        decoration: BoxDecoration(
          color: const Color(0xFFD62839),
          borderRadius: BorderRadius.circular(fontSize),
          border: Border.all(color: const Color(0xFFFFA0A8), width: 1),
          boxShadow: const [BoxShadow(color: Color(0x88000000), blurRadius: 4, offset: Offset(0, 2))],
        ),
        child: Text('+$amount', style: TextStyle(fontSize: fontSize, fontWeight: FontWeight.w900, color: Colors.white, height: 1.15)),
      ),
    );
  }
}

String roundWinnerBannerTitle({required int winnerSeat, required int viewerSeat, required String winnerName}) {
  if (winnerSeat == viewerSeat) return 'KAZANDIN!';
  final name = winnerName.trim();
  return name.isEmpty ? 'RAKİBİN KAZANDI!' : '$name KAZANDI!';
}

/// El bittiğinde kazananı ilk anda öne çıkaran kısa konfeti ekranı.
class RoundEndBurst extends StatefulWidget {
  const RoundEndBurst({super.key, required this.avatar, required this.title, required this.subtitle, this.onDone});
  final Widget avatar;
  final String title;
  final String subtitle;
  final VoidCallback? onDone;

  @override
  State<RoundEndBurst> createState() => _RoundEndBurstState();
}

class _RoundEndBurstState extends State<RoundEndBurst> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1700))..forward().whenComplete(() => widget.onDone?.call());
  late final List<_Confetto> _bits = List.generate(46, (i) => _Confetto(math.Random(i * 7919 + 3)));

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, _) {
            final t = _c.value;
            final inT = Curves.easeOutBack.transform((t / .28).clamp(0.0, 1.0));
            final out = ((t - .82) / .18).clamp(0.0, 1.0);
            final fade = 1 - out;
            return Opacity(
              opacity: fade,
              child: Stack(fit: StackFit.expand, children: [
                ColoredBox(color: Colors.black.withValues(alpha: .35 * fade)),
                CustomPaint(painter: _ConfettiPainter(_bits, t)),
                Center(
                  child: Transform.scale(
                    scale: .6 + .4 * inT,
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      widget.avatar,
                      const SizedBox(height: 10),
                      SizedBox(
                        width: MediaQuery.sizeOf(context).width - 32,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(widget.title, maxLines: 1, style: const TextStyle(fontFamily: OkeyXFonts.number, fontSize: 30, letterSpacing: 2, color: Color(0xFFFFE7A0), shadows: [Shadow(color: Colors.black87, blurRadius: 8, offset: Offset(0, 3))])),
                        ),
                      ),
                      SizedBox(
                        width: MediaQuery.sizeOf(context).width - 32,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(widget.subtitle, maxLines: 1, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Colors.white, shadows: [Shadow(color: Colors.black87, blurRadius: 6)])),
                        ),
                      ),
                    ]),
                  ),
                ),
              ]),
            );
          },
        ),
      );
}

class _Confetto {
  _Confetto(math.Random r)
      : x = r.nextDouble(),
        vx = (r.nextDouble() - .5) * .5,
        vy = .55 + r.nextDouble() * .7,
        spin = (r.nextDouble() - .5) * 14,
        size = 5 + r.nextDouble() * 6,
        color = const [Color(0xFFFFD23A), Color(0xFF34E7A0), Color(0xFFFF5FB8), Color(0xFF4D7CFF), Color(0xFFFF9F1C)][r.nextInt(5)];
  final double x, vx, vy, spin, size;
  final Color color;
}

class _ConfettiPainter extends CustomPainter {
  const _ConfettiPainter(this.bits, this.t);
  final List<_Confetto> bits;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    for (final b in bits) {
      final px = (b.x + b.vx * t) * size.width;
      final py = (-.08 + b.vy * t * t * 1.2) * size.height;
      paint.color = b.color;
      canvas.save();
      canvas.translate(px, py);
      canvas.rotate(b.spin * t);
      canvas.drawRect(Rect.fromCenter(center: Offset.zero, width: b.size, height: b.size * .55), paint);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _ConfettiPainter old) => old.t != t;
}

/// Maç sonu eğlenceli etiketler: tur geçmişinden hesaplanır.
/// Dönüş: [(koltuk, emoji, başlık, açıklama)].
List<(int, String, String, String)> funMatchStats(List<Map<String, dynamic>> history) {
  final penalties = <int, int>{};
  final thefts = <int, int>{};
  final fastest = <int, int>{};
  final best = <int, int>{};
  final wins = <int, int>{};
  int asInt(Object? v) => v is int ? v : int.tryParse('$v') ?? 0;
  for (final h in history) {
    if (h['cancelled'] == true) continue;
    final ws = h['winner_seat'];
    if (ws != null) wins[asInt(ws)] = (wins[asInt(ws)] ?? 0) + 1;
    final bd = h['breakdown'];
    if (bd is! Map) continue;
    bd.forEach((k, v) {
      final seat = asInt(k);
      if (v is! Map) return;
      penalties[seat] = (penalties[seat] ?? 0) + asInt(v['penalty']);
      for (final r in (v['penalty_reasons'] is List ? v['penalty_reasons'] as List : const [])) {
        if (r is Map && r['reason'] == 'okey_taken' && r['by'] != null) {
          final by = asInt(r['by']);
          thefts[by] = (thefts[by] ?? 0) + 1;
        }
      }
      final turn = asInt(v['opened_turn']);
      if (v['opened'] == true && turn > 0) {
        fastest[seat] = fastest[seat] == null ? turn : math.min(fastest[seat]!, turn);
      }
      if (v['opened'] == true && v['opening_mode'] != 'pairs') {
        best[seat] = math.max(best[seat] ?? 0, asInt(v['opening_value']));
      }
    });
  }
  (int, int)? top(Map<int, int> m, {bool lowest = false}) {
    final rows = m.entries.where((e) => e.value > 0).toList();
    if (rows.isEmpty) return null;
    rows.sort((a, b) => lowest ? a.value.compareTo(b.value) : b.value.compareTo(a.value));
    return (rows.first.key, rows.first.value);
  }
  final out = <(int, String, String, String)>[];
  final w = top(wins);
  if (w != null) out.add((w.$1, '🏆', 'EL KRALI', '${w.$2} el bitirdi'));
  final f = top(fastest, lowest: true);
  if (f != null) out.add((f.$1, '⚡', 'EN HIZLI AÇAN', '${f.$2}. turda açtı'));
  final b = top(best);
  if (b != null) out.add((b.$1, '💎', 'EN BÜYÜK SERİ', '${b.$2} ile açtı'));
  final t = top(thefts);
  if (t != null) out.add((t.$1, '🦊', 'OKEY HIRSIZI', '${t.$2} okey kaptı'));
  final p = top(penalties);
  if (p != null) out.add((p.$1, '🧯', 'CEZA KRALI', '+${p.$2} ceza yedi'));
  return out;
}

/// Masadaki okeyin alınabilir: küçük yanıp sönen ünlem.
class DangerBang extends StatefulWidget {
  const DangerBang({super.key, required this.size, this.reduced = false});
  final double size;
  final bool reduced;

  @override
  State<DangerBang> createState() => _DangerBangState();
}

class _DangerBangState extends State<DangerBang> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 700));

  @override
  void initState() {
    super.initState();
    if (!widget.reduced) _c.repeat(reverse: true);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: FadeTransition(
          opacity: widget.reduced ? const AlwaysStoppedAnimation<double>(1) : Tween<double>(begin: .45, end: 1).animate(_c),
          child: Container(
            width: widget.size,
            height: widget.size,
            alignment: Alignment.center,
            decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFFFF9F1C), boxShadow: [BoxShadow(color: Color(0x99000000), blurRadius: 3)]),
            child: Text('!', style: TextStyle(fontSize: widget.size * .72, height: 1, fontWeight: FontWeight.w900, color: Colors.white)),
          ),
        ),
      );
}

/// Desteden okey çekince ya da çekilen taş açılış eşiğini geçince oynayan
/// "hissetme" anı: el desteye uzanır, taşı kaldırır, başparmakla yoklar,
/// taş açılır. Yalnız oyuncunun kendi ekranında; dokununca atlanır.
class DrawFeelOverlay extends StatefulWidget {
  const DrawFeelOverlay({
    super.key,
    required this.reveal,
    required this.title,
    required this.subtitle,
    required this.gold,
    required this.onDone,
    this.onReveal,
  });

  /// Açılınca görünecek gerçek taş.
  final Widget reveal;
  final String title;
  final String subtitle;
  final bool gold;
  final VoidCallback onDone;
  final VoidCallback? onReveal;

  @override
  State<DrawFeelOverlay> createState() => _DrawFeelOverlayState();
}

class _DrawFeelOverlayState extends State<DrawFeelOverlay> with SingleTickerProviderStateMixin {
  static const _frames = ['assets/fx/okey_feel_1.webp', 'assets/fx/okey_feel_2.webp', 'assets/fx/okey_feel_3.webp'];
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));
  bool _done = false;
  bool _revealed = false;

  @override
  void initState() {
    super.initState();
    _c.addListener(() {
      if (!_revealed && _c.value >= .66) {
        _revealed = true;
        widget.onReveal?.call();
      }
    });
    _c.forward().whenComplete(_finish);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    for (final f in _frames) {
      precacheImage(AssetImage(f), context);
    }
  }

  void _finish() {
    if (_done) return;
    _done = true;
    if (!_revealed) {
      _revealed = true;
      widget.onReveal?.call();
    }
    widget.onDone();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  double _seg(double t, double a, double b) => ((t - a) / (b - a)).clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _finish,
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, _) {
            final t = _c.value;
            final inT = Curves.easeOutCubic.transform(_seg(t, 0, .10));
            final outT = Curves.easeInCubic.transform(_seg(t, .90, 1));
            final fade = inT * (1 - outT);
            final size = MediaQuery.sizeOf(context);
            final h = math.min(size.height * .78, 360.0);
            final w = h * .52;
            // Kareler: 0–.22 uzanma, .22–.40 kaldırma, .40–.66 hissetme, .66– açılış.
            final f1 = 1 - _seg(t, .18, .24);
            final f2 = _seg(t, .18, .24) * (1 - _seg(t, .36, .42));
            final f3 = _seg(t, .36, .42) * (1 - _seg(t, .64, .70));
            final reveal = _seg(t, .64, .78);
            final zoom = 1 + .08 * _seg(t, 0, .66);
            final accent = widget.gold ? const Color(0xFFFFD23A) : const Color(0xFF34E7A0);
            return Opacity(
              opacity: fade,
              child: Stack(fit: StackFit.expand, children: [
                ColoredBox(color: Colors.black.withValues(alpha: .55)),
                Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Container(
                      width: w,
                      height: h,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(color: accent.withValues(alpha: .8), width: 2),
                        boxShadow: [BoxShadow(color: accent.withValues(alpha: .35 + .4 * reveal), blurRadius: 24 + 20 * reveal)],
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Stack(fit: StackFit.expand, children: [
                        const ColoredBox(color: Color(0xFF0B3A23)),
                        for (final (i, op) in [(0, f1), (1, f2), (2, f3)])
                          if (op > 0)
                            Opacity(
                              opacity: op,
                              child: Transform.scale(scale: zoom, child: Image.asset(_frames[i], fit: BoxFit.cover, filterQuality: FilterQuality.medium)),
                            ),
                        // Hissetme: başparmağın etrafında dönen altın yaylar
                        if (f3 > 0)
                          Opacity(
                            opacity: f3,
                            child: CustomPaint(painter: _FeelArcPainter(_seg(t, .40, .66), accent)),
                          ),
                        // Açılış: parlama + gerçek taş kendi ekseninde dönerek gelir
                        if (reveal > 0) ...[
                          ColoredBox(color: Colors.black.withValues(alpha: .35 * reveal)),
                          Center(
                            child: Transform.scale(
                              scale: 1.0 + .15 * reveal,
                              child: Transform(
                                alignment: Alignment.center,
                                transform: Matrix4.identity()
                                  ..setEntry(3, 2, .002)
                                  ..rotateY((1 - Curves.easeOutBack.transform(reveal)) * math.pi / 2),
                                child: SizedBox(width: w * .46, height: w * .46 * 1.42, child: widget.reveal),
                              ),
                            ),
                          ),
                        ],
                      ]),
                    ),
                    const SizedBox(height: 12),
                    // Şık ve sakin: yalnız yumuşak belirme + birkaç piksel yükselme.
                    Opacity(
                      opacity: Curves.easeOut.transform(_seg(t, .70, .84)),
                      child: Transform.translate(
                        offset: Offset(0, 6 * (1 - Curves.easeOut.transform(_seg(t, .70, .84)))),
                        child: FeelCaption(title: widget.title, subtitle: widget.subtitle, accent: accent),
                      ),
                    ),
                  ]),
                ),
              ]),
            );
          },
        ),
      );
}

class _FeelArcPainter extends CustomPainter {
  const _FeelArcPainter(this.t, this.color);
  final double t;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width * .58, size.height * .48);
    final r = size.width * .30;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round
      ..color = color
      ..maskFilter = const MaskFilter.blur(BlurStyle.solid, 3);
    final base = t * math.pi * 4; // iki tur
    for (final off in [0.0, math.pi]) {
      final a = base + off;
      canvas.drawArc(Rect.fromCircle(center: c, radius: r), a, 1.2, false, paint);
      final tip = c + Offset(math.cos(a + 1.2), math.sin(a + 1.2)) * r;
      final dir = a + 1.2 + math.pi / 2;
      final p = Path()
        ..moveTo(tip.dx, tip.dy)
        ..lineTo(tip.dx - math.cos(dir - .5) * 12, tip.dy - math.sin(dir - .5) * 12)
        ..moveTo(tip.dx, tip.dy)
        ..lineTo(tip.dx - math.cos(dir + .5) * 12, tip.dy - math.sin(dir + .5) * 12);
      canvas.drawPath(p, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _FeelArcPainter old) => old.t != t || old.color != color;
}


/// Hissetme anının altındaki yazı: ince altın çizgiler arasında aralıklı küçük
/// başlık, altında sade rakamlar. Bağırmaz, zıplamaz.
class FeelCaption extends StatelessWidget {
  const FeelCaption({super.key, required this.title, required this.subtitle, required this.accent});
  final String title;
  final String subtitle;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    Widget rule() => Container(
          width: 34,
          height: 1,
          decoration: BoxDecoration(gradient: LinearGradient(colors: [accent.withValues(alpha: 0), accent.withValues(alpha: .9)])),
        );
    final clean = title.replaceAll('!', '');
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 9, 18, 10),
      decoration: BoxDecoration(
        color: const Color(0xCC0B0717),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: accent.withValues(alpha: .35)),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(mainAxisSize: MainAxisSize.min, children: [
          rule(),
          const SizedBox(width: 10),
          Text(clean, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, letterSpacing: 3.2, color: accent)),
          const SizedBox(width: 10),
          Transform.flip(flipX: true, child: rule()),
        ]),
        if (subtitle.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(subtitle, style: const TextStyle(fontFamily: OkeyXFonts.number, fontSize: 18, letterSpacing: 1, color: Color(0xFFF6EBD3))),
        ],
      ]),
    );
  }
}

/// Hissetme anından sonra ıstakaya inen taşı belirten zarif işaret.
class NewTileMarker extends StatefulWidget {
  const NewTileMarker({super.key, required this.child, required this.color, this.reduced = false});
  final Widget child;
  final Color color;
  final bool reduced;

  @override
  State<NewTileMarker> createState() => _NewTileMarkerState();
}

class _NewTileMarkerState extends State<NewTileMarker> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1800))..forward();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        child: widget.child,
        builder: (context, child) {
          final t = widget.reduced ? .5 : _c.value;
          // İki yumuşak nefes, sonra sönüş.
          final breath = math.sin(t * math.pi * 2).abs() * (1 - Curves.easeIn.transform(((t - .6) / .4).clamp(0.0, 1.0)));
          final drop = Curves.easeOutCubic.transform((t / .35).clamp(0.0, 1.0));
          final markerFade = 1 - ((t - .55) / .3).clamp(0.0, 1.0);
          return Stack(clipBehavior: Clip.none, children: [
            child!,
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(7),
                    border: Border.all(color: widget.color.withValues(alpha: .25 + .65 * breath), width: 1.6),
                    boxShadow: [BoxShadow(color: widget.color.withValues(alpha: .28 * breath), blurRadius: 8)],
                  ),
                ),
              ),
            ),
            // Taşın üstünde küçük işaret: bir kez iner, sonra kaybolur.
            Positioned(
              left: 0,
              right: 0,
              top: -14 + 4 * drop,
              child: IgnorePointer(
                child: Opacity(
                  opacity: (drop * markerFade).clamp(0.0, 1.0),
                  child: Center(child: Icon(Icons.keyboard_arrow_down_rounded, size: 16, color: widget.color)),
                ),
              ),
            ),
          ]);
        },
      );
}
