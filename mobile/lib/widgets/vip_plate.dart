import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../design/okx_assets.dart';

/// Bir VIP kademesinin metal ve taş renkleri (VIP ekranındaki armalarla aynı).
class VipTierLook {
  const VipTierLook(this.name, this.art, this.light, this.metal, this.dark, this.gem, this.gemDark, this.glow);
  final String name;
  final String art;
  final Color light, metal, dark, gem, gemDark, glow;

  static const all = [
    VipTierLook('Bronz', 'bronze', Color(0xFFFFDDB8), Color(0xFFC98247), Color(0xFF6A3512), Color(0xFFA3182B), Color(0xFF3D0610), Color(0xFFE58B4F)),
    VipTierLook('Gümüş', 'silver', Color(0xFFFFFFFF), Color(0xFFB4C0D0), Color(0xFF566379), Color(0xFF1F4FD0), Color(0xFF081C5C), Color(0xFF8DB4FF)),
    VipTierLook('Altın', 'gold', Color(0xFFFFF4BF), Color(0xFFE9B23A), Color(0xFF7F4E08), Color(0xFF0F8A4C), Color(0xFF04361F), Color(0xFFFFCB4D)),
    VipTierLook('Platin', 'platinum', Color(0xFFFFFFFF), Color(0xFFC3D3DC), Color(0xFF5C7480), Color(0xFF0E9CA8), Color(0xFF034149), Color(0xFF59EDEB)),
    VipTierLook('Elmas', 'diamond', Color(0xFFFFFFFF), Color(0xFFA6CEF5), Color(0xFF3F6A9E), Color(0xFF8426D8), Color(0xFF300661), Color(0xFFC08BFF)),
    VipTierLook('Efsane', 'legend', Color(0xFFFFF6C9), Color(0xFFF2B62F), Color(0xFF8A4A05), Color(0xFFD5182C), Color(0xFF55040E), Color(0xFFFF6E55)),
  ];

  /// Okey Pass plakası: altın çerçeve, yakut mine.
  static const pass = VipTierLook('Pass', '', Color(0xFFFFF4BF), Color(0xFFE9B23A), Color(0xFF7F4E08), Color(0xFFD42A3A), Color(0xFF5A0712), Color(0xFFFF7A66));

  static VipTierLook of(int level) => all[((math.max(1, level) - 1) ~/ 5).clamp(0, 5)];
}

/// Kademenin 3D arması, küçük boyda (isim yanı, sohbet).
class VipEmblem extends StatelessWidget {
  const VipEmblem({super.key, required this.level, required this.height});
  final int level;
  final double height;

  @override
  Widget build(BuildContext context) => Image.asset(
        'assets/okx/vip/${VipTierLook.of(level).art}.webp',
        height: height,
        width: height * .865,
        fit: BoxFit.contain,
        // Küçük boyda bulanmasın ve bellek harcamasın.
        cacheHeight: (height * MediaQuery.devicePixelRatioOf(context) * 1.5).ceil().clamp(24, 602),
        filterQuality: FilterQuality.medium,
        semanticLabel: 'VIP $level',
        errorBuilder: (_, __, ___) => Image.asset(OkxAssets.vipBadge, height: height),
      );
}

/// Tek VIP etiketi: solda kademenin arması, yanında metal çerçeveli mine plaka.
/// Lobi, bekleme odası, profil, sohbet ve slot salonunda aynısı kullanılır.
class VipPlate extends StatefulWidget {
  const VipPlate({super.key, required int this.level, this.height = 20, this.shine = false});

  /// Bu sezon Okey Pass'ı açık oyuncunun plakası.
  const VipPlate.pass({super.key, this.height = 20, this.shine = false}) : level = null;
  final int? level;
  final double height;

  /// Üstünden arada bir ışık geçer (yalnız lobi ve bekleme odasında).
  final bool shine;

  @override
  State<VipPlate> createState() => _VipPlateState();
}

class _VipPlateState extends State<VipPlate> with SingleTickerProviderStateMixin {
  AnimationController? _run;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(VipPlate old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    if (widget.shine && !MediaQuery.disableAnimationsOf(context)) {
      _run ??= AnimationController(vsync: this, duration: const Duration(milliseconds: 4200));
      if (!_run!.isAnimating) _run!.repeat();
    } else {
      _run?.dispose();
      _run = null;
    }
  }

  @override
  void dispose() {
    _run?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final h = widget.height, level = widget.level, look = level == null ? VipTierLook.pass : VipTierLook.of(level);
    final crest = h * 1.62, text = level == null ? 'PASS' : 'VIP $level';
    return Semantics(
      label: level == null ? 'Okey Pass açık' : text,
      child: ExcludeSemantics(
        child: MediaQuery.withNoTextScaling(
          child: SizedBox(
            height: h,
            child: Stack(clipBehavior: Clip.none, alignment: Alignment.centerLeft, children: [
              Padding(
                padding: EdgeInsets.only(left: crest * .34),
                child: CustomPaint(
                  painter: _PlatePainter(look, _run),
                  child: Padding(
                    padding: EdgeInsets.only(left: crest * .60, right: h * .52),
                    child: SizedBox(
                      height: h,
                      child: Center(
                        widthFactor: 1,
                        child: Text(
                          text,
                          maxLines: 1,
                          softWrap: false,
                          style: TextStyle(
                            fontSize: h * .60,
                            height: 1,
                            fontWeight: FontWeight.w900,
                            color: const Color(0xFFFFF3D0),
                            shadows: [Shadow(color: look.gemDark, blurRadius: 1, offset: Offset(0, h * .06)), const Shadow(color: Color(0xB3000000), blurRadius: 2)],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(left: 0, top: (h - crest) / 2 - h * .06, child: level == null ? Image.asset('assets/okx/road/pass_00.webp', height: crest, width: crest * .865, fit: BoxFit.contain, cacheHeight: (crest * MediaQuery.devicePixelRatioOf(context) * 1.5).ceil(), filterQuality: FilterQuality.medium, errorBuilder: (_, __, ___) => const SizedBox.shrink()) : VipEmblem(level: level, height: crest)),
            ]),
          ),
        ),
      ),
    );
  }
}

class _PlatePainter extends CustomPainter {
  _PlatePainter(this.look, this.run) : super(repaint: run);
  final VipTierLook look;
  final Animation<double>? run;

  /// Sağ ucu ok gibi sivrilen plaka.
  Path _shape(Size s, double inset) {
    final l = inset, t = inset, r = s.width - inset * 1.35, b = s.height - inset, tip = s.height * .30, c = s.height * .16;
    return Path()
      ..moveTo(l, t)
      ..lineTo(r - tip - c * .4, t)
      ..quadraticBezierTo(r - tip, t, r - tip + c * .6, t + c)
      ..lineTo(r, s.height / 2)
      ..lineTo(r - tip + c * .6, b - c)
      ..quadraticBezierTo(r - tip, b, r - tip - c * .4, b)
      ..lineTo(l, b)
      ..close();
  }

  @override
  void paint(Canvas canvas, Size s) {
    final rect = Offset.zero & s;
    final outer = _shape(s, 0), rim = s.height * .10, inner = _shape(s, rim);
    canvas.drawPath(outer.shift(Offset(0, s.height * .10)), Paint()..color = const Color(0x99000000)..maskFilter = MaskFilter.blur(BlurStyle.normal, s.height * .13));
    // Metal çerçeve: üstte parlak, altta koyu; ortada ikinci yansıma.
    canvas.drawPath(outer, Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [look.light, look.metal, look.dark, look.metal, look.dark], stops: const [0, .3, .62, .82, 1]).createShader(rect));
    canvas.drawPath(inner, Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color.lerp(look.gem, Colors.white, .18)!, look.gem, look.gemDark], stops: const [0, .38, 1]).createShader(rect));
    canvas.save();
    canvas.clipPath(inner);
    // Mine üstündeki cam parlaması.
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(0, rim, s.width, s.height * .32), Radius.circular(s.height * .2)), Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x73FFFFFF), Color(0x0DFFFFFF)]).createShader(Rect.fromLTWH(0, rim, s.width, s.height * .32)));
    canvas.restore();
    final t = run == null ? 1.0 : run!.value / .32;
    if (t < 1) {
      canvas.save();
      canvas.clipPath(outer);
      final x = -s.height + t * (s.width + s.height * 2);
      canvas.translate(x, 0);
      canvas.skew(-.45, 0);
      final band = Rect.fromLTWH(-s.height * .5, -2, s.height, s.height + 4);
      canvas.drawRect(band, Paint()..shader = const LinearGradient(colors: [Color(0x00FFFFFF), Color(0xCCFFFFFF), Color(0x00FFFFFF)]).createShader(band));
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_PlatePainter old) => old.look != look || old.run != run;
}

/// VIP oyuncunun avatarının arkasında yavaşça dönen kademe ışığı.
class VipAura extends StatefulWidget {
  const VipAura({super.key, required this.level, required this.size, this.still = false});
  final int level;
  final double size;
  final bool still;

  @override
  State<VipAura> createState() => _VipAuraState();
}

class _VipAuraState extends State<VipAura> with SingleTickerProviderStateMixin {
  late final AnimationController _run = AnimationController(vsync: this, duration: const Duration(seconds: 7));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(VipAura old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    if (widget.still || MediaQuery.disableAnimationsOf(context)) {
      _run.stop();
    } else if (!_run.isAnimating) {
      _run.repeat();
    }
  }

  @override
  void dispose() {
    _run.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(child: RepaintBoundary(child: CustomPaint(size: Size.square(widget.size), painter: _AuraPainter(VipTierLook.of(widget.level), _run))));
}

class _AuraPainter extends CustomPainter {
  _AuraPainter(this.look, this.run) : super(repaint: run);
  final VipTierLook look;
  final Animation<double> run;

  @override
  void paint(Canvas canvas, Size s) {
    final c = s.center(Offset.zero), r = s.width / 2, box = Rect.fromCircle(center: c, radius: r);
    canvas.drawCircle(c, r, Paint()..shader = RadialGradient(colors: [look.glow.withValues(alpha: .60), look.glow.withValues(alpha: .34), look.glow.withValues(alpha: 0)], stops: const [.45, .72, 1]).createShader(box));
    final a = run.value * math.pi * 2;
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = r * .075
      ..shader = SweepGradient(transform: GradientRotation(a), colors: [look.light.withValues(alpha: 0), look.light, look.glow, look.light.withValues(alpha: 0), look.light, look.glow, look.light.withValues(alpha: 0)], stops: const [0, .14, .24, .46, .62, .74, 1]).createShader(box);
    canvas.drawCircle(c, r * .80, ring);
  }

  @override
  bool shouldRepaint(_AuraPainter old) => old.look != look;
}

/// Haftanın Boğaz Kupası şampiyonunun masadaki altın kupası.
class CupMark extends StatelessWidget {
  const CupMark({super.key, required this.height});
  final double height;

  @override
  Widget build(BuildContext context) => Image.asset('assets/okx/road/cup.webp', height: height, cacheHeight: (height * 3).round(), semanticLabel: 'Haftanın kupa şampiyonu');
}
