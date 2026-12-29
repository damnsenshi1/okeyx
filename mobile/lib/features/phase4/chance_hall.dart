import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../widgets/gift_art.dart';
import '../../widgets/okx_3d.dart';
import '../../core/app_theme.dart';
import '../../core/game_audio.dart';
import '../lobby/lobby_api.dart';
import 'slot_social.dart';
import '../fun/food_reward.dart';
import '../../design/okx_assets.dart';
import '../../widgets/okx_ds.dart';
import '../../widgets/okx_kit.dart';
import '../../widgets/animated_frame.dart';

class ChanceHall extends StatelessWidget {
  final LobbyApiClient api;
  final Map<String, dynamic> hub;
  final Future<void> Function() onRefresh;
  final ValueChanged<String> onMessage;
  final VoidCallback? onOpenStore;
  final ValueChanged<Map<String,dynamic>>? onWalletChanged;
  final bool soundEnabled;
  final bool vibrationEnabled;

  const ChanceHall({
    super.key,
    required this.api,
    required this.hub,
    required this.onRefresh,
    required this.onMessage,
    this.onOpenStore,
    this.onWalletChanged,
    this.soundEnabled = true,
    this.vibrationEnabled = true,
  });

  @override
  Widget build(BuildContext context) {
    final games = _map(hub['side_games']);
    final wallet = _salonWallet(_map(hub['wallet']));
    final vouchers = _map(wallet['slot_vouchers']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        OkxPanel(
          radius: 22,
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Row(
            children: [
              const OkxArt(OkxAssets.sqSlot, width: 56, height: 56, placeholder: Icon(Icons.grid_view_rounded, color: Colors.white, size: 30)),
              const SizedBox(width: 10),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    OkxRibbon('Şans Salonu', height: 34),
                    SizedBox(height: 3),
                    Text('Yalnız oynayarak kazandığın SALON JETONU ile oynanır • satın alınamaz • nakit ödül yoktur.', maxLines: 2, style: TextStyle(fontSize: 10, color: OkeyXColors.muted, fontWeight: FontWeight.w700)),
                  ],
                ),
              ),
              OkxButton.green(
                label: 'GÜNLÜK HAK',
                icon: Icons.card_giftcard_rounded,
                height: 36,
                fontSize: 11,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                onTap: () async {
                  try {
                    final r = await api.claimSalonDaily();
                    onMessage(r['ok'] == true ? 'Günlük Salon hakkı: +${_compact(_int(r['granted']))} jeton' : 'Bugünkü Salon hakkını zaten aldın. Yarın yine gel!');
                    await onRefresh();
                  } catch (error) {
                    final code = '$error';
                    onMessage(code.contains('already') ? 'Bugünkü Salon hakkını zaten aldın. Yarın yine gel!' : 'Salon hakkı şu an alınamadı, bağlantını kontrol edip tekrar dene.');
                  }
                },
              ),
              const SizedBox(width: 6),
              _walletPill(Icons.casino_rounded, _compact(_int(wallet['coins'])), OkeyXColors.gold),
              const SizedBox(width: 6),
              _walletPill(Icons.diamond_rounded, _compact(_int(wallet['diamonds'])), const Color(0xFF78E4FF)),
            ],
          ),
        ),
        if (vouchers.values.any((x) => _int(x) > 0)) ...[
          const SizedBox(height: 8),
          _voucherBar(vouchers),
        ],
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, c) {
            final wide = c.maxWidth >= 780;
            final cards = [
              _gameTile(
                context,
                title: 'ŞANSLI TAŞLAR',
                subtitle: 'Okey taşlarını eşleştir • farklı ödül desenleri',
                description: 'Okey temalı taş desenlerini yakala. Ödül kuralları ve olasılıklar şeffaf tabloda gösterilir.',
                icon: Icons.grid_view_rounded,
                accent: const Color(0xFFFFB332),
                badge: 'x5000',
                onTap: () => _open(context, SlotDialog(api: api, config: _map(games['slot']), wallet: wallet, onRefresh: onRefresh, onMessage: onMessage, onOpenStore: onOpenStore, onWalletChanged:onWalletChanged, soundEnabled: soundEnabled, vibrationEnabled: vibrationEnabled)),
              ),
              _gameTile(
                context,
                title: 'OKEYX HİPODROM',
                subtitle: '4 at • farklı risk ve çarpan',
                description: 'Favoriden sürprize atını seç. Yarış sonucu sunucuda belirlenir, sahnede canlı izlenir.',
                icon: Icons.sports_score_rounded,
                accent: const Color(0xFF4FD0A1),
                badge: 'CANLI YARIŞ',
                onTap: () => _open(context, HorseDialog(api: api, config: _map(games['horse']), wallet: wallet, onRefresh: onRefresh, onMessage: onMessage, onOpenStore: onOpenStore, onWalletChanged:onWalletChanged, soundEnabled: soundEnabled, vibrationEnabled: vibrationEnabled)),
              ),
              _gameTile(
                context,
                title: 'SİRK IŞIKLARI',
                subtitle: 'Refleks • seri • tam isabet',
                description: 'Hedef ışığı yakala. Şans yerine zamanlamanı konuştur ve seri isabet peşinde koş.',
                icon: Icons.flare_rounded,
                accent: const Color(0xFFFF6E78),
                badge: 'BECERİ',
                onTap: () => _open(context, CircusDialog(api: api, config: _map(games['circus']), wallet: wallet, onRefresh: onRefresh, onMessage: onMessage, onOpenStore: onOpenStore, onWalletChanged:onWalletChanged, soundEnabled: soundEnabled, vibrationEnabled: vibrationEnabled)),
              ),
              _gameTile(
                context,
                title: 'OKEY DROP',
                subtitle: 'Taşı bırak • x50 cebe indir',
                description: 'Okey taşı pimlerden sekerek ödül haznesine düşer. Kenarlar nadir ama büyük çarpan verir.',
                icon: Icons.south_rounded,
                accent: const Color(0xFF5DD7FF),
                badge: 'x50',
                onTap: () => _open(context, DropDialog(api: api, config: _map(games['drop']), wallet: wallet, onRefresh: onRefresh, onOpenStore: onOpenStore, onWalletChanged:onWalletChanged, soundEnabled: soundEnabled, vibrationEnabled: vibrationEnabled)),
              ),
              _gameTile(
                context,
                title: 'KASA KULESİ',
                subtitle: 'Kat çık • riski al • çekil',
                description: 'Her katta üç kapıdan birini seç. Tuzaktan kaç, çarpanı büyüt veya kazancını alıp çık.',
                icon: Icons.account_balance_rounded,
                accent: const Color(0xFFEAC45B),
                badge: '6 KAT',
                onTap: () => _open(context, TowerDialog(api: api, config: _map(games['tower']), wallet: wallet, onRefresh: onRefresh, onOpenStore: onOpenStore, onWalletChanged:onWalletChanged, soundEnabled: soundEnabled, vibrationEnabled: vibrationEnabled)),
              ),
              if (games['scratch'] != null)
                _gameTile(
                  context,
                  title: 'KAZI KAZAN',
                  subtitle: 'Parmağınla kazı • 3 aynı simge',
                  description: 'Gümüş kaplamayı kazı; üç aynı simge çıkarsa ×250\'ye kadar kazanırsın. Kart açılmadan sonucu sunucu belirler.',
                  icon: Icons.style_rounded,
                  accent: const Color(0xFFC9CED4),
                  badge: 'YENİ • x250',
                  onTap: () => _open(context, ScratchDialog(api: api, config: _map(games['scratch']), wallet: wallet, onRefresh: onRefresh, onOpenStore: onOpenStore, onWalletChanged: onWalletChanged, soundEnabled: soundEnabled)),
                ),
              if (games['guess'] != null)
                _gameTile(
                  context,
                  title: 'TAŞ TAHMİN',
                  subtitle: 'Renk • tek/çift • alçak/yüksek',
                  description: 'Kapalı okey taşının rengini ya da sayısını tahmin et. Hangisini seçersen seç oranlar şeffaf ve adil.',
                  icon: Icons.help_center_rounded,
                  accent: const Color(0xFF8FD3FF),
                  badge: 'YENİ',
                  onTap: () => _open(context, GuessDialog(api: api, config: _map(games['guess']), wallet: wallet, onRefresh: onRefresh, onOpenStore: onOpenStore, onWalletChanged: onWalletChanged, soundEnabled: soundEnabled)),
                ),
            ];
            if (wide) {
              final width = (c.maxWidth - 18) / 3;
              return Wrap(spacing: 9, runSpacing: 9, children: [for (final card in cards) SizedBox(width: width, child: card)]);
            }
            return Column(children: [for (final card in cards) Padding(padding: const EdgeInsets.only(bottom: 8), child: card)]);
          },
        ),
      ],
    );
  }

  /// Lobiden doğrudan bir şans oyunu açar ('slot' | 'scratch' | 'guess').
  /// Salon kartlarının açtığı pencerenin aynısıdır; oyun mantığı değişmez.
  /// Oyun sunucuda kapalıysa false döner.
  Future<bool> openGame(BuildContext context, String kind) async {
    final games = _map(hub['side_games']);
    final wallet = _salonWallet(_map(hub['wallet']));
    final cfg = games[kind];
    if (cfg == null) return false;
    final Widget page = switch (kind) {
      'slot' => SlotDialog(api: api, config: _map(cfg), wallet: wallet, onRefresh: onRefresh, onMessage: onMessage, onOpenStore: onOpenStore, onWalletChanged: onWalletChanged, soundEnabled: soundEnabled, vibrationEnabled: vibrationEnabled),
      'scratch' => ScratchDialog(api: api, config: _map(cfg), wallet: wallet, onRefresh: onRefresh, onOpenStore: onOpenStore, onWalletChanged: onWalletChanged, soundEnabled: soundEnabled),
      'guess' => GuessDialog(api: api, config: _map(cfg), wallet: wallet, onRefresh: onRefresh, onOpenStore: onOpenStore, onWalletChanged: onWalletChanged, soundEnabled: soundEnabled),
      'horse' => HorseDialog(api: api, config: _map(cfg), wallet: wallet, onRefresh: onRefresh, onMessage: onMessage, onOpenStore: onOpenStore, onWalletChanged: onWalletChanged, soundEnabled: soundEnabled, vibrationEnabled: vibrationEnabled),
      'circus' => CircusDialog(api: api, config: _map(cfg), wallet: wallet, onRefresh: onRefresh, onMessage: onMessage, onOpenStore: onOpenStore, onWalletChanged: onWalletChanged, soundEnabled: soundEnabled, vibrationEnabled: vibrationEnabled),
      'drop' => DropDialog(api: api, config: _map(cfg), wallet: wallet, onRefresh: onRefresh, onOpenStore: onOpenStore, onWalletChanged: onWalletChanged, soundEnabled: soundEnabled, vibrationEnabled: vibrationEnabled),
      'tower' => TowerDialog(api: api, config: _map(cfg), wallet: wallet, onRefresh: onRefresh, onOpenStore: onOpenStore, onWalletChanged: onWalletChanged, soundEnabled: soundEnabled, vibrationEnabled: vibrationEnabled),
      _ => const SizedBox.shrink(),
    };
    if (page is SizedBox) return false;
    await _open(context, page);
    return true;
  }

  Future<void> _open(BuildContext context, Widget page) async {
    await GameAudio.sfx('ui_tap', enabled: soundEnabled, volume: .7);
    if (!context.mounted) return;
    // Tam ekran salonlar sistem kenarına kadar çizilir (solda siyah şerit kalmaz);
    // içerik kendi SafeArea'sı ile güvenli alanda durur.
    await showDialog<void>(context: context, barrierDismissible: false, useSafeArea: false, builder: (_) => page);
    await onRefresh();
  }
}

/// OKEYX Gold Reels: tam ekran slot salonu.
/// Görsel çerçeve + kayan makaralar, çekilebilen kol, OTO (basılı tut),
/// kazanan çizgi ışıkları, süper/mini ödül havuzu (sunucudaki gerçek birikim),
/// ödül kaydı ve büyük kazanç gösterisi. Sonuç her zaman sunucuda belirlenir.
class SlotDialog extends StatefulWidget {
  final LobbyApiClient api;
  final Map<String, dynamic> config;
  final Map<String, dynamic> wallet;
  final Future<void> Function() onRefresh;
  final ValueChanged<String> onMessage;
  final VoidCallback? onOpenStore;
  final ValueChanged<Map<String, dynamic>>? onWalletChanged;
  final bool soundEnabled;
  final bool vibrationEnabled;

  const SlotDialog({
    super.key,
    required this.api,
    required this.config,
    required this.wallet,
    required this.onRefresh,
    required this.onMessage,
    this.onOpenStore,
    this.onWalletChanged,
    this.soundEnabled = true,
    this.vibrationEnabled = true,
  });

  @override
  State<SlotDialog> createState() => _SlotDialogState();
}

const _slotSymbols = <String>['cherry', 'bar', 'star', 'crown', 'okey', 'diamond', 'seven'];
const _slotSymbolNames = {'cherry': 'Kiraz', 'bar': 'BAR', 'star': 'Yıldız', 'crown': 'Taç', 'okey': 'Okey', 'diamond': 'Elmas', 'seven': '7'};
// Çerçeve görselindeki 5x3 ızgaranın kesirleri (görselden ölçüldü)
const _frameInner = [0.0868, 0.2074, 0.9143, 0.8185];
// Havuz tabelasındaki koyu iç alan
const _signInner = [0.07, 0.39, 0.93, 0.80];

Widget _symbolImage(String id) => Image.asset('assets/slot/sym_$id.webp', fit: BoxFit.contain, filterQuality: FilterQuality.medium, gaplessPlayback: true);

class _SlotDialogState extends State<SlotDialog> with TickerProviderStateMixin {
  late List<int> _bets;
  late int _betIndex;
  int _lines = 5;
  late Map<String, dynamic> _wallet;
  List<List<String>> _grid = [
    ['cherry', 'bar', 'star', 'crown', 'okey'],
    ['seven', 'diamond', 'cherry', 'bar', 'star'],
    ['crown', 'okey', 'seven', 'diamond', 'cherry'],
  ];
  final List<bool> _reelSpinning = List<bool>.filled(5, false);
  final List<int> _reelLandKey = List<int>.filled(5, 0);
  bool _spinning = false;
  bool _auto = false;
  List<Map<String, dynamic>> _wins = [];
  int _lastWin = 0;
  /// Bu oturumdaki son çevirmeler (sunucu yanıtından): bahis, kazanç, zaman.
  final List<(int, int, DateTime)> _history = [];
  int _poolSuper = 0;
  int _poolMini = 0;
  List<Map<String, dynamic>> _log = [];
  Map<String, dynamic> _poolRules = const {};
  String _note = 'Kolu çek ya da ÇEVİR\'e bas';

  late final AnimationController _glow = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..repeat();
  late final AnimationController _lever = AnimationController(vsync: this, duration: const Duration(milliseconds: 950));
  late final AnimationController _big = AnimationController(vsync: this, duration: const Duration(milliseconds: 3400));
  String _bigKind = '';
  int _bigAmount = 0;

  int get _bet => _bets[_betIndex];
  int get _totalBet => _bet * _lines;
  List<int> get _activeLines => List<int>.generate(_lines, (i) => i + 1);
  /// Seçili çizgiler yalnız sayısı değiştirildiğinde kısa süre gösterilir
  /// (boştayken makaraların üstünde ızgara gibi durmasın).
  DateTime _linePreviewUntil = DateTime.fromMillisecondsSinceEpoch(0);
  void _changeLines(int d) => setState(() {
        _lines = (_lines + d).clamp(1, 9);
        _linePreviewUntil = DateTime.now().add(const Duration(milliseconds: 1400));
      });
  bool get _showLinePreview => DateTime.now().isBefore(_linePreviewUntil);

  @override
  void initState() {
    super.initState(); _lever; _big; // kapanırken ilk kez kurulmasın
    _bets = _list(widget.config['bet_options']).map(_int).where((x) => x > 0).toList();
    if (_bets.isEmpty) _bets = [100, 500, 1000, 2500, 5000, 10000, 25000, 50000, 100000, 250000];
    _betIndex = _bets.indexOf(1000) >= 0 ? _bets.indexOf(1000) : 0;
    _wallet = _salonWallet(widget.wallet);
    final pools = _map(widget.config['pools']);
    _poolSuper = _int(pools['super']);
    _poolMini = _int(pools['mini']);
    _log = _list(pools['log']).map(_map).toList();
    _poolRules = pools.isNotEmpty ? pools : _map(widget.config['pool_rules']);
    _room = SlotRoomController(widget.api)..addListener(_onRoom);
    unawaited(_room.start());
    unawaited(_loadChest());
  }

  // Slottan düşen mama/yem önce bu sandıkta birikir; dokununca envantere geçer.
  Map<String, dynamic> _chest = const {};
  bool _chestBusy = false;

  Future<void> _loadChest() async {
    try {
      final f = await widget.api.food();
      if (mounted && f['ok'] != false) setState(() => _chest = _map(f['chest']));
    } catch (_) {}
  }

  Future<void> _openChest() async {
    if (_chestBusy) return;
    _chestBusy = true;
    try {
      final out = await widget.api.claimFoodChest();
      if (!mounted) return;
      setState(() => _chest = _map(_map(out['food'])['chest']));
      if (out['ok'] == true) {
        _sfx('reward', .85);
        if (widget.vibrationEnabled) unawaited(HapticFeedback.mediumImpact());
        await showFoodRewardSplash(context, _map(out['got']), title: 'SANDIK AÇILDI!', subtitle: 'Slottan biriken ödüller dostuna ve çiftliğine gitti.');
      }
    } catch (_) {
    } finally {
      _chestBusy = false;
    }
  }

  // Sosyal salon: odadaki oyuncular, sohbet, büyük kazanç şeridi, günlük sıralama.
  late final SlotRoomController _room;
  int _seenChat = 0;
  bool _chatOpen = false;
  bool _roomPrimed = false;
  void _onRoom() {
    if (!mounted) return;
    if (_chatOpen || !_roomPrimed) _seenChat = _room.chat.length;
    if (_room.state.isNotEmpty) _roomPrimed = true;
    setState(() {});
  }

  int get _unread => math.max(0, _room.chat.length - _seenChat);

  Future<void> _openRoom(int tab) async {
    _chatOpen = true;
    _seenChat = _room.chat.length;
    setState(() {});
    await showSlotRoomSheet(context, _room, initialTab: tab, onMessage: widget.onMessage, onClaimed: () => unawaited(widget.onRefresh()));
    _chatOpen = false;
    _seenChat = _room.chat.length;
    if (mounted) setState(() {});
  }

  Widget _seatColumn(List<Map<String, dynamic>?> seats, double h) {
    final size = (h / 2 - 50).clamp(30.0, 48.0);
    return SizedBox(
      width: size + 34,
      child: Column(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
        for (final p in seats) FittedBox(fit: BoxFit.scaleDown, child: SlotSeat(player: p, size: size)),
      ]),
    );
  }

  bool _precached = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_precached) return;
    _precached = true;
    // Büyük görseller ilk karede eksik görünmesin: açılırken belleğe al.
    for (final path in [
      'assets/slot/frame.webp',
      'assets/slot/hall_bg.webp',
      'assets/slot/pool_sign.webp',
      'assets/slot/lever.webp',
      'assets/slot/big_win.webp',
      for (final s in _slotSymbols) 'assets/slot/sym_$s.webp',
    ]) {
      unawaited(precacheImage(AssetImage(path), context));
    }
  }

  @override
  void dispose() {
    _auto = false;
    _room.removeListener(_onRoom);
    _room.dispose();
    _glow.dispose();
    _lever.dispose();
    _big.dispose();
    super.dispose();
  }

  void _sfx(String name, [double v = .8]) => unawaited(GameAudio.sfx(name, enabled: widget.soundEnabled, volume: v));

  // ───────────────────────── çevirme ─────────────────────────
  Future<void> _pullLever() async {
    if (_spinning) return;
    _sfx('slot_lever', .8);
    if (widget.vibrationEnabled) unawaited(HapticFeedback.mediumImpact());
    // Tek geçiş: kol iner (ilk %45), sonra yaylanarak yukarı döner; makaralar inişte başlar.
    unawaited(_lever.forward(from: 0));
    await Future<void>.delayed(const Duration(milliseconds: 380));
    await _spin();
  }

  Future<void> _spin() async {
    if (_spinning) return;
    if (_int(_wallet['coins']) < _totalBet) {
      setState(() => _auto = false);
      await _offerCoins(context, needed: _totalBet, current: _int(_wallet['coins']), onOpenStore: widget.onOpenStore, closeParent: true);
      return;
    }
    _sfx('slot_reel_loop', .75);
    if (widget.vibrationEnabled) unawaited(HapticFeedback.selectionClick());
    setState(() {
      _spinning = true;
      _wins = [];
      _lastWin = 0;
      _note = _auto ? 'OTO çeviriyor… (durdurmak için OTO\'ya dokun)' : 'Makaralar dönüyor…';
      for (var i = 0; i < 5; i++) {
        _reelSpinning[i] = true;
      }
    });
    final started = DateTime.now();
    Map<String, dynamic> out;
    try {
      out = await widget.api.playSideGame('slot', wager: _bet, activeLines: _activeLines);
    } catch (_) {
      out = {'ok': false, 'code': 'network'};
    }
    final spun = DateTime.now().difference(started).inMilliseconds;
    if (spun < 1100) await Future<void>.delayed(Duration(milliseconds: 1100 - spun));
    if (!mounted) return;
    if (out['ok'] == false) {
      setState(() {
        _spinning = false;
        _auto = false;
        for (var i = 0; i < 5; i++) {
          _reelSpinning[i] = false;
        }
        _note = out['code'] == 'network' ? 'Bağlantı yenileniyor…' : _errorText('${out['code']}');
      });
      return;
    }
    final target = _list(out['grid']).map((r) => _list(r).map((x) => '$x').toList()).toList();
    final wins = _list(out['wins']).map(_map).toList();
    final jackpot = _map(out['jackpot_win']);
    final suspense = jackpot.isNotEmpty || wins.any((w) => _int(w['count']) >= 4);
    // makaralar soldan sağa, aralıkla durur; büyük ihtimalde son makara uzar
    for (var col = 0; col < 5; col++) {
      await Future<void>.delayed(Duration(milliseconds: col == 0 ? 60 : (suspense && col == 4 ? 900 : 240)));
      if (!mounted) return;
      setState(() {
        for (var row = 0; row < 3; row++) {
          if (row < target.length && col < target[row].length) _grid[row][col] = target[row][col];
        }
        _reelSpinning[col] = false;
        _reelLandKey[col]++;
      });
      _sfx('slot_reel_stop', .7);
      if (widget.vibrationEnabled) unawaited(HapticFeedback.selectionClick());
    }
    if (!mounted) return;
    final payout = _int(out['payout_coins']);
    final mult = (out['multiplier'] as num?)?.toDouble() ?? 0;
    final pools = _map(out['pools']);
    setState(() {
      _spinning = false;
      _wins = wins;
      _lastWin = payout;
      _history.insert(0, (_totalBet, payout, DateTime.now()));
      if (_history.length > 30) _history.removeLast();
      _wallet = _salonWallet(_map(out['wallet']));
      if (pools.isNotEmpty) {
        _poolSuper = _int(pools['super']);
        _poolMini = _int(pools['mini']);
      }
      if (jackpot.isNotEmpty) {
        _log.insert(0, {'name': 'Sen', 'pool': jackpot['pool'], 'count': jackpot['count'], 'amount': jackpot['amount'], 'at': DateTime.now().millisecondsSinceEpoch ~/ 1000});
      }
      _note = _resultNote(out, wins, jackpot, payout, mult);
    });
    widget.onWalletChanged?.call(_realWallet(_wallet));
    if (jackpot.isNotEmpty || (payout > 0 && mult >= 10)) {
      _showBig(jackpot.isNotEmpty ? (jackpot['pool'] == 'mini' ? 'pool_mini' : 'pool_super') : (mult >= 50 ? 'super' : mult >= 25 ? 'mega' : 'big'), payout);
    } else if (payout > 0) {
      _sfx(mult >= 2 ? 'slot_win' : 'coin_count', .8);
      if (widget.vibrationEnabled && mult >= 2) unawaited(HapticFeedback.lightImpact());
    }
    unawaited(widget.onRefresh());
    if (_auto && mounted) {
      await Future<void>.delayed(Duration(milliseconds: (jackpot.isNotEmpty || mult >= 10) ? 3600 : (payout > 0 ? 1100 : 450)));
      if (_auto && mounted && !_spinning) unawaited(_spin());
    }
  }

  String _resultNote(Map<String, dynamic> out, List<Map<String, dynamic>> wins, Map<String, dynamic> jackpot, int payout, double mult) {
    final food = '${_int(out['cup_ticket_drop']) > 0 ? '  +1 KUPA BİLETİ' : ''}${_foodDrop(_map(out['food_drop']))}';
    if (out['food_chest'] is Map) _chest = _map(out['food_chest']);
    if (jackpot.isNotEmpty) {
      final pool = jackpot['pool'] == 'mini' ? 'MİNİ HAVUZ' : 'SÜPER HAVUZ';
      return '$pool! ${_int(jackpot['count'])} × ${_slotSymbolNames['${jackpot['symbol']}']} • havuzun %${_decimal((_d(jackpot['percent']) * 100))}\'i • +${_compact(payout)} JETON$food';
    }
    if (payout <= 0) return 'Bu tur çıkmadı. Bir daha dene!$food';
    final w = wins.isNotEmpty ? wins.first : const <String, dynamic>{};
    final sym = _slotSymbolNames['${w['symbol']}'] ?? '';
    return 'Çizgi ${_int(w['line'])}: ${_int(w['count'])} × $sym • ×${_decimal(mult)} • +${_compact(payout)} JETON$food';
  }

  String _foodDrop(Map<String, dynamic> drop) {
    final parts = <String>[
      if (_int(drop['pet_food']) > 0) '+${_int(drop['pet_food'])} MAMA',
      if (_int(drop['feed']) > 0) '+${_int(drop['feed'])} YEM',
    ];
    return parts.isEmpty ? '' : '  •  SANDIĞA ${parts.join('  ')}';
  }

  void _showBig(String kind, int amount) {
    _sfx(kind == 'big' ? 'win_big' : 'win_mega', .95);
    _sfx(kind.startsWith('pool') ? 'slot_jackpot' : 'slot_bigwin', .7);
    Future<void>.delayed(const Duration(milliseconds: 400), () => _sfx('coin_shower', .7));
    if (widget.vibrationEnabled) unawaited(HapticFeedback.heavyImpact());
    setState(() {
      _bigKind = kind;
      _bigAmount = amount;
    });
    _big.forward(from: 0);
  }

  void _toggleAuto() {
    if (_auto) {
      setState(() {
        _auto = false;
        _note = 'OTO durdu.';
      });
      return;
    }
    setState(() => _auto = true);
    if (widget.vibrationEnabled) unawaited(HapticFeedback.mediumImpact());
    if (!_spinning) unawaited(_spin());
  }

  // ───────────────────────── bilgi ─────────────────────────
  Future<void> _showInfo([int tab = 0]) async {
    final tiers = _list(widget.config['payout_tiers']).map(_map).toList()
      ..sort((a, b) => ((b['multiplier'] as num?) ?? 0).compareTo((a['multiplier'] as num?) ?? 0));
    final superTable = _list(_poolRules['super_table']).map(_map).toList();
    final mini = _map(_poolRules['mini_rule']);
    await showDialog<void>(
      context: context,
      builder: (c) => DefaultTabController(
        length: 5,
        initialIndex: tab,
        child: Dialog(
          backgroundColor: const Color(0xFF1E0B45),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: const BorderSide(color: Color(0xFFE2B24A), width: 2)),
          insetPadding: const EdgeInsets.symmetric(horizontal: 40, vertical: 18),
          child: SizedBox(
            width: 720,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const TabBar(
                labelColor: Color(0xFFFFD86A),
                unselectedLabelColor: Colors.white60,
                indicatorColor: Color(0xFFFFD86A),
                isScrollable: true,
                tabs: [Tab(text: 'ÖDEMELER'), Tab(text: 'SÜPER HAVUZ'), Tab(text: 'MİNİ HAVUZ'), Tab(text: 'ÖDÜL KAYDI'), Tab(text: 'GEÇMİŞİM')],
              ),
              SizedBox(
                height: 250,
                child: TabBarView(children: [
                  ListView(padding: const EdgeInsets.all(12), children: [
                    for (final t in tiers)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Row(children: [
                          Expanded(child: Text('${t['label']}', style: const TextStyle(fontWeight: FontWeight.w800))),
                          Text('×${_decimal(t['multiplier'])}', style: const TextStyle(fontFamily: OkeyXFonts.number, color: Color(0xFFFFD86A))),
                          const SizedBox(width: 12),
                          SizedBox(width: 80, child: Text('%${_decimal(t['probability_percent'])}', textAlign: TextAlign.right, style: const TextStyle(color: Colors.white54, fontSize: 12))),
                        ]),
                      ),
                    const SizedBox(height: 8),
                    Text('Toplam bahis = çizgi sayısı × çizgi başı bahis. Ödeme oranı %${_decimal(widget.config['active_rtp_percent'] ?? 94)}; havuz payı bunun içindedir.', style: const TextStyle(fontSize: 11, color: Colors.white54)),
                  ]),
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Text('Çizgide 3, 4 ya da 5 adet 7 gelirse havuzdan pay alırsın. Pay, çizgi başı bahsine göre büyür. Her çevirmenin %${_decimal(_poolRules['super_share_percent'] ?? 1)}\'i havuza eklenir.', style: const TextStyle(fontSize: 12, color: Colors.white70)),
                      const SizedBox(height: 8),
                      Table(
                        border: TableBorder.all(color: const Color(0x55E2B24A)),
                        children: [
                          const TableRow(decoration: BoxDecoration(color: Color(0xFF2D1867)), children: [
                            Padding(padding: EdgeInsets.all(6), child: Text('Çizgi başı', style: TextStyle(fontWeight: FontWeight.w900))),
                            Padding(padding: EdgeInsets.all(6), child: Text('3 × 7', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w900))),
                            Padding(padding: EdgeInsets.all(6), child: Text('4 × 7', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w900))),
                            Padding(padding: EdgeInsets.all(6), child: Text('5 × 7', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w900))),
                          ]),
                          for (final r in superTable)
                            TableRow(children: [
                              Padding(padding: const EdgeInsets.all(6), child: Text('${_compact(_int(r['min_line_bet']))}+', style: const TextStyle(fontFamily: OkeyXFonts.number, color: Color(0xFFFFD86A)))),
                              for (final k in const ['3', '4', '5'])
                                Padding(padding: const EdgeInsets.all(6), child: Text('%${_decimal(_d(_map(r['percent'])[k]) * 100)}', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w900, color: Color(0xFFD6A8FF)))),
                            ]),
                        ],
                      ),
                    ]),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Row(mainAxisAlignment: MainAxisAlignment.center, children: [for (var i = 0; i < 5; i++) Padding(padding: const EdgeInsets.all(3), child: SizedBox(width: 60, height: 36, child: _symbolImage('bar')))]),
                      const SizedBox(height: 14),
                      Text('Çizgi başı bahsin ${_compact(_int(mini['min_line_bet']) > 0 ? _int(mini['min_line_bet']) : 50000)} ve üstündeyken çizgide 5 BAR gelirse mini havuzun %${_decimal(_d(mini['percent']) > 0 ? _d(mini['percent']) * 100 : 30)}\'unu kazanırsın.',
                          textAlign: TextAlign.center, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 6),
                      Text('Bu bahis seviyesindeki her çevirmenin %${_decimal(_poolRules['mini_share_percent'] ?? .5)}\'i mini havuza eklenir.', style: const TextStyle(fontSize: 11, color: Colors.white54)),
                    ]),
                  ),
                  _log.isEmpty
                      ? const Center(child: Text('Henüz havuz kazananı yok. İlk sen ol!', style: TextStyle(color: Colors.white60)))
                      : ListView(padding: const EdgeInsets.all(10), children: [
                          for (final e in _log)
                            ListTile(
                              dense: true,
                              leading: Icon(e['pool'] == 'mini' ? Icons.star_rounded : Icons.emoji_events_rounded, color: const Color(0xFFFFD86A)),
                              title: Text('${e['name']}', style: const TextStyle(fontWeight: FontWeight.w900)),
                              subtitle: Text('${e['pool'] == 'mini' ? 'Mini havuz • 5 × BAR' : 'Süper havuz • ${_int(e['count'])} × 7'}'),
                              trailing: Text('+${_compact(_int(e['amount']))}', style: const TextStyle(fontFamily: OkeyXFonts.number, fontSize: 16, color: Color(0xFFFFD86A))),
                            ),
                        ]),
                  _history.isEmpty
                      ? const Center(child: Text('Bu oturumda henüz çevirme yok.', style: TextStyle(color: Colors.white60)))
                      : ListView(padding: const EdgeInsets.all(10), children: [
                          for (final h in _history)
                            ListTile(
                              dense: true,
                              leading: Icon(h.$2 > 0 ? Icons.emoji_events_rounded : Icons.casino_rounded, color: h.$2 > 0 ? const Color(0xFFFFD86A) : Colors.white38),
                              title: Text('Bahis ${_compact(h.$1)}', style: const TextStyle(fontWeight: FontWeight.w900)),
                              subtitle: Text('${h.$3.hour.toString().padLeft(2, '0')}:${h.$3.minute.toString().padLeft(2, '0')}:${h.$3.second.toString().padLeft(2, '0')}'),
                              trailing: Text(h.$2 > 0 ? '+${_compact(h.$2)}' : '—', style: TextStyle(fontFamily: OkeyXFonts.number, fontSize: 16, color: h.$2 > 0 ? const Color(0xFF9CF7C9) : Colors.white38)),
                            ),
                        ]),
                ]),
              ),
              Align(alignment: Alignment.centerRight, child: Padding(padding: const EdgeInsets.all(8), child: OkxButton.ghost(label: 'KAPAT', height: 38, onTap: () => Navigator.pop(c)))),
            ]),
          ),
        ),
      ),
    );
  }

  // ───────────────────────── çizim ─────────────────────────
  @override
  Widget build(BuildContext context) {
    final winCells = <String>{};
    final winLines = <int>{};
    for (final w in _wins) {
      final rows = _list(w['rows']).map(_int).toList();
      winLines.add(_int(w['line']));
      for (var reel = 0; reel < math.min(_int(w['count']), rows.length); reel++) {
        winCells.add('${rows[reel]}:$reel');
      }
    }
    return Dialog.fullscreen(
      backgroundColor: const Color(0xFF12062A),
      child: Stack(fit: StackFit.expand, children: [
        Image.asset('assets/slot/hall_bg.webp', fit: BoxFit.cover, filterQuality: FilterQuality.medium),
        // Royal Night: salonu gece moruna çeken ton ve kenar karartması.
        const IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(gradient: RadialGradient(center: Alignment(0, -.2), radius: 1.1, colors: [Color(0x2A6A2BC0), Color(0x99120630)])))),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 4, 10, 6),
            child: Column(children: [
              SizedBox(height: 62, child: _topBar()),
              Expanded(
                child: LayoutBuilder(builder: (context, outer) {
                  final others = _room.others;
                  List<Map<String, dynamic>?> side(int a) => [for (var i = a; i < a + 2; i++) i < others.length ? others[i] : null];
                  return Stack(clipBehavior: Clip.none, children: [
                    Row(children: [
                      _seatColumn(side(0), outer.maxHeight),
                      Expanded(child: _machineArea(winCells, winLines)),
                      _seatColumn(side(2), outer.maxHeight),
                    ]),
                    Positioned(top: 0, left: 90, right: 90, child: IgnorePointer(child: Center(child: SlotTicker(rows: _room.ticker)))),
                    Positioned(
                      left: 0,
                      bottom: 0,
                      child: FoodChestButton(
                        food: _int(_chest['pet_food']),
                        feed: _int(_chest['feed']),
                        size: 48,
                        onTap: () => unawaited(_openChest()),
                      ),
                    ),
                  ]);
                }),
              ),
              SizedBox(height: 66, child: _bottomBar()),
            ]),
          ),
        ),
        if (_bigKind.isNotEmpty) Positioned.fill(child: _bigOverlay()),
      ]),
    );
  }

  Widget _machineArea(Set<String> winCells, Set<int> winLines) => LayoutBuilder(builder: (context, c) {
                  // Makine + kol tek parça: kol makinenin yan gövdesine bitişik (üst üste biner),
                  // makine olabildiğince büyük.
                  final leverW = math.min(74.0, c.maxHeight * .30);
                  final overlap = leverW * .5;
                  final mh = math.min(c.maxHeight + 22, (c.maxWidth - leverW + overlap) / 2);
                  final mw = mh * 2;
                  return OverflowBox(
                    maxHeight: c.maxHeight + 22,
                    alignment: Alignment.topCenter,
                    child: SizedBox(
                      width: mw + leverW - overlap,
                      height: mh,
                      child: Stack(clipBehavior: Clip.none, children: [
                        Positioned(left: mw - overlap, top: mh * .16, width: leverW, height: mh * .72, child: _leverColumn()),
                        Positioned(left: 0, top: 0, width: mw, height: mh, child: _machine(winCells, winLines)),
                      ]),
                    ),
                  );
                });

  Widget _topBar() => Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        _roundBtn(Icons.close_rounded, () {
          _auto = false;
          Navigator.of(context).maybePop();
        }),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.fromLTRB(6, 4, 12, 4),
          decoration: BoxDecoration(color: const Color(0xCC1A0838), borderRadius: BorderRadius.circular(99), border: Border.all(color: const Color(0xCCE2B24A), width: 1.4)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.stars_rounded, color: Color(0xFFD6A8FF), size: 20),
            const SizedBox(width: 5),
            Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('SALON JETONU', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, color: Colors.white54, letterSpacing: .8)),
              _Counter(value: _int(_wallet['coins']), style: const TextStyle(fontFamily: OkeyXFonts.number, fontSize: 15, color: Colors.white)),
            ]),
          ]),
        ),
        const SizedBox(width: 10),
        Expanded(flex: 4, child: _poolSign('MİNİ HAVUZ', _poolMini, () => unawaited(_showInfo(2)), small: true)),
        const SizedBox(width: 8),
        Expanded(flex: 6, child: _poolSign('SÜPER HAVUZ', _poolSuper, () => unawaited(_showInfo(1)))),
        const SizedBox(width: 8),
        Stack(clipBehavior: Clip.none, children: [
          _roundBtn(Icons.forum_rounded, () => unawaited(_openRoom(0))),
          if (_unread > 0)
            Positioned(
              right: -2,
              top: -2,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(color: const Color(0xFFE5484D), borderRadius: BorderRadius.circular(99)),
                child: Text(_unread > 9 ? '9+' : '$_unread', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: Colors.white)),
              ),
            ),
        ]),
        const SizedBox(width: 6),
        _roundBtn(Icons.leaderboard_rounded, () => unawaited(_openRoom(1))),
        const SizedBox(width: 6),
        _roundBtn(Icons.emoji_events_rounded, () => unawaited(_showInfo(3))),
        const SizedBox(width: 6),
        _roundBtn(Icons.info_outline_rounded, () => unawaited(_showInfo(0))),
      ]);

  Widget _roundBtn(IconData icon, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF6A2BC0), Color(0xFF2E0E66)]),
            border: Border.all(color: const Color(0xFFE2B24A), width: 1.4),
          ),
          child: Icon(icon, color: const Color(0xFFFFE08A), size: 20),
        ),
      );

  Widget _poolSign(String label, int value, VoidCallback onTap, {bool small = false}) => GestureDetector(
        onTap: onTap,
        child: AspectRatio(
          aspectRatio: 3,
          child: LayoutBuilder(builder: (context, c) {
            final w = c.maxWidth, h = c.maxHeight;
            return Stack(children: [
              Positioned.fill(child: Image.asset('assets/slot/pool_sign.webp', fit: BoxFit.fill, filterQuality: FilterQuality.medium)),
              Positioned(
                left: w * _signInner[0],
                top: h * _signInner[1],
                width: w * (_signInner[2] - _signInner[0]),
                height: h * (_signInner[3] - _signInner[1]),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
                    Text(label, style: TextStyle(fontSize: (h * .1).clamp(7.0, 11.0), fontWeight: FontWeight.w900, color: const Color(0xFFFFE08A), letterSpacing: 1.2)),
                    _Counter(
                      value: value,
                      full: true,
                      style: TextStyle(fontFamily: OkeyXFonts.number, fontSize: small ? 20 : 26, color: Colors.white, shadows: const [Shadow(color: Color(0xFFFF9A2E), blurRadius: 10)]),
                    ),
                  ]),
                ),
              ),
            ]);
          }),
        ),
      );

  Widget _machine(Set<String> winCells, Set<int> winLines) => AspectRatio(
        aspectRatio: 2,
        child: LayoutBuilder(builder: (context, c) {
          final w = c.maxWidth, h = c.maxHeight;
          final gx = w * _frameInner[0], gy = h * _frameInner[1];
          final gw = w * (_frameInner[2] - _frameInner[0]), gh = h * (_frameInner[3] - _frameInner[1]);
          return Stack(clipBehavior: Clip.none, children: [
            Positioned.fill(child: Image.asset('assets/slot/frame.webp', fit: BoxFit.fill, filterQuality: FilterQuality.medium)),
            Positioned(
              left: gx,
              top: gy,
              width: gw,
              height: gh,
              child: ClipRect(
                child: Stack(children: [
                  const Positioned.fill(child: _ReelDrums()),
                  Row(children: [
                    for (var col = 0; col < 5; col++)
                      Expanded(
                        child: _Reel(
                          symbols: [_grid[0][col], _grid[1][col], _grid[2][col]],
                          spinning: _reelSpinning[col],
                          landKey: _reelLandKey[col],
                          seed: col,
                          winRows: {for (var r = 0; r < 3; r++) if (winCells.contains('$r:$col')) r},
                          glow: _glow,
                        ),
                      ),
                  ]),
                  // silindir gölgesi (üst/alt koyu, orta parlak) sembollerin üstünde
                  const Positioned.fill(child: IgnorePointer(child: _ReelShade())),
                  IgnorePointer(
                    child: AnimatedBuilder(
                      animation: _glow,
                      builder: (context, _) => CustomPaint(size: Size(gw, gh), painter: _GoldLinesPainter(winLines: winLines, previewLines: _spinning || winLines.isNotEmpty || !_showLinePreview ? const {} : _activeLines.toSet(), t: _glow.value)),
                    ),
                  ),
                ]),
              ),
            ),
          ]);
        }),
      );

  Widget _leverColumn() => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _spinning ? null : () => unawaited(_pullLever()),
        onVerticalDragEnd: (d) {
          if (!_spinning && (d.primaryVelocity ?? 0) > 0) unawaited(_pullLever());
        },
        child: AnimatedBuilder(
          animation: _lever,
          builder: (context, child) {
            // Kol aşağı çekilir, bırakınca yaylanarak geri gelir.
            final v = _lever.value;
            final p = v < .45 ? Curves.easeIn.transform(v / .45) : 1 - Curves.elasticOut.transform((v - .45) / .55);
            return Align(
              alignment: Alignment.bottomCenter,
              child: Transform(alignment: Alignment.bottomCenter, transform: Matrix4.diagonal3Values(1, 1 - .46 * p, 1), child: child),
            );
          },
          child: Image.asset('assets/slot/lever.webp', fit: BoxFit.contain, alignment: Alignment.bottomCenter, filterQuality: FilterQuality.medium),
        ),
      );

  /// Kompakt OTO düğmesi: altın çerçeveli yuvarlak, temaya uygun. Basılı tut: başlat; dokun: durdur.
  Widget _autoButton() => GestureDetector(
        onLongPress: _auto ? null : _toggleAuto,
        onTap: _auto ? _toggleAuto : () => setState(() => _note = 'OTO için basılı tut'),
        child: AnimatedBuilder(
          animation: _glow,
          builder: (context, child) {
            final k = _auto ? (math.sin(_glow.value * math.pi * 2) + 1) / 2 : 0.0;
            return Container(
              width: 52,
              height: 52,
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(shape: BoxShape.circle, gradient: _slotGoldRim, boxShadow: [BoxShadow(color: (_auto ? const Color(0xFF3CCF8E) : const Color(0xFFB48CFF)).withValues(alpha: .3 + .5 * k), blurRadius: 8 + 12 * k), const BoxShadow(color: Color(0x99000000), blurRadius: 6, offset: Offset(0, 3))]),
              child: child,
            );
          },
          child: Container(
            decoration: BoxDecoration(shape: BoxShape.circle, gradient: RadialGradient(center: const Alignment(-.3, -.4), colors: _auto ? const [Color(0xFF5CF0A8), Color(0xFF137A4C)] : const [Color(0xFF8B5CF6), Color(0xFF2E0E66)])),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(_auto ? Icons.stop_rounded : Icons.autorenew_rounded, size: 18, color: const Color(0xFFFFE08A)),
              Text(_auto ? 'DUR' : 'OTO', style: const TextStyle(fontFamily: OkeyXFonts.number, fontSize: 11, color: Colors.white, height: 1)),
            ]),
          ),
        ),
      );

  Widget _bottomBar() => Container(
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(20), gradient: _slotGoldRim, boxShadow: const [BoxShadow(color: Color(0xAA000000), blurRadius: 16, offset: Offset(0, 6))]),
        padding: const EdgeInsets.all(2),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xF24A1690), Color(0xF2260A55), Color(0xF2140530)]),
          ),
          child: Row(children: [
            _stepper('ÇİZGİ', '$_lines', _spinning || _lines <= 1 ? null : () => _changeLines(-1), _spinning || _lines >= 9 ? null : () => _changeLines(1)),
            const SizedBox(width: 6),
            _stepper('ÇİZGİ BAŞI', _compact(_bet), _spinning || _betIndex <= 0 ? null : () => setState(() => _betIndex--), _spinning || _betIndex >= _bets.length - 1 ? null : () => setState(() => _betIndex++)),
            const SizedBox(width: 10),
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('TOPLAM ${_compact(_totalBet)} JETON', style: const TextStyle(fontFamily: OkeyXFonts.number, fontSize: 13, color: Color(0xFFFFD86A))),
                  Text(_note, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: _wins.isNotEmpty ? const Color(0xFF9CF7C9) : Colors.white70, height: 1.15)),
                ]),
              ),
            ),
            // Son kazanç: büyük altın sayaç
            Container(
              constraints: const BoxConstraints(minWidth: 96),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), color: const Color(0xCC0E0420), border: Border.all(color: const Color(0xCCE2B24A), width: 1.4)),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
                  const Text('KAZANÇ', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: Colors.white60, letterSpacing: 1)),
                  _Counter(value: _lastWin, prefix: _lastWin > 0 ? '+' : '', style: const TextStyle(fontFamily: OkeyXFonts.number, fontSize: 20, color: Color(0xFFFFD86A), shadows: [Shadow(color: Color(0xFFFF9A2E), blurRadius: 8)])),
                ]),
              ),
            ),
            const SizedBox(width: 8),
            _autoButton(),
            const SizedBox(width: 8),
            GestureDetector(
              onTap: _spinning || _auto ? null : () => unawaited(_spin()),
              child: AnimatedBuilder(
                animation: _glow,
                builder: (context, child) {
                  final idle = !_spinning && !_auto;
                  final k = idle ? (math.sin(_glow.value * math.pi * 2) + 1) / 2 : 0.0;
                  return Opacity(
                    opacity: idle ? 1 : .6,
                    child: Container(
                      width: 138,
                      height: 52,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(26),
                        gradient: _slotGoldRim,
                        boxShadow: [BoxShadow(color: const Color(0xFFFFB347).withValues(alpha: .3 + .4 * k), blurRadius: 10 + 12 * k), const BoxShadow(color: Color(0x99000000), blurRadius: 8, offset: Offset(0, 4))],
                      ),
                      padding: const EdgeInsets.all(2),
                      child: child,
                    ),
                  );
                },
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(24),
                    gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFFF4C2), Color(0xFFFFD45A), Color(0xFFF0A821), Color(0xFFC77D12)], stops: [0, .35, .7, 1]),
                  ),
                  child: Center(child: Text(_spinning ? 'DÖNÜYOR…' : 'ÇEVİR', style: const TextStyle(fontFamily: OkeyXFonts.number, fontSize: 20, color: Color(0xFF3A1A04), letterSpacing: 1.2, shadows: [Shadow(color: Color(0x99FFF6D0), offset: Offset(0, 1))]))),
                ),
              ),
            ),
          ]),
        ),
      );

  Widget _stepper(String label, String value, VoidCallback? minus, VoidCallback? plus) {
    Widget btn(IconData i, VoidCallback? f) => GestureDetector(
          onTap: f == null
              ? null
              : () {
                  _sfx('ui_tap', .5);
                  f();
                },
          child: Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(shape: BoxShape.circle, gradient: f == null ? const LinearGradient(colors: [Color(0xFF5A5A5A), Color(0xFF2E2E2E)]) : _slotGoldRim, boxShadow: const [BoxShadow(color: Color(0x88000000), blurRadius: 4, offset: Offset(0, 2))]),
            padding: const EdgeInsets.all(2),
            child: Container(
              decoration: const BoxDecoration(shape: BoxShape.circle, gradient: RadialGradient(center: Alignment(-.2, -.4), colors: [Color(0xFF7A3AD0), Color(0xFF2E0E66)])),
              child: Icon(i, size: 20, color: f == null ? Colors.white38 : const Color(0xFFFFE08A)),
            ),
          ),
        );
    return Row(mainAxisSize: MainAxisSize.min, children: [
      btn(Icons.remove_rounded, minus),
      SizedBox(
        width: 66,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Column(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
            Text(label, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: Colors.white70, letterSpacing: .6)),
            Text(value, style: const TextStyle(fontFamily: OkeyXFonts.number, fontSize: 17, color: Colors.white)),
          ]),
        ),
      ),
      btn(Icons.add_rounded, plus),
    ]);
  }

  Widget _bigOverlay() => GestureDetector(
        onTap: () => setState(() => _bigKind = ''),
        child: AnimatedBuilder(
          animation: _big,
          builder: (context, _) {
            final t = _big.value;
            if (t >= 1) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted && _bigKind.isNotEmpty && !_big.isAnimating) setState(() => _bigKind = '');
              });
            }
            final fadeOut = t > .88 ? (1 - (t - .88) / .12).clamp(0.0, 1.0) : 1.0;
            final pop = Curves.elasticOut.transform((t / .35).clamp(0.0, 1.0));
            final count = (_bigAmount * Curves.easeOutCubic.transform((t / .6).clamp(0.0, 1.0))).round();
            final title = switch (_bigKind) { 'pool_mini' => 'MİNİ HAVUZ!', 'pool_super' => 'SÜPER HAVUZ!', _ => '' };
            final art = switch (_bigKind) { 'mega' => Okx3D.winMega, 'super' => Okx3D.winSuper, 'pool_mini' || 'pool_super' => Okx3D.winJackpot, _ => Okx3D.winBig };
            final shine = ((t - .15) / .5).clamp(0.0, 1.0);
            final wobble = math.sin(t * math.pi * 6) * .02 * (1 - t);
            return Opacity(
              opacity: fadeOut,
              child: Stack(fit: StackFit.expand, children: [
                const ColoredBox(color: Color(0xB3000000)),
                CustomPaint(painter: _RaysPainter(t)),
                const Positioned.fill(child: OkxCoinRain(count: 34, duration: Duration(milliseconds: 3200))),
                Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Transform.rotate(
                      angle: wobble,
                      child: Transform.scale(
                        scale: .3 + .7 * pop,
                        child: SizedBox(
                          width: math.min(560.0, MediaQuery.sizeOf(context).width * .62),
                          child: ShaderMask(
                            blendMode: BlendMode.srcATop,
                            // Yazının üstünden geçen parlama
                            shaderCallback: (r) => LinearGradient(begin: Alignment(-1 + 3 * shine - .3, -.4), end: Alignment(-1 + 3 * shine + .3, .4), colors: const [Color(0x00FFFFFF), Color(0x99FFFFFF), Color(0x00FFFFFF)]).createShader(r),
                            child: Image.asset(art, fit: BoxFit.contain),
                          ),
                        ),
                      ),
                    ),
                    if (title.isNotEmpty) Text(title, style: const TextStyle(fontFamily: OkeyXFonts.number, fontSize: 26, color: Color(0xFFFFE08A), shadows: [Shadow(color: Colors.black, blurRadius: 8)])),
                    Text('+${_fmt(count)}', style: const TextStyle(fontFamily: OkeyXFonts.number, fontSize: 44, color: Colors.white, shadows: [Shadow(color: Color(0xFFFF9A2E), blurRadius: 18), Shadow(color: Colors.black, blurRadius: 6)])),
                    const Text('JETON', style: TextStyle(fontWeight: FontWeight.w900, color: Colors.white70, letterSpacing: 3)),
                  ]),
                ),
              ]),
            );
          },
        ),
      );
}

String _fmt(int v) => v.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.');
double _d(dynamic v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;

const _slotGoldRim = LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: [Color(0xFFFFF1B8), Color(0xFFE7B54C), Color(0xFF9A6A1C), Color(0xFFF6D47A), Color(0xFFB07A24)],
  stops: [0, .25, .5, .75, 1],
);

/// Beş krem renkli makara silindiri ve aralarında altın ayırıcı.
class _ReelDrums extends StatelessWidget {
  const _ReelDrums();
  @override
  Widget build(BuildContext context) => Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (var i = 0; i < 5; i++) ...[
          if (i > 0) Container(width: 3, decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF6A4512), Color(0xFFF6D47A), Color(0xFFFFF1B8), Color(0xFFF6D47A), Color(0xFF6A4512)]))),
          const Expanded(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFF8E7A62), Color(0xFFE9DDC8), Color(0xFFFFFBF2), Color(0xFFE9DDC8), Color(0xFF8E7A62)],
                  stops: [0, .2, .5, .8, 1],
                ),
              ),
            ),
          ),
        ],
      ]);
}

/// Silindir derinliği: üstte ve altta koyu geçiş, ortada ince parlama.
class _ReelShade extends StatelessWidget {
  const _ReelShade();
  @override
  Widget build(BuildContext context) => const DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xB3000000), Color(0x00000000), Color(0x14FFFFFF), Color(0x00000000), Color(0xB3000000)],
            stops: [0, .16, .5, .84, 1],
          ),
        ),
      );
}

/// Sayı değişince yumuşakça sayar (bakiye, havuz, son kazanç).
class _Counter extends StatelessWidget {
  const _Counter({required this.value, required this.style, this.full = false, this.prefix = ''});
  final int value;
  final TextStyle style;
  final bool full;
  final String prefix;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(end: value.toDouble()),
        duration: const Duration(milliseconds: 900),
        curve: Curves.easeOutCubic,
        builder: (context, v, _) => Text('$prefix${full ? _fmt(v.round()) : _compact(v.round())}', style: style),
      );
}

/// Tek makara: dönerken semboller aşağı akar (hız izi), durunca yukarıdan
/// yaylanarak oturur. Kazanan hücre altın ışıkla nabız atar.
class _Reel extends StatefulWidget {
  const _Reel({required this.symbols, required this.spinning, required this.landKey, required this.seed, required this.winRows, required this.glow});
  final List<String> symbols;
  final bool spinning;
  final int landKey;
  final int seed;
  final Set<int> winRows;
  final Animation<double> glow;
  @override
  State<_Reel> createState() => _ReelState();
}

class _ReelState extends State<_Reel> with TickerProviderStateMixin {
  late final AnimationController _roll = AnimationController(vsync: this, duration: const Duration(milliseconds: 110));
  late final AnimationController _land = AnimationController(vsync: this, duration: const Duration(milliseconds: 420), value: 1);
  final math.Random _rnd = math.Random();
  late List<String> _strip = List<String>.generate(4, (i) => _slotSymbols[(i * 3 + widget.seed * 2 + math.Random().nextInt(7)) % _slotSymbols.length]);

  @override
  void initState() {
    super.initState(); _roll; _land; // kapanırken ilk kez kurulmasın
    _roll.addStatusListener((s) {
      if (s == AnimationStatus.completed && widget.spinning && mounted) {
        setState(() {
          _strip = [_slotSymbols[_rnd.nextInt(_slotSymbols.length)], ..._strip.take(3)];
        });
        _roll.forward(from: 0);
      }
    });
    if (widget.spinning) _roll.forward(from: 0);
  }

  @override
  void didUpdateWidget(covariant _Reel old) {
    super.didUpdateWidget(old);
    if (widget.spinning && !old.spinning) {
      _roll.duration = Duration(milliseconds: 95 + widget.seed * 6);
      _roll.forward(from: 0);
    }
    if (!widget.spinning && old.spinning) {
      _roll.stop();
      _land.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _roll.dispose();
    _land.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final cellH = c.maxHeight / 3;
      if (widget.spinning) {
        return AnimatedBuilder(
          animation: _roll,
          builder: (context, _) => Stack(clipBehavior: Clip.hardEdge, children: [
            for (var i = 0; i < 4; i++)
              Positioned(
                left: 0,
                right: 0,
                top: (i - 1 + _roll.value) * cellH,
                height: cellH,
                child: Opacity(
                  opacity: .82,
                  child: Transform(
                    alignment: Alignment.center,
                    transform: Matrix4.diagonal3Values(.9, 1.28, 1),
                    child: Padding(padding: EdgeInsets.all(cellH * .12), child: _symbolImage(_strip[i])),
                  ),
                ),
              ),
          ]),
        );
      }
      return AnimatedBuilder(
        animation: Listenable.merge([_land, widget.glow]),
        builder: (context, _) {
          final settle = Curves.easeOutBack.transform(_land.value.clamp(0.0, 1.0));
          final dy = (1 - settle) * -cellH * .55;
          final g = widget.glow.value;
          return Stack(clipBehavior: Clip.hardEdge, children: [
            for (var r = 0; r < 3; r++)
              Positioned(
                left: 0,
                right: 0,
                top: r * cellH + dy,
                height: cellH,
                child: _cell(widget.symbols[r], widget.winRows.contains(r), g, cellH),
              ),
          ]);
        },
      );
    });
  }

  Widget _cell(String id, bool win, double g, double cellH) {
    final pulse = win ? (math.sin(g * math.pi * 2) + 1) / 2 : 0.0;
    return Container(
      margin: EdgeInsets.all(cellH * .03),
      decoration: win
          ? BoxDecoration(
              borderRadius: BorderRadius.circular(cellH * .14),
              border: Border.all(color: Color.lerp(const Color(0xFFFFD86A), Colors.white, pulse)!, width: 2.2),
              boxShadow: [BoxShadow(color: const Color(0xFFFFC845).withValues(alpha: .35 + .45 * pulse), blurRadius: 10 + 10 * pulse)],
              gradient: RadialGradient(colors: [const Color(0x66FFE08A).withValues(alpha: .25 + .3 * pulse), const Color(0x00FFE08A)]),
            )
          : null,
      child: Transform.scale(
        scale: 1 + .08 * pulse,
        child: Padding(padding: EdgeInsets.all(cellH * .1), child: _symbolImage(id)),
      ),
    );
  }
}

/// Kazanan çizgiler: kalın altın ışık + üstünde kayan parıltı. Dönmüyorken
/// seçili çizgiler soluk gösterilir.
class _GoldLinesPainter extends CustomPainter {
  _GoldLinesPainter({required this.winLines, required this.previewLines, required this.t});
  final Set<int> winLines;
  final Set<int> previewLines;
  final double t;
  static const lines = <List<int>>[
    [0, 0, 0, 0, 0], [1, 1, 1, 1, 1], [2, 2, 2, 2, 2], [0, 1, 2, 1, 0], [2, 1, 0, 1, 2], [0, 0, 1, 2, 2], [2, 2, 1, 0, 0], [1, 0, 1, 2, 1], [1, 2, 1, 0, 1],
  ];

  Path _path(Size s, int n) {
    final w = s.width / 5, h = s.height / 3;
    final rows = lines[n - 1];
    final p = Path();
    for (var col = 0; col < 5; col++) {
      final pt = Offset(w * col + w / 2, h * rows[col] + h / 2);
      if (col == 0) {
        p.moveTo(pt.dx, pt.dy);
      } else {
        p.lineTo(pt.dx, pt.dy);
      }
    }
    return p;
  }

  @override
  void paint(Canvas canvas, Size s) {
    for (final n in previewLines) {
      if (n < 1 || n > 9) continue;
      canvas.drawPath(_path(s, n), Paint()..style = PaintingStyle.stroke..strokeWidth = 1.2..color = const Color(0x55FFD86A));
    }
    for (final n in winLines) {
      if (n < 1 || n > 9) continue;
      final path = _path(s, n);
      canvas.drawPath(path, Paint()..style = PaintingStyle.stroke..strokeWidth = 9..color = const Color(0x55FFB347)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6));
      canvas.drawPath(path, Paint()..style = PaintingStyle.stroke..strokeWidth = 3.4..strokeCap = StrokeCap.round..color = const Color(0xFFFFE08A));
      for (final m in path.computeMetrics()) {
        final pos = m.getTangentForOffset(m.length * t)?.position;
        if (pos != null) {
          canvas.drawCircle(pos, 7, Paint()..color = Colors.white.withValues(alpha: .9)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4));
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _GoldLinesPainter old) => old.t != t || old.winLines.length != winLines.length || old.previewLines.length != previewLines.length;
}

class _RaysPainter extends CustomPainter {
  _RaysPainter(this.t);
  final double t;
  @override
  void paint(Canvas canvas, Size s) {
    final c = s.center(Offset.zero);
    final r = s.longestSide;
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(t * 1.2);
    for (var i = 0; i < 16; i++) {
      final a = i * math.pi * 2 / 16;
      final path = Path()
        ..moveTo(0, 0)
        ..lineTo(math.cos(a - .09) * r, math.sin(a - .09) * r)
        ..lineTo(math.cos(a + .09) * r, math.sin(a + .09) * r)
        ..close();
      canvas.drawPath(path, Paint()..color = const Color(0xFFFFD86A).withValues(alpha: .08 + .05 * math.sin(t * 20 + i)));
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _RaysPainter old) => old.t != t;
}

class HorseDialog extends StatefulWidget {
  final LobbyApiClient api;
  final Map<String, dynamic> config;
  final Map<String, dynamic> wallet;
  final Future<void> Function() onRefresh;
  final ValueChanged<String> onMessage;
  final VoidCallback? onOpenStore;
  final ValueChanged<Map<String,dynamic>>? onWalletChanged;
  final bool soundEnabled;
  final bool vibrationEnabled;

  const HorseDialog({super.key, required this.api, required this.config, required this.wallet, required this.onRefresh, required this.onMessage, this.onOpenStore, this.onWalletChanged, this.soundEnabled = true, this.vibrationEnabled = true});
  @override
  State<HorseDialog> createState() => _HorseDialogState();
}

class _HorseDialogState extends State<HorseDialog> with SingleTickerProviderStateMixin {
  Timer? _raceTimer;
  Timer? _gallopTimer;
  late final AnimationController _bob = AnimationController(vsync: this, duration: const Duration(milliseconds: 360))..repeat();
  final math.Random _raceRandom = math.Random();
  final Map<int, double> _horseProgress = <int, double>{};
  int _raceEpoch = 0;
  late List<int> _bets;
  late int _bet;
  late Map<String, dynamic> _wallet;
  late List<Map<String, dynamic>> _horses;
  int _selectedHorse = 1;
  bool _running = false;
  List<int> _order = [];
  String _result = 'Atını seç ve yarışı başlat.';

  @override
  void initState() {
    super.initState(); _bob; // kapanırken ilk kez kurulmasın
    _bets = _list(widget.config['bet_options']).map(_int).toList();
    if (_bets.isEmpty) {
      _bets = [500, 1000, 2500, 5000, 10000, 25000, 50000, 100000, 250000];
    }
    _bet = _bets.contains(1000) ? 1000 : (_bets.contains(5000) ? 5000 : _bets.first);
    _wallet = _salonWallet(widget.wallet);
    _horses = _list(widget.config['horses']).map(_map).toList();
    if (_horses.isNotEmpty) {
      _selectedHorse = _int(_horses.first['id']);
    }
    for (final horse in _horses) {
      _horseProgress[_int(horse['id'])] = .035;
    }
    // Salon verisi gelmemişse (bağlantı yeni kurulduysa) atları ve bakiyeyi kendisi çeker.
    if (_horses.isEmpty) unawaited(_reloadConfig());
  }

  Future<void> _reloadConfig() async {
    if (mounted) setState(() => _result = 'Atlar hazırlanıyor…');
    try {
      final hub = await widget.api.phase4Hub();
      final cfg = _map(_map(hub['side_games'])['horse']);
      final horses = _list(cfg['horses']).map(_map).toList();
      if (!mounted) return;
      setState(() {
        if (horses.isNotEmpty) {
          _horses = horses;
          _selectedHorse = _int(horses.first['id']);
          for (final horse in horses) {
            _horseProgress[_int(horse['id'])] = .035;
          }
        }
        final w = _map(hub['wallet']);
        if (w.isNotEmpty) _wallet = _salonWallet(w);
        _result = horses.isEmpty ? 'Atlar yüklenemedi. Yeniden denemek için dokun.' : 'Atını seç ve yarışı başlat.';
      });
    } catch (_) {
      if (mounted) setState(() => _result = 'Bağlantı zayıf. Yeniden denemek için dokun.');
    }
  }

  @override
  void dispose() {
    _raceTimer?.cancel();
    _gallopTimer?.cancel();
    _bob.dispose();
    super.dispose();
  }

  void _startRaceMotion(int epoch) {
    _raceTimer?.cancel();
    _raceTimer = Timer.periodic(const Duration(milliseconds: 92), (_) {
      if (!mounted || !_running || epoch != _raceEpoch) return;
      setState(() {
        for (final horse in _horses) {
          final id = _int(horse['id']);
          final now = _horseProgress[id] ?? .035;
          if (now >= .80) continue;
          final burst = .018 + (_raceRandom.nextDouble() * .030) + (id == _selectedHorse ? .002 : 0);
          _horseProgress[id] = math.min(.80, now + burst);
        }
      });
    });
  }

  Future<void> _race() async {
    if (_running) return;
    if (_int(_wallet['coins']) < _bet) {
      await _offerCoins(context, needed: _bet, current: _int(_wallet['coins']), onOpenStore: widget.onOpenStore, closeParent: true);
      return;
    }
    final epoch = ++_raceEpoch;
    setState(() {
      _running = true;
      _order = [];
      for (final horse in _horses) {
        _horseProgress[_int(horse['id'])] = .035;
      }
      _result = 'Kapılar açılıyor…';
    });
    _startRaceMotion(epoch);
    unawaited(GameAudio.sfx('race_bell', enabled: widget.soundEnabled, volume: .8));
    _gallopTimer?.cancel();
    _gallopTimer = Timer.periodic(const Duration(milliseconds: 780), (_) {
      if (!mounted || !_running) { _gallopTimer?.cancel(); return; }
      unawaited(GameAudio.sfx('horse_gallop', enabled: widget.soundEnabled, volume: .7));
    });
    try {
      final started = DateTime.now();
      final out = await widget.api.playSideGame('horse', wager: _bet, choice: _selectedHorse);
      final wait = const Duration(milliseconds: 2350) - DateTime.now().difference(started);
      if (!wait.isNegative) await Future<void>.delayed(wait);
      if (!mounted || epoch != _raceEpoch) return;
      if (out['ok'] != true) {
        _raceTimer?.cancel();
        _gallopTimer?.cancel();
        setState(() { _running = false; _result = _errorText('${out['code']}'); });
        return;
      }
      final order = _list(out['order']).map(_int).toList();
      _raceTimer?.cancel();
      _gallopTimer?.cancel();
      unawaited(GameAudio.sfx('crowd_cheer', enabled: widget.soundEnabled, volume: .75));
      // Finish in real order rather than freezing every horse at the same spot.
      setState(() {
        _order = order;
        for (var i = 0; i < order.length; i++) {
          _horseProgress[order[i]] = (1.0 - (i * .055)).clamp(.78, 1.0).toDouble();
        }
        _wallet = _salonWallet(_map(out['wallet']));
      });
      await Future<void>.delayed(const Duration(milliseconds: 620));
      if (!mounted || epoch != _raceEpoch) return;
      final won = out['won'] == true;
      setState(() {
        _running = false;
        _result = won ? 'KAZANDIN! +${_compact(_int(out['payout_coins']))} ALTIN' : '${_horseName(_int(out['winner']))} yarışı kazandı.';
      });
      if (won) {
        unawaited(GameAudio.sfx('coin_count', enabled: widget.soundEnabled, volume: .68));
        Future<void>.delayed(const Duration(milliseconds: 100), () => unawaited(GameAudio.sfx('reward', enabled: widget.soundEnabled, volume: .70)));
      }
      widget.onWalletChanged?.call(_realWallet(_wallet));
    unawaited(widget.onRefresh());
      // Result stays readable, then horses visibly return to the gates. The
      // next race is also immediately allowed; pressing it cancels this reset.
      Future<void>.delayed(const Duration(milliseconds: 1650), () {
        if (!mounted || _running || epoch != _raceEpoch) return;
        setState(() {
          _order = [];
          for (final horse in _horses) {
            _horseProgress[_int(horse['id'])] = .035;
          }
          _result = 'Yeni yarış hazır. Atını seç.';
        });
      });
    } catch (e) {
      _raceTimer?.cancel();
      _gallopTimer?.cancel();
      if (mounted && epoch == _raceEpoch) setState(() { _running = false; _result = e is LobbyApiException ? _errorText(e.code) : 'Bağlantı zayıf, tekrar dene.'; });
    }
  }

  @override
  Widget build(BuildContext context) {
    return _premiumDialog(
      context,
      title: 'OKEYX HİPODROM',
      subtitle: 'ATINI SEÇ • BAHİS KOY • YARIŞI İZLE',
      icon: Icons.sports_score_rounded,
      accent: const Color(0xFF73D6A8),
      child: Column(children: [
        Row(children: [
          Expanded(child: _metricCard('BAKİYE', '${_compact(_int(_wallet['coins']))} ALTIN', Icons.monetization_on_rounded, OkeyXColors.gold)),
          const SizedBox(width: 7),
          Expanded(child: _metricCard('BAHİS', _compact(_bet), Icons.flag_rounded, const Color(0xFF73D6A8))),
          const SizedBox(width: 7),
          Expanded(child: _metricCard('SEÇİLEN', _horseName(_selectedHorse), Icons.pets_rounded, const Color(0xFF8DC8FF))),
        ]),
        const SizedBox(height: 8),
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(20), gradient: const LinearGradient(colors: [Color(0xFF241747), Color(0xFF1C1236), Color(0xFF100B1F)]), border: Border.all(color: const Color(0x3373D6A8))),
            child: Column(children: [
              for (final horse in _horses)
                Expanded(child: _horseLane(horse)),
              if (_horses.isEmpty) const Spacer(),
              const SizedBox(height: 5),
              if (_horses.isEmpty)
                TextButton.icon(onPressed: _reloadConfig, icon: const Icon(Icons.refresh_rounded), label: Text(_result))
              else
              Text(_result, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, color: _result.startsWith('KAZANDIN') ? OkeyXColors.gold : Colors.white70)),
            ]),
          ),
        ),
        const SizedBox(height: 7),
        Row(children: [
          Expanded(child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: [for (final value in _bets) Padding(padding: const EdgeInsets.only(right: 5), child: ChoiceChip(label: Text(_compact(value), style: const TextStyle(fontSize: 10.5)), selected: _bet == value, onSelected: _running ? null : (_) => setState(() => _bet = value)))]))),
          const SizedBox(width: 8),
          SizedBox(width: 170, height: 42, child: FilledButton.icon(onPressed: _running ? null : _race, icon: const Icon(Icons.flag_rounded), label: Text(_running ? 'YARIŞIYOR…' : 'YARIŞI BAŞLAT', style: const TextStyle(fontSize: 10.0, fontWeight: FontWeight.w900)))),
        ]),
      ]),
    );
  }

  static const _silks = [Color(0xFFE0476A), Color(0xFF3A8EE0), Color(0xFFF0B53A), Color(0xFF35C49A), Color(0xFFB48CFF), Color(0xFFF07A3A)];

  Widget _horseLane(Map<String, dynamic> horse) {
    final id = _int(horse['id']);
    final selected = id == _selectedHorse;
    final rank = _order.indexOf(id);
    final finish = (_horseProgress[id] ?? .035).clamp(.0, 1.0).toDouble();
    final silk = _silks[(id - 1).abs() % _silks.length];
    return GestureDetector(
      onTap: _running ? null : () => setState(() => _selectedHorse = id),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        margin: const EdgeInsets.only(bottom: 4),
        padding: const EdgeInsets.fromLTRB(6, 2, 8, 2),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          gradient: LinearGradient(colors: selected ? [silk.withValues(alpha: .30), const Color(0x2235C49A)] : const [Color(0x22000000), Color(0x11000000)]),
          border: Border.all(color: selected ? silk : Colors.white10, width: selected ? 1.6 : 1),
        ),
        child: Row(children: [
          // Numara + isim + oran (taşmasın diye tek satır, küçülerek sığar)
          Container(width: 24, height: 24, alignment: Alignment.center, decoration: BoxDecoration(shape: BoxShape.circle, color: silk, border: Border.all(color: Colors.white70)), child: Text('$id', style: const TextStyle(fontFamily: OkeyXFonts.number, fontSize: 12, color: Colors.white))),
          const SizedBox(width: 6),
          SizedBox(
            width: 104,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text('${horse['name']}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900)),
                Text('${horse['tag']} • ×${_decimal(horse['base_multiplier'])}', style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: Color(0xAAFFE3A0))),
              ]),
            ),
          ),
          Expanded(
            child: LayoutBuilder(builder: (_, box) {
              final x = (box.maxWidth - 34) * finish;
              return Stack(clipBehavior: Clip.none, alignment: Alignment.centerLeft, children: [
                // Çim pist + bitiş çizgisi
                Container(height: 22, decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), gradient: const LinearGradient(colors: [Color(0xFF1F5E3A), Color(0xFF2E7A4A), Color(0xFF1F5E3A)]))),
                Positioned(right: 4, top: 0, bottom: 0, child: Center(child: Container(width: 6, height: 22, decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.white, Colors.black, Colors.white, Colors.black, Colors.white, Colors.black], stops: [0, .17, .34, .5, .67, .84]))))),
                // Toz izi
                if (_running && finish > .06) Positioned(left: math.max(0, x - 26), child: Opacity(opacity: .45, child: Container(width: 30, height: 10, decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), gradient: const LinearGradient(colors: [Color(0x00D8C9A0), Color(0xAAD8C9A0)]))))),
                // At: sağa bakar, koşarken zıplar
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 90),
                  left: x,
                  child: AnimatedBuilder(
                    animation: _bob,
                    builder: (context, child) => Transform.translate(offset: Offset(0, _running ? -3.5 * math.sin(_bob.value * math.pi * 2).abs() : 0), child: child),
                    child: Transform(alignment: Alignment.center, transform: Matrix4.diagonal3Values(-1, 1, 1), child: Text('🏇', style: TextStyle(fontSize: selected ? 26 : 22))),
                  ),
                ),
              ]);
            }),
          ),
          const SizedBox(width: 7),
          SizedBox(width: 30, child: Text(rank >= 0 ? '#${rank + 1}' : '', textAlign: TextAlign.right, style: TextStyle(fontFamily: OkeyXFonts.number, fontSize: 13, color: rank == 0 ? OkeyXColors.gold : Colors.white54))),
        ]),
      ),
    );
  }
}

class CircusDialog extends StatefulWidget {
  final LobbyApiClient api;
  final Map<String, dynamic> config;
  final Map<String, dynamic> wallet;
  final Future<void> Function() onRefresh;
  final ValueChanged<String> onMessage;
  final VoidCallback? onOpenStore;
  final ValueChanged<Map<String,dynamic>>? onWalletChanged;
  final bool soundEnabled;
  final bool vibrationEnabled;

  const CircusDialog({super.key, required this.api, required this.config, required this.wallet, required this.onRefresh, required this.onMessage, this.onOpenStore, this.onWalletChanged, this.soundEnabled = true, this.vibrationEnabled = true});
  @override
  State<CircusDialog> createState() => _CircusDialogState();
}

class _CircusDialogState extends State<CircusDialog> {
  late List<int> _bets;
  late int _bet;
  late Map<String, dynamic> _wallet;
  Timer? _timer;
  int _active = 0;
  int _target = -1;
  int _count = 12;
  int _speed = 185;
  String? _challengeId;
  bool _running = false;
  bool _busy = false;
  String _result = 'Altın ışığı mor hedefte durdur.';

  @override
  void initState() {
    super.initState();
    _bets = _list(widget.config['bet_options']).map(_int).toList();
    if (_bets.isEmpty) _bets = [500, 1000, 2500, 5000, 10000, 25000, 50000, 100000, 250000];
    _bet = _bets.contains(1000) ? 1000 : (_bets.contains(5000) ? 5000 : _bets.first);
    _wallet = _salonWallet(widget.wallet);
  }

  @override
  void dispose() { _timer?.cancel(); super.dispose(); }

  Future<void> _start() async {
    if (_busy || _running) return;
    if (_int(_wallet['coins']) < _bet) {
      await _offerCoins(context, needed: _bet, current: _int(_wallet['coins']), onOpenStore: widget.onOpenStore, closeParent: true);
      return;
    }
    setState(() => _busy = true);
    final out = await widget.api.playSideGame('circus', wager: _bet, action: 'start');
    if (!mounted) return;
    if (out['ok'] != true) { setState(() { _busy = false; _result = _errorText('${out['code']}'); }); return; }
    _target = _int(out['target_index']);
    _count = _int(out['lamp_count']);
    _speed = _int(out['speed_ms']);
    _challengeId = '${out['challenge_id']}';
    _wallet = _salonWallet(_map(out['wallet']));
    final started = DateTime.now().millisecondsSinceEpoch;
    setState(() { _busy = false; _running = true; _result = 'IŞIK AKIYOR • doğru anda DURDUR!'; });
    _timer = Timer.periodic(const Duration(milliseconds: 30), (_) {
      if (mounted && _running) setState(() => _active = ((DateTime.now().millisecondsSinceEpoch - started) ~/ math.max(1, _speed)) % _count);
    });
  }

  Future<void> _stop() async {
    if (!_running || _busy) return;
    _timer?.cancel();
    setState(() { _running = false; _busy = true; });
    final out = await widget.api.playSideGame('circus', action: 'finish', challengeId: _challengeId);
    if (!mounted) return;
    if (out['ok'] != true) { setState(() { _busy = false; _result = _errorText('${out['code']}'); }); return; }
    _active = _int(out['stop_index']);
    _target = _int(out['target_index']);
    _wallet = _salonWallet(_map(out['wallet']));
    final grade = '${out['grade']}';
    setState(() {
      _busy = false;
      _challengeId = null;
      _result = grade == 'perfect' ? 'TAM İSABET!  +${_compact(_int(out['payout_coins']))} ALTIN' : grade == 'near' ? 'ÇOK YAKIN!  +${_compact(_int(out['payout_coins']))} ALTIN' : 'Hedefi kaçırdın.';
    });
    if (grade != 'miss') unawaited(GameAudio.sfx('reward', enabled: widget.soundEnabled, volume: .65));
    widget.onWalletChanged?.call(_realWallet(_wallet));
    unawaited(widget.onRefresh());
  }

  @override
  Widget build(BuildContext context) {
    return _premiumDialog(
      context,
      title: 'SİRK IŞIKLARI',
      subtitle: 'OKEYX’E ÖZGÜ REFLEKS / ZAMANLAMA OYUNU',
      icon: Icons.flare_rounded,
      accent: const Color(0xFFD795DC),
      child: Column(children: [
        Row(children: [
          Expanded(child: _metricCard('BAKİYE', '${_compact(_int(_wallet['coins']))} ALTIN', Icons.monetization_on_rounded, OkeyXColors.gold)),
          const SizedBox(width: 7),
          Expanded(child: _metricCard('BAHİS', _compact(_bet), Icons.flare_rounded, const Color(0xFFD795DC))),
          const SizedBox(width: 7),
          Expanded(child: _metricCard('HEDEF', _target < 0 ? 'GİZLİ' : '${_target + 1}', Icons.adjust_rounded, const Color(0xFF8BE4D1))),
        ]),
        const SizedBox(height: 8),
        Expanded(
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(22), gradient: const RadialGradient(colors: [Color(0xFF2B1C54), Color(0xFF191031), Color(0xFF0F0A1D)]), border: Border.all(color: const Color(0x44D795DC))),
            child: Column(children: [
              const Text('ALTIN IŞIĞI YAKALA', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 1)),
              const Spacer(),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [for (var i = 0; i < _count; i++) AnimatedContainer(duration: const Duration(milliseconds: 65), width: 39, height: 39, decoration: BoxDecoration(shape: BoxShape.circle, color: i == _active ? OkeyXColors.gold : const Color(0xCC191031), border: Border.all(color: i == _target ? const Color(0xFFD795DC) : Colors.white12, width: i == _target ? 2.2 : 1), boxShadow: i == _active ? const [BoxShadow(color: Color(0x99F4C542), blurRadius: 15)] : const []), child: Center(child: Text('${i + 1}', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, color: i == _active ? const Color(0xFF180F30) : Colors.white70))))],
              ),
              const Spacer(),
              Text(_result, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900)),
            ]),
          ),
        ),
        const SizedBox(height: 7),
        Row(children: [
          Expanded(child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: [for (final value in _bets) Padding(padding: const EdgeInsets.only(right: 5), child: ChoiceChip(label: Text(_compact(value), style: const TextStyle(fontSize: 10.5)), selected: _bet == value, onSelected: _running || _busy ? null : (_) => setState(() => _bet = value)))]))),
          const SizedBox(width: 8),
          SizedBox(width: 155, height: 42, child: FilledButton.icon(onPressed: _busy ? null : (_running ? _stop : _start), icon: Icon(_running ? Icons.stop_circle_rounded : Icons.play_arrow_rounded), label: Text(_running ? 'DURDUR!' : 'BAŞLAT', style: const TextStyle(fontWeight: FontWeight.w900)))),
        ]),
      ]),
    );
  }
}


class DropDialog extends StatefulWidget {
  final LobbyApiClient api;
  final Map<String, dynamic> config;
  final Map<String, dynamic> wallet;
  final Future<void> Function() onRefresh;
  final VoidCallback? onOpenStore;
  final ValueChanged<Map<String,dynamic>>? onWalletChanged;
  final bool soundEnabled;
  final bool vibrationEnabled;
  const DropDialog({super.key, required this.api, required this.config, required this.wallet, required this.onRefresh, this.onOpenStore, this.onWalletChanged, this.soundEnabled = true, this.vibrationEnabled = true});
  @override State<DropDialog> createState() => _DropDialogState();
}

class _DropDialogState extends State<DropDialog> {
  late List<int> _bets;
  late int _bet;
  late Map<String,dynamic> _wallet;
  int _landing=-1;
  int _dropRound=0;
  bool _animatingDrop=false;
  bool _busy=false;
  String _result='Taşı bırak. Kenardaki x50 hazneleri nadir ama büyük vurur.';
  @override void initState(){super.initState();_bets=_list(widget.config['bet_options']).map(_int).toList();if(_bets.isEmpty)_bets=[500,1000,2500,5000,10000,25000,50000,100000,250000];_bet=_bets.contains(5000)?5000:_bets.first;_wallet=_salonWallet(widget.wallet);}
  Future<void> _play() async {
    if(_busy)return;
    if(_int(_wallet['coins'])<_bet){await _offerCoins(context,needed:_bet,current:_int(_wallet['coins']),onOpenStore:widget.onOpenStore,closeParent:true);return;}
    setState((){_busy=true;_animatingDrop=false;_landing=-1;_result='Sonuç hazırlanıyor…';});
    unawaited(GameAudio.sfx('tile_drop',enabled:widget.soundEnabled,volume:.76));
    try{
      final out=await widget.api.playSideGame('drop',wager:_bet);
      if(!mounted)return;
      if(out['ok']!=true){setState((){_busy=false;_result=_errorText('${out['code']}');});return;}
      final landing=_int(out['landing_index']).clamp(0,10).toInt();
      final mult=(out['multiplier'] as num?)?.toDouble()??0;
      final payout=_int(out['payout_coins']);
      setState((){_landing=landing;_dropRound++;_animatingDrop=true;_result='Okey taşı pimlerden sekiyor…';});
      for (final delay in <int>[160, 360, 610, 900, 1140]) {
        Future<void>.delayed(Duration(milliseconds: delay), () => unawaited(GameAudio.sfx('drop_bounce', enabled: widget.soundEnabled, volume: .60)));
      }
      await Future<void>.delayed(const Duration(milliseconds:1350));
      if(!mounted)return;
      setState((){_busy=false;_animatingDrop=false;_wallet=_salonWallet(_map(out['wallet']));_result=mult>=2?'×${_decimal(mult)}!  +${_compact(payout)} ALTIN':mult>=1?'Bahsin geri geldi • ×${_decimal(mult)}':mult>0?'${_compact(payout)} altın geri döndü.':'Bu taş boş hazneye düştü.';});
      if(mult>=2){if(widget.vibrationEnabled)HapticFeedback.mediumImpact();unawaited(GameAudio.sfx('coin_count',enabled:widget.soundEnabled,volume:.78));Future<void>.delayed(const Duration(milliseconds:100),()=>unawaited(GameAudio.sfx('reward',enabled:widget.soundEnabled,volume:.78)));}
      widget.onWalletChanged?.call(_realWallet(_wallet));
    unawaited(widget.onRefresh());
    }catch(_){if(mounted)setState((){_busy=false;_animatingDrop=false;_result='Bağlantı yenileniyor…';});}
  }
  @override
  Widget build(BuildContext context) => _premiumDialog(
        context,
        title: 'OKEY DROP',
        subtitle: 'PİMLERDEN SEK • ÖDÜL HAZNESİNE DÜŞ',
        icon: Icons.south_rounded,
        accent: const Color(0xFF5DD7FF),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(child: _metricCard('BAKİYE', '${_compact(_int(_wallet['coins']))} ALTIN', Icons.monetization_on_rounded, OkeyXColors.gold)),
                const SizedBox(width: 7),
                Expanded(child: _metricCard('BAHİS', _compact(_bet), Icons.south_rounded, const Color(0xFF5DD7FF))),
                const SizedBox(width: 7),
                Expanded(child: _metricCard('TAVAN', '×50', Icons.trending_up_rounded, const Color(0xFFFFC44C))),
              ],
            ),
            const SizedBox(height: 8),
            Expanded(
              child: Container(
                width: double.infinity,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(22),
                  gradient: const LinearGradient(colors: [Color(0xFF211640), Color(0xFF160E2D), Color(0xFF0F0A1D)]),
                  border: Border.all(color: const Color(0x335DD7FF)),
                ),
                child: _animatingDrop
                    ? TweenAnimationBuilder<double>(
                        key: ValueKey(_dropRound),
                        tween: Tween(begin: 0, end: 1),
                        duration: const Duration(milliseconds: 1280),
                        curve: Curves.easeInOutCubic,
                        builder: (_, progress, __) => CustomPaint(painter: _DropBoardPainter(active: _landing, progress: progress)),
                      )
                    : CustomPaint(painter: _DropBoardPainter(active: _busy ? -1 : _landing, progress: _busy ? .02 : 1)),
              ),
            ),
            const SizedBox(height: 6),
            Text(_result, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900)),
            const SizedBox(height: 7),
            Row(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final v in _bets)
                          Padding(
                            padding: const EdgeInsets.only(right: 5),
                            child: ChoiceChip(
                              label: Text(_compact(v), style: const TextStyle(fontSize: 10.5)),
                              selected: _bet == v,
                              onSelected: _busy ? null : (_) => setState(() => _bet = v),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 160,
                  height: 42,
                  child: FilledButton.icon(
                    onPressed: _busy ? null : _play,
                    icon: const Icon(Icons.south_rounded),
                    label: Text(_busy ? 'DÜŞÜYOR…' : 'TAŞI BIRAK', style: const TextStyle(fontWeight: FontWeight.w900)),
                  ),
                ),
              ],
            ),
          ],
        ),
      );

}

class TowerDialog extends StatefulWidget {
  final LobbyApiClient api; final Map<String,dynamic> config; final Map<String,dynamic> wallet; final Future<void> Function() onRefresh; final VoidCallback? onOpenStore;
  final ValueChanged<Map<String,dynamic>>? onWalletChanged; final bool soundEnabled; final bool vibrationEnabled;
  const TowerDialog({super.key,required this.api,required this.config,required this.wallet,required this.onRefresh,this.onOpenStore,this.onWalletChanged,this.soundEnabled=true,this.vibrationEnabled=true});
  @override State<TowerDialog> createState()=>_TowerDialogState();
}
class _TowerDialogState extends State<TowerDialog>{
  late List<int> _bets;late int _bet;late Map<String,dynamic> _wallet;String? _cid;int _floor=0;bool _busy=false;bool _finished=false;String _result='Bahsi koy, kuleye gir. Güvendeyken istediğin an çekilebilirsin.';
  List<double> get _mults=>_list(widget.config['multipliers']).map((x)=>(x as num?)?.toDouble()??0).where((x)=>x>0).toList();
  @override void initState(){super.initState();_bets=_list(widget.config['bet_options']).map(_int).toList();if(_bets.isEmpty)_bets=[1000,2500,5000,10000,25000,50000,100000,250000];_bet=_bets.contains(5000)?5000:_bets.first;_wallet=_salonWallet(widget.wallet);}
  Future<void> _start()async{if(_busy)return;if(_int(_wallet['coins'])<_bet){await _offerCoins(context,needed:_bet,current:_int(_wallet['coins']),onOpenStore:widget.onOpenStore,closeParent:true);return;}setState((){_busy=true;_finished=false;_floor=0;_result='Kasa kapıları hazırlanıyor…';});final out=await widget.api.playSideGame('tower',wager:_bet);if(!mounted)return;if(out['ok']!=true){setState((){_busy=false;_result=_errorText('${out['code']}');});return;}setState((){_busy=false;_cid='${out['challenge_id']}';_wallet=_salonWallet(_map(out['wallet']));_result='1. kat • üç kapıdan birini seç.';});}
  Future<void> _choose(int door)async{if(_busy||_cid==null)return;setState(()=>_busy=true);unawaited(GameAudio.sfx('ui_tap',enabled:widget.soundEnabled,volume:.6));final out=await widget.api.playSideGame('tower',action:'choose',challengeId:_cid,choice:door);if(!mounted)return;if(out['ok']!=true){setState((){_busy=false;_result=_errorText('${out['code']}');});return;}final safe=out['safe']==true;final finished=out['finished']==true;setState((){_busy=false;_wallet=_salonWallet(_map(out['wallet']));_floor=_int(out['floor']);_finished=finished;if(!safe){_cid=null;_result='TUZAK! Bu turdaki bahis gitti.';}else if(finished){_cid=null;_result='KULE TAMAMLANDI! +${_compact(_int(out['payout_coins']))} ALTIN';}else{_result='GÜVENLİ! ${_floor+1}. kata çıktın. Devam mı, çekil mi?';}});widget.onWalletChanged?.call(_realWallet(_wallet));unawaited(GameAudio.sfx(safe?'tower_safe':'tower_fail',enabled:widget.soundEnabled,volume: safe ? .82 : .88));if(safe&&finished){Future<void>.delayed(const Duration(milliseconds:120),()=>unawaited(GameAudio.sfx('coin_count',enabled:widget.soundEnabled,volume:.86)));}await widget.onRefresh();}
  Future<void> _cashout()async{if(_busy||_cid==null||_floor<=0)return;setState(()=>_busy=true);final out=await widget.api.playSideGame('tower',action:'cashout',challengeId:_cid);if(!mounted)return;setState((){_busy=false;_cid=null;_finished=true;_wallet=_salonWallet(_map(out['wallet']));_result='KAZANCI ALDIN • +${_compact(_int(out['payout_coins']))} ALTIN';});widget.onWalletChanged?.call(_realWallet(_wallet));unawaited(GameAudio.sfx('coin_count',enabled:widget.soundEnabled,volume:.86));Future<void>.delayed(const Duration(milliseconds:100),()=>unawaited(GameAudio.sfx('reward',enabled:widget.soundEnabled,volume:.76)));await widget.onRefresh();}
  @override
  Widget build(BuildContext context) {
    final mults = _mults.isEmpty ? <double>[1.35, 1.9, 2.8, 4.4, 7.5, 13.0] : _mults;
    return _premiumDialog(
      context,
      title: 'KASA KULESİ',
      subtitle: 'KAPI SEÇ • KAT ÇIK • İSTEDİĞİN AN ÇEKİL',
      icon: Icons.account_balance_rounded,
      accent: const Color(0xFFEAC45B),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(child: _metricCard('BAKİYE', '${_compact(_int(_wallet['coins']))} ALTIN', Icons.monetization_on_rounded, OkeyXColors.gold)),
              const SizedBox(width: 7),
              Expanded(child: _metricCard('BAHİS', _compact(_bet), Icons.lock_rounded, const Color(0xFFEAC45B))),
              const SizedBox(width: 7),
              Expanded(child: _metricCard('KAT', '${math.min(_floor + 1, 6)} / 6', Icons.stairs_rounded, const Color(0xFF6BE1BE))),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: Row(
              children: [
                Expanded(
                  flex: 5,
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(22),
                      gradient: const LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [Color(0xFF191031), Color(0xFF2C1D57), Color(0xFF160E2B)]),
                      border: Border.all(color: const Color(0x44EAC45B)),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        for (var i = mults.length - 1; i >= 0; i--)
                          Expanded(
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 180),
                              margin: const EdgeInsets.only(bottom: 4),
                              decoration: BoxDecoration(
                                color: i < _floor ? const Color(0x333ED09B) : i == _floor ? const Color(0x33EAC45B) : Colors.black12,
                                borderRadius: BorderRadius.circular(9),
                                border: Border.all(color: i == _floor ? const Color(0x88EAC45B) : Colors.white10),
                              ),
                              child: Row(
                                children: [
                                  const SizedBox(width: 8),
                                  Icon(i < _floor ? Icons.lock_open_rounded : Icons.lock_rounded, size: 14, color: i < _floor ? OkeyXColors.mint : OkeyXColors.gold),
                                  const SizedBox(width: 7),
                                  Text('${i + 1}. KAT', style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w900)),
                                  const Spacer(),
                                  Text('×${_decimal(mults[i])}', style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, color: OkeyXColors.gold)),
                                  const SizedBox(width: 8),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 4,
                  child: Column(
                    children: [
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(color: const Color(0xB8120C23), borderRadius: BorderRadius.circular(20), border: Border.all(color: Colors.white10)),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(_result, textAlign: TextAlign.center, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900)),
                              const SizedBox(height: 12),
                              if (_cid != null && !_finished)
                                Row(
                                  children: [
                                    for (var d = 0; d < 3; d++)
                                      Expanded(
                                        child: Padding(
                                          padding: EdgeInsets.only(right: d < 2 ? 5 : 0),
                                          child: FilledButton(
                                            onPressed: _busy ? null : () => _choose(d),
                                            style: FilledButton.styleFrom(backgroundColor: const Color(0xFF76531F), padding: const EdgeInsets.symmetric(vertical: 14)),
                                            child: Text('${d + 1}', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w900)),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              if (_cid != null && _floor > 0 && !_finished) ...[
                                const SizedBox(height: 7),
                                SizedBox(width: double.infinity, child: OutlinedButton.icon(onPressed: _busy ? null : _cashout, icon: const Icon(Icons.savings_rounded), label: const Text('KAZANCI AL'))),
                              ],
                              if (_cid == null) ...[
                                const SizedBox(height: 8),
                                SizedBox(width: double.infinity, child: FilledButton.icon(onPressed: _busy ? null : _start, icon: const Icon(Icons.play_arrow_rounded), label: const Text('KULEYE GİR'))),
                              ],
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 7),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            for (final v in _bets)
                              Padding(
                                padding: const EdgeInsets.only(right: 5),
                                child: ChoiceChip(
                                  label: Text(_compact(v), style: const TextStyle(fontSize: 10.5)),
                                  selected: _bet == v,
                                  onSelected: _cid != null || _busy ? null : (_) => setState(() => _bet = v),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

}

class _DropBoardPainter extends CustomPainter{
  final int active;
  final double progress;
  const _DropBoardPainter({required this.active,this.progress=1});
  @override void paint(Canvas canvas,Size size){
    final peg=Paint()..color=const Color(0xFF8CD7D2);
    final glow=Paint()..color=const Color(0x335DD7FF);
    const cols=11,rows=8;
    for(var r=0;r<rows;r++){
      final count=6+r;final gap=size.width/(count+1);
      for(var c=0;c<count;c++){
        final x=gap*(c+1)+(r.isOdd?gap*.15:0);final y=20+r*(size.height-72)/(rows-1);
        final o=Offset(x.clamp(8.0,size.width-8.0).toDouble(),y);
        canvas.drawCircle(o,4.8,glow);canvas.drawCircle(o,2.2,peg);
      }
    }
    const labels=['×50','×10','×5','×2','×0.5','×0','×0.5','×2','×5','×10','×50'];
    final w=size.width/cols;
    for(var i=0;i<cols;i++){
      final hit=progress>.93&&i==active;
      final rect=RRect.fromRectAndRadius(Rect.fromLTWH(i*w+2,size.height-38,w-4,31),const Radius.circular(6));
      canvas.drawRRect(rect,Paint()..color=hit?const Color(0xFFB87920):const Color(0xFF1E143B));
      final tp=TextPainter(text:TextSpan(text:labels[i],style:TextStyle(color:hit?Colors.white:const Color(0xFFB5D7D5),fontSize:9.5,fontWeight:FontWeight.w900)),textDirection:TextDirection.ltr)..layout();
      tp.paint(canvas,Offset(i*w+(w-tp.width)/2,size.height-28));
    }
    if(active>=0 && progress<1){
      final t=progress.clamp(0.0,1.0);
      final targetX=(active+.5)*w;
      final baseX=size.width*.5+(targetX-size.width*.5)*math.pow(t,1.35).toDouble();
      final wobble=math.sin(t*math.pi*9)*(1-t)*size.width*.065;
      final x=(baseX+wobble).clamp(9.0,size.width-9.0).toDouble();
      final y=10+(size.height-58)*t;
      canvas.drawCircle(Offset(x,y),9,Paint()..color=const Color(0x335DD7FF));
      canvas.drawCircle(Offset(x,y),6,Paint()..color=const Color(0xFFF4E7C7));
      canvas.drawCircle(Offset(x-1.5,y-1.5),2,Paint()..color=const Color(0xFF34158A));
    }
  }
  @override bool shouldRepaint(covariant _DropBoardPainter old)=>old.active!=active||old.progress!=progress;
}


Widget _gameTile(BuildContext context, {required String title, required String subtitle, required String description, required IconData icon, required Color accent, required String badge, required VoidCallback onTap}) {
  final kind = title.contains('ŞANSLI') || title.contains('REELS') ? 'slot' : title.contains('HİPODROM') ? 'horse' : title.contains('SİRK') ? 'circus' : title.contains('DROP') ? 'drop' : title.contains('KAZI') ? 'scratch' : title.contains('TAHMİN') ? 'guess' : 'tower';
  // Royal Night: görseli olan oyunlar kendi 3B görseliyle gösterilir.
  final art = switch (kind) { 'slot' => OkxAssets.sqSlot, 'scratch' => OkxAssets.sqScratch, 'guess' => OkxAssets.tileGuess, 'tower' => OkxAssets.chest, _ => null };
  return OkxPressable(
    onTap: onTap,
    pressedScale: .97,
    semanticLabel: title,
    child: Container(
      height: 142,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: okxGoldRim,
        boxShadow: [BoxShadow(color: accent.withValues(alpha: .18), blurRadius: 18, offset: const Offset(0, 8)), const BoxShadow(color: Color(0x66000000), blurRadius: 13, offset: Offset(0, 6))],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: DecoratedBox(
          decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF2E1468), Color(0xFF1A0A40), Color(0xFF0F0628)])),
          child: Stack(children: [
            if (art == null) Positioned.fill(child: CustomPaint(painter: _ChanceArtPainter(kind: kind, accent: accent))),
            if (art != null) Positioned(right: 6, top: 18, bottom: 40, width: 104, child: OkxArt(art, fit: BoxFit.contain, placeholder: const SizedBox.shrink())),
            Positioned(left: 12, top: 10, child: Container(width: 36, height: 36, decoration: BoxDecoration(color: const Color(0xD91C1236), borderRadius: BorderRadius.circular(11), border: Border.all(color: accent.withValues(alpha: .6))), child: Icon(icon, color: accent, size: 21))),
            Positioned(right: 10, top: 8, child: Container(padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3), decoration: BoxDecoration(gradient: purpleGradient, borderRadius: BorderRadius.circular(99), border: Border.all(color: const Color(0xFFFFD86B), width: 1.2)), child: Text(badge, style: const TextStyle(fontSize: 10.5, color: Colors.white, fontWeight: FontWeight.w900)))),
            Positioned(left: 12, right: 110, bottom: 11, child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: OkxText.display.copyWith(fontSize: 16)),
              const SizedBox(height: 1),
              Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10, color: accent, fontWeight: FontWeight.w900)),
              const SizedBox(height: 3),
              Text(description, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10.5, height: 1.22, color: Color(0xCCFFFFFF))),
            ])),
            Positioned(right: 10, bottom: 10, child: OkxButton(label: 'OYNA', icon: Icons.play_arrow_rounded, height: 30, fontSize: 11.5, padding: const EdgeInsets.symmetric(horizontal: 12), onTap: onTap)),
          ]),
        ),
      ),
    ),
  );
}

class _ChanceArtPainter extends CustomPainter {
  final String kind;
  final Color accent;
  const _ChanceArtPainter({required this.kind, required this.accent});
  @override
  void paint(Canvas canvas, Size size) {
    final fade = Paint()..color = accent.withValues(alpha: .055);
    canvas.drawCircle(Offset(size.width * .86, size.height * .42), size.height * .72, fade);
    final line = Paint()..color = accent.withValues(alpha: .22)..style = PaintingStyle.stroke..strokeWidth = 1.4;
    final fill = Paint()..color = accent.withValues(alpha: .12);
    final right = Rect.fromLTWH(size.width * .66, 34, size.width * .30, size.height - 66);
    if (kind == 'slot') {
      final w = right.width / 3.5;
      for (var i = 0; i < 3; i++) {
        final r = RRect.fromRectAndRadius(Rect.fromLTWH(right.left + i * (w + 5), right.top + 6, w, right.height - 12), const Radius.circular(7));
        canvas.drawRRect(r, fill); canvas.drawRRect(r, line);
        final tp = TextPainter(text: TextSpan(text: i == 0 ? '11' : (i == 1 ? '12' : '13'), style: TextStyle(color: accent.withValues(alpha: .70), fontSize: 18, fontWeight: FontWeight.w900)), textDirection: TextDirection.ltr)..layout();
        tp.paint(canvas, Offset(r.center.dx - tp.width / 2, r.center.dy - tp.height / 2));
      }
    } else if (kind == 'horse') {
      for (var i = 0; i < 3; i++) {
        final y = right.top + 13 + i * 20;
        canvas.drawLine(Offset(right.left, y + 7), Offset(right.right, y + 7), Paint()..color = Colors.white.withValues(alpha: .05)..strokeWidth = 1);
        canvas.drawCircle(Offset(right.left + 12 + i * 13, y), 5, fill);
        canvas.drawLine(Offset(right.left + 17 + i * 13, y), Offset(right.left + 38 + i * 10, y), line);
      }
      canvas.drawLine(Offset(right.right - 8, right.top), Offset(right.right - 8, right.bottom), Paint()..color = accent.withValues(alpha: .45)..strokeWidth = 2);
    } else if (kind == 'circus') {
      final c = right.center;
      for (var i = 0; i < 10; i++) {
        final a = (math.pi * 2 * i) / 10;
        canvas.drawCircle(Offset(c.dx + math.cos(a) * 31, c.dy + math.sin(a) * 31), 4.2, Paint()..color = accent.withValues(alpha: i == 2 ? .8 : .18));
      }
      canvas.drawCircle(c, 11, fill); canvas.drawCircle(c, 11, line);
    } else if (kind == 'scratch') {
      final r = RRect.fromRectAndRadius(Rect.fromLTWH(right.left, right.top + 4, right.width, right.height - 8), const Radius.circular(10));
      canvas.drawRRect(r, fill);
      canvas.drawRRect(r, line);
      for (var i = 0; i < 9; i++) {
        final cx = right.left + right.width * (.2 + (i % 3) * .3), cy = right.top + 4 + (right.height - 8) * (.2 + (i ~/ 3) * .3);
        canvas.drawCircle(Offset(cx, cy), 6, i == 4 || i == 0 || i == 8 ? (Paint()..color = accent.withValues(alpha: .7)) : fill);
      }
      canvas.drawLine(Offset(right.left + 6, right.bottom - 10), Offset(right.right - 6, right.top + 10), Paint()..color = Colors.white.withValues(alpha: .25)..strokeWidth = 6..strokeCap = StrokeCap.round);
    } else if (kind == 'guess') {
      final r = RRect.fromRectAndRadius(Rect.fromCenter(center: right.center, width: right.height * .62, height: right.height * .9), const Radius.circular(8));
      canvas.drawRRect(r, fill);
      canvas.drawRRect(r, line);
      final tp = TextPainter(text: TextSpan(text: '?', style: TextStyle(color: accent.withValues(alpha: .8), fontSize: 30, fontWeight: FontWeight.w900)), textDirection: TextDirection.ltr)..layout();
      tp.paint(canvas, Offset(r.center.dx - tp.width / 2, r.center.dy - tp.height / 2));
    } else if (kind == 'drop') {
      for (var r = 0; r < 5; r++) {
        for (var c = 0; c < 6 + r; c++) {
          final x = right.left + 6 + c * (right.width - 12) / (5 + r);
          final y = right.top + 5 + r * 13;
          if (x <= right.right) canvas.drawCircle(Offset(x, y), 2.3, Paint()..color = accent.withValues(alpha: .38));
        }
      }
    } else {
      for (var i = 0; i < 5; i++) {
        final rect = RRect.fromRectAndRadius(Rect.fromLTWH(right.left + i * 3, right.bottom - 14 - i * 13, right.width - i * 6, 10), const Radius.circular(3));
        canvas.drawRRect(rect, i == 4 ? (Paint()..color = accent.withValues(alpha: .35)) : fill);
        canvas.drawRRect(rect, line);
      }
    }
  }
  @override bool shouldRepaint(covariant _ChanceArtPainter old) => old.kind != kind || old.accent != accent;
}

Widget _premiumDialog(BuildContext context, {required String title, required String subtitle, required IconData icon, required Color accent, required Widget child}) {
  return Dialog(
    backgroundColor: Colors.transparent,
    insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: 1040,
        maxHeight: (MediaQuery.sizeOf(context).height - 16).clamp(320.0, 620.0).toDouble(),
      ),
      child: Container(
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(OkxRadius.xl), gradient: okxGoldRim, boxShadow: OkxShadows.card),
        padding: const EdgeInsets.all(2.5),
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 9, 10, 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(OkxRadius.xl - 2.5),
            gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF311973), Color(0xFF1D0D4B), Color(0xFF1A0E3E)]),
          ),
          child: Column(children: [
            Row(children: [
              Container(width: 40, height: 40, decoration: BoxDecoration(color: accent.withValues(alpha: .16), borderRadius: BorderRadius.circular(12), border: Border.all(color: accent.withValues(alpha: .5))), child: Icon(icon, color: accent, size: 22)),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: OkxText.display.copyWith(fontSize: 19)),
                  Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10.5, color: accent, fontWeight: FontWeight.w800, letterSpacing: .4)),
                ]),
              ),
              const SizedBox(width: 6),
              const Flexible(child: Text('OYUN İÇİ ALTIN • NAKİT YOK', maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.right, style: TextStyle(fontSize: 10.5, color: Colors.white38, fontWeight: FontWeight.w800))),
              const SizedBox(width: 6),
              OkxRoundIconButton(icon: OkxIcon.close, size: 36, onTap: () => Navigator.pop(context), tooltip: 'Kapat'),
            ]),
            const SizedBox(height: 6),
            Expanded(child: child),
          ]),
        ),
      ),
    ),
  );
}

Widget _metricCard(String label, String value, IconData icon, Color accent) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
      decoration: BoxDecoration(color: accent.withValues(alpha: .055), borderRadius: BorderRadius.circular(12), border: Border.all(color: accent.withValues(alpha: .16))),
      child: Row(children: [Icon(icon, size: 15, color: accent), const SizedBox(width: 6), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(label, style: const TextStyle(fontSize: 10.5, color: Colors.white54, fontWeight: FontWeight.w800)), Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900))]))]),
    );

Widget _walletPill(IconData icon, String value, Color color) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
      decoration: BoxDecoration(color: color.withValues(alpha: .08), borderRadius: BorderRadius.circular(12), border: Border.all(color: color.withValues(alpha: .15))),
      child: Row(children: [Icon(icon, size: 14, color: color), const SizedBox(width: 4), Text(value, style: TextStyle(fontSize: 10.5, color: color, fontWeight: FontWeight.w900))]),
    );

Widget _voucherBar(Map<String, dynamic> vouchers) {
  final rows = vouchers.entries.where((e) => _int(e.value) > 0).toList()..sort((a, b) => _int(a.key).compareTo(_int(b.key)));
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
    decoration: BoxDecoration(color: const Color(0xFF1C1237), borderRadius: BorderRadius.circular(13), border: Border.all(color: OkeyXColors.gold.withValues(alpha: .20))),
    child: Row(children: [
      const Icon(Icons.local_activity_rounded, color: OkeyXColors.gold, size: 15),
      const SizedBox(width: 6),
      const Text('OYUN BİLETLERİ', style: TextStyle(fontSize: 9.5, color: OkeyXColors.gold, fontWeight: FontWeight.w900)),
      const SizedBox(width: 9),
      Expanded(child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: [for (final e in rows) Container(margin: const EdgeInsets.only(right: 5), padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4), decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(8)), child: Text('${_compact(_int(e.key))} ×${_int(e.value)}', style: const TextStyle(fontSize: 10.2, fontWeight: FontWeight.w900)))]))),
    ]),
  );
}

Widget _slotSymbol(String id, bool win, bool spinning) {
  String value='?'; String tag=''; Color color=Colors.white54;
  switch(id){
    case 'cherry': value='7'; color=const Color(0xFFD32929); break;
    case 'bar': value='10'; color=const Color(0xFF121212); break;
    case 'seven': value='13'; color=const Color(0xFFC99414); break;
    case 'star': value='5'; tag='★'; color=const Color(0xFF236FCE); break;
    case 'crown': value='11'; tag='♛'; color=const Color(0xFFD32929); break;
    case 'okey': value='O'; tag='OKEY'; color=const Color(0xFF188A5B); break;
    case 'diamond': value='12'; tag='✦'; color=const Color(0xFF236FCE); break;
  }
  final child=Container(width:38,height:47,alignment:Alignment.center,decoration:BoxDecoration(gradient:const LinearGradient(colors:[Color(0xFFFFFFFF),Color(0xFFFFFAF0),Color(0xFFE6D9C8)]),borderRadius:BorderRadius.circular(8),border:Border.all(color:win?OkeyXColors.gold:const Color(0xFFA6A3C7),width:win?2:1),boxShadow:win?const[BoxShadow(color:Color(0x99F4C542),blurRadius:13)]:const[BoxShadow(color:Color(0x55000000),blurRadius:3,offset:Offset(0,2))]),child:Column(mainAxisSize:MainAxisSize.min,children:[Text(value,style:TextStyle(fontSize:value=='O'?18:20,fontWeight:FontWeight.w900,color:color,height:.9)),if(tag.isNotEmpty)Text(tag,style:TextStyle(fontSize:9.0,fontWeight:FontWeight.w900,color:color,height:1))]));
  return AnimatedScale(scale: spinning ? .90 : 1,duration:const Duration(milliseconds:80),child:child);
}

class _PaylinePainter extends CustomPainter {
  final Set<int> selectedLines;
  final Set<int> winningLines;
  const _PaylinePainter({required this.selectedLines, required this.winningLines});
  static const lines = <List<int>>[
    [0, 0, 0, 0, 0], [1, 1, 1, 1, 1], [2, 2, 2, 2, 2], [0, 1, 2, 1, 0], [2, 1, 0, 1, 2], [0, 0, 1, 2, 2], [2, 2, 1, 0, 0], [1, 0, 1, 2, 1], [1, 2, 1, 0, 1],
  ];
  @override
  void paint(Canvas canvas, Size size) {
    if (selectedLines.isEmpty && winningLines.isEmpty) return;
    final w = size.width / 5;
    final h = size.height / 3;
    final all = <int>{...selectedLines, ...winningLines};
    for (final n in all) {
      if (n < 1 || n > lines.length) continue;
      final path = Path();
      final rows = lines[n - 1];
      for (var col = 0; col < 5; col++) {
        final point = Offset(w * col + w / 2, h * rows[col] + h / 2);
        if (col == 0) {
          path.moveTo(point.dx, point.dy);
        } else {
          path.lineTo(point.dx, point.dy);
        }
      }
      final win = winningLines.contains(n);
      canvas.drawPath(path, Paint()..color = (win ? OkeyXColors.gold : OkeyXColors.mint).withValues(alpha: win ? .92 : .20)..strokeWidth = win ? 2.4 : .8..style = PaintingStyle.stroke);
    }
  }
  @override
  bool shouldRepaint(covariant _PaylinePainter oldDelegate) => true;
}

Future<void> _offerCoins(BuildContext context, {required int needed, required int current, VoidCallback? onOpenStore, bool closeParent = false}) async {
  final missing = math.max(0, needed - current);
  final go = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => OkxAlert(
      backgroundColor: const Color(0xFF130D26),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: BorderSide(color: OkeyXColors.gold.withValues(alpha: .30))),
      title: const Row(children: [Icon(Icons.monetization_on_rounded, color: OkeyXColors.gold), SizedBox(width: 7), Text('ALTININ YETMİYOR')]),
      content: Text('Bu oyun için ${_compact(needed)} altın gerekiyor. Bakiyen ${_compact(current)} • ${_compact(missing)} eksik. Günlük fırsatlardan uygun paketi seçebilirsin.', style: const TextStyle(fontSize: 10.5, color: Colors.white70)),
      actions: [TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('VAZGEÇ')), FilledButton.icon(onPressed: () => Navigator.pop(dialogContext, true), icon: const Icon(Icons.storefront_rounded), label: const Text('PAKETLERE BAK'))],
    ),
  );
  if (go == true && onOpenStore != null) {
    if (closeParent && context.mounted) {
      Navigator.of(context).pop();
    }
    onOpenStore();
  }
}

String _errorText(String code) => switch (code) {
      'invalid_wager' => 'Bu çizgi bahsi kullanılamıyor.',
      'invalid_paylines' => 'En az bir taş deseni seç.',
      'invalid_total_wager' => 'Toplam bahis sınırı aşıldı.',
      'insufficient_coins' => 'Yeterli altının yok.',
      'account_banned' => 'Hesabın yönetim tarafından askıya alındı.',
      'slot_voucher_unavailable' => 'Bu tutarda oyun biletin yok.',
      'circus_challenge_expired' => 'Turun süresi doldu.',
      'guess_pick_invalid' || 'guess_mode_invalid' => 'Geçersiz tahmin.',
      'network' => 'Bağlantı kurulamadı, tekrar dene.',
      'account_session_replaced' => 'Oturum yenilenmeli: uygulamayı kapatıp aç.',
      _ => 'Oyun şu anda tamamlanamadı.',
    };

String _horseName(int id) => switch (id) {1 => 'Şimşek', 2 => 'Rüzgâr', 3 => 'Kuzgun', 4 => 'Yıldırım', _ => 'Rakip'};
String _decimal(dynamic value) { final n = value is num ? value.toDouble() : double.tryParse('$value') ?? 0; return n.toStringAsFixed(n % 1 == 0 ? 0 : 2); }
String _compact(int value) => okxShort(value);
int _int(dynamic value) => value is num ? value.toInt() : int.tryParse('$value') ?? 0;
/// Şans Salonu yalnız KAZANILMIŞ bakiyeyle oynanır. Diyaloglar 'coins' alanını
/// salon bakiyesi olarak görür; gerçek (satın alınmış olabilen) altın 'real_coins'te saklanır.
Map<String, dynamic> _salonWallet(Map<String, dynamic> w) {
  final m = Map<String, dynamic>.from(w);
  if (m.containsKey('real_coins')) return m;
  m['real_coins'] = m['coins'];
  if (m['salon_chips'] != null) m['coins'] = m['salon_chips'];
  return m;
}

Map<String, dynamic> _realWallet(Map<String, dynamic> w) {
  final m = Map<String, dynamic>.from(w);
  if (m.containsKey('real_coins')) m['coins'] = m['real_coins'];
  return m;
}

Map<String, dynamic> _map(dynamic value) => value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};
List<dynamic> _list(dynamic value) => value is List ? value : const <dynamic>[];

// ───────────────────────── KAZI KAZAN ─────────────────────────
/// Kart sunucuda belirlenir; oyuncu parmağıyla kazır. 3 aynı simge = o simgenin çarpanı.
class ScratchDialog extends StatefulWidget {
  final LobbyApiClient api;
  final Map<String, dynamic> config;
  final Map<String, dynamic> wallet;
  final Future<void> Function() onRefresh;
  final VoidCallback? onOpenStore;
  final ValueChanged<Map<String, dynamic>>? onWalletChanged;
  final bool soundEnabled;
  const ScratchDialog({super.key, required this.api, required this.config, required this.wallet, required this.onRefresh, this.onOpenStore, this.onWalletChanged, this.soundEnabled = true});
  @override
  State<ScratchDialog> createState() => _ScratchDialogState();
}

class _ScratchDialogState extends State<ScratchDialog> with SingleTickerProviderStateMixin {
  late List<int> _bets;
  late int _bet;
  late Map<String, dynamic> _wallet;
  Map<String, dynamic>? _card;
  final List<Offset> _scratch = [];
  bool _revealed = false;
  bool _busy = false;
  int _lastSfx = 0;
  String _result = 'Kartını al, parmağınla kazı. Üç aynı simge kazandırır.';
  final List<(String, int)> _history = [];
  late final AnimationController _win = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));

  @override
  void initState() {
    super.initState(); _win; // kapanırken ilk kez kurulmasın
    _bets = _list(widget.config['bet_options']).map(_int).toList();
    if (_bets.isEmpty) _bets = [500, 1000, 2500, 5000, 10000, 25000, 50000];
    _bet = _bets.contains(1000) ? 1000 : _bets.first;
    _wallet = _salonWallet(widget.wallet);
  }

  @override
  void dispose() {
    _win.dispose();
    super.dispose();
  }

  Future<void> _buy() async {
    if (_busy) return;
    if (_int(_wallet['coins']) < _bet) {
      await _offerCoins(context, needed: _bet, current: _int(_wallet['coins']), onOpenStore: widget.onOpenStore, closeParent: true);
      return;
    }
    setState(() {
      _busy = true;
      _card = null;
      _scratch.clear();
      _revealed = false;
      _result = 'Kart hazırlanıyor…';
    });
    final out = await widget.api.playSideGame('scratch', wager: _bet);
    if (!mounted) return;
    if (out['ok'] != true) {
      setState(() {
        _busy = false;
        _result = _errorText('${out['code']}');
      });
      return;
    }
    unawaited(GameAudio.sfx('ui_tap', enabled: widget.soundEnabled, volume: .7));
    setState(() {
      _busy = false;
      _card = out;
      _wallet = _salonWallet(_map(out['wallet']));
      _result = 'Kazı! Parmağını kartın üstünde gezdir.';
    });
    widget.onWalletChanged?.call(_realWallet(_wallet));
  }

  void _onScratch(Offset p, Size size) {
    if (_card == null || _revealed) return;
    setState(() => _scratch.add(p));
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastSfx > 140) {
      _lastSfx = now;
      unawaited(GameAudio.sfx('scratch_rub', enabled: widget.soundEnabled, volume: .45));
    }
    // Yaklaşık kazınan alan: 3x3 ızgarada kaç hücreye dokunuldu.
    final cells = <int>{};
    for (final q in _scratch) {
      final cx = (q.dx / size.width * 3).floor().clamp(0, 2);
      final cy = (q.dy / size.height * 3).floor().clamp(0, 2);
      cells.add(cy * 3 + cx);
    }
    if (cells.length >= 9 && _scratch.length > 40) _reveal();
  }

  void _reveal() {
    if (_card == null || _revealed) return;
    final c = _card!;
    final payout = _int(c['payout_coins']);
    setState(() {
      _revealed = true;
      _result = payout > 0 ? '${_symName('${c['win_symbol']}').toUpperCase()} ×${_decimal(c['multiplier'])}!  +${_compact(payout)} JETON' : 'Bu kart boş çıktı. Bir dahakine!';
      _history.insert(0, ('Kart ${_compact(_bet)}${payout > 0 ? ' • ${_symName('${c['win_symbol']}')}' : ''}', payout));
      if (_history.length > 30) _history.removeLast();
    });
    if (payout > 0) {
      unawaited(_win.forward(from: 0));
      unawaited(GameAudio.sfx('scratch_reveal', enabled: widget.soundEnabled, volume: .8));
      unawaited(GameAudio.sfx(payout >= _bet * 10 ? 'coin_shower' : 'coin_count', enabled: widget.soundEnabled, volume: .75));
    } else {
      unawaited(GameAudio.sfx('lose', enabled: widget.soundEnabled, volume: .5));
    }
    unawaited(widget.onRefresh());
  }

  @override
  Widget build(BuildContext context) {
    final cells = _list(_card?['cells']).map((e) => '$e').toList();
    final win = '${_card?['win_symbol'] ?? ''}';
    final card = LayoutBuilder(builder: (context, c) {
      final size = Size(c.maxWidth, c.maxHeight);
      return GestureDetector(
        onPanDown: (d) => _onScratch(d.localPosition, size),
        onPanUpdate: (d) => _onScratch(d.localPosition, size),
        child: Container(
          // Royal Night: altın çerçeveli mor bilet.
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), gradient: okxGoldRim, boxShadow: const [BoxShadow(color: Color(0xAA000000), blurRadius: 18, offset: Offset(0, 8)), BoxShadow(color: Color(0x44FFC845), blurRadius: 24)]),
          padding: const EdgeInsets.all(3),
          child: ClipRRect(
          borderRadius: BorderRadius.circular(15),
          child: Stack(children: [
            Positioned.fill(
              child: Container(
                decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF7A2FE0), Color(0xFF4A1690), Color(0xFF2A0A5C)])),
                padding: const EdgeInsets.all(8),
                child: Column(children: [
                  for (var row = 0; row < 3; row++)
                    Expanded(
                      child: Row(children: [
                        for (var col = 0; col < 3; col++)
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.all(4),
                              child: AnimatedBuilder(
                                animation: _win,
                                builder: (_, __) {
                                  final i = row * 3 + col;
                                  final hit = _revealed && i < cells.length && cells[i] == win && win.isNotEmpty;
                                  final k = hit ? 1 + .12 * math.sin(_win.value * math.pi * 4) * (1 - _win.value) : 1.0;
                                  return Transform.scale(
                                    scale: k,
                                    child: Container(
                                      decoration: BoxDecoration(
                                        color: hit ? const Color(0xFFFFE08A) : const Color(0xFFFFF4D6),
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(color: hit ? const Color(0xFFE2B24A) : const Color(0x33000000), width: hit ? 2.4 : 1),
                                        boxShadow: [if (hit) BoxShadow(color: const Color(0xFFFFD86A).withValues(alpha: .7), blurRadius: 14)],
                                      ),
                                      child: _scratchSymbol(i < cells.length ? cells[i] : ''),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ),
                      ]),
                    ),
                ]),
              ),
            ),
            if (!_revealed) Positioned.fill(child: CustomPaint(painter: _ScratchCoverPainter(List.of(_scratch), hasCard: _card != null))),
            if (_revealed && _int(_card?['payout_coins']) > 0)
              Positioned.fill(child: AnimatedBuilder(animation: _win, builder: (_, __) => _WinBurst(t: _win.value, amount: _int(_card?['payout_coins'])))),
          ]),
        ),
        ),
      );
    });
    final controls = Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      AnimatedSwitcher(
        duration: const Duration(milliseconds: 250),
        child: Text(_result, key: ValueKey(_result), textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13, color: _revealed && _int(_card?['payout_coins']) > 0 ? OkeyXColors.gold : Colors.white)),
      ),
      const SizedBox(height: 10),
      const Text('BAHİS', textAlign: TextAlign.center, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: Color(0xFFFFE08A), letterSpacing: 1)),
      const SizedBox(height: 6),
      Wrap(spacing: 6, runSpacing: 6, alignment: WrapAlignment.center, children: [
        for (final b in _bets)
          OkxChip(label: _compact(b), selected: b == _bet, onTap: _card != null && !_revealed ? null : () => setState(() => _bet = b)),
      ]),
      const SizedBox(height: 12),
      OkxButton(label: 'KART AL • ${_compact(_bet)}', icon: Icons.style_rounded, height: 48, fontSize: 14, expand: true, onTap: _busy || (_card != null && !_revealed) ? null : () => unawaited(_buy())),
      const SizedBox(height: 8),
      OkxButton.purple(label: 'HEPSİNİ AÇ', icon: Icons.auto_fix_high_rounded, height: 42, expand: true, onTap: _card != null && !_revealed ? _reveal : null),
      const SizedBox(height: 10),
      Text('Üç aynı simge: ${_list(widget.config['prizes']).map(_map).map((p) => '${_symName('${p['symbol']}')} ×${_decimal(p['multiplier'])}').join(' • ')}', textAlign: TextAlign.center, style: const TextStyle(fontSize: 11, color: OkeyXColors.muted, fontWeight: FontWeight.w700)),
    ]);
    return _SalonGameShell(
      title: 'Kazı Kazan',
      icon: Icons.style_rounded,
      art: OkxAssets.sqScratch,
      coins: _int(_wallet['coins']),
      game: card,
      controls: controls,
      history: _history,
      rules: [
        'Bahsini seç ve KART AL\'a dokun; kartın bedeli jeton bakiyenden düşer.',
        'Parmağınla kartın üstünü kazı ya da HEPSİNİ AÇ ile tek seferde aç.',
        'Dokuz kutudan üç aynı simge çıkarsa o simgenin çarpanı kadar kazanırsın.',
        'Sonuç kart alındığı anda sunucuda belirlenir; kazımak sonucu değiştirmez.',
      ],
    );
  }
}

String _symName(String s) => switch (s) { 'nazar' => 'Nazar', 'cay' => 'Çay', 'simit' => 'Simit', 'okey' => 'Okey', 'tac' => 'Taç', 'elmas' => 'Elmas', _ => s };

class _ScratchCoverPainter extends CustomPainter {
  _ScratchCoverPainter(this.points, {required this.hasCard});
  final List<Offset> points;
  final bool hasCard;
  @override
  void paint(Canvas canvas, Size s) {
    canvas.saveLayer(Offset.zero & s, Paint());
    canvas.drawRect(Offset.zero & s, Paint()..shader = const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFB8BEC6), Color(0xFF8A929C), Color(0xFFC9CED4)]).createShader(Offset.zero & s));
    final rnd = math.Random(2);
    for (var i = 0; i < 60; i++) {
      canvas.drawCircle(Offset(rnd.nextDouble() * s.width, rnd.nextDouble() * s.height), 1.5, Paint()..color = Colors.white.withValues(alpha: .35));
    }
    final tp = TextPainter(text: TextSpan(text: hasCard ? 'KAZI!' : 'KART AL', style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w900, color: Color(0x885D5969), letterSpacing: 4)), textDirection: TextDirection.ltr)..layout();
    tp.paint(canvas, Offset((s.width - tp.width) / 2, (s.height - tp.height) / 2));
    final eraser = Paint()
      ..blendMode = BlendMode.clear
      ..strokeWidth = s.shortestSide * .13
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    for (var i = 0; i < points.length; i++) {
      if (i > 0 && (points[i] - points[i - 1]).distance < s.shortestSide * .2) {
        canvas.drawLine(points[i - 1], points[i], eraser);
      } else {
        canvas.drawCircle(points[i], eraser.strokeWidth / 2, Paint()..blendMode = BlendMode.clear);
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ScratchCoverPainter old) => old.points.length != points.length || old.hasCard != hasCard;
}

/// Kazı kazan simgesi: oyunun gerçek görselleri (hediye çizimleri ve slot simgeleri).
Widget _scratchSymbol(String sym) {
  if (sym.isEmpty) return const SizedBox.shrink();
  Widget img(String path) => Image.asset(path, fit: BoxFit.contain, errorBuilder: (_, __, ___) => CustomPaint(painter: _ScratchSymbolPainter(sym)));
  final Widget art = switch (sym) {
    'nazar' => const GiftArtIcon('nazar', size: 64),
    'cay' => const GiftArtIcon('tea', size: 64),
    'simit' => const GiftArtIcon('simit', size: 64),
    'okey' => img('assets/slot/sym_okey.webp'),
    'tac' => img(OkxAssets.crown),
    _ => img(OkxAssets.diamond),
  };
  return Padding(
    padding: const EdgeInsets.all(6),
    child: Column(children: [
      Expanded(child: FittedBox(fit: BoxFit.contain, child: SizedBox(width: 64, height: 64, child: art))),
      Text(_symName(sym).toUpperCase(), maxLines: 1, style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w900, letterSpacing: .6, color: Color(0xFF5A3A12))),
    ]),
  );
}

class _ScratchSymbolPainter extends CustomPainter {
  _ScratchSymbolPainter(this.sym);
  final String sym;
  @override
  void paint(Canvas canvas, Size s) {
    if (sym.isEmpty) return;
    final c = s.center(Offset.zero);
    final r = s.shortestSide * .32;
    switch (sym) {
      case 'nazar':
        canvas.drawCircle(c, r, Paint()..color = const Color(0xFF1F5FD1));
        canvas.drawCircle(c, r * .7, Paint()..color = Colors.white);
        canvas.drawCircle(c, r * .45, Paint()..color = const Color(0xFF59B6FF));
        canvas.drawCircle(c, r * .22, Paint()..color = const Color(0xFF0A0A12));
      case 'cay':
        final g = Path()
          ..moveTo(c.dx - r * .5, c.dy - r)
          ..quadraticBezierTo(c.dx - r * .2, c.dy, c.dx - r * .42, c.dy + r * .8)
          ..lineTo(c.dx + r * .42, c.dy + r * .8)
          ..quadraticBezierTo(c.dx + r * .2, c.dy, c.dx + r * .5, c.dy - r)
          ..close();
        canvas.drawPath(g, Paint()..color = const Color(0xFFC0391B));
        canvas.drawOval(Rect.fromCenter(center: c + Offset(0, r * .95), width: r * 1.8, height: r * .4), Paint()..color = Colors.white);
      case 'simit':
        canvas.drawCircle(c, r * .8, Paint()
          ..color = const Color(0xFFB8652A)
          ..style = PaintingStyle.stroke
          ..strokeWidth = r * .5);
      case 'okey':
        final rr = RRect.fromRectAndRadius(Rect.fromCenter(center: c, width: r * 1.4, height: r * 1.9), Radius.circular(r * .2));
        canvas.drawRRect(rr, Paint()..color = const Color(0xFFFFFBF0));
        canvas.drawRRect(rr, Paint()
          ..color = const Color(0xFFD8C9A6)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2);
        canvas.drawCircle(c, r * .38, Paint()..color = const Color(0xFFE5222E));
      case 'tac':
        final p = Path()..addPolygon([c + Offset(-r, r * .6), c + Offset(-r, -r * .5), c + Offset(-r * .45, 0), c + Offset(0, -r * .8), c + Offset(r * .45, 0), c + Offset(r, -r * .5), c + Offset(r, r * .6)], true);
        canvas.drawPath(p, Paint()..color = const Color(0xFFE2B24A));
      default: // elmas
        final p = Path()..addPolygon([c + Offset(0, r), c + Offset(-r, -r * .2), c + Offset(-r * .5, -r * .8), c + Offset(r * .5, -r * .8), c + Offset(r, -r * .2)], true);
        canvas.drawPath(p, Paint()..color = const Color(0xFF7FDCF5));
        canvas.drawPath(Path()..addPolygon([c + Offset(-r * .5, -r * .8), c + Offset(0, -r * .2), c + Offset(r * .5, -r * .8)], true), Paint()..color = Colors.white.withValues(alpha: .6));
    }
  }

  @override
  bool shouldRepaint(covariant _ScratchSymbolPainter old) => old.sym != sym;
}

// ───────────────────────── TAŞ TAHMİN ─────────────────────────
/// Kapalı okey taşı: RENK, TEK/ÇİFT veya ALÇAK/YÜKSEK tahmin et. Taş döner, açılır.
class GuessDialog extends StatefulWidget {
  final LobbyApiClient api;
  final Map<String, dynamic> config;
  final Map<String, dynamic> wallet;
  final Future<void> Function() onRefresh;
  final VoidCallback? onOpenStore;
  final ValueChanged<Map<String, dynamic>>? onWalletChanged;
  final bool soundEnabled;
  const GuessDialog({super.key, required this.api, required this.config, required this.wallet, required this.onRefresh, this.onOpenStore, this.onWalletChanged, this.soundEnabled = true});
  @override
  State<GuessDialog> createState() => _GuessDialogState();
}

class _GuessDialogState extends State<GuessDialog> with TickerProviderStateMixin {
  late List<int> _bets;
  late int _bet;
  late Map<String, dynamic> _wallet;
  String _mode = 'color';
  Map<String, dynamic>? _last;
  bool _busy = false;
  String _result = 'Bir tahmin seç: taş açılınca bilirsen kazanırsın.';
  final List<(String, int)> _history = [];
  late final AnimationController _win = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));
  late final AnimationController _flip = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));

  @override
  void initState() {
    super.initState(); _win; _flip; // kapanırken ilk kez kurulmasın
    _bets = _list(widget.config['bet_options']).map(_int).toList();
    if (_bets.isEmpty) _bets = [500, 1000, 2500, 5000, 10000, 25000, 50000, 100000];
    _bet = _bets.contains(1000) ? 1000 : _bets.first;
    _wallet = _salonWallet(widget.wallet);
  }

  @override
  void dispose() {
    _flip.dispose();
    _win.dispose();
    super.dispose();
  }

  Future<void> _play(String pick) async {
    if (_busy) return;
    if (_int(_wallet['coins']) < _bet) {
      await _offerCoins(context, needed: _bet, current: _int(_wallet['coins']), onOpenStore: widget.onOpenStore, closeParent: true);
      return;
    }
    setState(() {
      _busy = true;
      _result = 'Taş açılıyor…';
    });
    _flip.value = 0;
    unawaited(GameAudio.sfx('tile_pick', enabled: widget.soundEnabled, volume: .7));
    final out = await widget.api.playSideGame('guess', wager: _bet, action: '$_mode:$pick');
    if (!mounted) return;
    if (out['ok'] != true) {
      setState(() {
        _busy = false;
        _result = _errorText('${out['code']}');
      });
      return;
    }
    setState(() => _last = out);
    await _flip.forward(from: 0);
    if (!mounted) return;
    final win = out['win'] == true;
    setState(() {
      _busy = false;
      _wallet = _salonWallet(_map(out['wallet']));
      _result = win ? 'BİLDİN! ×${_decimal(out['multiplier'])}  +${_compact(_int(out['payout_coins']))} JETON' : 'Olmadı… taş ${_int(_map(out['tile'])['n'])} çıktı.';
      _history.insert(0, ('${_pickName(pick)} • taş ${_int(_map(out['tile'])['n'])}', win ? _int(out['payout_coins']) : 0));
      if (_history.length > 30) _history.removeLast();
    });
    if (win) unawaited(_win.forward(from: 0));
    widget.onWalletChanged?.call(_realWallet(_wallet));
    unawaited(GameAudio.sfx(win ? 'reward' : 'lose', enabled: widget.soundEnabled, volume: win ? .85 : .5));
    unawaited(widget.onRefresh());
  }

  @override
  Widget build(BuildContext context) {
    final mults = _map(widget.config['multipliers']);
    final tile = _map(_last?['tile']);
    final win = _last?['win'] == true && !_busy;
    Widget pickBtn(String label, String pick, Color color) => Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: OkxPressable(
              onTap: _busy ? null : () => unawaited(_play(pick)),
              child: Container(
                height: 46,
                padding: const EdgeInsets.all(1.8),
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(23), gradient: okxGoldRim, boxShadow: const [BoxShadow(color: Color(0x80000000), blurRadius: 8, offset: Offset(0, 4))]),
                child: Container(
                  alignment: Alignment.center,
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(22), gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color.lerp(color, Colors.white, .3)!, color, Color.lerp(color, Colors.black, .35)!])),
                  child: FittedBox(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: Text(label, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 12.5, color: Colors.white, shadows: [Shadow(color: Color(0x99000000), blurRadius: 2, offset: Offset(0, 1))])))),
                ),
              ),
            ),
          ),
        );
    final game = Container(
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), gradient: okxGoldRim, boxShadow: const [BoxShadow(color: Color(0xAA000000), blurRadius: 18, offset: Offset(0, 8))]),
      padding: const EdgeInsets.all(3),
      child: Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(15),
        gradient: const RadialGradient(colors: [Color(0xFF1A6B48), Color(0xFF0E3D29)], radius: .9),
      ),
      child: Stack(fit: StackFit.expand, children: [
      AnimatedBuilder(
        animation: _flip,
        builder: (_, __) {
          final a = _flip.value * math.pi;
          final showFace = a > math.pi / 2 && _last != null;
          final lift = math.sin(_flip.value * math.pi) * 24;
          return Stack(alignment: Alignment.center, children: [
            if (win)
              Container(width: 190, height: 190, decoration: BoxDecoration(shape: BoxShape.circle, gradient: RadialGradient(colors: [const Color(0xFFFFD86A).withValues(alpha: .45), Colors.transparent]))),
            Transform.translate(
              offset: Offset(0, -lift),
              child: Transform(
                alignment: Alignment.center,
                transform: Matrix4.identity()
                  ..setEntry(3, 2, .0015)
                  ..rotateY(showFace ? a - math.pi : a),
                child: SizedBox(width: 104, height: 146, child: CustomPaint(painter: _GuessTilePainter(showFace ? _int(tile['n']) : 0, '${tile['c'] ?? ''}'))),
              ),
            ),
          ]);
        },
      ),
      AnimatedBuilder(animation: _win, builder: (_, __) => _WinBurst(t: _win.value, amount: _int(_last?['payout_coins']))),
      ]),
      ),
    );
    final controls = Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      AnimatedSwitcher(
        duration: const Duration(milliseconds: 250),
        child: Text(_result, key: ValueKey(_result), textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13, color: win ? OkeyXColors.gold : Colors.white)),
      ),
      const SizedBox(height: 10),
      SegmentedButton<String>(
        showSelectedIcon: false,
        style: const ButtonStyle(visualDensity: VisualDensity.compact),
        segments: [
          ButtonSegment(value: 'color', label: FittedBox(child: Text('RENK ×${_decimal(mults['color'])}'))),
          ButtonSegment(value: 'parity', label: FittedBox(child: Text('TEK/ÇİFT ×${_decimal(mults['parity'])}'))),
          ButtonSegment(value: 'highlow', label: FittedBox(child: Text('ALÇAK/YÜKSEK ×${_decimal(mults['highlow'])}'))),
        ],
        selected: {_mode},
        onSelectionChanged: _busy ? null : (v) => setState(() => _mode = v.first),
      ),
      const SizedBox(height: 10),
      if (_mode == 'color')
        Row(children: [
          pickBtn('KIRMIZI', 'red', const Color(0xFFD7261C)),
          pickBtn('MAVİ', 'blue', const Color(0xFF1F5FD1)),
          pickBtn('SİYAH', 'black', const Color(0xFF2A2A2A)),
          pickBtn('SARI', 'yellow', const Color(0xFFD9A400)),
        ])
      else if (_mode == 'parity')
        Row(children: [pickBtn('TEK', 'odd', const Color(0xFF7A4BD1)), pickBtn('ÇİFT', 'even', const Color(0xFF2E9B8F))])
      else
        Row(children: [pickBtn('ALÇAK 1-6', 'low', const Color(0xFF2E7DD1)), pickBtn('YÜKSEK 8-13', 'high', const Color(0xFFD15A2E))]),
      const SizedBox(height: 10),
      const Text('BAHİS', textAlign: TextAlign.center, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: Color(0xFFFFE08A), letterSpacing: 1)),
      const SizedBox(height: 6),
      Wrap(spacing: 6, runSpacing: 6, alignment: WrapAlignment.center, children: [
        for (final b in _bets) OkxChip(label: _compact(b), selected: b == _bet, onTap: _busy ? null : () => setState(() => _bet = b)),
      ]),
      const SizedBox(height: 6),
      const Text('7 çıkarsa alçak/yüksek tahminleri kaybeder.', textAlign: TextAlign.center, style: TextStyle(fontSize: 11, color: OkeyXColors.muted, fontWeight: FontWeight.w700)),
    ]);
    return _SalonGameShell(
      title: 'Taş Tahmin',
      icon: Icons.help_center_rounded,
      art: OkxAssets.tileGuess,
      coins: _int(_wallet['coins']),
      game: game,
      controls: controls,
      history: _history,
      rules: [
        'Tahmin türünü seç: renk, tek/çift ya da alçak/yüksek.',
        'Bahsini seçip tahmine dokun; ters taş açılır.',
        'Bilirsen bahsin, seçtiğin türün çarpanı kadar artar (RENK ×${_decimal(mults['color'])}, TEK/ÇİFT ×${_decimal(mults['parity'])}, ALÇAK/YÜKSEK ×${_decimal(mults['highlow'])}).',
        '7 çıkarsa alçak/yüksek tahminleri kaybeder.',
      ],
    );
  }
}

class _GuessTilePainter extends CustomPainter {
  _GuessTilePainter(this.n, this.color);
  final int n;
  final String color;
  @override
  void paint(Canvas canvas, Size s) {
    final r = RRect.fromRectAndRadius(Offset.zero & s, const Radius.circular(12));
    canvas.drawRRect(r.shift(const Offset(0, 5)), Paint()..color = Colors.black38);
    if (n <= 0) {
      canvas.drawRRect(r, Paint()..shader = const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF2E8B67), Color(0xFF271066)]).createShader(Offset.zero & s));
      final tp = TextPainter(text: const TextSpan(text: '?', style: TextStyle(fontSize: 58, fontWeight: FontWeight.w900, color: Color(0xCCFFFFFF))), textDirection: TextDirection.ltr)..layout();
      tp.paint(canvas, Offset((s.width - tp.width) / 2, (s.height - tp.height) / 2));
      return;
    }
    canvas.drawRRect(r, Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFFFDF6), Color(0xFFEDE3CC)]).createShader(Offset.zero & s));
    final col = switch (color) { 'red' => const Color(0xFFD7261C), 'blue' => const Color(0xFF1F5FD1), 'yellow' => const Color(0xFFD9A400), _ => const Color(0xFF1A1A1A) };
    final tp = TextPainter(text: TextSpan(text: '$n', style: TextStyle(fontSize: 56, fontWeight: FontWeight.w900, color: col)), textDirection: TextDirection.ltr)..layout();
    tp.paint(canvas, Offset((s.width - tp.width) / 2, s.height * .18));
    canvas.drawCircle(Offset(s.width / 2, s.height * .78), 7, Paint()..color = col);
  }

  @override
  bool shouldRepaint(covariant _GuessTilePainter old) => old.n != n || old.color != color;
}


/// Yeni salon oyunlarının ortak penceresi: yatayda solda oyun alanı (yüksekliğe
/// sığar), sağda kontroller; dikeyde alt alta. Kenarında ışık dolaşan altın çerçeve.
class _SalonGameShell extends StatelessWidget {
  const _SalonGameShell({required this.title, required this.icon, required this.coins, required this.game, required this.controls, this.art, this.rules = const [], this.history = const []});
  final String title;
  final IconData icon;
  final int coins;
  final Widget game;
  final Widget controls;
  /// Başlıktaki oyun görseli (kayıt defterinden).
  final String? art;
  /// Kurallar ve yardım satırları.
  final List<String> rules;
  /// Bu oturumdaki sonuçlar: (açıklama, kazanç).
  final List<(String, int)> history;

  Future<void> _showRules(BuildContext context) => showDialog<void>(
        context: context,
        builder: (c) => OkxAlert(
          title: const Text('Kurallar'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final r in rules)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Padding(padding: EdgeInsets.only(top: 3), child: Icon(Icons.star_rounded, size: 14, color: Color(0xFFFFD45A))),
                  const SizedBox(width: 6),
                  Expanded(child: Text(r, style: const TextStyle(fontSize: 13, height: 1.35))),
                ]),
              ),
          ]),
          actions: [OkxButton(label: 'ANLADIM', height: 40, onTap: () => Navigator.pop(c))],
        ),
      );

  Future<void> _showHistory(BuildContext context) => showDialog<void>(
        context: context,
        builder: (c) => OkxAlert(
          title: const Text('Oyun Geçmişi'),
          content: SizedBox(
            width: 420,
            child: history.isEmpty
                ? const Padding(padding: EdgeInsets.all(12), child: Text('Bu oturumda henüz oyun yok.', textAlign: TextAlign.center))
                : ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 260),
                    child: ListView(shrinkWrap: true, children: [
                      for (final h in history)
                        ListTile(
                          dense: true,
                          leading: Icon(h.$2 > 0 ? Icons.emoji_events_rounded : Icons.close_rounded, color: h.$2 > 0 ? const Color(0xFFFFD45A) : Colors.white38),
                          title: Text(h.$1, style: const TextStyle(fontWeight: FontWeight.w800)),
                          trailing: Text(h.$2 > 0 ? '+${_compact(h.$2)}' : '—', style: TextStyle(fontFamily: OkeyXFonts.number, fontSize: 15, color: h.$2 > 0 ? const Color(0xFF9CF7C9) : Colors.white38)),
                        ),
                    ]),
                  ),
          ),
          actions: [OkxButton.ghost(label: 'KAPAT', height: 40, onTap: () => Navigator.pop(c))],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context).size;
    final landscape = mq.width > mq.height;
    final maxW = landscape ? math.min(980.0, mq.width * .86) : mq.width * .94;
    final maxH = landscape ? mq.height * .9 : mq.height * .9;
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: EdgeInsets.symmetric(horizontal: (mq.width - maxW) / 2, vertical: (mq.height - maxH) / 2),
      child: AnimatedFrame(
        radius: 24,
        width: 2.4,
        background: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF3A1880), Color(0xFF1F0B50), Color(0xFF12062E)]),
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 12),
        child: Column(children: [
          Row(children: [
            if (maxW >= 600) ...[
              if (art != null) OkxArt(art!, width: 42, height: 42, placeholder: Icon(icon, color: OkeyXColors.gold)) else Icon(icon, color: OkeyXColors.gold),
              const SizedBox(width: 6),
            ],
            Flexible(child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: OkxRibbon(title, height: maxW >= 600 ? 36 : 30))),
            const Spacer(),
            OkxPill(child: Row(mainAxisSize: MainAxisSize.min, children: [const OkxIconView(OkxIcon.coin, size: 18), const SizedBox(width: 4), Text('${_compact(coins)} jeton', style: const TextStyle(fontWeight: FontWeight.w900, color: OkeyXColors.gold, fontSize: 12.5))])),
            const SizedBox(width: 6),
            if (history.isNotEmpty || rules.isNotEmpty) ...[
              OkxRoundIconButton(icon: OkxIcon.history, size: 36, onTap: () => _showHistory(context), tooltip: 'Geçmiş', badge: 0),
              const SizedBox(width: 6),
            ],
            if (rules.isNotEmpty) ...[
              OkxRoundIconButton(icon: OkxIcon.help, size: 36, onTap: () => _showRules(context), tooltip: 'Kurallar'),
              const SizedBox(width: 6),
            ],
            OkxRoundIconButton(icon: OkxIcon.close, size: 36, onTap: () => Navigator.pop(context), tooltip: 'Kapat'),
          ]),
          const SizedBox(height: 6),
          Expanded(
            child: landscape
                ? Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    AspectRatio(aspectRatio: 1, child: game),
                    const SizedBox(width: 14),
                    Expanded(child: SingleChildScrollView(padding: const EdgeInsets.only(right: 6), child: controls)),
                  ])
                : Column(children: [
                    Expanded(child: Center(child: AspectRatio(aspectRatio: 1, child: game))),
                    const SizedBox(height: 10),
                    Flexible(child: SingleChildScrollView(child: controls)),
                  ]),
          ),
        ]),
      ),
    );
  }
}

/// Kazanç anında oyun alanının üstünde beliren altın kurdele + jeton yağmuru.
class _WinBurst extends StatelessWidget {
  const _WinBurst({required this.t, required this.amount});
  final double t;
  final int amount;

  @override
  Widget build(BuildContext context) {
    if (t <= 0 || t >= 1) return const SizedBox.shrink();
    final pop = Curves.elasticOut.transform((t / .4).clamp(0.0, 1.0));
    final fade = t > .8 ? (1 - (t - .8) / .2) : 1.0;
    return IgnorePointer(
      child: Opacity(
        opacity: fade.clamp(0.0, 1.0),
        child: Stack(fit: StackFit.expand, children: [
          const OkxCoinRain(count: 22),
          Center(
            child: Transform.scale(
              scale: .4 + .6 * pop,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const OkxArt(OkxAssets.coinsPile, width: 90, height: 70, placeholder: SizedBox.shrink()),
                const OkxRibbon('Kazandın!', height: 40),
                Text('+${_compact(amount)}', style: const TextStyle(fontFamily: OkeyXFonts.number, fontSize: 34, color: Colors.white, shadows: [Shadow(color: Color(0xFFFF9A2E), blurRadius: 16), Shadow(color: Colors.black, blurRadius: 6)])),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}


String _pickName(String p) => switch (p) {
      'red' => 'Kırmızı',
      'blue' => 'Mavi',
      'black' => 'Siyah',
      'yellow' => 'Sarı',
      'odd' => 'Tek',
      'even' => 'Çift',
      'low' => 'Alçak',
      'high' => 'Yüksek',
      _ => p,
    };
