import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'okx_assets.dart';

/// Gerçek görseller gelene kadar kullanılan yer tutucular. Mümkün olduğunca
/// eldeki görselleri (slot sembolleri, köy sahnesi) kullanır; yoksa çizer.
abstract final class OkxPlaceholders {
  static Widget slot() => const _Trio([OkxAssets.seven, OkxAssets.seven, OkxAssets.seven]);
  static Widget scratch() => const CustomPaint(painter: _ScratchPainter(), size: Size.infinite);
  static Widget village() => ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: OkxArt('assets/fun/farm_scene.webp', fit: BoxFit.cover, placeholder: const CustomPaint(painter: _VillagePainter(), size: Size.infinite)),
      );
  static Widget privateTables() => OkxArt(OkxAssets.crown, placeholder: const Icon(Icons.workspace_premium_rounded, color: Color(0xFFFFD45A), size: 48));
  static Widget character() => const CustomPaint(painter: _CharacterPainter(), size: Size.infinite);
}

class _Trio extends StatelessWidget {
  final List<String> paths;
  const _Trio(this.paths);

  @override
  Widget build(BuildContext context) => Row(
        children: [
          for (final p in paths) Expanded(child: OkxArt(p, placeholder: const SizedBox.shrink())),
        ],
      );
}

class _ScratchPainter extends CustomPainter {
  const _ScratchPainter();
  @override
  void paint(Canvas canvas, Size s) {
    final side = math.min(s.width, s.height) * .86;
    canvas.save();
    canvas.translate(s.width / 2, s.height / 2);
    canvas.rotate(-.18);
    final r = RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: side * 1.1, height: side * .86), Radius.circular(side * .12));
    canvas.drawRRect(r.shift(const Offset(0, 4)), Paint()..color = const Color(0x66000000));
    canvas.drawRRect(r, Paint()..shader = const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFFFF1B0), Color(0xFFE9B748), Color(0xFFB67A1E)]).createShader(r.outerRect));
    canvas.drawRRect(r.deflate(side * .06), Paint()..style = PaintingStyle.stroke..strokeWidth = 2..color = const Color(0x99FFFFFF));
    // yonca
    final leaf = Paint()..color = const Color(0xFF1FA463);
    final lr = side * .14;
    for (var i = 0; i < 4; i++) {
      final a = i * math.pi / 2 + math.pi / 4;
      canvas.drawCircle(Offset(math.cos(a) * lr, math.sin(a) * lr), lr, leaf);
    }
    canvas.drawCircle(Offset.zero, lr * .55, Paint()..color = const Color(0xFF0D6A3E));
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _VillagePainter extends CustomPainter {
  const _VillagePainter();
  @override
  void paint(Canvas canvas, Size s) {
    final rect = Offset.zero & s;
    canvas.drawRect(rect, Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF7FD3FF), Color(0xFFBDEBFF), Color(0xFF6BC46B), Color(0xFF2F8A3E)], stops: [0, .45, .55, 1]).createShader(rect));
    final roof = Path()
      ..moveTo(s.width * .3, s.height * .55)
      ..lineTo(s.width * .5, s.height * .3)
      ..lineTo(s.width * .7, s.height * .55)
      ..close();
    canvas.drawRect(Rect.fromLTWH(s.width * .35, s.height * .55, s.width * .3, s.height * .25), Paint()..color = const Color(0xFFF6EBD3));
    canvas.drawPath(roof, Paint()..color = const Color(0xFFC2412F));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Lobi karakteri yer tutucusu: zarif bir siluet, elinde okey taşı, yanında
/// Türk çayı. Gerçek görsel `assets/okx/lobby/character.webp` olarak gelir.
class _CharacterPainter extends CustomPainter {
  const _CharacterPainter();
  @override
  void paint(Canvas canvas, Size s) {
    final w = s.width, h = s.height;
    final body = Paint()
      ..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xCC3A2C6E), Color(0xE61A1440)]).createShader(Offset.zero & s);
    final hair = Paint()..color = const Color(0xF0281A16);
    final skin = Paint()..color = const Color(0xFFE7B58F);
    final glow = Paint()
      ..shader = RadialGradient(colors: const [Color(0x55FFC870), Color(0x00FFC870)]).createShader(Rect.fromCircle(center: Offset(w * .45, h * .35), radius: w * .7));
    canvas.drawCircle(Offset(w * .45, h * .35), w * .7, glow);
    // saç arka
    canvas.drawOval(Rect.fromCenter(center: Offset(w * .45, h * .28), width: w * .42, height: h * .36), hair);
    // gövde (elbise)
    final dress = Path()
      ..moveTo(w * .22, h)
      ..quadraticBezierTo(w * .18, h * .52, w * .34, h * .42)
      ..lineTo(w * .56, h * .42)
      ..quadraticBezierTo(w * .74, h * .52, w * .70, h)
      ..close();
    canvas.drawPath(dress, body);
    // boyun + yüz
    canvas.drawRect(Rect.fromLTWH(w * .41, h * .3, w * .08, h * .12), skin);
    canvas.drawOval(Rect.fromCenter(center: Offset(w * .45, h * .25), width: w * .2, height: h * .17), skin);
    // ön saç
    canvas.drawArc(Rect.fromCenter(center: Offset(w * .45, h * .22), width: w * .26, height: h * .18), math.pi, math.pi, true, hair);
    // kol ve taş
    final arm = Path()
      ..moveTo(w * .56, h * .45)
      ..quadraticBezierTo(w * .72, h * .5, w * .7, h * .34)
      ..lineTo(w * .74, h * .33)
      ..quadraticBezierTo(w * .78, h * .52, w * .58, h * .54)
      ..close();
    canvas.drawPath(arm, skin);
    final tile = RRect.fromRectAndRadius(Rect.fromLTWH(w * .66, h * .17, w * .13, h * .16), Radius.circular(w * .02));
    canvas.drawRRect(tile.shift(const Offset(2, 3)), Paint()..color = const Color(0x66000000));
    canvas.drawRRect(tile, Paint()..color = const Color(0xFFFFF7E6));
    final tp = TextPainter(text: TextSpan(text: '1', style: TextStyle(fontSize: h * .1, fontWeight: FontWeight.w900, color: const Color(0xFFE5392F))), textDirection: TextDirection.ltr)..layout();
    tp.paint(canvas, Offset(tile.center.dx - tp.width / 2, tile.top + h * .015));
    // çay bardağı
    final tx = w * .1, ty = h * .78;
    canvas.drawOval(Rect.fromCenter(center: Offset(tx, ty + h * .1), width: w * .2, height: h * .035), Paint()..color = const Color(0xFFE9E2D6));
    final glass = Path()
      ..moveTo(tx - w * .045, ty - h * .02)
      ..quadraticBezierTo(tx - w * .02, ty + h * .04, tx - w * .04, ty + h * .09)
      ..lineTo(tx + w * .04, ty + h * .09)
      ..quadraticBezierTo(tx + w * .02, ty + h * .04, tx + w * .045, ty - h * .02)
      ..close();
    canvas.drawPath(glass, Paint()..color = const Color(0xE6A3240E));
    canvas.drawPath(glass, Paint()..style = PaintingStyle.stroke..strokeWidth = 1.2..color = const Color(0x99FFFFFF));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
