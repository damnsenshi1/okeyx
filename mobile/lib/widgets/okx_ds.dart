import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../design/store_art.dart';
import 'package:flutter/services.dart';

import '../core/app_theme.dart';
import '../design/okx_assets.dart';
import 'okx_kit.dart';

/// OKEYX ortak tasarım sistemi bileşenleri (20.11.23, Royal Night 20.12).
///
/// Kurallar:
///  • Renk/köşe/gölge [OkeyXColors], [OkxRadius], [OkxShadows] üzerinden.
///  • Görseller yalnız [OkxAssets] ile; eksikse yer tutucu çizilir.
///  • Animasyon yalnız giriş, basma ve seçim içindir; sürekli dönen efekt yok.
///    Sistem "animasyonları azalt" açıksa hareket kapanır.

bool okxReduceMotion(BuildContext context) => MediaQuery.maybeDisableAnimationsOf(context) ?? false;

/// Altın çerçeve geçişi (kart kenarları, halka, şerit).
const okxGoldRim = LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: [Color(0xFFFFF1B8), Color(0xFFE7B54C), Color(0xFF9A6A1C), Color(0xFFF6D47A), Color(0xFFB07A24)],
  stops: [0, .25, .5, .75, 1],
);

/// Kart renk temaları.
abstract final class OkxCardTone {
  static const ruby = [Color(0xFFD8333A), Color(0xFF8E1220), Color(0xFF4E0912)];
  static const emerald = [Color(0xFF1FA463), Color(0xFF0D6A3E), Color(0xFF063A22)];
  static const violet = [Color(0xFF9C5CF2), Color(0xFF5B23B8), Color(0xFF2E0F6B)];
  static const navy = [Color(0xFF2B4BA8), Color(0xFF2A116F), Color(0xFF15073B)];
  static const teal = [Color(0xFF27B3B0), Color(0xFF2C0D80), Color(0xFF160448)];
  static const amber = [Color(0xFFF2A43A), Color(0xFFB4621A), Color(0xFF5E2C08)];
}

/// Basınca hafif küçülen sarmalayıcı (hover yerine dokunma geri bildirimi).
class OkxPressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double pressedScale;
  final bool haptic;
  final String? semanticLabel;
  /// Tıklanamazken soluk göster (bilgi amaçlı hap gibi yerlerde false).
  final bool dimWhenDisabled;
  const OkxPressable({super.key, required this.child, this.onTap, this.onLongPress, this.pressedScale = .95, this.haptic = true, this.semanticLabel, this.dimWhenDisabled = true});

  @override
  State<OkxPressable> createState() => _OkxPressableState();
}

class _OkxPressableState extends State<OkxPressable> {
  bool _down = false;

  void _set(bool v) {
    if (_down != v && mounted) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null || widget.onLongPress != null;
    final reduce = okxReduceMotion(context);
    return Semantics(
      button: enabled,
      label: widget.semanticLabel,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: enabled ? (_) => _set(true) : null,
        onTapCancel: enabled ? () => _set(false) : null,
        onTapUp: enabled ? (_) => _set(false) : null,
        onTap: widget.onTap == null
            ? null
            : () {
                if (widget.haptic) HapticFeedback.selectionClick();
                widget.onTap!();
              },
        onLongPress: widget.onLongPress,
        child: AnimatedScale(
          scale: _down && !reduce ? widget.pressedScale : 1,
          duration: const Duration(milliseconds: 90),
          curve: Curves.easeOut,
          child: enabled || !widget.dimWhenDisabled ? widget.child : Opacity(opacity: .5, child: widget.child),
        ),
      ),
    );
  }
}

/// Altın çerçeveli, parlak 3D kart. Oyun modu, özellik ve bilgi kartlarının
/// ortak gövdesi.
class OkxGameCard extends StatelessWidget {
  final Widget child;
  final List<Color> tone;
  final String? art;
  final Widget? artPlaceholder;
  final double radius;
  final double rim;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final bool glow;
  final String? semanticLabel;
  const OkxGameCard({
    super.key,
    required this.child,
    this.tone = OkxCardTone.navy,
    this.art,
    this.artPlaceholder,
    this.radius = OkxRadius.lg,
    this.rim = 3,
    this.padding = const EdgeInsets.all(OkxSpace.md),
    this.onTap,
    this.glow = false,
    this.semanticLabel,
  });

  @override
  Widget build(BuildContext context) {
    final inner = radius - rim;
    final body = Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: okxGoldRim,
        boxShadow: [...OkxShadows.card, if (glow) ...OkxShadows.goldGlow],
      ),
      padding: EdgeInsets.all(rim),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(inner),
        child: Stack(
          fit: StackFit.passthrough,
          children: [
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(center: const Alignment(0, -.5), radius: 1.15, colors: tone, stops: const [0, .6, 1]),
                ),
              ),
            ),
            if (art != null) Positioned.fill(child: OkxArt(art!, fit: BoxFit.cover, placeholder: artPlaceholder ?? const SizedBox.shrink())),
            // Üst parlama + alt gölge: kabartma hissi.
            const Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0x40FFFFFF), Color(0x08FFFFFF), Color(0x00000000), Color(0x59000000)],
                      stops: [0, .32, .6, 1],
                    ),
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(inner),
                    border: Border.all(color: const Color(0x33FFFFFF), width: 1),
                  ),
                ),
              ),
            ),
            Padding(padding: padding, child: child),
          ],
        ),
      ),
    );
    if (onTap == null) return body;
    return OkxPressable(onTap: onTap, pressedScale: .97, semanticLabel: semanticLabel, child: body);
  }
}

/// Büyük altın "OYNA ▶" düğmesi. Birkaç saniyede bir üzerinden ışık geçer.
class OkxPlayButton extends StatefulWidget {
  final String label;
  final VoidCallback? onTap;
  final double height;
  final bool shine;
  const OkxPlayButton({super.key, this.label = 'OYNA', this.onTap, this.height = 46, this.shine = true});

  @override
  State<OkxPlayButton> createState() => _OkxPlayButtonState();
}

class _OkxPlayButtonState extends State<OkxPlayButton> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 4200));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.shine && !okxReduceMotion(context)) {
      if (!_c.isAnimating) _c.repeat();
    } else {
      _c.stop();
    }
  }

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
    final h = widget.height;
    return OkxPressable(
      onTap: widget.onTap,
      semanticLabel: widget.label,
      child: Container(
        height: h,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(h / 2),
          gradient: okxGoldRim,
          boxShadow: const [BoxShadow(color: Color(0x99000000), blurRadius: 10, offset: Offset(0, 5))],
        ),
        padding: const EdgeInsets.all(2),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(h / 2),
          child: Stack(
            fit: StackFit.expand,
            children: [
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0xFFFFF4C2), Color(0xFFFFD45A), Color(0xFFF0A821), Color(0xFFC77D12)],
                    stops: [0, .35, .7, 1],
                  ),
                ),
              ),
              AnimatedBuilder(
                animation: _c,
                builder: (context, _) {
                  final t = _c.value;
                  if (t > .3) return const SizedBox.shrink();
                  final x = -1.6 + (t / .3) * 3.2;
                  return IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment(x - .35, -1),
                          end: Alignment(x + .35, 1),
                          colors: const [Color(0x00FFFFFF), Color(0xAAFFFFFF), Color(0x00FFFFFF)],
                        ),
                      ),
                    ),
                  );
                },
              ),
              Center(
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: h * .4),
                  child: FittedBox(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          widget.label,
                          style: TextStyle(fontFamily: OkeyXFonts.number, fontSize: h * .46, color: const Color(0xFF3A1E02), letterSpacing: .5, shadows: const [Shadow(color: Color(0x99FFF6D0), offset: Offset(0, 1))]),
                        ),
                        SizedBox(width: h * .12),
                        Icon(Icons.play_arrow_rounded, size: h * .55, color: const Color(0xFF3A1E02)),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Ortak 3D ikon: kayıt defterindeki görsel, yoksa altın geçişli simge.
class OkxIconView extends StatelessWidget {
  final OkxIcon icon;
  final double size;
  final Color? tint;
  const OkxIconView(this.icon, {super.key, this.size = 28, this.tint});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: OkxArt(
        OkxAssets.icon(icon),
        width: size,
        height: size,
        placeholder: _OkxFallbackIcon(icon.fallback, size: size, tint: tint),
      ),
    );
  }
}

class _OkxFallbackIcon extends StatelessWidget {
  final IconData data;
  final double size;
  final Color? tint;
  const _OkxFallbackIcon(this.data, {required this.size, this.tint});

  @override
  Widget build(BuildContext context) {
    final glyph = Icon(data, size: size, color: Colors.white);
    return Stack(
      alignment: Alignment.center,
      children: [
        // Alt gölge (kabartma)
        Transform.translate(offset: Offset(0, size * .05), child: Icon(data, size: size, color: const Color(0xAA3A2200))),
        ShaderMask(
          blendMode: BlendMode.srcIn,
          shaderCallback: (r) => (tint != null
                  ? LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color.lerp(tint, Colors.white, .5)!, tint!, Color.lerp(tint, Colors.black, .35)!])
                  : const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFFF6C8), Color(0xFFFFCE4E), Color(0xFFD48A1A)], stops: [0, .45, 1]))
              .createShader(r),
          child: glyph,
        ),
      ],
    );
  }
}

/// Kırmızı bildirim noktası / sayısı.
class OkxBadge extends StatelessWidget {
  final int count;
  final bool dot;
  const OkxBadge({super.key, this.count = 0, this.dot = false});

  @override
  Widget build(BuildContext context) {
    if (!dot && count <= 0) return const SizedBox.shrink();
    final text = count > 99 ? '99+' : '$count';
    return Container(
      constraints: BoxConstraints(minWidth: dot ? 12 : 18, minHeight: dot ? 12 : 18),
      padding: EdgeInsets.symmetric(horizontal: dot ? 0 : 4),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(99),
        gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFF6B6B), Color(0xFFD7141E)]),
        border: Border.all(color: Colors.white, width: 1.4),
        boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 3, offset: Offset(0, 1))],
      ),
      alignment: Alignment.center,
      child: dot ? null : Text(text, style: const TextStyle(fontSize: 10, height: 1, fontWeight: FontWeight.w900, color: Colors.white)),
    );
  }
}

/// Altın halkalı yuvarlak ikon düğmesi (üst bar: hediye, mesaj, ayar...).
class OkxRoundIconButton extends StatelessWidget {
  final OkxIcon icon;
  final VoidCallback? onTap;
  final double size;
  final int badge;
  final bool dot;
  final String? tooltip;
  final Widget? child;
  const OkxRoundIconButton({super.key, required this.icon, this.onTap, this.size = 44, this.badge = 0, this.dot = false, this.tooltip, this.child});

  @override
  Widget build(BuildContext context) {
    final b = OkxPressable(
      onTap: onTap,
      dimWhenDisabled: false,
      semanticLabel: tooltip,
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              width: size,
              height: size,
              decoration: const BoxDecoration(shape: BoxShape.circle, gradient: okxGoldRim, boxShadow: OkxShadows.soft),
              padding: const EdgeInsets.all(2.2),
              child: Container(
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(center: Alignment(-.2, -.5), radius: 1, colors: [Color(0xFF422494), Color(0xFF1C0B4B), Color(0xFF0F052C)], stops: [0, .6, 1]),
                ),
                alignment: Alignment.center,
                child: child ?? OkxIconView(icon, size: size * .56),
              ),
            ),
            if (badge > 0 || dot) Positioned(right: -3, top: -3, child: OkxBadge(count: badge, dot: dot && badge <= 0)),
          ],
        ),
      ),
    );
    return tooltip == null ? b : Tooltip(message: tooltip!, child: b);
  }
}

/// Seviye/XP çubuğu.
class OkxXpBar extends StatelessWidget {
  final double value;
  final double height;
  const OkxXpBar({super.key, required this.value, this.height = 8});

  @override
  Widget build(BuildContext context) {
    final v = value.isNaN ? 0.0 : value.clamp(0.0, 1.0);
    return Container(
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(height),
        color: const Color(0xCC0C0324),
        border: Border.all(color: const Color(0x66C99A3E), width: 1),
      ),
      padding: const EdgeInsets.all(1),
      child: Align(
        alignment: Alignment.centerLeft,
        child: FractionallySizedBox(
          widthFactor: v,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(height),
              gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFB6FFD6), Color(0xFF34E7A0), Color(0xFF119A62)]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Lacivert-altın hap zemin (bakiye, etiket, kısa bilgi).
class OkxPill extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  const OkxPill({super.key, required this.child, this.padding = const EdgeInsets.fromLTRB(10, 5, 10, 5)});

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(OkxRadius.pill),
          gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xF02C136F), Color(0xF0150739)]),
          border: Border.all(color: const Color(0xB3C99A3E), width: 1.2),
          boxShadow: OkxShadows.soft,
        ),
        padding: padding,
        child: child,
      );
}

/// Bakiye hapı: ikon + değer + altın "+" (mağazaya gider).
class OkxBalance extends StatelessWidget {
  final OkxIcon icon;
  final String value;
  final VoidCallback? onPlus;
  final GlobalKey? iconKey;
  const OkxBalance({super.key, required this.icon, required this.value, this.onPlus, this.iconKey});

  @override
  Widget build(BuildContext context) {
    return OkxPressable(
      onTap: onPlus,
      haptic: false,
      dimWhenDisabled: false,
      child: OkxPill(
        padding: const EdgeInsets.fromLTRB(4, 3, 4, 3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(key: iconKey, child: OkxIconView(icon, size: 26)),
            const SizedBox(width: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 44),
              child: Text(value, maxLines: 1, style: OkxText.number.copyWith(fontSize: 14)),
            ),
            if (onPlus != null) ...[
              const SizedBox(width: 6),
              Container(
                width: 24,
                height: 24,
                decoration: const BoxDecoration(shape: BoxShape.circle, gradient: okxGoldRim, boxShadow: OkxShadows.soft),
                child: const Icon(Icons.add_rounded, size: 18, color: Color(0xFF3A1E02)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Alt gezinme çubuğu öğesi.
class OkxNavItem {
  final OkxIcon icon;
  final String label;
  final VoidCallback onTap;
  final bool selected;
  final int badge;
  final bool highlight;
  const OkxNavItem({required this.icon, required this.label, required this.onTap, this.selected = false, this.badge = 0, this.highlight = false});
}

/// Altın kenarlı alt gezinme çubuğu; [OkxNavItem.highlight] olan öğe
/// (Ana Sayfa) ortada büyük ve parlak durur.
class OkxBottomNav extends StatelessWidget {
  final List<OkxNavItem> items;
  final double height;
  const OkxBottomNav({super.key, required this.items, this.height = 62});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height + 10,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.bottomCenter,
        children: [
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: height,
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(OkxRadius.lg),
                gradient: okxGoldRim,
                boxShadow: OkxShadows.card,
              ),
              padding: const EdgeInsets.all(2),
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(OkxRadius.lg - 2),
                  gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF301773), Color(0xFF180943), Color(0xFF0F052C)]),
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (var i = 0; i < items.length; i++) ...[
                  if (i > 0 && !items[i].highlight && !items[i - 1].highlight)
                    Container(width: 1, height: height * .5, margin: EdgeInsets.only(bottom: height * .25), color: const Color(0x33C99A3E)),
                  Expanded(flex: items[i].highlight ? 13 : 10, child: _OkxNavCell(item: items[i], height: height)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _OkxNavCell extends StatelessWidget {
  final OkxNavItem item;
  final double height;
  const _OkxNavCell({required this.item, required this.height});

  @override
  Widget build(BuildContext context) {
    final active = item.selected || item.highlight;
    final iconSize = item.highlight ? height * .52 : height * .44;
    final label = Text(
      item.label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w900,
        color: active ? const Color(0xFFFFE27A) : OkeyXColors.cream,
        shadows: const [Shadow(color: Color(0xAA000000), blurRadius: 3, offset: Offset(0, 1))],
      ),
    );
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Stack(
          clipBehavior: Clip.none,
          children: [
            OkxIconView(item.icon, size: iconSize),
            if (item.badge > 0) Positioned(right: -8, top: -4, child: OkxBadge(count: item.badge)),
          ],
        ),
        const SizedBox(height: 2),
        FittedBox(fit: BoxFit.scaleDown, child: label),
      ],
    );
    return OkxPressable(
      onTap: item.onTap,
      semanticLabel: item.label,
      child: item.highlight
          ? Container(
              height: height + 10,
              margin: const EdgeInsets.symmetric(horizontal: 2),
              decoration: BoxDecoration(
                borderRadius: const BorderRadius.vertical(top: Radius.circular(40), bottom: Radius.circular(OkxRadius.lg)),
                gradient: item.selected
                    ? const RadialGradient(center: Alignment(0, -.4), radius: 1, colors: [Color(0xFFFFB648), Color(0xFFC0620F), Color(0xFF6A2C05)])
                    : const RadialGradient(center: Alignment(0, -.4), radius: 1, colors: [Color(0xFF3A57B8), Color(0xFF2C1275), Color(0xFF170743)]),
                border: Border.all(color: const Color(0xFFFFD86B), width: 2),
                boxShadow: OkxShadows.goldGlow,
              ),
              alignment: Alignment.center,
              child: content,
            )
          : SizedBox(
              height: height,
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 2, vertical: 5),
                decoration: item.selected
                    ? BoxDecoration(borderRadius: BorderRadius.circular(OkxRadius.md), color: const Color(0x22FFD86B), border: Border.all(color: const Color(0x66FFD86B)))
                    : null,
                alignment: Alignment.center,
                child: content,
              ),
            ),
    );
  }
}

/// Dikey yan menü (Sıralama, VIP, Görevler...).
class OkxSideMenu extends StatelessWidget {
  final List<OkxNavItem> items;
  final double width;
  const OkxSideMenu({super.key, required this.items, this.width = 76});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(OkxRadius.lg), gradient: okxGoldRim, boxShadow: OkxShadows.card),
      padding: const EdgeInsets.all(2),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(OkxRadius.lg - 2),
          gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xEE2B136B), Color(0xEE180843), Color(0xEE0F052C)]),
        ),
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: LayoutBuilder(builder: (context, c) {
          final cell = (c.maxHeight / items.length).clamp(40.0, 86.0);
          return Column(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              for (final item in items)
                SizedBox(
                  height: cell,
                  child: OkxPressable(
                    onTap: item.onTap,
                    semanticLabel: item.label,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Stack(clipBehavior: Clip.none, children: [
                          OkxIconView(item.icon, size: math.min(cell * .52, width * .5)),
                          if (item.badge > 0) Positioned(right: -8, top: -4, child: OkxBadge(count: item.badge)),
                        ]),
                        const SizedBox(height: 2),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(item.label, maxLines: 1, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w900, color: OkeyXColors.cream, shadows: [Shadow(color: Color(0xAA000000), blurRadius: 3, offset: Offset(0, 1))])),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          );
        }),
      ),
    );
  }
}

/// Sağ sütundaki yatay özellik kartı: solda görsel, sağda başlık.
class OkxFeatureCard extends StatelessWidget {
  final String title;
  final String? subtitle;
  final String art;
  final Widget artPlaceholder;
  final List<Color> tone;
  final VoidCallback? onTap;
  final int badge;
  const OkxFeatureCard({super.key, required this.title, this.subtitle, required this.art, required this.artPlaceholder, this.tone = OkxCardTone.violet, this.onTap, this.badge = 0});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final h = c.maxHeight.isFinite ? c.maxHeight : 72.0;
      final artW = math.min(h * 1.25, (c.maxWidth.isFinite ? c.maxWidth : 240.0) * .5);
      return Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: OkxGameCard(
              tone: tone,
              radius: OkxRadius.md + 2,
              rim: 2.4,
              padding: EdgeInsets.zero,
              onTap: onTap,
              semanticLabel: title,
              child: Row(
                children: [
                  SizedBox(width: artW, height: h, child: Padding(padding: const EdgeInsets.all(4), child: OkxArt(art, placeholder: artPlaceholder))),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(right: 10),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(title, maxLines: 2, textAlign: TextAlign.right, style: OkxText.display.copyWith(fontSize: (h * .3).clamp(14.0, 24.0))),
                          ),
                          if (subtitle != null && h > 60)
                            Text(subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis, style: OkxText.subtitle.copyWith(color: const Color(0xDDFFFFFF), fontSize: 10.5)),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (badge > 0) Positioned(right: -4, top: -4, child: OkxBadge(count: badge)),
        ],
      );
    });
  }
}

/// Alt ekranların ortak başlığı: geri düğmesi, başlık, sağda eylemler.
class OkxScreenHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final VoidCallback? onBack;
  final List<Widget> actions;
  final OkxIcon? icon;
  const OkxScreenHeader({super.key, required this.title, this.subtitle, this.onBack, this.actions = const [], this.icon});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(OkxSpace.md, OkxSpace.sm, OkxSpace.md, OkxSpace.sm),
      child: Row(
        children: [
          if (onBack != null) ...[OkxRoundIconButton(icon: OkxIcon.back, size: 40, onTap: onBack, tooltip: 'Geri'), const SizedBox(width: OkxSpace.md)],
          if (icon != null) ...[OkxIconView(icon!, size: 30), const SizedBox(width: OkxSpace.sm)],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: OkxText.display.copyWith(fontSize: 22)),
                if (subtitle != null) Text(subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis, style: OkxText.subtitle),
              ],
            ),
          ),
          ...actions,
        ],
      ),
    );
  }
}

/// Bölüm başlığı (altın çizgili).
class OkxSectionTitle extends StatelessWidget {
  final String text;
  final Widget? trailing;
  const OkxSectionTitle(this.text, {super.key, this.trailing});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: OkxSpace.sm),
        child: Row(children: [
          Container(width: 4, height: 16, decoration: BoxDecoration(borderRadius: BorderRadius.circular(2), gradient: okxGoldRim)),
          const SizedBox(width: OkxSpace.sm),
          Expanded(child: Text(text.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: OkxText.label.copyWith(fontSize: 12, letterSpacing: 1.4, color: const Color(0xFFFFE08A)))),
          if (trailing != null) trailing!,
        ]),
      );
}

/// Royal Night pencere çerçevesi: altın kenarlı gece moru panel, üstte mor
/// kurdele başlık, sağ üstte kapat düğmesi. Bütün popup/onay/hata
/// pencereleri bu gövdeyi kullanır ([OkxAlert], [okxConfirm]).
class OkxDialogFrame extends StatelessWidget {
  final String title;
  final Widget? titleWidget;
  final Widget child;
  final VoidCallback? onClose;
  final double maxWidth;
  final List<Widget> actions;
  final EdgeInsetsGeometry bodyPadding;
  const OkxDialogFrame({super.key, required this.title, required this.child, this.titleWidget, this.onClose, this.maxWidth = 560, this.actions = const [], this.bodyPadding = const EdgeInsets.fromLTRB(OkxSpace.lg, OkxSpace.sm, OkxSpace.lg, OkxSpace.lg)});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: Material(
          type: MaterialType.transparency,
          child: Padding(
            padding: const EdgeInsets.all(OkxSpace.lg),
            child: OkxPanel(
              padding: EdgeInsets.zero,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(OkxSpace.sm, OkxSpace.sm, OkxSpace.sm, 0),
                    child: Row(children: [
                      const SizedBox(width: 36),
                      Expanded(child: Center(child: title.isEmpty && titleWidget == null ? const SizedBox(height: 8) : OkxRibbon(title, child: titleWidget))),
                      SizedBox(width: 36, child: onClose == null ? null : OkxCloseButton(onTap: onClose!)),
                    ]),
                  ),
                  Flexible(child: Padding(padding: bodyPadding, child: child)),
                  if (actions.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(OkxSpace.lg, 0, OkxSpace.lg, OkxSpace.lg),
                      child: Wrap(alignment: WrapAlignment.center, spacing: OkxSpace.sm, runSpacing: OkxSpace.sm, children: actions),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Altın kenarlı gece moru panel (referanstaki boş çerçeveler).
class OkxPanel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final List<Color>? colors;
  final bool glow;
  const OkxPanel({super.key, required this.child, this.padding = const EdgeInsets.all(OkxSpace.md), this.radius = OkxRadius.lg, this.colors, this.glow = false});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(radius), gradient: okxGoldRim, boxShadow: [...OkxShadows.card, if (glow) ...OkxShadows.goldGlow]),
      padding: const EdgeInsets.all(2.2),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius - 2.2),
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: colors ?? const [Color(0xFF2A1462), Color(0xFF170A3C), Color(0xFF0D0628)]),
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(radius - 2.2),
            border: Border.all(color: const Color(0x40FFD86B), width: 1),
            gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x1FFFFFFF), Color(0x00FFFFFF)], stops: [0, .3]),
          ),
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

/// Mor kurdele başlık (görsel varsa onun üstüne yazı, yoksa çizim).
class OkxRibbon extends StatelessWidget {
  final String text;
  final Widget? child;
  final double height;
  const OkxRibbon(this.text, {super.key, this.child, this.height = 40});

  @override
  Widget build(BuildContext context) {
    final label = DefaultTextStyle.merge(
      style: OkxText.display.copyWith(fontSize: height * .44),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      child: child ?? Text(text),
    );
    return ConstrainedBox(
      constraints: BoxConstraints(minWidth: height * 4.5, minHeight: height),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            child: OkxArt(
              OkxAssets.ribbon,
              fit: BoxFit.fill,
              placeholder: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFC07BFF), Color(0xFF7A2FE0), Color(0xFF45108F)]),
                  border: Border.all(color: const Color(0xFFFFD86B), width: 1.4),
                ),
              ),
            ),
          ),
          Padding(padding: EdgeInsets.fromLTRB(height * .9, 2, height * .9, height * .14), child: label),
        ],
      ),
    );
  }
}

/// Altın çarpılı kapat düğmesi.
class OkxCloseButton extends StatelessWidget {
  final VoidCallback onTap;
  final double size;
  const OkxCloseButton({super.key, required this.onTap, this.size = 34});

  @override
  Widget build(BuildContext context) => OkxRoundIconButton(icon: OkxIcon.close, size: size, onTap: onTap, tooltip: 'Kapat');
}

/// AlertDialog yerine kullanılan Royal Night penceresi (aynı parametreler).
class OkxAlert extends StatelessWidget {
  final Widget? title;
  final Widget? content;
  final List<Widget>? actions;
  final Color? backgroundColor;
  final ShapeBorder? shape;
  final bool scrollable;
  final EdgeInsetsGeometry? contentPadding;
  final EdgeInsets? insetPadding;
  final Widget? icon;
  const OkxAlert({super.key, this.title, this.content, this.actions, this.backgroundColor, this.shape, this.scrollable = false, this.contentPadding, this.insetPadding, this.icon});

  @override
  Widget build(BuildContext context) {
    Widget body = DefaultTextStyle.merge(style: OkxText.body.copyWith(fontSize: 14, color: OkeyXColors.cream), child: content ?? const SizedBox.shrink());
    if (scrollable) body = SingleChildScrollView(child: body);
    return Dialog(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      insetPadding: insetPadding ?? const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      child: OkxDialogFrame(
        title: '',
        titleWidget: title,
        maxWidth: 620,
        bodyPadding: contentPadding ?? const EdgeInsets.fromLTRB(OkxSpace.lg, OkxSpace.sm, OkxSpace.lg, OkxSpace.md),
        actions: actions ?? const [],
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[icon!, const SizedBox(height: OkxSpace.sm)],
          Flexible(child: body),
        ]),
      ),
    );
  }
}

/// Ortak onay penceresi. Onaylanırsa true döner.
Future<bool> okxConfirm(BuildContext context, {required String title, required String message, String confirm = 'TAMAM', String cancel = 'VAZGEÇ', bool danger = false, OkxIcon? icon}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => OkxAlert(
      title: Text(title),
      icon: icon == null ? null : OkxIconView(icon, size: 54),
      content: Text(message, textAlign: TextAlign.center),
      actions: [
        OkxButton.ghost(label: cancel, height: 40, onTap: () => Navigator.of(c).pop(false)),
        OkxButton(label: confirm, height: 40, style: danger ? OkxButtonStyle.red : OkxButtonStyle.green, onTap: () => Navigator.of(c).pop(true)),
      ],
    ),
  );
  return ok ?? false;
}

/// Rütbe rozeti (0 bronz … 4 elmas). Görsel yoksa renkli kalkan çizer.
class OkxRankBadge extends StatelessWidget {
  final int tier;
  final double size;
  const OkxRankBadge({super.key, required this.tier, this.size = 36});

  /// Seviyeden rütbe: 1-9 bronz, 10-24 gümüş, 25-44 altın, 45-69 mor, 70+ elmas.
  static int tierForLevel(int level) => level >= 70 ? 4 : level >= 45 ? 3 : level >= 25 ? 2 : level >= 10 ? 1 : 0;

  static const _fallback = [Color(0xFFC07A45), Color(0xFFC9D2DE), Color(0xFFFFCE4E), Color(0xFFB067FF), Color(0xFF52B6FF)];

  @override
  Widget build(BuildContext context) {
    final t = tier.clamp(0, 4);
    return OkxArt(OkxAssets.ranks[t], width: size, height: size, placeholder: Icon(Icons.shield_rounded, size: size, color: _fallback[t]));
  }
}

/// Kozmetik çerçeve kimliğinden çerçeve görseli (ortası şeffaf).
/// 3D olarak üretilmiş çerçeveler (tool/render3d/frames.py).
const okxFrames3d = <String>{
  'frame_mint', 'frame_gold', 'frame_bosphorus', 'frame_sakura', 'frame_neon', 'frame_royal', 'frame_ice', 'frame_ember',
  'frame_dragon', 'frame_veteran', 'frame_founder', 'frame_tulip', 'frame_nazar', 'frame_emerald', 'frame_ocean',
  'frame_night', 'frame_crystal', 'frame_laurel', 'frame_lightning', 'frame_crescent', 'frame_cini', 'frame_galaxy', 'frame_wings',
};

/// Mağaza çerçevesinin görünümü: görsel + (gerekirse) renk tonu + ölçek.
/// Ölçek, görselin ortasındaki boşluk avatarı kapatmayacak şekilde seçilir
/// (çerçeve avatarın ETRAFINA oturur, yüzün üstüne binmez). Her çerçeve
/// kendine özgü görünür; "Çerçevesiz" hiçbir şey çizmez.
({String art, Color? tint, double scale})? okxFrameStyle(String? id) {
  final f = (id ?? '').trim();
  if (f.isEmpty || f == 'frame_none') return null;
  // Kendine özgü 3D çerçeve görseli (boşluk %62 → avatarın 1,61 katı).
  if (okxFrames3d.contains(f)) return (art: 'assets/okx/3d/frames/$f.webp', tint: null, scale: 1.61);
  // Aralık 2026 mağaza paketi: halka biçimli, ortası boş (iç boşluk ≈ %70).
  final pack = storeArt(f);
  if (pack != null && f.startsWith('frame_')) return (art: pack, tint: null, scale: 1.42);
  Color? tint = switch (f) {
    'frame_mint' => const Color(0xFF62E9C0),
    'frame_bosphorus' => const Color(0xFF69D7EE),
    'frame_sakura' => const Color(0xFFFF9FBE),
    'frame_neon' => const Color(0xFF5AF2D7),
    'frame_ice' => const Color(0xFFA5F0FF),
    _ => null,
  };
  if (tint != null) return (art: OkxAssets.frameSilver, tint: tint, scale: 1.74);
  if (f.contains('dragon') || f.contains('ember') || f.contains('fire') || f.contains('flame') || f.contains('ruby')) return (art: OkxAssets.frameFire, tint: null, scale: 2.05);
  if (f.contains('silver') || f.contains('steel')) return (art: OkxAssets.frameSilver, tint: null, scale: 1.74);
  if (f.contains('veteran') || f.contains('vip') || f.contains('elite') || f.contains('purple') || f.contains('royal') || f.contains('diamond')) return (art: OkxAssets.framePurple, tint: null, scale: 1.76);
  return (art: OkxAssets.frameGold, tint: null, scale: 1.84);
}

String? okxFrameArt(String? id) => okxFrameStyle(id)?.art;

/// Çerçeve görseli (ortası şeffaf); tonlu çerçeveler renklendirilir.
Widget okxFrameOverlay(String? id) {
  final st = okxFrameStyle(id);
  if (st == null) return const SizedBox.shrink();
  final art = OkxArt(st.art, placeholder: const SizedBox.shrink());
  if (st.tint == null) return art;
  return ColorFiltered(colorFilter: ColorFilter.mode(st.tint!, BlendMode.modulate), child: art);
}

/// Avatar + kozmetik çerçeve. Çerçeve yoksa standart avatar.
class OkxFramedAvatar extends StatelessWidget {
  final String name;
  final String? imageUrl;
  final String? frameId;
  final double size;
  final bool online;
  final String? avatarId;
  const OkxFramedAvatar({super.key, required this.name, this.imageUrl, this.frameId, this.size = 52, this.online = false, this.avatarId});

  @override
  Widget build(BuildContext context) {
    final st = okxFrameStyle(frameId);
    if (st == null) return OkxAvatar(name: name, imageUrl: imageUrl, size: size, online: online, avatarId: avatarId);
    // Çerçeve [size]'ın en fazla 1,6 katı yer kaplar; avatar, çerçevenin
    // ortasındaki boşluğa sığacak kadar küçülür (yüz kapanmaz, yan öğelere taşmaz).
    final footprint = size * 1.6;
    final inner = math.min(size, footprint / st.scale);
    return SizedBox(
      width: size,
      height: size,
      child: Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
        OkxAvatar(name: name, imageUrl: imageUrl, size: inner, online: online, avatarId: avatarId),
        Positioned(
          left: -(footprint - size) / 2,
          top: -(footprint - size) / 2,
          width: footprint,
          height: footprint,
          child: IgnorePointer(child: okxFrameOverlay(frameId)),
        ),
      ]),
    );
  }
}

/// Altın seçili sekme çubuğu.
class OkxTabs extends StatelessWidget {
  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;
  const OkxTabs({super.key, required this.labels, required this.index, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return OkxPill(
      padding: const EdgeInsets.all(3),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < labels.length; i++)
            OkxPressable(
              onTap: () => onChanged(i),
              haptic: false,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(OkxRadius.pill),
                  gradient: i == index ? okxGoldRim : null,
                ),
                child: Text(labels[i], style: OkxText.label.copyWith(color: i == index ? const Color(0xFF3A1E02) : OkeyXColors.muted)),
              ),
            ),
        ],
      ),
    );
  }
}

/// Yükleme / boş / hata / bağlantı durumları için ortak görünüm.
enum OkxStatusKind { loading, empty, error, offline }

class OkxStatusView extends StatelessWidget {
  final OkxStatusKind kind;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;
  const OkxStatusView({super.key, required this.kind, required this.message, this.actionLabel, this.onAction});

  @override
  Widget build(BuildContext context) {
    final icon = switch (kind) {
      OkxStatusKind.loading => null,
      OkxStatusKind.empty => Icons.inbox_rounded,
      OkxStatusKind.error => Icons.error_outline_rounded,
      OkxStatusKind.offline => Icons.wifi_off_rounded,
    };
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(OkxSpace.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon == null)
              const SizedBox(width: 42, height: 42, child: CircularProgressIndicator(strokeWidth: 3.5, color: Color(0xFFFFCE4E)))
            else if (kind == OkxStatusKind.empty)
              const OkxArt(OkxAssets.chest, width: 64, height: 64, placeholder: _OkxFallbackIcon(Icons.inbox_rounded, size: 46))
            else if (kind == OkxStatusKind.error)
              const OkxIconView(OkxIcon.info, size: 54)
            else
              _OkxFallbackIcon(icon, size: 46),
            const SizedBox(height: OkxSpace.md),
            Text(message, textAlign: TextAlign.center, style: OkxText.body.copyWith(color: OkeyXColors.cream)),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: OkxSpace.lg),
              OkxButton(label: actionLabel!, onTap: onAction, height: 42),
            ],
          ],
        ),
      ),
    );
  }
}
