import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Blender ile üretilmiş gerçek 3D varlıklar (assets/okx/3d). Üretim betikleri:
/// mobile/tool/render3d/*.py
abstract final class Okx3D {
  static const _base = 'assets/okx/3d';
  static List<String> frames(String folder, String prefix, int count) => [for (var i = 0; i < count; i++) '$_base/$folder/${prefix}_${i.toString().padLeft(2, '0')}.webp'];
  static final coin = frames('coin', 'coin', 12);
  static final chest = frames('chest', 'chest', 24);
  static final emblem = frames('logo', 'emblem', 30);
  static const wordmark = '$_base/logo/wordmark.webp';
  static const wheelBase = '$_base/wheel/base.webp';
  static const wheelRimA = '$_base/wheel/rim_a.webp';
  static const wheelRimB = '$_base/wheel/rim_b.webp';
  static const wheelHub = '$_base/wheel/hub.webp';
  static const wheelPointer = '$_base/wheel/pointer.webp';
  // Çark tuvali 600×750; çark merkezi (300, 338); yüz yarıçapı ~200 px (wheel.json).
  static const wheelCanvas = Size(600, 750);
  static const wheelCenter = Offset(300, 338);
  static const wheelFaceR = 200.0;
  static const winBig = '$_base/win/big.webp';
  static const winMega = '$_base/win/mega.webp';
  static const winSuper = '$_base/win/super.webp';
  static const winJackpot = '$_base/win/jackpot.webp';

  /// Kareleri bellekte önceden çözer: oynatırken takılma olmaz.
  static Future<void> precache(BuildContext context, List<String> paths, {int? cacheWidth}) async {
    for (final p in paths) {
      try {
        await precacheImage(cacheWidth == null ? AssetImage(p) : ResizeImage(AssetImage(p), width: cacheWidth), context);
      } catch (_) {}
    }
  }
}

/// Kare dizisi oynatıcı. [progress] verilirse kare onunla seçilir (dış animasyonla
/// eşzamanlı); verilmezse [fps] ile kendi kendine oynar ([loop]).
class OkxFrames extends StatefulWidget {
  const OkxFrames({super.key, required this.frames, this.progress, this.fps = 24, this.loop = true, this.size, this.cacheWidth, this.fit = BoxFit.contain});
  final List<String> frames;
  final Animation<double>? progress;
  final double fps;
  final bool loop;
  final Size? size;
  final int? cacheWidth;
  final BoxFit fit;
  @override
  State<OkxFrames> createState() => _OkxFramesState();
}

class _OkxFramesState extends State<OkxFrames> with SingleTickerProviderStateMixin {
  AnimationController? _own;
  bool _ready = false;

  Animation<double> get _anim => widget.progress ?? _own!;

  @override
  void initState() {
    super.initState();
    if (widget.progress == null) {
      _own = AnimationController(vsync: this, duration: Duration(milliseconds: (widget.frames.length / widget.fps * 1000).round()));
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_ready) return;
    _ready = true;
    // Bütün kareler çözülünce oynamaya başla (ilk turda boş kare görünmesin).
    Okx3D.precache(context, widget.frames, cacheWidth: widget.cacheWidth).whenComplete(() {
      if (!mounted || _own == null) return;
      widget.loop ? _own!.repeat() : _own!.forward();
    });
  }

  @override
  void dispose() {
    _own?.dispose();
    super.dispose();
  }

  ImageProvider _img(String p) => widget.cacheWidth == null ? AssetImage(p) : ResizeImage(AssetImage(p), width: widget.cacheWidth!);

  @override
  Widget build(BuildContext context) {
    final n = widget.frames.length;
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _anim,
        builder: (context, _) {
          final i = (_anim.value * n).floor().clamp(0, n - 1);
          return Image(image: _img(widget.frames[i]), width: widget.size?.width, height: widget.size?.height, fit: widget.fit, gaplessPlayback: true, filterQuality: FilterQuality.medium);
        },
      ),
    );
  }
}

/// Dönen 3D altın para (tek başına ya da yağmur parçacığı olarak).
class OkxCoin3D extends StatelessWidget {
  const OkxCoin3D({super.key, this.size = 40, this.progress, this.fps = 20});
  final double size;
  final Animation<double>? progress;
  final double fps;
  @override
  Widget build(BuildContext context) => OkxFrames(frames: Okx3D.coin, progress: progress, fps: fps, size: Size.square(size), cacheWidth: 96);
}

/// Ekranın üstünden dökülen 3D para yağmuru (kazanç kutlamaları).
class OkxCoinRain extends StatefulWidget {
  const OkxCoinRain({super.key, this.count = 22, this.duration = const Duration(milliseconds: 2200), this.burstFrom});
  final int count;
  final Duration duration;
  /// Verilirse paralar bu noktadan (0..1 oran) yukarı fışkırıp düşer.
  final Offset? burstFrom;
  @override
  State<OkxCoinRain> createState() => _OkxCoinRainState();
}

class _OkxCoinRainState extends State<OkxCoinRain> with TickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: widget.duration)..forward();
  late final AnimationController _spin = AnimationController(vsync: this, duration: const Duration(milliseconds: 600))..repeat();
  late final List<List<double>> _p;

  @override
  void initState() {
    super.initState();
    final r = math.Random();
    _p = [for (var i = 0; i < widget.count; i++) [r.nextDouble(), r.nextDouble() * .35, .55 + r.nextDouble() * .6, 22 + r.nextDouble() * 22, r.nextDouble(), (r.nextDouble() - .5) * 2]];
  }

  @override
  void dispose() {
    _c.dispose();
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(child: _paintIsolated(context));

  // Sürekli oynayan animasyon kendi katmanında çizilir: her karede
  // bütün ekran değil yalnız bu parça boyanır (kasma/geç dokunma).
  Widget _paintIsolated(BuildContext context) => IgnorePointer(
        child: LayoutBuilder(builder: (context, box) {
          final w = box.maxWidth, h = box.maxHeight;
          return AnimatedBuilder(
            animation: _c,
            builder: (context, _) {
              final kids = <Widget>[];
              for (final p in _p) {
                final q = ((_c.value - p[1]) / (1 - p[1])).clamp(0.0, 1.0);
                if (q <= 0 || q >= 1) continue;
                double x, y;
                final burst = widget.burstFrom;
                if (burst != null) {
                  final vx = p[5] * w * .45, vy = -h * (.55 + p[4] * .45);
                  x = burst.dx * w + vx * q;
                  y = burst.dy * h + vy * q + h * 1.6 * q * q;
                } else {
                  x = p[0] * w + math.sin(q * 6 + p[4] * 6) * 18;
                  y = -40 + (h + 80) * Curves.easeIn.transform(q) * p[2] / 1.15;
                }
                kids.add(Positioned(left: x - p[3] / 2, top: y - p[3] / 2, child: Opacity(opacity: q > .85 ? (1 - q) / .15 : 1, child: OkxCoin3D(size: p[3], progress: _spin))));
              }
              return Stack(clipBehavior: Clip.none, children: kids);
            },
          );
        }),
      );
}
