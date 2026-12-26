import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../features/table/table_skin.dart';

/// Blender ile işlenmiş iki katlı gerçek ıstaka. Üç katman halinde çizilir:
/// arka pano → üst sıra taşları → orta dudak → alt sıra taşları → ön dudak.
/// Böylece taşların alt kenarı ahşap dudakların arkasında kalır ve taşlar
/// ıstakaya gerçekten oturmuş görünür.
///
/// Konumlar `rack_geo.json` çıktısından alınmıştır (görüntü oranları).
class RealRackGeometry {
  // Düz (önden) ıstaka, 101 Okey Plus oranı (14.12): her sıra taş boyu
  // kadar, altında ince bir raf çıtası. Taş rafı neredeyse tam doldurur, alt
  // kenarı çıtanın arkasında kalır (rafa oturmuş görünür). Bütün kaplamalarda
  // aynı ölçü; kaplamaların rengi/dokusu değişmez.
  //
  // Simetrik sıra (sahibin tasarımı 26.12): taşın üstünde ve altında eşit pay
  // var, taş çıtanın arkasına girmez, altındaki nokta tam görünür.
  static const double row0Top = .05, row0Bottom = .455;
  static const double row1Top = .54, row1Bottom = .945;
  static const double ledge0 = .488, ledge1 = .972;
  static const double left = .018, right = .982;
  static const double aspect = 6.05;
  static const double ledgeH = .052;
}

/// Scales a complete physical rack row into its safe width, including gaps.
double rackContentScale({
  required double availableWidth,
  required double slotContentWidth,
  required double leadingInset,
}) {
  if (!availableWidth.isFinite || !slotContentWidth.isFinite ||
      !leadingInset.isFinite || slotContentWidth <= 0) {
    return 0;
  }
  return ((availableWidth - leadingInset) / slotContentWidth)
      .clamp(0.0, 1.0)
      .toDouble();
}

/// Finds the nearest rack slot without querying render objects during a drag.
/// Taşı ıstakada hedef yuvaya koyar. Hedefteki taş aynı sıradaki en yakın
/// boşluğa kayar (önce sürüklenen taşın geldiği yöne). Sıra doluysa iki taş
/// yer değiştirir. İkisi de olmazsa null döner (çağıran ekleme kuralına düşer).
/// Sürüklerken canlı yer açma önizlemesi ve bırakma AYNI sonucu buradan alır.
List<String?>? swapIntoRackSlot(List<String?> base, String id, int from, int target, int columns) {
  if (target < 0 || target >= base.length || columns <= 0) return null;
  final next = List<String?>.from(base);
  if (from >= 0 && from < next.length) next[from] = null;
  final occupant = next[target];
  next[target] = id;
  if (occupant == null) return next;
  final rowStart = (target ~/ columns) * columns;
  final rowEnd = rowStart + columns - 1;
  final towardFrom = from >= 0 && from < target ? -1 : 1;
  for (var d = 1; d < columns; d++) {
    for (final dir in [towardFrom, -towardFrom]) {
      final i = target + dir * d;
      if (i < rowStart || i > rowEnd || i >= next.length) continue;
      if (next[i] == null) {
        next[i] = occupant;
        return next;
      }
    }
  }
  if (from >= 0 && from < next.length && next[from] == null) {
    next[from] = occupant;
    return next;
  }
  return null;
}

int nearestRackSlotIndex({
  required List<Rect> slotRects,
  required Offset globalOffset,
  required int rows,
  required int columns,
  double hitSlop = 5,
}) {
  if (rows <= 0 || columns <= 0 || slotRects.length != rows * columns) {
    return -1;
  }

  var best = -1;
  var bestDistance = double.infinity;
  for (var row = 0; row < rows; row++) {
    final start = row * columns;
    var low = 0;
    var high = columns;
    // Slot centers are monotonic within each laid-out rack row.
    while (low < high) {
      final mid = (low + high) ~/ 2;
      if (slotRects[start + mid].center.dx < globalOffset.dx) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }

    final left = low - 1;
    final right = low;
    if (left >= 0 && slotRects[start + left].inflate(hitSlop).contains(globalOffset)) {
      return start + left;
    }
    if (right < columns && slotRects[start + right].inflate(hitSlop).contains(globalOffset)) {
      return start + right;
    }
    for (final col in [left, right]) {
      if (col < 0 || col >= columns) continue;
      final rect = slotRects[start + col];
      final dx = rect.center.dx - globalOffset.dx;
      final dy = rect.center.dy - globalOffset.dy;
      final distance = dx * dx + dy * dy;
      if (distance < bestDistance) {
        bestDistance = distance;
        best = start + col;
      }
    }
  }
  return best;
}

/// Istaka kaplaması: tahta dokusu rengi ve raf renkleri.
class _RackSkin {
  const _RackSkin(this.filter, this.ledgeTop, this.ledgeBottom, this.edge,
      {this.texture = true, this.flat, this.flatGradient, this.grain = 0, this.metalCaps = false});
  final ColorFilter? filter;
  final Color ledgeTop, ledgeBottom, edge;
  final bool texture;
  final Color? flat;
  /// Düz kaplamada yukarıdan aşağı renkler (verilmezse [flat]'ten türetilir).
  final List<Color>? flatGradient;
  /// Düz kaplamanın üstüne çok hafif ahşap damarı (0 = yok).
  final double grain;
  /// Gümüş metal uç kapakları (yalnız varsayılan bal ıstaka; kaplamalar kendi kapağını korur).
  final bool metalCaps;
}

ColorFilter _mul(double r, double g, double b, {double add = 0, double sat = 1}) {
  final s = sat, i = 1 - s;
  const lr = .2126, lg = .7152, lb = .0722;
  return ColorFilter.matrix(<double>[
    (lr * i + s) * r, lg * i * r, lb * i * r, 0, add,
    lr * i * g, (lg * i + s) * g, lb * i * g, 0, add,
    lr * i * b, lg * i * b, (lb * i + s) * b, 0, add,
    0, 0, 0, 1, 0,
  ]);
}

_RackSkin _skinFor(String style) => switch (style) {
      'walnut' => _RackSkin(_mul(.78, .62, .5), const Color(0xFF8A5530), const Color(0xFF3E200E), const Color(0xFF2A1408)),
      'velvet' => const _RackSkin(null, Color(0xFFB9BCC2), Color(0xFF6F737B), Color(0xFF2E3036), texture: false, flat: Color(0xFF9A9DA5)),
      'sakura' => _RackSkin(_mul(1.15, .78, .85, add: 18, sat: .7), const Color(0xFFF2B8C6), const Color(0xFFB0647A), const Color(0xFF7A3A4C)),
      'bosphorus' => _RackSkin(_mul(.45, .95, 1.0, sat: .55), const Color(0xFF4FC9C4), const Color(0xFF136B6E), const Color(0xFF0B3F42)),
      // Obsidyen: volkan camı siyahı, altın kenar şeridi ve bakır alt çizgi (epik set).
      'obsidian' => _RackSkin(_mul(.20, .18, .27, sat: .45), const Color(0xFFE3B65C), const Color(0xFF17111F), const Color(0xFF8A5A22)),
      'neon' => _RackSkin(_mul(.35, .3, .75, sat: .4), const Color(0xFF7B5CFF), const Color(0xFF2A1A6E), const Color(0xFF00E5FF)),
      'royal' => _RackSkin(_mul(.95, .45, .35, sat: .9), const Color(0xFFF4CB6A), const Color(0xFFA0661E), const Color(0xFF5A0E12)),
      'ice' => _RackSkin(_mul(.85, 1.05, 1.2, add: 30, sat: .25), const Color(0xFFE8F6FF), const Color(0xFF8FB8D6), const Color(0xFF5E86A6)),
      'ember' => _RackSkin(_mul(1.1, .45, .25, sat: .9), const Color(0xFFFF9A4A), const Color(0xFF8A2A0E), const Color(0xFF3E0E04)),
      'emerald' => _RackSkin(_mul(.45, .95, .6, sat: .8), const Color(0xFF7FE0A8), const Color(0xFF1E6B45), const Color(0xFF0C3A24)),
      'rosegold' => _RackSkin(_mul(1.15, .78, .7, add: 18, sat: .7), const Color(0xFFFFC9B8), const Color(0xFFB0705E), const Color(0xFF6A3A30)),
      'ocean' => _RackSkin(_mul(.35, .75, 1.05, sat: .85), const Color(0xFF6FD6F2), const Color(0xFF1A5E86), const Color(0xFF0A2C48)),
      'cherry' => _RackSkin(_mul(.95, .5, .42, sat: .9), const Color(0xFFD9806A), const Color(0xFF6E2418), const Color(0xFF3A0E08)),
      'marble' => const _RackSkin(null, Color(0xFFF4F2EE), Color(0xFFB9B5AD), Color(0xFF8C887F), texture: false, flat: Color(0xFFE2DED6)),
      'classic' => _RackSkin(_mul(1.05, .82, .58, add: 10), const Color(0xFFF2B866), const Color(0xFFB0661F), const Color(0xFF6A3A12)),
      // Aralık 2026 paketi (görseller sahibin; ıstaka renk/doku olarak uygulanır).
      'mese' => _RackSkin(_mul(1.12, .92, .7, add: 16), const Color(0xFFF6D49A), const Color(0xFFC08A48), const Color(0xFF7A5226)),
      'ceviz_oyma' => _RackSkin(_mul(.7, .5, .36), const Color(0xFFE6B450), const Color(0xFF4A2812), const Color(0xFF2A1408)),
      'zumrut_kadife' => const _RackSkin(null, Color(0xFFE6B450), Color(0xFF0E4A30), Color(0xFF062A1B), texture: false, flat: Color(0xFF13603E)),
      'gumus' => const _RackSkin(null, Color(0xFFF2F6FA), Color(0xFF9AA6B2), Color(0xFF5BC8FF), texture: false, flat: Color(0xFFC8D0D8), metalCaps: true),
      'ejder' => _RackSkin(_mul(.22, .14, .14, sat: .5), const Color(0xFFE6B450), const Color(0xFF140A0A), const Color(0xFFC8322A)),
      // Varsayılan (14.12, 101 Okey Plus görünümü): pürüzsüz bal rengi ahşap,
      // iki rafa göre hafif tonlanan yüzey, çok ince damar, gümüş uç kapakları.
      _ => const _RackSkin(null, Color(0xFFFFE2A6), Color(0xFFB9761E), Color(0xFF9A5E14),
          texture: false,
          flat: Color(0xFFE79F33),
          flatGradient: [Color(0xFFF8BD5C), Color(0xFFEBA23A), Color(0xFFD98B24), Color(0xFFF0AC46), Color(0xFFDC9028)],
          grain: .10,
          metalCaps: true),
    };

/// Kozmetik ya da yerel tercih kimliğini işlenmiş ıstaka stiline çevirir.
/// Sunucu `loadout['rack']` değerini yalnızca sahip olunan eşyalar için
/// gönderir; varsayılan (rack_classic) ise yerel Ayarlar tercihi kullanılır.
String realRackStyle({String? equipped, String local = 'walnut'}) {
  const cosmetic = {
    'rack_walnut': 'walnut',
    'rack_sakura': 'sakura',
    'rack_bosphorus': 'bosphorus',
    'rack_obsidian': 'obsidian',
    'rack_neon': 'neon',
    'rack_royal': 'royal',
    'rack_ice': 'ice',
    'rack_ember': 'ember',
    'rack_marble': 'marble',
    'rack_velvet': 'velvet',
    'rack_emerald': 'emerald',
    'rack_rosegold': 'rosegold',
    'rack_ocean': 'ocean',
    'rack_cherry': 'cherry',
    'rack_mese': 'mese',
    'rack_ceviz': 'ceviz_oyma',
    'rack_zumrut_kadife': 'zumrut_kadife',
    'rack_gumus': 'gumus',
    'rack_ejder': 'ejder',
  };
  final e = (equipped ?? '').trim();
  if (cosmetic.containsKey(e)) return cosmetic[e]!;
  return switch (local) {
    'oak' => 'classic',
    'ebony' => 'obsidian',
    'walnut_wood' => 'walnut',
    'velvet' => 'velvet',
    // Varsayılan: açık bal rengi ahşap.
    _ => 'honey',
  };
}

class RealRack extends StatelessWidget {
  const RealRack({
    super.key,
    required this.style,
    required this.row0,
    required this.row1,
    this.active = false,
  });

  final String style;
  final Widget row0;
  final Widget row1;

  /// Sıra bende: ıstakanın arkasında yumuşak altın ışık.
  final bool active;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final w = c.maxWidth, h = c.maxHeight;
        final skin = _skinFor(style);
        Rect row(double top, double bottom) => Rect.fromLTRB(w * RealRackGeometry.left, h * top, w * RealRackGeometry.right, h * bottom);
        final r0 = row(RealRackGeometry.row0Top, RealRackGeometry.row0Bottom);
        final r1 = row(RealRackGeometry.row1Top, RealRackGeometry.row1Bottom);
        final lh = h * RealRackGeometry.ledgeH;
        Widget ledge(double bottom) => Positioned(
              left: 0,
              right: 0,
              top: h * bottom - lh * .55,
              height: lh,
              child: IgnorePointer(child: _Ledge(skin: skin)),
            );
        return Stack(clipBehavior: Clip.none, children: [
          // Gölge + sıra bende ışığı
          Positioned.fill(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 260),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                boxShadow: [
                  const BoxShadow(color: Color(0xAA000000), blurRadius: 20, offset: Offset(0, 10)),
                  // Sıra sende: yumuşak yeşil ışık (kalın altın parlama yerine).
                  if (active) const BoxShadow(color: Color(0x6634E7A0), blurRadius: 18, spreadRadius: 1),
                ],
              ),
            ),
          ),
          // Pano
          Positioned.fill(child: IgnorePointer(child: _Board(skin: skin))),
          Positioned.fromRect(rect: r0, child: row0),
          ledge(RealRackGeometry.ledge0),
          Positioned.fromRect(rect: r1, child: row1),
          ledge(RealRackGeometry.ledge1),
          // Altın çerçeve kaplamanın dışında durur; oyuncunun ıstakası değişmez.
          const Positioned(left: -2.5, top: -2.5, right: -2.5, bottom: -2.5, child: GoldOutline(radius: 14, width: 2)),
        ]);
      });
}

class _Board extends StatelessWidget {
  const _Board({required this.skin});
  final _RackSkin skin;

  @override
  Widget build(BuildContext context) {
    Widget base = skin.texture
        ? Image.asset('assets/textures/walnut.jpg', fit: BoxFit.cover, repeat: ImageRepeat.repeatX, filterQuality: FilterQuality.medium, gaplessPlayback: true,
            errorBuilder: (_, __, ___) => ColoredBox(color: skin.ledgeBottom))
        : skin.flatGradient != null
            ? DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: skin.flatGradient!, stops: const [0, .44, .5, .56, 1]),
                ),
              )
            : DecoratedBox(
            decoration: BoxDecoration(
              color: skin.flat,
              gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color.lerp(skin.flat, Colors.white, .08)!, skin.flat!, Color.lerp(skin.flat, Colors.black, .12)!]),
            ),
          );
    if (skin.filter != null) base = ColorFiltered(colorFilter: skin.filter!, child: base);
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Stack(fit: StackFit.expand, children: [
        base,
        // Düz kaplamada çok hafif ahşap damarı (gerçek tahta hissi, desen baskın değil)
        if (!skin.texture && skin.grain > 0)
          Opacity(
            opacity: skin.grain,
            child: ColorFiltered(
              colorFilter: _mul(1, 1, 1, sat: 0),
              child: Image.asset('assets/textures/walnut.jpg', fit: BoxFit.cover, repeat: ImageRepeat.repeatX, filterQuality: FilterQuality.medium, gaplessPlayback: true,
                  errorBuilder: (_, __, ___) => const SizedBox.shrink()),
            ),
          ),
        // Üstten ışık, alta doğru hafif gölge (pano hafif içe eğik)
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x33FFFFFF), Color(0x00FFFFFF), Color(0x26000000)], stops: [0, .45, 1]),
          ),
        ),
        // Kenar çerçevesi
        DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: skin.edge.withValues(alpha: skin.metalCaps ? .55 : .9), width: skin.metalCaps ? 1.2 : 2),
          ),
        ),
        // Uç kapakları (sol/sağ). Varsayılan bal ıstakada gümüş metal (Okey Plus
        // gibi); mağaza kaplamaları kendi renkli kapağını korur.
        if (skin.metalCaps) ...[
          const Align(alignment: Alignment.centerLeft, child: FractionallySizedBox(widthFactor: .016, heightFactor: 1, child: _MetalCap())),
          const Align(alignment: Alignment.centerRight, child: FractionallySizedBox(widthFactor: .016, heightFactor: 1, child: _MetalCap())),
        ] else ...[
          Align(alignment: Alignment.centerLeft, child: FractionallySizedBox(widthFactor: .012, heightFactor: 1, child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [skin.edge, skin.ledgeBottom]))))),
          Align(alignment: Alignment.centerRight, child: FractionallySizedBox(widthFactor: .012, heightFactor: 1, child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [skin.ledgeBottom, skin.edge]))))),
        ],
        // Pano üzerinde silik logo
        const Align(
          alignment: Alignment(0, -.62),
          child: Opacity(
            opacity: .10,
            child: Text('OKEYX', style: TextStyle(fontSize: 34, fontWeight: FontWeight.w900, letterSpacing: 8, color: Colors.black)),
          ),
        ),
      ]),
    );
  }
}

/// Gümüş uç kapağı: yatay metal parlaması + iki küçük perçin.
class _MetalCap extends StatelessWidget {
  const _MetalCap();

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(colors: [Color(0xFF7C7F84), Color(0xFFE9ECEF), Color(0xFFB4B8BD), Color(0xFF6E7176)], stops: [0, .38, .7, 1]),
        ),
        child: LayoutBuilder(builder: (context, c) {
          final d = math.min(c.maxWidth * .38, 4.0);
          Widget rivet() => Container(width: d, height: d, decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFF55585C)));
          return Column(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [rivet(), rivet()]);
        }),
      );
}

/// Taşların oturduğu raf: üst yüzü aydınlık, ön yüzü koyu, altına gölge düşer.
class _Ledge extends StatelessWidget {
  const _Ledge({required this.skin});
  final _RackSkin skin;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(6),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color.lerp(skin.ledgeTop, Colors.white, .25)!, skin.ledgeTop, skin.ledgeBottom, Color.lerp(skin.ledgeBottom, Colors.black, .35)!],
            stops: const [0, .22, .7, 1],
          ),
          boxShadow: const [BoxShadow(color: Color(0x88000000), blurRadius: 6, offset: Offset(0, 4))],
        ),
      );
}
