import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/app_theme.dart';
import '../../widgets/okx_kit.dart';
import '../lobby/lobby_api.dart';

Map<String, dynamic> _m(Object? v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
List<dynamic> _l(Object? v) => v is List ? v : const [];
int _i(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;

String slotCompact(int v) => okxShort(v);

/// Salon odasının canlı durumu: 3 sn'de bir yenilenir; odaya girince oturur,
/// çıkınca kalkar. Ağ hatası oyunu durdurmaz, yalnız sosyal kısım bekler.
class SlotRoomController extends ChangeNotifier {
  SlotRoomController(this.api);
  final LobbyApiClient api;
  Map<String, dynamic> state = const {};
  Timer? _timer;
  bool _disposed = false;

  List<Map<String, dynamic>> get players => _l(state['players']).map(_m).toList();
  List<Map<String, dynamic>> get others => players.where((p) => p['me'] != true).toList();
  List<Map<String, dynamic>> get chat => _l(state['chat']).map(_m).toList();
  List<Map<String, dynamic>> get ticker => _l(state['ticker']).map(_m).toList();
  Map<String, dynamic> get ranking => _m(state['ranking']);
  String get roomName => '${_m(state['room'])['name'] ?? 'Salon'}';

  Future<void> start() async {
    try {
      final out = await api.slotRoomJoin();
      if (!_disposed && out['ok'] == true) {
        state = out;
        notifyListeners();
      }
    } catch (_) {}
    _timer = Timer.periodic(const Duration(seconds: 3), (_) => unawaited(refresh()));
  }

  Future<void> refresh() async {
    try {
      var out = await api.slotRoomState();
      if (out['ok'] != true && out['code'] == 'not_in_room') out = await api.slotRoomJoin();
      if (_disposed || out['ok'] != true) return;
      state = out;
      notifyListeners();
    } catch (_) {}
  }

  Future<String?> send(String text) async {
    try {
      final out = await api.slotRoomChat(text);
      if (out['ok'] == true) {
        await refresh();
        return null;
      }
      return switch ('${out['code']}') {
        'slow_down' => 'Biraz yavaş yaz.',
        'account_muted' => 'Sohbetin şu an kapalı.',
        'not_in_room' => 'Odaya yeniden bağlanılıyor…',
        _ => 'Mesaj gönderilemedi.',
      };
    } catch (_) {
      return 'Mesaj gönderilemedi.';
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    try {
      unawaited(api.slotRoomLeave().catchError((_) {}));
    } catch (_) {}
    super.dispose();
  }
}

/// Odadaki bir oyuncunun koltuğu: avatar, VIP, isim, salon jetonu; son kazanç parlar.
class SlotSeat extends StatelessWidget {
  const SlotSeat({super.key, required this.player, this.size = 48, this.onTap});
  final Map<String, dynamic>? player;
  final double size;
  /// Koltuğa dokun: oyuncunun profil kartı (profil, hediye, arkadaş ekle).
  final ValueChanged<Map<String, dynamic>>? onTap;

  @override
  Widget build(BuildContext context) {
    final p = player;
    if (p == null) {
      return SizedBox(
        width: size + 30,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: size,
            height: size,
            decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.black26, border: Border.all(color: Colors.white12, width: 1.4)),
            child: const Icon(Icons.event_seat_rounded, color: Colors.white24, size: 20),
          ),
          const SizedBox(height: 3),
          const Text('Boş', style: TextStyle(fontSize: 10, color: Colors.white30, fontWeight: FontWeight.w700)),
        ]),
      );
    }
    final vip = _i(p['vip']);
    final win = _i(p['last_win']);
    final seat = SizedBox(
      width: size + 34,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
          // Kazanç anı: altın parlama + etrafa saçılan altınlar (2 sn).
          if (win > 0)
            Positioned.fill(
              child: IgnorePointer(
                child: OverflowBox(
                  maxWidth: size * 2.6,
                  maxHeight: size * 2.6,
                  child: TweenAnimationBuilder<double>(
                    key: ValueKey('burst-${p['player_id']}-$win'),
                    tween: Tween(begin: 0, end: 1),
                    duration: const Duration(milliseconds: 1900),
                    builder: (context, v, _) => v >= 1 ? const SizedBox.shrink() : CustomPaint(size: Size.square(size * 2.6), painter: _CoinBurstPainter(v, big: win >= 100000)),
                  ),
                ),
              ),
            ),
          Container(
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: vip > 0 ? const LinearGradient(colors: [Color(0xFFFFE08A), Color(0xFFB57A1E)]) : null,
              color: vip > 0 ? null : Colors.white24,
            ),
            child: OkxAvatar(name: '${p['name'] ?? 'Oyuncu'}', imageUrl: p['avatar_url'] == null ? null : '${p['avatar_url']}', size: size),
          ),
          if (vip > 0)
            Positioned(
              left: 0,
              right: 0,
              bottom: -6,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                  decoration: BoxDecoration(color: const Color(0xFF2E0E66), borderRadius: BorderRadius.circular(6), border: Border.all(color: const Color(0xFFE2B24A))),
                  child: Text('VIP$vip', style: const TextStyle(fontSize: 8.5, fontWeight: FontWeight.w900, color: Color(0xFFFFE08A))),
                ),
              ),
            ),
        ]),
        const SizedBox(height: 7),
        Text('${p['name'] ?? 'Oyuncu'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: Colors.white)),
        Text(slotCompact(_i(p['chips'])), style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: Color(0xFFFFE3A0))),
        if (win > 0)
          TweenAnimationBuilder<double>(
            key: ValueKey('win-${p['player_id']}-$win'),
            tween: Tween(begin: 0, end: 1),
            duration: const Duration(milliseconds: 2600),
            builder: (context, v, child) => Opacity(opacity: (1 - ((v - .7) / .3).clamp(0.0, 1.0)), child: Transform.translate(offset: Offset(0, -6 * v), child: child)),
            child: Text('+${slotCompact(win)}', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: Color(0xFF5CF0A8))),
          ),
      ]),
    );
    if (onTap == null || p['me'] == true) return seat;
    return GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => onTap!(p), child: seat);
  }
}

/// Kazanan koltuğun etrafına saçılan altınlar ve parlama halkası.
class _CoinBurstPainter extends CustomPainter {
  _CoinBurstPainter(this.t, {this.big = false});
  final double t;
  final bool big;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r0 = size.width * .22;
    final fade = (1 - t).clamp(0.0, 1.0);
    // Parlama halkası
    canvas.drawCircle(c, r0 + size.width * .18 * t, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3 * fade
      ..color = const Color(0xFFFFD45A).withValues(alpha: .8 * fade));
    canvas.drawCircle(c, r0 * 1.1, Paint()..color = const Color(0xFFFFE08A).withValues(alpha: .25 * fade)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10));
    final n = big ? 16 : 10;
    for (var i = 0; i < n; i++) {
      final a = (i / n) * 6.283 + (i.isEven ? .2 : 0);
      final dist = r0 + size.width * (big ? .32 : .24) * Curves.easeOut.transform(t);
      final drop = 40 * t * t; // hafif yerçekimi
      final pos = c + Offset(dist * math.cos(a), dist * math.sin(a) + drop);
      final coin = 3.2 + (i % 3);
      canvas.drawCircle(pos, coin, Paint()..color = const Color(0xFFFFC93A).withValues(alpha: fade));
      canvas.drawCircle(pos, coin * .55, Paint()..color = const Color(0xFFFFF1B0).withValues(alpha: fade));
    }
  }

  @override
  bool shouldRepaint(covariant _CoinBurstPainter old) => old.t != t;
}

/// Büyük kazanç şeridi: bütün salonlardaki son büyük kazançlar kayar.
class SlotTicker extends StatelessWidget {
  const SlotTicker({super.key, required this.rows});
  final List<Map<String, dynamic>> rows;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return const SizedBox.shrink();
    final last = rows.last;
    final pool = '${last['jackpot'] ?? ''}';
    final text = pool.isNotEmpty
        ? '🎉 ${last['name']} ${pool == 'super' ? 'SÜPER' : 'MİNİ'} HAVUZU kazandı: +${slotCompact(_i(last['payout']))}'
        : '🔥 ${last['name']} büyük kazandı: +${slotCompact(_i(last['payout']))}';
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 400),
      transitionBuilder: (c, a) => FadeTransition(opacity: a, child: SlideTransition(position: Tween(begin: const Offset(0, .6), end: Offset.zero).animate(a), child: c)),
      child: Container(
        key: ValueKey('${last['at']}-${last['name']}'),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        decoration: BoxDecoration(color: const Color(0xCC1A0838), borderRadius: BorderRadius.circular(99), border: Border.all(color: const Color(0x99E2B24A))),
        child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFFFFE3A0))),
      ),
    );
  }
}

/// Oda sohbeti ve günlük sıralama tek pencerede (iki sekme).
Future<void> showSlotRoomSheet(BuildContext context, SlotRoomController room, {int initialTab = 0, ValueChanged<String>? onMessage, VoidCallback? onClaimed}) async {
  final controller = TextEditingController();
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: const Color(0xF51A1133),
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
    builder: (sheetContext) => DefaultTabController(
      length: 2,
      initialIndex: initialTab,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(sheetContext).bottom),
        child: SizedBox(
          height: MediaQuery.sizeOf(sheetContext).height * .78,
          child: AnimatedBuilder(
            animation: room,
            builder: (context, _) {
              final rank = room.ranking;
              final today = _l(rank['today']).map(_m).toList();
              final prizes = _l(rank['prizes']).map(_i).toList();
              final claimable = _i(rank['claimable']);
              return Column(children: [
                const SizedBox(height: 8),
                TabBar(
                  indicatorColor: OkeyXColors.gold,
                  labelColor: OkeyXColors.gold,
                  unselectedLabelColor: Colors.white54,
                  tabs: [Tab(text: '${room.roomName} SOHBET'), const Tab(text: 'GÜNLÜK SIRALAMA')],
                ),
                Expanded(
                  child: TabBarView(children: [
                    // Sohbet
                    Column(children: [
                      Expanded(
                        child: ListView(
                          reverse: true,
                          padding: const EdgeInsets.all(12),
                          children: [
                            for (final c in room.chat.reversed)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 6),
                                child: RichText(
                                  text: TextSpan(children: [
                                    TextSpan(text: '${c['name']}: ', style: const TextStyle(fontWeight: FontWeight.w900, color: Color(0xFFFFE08A), fontSize: 13)),
                                    TextSpan(text: '${c['text']}', style: const TextStyle(color: Colors.white, fontSize: 13)),
                                  ]),
                                ),
                              ),
                            if (room.chat.isEmpty) const Padding(padding: EdgeInsets.all(20), child: Text('Odada henüz mesaj yok. İlk selamı sen ver!', textAlign: TextAlign.center, style: TextStyle(color: Colors.white54))),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                        child: Row(children: [
                          Expanded(
                            child: TextField(
                              controller: controller,
                              maxLength: 120,
                              style: const TextStyle(color: Colors.white),
                              decoration: InputDecoration(
                                counterText: '',
                                hintText: 'Odaya yaz…',
                                hintStyle: const TextStyle(color: Colors.white38),
                                filled: true,
                                fillColor: Colors.white.withValues(alpha: .06),
                                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                              ),
                              onSubmitted: (_) {},
                            ),
                          ),
                          const SizedBox(width: 8),
                          IconButton.filled(
                            style: IconButton.styleFrom(backgroundColor: OkeyXColors.gold),
                            icon: const Icon(Icons.send_rounded, color: Color(0xFF1D1338)),
                            onPressed: () async {
                              final text = controller.text.trim();
                              if (text.isEmpty) return;
                              final err = await room.send(text);
                              if (err == null) {
                                controller.clear();
                              } else {
                                onMessage?.call(err);
                              }
                            },
                          ),
                        ]),
                      ),
                    ]),
                    // Sıralama
                    ListView(padding: const EdgeInsets.all(14), children: [
                      Text('Bugün slotta en çok kazananlar. Gün sonunda ilk 3: ${prizes.map(slotCompact).join(' / ')} salon jetonu.', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70, fontSize: 12.5, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 10),
                      if (claimable > 0)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: OkxButton.green(
                            label: 'DÜNÜN ÖDÜLÜNÜ AL • +${slotCompact(claimable)}',
                            icon: Icons.emoji_events_rounded,
                            expand: true,
                            onTap: () async {
                              try {
                                final out = await room.api.slotRankClaim();
                                onMessage?.call(out['ok'] == true ? 'Sıralama ödülü alındı: +${slotCompact(_i(out['prize']))} jeton' : 'Ödül alınamadı.');
                                await room.refresh();
                                onClaimed?.call();
                              } catch (_) {
                                onMessage?.call('Ödül alınamadı.');
                              }
                            },
                          ),
                        ),
                      for (final r in today)
                        Container(
                          margin: const EdgeInsets.only(bottom: 6),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                          decoration: BoxDecoration(color: Colors.white.withValues(alpha: .05), borderRadius: BorderRadius.circular(12), border: Border.all(color: _i(r['rank']) <= 3 ? const Color(0x88E2B24A) : Colors.white10)),
                          child: Row(children: [
                            SizedBox(width: 30, child: Text(_i(r['rank']) == 1 ? '🥇' : _i(r['rank']) == 2 ? '🥈' : _i(r['rank']) == 3 ? '🥉' : '${r['rank']}.', style: const TextStyle(fontSize: 16, color: Colors.white70, fontWeight: FontWeight.w900))),
                            Expanded(child: Text('${r['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800))),
                            Text('+${slotCompact(_i(r['won']))}', style: const TextStyle(color: Color(0xFF5CF0A8), fontWeight: FontWeight.w900)),
                          ]),
                        ),
                      if (today.isEmpty) const Padding(padding: EdgeInsets.all(20), child: Text('Bugün henüz kazanan yok. İlk sen ol!', textAlign: TextAlign.center, style: TextStyle(color: Colors.white54))),
                    ]),
                  ]),
                ),
              ]);
            },
          ),
        ),
      ),
    ),
  );
}
