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
import '../table/meld_grid.dart';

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
        backgroundColor: const Color(0xFF071B14),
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
            gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xF21C3B2C), Color(0xF20E241A), Color(0xFA071711)]),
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
  // Görünüm durumu: tam ekran (sağ panel gizli), izleyici sesi, açık
  // tahmin/totem paneli, sağ panel sekmesi ve arkadaş listesi.
  bool _wide = false;
  late bool _sound = widget.soundEnabled;
  String? _popup;
  String _sideTab = 'spectators';
  bool _showAll = false;
  bool _emojiOpen = false;
  List<Map<String, dynamic>> _friends = const [];
  bool _friendsLoaded = false;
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
      unawaited(_loadFriends());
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
    unawaited(GameAudio.sfx(value == 'tea' || value == 'coffee' ? 'gift_coffee' : 'reaction', enabled: _sound, volume: .82));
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
        backgroundColor: const Color(0xFF071B14),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _state.isEmpty
                ? SafeArea(child: Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_message, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)))))
                // Royal Night salonu (görselsiz, hafif): mor zemin + yumuşak ışıklar.
                : OkxRoom(
                    background: null,
                    child: SafeArea(
                      child: LayoutBuilder(builder: (context, constraints) {
                        final side = (constraints.maxWidth * .26).clamp(200.0, 300.0).toDouble();
                        return Row(children: [
                          Expanded(
                            child: Column(children: [
                              SizedBox(height: 46, child: _topBar()),
                              Expanded(
                                child: Stack(children: [
                                  Positioned.fill(child: RepaintBoundary(child: _arena())),
                                  // Kısa bildirim: masanın üstünde ortada, hiçbir kartı kapatmaz.
                                  Positioned(
                                    left: 0,
                                    right: 0,
                                    top: 0,
                                    child: IgnorePointer(
                                      child: Center(
                                        child: AnimatedSwitcher(
                                          duration: const Duration(milliseconds: 220),
                                          child: _message.isEmpty ? const SizedBox.shrink() : KeyedSubtree(key: ValueKey(_message), child: _notice()),
                                        ),
                                      ),
                                    ),
                                  ),
                                ]),
                              ),
                            ]),
                          ),
                          if (!_wide) SizedBox(width: side, child: RepaintBoundary(child: _sidePanel())),
                        ]);
                      }),
                    ),
                  ),
      );

  // ───────────────────────── Üst çubuk ─────────────────────────

  // Dar ekranda logo gizlenir, durum hapları sığmazsa birlikte küçülür.
  Widget _topBar() => LayoutBuilder(builder: (context, c) => Padding(
        padding: const EdgeInsets.fromLTRB(6, 5, 6, 3),
        child: Row(children: [
          _roundButton(Icons.arrow_back_rounded, () => Navigator.pop(context)),
          const SizedBox(width: 6),
          Flexible(
            flex: 3,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                _statusPill(Icons.visibility_rounded, 'İZLEYİCİ  ${_integer(_state['spectator_count'])}', OkeyXColors.gold),
                const SizedBox(width: 6),
                ValueListenableBuilder<int>(valueListenable: _now, builder: (_, _, _) => _timerPill()),
              ]),
            ),
          ),
          if (c.maxWidth >= 560)
            Expanded(
              flex: 2,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Image.asset('assets/okx/ui/logo_royal.webp', height: 34, fit: BoxFit.contain, filterQuality: FilterQuality.medium, errorBuilder: (_, _, _) => const SizedBox.shrink()),
                ),
              ),
            )
          else
            const Spacer(),
          _roundButton(_sound ? Icons.headphones_rounded : Icons.headset_off_rounded, () => setState(() => _sound = !_sound)),
          const SizedBox(width: 6),
          _roundButton(_wide ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded, () => setState(() => _wide = !_wide)),
        ]),
      ));

  // ───────────────────────── Masa ─────────────────────────
  //
  // Düz (eğiksiz) masa, her şey ölçüyle yerleşir:
  // • oyuncu kartları dört kenarın ortasında, çerçevenin üstünde;
  // • ıstakalar (ters taşlar) kartın hemen içinde, 2 sıra, ortalı;
  // • atılan taş, oyuncu ile sıradaki oyuncu arasındaki köşede sabit yuvada
  //   (oyuncu masasıyla aynı yön: sen sağ alt, sağdaki sağ üst, karşı sol üst,
  //   soldaki sol alt);
  // • ortada per panosu (seri 2 sütun, çiftler ayrı sütun) + deste ve gösterge.

  Widget _arena() => LayoutBuilder(builder: (context, c) {
        final w = c.maxWidth, h = c.maxHeight;
        final cardH = (h * .135).clamp(34.0, 48.0).toDouble();
        final sideCardW = (w * .26).clamp(112.0, 176.0).toDouble();
        final topCardW = (w * .34).clamp(150.0, 240.0).toDouble();
        final rim = (h * .036).clamp(7.0, 14.0).toDouble();
        final table = Rect.fromLTRB(sideCardW / 2, cardH / 2, w - sideCardW / 2, h - cardH / 2);
        final btnW = math.max(44.0, sideCardW / 2 - 6);
        return Stack(clipBehavior: Clip.none, children: [
          Positioned.fromRect(rect: table, child: _tableBody(table.width, table.height, rim: rim, cardH: cardH, sideCardW: sideCardW)),
          Positioned(top: 0, left: (w - topCardW) / 2, width: topCardW, height: cardH, child: _seatCard(_player(2), cardH)),
          Positioned(bottom: 0, left: (w - topCardW) / 2, width: topCardW, height: cardH, child: _seatCard(_player(0), cardH)),
          Positioned(left: 0, top: (h - cardH) / 2, width: sideCardW, height: cardH, child: _seatCard(_player(3), cardH)),
          Positioned(right: 0, top: (h - cardH) / 2, width: sideCardW, height: cardH, child: _seatCard(_player(1), cardH)),
          if (_popup != null) ...[
            Positioned.fill(child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => setState(() => _popup = null), child: const SizedBox.expand())),
            Positioned(
              left: _popup == 'predict' ? 4 : null,
              right: _popup == 'totem' ? 4 : null,
              bottom: 52,
              width: math.min(240.0, w - 8),
              height: math.min(h - 58, 250.0),
              child: _popupPanel(),
            ),
          ],
          // Tahmin ve Totem: masanın alt köşelerinde, simetrik.
          Positioned(left: 2, bottom: 0, width: btnW, child: _cornerButton('predict', Icons.psychology_alt_rounded, 'TAHMİN', OkeyXColors.mint)),
          Positioned(right: 2, bottom: 0, width: btnW, child: _cornerButton('totem', Icons.auto_awesome_rounded, 'TOTEM', OkeyXColors.gold)),
        ]);
      });

  Widget _tableBody(double tw, double th, {required double rim, required double cardH, required double sideCardW}) {
    final fw = tw - rim * 2, fh = th - rim * 2;
    // Ters taş: kısa kenar s, uzun kenar s*1.34; ıstaka 2 sıra × 11 taş.
    final s = math.min(fw * .36 / 11, fh * .5 / 11).clamp(6.0, 15.0).toDouble();
    final rackLong = 11 * (s + 1);
    final rackShort = 2 * s * 1.34 + 2;
    final topInset = math.max(4.0, cardH / 2 - rim + 4);
    final sideInset = math.max(4.0, sideCardW / 2 - rim + 5);
    // Atılan taş yuvası: köşede sabit.
    final dw = (s * 1.9).clamp(14.0, 30.0).toDouble(), dh = dw * 1.38;
    const pad = 7.0;
    final center = Rect.fromLTRB(sideInset + rackShort + 8, topInset + rackShort + 6, fw - sideInset - rackShort - 8, fh - topInset - rackShort - 6);
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(th * .22),
        // Altın kakmalı cilalı kenar.
        gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFFE9A8), Color(0xFFD9A441), Color(0xFF80501B), Color(0xFFE8B95C)], stops: [0, .35, .7, 1]),
        boxShadow: const [BoxShadow(color: Color(0x99000000), blurRadius: 18, offset: Offset(0, 8))],
      ),
      padding: EdgeInsets.all(rim),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(th * .22 - rim * .6),
        child: Stack(children: [
          Positioned.fill(child: OkxFelt(theme: 'cloth_emerald', borderRadius: BorderRadius.circular(th * .22 - rim * .6))),
          // Ortada silik OKEYX amblemi.
          Positioned.fill(
            child: IgnorePointer(
              child: Center(child: Image.asset('assets/okx/ui/logo_royal.webp', width: fw * .34, opacity: const AlwaysStoppedAnimation<double>(.09), filterQuality: FilterQuality.low, errorBuilder: (_, _, _) => const SizedBox.shrink())),
            ),
          ),
          // Istakalar.
          Positioned(left: (fw - rackLong) / 2, top: topInset, width: rackLong, height: rackShort, child: _rackBacks(_player(2), s, horizontal: true)),
          Positioned(left: (fw - rackLong) / 2, bottom: topInset, width: rackLong, height: rackShort, child: _rackBacks(_player(0), s, horizontal: true)),
          Positioned(left: sideInset, top: (fh - rackLong) / 2, width: rackShort, height: rackLong, child: _rackBacks(_player(3), s, horizontal: false)),
          Positioned(right: sideInset, top: (fh - rackLong) / 2, width: rackShort, height: rackLong, child: _rackBacks(_player(1), s, horizontal: false)),
          // Atılan taş yuvaları (köşeler).
          Positioned(right: pad, bottom: pad, width: dw + 6, height: dh + 6, child: _discardSlot(0)),
          Positioned(right: pad, top: pad, width: dw + 6, height: dh + 6, child: _discardSlot(1)),
          Positioned(left: pad, top: pad, width: dw + 6, height: dh + 6, child: _discardSlot(2)),
          Positioned(left: pad, bottom: pad, width: dw + 6, height: dh + 6, child: _discardSlot(3)),
          // Orta: per panosu + deste/gösterge.
          if (center.width > 40 && center.height > 30) Positioned.fromRect(rect: center, child: _centerBoard(center.width, center.height)),
        ]),
      ),
    );
  }

  Widget _rackBacks(Map<String, dynamic> player, double s, {required bool horizontal}) {
    final n = _integer(player['hand_count']).clamp(0, 22).toInt();
    if (n == 0) return const SizedBox.shrink();
    return IgnorePointer(child: CustomPaint(painter: _BackRackPainter(count: n, s: s, horizontal: horizontal)));
  }

  Widget _discardSlot(int seat) {
    final tile = _map(_map(_state['discards'])['$seat']);
    final active = _state['started'] == true && _integer(_state['current_seat']) == (seat + 1) % 4;
    final edge = active ? OkeyXColors.neon : const Color(0x99E7BD69);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xB9274935), Color(0xCC071A12)]),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: edge.withValues(alpha: active ? .95 : .7), width: active ? 1.6 : 1),
        boxShadow: [
          const BoxShadow(color: Color(0x88000000), blurRadius: 7, offset: Offset(0, 3)),
          if (active) BoxShadow(color: OkeyXColors.neon.withValues(alpha: .28), blurRadius: 10),
        ],
      ),
      child: tile.isEmpty
          ? Center(child: Container(
              width: 5, height: 5,
              decoration: BoxDecoration(color: const Color(0x66E7BD69), shape: BoxShape.circle, boxShadow: [BoxShadow(color: const Color(0xFFE7BD69).withValues(alpha: .25), blurRadius: 4)]),
            ))
          : AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              switchInCurve: Curves.easeOutBack,
              switchOutCurve: Curves.easeIn,
              transitionBuilder: (c, a) => FadeTransition(opacity: a, child: ScaleTransition(scale: Tween(begin: 1.18, end: 1.0).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)), child: c)),
              child: SizedBox.expand(key: ValueKey('${tile['id']}'), child: TileWidget(tile: _tile(tile))),
            ),
    );
  }

  Widget _centerBoard(double cw, double ch) {
    final melds = _list(_state['melds']).map(_map).toList();
    final series = melds.where((m) => m['kind'] != 'pair').toList();
    final pairs = melds.where((m) => m['kind'] == 'pair').toList();
    final indicator = _map(_state['indicator']);
    final dTw = (ch * .26).clamp(16.0, 30.0).toDouble();
    final deckW = dTw + 12;
    return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(
        child: Container(
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
            color: const Color(0x2E000000),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0x33FFE6A8)),
          ),
          child: melds.isEmpty
              ? const Center(child: Text('Henüz açılan per yok', textAlign: TextAlign.center, style: TextStyle(fontSize: 11, color: Colors.white38, fontWeight: FontWeight.w800)))
              // Oyuncu masasıyla aynı kural: seri geniş solda, çift dar sağda (sabit
              // oran), iki alanda taşlar aynı boyda.
              : LayoutBuilder(builder: (context, b) {
                  if (series.isEmpty || pairs.isEmpty) return _meldFlowGrid(series.isEmpty ? pairs : series, zone: series.isEmpty ? 'cift' : 'seri', maxTw: 22);
                  final sw = (b.maxWidth - 11) * .70, pw = (b.maxWidth - 11) - sw;
                  double twOf(List<Map<String, dynamic>> ms, double w) => fitMeldFlow([for (final m in ms) math.max(1, _list(m['tiles']).length)], width: w, height: b.maxHeight, startTw: 22, minTw: 4, step: 1, aspect: 1.38, originX: 2.5, originY: 2.5).tw;
                  final tw = math.min(twOf(series, sw), twOf(pairs, pw));
                  return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    SizedBox(width: sw, child: _meldFlowGrid(series, zone: 'seri', maxTw: tw)),
                    Container(width: 1, margin: const EdgeInsets.symmetric(horizontal: 5), color: const Color(0x33FFE6A8)),
                    SizedBox(width: pw, child: _meldFlowGrid(pairs, zone: 'cift', maxTw: tw)),
                  ]);
                }),
        ),
      ),
      const SizedBox(width: 8),
      SizedBox(
        width: deckW,
        child: FittedBox(fit: BoxFit.scaleDown, child: Column(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(
            width: dTw + 4,
            height: dTw * 1.38 + 4,
            child: Stack(children: [
              for (var i = 0; i < 3; i++)
                Positioned(left: i * 2.0, top: (2 - i) * 2.0, width: dTw, height: dTw * 1.38, child: const TileWidget(tile: GameTile(id: 'deck', number: 1, colorIndex: 2, faceDown: true))),
            ]),
          ),
          const SizedBox(height: 3),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
            decoration: BoxDecoration(color: const Color(0xCC120A2A), borderRadius: BorderRadius.circular(8), border: Border.all(color: const Color(0x66FFE6A8))),
            child: Text('${_integer(_state['stock_count'])}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: OkeyXColors.cream)),
          ),
          const SizedBox(height: 6),
          if (indicator.isNotEmpty) SizedBox(width: dTw, height: dTw * 1.38, child: TileWidget(tile: _tile(indicator))),
        ])),
      ),
    ]);
  }

  // Panoların son yerleşimi: perler taş işlenince/yeni per gelince yerinden oynamaz.
  final Map<String, MeldFlowMemo> _meldMemo = {};

  /// Oyuncu masasındaki 101 Plus ızgarasının aynısı: perler deliklere soldan
  /// sağa dizilir, her taş bir delikte; hepsi sığacak en büyük taş boyu.
  Widget _meldFlowGrid(List<Map<String, dynamic>> melds, {required String zone, double maxTw = 22}) => LayoutBuilder(builder: (context, c) {
        final lengths = [for (final m in melds) math.max(1, _list(m['tiles']).length)];
        final ids = [for (final m in melds) '${m['id'] ?? _list(m['tiles']).map((t) => _map(t)['id']).join(',')}'];
        const ox = 2.5, oy = 2.5;
        final fit = fitMeldFlow(lengths,
            width: c.maxWidth, height: c.maxHeight, startTw: maxTw, minTw: 4, step: 1, aspect: 1.38, rowGap: 6, originX: ox, originY: oy, ids: ids, memo: _meldMemo[zone]);
        _meldMemo[zone] = MeldFlowMemo.of(fit, ids);
        return ClipRect(
          child: Stack(children: [
            for (var i = 0; i < melds.length; i++)
              Positioned(
                key: ValueKey('sm-${ids[i]}'),
                left: ox + fit.slots[i].col * fit.pitchX - 2.5,
                top: oy + fit.slots[i].row * fit.pitchY - 2.5,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(2.5, 2.5, 1.5, 2.5),
                  decoration: BoxDecoration(color: const Color(0x33000000), borderRadius: BorderRadius.circular(5)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    for (final t in _list(melds[i]['tiles']).map(_map))
                      Padding(padding: const EdgeInsets.only(right: 1), child: SizedBox(width: fit.tw, height: fit.tw * 1.38, child: TileWidget(tile: _tile(t)))),
                  ]),
                ),
              ),
          ]),
        );
      });

  // ───────────────────────── Oyuncu kartı ─────────────────────────

  Widget _seatCard(Map<String, dynamic> player, double cardH) {
    if (player.isEmpty) return const SizedBox.shrink();
    final seat = _integer(player['seat']);
    final rightSide = seat == 1;
    final active = seat == _integer(_state['current_seat']) && _state['started'] == true;
    final selected = _popup == 'totem' && seat == _targetSeat;
    final name = '${player['name'] ?? 'Oyuncu'}';
    final total = _integer(_state['turn_seconds']).clamp(5, 300);
    final oneTile = _integer(player['hand_count']) <= 1 && _state['started'] == true;
    final score = _integer(_map(_state['total_scores'])['$seat']);
    final opened = player['opened'] == true;
    final av = cardH - 6;
    final online = player['connected'] != false && player['bot'] != true;
    final avatarUrl = player['avatar_url'] == null ? null : '${player['avatar_url']}';
    final status = opened ? (player['opening_mode'] == 'pairs' ? 'ÇİFT AÇTI' : 'AÇTI ${_integer(player['opening_score'])}') : 'açmadı';
    return GestureDetector(
      onTap: () => setState(() => _targetSeat = seat),
      child: Container(
        padding: rightSide ? const EdgeInsets.fromLTRB(10, 3, 3, 3) : const EdgeInsets.fromLTRB(3, 3, 10, 3),
        decoration: BoxDecoration(
          gradient: LinearGradient(begin: Alignment.centerLeft, end: Alignment.centerRight, colors: active ? const [Color(0xF21D513A), Color(0xF20B241B)] : const [Color(0xF21B382B), Color(0xF20B1D16)]),
          borderRadius: BorderRadius.circular(cardH / 2),
          border: Border.all(color: selected ? OkeyXColors.gold : active ? OkeyXColors.neon : const Color(0xAAE9C277), width: selected || active ? 2 : 1.2),
          boxShadow: [const BoxShadow(color: Color(0x99000000), blurRadius: 10, offset: Offset(0, 4)), if (active) BoxShadow(color: OkeyXColors.neon.withValues(alpha: .35), blurRadius: 14)],
        ),
        child: Row(children: [
          if (!rightSide) ...[
            _seatAvatar(name, avatarUrl, av, active, total, oneTile, online, false),
            const SizedBox(width: 7),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: rightSide ? CrossAxisAlignment.end : CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: rightSide ? TextAlign.right : TextAlign.left, style: TextStyle(fontSize: (cardH * .3).clamp(10.0, 14.0).toDouble(), height: 1.1, fontWeight: FontWeight.w900, color: Colors.white)),
                Text.rich(
                  TextSpan(children: [
                    TextSpan(text: '${_integer(player['hand_count'])} taş • '),
                    TextSpan(text: status, style: TextStyle(color: opened ? OkeyXColors.neon : null, fontWeight: FontWeight.w900)),
                    if (score != 0) TextSpan(text: ' • ${score > 0 ? '+' : ''}$score'),
                  ]),
                  maxLines: 1,
                  textAlign: rightSide ? TextAlign.right : TextAlign.left,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: (cardH * .23).clamp(8.5, 11.5).toDouble(), height: 1.1, color: Colors.white70, fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
          if (rightSide) ...[
            const SizedBox(width: 7),
            _seatAvatar(name, avatarUrl, av, active, total, oneTile, online, true),
          ],
        ]),
      ),
    );
  }

  Widget _seatAvatar(String name, String? avatarUrl, double av, bool active, int total, bool oneTile, bool online, bool rightSide) =>
      Stack(clipBehavior: Clip.none, children: [
        if (active)
          ValueListenableBuilder<int>(valueListenable: _now, builder: (_, _, _) {
            final l = _secondsLeft;
            return OkxAvatar(name: name, imageUrl: avatarUrl, size: av, ring: l > 0 ? l / total : null, online: online);
          })
        else
          OkxAvatar(name: name, imageUrl: avatarUrl, size: av, online: online),
        if (oneTile) Positioned(
          left: rightSide ? -4 : null,
          right: rightSide ? null : -4,
          top: -4,
          child: _miniTag(Icons.priority_high_rounded, OkeyXColors.danger),
        ),
      ]);

  Widget _miniTag(IconData icon, Color color) => Container(
        width: 16,
        height: 16,
        decoration: BoxDecoration(color: const Color(0xFF100B1F), shape: BoxShape.circle, border: Border.all(color: color)),
        child: Icon(icon, size: 11, color: color),
      );

  // ───────────────────────── Tahmin / Totem ─────────────────────────

  Widget _cornerButton(String id, IconData icon, String label, Color color) {
    final on = _popup == id;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => setState(() => _popup = on ? null : id),
        child: Container(
          height: 46,
          decoration: BoxDecoration(
            color: on ? color.withValues(alpha: .22) : const Color(0xE61A1133),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: color.withValues(alpha: on ? .9 : .55), width: on ? 1.6 : 1),
          ),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(height: 1),
            FittedBox(fit: BoxFit.scaleDown, child: Text(label, style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w900, color: color, letterSpacing: .5))),
          ]),
        ),
      ),
    );
  }

  Widget _popupPanel() => Container(
        padding: const EdgeInsets.fromLTRB(9, 6, 9, 8),
        decoration: BoxDecoration(
          gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFA214633), Color(0xFA0B2118)]),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: OkeyXColors.gold.withValues(alpha: .6), width: 1.2),
          boxShadow: const [BoxShadow(color: Color(0xAA000000), blurRadius: 18, offset: Offset(0, 8))],
        ),
        child: Column(children: [
          Row(children: [
            Icon(_popup == 'predict' ? Icons.psychology_alt_rounded : Icons.auto_awesome_rounded, size: 15, color: OkeyXColors.gold),
            const SizedBox(width: 5),
            Expanded(child: Text(_popup == 'predict' ? 'TAHMİN' : 'TOTEM', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w900, color: OkeyXColors.gold, letterSpacing: 1))),
            InkWell(onTap: () => setState(() => _popup = null), child: const Padding(padding: EdgeInsets.all(2), child: Icon(Icons.close_rounded, size: 18, color: Colors.white60))),
          ]),
          const SizedBox(height: 4),
          Expanded(child: _popup == 'predict' ? _predictionPanel() : _totemPanel()),
        ]),
      );

  // ───────────────────────── Sağ panel ─────────────────────────

  Widget _sidePanel() {
    final spectators = _list(_state['spectator_list']).map(_map).toList();
    final count = math.max(_integer(_state['spectator_count']), spectators.length);
    final onlineFriends = _friends.where((p) => p['online'] == true || p['in_game'] == true).length;
    Widget tab(String id, IconData icon, String label) {
      final on = _sideTab == id;
      return Expanded(
        child: GestureDetector(
          onTap: () {
            setState(() => _sideTab = id);
            if (id == 'friends') unawaited(_loadFriends());
          },
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 2),
            padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
            decoration: BoxDecoration(
              gradient: on ? const LinearGradient(colors: [Color(0xFFFFD36B), Color(0xFFE0A93A)]) : null,
              color: on ? null : const Color(0x33000000),
              borderRadius: BorderRadius.circular(12),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(icon, size: 14, color: on ? const Color(0xFF2A1300) : Colors.white70),
                const SizedBox(width: 4),
                Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: on ? const Color(0xFF2A1300) : Colors.white70)),
              ]),
            ),
          ),
        ),
      );
    }

    final people = _sideTab == 'friends' ? _friendRows() : _spectatorRows(spectators);
    return Container(
      margin: const EdgeInsets.fromLTRB(0, 6, 6, 6),
      decoration: BoxDecoration(
        gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xF21C3B2C), Color(0xF20E241A), Color(0xF2071711)]),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: OkeyXColors.gold.withValues(alpha: .6), width: 1.3),
        boxShadow: const [BoxShadow(color: Color(0x88000000), blurRadius: 14)],
      ),
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(5, 6, 5, 4),
          child: Row(children: [
            tab('spectators', Icons.visibility_rounded, 'İzleyiciler ($count)'),
            tab('friends', Icons.group_rounded, 'Arkadaşlar${_friendsLoaded ? ' ($onlineFriends)' : ''}'),
          ]),
        ),
        // Liste: kısa hâlde en fazla 4 satır; "Tümünü Gör" ile açılır.
        Flexible(
          flex: _showAll ? 3 : 0,
          fit: _showAll ? FlexFit.tight : FlexFit.loose,
          child: people,
        ),
        const Divider(height: 8, color: Color(0x33FFE6A8)),
        Expanded(flex: 2, child: Padding(padding: const EdgeInsets.fromLTRB(7, 0, 7, 7), child: _chatPanel())),
      ]),
    );
  }

  Widget _personRow({required String name, String? avatarUrl, String? sub, Widget? trailing, bool online = true}) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        child: Row(children: [
          OkxAvatar(name: name, imageUrl: avatarUrl, size: 28, online: online),
          const SizedBox(width: 8),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Colors.white)),
              if (sub != null) Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 9.5, color: OkeyXColors.muted, fontWeight: FontWeight.w700)),
            ]),
          ),
          if (trailing != null) trailing,
        ]),
      );

  Widget _listShell(List<Widget> rows, {required int total, String empty = ''}) {
    if (rows.isEmpty) {
      return Padding(padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 10), child: Text(empty, textAlign: TextAlign.center, style: const TextStyle(fontSize: 10.5, color: OkeyXColors.muted)));
    }
    final shown = _showAll ? rows : rows.take(4).toList();
    return Column(mainAxisSize: MainAxisSize.min, children: [
      if (_showAll) Expanded(child: ListView(padding: EdgeInsets.zero, children: shown)) else ...shown,
      if (total > 4)
        Padding(
          padding: const EdgeInsets.only(top: 3, bottom: 2),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => setState(() => _showAll = !_showAll),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: OkeyXColors.gold.withValues(alpha: .6))),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(_showAll ? 'Daralt' : 'Tümünü Gör', style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, color: OkeyXColors.cream)),
                Icon(_showAll ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded, size: 16, color: OkeyXColors.gold),
              ]),
            ),
          ),
        ),
    ]);
  }

  Widget _spectatorRows(List<Map<String, dynamic>> spectators) => _listShell(
        [for (final p in spectators) _personRow(name: '${p['name'] ?? 'Yancı'}', avatarUrl: p['avatar_url'] == null ? null : '${p['avatar_url']}')],
        total: spectators.length,
        empty: '${_integer(_state['spectator_count'])} kişi izliyor',
      );

  Widget _friendRows() {
    if (!_friendsLoaded) return const Padding(padding: EdgeInsets.all(12), child: Center(child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))));
    final rows = [..._friends]..sort((a, b) {
        int rank(Map<String, dynamic> p) => p['in_game'] == true ? 0 : p['online'] == true ? 1 : 2;
        return rank(a).compareTo(rank(b));
      });
    return _listShell(
      [
        for (final p in rows)
          _personRow(
            name: '${p['name'] ?? 'Oyuncu'}',
            avatarUrl: p['avatar_url'] == null ? null : '${p['avatar_url']}',
            online: p['online'] == true || p['in_game'] == true,
            sub: '${p['room_id'] ?? ''}' == widget.roomId ? 'Bu masada' : p['in_game'] == true ? 'Oyunda' : p['online'] == true ? 'Çevrimiçi' : 'Çevrimdışı',
            trailing: p['in_game'] == true && p['can_spectate'] == true && '${p['room_id'] ?? ''}'.isNotEmpty && '${p['room_id']}' != widget.roomId
                ? SizedBox(
                    height: 26,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(backgroundColor: const Color(0xFF7B3FE4), padding: const EdgeInsets.symmetric(horizontal: 9), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13))),
                      onPressed: () => _switchRoom('${p['room_id']}'),
                      icon: const Icon(Icons.visibility_rounded, size: 13),
                      label: const Text('İzle', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900)),
                    ),
                  )
                : null,
          ),
      ],
      total: rows.length,
      empty: 'Henüz arkadaşın yok.',
    );
  }

  Future<void> _loadFriends() async {
    try {
      final out = await widget.api.social();
      if (!mounted) return;
      setState(() {
        _friends = _list(out['friends']).map(_map).toList();
        _friendsLoaded = true;
      });
    } catch (_) {
      if (mounted) setState(() => _friendsLoaded = true);
    }
  }

  void _switchRoom(String roomId) {
    if (roomId.isEmpty || roomId == widget.roomId) return;
    unawaited(Navigator.of(context).pushReplacement(MaterialPageRoute<void>(
      builder: (_) => YanciTableScreen(api: widget.api, roomId: roomId, soundEnabled: _sound, vibrationEnabled: widget.vibrationEnabled),
    )));
  }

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
    String clock(int sec) {
      if (sec <= 0) return '';
      final d = DateTime.fromMillisecondsSinceEpoch(sec * 1000);
      return '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    }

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
                  final name = '${m['name'] ?? 'Oyuncu'}';
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2.5),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                      OkxAvatar(name: name, imageUrl: m['avatar_url'] == null ? null : '${m['avatar_url']}', size: 24),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                          decoration: BoxDecoration(color: const Color(0x40000000), borderRadius: BorderRadius.circular(10), border: Border.all(color: (spectator ? OkeyXColors.gold : OkeyXColors.neon).withValues(alpha: .18))),
                          child: Row(children: [
                            Expanded(
                              child: Text.rich(
                                TextSpan(children: [
                                  TextSpan(text: mine ? 'Sen: ' : '$name: ', style: TextStyle(fontWeight: FontWeight.w900, color: spectator ? OkeyXColors.gold : OkeyXColors.mint)),
                                  TextSpan(text: '${m['value'] ?? ''}'),
                                ]),
                                style: const TextStyle(fontSize: 11, height: 1.2, color: OkeyXColors.cream),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Text(clock(_integer(m['created_at'])), style: const TextStyle(fontSize: 8.5, color: Colors.white38, fontWeight: FontWeight.w700)),
                          ]),
                        ),
                      ),
                    ]),
                  );
                },
              ),
      ),
      const SizedBox(height: 5),
      if (mode == 'off')
        Container(
          padding: const EdgeInsets.all(9),
          decoration: BoxDecoration(color: Colors.white.withValues(alpha: .04), borderRadius: BorderRadius.circular(12)),
          child: const Text('Masa sahibi izleyici sohbetini kapattı.', textAlign: TextAlign.center, style: TextStyle(fontSize: 10.5, color: OkeyXColors.muted)),
        )
      else ...[
        if (_emojiOpen)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Wrap(spacing: 2, children: [
              for (final e in const ['👏', '😄', '🔥', '😮', '💪', '🍀', '😅', '❤️'])
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () {
                    _chatCtrl.text = '${_chatCtrl.text}$e';
                    _chatCtrl.selection = TextSelection.collapsed(offset: _chatCtrl.text.length);
                  },
                  child: Padding(padding: const EdgeInsets.all(3), child: Text(e, style: const TextStyle(fontSize: 17))),
                ),
            ]),
          ),
        Container(
          height: 40,
          padding: const EdgeInsets.only(left: 2, right: 2),
          decoration: BoxDecoration(color: const Color(0xF21A1133), borderRadius: BorderRadius.circular(20), border: Border.all(color: OkeyXColors.gold.withValues(alpha: .4))),
          child: Row(children: [
            IconButton(
              visualDensity: VisualDensity.compact,
              onPressed: () => setState(() => _emojiOpen = !_emojiOpen),
              icon: Icon(Icons.emoji_emotions_rounded, size: 20, color: _emojiOpen ? OkeyXColors.gold : const Color(0xFFFFD36B)),
            ),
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
                  hintText: mode == 'all' ? 'İzleyici sohbeti…' : 'İzleyicilere yaz…',
                  hintStyle: const TextStyle(fontSize: 11, color: Colors.white38),
                ),
              ),
            ),
            IconButton(visualDensity: VisualDensity.compact, onPressed: _chatBusy ? null : () => unawaited(_sendChat()), icon: const Icon(Icons.send_rounded, size: 19, color: OkeyXColors.gold)),
          ]),
        ),
      ],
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
            childAspectRatio: 1.7,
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
              GiftArtIcon(art, size: 28),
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

/// Bir oyuncunun ıstakası (ters taşlar): 2 sıra, en fazla 11'er taş, tek
/// çizimde. Her taş için ayrı widget kurulmaz (izleme ekranında hafiflik).
class _BackRackPainter extends CustomPainter {
  const _BackRackPainter({required this.count, required this.s, required this.horizontal});
  final int count;
  final double s;
  final bool horizontal;

  @override
  void paint(Canvas canvas, Size size) {
    final long = s * 1.34;
    final rows = [math.min(count, 11), math.max(0, math.min(count - 11, 11))];
    final body = Paint()
      ..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF4B2A93), Color(0xFF2A1360)]).createShader(Offset.zero & Size(s, long));
    final edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(.6, s * .06)
      ..color = const Color(0xCCE9C277);
    final mark = Paint()..color = const Color(0xFFE9C277);
    for (var r = 0; r < 2; r++) {
      final n = rows[r];
      if (n == 0) continue;
      // Her sıra kendi içinde ortalı; iki sıra arasında 2 px boşluk.
      final offsetAlong = (11 - n) * (s + 1) / 2;
      for (var i = 0; i < n; i++) {
        final along = offsetAlong + i * (s + 1);
        final across = r * (long + 2);
        canvas.save();
        if (horizontal) {
          canvas.translate(along, across);
        } else {
          // Dikey ıstaka: taş yan yatar (uzun kenar yatay).
          canvas.translate(across + long, along);
          canvas.rotate(math.pi / 2);
        }
        final rect = RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, s, long), Radius.circular(s * .16));
        canvas.drawRRect(rect, body);
        canvas.drawRRect(rect, edge);
        // Ortada küçük altın dört köşeli yıldız.
        final c = Offset(s / 2, long / 2), k = s * .26;
        final star = Path()
          ..moveTo(c.dx, c.dy - k)
          ..lineTo(c.dx + k * .3, c.dy - k * .3)
          ..lineTo(c.dx + k, c.dy)
          ..lineTo(c.dx + k * .3, c.dy + k * .3)
          ..lineTo(c.dx, c.dy + k)
          ..lineTo(c.dx - k * .3, c.dy + k * .3)
          ..lineTo(c.dx - k, c.dy)
          ..lineTo(c.dx - k * .3, c.dy - k * .3)
          ..close();
        canvas.drawPath(star, mark);
        canvas.restore();
      }
    }
  }

  @override
  bool shouldRepaint(covariant _BackRackPainter old) => old.count != count || old.s != s || old.horizontal != horizontal;
}
