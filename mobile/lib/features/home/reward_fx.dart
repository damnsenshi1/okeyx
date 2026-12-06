import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/app_theme.dart';
import '../../core/game_audio.dart';
import '../../widgets/okx_3d.dart';
import '../../widgets/okx_ds.dart';
import '../../widgets/okx_kit.dart';

String _fmt(int v) => v.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.');

/// Günlük çark: eğik (3D) altın çerçeveli, yanıp sönen ampullü çark.
/// Dilimler sunucudaki (yönetici panelinde ayarlanan) ödüllerdir; çark
/// sunucunun seçtiği dilimde durur, geçtiği her dilimde tık sesi çıkar.
class PrizeWheelDialog extends StatefulWidget {
  const PrizeWheelDialog({super.key, required this.reward, required this.segments, this.reducedMotion = false, this.sound = true});
  final int reward;
  final List<int> segments;
  final bool reducedMotion;
  final bool sound;

  @override
  State<PrizeWheelDialog> createState() => _PrizeWheelDialogState();
}

class _PrizeWheelDialogState extends State<PrizeWheelDialog> with TickerProviderStateMixin {
  static const _fallback = [500, 1000, 1500, 2500, 5000, 10000, 25000];
  late final List<int> rewards = widget.segments.where((x) => x >= 0).isNotEmpty ? widget.segments : _fallback;
  late final AnimationController _spin;
  late final Animation<double> _turns;
  late final AnimationController _bulbs = AnimationController(vsync: this, duration: const Duration(milliseconds: 520))..repeat();
  late final AnimationController _win = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));
  late final AnimationController _flick = AnimationController(vsync: this, duration: const Duration(milliseconds: 160));
  int _lastTickSeg = -1;
  int _lastTickMs = 0;
  bool _done = false;
  late final int _index;

  @override
  void initState() {
    super.initState();
    final idx = rewards.indexOf(widget.reward);
    _index = idx < 0 ? 0 : idx;
    final segment = 1 / rewards.length;
    // Dilimin ortasında değil, hafif rastgele bir yerinde dursun (daha gerçekçi).
    final jitter = (math.Random().nextDouble() - .5) * segment * .6;
    final target = 5.0 - ((_index + .5) * segment) + jitter;
    // 9 sn, 5 tur: yumuşak başlar, çok uzun ve yavaş süzülür; son dilimlerde "tık… tık…" gerilimi.
    _spin = AnimationController(vsync: this, duration: widget.reducedMotion ? const Duration(milliseconds: 500) : const Duration(milliseconds: 9000));
    _turns = CurvedAnimation(parent: _spin, curve: const Cubic(.22, .52, .14, 1)).drive(Tween(begin: 0.0, end: target));
    _turns.addListener(_tick);
    GameAudio.sfx('wheel_spin', enabled: widget.sound, volume: .7);
    _spin.forward().whenComplete(() async {
      if (!mounted) return;
      setState(() => _done = true);
      HapticFeedback.heavyImpact();
      GameAudio.sfx('wheel_win', enabled: widget.sound, volume: .95);
      Future<void>.delayed(const Duration(milliseconds: 250), () => GameAudio.sfx('coin_shower', enabled: widget.sound, volume: .7));
      _win.forward();
      await Future<void>.delayed(const Duration(milliseconds: 2400));
      if (mounted) Navigator.of(context).pop();
    });
  }

  void _tick() {
    final seg = ((_turns.value % 1) * rewards.length).floor();
    if (seg != _lastTickSeg) {
      _lastTickSeg = seg;
      final now = DateTime.now().millisecondsSinceEpoch;
      _flick.forward(from: 0);
      // Hızlı dönüşte saniyede onlarca ses açmasın: en fazla 90 ms'de bir tık.
      if (now - _lastTickMs < 90) return;
      _lastTickMs = now;
      if (_spin.value < .985) {
        GameAudio.sfx('wheel_tick', enabled: widget.sound, volume: _spin.value > .75 ? .9 : .5);
        if (_spin.value > .7) HapticFeedback.selectionClick();
      }
    }
  }

  @override
  void dispose() {
    _spin.dispose();
    _bulbs.dispose();
    _win.dispose();
    _flick.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final h = math.min(size.height * .80, 470.0);
    final k = h / Okx3D.wheelCanvas.height;
    final w = Okx3D.wheelCanvas.width * k;
    final r = Okx3D.wheelFaceR * k;
    final c = Okx3D.wheelCenter * k;
    Widget layer(String asset) => Positioned.fill(child: Image.asset(asset, fit: BoxFit.fill, gaplessPlayback: true, filterQuality: FilterQuality.medium));
    return Center(
      child: Material(
        color: Colors.transparent,
        child: Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
          Row(mainAxisSize: MainAxisSize.min, children: [
            SizedBox(
              width: w,
              height: h,
              child: Stack(clipBehavior: Clip.none, children: [
                // Arkadaki sıcak hale
                Positioned(left: c.dx - r * 1.6, top: c.dy - r * 1.6, width: r * 3.2, height: r * 3.2, child: const DecoratedBox(decoration: BoxDecoration(shape: BoxShape.circle, gradient: RadialGradient(colors: [Color(0x55FFB84A), Color(0x00FFB84A)])))),
                layer(Okx3D.wheelBase),
                Positioned(
                  left: c.dx - r,
                  top: c.dy - r,
                  width: r * 2,
                  height: r * 2,
                  child: AnimatedBuilder(
                    animation: _turns,
                    builder: (_, child) => Transform.rotate(angle: _turns.value * 2 * math.pi, child: child),
                    child: RepaintBoundary(child: AnimatedBuilder(animation: _win, builder: (context, _) => CustomPaint(size: Size.square(r * 2), painter: WheelFacePainter(rewards, highlight: _done ? _index : -1, glow: _win.value)))),
                  ),
                ),
                // Cam parlaması (sabit): yüzü 3D gösterir
                Positioned(left: c.dx - r, top: c.dy - r, width: r * 2, height: r * 2, child: IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(shape: BoxShape.circle, gradient: RadialGradient(center: const Alignment(-.35, -.45), radius: .9, colors: [Colors.white.withValues(alpha: .20), Colors.white.withValues(alpha: 0), Colors.black.withValues(alpha: .22)], stops: const [0, .45, 1]))))),
                // Ampuller sırayla yanar; kazanınca hızlı yanıp söner
                AnimatedBuilder(animation: _bulbs, builder: (context, _) {
                  final fast = _done ? (_bulbs.value * 4).floor().isEven : _bulbs.value < .5;
                  return Positioned.fill(child: Image.asset(fast ? Okx3D.wheelRimA : Okx3D.wheelRimB, fit: BoxFit.fill, gaplessPlayback: true));
                }),
                layer(Okx3D.wheelHub),
                // İbre: her dilim geçişinde hafifçe sekip geri döner
                Positioned.fill(child: AnimatedBuilder(animation: _flick, builder: (context, child) => Transform.rotate(alignment: const Alignment(0, -.84), angle: -.16 * math.sin(_flick.value * math.pi) * (1 - _spin.value * .4), child: child), child: Image.asset(Okx3D.wheelPointer, fit: BoxFit.fill))),
              ]),
            ),
          ]),
          // Başlık
          Positioned(top: -6, child: ShaderMask(
            shaderCallback: (rr) => const LinearGradient(colors: [Color(0xFFFFF1A8), Color(0xFFFFC845), Color(0xFFFF9A2E)]).createShader(rr),
            child: const Text('ŞANS ÇARKI', style: TextStyle(fontFamily: OkeyXFonts.number, fontSize: 24, color: Colors.white, letterSpacing: 2, shadows: [Shadow(color: Colors.black54, blurRadius: 6, offset: Offset(0, 2))])),
          )),
          if (_done) const Positioned.fill(child: OkxCoinRain(count: 26, burstFrom: Offset(.5, .45))),
          Positioned(
            bottom: 8,
            child: AnimatedBuilder(
              animation: _win,
              builder: (context, _) => Opacity(
                opacity: _win.value.clamp(0, 1),
                child: Transform.scale(
                  scale: .5 + .5 * Curves.elasticOut.transform(_win.value),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 8),
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), gradient: const LinearGradient(colors: [Color(0xEE3A1670), Color(0xEE1C0B3E)]), border: Border.all(color: const Color(0xFFFFD45A), width: 2), boxShadow: const [BoxShadow(color: Color(0x88FFB52E), blurRadius: 24)]),
                    child: Text('+${_fmt(widget.reward)} ALTIN', style: const TextStyle(fontFamily: OkeyXFonts.number, fontSize: 28, color: Color(0xFFFFD45A), shadows: [Shadow(color: Color(0xFFFF9A2E), blurRadius: 18)])),
                  ),
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

/// Çark yüzü: gradyanlı dilimler, altın ayraçlar, kazanan dilim parlar.
class WheelFacePainter extends CustomPainter {
  WheelFacePainter(this.rewards, {this.highlight = -1, this.glow = 0});
  final List<int> rewards;
  final int highlight;
  final double glow;

  static const colors = [
    [Color(0xFFE0476A), Color(0xFF8E1B3A)],
    [Color(0xFF3A8EE0), Color(0xFF361495)],
    [Color(0xFFF0B53A), Color(0xFFA36A10)],
    [Color(0xFF35C49A), Color(0xFF2E127B)],
    [Color(0xFF7EC59A), Color(0xFF3E735A)],
    [Color(0xFFF07A3A), Color(0xFFA33E10)],
    [Color(0xFF35B4D6), Color(0xFF2C0E80)],
    [Color(0xFFE05ACB), Color(0xFF8A1B78)],
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    final rect = Rect.fromCircle(center: c, radius: r);
    final sweep = 2 * math.pi / rewards.length;
    for (var i = 0; i < rewards.length; i++) {
      final start = -math.pi / 2 + i * sweep;
      final pair = colors[i % colors.length];
      final paint = Paint()..shader = RadialGradient(colors: [pair[0], pair[1]], stops: const [.25, 1]).createShader(rect);
      canvas.drawArc(rect, start, sweep, true, paint);
      if (i == highlight && glow > 0) {
        canvas.drawArc(rect, start, sweep, true, Paint()..color = Colors.white.withValues(alpha: .35 * glow));
      }
      // Altın ayraç
      final edge = c + Offset(math.cos(start), math.sin(start)) * r;
      canvas.drawLine(c, edge, Paint()..color = const Color(0xFFFFD979)..strokeWidth = 2.2);
      // Yazı
      final angle = start + sweep / 2;
      canvas.save();
      canvas.translate(c.dx + math.cos(angle) * r * .64, c.dy + math.sin(angle) * r * .64);
      canvas.rotate(angle + math.pi / 2);
      final v = rewards[i];
      final text = v >= 1000000 ? '${(v / 1000000).toStringAsFixed(v % 1000000 == 0 ? 0 : 1)}M' : v >= 1000 ? '${v ~/ 1000}K' : '$v';
      final tp = TextPainter(
        text: TextSpan(text: text, style: TextStyle(color: Colors.white, fontSize: r * .15, fontWeight: FontWeight.w900, shadows: const [Shadow(color: Colors.black87, blurRadius: 4, offset: Offset(0, 1))])),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
      canvas.restore();
    }
    // İçe doğru gölge (derinlik)
    canvas.drawCircle(c, r, Paint()..shader = const RadialGradient(colors: [Color(0x00000000), Color(0x00000000), Color(0x66000000)], stops: [0, .8, 1]).createShader(rect));
  }

  @override
  bool shouldRepaint(covariant WheelFacePainter old) => old.highlight != highlight || old.glow != glow || old.rewards != rewards;
}

/// Şans sandığı (gerçek 3D, Blender): sandık sallanır, kilit açılır, kapak kalkar,
/// içinden ışık ve dönen 3D altınlar fışkırır.
class ChestOpenDialog extends StatefulWidget {
  const ChestOpenDialog({super.key, required this.reward, this.reducedMotion = false, this.sound = true});
  final int reward;
  final bool reducedMotion;
  final bool sound;

  @override
  State<ChestOpenDialog> createState() => _ChestOpenDialogState();
}

class _ChestOpenDialogState extends State<ChestOpenDialog> with TickerProviderStateMixin {
  // 0-.30 sallanma, .30 kilit, .34-.70 kapak açılır (24 kare), .45+ ödül.
  late final AnimationController _c = AnimationController(vsync: this, duration: widget.reducedMotion ? const Duration(milliseconds: 600) : const Duration(milliseconds: 3400));
  late final Animation<double> _lid = CurvedAnimation(parent: _c, curve: const Interval(.34, .70, curve: Curves.easeOutCubic));
  bool _unlocked = false, _burst = false;

  @override
  void initState() {
    super.initState();
    GameAudio.sfx('chest_shake', enabled: widget.sound, volume: .8);
    _c.addListener(() {
      if (_c.value > .30 && !_unlocked) {
        _unlocked = true;
        HapticFeedback.mediumImpact();
        GameAudio.sfx('chest_unlock', enabled: widget.sound, volume: .85);
        GameAudio.sfx('chest_open', enabled: widget.sound, volume: .8);
      }
      if (_c.value > .45 && !_burst) {
        _burst = true;
        HapticFeedback.heavyImpact();
        GameAudio.sfx('coin_shower', enabled: widget.sound, volume: .8);
        setState(() {});
      }
    });
    _c.forward().whenComplete(() async {
      await Future<void>.delayed(const Duration(milliseconds: 900));
      if (mounted) Navigator.of(context).pop();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final box = math.min(size.height * .62, 330.0);
    return Center(
      child: Material(
        color: Colors.transparent,
        child: SizedBox(
          width: math.min(size.width, box * 2.2),
          height: math.min(size.height * .95, box + 120),
          child: Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
            // Işık huzmeleri
            AnimatedBuilder(animation: _c, builder: (context, _) {
              final b = ((_c.value - .42) / .4).clamp(0.0, 1.0);
              if (b <= 0) return const SizedBox.shrink();
              return Transform.rotate(angle: _c.value * .8, child: CustomPaint(size: Size.square(box * 1.9), painter: _RaysPainter(b)));
            }),
            AnimatedBuilder(
              animation: _c,
              builder: (context, child) {
                final t = _c.value;
                final shake = t < .30 ? math.sin(t * 95) * 7 * (t / .30) : 0.0;
                final bounce = t < .30 ? 0.0 : math.sin(((t - .30) / .15).clamp(0.0, 1.0) * math.pi) * -10;
                final pop = Curves.easeOutBack.transform((t / .12).clamp(0.0, 1.0));
                return Transform.translate(offset: Offset(shake, bounce + 10), child: Transform.rotate(angle: shake * .006, child: Transform.scale(scale: .7 + .3 * pop, child: child)));
              },
              child: OkxFrames(frames: Okx3D.chest, progress: _lid, size: Size.square(box), cacheWidth: 420),
            ),
            if (_burst) const Positioned.fill(child: OkxCoinRain(count: 28, burstFrom: Offset(.5, .5), duration: Duration(milliseconds: 2000))),
            Positioned(
              top: 0,
              child: ShaderMask(
                shaderCallback: (r) => const LinearGradient(colors: [Color(0xFFFFF1A8), Color(0xFFFFC845), Color(0xFFFF9A2E)]).createShader(r),
                child: const Text('ŞANS SANDIĞI', style: TextStyle(fontFamily: OkeyXFonts.number, fontSize: 24, color: Colors.white, letterSpacing: 2, shadows: [Shadow(color: Colors.black54, blurRadius: 6, offset: Offset(0, 2))])),
              ),
            ),
            Positioned(
              bottom: 0,
              child: AnimatedBuilder(
                animation: _c,
                builder: (context, _) {
                  final b = ((_c.value - .5) / .3).clamp(0.0, 1.0);
                  return Opacity(
                    opacity: b,
                    child: Transform.scale(
                      scale: .5 + .5 * Curves.elasticOut.transform(b),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 8),
                        decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), gradient: const LinearGradient(colors: [Color(0xEE3A1670), Color(0xEE1C0B3E)]), border: Border.all(color: const Color(0xFFFFD45A), width: 2), boxShadow: const [BoxShadow(color: Color(0x88FFB52E), blurRadius: 24)]),
                        child: Text('+${_fmt(widget.reward)} ALTIN', style: const TextStyle(fontFamily: OkeyXFonts.number, fontSize: 28, color: Color(0xFFFFD45A), shadows: [Shadow(color: Color(0xFFFF9A2E), blurRadius: 18)])),
                      ),
                    ),
                  );
                },
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

class _RaysPainter extends CustomPainter {
  _RaysPainter(this.b);
  final double b;
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    for (var i = 0; i < 14; i++) {
      final a = i * math.pi * 2 / 14;
      final p1 = c + Offset(math.cos(a - .09), math.sin(a - .09)) * r;
      final p2 = c + Offset(math.cos(a + .09), math.sin(a + .09)) * r;
      canvas.drawPath(Path()..moveTo(c.dx, c.dy)..lineTo(p1.dx, p1.dy)..lineTo(p2.dx, p2.dy)..close(), Paint()..shader = RadialGradient(colors: [const Color(0xFFFFE58A).withValues(alpha: .38 * b), const Color(0x00FFE58A)]).createShader(Rect.fromCircle(center: c, radius: r)));
    }
    canvas.drawCircle(c, r * .45, Paint()..shader = RadialGradient(colors: [const Color(0xFFFFE58A).withValues(alpha: .45 * b), const Color(0x00FFE58A)]).createShader(Rect.fromCircle(center: c, radius: r * .45)));
  }
  @override
  bool shouldRepaint(_RaysPainter old) => old.b != b;
}

/// Günlük giriş ödülü (oyun açılınca günde bir kez): 7 günlük takvim, bugünün kutusu
/// parlar; AL'a basınca kutu sallanır, açılır, 3D altınlar fışkırır ve sayaç döner.
class DailyRewardSplash extends StatefulWidget {
  const DailyRewardSplash({super.key, required this.rewards, required this.streakBefore, required this.onClaim, this.sound = true});
  final List<int> rewards;
  /// Dünkü seri (bugün alınırsa streakBefore+1. gün olur; seri bozulduysa 0 ver).
  final int streakBefore;
  /// Sunucuya talep: (ödül, yeni seri) döner; null hata demektir.
  final Future<(int, int)?> Function() onClaim;
  final bool sound;
  @override
  State<DailyRewardSplash> createState() => _DailyRewardSplashState();
}

class _DailyRewardSplashState extends State<DailyRewardSplash> with TickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1200))..repeat(reverse: true);
  late final AnimationController _open = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600));
  bool _busy = false, _done = false;
  int _reward = 0;
  late int _today = (widget.streakBefore % 7) + 1;
  String _error = '';

  @override
  void dispose() {
    _pulse.dispose();
    _open.dispose();
    super.dispose();
  }

  Future<void> _claim() async {
    if (_busy || _done) return;
    setState(() { _busy = true; _error = ''; });
    GameAudio.sfx('chest_shake', enabled: widget.sound, volume: .6);
    final out = await widget.onClaim();
    if (!mounted) return;
    if (out == null) {
      setState(() { _busy = false; _error = 'Ödül şu an alınamadı, birazdan tekrar dene.'; });
      return;
    }
    setState(() { _reward = out.$1; _today = out.$2; _done = true; _busy = false; });
    HapticFeedback.heavyImpact();
    GameAudio.sfx('daily_claim', enabled: widget.sound, volume: .9);
    Future<void>.delayed(const Duration(milliseconds: 300), () => GameAudio.sfx('coin_shower', enabled: widget.sound, volume: .7));
    await _open.forward();
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final w = math.min(760.0, size.width - 40);
    final rewards = widget.rewards.length >= 7 ? widget.rewards : const [2500, 3000, 3500, 4000, 5000, 6500, 10000];
    return Center(
      child: Material(
        color: Colors.transparent,
        child: Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
          SizedBox(
            width: w,
            child: OkxPanel(
              glow: true,
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const OkxRibbon('Günlük Giriş Ödülü', height: 42),
                const SizedBox(height: 4),
                Text(_done ? 'Tebrikler! Yarın yine gel, serin büyüsün.' : 'Her gün gir, ödülün büyüsün. 7. gün büyük sandık!', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: Color(0xFFE9DFFF))),
                const SizedBox(height: 10),
                Row(children: [
                  for (var i = 1; i <= 7; i++) ...[
                    if (i > 1) const SizedBox(width: 6),
                    Expanded(flex: i == 7 ? 14 : 10, child: _day(i, rewards[i - 1])),
                  ],
                ]),
                const SizedBox(height: 12),
                if (_error.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(_error, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Color(0xFFFF8FA2)))),
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  if (!_done) OkxButton.ghost(label: 'SONRA', height: 44, onTap: _busy ? null : () => Navigator.of(context).pop()),
                  if (!_done) const SizedBox(width: 10),
                  AnimatedBuilder(
                    animation: _pulse,
                    builder: (context, child) => Transform.scale(scale: _done ? 1 : 1 + .05 * _pulse.value, child: child),
                    child: OkxButton.green(label: _done ? '+${_fmt(_reward)} ALTIN' : (_busy ? 'AÇILIYOR…' : '$_today. GÜN ÖDÜLÜNÜ AL'), icon: _done ? Icons.check_circle_rounded : Icons.card_giftcard_rounded, height: 48, fontSize: 14, onTap: _done || _busy ? null : _claim),
                  ),
                ]),
              ]),
            ),
          ),
          if (_done) const Positioned.fill(child: IgnorePointer(child: OkxCoinRain(count: 26, burstFrom: Offset(.5, .45)))),
        ]),
      ),
    );
  }

  Widget _day(int day, int reward) {
    final past = day < _today || (_done && day == _today);
    final today = day == _today;
    final big = day == 7;
    return AnimatedBuilder(
      animation: Listenable.merge([_pulse, _open]),
      builder: (context, _) {
        final glow = today && !_done ? _pulse.value : 0.0;
        final shake = today && _busy ? math.sin(DateTime.now().millisecondsSinceEpoch / 30) * 3 : 0.0;
        final pop = today && _done ? Curves.elasticOut.transform(_open.value.clamp(0.0, 1.0)) : 0.0;
        return Transform.translate(
          offset: Offset(shake, -6 * pop),
          child: Transform.scale(
            scale: 1 + .08 * pop + .03 * glow,
            child: Container(
              height: 112,
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                gradient: today || big ? okxGoldRim : null,
                color: today || big ? null : Colors.white.withValues(alpha: .12),
                boxShadow: [if (today) BoxShadow(color: const Color(0xFFFFC845).withValues(alpha: .35 + .4 * glow), blurRadius: 12 + 14 * glow)],
              ),
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: past ? const [Color(0xFF1E5A44), Color(0xFF0E2E24)] : big ? const [Color(0xFF5A2A8A), Color(0xFF2A0F55)] : const [Color(0xFF3A2470), Color(0xFF1C0F42)]),
                ),
                child: Stack(children: [
                  Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Text('$day. GÜN', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, color: today ? const Color(0xFFFFE08A) : Colors.white70, letterSpacing: .6)),
                    const SizedBox(height: 4),
                    SizedBox(height: big ? 46 : 38, child: big ? OkxFrames(frames: Okx3D.chest, progress: AlwaysStoppedAnimation(today && _done ? _open.value : 0), cacheWidth: 160) : OkxCoin3D(size: 36, fps: today ? 18 : 0.0001)),
                    const SizedBox(height: 4),
                    FittedBox(child: Text(_fmt(reward), style: const TextStyle(fontFamily: OkeyXFonts.number, fontSize: 15, color: Color(0xFFFFE3A0)))),
                  ]),
                  if (past) const Positioned(right: 5, top: 5, child: Icon(Icons.check_circle_rounded, size: 18, color: Color(0xFF5CF0A8))),
                ]),
              ),
            ),
          ),
        );
      },
    );
  }
}
