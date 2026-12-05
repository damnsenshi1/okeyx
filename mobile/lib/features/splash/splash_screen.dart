import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/app_theme.dart';
import '../../core/config.dart';
import '../../design/okx_assets.dart';
import '../../widgets/okx_ds.dart';
import '../../widgets/okx_kit.dart';
import '../../widgets/tile_widget.dart';

/// Açılış ekranı (Royal Night): İstanbul gecesi, karakter, ışın halkalı
/// OkeyX amblemi ve altın çerçeveli yükleme çubuğu.
class SplashScreen extends StatefulWidget {
  final double progress;
  final String status;
  final String tip;

  const SplashScreen({
    super.key,
    required this.progress,
    required this.status,
    required this.tip,
  });

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with TickerProviderStateMixin {
  late final AnimationController _motion;
  // SenshiLabs stüdyo açılışı: uygulama başına bir kez, yükleme arkada sürerken
  // (ekstra bekleme yok). Beyaz zemin Android açılış ekranıyla aynı.
  static bool _studioShown = false;
  late final AnimationController _studio = AnimationController(vsync: this, duration: const Duration(milliseconds: 1700));

  static const _floating = [
    (GameTile(id: 's1', number: 1, colorIndex: 0), -.78, -.55, -14.0),
    (GameTile(id: 's2', number: 13, colorIndex: 1), .80, -.62, 12.0),
    (GameTile(id: 's3', number: 7, colorIndex: 3, isJoker: true), -.86, .52, 9.0),
    (GameTile(id: 's4', number: 0, colorIndex: 2, isFakeJoker: true), .84, .48, -10.0),
  ];

  @override
  void initState() {
    super.initState();
    _motion = AnimationController(vsync: this, duration: const Duration(milliseconds: 6000))..repeat();
    if (_studioShown) {
      _studio.value = 1;
    } else {
      _studioShown = true;
      _studio.forward();
    }
  }

  @override
  void dispose() {
    _motion.dispose();
    _studio.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final progress = widget.progress.clamp(0.0, 1.0);
    // Royal Night açılışı: Boğaz gecesi, solda karakter, ortada parlayan
    // OkeyX amblemi (ışın halkası + parıltı), altında altın çerçeveli yükleme.
    final page = Scaffold(
      backgroundColor: OkeyXColors.ink,
      body: Stack(
        fit: StackFit.expand,
        children: [
          OkxArt(OkxAssetIndex.firstAvailable(const [OkxAssets.authBackground, OkxAssets.lobbyBackground]), fit: BoxFit.cover, quality: FilterQuality.low, placeholder: const DecoratedBox(decoration: okeyXBackdrop)),
          const IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x990B051D), Color(0x330B051D), Color(0xE60B051D)], stops: [0, .45, 1]),
              ),
            ),
          ),
          SafeArea(
            child: LayoutBuilder(
              builder: (context, c) {
                final compact = c.maxHeight < 430;
                final showCharacter = c.maxWidth / math.max(1.0, c.maxHeight) > 1.45 && OkxAssetIndex.has(OkxAssets.lobbyCharacter);
                final contentLeft = showCharacter ? c.maxWidth * .30 : 0.0;
                final logoH = math.min(c.maxHeight * (compact ? .46 : .5), 300.0);
                return AnimatedBuilder(
                  animation: _motion,
                  builder: (context, _) {
                    final t = _motion.value;
                    final intro = Curves.easeOutBack.transform(_studio.value);
                    return Stack(
                      fit: StackFit.expand,
                      children: [
                        if (showCharacter)
                          Positioned(
                            left: 0,
                            bottom: -MediaQuery.paddingOf(context).bottom,
                            height: c.maxHeight * .96,
                            width: c.maxHeight * .96 * .58,
                            child: IgnorePointer(child: OkxArt(OkxAssets.lobbyCharacter, fit: BoxFit.contain, alignment: Alignment.bottomLeft, placeholder: const SizedBox.shrink())),
                          ),
                        for (var i = 0; i < _floating.length; i++)
                          Align(
                            alignment: Alignment(
                              (_floating[i].$2 * .5) + (showCharacter ? .35 : 0),
                              _floating[i].$3 + math.sin((t + i * .25) * math.pi * 2) * .035,
                            ),
                            child: Opacity(
                              opacity: .5,
                              child: Transform.rotate(
                                angle: (_floating[i].$4 + math.sin((t + i * .2) * math.pi * 2) * 3) * math.pi / 180,
                                child: SizedBox(width: compact ? 30 : 40, height: compact ? 42 : 56, child: TileWidget(tile: _floating[i].$1)),
                              ),
                            ),
                          ),
                        Positioned(
                          right: 18,
                          top: 12,
                          child: Row(children: [
                            OkxPill(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                              child: Row(mainAxisSize: MainAxisSize.min, children: const [
                                Icon(Icons.shield_rounded, size: 14, color: OkeyXColors.mint),
                                SizedBox(width: 6),
                                Text('GÜVENLİ BAĞLANTI', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, letterSpacing: 1.2, color: OkeyXColors.mint)),
                              ]),
                            ),
                            const SizedBox(width: 10),
                            Text('v${AppConfig.versionName}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.2, color: OkeyXColors.muted)),
                          ]),
                        ),
                        Positioned(
                          left: contentLeft,
                          right: 0,
                          top: compact ? 30 : 46,
                          height: logoH,
                          child: Center(
                            child: SizedBox(
                              width: logoH * 1.5,
                              height: logoH,
                              child: Stack(alignment: Alignment.center, children: [
                                // Dönen ışın halkası (amblemin arkasında)
                                Transform.rotate(
                                  angle: t * math.pi * 2,
                                  child: CustomPaint(size: Size(logoH * 1.45, logoH * 1.45), painter: _RaysPainter()),
                                ),
                                Container(
                                  width: logoH * .9,
                                  height: logoH * .9,
                                  decoration: BoxDecoration(shape: BoxShape.circle, boxShadow: [BoxShadow(color: const Color(0x66FFC845), blurRadius: 40 + math.sin(t * math.pi * 4) * 10, spreadRadius: -6)]),
                                ),
                                Transform.scale(
                                  scale: (.92 + .08 * intro) * (1 + math.sin(t * math.pi * 2) * .012),
                                  child: Image.asset(OkxAssets.logo, height: logoH * .92, fit: BoxFit.contain, filterQuality: FilterQuality.medium),
                                ),
                              ]),
                            ),
                          ),
                        ),
                        Positioned(
                          left: contentLeft + 20,
                          right: 20,
                          bottom: compact ? 12 : 22,
                          child: Center(
                            child: SizedBox(
                              width: math.min(c.maxWidth - contentLeft - 40, 540.0),
                              child: OkxPanel(
                                radius: 20,
                                padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Row(children: [
                                      Expanded(child: Text(widget.status, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: OkeyXColors.cream))),
                                      Text('%${(progress * 100).round()}', style: const TextStyle(fontFamily: OkeyXFonts.number, fontSize: 15, color: Color(0xFFFFD45A))),
                                    ]),
                                    const SizedBox(height: 8),
                                    _RoyalProgress(value: progress, shine: t),
                                    if (!compact && widget.tip.isNotEmpty) ...[
                                      const SizedBox(height: 8),
                                      Row(children: [
                                        const Icon(Icons.auto_awesome_rounded, size: 14, color: OkeyXColors.blossom),
                                        const SizedBox(width: 7),
                                        Expanded(child: Text(widget.tip, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, color: OkeyXColors.muted, fontWeight: FontWeight.w700))),
                                      ]),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
    return Stack(fit: StackFit.expand, children: [
      page,
      AnimatedBuilder(
        animation: _studio,
        builder: (context, _) {
          final t = _studio.value;
          if (t >= 1) return const SizedBox.shrink();
          // 0-.65 logo (hafif büyüyerek belirir), .65-1 OKEYX açılışına geçiş
          final fade = t < .65 ? 1.0 : (1 - (t - .65) / .35).clamp(0.0, 1.0);
          final logoIn = Curves.easeOutCubic.transform((t / .3).clamp(0.0, 1.0));
          return IgnorePointer(
            child: Opacity(
              opacity: fade,
              child: ColoredBox(
                color: Colors.white,
                child: Center(
                  child: Opacity(
                    opacity: logoIn,
                    child: Transform.scale(
                      scale: .94 + .06 * logoIn,
                      child: FractionallySizedBox(
                        widthFactor: .30, // Android açılış görseliyle (720 px) aynı boyutta
                        child: Image.asset('assets/brand/senshilabs_logo.webp', fit: BoxFit.contain, filterQuality: FilterQuality.medium),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    ]);
  }
}

/// Altın çerçeveli, mordan altına dolan yükleme çubuğu; üstünden ışık geçer.
class _RoyalProgress extends StatelessWidget {
  final double value;
  final double shine;
  const _RoyalProgress({required this.value, required this.shine});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 14,
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), gradient: okxGoldRim),
      padding: const EdgeInsets.all(1.6),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(7),
        child: Stack(fit: StackFit.expand, children: [
          const ColoredBox(color: Color(0xFF0B0520)),
          FractionallySizedBox(
            alignment: Alignment.centerLeft,
            widthFactor: value,
            child: const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: [Color(0xFF7A2FE0), Color(0xFFFF5FB8), Color(0xFFFFD45A)]),
              ),
            ),
          ),
          FractionallySizedBox(
            alignment: Alignment.centerLeft,
            widthFactor: value,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment(-1.6 + shine * 3.2 - .3, 0),
                  end: Alignment(-1.6 + shine * 3.2 + .3, 0),
                  colors: const [Color(0x00FFFFFF), Color(0x99FFFFFF), Color(0x00FFFFFF)],
                ),
              ),
            ),
          ),
          const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x40FFFFFF), Color(0x00FFFFFF)], stops: [0, .5]))),
        ]),
      ),
    );
  }
}

/// Amblemin arkasındaki altın ışın halkası.
class _RaysPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    final paint = Paint()
      ..shader = RadialGradient(colors: const [Color(0x66FFD45A), Color(0x22FF5FB8), Color(0x00FFD45A)], stops: const [0, .55, 1]).createShader(Rect.fromCircle(center: c, radius: r));
    const n = 18;
    for (var i = 0; i < n; i++) {
      final a = i * math.pi * 2 / n;
      final path = Path()
        ..moveTo(c.dx, c.dy)
        ..lineTo(c.dx + math.cos(a - .07) * r, c.dy + math.sin(a - .07) * r)
        ..lineTo(c.dx + math.cos(a + .07) * r, c.dy + math.sin(a + .07) * r)
        ..close();
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _RaysPainter oldDelegate) => false;
}
