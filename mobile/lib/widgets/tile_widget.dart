import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/app_theme.dart';

class GameTile {
  final String id;
  final int number;
  final int colorIndex;
  final bool isJoker;
  final bool isFakeJoker;
  final bool faceDown;
  final bool useful;
  final bool turboStar;

  const GameTile({
    required this.id,
    required this.number,
    required this.colorIndex,
    this.isJoker = false,
    this.isFakeJoker = false,
    this.faceDown = false,
    this.useful = false,
    this.turboStar = false,
  });

  GameTile copyWith({bool? faceDown, bool? useful, bool? turboStar}) => GameTile(
        id: id,
        number: number,
        colorIndex: colorIndex,
        isJoker: isJoker,
        isFakeJoker: isFakeJoker,
        faceDown: faceDown ?? this.faceDown,
        useful: useful ?? this.useful,
        turboStar: turboStar ?? this.turboStar,
      );
}

/// Gerçekçi okey taşı: fildişi gövde, görünen kalınlık, oyulmuş rakam ve
/// altında oyulmuş nokta. Okey taşı köşede altın taşla, sahte okey işlenmiş
/// yoncayla gösterilir. Boyut, verilen alandan (genişlik/yükseklik) hesaplanır.
class TileWidget extends StatelessWidget {
  final GameTile tile;
  final String skinId;
  final bool lifted;
  /// Kolay okuma: rakamlar ~%18 daha büyük (Ayarlar > Istaka ve taş).
  final bool bigNumber;

  const TileWidget({super.key, required this.tile, this.skinId = 'tiles_ivory', this.lifted = false, this.bigNumber = false});

  static const List<Color> numberColors = [
    OkeyXColors.tileRed,
    OkeyXColors.tileBlue,
    OkeyXColors.tileBlack,
    OkeyXColors.tileYellow,
  ];

  /// Blender ile işlenmiş gerçek taş gövdeleri (assets/tiles). Rakam, nokta,
  /// okey taşı ve sahte okey bu gövdenin ön yüzüne oyma gibi çizilir.
  /// Koyu gövdeli setlerde de rakam gerçek renginde çizilir (siyah beyaza dönmez).
  static bool darkSkin(String skinId) => const {'tiles_neon', 'tiles_midnight', 'tiles_ember', 'tiles_carbon', 'tiles_obsidian', 'tiles_ceviz', 'tiles_yesil_neon', 'tiles_obsidyen_altin', 'tiles_zumrut_mermer'}.contains(skinId);
  static const List<Color> darkNumberColors = [Color(0xFFFF5D6C), Color(0xFF5CC2FF), Color(0xFFF4F1EA), Color(0xFFFFD23F)];

  /// Sahibin gönderdiği görsellerden çıkan mücevherli setler: altın çerçeve ve
  /// süsler gövdede, rakam çerçevenin içine altın kenarlı oturur.
  static bool artSkin(String skinId) => const {'tiles_ceviz', 'tiles_sedef', 'tiles_yesil_neon', 'tiles_obsidyen_altin', 'tiles_zumrut_mermer'}.contains(skinId);

  /// Mücevher rakam dolgusu (üst, alt) ve kenar rengi: kırmızı, mavi, siyah, sarı.
  static const List<(Color, Color, Color)> gemNumberColors = [
    (Color(0xFFFF4A4A), Color(0xFFC00D1A), Color(0xFFFFD873)),
    (Color(0xFF4C9DFF), Color(0xFF0B3FD6), Color(0xFFFFD873)),
    (Color(0xFF26262B), Color(0xFF000000), Color(0xFFFFD873)),
    (Color(0xFFFFE869), Color(0xFFFFB300), Color(0xFF6B3E00)),
  ];

  static String bodyAsset(String skinId) {
    final key = skinId.startsWith('tiles_') ? skinId.substring(6) : skinId;
    // Aralık 2026 paketi (sahibin gönderdiği görsellerden, rakamı temizlenmiş gövdeler):
    // ceviz, sedef, yesil_neon, obsidyen_altin, zumrut_mermer.
    const known = {'ivory', 'royal', 'marble', 'midnight', 'ember', 'carbon', 'neon', 'sakura', 'ice', 'bosphorus', 'jade', 'rosegold', 'lavender', 'obsidian', 'ceviz', 'sedef', 'yesil_neon', 'obsidyen_altin', 'zumrut_mermer'};
    return 'assets/tiles/blank_${known.contains(key) ? key : 'ivory'}.webp';
  }

  // Render geometrisi (240x360 görüntü): ön yüz x 9..231, y 29..353.
  static const double _faceLeft = 9 / 240, _faceRight = 231 / 240, _faceTop = 29 / 360, _faceBottom = 353 / 360;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final h = constraints.maxHeight.isFinite ? constraints.maxHeight : 62.0;
        final w = constraints.maxWidth.isFinite ? constraints.maxWidth : h * .68;
        // Sahip isteği 24.12.2026: koyu ve mücevherli kaplamada rakam, görsellerdeki
        // gibi altın kenarlı ve parlak dolgulu; siyah siyah kalır ama kenarıyla
        // net seçilir. Sarının kenarı bronzdur (sarı üstünde altın seçilmez).
        final art = artSkin(skinId);
        final gem = art || darkSkin(skinId) ? gemNumberColors[tile.colorIndex.clamp(0, 3).toInt()] : null;
        // Küçük taş (per panosu kalabalıkken): rakam taşın daha büyük kısmını
        // kaplar, sarı koyulaşır, nokta küçülür, okey yıldızı köşeye çekilir.
        // Sahip isteği 14.12: "rakam belli olsun, küçülünce görünmüyor".
        final compact = w < 22;
        final baseColor = numberColors[tile.colorIndex.clamp(0, numberColors.length - 1).toInt()];
        final color = compact && tile.colorIndex == 3 ? const Color(0xFFC86A00) : baseColor;
        final fl = w * _faceLeft, fr = w * (1 - _faceRight), ft = h * _faceTop, fb = h * (1 - _faceBottom);
        final faceW = w - fl - fr, faceH = h - ft - fb;
        final body = Image.asset(
          tile.faceDown ? 'assets/tiles/back.webp' : bodyAsset(skinId),
          fit: BoxFit.fill,
          gaplessPlayback: true,
          filterQuality: FilterQuality.medium,
          errorBuilder: (_, __, ___) => _fallbackBody(w, h, tile.faceDown),
        );
        return Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(w * .14),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: lifted ? .48 : .30),
                      blurRadius: lifted ? h * .30 : h * .08,
                      offset: Offset(0, lifted ? h * .22 : h * .05),
                    ),
                  ],
                ),
                child: body,
              ),
            ),
            if (!tile.faceDown)
              Positioned(
                left: fl,
                top: ft,
                width: faceW,
                height: faceH,
                child: tile.isFakeJoker
                    ? Padding(
                        padding: EdgeInsets.fromLTRB(faceW * .10, faceH * .12, faceW * .10, faceH * .22),
                        child: const CustomPaint(painter: _CloverPainter()),
                      )
                    : Stack(clipBehavior: Clip.none, alignment: Alignment.topCenter, children: [
                        Positioned(
                          top: faceH * (compact ? .03 : art ? .115 : bigNumber ? .07 : .10),
                          left: 0,
                          right: 0,
                          child: Center(
                            child: _UniformNumber(
                              text: '${tile.number}',
                              maxWidth: faceW * (compact ? .96 : art ? .76 : .90),
                              gem: gem,
                              style: TextStyle(
                                fontFamily: OkeyXFonts.number,
                                // Tek ve çift haneli sayılar AYNI yükseklikte:
                                // 10-13 küçültülmez, gerekirse yalnız yatayda daraltılır.
                                // Okunurluk (13.12): normal rakam .48 → .53; büyük rakam ayarı aynı kalır.
                                fontSize: compact ? math.min(faceH * .68, faceW * 1.05) : art ? faceH * (bigNumber ? .49 : .46) : math.min(faceH * (bigNumber ? .56 : .53), faceW * (bigNumber ? .92 : .86)),
                                height: 1,
                                letterSpacing: compact ? (tile.number >= 10 ? -.9 : -.4) : (tile.number >= 10 ? -1.4 : -.8),
                                color: color,
                                // Oyma: üst kenarda gölge, alt kenarda ışık.
                                shadows: compact
                                    // Küçükken oyma gölgesi rakamı bulandırır: yalnız ince bir ışık kenarı.
                                    ? const [Shadow(color: Color(0x99FFFFFF), offset: Offset(0, .5))]
                                    : const [
                                        Shadow(color: Color(0xCCFFFFFF), offset: Offset(0, 1.0)),
                                        Shadow(color: Color(0x59000000), offset: Offset(0, -.8), blurRadius: .6),
                                      ],
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          top: faceH * (compact ? .80 : art ? .615 : bigNumber ? .70 : .66),
                          child: _EngravedDot(gem: gem, size: compact ? (faceW * .17).clamp(2.2, 4.0).toDouble() : (faceW * (tile.useful ? .26 : .20)).clamp(3.5, 13.0).toDouble(), color: tile.useful ? const Color(0xFFFF2436) : color, glow: tile.useful),
                        ),
                      ]),
              ),
            if (!tile.faceDown && tile.isJoker && !tile.isFakeJoker)
              compact
                  // Küçük taşta yıldız rakamın üstüne binmesin: köşeden biraz dışarı taşar.
                  ? Positioned(right: -w * .16, top: -w * .16, child: _Gem(size: (w * .44).clamp(5.0, 9.0).toDouble()))
                  : Positioned(right: fr + faceW * .02, top: ft + faceH * .02, child: _Gem(size: (w * .24).clamp(7.0, 13.0).toDouble())),
            // Turbo yıldızı sağ üstte, rakamın ve renginin üstüne binmez. Yıldızdır, çarpı değil.
            if (!tile.faceDown && tile.turboStar)
              // Köşeye taşan küçük altın yıldız: rakamın üstüne binmez (eskiden sol üstte
              // rakamın ilk hanesini örtüyordu, "11" → "★1" gibi okunuyordu).
              // Sahip kararı: taşın İÇİNDE sağ üst köşe; dışarı taşmaz.
              compact
                  ? Positioned(right: -w * .16, top: -w * .16, child: _TurboStar(size: (w * .46).clamp(5.0, 9.0).toDouble()))
                  : Positioned(right: fr + faceW * .02, top: ft + faceH * .015, child: _TurboStar(size: (w * .26).clamp(8.0, 14.0))),
          ],
        );
      },
    );
  }

  /// Görsel yüklenemezse (ör. testlerde) basit fildişi gövde.
  Widget _fallbackBody(double w, double h, bool faceDown) {
    final radius = (w * .14).clamp(3.5, 10.0).toDouble();
    if (faceDown) return _back(w, h, radius);
    final skin = _skin(skinId);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: RadialGradient(center: const Alignment(-.45, -.75), radius: 1.25, colors: skin.face, stops: const [0, .45, 1]),
        border: Border.all(color: skin.edge.withValues(alpha: .55), width: .6),
      ),
    );
  }

  Widget _back(double w, double faceH, double radius) => DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          gradient: const RadialGradient(
            center: Alignment(-.45, -.75),
            radius: 1.3,
            colors: [Color(0xFF2F8F67), Color(0xFF1D6B4B), Color(0xFF114A33)],
          ),
          border: Border.all(color: const Color(0x33000000), width: .6),
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Positioned(
              left: w * .08,
              right: w * .08,
              top: faceH * .04,
              height: faceH * .28,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(radius),
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.white.withValues(alpha: .20), Colors.white.withValues(alpha: 0)],
                  ),
                ),
              ),
            ),
            Text(
              'X',
              style: TextStyle(
                fontFamily: OkeyXFonts.serif,
                fontWeight: FontWeight.w700,
                fontSize: (w * .34).clamp(7.0, 20.0).toDouble(),
                color: const Color(0x8CFFF0C8),
                height: 1,
              ),
            ),
          ],
        ),
      );
}

class _EngravedDot extends StatelessWidget {
  final double size;
  final Color color;
  /// İşlenebilir taş: oyuk parlak kırmızı yanar (yanıp sönmez).
  final bool glow;
  final (Color, Color, Color)? gem;
  const _EngravedDot({required this.size, required this.color, this.glow = false, this.gem});

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            center: const Alignment(0, .35),
            colors: [gem != null && !glow ? gem!.$1 : color, gem != null && !glow ? gem!.$2 : Color.lerp(color, Colors.black, .45) ?? color],
          ),
          border: gem == null ? null : Border.all(color: gem!.$3, width: (size * .16).clamp(.6, 1.8).toDouble()),
          boxShadow: [
            BoxShadow(color: gem == null ? const Color(0xE6FFFFFF) : const Color(0x99000000), offset: const Offset(0, .9)),
            if (glow) const BoxShadow(color: Color(0xCCFF2436), blurRadius: 6, spreadRadius: .5),
          ],
        ),
      );
}

class _Gem extends StatelessWidget {
  final double size;
  const _Gem({required this.size});

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: const RadialGradient(center: Alignment(-.3, -.4), colors: [Color(0xFFFFF2B8), Color(0xFFE0A52F), Color(0xFF8A5A14)]),
          border: Border.all(color: const Color(0xFFFFF6DC), width: 1.2),
          boxShadow: const [BoxShadow(color: Color(0xE6FFC85A), blurRadius: 8)],
        ),
      );
}

class _TurboStar extends StatelessWidget {
  final double size;
  const _TurboStar({required this.size});

  @override
  Widget build(BuildContext context) => SizedBox(width: size, height: size, child: const CustomPaint(painter: _TurboStarPainter()));
}

/// Premium turbo yıldızı: koyu kontur, altın degrade, parlama noktası, hafif ışık halesi.
class _TurboStarPainter extends CustomPainter {
  const _TurboStarPainter();

  Path _star(Offset c, double r) {
    final p = Path();
    for (var i = 0; i < 10; i++) {
      final a = -math.pi / 2 + i * math.pi / 5;
      final rr = i.isEven ? r : r * .48;
      final pt = c + Offset(math.cos(a) * rr, math.sin(a) * rr);
      i == 0 ? p.moveTo(pt.dx, pt.dy) : p.lineTo(pt.dx, pt.dy);
    }
    return p..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    canvas.drawCircle(c, r * 1.05, Paint()..shader = RadialGradient(colors: const [Color(0x88FFD54A), Color(0x00FFD54A)]).createShader(Rect.fromCircle(center: c, radius: r * 1.05)));
    final star = _star(c, r * .92);
    canvas.drawPath(star.shift(Offset(0, r * .08)), Paint()..color = const Color(0x66000000));
    canvas.drawPath(star, Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFFF4B8), Color(0xFFFFC83A), Color(0xFFD08A12)]).createShader(Rect.fromCircle(center: c, radius: r)));
    canvas.drawPath(star, Paint()..style = PaintingStyle.stroke..strokeWidth = math.max(.8, r * .12)..strokeJoin = StrokeJoin.round..color = const Color(0xFF5A3405));
    canvas.drawCircle(c + Offset(-r * .22, -r * .25), r * .14, Paint()..color = const Color(0xCCFFFFFF));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Sahte okey: taşa işlenmiş dört yapraklı yonca.
class _CloverPainter extends CustomPainter {
  const _CloverPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final s = math.min(size.width, size.height);
    final c = Offset(size.width / 2, size.height / 2);
    final r = s * .22;
    final fill = Paint()..color = const Color(0xFF1F6B3F);
    final rim = Paint()
      ..color = const Color(0x40000000)
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * .02;
    for (final d in const [Offset(0, -1), Offset(1, 0), Offset(0, 1), Offset(-1, 0)]) {
      final p = c + d * (r * 1.05);
      canvas.drawCircle(p.translate(0, s * .012), r, Paint()..color = const Color(0x99FFFFFF));
      canvas.drawCircle(p, r, fill);
      canvas.drawCircle(p, r, rim);
    }
    canvas.drawCircle(c, r * .42, Paint()..color = const Color(0xFFE9D9B0));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _TileSkinStyle {
  final List<Color> face;
  final List<Color> side;
  final Color edge;
  const _TileSkinStyle(this.face, this.side, this.edge);
}

_TileSkinStyle _skin(String id) => switch (id) {
      'tiles_royal' => const _TileSkinStyle([Color(0xFFFFFEF2), Color(0xFFFFF2C8), Color(0xFFE9CF8C)], [Color(0xFFD9B865), Color(0xFF8A6420)], Color(0xFFC9A042)),
      'tiles_marble' => const _TileSkinStyle([Color(0xFFFFFFFF), Color(0xFFF0F1F2), Color(0xFFCDD2D7)], [Color(0xFFB7BEC5), Color(0xFF726D81)], Color(0xFF9CA6AF)),
      'tiles_midnight' => const _TileSkinStyle([Color(0xFFF7FAFF), Color(0xFFE5EAF4), Color(0xFFBBC5D8)], [Color(0xFF8E9BB8), Color(0xFF483873)], Color(0xFF536A9A)),
      'tiles_ember' => const _TileSkinStyle([Color(0xFFFFFCF6), Color(0xFFFFE8CC), Color(0xFFE9B685)], [Color(0xFFD08E58), Color(0xFF8A4A1E)], Color(0xFFD96F32)),
      'tiles_jade' => const _TileSkinStyle([Color(0xFFEFFFF6), Color(0xFFCDEFDD), Color(0xFF9BD3B6)], [Color(0xFF7DBB9B), Color(0xFF2F6B4E)], Color(0xFF4E9A75)),
      'tiles_rosegold' => const _TileSkinStyle([Color(0xFFFFF4F0), Color(0xFFF6D6CC), Color(0xFFE2AFA0)], [Color(0xFFD49A8A), Color(0xFF8A4F42)], Color(0xFFC07A68)),
      'tiles_lavender' => const _TileSkinStyle([Color(0xFFF8F4FF), Color(0xFFE4DAFB), Color(0xFFC3B2EE)], [Color(0xFFA996DA), Color(0xFF5B4A8E)], Color(0xFF8A76C6)),
      'tiles_obsidian' => const _TileSkinStyle([Color(0xFF3A3350), Color(0xFF2A2440), Color(0xFF1A1630)], [Color(0xFF231E36), Color(0xFF0C0A16)], Color(0xFF4A4068)),
      'tiles_carbon' => const _TileSkinStyle([Color(0xFFF8F8F7), Color(0xFFE5E5E1), Color(0xFFB9BAB6)], [Color(0xFF8D9093), Color(0xFF3E4245)], Color(0xFF575B5F)),
      'tiles_sakura' => const _TileSkinStyle([Color(0xFFFFF6FA), Color(0xFFFBDDEA), Color(0xFFEFB6CF)], [Color(0xFFDE9BB8), Color(0xFF8E4A68)], Color(0xFFD07AA0)),
      'tiles_ice' => const _TileSkinStyle([Color(0xFFF6FDFF), Color(0xFFDDF3FB), Color(0xFFB4E0F0)], [Color(0xFF93C8DD), Color(0xFF3F7389)], Color(0xFF6FB2CC)),
      'tiles_bosphorus' => const _TileSkinStyle([Color(0xFFF4F8FF), Color(0xFFD9E6F8), Color(0xFFAFC6E8)], [Color(0xFF8AA7D2), Color(0xFF2E4D7C)], Color(0xFF5B80B5)),
      'tiles_sedef' => const _TileSkinStyle([Color(0xFFFFFFFF), Color(0xFFF3EEF6), Color(0xFFD9D2E6)], [Color(0xFFD8B45A), Color(0xFF8A6420)], Color(0xFFC9A042)),
      _ => const _TileSkinStyle([Color(0xFFFFFEF8), Color(0xFFF8F0DC), Color(0xFFECDFBF)], [Color(0xFFD8C599), Color(0xFF7B6640)], Color(0xFFB8A07A)),
    };


/// Sayıyı hep aynı yazı boyunda çizer; sığmazsa yalnız yatayda daraltır,
/// böylece 7 ile 12 aynı boyda görünür.
class _UniformNumber extends StatelessWidget {
  final String text;
  final TextStyle style;
  final double maxWidth;
  /// Dolgu (üst, alt) ve kenar rengi; null ise düz oyma rakam.
  final (Color, Color, Color)? gem;
  const _UniformNumber({required this.text, required this.style, required this.maxWidth, this.gem});

  @override
  Widget build(BuildContext context) {
    final tp = TextPainter(text: TextSpan(text: text, style: style), textDirection: TextDirection.ltr, maxLines: 1)..layout();
    final w = tp.width;
    final h = tp.height;
    tp.dispose();
    final sx = w > maxWidth && w > 0 ? maxWidth / w : 1.0;
    return SizedBox(
      width: maxWidth,
      height: h,
      child: OverflowBox(
        minWidth: 0,
        maxWidth: double.infinity,
        alignment: Alignment.center,
        child: Transform(
          alignment: Alignment.center,
          transform: Matrix4.diagonal3Values(sx, 1, 1),
          child: gem == null ? Text(text, maxLines: 1, softWrap: false, textAlign: TextAlign.center, style: style) : _gemText(gem!, h),
        ),
      ),
    );
  }

  Widget _gemText((Color, Color, Color) g, double h) {
    final size = style.fontSize ?? 20;
    // copyWith renk ve boyayı birlikte tutamaz; stil baştan kurulur.
    TextStyle paint(Paint p, [List<Shadow>? shadows]) => TextStyle(fontFamily: style.fontFamily, fontWeight: style.fontWeight, fontSize: size, height: style.height, letterSpacing: style.letterSpacing, foreground: p, shadows: shadows);
    final edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = (size * .13).clamp(1.2, 6.0).toDouble()
      ..strokeJoin = StrokeJoin.round
      ..color = g.$3;
    final fill = Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [g.$1, g.$2]).createShader(Rect.fromLTWH(0, h * .12, size * 2, h * .76));
    return Stack(children: [
      ExcludeSemantics(child: Text(text, maxLines: 1, softWrap: false, style: paint(edge, const [Shadow(color: Color(0xB3000000), offset: Offset(0, 1.2), blurRadius: 1.5)]))),
      Text(text, maxLines: 1, softWrap: false, style: paint(fill)),
    ]);
  }
}
