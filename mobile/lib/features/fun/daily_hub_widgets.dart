import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/app_theme.dart';
import '../../core/game_audio.dart';
import '../lobby/lobby_api.dart';
import '../../widgets/animated_frame.dart';

Map<String, dynamic> _m(dynamic v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
List<dynamic> _l(dynamic v) => v is List ? v : const [];
int _i(dynamic v) => v is int ? v : v is num ? v.toInt() : int.tryParse('$v') ?? 0;
String _money(int v) => v >= 1000000 ? '${(v / 1000000).toStringAsFixed(1)}M' : v >= 1000 ? '${(v / 1000).toStringAsFixed(v % 1000 == 0 ? 0 : 1)}K' : '$v';

/// Günlük Sandık: günün bütün görevleri bitince açılır. Hazırken sallanır ve
/// parlar; açılınca kapak kalkar, altın saçılır.
class DailyChestCard extends StatefulWidget {
  const DailyChestCard({super.key, required this.api, this.onClaimed, this.soundEnabled = true, this.width = 260, this.strip = false});
  final LobbyApiClient api;
  final VoidCallback? onClaimed;
  final bool soundEnabled;
  final double width;
  /// İnce, tam genişlik şerit (Etkinlikler sayfasının üstü).
  final bool strip;
  @override
  State<DailyChestCard> createState() => _DailyChestCardState();
}

class _DailyChestCardState extends State<DailyChestCard> with TickerProviderStateMixin {
  late final AnimationController _idle = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400))..repeat();
  late final AnimationController _open = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));
  Map<String, dynamic> _s = const {};
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _idle.dispose();
    _open.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final s = await widget.api.dailyChest();
      if (mounted) setState(() => _s = s);
    } catch (_) {}
  }

  Future<void> _claim() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final out = await widget.api.claimDailyChest();
      if (!mounted) return;
      if (out['ok'] == true) {
        unawaited(GameAudio.sfx('chest_open', enabled: widget.soundEnabled, volume: .85));
        unawaited(_open.forward(from: 0));
        final r = _m(out['reward']);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Günlük sandık: +${_money(_i(r['coins']))} altın • +${_money(_i(r['salon_chips']))} salon jetonu'), behavior: SnackBarBehavior.floating));
        widget.onClaimed?.call();
        await _load();
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final done = _i(_s['done']), total = _i(_s['total']);
    final ready = _s['ready'] == true && _s['claimed'] != true;
    final claimed = _s['claimed'] == true;
    final r = _m(_s['reward']);
    final button = SizedBox(
      height: widget.strip ? 34 : 30,
      child: FilledButton(
        style: FilledButton.styleFrom(backgroundColor: OkeyXColors.gold, foregroundColor: const Color(0xFF1B140A), padding: const EdgeInsets.symmetric(horizontal: 14)),
        onPressed: ready && !_busy ? () => unawaited(_claim()) : null,
        child: Text(claimed ? 'ALINDI' : ready ? 'SANDIĞI AÇ!' : 'KİLİTLİ', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900)),
      ),
    );
    final bar = ClipRRect(
      borderRadius: BorderRadius.circular(99),
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: total == 0 ? 0 : (done / total).clamp(0.0, 1.0)),
        duration: const Duration(milliseconds: 700),
        curve: Curves.easeOutCubic,
        builder: (_, v, __) => LinearProgressIndicator(value: v, minHeight: 7, backgroundColor: Colors.white10, valueColor: const AlwaysStoppedAnimation(OkeyXColors.gold)),
      ),
    );
    final art = SizedBox(width: widget.strip ? 58 : 86, height: widget.strip ? 52 : 80, child: RepaintBoundary(child: CustomPaint(painter: _ChestPainter(_idle, _open, ready: ready, claimed: claimed))));
    return AnimatedFrame(
      radius: widget.strip ? 16 : 18,
      width: ready ? 2.2 : 1.4,
      pulse: ready,
      period: Duration(milliseconds: ready ? 2600 : 6000),
      background: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF3B2A12), Color(0xFF1A140B)]),
      padding: EdgeInsets.symmetric(horizontal: 12, vertical: widget.strip ? 6 : 12),
      child: SizedBox(
        width: widget.strip ? double.infinity : widget.width - 24,
        child: widget.strip
            ? Row(children: [
                art,
                const SizedBox(width: 10),
                const Text('GÜNLÜK SANDIK', style: TextStyle(fontWeight: FontWeight.w900, color: OkeyXColors.gold, letterSpacing: 1, fontSize: 13)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(claimed ? 'Bugün açıldı • yarın yenisi' : 'Günlük görevler $done/$total • ${_money(_i(r['coins']))} altın + ${_money(_i(r['salon_chips']))} jeton', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: Colors.white70)),
                    const SizedBox(height: 5),
                    bar,
                  ]),
                ),
                const SizedBox(width: 12),
                button,
              ])
            : Row(children: [
                art,
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('GÜNLÜK SANDIK', style: TextStyle(fontWeight: FontWeight.w900, color: OkeyXColors.gold, letterSpacing: 1)),
                    const SizedBox(height: 3),
                    Text(claimed ? 'Bugün açıldı • yarın yenisi' : 'Günlük görevler $done/$total', style: const TextStyle(fontSize: 11, color: Colors.white70)),
                    const SizedBox(height: 6),
                    bar,
                    const SizedBox(height: 6),
                    Row(children: [
                      Expanded(child: Text('${_money(_i(r['coins']))} altın + ${_money(_i(r['salon_chips']))} jeton', style: const TextStyle(fontSize: 10, color: Colors.white60, fontWeight: FontWeight.w800))),
                      button,
                    ]),
                  ]),
                ),
              ]),
      ),
    );
  }
}

class _ChestPainter extends CustomPainter {
  _ChestPainter(this.idle, this.open, {required this.ready, required this.claimed}) : super(repaint: Listenable.merge([idle, open]));
  final Animation<double> idle;
  final Animation<double> open;
  final bool ready;
  final bool claimed;

  @override
  void paint(Canvas canvas, Size s) {
    final t = idle.value;
    final o = open.value;
    final u = s.shortestSide / 100;
    final c = Offset(s.width / 2, s.height * .62);
    final shake = ready && o == 0 ? math.sin(t * math.pi * 2 * 4) * (math.sin(t * math.pi * 2) > .4 ? .08 : 0) : 0.0;
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(shake);
    if (ready || o > 0) {
      canvas.drawCircle(Offset(0, -10 * u), 46 * u, Paint()..shader = RadialGradient(colors: [const Color(0xFFFFD86A).withValues(alpha: .45 + .2 * math.sin(t * math.pi * 2)), const Color(0x00FFD86A)]).createShader(Rect.fromCircle(center: Offset(0, -10 * u), radius: 46 * u)));
    }
    final body = RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(0, 12 * u), width: 76 * u, height: 42 * u), Radius.circular(6 * u));
    canvas.drawRRect(body, Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF9A5B2A), Color(0xFF5A3218)]).createShader(body.outerRect));
    canvas.drawRect(Rect.fromCenter(center: Offset(0, 12 * u), width: 76 * u, height: 7 * u), Paint()..color = const Color(0xFFE2B24A));
    canvas.drawRect(Rect.fromCenter(center: Offset(0, 12 * u), width: 8 * u, height: 42 * u), Paint()..color = const Color(0xFFE2B24A));
    // kapak
    canvas.save();
    canvas.translate(-38 * u, -9 * u);
    canvas.rotate(-Curves.easeOutBack.transform(o.clamp(0.0, 1.0)) * 1.1 - (claimed && o == 0 ? 1.1 : 0));
    final lid = RRect.fromRectAndCorners(Rect.fromLTWH(0, -22 * u, 76 * u, 22 * u), topLeft: Radius.circular(16 * u), topRight: Radius.circular(16 * u));
    canvas.drawRRect(lid, Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFB46C33), Color(0xFF7A4520)]).createShader(lid.outerRect));
    canvas.drawRect(Rect.fromLTWH(34 * u, -22 * u, 8 * u, 22 * u), Paint()..color = const Color(0xFFE2B24A));
    canvas.restore();
    canvas.drawCircle(Offset(0, 0), 5 * u, Paint()..color = const Color(0xFFFFE9A6));
    canvas.restore();
    if (o > 0 && o < 1) {
      final rnd = math.Random(5);
      for (var i = 0; i < 18; i++) {
        final a = -math.pi / 2 + (rnd.nextDouble() - .5) * 2.2;
        final sp = (40 + rnd.nextDouble() * 50) * u;
        final p = Curves.easeOut.transform(o);
        final pos = c + Offset(math.cos(a) * sp * p, -10 * u + math.sin(a) * sp * p + 60 * u * o * o);
        canvas.drawCircle(pos, 5 * u, Paint()..color = const Color(0xFFFFC93C).withValues(alpha: 1 - o));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _ChestPainter old) => old.ready != ready || old.claimed != claimed;
}

/// Kulüp haftası: haftalık görevler (ilerleme + tek tek SANDIK AL), haftanın en
/// çok puan getiren üyeleri. Görevler yalnız bu haftaki kulüp maçlarını sayar.
class ClubWeekPanel extends StatefulWidget {
  const ClubWeekPanel({super.key, required this.api, required this.club, this.onChanged, this.soundEnabled = true});
  final LobbyApiClient api;
  final Map<String, dynamic> club;
  final VoidCallback? onChanged;
  final bool soundEnabled;
  @override
  State<ClubWeekPanel> createState() => _ClubWeekPanelState();
}

class _ClubWeekPanelState extends State<ClubWeekPanel> {
  bool _busy = false;

  Future<void> _claim(String id) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final out = await widget.api.claimClubTask(id);
      if (!mounted) return;
      if (out['ok'] == true) {
        unawaited(GameAudio.sfx('chest_open', enabled: widget.soundEnabled, volume: .8));
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Kulüp sandığı: +${_money(_i(out['reward']))} altın'), behavior: SnackBarBehavior.floating));
        widget.onChanged?.call();
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tasks = _l(widget.club['tasks']).map(_m).toList();
    final week = _m(widget.club['week']);
    final top = _l(week['top']).map(_m).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), gradient: const LinearGradient(colors: [Color(0xFF253B6B), Color(0xFF16233F)]), border: Border.all(color: const Color(0x667EA4FF))),
        child: Row(children: [
          const Icon(Icons.shield_moon_rounded, color: Color(0xFF9DB8FF)),
          const SizedBox(width: 8),
          Expanded(child: Text('KULÜP HAFTASI • ${_i(week['games'])} maç • ${_i(week['wins'])} galibiyet', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900))),
          Text('${_i(week['points'])} puan', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: Color(0xFFFFD86A))),
        ]),
      ),
      const SizedBox(height: 8),
      for (final t in tasks)
        Padding(
          padding: const EdgeInsets.only(bottom: 7),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${t['title']}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900)),
                const SizedBox(height: 3),
                ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: (_i(t['progress']) / math.max(1, _i(t['target']))).clamp(0.0, 1.0)),
                    duration: const Duration(milliseconds: 700),
                    curve: Curves.easeOutCubic,
                    builder: (_, v, __) => LinearProgressIndicator(value: v, minHeight: 7, backgroundColor: Colors.white10, valueColor: AlwaysStoppedAnimation(t['complete'] == true ? OkeyXColors.gold : const Color(0xFF7EA4FF))),
                  ),
                ),
                const SizedBox(height: 2),
                Text('${_i(t['progress'])}/${_i(t['target'])} • ödül ${_money(_i(t['reward_chips']))} altın', style: const TextStyle(fontSize: 9.5, color: Colors.white54)),
              ]),
            ),
            const SizedBox(width: 8),
            SizedBox(
              height: 30,
              child: FilledButton(
                style: FilledButton.styleFrom(backgroundColor: OkeyXColors.gold, foregroundColor: const Color(0xFF1B140A), padding: const EdgeInsets.symmetric(horizontal: 10)),
                onPressed: t['complete'] == true && t['claimed'] != true && !_busy ? () => unawaited(_claim('${t['id']}')) : null,
                child: Text(t['claimed'] == true ? 'ALINDI' : t['complete'] == true ? 'SANDIK AL' : 'DEVAM', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w900)),
              ),
            ),
          ]),
        ),
      if (top.isNotEmpty) ...[
        const SizedBox(height: 4),
        const Text('HAFTANIN YILDIZLARI', style: TextStyle(fontSize: 10, color: OkeyXColors.gold, fontWeight: FontWeight.w900, letterSpacing: .8)),
        const SizedBox(height: 4),
        for (var i = 0; i < math.min(5, top.length); i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: Row(children: [
              SizedBox(width: 24, child: Text('${i + 1}.', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: i == 0 ? const Color(0xFFFFD86A) : Colors.white60))),
              Expanded(child: Text('${top[i]['name']}', style: const TextStyle(fontSize: 11))),
              Text('${_i(top[i]['points'])} puan', style: const TextStyle(fontSize: 10, color: Colors.white60)),
            ]),
          ),
      ],
    ]);
  }
}
