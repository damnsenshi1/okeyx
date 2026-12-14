import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/app_theme.dart';
import 'fun_art.dart';

/// Mama/yem kazanımları için ortak "kazandın" ekranı ve slot hazine sandığı.

const _gold = Color(0xFFFFD86A);

int _n(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;

/// Envantere geçen mama/yem için ekran ortasında kısa, dokununca kapanan splash.
Future<void> showFoodRewardSplash(BuildContext context, Map<String, dynamic> got, {String title = 'KAZANDIN!', String subtitle = ''}) async {
  final food = _n(got['pet_food']), feed = _n(got['feed']);
  if (food <= 0 && feed <= 0) return;
  await showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'kapat',
    barrierColor: Colors.black.withValues(alpha: .55),
    transitionDuration: const Duration(milliseconds: 260),
    pageBuilder: (c, a1, a2) => _FoodSplash(food: food, feed: feed, title: title, subtitle: subtitle),
    transitionBuilder: (c, a, b, child) => FadeTransition(opacity: a, child: child),
  );
}

class _FoodSplash extends StatefulWidget {
  const _FoodSplash({required this.food, required this.feed, required this.title, required this.subtitle});
  final int food, feed;
  final String title, subtitle;

  @override
  State<_FoodSplash> createState() => _FoodSplashState();
}

class _FoodSplashState extends State<_FoodSplash> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2600))..forward();

  @override
  void initState() {
    super.initState();
    _c.addStatusListener((s) {
      if (s == AnimationStatus.completed && mounted) Navigator.of(context).maybePop();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Widget _item(String kind, int qty, String label, double t) {
    final pop = Curves.elasticOut.transform(t.clamp(0.0, 1.0));
    return Transform.scale(
      scale: .4 + .6 * pop,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        FunArt(kind, size: 64),
        const SizedBox(height: 4),
        Text('+$qty', style: const TextStyle(fontFamily: OkeyXFonts.number, fontSize: 26, color: Colors.white, height: 1)),
        Text(label, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 11, letterSpacing: 1.2, color: _gold)),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => Navigator.of(context).maybePop(),
      child: Material(
        type: MaterialType.transparency,
        child: Center(
          child: AnimatedBuilder(
            animation: _c,
            builder: (context, _) {
              final t = _c.value;
              final enter = Curves.easeOutBack.transform((t / .18).clamp(0.0, 1.0));
              return Transform.scale(
                scale: .7 + .3 * enter,
                child: SizedBox(
                  width: 300,
                  height: 230,
                  child: Stack(alignment: Alignment.center, children: [
                    Positioned.fill(child: CustomPaint(painter: _RaysPainter(t))),
                    Container(
                      width: 250,
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF2C1460), Color(0xFF140733)]),
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(color: _gold, width: 1.6),
                        boxShadow: [BoxShadow(color: _gold.withValues(alpha: .35), blurRadius: 28)],
                      ),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text(widget.title, style: const TextStyle(fontFamily: OkeyXFonts.serif, fontSize: 18, letterSpacing: 1, color: _gold)),
                        if (widget.subtitle.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(widget.subtitle, textAlign: TextAlign.center, style: const TextStyle(fontSize: 11, color: Colors.white70)),
                          ),
                        const SizedBox(height: 10),
                        Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                          if (widget.food > 0) _item('pet_food', widget.food, 'MAMA', (t - .08) / .3),
                          if (widget.feed > 0) _item('feed', widget.feed, 'YEM', (t - .16) / .3),
                        ]),
                      ]),
                    ),
                  ]),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _RaysPainter extends CustomPainter {
  _RaysPainter(this.t);
  final double t;

  @override
  void paint(Canvas canvas, Size s) {
    final c = s.center(Offset.zero);
    final fade = t < .8 ? 1.0 : (1 - (t - .8) / .2);
    final p = Paint()..color = _gold.withValues(alpha: .10 * fade);
    final r = s.longestSide * .75;
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(t * .9);
    for (var i = 0; i < 12; i++) {
      final a = i * math.pi * 2 / 12;
      final path = Path()
        ..moveTo(0, 0)
        ..lineTo(math.cos(a - .09) * r, math.sin(a - .09) * r)
        ..lineTo(math.cos(a + .09) * r, math.sin(a + .09) * r)
        ..close();
      canvas.drawPath(path, p);
    }
    canvas.restore();
    // Parıltılar
    final sp = Paint()..color = Colors.white.withValues(alpha: .8 * fade);
    for (var i = 0; i < 14; i++) {
      final a = i * 2.39996;
      final d = (40 + 110 * ((t * 1.4 + i * .07) % 1));
      canvas.drawCircle(c + Offset(math.cos(a) * d, math.sin(a) * d * .7), 1.2 + (i % 3) * .6, sp);
    }
  }

  @override
  bool shouldRepaint(covariant _RaysPainter old) => old.t != t;
}

/// Slot ekranının solundaki küçük hazine sandığı. İçindeki mama+yem sayısı rozet
/// olarak üstte; doluyken hafifçe sallanır ve parlar. Boşken soluk.
class FoodChestButton extends StatefulWidget {
  const FoodChestButton({super.key, required this.food, required this.feed, required this.onTap, this.size = 54});
  final int food, feed;
  final VoidCallback? onTap;
  final double size;

  @override
  State<FoodChestButton> createState() => _FoodChestButtonState();
}

class _FoodChestButtonState extends State<FoodChestButton> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400))..repeat();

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
    final total = widget.food + widget.feed;
    final full = total > 0;
    final s = widget.size;
    return Semantics(
      button: true,
      label: full ? 'Hazine sandığı: $total ödül' : 'Hazine sandığı boş',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: full ? widget.onTap : null,
        child: SizedBox(
          width: s + 10,
          height: s + 10,
          child: AnimatedBuilder(
            animation: _c,
            builder: (context, _) {
              final t = _c.value;
              // Doluyken her turun başında kısa bir sallanma.
              final wob = full && t < .22 ? math.sin(t / .22 * math.pi * 4) * .09 * (1 - t / .22) : 0.0;
              return Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
                if (full)
                  Container(
                    width: s * .95,
                    height: s * .95,
                    decoration: BoxDecoration(shape: BoxShape.circle, boxShadow: [
                      BoxShadow(color: _gold.withValues(alpha: .25 + .2 * math.sin(t * math.pi * 2).abs()), blurRadius: 18, spreadRadius: 1),
                    ]),
                  ),
                Opacity(
                  opacity: full ? 1 : .45,
                  child: Transform.rotate(angle: wob, child: CustomPaint(size: Size(s, s), painter: _ChestPainter(open: full ? .12 + .06 * math.sin(t * math.pi * 2) : 0))),
                ),
                if (full)
                  Positioned(
                    top: -2,
                    right: -2,
                    child: Container(
                      constraints: const BoxConstraints(minWidth: 22),
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                      decoration: BoxDecoration(
                        color: const Color(0xFFE8304A),
                        borderRadius: BorderRadius.circular(99),
                        border: Border.all(color: Colors.white, width: 1.4),
                      ),
                      child: Text('$total', textAlign: TextAlign.center, style: const TextStyle(fontFamily: OkeyXFonts.number, fontSize: 12, color: Colors.white, height: 1.1)),
                    ),
                  ),
              ]);
            },
          ),
        ),
      ),
    );
  }
}

class _ChestPainter extends CustomPainter {
  _ChestPainter({required this.open});
  final double open;

  @override
  void paint(Canvas canvas, Size s) {
    final w = s.width, h = s.height;
    final body = Rect.fromLTWH(w * .1, h * .44, w * .8, h * .44);
    // gölge
    canvas.drawOval(Rect.fromLTWH(w * .12, h * .84, w * .76, h * .1), Paint()..color = Colors.black.withValues(alpha: .35));
    final wood = Paint()
      ..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFB3652A), Color(0xFF6E3412)]).createShader(body);
    canvas.drawRRect(RRect.fromRectAndRadius(body, Radius.circular(w * .06)), wood);
    // iç ışık (kapak aralığı)
    if (open > 0) {
      final glow = Rect.fromLTWH(w * .14, h * .38, w * .72, h * .1);
      canvas.drawRect(glow, Paint()..shader = const LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [Color(0xFFFFF3B0), Color(0x00FFE27A)]).createShader(glow));
    }
    // kapak
    canvas.save();
    canvas.translate(w * .1, h * .46);
    canvas.rotate(-open);
    final lid = Rect.fromLTWH(0, -h * .28, w * .8, h * .3);
    final lidPath = Path()
      ..moveTo(0, lid.bottom)
      ..lineTo(0, lid.top + h * .1)
      ..quadraticBezierTo(lid.width / 2, lid.top - h * .06, lid.width, lid.top + h * .1)
      ..lineTo(lid.width, lid.bottom)
      ..close();
    canvas.drawPath(lidPath, Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFD07A35), Color(0xFF8A4318)]).createShader(lid));
    final band = Paint()
      ..shader = const LinearGradient(colors: [Color(0xFFFFF1A8), Color(0xFFF2B630), Color(0xFFA8650E)]).createShader(lid);
    canvas.drawRect(Rect.fromLTWH(lid.width * .12, lid.top + h * .02, lid.width * .1, lid.height), band);
    canvas.drawRect(Rect.fromLTWH(lid.width * .78, lid.top + h * .02, lid.width * .1, lid.height), band);
    canvas.drawRect(Rect.fromLTWH(0, lid.bottom - h * .04, lid.width, h * .04), band);
    canvas.restore();
    // gövde altın bantlar ve kilit
    final gb = Paint()..shader = const LinearGradient(colors: [Color(0xFFFFF1A8), Color(0xFFF2B630), Color(0xFFA8650E)]).createShader(body);
    canvas.drawRect(Rect.fromLTWH(body.left + body.width * .12, body.top, body.width * .1, body.height), gb);
    canvas.drawRect(Rect.fromLTWH(body.left + body.width * .78, body.top, body.width * .1, body.height), gb);
    final lock = RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(w / 2, body.top + h * .1), width: w * .16, height: h * .18), Radius.circular(w * .03));
    canvas.drawRRect(lock, gb);
    canvas.drawCircle(Offset(w / 2, body.top + h * .09), w * .025, Paint()..color = const Color(0xFF4A2508));
    // parlaklık
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(body.left + w * .03, body.top + h * .03, body.width - w * .06, h * .08), Radius.circular(w * .04)),
      Paint()..color = Colors.white.withValues(alpha: .16),
    );
  }

  @override
  bool shouldRepaint(covariant _ChestPainter old) => old.open != open;
}
