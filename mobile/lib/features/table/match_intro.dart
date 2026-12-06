import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/app_theme.dart';
import '../../core/game_audio.dart';
import '../../core/okx_perf.dart';
import '../../widgets/okx_ds.dart';

/// "Oyun Başlıyor" sineması: oyuncular dört yandan kayarak gelir, ortada onlarca
/// taş havada karılır, kalp atışı sesli büyük geri sayım, sonunda taşlar dört
/// oyuncuya fırlar ve "BAŞLA!" patlaması.
class MatchIntro extends StatefulWidget {
  const MatchIntro({
    super.key,
    required this.untilMs,
    required this.players,
    required this.viewerSeat,
    required this.modeLabel,
    required this.stakeLabel,
    required this.accent,
    this.turbo = false,
    this.sound = true,
    this.reduced = false,
    this.avatarOf,
  });
  final int untilMs;
  final List<Map<String, dynamic>> players;
  final int viewerSeat;
  final String modeLabel;
  final String stakeLabel;
  final Color accent;
  final bool turbo;
  final bool sound;
  final bool reduced;
  final String? Function(Map<String, dynamic> p)? avatarOf;

  @override
  State<MatchIntro> createState() => _MatchIntroState();
}

class _MatchIntroState extends State<MatchIntro> with TickerProviderStateMixin {
  late final int _startMs = DateTime.now().millisecondsSinceEpoch;
  late final int _totalMs = math.max(1200, widget.untilMs - _startMs);
  late final AnimationController _clock = AnimationController(vsync: this, duration: Duration(milliseconds: _totalMs))..forward();
  late final AnimationController _spin = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400))..repeat();
  late final AnimationController _beat = AnimationController(vsync: this, duration: const Duration(milliseconds: 520));
  int _lastLeft = -1;
  bool _go = false;
  final _tiles = <_FlyTile>[];

  @override
  void initState() {
    super.initState();
    final r = math.Random(3);
    for (var i = 0; i < (widget.reduced || OkxPerf.low ? 12 : 44); i++) {
      _tiles.add(_FlyTile(r.nextDouble() * math.pi * 2, .25 + r.nextDouble() * .75, r.nextDouble() * math.pi * 2, (r.nextDouble() - .5) * 6, .7 + r.nextDouble() * .5, i % 4));
    }
    GameAudio.sfx('tile_shuffle', enabled: widget.sound, volume: .75);
    _clock.addListener(_tickClock);
  }

  void _tickClock() {
    final leftMs = _totalMs * (1 - _clock.value);
    final left = (leftMs / 1000).ceil();
    if (left != _lastLeft && left > 0) {
      _lastLeft = left;
      _beat.forward(from: 0);
      GameAudio.sfx('count_beat', enabled: widget.sound, volume: .9);
    }
    if (!_go && leftMs < 520) {
      _go = true;
      GameAudio.sfx('game_go', enabled: widget.sound, volume: .85);
      setState(() {});
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    _spin.dispose();
    _beat.dispose();
    super.dispose();
  }

  Map<String, dynamic> _at(int seat) => widget.players.firstWhere((p) => (p['seat'] as num?)?.toInt() == seat, orElse: () => const <String, dynamic>{});

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final accent = widget.accent;
    return Material(
      color: const Color(0xFF07021A),
      child: AnimatedBuilder(
        animation: Listenable.merge([_clock, _spin, _beat]),
        builder: (context, _) {
          final t = _clock.value;
          final enter = Curves.easeOutBack.transform((t * _totalMs / 700).clamp(0.0, 1.0));
          final leftMs = _totalMs * (1 - t);
          final left = math.max(1, (leftMs / 1000).ceil());
          final deal = ((520 - leftMs) / 520).clamp(0.0, 1.0); // son yarım saniye: taşlar oyunculara uçar
          final beat = Curves.easeOut.transform(_beat.value);
          final cx = size.width / 2, cy = size.height * .48;
          final seatPos = <int, Offset>{
            0: Offset(cx, size.height - 54),
            1: Offset(size.width - 96, cy),
            2: Offset(cx, 58),
            3: Offset(96, cy),
          };
          Offset seatOf(int rel) => seatPos[rel]!;
          return Stack(children: [
            // Arka plan: modun renginde ışık, dönen ışınlar
            Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(gradient: RadialGradient(center: const Alignment(0, -.05), radius: 1.0, colors: [accent.withValues(alpha: .55), const Color(0xFF1A0A3E), const Color(0xFF07021A)], stops: const [0, .5, 1])))),
            Positioned.fill(child: CustomPaint(painter: _RaysPainter(_spin.value, accent))),
            // Uçan taşlar
            for (final tile in _tiles) _tileWidget(tile, t, deal, cx, cy, size, seatOf),
            // Merkez: geri sayım
            Positioned(
              left: cx - 80,
              top: cy - 80,
              width: 160,
              height: 160,
              child: Opacity(
                opacity: (1 - deal * 1.6).clamp(0.0, 1.0),
                child: Stack(alignment: Alignment.center, children: [
                  CustomPaint(size: const Size.square(160), painter: _RingPainter(1 - (leftMs % 1000) / 1000, accent)),
                  Transform.scale(
                    scale: 1.25 - .25 * beat,
                    child: Text('$left', style: TextStyle(fontFamily: OkeyXFonts.number, fontSize: 84, height: 1, color: Colors.white, shadows: [Shadow(color: accent, blurRadius: 28), const Shadow(color: Colors.black, blurRadius: 8, offset: Offset(0, 3))])),
                  ),
                ]),
              ),
            ),
            // Oyuncular dört yandan gelir
            for (var rel = 0; rel < 4; rel++) _seatCard(rel, seatOf(rel), enter, size),
            // Mod rozeti
            Positioned(
              left: 0,
              right: 0,
              top: size.height * .2,
              child: Opacity(
                opacity: enter.clamp(0.0, 1.0) * (1 - deal),
                child: Column(children: [
                  Text(widget.modeLabel, style: TextStyle(fontFamily: OkeyXFonts.number, fontSize: 22, letterSpacing: 3, color: Colors.white, shadows: [Shadow(color: accent, blurRadius: 16)])),
                  const SizedBox(height: 4),
                  Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    if (widget.turbo) _chip('★ TURBO', OkeyXColors.gold),
                    if (widget.turbo) const SizedBox(width: 6),
                    _chip(widget.stakeLabel, Colors.white70),
                  ]),
                ]),
              ),
            ),
            // BAŞLA!
            if (_go)
              Center(
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: 1),
                  duration: const Duration(milliseconds: 520),
                  curve: Curves.easeOutBack,
                  builder: (context, v, _) => Opacity(
                    opacity: v.clamp(0.0, 1.0),
                    child: Transform.scale(
                      scale: .4 + .9 * v,
                      child: ShaderMask(
                        shaderCallback: (r) => const LinearGradient(colors: [Color(0xFFFFF4C2), Color(0xFFFFC845), Color(0xFFFF8A2E)]).createShader(r),
                        child: const Text('BAŞLA!', style: TextStyle(fontFamily: OkeyXFonts.number, fontSize: 72, color: Colors.white, letterSpacing: 4, shadows: [Shadow(color: Colors.black87, blurRadius: 10, offset: Offset(0, 4))])),
                      ),
                    ),
                  ),
                ),
              ),
          ]);
        },
      ),
    );
  }

  Widget _chip(String text, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), color: Colors.black.withValues(alpha: .35), border: Border.all(color: color.withValues(alpha: .6))),
        child: Text(text, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: color, letterSpacing: .8)),
      );

  Widget _tileWidget(_FlyTile tile, double t, double deal, double cx, double cy, Size size, Offset Function(int) seatOf) {
    // Havada karışan taşlar: merkez etrafında dönen, takla atan bir bulut.
    final orbit = _spin.value * math.pi * 2 * tile.speed + tile.angle;
    final radius = math.min(size.width, size.height) * .30 * tile.radius * (.55 + .45 * math.sin(t * math.pi));
    var p = Offset(cx + math.cos(orbit) * radius * 1.5, cy + math.sin(orbit) * radius * .75);
    if (deal > 0) {
      final target = seatOf(tile.seat);
      p = Offset.lerp(p, target, Curves.easeInCubic.transform(deal))!;
    }
    final rot = tile.rot + _spin.value * tile.tumble;
    final w = 22.0 * tile.scale, h = w * 1.4;
    return Positioned(
      left: p.dx - w / 2,
      top: p.dy - h / 2,
      child: Opacity(
        opacity: ((t * _totalMs / 250).clamp(0.0, 1.0)) * (1 - deal * .8),
        child: Transform(
          alignment: Alignment.center,
          transform: Matrix4.identity()..setEntry(3, 2, .002)..rotateZ(rot)..rotateY(math.sin(rot) * .9),
          child: Container(
            width: w,
            height: h,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(w * .18),
              gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFFFFBF0), Color(0xFFEDE3CC), Color(0xFFCFC1A1)]),
              boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 6, offset: Offset(0, 3))],
            ),
          ),
        ),
      ),
    );
  }

  Widget _seatCard(int rel, Offset pos, double enter, Size size) {
    final seat = (widget.viewerSeat + rel) % 4;
    final p = _at(seat);
    final name = '${p['name'] ?? 'Oyuncu'}';
    final mine = rel == 0;
    final from = switch (rel) { 0 => const Offset(0, 140), 1 => const Offset(220, 0), 2 => const Offset(0, -140), _ => const Offset(-220, 0) };
    final o = Offset.lerp(from, Offset.zero, enter.clamp(0.0, 1.1))!;
    final card = Container(
      width: 150,
      padding: const EdgeInsets.fromLTRB(6, 6, 12, 6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(99),
        gradient: LinearGradient(colors: mine ? [widget.accent.withValues(alpha: .85), const Color(0xEE1C0B3E)] : const [Color(0xEE2C1660), Color(0xEE140830)]),
        border: Border.all(color: mine ? const Color(0xFFFFD45A) : const Color(0x66FFE3A0), width: mine ? 2 : 1.2),
        boxShadow: [const BoxShadow(color: Color(0x88000000), blurRadius: 12, offset: Offset(0, 5)), if (mine) BoxShadow(color: widget.accent.withValues(alpha: .5), blurRadius: 18)],
      ),
      child: Row(children: [
        OkxFramedAvatar(name: name, imageUrl: widget.avatarOf?.call(p), frameId: '${p['profile_frame'] ?? ''}', size: 38),
        const SizedBox(width: 7),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w900, color: Colors.white)),
            Text(mine ? 'SEN' : (p['bot'] == true ? 'BOT' : 'LV ${(p['level'] as num?)?.toInt() ?? 1}'), style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: mine ? const Color(0xFFFFE08A) : Colors.white54)),
          ]),
        ),
      ]),
    );
    return Positioned(left: pos.dx - 75 + o.dx, top: pos.dy - 25 + o.dy, child: Opacity(opacity: enter.clamp(0.0, 1.0), child: card));
  }
}

class _FlyTile {
  _FlyTile(this.angle, this.radius, this.rot, this.tumble, this.scale, this.seat) : speed = .6 + (angle % 1) * .8;
  final double angle, radius, rot, tumble, scale;
  final int seat;
  final double speed;
}

class _RaysPainter extends CustomPainter {
  _RaysPainter(this.t, this.color);
  final double t;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height * .48);
    final r = size.longestSide * .8;
    for (var i = 0; i < 16; i++) {
      final a = t * math.pi * 2 * .25 + i * math.pi * 2 / 16;
      final p1 = c + Offset(math.cos(a - .05), math.sin(a - .05)) * r;
      final p2 = c + Offset(math.cos(a + .05), math.sin(a + .05)) * r;
      canvas.drawPath(Path()..moveTo(c.dx, c.dy)..lineTo(p1.dx, p1.dy)..lineTo(p2.dx, p2.dy)..close(), Paint()..shader = RadialGradient(colors: [color.withValues(alpha: .16), color.withValues(alpha: 0)]).createShader(Rect.fromCircle(center: c, radius: r)));
    }
  }
  @override
  bool shouldRepaint(_RaysPainter old) => old.t != t;
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.p, this.color);
  final double p;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawCircle(rect.center, size.width / 2 - 6, Paint()..color = Colors.black.withValues(alpha: .35));
    canvas.drawCircle(rect.center, size.width / 2 - 6, Paint()..style = PaintingStyle.stroke..strokeWidth = 6..color = Colors.white12);
    canvas.drawArc(rect.deflate(6), -math.pi / 2, math.pi * 2 * p, false, Paint()..style = PaintingStyle.stroke..strokeWidth = 6..strokeCap = StrokeCap.round..shader = SweepGradient(colors: [const Color(0xFFFFE08A), color, const Color(0xFFFFE08A)]).createShader(rect));
  }
  @override
  bool shouldRepaint(_RingPainter old) => old.p != p;
}
