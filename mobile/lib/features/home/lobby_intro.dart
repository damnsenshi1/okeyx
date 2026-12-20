import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/game_audio.dart';
import '../../design/okx_assets.dart';

/// Lobiye ilk girişte sinematik açılış (rakip oyunlardaki "hareketli giriş"):
/// 1) Kamera Boğaz manzarasının üzerinde süzülür (yakından başlayıp açılır,
///    ışık huzmesi ve uçuşan parıltılar),
/// 2) manzara yumuşakça açılıp lobiyi gösterir,
/// 3) ortada oyuncunun adıyla altın kurdeleli "Hoş geldin" şeridi ve konfeti.
/// Uygulama başına bir kez; dokununca geçilir; animasyonlar kapalıysa yalnız
/// kısa karşılama şeridi gösterilir. Lobinin üstünde durur, alttakini bozmaz.
class LobbyIntroGate extends StatefulWidget {
  const LobbyIntroGate({super.key, required this.name, required this.child, this.reduced = false, this.sound = true});
  final String name;
  final Widget child;
  final bool reduced;
  final bool sound;

  static bool shownThisLaunch = false;

  @override
  State<LobbyIntroGate> createState() => _LobbyIntroGateState();
}

class _LobbyIntroGateState extends State<LobbyIntroGate> with SingleTickerProviderStateMixin {
  // Zaman çizelgesi (sn): 0–2,8 kamera süzülüşü, 2,8–3,5 manzara açılır,
  // 3,2–6,2 karşılama şeridi.
  static const _total = 6.2;
  late final AnimationController _c;
  bool _active = false;

  @override
  void initState() {
    super.initState();
    _active = !LobbyIntroGate.shownThisLaunch;
    LobbyIntroGate.shownThisLaunch = true;
    _c = AnimationController(vsync: this, duration: Duration(milliseconds: (_total * 1000).round()));
    if (_active) {
      if (widget.reduced) _c.value = 3.2 / _total;
      if (widget.sound) GameAudio.sfx('lobby_whoosh', volume: .5);
      _c.forward().whenComplete(() {
        if (mounted) setState(() => _active = false);
      });
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _skip() {
    if (_c.value < 2.8 / _total) _c.value = 2.8 / _total;
  }

  @override
  Widget build(BuildContext context) {
    if (!_active) return widget.child;
    return Stack(fit: StackFit.expand, children: [
      widget.child,
      AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final s = _c.value * _total;
          final children = <Widget>[];
          // 1–2: sinematik manzara (opaktan şeffafa)
          if (s < 3.5) {
            final fly = Curves.easeInOutCubic.transform((s / 2.8).clamp(0.0, 1.0));
            final reveal = ((s - 2.8) / .7).clamp(0.0, 1.0);
            children.add(Positioned.fill(
              child: IgnorePointer(
                ignoring: s >= 2.8,
                child: GestureDetector(
                  onTap: _skip,
                  child: Opacity(
                    opacity: 1 - Curves.easeIn.transform(reveal),
                    child: _CinematicSky(fly: fly, t: s),
                  ),
                ),
              ),
            ));
          }
          // 3: karşılama şeridi
          if (s >= 3.2) {
            final inT = Curves.easeOutBack.transform(((s - 3.2) / .55).clamp(0.0, 1.0));
            final outT = ((s - 5.6) / .6).clamp(0.0, 1.0);
            // Konfeti şeridin ARKASINDA (yazının üstüne düşmesin).
            children.add(Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: _ConfettiPainter(((s - 3.2) / 3.0).clamp(0.0, 1.0))))));
            children.add(Positioned.fill(
              child: IgnorePointer(
                child: Opacity(
                  opacity: (1 - outT).clamp(0.0, 1.0),
                  child: Center(child: Transform.scale(scale: .7 + .3 * inT, child: Opacity(opacity: inT.clamp(0.0, 1.0), child: _WelcomeRibbon(name: widget.name, t: s)))),
                ),
              ),
            ));
            // Sunucu karakter: soldan kayarak gelir, "hoş geldin" der, sonra sevinir.
            children.add(Positioned.fill(
              child: IgnorePointer(
                child: LayoutBuilder(builder: (context, c) {
                  final slide = Curves.easeOutCubic.transform(((s - 3.2) / .6).clamp(0.0, 1.0));
                  final pose = s < 4.7 ? 'hostess_present' : 'hostess_celebrate';
                  return Stack(children: [
                    Positioned(
                      left: c.maxWidth * (-.32 + .34 * slide),
                      bottom: -c.maxHeight * .04,
                      height: c.maxHeight * .92,
                      child: Opacity(
                        opacity: (slide * (1 - outT)).clamp(0.0, 1.0),
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 260),
                          child: Image.asset('assets/store/lobby/$pose.webp', key: ValueKey(pose), fit: BoxFit.contain, filterQuality: FilterQuality.medium, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
                        ),
                      ),
                    ),
                  ]);
                }),
              ),
            ));
          }
          return Stack(fit: StackFit.expand, children: children);
        },
      ),
    ]);
  }
}

/// Boğaz panoraması üzerinde kamera: soldan yakın başlar, sağa kayarak açılır.
class _CinematicSky extends StatelessWidget {
  const _CinematicSky({required this.fly, required this.t});
  final double fly; // 0→1
  final double t;

  @override
  Widget build(BuildContext context) {
    final scale = 1.9 - .9 * fly; // 1.9x → 1.0x
    final ax = -1 + 2 * Curves.easeInOut.transform(fly) * .5; // soldan ortaya
    return ColoredBox(
      color: const Color(0xFF04140E),
      child: Stack(fit: StackFit.expand, children: [
        ClipRect(
          child: Transform.scale(
            scale: scale,
            alignment: Alignment(ax, .1),
            child: const OkxArt(OkxAssets.lobbyBackground, fit: BoxFit.cover, quality: FilterQuality.medium, placeholder: SizedBox.shrink()),
          ),
        ),
        // Boğaz'da süzülen vapur (sahibin gönderdiği görsel)
        LayoutBuilder(builder: (context, c) {
          final p = (t / 3.4).clamp(0.0, 1.0);
          final h = c.maxHeight * .24;
          return Stack(children: [
            Positioned(
              left: c.maxWidth * (-.35 + 1.35 * p),
              bottom: c.maxHeight * .1 + math.sin(t * 3) * 3,
              height: h,
              child: Transform.rotate(angle: math.sin(t * 2.4) * .015, child: Image.asset('assets/store/lobby/scene_vapur.webp', fit: BoxFit.contain, errorBuilder: (_, __, ___) => const SizedBox.shrink())),
            ),
          ]);
        }),
        // sinema şeritleri
        Align(alignment: Alignment.topCenter, child: FractionallySizedBox(heightFactor: .09 * (1 - fly * .6), widthFactor: 1, child: const ColoredBox(color: Colors.black))),
        Align(alignment: Alignment.bottomCenter, child: FractionallySizedBox(heightFactor: .09 * (1 - fly * .6), widthFactor: 1, child: const ColoredBox(color: Colors.black))),
        // ışık huzmesi + parıltılar
        CustomPaint(painter: _LightPainter(t)),
        // kenar kararması
        const DecoratedBox(decoration: BoxDecoration(gradient: RadialGradient(radius: 1.1, colors: [Color(0x00000000), Color(0x99000000)], stops: [.55, 1]))),
      ]),
    );
  }
}

class _LightPainter extends CustomPainter {
  _LightPainter(this.t);
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final sweep = (t / 2.6).clamp(0.0, 1.0);
    final x = size.width * (-.3 + 1.6 * sweep);
    final beam = Paint()
      ..shader = LinearGradient(colors: [const Color(0x00FFE08A), const Color(0x55FFE08A), const Color(0x00FFE08A)])
          .createShader(Rect.fromLTWH(x - 120, 0, 240, size.height));
    canvas.save();
    canvas.translate(x, size.height / 2);
    canvas.rotate(-.35);
    canvas.translate(-x, -size.height / 2);
    canvas.drawRect(Rect.fromLTWH(x - 120, -size.height, 240, size.height * 3), beam);
    canvas.restore();
    final rnd = math.Random(7);
    final p = Paint();
    for (var i = 0; i < 28; i++) {
      final bx = rnd.nextDouble() * size.width;
      final by = rnd.nextDouble() * size.height;
      final phase = rnd.nextDouble() * math.pi * 2;
      final a = (.5 + .5 * math.sin(t * 3 + phase)) * .7;
      p.color = Color.fromRGBO(255, 224, 138, a);
      canvas.drawCircle(Offset(bx + math.sin(t + phase) * 8, by - t * 12 * (1 + i % 3)), 1.2 + (i % 3) * .8, p);
    }
  }

  @override
  bool shouldRepaint(_LightPainter old) => old.t != t;
}

class _WelcomeRibbon extends StatelessWidget {
  const _WelcomeRibbon({required this.name, required this.t});
  final String name;
  final double t;

  @override
  Widget build(BuildContext context) {
    final w = math.min(MediaQuery.sizeOf(context).width * .62, 560.0);
    final shine = ((t - 3.5) / 1.2).clamp(0.0, 1.0);
    return SizedBox(
      width: w,
      child: Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
        Container(
          width: w,
          padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            gradient: const LinearGradient(colors: [Color(0xEE0B3A27), Color(0xF2125C3E), Color(0xEE0B3A27)]),
            border: Border.all(color: const Color(0xFFE6B450), width: 2),
            boxShadow: const [BoxShadow(color: Color(0x99000000), blurRadius: 24, offset: Offset(0, 10)), BoxShadow(color: Color(0x55E6B450), blurRadius: 26)],
          ),
          child: ShaderMask(
            blendMode: BlendMode.srcATop,
            shaderCallback: (r) => LinearGradient(begin: Alignment(-1.6 + 3.2 * shine, 0), end: Alignment(-1.0 + 3.2 * shine, 0), colors: const [Color(0x00FFFFFF), Color(0x99FFFFFF), Color(0x00FFFFFF)]).createShader(r),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.center, children: [
              Text.rich(
                TextSpan(children: [
                  const TextSpan(text: 'Hoş geldin, ', style: TextStyle(color: Colors.white)),
                  TextSpan(text: name, style: const TextStyle(color: Color(0xFFFFD86B))),
                ]),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900, letterSpacing: .4, shadows: [Shadow(color: Colors.black54, blurRadius: 6, offset: Offset(0, 2))]),
              ),
              const SizedBox(height: 4),
              const Text('Masalar seni bekliyor • bol şanslı oyunlar!', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Color(0xFFBFF5DC))),
            ]),
          ),
        ),
        const Positioned(left: -14, top: -16, child: Icon(Icons.auto_awesome_rounded, color: Color(0xFFFFD86B), size: 30)),
        const Positioned(right: -12, bottom: -14, child: Icon(Icons.auto_awesome_rounded, color: Color(0xFF34E7A0), size: 26)),
      ]),
    );
  }
}

class _ConfettiPainter extends CustomPainter {
  _ConfettiPainter(this.p);
  final double p;
  static const _colors = [Color(0xFFFFD86B), Color(0xFF34E7A0), Color(0xFFFF6B8A), Color(0xFF6FA8FF), Colors.white];

  @override
  void paint(Canvas canvas, Size size) {
    if (p <= 0 || p >= 1) return;
    final rnd = math.Random(11);
    final paint = Paint();
    final fade = p < .7 ? 1.0 : (1 - (p - .7) / .3);
    for (var i = 0; i < 70; i++) {
      final sx = size.width * (.25 + .5 * rnd.nextDouble());
      final vx = (rnd.nextDouble() - .5) * size.width * .9;
      final vy = -size.height * (.35 + .4 * rnd.nextDouble());
      final x = sx + vx * p;
      final y = size.height * .5 + vy * p + size.height * 1.4 * p * p;
      paint.color = _colors[i % _colors.length].withValues(alpha: fade);
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(p * 10 + i);
      canvas.drawRect(const Rect.fromLTWH(-4, -2, 8, 4), paint);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ConfettiPainter old) => old.p != p;
}
