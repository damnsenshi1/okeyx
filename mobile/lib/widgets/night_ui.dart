// Boğaz gecesi görünümü (sahibin onayladığı tasarım, 26.12.2026): giriş,
// ayarlar ve masa kurma ekranlarının ortak parçaları.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/app_theme.dart';

abstract final class Night {
  static const base = Color(0xFF020C1D);
  static const panel = Color(0xE0091934);
  static const field = Color(0xFF0A1B39);
  static const card = Color(0xFF0D2145);
  static const text = Color(0xFFFBF1DA);
  static const muted = Color(0xFFA9B8D0);
  static const gold = Color(0xFFE7BE70);
  static const goldText = Color(0xFFFFE2A2);
  static const ink = Color(0xFF231602);
  static const off = Color(0xFF27395A);
  static const hairline = Color(0x14FFFFFF);
  static const goldFill = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFBE2A6), Color(0xFFDBA751)]);
}

/// Solda sönük Boğaz manzarası, sağda gece laciverti. Ekran içerikleri üstte.
class NightScene extends StatelessWidget {
  const NightScene({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => ColoredBox(
        color: Night.base,
        child: Stack(fit: StackFit.expand, children: [
          IgnorePointer(
            child: RepaintBoundary(
              child: LayoutBuilder(
                builder: (context, c) => Stack(children: [
                  Positioned(
                    left: -c.maxHeight * .31,
                    top: 0,
                    height: c.maxHeight * 1.55,
                    width: c.maxHeight * 1.58,
                    child: Image.asset('assets/okx/backgrounds/login_scene.webp', fit: BoxFit.fill, opacity: const AlwaysStoppedAnimation(.5), filterQuality: FilterQuality.low, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
                  ),
                  const Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x00020C1D), Color(0xB3020C1D), Night.base], stops: [.42, .74, 1])),
                    ),
                  ),
                  const Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(gradient: RadialGradient(center: Alignment(.6, -1), radius: .9, colors: [Color(0x21D6A048), Color(0x00D6A048)])),
                    ),
                  ),
                ]),
              ),
            ),
          ),
          child,
        ]),
      );
}

/// Geri düğmesi + ekran adı.
class NightHeader extends StatelessWidget {
  const NightHeader({super.key, required this.title, required this.onBack});
  final String title;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) => Row(children: [
        Semantics(
          button: true,
          label: 'Geri',
          child: Material(
            color: const Color(0xB3020C1E),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13), side: const BorderSide(color: Color(0xA6E7BE70), width: 1.4)),
            clipBehavior: Clip.antiAlias,
            child: InkWell(onTap: onBack, child: const SizedBox(width: 44, height: 44, child: Icon(Icons.chevron_left_rounded, size: 28, color: Night.goldText))),
          ),
        ),
        if (title.isNotEmpty) const SizedBox(width: 12),
        if (title.isNotEmpty) Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(title, maxLines: 1, style: const TextStyle(fontFamily: OkeyXFonts.classicSerif, fontWeight: FontWeight.w700, fontSize: 26, height: 1.15, color: Night.text, shadows: [Shadow(color: Colors.black, blurRadius: 6)])),
          ),
        ),
      ]);
}

class NightPanel extends StatelessWidget {
  const NightPanel({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(color: Night.panel, borderRadius: BorderRadius.circular(22), border: Border.all(color: const Color(0x38E7BE70))),
        child: ClipRRect(borderRadius: BorderRadius.circular(22), child: child),
      );
}

enum NightButtonStyle { gold, outline, danger }

class NightButton extends StatelessWidget {
  const NightButton({super.key, required this.label, required this.onTap, this.style = NightButtonStyle.outline, this.height = 46, this.fontSize = 14.5, this.leading});
  final String label;
  final VoidCallback? onTap;
  final NightButtonStyle style;
  final double height;
  final double fontSize;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final gold = style == NightButtonStyle.gold;
    final danger = style == NightButtonStyle.danger;
    final color = gold ? Night.ink : danger ? const Color(0xFFFFAAA1) : const Color(0xFFFBE3AE);
    return Semantics(
      button: true,
      child: Opacity(
        opacity: onTap == null ? .5 : 1,
        child: Material(
          color: gold ? Colors.transparent : const Color(0x66020C1E),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: gold ? BorderSide.none : BorderSide(color: danger ? const Color(0xFFC9544B) : const Color(0xB3E7BE70), width: 1.4),
          ),
          clipBehavior: Clip.antiAlias,
          child: Ink(
            decoration: BoxDecoration(gradient: gold ? Night.goldFill : null),
            child: InkWell(
              onTap: onTap,
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: height, maxHeight: height),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
                    if (leading != null) ...[leading!, const SizedBox(width: 9)],
                    Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1, style: TextStyle(fontSize: fontSize, fontWeight: FontWeight.w800, color: color)))),
                  ]),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class NightSwitch extends StatelessWidget {
  const NightSwitch({super.key, required this.value, required this.onChanged});
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Semantics(
        toggled: value,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => onChanged(!value),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              width: 48,
              height: 28,
              padding: const EdgeInsets.all(3),
              alignment: value ? Alignment.centerRight : Alignment.centerLeft,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: value ? const [Color(0xFFF3CF87), Color(0xFFD59C42)] : const [Night.off, Night.off]),
              ),
              child: Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(shape: BoxShape.circle, color: value ? const Color(0xFFFFFAF0) : const Color(0xFF8FA0BD), boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 3, offset: Offset(0, 1))]),
              ),
            ),
          ),
        ),
      );
}

class NightSlider extends StatelessWidget {
  const NightSlider({super.key, required this.value, required this.onChanged, required this.onChangeEnd, this.enabled = true});
  final double value;
  final bool enabled;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onChangeEnd;

  @override
  Widget build(BuildContext context) => Opacity(
        opacity: enabled ? 1 : .4,
        child: SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 6,
            activeTrackColor: Night.gold,
            inactiveTrackColor: Night.off,
            thumbColor: const Color(0xFFFFFAF0),
            overlayColor: const Color(0x33E7BE70),
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 10),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
          ),
          child: Slider(value: value.clamp(0.0, 1.0).toDouble(), onChanged: onChanged, onChangeEnd: onChangeEnd),
        ),
      );
}

/// Ad + kısa açıklama + sağda denetim. Altında ince çizgi.
class NightRow extends StatelessWidget {
  const NightRow({super.key, required this.title, this.detail, this.trailing, this.onTap, this.minHeight = 56, this.line = true});
  final String title;
  final String? detail;
  final Widget? trailing;
  final VoidCallback? onTap;
  final double minHeight;
  final bool line;

  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          constraints: BoxConstraints(minHeight: minHeight),
          padding: const EdgeInsets.symmetric(vertical: 4),
          decoration: line ? const BoxDecoration(border: Border(bottom: BorderSide(color: Night.hairline))) : null,
          child: Row(children: [
            Expanded(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, height: 1.25, fontWeight: FontWeight.w800, color: Night.text)),
                if (detail != null) Text(detail!, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, height: 1.25, fontWeight: FontWeight.w600, color: Night.muted)),
              ]),
            ),
            if (trailing != null) ...[const SizedBox(width: 12), trailing!],
          ]),
        ),
      );
}

/// Genişse iki sütun, darsa tek sütun.
class NightColumns extends StatelessWidget {
  const NightColumns({super.key, required this.children, this.minWidth = 226, this.gap = 24});
  final List<Widget> children;
  final double minWidth;
  final double gap;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final two = c.maxWidth >= minWidth * 2 + gap;
        if (!two) return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
        return Column(children: [
          for (var i = 0; i < children.length; i += 2)
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: children[i]),
              SizedBox(width: gap),
              Expanded(child: i + 1 < children.length ? children[i + 1] : const SizedBox.shrink()),
            ]),
        ]);
      });
}

/// Yan yana seçenekler; seçili olan altın.
class NightSegment<T> extends StatelessWidget {
  const NightSegment({super.key, required this.options, required this.selected, required this.onChanged, this.height = 40});
  final List<(T, String)> options;
  final T selected;
  final ValueChanged<T> onChanged;
  final double height;

  @override
  Widget build(BuildContext context) => Container(
        height: height,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(color: Night.field, borderRadius: BorderRadius.circular(13)),
        child: Row(children: [
          for (final o in options)
            Expanded(
              child: Semantics(
                button: true,
                selected: o.$1 == selected,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onChanged(o.$1),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 140),
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: o.$1 == selected ? const [Color(0xFFFBE2A6), Color(0xFFDBA751)] : const [Color(0x000A1B39), Color(0x000A1B39)])),
                    child: FittedBox(fit: BoxFit.scaleDown, child: Text(o.$2, maxLines: 1, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: o.$1 == selected ? Night.ink : const Color(0xFFC3CFE2)))),
                  ),
                ),
              ),
            ),
        ]),
      );
}

/// Resimli seçenek kutusu (ör. ıstaka boyu); seçili olan altın çerçeveli.
class NightChoice extends StatelessWidget {
  const NightChoice({super.key, required this.selected, required this.onTap, required this.child, this.height = 96});
  final bool selected;
  final VoidCallback onTap;
  final Widget child;
  final double height;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: selected,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            height: height,
            padding: const EdgeInsets.fromLTRB(8, 7, 8, 7),
            decoration: BoxDecoration(color: selected ? const Color(0xFF1B3056) : Night.card, borderRadius: BorderRadius.circular(14), border: Border.all(color: selected ? const Color(0xFFEFC678) : const Color(0x00EFC678), width: 2)),
            child: child,
          ),
        ),
      );
}

/// Altın ve elmas bakiyesi.
class NightBalance extends StatelessWidget {
  const NightBalance({super.key, required this.coins, required this.diamonds});
  final String coins;
  final String diamonds;

  @override
  Widget build(BuildContext context) {
    Widget one(String art, String value) => Row(mainAxisSize: MainAxisSize.min, children: [
          Image.asset(art, height: 26, cacheHeight: 96, errorBuilder: (_, __, ___) => const SizedBox(width: 4)),
          const SizedBox(width: 6),
          Text(value, maxLines: 1, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Night.text)),
        ]);
    return Row(mainAxisSize: MainAxisSize.min, children: [
      one('assets/okx/ui/coins_pile.webp', coins),
      const SizedBox(width: 14),
      one('assets/okx/ui/gems_pile.webp', diamonds),
    ]);
  }
}

/// Google'ın dört renkli "G" işareti.
class GoogleMark extends StatelessWidget {
  const GoogleMark({super.key, required this.size});
  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: const _GoogleMarkPainter());
}

class _GoogleMarkPainter extends CustomPainter {
  const _GoogleMarkPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.width * .205;
    final rect = (Offset.zero & size).deflate(stroke / 2);
    double rad(double d) => d * math.pi / 180;
    void arc(double from, double sweep, Color color) => canvas.drawArc(
          rect,
          rad(from),
          rad(sweep),
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = stroke
            ..color = color,
        );
    arc(-153, 109, const Color(0xFFEA4335));
    arc(153, 55, const Color(0xFFFBBC05));
    arc(46, 108, const Color(0xFF34A853));
    arc(-1, 48, const Color(0xFF4285F4));
    canvas.drawRect(Rect.fromLTRB(size.width * .5, size.height * .5 - stroke / 2, size.width * .985, size.height * .5 + stroke / 2), Paint()..color = const Color(0xFF4285F4));
  }

  @override
  bool shouldRepaint(covariant _GoogleMarkPainter oldDelegate) => false;
}
