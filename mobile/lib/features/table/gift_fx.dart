import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../widgets/gift_art.dart';

const Map<String, String> giftSoundEffects = {
  'slipper': 'gift_slipper',
  'tomato': 'gift_tomato',
  'egg': 'gift_egg',
  'pie': 'splat',
  'water': 'gift_splash',
  'fish': 'gift_fish',
  'rubber_chicken': 'gift_chicken',
  'punch': 'gift_punch',
  'clown': 'gift_honk',
  'bomb': 'gift_boom',
  'plunger': 'gift_bonk',
  'censored_banana': 'gift_pop',
  'rolling_pin': 'gift_tang',
  'pan': 'gift_glass',
  'watermelon': 'slap',
  'cabbage': 'gift_poof',
  'snowball': 'tile_material_ice',
  'pillow': 'ui_pop',
  'rubber_duck': 'gift_squeak',
  'smelly_sock': 'gift_stink',
  'onion': 'gift_sob',
  'mud': 'drop_bounce',
  'tea': 'gift_coffee',
  'coffee': 'material_glass',
  'simit': 'gift_simit',
  'lokum': 'gift_lokum',
  'doner': 'gift_doner',
  'ayran': 'gift_ayran',
  'rose': 'gift_rose',
  'heart': 'gift_heart',
  'kiss': 'gift_kiss',
  'nazar': 'gift_nazar',
  'balloon': 'gift_balloon',
  'ghost': 'gift_ghost',
  'fire': 'spawn_fire',
  'applause': 'gift_applause',
  'crown': 'gift_sparkle',
  'trophy': 'win_big',
  'diamond_ring': 'win_mega',
  'money_rain': 'coin_shower',
  'gold_rain': 'coin_count',
  'confetti': 'daily_claim',
  'fireworks': 'shockwave',
  'cake': 'star_rise',
  'rocket': 'spawn_lightning',
  'sports_car': 'horse_gallop',
  'unicorn': 'victory_soft',
  'lightning': 'tile_shuffle',
  'dragon': 'rage_robot',
  'disco_ball': 'wheel_spin',
  'party_popper': 'crowd_cheer',
  'davul': 'gift_davul',
  'fener': 'gift_fener',
  'duduk': 'gift_duduk',
  'maytap': 'gift_maytap',
  'zurna': 'gift_zurna',
  'halay': 'gift_halay',
  'tesbih': 'gift_tesbih',
  'kemence': 'gift_kemence',
};

String giftSoundFor(String id) {
  const aliases = {
    'terlik': 'slipper',
    'domates': 'tomato',
    'yumurta': 'egg',
    'çay': 'tea',
    'türk kahvesi': 'coffee',
    'gül': 'rose',
    'kalp': 'heart',
    'yumruk': 'punch',
    'balık tokadı': 'fish',
    'lastik tavuk': 'rubber_chicken',
    'ejderha': 'dragon',
    'para yağmuru': 'money_rain',
    'havai fişek': 'fireworks',
    'spor araba': 'sports_car',
  };
  final key = aliases[id] ?? id;
  return giftSoundEffects[key] ?? 'gift_fun';
}

/// Büyük hediyelerin tam ekran gösterileri. Her hediyenin kendi koreografisi
/// vardır; hepsi tek bir AnimationController ile çizilir (hafif ve akıcı).
///
/// t: 0..1 ilerleme. Emoji yok: her şey [GiftArt] vektör çizimleriyle.
class GiftShowPainter extends CustomPainter {
  GiftShowPainter({required this.id, required this.t});
  final String id;
  final double t;

  void _emoji(Canvas c, String art, Offset center, double size, {double angle = 0, double alpha = 1, bool flipX = false}) {
    GiftArt.draw(c, art, center, size, angle: angle, opacity: alpha, flipX: flipX, t: t);
  }

  double _ease(double x) => Curves.easeInOutCubic.transform(x.clamp(0.0, 1.0));

  @override
  void paint(Canvas canvas, Size s) {
    final w = s.width, h = s.height;
    final rnd = math.Random(id.hashCode);
    switch (id) {
      case 'sports_car': {
        // Soldan sağa hızla geçer: hız çizgileri + egzoz dumanı.
        final x = -0.25 * w + _ease(t) * 1.5 * w;
        final y = h * .62;
        for (var i = 0; i < 9; i++) {
          final ly = y - 30 + i * 9.0;
          final len = 60 + rnd.nextDouble() * 120;
          canvas.drawLine(Offset(x - 90 - len, ly), Offset(x - 90, ly), Paint()..color = Colors.white.withValues(alpha: .35)..strokeWidth = 2);
        }
        for (var i = 0; i < 6; i++) {
          final age = i / 6;
          _emoji(canvas, 'smoke', Offset(x - 120 - i * 46, y + 18), 34 + i * 4, alpha: (1 - age) * .8, flipX: true);
        }
        _emoji(canvas, id, Offset(x, y + math.sin(t * 60) * 2), 130, flipX: true);
      }
      case 'rocket': {
        // Alttan fırlar, alev izi bırakır, tepede patlar.
        final up = _ease(t / .7);
        final p = Offset(w * .5 + math.sin(up * 6) * 16, h * 1.1 - up * h * 1.0);
        for (var i = 0; i < 14; i++) {
          final k = i / 14;
          canvas.drawCircle(p + Offset((rnd.nextDouble() - .5) * 20, 50 + k * 140), 16 * (1 - k), Paint()..color = Color.lerp(const Color(0xFFFFE08A), const Color(0xFFFF4D1A), k)!.withValues(alpha: (1 - k) * .85));
        }
        _emoji(canvas, id, p, 110, angle: -math.pi / 4);
        if (t > .7) _burst(canvas, Offset(w * .5, h * .12), (t - .7) / .3, 26, [const Color(0xFFFFD45A), const Color(0xFFFF5A7A), const Color(0xFF6CE5FF)]);
      }
      case 'dragon': {
        // Sinüs yolunda uçar, ağzından alev saçar.
        final x = w * 1.15 - _ease(t) * w * 1.35;
        final y = h * .38 + math.sin(t * math.pi * 3) * h * .08;
        for (var i = 0; i < 10; i++) {
          final k = i / 10;
          _emoji(canvas, 'fire', Offset(x - 110 - k * 160, y + 20 + math.sin(t * 30 + i) * 10), 46 * (1 - k * .5), alpha: 1 - k);
        }
        _emoji(canvas, id, Offset(x, y), 150, flipX: true);
      }
      case 'money_rain':
      case 'gold_rain': {
        // Ekranın her yerinden para yağar.
        final pool = id == 'gold_rain' ? const ['coin', 'coin', 'coin'] : const ['banknote', 'banknote', 'coin'];
        // Not: her parçanın rastgele değerleri döngü başında, koşulsuz
        // çekilir; yoksa kareden kareye sıra kayar ve paralar titrer.
        for (var i = 0; i < 52; i++) {
          final x0 = rnd.nextDouble() * w;
          final delay = rnd.nextDouble() * .45;
          final speed = .8 + rnd.nextDouble() * .5;
          final size = 28 + rnd.nextDouble() * 24;
          final spin = (rnd.nextDouble() - .5) * 2;
          final p = ((t - delay) * speed / .55).clamp(0.0, 1.15);
          if (p <= 0) continue;
          final y = -40 + Curves.easeIn.transform(p.clamp(0.0, 1.0)) * (h + 80);
          _emoji(canvas, pool[i % pool.length], Offset(x0 + math.sin(p * 7 + i) * 20, y), size, angle: math.sin(p * 5 + i) * .5 + spin * p);
        }
        _emoji(canvas, id, Offset(w / 2, h * .42), 120 * (.6 + .4 * _ease(t / .25)));
      }
      case 'fireworks':
      case 'confetti': {
        final colorsA = [const Color(0xFFFFD45A), const Color(0xFFFF5A7A), const Color(0xFF6CE5FF), const Color(0xFF8CFF7A), const Color(0xFFC08BFF)];
        if (id == 'confetti') {
          for (var i = 0; i < 90; i++) {
            final x0 = rnd.nextDouble() * w;
            final delay = rnd.nextDouble() * .35;
            final p = ((t - delay) / .65).clamp(0.0, 1.0);
            if (p <= 0) continue;
            final y = -20 + p * (h + 40);
            canvas.save();
            canvas.translate(x0 + math.sin(p * 10 + i) * 30, y);
            canvas.rotate(p * 12 + i);
            canvas.drawRect(const Rect.fromLTWH(-5, -3, 10, 6), Paint()..color = colorsA[i % colorsA.length]);
            canvas.restore();
          }
          _emoji(canvas, id, Offset(w / 2, h * .45), 120 * (.6 + .4 * _ease(t / .25)));
        } else {
          for (var b = 0; b < 5; b++) {
            final c = Offset(w * (.18 + .16 * b + (rnd.nextDouble() - .5) * .08), h * (.2 + rnd.nextDouble() * .3));
            final start = b * .14;
            final local = ((t - start) / .45).clamp(0.0, 1.0);
            if (local <= 0) continue;
            // Yükselen fişek izi, sonra patlama.
            if (local < .25) {
              final rise = local / .25;
              canvas.drawLine(Offset(c.dx, h), Offset(c.dx, h - (h - c.dy) * rise), Paint()..color = colorsA[b % colorsA.length].withValues(alpha: .8)..strokeWidth = 3);
              continue;
            }
            _burst(canvas, c, (local - .25) / .75, 34, [colorsA[b % colorsA.length], colorsA[(b + 2) % colorsA.length]]);
          }
        }
      }
      case 'crown':
      case 'trophy':
      case 'diamond_ring': {
        // Yukarıdan iner, döner ışık halesiyle parlar.
        final down = Curves.easeOutBack.transform((t / .35).clamp(0.0, 1.0));
        final c = Offset(w / 2, -80 + down * (h * .45 + 80));
        final rays = Paint()..color = const Color(0x33FFE08A);
        for (var i = 0; i < 14; i++) {
          final a = t * 2 + i * math.pi / 7;
          canvas.drawPath(
            Path()
              ..moveTo(c.dx, c.dy)
              ..lineTo(c.dx + math.cos(a - .07) * 420, c.dy + math.sin(a - .07) * 420)
              ..lineTo(c.dx + math.cos(a + .07) * 420, c.dy + math.sin(a + .07) * 420)
              ..close(),
            rays,
          );
        }
        for (var i = 0; i < 18; i++) {
          final a = i / 18 * math.pi * 2 + t * 3;
          final r = 110 + math.sin(t * 10 + i) * 14;
          _emoji(canvas, 'spark', c + Offset(math.cos(a) * r, math.sin(a) * r * .6), 22, alpha: .9);
        }
        _emoji(canvas, id, c, 140, angle: math.sin(t * 8) * .08);
      }
      case 'unicorn': {
        // Gökkuşağı izi bırakarak sıçrayarak geçer.
        final x = -0.2 * w + _ease(t) * 1.4 * w;
        final y = h * .55 - (math.sin(t * math.pi * 3).abs()) * h * .22;
        const rainbow = [Color(0xFFFF4D4D), Color(0xFFFFA64D), Color(0xFFFFE14D), Color(0xFF6CE57A), Color(0xFF4DB8FF), Color(0xFFA36CFF)];
        for (var k = 0; k < rainbow.length; k++) {
          final path = Path();
          for (var i = 0; i <= 30; i++) {
            final tt = (t - i * .012).clamp(0.0, 1.0);
            final px = -0.2 * w + _ease(tt) * 1.4 * w - 40;
            final py = h * .55 - (math.sin(tt * math.pi * 3).abs()) * h * .22 + 30 + k * 7.0;
            if (i == 0) {
              path.moveTo(px, py);
            } else {
              path.lineTo(px, py);
            }
          }
          canvas.drawPath(path, Paint()..color = rainbow[k].withValues(alpha: .85)..style = PaintingStyle.stroke..strokeWidth = 7..strokeCap = StrokeCap.round);
        }
        _emoji(canvas, id, Offset(x, y), 120, flipX: true);
      }
      case 'lightning': {
        // Ekran çakar, zikzak şimşek iner.
        final flash = (1 - ((t % .25) / .25)) * (t < .75 ? 1 : 0);
        canvas.drawRect(Offset.zero & s, Paint()..color = Colors.white.withValues(alpha: .35 * flash));
        final path = Path()..moveTo(w * .55, 0);
        var x = w * .55, y = 0.0;
        final r2 = math.Random((t * 8).floor());
        while (y < h * .7) {
          x += (r2.nextDouble() - .5) * 120;
          y += 40 + r2.nextDouble() * 50;
          path.lineTo(x, y);
        }
        canvas.drawPath(path, Paint()..color = const Color(0xFFFFF59A).withValues(alpha: flash)..style = PaintingStyle.stroke..strokeWidth = 6..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3));
        canvas.drawPath(path, Paint()..color = Colors.white.withValues(alpha: flash)..style = PaintingStyle.stroke..strokeWidth = 2);
        _emoji(canvas, id, Offset(w / 2, h * .45), 130 * (.6 + .4 * _ease(t / .2)));
      }
      case 'disco_ball': {
        const beams = [Color(0xFFFF5A7A), Color(0xFF6CE5FF), Color(0xFFFFD45A), Color(0xFF8CFF7A), Color(0xFFC08BFF)];
        final center = Offset(w * .5, h * .42);
        final extent = math.max(w, h).toDouble();
        for (var i = 0; i < beams.length; i++) {
          final angle = t * math.pi * 2 + i * math.pi * 2 / beams.length;
          final edge = center + Offset(math.cos(angle), math.sin(angle)) * extent;
          final path = Path()
            ..moveTo(center.dx, center.dy)
            ..lineTo(edge.dx - math.sin(angle) * 42, edge.dy + math.cos(angle) * 42)
            ..lineTo(edge.dx + math.sin(angle) * 42, edge.dy - math.cos(angle) * 42)
            ..close();
          canvas.drawPath(path, Paint()..color = beams[i].withValues(alpha: .09 + .05 * math.sin(t * math.pi * 4 + i)));
        }
        for (var i = 0; i < 8; i++) {
          final angle = t * math.pi * 2 + i * math.pi / 4;
          final pos = center + Offset(math.cos(angle) * (120 + 20 * math.sin(t * 8 + i)), math.sin(angle) * 95);
          _emoji(canvas, 'spark', pos, 20 + 8 * math.sin(t * 9 + i).abs(), alpha: .8);
        }
        _emoji(canvas, id, center, 170, angle: t * math.pi * .2);
      }
      case 'party_popper': {
        const colorsA = [Color(0xFFFFD45A), Color(0xFFFF5A7A), Color(0xFF6CE5FF), Color(0xFF8CFF7A), Color(0xFFC08BFF)];
        for (var i = 0; i < 72; i++) {
          final origin = i.isEven ? Offset(w * .18, h * .76) : Offset(w * .82, h * .76);
          final angle = (i.isEven ? -.78 : -2.35) + (rnd.nextDouble() - .5) * 1.15;
          final delay = (i % 12) / 30;
          final p = ((t - delay) / .86).clamp(0.0, 1.0);
          if (p <= 0) continue;
          final distance = p * (110 + (i % 6) * 20);
          final pos = origin + Offset(math.cos(angle) * distance, math.sin(angle) * distance + p * p * 90);
          canvas.save();
          canvas.translate(pos.dx, pos.dy);
          canvas.rotate(t * 8 + i);
          canvas.drawRect(const Rect.fromLTWH(-4, -2, 8, 4), Paint()..color = colorsA[i % colorsA.length].withValues(alpha: 1 - p * .3));
          canvas.restore();
        }
        _emoji(canvas, id, Offset(w * .18, h * .76), 92, angle: -.72);
        _emoji(canvas, id, Offset(w * .82, h * .76), 92, angle: -math.pi + .72, flipX: true);
      }
      case 'cake': {
        final bounce = Curves.easeOutBack.transform((t / .32).clamp(0.0, 1.0));
        final center = Offset(w * .5, h * .56 - math.sin(t * math.pi * 5) * 10 * (1 - t));
        for (var i = 0; i < 5; i++) {
          final x = center.dx + (i - 2) * 25.0;
          final candleTop = center.dy - 54 * bounce;
          canvas.drawLine(Offset(x, candleTop + 14), Offset(x, candleTop), Paint()..color = const Color(0xFFFFE08A)..strokeWidth = 5..strokeCap = StrokeCap.round);
          final flameSize = 5 + 3 * math.sin(t * math.pi * 8 + i).abs();
          canvas.drawCircle(Offset(x, candleTop - flameSize), flameSize, Paint()..color = const Color(0xFFFF9B3D).withValues(alpha: 1 - t * .45));
          canvas.drawCircle(Offset(x - 1, candleTop - flameSize - 1), flameSize * .42, Paint()..color = const Color(0xFFFFF1A8).withValues(alpha: 1 - t * .45));
        }
        _emoji(canvas, id, center, 170 * bounce, angle: math.sin(t * math.pi * 4) * .025);
        for (var i = 0; i < 8; i++) {
          final angle = i * math.pi / 4 + t * 2;
          final p = center + Offset(math.cos(angle) * (120 + 12 * math.sin(t * 8 + i)), math.sin(angle) * 62);
          _emoji(canvas, 'spark', p, 16, alpha: .8 * (1 - t * .35));
        }
      }
      default: {
        // Diğer büyük hediyeler: zıplayarak büyür, etrafında yıldızlar döner.
        final appear = Curves.elasticOut.transform((t / .4).clamp(0.0, 1.0));
        final c = Offset(w / 2, h * .45);
        for (var i = 0; i < 12; i++) {
          final a = i / 12 * math.pi * 2 + t * 4;
          _emoji(canvas, 'spark', c + Offset(math.cos(a) * 130, math.sin(a) * 90), 20);
        }
        _emoji(canvas, id, c, 130 * appear);
      }
    }
  }

  void _burst(Canvas canvas, Offset c, double p, int n, List<Color> colors) {
    final rnd = math.Random(c.dx.round() * 31 + c.dy.round());
    final fade = (1 - p).clamp(0.0, 1.0);
    for (var i = 0; i < n; i++) {
      final a = i / n * math.pi * 2 + rnd.nextDouble() * .2;
      final r = Curves.easeOut.transform(p) * (90 + rnd.nextDouble() * 60);
      final pos = c + Offset(math.cos(a) * r, math.sin(a) * r + p * p * 40);
      canvas.drawCircle(pos, 3.5 * fade + 1, Paint()..color = colors[i % colors.length].withValues(alpha: fade));
      canvas.drawLine(c + Offset(math.cos(a) * r * .7, math.sin(a) * r * .7), pos, Paint()..color = colors[i % colors.length].withValues(alpha: fade * .5)..strokeWidth = 1.5);
    }
  }

  @override
  bool shouldRepaint(covariant GiftShowPainter old) => old.t != t || old.id != id;
}

/// Hediye animasyonunu kendi zamanlayıcısıyla oynatan katman.
class GiftShow extends StatefulWidget {
  const GiftShow({super.key, required this.id, this.duration = const Duration(milliseconds: 2600), this.reduced = false});
  final String id;
  final Duration duration;
  final bool reduced;

  @override
  State<GiftShow> createState() => _GiftShowState();
}

class _GiftShowState extends State<GiftShow> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: widget.reduced ? const Duration(milliseconds: 1) : widget.duration)..forward();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, _) => CustomPaint(size: Size.infinite, painter: GiftShowPainter(id: widget.id, t: _c.value)),
        ),
      );
}
