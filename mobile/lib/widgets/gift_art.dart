import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Hediyelerin vektör çizimleri. Hiçbir yerde emoji kullanılmaz: menüde,
/// uçarken, çarpınca, tam ekran gösteride ve profildeki izde aynı çizim.
///
/// Çizimler 100×100'lük bir kutuda (−50..50) tasarlanmıştır; [GiftArt.draw]
/// istenen boyuta ölçekler.
abstract final class GiftArt {
  static const ids = <String>{
    'slipper', 'tomato', 'egg', 'pie', 'water', 'fish', 'rubber_chicken', 'punch', 'clown', 'bomb', 'plunger', 'censored_banana',
    'tea', 'coffee', 'simit', 'lokum', 'doner', 'ayran', 'rose', 'heart', 'kiss', 'nazar', 'balloon', 'ghost', 'fire', 'applause',
    'crown', 'trophy', 'diamond_ring', 'money_rain', 'gold_rain', 'confetti', 'fireworks', 'cake', 'rocket', 'sports_car', 'unicorn',
    'lightning', 'dragon',
    'rolling_pin', 'pan', 'watermelon', 'cabbage', 'snowball', 'pillow', 'rubber_duck', 'smelly_sock', 'onion', 'mud', 'disco_ball', 'party_popper',
    'davul', 'zurna', 'duduk', 'kemence', 'tesbih', 'fener', 'maytap', 'halay',
  };

  /// [id] çizimini [center] merkezli, [size] boyutlu kutuya çizer.
  ///
  /// Akıcılık için her hediye bir kez resme çevrilip önbellekten çizilir
  /// (gradyan/bulanıklık her karede yeniden hesaplanmaz; yağmur gibi
  /// gösterilerde onlarca çizim aynı karede kasma yapıyordu).
  static void draw(Canvas canvas, String id, Offset center, double size, {double opacity = 1, double angle = 0, bool flipX = false, double t = 0}) {
    if (opacity <= .01 || size <= 0) return;
    final img = _raster(id, size >= 64);
    canvas.save();
    canvas.translate(center.dx, center.dy);
    if (angle != 0) canvas.rotate(angle);
    if (flipX) canvas.scale(-1, 1);
    if (img != null) {
      final half = size * _span / 100 / 2;
      canvas.drawImageRect(
        img,
        Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
        Rect.fromLTRB(-half, -half, half, half),
        Paint()
          ..filterQuality = FilterQuality.medium
          ..color = Color.fromRGBO(255, 255, 255, opacity.clamp(0.0, 1.0)),
      );
    } else {
      final k = size / 100;
      canvas.scale(k, k);
      final layer = opacity < .99;
      if (layer) canvas.saveLayer(const Rect.fromLTWH(-80, -80, 160, 160), Paint()..color = Color.fromRGBO(0, 0, 0, opacity.clamp(0.0, 1.0)));
      _draw(canvas, id, t);
      if (layer) canvas.restore();
    }
    canvas.restore();
  }

  /// Resmin kapsadığı alan (tasarım birimi): çizimler −50..50 kutusundan
  /// biraz taşabildiği için −65..65.
  static const double _span = 130;
  static final Map<String, ui.Image> _cache = {};

  /// Önbellekteki resim (parçacık atlası için). Kutunun kenarı tasarımda 130 birimdir.
  static ui.Image? image(String id, {bool big = false}) => _raster(id, big);
  static double get span => _span;

  static ui.Image? _raster(String id, bool big) {
    final key = '$id@${big ? 'b' : 's'}';
    final hit = _cache[key];
    if (hit != null) return hit;
    try {
      final px = big ? 384 : 160;
      final rec = ui.PictureRecorder();
      final c = Canvas(rec);
      final k = px / _span;
      c.translate(px / 2, px / 2);
      c.scale(k, k);
      _draw(c, id, 0);
      final img = rec.endRecording().toImageSync(px, px);
      if (_cache.length > 120) _cache.clear();
      _cache[key] = img;
      return img;
    } catch (_) {
      return null;
    }
  }

  /// Masa açılırken sık kullanılan hediyeleri önceden hazırla (ilk atışta takılmasın).
  static bool _warmed = false;
  static Future<void> warmUp() async {
    if (_warmed) return;
    _warmed = true;
    // Kareler arasına yayılır: hazırlık sırasında masa takılmaz.
    for (final id in ids) {
      _raster(id, false);
      await Future<void>.delayed(const Duration(milliseconds: 16));
    }
    for (final id in [...ids, 'banknote', 'coin', 'smoke', 'spark']) {
      _raster(id, true);
      await Future<void>.delayed(const Duration(milliseconds: 16));
    }
  }

  static Paint _f(Color c) => Paint()..color = c..isAntiAlias = true;
  static Paint _s(Color c, double w) => Paint()
    ..color = c
    ..style = PaintingStyle.stroke
    ..strokeWidth = w
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;
  static Paint _g(Rect r, List<Color> colors, {Alignment begin = Alignment.topLeft, Alignment end = Alignment.bottomRight}) =>
      Paint()..shader = LinearGradient(begin: begin, end: end, colors: colors).createShader(r);
  static Paint _rg(Offset c, double r, List<Color> colors) =>
      Paint()..shader = RadialGradient(colors: colors).createShader(Rect.fromCircle(center: c, radius: r));

  static void _shine(Canvas c, Offset at, double w, double h, [double a = .5]) =>
      c.drawOval(Rect.fromCenter(center: at, width: w, height: h), _f(Colors.white.withValues(alpha: a)));

  static void _shadow(Canvas c, double y, double w) =>
      c.drawOval(Rect.fromCenter(center: Offset(0, y), width: w, height: w * .18), _f(const Color(0x40000000)));

  static Path _heartPath(double s) {
    final p = Path();
    p.moveTo(0, s * .35);
    p.cubicTo(-s * .9, -s * .15, -s * .45, -s * .85, 0, -s * .38);
    p.cubicTo(s * .45, -s * .85, s * .9, -s * .15, 0, s * .35);
    return p..close();
  }

  static Path star(int points, double outer, double inner, {Offset at = Offset.zero, double rot = -math.pi / 2}) {
    final p = Path();
    for (var i = 0; i < points * 2; i++) {
      final a = rot + i * math.pi / points;
      final r = i.isEven ? outer : inner;
      final q = at + Offset(math.cos(a) * r, math.sin(a) * r);
      i == 0 ? p.moveTo(q.dx, q.dy) : p.lineTo(q.dx, q.dy);
    }
    return p..close();
  }

  static void _draw(Canvas c, String id, double t) {
    switch (id) {
      case 'slipper':
        _slipper(c);
      case 'tomato':
        c.drawCircle(const Offset(0, 6), 36, _rg(const Offset(-10, -4), 46, const [Color(0xFFFF6A4D), Color(0xFFD7261C), Color(0xFF8E1208)]));
        _shine(c, const Offset(-14, -8), 14, 9, .45);
        for (var i = 0; i < 5; i++) {
          c.save();
          c.translate(0, -27);
          c.rotate(i / 5 * math.pi * 2);
          c.drawOval(Rect.fromCenter(center: const Offset(0, -8), width: 8, height: 18), _f(const Color(0xFF2E9B45)));
          c.restore();
        }
        c.drawLine(const Offset(0, -28), const Offset(3, -40), _s(const Color(0xFF2B7A36), 4));
      case 'egg':
        _shadow(c, 40, 52);
        c.drawOval(Rect.fromCenter(center: const Offset(0, 0), width: 58, height: 74), _rg(const Offset(-10, -14), 48, const [Color(0xFFFFFFFF), Color(0xFFF3EADB), Color(0xFFCFC3AE)]));
        _shine(c, const Offset(-12, -18), 11, 17, .7);
      case 'pie':
        c.drawOval(Rect.fromCenter(center: const Offset(0, 22), width: 92, height: 26), _f(const Color(0xFFEDE8DE)));
        c.drawOval(Rect.fromCenter(center: const Offset(0, 22), width: 92, height: 26), _s(const Color(0xFFBFB6A6), 2));
        final crust = Path()
          ..moveTo(-38, 18)
          ..quadraticBezierTo(-40, -6, 0, -10)
          ..quadraticBezierTo(40, -6, 38, 18)
          ..close();
        c.drawPath(crust, _g(const Rect.fromLTWH(-40, -12, 80, 32), const [Color(0xFFE7B060), Color(0xFFB9762E)], begin: Alignment.topCenter, end: Alignment.bottomCenter));
        final cream = Path()..moveTo(-34, 2);
        for (var i = 0; i <= 8; i++) {
          final x = -34 + i * 8.5;
          cream.quadraticBezierTo(x + 4.25, i.isEven ? -22 : -14, x + 8.5, -4);
        }
        cream.close();
        c.drawPath(cream, _f(const Color(0xFFFFFBF4)));
        c.drawCircle(const Offset(2, -20), 8, _rg(const Offset(0, -22), 9, const [Color(0xFFFF5470), Color(0xFFB0102C)]));
        _shine(c, const Offset(0, -23), 4, 3, .8);
      case 'water':
        final b = Path()
          ..moveTo(0, -40)
          ..cubicTo(30, -40, 38, -6, 30, 14)
          ..cubicTo(22, 32, 8, 36, 0, 36)
          ..cubicTo(-8, 36, -22, 32, -30, 14)
          ..cubicTo(-38, -6, -30, -40, 0, -40);
        c.drawPath(b, _rg(const Offset(-10, -14), 46, const [Color(0xFFB9E7FF), Color(0xFF3FA4F0), Color(0xFF1B5FB0)]));
        c.drawPath(Path()..addPolygon(const [Offset(-5, 36), Offset(5, 36), Offset(0, 44)], true), _f(const Color(0xFF1B5FB0)));
        _shine(c, const Offset(-14, -18), 10, 18, .6);
      case 'fish':
        _fish(c);
      case 'rubber_chicken':
        _chicken(c);
      case 'punch':
        _glove(c);
      case 'clown':
        c.drawCircle(Offset.zero, 34, _rg(const Offset(-10, -10), 40, const [Color(0xFFFF7A7A), Color(0xFFE5222E), Color(0xFF8E0F17)]));
        _shine(c, const Offset(-12, -14), 16, 11, .65);
      case 'bomb':
        c.drawCircle(const Offset(-4, 10), 34, _rg(const Offset(-16, -4), 44, const [Color(0xFF5A5866), Color(0xFF26242E), Color(0xFF0D0C11)]));
        c.save();
        c.translate(18, -18);
        c.rotate(.75);
        c.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: 18, height: 12), const Radius.circular(3)), _f(const Color(0xFF4B4A57)));
        c.restore();
        final fuse = Path()
          ..moveTo(23, -24)
          ..quadraticBezierTo(30, -40, 40, -36);
        c.drawPath(fuse, _s(const Color(0xFFC9A26B), 3.5));
        final flick = .8 + .2 * math.sin(t * 80);
        c.drawPath(star(8, 9 * flick, 3.5, at: const Offset(41, -37)), _f(const Color(0xFFFFE14D)));
        c.drawCircle(const Offset(41, -37), 3, _f(const Color(0xFFFF7A1A)));
        _shine(c, const Offset(-18, -4), 12, 8, .35);
      case 'plunger':
        c.save();
        c.rotate(-.25);
        c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-5, -48, 10, 62), const Radius.circular(5)), _g(const Rect.fromLTWH(-5, -48, 10, 62), const [Color(0xFFD9A066), Color(0xFF9A6332)]));
        final pcup = Path()
          ..moveTo(-28, 36)
          ..quadraticBezierTo(-28, 8, 0, 8)
          ..quadraticBezierTo(28, 8, 28, 36)
          ..close();
        c.drawPath(pcup, _g(const Rect.fromLTWH(-28, 8, 56, 28), const [Color(0xFFFF4B4B), Color(0xFFA0141A)], begin: Alignment.topCenter, end: Alignment.bottomCenter));
        c.drawOval(Rect.fromCenter(center: const Offset(0, 36), width: 58, height: 9), _f(const Color(0xFF7A0D12)));
        c.restore();
      case 'censored_banana':
        final ban = Path()
          ..moveTo(-38, -24)
          ..quadraticBezierTo(-30, 30, 30, 26)
          ..quadraticBezierTo(42, 22, 40, 14)
          ..quadraticBezierTo(-12, 16, -26, -28)
          ..close();
        c.drawPath(ban, _g(const Rect.fromLTWH(-40, -30, 82, 60), const [Color(0xFFFFE66A), Color(0xFFE8B620)]));
        c.drawPath(ban, _s(const Color(0xFFB38410), 2));
        c.drawCircle(const Offset(-33, -27), 4, _f(const Color(0xFF5B3A12)));
      case 'rolling_pin':
        // Oklava: anne klasiği.
        c.save();
        c.rotate(-.6);
        final pin = RRect.fromRectAndRadius(const Rect.fromLTWH(-30, -11, 60, 22), const Radius.circular(11));
        c.drawRRect(pin.shift(const Offset(2, 4)), _f(const Color(0x40000000)));
        c.drawRRect(pin, _g(pin.outerRect, const [Color(0xFFF3D3A0), Color(0xFFD7A462), Color(0xFFA8722F)], begin: Alignment.topCenter, end: Alignment.bottomCenter));
        for (final x in const [-46.0, 46.0]) {
          final h = RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(x, 0), width: 22, height: 10), const Radius.circular(5));
          c.drawRRect(h, _g(h.outerRect, const [Color(0xFFD9A066), Color(0xFF8E5A28)], begin: Alignment.topCenter, end: Alignment.bottomCenter));
        }
        c.drawLine(const Offset(-26, -5), const Offset(26, -5), _s(const Color(0x66FFFFFF), 2.4));
        for (var i = 0; i < 4; i++) {
          c.drawCircle(Offset(-18 + i * 12.0, 4), 1.4, _f(const Color(0x55FFFFFF)));
        }
        c.restore();
      case 'pan':
        // Tava: "TANG!"
        c.save();
        c.rotate(-.5);
        c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(26, -6, 34, 12), const Radius.circular(6)), _g(const Rect.fromLTWH(26, -6, 34, 12), const [Color(0xFF3A2A20), Color(0xFF15100C)], begin: Alignment.topCenter, end: Alignment.bottomCenter));
        c.drawCircle(const Offset(-6, 0), 34, _rg(const Offset(-14, -10), 44, const [Color(0xFF6E6C78), Color(0xFF2E2D35), Color(0xFF15141A)]));
        c.drawCircle(const Offset(-6, 0), 27, _rg(const Offset(-12, -8), 34, const [Color(0xFF55535E), Color(0xFF26252C)]));
        c.drawArc(Rect.fromCircle(center: const Offset(-6, 0), radius: 30), math.pi * 1.1, math.pi * .55, false, _s(const Color(0x88FFFFFF), 3));
        c.drawCircle(const Offset(56, 0), 3, _f(const Color(0xFF8E8C98)));
        c.restore();
      case 'watermelon':
        final slice = Path()
          ..moveTo(-44, -6)
          ..quadraticBezierTo(0, 62, 44, -6)
          ..close();
        c.drawPath(slice.shift(const Offset(2, 4)), _f(const Color(0x40000000)));
        c.drawPath(Path()..moveTo(-46, -8)..quadraticBezierTo(0, 66, 46, -8)..close(), _g(const Rect.fromLTWH(-46, -8, 92, 50), const [Color(0xFF6FD06A), Color(0xFF1E7A2C)], begin: Alignment.topCenter, end: Alignment.bottomCenter));
        c.drawPath(Path()..moveTo(-40, -6)..quadraticBezierTo(0, 54, 40, -6)..close(), _f(const Color(0xFFEFF8D8)));
        c.drawPath(Path()..moveTo(-36, -6)..quadraticBezierTo(0, 48, 36, -6)..close(), _g(const Rect.fromLTWH(-36, -6, 72, 40), const [Color(0xFFFF6B6B), Color(0xFFE0263A)], begin: Alignment.topCenter, end: Alignment.bottomCenter));
        for (final o in const [Offset(-18, 4), Offset(0, 10), Offset(18, 4), Offset(-8, 20), Offset(10, 20), Offset(0, -1)]) {
          c.drawOval(Rect.fromCenter(center: o, width: 4.4, height: 6.6), _f(const Color(0xFF1A1410)));
        }
      case 'cabbage':
        for (var i = 0; i < 7; i++) {
          final a = i / 7 * math.pi * 2;
          c.drawOval(Rect.fromCenter(center: Offset(math.cos(a) * 16, math.sin(a) * 14 + 4), width: 44, height: 38), _f(Color.lerp(const Color(0xFF9BD86A), const Color(0xFF4E9A3A), i / 7)!));
        }
        c.drawCircle(const Offset(0, 2), 24, _rg(const Offset(-6, -6), 28, const [Color(0xFFDDF5B0), Color(0xFF8CCB5A)]));
        for (var i = 0; i < 5; i++) {
          final a = -math.pi / 2 + (i - 2) * .45;
          c.drawLine(const Offset(0, 6), Offset(math.cos(a) * 22, 6 + math.sin(a) * 22), _s(const Color(0x88FFFFFF), 1.6));
        }
      case 'snowball':
        c.drawCircle(const Offset(2, 4), 36, _f(const Color(0x30000000)));
        c.drawCircle(Offset.zero, 36, _rg(const Offset(-12, -12), 46, const [Color(0xFFFFFFFF), Color(0xFFE3F1FF), Color(0xFFA9C8E8)]));
        final srnd = math.Random(5);
        for (var i = 0; i < 10; i++) {
          c.drawCircle(Offset(srnd.nextDouble() * 50 - 25, srnd.nextDouble() * 50 - 25), 3 + srnd.nextDouble() * 3, _f(const Color(0x55A9C8E8)));
        }
        _shine(c, const Offset(-14, -14), 14, 9, .8);
      case 'pillow':
        final pl = Path()
          ..moveTo(-40, -26)
          ..quadraticBezierTo(0, -16, 40, -26)
          ..quadraticBezierTo(32, 0, 40, 26)
          ..quadraticBezierTo(0, 16, -40, 26)
          ..quadraticBezierTo(-32, 0, -40, -26)
          ..close();
        c.drawPath(pl.shift(const Offset(2, 4)), _f(const Color(0x40000000)));
        c.drawPath(pl, _g(const Rect.fromLTWH(-40, -26, 80, 52), const [Color(0xFFFFFFFF), Color(0xFFE7E1F4), Color(0xFFC9BFE2)]));
        c.drawPath(pl, _s(const Color(0xFFB7AACF), 1.6));
        for (final o in const [Offset(-40, -26), Offset(40, -26), Offset(40, 26), Offset(-40, 26)]) {
          c.drawCircle(o, 4, _f(const Color(0xFFC9BFE2)));
        }
        _shine(c, const Offset(-12, -8), 26, 10, .5);
      case 'rubber_duck':
        c.drawOval(Rect.fromCenter(center: const Offset(0, 40), width: 70, height: 10), _f(const Color(0x30000000)));
        c.drawOval(Rect.fromCenter(center: const Offset(4, 14), width: 76, height: 50), _rg(const Offset(-8, 2), 50, const [Color(0xFFFFF27A), Color(0xFFFFCF1F), Color(0xFFE0A000)]));
        c.drawCircle(const Offset(-14, -16), 22, _rg(const Offset(-20, -22), 26, const [Color(0xFFFFF27A), Color(0xFFFFCF1F)]));
        c.drawPath(Path()..moveTo(-34, -12)..quadraticBezierTo(-50, -10, -46, -4)..quadraticBezierTo(-40, -2, -32, -6)..close(), _f(const Color(0xFFFF8A1A)));
        c.drawCircle(const Offset(-18, -22), 4.5, _f(const Color(0xFF15131C)));
        c.drawCircle(const Offset(-19.5, -23.5), 1.5, _f(const Color(0xFFFFFFFF)));
        c.drawArc(Rect.fromCenter(center: const Offset(12, 12), width: 34, height: 22), .2, 2.4, false, _s(const Color(0x66E0A000), 3));
      case 'smelly_sock':
        c.save();
        c.rotate(.25);
        final sock = Path()
          ..moveTo(-14, -44)
          ..lineTo(14, -44)
          ..lineTo(14, 10)
          ..quadraticBezierTo(14, 26, 30, 28)
          ..quadraticBezierTo(42, 32, 38, 42)
          ..quadraticBezierTo(30, 50, 0, 44)
          ..quadraticBezierTo(-14, 40, -14, 18)
          ..close();
        c.drawPath(sock, _g(const Rect.fromLTWH(-14, -44, 56, 92), const [Color(0xFFF2F0E6), Color(0xFFC7C1A8)]));
        c.drawRect(const Rect.fromLTWH(-14, -44, 28, 10), _f(const Color(0xFFE5222E)));
        c.drawRect(const Rect.fromLTWH(-14, -30, 28, 5), _f(const Color(0xFF2F72E6)));
        c.drawOval(Rect.fromCenter(center: const Offset(20, 38), width: 14, height: 9), _f(const Color(0xFF8C8466)));
        c.drawCircle(const Offset(-4, 14), 6, _f(const Color(0x668C8466)));
        c.restore();
        for (var i = 0; i < 3; i++) {
          final w = Path()..moveTo(-24 + i * 14.0, -40);
          for (var k = 0; k < 4; k++) {
            w.quadraticBezierTo(-30 + i * 14.0 + (k.isEven ? 8 : -8), -48 - k * 6.0, -24 + i * 14.0, -54 - k * 6.0);
          }
          c.drawPath(w, _s(const Color(0xCC7BD14A), 2.6));
        }
      case 'onion':
        final bulb = Path()
          ..moveTo(0, -44)
          ..quadraticBezierTo(8, -30, 30, -10)
          ..quadraticBezierTo(44, 10, 30, 30)
          ..quadraticBezierTo(16, 44, 0, 44)
          ..quadraticBezierTo(-16, 44, -30, 30)
          ..quadraticBezierTo(-44, 10, -30, -10)
          ..quadraticBezierTo(-8, -30, 0, -44)
          ..close();
        c.drawPath(bulb.shift(const Offset(2, 4)), _f(const Color(0x40000000)));
        c.drawPath(bulb, _g(const Rect.fromLTWH(-44, -44, 88, 88), const [Color(0xFFE9B9E0), Color(0xFFB45FA0), Color(0xFF7A2C6A)]));
        for (var i = 1; i <= 3; i++) {
          c.drawArc(Rect.fromCenter(center: const Offset(0, 8), width: 18.0 * i, height: 64), math.pi * .55, math.pi * .9, false, _s(const Color(0x55FFFFFF), 1.6));
        }
        c.drawLine(const Offset(0, 44), const Offset(0, 50), _s(const Color(0xFFD8C7A5), 2));
        _shine(c, const Offset(-14, -4), 10, 18, .4);
      case 'mud':
        c.drawCircle(const Offset(2, 4), 34, _f(const Color(0x40000000)));
        final mrnd = math.Random(8);
        final blob = Path();
        for (var i = 0; i <= 14; i++) {
          final a = i / 14 * math.pi * 2;
          final rr = 30 + mrnd.nextDouble() * 6;
          final q = Offset(math.cos(a) * rr, math.sin(a) * rr);
          i == 0 ? blob.moveTo(q.dx, q.dy) : blob.lineTo(q.dx, q.dy);
        }
        c.drawPath(blob..close(), _rg(const Offset(-10, -10), 44, const [Color(0xFF9A6A3C), Color(0xFF6B4423), Color(0xFF3F2613)]));
        for (var i = 0; i < 6; i++) {
          c.drawCircle(Offset(mrnd.nextDouble() * 40 - 20, mrnd.nextDouble() * 40 - 20), 2 + mrnd.nextDouble() * 4, _f(const Color(0x553F2613)));
        }
        _shine(c, const Offset(-12, -12), 12, 7, .3);
      case 'tea':
        _tea(c);
      case 'coffee':
        _coffee(c);
      case 'simit':
        c.drawCircle(Offset.zero, 34, _s(const Color(0xFFA2541E), 22));
        c.drawCircle(Offset.zero, 34, _s(const Color(0xFFC87533), 16));
        c.drawArc(Rect.fromCircle(center: Offset.zero, radius: 37), math.pi * 1.1, math.pi * .7, false, _s(const Color(0x55FFFFFF), 4));
        final rnd = math.Random(4);
        for (var i = 0; i < 34; i++) {
          final a = rnd.nextDouble() * math.pi * 2;
          final r = 26 + rnd.nextDouble() * 16;
          c.save();
          c.translate(math.cos(a) * r, math.sin(a) * r);
          c.rotate(a);
          c.drawOval(Rect.fromCenter(center: Offset.zero, width: 4, height: 2.2), _f(const Color(0xFFFFF0C8)));
          c.restore();
        }
      case 'lokum':
        for (final o in const [Offset(-20, 10), Offset(20, 10), Offset(0, -16)]) {
          final r = Rect.fromCenter(center: o, width: 34, height: 30);
          c.drawRRect(RRect.fromRectAndRadius(r.translate(0, 4), const Radius.circular(7)), _f(const Color(0xFFC2457A)));
          c.drawRRect(RRect.fromRectAndRadius(r, const Radius.circular(7)), _g(r, const [Color(0xFFFFB3D1), Color(0xFFF06A9F)]));
          final rnd = math.Random(o.dx.toInt() + 9);
          for (var i = 0; i < 10; i++) {
            c.drawCircle(o + Offset(rnd.nextDouble() * 28 - 14, rnd.nextDouble() * 24 - 12), 1.6, _f(const Color(0xCCFFFFFF)));
          }
        }
      case 'doner':
        c.save();
        c.rotate(-.35);
        final wrap = RRect.fromRectAndRadius(const Rect.fromLTWH(-17, -26, 34, 70), const Radius.circular(14));
        c.drawRRect(wrap, _g(wrap.outerRect, const [Color(0xFFF4D79B), Color(0xFFD39E4E)]));
        c.drawPath(Path()..addPolygon(const [Offset(-17, 18), Offset(17, 8), Offset(17, 44), Offset(-17, 44)], true), _f(const Color(0xFFFFFFFF)));
        c.drawPath(Path()..addPolygon(const [Offset(-17, 18), Offset(17, 8), Offset(17, 44), Offset(-17, 44)], true), _s(const Color(0xFFD7D2C8), 1.5));
        for (var i = 0; i < 5; i++) {
          c.drawOval(Rect.fromCenter(center: Offset(-10 + i * 5.0, -28 + (i % 2) * 3.0), width: 12, height: 9), _f(i.isEven ? const Color(0xFF8C4A1E) : const Color(0xFF6B3412)));
        }
        c.drawOval(Rect.fromCenter(center: const Offset(-6, -33), width: 12, height: 7), _f(const Color(0xFF4CAF50)));
        c.drawOval(Rect.fromCenter(center: const Offset(8, -32), width: 9, height: 7), _f(const Color(0xFFE53935)));
        c.restore();
      case 'ayran':
        final glass = Path()
          ..moveTo(-24, -36)
          ..lineTo(24, -36)
          ..lineTo(19, 40)
          ..lineTo(-19, 40)
          ..close();
        c.drawPath(glass, _g(const Rect.fromLTWH(-24, -36, 48, 76), const [Color(0xFFFFFFFF), Color(0xFFE9EEF1)]));
        c.drawPath(glass, _s(const Color(0xFFAFC4CF), 2.2));
        for (var i = 0; i < 7; i++) {
          c.drawCircle(Offset(-18 + i * 6.0, -36 + (i % 2) * 2.0), 5, _f(const Color(0xFFFFFFFF)));
        }
        c.drawLine(const Offset(-14, -24), const Offset(-11, 30), _s(const Color(0x88FFFFFF), 4));
        c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-16, 0, 32, 12), const Radius.circular(3)), _f(const Color(0xFF2F7DD1)));
      case 'rose':
        c.drawLine(const Offset(0, 4), const Offset(-4, 46), _s(const Color(0xFF2E7D32), 4));
        c.save();
        c.translate(-4, 28);
        c.rotate(-.6);
        c.drawOval(Rect.fromCenter(center: const Offset(-9, 0), width: 18, height: 8), _f(const Color(0xFF43A047)));
        c.restore();
        for (var i = 0; i < 6; i++) {
          c.save();
          c.translate(0, -12);
          c.rotate(i / 6 * math.pi * 2);
          c.drawOval(Rect.fromCenter(center: const Offset(0, -12), width: 22, height: 26), _f(Color.lerp(const Color(0xFFB0102C), const Color(0xFFE23B5C), i / 6)!));
          c.restore();
        }
        c.drawCircle(const Offset(0, -12), 12, _rg(const Offset(0, -12), 12, const [Color(0xFFFF6E8A), Color(0xFF9E0E28)]));
        c.drawArc(Rect.fromCircle(center: const Offset(0, -12), radius: 7), 0, math.pi * 1.4, false, _s(const Color(0xFF6E0A1C), 2));
      case 'heart':
        final h = _heartPath(48);
        c.drawPath(h.shift(const Offset(0, 6)), _f(const Color(0x40000000)));
        c.drawPath(h, _rg(const Offset(-12, -14), 50, const [Color(0xFFFF7A95), Color(0xFFE5223F), Color(0xFF9E0E28)]));
        _shine(c, const Offset(-18, -12), 12, 8, .55);
      case 'kiss':
        _lips(c, const Color(0xFFE0123A));
      case 'nazar':
        c.drawCircle(Offset.zero, 42, _rg(const Offset(-8, -8), 46, const [Color(0xFF2F72E6), Color(0xFF103A9E)]));
        c.drawCircle(Offset.zero, 29, _f(const Color(0xFFFFFFFF)));
        c.drawCircle(Offset.zero, 19, _f(const Color(0xFF59B6FF)));
        c.drawCircle(Offset.zero, 9, _f(const Color(0xFF0A0A12)));
        _shine(c, const Offset(-16, -18), 12, 8, .6);
      case 'balloon':
        final string = Path()
          ..moveTo(0, 28)
          ..cubicTo(8, 36, -8, 42, 2, 50);
        c.drawPath(string, _s(const Color(0xFFDDDDDD), 1.6));
        c.drawOval(Rect.fromCenter(center: const Offset(0, -10), width: 60, height: 72), _rg(const Offset(-12, -24), 50, const [Color(0xFFFF8A9E), Color(0xFFE5223F), Color(0xFF8E0F24)]));
        c.drawPath(Path()..addPolygon(const [Offset(-5, 26), Offset(5, 26), Offset(0, 31)], true), _f(const Color(0xFF8E0F24)));
        _shine(c, const Offset(-14, -26), 10, 18, .55);
      case 'ghost':
        final g = Path()..moveTo(-30, 40);
        g.lineTo(-30, -6);
        g.cubicTo(-30, -48, 30, -48, 30, -6);
        g.lineTo(30, 40);
        for (var i = 0; i < 4; i++) {
          final x = 30 - i * 15.0;
          g.quadraticBezierTo(x - 7.5, 30 + 4 * math.sin(t * 20 + i), x - 15, 40);
        }
        g.close();
        c.drawPath(g.shift(const Offset(3, 4)), _f(const Color(0x30000000)));
        c.drawPath(g, _g(const Rect.fromLTWH(-30, -40, 60, 80), const [Color(0xFFFFFFFF), Color(0xFFDCE3F0)], begin: Alignment.topCenter, end: Alignment.bottomCenter));
        c.drawOval(Rect.fromCenter(center: const Offset(-11, -8), width: 9, height: 14), _f(const Color(0xFF15131C)));
        c.drawOval(Rect.fromCenter(center: const Offset(11, -8), width: 9, height: 14), _f(const Color(0xFF15131C)));
        c.drawOval(Rect.fromCenter(center: const Offset(0, 12), width: 10, height: 13), _f(const Color(0xFF15131C)));
      case 'fire':
        _flame(c, 1, t);
      case 'applause':
        _hands(c, t);
      case 'crown':
        final cr = Path()
          ..moveTo(-40, 26)
          ..lineTo(-44, -20)
          ..lineTo(-22, 2)
          ..lineTo(0, -32)
          ..lineTo(22, 2)
          ..lineTo(44, -20)
          ..lineTo(40, 26)
          ..close();
        c.drawPath(cr, _g(const Rect.fromLTWH(-44, -32, 88, 58), const [Color(0xFFFFF0A8), Color(0xFFF2C14E), Color(0xFFB07A12)]));
        c.drawPath(cr, _s(const Color(0xFF8A5C08), 2));
        c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-42, 20, 84, 14), const Radius.circular(4)), _g(const Rect.fromLTWH(-42, 20, 84, 14), const [Color(0xFFF7D46A), Color(0xFFB5800F)], begin: Alignment.topCenter, end: Alignment.bottomCenter));
        for (final o in const [Offset(-44, -22), Offset(0, -34), Offset(44, -22)]) {
          c.drawCircle(o, 5, _f(const Color(0xFFFFF4C2)));
        }
        c.drawCircle(const Offset(0, 8), 7, _f(const Color(0xFFE5223F)));
        c.drawCircle(const Offset(-24, 27), 4.5, _f(const Color(0xFF2F72E6)));
        c.drawCircle(const Offset(24, 27), 4.5, _f(const Color(0xFF2E9B45)));
      case 'trophy':
        final gold = _g(const Rect.fromLTWH(-40, -44, 80, 90), const [Color(0xFFFFF0A8), Color(0xFFF2C14E), Color(0xFFA86F0A)]);
        c.drawArc(Rect.fromCenter(center: const Offset(-28, -18), width: 26, height: 30), math.pi * .5, math.pi, false, _s(const Color(0xFFD9A632), 6));
        c.drawArc(Rect.fromCenter(center: const Offset(28, -18), width: 26, height: 30), -math.pi * .5, math.pi, false, _s(const Color(0xFFD9A632), 6));
        final cup = Path()
          ..moveTo(-28, -38)
          ..lineTo(28, -38)
          ..quadraticBezierTo(28, 6, 0, 10)
          ..quadraticBezierTo(-28, 6, -28, -38)
          ..close();
        c.drawPath(cup, gold);
        c.drawRect(const Rect.fromLTWH(-5, 8, 10, 16), gold);
        c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-22, 24, 44, 9), const Radius.circular(3)), gold);
        c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-28, 33, 56, 12), const Radius.circular(3)), _f(const Color(0xFF5B3A12)));
        c.drawPath(star(5, 10, 4, at: const Offset(0, -18)), _f(const Color(0xFFFFFBE6)));
        _shine(c, const Offset(-16, -24), 6, 18, .45);
      case 'diamond_ring':
        c.drawCircle(const Offset(0, 16), 26, _s(const Color(0xFFE3B341), 8));
        c.drawCircle(const Offset(0, 16), 26, _s(const Color(0x66FFFFFF), 2));
        final d = Path()..addPolygon(const [Offset(-20, -22), Offset(-10, -34), Offset(10, -34), Offset(20, -22), Offset(0, -4)], true);
        c.drawPath(d, _g(const Rect.fromLTWH(-20, -34, 40, 30), const [Color(0xFFE8FBFF), Color(0xFF7FDCF5), Color(0xFF3AA6D6)]));
        c.drawPath(d, _s(const Color(0xFFFFFFFF), 1.4));
        c.drawLine(const Offset(-20, -22), const Offset(20, -22), _s(const Color(0xFFFFFFFF), 1.2));
        c.drawLine(const Offset(-10, -34), const Offset(0, -4), _s(const Color(0x88FFFFFF), 1));
        c.drawLine(const Offset(10, -34), const Offset(0, -4), _s(const Color(0x88FFFFFF), 1));
        c.drawPath(star(4, 8, 2, at: const Offset(16, -40)), _f(const Color(0xFFFFFFFF)));
      case 'money_rain':
      case 'banknote':
        banknote(c);
      case 'gold_rain':
      case 'coin':
        coin(c);
      case 'confetti':
        final cone = Path()..addPolygon(const [Offset(-36, 40), Offset(-6, -6), Offset(14, 14)], true);
        c.drawPath(cone, _g(const Rect.fromLTWH(-36, -6, 50, 46), const [Color(0xFFFFC93C), Color(0xFFE5223F)]));
        c.drawLine(const Offset(-26, 24), const Offset(0, 4), _s(const Color(0x88FFFFFF), 3));
        final crnd = math.Random(3);
        const cols = [Color(0xFFFF5A7A), Color(0xFF6CE5FF), Color(0xFFFFD45A), Color(0xFF7CFF8A), Color(0xFFB48CFF)];
        for (var i = 0; i < 16; i++) {
          final a = -math.pi / 4 + (crnd.nextDouble() - .5) * 1.6;
          final r = 18 + crnd.nextDouble() * 34;
          c.save();
          c.translate(4 + math.cos(a) * r, -6 + math.sin(a) * r);
          c.rotate(crnd.nextDouble() * 3);
          c.drawRect(const Rect.fromLTWH(-3, -1.6, 6, 3.2), _f(cols[i % cols.length]));
          c.restore();
        }
      case 'fireworks':
        const fcols = [Color(0xFFFF5A7A), Color(0xFF6CE5FF), Color(0xFFFFD45A)];
        for (var r = 0; r < 3; r++) {
          final o = [const Offset(-14, -10), const Offset(18, 4), const Offset(-2, 22)][r];
          for (var i = 0; i < 12; i++) {
            final a = i / 12 * math.pi * 2;
            c.drawLine(o + Offset(math.cos(a) * 5, math.sin(a) * 5), o + Offset(math.cos(a) * 20, math.sin(a) * 20), _s(fcols[r], 2.6));
            c.drawCircle(o + Offset(math.cos(a) * 23, math.sin(a) * 23), 2.2, _f(fcols[r]));
          }
        }
      case 'cake':
        _cake(c, t);
      case 'rocket':
        _rocket(c, t);
      case 'sports_car':
        _car(c);
      case 'unicorn':
        _unicorn(c);
      case 'lightning':
        final bolt = Path()..addPolygon(const [Offset(8, -46), Offset(-26, 6), Offset(-2, 6), Offset(-12, 46), Offset(26, -10), Offset(2, -10), Offset(14, -46)], true);
        c.drawPath(bolt.shift(const Offset(3, 4)), _f(const Color(0x40000000)));
        c.drawPath(bolt, _g(const Rect.fromLTWH(-26, -46, 52, 92), const [Color(0xFFFFF7B0), Color(0xFFFFD21F), Color(0xFFF08C00)]));
        c.drawPath(bolt, _s(const Color(0xFFB86A00), 1.6));
      case 'dragon':
        _dragon(c, t);
      case 'smoke':
        smoke(c, t);
      case 'spark':
        c.drawPath(star(8, 30, 10), _f(const Color(0xFFFFE08A)));
      case 'disco_ball':
        final ball = Path()..addOval(Rect.fromCircle(center: Offset.zero, radius: 34));
        c.drawCircle(Offset.zero, 34, _rg(const Offset(-12, -16), 48, const [Color(0xFFF8FCFF), Color(0xFF9BAAC1), Color(0xFF35425B)]));
        c.save();
        c.clipPath(ball);
        for (var i = -3; i <= 3; i++) {
          c.drawLine(Offset(i * 12.0, -38), Offset(i * 12.0, 38), _s(const Color(0xAAFFFFFF), 2));
          c.drawLine(Offset(-38, i * 12.0), Offset(38, i * 12.0), _s(const Color(0x99FFFFFF), 2));
        }
        c.restore();
        c.drawCircle(Offset.zero, 34, _s(const Color(0xFF53627A), 2));
        _shine(c, const Offset(-14, -17), 9, 15, .75);
        c.drawLine(const Offset(0, -34), const Offset(0, -47), _s(const Color(0xFFFFD45A), 3));
      case 'party_popper':
        final cone = Path()
          ..moveTo(-28, 35)
          ..lineTo(17, -30)
          ..lineTo(31, -18)
          ..lineTo(-12, 42)
          ..close();
        c.drawPath(cone.shift(const Offset(2, 3)), _f(const Color(0x44000000)));
        c.drawPath(cone, _g(const Rect.fromLTWH(-28, -30, 60, 75), const [Color(0xFF57D9FF), Color(0xFF4F4CE8), Color(0xFFB343E8)]));
        c.drawPath(cone, _s(const Color(0xFFFFD45A), 2.5));
        for (var i = 0; i < 10; i++) {
          final angle = -math.pi * .78 + i * .17;
          final radius = 30 + (i % 3) * 7.0;
          final at = Offset(8 + math.cos(angle) * radius, -24 + math.sin(angle) * radius);
          c.save();
          c.translate(at.dx, at.dy);
          c.rotate(angle + t * 2);
          c.drawRect(const Rect.fromLTWH(-3, -5, 6, 10), _f([const Color(0xFFFFD45A), const Color(0xFFFF5A7A), const Color(0xFF7CFF8A), const Color(0xFF6CE5FF)][i % 4]));
          c.restore();
        }
      case 'davul':
        _davul(c);
      case 'zurna':
        _zurna(c);
      case 'duduk':
        _whistle(c);
      case 'kemence':
        _kemence(c);
      case 'tesbih':
        _tesbih(c);
      case 'fener':
        _fener(c, t);
      case 'maytap':
        _maytap(c, t);
      case 'halay':
        _halay(c);
      default:
        // Bilinmeyen hediye: altın kurdeleli paket.
        final box = RRect.fromRectAndRadius(const Rect.fromLTWH(-34, -18, 68, 54), const Radius.circular(6));
        c.drawRRect(box, _g(box.outerRect, const [Color(0xFF2FBF7A), Color(0xFF137A4A)]));
        c.drawRect(const Rect.fromLTWH(-7, -18, 14, 54), _f(const Color(0xFFF2C14E)));
        c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-38, -30, 76, 16), const Radius.circular(5)), _f(const Color(0xFF1E9A60)));
        c.drawRect(const Rect.fromLTWH(-7, -30, 14, 16), _f(const Color(0xFFF2C14E)));
        c.drawOval(Rect.fromCenter(center: const Offset(-12, -36), width: 22, height: 13), _s(const Color(0xFFF2C14E), 5));
        c.drawOval(Rect.fromCenter(center: const Offset(12, -36), width: 22, height: 13), _s(const Color(0xFFF2C14E), 5));
    }
  }

  static void _slipper(Canvas c) {
    final sole = Path()
      ..addOval(Rect.fromCenter(center: const Offset(0, -18), width: 44, height: 52))
      ..addOval(Rect.fromCenter(center: const Offset(0, 22), width: 36, height: 46));
    c.drawPath(sole.shift(const Offset(3, 4)), _f(const Color(0x40000000)));
    c.drawPath(sole, _g(const Rect.fromLTWH(-22, -44, 44, 90), const [Color(0xFF4FA3F7), Color(0xFF1C5FAF)]));
    c.drawOval(Rect.fromCenter(center: const Offset(0, -18), width: 36, height: 44), _f(const Color(0x22FFFFFF)));
    c.drawLine(const Offset(0, -30), const Offset(-19, 0), _s(const Color(0xFFFFC93C), 7));
    c.drawLine(const Offset(0, -30), const Offset(19, 0), _s(const Color(0xFFFFC93C), 7));
    c.drawCircle(const Offset(0, -30), 4.5, _f(const Color(0xFFE09A12)));
  }

  static void _fish(Canvas c) {
    final tail = Path()..addPolygon(const [Offset(26, 0), Offset(48, -20), Offset(44, 0), Offset(48, 20)], true);
    c.drawPath(tail, _f(const Color(0xFF4E8FA8)));
    c.drawOval(Rect.fromCenter(center: const Offset(-6, 0), width: 72, height: 38), _g(const Rect.fromLTWH(-42, -19, 72, 38), const [Color(0xFF9ED7E8), Color(0xFF4E8FA8), Color(0xFF3E2A77)], begin: Alignment.topCenter, end: Alignment.bottomCenter));
    for (var i = 0; i < 4; i++) {
      c.drawArc(Rect.fromCenter(center: Offset(-2 + i * 7.0, 0), width: 10, height: 16), -math.pi / 2, math.pi, false, _s(const Color(0x66FFFFFF), 1.4));
    }
    c.drawPath(Path()..addPolygon(const [Offset(-4, -16), Offset(8, -28), Offset(14, -14)], true), _f(const Color(0xFF4F3695)));
    c.drawCircle(const Offset(-28, -4), 5, _f(const Color(0xFFFFFFFF)));
    c.drawCircle(const Offset(-29, -4), 2.6, _f(const Color(0xFF111111)));
    c.drawArc(Rect.fromCenter(center: const Offset(-38, 6), width: 10, height: 8), 0, math.pi, false, _s(const Color(0xFF3E2A77), 2));
  }

  static void _chicken(Canvas c) {
    c.save();
    c.rotate(.2);
    c.drawOval(Rect.fromCenter(center: const Offset(0, 14), width: 44, height: 56), _g(const Rect.fromLTWH(-22, -14, 44, 56), const [Color(0xFFFFEB80), Color(0xFFF2B91F)]));
    c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-6, -30, 12, 32), const Radius.circular(6)), _f(const Color(0xFFF7CF3A)));
    c.drawCircle(const Offset(0, -32), 13, _f(const Color(0xFFFFE066)));
    for (var i = 0; i < 3; i++) {
      c.drawCircle(Offset(-6 + i * 6.0, -46 + (i == 1 ? -2 : 0)), 5, _f(const Color(0xFFE5222E)));
    }
    c.drawPath(Path()..addPolygon(const [Offset(10, -34), Offset(24, -30), Offset(10, -26)], true), _f(const Color(0xFFF08C00)));
    c.drawLine(const Offset(-5, -36), const Offset(1, -30), _s(const Color(0xFF222222), 2));
    c.drawLine(const Offset(1, -36), const Offset(-5, -30), _s(const Color(0xFF222222), 2));
    c.drawLine(const Offset(-8, 40), const Offset(-12, 50), _s(const Color(0xFFF08C00), 3));
    c.drawLine(const Offset(8, 40), const Offset(12, 50), _s(const Color(0xFFF08C00), 3));
    c.restore();
  }

  static void _glove(Canvas c) {
    final cuff = RRect.fromRectAndRadius(const Rect.fromLTWH(-22, 22, 44, 22), const Radius.circular(6));
    c.drawRRect(cuff, _g(cuff.outerRect, const [Color(0xFFFFFFFF), Color(0xFFD6D6D6)], begin: Alignment.topCenter, end: Alignment.bottomCenter));
    c.drawOval(Rect.fromCenter(center: const Offset(2, -6), width: 66, height: 58), _rg(const Offset(-10, -18), 46, const [Color(0xFFFF6B6B), Color(0xFFD01B24), Color(0xFF7E0B12)]));
    c.drawOval(Rect.fromCenter(center: const Offset(-26, 6), width: 22, height: 32), _f(const Color(0xFFB9151E)));
    c.drawArc(Rect.fromCenter(center: const Offset(4, -2), width: 44, height: 36), math.pi * .15, math.pi * .6, false, _s(const Color(0x55000000), 2.4));
    _shine(c, const Offset(-8, -24), 18, 9, .45);
  }

  static void _tea(Canvas c) {
    c.drawOval(Rect.fromCenter(center: const Offset(0, 38), width: 76, height: 16), _g(const Rect.fromLTWH(-38, 30, 76, 16), const [Color(0xFFFFFFFF), Color(0xFFD9D2C3)], begin: Alignment.topCenter, end: Alignment.bottomCenter));
    c.drawOval(Rect.fromCenter(center: const Offset(0, 38), width: 76, height: 16), _s(const Color(0xFFC9A24B), 1.6));
    final glass = Path()
      ..moveTo(-20, -40)
      ..quadraticBezierTo(-8, -6, -17, 34)
      ..lineTo(17, 34)
      ..quadraticBezierTo(8, -6, 20, -40)
      ..close();
    final tea = Path()
      ..moveTo(-17, -30)
      ..quadraticBezierTo(-8, -6, -16, 32)
      ..lineTo(16, 32)
      ..quadraticBezierTo(8, -6, 17, -30)
      ..close();
    c.drawPath(tea, _g(const Rect.fromLTWH(-17, -30, 34, 62), const [Color(0xFFE0532A), Color(0xFF9B2A0C)], begin: Alignment.topCenter, end: Alignment.bottomCenter));
    c.drawPath(glass, _s(const Color(0xDDFFFFFF), 2));
    c.drawLine(const Offset(-12, -28), const Offset(-8, 24), _s(const Color(0x66FFFFFF), 3));
    c.drawOval(Rect.fromCenter(center: const Offset(0, -30), width: 34, height: 6), _f(const Color(0x55FFE0B0)));
  }

  static void _coffee(Canvas c) {
    c.drawOval(Rect.fromCenter(center: const Offset(0, 30), width: 84, height: 18), _g(const Rect.fromLTWH(-42, 21, 84, 18), const [Color(0xFFFFFFFF), Color(0xFFD9D2C3)], begin: Alignment.topCenter, end: Alignment.bottomCenter));
    c.drawOval(Rect.fromCenter(center: const Offset(0, 30), width: 84, height: 18), _s(const Color(0xFFC9A24B), 2));
    c.drawArc(Rect.fromCenter(center: const Offset(26, 2), width: 22, height: 22), -math.pi / 2, math.pi, false, _s(const Color(0xFFF2EDE3), 5));
    final cup = Path()
      ..moveTo(-26, -18)
      ..lineTo(26, -18)
      ..quadraticBezierTo(24, 24, 0, 26)
      ..quadraticBezierTo(-24, 24, -26, -18)
      ..close();
    c.drawPath(cup, _g(const Rect.fromLTWH(-26, -18, 52, 44), const [Color(0xFFFFFFFF), Color(0xFFE4DED2)]));
    c.drawLine(const Offset(-25, -8), const Offset(25, -8), _s(const Color(0xFFC9A24B), 2.4));
    c.drawLine(const Offset(-22, 8), const Offset(22, 8), _s(const Color(0xFF2E9B8F), 2));
    c.drawOval(Rect.fromCenter(center: const Offset(0, -18), width: 52, height: 10), _f(const Color(0xFF3A1F10)));
    c.drawOval(Rect.fromCenter(center: const Offset(-4, -19), width: 30, height: 4), _f(const Color(0xFF7A4A28)));
  }

  static void _lips(Canvas c, Color col) {
    final up = Path()
      ..moveTo(-40, 0)
      ..cubicTo(-28, -22, -12, -22, 0, -10)
      ..cubicTo(12, -22, 28, -22, 40, 0)
      ..quadraticBezierTo(0, -2, -40, 0)
      ..close();
    final low = Path()
      ..moveTo(-40, 0)
      ..quadraticBezierTo(0, 4, 40, 0)
      ..cubicTo(26, 26, -26, 26, -40, 0)
      ..close();
    final p = _g(const Rect.fromLTWH(-40, -22, 80, 44), [Color.lerp(col, Colors.white, .25)!, col, Color.lerp(col, Colors.black, .35)!], begin: Alignment.topCenter, end: Alignment.bottomCenter);
    c.drawPath(up, p);
    c.drawPath(low, p);
    _shine(c, const Offset(-10, 10), 14, 5, .4);
  }

  /// Alev (yerinde titrer).
  static void _flame(Canvas c, double s, double t) {
    final w = math.sin(t * 40) * 3;
    final outer = Path()
      ..moveTo(0, 44 * s)
      ..cubicTo(-34 * s, 40 * s, -36 * s, 0, -12 * s + w, -20 * s)
      ..cubicTo(-14 * s, -2 * s, -2 * s, -6 * s, 2 * s + w, -46 * s)
      ..cubicTo(22 * s, -24 * s, 36 * s, 2 * s, 30 * s, 22 * s)
      ..cubicTo(26 * s, 38 * s, 14 * s, 44 * s, 0, 44 * s)
      ..close();
    c.drawPath(outer, _g(Rect.fromLTWH(-36 * s, -46 * s, 72 * s, 90 * s), const [Color(0xFFFFE14D), Color(0xFFFF8A1A), Color(0xFFE53912)], begin: Alignment.bottomCenter, end: Alignment.topCenter));
    final inner = Path()
      ..moveTo(0, 42 * s)
      ..cubicTo(-18 * s, 40 * s, -18 * s, 16 * s, -4 * s - w, 0)
      ..cubicTo(-2 * s, 10 * s, 6 * s, 8 * s, 6 * s - w, -12 * s)
      ..cubicTo(18 * s, 6 * s, 20 * s, 24 * s, 14 * s, 34 * s)
      ..cubicTo(10 * s, 40 * s, 6 * s, 42 * s, 0, 42 * s)
      ..close();
    c.drawPath(inner, _f(const Color(0xFFFFF3A8)));
  }

  static void _hands(Canvas c, double t) {
    final clap = math.sin(t * 50).abs() * .12;
    for (final side in const [-1.0, 1.0]) {
      c.save();
      c.translate(side * (12 - clap * 40), 4);
      c.rotate(side * (.38 - clap));
      final palm = RRect.fromRectAndRadius(const Rect.fromLTWH(-15, -10, 30, 38), const Radius.circular(12));
      c.drawRRect(palm, _g(palm.outerRect, const [Color(0xFFFFD7AE), Color(0xFFE5A56E)]));
      for (var i = 0; i < 4; i++) {
        final f = RRect.fromRectAndRadius(Rect.fromLTWH(-14 + i * 7.4, -34 + (i == 0 || i == 3 ? 6 : 0), 6.6, 28), const Radius.circular(3.3));
        c.drawRRect(f, _f(const Color(0xFFF7C597)));
      }
      c.save();
      c.translate(side * -14, 8);
      c.rotate(side * -.9);
      c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-4, -16, 8, 20), const Radius.circular(4)), _f(const Color(0xFFF2B985)));
      c.restore();
      c.restore();
    }
    for (var i = 0; i < 3; i++) {
      final a = -math.pi / 2 + (i - 1) * .5;
      c.drawLine(Offset(math.cos(a) * 34, math.sin(a) * 34 - 10), Offset(math.cos(a) * 44, math.sin(a) * 44 - 10), _s(const Color(0xFFFFD45A), 3));
    }
  }

  static void _cake(Canvas c, double t) {
    final b = RRect.fromRectAndRadius(const Rect.fromLTWH(-38, 4, 76, 32), const Radius.circular(6));
    c.drawRRect(b, _g(b.outerRect, const [Color(0xFFFFB3C8), Color(0xFFE76D96)], begin: Alignment.topCenter, end: Alignment.bottomCenter));
    final top = RRect.fromRectAndRadius(const Rect.fromLTWH(-26, -20, 52, 26), const Radius.circular(6));
    c.drawRRect(top, _g(top.outerRect, const [Color(0xFFFFF4E8), Color(0xFFF3D6BE)], begin: Alignment.topCenter, end: Alignment.bottomCenter));
    final drip = Path()..moveTo(-38, 8);
    for (var i = 0; i < 6; i++) {
      final x = -38 + i * 12.66;
      drip.quadraticBezierTo(x + 6.33, 20 + (i % 2) * 4, x + 12.66, 8);
    }
    drip
      ..lineTo(38, 4)
      ..lineTo(-38, 4)
      ..close();
    c.drawPath(drip, _f(const Color(0xFFFFFBF6)));
    c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-42, 34, 84, 6), const Radius.circular(3)), _f(const Color(0xFFE0C08A)));
    for (var i = 0; i < 3; i++) {
      final x = -14 + i * 14.0;
      c.drawRect(Rect.fromLTWH(x - 2.5, -36, 5, 16), _f([const Color(0xFF6CE5FF), const Color(0xFFFFD45A), const Color(0xFF7CFF8A)][i]));
      c.save();
      c.translate(x, -42);
      c.scale(.18);
      _flame(c, 1, t + i);
      c.restore();
    }
  }

  static void _rocket(Canvas c, double t) {
    c.save();
    c.translate(0, 34);
    c.scale(.42 + .06 * math.sin(t * 60), .5);
    _flame(c, 1, t);
    c.restore();
    final body = Path()
      ..moveTo(0, -48)
      ..cubicTo(22, -30, 20, 10, 14, 26)
      ..lineTo(-14, 26)
      ..cubicTo(-20, 10, -22, -30, 0, -48)
      ..close();
    c.drawPath(Path()..addPolygon(const [Offset(-14, 6), Offset(-30, 30), Offset(-12, 24)], true), _f(const Color(0xFFD01B24)));
    c.drawPath(Path()..addPolygon(const [Offset(14, 6), Offset(30, 30), Offset(12, 24)], true), _f(const Color(0xFFD01B24)));
    c.drawPath(body, _g(const Rect.fromLTWH(-20, -48, 40, 74), const [Color(0xFFFFFFFF), Color(0xFFCAD3DD)]));
    final nose = Path()
      ..moveTo(0, -48)
      ..cubicTo(12, -40, 16, -32, 17, -26)
      ..lineTo(-17, -26)
      ..cubicTo(-16, -32, -12, -40, 0, -48)
      ..close();
    c.drawPath(nose, _f(const Color(0xFFE5222E)));
    c.drawCircle(const Offset(0, -8), 8, _f(const Color(0xFF8A96A3)));
    c.drawCircle(const Offset(0, -8), 6, _rg(const Offset(-2, -10), 7, const [Color(0xFF9FE8FF), Color(0xFF2F72E6)]));
  }

  static void _car(Canvas c) {
    final body = Path()
      ..moveTo(-48, 10)
      ..lineTo(-46, -2)
      ..quadraticBezierTo(-30, -8, -18, -10)
      ..quadraticBezierTo(-6, -24, 12, -24)
      ..quadraticBezierTo(26, -22, 34, -10)
      ..quadraticBezierTo(46, -8, 48, 2)
      ..lineTo(48, 12)
      ..close();
    c.drawPath(body.shift(const Offset(0, 4)), _f(const Color(0x40000000)));
    c.drawPath(body, _g(const Rect.fromLTWH(-48, -24, 96, 36), const [Color(0xFFFF5A4D), Color(0xFFC8141E), Color(0xFF7E0B12)], begin: Alignment.topCenter, end: Alignment.bottomCenter));
    final win = Path()
      ..moveTo(-12, -10)
      ..quadraticBezierTo(-2, -20, 12, -20)
      ..quadraticBezierTo(22, -19, 28, -10)
      ..close();
    c.drawPath(win, _g(const Rect.fromLTWH(-12, -20, 40, 10), const [Color(0xFFBFE9FF), Color(0xFF4A86B8)]));
    c.drawLine(const Offset(-40, 0), const Offset(42, 0), _s(const Color(0x55FFFFFF), 1.6));
    c.drawCircle(const Offset(44, 2), 3, _f(const Color(0xFFFFF3A8)));
    for (final x in const [-28.0, 28.0]) {
      c.drawCircle(Offset(x, 12), 11, _f(const Color(0xFF15131C)));
      c.drawCircle(Offset(x, 12), 5.5, _f(const Color(0xFFB8C0CC)));
    }
  }

  static void _unicorn(Canvas c) {
    final head = Path()
      ..moveTo(-14, 40)
      ..quadraticBezierTo(-22, 0, -8, -20)
      ..quadraticBezierTo(8, -34, 26, -18)
      ..quadraticBezierTo(40, -4, 40, 8)
      ..quadraticBezierTo(38, 18, 26, 16)
      ..quadraticBezierTo(12, 14, 14, 40)
      ..close();
    c.drawPath(head, _g(const Rect.fromLTWH(-22, -34, 62, 74), const [Color(0xFFFFFFFF), Color(0xFFE7E2F5)]));
    c.drawPath(head, _s(const Color(0xFFB9B0D6), 1.6));
    const mane = [Color(0xFFFF5A7A), Color(0xFFFFB14D), Color(0xFFFFE14D), Color(0xFF7CFF8A), Color(0xFF6CB8FF), Color(0xFFB48CFF)];
    for (var i = 0; i < mane.length; i++) {
      c.drawArc(Rect.fromCenter(center: Offset(-12 - i * 1.5, -2 + i * 7.0), width: 26, height: 22), math.pi * .5, math.pi, false, _s(mane[i], 6));
    }
    final horn = Path()..addPolygon(const [Offset(0, -26), Offset(10, -26), Offset(-2, -54)], true);
    c.drawPath(horn, _g(const Rect.fromLTWH(-2, -54, 12, 28), const [Color(0xFFFFF0A8), Color(0xFFE3B341)]));
    for (var i = 0; i < 3; i++) {
      c.drawLine(Offset(1 + i * 1.0, -30 - i * 7.0), Offset(8 - i * 2.0, -33 - i * 7.0), _s(const Color(0xFFB07A12), 1.2));
    }
    c.drawCircle(const Offset(14, -8), 3.4, _f(const Color(0xFF1C1A26)));
    c.drawCircle(const Offset(15, -9), 1, _f(const Color(0xFFFFFFFF)));
    c.drawCircle(const Offset(34, 8), 1.8, _f(const Color(0xFF9A8FC4)));
    c.drawCircle(const Offset(22, 4), 4, _f(const Color(0x55FF8FB5)));
  }

  static void _dragon(Canvas c, double t) {
    final flap = math.sin(t * 30) * .25;
    c.save();
    c.translate(-2, -6);
    c.rotate(-.5 + flap);
    c.drawPath(Path()..addPolygon(const [Offset(0, 0), Offset(-40, -30), Offset(-30, -6), Offset(-44, -4), Offset(-26, 8)], true), _f(const Color(0xFF1E8A4C)));
    c.restore();
    final body = Path()
      ..moveTo(-40, 30)
      ..quadraticBezierTo(-24, 6, -4, 10)
      ..quadraticBezierTo(14, 14, 16, -6)
      ..quadraticBezierTo(18, -22, 30, -26)
      ..lineTo(36, -18)
      ..quadraticBezierTo(26, -12, 26, 4)
      ..quadraticBezierTo(22, 26, -2, 24)
      ..quadraticBezierTo(-20, 22, -34, 40)
      ..close();
    c.drawPath(body, _g(const Rect.fromLTWH(-40, -26, 76, 66), const [Color(0xFF5BE38C), Color(0xFF1E8A4C)]));
    final head = Path()
      ..moveTo(22, -28)
      ..quadraticBezierTo(34, -40, 48, -30)
      ..lineTo(50, -22)
      ..quadraticBezierTo(40, -18, 36, -16)
      ..quadraticBezierTo(28, -14, 22, -28)
      ..close();
    c.drawPath(head, _f(const Color(0xFF3CC06F)));
    c.drawPath(Path()..addPolygon(const [Offset(28, -34), Offset(22, -46), Offset(32, -36)], true), _f(const Color(0xFFF2C14E)));
    c.drawCircle(const Offset(38, -30), 2.4, _f(const Color(0xFFFFE14D)));
    for (var i = 0; i < 5; i++) {
      final p = Offset(-28 + i * 10.0, 14 - i * 2.5);
      c.drawPath(Path()..addPolygon([p, p + const Offset(4, -8), p + const Offset(8, 0)], true), _f(const Color(0xFF14663A)));
    }
  }

  static void banknote(Canvas c) {
    final r = RRect.fromRectAndRadius(const Rect.fromLTWH(-44, -24, 88, 48), const Radius.circular(5));
    c.drawRRect(r.shift(const Offset(2, 3)), _f(const Color(0x40000000)));
    c.drawRRect(r, _g(r.outerRect, const [Color(0xFF9BE8A8), Color(0xFF3FAF5C)]));
    c.drawRRect(r.deflate(5), _s(const Color(0xFF1F7A3A), 1.6));
    c.drawCircle(Offset.zero, 13, _f(const Color(0xFFD8F5DD)));
    final tp = TextPainter(text: const TextSpan(text: '₺', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: Color(0xFF1F7A3A))), textDirection: TextDirection.ltr)..layout();
    tp.paint(c, Offset(-tp.width / 2, -tp.height / 2));
  }

  static void coin(Canvas c) {
    c.drawCircle(const Offset(2, 3), 36, _f(const Color(0x40000000)));
    c.drawCircle(Offset.zero, 36, _g(const Rect.fromLTWH(-36, -36, 72, 72), const [Color(0xFFFFF0A8), Color(0xFFF2C14E), Color(0xFFA86F0A)]));
    c.drawCircle(Offset.zero, 27, _s(const Color(0xFFB98315), 3));
    c.drawPath(star(5, 15, 6.5), _f(const Color(0xFFFFF6CC)));
    _shine(c, const Offset(-14, -16), 14, 8, .45);
  }

  /// Duman bulutu (bombadan sonra, egzozda).
  static void smoke(Canvas c, double t) {
    final rnd = math.Random(11);
    for (var i = 0; i < 7; i++) {
      final o = Offset(rnd.nextDouble() * 60 - 30, rnd.nextDouble() * 40 - 20 - t * 10);
      c.drawCircle(o, 16 + rnd.nextDouble() * 12, Paint()
        ..color = Color.lerp(const Color(0xFF6B6774), const Color(0xFFB8B4BF), rnd.nextDouble())!.withValues(alpha: .75)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4));
    }
  }

  // ───── Yöresel hediyeler (madde 10): her biri kendi çizimiyle ─────

  static void _davul(Canvas c) {
    _shadow(c, 40, 70);
    // Gövde: kırmızı-altın çizgili silindir, iki yanda deri.
    final body = Rect.fromCenter(center: const Offset(0, 6), width: 84, height: 54);
    c.drawRRect(RRect.fromRectAndRadius(body, const Radius.circular(10)), _g(body, const [Color(0xFFD23A2A), Color(0xFF7E1510)], begin: Alignment.topCenter, end: Alignment.bottomCenter));
    for (var i = -2; i <= 2; i++) {
      final x = i * 16.0;
      c.drawLine(Offset(x - 8, -20), Offset(x + 8, 32), _s(const Color(0xFFF2C14E), 3));
    }
    c.drawOval(Rect.fromCenter(center: const Offset(-42, 6), width: 16, height: 56), _rg(const Offset(-42, 0), 30, const [Color(0xFFFFF4DA), Color(0xFFE2C79A)]));
    c.drawOval(Rect.fromCenter(center: const Offset(-42, 6), width: 16, height: 56), _s(const Color(0xFF6B3A1E), 3));
    c.drawOval(Rect.fromCenter(center: const Offset(42, 6), width: 16, height: 56), _rg(const Offset(42, 0), 30, const [Color(0xFFFFF4DA), Color(0xFFE2C79A)]));
    c.drawOval(Rect.fromCenter(center: const Offset(42, 6), width: 16, height: 56), _s(const Color(0xFF6B3A1E), 3));
    // Tokmak ve çubuk.
    c.save();
    c.translate(-18, -30);
    c.rotate(-.7);
    c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-3, -34, 6, 40), const Radius.circular(3)), _f(const Color(0xFF8A5A2B)));
    c.drawCircle(const Offset(0, -36), 9, _rg(const Offset(-3, -39), 12, const [Color(0xFFFFE9B0), Color(0xFFB98A4E)]));
    c.restore();
    c.save();
    c.translate(26, -28);
    c.rotate(.55);
    c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-2, -36, 4, 42), const Radius.circular(2)), _f(const Color(0xFFC79A5A)));
    c.restore();
    _shine(c, const Offset(-14, -8), 26, 8, .25);
  }

  static void _zurna(Canvas c) {
    c.save();
    c.rotate(-.55);
    // Gövde: ince başlayıp kalınlaşan ahşap, ucunda geniş kalak.
    final path = Path()
      ..moveTo(-50, -5)
      ..lineTo(28, -8)
      ..quadraticBezierTo(44, -9, 52, -24)
      ..lineTo(52, 24)
      ..quadraticBezierTo(44, 9, 28, 8)
      ..lineTo(-50, 5)
      ..close();
    c.drawPath(path, _g(const Rect.fromLTWH(-50, -24, 102, 48), const [Color(0xFFC98B4A), Color(0xFF7A4A1E)], begin: Alignment.topCenter, end: Alignment.bottomCenter));
    c.drawLine(const Offset(52, -24), const Offset(52, 24), _s(const Color(0xFFF2C14E), 4));
    for (final x in const [-30.0, -18.0, -6.0, 6.0, 18.0]) {
      c.drawCircle(Offset(x, 0), 2.6, _f(const Color(0xFF3A1E0A)));
    }
    // Kamış ve sedef halka.
    c.drawRect(const Rect.fromLTWH(-62, -2.5, 12, 5), _f(const Color(0xFFE8D7A8)));
    c.drawCircle(const Offset(-50, 0), 6, _rg(const Offset(-52, -2), 7, const [Color(0xFFFFFFFF), Color(0xFFB7C6D9)]));
    c.restore();
    // Nota çıkıyor.
    _note(c, const Offset(26, -34), 1.0);
    _note(c, const Offset(40, -14), .7);
  }

  static void _whistle(Canvas c) {
    // Hakem düdüğü: yuvarlak hazne, ağızlık, ip halkası.
    _shadow(c, 34, 60);
    c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-6, -14, 50, 18), const Radius.circular(6)), _g(const Rect.fromLTWH(-6, -14, 50, 18), const [Color(0xFFFFE680), Color(0xFFC79A1E)], begin: Alignment.topCenter, end: Alignment.bottomCenter));
    c.drawCircle(const Offset(-10, 4), 28, _rg(const Offset(-20, -6), 36, const [Color(0xFFFFF2B0), Color(0xFFE8B730), Color(0xFF9A6A0E)]));
    c.drawOval(Rect.fromCenter(center: const Offset(4, -8), width: 14, height: 8), _f(const Color(0xFF5A3A08)));
    c.drawCircle(const Offset(-30, 22), 9, _s(const Color(0xFFE23A4A), 4));
    _shine(c, const Offset(-20, -8), 16, 9, .5);
    // Ses dalgaları.
    for (var i = 0; i < 3; i++) {
      c.drawArc(Rect.fromCircle(center: const Offset(44, -5), radius: 10.0 + i * 8), -.7, 1.4, false, _s(Colors.white.withValues(alpha: .8 - i * .2), 3));
    }
  }

  static void _kemence(Canvas c) {
    c.save();
    c.rotate(.18);
    // Armut gövde, uzun sap, üç tel, yay.
    final body = Path()
      ..moveTo(0, -30)
      ..cubicTo(26, -26, 30, 20, 0, 42)
      ..cubicTo(-30, 20, -26, -26, 0, -30)
      ..close();
    c.drawPath(body, _g(const Rect.fromLTWH(-30, -30, 60, 72), const [Color(0xFFB0662E), Color(0xFF5A2A0E)]));
    c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-5, -58, 10, 30), const Radius.circular(3)), _f(const Color(0xFF6B3A1E)));
    c.drawCircle(const Offset(-8, -50), 3, _f(const Color(0xFFF2C14E)));
    c.drawCircle(const Offset(8, -50), 3, _f(const Color(0xFFF2C14E)));
    c.drawCircle(const Offset(0, -56), 3, _f(const Color(0xFFF2C14E)));
    c.drawOval(Rect.fromCenter(center: const Offset(-9, 4), width: 5, height: 14), _f(const Color(0xFF2A1206)));
    c.drawOval(Rect.fromCenter(center: const Offset(9, 4), width: 5, height: 14), _f(const Color(0xFF2A1206)));
    for (final x in const [-3.0, 0.0, 3.0]) {
      c.drawLine(Offset(x, -50), Offset(x * 1.4, 34), _s(const Color(0xFFF4E6C0), 1));
    }
    c.restore();
    // Yay.
    c.save();
    c.rotate(-.55);
    c.drawArc(Rect.fromCenter(center: const Offset(0, 6), width: 110, height: 24), math.pi * 1.05, math.pi * .9, false, _s(const Color(0xFF8A5A2B), 4));
    c.drawLine(const Offset(-52, 4), const Offset(52, 4), _s(const Color(0xFFFFF4D6), 1.4));
    c.restore();
  }

  static void _tesbih(Canvas c) {
    // Halka şeklinde dizilmiş kehribar taneler + imame + püskül.
    const n = 22;
    for (var i = 0; i < n; i++) {
      final a = -math.pi / 2 + i / n * math.pi * 2;
      final p = Offset(math.cos(a) * 34, math.sin(a) * 26 - 6);
      c.drawCircle(p, 6.2, _rg(p - const Offset(2, 2), 8, const [Color(0xFFFFD27A), Color(0xFFD9822B), Color(0xFF8A4A10)]));
    }
    c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-5, 18, 10, 20), const Radius.circular(4)), _g(const Rect.fromLTWH(-5, 18, 10, 20), const [Color(0xFFFFD27A), Color(0xFF8A4A10)]));
    for (var i = -3; i <= 3; i++) {
      c.drawLine(const Offset(0, 38), Offset(i * 3.0, 56), _s(const Color(0xFFE23A4A), 2));
    }
    c.drawCircle(const Offset(0, 38), 4, _f(const Color(0xFFF2C14E)));
  }

  static void _fener(Canvas c, double t) {
    // Osmanlı feneri: kubbe, altın kafes, içinde titreyen alev.
    final glow = .7 + .3 * math.sin(t * math.pi * 10);
    c.drawCircle(const Offset(0, 6), 46, _rg(const Offset(0, 6), 46, [Color.fromRGBO(255, 190, 80, .45 * glow), const Color(0x00FFB050)]));
    c.drawLine(const Offset(0, -56), const Offset(0, -40), _s(const Color(0xFFB98A4E), 3));
    c.drawCircle(const Offset(0, -58), 5, _s(const Color(0xFFB98A4E), 2.5));
    final dome = Path()
      ..moveTo(-20, -28)
      ..quadraticBezierTo(0, -50, 20, -28)
      ..close();
    c.drawPath(dome, _f(const Color(0xFFC9963A)));
    final glass = Rect.fromCenter(center: const Offset(0, 4), width: 40, height: 60);
    c.drawRRect(RRect.fromRectAndRadius(glass, const Radius.circular(8)), _g(glass, [const Color(0xFFFFE9A8), Color.lerp(const Color(0xFFFF9A2A), const Color(0xFFFFC24A), glow)!], begin: Alignment.topCenter, end: Alignment.bottomCenter));
    final flame = Path()
      ..moveTo(0, -12)
      ..quadraticBezierTo(9, 6, 0, 16)
      ..quadraticBezierTo(-9, 6, 0, -12);
    c.drawPath(flame, _f(const Color(0xFFFFFBE8)));
    for (final x in const [-20.0, -7.0, 7.0, 20.0]) {
      c.drawLine(Offset(x, -26), Offset(x, 34), _s(const Color(0xFFB07A2A), 2.4));
    }
    c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-24, 32, 48, 8), const Radius.circular(3)), _f(const Color(0xFFC9963A)));
    c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-24, -30, 48, 6), const Radius.circular(3)), _f(const Color(0xFFC9963A)));
  }

  static void _maytap(Canvas c, double t) {
    // El maytabı: tel çubuk, ucunda yanan yıldız kıvılcımları.
    c.save();
    c.rotate(.5);
    c.drawLine(const Offset(0, 50), const Offset(0, -18), _s(const Color(0xFF9AA3AD), 3));
    c.drawLine(const Offset(0, -18), const Offset(0, -34), _s(const Color(0xFF5A5F66), 5));
    final rnd = math.Random(7);
    final tip = const Offset(0, -36);
    c.drawCircle(tip, 16, _rg(tip, 18, const [Color(0xFFFFFFFF), Color(0xFFFFE07A), Color(0x00FFB020)]));
    for (var i = 0; i < 26; i++) {
      final a = rnd.nextDouble() * math.pi * 2;
      final len = 14 + rnd.nextDouble() * 26 * (.6 + .4 * math.sin(t * 20 + i));
      final p0 = tip + Offset(math.cos(a), math.sin(a)) * 6;
      final p1 = tip + Offset(math.cos(a), math.sin(a)) * len;
      c.drawLine(p0, p1, _s(i % 3 == 0 ? const Color(0xFFFFFFFF) : const Color(0xFFFFD45A), 1.6));
      if (i % 4 == 0) c.drawCircle(p1, 2, _f(const Color(0xFFFFF4C0)));
    }
    c.restore();
  }

  static void _halay(Canvas c) {
    // Halay mendili: el ele üç figür, öndekinin elinde kırmızı mendil.
    const colors = [Color(0xFF2FBF7A), Color(0xFFFF8A1E), Color(0xFF4A7BFF)];
    for (var i = 0; i < 3; i++) {
      final x = -34.0 + i * 34;
      final col = colors[i];
      c.drawCircle(Offset(x, -24), 10, _f(const Color(0xFFFFD2A6)));
      c.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(x, 4), width: 22, height: 34), const Radius.circular(8)), _f(col));
      c.drawLine(Offset(x - 5, 20), Offset(x - 8, 42), _s(const Color(0xFF3A2A4A), 5));
      c.drawLine(Offset(x + 5, 20), Offset(x + 9, 40), _s(const Color(0xFF3A2A4A), 5));
      if (i < 2) c.drawLine(Offset(x + 10, -4), Offset(x + 24, -4), _s(const Color(0xFFFFD2A6), 4));
    }
    c.drawLine(const Offset(-44, -6), const Offset(-58, -30), _s(const Color(0xFFFFD2A6), 4));
    final hanky = Path()
      ..moveTo(-58, -30)
      ..lineTo(-74, -46)
      ..lineTo(-56, -50)
      ..close();
    c.drawPath(hanky, _f(const Color(0xFFE2283A)));
  }

  static void _note(Canvas c, Offset at, double k) {
    c.drawOval(Rect.fromCenter(center: at, width: 10 * k, height: 7 * k), _f(Colors.white));
    c.drawLine(at + Offset(4.5 * k, 0), at + Offset(4.5 * k, -16 * k), _s(Colors.white, 2 * k));
    c.drawLine(at + Offset(4.5 * k, -16 * k), at + Offset(10 * k, -11 * k), _s(Colors.white, 2 * k));
  }
}

/// Menüde ve rozette kullanılan küçük çizim.
class GiftArtIcon extends StatelessWidget {
  const GiftArtIcon(this.id, {super.key, this.size = 28});
  final String id;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: size,
        child: CustomPaint(painter: _IconPainter(id)),
      );
}

class _IconPainter extends CustomPainter {
  _IconPainter(this.id);
  final String id;

  @override
  void paint(Canvas canvas, Size size) => GiftArt.draw(canvas, id, size.center(Offset.zero), size.shortestSide);

  @override
  bool shouldRepaint(covariant _IconPainter old) => old.id != id;
}

/// Profildeki hediye İZİ. Avatar dairesinin içine çizilir ve dairenin
/// dışına asla taşmaz. Fırlatılanlar gerçek iz bırakır: terlik siyah
/// taban izi, bomba is ve duman, domates/yumurta/pasta lekesi, öpücük
/// ruj izi… [fade] 0..1 (süre bitimine doğru solar).
class GiftTracePainter extends CustomPainter {
  GiftTracePainter(this.ids, {this.fade = 1, this.t = 0});
  final List<String> ids;
  final double fade;
  final double t;

  static const traceIds = {'slipper', 'tomato', 'egg', 'pie', 'water', 'fish', 'rubber_chicken', 'punch', 'clown', 'bomb', 'plunger', 'censored_banana', 'kiss',
    'rolling_pin', 'pan', 'watermelon', 'cabbage', 'snowball', 'pillow', 'rubber_duck', 'smelly_sock', 'onion', 'mud'};

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.shortestSide / 2;
    final c = size.center(Offset.zero);
    canvas.save();
    canvas.clipPath(Path()..addOval(Rect.fromCircle(center: c, radius: r)));
    canvas.translate(c.dx, c.dy);
    final k = r / 50;
    canvas.scale(k);
    for (var i = 0; i < ids.length; i++) {
      final seed = ids[i].hashCode;
      canvas.save();
      // Aynı anda birden fazla iz: hafif farklı yerlere.
      canvas.translate(i == 0 ? 0 : (i.isOdd ? 12 : -12), i == 0 ? 0 : 8);
      // İzler avatarın büyük kısmını kaplasın (daire dışına zaten taşmaz).
      canvas.scale(i == 0 ? 1.55 : 1.3);
      _trace(canvas, ids[i], seed, fade);
      canvas.restore();
    }
    canvas.restore();
  }

  void _trace(Canvas c, String id, int seed, double a) {
    final rnd = math.Random(seed);
    Paint f(Color col, [double al = 1]) => Paint()..color = col.withValues(alpha: (col.a * al * a).clamp(0.0, 1.0));
    switch (id) {
      case 'slipper':
        // Siyah terlik tabanı izi (çapraz), tırtıklı.
        c.save();
        c.rotate(-.5);
        final sole = Path()
          ..addOval(Rect.fromCenter(center: const Offset(0, -12), width: 30, height: 36))
          ..addOval(Rect.fromCenter(center: const Offset(0, 16), width: 24, height: 30));
        c.drawPath(sole, f(const Color(0xFF15120F), .72)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.2));
        for (var i = 0; i < 7; i++) {
          c.drawLine(Offset(-10, -24 + i * 6.5), Offset(10, -24 + i * 6.5), Paint()
            ..color = const Color(0xFF6B5E52).withValues(alpha: .55 * a)
            ..strokeWidth = 1.6);
        }
        c.restore();
      case 'bomb':
        // Kurum: yüz kararır, kenarlar yanık, üstten duman tüter.
        c.drawCircle(Offset.zero, 50, Paint()
          ..shader = RadialGradient(colors: [const Color(0xFF1A1714).withValues(alpha: .55 * a), const Color(0xFF0D0B09).withValues(alpha: .85 * a)]).createShader(Rect.fromCircle(center: Offset.zero, radius: 50)));
        for (var i = 0; i < 9; i++) {
          c.drawCircle(Offset(rnd.nextDouble() * 70 - 35, rnd.nextDouble() * 70 - 35), 6 + rnd.nextDouble() * 10, f(const Color(0xFF050404), .6)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4));
        }
        for (var i = 0; i < 3; i++) {
          final q = (t * .5 + i / 3) % 1.0;
          c.drawCircle(Offset(-12 + i * 12.0 + math.sin(q * 6 + i) * 4, 10 - q * 60), 8 + q * 10, f(const Color(0xFF9C98A3), .55 * (1 - q))..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5));
        }
        c.drawCircle(const Offset(-14, -6), 4, f(const Color(0xFFFFFFFF), .85));
        c.drawCircle(const Offset(14, -6), 4, f(const Color(0xFFFFFFFF), .85));
      case 'tomato':
        _splat(c, rnd, f(const Color(0xFFD7261C), .85), seeds: f(const Color(0xFFFFE08A), .8));
      case 'egg':
        _splat(c, rnd, f(const Color(0xFFFBF6EA), .85));
        c.drawCircle(const Offset(3, 2), 10, f(const Color(0xFFFFB81F), .95));
        c.drawCircle(const Offset(0, -1), 3, f(const Color(0xFFFFFFFF), .7));
      case 'pie':
        _splat(c, rnd, f(const Color(0xFFFFF7EE), .9));
        c.drawCircle(const Offset(4, -6), 6, f(const Color(0xFFD7263A)));
      case 'water':
        c.drawCircle(Offset.zero, 50, f(const Color(0xFF4FB8FF), .18));
        for (var i = 0; i < 9; i++) {
          final o = Offset(rnd.nextDouble() * 70 - 35, rnd.nextDouble() * 70 - 35);
          c.drawOval(Rect.fromCenter(center: o, width: 5, height: 8), f(const Color(0xFFBFE8FF), .85));
          c.drawCircle(o + const Offset(-1, -2), 1.2, f(const Color(0xFFFFFFFF), .9));
        }
      case 'fish':
        c.save();
        c.rotate(.6);
        c.drawOval(Rect.fromCenter(center: Offset.zero, width: 70, height: 22), f(const Color(0xFF7FA79A), .35)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3));
        for (var i = 0; i < 6; i++) {
          c.drawArc(Rect.fromCenter(center: Offset(-20 + i * 8.0, 0), width: 9, height: 12), -math.pi / 2, math.pi, false, Paint()
            ..color = const Color(0xFFDDEFF0).withValues(alpha: .5 * a)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2);
        }
        c.restore();
      case 'rubber_chicken':
        for (var i = 0; i < 3; i++) {
          c.save();
          c.translate(rnd.nextDouble() * 50 - 25, rnd.nextDouble() * 40 - 20);
          c.rotate(rnd.nextDouble() * 3);
          c.drawOval(Rect.fromCenter(center: Offset.zero, width: 7, height: 20), f(const Color(0xFFFFE066), .95));
          c.drawLine(const Offset(0, -9), const Offset(0, 9), Paint()
            ..color = const Color(0xFFD9A50F).withValues(alpha: a)
            ..strokeWidth = 1);
          c.restore();
        }
      case 'punch':
        // Göz altı morluk.
        c.drawOval(Rect.fromCenter(center: const Offset(-15, 0), width: 26, height: 18), f(const Color(0xFF5B2A7A), .55)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4));
        c.drawOval(Rect.fromCenter(center: const Offset(-15, 0), width: 16, height: 10), f(const Color(0xFF3A1352), .45)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2));
      case 'clown':
        c.drawCircle(const Offset(0, 6), 11, f(const Color(0xFFE5222E)));
        c.drawCircle(const Offset(-3, 3), 3.5, f(const Color(0xFFFFFFFF), .75));
      case 'plunger':
        c.drawCircle(const Offset(0, -18), 13, Paint()
          ..color = const Color(0xFFE53935).withValues(alpha: .6 * a)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.5));
      case 'censored_banana':
        c.drawRect(const Rect.fromLTWH(-50, -10, 100, 14), f(const Color(0xFF000000), .92));
        final tp = TextPainter(text: TextSpan(text: 'SANSÜR', style: TextStyle(fontSize: 8, fontWeight: FontWeight.w900, letterSpacing: 1.6, color: Colors.white.withValues(alpha: a))), textDirection: TextDirection.ltr)..layout();
        tp.paint(c, Offset(-tp.width / 2, -3 - tp.height / 2 + 1));
      case 'rolling_pin':
        // Kafada şişlik + dönen yıldızlar.
        c.drawCircle(const Offset(6, -30), 15, f(const Color(0xFFE8826B), .85)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2));
        c.drawCircle(const Offset(2, -34), 5, f(const Color(0xFFFFFFFF), .55));
        _dizzy(c, a, const Color(0xFFFFD45A));
      case 'pan':
        // Tava izi: yüzde yuvarlak is halkası + sersemlik yıldızları.
        c.drawCircle(Offset.zero, 34, Paint()
          ..color = const Color(0xFF15120F).withValues(alpha: .45 * a)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 9
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3));
        c.drawCircle(Offset.zero, 30, f(const Color(0xFF15120F), .18));
        _dizzy(c, a, const Color(0xFFFFFFFF));
      case 'watermelon':
        _splat(c, rnd, f(const Color(0xFFE0263A), .85));
        for (var i = 0; i < 8; i++) {
          c.drawOval(Rect.fromCenter(center: Offset(rnd.nextDouble() * 40 - 20, rnd.nextDouble() * 34 - 17), width: 3.6, height: 5.4), f(const Color(0xFF1A1410), .9));
        }
        c.save();
        c.translate(-20, 24);
        c.rotate(-.4);
        c.drawArc(const Rect.fromLTWH(-16, -8, 32, 16), 0, math.pi, false, Paint()
          ..color = const Color(0xFF2E8B3A).withValues(alpha: .9 * a)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4);
        c.restore();
      case 'cabbage':
        for (var i = 0; i < 4; i++) {
          c.save();
          c.translate(rnd.nextDouble() * 56 - 28, rnd.nextDouble() * 50 - 25);
          c.rotate(rnd.nextDouble() * 3);
          c.drawOval(const Rect.fromLTWH(-12, -8, 24, 16), f(const Color(0xFF8CCB5A), .9));
          c.drawLine(const Offset(-10, 0), const Offset(10, 0), Paint()
            ..color = const Color(0xFFDDF5B0).withValues(alpha: .8 * a)
            ..strokeWidth = 1.2);
          c.restore();
        }
      case 'snowball':
        c.drawCircle(Offset.zero, 50, f(const Color(0xFFBFE4FF), .22));
        _splat(c, rnd, f(const Color(0xFFFFFFFF), .9));
        for (var i = 0; i < 6; i++) {
          final o = Offset(rnd.nextDouble() * 70 - 35, rnd.nextDouble() * 70 - 35);
          c.drawLine(o - const Offset(4, 0), o + const Offset(4, 0), Paint()..color = Colors.white.withValues(alpha: .8 * a)..strokeWidth = 1.2);
          c.drawLine(o - const Offset(0, 4), o + const Offset(0, 4), Paint()..color = Colors.white.withValues(alpha: .8 * a)..strokeWidth = 1.2);
        }
      case 'pillow':
        for (var i = 0; i < 6; i++) {
          c.save();
          c.translate(rnd.nextDouble() * 64 - 32, rnd.nextDouble() * 60 - 30);
          c.rotate(rnd.nextDouble() * 3);
          final fe = Path()
            ..moveTo(0, -11)
            ..quadraticBezierTo(6, 0, 0, 11)
            ..quadraticBezierTo(-6, 0, 0, -11);
          c.drawPath(fe, f(const Color(0xFFFFFFFF), .95));
          c.drawLine(const Offset(0, -11), const Offset(0, 13), Paint()..color = const Color(0xFFB7AACF).withValues(alpha: a)..strokeWidth = .9);
          c.restore();
        }
      case 'rubber_duck':
        c.drawCircle(Offset.zero, 50, f(const Color(0xFF4FB8FF), .14));
        c.save();
        c.translate(22, 18);
        c.scale(.32);
        c.saveLayer(const Rect.fromLTWH(-60, -60, 120, 120), Paint()..color = Color.fromRGBO(0, 0, 0, .9 * a));
        GiftArt._draw(c, 'rubber_duck', 0);
        c.restore();
        c.restore();
      case 'smelly_sock':
        // Yeşil koku dumanı + sinekler.
        c.drawCircle(Offset.zero, 50, f(const Color(0xFF7BD14A), .16));
        for (var i = 0; i < 3; i++) {
          final x = -18 + i * 18.0;
          final w = Path()..moveTo(x, 30);
          for (var k = 0; k < 4; k++) {
            w.quadraticBezierTo(x + (k.isEven ? 9 : -9), 24 - k * 14.0, x, 16 - k * 14.0);
          }
          c.drawPath(w, Paint()
            ..color = const Color(0xFF7BD14A).withValues(alpha: .75 * a)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3.2
            ..strokeCap = StrokeCap.round);
        }
        for (var i = 0; i < 3; i++) {
          final ang = t * 6 + i * 2.1;
          final o = Offset(math.cos(ang) * 26, math.sin(ang) * 18 - 16);
          c.drawCircle(o, 2.2, f(const Color(0xFF15131C)));
          c.drawOval(Rect.fromCenter(center: o + const Offset(-2, -2), width: 3, height: 2), f(const Color(0xFFFFFFFF), .7));
          c.drawOval(Rect.fromCenter(center: o + const Offset(2, -2), width: 3, height: 2), f(const Color(0xFFFFFFFF), .7));
        }
      case 'onion':
        // Gözyaşı çizgileri.
        for (final x in const [-15.0, 15.0]) {
          c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x - 2.5, -4, 5, 34), const Radius.circular(2.5)), f(const Color(0xFF7FD3FF), .8));
          c.drawOval(Rect.fromCenter(center: Offset(x, 34), width: 8, height: 11), f(const Color(0xFF7FD3FF), .9));
        }
        c.drawOval(Rect.fromCenter(center: const Offset(-15, -8), width: 16, height: 9), f(const Color(0xFFFF8FA0), .35));
        c.drawOval(Rect.fromCenter(center: const Offset(15, -8), width: 16, height: 9), f(const Color(0xFFFF8FA0), .35));
      case 'mud':
        _splat(c, rnd, f(const Color(0xFF5A3A1E), .88));
        for (var i = 0; i < 5; i++) {
          c.drawCircle(Offset(rnd.nextDouble() * 30 - 15, rnd.nextDouble() * 30 - 15), 3 + rnd.nextDouble() * 3, f(const Color(0xFF8A5E34), .6));
        }
      case 'kiss':
        c.save();
        c.translate(18, 14);
        c.rotate(-.35);
        c.scale(.36);
        c.saveLayer(const Rect.fromLTWH(-50, -30, 100, 60), Paint()..color = Color.fromRGBO(0, 0, 0, .8 * a));
        GiftArt._lips(c, const Color(0xFFD0103A));
        c.restore();
        c.restore();
    }
  }

  /// Başın üstünde dönen sersemlik yıldızları (t ile döner).
  void _dizzy(Canvas c, double a, Color col) {
    for (var i = 0; i < 4; i++) {
      final ang = t * 5 + i * math.pi / 2;
      final o = Offset(math.cos(ang) * 26, -30 + math.sin(ang) * 8);
      c.drawPath(GiftArt.star(5, 6, 2.6, at: o), Paint()..color = col.withValues(alpha: (.6 + .4 * math.sin(ang)).clamp(.2, 1.0) * a));
    }
  }

  void _splat(Canvas c, math.Random rnd, Paint p, {Paint? seeds}) {
    final path = Path();
    const n = 12;
    for (var i = 0; i <= n; i++) {
      final ang = i / n * math.pi * 2;
      final rr = 18 + rnd.nextDouble() * 12;
      final q = Offset(math.cos(ang) * rr, math.sin(ang) * rr);
      i == 0 ? path.moveTo(q.dx, q.dy) : path.quadraticBezierTo(math.cos(ang - .26) * 30, math.sin(ang - .26) * 30, q.dx, q.dy);
    }
    c.drawPath(path..close(), p);
    for (var i = 0; i < 3; i++) {
      final x = -12 + i * 12.0;
      final len = 10 + rnd.nextDouble() * 16;
      c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x - 2.5, 10, 5, 12 + len), const Radius.circular(2.5)), p);
    }
    for (var i = 0; i < 6; i++) {
      c.drawCircle(Offset(rnd.nextDouble() * 80 - 40, rnd.nextDouble() * 80 - 40), 2 + rnd.nextDouble() * 3, p);
    }
    if (seeds != null) {
      for (var i = 0; i < 6; i++) {
        c.drawOval(Rect.fromCenter(center: Offset(rnd.nextDouble() * 24 - 12, rnd.nextDouble() * 20 - 10), width: 4, height: 2.6), seeds);
      }
    }
  }

  @override
  bool shouldRepaint(covariant GiftTracePainter old) => old.fade != fade || old.t != t || old.ids.join() != ids.join();

}
