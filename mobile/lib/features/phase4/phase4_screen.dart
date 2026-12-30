import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:crypto/crypto.dart';
import '../../core/config.dart';
import '../../widgets/okx_kit.dart';
import '../../design/okx_assets.dart';

import '../../widgets/night_ui.dart';
import '../../widgets/okx_ds.dart';
import '../../core/app_theme.dart';
import '../../core/game_audio.dart';
import '../../widgets/cosmetic_fx.dart';
import '../lobby/lobby_api.dart';
import 'ad_service.dart';
import '../cup/cup_screen.dart' show cupErrorText;
import 'commerce_service.dart';
import 'cosmetic_showcase.dart';
import 'pass_road.dart';
import 'vip_lounge.dart';
import '../../widgets/live_character.dart';

class Phase4Screen extends StatefulWidget {
  final LobbyApiClient api;
  final bool compact;
  final VoidCallback? onWalletChanged;
  final bool soundEnabled;
  /// Açılışta seçili sekme: 0 mağaza, 1 envanter, 2 VIP, 3 Okey Pass.
  final int initialTab;
  /// Mağaza bu rafla açılır (gold, diamond, tickets...).
  final String initialShelf;
  /// Tam ekran gösterimde geri düğmesi.
  final VoidCallback? onBack;
  /// Yalnız test: sahte Google Play servisi.
  final CommerceService? commerce;

  const Phase4Screen({
    super.key,
    required this.api,
    required this.compact,
    this.onWalletChanged,
    this.soundEnabled = true,
    this.initialTab = 0,
    this.initialShelf = 'gold',
    this.onBack,
    this.commerce,
  });

  @override
  State<Phase4Screen> createState() => _Phase4ScreenState();
}

class _Phase4ScreenState extends State<Phase4Screen> with AutomaticKeepAliveClientMixin {
  late final CommerceService _commerce = widget.commerce ?? CommerceService();
  final AdService _ads = AdService();
  Map<String, dynamic> _hub = const {};
  Map<String, dynamic> get _cup => _map(_hub['cup']);
  bool _loading = true;
  bool _busy = false;
  int _tab = 0;
  String _status = '';
  /// Tebrik ekranı bu açılışta bir kez kendiliğinden gelir.
  bool _celebrated = false;
  late String _shelf = widget.initialShelf;
  String _otherCategory = '';
  int _cosmeticShown = 16;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab.clamp(0, 3);
    _commerce.obfuscatedAccountId = sha256.convert(utf8.encode(widget.api.profile.userId)).toString();
    _commerce.serverVerify = widget.api.googleVerifyPurchase;
    unawaited(_commerce.initialize(
      onProductsChanged: () {
        if (mounted) setState(() {});
      },
      onVerified: (_) async {
        if (!mounted) return;
        _toast('Satın alma doğrulandı, hesabına işlendi.');
        unawaited(GameAudio.sfx('coin_count', enabled: widget.soundEnabled, volume: .90));
        Future<void>.delayed(const Duration(milliseconds: 120), () =>
          unawaited(GameAudio.sfx('reward', enabled: widget.soundEnabled, volume: .84)));
        final before = _int(_map(_hub['vip'])['level']);
        final hadPass = _map(_hub['pass'])['premium'] == true;
        await _load();
        widget.onWalletChanged?.call();
        if (!hadPass && _map(_hub['pass'])['premium'] == true) await _celebratePass();
        if (_int(_map(_hub['vip'])['level']) > before) unawaited(_celebrateVip());
      },
      onStatus: (message) {
        if (mounted) _toast(message);
      },
    ));
    unawaited(_load());
  }

  @override
  void dispose() {
    unawaited(_commerce.dispose());
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final hub = await widget.api.phase4Hub();
      final products = _list(hub['billing_products']).map(_map).toList();
      // Google Play product discovery is optional during APK/dev testing.
      // A billing failure must never take Store/Inventory/VIP/Okey Pass down.
      unawaited(Future<void>(() async {
        try {
          await _commerce.loadProducts(
            products.map((x) => '${x['sku'] ?? ''}'),
            consumableIds: products
                .where((x) => x['kind'] == 'consumable')
                .map((x) => '${x['sku'] ?? ''}'),
          );
        } catch (error, stack) {
          debugPrint('OKEYX_COMMERCE_PRODUCTS_ERROR: $error\n$stack');
        }
      }));
      if (!mounted) return;
      setState(() {
        _hub = hub;
        _loading = false;
      });
      _maybeCelebrate();
    } catch (error, stack) {
      debugPrint('OKEYX_PHASE4_LOAD_ERROR: $error\n$stack');
      if (!mounted) return;
      setState(() {
        _loading = false;
        _status = 'Mağaza yüklenemedi: $error';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final wallet = _map(_hub['wallet']);
    final edge = widget.compact ? 12.0 : 20.0;
    final vipOn = _tab == 2 && _list(_map(_hub['vip'])['ladder']).isNotEmpty;
    final passOn = _tab == 3 && _map(_map(_hub['pass'])['free_rewards']).isNotEmpty;
    final lounge = vipOn || passOn;
    return Stack(children: [
      if (vipOn)
        Positioned.fill(
          child: VipLounge(
            vip: _map(_hub['vip']),
            topInset: 62,
            edge: edge,
            busy: _busy,
            passActive: _map(_hub['pass'])['premium'] == true,
            onGift: () => unawaited(_claimVipGift()),
            onDaily: _claimVip,
            onStore: () => _switchTab(0),
            onPass: () => _switchTab(3),
          ),
        ),
      if (passOn)
        Positioned.fill(
          child: PassRoad(
            pass: _map(_hub['pass']),
            topInset: 62,
            edge: edge,
            busy: _busy,
            onOffer: () => unawaited(_offerPass()),
            onClaim: (level, premium) => unawaited(_claimPassLevel(level, premium)),
            onClaimAll: () => unawaited(_claimPassAll()),
            onTasks: () => unawaited(_passTasks()),
          ),
        ),
      Padding(
        padding: EdgeInsets.fromLTRB(edge, 10, edge, 0),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _header(wallet),
          const SizedBox(height: 8),
          if (!lounge) Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 160),
              child: KeyedSubtree(
                key: ValueKey(_tab),
                child: _hub.isEmpty && !_loading
                    ? _loadFailed()
                    : switch (_tab) {
                        0 => _store(),
                        1 => _page(_inventory()),
                        _ => const Center(child: Text('Bu bölüm şu an yüklenemedi, biraz sonra tekrar dene.', style: TextStyle(fontSize: 14, color: Night.muted, fontWeight: FontWeight.w700))),
                      },
              ),
            ),
          ),
        ]),
      ),
      if (_loading || _busy)
        Positioned.fill(
          child: IgnorePointer(
            child: ColoredBox(
              color: const Color(0x66020C1D),
              child: Center(child: CircularProgressIndicator(color: _loading ? Night.gold : OkeyXColors.mint)),
            ),
          ),
        ),
    ]);
  }

  /// Aşağı kaydırılan sayfalar (envanter, VIP, pass).
  Widget _page(Widget child) => RefreshIndicator(
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.only(bottom: 14), children: [child]),
      );

  Widget _loadFailed() => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(_status, textAlign: TextAlign.center, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, color: Night.muted, fontWeight: FontWeight.w600)),
          const SizedBox(height: 12),
          NightButton(
            label: 'Tekrar dene',
            style: NightButtonStyle.gold,
            onTap: () {
              setState(() => _loading = true);
              unawaited(_load());
            },
          ),
        ]),
      );

  Widget _header(Map<String, dynamic> wallet) => Row(children: [
        Expanded(
          flex: 5,
          child: NightHeader(
            title: const ['Mağaza', 'Envanter', 'VIP', 'Okey Pass'][_tab],
            onBack: widget.onBack ?? () => unawaited(Navigator.of(context).maybePop()),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          flex: 7,
          child: NightSegment<int>(
            options: const [(0, 'Mağaza'), (1, 'Envanter'), (2, 'VIP'), (3, 'Okey Pass')],
            selected: _tab,
            onChanged: _switchTab,
            height: 38,
          ),
        ),
        const SizedBox(width: 12),
        NightBalance(coins: _compact(_int(wallet['coins'])), diamonds: _compact(_int(wallet['diamonds']))),
      ]);

  void _switchTab(int value) {
    if (_tab == value) return;
    setState(() => _tab = value);
    _maybeCelebrate();
  }

  /// Alınmamış seviye hediyesi varsa VIP sekmesi tebrik ekranıyla açılır.
  void _maybeCelebrate() {
    if (_celebrated || _tab != 2 || _list(_map(_hub['vip'])['gifts_waiting']).isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_celebrateVip());
    });
  }

  Future<void> _celebrateVip() async {
    final vip = _map(_hub['vip']);
    if (_celebrated || !mounted || _list(vip['ladder']).isEmpty || _list(vip['gifts_waiting']).isEmpty) return;
    _celebrated = true;
    unawaited(GameAudio.sfx('win', enabled: widget.soundEnabled, volume: .8));
    if (await showVipCelebration(context, vip) && mounted) await _claimVipGift();
    _celebrated = _list(_map(_hub['vip'])['gifts_waiting']).isNotEmpty;
  }

  Future<void> _claimVipGift() => _run(() async {
        final out = await widget.api.claimVipGift();
        if (out['ok'] == true) {
          _toast('VIP hediyen hesabında: ${vipAmount(_int(out['coins']))} altın, ${_int(out['diamonds'])} elmas.');
          unawaited(GameAudio.sfx('coin_shower', enabled: widget.soundEnabled, volume: .8));
        } else {
          _toast('${out['code']}' == 'already_claimed' ? 'Bu hediyeyi zaten aldın.' : 'Hediye şu an alınamadı, biraz sonra tekrar dene.');
        }
        await _load();
        widget.onWalletChanged?.call();
      });

  static const _shelves = [
    ('gold', 'Altın'),
    ('diamond', 'Elmas'),
    ('tickets', 'Biletler'),
    ('offers', 'Fırsatlar'),
    ('rack_tiles', 'Istaka ve taş'),
    ('cloth', 'Örtü'),
    ('frame', 'Çerçeve'),
    ('character', 'Karakter'),
    ('other', 'Diğer'),
  ];

  /// Kendi rafı olmayan kozmetikler "Diğer" rafında, alt başlıklarıyla.
  static const _otherCategories = [
    ('emoji_pack', 'Çıkartma'),
    ('avatar', 'Avatar'),
    ('badge', 'Rozet'),
    ('title', 'Unvan'),
    ('name_color', 'İsim rengi'),
    ('victory_fx', 'Bitiş animasyonu'),
    ('spawn_fx', 'Giriş animasyonu'),
    ('chat_fx', 'Sohbet efekti'),
    ('music_kit', 'Müzik kiti'),
    ('sound_pack', 'Ses'),
  ];

  Widget _store() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          height: 38,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            for (final s in _shelves)
              if (s.$1 != 'character' || _liveCharacters.isNotEmpty)
                _shelfChip(s.$2, _shelf == s.$1, () => setState(() {
                    _shelf = s.$1;
                    _cosmeticShown = 16;
                  })),
          ]),
        ),
        const SizedBox(height: 10),
        Expanded(
          child: switch (_shelf) {
            'gold' || 'diamond' || 'tickets' || 'offers' => _packs(),
            'character' => _characters(),
            _ => _cosmetics(),
          },
        ),
      ]);

  Widget _shelfChip(String label, bool selected, VoidCallback onTap) => Padding(
        padding: const EdgeInsets.only(right: 7),
        child: Semantics(
          button: true,
          selected: selected,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              alignment: Alignment.center,
              constraints: const BoxConstraints(minWidth: 74),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: selected ? const [Color(0xFFFBE2A6), Color(0xFFDBA751)] : const [Color(0xCC14284A), Color(0xCC14284A)]),
              ),
              child: Text(label, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: selected ? Night.ink : const Color(0xFFC3CFE2))),
            ),
          ),
        ),
      );

  /// Altın, elmas ve fırsat paketleri: yan yana, ekrana sığan kartlar.
  Widget _packs() {
    final products = _list(_hub['billing_products']).map(_map).toList();
    final bySku = {for (final p in products) '${p['sku'] ?? ''}': p};
    final standard = products.where((p) => p['daily_offer'] != true && p['first_purchase'] != true).toList();
    bool isGold(Map<String, dynamic> p) => p['kind'] == 'consumable' && _int(p['coins']) > 0 && _int(p['diamonds']) == 0;
    bool isGem(Map<String, dynamic> p) => p['kind'] == 'consumable' && _int(p['coins']) == 0 && _int(p['diamonds']) > 0;
    bool isTicket(Map<String, dynamic> p) => _int(p['cup_tickets']) > 0;
    final cards = <Widget>[
      if (_shelf == 'gold')
        for (final (i, p) in standard.where(isGold).indexed) _pack(p, art: i < 2 ? OkxAssets.coinsPile : i == 2 ? OkxAssets.chest : OkxAssets.chestOpen, amount: _amount(_int(p['coins'])), unit: 'altın'),
      if (_shelf == 'diamond')
        for (final p in standard.where(isGem)) _pack(p, art: OkxAssets.gemsPile, amount: _amount(_int(p['diamonds'])), unit: 'elmas'),
      if (_shelf == 'tickets') ...[
        for (final p in _list(_cup['packs']).map(_map)) _gemTicket(p),
        for (final p in standard.where(isTicket)) _pack(p, art: 'assets/okx/road/ticket.webp', amount: '${_int(p['cup_tickets'])}', unit: 'kupa bileti'),
      ],
      if (_shelf == 'offers') ...[
        for (final o in _list(_hub['offers']).map(_map))
          _pack(
            bySku['${o['sku'] ?? ''}'] ?? {'sku': o['sku'], 'title': o['title']},
            art: '${o['id']}' == 'welcome_72h' ? OkxAssets.vipBadge : OkxAssets.giftArt,
            badge: '${o['badge'] ?? 'Fırsat'}',
            note: o['bought_today'] == true ? 'Yenisine ${_offerRemaining(_int(o['ends_at']))}' : 'Kalan ${_offerRemaining(_int(o['ends_at']))}',
            closed: o['bought_today'] == true ? 'Bugün alındı' : null,
            highlight: '${o['id']}' == 'welcome_72h',
          ),
        for (final p in standard.where((p) => !isGold(p) && !isGem(p) && !isTicket(p))) _pack(p, art: p['premium_pass'] == true ? 'assets/okx/road/pass_00.webp' : OkxAssets.chest, closed: _alreadyOwned(p) ? 'Sende var' : null),
      ],
    ];
    final ads = _map(_hub['ads']);
    final wallet = _map(_hub['wallet']);
    // Gerçek AdMob birimi tanımlanana kadar (test kimliğinde Google doğrulaması
    // gelmez, ödül verilemez) şerit gizli kalır.
    final showAds = ads['enabled'] == true && !AppConfig.admobRewardedId.contains('3940256099942544');
    return Column(children: [
      Expanded(
        child: cards.isEmpty
            ? const Center(child: Text('Şu an burada paket yok.', style: TextStyle(fontSize: 14, color: Night.muted, fontWeight: FontWeight.w700)))
            : LayoutBuilder(builder: (context, c) {
                const gap = 10.0;
                final fit = (c.maxWidth - gap * (cards.length - 1)) / cards.length;
                final h = c.maxHeight.clamp(0.0, 300.0).toDouble();
                final w = fit.clamp(124.0, 230.0).toDouble();
                return Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    height: h,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: cards.length,
                      separatorBuilder: (_, __) => const SizedBox(width: gap),
                      itemBuilder: (_, i) => SizedBox(width: w, child: cards[i]),
                    ),
                  ),
                );
              }),
      ),
      const SizedBox(height: 8),
      if (_commerce.priceProblem.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(children: [
            Expanded(child: Text(_commerce.priceProblem, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: OkeyXColors.amber))),
            _link('Fiyatları yenile', _busy ? null : () => unawaited(_load())),
          ]),
        ),
      if (_shelf == 'tickets')
        Row(children: [
          Expanded(child: Text('${_int(wallet['cup_tickets'])} biletin var. Bir bilet, Boğaz Kupası\'na bir giriş hakkıdır.', maxLines: 2, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Night.text))),
          _link('Satın almaları geri yükle', _busy ? null : () => unawaited(_restorePurchases())),
        ])
      else
        _packsFooter(showAds ? ads : null),
      const SizedBox(height: 8),
    ]);
  }

  /// Bu sezonun Pass'i açıksa ya da setin bütün eşyaları envanterdeyse tekrar
  /// satılmaz (sahip bildirimi 30.12.2026: "Okey Pass zaten var, burada al diyor").
  bool _alreadyOwned(Map<String, dynamic> product) {
    if (product['premium_pass'] == true) return _map(_hub['pass'])['premium'] == true;
    final items = _list(product['inventory']).map((x) => '$x').toList();
    if (items.isEmpty) return false;
    final owned = {for (final c in _list(_hub['cosmetics']).map(_map)) if (c['owned'] == true) '${c['id']}'};
    return items.every(owned.contains);
  }

  Widget _pack(Map<String, dynamic> product, {required String art, String? amount, String? unit, String? badge, String? note, bool highlight = false, String? closed}) {
    final sku = '${product['sku'] ?? ''}';
    final play = _commerce.product(sku);
    final label = badge ?? '${product['value_label'] ?? ''}';
    final gold = highlight || (badge == null && label == 'AVANTAJLI');
    final badgeText = label.contains('VIP') ? label : _sentence(label);
    return Container(
      padding: const EdgeInsets.fromLTRB(9, 8, 9, 9),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: gold ? const [Color(0xFF6F5117), Color(0xFF2C1C05)] : const [Color(0xFF203E6E), Color(0xFF0C2146)]),
        border: Border.all(color: gold ? const Color(0xFFF1CD84) : const Color(0x24E7BE70), width: gold ? 2 : 1),
      ),
      child: Column(children: [
        SizedBox(height: 17, child: FittedBox(fit: BoxFit.scaleDown, child: Text(badgeText, maxLines: 1, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: Night.goldText)))),
        Expanded(child: Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: Image.asset(art, fit: BoxFit.contain, cacheHeight: 320, errorBuilder: (_, __, ___) => const Icon(Icons.redeem_rounded, color: Night.gold, size: 34)))),
        if (amount != null) ...[
          FittedBox(fit: BoxFit.scaleDown, child: Text(amount, maxLines: 1, style: const TextStyle(fontFamily: OkeyXFonts.classicSerif, fontWeight: FontWeight.w700, fontSize: 21, height: 1.2, color: Night.text))),
          Text(unit ?? '', style: const TextStyle(fontSize: 12.5, height: 1.2, fontWeight: FontWeight.w600, color: Night.muted)),
        ] else ...[
          FittedBox(fit: BoxFit.scaleDown, child: Text('${product['title'] ?? ''}', maxLines: 1, style: const TextStyle(fontSize: 13, height: 1.2, fontWeight: FontWeight.w800, color: Night.text))),
          for (final line in [..._grantLines(product), if (note != null) note])
            FittedBox(fit: BoxFit.scaleDown, child: Text(line, maxLines: 1, style: const TextStyle(fontSize: 11.5, height: 1.25, fontWeight: FontWeight.w600, color: Night.muted))),
        ],
        const SizedBox(height: 7),
        // Google Play ürünü gelmediyse (ödeme henüz bağlı değil) satın alma kapalı.
        SizedBox(
          width: double.infinity,
          child: NightButton(label: closed ?? play?.price ?? 'Yakında', height: 38, style: NightButtonStyle.gold, onTap: _busy || play == null || closed != null ? null : () => unawaited(_purchase(sku, product['kind'] == 'consumable'))),
        ),
      ]),
    );
  }

  /// Elmasla alınan bilet; günlük sınırı sunucu tutar.
  Widget _gemTicket(Map<String, dynamic> pack) {
    final count = _int(pack['count']), cost = _int(pack['diamonds']);
    final left = _int(_cup['gem_left']);
    final enough = _int(_map(_hub['wallet'])['diamonds']) >= cost;
    return Container(
      padding: const EdgeInsets.fromLTRB(9, 8, 9, 9),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF203E6E), Color(0xFF0C2146)]),
        border: Border.all(color: const Color(0x24E7BE70)),
      ),
      child: Column(children: [
        SizedBox(height: 17, child: FittedBox(fit: BoxFit.scaleDown, child: Text(left < count ? 'Bugünlük bitti' : 'Bugün $left hak', maxLines: 1, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: Night.goldText)))),
        Expanded(child: Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: Image.asset('assets/okx/road/ticket.webp', fit: BoxFit.contain))),
        Text('$count', style: const TextStyle(fontFamily: OkeyXFonts.classicSerif, fontWeight: FontWeight.w700, fontSize: 21, height: 1.2, color: Night.goldText)),
        const Text('kupa bileti', style: TextStyle(fontSize: 12.5, height: 1.2, fontWeight: FontWeight.w600, color: Night.muted)),
        const SizedBox(height: 7),
        SizedBox(width: double.infinity, child: NightButton(label: '$cost elmas', height: 38, onTap: _busy || left < count ? null : () => enough ? unawaited(_buyGemTicket('${pack['id']}', count)) : _toast('Elmasın yetmiyor.'))),
      ]),
    );
  }

  Future<void> _buyGemTicket(String id, int count) => _run(() async {
        final out = await widget.api.cupBuyTickets(id);
        _toast(out['ok'] == true ? '$count bilet hesabında.' : cupErrorText('${out['code']}'));
        if (out['ok'] == true) unawaited(GameAudio.sfx('reward', enabled: widget.soundEnabled, volume: .84));
        await _load();
        widget.onWalletChanged?.call();
      });

  /// Alt şerit: ödüllü reklam (açıksa) ve satın almaları geri yükleme.
  Widget _packsFooter(Map<String, dynamic>? ads) {
    final restore = _link('Satın almaları geri yükle', _busy ? null : () => unawaited(_restorePurchases()));
    if (ads == null) return Align(alignment: Alignment.centerRight, child: restore);
    final left = (_int(ads['rewarded_daily_limit']) - _int(ads['rewarded_claims'])).clamp(0, 999);
    final can = ads['can_rewarded'] == true;
    final diamonds = _int(ads['diamond_amount']);
    return Container(
      height: 42,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(color: const Color(0xCC081832), borderRadius: BorderRadius.circular(14)),
      child: Row(children: [
        const Icon(Icons.ondemand_video_rounded, color: Night.gold, size: 21),
        const SizedBox(width: 9),
        Expanded(
          child: Text(
            can ? 'Reklam izle, ${okxFormat(_int(ads['coin_amount']))} altın kazan (bugün $left hak)' : (left == 0 ? 'Bugünkü reklam hakların bitti, yarın yenilenir' : 'Sonraki reklam için biraz bekle'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Night.text),
          ),
        ),
        _link('İzle', can && !_busy ? () => unawaited(_rewardAd('coins')) : null),
        if (diamonds > 0) _link('$diamonds elmas için izle', can && !_busy ? () => unawaited(_rewardAd('diamonds')) : null),
        const SizedBox(width: 8),
        restore,
      ]),
    );
  }

  Widget _link(String label, VoidCallback? onTap) => Semantics(
        button: true,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
            child: Text(label, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: onTap == null ? Night.off : Night.goldText, decoration: TextDecoration.underline, decorationColor: onTap == null ? Night.off : Night.goldText)),
          ),
        ),
      );

  /// Alınmamışlar önde, sahip olunanlar (Kullan / Takılı) arkada.
  List<Map<String, dynamic>> _shelfItems(bool Function(Map<String, dynamic>) test) => _list(_hub['cosmetics']).map(_map).where((x) => x['default'] != true && test(x)).toList()
    ..sort((a, b) => (a['owned'] == true ? 1 : 0).compareTo(b['owned'] == true ? 1 : 0));

  Widget _cosmetics() {
    final known = {'rack', 'tiles', 'cloth', 'frame'};
    final others = _shelfItems((x) => !known.contains('${x['category']}') && !isLiveCharacter('${x['id']}'));
    final cats = [
      for (final c in _otherCategories) if (others.any((x) => '${x['category']}' == c.$1)) c,
      for (final c in {for (final x in others) '${x['category']}'}) if (!_otherCategories.any((o) => o.$1 == c)) (c, _categoryName(c)),
    ];
    final cat = cats.any((c) => c.$1 == _otherCategory) ? _otherCategory : (cats.isEmpty ? '' : cats.first.$1);
    final items = switch (_shelf) {
      'rack_tiles' => _shelfItems((x) => x['category'] == 'rack' || x['category'] == 'tiles'),
      'cloth' || 'frame' => _shelfItems((x) => '${x['category']}' == _shelf),
      _ => others.where((x) => '${x['category']}' == cat).toList(),
    };
    return ListView(
      key: ValueKey('$_shelf-$cat'),
      padding: const EdgeInsets.only(bottom: 14),
      children: [
        if (_shelf == 'other' && cats.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: SizedBox(
              height: 34,
              child: ListView(scrollDirection: Axis.horizontal, children: [
                for (final c in cats)
                  _shelfChip(c.$2, c.$1 == cat, () => setState(() {
                        _otherCategory = c.$1;
                        _cosmeticShown = 16;
                      })),
              ]),
            ),
          ),
        if (items.isEmpty) _emptyState(Icons.check_circle_rounded, 'Bu rafta ürün yok.', 'Yeni ürünler geldiğinde burada görünür.'),
        // Duyarlı ızgara: kartlar ekran genişliğine eşit bölünür, taşma/boşluk olmaz.
        if (items.isNotEmpty)
          LayoutBuilder(builder: (context, c) {
            final target = widget.compact ? 176.0 : 210.0;
            final cols = (c.maxWidth / target).floor().clamp(2, 8);
            final w = ((c.maxWidth - (cols - 1) * 9) / cols).floorToDouble();
            // Hepsi birden kurulunca mağaza kasıyordu: önce bir parti, gerisi istenince.
            final shown = items.take(_cosmeticShown).toList();
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Wrap(spacing: 9, runSpacing: 9, children: [for (final x in shown) _cosmeticCard(x, width: w)]),
              if (items.length > shown.length)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Center(child: NightButton(label: 'Daha fazla göster (${items.length - shown.length})', height: 40, onTap: () => setState(() => _cosmeticShown += cols * 4))),
                ),
            ]);
          }),
      ],
    );
  }

  /// Canlı karakterler: tepkilerini sırayla oynayan kartlar.
  List<Map<String, dynamic>> get _liveCharacters => _list(_hub['cosmetics']).map(_map).where((x) => isLiveCharacter('${x['id']}')).toList();

  Widget _characters() {
    final chars = _liveCharacters;
    return LayoutBuilder(
      builder: (context, c) => Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          height: (c.maxHeight - 10).clamp(0.0, 270.0).toDouble(),
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: chars.length,
            separatorBuilder: (_, __) => const SizedBox(width: 10),
            itemBuilder: (_, i) => _characterCard(chars[i]),
          ),
        ),
      ),
    );
  }

  static String _amount(int v) => v >= 1000000 && v % 1000000 == 0 ? '${v ~/ 1000000} milyon' : okxFormat(v);

  /// "EN İYİ DEĞER" → "En iyi değer" (Türkçe harflerle).
  static String _sentence(String text) {
    if (text.isEmpty) return text;
    final low = text.replaceAll('I', 'ı').replaceAll('İ', 'i').toLowerCase();
    final first = low[0] == 'i' ? 'İ' : low[0].toUpperCase();
    return '$first${low.substring(1)}';
  }

  Widget _characterCard(Map<String, dynamic> item) {
    final id = '${item['id']}';
    final owned = item['owned'] == true;
    final equipped = item['equipped'] == true;
    final diamonds = item['currency'] == 'diamonds';
    final price = _int(item['price']);
    final rc = _rarityColor('${item['rarity'] ?? 'rare'}');
    final name = '${item['name'] ?? ''}'.replaceFirst('Canlı Karakter • ', '');
    return Container(
      width: widget.compact ? 146 : 176,
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [rc.withValues(alpha: .22), Night.card]),
        border: Border.all(color: equipped ? const Color(0xFF54E2BE) : rc.withValues(alpha: .6), width: equipped ? 2 : 1.2),
      ),
      child: Column(children: [
        Expanded(
          child: LayoutBuilder(builder: (context, c) {
            final sz = (c.maxHeight < c.maxWidth ? c.maxHeight : c.maxWidth) - 4;
            return Center(
              child: Container(
                decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: OkeyXColors.gold, width: 2), boxShadow: [BoxShadow(color: rc.withValues(alpha: .45), blurRadius: 14)]),
                child: LiveCharacter(id: id, size: sz, showcase: true),
              ),
            );
          }),
        ),
        const SizedBox(height: 5),
        Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900)),
        const SizedBox(height: 5),
        SizedBox(
          width: double.infinity,
          height: 30,
          child: FilledButton(
            style: FilledButton.styleFrom(padding: EdgeInsets.zero, backgroundColor: owned ? (equipped ? const Color(0xFF1F6B4F) : const Color(0xFF274270)) : Night.gold, foregroundColor: owned ? Colors.white : const Color(0xFF2A1A05)),
            onPressed: _busy || equipped ? null : () => owned ? _equip(id) : _buyCosmetic(id),
            child: FittedBox(
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                if (!owned) Icon(diamonds ? Icons.diamond_rounded : Icons.monetization_on_rounded, size: 14),
                if (!owned) const SizedBox(width: 4),
                Text(owned ? (equipped ? 'Kullanılıyor' : 'Kullan') : okxFormat(price), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900)),
              ]),
            ),
          ),
        ),
      ]),
    );
  }

  Widget _cosmeticCard(Map<String, dynamic> item, {double? width}) => CosmeticCard3D(
        item: item,
        width: width ?? (widget.compact ? 196 : 232),
        busy: _busy,
        onBuy: () => _buyCosmetic('${item['id']}'),
        onEquip: () => _equip('${item['id']}'),
        onTry: () => showTryOnTable(
          context,
          item: item,
          loadout: _currentLoadout,
          onBuy: () => _buyCosmetic('${item['id']}'),
          onEquip: () => _equip('${item['id']}'),
        ),
      );

  /// Şu an takılı kozmetikler (kategori → ürün id).
  Map<String, String> get _currentLoadout => {
        for (final x in _list(_hub['cosmetics']).map(_map).where((x) => x['equipped'] == true)) '${x['category']}': '${x['id']}',
      };

  Color _rarityColor(String rarity)=>switch(rarity){
    'legendary'=>const Color(0xFFFFC75A),'epic'=>const Color(0xFFACD9BE),'rare'=>const Color(0xFF68CBFF),_=>OkeyXColors.mint
  };

  String _invCat = '';

  /// ENVANTER: kategori sekmeleri + her eşya kendi gerçek önizlemesiyle
  /// (çerçeve avatarda, taş/ıstaka/örtü gerçek görünümüyle). Dokun → kullan.
  Widget _inventory() {
    final all = _list(_hub['cosmetics']).map(_map).where((x) => x['owned'] == true).toList();
    const order = ['frame', 'tiles', 'rack', 'cloth', 'name_color', 'title', 'badge', 'avatar', 'victory_fx', 'spawn_fx', 'music_kit', 'sound_pack', 'emoji_pack', 'chat_fx'];
    final cats = <String>[for (final c in order) if (all.any((x) => '${x['category']}' == c)) c,
      for (final x in all) if (!order.contains('${x['category']}')) '${x['category']}'];
    final uniq = <String>[];
    for (final c in cats) {
      if (!uniq.contains(c)) uniq.add(c);
    }
    final cat = uniq.contains(_invCat) ? _invCat : (uniq.isEmpty ? '' : uniq.first);
    final items = all.where((x) => '${x['category']}' == cat).toList()
      ..sort((x, y) => (y['equipped'] == true ? 1 : 0).compareTo(x['equipped'] == true ? 1 : 0));
    final cardW = widget.compact ? 150.0 : 176.0;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        _titleWidget('Eşyaların'),
        const SizedBox(width: 8),
        Text('${all.length} eşya', style: const TextStyle(fontSize: 11, color: Colors.white54, fontWeight: FontWeight.w800)),
        const Spacer(),
        TextButton.icon(onPressed: _busy ? null : () => unawaited(_showPurchaseHistory()), icon: const Icon(Icons.receipt_long_rounded, size: 15), label: const Text('SATIN ALMA GEÇMİŞİ', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900))),
      ]),
      if (all.isEmpty)
        _emptyState(Icons.inventory_2_outlined, 'Envanterin henüz boş.', 'Mağazadan kozmetik alabilir veya Okey Pass ödüllerinden kazanabilirsin.'),
      if (uniq.isNotEmpty)
        SizedBox(
          height: 34,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            for (final c in uniq)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: GestureDetector(
                  onTap: () => setState(() => _invCat = c),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(99),
                      gradient: c == cat ? const LinearGradient(colors: [Color(0xFFFFE08A), Color(0xFFE9A93A)]) : null,
                      color: c == cat ? null : Colors.white.withValues(alpha: .06),
                      border: Border.all(color: c == cat ? const Color(0xFFFFF1C2) : Colors.white24),
                    ),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Text(_categoryName(c), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: c == cat ? const Color(0xFF2A1A05) : Colors.white70)),
                      const SizedBox(width: 5),
                      Text('${all.where((x) => '${x['category']}' == c).length}', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: c == cat ? const Color(0xFF6A4A10) : Colors.white38)),
                    ]),
                  ),
                ),
              ),
          ]),
        ),
      const SizedBox(height: 10),
      Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          for (final item in items)
            GestureDetector(
              onTap: item['equipped'] == true || _busy ? null : () => _equip('${item['id']}'),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: cardW,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF1A3560), Color(0xFF0B1D3D)]),
                  border: Border.all(color: item['equipped'] == true ? OkeyXColors.mint : rarityColor('${item['rarity'] ?? 'common'}').withValues(alpha: .55), width: item['equipped'] == true ? 2 : 1.2),
                  boxShadow: [if (item['equipped'] == true) BoxShadow(color: OkeyXColors.mint.withValues(alpha: .35), blurRadius: 14)],
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                  Stack(children: [
                    CosmeticPreview(item: item, height: widget.compact ? 78 : 92),
                    Positioned(
                      right: 6,
                      top: 6,
                      child: Icon(item['equipped'] == true ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded, color: item['equipped'] == true ? OkeyXColors.mint : Colors.white30, size: 20),
                    ),
                  ]),
                  const SizedBox(height: 6),
                  Text('${item['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900)),
                  Text(item['equipped'] == true ? 'Kullanılıyor' : 'Dokun, kullan', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: item['equipped'] == true ? OkeyXColors.mint : Colors.white54)),
                  if ('${item['category']}' == 'music_kit' || '${item['category']}' == 'sound_pack' || '${item['category']}' == 'victory_fx' || '${item['category']}' == 'spawn_fx' || (item['equipped'] == true && item['default'] != true))
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Wrap(spacing: 6, runSpacing: 4, children: [
                        if ('${item['category']}' == 'music_kit')
                          _miniAction(Icons.play_arrow_rounded, 'DİNLE', () => unawaited(GameAudio.playMusicKit(GameAudio.musicKitAsset('${item['id']}'), enabled: true))),
                        if ('${item['category']}' == 'sound_pack')
                          _miniAction(Icons.play_arrow_rounded, 'DİNLE', () => unawaited(GameAudio.previewSoundPack('${item['id']}'))),
                        if ('${item['category']}' == 'victory_fx' || '${item['category']}' == 'spawn_fx')
                          _miniAction(Icons.visibility_rounded, 'ÖNİZLE', () => _previewFx(item)),
                        if (item['equipped'] == true && item['default'] != true)
                          _miniAction(Icons.restart_alt_rounded, 'VARSAYILAN', _busy ? null : () => _unequip('${item['category']}')),
                      ]),
                    ),
                ]),
              ),
            ),
        ],
      ),
    ]);
  }

  Widget _gameCard(String title, IconData icon, String detail, String description, VoidCallback onPlay) => _card(
        width: double.infinity,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(width: 42, height: 42, decoration: BoxDecoration(color: const Color(0x22B0DBC1), borderRadius: BorderRadius.circular(12)), child: Icon(icon, size: 25, color: const Color(0xFFB0DBC1))),
            const SizedBox(width: 9),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w900)),
              Text(detail, style: const TextStyle(fontSize: 9.5, color: OkeyXColors.gold, fontWeight: FontWeight.w800)),
            ])),
          ]),
          const SizedBox(height: 7),
          Text(description, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 9.5, color: Colors.white54)),
          const SizedBox(height: 8),
          SizedBox(width: double.infinity, child: FilledButton.tonal(onPressed: _busy ? null : onPlay, child: const Text('OYNA', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900)))),
        ]),
      );

  Widget _emptyState(IconData icon, String title, String subtitle) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: Night.panel, borderRadius: BorderRadius.circular(16), border: Border.all(color: Colors.white10)),
        child: Row(children: [
          Icon(icon, color: OkeyXColors.mint, size: 25),
          const SizedBox(width: 10),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900)),
            const SizedBox(height: 2),
            Text(subtitle, style: const TextStyle(fontSize: 9.5, color: Colors.white54)),
          ])),
        ]),
      );

  String _offerRemaining(int endsAtSeconds) {
    if (endsAtSeconds <= 0) return 'sınırlı';
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final remaining = endsAtSeconds - now;
    if (remaining <= 0) return 'sona erdi';
    final days = remaining ~/ 86400;
    final hours = (remaining % 86400) ~/ 3600;
    final minutes = (remaining % 3600) ~/ 60;
    if (days > 0) return '${days}g ${hours}sa';
    if (hours > 0) return '${hours}sa ${minutes}dk';
    return '${minutes.clamp(1, 59)}dk';
  }

  Future<void> _purchase(String sku, bool consumable) async {
    final out = await _commerce.buy(sku, consumable: consumable);
    if (!out.ok) _toast(out.message);
  }

  Future<void> _restorePurchases() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await _commerce.restore();
      if (!mounted) return;
      _toast('Google Play satın alma geçmişi denetleniyor.');
    } catch (error) {
      if (mounted) _toast('Satın almalar geri yüklenemedi: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _buyCosmetic(String id) => _run(() async {
        final out = await widget.api.buyCosmetic(id);
        _toast(out['ok'] == true ? 'Eşya envantere eklendi.' : '${out['code'] ?? 'Satın alınamadı.'}');
        if (out['ok'] == true) unawaited(GameAudio.sfx('reward', enabled: widget.soundEnabled, volume: .76));
        await _load(); widget.onWalletChanged?.call();
      });

  Future<void> _equip(String id) => _run(() async {
        final out = await widget.api.equipCosmetic(id);
        _toast(out['ok'] == true ? 'Masada kullanacağın kozmetik değişti.' : '${out['code']}');
        // Lobideki avatar/çerçeve hemen güncellensin (ana ekran da tazelenir).
        if (out['ok'] == true) widget.onWalletChanged?.call();
        await _load();
      });

  /// Bitiş / giriş efektini masadaki haliyle oynatır (TEKRAR ile yeniden).
  void _previewFx(Map<String, dynamic> item) {
    final kind = '${item['category']}' == 'spawn_fx' ? 'spawn' : 'victory';
    var run = 0;
    if (kind == 'spawn') {
      final id = '${item['id']}';
      if (id == 'spawn_lightning') unawaited(GameAudio.sfx('spawn_lightning', enabled: widget.soundEnabled, volume: .8));
      if (id == 'spawn_fire' || id == 'spawn_royal') unawaited(GameAudio.sfx('spawn_fire', enabled: widget.soundEnabled, volume: .8));
    } else {
      unawaited(GameAudio.sfx('reward', enabled: widget.soundEnabled, volume: .7));
    }
    unawaited(showDialog<void>(
      context: context,
      builder: (d) => StatefulBuilder(builder: (d, set) => OkxAlert(
        backgroundColor: const Color(0xFF130D25),
        title: Text('${item['name']}'),
        content: SizedBox(
          width: 420,
          height: 240,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Container(
              decoration: const BoxDecoration(gradient: RadialGradient(colors: [Color(0xFF341C75), Color(0xFF140B2E)])),
              child: CosmeticFx(key: ValueKey(run), kind: kind, id: '${item['id']}'),
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => set(() => run++), child: const Text('TEKRAR')),
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('KAPAT')),
        ],
      )),
    ));
  }

  Widget _miniAction(IconData icon, String label, VoidCallback? onTap) => GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), border: Border.all(color: OkeyXColors.gold.withValues(alpha: .45))),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 12, color: OkeyXColors.gold),
            const SizedBox(width: 3),
            Text(label, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, color: OkeyXColors.gold)),
          ]),
        ),
      );

  Future<void> _unequip(String category) => _run(() async {
        final out = await widget.api.unequipCategory(category);
        _toast(out['ok'] == true ? (category == 'music_kit' ? 'OkeyX varsayılan müziğine dönüldü.' : 'Varsayılana dönüldü.') : '${out['code']}');
        if (out['ok'] == true) widget.onWalletChanged?.call();
        await _load();
      });

  Future<void> _showPurchaseHistory() async {
    try {
      final out = await widget.api.inventory();
      if (!mounted) return;
      final rows = _list(out['history']).map(_map).toList();
      await showDialog<void>(
        context: context,
        builder: (d) => OkxAlert(
          backgroundColor: const Color(0xFF160E2D),
          title: const Text('Satın alma geçmişi'),
          content: SizedBox(
            width: 460,
            height: 320,
            child: rows.isEmpty
                ? const Center(child: Text('Henüz mağazadan alım yok.'))
                : ListView(children: [
                    for (final r in rows)
                      ListTile(
                        dense: true,
                        leading: _cosmeticIcon('${r['category']}'),
                        title: Text('${r['name'] ?? r['item_id']}', style: const TextStyle(fontWeight: FontWeight.w800)),
                        subtitle: Text(DateTime.fromMillisecondsSinceEpoch(_int(r['at']) * 1000).toString().substring(0, 16)),
                        trailing: Text('${_int(r['price'])} ${r['currency'] == 'diamonds' ? 'elmas' : 'altın'}', style: const TextStyle(color: OkeyXColors.gold, fontWeight: FontWeight.w900)),
                      ),
                  ]),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('KAPAT'))],
        ),
      );
    } catch (_) {
      _toast('Geçmiş alınamadı.');
    }
  }

  Future<void> _claimVip() => _run(() async {
        final out = await widget.api.claimVipDaily();
        _toast(out['ok'] == true ? 'Günlük paketin hesabında: ${okxFormat(_int(out['coins']))} altın${_int(out['cup_tickets']) > 0 ? ', ${_int(out['cup_tickets'])} kupa bileti' : ''}.' : 'Bugünkü VIP bonusu zaten alındı.');
        if (out['ok'] == true) { unawaited(GameAudio.sfx('coin_count', enabled: widget.soundEnabled, volume: .84)); Future<void>.delayed(const Duration(milliseconds: 120), () => unawaited(GameAudio.sfx('reward', enabled: widget.soundEnabled, volume: .78))); }
        await _load(); widget.onWalletChanged?.call();
      });

  Future<void> _offerPass() async {
    final pass = _map(_hub['pass']);
    final sku = '${pass['sku'] ?? 'okeyx.pass.s1'}';
    final buy = await showPassOffer(context, pass: pass, price: _commerce.product(sku)?.price);
    if (buy && mounted) await _purchase(sku, true);
  }

  Future<void> _celebratePass() async {
    if (!mounted) return;
    unawaited(GameAudio.sfx('win', enabled: widget.soundEnabled, volume: .8));
    if (await showPassOpened(context, _map(_hub['pass'])) && mounted) await _claimPassAll();
  }

  Future<void> _passTasks() async {
    final id = await showPassTasks(context, _list(_map(_hub['pass'])['tasks']).map(_map).toList());
    if (id != null && mounted) await _claimPassTask(id);
  }

  Future<void> _claimPassAll() => _run(() async {
        final out = await widget.api.claimPassAll();
        if (out['ok'] == true) {
          _toast('${_int(out['count'])} ödül hesabında: ${_passSum(out)}.');
          unawaited(GameAudio.sfx('coin_shower', enabled: widget.soundEnabled, volume: .8));
        } else {
          _toast('Alınacak ödül kalmadı, oynadıkça yenisi açılır.');
        }
        await _load();
        widget.onWalletChanged?.call();
      });

  String _passSum(Map<String, dynamic> r) {
    final items = _list(r['items']).length + (r['item'] == null ? 0 : 1);
    return [
      if (_int(r['coins']) > 0) '${passCoins(_int(r['coins']))} altın',
      if (_int(r['diamonds']) > 0) '${_int(r['diamonds'])} elmas',
      if (_int(r['cup_tickets']) > 0) '${_int(r['cup_tickets'])} kupa bileti',
      if (items > 0) items == 1 ? 'yeni eşya (Envanter)' : '$items yeni eşya (Envanter)',
    ].join(', ');
  }

  Future<void> _claimPassTask(String id) => _run(() async {
        final out = await widget.api.claimPassTask(id);
        _toast(out['ok'] == true ? '${_int(out['points'])} Pass puanı kazandın.' : 'Görev şu an alınamadı.');
        if (out['ok'] == true) unawaited(GameAudio.sfx('reward', enabled: widget.soundEnabled, volume: .74));
        await _load();
      });

  Future<void> _claimPassLevel(int level, bool premium) => _run(() async {
        final out = await widget.api.claimPassLevel(level, premium: premium);
        _toast(out['ok'] == true ? 'Ödül hesabında: ${_passSum(_map(out['reward']))}.' : 'Ödül şu an alınamadı, biraz sonra tekrar dene.');
        if (out['ok'] == true) { unawaited(GameAudio.sfx('coin_count', enabled: widget.soundEnabled, volume: .86)); Future<void>.delayed(const Duration(milliseconds: 120), () => unawaited(GameAudio.sfx('reward', enabled: widget.soundEnabled, volume: .80))); }
        await _load(); widget.onWalletChanged?.call();
      });

  Future<void> _playGame(String game, {int? choice}) => _run(() async {
        final out = await widget.api.playSideGame(game, choice: choice);
        if (out['ok'] == true) {
          _toast(_int(out['payout_coins']) > 0 ? '${_compact(_int(out['payout_coins']))} altın kazandın!' : 'Bu tur ödül çıkmadı.');
        } else {
          _toast('${out['code']}');
        }
        await _load(); widget.onWalletChanged?.call();
      });

  Future<void> _pickAndPlay(String game, int count) async {
    final choice = await showDialog<int>(context: context, builder: (ctx) => OkxAlert(title: Text(game == 'horse' ? 'Atını seç' : 'Kupayı seç'), content: Wrap(spacing: 7, children: [for (var i = 1; i <= count; i++) FilledButton.tonal(onPressed: () => Navigator.pop(ctx, i), child: Text('$i'))])));
    if (choice != null) await _playGame(game, choice: choice);
  }

  /// Ödül sunucuda Google doğrulamasından sonra verilir.
  Future<void> _rewardAd(String kind) => _run(() async {
        final out = await _ads.showRewarded(widget.api, rewardKind: kind);
        final code = '${out['code'] ?? ''}';
        if (const {'ad_load_failed', 'ad_show_failed', 'ad_timeout', 'ad_not_verified_yet'}.contains(code)) unawaited(widget.api.reportAdProblem(code, '${out['detail'] ?? ''}'));
        _toast(seconds: out['ok'] == true ? 2 : 8, out['ok'] == true
            ? 'Reklam ödülü hesabına eklendi.'
            : switch (code) {
                'ad_not_verified_yet' => 'Google reklam doğrulaması gelmedi; ödül verilmedi. Biraz sonra tekrar dene.',
                'ad_not_completed' => 'Reklam sonuna kadar izlenmedi; ödül verilmedi.',
                'ad_rate_limited' => 'Bugünlük reklam ödülü hakkın doldu.',
                'reward_kind_disabled' => 'Bu reklam ödülü şu an kapalı.',
                'ad_load_failed' => adLoadFailedMessage('${out['detail'] ?? ''}'),
                'ad_show_failed' || 'ad_timeout' => 'Şu an reklam yüklenemedi. Biraz sonra tekrar dene.',
                _ => code.isEmpty ? 'Reklam hazır değil.' : 'Reklam ödülü alınamadı (kod: $code).',
              });
        if (out['ok'] == true) { unawaited(GameAudio.sfx('coin_count', enabled: widget.soundEnabled, volume: .86)); Future<void>.delayed(const Duration(milliseconds: 120), () => unawaited(GameAudio.sfx('reward', enabled: widget.soundEnabled, volume: .80))); }
        await _load(); widget.onWalletChanged?.call();
      });

  Future<void> _run(Future<void> Function() task) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await task();
    } catch (error) {
      _toast('$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _toast(String text, {int seconds = 2}) {
    if (!mounted) return;
    setState(() => _status = text);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text), duration: Duration(seconds: seconds)));
  }

  Widget _card({required double width, required Widget child}) => SizedBox(width: width, child: DecoratedBox(decoration: BoxDecoration(color: Night.panel, borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0x24E7BE70))), child: Padding(padding: const EdgeInsets.all(11), child: child)));
  Widget _title(String text) => Padding(padding: const EdgeInsets.only(bottom: 6), child: _titleWidget(text));
  Widget _titleWidget(String text) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 4, height: 16, decoration: BoxDecoration(borderRadius: BorderRadius.circular(2), gradient: okxGoldRim)),
        const SizedBox(width: 7),
        Text(text, style: const TextStyle(fontSize: 13.5, color: Night.goldText, fontWeight: FontWeight.w800)),
      ]);
  Widget _cosmeticIcon(String category) => Container(width: 36, height: 36, decoration: BoxDecoration(color: OkeyXColors.mint.withValues(alpha: .09), borderRadius: BorderRadius.circular(11)), child: Icon(switch (category) { 'rack' => Icons.horizontal_rule_rounded, 'tiles' => Icons.grid_view_rounded, 'cloth' => Icons.texture_rounded, 'frame' => Icons.crop_square_rounded, 'avatar' => Icons.face_rounded, 'emoji_pack' => Icons.emoji_emotions_rounded, 'sound_pack' => Icons.surround_sound_rounded, 'music_kit' => Icons.library_music_rounded, 'victory_fx' => Icons.celebration_rounded, 'spawn_fx' => Icons.login_rounded, 'title' => Icons.workspace_premium_rounded, _ => Icons.auto_awesome_rounded }, color: OkeyXColors.mint, size: 20));

  /// Uzun içerik küçülüp okunmaz olmasın: iki satıra bölünür.
  List<String> _grantLines(Map<String, dynamic> p) {
    final bits = _grantText(p).split(' • ');
    return bits.length < 3 ? [bits.join(' • ')] : [bits.first, bits.skip(1).join(' • ')];
  }

  String _grantText(Map<String, dynamic> p) {
    final bits = <String>[];
    if (_int(p['coins']) > 0) bits.add('${packCoins(_int(p['coins']))} altın');
    if (_int(p['cup_tickets']) > 0) bits.add('${_int(p['cup_tickets'])} kupa bileti');
    if (_int(p['diamonds']) > 0) bits.add('${_int(p['diamonds'])} elmas');
    final vouchers = _map(p['slot_vouchers']);
    final voucherCount = vouchers.values.fold<int>(0, (sum, value) => sum + _int(value));
    if (voucherCount > 0) bits.add('$voucherCount Oyun Bileti');
    if (p['premium_pass'] == true) bits.add('Premium ödül yolu');
    if (_list(p['inventory']).isNotEmpty) bits.add('${_list(p['inventory']).length} eşya');
    return bits.isEmpty ? 'Özel paket' : bits.join(' • ');
  }

  String _rewardText(Map<String, dynamic> r) {
    if (r.isEmpty) return '—';
    if (r['item'] != null) return 'Kozmetik';
    if (_int(r['diamonds']) > 0) return '${_int(r['diamonds'])} 💎';
    if (_int(r['tickets']) > 0) return '${_int(r['tickets'])} 🎟';
    return '${_compact(_int(r['coins']))} altın';
  }

  String _categoryName(String category) => switch (category) { 'rack' => 'Istaka', 'tiles' => 'Taş tasarımı', 'cloth' => 'Masa örtüsü', 'frame' => 'Profil çerçevesi', 'avatar' => 'Avatar', 'emoji_pack' => 'Emoji paketi', 'sound_pack' => 'Ses paketi', 'music_kit' => 'Müzik kiti', 'victory_fx' => 'Bitiş efekti', 'spawn_fx' => 'Masa giriş efekti', 'title' => 'Unvan', 'name_color' => 'İsim rengi', 'badge' => 'Rozet', 'chat_fx' => 'Sohbet efekti', _ => category };
  String _compact(int value) => okxShort(value);

  static int _int(dynamic v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;
  static Map<String, dynamic> _map(dynamic v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
  static List<dynamic> _list(dynamic v) => v is List ? v : const [];
}

class _Badge extends StatelessWidget {
  final String text;
  const _Badge(this.text);
  @override
  Widget build(BuildContext context) => Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3), decoration: BoxDecoration(color: const Color(0xFF14284A), borderRadius: BorderRadius.circular(99), border: Border.all(color: Night.gold, width: 1.2)), child: Text(text, style: const TextStyle(fontSize: 10, color: Colors.white, fontWeight: FontWeight.w900)));
}

/// Satılan altın yuvarlanmadan yazılır: 2.250.000 → "2,25 Mn".
String packCoins(int v) {
  if (v < 1000000 || v % 10000 != 0) return okxFormat(v);
  final cents = (v % 1000000 ~/ 10000).toString().padLeft(2, '0').replaceFirst(RegExp(r'0+$'), '');
  return '${v ~/ 1000000}${cents.isEmpty ? '' : ',$cents'} Mn';
}

/// AdMob yükleme hatasını oyuncuya anlaşılır söyler; destek için kodu da yazar.
String adLoadFailedMessage(String detail) {
  final code = int.tryParse(RegExp(r'code: ?(-?\d+)').firstMatch(detail)?.group(1) ?? '');
  final said = RegExp(r'message: ?([^,]+)').firstMatch(detail)?.group(1) ?? '';
  if (said.toLowerCase().contains('not approved')) return 'Reklamlar henüz açılmadı, Google onayı bekleniyor.';
  return switch (code) {
    3 => 'Google şu an gösterilecek reklam göndermedi (kod 3${said.isEmpty ? '' : ': $said'}). Biraz sonra tekrar dene.',
    2 => 'Reklam için internet bağlantısı kurulamadı (kod 2).',
    null => 'Şu an reklam yüklenemedi. Biraz sonra tekrar dene.',
    _ => 'Reklam yüklenemedi (kod $code): $said',
  };
}
