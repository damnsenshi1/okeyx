// Masanın yeni görünümü (sahibin onayladığı tasarım, 26.12.2026): ceviz masa
// kenarı, ince altın çizgi ve koyu lacivert, altın çerçeveli kutular.
// Yalnız görünüm: yerleşim, dokunma alanları ve oyun mantığı değişmez.
import 'package:flutter/material.dart';

/// İnce metal altın kenar (kutular, seri/çift alanı, ıstaka çerçevesi).
const tableGoldEdge = LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: [Color(0xFFF8DF9E), Color(0xFFC08A3A), Color(0xFF8A5B20), Color(0xFFE9C278)],
  stops: [0, .38, .68, 1],
);

const _ink = LinearGradient(
  begin: Alignment.topCenter,
  end: Alignment.bottomCenter,
  colors: [Color(0xFF1A2234), Color(0xFF0C1322), Color(0xFF070C18)],
  stops: [0, .5, 1],
);

/// Koyu lacivert, altın kenarlı masa kutusu.
class TablePlate extends StatelessWidget {
  const TablePlate({
    super.key,
    required this.child,
    this.padding = EdgeInsets.zero,
    this.radius = 14,
    this.width,
    this.height,
    this.borderColor,
    this.shadows,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final double? width;
  final double? height;

  /// Özel durum rengi (ör. açık mikrofon); verilmezse metal altın.
  final Color? borderColor;
  final List<BoxShadow>? shadows;

  @override
  Widget build(BuildContext context) => Container(
        width: width,
        height: height,
        padding: const EdgeInsets.all(1.5),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius + 1.5),
          color: borderColor,
          gradient: borderColor == null ? tableGoldEdge : null,
          boxShadow: shadows ?? const [BoxShadow(color: Color(0x80000000), blurRadius: 9, offset: Offset(0, 4))],
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(radius), gradient: _ink),
          child: Padding(padding: padding, child: child),
        ),
      );
}

/// Kutunun içi boş, yalnız altın çerçeve: altındaki (oyuncunun seçtiği)
/// kaplama aynen görünür.
class GoldOutline extends StatelessWidget {
  const GoldOutline({super.key, required this.radius, this.width = 1.6});
  final double radius;
  final double width;

  @override
  Widget build(BuildContext context) => IgnorePointer(child: CustomPaint(painter: _GoldOutlinePainter(radius, width), size: Size.infinite));
}

class _GoldOutlinePainter extends CustomPainter {
  const _GoldOutlinePainter(this.radius, this.width);
  final double radius;
  final double width;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(radius)).deflate(width / 2),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..shader = tableGoldEdge.createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant _GoldOutlinePainter old) => old.radius != radius || old.width != width;
}

/// Masanın ceviz kenarı: örtünün üstünde durur, ortası boştur. Oyuncunun
/// örtüsü (varsayılan ya da mağazadan) kenarın içinde aynen görünür.
class TableWoodEdge extends StatelessWidget {
  const TableWoodEdge({super.key, required this.thickness, required this.radius});
  final double thickness;
  final double radius;

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: RepaintBoundary(
          child: Stack(fit: StackFit.expand, children: [
            ClipPath(
              clipper: _EdgeClipper(thickness, radius),
              child: Stack(fit: StackFit.expand, children: [
                const ColoredBox(color: Color(0xFF3A2013)),
                Image.asset('assets/textures/walnut.jpg', fit: BoxFit.cover, filterQuality: FilterQuality.medium, gaplessPlayback: true, color: const Color(0xFF8A6A58), colorBlendMode: BlendMode.modulate, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
              ]),
            ),
            Padding(padding: EdgeInsets.all(thickness - 1), child: CustomPaint(painter: _InnerEdgePainter(radius))),
          ]),
        ),
      );
}

class _EdgeClipper extends CustomClipper<Path> {
  const _EdgeClipper(this.thickness, this.radius);
  final double thickness;
  final double radius;

  @override
  Path getClip(Size size) => Path()
    ..fillType = PathFillType.evenOdd
    ..addRect(Offset.zero & size)
    ..addRRect(RRect.fromRectAndRadius((Offset.zero & size).deflate(thickness), Radius.circular(radius)));

  @override
  bool shouldReclip(covariant _EdgeClipper old) => old.thickness != thickness || old.radius != radius;
}

class _InnerEdgePainter extends CustomPainter {
  const _InnerEdgePainter(this.radius);
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rr = RRect.fromRectAndRadius(rect, Radius.circular(radius));
    // Kenarın çuhaya düşen gölgesi.
    canvas.save();
    canvas.clipRRect(rr);
    canvas.drawRRect(
      rr.inflate(2),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 12
        ..color = const Color(0x73000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7),
    );
    canvas.restore();
    canvas.drawRRect(
      rr.deflate(.8),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..shader = tableGoldEdge.createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant _InnerEdgePainter old) => old.radius != radius;
}
