import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Eğlence Köyü için kodla çizilmiş eşyalar: mama kabı, mama paketi, yem çuvalı,
/// yumurta, süt güğümü, tarla toprağı, ekinler (3 aşama), top, kalp, parıltı.
/// Hepsi parlak, yumuşak gölgeli "3D oyun" tarzında; hayvan görselleriyle uyumlu.

const _gold1 = Color(0xFFFFF1A8);
const _gold2 = Color(0xFFF2B630);
const _gold3 = Color(0xFFA8650E);

Paint _fill(Rect r, List<Color> colors, {Alignment begin = Alignment.topCenter, Alignment end = Alignment.bottomCenter, List<double>? stops}) =>
    Paint()..shader = LinearGradient(begin: begin, end: end, colors: colors, stops: stops).createShader(r);

Paint _radial(Rect r, List<Color> colors, {Alignment center = Alignment.center, double radius = .6, List<double>? stops}) =>
    Paint()..shader = RadialGradient(center: center, radius: radius, colors: colors, stops: stops).createShader(r);

void _shadow(Canvas c, Rect r, {double alpha = .28}) {
  c.drawOval(r, Paint()..shader = RadialGradient(colors: [Colors.black.withValues(alpha: alpha), Colors.black.withValues(alpha: 0)]).createShader(r));
}

void _gloss(Canvas c, Rect r, {double alpha = .55}) {
  c.drawOval(r, Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.white.withValues(alpha: alpha), Colors.white.withValues(alpha: 0)]).createShader(r));
}

/// Hazır çizim: tek CustomPaint, isimle seçilir.
class FunArt extends StatelessWidget {
  const FunArt(this.kind, {super.key, this.size = 48, this.stage = 1.0, this.wet = false});

  /// bowl_full, bowl_empty, pet_food, feed, egg, milk, soil, ball, heart, coin, chip,
  /// crop:wheat|corn|tomato|strawberry|sunflower
  final String kind;
  final double size;
  final double stage;
  final bool wet;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size,
        child: CustomPaint(painter: FunArtPainter(kind, stage: stage, wet: wet)),
      );
}

class FunArtPainter extends CustomPainter {
  FunArtPainter(this.kind, {this.stage = 1, this.wet = false});
  final String kind;
  final double stage;
  final bool wet;

  @override
  void paint(Canvas canvas, Size s) {
    final w = s.width, h = s.height;
    if (kind.startsWith('crop:')) {
      paintCrop(canvas, s, kind.substring(5), stage);
      return;
    }
    switch (kind) {
      case 'bowl_full':
        _bowl(canvas, w, h, true);
      case 'bowl_empty':
        _bowl(canvas, w, h, false);
      case 'pet_food':
        _foodBag(canvas, w, h);
      case 'feed':
        _sack(canvas, w, h);
      case 'egg':
        _eggs(canvas, w, h);
      case 'milk':
        _milk(canvas, w, h);
      case 'soil':
        paintSoil(canvas, Offset.zero & s, wet: wet);
      case 'ball':
        _ball(canvas, w, h);
      case 'watering_can':
        _wateringCan(canvas, w, h);
      case 'heart':
        paintHeart(canvas, Offset(w / 2, h / 2), w * .42, const Color(0xFFFF4D7A));
      case 'coin':
        _coin(canvas, w, h, false);
      case 'chip':
        _coin(canvas, w, h, true);
      default:
        break;
    }
  }

  // ───── Mama kabı ─────
  void _bowl(Canvas c, double w, double h, bool full) {
    _shadow(c, Rect.fromCenter(center: Offset(w * .5, h * .86), width: w * .9, height: h * .16));
    final body = Path()
      ..moveTo(w * .08, h * .48)
      ..quadraticBezierTo(w * .12, h * .86, w * .5, h * .86)
      ..quadraticBezierTo(w * .88, h * .86, w * .92, h * .48)
      ..close();
    final br = Rect.fromLTWH(0, h * .4, w, h * .5);
    c.drawPath(body, _fill(br, const [Color(0xFFFF6B5E), Color(0xFFD7262A), Color(0xFF8E1218)]));
    // pati deseni
    final pc = Offset(w * .5, h * .67);
    final pp = Paint()..color = Colors.white.withValues(alpha: .85);
    c.drawOval(Rect.fromCenter(center: pc, width: w * .12, height: h * .09), pp);
    for (final o in [const Offset(-.08, -.08), const Offset(-.025, -.12), const Offset(.03, -.12), const Offset(.085, -.08)]) {
      c.drawCircle(pc + Offset(o.dx * w, o.dy * h), w * .022, pp);
    }
    // ağız
    final rim = Rect.fromCenter(center: Offset(w * .5, h * .48), width: w * .86, height: h * .2);
    c.drawOval(rim, _fill(rim, const [Color(0xFFFF8F84), Color(0xFFC21E24)]));
    final inner = rim.deflate(w * .045);
    c.drawOval(inner, _fill(inner, const [Color(0xFF6E0F14), Color(0xFFA8191F)]));
    if (full) {
      final rnd = math.Random(3);
      final mound = Rect.fromCenter(center: Offset(w * .5, h * .44), width: w * .7, height: h * .2);
      c.drawOval(mound, _radial(mound, const [Color(0xFFC98A4B), Color(0xFF8A5126)], center: const Alignment(-.2, -.4)));
      for (var i = 0; i < 26; i++) {
        final a = rnd.nextDouble() * math.pi * 2, r = math.sqrt(rnd.nextDouble());
        final p = Offset(w * .5 + math.cos(a) * r * w * .3, h * .43 + math.sin(a) * r * h * .075 - (1 - r) * h * .05);
        final kr = Rect.fromCenter(center: p, width: w * .085, height: w * .065);
        c.drawOval(kr, _radial(kr, const [Color(0xFFE5A867), Color(0xFF7A431C)], center: const Alignment(-.4, -.5)));
      }
    }
    _gloss(c, Rect.fromLTWH(w * .16, h * .52, w * .26, h * .12), alpha: .35);
  }

  // ───── Mama paketi ─────
  void _foodBag(Canvas c, double w, double h) {
    _shadow(c, Rect.fromCenter(center: Offset(w * .5, h * .92), width: w * .8, height: h * .12));
    final bag = Path()
      ..moveTo(w * .2, h * .18)
      ..lineTo(w * .8, h * .18)
      ..quadraticBezierTo(w * .9, h * .55, w * .84, h * .9)
      ..lineTo(w * .16, h * .9)
      ..quadraticBezierTo(w * .1, h * .55, w * .2, h * .18)
      ..close();
    final r = Rect.fromLTWH(0, h * .15, w, h * .78);
    c.drawPath(bag, _fill(r, const [Color(0xFF2FBF7A), Color(0xFF137A4A), Color(0xFF0B4D2E)], begin: Alignment.topLeft, end: Alignment.bottomRight));
    c.drawPath(bag, Paint()..style = PaintingStyle.stroke..strokeWidth = w * .035..shader = _fill(r, const [_gold1, _gold2, _gold3]).shader);
    // kıvrık üst
    final top = RRect.fromRectAndRadius(Rect.fromLTWH(w * .17, h * .08, w * .66, h * .14), Radius.circular(w * .05));
    c.drawRRect(top, _fill(top.outerRect, const [_gold1, _gold2, _gold3]));
    for (var i = 0; i < 6; i++) {
      c.drawLine(Offset(w * (.22 + i * .11), h * .1), Offset(w * (.22 + i * .11), h * .2), Paint()..color = _gold3.withValues(alpha: .5)..strokeWidth = 1);
    }
    // altın pati
    final pc = Offset(w * .5, h * .6);
    final gp = _fill(Rect.fromCenter(center: pc, width: w * .4, height: h * .3), const [_gold1, _gold2, _gold3]);
    c.drawOval(Rect.fromCenter(center: pc + Offset(0, h * .05), width: w * .24, height: h * .17), gp);
    for (final o in [const Offset(-.15, -.06), const Offset(-.055, -.13), const Offset(.055, -.13), const Offset(.15, -.06)]) {
      c.drawOval(Rect.fromCenter(center: pc + Offset(o.dx * w, o.dy * h), width: w * .085, height: h * .1), gp);
    }
    _gloss(c, Rect.fromLTWH(w * .22, h * .24, w * .2, h * .5), alpha: .3);
  }

  // ───── Yem çuvalı ─────
  void _sack(Canvas c, double w, double h) {
    _shadow(c, Rect.fromCenter(center: Offset(w * .5, h * .92), width: w * .86, height: h * .12));
    final sack = Path()
      ..moveTo(w * .3, h * .2)
      ..quadraticBezierTo(w * .06, h * .45, w * .12, h * .82)
      ..quadraticBezierTo(w * .5, h * .98, w * .88, h * .82)
      ..quadraticBezierTo(w * .94, h * .45, w * .7, h * .2)
      ..close();
    final r = Rect.fromLTWH(0, h * .15, w, h * .8);
    c.drawPath(sack, _fill(r, const [Color(0xFFE3C08A), Color(0xFFB68650), Color(0xFF7D5528)], begin: Alignment.topLeft, end: Alignment.bottomRight));
    // çuval dokusu
    final tex = Paint()..color = const Color(0x225A3A16)..strokeWidth = 1;
    for (var i = 0; i < 9; i++) {
      final y = h * (.3 + i * .065);
      c.drawLine(Offset(w * .14, y), Offset(w * .86, y), tex);
    }
    // ağız + ip
    final neck = Path()
      ..moveTo(w * .3, h * .2)
      ..quadraticBezierTo(w * .5, h * .26, w * .7, h * .2)
      ..lineTo(w * .62, h * .08)
      ..quadraticBezierTo(w * .5, h * .04, w * .38, h * .08)
      ..close();
    c.drawPath(neck, _fill(Rect.fromLTWH(0, 0, w, h * .3), const [Color(0xFFEFD3A5), Color(0xFFB68650)]));
    c.drawLine(Offset(w * .32, h * .2), Offset(w * .68, h * .2), Paint()..color = const Color(0xFF8A2B1C)..strokeWidth = w * .045..strokeCap = StrokeCap.round);
    // taşan taneler
    final rnd = math.Random(5);
    for (var i = 0; i < 9; i++) {
      final p = Offset(w * (.4 + rnd.nextDouble() * .2), h * (.03 + rnd.nextDouble() * .06));
      c.drawOval(Rect.fromCenter(center: p, width: w * .05, height: w * .035), Paint()..color = const Color(0xFFF2C14E));
    }
    // altın başak
    _wheatHead(c, Offset(w * .5, h * .74), w * .36, const Color(0xFFF2B630), angle: -.1);
    _gloss(c, Rect.fromLTWH(w * .2, h * .3, w * .22, h * .4), alpha: .22);
  }

  // ───── Yumurtalar ─────
  void _eggs(Canvas c, double w, double h) {
    _shadow(c, Rect.fromCenter(center: Offset(w * .5, h * .9), width: w * .86, height: h * .12));
    void egg(Offset ctr, double ew, Color a, Color b) {
      final r = Rect.fromCenter(center: ctr, width: ew, height: ew * 1.28);
      c.drawOval(r, _radial(r, [Colors.white, a, b], center: const Alignment(-.35, -.45), radius: .9, stops: const [0, .45, 1]));
    }
    egg(Offset(w * .33, h * .6), w * .38, const Color(0xFFF5E6D3), const Color(0xFFC9A985));
    egg(Offset(w * .66, h * .6), w * .38, const Color(0xFFE9B98A), const Color(0xFFA56A3A));
    egg(Offset(w * .5, h * .5), w * .42, const Color(0xFFFFF7EC), const Color(0xFFD8C2A5));
  }

  // ───── Süt güğümü ─────
  void _milk(Canvas c, double w, double h) {
    _shadow(c, Rect.fromCenter(center: Offset(w * .5, h * .93), width: w * .7, height: h * .1));
    final body = Path()
      ..moveTo(w * .36, h * .24)
      ..lineTo(w * .64, h * .24)
      ..quadraticBezierTo(w * .66, h * .36, w * .78, h * .44)
      ..lineTo(w * .8, h * .88)
      ..quadraticBezierTo(w * .5, h * .95, w * .2, h * .88)
      ..lineTo(w * .22, h * .44)
      ..quadraticBezierTo(w * .34, h * .36, w * .36, h * .24)
      ..close();
    final r = Rect.fromLTWH(w * .2, h * .2, w * .6, h * .75);
    c.drawPath(body, _fill(r, const [Color(0xFF8C97A3), Color(0xFFF2F6FA), Color(0xFFB4BEC8), Color(0xFF736D84)], begin: Alignment.centerLeft, end: Alignment.centerRight, stops: const [0, .35, .7, 1]));
    for (final y in [.52, .78]) {
      c.drawLine(Offset(w * .215, h * y), Offset(w * .785, h * y), Paint()..color = const Color(0xFF6B657D)..strokeWidth = w * .03);
    }
    // kapak + taşan süt
    final lid = Rect.fromCenter(center: Offset(w * .5, h * .22), width: w * .34, height: h * .08);
    c.drawOval(lid, _fill(lid, const [Color(0xFFE8EEF4), Color(0xFF827C95)]));
    c.drawOval(Rect.fromCenter(center: Offset(w * .5, h * .2), width: w * .24, height: h * .05), Paint()..color = Colors.white);
    final drip = Path()
      ..moveTo(w * .4, h * .22)
      ..quadraticBezierTo(w * .36, h * .3, w * .38, h * .36)
      ..quadraticBezierTo(w * .41, h * .38, w * .43, h * .3)
      ..close();
    c.drawPath(drip, Paint()..color = Colors.white);
    // kulplar
    final hp = Paint()..style = PaintingStyle.stroke..strokeWidth = w * .045..color = const Color(0xFF827C95)..strokeCap = StrokeCap.round;
    c.drawArc(Rect.fromCenter(center: Offset(w * .2, h * .58), width: w * .18, height: h * .2), math.pi * .5, math.pi, false, hp);
    c.drawArc(Rect.fromCenter(center: Offset(w * .8, h * .58), width: w * .18, height: h * .2), -math.pi * .5, math.pi, false, hp);
  }

  /// Yeşil emaye sulama kabı: gövde, sap, uzun emzik ve delikli süzgeç başlığı.
  void _wateringCan(Canvas c, double w, double h) {
    final body = Rect.fromLTWH(w * .18, h * .34, w * .46, h * .46);
    _shadow(c, Rect.fromLTWH(w * .14, h * .78, w * .56, h * .1));
    // emzik (sağa uzanan boru)
    final spout = Path()
      ..moveTo(w * .58, h * .62)
      ..lineTo(w * .84, h * .30)
      ..lineTo(w * .89, h * .35)
      ..lineTo(w * .62, h * .70)
      ..close();
    c.drawPath(spout, _fill(Rect.fromLTWH(w * .58, h * .3, w * .31, h * .4), const [Color(0xFF7FD08A), Color(0xFF2E8B4A)]));
    // süzgeç başlığı
    c.save();
    c.translate(w * .885, h * .315);
    c.rotate(-.75);
    final rose = RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: w * .14, height: h * .10), Radius.circular(w * .03));
    c.drawRRect(rose, _fill(rose.outerRect, const [_gold1, _gold2, _gold3], begin: Alignment.centerLeft, end: Alignment.centerRight));
    final hole = Paint()..color = const Color(0xFF5A3A08);
    for (var i = -1; i <= 1; i++) {
      c.drawCircle(Offset(w * .05, i * h * .025), w * .008, hole);
    }
    c.restore();
    // sap (arkada halka)
    final handle = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * .06
      ..strokeCap = StrokeCap.round
      ..shader = const LinearGradient(colors: [Color(0xFF6CC47A), Color(0xFF2A7A40)]).createShader(Rect.fromLTWH(0, 0, w, h));
    c.drawArc(Rect.fromLTWH(w * .06, h * .22, w * .36, h * .5), math.pi * .55, math.pi * 1.25, false, handle);
    // gövde
    final rr = RRect.fromRectAndCorners(body, topLeft: Radius.circular(w * .06), topRight: Radius.circular(w * .06), bottomLeft: Radius.circular(w * .1), bottomRight: Radius.circular(w * .1));
    c.drawRRect(rr, _fill(body, const [Color(0xFF8BE09A), Color(0xFF3FA65C), Color(0xFF23733C)], stops: const [0, .55, 1]));
    // altın bantlar
    final band = _fill(body, const [_gold1, _gold2, _gold3], begin: Alignment.centerLeft, end: Alignment.centerRight);
    c.drawRect(Rect.fromLTWH(body.left, body.top + h * .05, body.width, h * .035), band);
    c.drawRect(Rect.fromLTWH(body.left, body.bottom - h * .08, body.width, h * .035), band);
    // üst ağız
    c.drawOval(Rect.fromLTWH(body.left + w * .04, body.top - h * .035, body.width - w * .08, h * .07), _fill(body, const [Color(0xFF2A6A3A), Color(0xFF184A28)]));
    _gloss(c, Rect.fromLTWH(body.left + w * .05, body.top + h * .1, w * .12, h * .26), alpha: .45);
  }

  void _ball(Canvas c, double w, double h) {
    final r = Rect.fromCenter(center: Offset(w / 2, h / 2), width: w * .9, height: h * .9);
    c.drawOval(r, _radial(r, const [Color(0xFFFFE2EA), Color(0xFFFF4D7A), Color(0xFFB0163F)], center: const Alignment(-.35, -.4), radius: .85, stops: const [0, .45, 1]));
    final band = Paint()..style = PaintingStyle.stroke..strokeWidth = w * .07..color = const Color(0xFFFFD45A);
    c.drawArc(r.deflate(w * .02), -.3, math.pi * .9, false, band);
    c.drawArc(r.deflate(w * .02), math.pi * .7, math.pi * .9, false, band);
  }

  void _coin(Canvas c, double w, double h, bool chip) {
    final r = Rect.fromCenter(center: Offset(w / 2, h / 2), width: w * .9, height: h * .9);
    if (chip) {
      c.drawOval(r, _radial(r, const [Color(0xFFE9DCFF), Color(0xFF8E5CF7), Color(0xFF4A2496)], center: const Alignment(-.3, -.4), radius: .9, stops: const [0, .5, 1]));
      final dash = Paint()..color = Colors.white..strokeWidth = w * .09;
      for (var i = 0; i < 6; i++) {
        final a = i * math.pi / 3;
        c.drawLine(Offset(w / 2 + math.cos(a) * w * .33, h / 2 + math.sin(a) * h * .33), Offset(w / 2 + math.cos(a) * w * .44, h / 2 + math.sin(a) * h * .44), dash);
      }
      c.drawCircle(Offset(w / 2, h / 2), w * .22, Paint()..color = const Color(0xFF6A3BD0));
    } else {
      c.drawOval(r, _radial(r, const [_gold1, _gold2, _gold3], center: const Alignment(-.3, -.4), radius: .9, stops: const [0, .55, 1]));
      c.drawOval(r.deflate(w * .12), Paint()..style = PaintingStyle.stroke..strokeWidth = w * .05..color = _gold3.withValues(alpha: .6));
    }
  }

  @override
  bool shouldRepaint(covariant FunArtPainter old) => old.kind != kind || old.stage != stage || old.wet != wet;
}

void _wheatHead(Canvas c, Offset base, double len, Color color, {double angle = 0}) {
  c.save();
  c.translate(base.dx, base.dy);
  c.rotate(angle);
  final stem = Paint()..color = Color.lerp(color, const Color(0xFF8A6A1E), .4)!..strokeWidth = len * .06..strokeCap = StrokeCap.round;
  c.drawLine(Offset.zero, Offset(0, -len), stem);
  for (var i = 0; i < 6; i++) {
    final y = -len * (.45 + i * .1);
    for (final side in [-1.0, 1.0]) {
      final r = Rect.fromCenter(center: Offset(side * len * .09, y), width: len * .14, height: len * .22);
      c.save();
      c.translate(r.center.dx, r.center.dy);
      c.rotate(side * .45);
      final rr = Rect.fromCenter(center: Offset.zero, width: r.width, height: r.height);
      c.drawOval(rr, _radial(rr, [Colors.white.withValues(alpha: .9), color, Color.lerp(color, Colors.brown, .45)!], center: const Alignment(-.3, -.4), radius: .9, stops: const [0, .4, 1]));
      c.restore();
    }
  }
  c.drawOval(Rect.fromCenter(center: Offset(0, -len * 1.02), width: len * .12, height: len * .2), Paint()..color = color);
  c.restore();
}

/// Sürülmüş tarla toprağı (sulanınca koyulaşır, üstünde ıslak parlaklık).
void paintSoil(Canvas c, Rect r, {bool wet = false}) {
  final rr = RRect.fromRectAndRadius(r.deflate(r.width * .03), Radius.circular(r.shortestSide * .16));
  c.drawRRect(rr.shift(Offset(0, r.height * .03)), Paint()..color = const Color(0x55000000));
  c.drawRRect(rr, _fill(r, wet ? const [Color(0xFF5A3A22), Color(0xFF3B2413), Color(0xFF2A190C)] : const [Color(0xFF9A6A3E), Color(0xFF7A4E2A), Color(0xFF5C3819)]));
  c.save();
  c.clipRRect(rr);
  final furrow = Paint()
    ..color = wet ? const Color(0x55120A04) : const Color(0x553A2210)
    ..strokeWidth = r.height * .045
    ..strokeCap = StrokeCap.round;
  final light = Paint()
    ..color = wet ? const Color(0x2290C8FF) : const Color(0x33E8B884)
    ..strokeWidth = r.height * .025
    ..strokeCap = StrokeCap.round;
  for (var i = 1; i < 6; i++) {
    final y = r.top + r.height * i / 6;
    c.drawLine(Offset(r.left + r.width * .08, y), Offset(r.right - r.width * .08, y), furrow);
    c.drawLine(Offset(r.left + r.width * .1, y - r.height * .04), Offset(r.right - r.width * .1, y - r.height * .04), light);
  }
  if (wet) {
    c.drawOval(Rect.fromLTWH(r.left + r.width * .12, r.top + r.height * .1, r.width * .4, r.height * .18), Paint()..color = const Color(0x3390D4FF));
  }
  c.restore();
  c.drawRRect(rr, Paint()..style = PaintingStyle.stroke..strokeWidth = r.shortestSide * .03..color = wet ? const Color(0xFF2A190C) : const Color(0xFF5C3819));
}

/// Ekin: stage 0..1 (0-.34 filiz, .34-.8 büyüyor, .8+ olgun). Alt orta tabana çizilir.
void paintCrop(Canvas c, Size s, String crop, double stage) {
  final w = s.width, h = s.height;
  final base = Offset(w / 2, h * .92);
  final st = stage.clamp(0.0, 1.0);
  final leaf = Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: const [Color(0xFF8BE36A), Color(0xFF2E9B3E)]).createShader(Offset.zero & s);
  void leafAt(Offset at, double len, double ang) {
    c.save();
    c.translate(at.dx, at.dy);
    c.rotate(ang);
    final p = Path()
      ..moveTo(0, 0)
      ..quadraticBezierTo(len * .35, -len * .5, 0, -len)
      ..quadraticBezierTo(-len * .35, -len * .5, 0, 0)
      ..close();
    c.drawPath(p, leaf);
    c.drawLine(Offset.zero, Offset(0, -len * .9), Paint()..color = const Color(0x55FFFFFF)..strokeWidth = len * .03);
    c.restore();
  }

  if (st < .34) {
    // filiz: iki küçük yaprak
    final k = .55 + st * 1.3;
    leafAt(base, h * .28 * k, -.6);
    leafAt(base, h * .3 * k, .55);
    c.drawLine(base, base - Offset(0, h * .18 * k), Paint()..color = const Color(0xFF3FAE48)..strokeWidth = w * .035);
    return;
  }
  final ripe = st >= .8;
  final grow = ripe ? 1.0 : .55 + (st - .34) * .9;
  switch (crop) {
    case 'wheat':
      final wheatCol = ripe ? const Color(0xFFF2C14E) : const Color(0xFF9BD45E);
      for (final dx in [-.2, -.07, .07, .2]) {
        _wheatHead(c, base + Offset(w * dx, 0), h * .72 * grow, wheatCol, angle: dx * .6);
      }
    case 'corn':
      for (final a in [-.5, .45, -.2, .25]) {
        leafAt(base, h * .62 * grow, a);
      }
      c.drawLine(base, base - Offset(0, h * .78 * grow), Paint()..color = const Color(0xFF3E9B3A)..strokeWidth = w * .06..strokeCap = StrokeCap.round);
      for (final side in [-1.0, 1.0]) {
        final cob = Rect.fromCenter(center: base + Offset(side * w * .12, -h * .5 * grow), width: w * .16, height: h * .34 * grow);
        c.save();
        c.translate(cob.center.dx, cob.center.dy);
        c.rotate(side * .35);
        final cr = Rect.fromCenter(center: Offset.zero, width: cob.width, height: cob.height);
        c.drawOval(cr, _radial(cr, ripe ? const [Color(0xFFFFF3B0), Color(0xFFF7C531), Color(0xFFC98A0E)] : const [Color(0xFFD8F0A8), Color(0xFF9CCB5A), Color(0xFF5E8F2A)], center: const Alignment(-.3, -.4), radius: .9, stops: const [0, .5, 1]));
        // kılıf yaprak
        c.drawPath(
          Path()
            ..moveTo(-cr.width * .55, cr.height * .5)
            ..quadraticBezierTo(-cr.width * .7, 0, -cr.width * .1, -cr.height * .3)
            ..quadraticBezierTo(-cr.width * .2, cr.height * .2, -cr.width * .55, cr.height * .5),
          Paint()..color = const Color(0xFF4FAE45),
        );
        c.restore();
      }
    case 'tomato':
      for (final a in [-.7, .7, -.25, .3]) {
        leafAt(base, h * .45 * grow, a);
      }
      final tomatoCol = ripe ? const [Color(0xFFFFB0A0), Color(0xFFE8322A), Color(0xFF8E1010)] : const [Color(0xFFE6F5B8), Color(0xFF9BD45E), Color(0xFF4F8A22)];
      for (final o in [const Offset(-.16, -.42), const Offset(.15, -.5), const Offset(0, -.66)]) {
        final r = Rect.fromCenter(center: base + Offset(w * o.dx, h * o.dy * grow), width: w * .26 * grow, height: w * .24 * grow);
        c.drawOval(r, _radial(r, tomatoCol, center: const Alignment(-.35, -.45), radius: .9, stops: const [0, .5, 1]));
        c.drawCircle(r.topCenter + Offset(0, r.height * .06), w * .03, Paint()..color = const Color(0xFF2E7D32));
      }
    case 'strawberry':
      for (final a in [-.9, .9, -.4, .4, 0.0]) {
        leafAt(base, h * .36 * grow, a);
      }
      for (final o in [const Offset(-.2, -.22), const Offset(.18, -.26), const Offset(0, -.38)]) {
        final ctr = base + Offset(w * o.dx, h * o.dy * grow);
        final bw = w * .2 * grow;
        final berry = Path()
          ..moveTo(ctr.dx - bw / 2, ctr.dy - bw * .3)
          ..quadraticBezierTo(ctr.dx, ctr.dy - bw * .6, ctr.dx + bw / 2, ctr.dy - bw * .3)
          ..quadraticBezierTo(ctr.dx + bw * .4, ctr.dy + bw * .45, ctr.dx, ctr.dy + bw * .7)
          ..quadraticBezierTo(ctr.dx - bw * .4, ctr.dy + bw * .45, ctr.dx - bw / 2, ctr.dy - bw * .3)
          ..close();
        final br = Rect.fromCenter(center: ctr, width: bw, height: bw * 1.3);
        c.drawPath(berry, _radial(br, ripe ? const [Color(0xFFFFC2C8), Color(0xFFE5263D), Color(0xFF8E0F22)] : const [Color(0xFFF4FFE0), Color(0xFFC8E890), Color(0xFF8DB85A)], center: const Alignment(-.3, -.4), radius: .9, stops: const [0, .5, 1]));
        final seed = Paint()..color = ripe ? const Color(0xFFFFE07A) : Colors.white70;
        for (final so in [const Offset(-.15, 0), const Offset(.15, 0), const Offset(0, .25), const Offset(-.08, .45), const Offset(.08, .45)]) {
          c.drawOval(Rect.fromCenter(center: ctr + Offset(so.dx * bw, so.dy * bw), width: bw * .06, height: bw * .09), seed);
        }
        c.drawCircle(Offset(ctr.dx, ctr.dy - bw * .42), bw * .14, Paint()..color = const Color(0xFF2E9B3E));
      }
    case 'sunflower':
      c.drawLine(base, base - Offset(0, h * .7 * grow), Paint()..color = const Color(0xFF3E9B3A)..strokeWidth = w * .06..strokeCap = StrokeCap.round);
      leafAt(base - Offset(0, h * .25 * grow), h * .3 * grow, -1.0);
      leafAt(base - Offset(0, h * .35 * grow), h * .3 * grow, 1.0);
      final head = base - Offset(0, h * .72 * grow);
      final pr = w * (ripe ? .3 : .2) * grow;
      final petal = Paint()..shader = RadialGradient(colors: ripe ? const [Color(0xFFFFF07A), Color(0xFFF7B500)] : const [Color(0xFFE8F5A8), Color(0xFFB8D86A)]).createShader(Rect.fromCircle(center: head, radius: pr * 1.6));
      for (var i = 0; i < 14; i++) {
        final a = i * math.pi * 2 / 14;
        c.save();
        c.translate(head.dx, head.dy);
        c.rotate(a);
        c.drawOval(Rect.fromCenter(center: Offset(0, -pr * .95), width: pr * .42, height: pr * .9), petal);
        c.restore();
      }
      c.drawCircle(head, pr * .55, Paint()..shader = RadialGradient(colors: const [Color(0xFF8A5126), Color(0xFF3B1F0C)]).createShader(Rect.fromCircle(center: head, radius: pr * .55)));
    default:
      leafAt(base, h * .5 * grow, -.4);
      leafAt(base, h * .5 * grow, .4);
  }
}

void paintHeart(Canvas c, Offset ctr, double r, Color color, {double alpha = 1}) {
  final p = Path()
    ..moveTo(ctr.dx, ctr.dy + r * .9)
    ..cubicTo(ctr.dx - r * 1.6, ctr.dy - r * .2, ctr.dx - r * .7, ctr.dy - r * 1.3, ctr.dx, ctr.dy - r * .45)
    ..cubicTo(ctr.dx + r * .7, ctr.dy - r * 1.3, ctr.dx + r * 1.6, ctr.dy - r * .2, ctr.dx, ctr.dy + r * .9)
    ..close();
  final rect = Rect.fromCircle(center: ctr, radius: r * 1.3);
  c.drawPath(p, Paint()..shader = RadialGradient(center: const Alignment(-.35, -.45), colors: [Color.lerp(color, Colors.white, .55)!.withValues(alpha: alpha), color.withValues(alpha: alpha), Color.lerp(color, Colors.black, .35)!.withValues(alpha: alpha)], stops: const [0, .5, 1]).createShader(rect));
}

void paintSparkle(Canvas c, Offset ctr, double r, Color color, {double alpha = 1}) {
  final p = Path()
    ..moveTo(ctr.dx, ctr.dy - r)
    ..quadraticBezierTo(ctr.dx + r * .14, ctr.dy - r * .14, ctr.dx + r, ctr.dy)
    ..quadraticBezierTo(ctr.dx + r * .14, ctr.dy + r * .14, ctr.dx, ctr.dy + r)
    ..quadraticBezierTo(ctr.dx - r * .14, ctr.dy + r * .14, ctr.dx - r, ctr.dy)
    ..quadraticBezierTo(ctr.dx - r * .14, ctr.dy - r * .14, ctr.dx, ctr.dy - r)
    ..close();
  c.drawPath(p, Paint()..color = color.withValues(alpha: alpha));
  c.drawCircle(ctr, r * .2, Paint()..color = Colors.white.withValues(alpha: alpha));
}

/// Evcil dost odası: sıcak duvar, pencere (gündüz/gece), ahşap zemin, halı.
class PetRoomPainter extends CustomPainter {
  PetRoomPainter({required this.night});
  final bool night;

  @override
  void paint(Canvas c, Size s) {
    final w = s.width, h = s.height;
    final floorY = h * .66;
    c.drawRect(Rect.fromLTWH(0, 0, w, floorY), _fill(Rect.fromLTWH(0, 0, w, floorY), night ? const [Color(0xFF2B2440), Color(0xFF3A2E4A)] : const [Color(0xFFF7E2C2), Color(0xFFEBC99A)]));
    // duvar kağıdı deseni
    final dot = Paint()..color = night ? const Color(0x18FFFFFF) : const Color(0x22B07A3A);
    for (var y = h * .06; y < floorY - 10; y += h * .09) {
      for (var x = (y ~/ 10).isEven ? w * .03 : w * .07; x < w; x += w * .08) {
        paintHeart(c, Offset(x, y), h * .012, dot.color);
      }
    }
    // pencere
    final win = RRect.fromRectAndRadius(Rect.fromLTWH(w * .62, h * .08, w * .28, h * .34), Radius.circular(h * .03));
    c.drawRRect(win.inflate(h * .018), Paint()..color = night ? const Color(0xFF5A4636) : const Color(0xFFFFFFFF));
    c.drawRRect(win, _fill(win.outerRect, night ? const [Color(0xFF180B3B), Color(0xFF36226E)] : const [Color(0xFF7FC8FF), Color(0xFFCDEBFF)]));
    if (night) {
      c.drawCircle(Offset(win.left + win.width * .72, win.top + win.height * .3), h * .05, Paint()..color = const Color(0xFFFFF4C2));
      c.drawCircle(Offset(win.left + win.width * .78, win.top + win.height * .26), h * .045, Paint()..color = const Color(0xFF22134D));
      final st = Paint()..color = Colors.white70;
      for (final o in [const Offset(.2, .25), const Offset(.4, .6), const Offset(.15, .75), const Offset(.55, .3)]) {
        c.drawCircle(Offset(win.left + win.width * o.dx, win.top + win.height * o.dy), 1.4, st);
      }
    } else {
      c.drawCircle(Offset(win.left + win.width * .76, win.top + win.height * .3), h * .055, Paint()..color = const Color(0xFFFFE27A));
      final cloud = Paint()..color = Colors.white.withValues(alpha: .9);
      c.drawOval(Rect.fromLTWH(win.left + win.width * .1, win.top + win.height * .5, win.width * .34, win.height * .16), cloud);
      c.drawOval(Rect.fromLTWH(win.left + win.width * .2, win.top + win.height * .42, win.width * .22, win.height * .16), cloud);
    }
    final bar = Paint()..color = night ? const Color(0xFF5A4636) : Colors.white..strokeWidth = h * .014;
    c.drawLine(Offset(win.center.dx, win.top), Offset(win.center.dx, win.bottom), bar);
    c.drawLine(Offset(win.left, win.center.dy), Offset(win.right, win.center.dy), bar);
    // perde
    final curtain = Paint()..shader = _fill(win.outerRect, night ? const [Color(0xFF7A2A3A), Color(0xFF4A1622)] : const [Color(0xFFE85A5A), Color(0xFFB02A36)], begin: Alignment.centerLeft, end: Alignment.centerRight).shader;
    c.drawPath(Path()..moveTo(win.left - h * .03, win.top - h * .03)..lineTo(win.left + win.width * .2, win.top - h * .03)..quadraticBezierTo(win.left + win.width * .05, win.center.dy, win.left + win.width * .14, win.bottom + h * .03)..lineTo(win.left - h * .03, win.bottom + h * .03)..close(), curtain);
    c.drawPath(Path()..moveTo(win.right + h * .03, win.top - h * .03)..lineTo(win.right - win.width * .2, win.top - h * .03)..quadraticBezierTo(win.right - win.width * .05, win.center.dy, win.right - win.width * .14, win.bottom + h * .03)..lineTo(win.right + h * .03, win.bottom + h * .03)..close(), curtain);
    // süpürgelik + zemin
    c.drawRect(Rect.fromLTWH(0, floorY - h * .025, w, h * .03), Paint()..color = night ? const Color(0xFF3A2A22) : const Color(0xFFFFF6E8));
    final fr = Rect.fromLTWH(0, floorY, w, h - floorY);
    c.drawRect(fr, _fill(fr, night ? const [Color(0xFF5A3A26), Color(0xFF3A2416)] : const [Color(0xFFC88A52), Color(0xFF8E5A2E)]));
    final plank = Paint()..color = const Color(0x22000000)..strokeWidth = 1.2;
    for (var i = 1; i < 5; i++) {
      final y = floorY + (h - floorY) * i / 5;
      c.drawLine(Offset(0, y), Offset(w, y), plank);
    }
    // halı
    final rug = Rect.fromCenter(center: Offset(w * .4, h * .86), width: w * .62, height: h * .2);
    c.drawOval(rug, _radial(rug, night ? const [Color(0xFF6A4A8A), Color(0xFF3E2A5A)] : const [Color(0xFF6FD3A0), Color(0xFF2E8A62)], radius: .7));
    c.drawOval(rug.deflate(h * .02), Paint()..style = PaintingStyle.stroke..strokeWidth = h * .008..color = Colors.white.withValues(alpha: .35));
    if (night) c.drawRect(Offset.zero & s, Paint()..color = const Color(0x22050014));
  }

  @override
  bool shouldRepaint(covariant PetRoomPainter old) => old.night != night;
}
