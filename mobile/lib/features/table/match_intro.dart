import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/app_theme.dart';
import '../../core/game_audio.dart';

/// "Oyun Başlıyor": tek, sakin ve şık bir an. Masa hafifçe kararır, ortada altın
/// halkalı bir madalyon belirir (mod + bahis), üzerinden bir kez ışık geçer,
/// yazı yumuşakça "BAŞLA"ya döner ve madalyon sönerek kaybolur.
/// Kayan kart, uçan taş, ışın, geri sayım yok; hiçbir şey gidip gelmez.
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

class _MatchIntroState extends State<MatchIntro> with SingleTickerProviderStateMixin {
  late final int _startMs = DateTime.now().millisecondsSinceEpoch;
  late final int _totalMs = math.max(1100, widget.untilMs - _startMs);
  late final AnimationController _clock = AnimationController(vsync: this, duration: Duration(milliseconds: _totalMs))..forward();
  bool _go = false;

  @override
  void initState() {
    super.initState();
    _clock.addListener(() {
      final left = _totalMs * (1 - _clock.value);
      if (!_go && left < 700) {
        _go = true;
        GameAudio.sfx('game_go', enabled: widget.sound, volume: .6);
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = widget.accent;
    return Material(
      color: Colors.transparent,
      child: AnimatedBuilder(
        animation: _clock,
        builder: (context, _) {
          final ms = _clock.value * _totalMs;
          final left = _totalMs - ms;
          final appear = Curves.easeOutCubic.transform((ms / 420).clamp(0.0, 1.0));
          final vanish = Curves.easeInCubic.transform(((300 - left) / 300).clamp(0.0, 1.0));
          final fade = appear * (1 - vanish);
          // Işık süzmesi: madalyon belirdikten sonra bir kez soldan sağa.
          final sweep = ((ms - 380) / 700).clamp(0.0, 1.0);
          final scale = (.94 + .06 * appear) * (1 + .05 * vanish);
          return IgnorePointer(
            child: Stack(children: [
              Positioned.fill(child: ColoredBox(color: const Color(0xFF07021A).withValues(alpha: .48 * fade))),
              Center(
                child: Opacity(
                  opacity: fade,
                  child: Transform.scale(
                    scale: scale,
                    child: SizedBox(
                      width: 230,
                      height: 230,
                      child: Stack(alignment: Alignment.center, children: [
                        // Yumuşak hale
                        Container(
                          width: 230,
                          height: 230,
                          decoration: BoxDecoration(shape: BoxShape.circle, gradient: RadialGradient(colors: [accent.withValues(alpha: .45), accent.withValues(alpha: 0)])),
                        ),
                        // Madalyon
                        Container(
                          width: 176,
                          height: 176,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: const SweepGradient(colors: [Color(0xFFFFF1C2), Color(0xFFE9A93A), Color(0xFF8A5A14), Color(0xFFE9A93A), Color(0xFFFFF1C2)]),
                            boxShadow: [BoxShadow(color: accent.withValues(alpha: .55), blurRadius: 30), const BoxShadow(color: Color(0x99000000), blurRadius: 14, offset: Offset(0, 8))],
                          ),
                          padding: const EdgeInsets.all(6),
                          child: ClipOval(
                            child: Stack(fit: StackFit.expand, children: [
                              DecoratedBox(decoration: BoxDecoration(gradient: RadialGradient(center: const Alignment(0, -.35), colors: [Color.lerp(accent, Colors.white, .15)!, Color.lerp(accent, Colors.black, .55)!]))),
                              // Işık şeridi
                              if (sweep > 0 && sweep < 1)
                                Transform.translate(
                                  offset: Offset(-200 + 400 * Curves.easeInOut.transform(sweep), 0),
                                  child: Transform.rotate(
                                    angle: .45,
                                    child: Center(
                                      child: Container(
                                        width: 46,
                                        height: 300,
                                        decoration: BoxDecoration(gradient: LinearGradient(colors: [Colors.white.withValues(alpha: 0), Colors.white.withValues(alpha: .38), Colors.white.withValues(alpha: 0)])),
                                      ),
                                    ),
                                  ),
                                ),
                              Center(
                                child: AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 320),
                                  switchInCurve: Curves.easeOutCubic,
                                  switchOutCurve: Curves.easeInCubic,
                                  transitionBuilder: (child, a) => FadeTransition(opacity: a, child: ScaleTransition(scale: Tween<double>(begin: .92, end: 1).animate(a), child: child)),
                                  child: _go
                                      ? Text('BAŞLA', key: const ValueKey('go'), style: TextStyle(fontFamily: OkeyXFonts.number, fontSize: 38, letterSpacing: 3, color: const Color(0xFFFFF1C2), shadows: [Shadow(color: Colors.black.withValues(alpha: .6), blurRadius: 8, offset: const Offset(0, 3))]))
                                      : Column(key: const ValueKey('mode'), mainAxisSize: MainAxisSize.min, children: [
                                          Text(widget.modeLabel, textAlign: TextAlign.center, style: TextStyle(fontFamily: OkeyXFonts.number, fontSize: 22, height: 1.05, letterSpacing: 1.5, color: Colors.white, shadows: [Shadow(color: Colors.black.withValues(alpha: .6), blurRadius: 6, offset: const Offset(0, 2))])),
                                          const SizedBox(height: 8),
                                          _chip(widget.stakeLabel, const Color(0xFFFFE08A)),
                                          if (widget.turbo) ...[const SizedBox(height: 5), _chip('★ TURBO', OkeyXColors.gold)],
                                        ]),
                                ),
                              ),
                            ]),
                          ),
                        ),
                      ]),
                    ),
                  ),
                ),
              ),
            ]),
          );
        },
      ),
    );
  }

  Widget _chip(String text, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), color: Colors.black.withValues(alpha: .35), border: Border.all(color: color.withValues(alpha: .6))),
        child: Text(text, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: color, letterSpacing: .8)),
      );
}
