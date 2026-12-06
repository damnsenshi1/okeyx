import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/app_theme.dart';
import '../../core/game_audio.dart';
import '../../widgets/okx_ds.dart';

/// "Oyun Başlıyor": sade ve kısa. Hafif karartma, mod rozeti, oyuncular
/// yerlerine süzülür, sonda kısa bir "BAŞLA!". Uçan taş, ışın, geri sayım yok.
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
  late final int _totalMs = math.max(900, widget.untilMs - _startMs);
  late final AnimationController _clock = AnimationController(vsync: this, duration: Duration(milliseconds: _totalMs))..forward();
  bool _go = false;

  @override
  void initState() {
    super.initState();
    _clock.addListener(_tickClock);
  }

  void _tickClock() {
    final leftMs = _totalMs * (1 - _clock.value);
    if (!_go && leftMs < 650) {
      _go = true;
      GameAudio.sfx('game_go', enabled: widget.sound, volume: .7);
      setState(() {});
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  Map<String, dynamic> _at(int seat) => widget.players.firstWhere((p) => (p['seat'] as num?)?.toInt() == seat, orElse: () => const <String, dynamic>{});

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final accent = widget.accent;
    return Material(
      color: Colors.transparent,
      child: AnimatedBuilder(
        animation: _clock,
        builder: (context, _) {
          final ms = _clock.value * _totalMs;
          final leftMs = _totalMs - ms;
          final enter = Curves.easeOutCubic.transform((ms / 450).clamp(0.0, 1.0));
          final exit = ((260 - leftMs) / 260).clamp(0.0, 1.0); // son çeyrek saniye: sönerek kaybolur
          final fade = enter * (1 - exit);
          final cy = size.height * .48;
          final seatPos = <int, Offset>{
            0: Offset(size.width / 2, size.height - 54),
            1: Offset(size.width - 96, cy),
            2: Offset(size.width / 2, 58),
            3: Offset(96, cy),
          };
          return IgnorePointer(
            ignoring: false,
            child: Stack(children: [
              Positioned.fill(child: ColoredBox(color: const Color(0xFF07021A).withValues(alpha: .62 * fade))),
              for (var rel = 0; rel < 4; rel++) _seatCard(rel, seatPos[rel]!, enter, fade),
              // Orta: mod + bahis, sonra "BAŞLA!"
              Center(
                child: Opacity(
                  opacity: fade,
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    child: _go
                        ? Text('BAŞLA!', key: const ValueKey('go'), style: TextStyle(fontFamily: OkeyXFonts.number, fontSize: 54, letterSpacing: 4, color: const Color(0xFFFFE08A), shadows: [Shadow(color: accent, blurRadius: 18), const Shadow(color: Colors.black87, blurRadius: 8, offset: Offset(0, 3))]))
                        : Column(key: const ValueKey('mode'), mainAxisSize: MainAxisSize.min, children: [
                            Text(widget.modeLabel, style: TextStyle(fontFamily: OkeyXFonts.number, fontSize: 26, letterSpacing: 3, color: Colors.white, shadows: [Shadow(color: accent, blurRadius: 14)])),
                            const SizedBox(height: 6),
                            Row(mainAxisSize: MainAxisSize.min, children: [
                              if (widget.turbo) _chip('★ TURBO', OkeyXColors.gold),
                              if (widget.turbo) const SizedBox(width: 6),
                              _chip(widget.stakeLabel, Colors.white70),
                            ]),
                          ]),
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
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), color: Colors.black.withValues(alpha: .35), border: Border.all(color: color.withValues(alpha: .6))),
        child: Text(text, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: color, letterSpacing: .8)),
      );

  Widget _seatCard(int rel, Offset pos, double enter, double fade) {
    final seat = (widget.viewerSeat + rel) % 4;
    final p = _at(seat);
    final name = '${p['name'] ?? 'Oyuncu'}';
    final mine = rel == 0;
    final from = switch (rel) { 0 => const Offset(0, 36), 1 => const Offset(48, 0), 2 => const Offset(0, -36), _ => const Offset(-48, 0) };
    final o = Offset.lerp(from, Offset.zero, enter)!;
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
    return Positioned(left: pos.dx - 75 + o.dx, top: pos.dy - 25 + o.dy, child: Opacity(opacity: fade, child: card));
  }
}
