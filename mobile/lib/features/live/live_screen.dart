import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/app_theme.dart';
import '../../core/live_hub.dart';
import '../../widgets/game_mode_picker.dart';
import '../../widgets/okx_kit.dart';
import '../lobby/lobby_api.dart';

/// OkeyX Canlı: gerçek zamanlı sosyal vitrin.
/// Yalnız şu an geçerli içerik: oynanan ve katılınabilir masalar, aktif
/// etkinlikler, son dakikaların hareketleri. Kapanan masa / biten etkinlik
/// sunucudan zaten gelmez; ekran 5 sn'de bir ve canlı hat olaylarında yenilenir.
class LiveScreen extends StatefulWidget {
  const LiveScreen({super.key, required this.api, required this.onJoin, required this.onWatch, this.onEvents});

  final LobbyApiClient api;
  final Future<void> Function(String roomId) onJoin;
  final void Function(String roomId) onWatch;
  final VoidCallback? onEvents;

  @override
  State<LiveScreen> createState() => _LiveScreenState();
}

class _LiveScreenState extends State<LiveScreen> with SingleTickerProviderStateMixin {
  Map<String, dynamic> _data = const {};
  bool _loading = true;
  String _error = '';
  String _filter = 'all';
  Timer? _timer;
  StreamSubscription<Map<String, dynamic>>? _sub;
  late final AnimationController _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..repeat(reverse: true);
  final Set<String> _seenActivity = <String>{};
  bool _firstLoad = true;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => unawaited(_load()));
    _sub = LiveHub.instance.events.listen((ev) {
      if ('${ev['type']}' == 'live_connected') unawaited(_load());
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _sub?.cancel();
    _pulse.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final out = await widget.api.liveNow();
      if (!mounted) return;
      setState(() {
        _data = out;
        _loading = false;
        _error = '';
      });
      if (_firstLoad) {
        _firstLoad = false;
        for (final a in _list(out['activity'])) {
          _seenActivity.add('${_map(a)['id']}');
        }
      }
    } catch (_) {
      if (mounted) setState(() { _loading = false; _error = 'Canlı veriler alınamadı • yeniden deneniyor'; });
    }
  }

  List<Map<String, dynamic>> get _tables {
    final rows = _list(_data['tables']).map(_map).toList();
    return switch (_filter) {
      'join' => rows.where((t) => t['joinable'] == true).toList(),
      'watch' => rows.where((t) => t['can_spectate'] == true).toList(),
      'friends' => rows.where((t) => _int(t['friends']) > 0).toList(),
      _ => rows,
    };
  }

  @override
  Widget build(BuildContext context) {
    final stats = _map(_data['stats']);
    return Scaffold(
      backgroundColor: OkeyXColors.ink,
      body: OkxRoom(
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
            child: Column(children: [
              Row(children: [
                _roundBtn(Icons.arrow_back_rounded, () => Navigator.of(context).maybePop()),
                const SizedBox(width: 10),
                _liveDot(),
                const SizedBox(width: 8),
                const Text('CANLI', style: TextStyle(fontFamily: OkeyXFonts.serif, fontSize: 22, fontWeight: FontWeight.w800, color: OkeyXColors.cream, letterSpacing: 1)),
                const SizedBox(width: 14),
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(children: [
                      _stat(Icons.circle, '${_int(stats['online'])}', 'çevrimiçi', OkeyXColors.neon),
                      _stat(Icons.sports_esports_rounded, '${_int(stats['playing'])}', 'oyunda', OkeyXColors.gold),
                      _stat(Icons.table_restaurant_rounded, '${_int(stats['live_tables'])}', 'canlı masa', OkeyXColors.cyan),
                      _stat(Icons.event_seat_rounded, '${_int(stats['open_tables'])}', 'boş koltuklu', OkeyXColors.mint),
                    ]),
                  ),
                ),
              ]),
              const SizedBox(height: 8),
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator(color: OkeyXColors.gold))
                    : LayoutBuilder(builder: (context, c) {
                        final wide = c.maxWidth > 760;
                        final tables = _tablesPanel();
                        final side = _sidePanel();
                        return wide
                            ? Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Expanded(flex: 13, child: tables), const SizedBox(width: 10), Expanded(flex: 7, child: side)])
                            : ListView(children: [SizedBox(height: c.maxHeight * .9, child: tables), const SizedBox(height: 10), SizedBox(height: c.maxHeight * .9, child: side)]);
                      }),
              ),
              if (_error.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(_error, style: const TextStyle(fontSize: 10.5, color: OkeyXColors.amber, fontWeight: FontWeight.w700))),
            ]),
          ),
        ),
      ),
    );
  }

  // ───────── masalar ─────────
  Widget _tablesPanel() {
    final rows = _tables;
    return _panel(
      title: 'MASALAR',
      trailing: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          for (final f in const [('all', 'Tümü'), ('join', 'Katıl'), ('watch', 'İzle'), ('friends', 'Arkadaşlar')]) _chip(f.$1, f.$2),
        ]),
      ),
      child: rows.isEmpty
          ? _empty(Icons.table_restaurant_rounded, _filter == 'friends' ? 'Şu an masada arkadaşın yok.' : 'Şu an açık ya da oynanan masa yok.', 'Yeni bir masa kurup arkadaşlarını çağırabilirsin.')
          : LayoutBuilder(builder: (context, c) {
              final cols = math.max(1, (c.maxWidth / 300).floor());
              return GridView.builder(
                padding: EdgeInsets.zero,
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: cols, mainAxisSpacing: 8, crossAxisSpacing: 8, mainAxisExtent: 136),
                itemCount: rows.length,
                itemBuilder: (_, i) => _TableCard(key: ValueKey(rows[i]['room_id']), t: rows[i], pulse: _pulse, onJoin: widget.onJoin, onWatch: widget.onWatch),
              );
            }),
    );
  }

  // ───────── etkinlik + akış ─────────
  Widget _sidePanel() {
    final events = _list(_data['events']).map(_map).toList();
    final feed = _list(_data['activity']).map(_map).toList();
    final now = _int(_data['server_time'], fallback: DateTime.now().millisecondsSinceEpoch ~/ 1000);
    return Column(children: [
      if (events.isNotEmpty) ...[
        _panel(
          title: 'AKTİF ETKİNLİK',
          fill: false,
          child: Column(children: [
            for (final e in events.take(2))
              GestureDetector(
                onTap: widget.onEvents,
                child: Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    gradient: const LinearGradient(colors: [Color(0xFF281951), Color(0xFF1B1137)]),
                    border: Border.all(color: OkeyXColors.gold.withValues(alpha: .45)),
                  ),
                  child: Row(children: [
                    const Icon(Icons.emoji_events_rounded, color: OkeyXColors.gold, size: 22),
                    const SizedBox(width: 9),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${e['title'] ?? 'Etkinlik'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w900, color: OkeyXColors.cream)),
                      if ('${e['subtitle'] ?? ''}'.isNotEmpty) Text('${e['subtitle']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10.5, color: OkeyXColors.muted)),
                    ])),
                    _countdown(_int(e['ends_at']) - now),
                  ]),
                ),
              ),
          ]),
        ),
        const SizedBox(height: 8),
      ],
      Expanded(
        child: _panel(
          title: 'SON HAREKETLER',
          child: feed.isEmpty
              ? _empty(Icons.bolt_rounded, 'Şu an sakin.', 'Yeni masalar ve büyük kazançlar burada anında görünür.')
              : ListView.builder(
                  padding: EdgeInsets.zero,
                  itemCount: feed.length,
                  itemBuilder: (_, i) {
                    final row = feed[i];
                    final fresh = !_seenActivity.contains('${row['id']}');
                    if (fresh) _seenActivity.add('${row['id']}');
                    return _ActivityTile(key: ValueKey(row['id']), row: row, now: now, fresh: fresh, onJoin: widget.onJoin, onWatch: widget.onWatch, tables: _list(_data['tables']).map(_map).toList());
                  },
                ),
        ),
      ),
    ]);
  }

  // ───────── parçalar ─────────
  Widget _panel({required String title, required Widget child, Widget? trailing, bool fill = true}) => Container(
        padding: const EdgeInsets.fromLTRB(10, 9, 10, 10),
        decoration: BoxDecoration(
          color: const Color(0xCC110B21),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: OkeyXColors.gold.withValues(alpha: .22)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            Text(title, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 1.4, color: OkeyXColors.gold)),
            const SizedBox(width: 10),
            if (trailing != null) Expanded(child: Align(alignment: Alignment.centerRight, child: trailing)),
          ]),
          const SizedBox(height: 8),
          if (fill) Flexible(fit: FlexFit.loose, child: child) else child,
        ]),
      );

  Widget _chip(String id, String label) {
    final on = _filter == id;
    return Padding(
      padding: const EdgeInsets.only(left: 6),
      child: Semantics(
        button: true,
        selected: on,
        label: 'Masa filtresi: $label',
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            if (_filter != id) setState(() => _filter = id);
          },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              color: on ? OkeyXColors.gold.withValues(alpha: .2) : const Color(0x22121F18),
              border: Border.all(color: on ? OkeyXColors.gold : OkeyXColors.line2, width: on ? 1.4 : 1),
              boxShadow: on ? const [BoxShadow(color: Color(0x1FE2B24A), blurRadius: 8, offset: Offset(0, 2))] : null,
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (on) ...[
                const Icon(Icons.check_rounded, size: 12, color: OkeyXColors.gold),
                const SizedBox(width: 4),
              ],
              Text(label, style: TextStyle(fontSize: 10.5, fontWeight: on ? FontWeight.w900 : FontWeight.w800, color: on ? OkeyXColors.gold : OkeyXColors.muted)),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _stat(IconData icon, String value, String label, Color color) => Container(
        margin: const EdgeInsets.only(right: 6),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(color: const Color(0xCC140D27), borderRadius: BorderRadius.circular(14), border: Border.all(color: color.withValues(alpha: .3))),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: icon == Icons.circle ? 8 : 13, color: color),
          const SizedBox(width: 5),
          Text(value, style: TextStyle(fontFamily: OkeyXFonts.number, fontSize: 13, color: color)),
          const SizedBox(width: 4),
          Text(label, style: const TextStyle(fontSize: 10.5, color: OkeyXColors.muted, fontWeight: FontWeight.w700)),
        ]),
      );

  Widget _liveDot() => AnimatedBuilder(
        animation: _pulse,
        builder: (_, __) => Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(shape: BoxShape.circle, color: OkeyXColors.neon, boxShadow: [BoxShadow(color: OkeyXColors.neon.withValues(alpha: .25 + .35 * _pulse.value), blurRadius: 6 + 6 * _pulse.value)]),
        ),
      );

  Widget _countdown(int seconds) {
    if (seconds <= 0) return const SizedBox.shrink();
    final h = seconds ~/ 3600, m = (seconds % 3600) ~/ 60;
    final text = h > 24 ? '${h ~/ 24} gün' : h > 0 ? '${h}sa ${m}dk' : '${m}dk';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), color: Colors.black26),
      child: Text(text, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: OkeyXColors.gold)),
    );
  }

  Widget _empty(IconData icon, String title, String sub) => Center(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 30, color: OkeyXColors.dim),
            const SizedBox(height: 6),
            Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: OkeyXColors.cream)),
            const SizedBox(height: 3),
            Text(sub, textAlign: TextAlign.center, style: const TextStyle(fontSize: 11, color: OkeyXColors.muted)),
          ]),
        ),
      );

  Widget _roundBtn(IconData icon, VoidCallback onTap) => Material(
        color: const Color(0xCC160E2D),
        shape: const CircleBorder(),
        child: IconButton(onPressed: onTap, icon: Icon(icon, size: 20, color: OkeyXColors.cream)),
      );
}

class _TableCard extends StatelessWidget {
  const _TableCard({super.key, required this.t, required this.pulse, required this.onJoin, required this.onWatch});
  final Map<String, dynamic> t;
  final Animation<double> pulse;
  final Future<void> Function(String roomId) onJoin;
  final void Function(String roomId) onWatch;

  @override
  Widget build(BuildContext context) {
    final playing = t['status'] == 'playing';
    final players = _list(t['players']).map(_map).toList();
    final friends = _int(t['friends']);
    final mode = okxRuleSummary(variant: '${t['variant'] ?? 'non_fold'}', turbo: t['turbo'] == true, assisted: true);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 320),
      builder: (_, v, child) => Opacity(opacity: v, child: Transform.translate(offset: Offset(0, 8 * (1 - v)), child: child)),
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 9, 10, 9),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF201540), Color(0xFF150D2A)]),
          border: Border.all(color: friends > 0 ? OkeyXColors.neon.withValues(alpha: .45) : OkeyXColors.gold.withValues(alpha: .22)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            AnimatedBuilder(
              animation: pulse,
              builder: (_, __) => Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(7),
                  color: (playing ? OkeyXColors.danger : OkeyXColors.neon).withValues(alpha: .12 + .08 * pulse.value),
                ),
                child: Text(playing ? '● CANLI' : '● BEKLİYOR', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, color: playing ? OkeyXColors.danger : OkeyXColors.neon)),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(child: Text('${t['name'] ?? 'OkeyX Masası'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w900, color: OkeyXColors.cream))),
            if (friends > 0) const Icon(Icons.favorite_rounded, size: 13, color: OkeyXColors.neon),
          ]),
          const SizedBox(height: 3),
          Text('$mode • ${okxShort(_int(t['entry_fee']))}${playing ? ' • El ${_int(t['round'])}/${_int(t['max_rounds'])}' : ''}',
              maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10.5, color: OkeyXColors.muted, fontWeight: FontWeight.w700)),
          const Spacer(),
          Row(children: [
            for (final p in players.take(4))
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: p['player_id'] == null && p['bot'] != true && !playing
                    ? Container(width: 28, height: 28, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Colors.white24)), child: const Icon(Icons.add_rounded, size: 14, color: Colors.white30))
                    : Tooltip(message: '${p['name']}', child: OkxAvatar(name: '${p['name'] ?? '?'}', imageUrl: p['avatar_url'] == null ? null : '${p['avatar_url']}', size: 28, online: p['friend'] == true)),
              ),
            const Spacer(),
            if (_int(t['spectators']) > 0) ...[
              const Icon(Icons.visibility_rounded, size: 13, color: OkeyXColors.muted),
              const SizedBox(width: 3),
              Text('${_int(t['spectators'])}', style: const TextStyle(fontSize: 11, color: OkeyXColors.muted, fontWeight: FontWeight.w800)),
              const SizedBox(width: 8),
            ],
            if (t['joinable'] == true)
              OkxButton.green(label: 'KATIL', height: 30, fontSize: 11, padding: const EdgeInsets.symmetric(horizontal: 12), onTap: () => unawaited(onJoin('${t['room_id']}')))
            else if (t['can_spectate'] == true)
              OkxButton.ghost(label: 'İZLE', icon: Icons.visibility_rounded, height: 30, fontSize: 11, padding: const EdgeInsets.symmetric(horizontal: 10), onTap: () => onWatch('${t['room_id']}'))
            else
              const Text('DOLU', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, color: OkeyXColors.dim)),
          ]),
        ]),
      ),
    );
  }
}

class _ActivityTile extends StatelessWidget {
  const _ActivityTile({super.key, required this.row, required this.now, required this.fresh, required this.onJoin, required this.onWatch, required this.tables});
  final Map<String, dynamic> row;
  final int now;
  final bool fresh;
  final Future<void> Function(String roomId) onJoin;
  final void Function(String roomId) onWatch;
  final List<Map<String, dynamic>> tables;

  @override
  Widget build(BuildContext context) {
    final kind = '${row['kind'] ?? ''}';
    final (icon, color) = switch (kind) {
      'big_win' || 'match_win' => (Icons.emoji_events_rounded, OkeyXColors.gold),
      'purchase' => (Icons.shopping_bag_rounded, OkeyXColors.amber),
      'event' || 'event_reward' => (Icons.celebration_rounded, OkeyXColors.ruby),
      'room_created' => (Icons.add_box_rounded, OkeyXColors.neon),
      _ => (Icons.sports_esports_rounded, OkeyXColors.mint),
    };
    final ago = math.max(0, now - _int(row['created_at']));
    final when = ago < 60 ? 'şimdi' : '${ago ~/ 60} dk';
    final roomId = '${_map(row['meta'])['room_id'] ?? ''}';
    final table = tables.firstWhere((t) => '${t['room_id']}' == roomId, orElse: () => const <String, dynamic>{});
    Widget? action;
    if (table.isNotEmpty && table['joinable'] == true) {
      action = _mini('KATIL', OkeyXColors.neon, () => unawaited(onJoin(roomId)));
    } else if (table.isNotEmpty && table['can_spectate'] == true) {
      action = _mini('İZLE', OkeyXColors.gold, () => onWatch(roomId));
    }
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: fresh ? 0 : 1, end: 1),
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutCubic,
      builder: (_, v, child) => Opacity(opacity: v, child: Transform.translate(offset: Offset(-14 * (1 - v), 0), child: child)),
      child: Container(
        margin: const EdgeInsets.only(bottom: 5),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
        decoration: BoxDecoration(color: Colors.white.withValues(alpha: .03), borderRadius: BorderRadius.circular(11), border: Border(left: BorderSide(color: color.withValues(alpha: .8), width: 2.5))),
        child: Row(children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 8),
          Expanded(child: Text('${row['message'] ?? ''}', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, color: OkeyXColors.cream, fontWeight: FontWeight.w600))),
          const SizedBox(width: 6),
          if (action != null) action else Text(when, style: const TextStyle(fontSize: 10, color: OkeyXColors.dim, fontWeight: FontWeight.w700)),
        ]),
      ),
    );
  }

  Widget _mini(String label, Color color, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(9), border: Border.all(color: color.withValues(alpha: .7)), color: color.withValues(alpha: .1)),
          child: Text(label, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: color)),
        ),
      );
}

Map<String, dynamic> _map(dynamic v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
List<dynamic> _list(dynamic v) => v is List ? v : const <dynamic>[];
int _int(dynamic v, {int fallback = 0}) => v is num ? v.toInt() : int.tryParse('$v') ?? fallback;
