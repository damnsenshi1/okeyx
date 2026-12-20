import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../design/store_art.dart';
import 'gift_art.dart';

/// Bitiş (victory_fx) ve masa giriş (spawn_fx) efektleri. Masada ve
/// mağazadaki ÖNİZLE'de aynı çizim kullanılır: oyuncu ne gördüyse onu alır.
///
/// Akıcılık: parçacıklar bir kez resme çevrilir ve her karede tek
/// `drawAtlas` çağrısıyla çizilir (kare başına yüzlerce yol/gradyan
/// hesaplanmaz). Işık katmanları toplamalı (plus) karışımla parlar.
class CosmeticFxSpec {
  const CosmeticFxSpec(this.color, this.glyph, this.emblem, {this.accent});
  final Color color;
  final String glyph; // parçacık
  final String emblem; // ortadaki büyük çizim (bitiş)
  final Color? accent;

  Color get second => accent ?? Color.lerp(color, Colors.white, .45)!;

  static CosmeticFxSpec victory(String id) => switch (id) {
        'victory_fx_gold' => const CosmeticFxSpec(Color(0xFFFFC54D), 'coin', 'trophy', accent: Color(0xFFFFF1B8)),
        'victory_fx_mint' => const CosmeticFxSpec(Color(0xFF74F1C2), 'diamond', 'trophy', accent: Color(0xFFD8FFF0)),
        'victory_fx_neon' => const CosmeticFxSpec(Color(0xFF66E8FF), 'lightning', 'lightning', accent: Color(0xFFFF5CF0)),
        'victory_fx_rose' => const CosmeticFxSpec(Color(0xFFFF8FB5), 'rose', 'heart', accent: Color(0xFFFFD6E4)),
        'victory_fx_ice' => const CosmeticFxSpec(Color(0xFFA7EEFF), 'snow', 'diamond_ring', accent: Color(0xFFFFFFFF)),
        'victory_fx_ember' => const CosmeticFxSpec(Color(0xFFFF8955), 'fire', 'fire', accent: Color(0xFFFFD36B)),
        'victory_fx_crown' => const CosmeticFxSpec(Color(0xFFFFD76A), 'crown', 'crown', accent: Color(0xFFFFF4C9)),
        _ => const CosmeticFxSpec(Color(0xFFFFE08A), 'star4', 'trophy'),
      };

  static CosmeticFxSpec spawn(String id) => switch (id) {
        'spawn_fire' => const CosmeticFxSpec(Color(0xFFFF7A3D), 'fire', 'fire', accent: Color(0xFFFFD36B)),
        'spawn_lightning' => const CosmeticFxSpec(Color(0xFF66E8FF), 'lightning', 'lightning', accent: Color(0xFFE7FBFF)),
        'spawn_royal' => const CosmeticFxSpec(Color(0xFFE2B24A), 'crown', 'crown', accent: Color(0xFFFFF1B8)),
        _ => const CosmeticFxSpec(Color(0xFF3DFF9A), 'star4', 'trophy'),
      };
}

/// Parçacık resimleri (64 px, tek seferlik).
abstract final class _Sprites {
  static final Map<String, ui.Image> _cache = {};
  static const double px = 64;

  static ui.Image? of(String glyph, Color color) {
    final key = '$glyph:${color.toARGB32()}';
    final hit = _cache[key];
    if (hit != null) return hit;
    try {
      final rec = ui.PictureRecorder();
      final c = Canvas(rec);
      const o = Offset(px / 2, px / 2);
      // yumuşak hale
      c.drawCircle(o, px * .46, Paint()..shader = RadialGradient(colors: [color.withValues(alpha: .38), color.withValues(alpha: 0)]).createShader(Rect.fromCircle(center: o, radius: px * .46)));
      switch (glyph) {
        case 'fire' || 'lightning' || 'crown' || 'rose' || 'coin' || 'heart':
          GiftArt.draw(c, glyph == 'coin' ? 'coin' : glyph, o, px * .62);
        case 'diamond':
          final h = px * .3;
          c.drawPath(Path()..addPolygon([o + Offset(0, -h), o + Offset(h * .72, -h * .2), o + Offset(0, h), o + Offset(-h * .72, -h * .2)], true), Paint()..color = color);
          c.drawPath(Path()..addPolygon([o + Offset(0, -h), o + Offset(h * .72, -h * .2), o + Offset(0, -h * .1)], true), Paint()..color = Colors.white.withValues(alpha: .55));
          c.drawPath(Path()..addPolygon([o + Offset(-h * .72, -h * .2), o + Offset(0, -h * .1), o + Offset(0, h)], true), Paint()..color = Colors.black.withValues(alpha: .14));
        case 'snow':
          final p = Paint()
            ..color = Colors.white
            ..strokeWidth = 2.6
            ..strokeCap = StrokeCap.round;
          for (var i = 0; i < 6; i++) {
            final a = i * math.pi / 3;
            final e = Offset(math.cos(a), math.sin(a)) * px * .3;
            c.drawLine(o, o + e, p);
            c.drawLine(o + e * .6, o + e * .6 + Offset(math.cos(a + .7), math.sin(a + .7)) * px * .1, p);
            c.drawLine(o + e * .6, o + e * .6 + Offset(math.cos(a - .7), math.sin(a - .7)) * px * .1, p);
          }
          c.drawCircle(o, 3, Paint()..color = color);
        case 'dot':
          c.drawCircle(o, px * .16, Paint()..color = Colors.white);
        default: // star4
          c.drawPath(GiftArt.star(4, px * .34, px * .085, at: o), Paint()..color = color);
          c.drawPath(GiftArt.star(4, px * .2, px * .05, at: o), Paint()..color = Colors.white.withValues(alpha: .9));
      }
      final img = rec.endRecording().toImageSync(px.toInt(), px.toInt());
      if (_cache.length > 40) _cache.clear();
      _cache[key] = img;
      return img;
    } catch (_) {
      return null;
    }
  }
}

class CosmeticFx extends StatefulWidget {
  const CosmeticFx({super.key, required this.kind, required this.id, this.duration = const Duration(milliseconds: 2200), this.reduced = false, this.onEnd});
  final String kind; // victory | spawn
  final String id;
  final Duration duration;
  final bool reduced;
  final VoidCallback? onEnd;

  /// Mağaza/masa açılmadan önce parçacık resimlerini hazırla.
  static void warmUp() {
    for (final id in const ['victory_fx_classic', 'victory_fx_gold', 'victory_fx_mint', 'victory_fx_neon', 'victory_fx_rose', 'victory_fx_ice', 'victory_fx_ember', 'victory_fx_crown']) {
      final s = CosmeticFxSpec.victory(id);
      _Sprites.of(s.glyph, s.color);
      _Sprites.of('dot', s.second);
    }
    for (final id in const ['spawn_fire', 'spawn_lightning', 'spawn_royal']) {
      final s = CosmeticFxSpec.spawn(id);
      _Sprites.of(s.glyph, s.color);
      _Sprites.of('dot', s.second);
    }
  }

  @override
  State<CosmeticFx> createState() => _CosmeticFxState();
}

class _CosmeticFxState extends State<CosmeticFx> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: widget.reduced ? const Duration(milliseconds: 500) : widget.duration);

  @override
  void initState() {
    super.initState();
    _c.forward().whenComplete(() => widget.onEnd?.call());
  }

  @override
  void didUpdateWidget(covariant CosmeticFx old) {
    super.didUpdateWidget(old);
    if (old.id != widget.id) _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final spec = widget.kind == 'spawn' ? CosmeticFxSpec.spawn(widget.id) : CosmeticFxSpec.victory(widget.id);
    final particles = RepaintBoundary(
      child: CustomPaint(
        size: Size.infinite,
        painter: _CosmeticFxPainter(kind: widget.kind, spec: spec, anim: _c, seed: widget.id.hashCode, reduced: widget.reduced),
      ),
    );
    // Aralık 2026 paketi: görselli efektler (giriş halkası / zafer amblemi)
    // parçacıkların önünde büyüyüp parlayarak belirir, sonra söner.
    final art = storeArt(widget.id);
    if (art == null) return IgnorePointer(child: particles);
    final isSpawn = widget.kind == 'spawn';
    // Sahip bildirimi: "resim dönüyor, animasyon yok". Artık üç evreli gerçek
    // animasyon: GİRİŞ (efekte göre yukarıdan çarpma / dönerek büyüme /
    // aşağıdan yükselme + ışık patlaması ve şok halkası), BEKLEME (süzülme,
    // parlama, üstünden geçen ışık şeridi, arkada dönen ışık hüzmeleri),
    // ÇIKIŞ (büyüyüp ışıltıyla dağılma).
    final style = widget.id.hashCode.abs() % 3;
    return IgnorePointer(
      child: Stack(fit: StackFit.expand, children: [
        particles,
        AnimatedBuilder(
          animation: _c,
          builder: (context, child) {
            final v = widget.reduced ? .5 : _c.value;
            final enterT = (v / .26).clamp(0.0, 1.0);
            final exitT = v < .76 ? 0.0 : ((v - .76) / .24).clamp(0.0, 1.0);
            final holdT = ((v - .26) / .5).clamp(0.0, 1.0);
            final eIn = Curves.elasticOut.transform(enterT);
            final base = isSpawn ? 1.0 : .62;
            var dx = 0.0, dy = 0.0, rot = 0.0, scale = 1.0;
            switch (style) {
              case 0: // yukarıdan çarpma
                dy = (1 - Curves.bounceOut.transform(enterT)) * -260;
                scale = .9 + .1 * eIn;
              case 1: // dönerek büyüme
                rot = (1 - Curves.easeOutCubic.transform(enterT)) * -math.pi * 1.5;
                scale = .1 + .9 * eIn;
              default: // aşağıdan yükselme
                dy = (1 - Curves.easeOutBack.transform(enterT)) * 220;
                scale = .7 + .3 * eIn;
            }
            // Bekleme: süzülme + nefes
            dy += math.sin(holdT * math.pi * 3) * -6;
            scale *= 1 + math.sin(holdT * math.pi * 4) * .025;
            // Çıkış: büyüyüp sönme
            scale *= 1 + exitT * .35;
            final opacity = (enterT * 4).clamp(0.0, 1.0) * (1 - exitT);
            return Stack(fit: StackFit.expand, children: [
              CustomPaint(painter: _ArtFxBackdrop(enter: enterT, hold: holdT, exit: exitT, color: isSpawn ? const Color(0xFF7FE3FF) : const Color(0xFFFFD166))),
              Opacity(
                opacity: opacity,
                child: Transform.translate(
                  offset: Offset(dx, dy),
                  child: Transform.rotate(
                    angle: rot,
                    child: Transform.scale(
                      scale: scale,
                      child: Center(
                        child: FractionallySizedBox(
                          widthFactor: base * .95,
                          heightFactor: base * .95,
                          child: ShaderMask(
                            blendMode: BlendMode.srcATop,
                            // Üstünden geçen ışık şeridi (bekleme evresinde iki kez).
                            shaderCallback: (r) {
                              final sweep = (holdT * 2) % 1.0;
                              final x = -1.5 + sweep * 3;
                              return LinearGradient(
                                begin: Alignment(x - .35, -1),
                                end: Alignment(x + .35, 1),
                                colors: const [Color(0x00FFFFFF), Color(0x88FFFFFF), Color(0x00FFFFFF)],
                                stops: const [.35, .5, .65],
                              ).createShader(r);
                            },
                            child: child,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ]);
          },
          child: Image.asset(art, fit: BoxFit.contain, filterQuality: FilterQuality.medium, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
        ),
      ]),
    );
  }
}

/// Görselli efektin arka katmanı: giriş patlaması + şok halkası, bekleme
/// sırasında dönen ışık hüzmeleri, çıkışta dışa saçılan ışıltılar.
class _ArtFxBackdrop extends CustomPainter {
  _ArtFxBackdrop({required this.enter, required this.hold, required this.exit, required this.color});
  final double enter, hold, exit;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = math.min(size.width, size.height) * .5;
    // Giriş flaşı
    if (enter < 1) {
      canvas.drawCircle(c, r * (.2 + enter * .9), Paint()..color = Colors.white.withValues(alpha: (1 - enter) * .55));
      canvas.drawCircle(c, r * (.3 + enter * 1.1), Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6 * (1 - enter) + 1
        ..color = color.withValues(alpha: (1 - enter) * .9));
    }
    // Dönen ışık hüzmeleri
    final beamA = (enter.clamp(0.0, 1.0)) * (1 - exit) * .32;
    if (beamA > .01) {
      canvas.save();
      canvas.translate(c.dx, c.dy);
      canvas.rotate(hold * math.pi * .8);
      for (var i = 0; i < 12; i++) {
        final a = i * math.pi * 2 / 12;
        final path = Path()
          ..moveTo(0, 0)
          ..lineTo(math.cos(a - .09) * r * 1.2, math.sin(a - .09) * r * 1.2)
          ..lineTo(math.cos(a + .09) * r * 1.2, math.sin(a + .09) * r * 1.2)
          ..close();
        canvas.drawPath(path, Paint()
          ..shader = RadialGradient(colors: [color.withValues(alpha: beamA), color.withValues(alpha: 0)]).createShader(Rect.fromCircle(center: Offset.zero, radius: r * 1.2)));
      }
      canvas.restore();
    }
    // Çıkış ışıltıları
    if (exit > 0) {
      for (var i = 0; i < 16; i++) {
        final a = i * math.pi * 2 / 16 + i * .3;
        final p = c + Offset(math.cos(a), math.sin(a)) * r * (.4 + exit * .9);
        canvas.drawCircle(p, 3.2 * (1 - exit) + .5, Paint()..color = (i.isEven ? color : Colors.white).withValues(alpha: 1 - exit));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _ArtFxBackdrop old) => old.enter != enter || old.hold != hold || old.exit != exit;
}

class _Particle {
  _Particle(this.x, this.y, this.vx, this.vy, this.size, this.spin, this.delay, this.life, this.twinkle);
  final double x, y, vx, vy, size, spin, delay, life, twinkle;
}

class _CosmeticFxPainter extends CustomPainter {
  _CosmeticFxPainter({required this.kind, required this.spec, required this.anim, required this.seed, required this.reduced}) : super(repaint: anim) {
    final rnd = math.Random(seed);
    final n = reduced ? 10 : (kind == 'spawn' ? 26 : 56);
    for (var i = 0; i < n; i++) {
      if (kind == 'spawn') {
        // Giriş: avatarın arkasından yukarı süzülen parçacıklar + çevresel halka.
        final a = rnd.nextDouble() * math.pi * 2;
        _parts.add(_Particle(math.cos(a) * .32, .12 + math.sin(a) * .1, (rnd.nextDouble() - .5) * .18, -(.35 + rnd.nextDouble() * .45), .1 + rnd.nextDouble() * .09, (rnd.nextDouble() - .5) * 3, rnd.nextDouble() * .45, .45 + rnd.nextDouble() * .35, rnd.nextDouble()));
      } else {
        // Bitiş: ortadan patlayıp yerçekimiyle süzülen konfeti + yağmur.
        final burst = i < n * .45;
        final a = rnd.nextDouble() * math.pi * 2;
        final sp = .35 + rnd.nextDouble() * .55;
        _parts.add(burst
            ? _Particle(0, 0, math.cos(a) * sp, math.sin(a) * sp - .25, .055 + rnd.nextDouble() * .05, (rnd.nextDouble() - .5) * 6, rnd.nextDouble() * .08, .55 + rnd.nextDouble() * .3, rnd.nextDouble())
            : _Particle(rnd.nextDouble() * 1.1 - .55, -.62, (rnd.nextDouble() - .5) * .1, .55 + rnd.nextDouble() * .45, .045 + rnd.nextDouble() * .05, (rnd.nextDouble() - .5) * 5, .1 + rnd.nextDouble() * .4, .55 + rnd.nextDouble() * .3, rnd.nextDouble()));
      }
    }
  }

  final String kind;
  final CosmeticFxSpec spec;
  final Animation<double> anim;
  final int seed;
  final bool reduced;
  final List<_Particle> _parts = [];

  static double _seg(double t, double a, double b) => ((t - a) / (b - a)).clamp(0.0, 1.0);

  @override
  void paint(Canvas canvas, Size s) {
    final t = anim.value;
    final c = s.center(Offset.zero);
    final r = s.shortestSide / 2;
    final fade = t < .8 ? 1.0 : (1 - (t - .8) / .2).clamp(0.0, 1.0);
    if (fade <= 0) return;
    final add = Paint()..blendMode = BlendMode.plus;

    // 1) Yumuşak ışık hâlesi
    final glowA = (kind == 'spawn' ? .55 : .7) * Curves.easeOut.transform(_seg(t, 0, .2)) * fade;
    if (glowA > .01) {
      canvas.drawCircle(
          c,
          r,
          Paint()
            ..shader = RadialGradient(colors: [spec.color.withValues(alpha: glowA), spec.color.withValues(alpha: glowA * .25), spec.color.withValues(alpha: 0)], stops: const [0, .45, 1]).createShader(Rect.fromCircle(center: c, radius: r))
            ..blendMode = BlendMode.plus);
    }

    // 2) Dönen ışık huzmeleri (yalnız bitiş)
    if (kind != 'spawn' && !reduced) {
      final ra = Curves.easeOut.transform(_seg(t, .05, .35)) * fade * .5;
      if (ra > .01) {
        canvas.save();
        canvas.translate(c.dx, c.dy);
        canvas.rotate(t * 1.4);
        final rayPaint = Paint()
          ..shader = RadialGradient(colors: [spec.second.withValues(alpha: ra), spec.color.withValues(alpha: 0)]).createShader(Rect.fromCircle(center: Offset.zero, radius: r))
          ..blendMode = BlendMode.plus;
        for (var i = 0; i < 10; i++) {
          final a = i * math.pi / 5;
          final w = .09;
          canvas.drawPath(Path()..moveTo(0, 0)..lineTo(math.cos(a - w) * r, math.sin(a - w) * r)..lineTo(math.cos(a + w) * r, math.sin(a + w) * r)..close(), rayPaint);
        }
        canvas.restore();
      }
    }

    // 3) Şok dalgaları
    for (var ring = 0; ring < (reduced ? 1 : 3); ring++) {
      final p = _seg(t, ring * .1, ring * .1 + .55);
      if (p <= 0 || p >= 1) continue;
      final rr = r * (kind == 'spawn' ? .35 + p * .5 : .2 + p * .85);
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = (kind == 'spawn' ? 2.4 : 3.6) * (1 - p) + .6
        ..color = (ring.isEven ? spec.color : spec.second).withValues(alpha: (1 - p) * .9 * fade)
        ..blendMode = BlendMode.plus;
      if (kind == 'spawn') {
        // zeminde elips halka: avatarın etrafını sarar, yazının üstüne çıkmaz
        canvas.drawOval(Rect.fromCenter(center: c + Offset(0, r * .18), width: rr * 2, height: rr * .9), paint);
      } else {
        canvas.drawCircle(c, rr, paint);
      }
    }

    // 4) Parçacıklar — tek drawAtlas
    final img = _Sprites.of(spec.glyph, spec.color);
    final dot = _Sprites.of('dot', spec.second);
    if (img != null) {
      final xf = <RSTransform>[];
      final cols = <Color>[];
      final dxf = <RSTransform>[];
      final dcols = <Color>[];
      for (final p in _parts) {
        final lt = ((t - p.delay) / p.life).clamp(0.0, 1.0);
        if (lt <= 0 || lt >= 1) continue;
        final e = Curves.easeOutCubic.transform(lt);
        double x, y;
        if (kind == 'spawn') {
          x = p.x + p.vx * e + math.sin((lt + p.twinkle) * 9) * .03;
          y = p.y + p.vy * e;
        } else {
          x = p.x + p.vx * e;
          y = p.y + p.vy * e + (p.y < -.5 ? 0 : .55 * lt * lt); // patlayanlara yerçekimi
        }
        final a = (lt < .15 ? lt / .15 : (1 - (lt - .7) / .3).clamp(0.0, 1.0)) * fade;
        final tw = .75 + .25 * math.sin((lt * 14) + p.twinkle * 6);
        final size = p.size * r * 2 * (kind == 'spawn' ? (1 - lt * .35) : 1);
        final scale = size / _Sprites.px * tw;
        final pos = c + Offset(x * r, y * r);
        xf.add(RSTransform.fromComponents(rotation: p.spin * lt, scale: scale, anchorX: _Sprites.px / 2, anchorY: _Sprites.px / 2, translateX: pos.dx, translateY: pos.dy));
        cols.add(Color.fromRGBO(255, 255, 255, a.clamp(0.0, 1.0)));
        if (dot != null && p.twinkle > .55) {
          dxf.add(RSTransform.fromComponents(rotation: 0, scale: scale * .45, anchorX: _Sprites.px / 2, anchorY: _Sprites.px / 2, translateX: pos.dx - x * 6, translateY: pos.dy - (kind == 'spawn' ? -8 : 6)));
          dcols.add(Color.fromRGBO(255, 255, 255, (a * .8).clamp(0.0, 1.0)));
        }
      }
      if (dxf.isNotEmpty && dot != null) {
        canvas.drawAtlas(dot, dxf, List.filled(dxf.length, const Rect.fromLTWH(0, 0, _Sprites.px, _Sprites.px)), dcols, BlendMode.modulate, null, add);
      }
      if (xf.isNotEmpty) {
        canvas.drawAtlas(img, xf, List.filled(xf.length, const Rect.fromLTWH(0, 0, _Sprites.px, _Sprites.px)), cols, BlendMode.modulate, null, Paint()..filterQuality = FilterQuality.medium);
      }
    }

    // 5) Ortadaki amblem (yalnız bitiş; giriş efekti isim kartının üstüne binmesin)
    if (kind != 'spawn') {
      final pop = Curves.elasticOut.transform(_seg(t, .02, .5));
      final ea = (t < .75 ? 1.0 : (1 - (t - .75) / .25)).clamp(0.0, 1.0);
      if (pop > .01 && ea > .01) {
        final size = r * .78 * pop * (1 + .04 * math.sin(t * 18));
        GiftArt.draw(canvas, spec.emblem, c + Offset(0, -r * .04), size, opacity: ea, angle: math.sin(t * 6) * .05);
        // parıltı
        final g = _seg(t, .25, .45);
        if (g > 0 && g < 1) {
          canvas.save();
          canvas.translate(c.dx + size * .28, c.dy - size * .3);
          canvas.rotate(g * 2);
          canvas.drawPath(GiftArt.star(4, size * .18 * math.sin(g * math.pi), size * .03), Paint()
            ..color = Colors.white.withValues(alpha: .95)
            ..blendMode = BlendMode.plus);
          canvas.restore();
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _CosmeticFxPainter old) => old.spec != spec || old.kind != kind || old.seed != seed;
}
