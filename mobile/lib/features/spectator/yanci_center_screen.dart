import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/app_theme.dart';
import '../../core/api_endpoint.dart';
import '../../widgets/gift_art.dart';
import '../../widgets/tile_widget.dart';
import '../../core/game_audio.dart';
import '../../widgets/okx_kit.dart';
import '../lobby/lobby_api.dart';

class YanciCenterScreen extends StatefulWidget {
  final LobbyApiClient api;
  final bool soundEnabled;
  final bool vibrationEnabled;

  const YanciCenterScreen({
    super.key,
    required this.api,
    required this.soundEnabled,
    required this.vibrationEnabled,
  });

  @override
  State<YanciCenterScreen> createState() => _YanciCenterScreenState();
}

class _YanciCenterScreenState extends State<YanciCenterScreen> {
  List<Map<String, dynamic>> _tables = const [];
  bool _loading = true;
  String _error = '';

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    if (mounted) setState(() { _loading = true; _error = ''; });
    try {
      final rows = await widget.api.liveTables();
      if (mounted) setState(() => _tables = rows);
    } catch (_) {
      if (mounted) setState(() => _error = 'Canlı masalara şu anda ulaşılamadı.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _open(Map<String, dynamic> table) async {
    await Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => YanciTableScreen(
        api: widget.api,
        roomId: '${table['room_id']}',
        soundEnabled: widget.soundEnabled,
        vibrationEnabled: widget.vibrationEnabled,
      ),
    ));
    if (mounted) unawaited(_load());
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: const Color(0xFF0E091B),
        body: OkxRoom(
          child: SafeArea(
            child: Column(children: [
              _header(),
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _error.isNotEmpty
                        ? _empty(Icons.wifi_off_rounded, _error, 'TEKRAR DENE', _load)
                        : _tables.isEmpty
                            ? _empty(Icons.visibility_off_rounded, 'Şu an izlenebilecek aktif masa yok.', 'YENİLE', _load)
                            : GridView.builder(
                                padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
                                itemCount: _tables.length,
                                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 430, mainAxisExtent: 142, crossAxisSpacing: 10, mainAxisSpacing: 10),
                                itemBuilder: (_, index) => _tableCard(_tables[index]),
                              ),
              ),
            ]),
          ),
        ),
      );

  Widget _header() => Container(
        height: 66,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: const BoxDecoration(color: Color(0xCC0E091B), border: Border(bottom: BorderSide(color: OkeyXColors.line2))),
        child: Row(children: [
          IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.arrow_back_rounded)),
          const SizedBox(width: 5),
          Container(width: 40, height: 40, decoration: BoxDecoration(borderRadius: BorderRadius.circular(13), color: OkeyXColors.gold.withValues(alpha: .12), border: Border.all(color: OkeyXColors.gold.withValues(alpha: .35))), child: const Icon(Icons.visibility_rounded, color: OkeyXColors.gold)),
          const SizedBox(width: 9),
          const Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('YANCI KULÜBÜ', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900, letterSpacing: .7)),
            Text('Canlı masayı izle • tarafını seç • totemini gönder', style: TextStyle(fontSize: 9.5, color: Colors.white54, fontWeight: FontWeight.w700)),
          ])),
          IconButton(onPressed: _load, icon: const Icon(Icons.refresh_rounded)),
        ]),
      );

  Widget _empty(IconData icon, String text, String button, Future<void> Function() action) => Center(
        child: Container(
          width: 380,
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(color: const Color(0xF2150D2A), borderRadius: BorderRadius.circular(22), border: Border.all(color: OkeyXColors.line2)),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, color: OkeyXColors.gold, size: 38),
            const SizedBox(height: 8),
            Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 10, color: Colors.white70, fontWeight: FontWeight.w800)),
            const SizedBox(height: 10),
            FilledButton.icon(onPressed: () => unawaited(action()), icon: const Icon(Icons.refresh_rounded), label: Text(button)),
          ]),
        ),
      );

  Widget _tableCard(Map<String, dynamic> table) {
    final players = _list(table['players']).map(_map).toList();
    final turbo = table['turbo'] == true;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _open(table),
        borderRadius: BorderRadius.circular(20),
        child: Ink(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xF11C1237), Color(0xF2150D2A), Color(0xFA0B0717)]),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: turbo ? OkeyXColors.gold.withValues(alpha: .48) : OkeyXColors.ruby.withValues(alpha: .32)),
            boxShadow: const [BoxShadow(color: Color(0x55000000), blurRadius: 16, offset: Offset(0, 7))],
          ),
          child: Row(children: [
            Container(
              width: 116,
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(65), gradient: const RadialGradient(colors: [Color(0xFF15927D), Color(0xFF322161), Color(0xFF1F143D)]), border: Border.all(color: const Color(0xFFB98A41), width: 4)),
              child: Stack(alignment: Alignment.center, children: [
                const Text('101', style: TextStyle(fontSize: 27, fontWeight: FontWeight.w900, color: Colors.white24)),
                for (var i = 0; i < math.min(4, players.length); i++)
                  Align(
                    alignment: const [Alignment(0, -.82), Alignment(.82, 0), Alignment(0, .82), Alignment(-.82, 0)][i],
                    child: CircleAvatar(radius: 10, backgroundColor: players[i]['bot'] == true ? Colors.white24 : OkeyXColors.mint, child: Text('${players[i]['name'] ?? 'O'}'.substring(0, 1).toUpperCase(), style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, color: Color(0xFF160E2D)))),
                  ),
              ]),
            ),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text('${table['name'] ?? 'OkeyX Masası'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900))),
                Container(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3), decoration: BoxDecoration(color: OkeyXColors.danger.withValues(alpha: .13), borderRadius: BorderRadius.circular(8)), child: const Text('● CANLI', style: TextStyle(fontSize: 10.5, color: OkeyXColors.danger, fontWeight: FontWeight.w900))),
              ]),
              const SizedBox(height: 5),
              Text('${turbo ? '★ Turbo' : 'Standart'} • ${table['variant'] == 'duz' ? 'Klasik Okey' : table['variant'] == 'fold' ? 'Katlamalı' : 'Katlamasız'} • ${table['team_mode'] == 'paired' ? 'Eşli' : 'Tek'}', style: const TextStyle(fontSize: 9.5, color: Colors.white60, fontWeight: FontWeight.w700)),
              const SizedBox(height: 3),
              Text('${table['round_index']}/${table['max_rounds']} el • ${_money(_integer(table['entry_fee']))} altın masa', style: const TextStyle(fontSize: 9.5, color: OkeyXColors.gold, fontWeight: FontWeight.w800)),
              const Spacer(),
              Row(children: [
                const Icon(Icons.visibility_rounded, size: 13, color: Colors.white54),
                const SizedBox(width: 4),
                Text('${_integer(table['spectators'])} yancı', style: const TextStyle(fontSize: 9.5, color: Colors.white54)),
                const Spacer(),
                FilledButton.tonalIcon(onPressed: () => _open(table), icon: const Icon(Icons.chair_alt_rounded, size: 14), label: const Text('YANCI OL', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w900))),
              ]),
            ])),
          ]),
        ),
      ),
    );
  }
}

class YanciTableScreen extends StatefulWidget {
  final LobbyApiClient api;
  final String roomId;
  final bool soundEnabled;
  final bool vibrationEnabled;

  const YanciTableScreen({
    super.key,
    required this.api,
    required this.roomId,
    required this.soundEnabled,
    required this.vibrationEnabled,
  });

  @override
  State<YanciTableScreen> createState() => _YanciTableScreenState();
}

class _YanciTableScreenState extends State<YanciTableScreen> {
  Map<String, dynamic> _state = const {};
  Timer? _poll;
  Timer? _clock;
  // Saat yalnız süre sayacını ve sıra halkasını yeniler; ekranın geri kalanı
  // her saniye yeniden kurulmaz (izleme ekranındaki kasmanın ana sebebiydi).
  final ValueNotifier<int> _now = ValueNotifier<int>(DateTime.now().millisecondsSinceEpoch);
  int get _nowMs => _now.value;
  int _targetSeat = 0;
  bool _loading = true;
  // Her işlem kendi bekleme bayrağını tutar: totem giderken sohbet ve tahmin
  // düğmeleri, sekmeler kilitlenmez.
  bool _chatBusy = false;
  bool _reactBusy = false;
  bool _predictBusy = false;
  String _pendingPredict = '';
  String _message = '';
  WebSocket? _socket;
  Timer? _ping;
  bool _leaving = false;
  final TextEditingController _chatCtrl = TextEditingController();
  final ScrollController _chatScroll = ScrollController();
  String _tab = 'chat';
  // Sunucu ile cihaz saati farkı: süre halkası iki tarafta aynı saniyeyi gösterir.
  int _skewMs = 0;
  Timer? _noticeTimer;

  /// Gelen durumu uygular: saat farkını düzeltir, eksik alanları korur.
  void _apply(Map<String, dynamic> next, {bool merge = false}) {
    final server = _integer(next['server_ms']);
    if (server > 0) {
      final skew = server - DateTime.now().millisecondsSinceEpoch;
      // Ani sıçramaları yumuşat (ağ gecikmesi dalgalanması).
      _skewMs = _skewMs == 0 ? skew : (_skewMs * 3 + skew) ~/ 4;
    }
    _state = merge
        ? {
            ..._state,
            ...next,
            'spectator_points': next['spectator_points'] ?? _state['spectator_points'],
            'can_predict': next['can_predict'] ?? _state['can_predict'],
          }
        : next;
  }

  void _say(String text) {
    _message = text;
    _noticeTimer?.cancel();
    _noticeTimer = Timer(const Duration(milliseconds: 2800), () {
      if (mounted) setState(() => _message = '');
    });
  }

  @override
  void initState() {
    super.initState();
    unawaited(_join());
    _clock = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (mounted) _now.value = DateTime.now().millisecondsSinceEpoch;
    });
  }

  @override
  void dispose() {
    _leaving = true;
    _poll?.cancel();
    _clock?.cancel();
    _now.dispose();
    _noticeTimer?.cancel();
    _ping?.cancel();
    unawaited(_socket?.close());
    _chatCtrl.dispose();
    _chatScroll.dispose();
    unawaited(widget.api.spectate(widget.roomId, action: 'leave'));
    super.dispose();
  }

  Future<void> _join() async {
    try {
      final out = await widget.api.spectate(widget.roomId, action: 'join');
      if (!mounted) return;
      setState(() { _apply(_map(out['state'])); _loading = false; });
      // Canlı akış soketten gelir; soket koparsa yedek yoklama devreye girer.
      unawaited(_connectSocket());
      _poll = Timer.periodic(const Duration(seconds: 2), (_) {
        if (_socket?.readyState != WebSocket.open) unawaited(_refresh());
      });
    } catch (error) {
      final code = '$error';
      if (mounted) {
        setState(() {
          _loading = false;
          _message = code.contains('spectating_closed')
              ? 'Bu masa izlemeye kapalı. Masa sahibi izlemeyi açarsa izleyebilirsin.'
              : code.contains('already_at_table')
                  ? 'Zaten bu masada oyuncusun.'
                  : code.contains('account_banned')
                      ? 'Hesabın kısıtlı olduğu için izleyemiyorsun.'
                      : 'Bu masaya izleyici olarak bağlanılamadı.';
        });
      }
    }
  }

  Future<void> _connectSocket() async {
    if (_leaving) return;
    try {
      final base = Uri.parse(ApiEndpoint.baseUrl);
      final uri = base.replace(
        scheme: base.scheme == 'https' ? 'wss' : 'ws',
        path: '/api/game/${widget.roomId}/spectate/ws',
        queryParameters: {'player_id': widget.api.playerId},
      );
      final ws = await WebSocket.connect(uri.toString(), headers: {'x-account-token': widget.api.accountToken ?? ''}).timeout(const Duration(seconds: 6));
      if (_leaving) { await ws.close(); return; }
      _socket = ws;
      // Kopukluk sırasında kaçan hamleler: bağlanır bağlanmaz tam durumu çek.
      unawaited(_refresh());
      _ping?.cancel();
      _ping = Timer.periodic(const Duration(seconds: 15), (_) { try { _socket?.add('ping'); } catch (_) {} });
      ws.listen((raw) {
        if (raw is! String || raw == 'pong') return;
        try {
          final ev = jsonDecode(raw);
          if (ev is! Map || !mounted) return;
          if (ev['type'] == 'spectator_state') setState(() => _apply(_map(ev['state']), merge: true));
          if (ev['type'] == 'kicked') {
            setState(() => _say('${ev['code']}' == 'spectating_closed' ? 'Masa sahibi izlemeyi kapattı.' : 'İzleme sona erdi.'));
            Future<void>.delayed(const Duration(seconds: 2), () { if (mounted) Navigator.of(context).maybePop(); });
          }
        } catch (_) {}
      }, onDone: _socketLost, onError: (_) => _socketLost(), cancelOnError: true);
    } catch (_) {
      _socketLost();
    }
  }

  void _socketLost() {
    _socket = null;
    _ping?.cancel();
    if (_leaving) return;
    Future<void>.delayed(const Duration(seconds: 3), () => unawaited(_connectSocket()));
  }

  Future<void> _sendChat() async {
    final text = _chatCtrl.text.trim();
    if (text.isEmpty || _chatBusy) return;
    setState(() => _chatBusy = true);
    try {
      final out = await widget.api.spectatorChat(widget.roomId, text);
      if (!mounted) return;
      _chatCtrl.clear();
      if (out['ok'] == true) setState(() => _apply(_map(out['state'])));
    } catch (error) {
      final code = '$error';
      if (mounted) {
        setState(() => _say(code.contains('account_muted')
            ? 'Susturulduğun için mesaj gönderemezsin.'
            : code.contains('spectator_chat_off')
                ? 'İzleyici sohbeti bu masada kapalı.'
                : code.contains('slow_down') || code.contains('duplicate')
                    ? 'Biraz yavaş: aynı mesajı tekrar gönderemezsin.'
                    : 'Mesaj gönderilemedi.'));
      }
    } finally {
      if (mounted) setState(() => _chatBusy = false);
    }
  }

  Future<void> _refresh() async {
    try {
      final out = await widget.api.spectate(widget.roomId, action: 'state');
      if (mounted && out['ok'] == true) setState(() => _apply(_map(out['state'])));
    } catch (_) {
      if (mounted) setState(() => _say('Canlı bağlantı yenileniyor…'));
    }
  }

  Future<void> _react(String value) async {
    if (_reactBusy) return;
    // Dokunur dokunmaz his: titreşim ve ses beklemeden çalar.
    if (widget.vibrationEnabled) unawaited(HapticFeedback.mediumImpact());
    unawaited(GameAudio.sfx(value == 'tea' || value == 'coffee' ? 'gift_coffee' : 'reaction', enabled: widget.soundEnabled, volume: .82));
    setState(() { _reactBusy = true; _say('Totem gönderiliyor…'); });
    try {
      final out = await widget.api.spectate(widget.roomId, action: 'react', value: value, toSeat: _targetSeat);
      if (!mounted) return;
      if (out['ok'] == true) {
        setState(() { _apply(_map(out['state'])); _say('Totemin masaya ulaştı!'); });
      }
    } catch (error) {
      if (mounted) setState(() => _say('$error'.contains('cooldown') ? 'Totem için bir an bekle.' : 'Totem gönderilemedi.'));
    } finally {
      if (mounted) setState(() => _reactBusy = false);
    }
  }

  Future<void> _predict(String value) async {
    if (_predictBusy) return;
    if (widget.vibrationEnabled) unawaited(HapticFeedback.selectionClick());
    // Seçim anında yanar; sunucu reddederse geri alınır.
    setState(() { _predictBusy = true; _pendingPredict = value; });
    try {
      final out = await widget.api.spectate(widget.roomId, action: 'predict', value: value);
      if (!mounted) return;
      setState(() {
        _apply(_map(out['state']));
        _say(out['ok'] == true ? 'Tahminin kilitlendi. Doğruysa Yancı Puanı kazanacaksın.' : 'Bu el için tahmin süresi kapandı.');
      });
    } catch (_) {
      if (mounted) setState(() => _say('Tahmin kaydedilemedi.'));
    } finally {
      if (mounted) setState(() { _predictBusy = false; _pendingPredict = ''; });
    }
  }

  int get _secondsLeft {
    final deadline = _integer(_state['turn_deadline_ms']);
    final now = _nowMs + _skewMs;
    if (deadline <= now) return 0;
    return ((deadline - now) / 1000).ceil().clamp(0, 99).toInt();
  }

  Map<String, dynamic> _player(int seat) => _list(_state['players']).map(_map).firstWhere((p) => _integer(p['seat']) == seat, orElse: () => const <String, dynamic>{});

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: const Color(0xFF06080F),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _state.isEmpty
                ? SafeArea(child: Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_message, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)))))
                : LayoutBuilder(builder: (context, constraints) {
                    final side = (constraints.maxWidth * .25).clamp(200.0, 268.0);
                    return Stack(children: [
                      // Loş salon ışığı: masanın üstünde sıcak bir spot.
                      // Oyuncu masasıyla aynı salon: lamba ışıklı çuha fotoğrafı + koyu kenar.
                      const Positioned.fill(child: OkxFelt(photo: true, theme: 'navy')),
                      const Positioned.fill(
                        child: IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: RadialGradient(center: Alignment(-.2, -.15), radius: 1.1, colors: [Color(0x22000000), Color(0x99070312), Color(0xE6030208)], stops: [.35, .75, 1]),
                            ),
                          ),
                        ),
                      ),
                      SafeArea(
                        child: Row(children: [
                          Expanded(
                            child: Stack(children: [
                              Positioned.fill(top: 44, child: RepaintBoundary(child: _arena())),
                              Positioned(left: 8, top: 6, child: Row(children: [
                                _roundButton(Icons.arrow_back_rounded, () => Navigator.pop(context)),
                                const SizedBox(width: 6),
                                _statusPill(Icons.visibility_rounded, '${_integer(_state['spectator_count'])} İZLEYİCİ', OkeyXColors.gold),
                                const SizedBox(width: 6),
                                ValueListenableBuilder<int>(valueListenable: _now, builder: (_, __, ___) => _timerPill()),
                              ])),
                              // Bildirim sağ üstte kısa görünür; hiçbir oyuncu kartını kapatmaz.
                              Positioned(
                                right: 8,
                                top: 8,
                                child: IgnorePointer(
                                  child: Align(
                                    alignment: Alignment.topRight,
                                    child: AnimatedSwitcher(
                                      duration: const Duration(milliseconds: 220),
                                      child: _message.isEmpty ? const SizedBox.shrink() : KeyedSubtree(key: ValueKey(_message), child: _notice()),
                                    ),
                                  ),
                                ),
                              ),
                            ]),
                          ),
                          SizedBox(width: side, child: RepaintBoundary(child: _sideDrawer())),
                        ]),
                      ),
                    ]);
                  }),
      );

  // ───────────────────────── 3D masa ─────────────────────────

  /// Masa gerçek perspektifle (X ekseninde yatırılmış) çizilir: uzaktaki
  /// oyuncu küçük, yakındaki büyük; ıstakalar ters taşlarla masada durur.
  Widget _arena() => LayoutBuilder(builder: (context, c) {
        final w = c.maxWidth, h = c.maxHeight;
        final tableW = w * .86, tableH = h * .9;
        return Stack(clipBehavior: Clip.none, children: [
          Positioned(
            left: (w - tableW) / 2,
            top: (h - tableH) / 2 - h * .02,
            width: tableW,
            height: tableH,
            child: Transform(
              alignment: Alignment.center,
              transform: Matrix4.identity()
                ..setEntry(3, 2, .0011)
                ..rotateX(-.62),
              child: RepaintBoundary(child: _felt(tableW, tableH)),
            ),
          ),
          // Oyuncular masanın kenarında, ekran düzleminde (okunaklı kalsın).
          Positioned(top: h * .0, left: 0, right: 0, child: Center(child: _seatCard(_player(2), scale: .78))),
          Positioned(left: w * .005, top: h * .38, child: _seatCard(_player(3), scale: .84)),
          Positioned(right: w * .005, top: h * .38, child: _seatCard(_player(1), scale: .84)),
          Positioned(bottom: 2, left: 0, right: 0, child: Center(child: _seatCard(_player(0), scale: .9))),
        ]);
      });

  Widget _felt(double w, double h) {
    final melds = _list(_state['melds']).map(_map).toList();
    final indicator = _map(_state['indicator']);
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(h * .28),
        // Cilalı ceviz kenar + altın kakma
        gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFB07A3E), Color(0xFF6E431A), Color(0xFF3B220B)]),
        border: Border.all(color: const Color(0xFFFFD98A), width: 1.4),
        boxShadow: const [BoxShadow(color: Color(0xCC000000), blurRadius: 40, offset: Offset(0, 30)), BoxShadow(color: Color(0x33FFC24A), blurRadius: 26)],
      ),
      padding: EdgeInsets.all(h * .045),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(h * .24),
          border: Border.all(color: const Color(0xFFE9C277), width: 2.2),
          boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 10, spreadRadius: -2)],
        ),
        child: Stack(children: [
          Positioned.fill(child: OkxFelt(theme: 'cloth_royal', borderRadius: BorderRadius.circular(h * .24))),
          // Ortada silik OKEYX amblemi
          Positioned.fill(
            child: IgnorePointer(
              child: Center(
                child: Opacity(opacity: .10, child: Image.asset('assets/okx/ui/logo_royal.webp', width: w * .34, filterQuality: FilterQuality.medium)),
              ),
            ),
          ),
          // Istakalar (ters taşlar): her oyuncunun önünde, eldeki taş sayısı kadar.
          Positioned(left: 0, right: 0, bottom: h * .04, child: Center(child: _rackBacks(_player(0), horizontal: true, tileW: w * .03))),
          Positioned(left: 0, right: 0, top: h * .04, child: Center(child: _rackBacks(_player(2), horizontal: true, tileW: w * .026))),
          Positioned(top: 0, bottom: 0, left: w * .025, child: Center(child: _rackBacks(_player(3), horizontal: false, tileW: w * .026))),
          Positioned(top: 0, bottom: 0, right: w * .025, child: Center(child: _rackBacks(_player(1), horizontal: false, tileW: w * .026))),
          // Ortada deste + gösterge.
          Align(
            alignment: const Alignment(0, -.05),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Stack(clipBehavior: Clip.none, children: [
                for (var i = 0; i < 3; i++)
                  Padding(padding: EdgeInsets.only(left: i * 2.0, top: (2 - i) * 2.0), child: SizedBox(width: w * .045, height: w * .062, child: TileWidget(tile: const GameTile(id: 'deck', number: 1, colorIndex: 2, faceDown: true)))),
                Positioned(
                  bottom: -16,
                  left: -8,
                  right: -8,
                  child: Center(child: Text('${_integer(_state['stock_count'])}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: OkeyXColors.cream))),
                ),
              ]),
              SizedBox(width: w * .02),
              if (indicator.isNotEmpty) SizedBox(width: w * .045, height: w * .062, child: TileWidget(tile: _tile(indicator))),
            ]),
          ),
          // Yere açılan perler: her oyuncunun kendi tarafına doğru.
          for (final seat in const [0, 1, 2, 3])
            Align(
              alignment: const [Alignment(0, .44), Alignment(.46, 0), Alignment(0, -.46), Alignment(-.46, 0)][seat],
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: seat.isEven ? w * .58 : w * .22),
                child: Wrap(alignment: WrapAlignment.center, spacing: 4, runSpacing: 3, children: [
                  for (final m in melds.where((m) => _integer(m['owner_seat']) == seat))
                    TweenAnimationBuilder<double>(
                      key: ValueKey('meld:${_list(m['tiles']).map((t) => _map(t)['id']).join(',')}'),
                      tween: Tween(begin: 0, end: 1),
                      duration: const Duration(milliseconds: 320),
                      curve: Curves.easeOutBack,
                      builder: (c, v, child) => Opacity(opacity: v.clamp(0.0, 1.0), child: Transform.scale(scale: .8 + .2 * v, child: child)),
                      child: Container(
                      padding: const EdgeInsets.all(1.5),
                      decoration: BoxDecoration(color: const Color(0x40000000), borderRadius: BorderRadius.circular(4)),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        for (final t in _list(m['tiles']).map(_map)) SizedBox(width: w * .024, height: w * .034, child: TileWidget(tile: _tile(t))),
                      ]),
                    ),
                    ),
                ]),
              ),
            ),
          // Son atılan taşlar: her oyuncunun sağ yanında.
          for (final seat in const [0, 1, 2, 3])
            if (_map(_map(_state['discards'])['$seat']).isNotEmpty)
              Align(
                alignment: const [Alignment(.55, .78), Alignment(.86, .55), Alignment(-.55, -.78), Alignment(-.86, -.55)][seat],
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 260),
                  transitionBuilder: (c, a) => FadeTransition(opacity: a, child: ScaleTransition(scale: Tween(begin: 1.35, end: 1.0).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)), child: c)),
                  child: Transform.rotate(
                    key: ValueKey('${_map(_map(_state['discards'])['$seat'])['id']}'),
                    angle: const [.08, -.1, .05, .12][seat],
                    child: SizedBox(width: w * .036, height: w * .05, child: TileWidget(tile: _tile(_map(_map(_state['discards'])['$seat'])))),
                  ),
                ),
              ),
          if (melds.isEmpty)
            const Align(alignment: Alignment(0, .3), child: Text('Henüz açılan per yok', style: TextStyle(fontSize: 11, color: Colors.white38, fontWeight: FontWeight.w800))),
        ]),
      ),
    );
  }

  Widget _rackBacks(Map<String, dynamic> player, {required bool horizontal, required double tileW}) {
    final n = _integer(player['hand_count']).clamp(0, 22).toInt();
    if (n == 0) return const SizedBox.shrink();
    final tw = tileW, th = tileW * 1.38;
    final tiles = [for (var i = 0; i < n; i++) SizedBox(width: horizontal ? tw : th, height: horizontal ? th : tw, child: RotatedBox(quarterTurns: horizontal ? 0 : 1, child: const TileWidget(tile: GameTile(id: 'b', number: 1, colorIndex: 2, faceDown: true))))];
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(color: const Color(0xFF3B230C), borderRadius: BorderRadius.circular(4), boxShadow: const [BoxShadow(color: Color(0x88000000), blurRadius: 6, offset: Offset(0, 3))]),
      child: horizontal ? Row(mainAxisSize: MainAxisSize.min, children: tiles) : Column(mainAxisSize: MainAxisSize.min, children: tiles),
    );
  }

  Widget _seatCard(Map<String, dynamic> player, {double scale = 1}) {
    if (player.isEmpty) return const SizedBox.shrink();
    final seat = _integer(player['seat']);
    final active = seat == _integer(_state['current_seat']) && _state['started'] == true;
    final selected = seat == _targetSeat;
    final name = '${player['name'] ?? 'Oyuncu'}';
    final total = _integer(_state['turn_seconds']).clamp(5, 300);
    final oneTile = _integer(player['hand_count']) <= 1 && _state['started'] == true;
    final streak = _integer(_map(player['public_stats'])['current_streak']);
    final av = 40.0 * scale;
    return GestureDetector(
      onTap: () => setState(() => _targetSeat = seat),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: EdgeInsets.fromLTRB(5, 4, 10 * scale, 4),
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: active ? const [Color(0xF2163A2C), Color(0xF20E1424)] : const [Color(0xF2221544), Color(0xF20E0A1E)]),
          borderRadius: BorderRadius.circular(av),
          border: Border.all(color: selected ? OkeyXColors.gold : active ? OkeyXColors.neon.withValues(alpha: .85) : const Color(0x66E9C277), width: selected || active ? 1.8 : 1.1),
          boxShadow: [const BoxShadow(color: Color(0x99000000), blurRadius: 12, offset: Offset(0, 5)), if (active) BoxShadow(color: OkeyXColors.neon.withValues(alpha: .30), blurRadius: 18)],
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Stack(clipBehavior: Clip.none, children: [
            if (active)
              ValueListenableBuilder<int>(valueListenable: _now, builder: (_, __, ___) {
                final l = _secondsLeft;
                return OkxAvatar(name: name, imageUrl: player['avatar_url'] == null ? null : '${player['avatar_url']}', size: av, ring: l > 0 ? l / total : null, online: player['connected'] != false && player['bot'] != true);
              })
            else
              OkxAvatar(name: name, imageUrl: player['avatar_url'] == null ? null : '${player['avatar_url']}', size: av, online: player['connected'] != false && player['bot'] != true),
            if (oneTile) Positioned(right: -4, top: -4, child: _miniTag(Icons.priority_high_rounded, OkeyXColors.danger)),
            if (streak >= 2) Positioned(left: -4, bottom: -4, child: _miniTag(Icons.local_fire_department_rounded, const Color(0xFFFF8955))),
          ]),
          SizedBox(width: 7 * scale),
          Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            ConstrainedBox(constraints: BoxConstraints(maxWidth: 110 * scale), child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12 * scale, fontWeight: FontWeight.w900))),
            Text(
              '${_integer(player['hand_count'])} taş • ${_integer(_map(_state['total_scores'])['$seat'])} puan${player['opened'] == true ? (player['opening_mode'] == 'pairs' ? ' • ÇİFT AÇTI' : ' • AÇTI ${_integer(player['opening_score'])}') : ' • açmadı'}',
              style: TextStyle(fontSize: 10.5 * scale, color: active ? OkeyXColors.neon : OkeyXColors.muted, fontWeight: FontWeight.w800),
            ),
          ]),
        ]),
      ),
    );
  }

  Widget _miniTag(IconData icon, Color color) => Container(
        width: 16,
        height: 16,
        decoration: BoxDecoration(color: const Color(0xFF100B1F), shape: BoxShape.circle, border: Border.all(color: color)),
        child: Icon(icon, size: 11, color: color),
      );

  // ───────────────────────── Yan çekmece ─────────────────────────

  Widget _sideDrawer() => Container(
        margin: const EdgeInsets.fromLTRB(0, 6, 6, 6),
        decoration: BoxDecoration(
          gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xF2241548), Color(0xF2120B26), Color(0xF20A0617)]),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: OkeyXColors.gold.withValues(alpha: .55), width: 1.2),
          boxShadow: const [BoxShadow(color: Color(0x88000000), blurRadius: 18), BoxShadow(color: Color(0x22FFC24A), blurRadius: 22)],
        ),
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 6, 6, 2),
            child: Row(children: [
              for (final t in const [('chat', 'SOHBET', Icons.forum_rounded), ('predict', 'TAHMİN', Icons.psychology_alt_rounded), ('totem', 'TOTEM', Icons.auto_awesome_rounded)])
                Expanded(
                  child: GestureDetector(
                    onTap: () => setState(() => _tab = t.$1),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      margin: const EdgeInsets.symmetric(horizontal: 2),
                      padding: const EdgeInsets.symmetric(vertical: 7),
                      decoration: BoxDecoration(
                        color: _tab == t.$1 ? OkeyXColors.gold.withValues(alpha: .14) : Colors.transparent,
                        borderRadius: BorderRadius.circular(11),
                        border: Border.all(color: _tab == t.$1 ? OkeyXColors.gold.withValues(alpha: .6) : Colors.transparent),
                      ),
                      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                        Icon(t.$3, size: 13, color: _tab == t.$1 ? OkeyXColors.gold : OkeyXColors.muted),
                        const SizedBox(width: 4),
                        Text(t.$2, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: _tab == t.$1 ? OkeyXColors.gold : OkeyXColors.muted)),
                      ]),
                    ),
                  ),
                ),
            ]),
          ),
          const Divider(height: 8),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
              child: switch (_tab) {
                'predict' => _predictionPanel(),
                'totem' => _totemPanel(),
                _ => _chatPanel(),
              },
            ),
          ),
        ]),
      );

  /// Oyuncuların masa sohbeti ve izleyici mesajları tek akışta. Masa
  /// sahibi "oyuncularla" seçtiyse izleyici mesajları masada da görünür.
  Widget _chatPanel() {
    final mode = '${_state['spectator_chat'] ?? 'all'}';
    final rows = <Map<String, dynamic>>[];
    final seen = <String>{};
    for (final m in [..._list(_state['chat']).map(_map), ..._list(_state['spectator_chat_log']).map(_map)]) {
      final id = '${m['id'] ?? ''}';
      if (id.isNotEmpty && !seen.add(id)) continue;
      if ('${m['kind'] ?? 'text'}' != 'text' && '${m['kind']}' != 'emoji') continue;
      rows.add(m);
    }
    rows.sort((a, b) => _integer(a['created_at']).compareTo(_integer(b['created_at'])));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_chatScroll.hasClients && _chatScroll.position.maxScrollExtent - _chatScroll.offset < 80) {
        _chatScroll.jumpTo(_chatScroll.position.maxScrollExtent);
      }
    });
    return Column(children: [
      Expanded(
        child: rows.isEmpty
            ? Center(
                child: Text(
                  mode == 'all' ? 'Oyuncular ve izleyiciler burada konuşur. İlk mesajı sen yaz!' : 'Henüz mesaj yok.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 11, color: OkeyXColors.muted),
                ),
              )
            : ListView.builder(
                controller: _chatScroll,
                itemCount: rows.length,
                itemBuilder: (_, i) {
                  final m = rows[i];
                  final spectator = m['spectator'] == true;
                  final mine = '${m['player_id'] ?? ''}' == widget.api.playerId;
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Container(
                        margin: const EdgeInsets.only(top: 2, right: 6),
                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                        decoration: BoxDecoration(
                          color: (spectator ? OkeyXColors.gold : OkeyXColors.neon).withValues(alpha: .14),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(spectator ? 'İZLEYİCİ' : 'OYUNCU', style: TextStyle(fontSize: 10.0, fontWeight: FontWeight.w900, color: spectator ? OkeyXColors.gold : OkeyXColors.neon)),
                      ),
                      Expanded(
                        child: Text.rich(
                          TextSpan(children: [
                            TextSpan(text: mine ? 'Sen: ' : '${m['name'] ?? 'Oyuncu'}: ', style: TextStyle(fontWeight: FontWeight.w900, color: spectator ? OkeyXColors.gold : OkeyXColors.mint)),
                            TextSpan(text: '${m['value'] ?? ''}'),
                          ]),
                          style: const TextStyle(fontSize: 11.5, height: 1.25, color: OkeyXColors.cream),
                        ),
                      ),
                    ]),
                  );
                },
              ),
      ),
      const SizedBox(height: 6),
      if (mode == 'off')
        Container(
          padding: const EdgeInsets.all(9),
          decoration: BoxDecoration(color: Colors.white.withValues(alpha: .04), borderRadius: BorderRadius.circular(12)),
          child: const Text('Masa sahibi izleyici sohbetini kapattı.', textAlign: TextAlign.center, style: TextStyle(fontSize: 10.5, color: OkeyXColors.muted)),
        )
      else
        Container(
          height: 40,
          padding: const EdgeInsets.only(left: 10, right: 2),
          decoration: BoxDecoration(color: const Color(0xF21A1133), borderRadius: BorderRadius.circular(14), border: Border.all(color: OkeyXColors.gold.withValues(alpha: .35))),
          child: Row(children: [
            Expanded(
              child: TextField(
                controller: _chatCtrl,
                maxLength: 120,
                style: const TextStyle(fontSize: 12),
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => unawaited(_sendChat()),
                decoration: InputDecoration(
                  isDense: true,
                  counterText: '',
                  border: InputBorder.none,
                  hintText: mode == 'all' ? 'Masaya yaz, oyuncular görür…' : 'İzleyicilere yaz…',
                  hintStyle: const TextStyle(fontSize: 11, color: Colors.white38),
                ),
              ),
            ),
            IconButton(onPressed: _chatBusy ? null : () => unawaited(_sendChat()), icon: const Icon(Icons.send_rounded, size: 18, color: OkeyXColors.gold)),
          ]),
        ),
    ]);
  }

  Widget _predictionPanel() {
    final prediction = _map(_state['spectator_prediction']);
    final settled = prediction['settled'] == true;
    final canPredict = _state['can_predict'] == true;
    return ListView(children: [
      Row(children: [
        Expanded(
          child: Text(
            settled ? (prediction['correct'] == true ? '+${_integer(prediction['reward'])} İZLEYİCİ PUANI' : 'Bu kez olmadı') : canPredict ? 'Bu eli kim kazanır?' : 'Tahminler kilitlendi',
            style: TextStyle(fontSize: 11.5, color: settled && prediction['correct'] == true ? OkeyXColors.neon : OkeyXColors.cream, fontWeight: FontWeight.w900),
          ),
        ),
        Text('${_integer(_state['spectator_points'])} puan', style: const TextStyle(fontSize: 10, color: OkeyXColors.gold, fontWeight: FontWeight.w900)),
      ]),
      const SizedBox(height: 8),
      for (var seat = 0; seat < 4; seat++) ...[
        _predictionButton('${_player(seat)['name'] ?? 'Oyuncu'}', 'winner:$seat', prediction, canPredict),
        const SizedBox(height: 4),
      ],
      const SizedBox(height: 4),
      Row(children: [
        Expanded(child: _predictionButton('OKEYLE', 'joker_finish', prediction, canPredict, accent: OkeyXColors.gold)),
        const SizedBox(width: 5),
        Expanded(child: _predictionButton('ÇİFTTEN', 'pair_finish', prediction, canPredict, accent: OkeyXColors.mint)),
      ]),
      const SizedBox(height: 8),
      const Text('Gerçek altın yok; yalnız izleyici puanı. Tahmin elin ilk iki turunda açıktır.', textAlign: TextAlign.center, style: TextStyle(fontSize: 10.5, color: Colors.white38)),
    ]);
  }

  Widget _predictionButton(String label, String value, Map<String, dynamic> prediction, bool enabled, {Color accent = const Color(0xFFABD9BD)}) {
    final selected = (_pendingPredict.isNotEmpty ? _pendingPredict : '${prediction['value'] ?? ''}') == value;
    return SizedBox(
      width: double.infinity,
      height: 30,
      child: OutlinedButton(
        style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8), side: BorderSide(color: selected ? accent : Colors.white12), backgroundColor: selected ? accent.withValues(alpha: .13) : Colors.transparent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11))),
        onPressed: enabled && !_predictBusy ? () => _predict(value) : null,
        child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: selected ? accent : Colors.white70, fontWeight: FontWeight.w900)),
      ),
    );
  }

  Widget _totemPanel() => Column(children: [
        Text('Kime: ${_player(_targetSeat)['name'] ?? 'Oyuncu'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, color: OkeyXColors.gold, fontWeight: FontWeight.w900)),
        const Text('Masada bir oyuncuya dokunarak seç', style: TextStyle(fontSize: 10.5, color: OkeyXColors.muted)),
        const SizedBox(height: 8),
        Expanded(
          child: GridView.count(
            crossAxisCount: 2,
            mainAxisSpacing: 6,
            crossAxisSpacing: 6,
            childAspectRatio: 1.25,
            children: [
              _totemButton('nazar', 'Nazar', 'nazar'),
              _totemButton('tea', 'Çay', 'tea'),
              _totemButton('coffee', 'Kahve', 'coffee'),
              _totemButton('applause', 'Alkış', 'applause'),
            ],
          ),
        ),
        const Text('İzleyici elleri göremez. Totemler yalnız görseldir, oyuna etki etmez.', textAlign: TextAlign.center, style: TextStyle(fontSize: 10.5, height: 1.25, color: Colors.white38)),
      ]);

  Widget _totemButton(String art, String title, String value) => Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(13),
        child: InkWell(
          onTap: _reactBusy ? null : () => _react(value),
          borderRadius: BorderRadius.circular(13),
          child: Container(
            padding: const EdgeInsets.all(5),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(13),
              gradient: const RadialGradient(radius: .9, colors: [Color(0x33FFD98A), Color(0x0AFFFFFF)]),
              border: Border.all(color: OkeyXColors.gold.withValues(alpha: .45)),
              boxShadow: const [BoxShadow(color: Color(0x55000000), blurRadius: 8, offset: Offset(0, 3))],
            ),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              GiftArtIcon(art, size: 34),
              const SizedBox(height: 4),
              Text(title, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, color: Colors.white70)),
            ]),
          ),
        ),
      );

  GameTile _tile(Map<String, dynamic> json) => GameTile(
        id: '${json['id'] ?? 'tile'}',
        number: _integer(json['n']).clamp(1, 13).toInt(),
        colorIndex: switch ('${json['c']}') { 'red' => 0, 'blue' => 1, 'black' => 2, 'yellow' => 3, _ => 2 },
        isJoker: json['joker'] == true,
        isFakeJoker: json['fake'] == true,
        faceDown: json['face_down'] == true,
      );

  Widget _timerPill() {
    final left = _secondsLeft;
    final color = left <= 5 ? OkeyXColors.danger : left <= 12 ? OkeyXColors.gold : OkeyXColors.mint;
    if (_state['started'] != true) return const SizedBox.shrink();
    final turn = _player(_integer(_state['current_seat']));
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: const Color(0xEE191031), borderRadius: BorderRadius.circular(18), border: Border.all(color: color, width: left <= 5 ? 2 : 1), boxShadow: left <= 5 ? [BoxShadow(color: color.withValues(alpha: .28), blurRadius: 13)] : null),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.timer_rounded, size: 13, color: color),
        const SizedBox(width: 4),
        SizedBox(width: 18, child: Text('$left', textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: color, fontWeight: FontWeight.w900, fontFeatures: const [FontFeature.tabularFigures()]))),
        const SizedBox(width: 6),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 120),
          child: Text('${turn['name'] ?? ''}'.isEmpty ? 'SIRA' : 'SIRA: ${turn['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10, color: Colors.white60, fontWeight: FontWeight.w900)),
        ),
      ]),
    );
  }

  Widget _roundButton(IconData icon, VoidCallback onTap) => Material(color: const Color(0xDD1A1133), shape: const CircleBorder(), child: IconButton(onPressed: onTap, icon: Icon(icon, size: 18)));

  Widget _statusPill(IconData icon, String text, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(color: const Color(0xDD1A1133), borderRadius: BorderRadius.circular(14), border: Border.all(color: color.withValues(alpha: .35))),
        child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(icon, size: 13, color: color), const SizedBox(width: 4), Text(text, style: TextStyle(fontSize: 10, color: color, fontWeight: FontWeight.w900))]),
      );

  Widget _notice() => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        constraints: const BoxConstraints(maxWidth: 260),
        decoration: BoxDecoration(gradient: const LinearGradient(colors: [Color(0xF22A1852), Color(0xF2160C2E)]), borderRadius: BorderRadius.circular(14), border: Border.all(color: OkeyXColors.gold.withValues(alpha: .6)), boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 10)]),
        child: Text(_message, textAlign: TextAlign.center, style: const TextStyle(fontSize: 11, color: Colors.white70, fontWeight: FontWeight.w800)),
      );
}

Map<String, dynamic> _map(dynamic value) => value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};
List<dynamic> _list(dynamic value) => value is List ? value : const <dynamic>[];
int _integer(dynamic value) => value is num ? value.toInt() : int.tryParse('$value') ?? 0;
String _money(int value) => value.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.');
