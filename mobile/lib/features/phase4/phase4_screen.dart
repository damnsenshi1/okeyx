import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:crypto/crypto.dart';
import '../../core/config.dart';
import '../../widgets/okx_kit.dart';
import '../../design/okx_assets.dart';

import '../../widgets/okx_ds.dart';
import '../../core/app_theme.dart';
import '../../core/game_audio.dart';
import '../../widgets/cosmetic_fx.dart';
import '../lobby/lobby_api.dart';
import 'ad_service.dart';
import 'commerce_service.dart';
import 'cosmetic_showcase.dart';
import '../../widgets/live_character.dart';

class Phase4Screen extends StatefulWidget {
  final LobbyApiClient api;
  final bool compact;
  final VoidCallback? onWalletChanged;
  final bool soundEnabled;
  /// Açılışta seçili sekme: 0 mağaza, 1 envanter, 2 VIP/Elite, 3 Okey Pass.
  final int initialTab;

  const Phase4Screen({
    super.key,
    required this.api,
    required this.compact,
    this.onWalletChanged,
    this.soundEnabled = true,
    this.initialTab = 0,
  });

  @override
  State<Phase4Screen> createState() => _Phase4ScreenState();
}

class _Phase4ScreenState extends State<Phase4Screen> with AutomaticKeepAliveClientMixin {
  final CommerceService _commerce = CommerceService();
  final AdService _ads = AdService();
  final ScrollController _scrollController = ScrollController();
  Map<String, dynamic> _hub = const {};
  bool _loading = true;
  bool _busy = false;
  int _tab = 0;
  String _status = '';
  String _cosmeticFilter = 'all';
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
        await _load();
        widget.onWalletChanged?.call();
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
    _scrollController.dispose();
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
    } catch (error, stack) {
      debugPrint('OKEYX_PHASE4_LOAD_ERROR: $error\n$stack');
      if (!mounted) return;
      setState(() {
        _loading = false;
        _status = 'Faz 4 servisi: $error';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final wallet = _map(_hub['wallet']);
    final vip = _map(_hub['vip']);
    final pass = _map(_hub['pass']);
    return Stack(
      children: [
        RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            controller: _scrollController,
            padding: EdgeInsets.all(widget.compact ? 8 : 13),
            children: [
              _hero(wallet, vip, pass),
              const SizedBox(height: 8),
              _tabs(),
              const SizedBox(height: 9),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 160),
                child: KeyedSubtree(
                  key: ValueKey(_tab),
                  child: switch (_tab) {
                    0 => _store(),
                    1 => _inventory(),
                    2 => _vip(),
                    _ => _pass(),
                  },
                ),
              ),
              if (_status.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(_status, style: const TextStyle(fontSize: 10.5, color: Colors.white54)),
              ],
            ],
          ),
        ),
        if (_loading || _busy)
          Positioned.fill(
            child: IgnorePointer(
              child: ColoredBox(
                color: const Color(0x660E091B),
                child: Center(child: CircularProgressIndicator(color: _loading ? OkeyXColors.gold : OkeyXColors.mint)),
              ),
            ),
          ),
      ],
    );
  }

  Widget _hero(Map<String, dynamic> wallet, Map<String, dynamic> vip, Map<String, dynamic> pass) {
    final level = _int(vip['level']);
    final progress = (vip['progress'] as num?)?.toDouble() ?? 0;
    final elite = _map(_hub['elite_member'])['active'] == true;
    // Royal Night: VIP/Elite mor-altın kart, kanatlı rozet ve seviye çubuğu.
    return OkxGameCard(
      tone: OkxCardTone.violet,
      radius: 20,
      rim: 2.6,
      glow: elite,
      padding: EdgeInsets.all(widget.compact ? 10 : 14),
      child: Row(
        children: [
          SizedBox(
            width: widget.compact ? 60 : 74,
            height: widget.compact ? 52 : 64,
            child: Stack(alignment: Alignment.center, children: [
              const Positioned.fill(child: OkxArt(OkxAssets.vipBadge, placeholder: Icon(Icons.workspace_premium_rounded, color: OkeyXColors.gold, size: 34))),
              if (level > 0) Positioned(bottom: 0, child: Text('$level', style: const TextStyle(fontFamily: OkeyXFonts.number, fontSize: 18, color: Colors.white, shadows: [Shadow(color: Colors.black, blurRadius: 4)]))),
            ]),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                if (elite) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), gradient: okxGoldRim),
                    child: const Text('ELITE', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, color: Color(0xFF3A1E02))),
                  ),
                  const SizedBox(width: 6),
                ],
                Flexible(child: Text('VIP $level • OKEY PASS ${_int(pass['level'])}/${_int(pass['max_level'])}', maxLines: 1, overflow: TextOverflow.ellipsis, style: OkxText.display.copyWith(fontSize: 18))),
              ]),
              const SizedBox(height: 6),
              OkxXpBar(value: progress.clamp(0.0, 1.0).toDouble(), height: 10),
              const SizedBox(height: 5),
              Text(vip['system'] == 'elite'
                  ? (_int(vip['level']) == 0 ? 'OKEYX ELITE • ilk alışverişinle ELITE VIP 1 açılır' : _int(vip['level']) >= _int(vip['max_level']) && _int(vip['max_level']) > 0 ? 'OKEYX ELITE • en üst seviye' : 'OKEYX ELITE • sonraki seviyeye ${_compact(_int(vip['points_to_next']))} puan')
                  : 'Sonraki VIP: ${_moneyMinor(_int(vip['next_threshold_minor']))}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: Color(0xDDFFFFFF), fontWeight: FontWeight.w700)),
            ]),
          ),
          const SizedBox(width: 10),
          OkxBalance(icon: OkxIcon.coin, value: _compact(_int(wallet['coins']))),
          const SizedBox(width: 6),
          OkxBalance(icon: OkxIcon.gem, value: _compact(_int(wallet['diamonds']))),
        ],
      ),
    );
  }

  Widget _tabs() {
    const labels = [
      (Icons.storefront_rounded, 'MAĞAZA'),
      (Icons.inventory_2_rounded, 'ENVANTER'),
      (Icons.workspace_premium_rounded, 'VIP • ELITE'),
      (Icons.auto_awesome_rounded, 'OKEY PASS'),
    ];
    return SizedBox(
      height: 42,
      child: Row(children: [
        for (var i = 0; i < labels.length; i++)
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(right: i == labels.length - 1 ? 0 : 6),
              child: GestureDetector(
                onTap: () => _switchTab(i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(OkxRadius.md),
                    gradient: _tab == i ? okxGoldRim : const LinearGradient(colors: [Color(0xE62C136F), Color(0xE6150739)]),
                    border: _tab == i ? null : Border.all(color: const Color(0x80C99A3E)),
                    boxShadow: OkxShadows.soft,
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Icon(labels[i].$1, size: 17, color: _tab == i ? const Color(0xFF3A1E02) : const Color(0xFFFFD45A)),
                    const SizedBox(width: 6),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(labels[i].$2, maxLines: 1, style: TextStyle(fontSize: 12.5, color: _tab == i ? const Color(0xFF3A1E02) : OkeyXColors.cream, fontWeight: FontWeight.w900, letterSpacing: .4)),
                      ),
                    ),
                  ]),
                ),
              ),
            ),
          ),
      ]),
    );
  }

  void _switchTab(int value) {
    if (_tab == value) return;
    setState(() => _tab = value);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) _scrollController.jumpTo(0);
    });
  }

  Widget _store() {
    final products = _list(_hub['billing_products']).map(_map).toList();
    final standardProducts = products.where((p) => p['daily_offer'] != true && p['first_purchase'] != true).toList();
    final offers = _list(_hub['offers']).map(_map).toList();
    // Mağaza: alınmamışlar önde, sahip olunanlar (KULLAN / TAKILI) arkada.
    final allCosmetics = _list(_hub['cosmetics']).map(_map).where((x) => x['default'] != true).toList()
      ..sort((a, b) => (a['owned'] == true ? 1 : 0).compareTo(b['owned'] == true ? 1 : 0));
    final cosmetics = _cosmeticFilter == 'all'
        ? allCosmetics
        : _cosmeticFilter == 'characters'
            ? allCosmetics.where((x) => isLiveCharacter('${x['id']}')).toList()
            : allCosmetics.where((x) => '${x['category']}' == _cosmeticFilter).toList();
    final characters = _list(_hub['cosmetics']).map(_map).where((x) => isLiveCharacter('${x['id']}')).toList();
    final bySku = {for (final p in products) '${p['sku'] ?? ''}': p};
    final ads = _map(_hub['ads']);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      // Gerçek AdMob birimi tanımlanana kadar (test kimliğinde Google doğrulaması
      // gelmez, ödül verilemez) şerit gizli kalır.
      if (ads['enabled'] == true && !AppConfig.admobRewardedId.contains('3940256099942544')) _rewardedAdStrip(ads),
      if (offers.isNotEmpty) ...[
        Row(children:[_title('GÜNLÜK FIRSATLAR'), const Spacer(), const _Badge('HER GÜN YENİLENİR')]),
        SizedBox(
          height: 142,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: offers.length,
            separatorBuilder: (_, __) => const SizedBox(width: 7),
            itemBuilder: (_, i) {
              final offer = offers[i];
              final sku = '${offer['sku'] ?? ''}';
              final product = bySku[sku] ?? const <String, dynamic>{};
              final play = _commerce.product(sku);
              final price = play?.price ?? 'Google Play fiyatı';
              final isWelcome = '${offer['id']}' == 'welcome_72h';
              final consumable = product['kind'] == 'consumable';
              return Container(
                width: widget.compact ? 286 : 328,
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: isWelcome ? const [Color(0xFF37246C), Color(0xFF281A50), Color(0xFF120C24)] : const [Color(0xFF251849), Color(0xFF20153E), Color(0xFF120C24)]),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: (isWelcome ? OkeyXColors.gold : OkeyXColors.cyan).withValues(alpha: .45)),
                  boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 12, offset: Offset(0, 5))],
                ),
                child: Row(children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: const Color(0x22FFA34B), border: Border.all(color: const Color(0x55FFA34B))),
                    child: Icon(isWelcome ? Icons.workspace_premium_rounded : Icons.local_fire_department_rounded, color: isWelcome ? OkeyXColors.gold : OkeyXColors.cyan, size: 28),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                      Row(children: [
                        Expanded(child: Text('${offer['title']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 10.5))),
                        _Badge('${offer['badge'] ?? 'FIRSAT'}'),
                      ]),
                      const SizedBox(height: 3),
                      Text(product.isEmpty ? 'Süreli mağaza fırsatı' : _grantText(product), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 9.5, color: Colors.white70)),
                      const SizedBox(height: 3),
                      Row(children:[
                        Text(price, style: const TextStyle(fontSize:10.5,color:OkeyXColors.gold,fontWeight:FontWeight.w900)),
                        const Spacer(),
                        Text('⏱ ${_offerRemaining(_int(offer['ends_at']))}', style: const TextStyle(fontSize: 10.5, color: Colors.white60)),
                      ]),
                      const SizedBox(height: 6),
                      SizedBox(
                        height: 29,
                        child: FilledButton(
                          // Google Play ürünü gelmediyse (ödeme henüz bağlı değil) satın alma kapalı.
                          onPressed: _busy || sku.isEmpty || play == null ? null : () => _purchase(sku, consumable),
                          child: Text(play == null ? 'YAKINDA' : (isWelcome ? "VIP 1'İ AÇ • $price" : 'FIRSATI AL • $price'), style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w900)),
                        ),
                      ),
                    ]),
                  ),
                ]),
              );
            },
          ),
        ),
        const SizedBox(height: 9),
      ],
      _title('GOOGLE PLAY PAKETLERİ'),
      Wrap(spacing: 8, runSpacing: 8, children: standardProducts.map(_billingCard).toList()),
      Align(
        alignment: Alignment.centerRight,
        child: TextButton.icon(
          onPressed: _busy ? null : _restorePurchases,
          icon: const Icon(Icons.restore_rounded, size: 16),
          label: const Text('ÖNCEKİ SATIN ALMALARI GERİ YÜKLE'),
        ),
      ),
      const SizedBox(height: 12),
      // Canlı karakterler için özel vitrin (sahip isteği: "karakterleri özel kataloğa koy").
      if (characters.isNotEmpty) _characterShowcase(characters),
      const SizedBox(height: 10),
      Row(children:[_titleWidget('KOZMETİK MAĞAZASI'),const Spacer(),_Badge('${allCosmetics.length} ÜRÜN')]),
      const SizedBox(height:6),
      SizedBox(
        height:42,
        child:ListView(
          scrollDirection:Axis.horizontal,
          children:[
            for(final entry in const <(String,String,IconData)>[
              ('all','TÜMÜ',Icons.apps_rounded),('characters','KARAKTERLER',Icons.theater_comedy_rounded),('avatar','AVATAR',Icons.face_rounded),
              ('tiles','TAŞ',Icons.grid_view_rounded),('rack','ISTAKA',Icons.horizontal_rule_rounded),('cloth','MASA TEMASI',Icons.texture_rounded),
              ('frame','ÇERÇEVE',Icons.crop_square_rounded),('emoji_pack','ÇIKARTMA',Icons.emoji_emotions_rounded),('chat_fx','SOHBET EFEKTİ',Icons.chat_bubble_rounded),
              ('badge','ROZET',Icons.military_tech_rounded),('title','UNVAN',Icons.workspace_premium_rounded),('name_color','İSİM RENGİ',Icons.format_color_text_rounded),
              ('victory_fx','BİTİŞ ANİMASYONU',Icons.celebration_rounded),('spawn_fx','GİRİŞ ANİMASYONU',Icons.login_rounded),('music_kit','MÜZİK KİTİ',Icons.library_music_rounded),('sound_pack','SES',Icons.surround_sound_rounded)])
              Padding(
                padding:const EdgeInsets.only(right:6),
                child:_categoryChip(entry.$1, entry.$2, entry.$3, entry.$1=='all'?allCosmetics.length:entry.$1=='characters'?allCosmetics.where((x)=>isLiveCharacter('${x['id']}')).length:allCosmetics.where((x)=>'${x['category']}'==entry.$1).length),
              ),
          ],
        ),
      ),
      const SizedBox(height:8),
      if (cosmetics.isEmpty)
        _emptyState(Icons.check_circle_rounded, _cosmeticFilter=='all'?'Tüm mevcut kozmetikler envanterinde.':'Bu kategoride alınacak ürün kalmadı.', 'Yeni sezon kozmetikleri mağazaya geldiğinde burada görünecek.'),
      // Duyarlı ızgara: kartlar ekran genişliğine eşit bölünür, taşma/boşluk olmaz.
      if (cosmetics.isNotEmpty)
        LayoutBuilder(builder: (context, c) {
          final target = widget.compact ? 188.0 : 214.0;
          final cols = (c.maxWidth / target).floor().clamp(2, 8);
          final w = ((c.maxWidth - (cols - 1) * 8) / cols).floorToDouble();
          // Hepsi birden kurulunca mağaza kasıyordu: önce bir parti, gerisi istenince.
          final shown = cosmetics.take(_cosmeticShown).toList();
          return Column(children: [
            Wrap(spacing: 8, runSpacing: 8, children: [for (final x in shown) _cosmeticCard(x, width: w)]),
            if (cosmetics.length > shown.length)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(foregroundColor: const Color(0xFFFFE08A), side: const BorderSide(color: Color(0x88FFE08A)), shape: const StadiumBorder()),
                  onPressed: () => setState(() => _cosmeticShown += cols * 4),
                  icon: const Icon(Icons.expand_more_rounded),
                  label: Text('DAHA FAZLA GÖSTER (${cosmetics.length - shown.length})', style: const TextStyle(fontWeight: FontWeight.w900)),
                ),
              ),
          ]);
        }),
    ]);
  }

  Widget _billingCard(Map<String, dynamic> product) {
    final sku = '${product['sku'] ?? ''}';
    final play = _commerce.product(sku);
    final price = play?.price ?? 'Google Play fiyatı';
    final consumable = product['kind'] == 'consumable';
    return _card(
      width: widget.compact ? 180 : 220,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [Icon(product['premium_pass'] == true ? Icons.auto_awesome_rounded : product['diamonds'] != null && _int(product['diamonds']) > 0 ? Icons.diamond_rounded : Icons.monetization_on_rounded, color: OkeyXColors.gold, size: 22), const Spacer(), if (product['first_purchase'] == true) const _Badge('İLK ALIM')]),
        const SizedBox(height: 8),
        Text('${product['title']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 10)),
        const SizedBox(height: 4),
        Text(_grantText(product), style: const TextStyle(fontSize: 10.0, color: Colors.white54)),
        const SizedBox(height: 9),
        SizedBox(width: double.infinity, child: FilledButton(onPressed: _busy || play == null ? null : () => _purchase(sku, consumable), child: Text(play == null ? 'YAKINDA' : price, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900)))),
      ]),
    );
  }

  Widget _categoryChip(String id, String label, IconData icon, int count) {
    final selected = _cosmeticFilter == id;
    return GestureDetector(
      onTap: () => setState(() {
        _cosmeticFilter = id;
        _cosmeticShown = 16;
      }),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          gradient: selected ? const LinearGradient(colors: [Color(0xFFFFE08A), Color(0xFFE0A43A)]) : const LinearGradient(colors: [Color(0xFF2A1A55), Color(0xFF1A0F38)]),
          border: Border.all(color: selected ? const Color(0xFFFFF1B8) : OkeyXColors.gold.withValues(alpha: .35)),
          boxShadow: selected ? const [BoxShadow(color: Color(0x55FFC24A), blurRadius: 10)] : null,
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 15, color: selected ? const Color(0xFF2A1A05) : OkeyXColors.gold),
          const SizedBox(width: 5),
          Text(label, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, letterSpacing: .4, color: selected ? const Color(0xFF2A1A05) : Colors.white)),
          if (count > 0) ...[
            const SizedBox(width: 5),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), color: selected ? const Color(0x332A1A05) : const Color(0x33FFFFFF)),
              child: Text('$count', style: TextStyle(fontSize: 9, fontWeight: FontWeight.w900, color: selected ? const Color(0xFF2A1A05) : Colors.white70)),
            ),
          ],
        ]),
      ),
    );
  }

  /// Canlı karakter vitrini: solda sunucu karakter, sağda canlı (tepkilerini
  /// sırayla oynayan) karakter kartları; satın al / kullan doğrudan buradan.
  Widget _characterShowcase(List<Map<String, dynamic>> chars) {
    return Container(
      height: widget.compact ? 214 : 236,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF5A1638), Color(0xFF2A0F4A), Color(0xFF0E0726)]),
        border: Border.all(color: OkeyXColors.gold.withValues(alpha: .7), width: 1.4),
        boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 18, offset: Offset(0, 8)), BoxShadow(color: Color(0x33FFC24A), blurRadius: 18)],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(21),
        child: Row(children: [
          SizedBox(
            width: widget.compact ? 150 : 180,
            child: Stack(fit: StackFit.expand, children: [
              Positioned(left: -10, right: -10, bottom: -40, top: 6, child: Image.asset('assets/store/lobby/hostess_present.webp', fit: BoxFit.contain, alignment: Alignment.bottomCenter, errorBuilder: (_, __, ___) => const SizedBox.shrink())),
              Positioned(
                left: 12,
                top: 12,
                right: 8,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  ShaderMask(
                    shaderCallback: (r) => const LinearGradient(colors: [Color(0xFFFFF1B8), Color(0xFFFFC94A)]).createShader(r),
                    child: const Text('CANLI\nKARAKTERLER', style: TextStyle(fontFamily: OkeyXFonts.number, fontSize: 17, height: 1.05, color: Colors.white)),
                  ),
                  const SizedBox(height: 3),
                  const Text('Masada güler, düşünür,\nhediyeye tepki verir', style: TextStyle(fontSize: 9.5, color: Colors.white70, fontWeight: FontWeight.w800)),
                ]),
              ),
            ]),
          ),
          Expanded(
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(4, 12, 12, 12),
              itemCount: chars.length,
              separatorBuilder: (_, __) => const SizedBox(width: 9),
              itemBuilder: (_, i) => _characterCard(chars[i]),
            ),
          ),
        ]),
      ),
    );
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
      width: widget.compact ? 132 : 148,
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [rc.withValues(alpha: .22), const Color(0xEE140B30)]),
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
            style: FilledButton.styleFrom(padding: EdgeInsets.zero, backgroundColor: owned ? (equipped ? const Color(0xFF1F6B4F) : const Color(0xFF3A2A70)) : OkeyXColors.gold, foregroundColor: owned ? Colors.white : const Color(0xFF2A1A05)),
            onPressed: _busy || equipped ? null : () => owned ? _equip(id) : _buyCosmetic(id),
            child: FittedBox(
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                if (!owned) Icon(diamonds ? Icons.diamond_rounded : Icons.monetization_on_rounded, size: 14),
                if (!owned) const SizedBox(width: 4),
                Text(owned ? (equipped ? 'KULLANILIYOR' : 'KULLAN') : okxFormat(price), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900)),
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

  Widget _cosmeticPreview(Map<String,dynamic> item){
    final id='${item['id']}';final category='${item['category']}';final accent=_cosmeticAccentForId(id);
    Widget content;
    if(category=='rack'){
      content=Align(alignment:Alignment.center,child:Container(height:25,margin:const EdgeInsets.symmetric(horizontal:12),decoration:BoxDecoration(gradient:LinearGradient(colors:[accent.withValues(alpha:.95),accent.withValues(alpha:.42),const Color(0xFF120C22)]),borderRadius:BorderRadius.circular(8),border:Border.all(color:accent.withValues(alpha:.6))),child:Align(alignment:const Alignment(0,.48),child:Container(height:3,margin:const EdgeInsets.symmetric(horizontal:8),decoration:BoxDecoration(color:Colors.black54,borderRadius:BorderRadius.circular(9))))));
    }else if(category=='tiles'){
      content=Row(mainAxisAlignment:MainAxisAlignment.center,children:[for(final n in const [1,0,1]) Container(width:28,height:38,margin:const EdgeInsets.symmetric(horizontal:2),alignment:Alignment.center,decoration:BoxDecoration(gradient:LinearGradient(colors:[Colors.white,accent.withValues(alpha:.22)]),borderRadius:BorderRadius.circular(6),border:Border.all(color:accent.withValues(alpha:.62))),child:Text('$n',style:TextStyle(color:n==0?Colors.black:const Color(0xFFD32929),fontSize:14,fontWeight:FontWeight.w900)))]);
    }else if(category=='cloth'){
      content=Container(margin:const EdgeInsets.symmetric(horizontal:18,vertical:5),decoration:BoxDecoration(color:accent.withValues(alpha:.24),borderRadius:BorderRadius.circular(40),border:Border.all(color:accent,width:2),boxShadow:[BoxShadow(color:accent.withValues(alpha:.18),blurRadius:15)]),child:Center(child:Icon(Icons.table_restaurant_rounded,color:accent,size:22)));
    }else if(category=='frame'){
      content=Center(child:Container(width:52,height:52,decoration:BoxDecoration(shape:BoxShape.circle,border:Border.all(color:accent,width:id.contains('dragon')||id.contains('founder')?4:3),boxShadow:[BoxShadow(color:accent.withValues(alpha:.42),blurRadius:12)]),child:const Icon(Icons.person_rounded,color:Colors.white70,size:28)));
    }else if(category=='avatar'){
      final icon=id.contains('fox')||id.contains('cat')?Icons.pets_rounded:id.contains('phoenix')?Icons.local_fire_department_rounded:Icons.shield_rounded;
      content=Center(child:CircleAvatar(radius:27,backgroundColor:accent.withValues(alpha:.22),child:Icon(icon,color:accent,size:30)));
    }else if(category=='emoji_pack'){
      final set=id.contains('party')?'🥳 🎉 🔥':id.contains('cafe')?'☕ 🧿 🍀':id.contains('troll')?'😈 🤡 🩴':'💜 ⚡ ✨';
      content=Center(child:Text(set,style:const TextStyle(fontSize:21)));
    }else if(category=='sound_pack'){
      content=Center(child:Row(mainAxisSize:MainAxisSize.min,children:[for(final h in const [10.0,24.0,16.0,32.0,20.0,12.0]) Container(width:4,height:h,margin:const EdgeInsets.symmetric(horizontal:2),decoration:BoxDecoration(color:accent,borderRadius:BorderRadius.circular(5)))]));
    }else if(category=='music_kit'){
      content=Center(child:Stack(alignment:Alignment.center,children:[Icon(Icons.album_rounded,color:accent.withValues(alpha:.55),size:58),const Icon(Icons.music_note_rounded,color:Colors.white,size:25)]));
    }else if(category=='victory_fx'){
      content=Center(child:Text(id.contains('rose')?'🌹 ✨ 🌹':id.contains('ice')?'❄ ✦ ❄':id.contains('ember')?'🔥 ✦ 🔥':id.contains('crown')?'♛ ✨ ♛':'✦ ✨ ✦',style:TextStyle(fontSize:22,color:accent)));
    }else if(category=='spawn_fx'){
      content=Center(child:Icon(id.contains('fire')?Icons.local_fire_department_rounded:id.contains('lightning')?Icons.bolt_rounded:Icons.login_rounded,size:52,color:accent));
    }else if(category=='title'){
      content=Center(child:Container(padding:const EdgeInsets.symmetric(horizontal:12,vertical:7),decoration:BoxDecoration(color:accent.withValues(alpha:.12),borderRadius:BorderRadius.circular(10),border:Border.all(color:accent.withValues(alpha:.42))),child:Row(mainAxisSize:MainAxisSize.min,children:[Icon(Icons.workspace_premium_rounded,color:accent,size:15),const SizedBox(width:5),Text('${item['name']}'.toUpperCase(),style:TextStyle(fontSize:9.5,color:accent,fontWeight:FontWeight.w900))])));
    }else{content=Center(child:_cosmeticIcon(category));}
    return Container(height:68,width:double.infinity,decoration:BoxDecoration(color:Colors.black.withValues(alpha:.16),borderRadius:BorderRadius.circular(13),border:Border.all(color:Colors.white10)),child:content);
  }

  Color _cosmeticAccentForId(String id){
    if(id.contains('gold')||id.contains('royal')||id.contains('crown'))return OkeyXColors.gold;
    if(id.contains('sakura')||id.contains('rose'))return const Color(0xFFFF9AB8);
    if(id.contains('ice'))return const Color(0xFF9DEBFF);
    if(id.contains('ember')||id.contains('phoenix'))return const Color(0xFFFF8D58);
    if(id.contains('neon')||id.contains('bosphorus'))return OkeyXColors.cyan;
    if(id.contains('obsidian')||id.contains('carbon'))return const Color(0xFF9DA8B4);
    if(id.contains('midnight')||id.contains('tokyo'))return const Color(0xFFAFDBC1);
    return OkeyXColors.mint;
  }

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
        _titleWidget('ENVANTER'),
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
                  gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF2A1A5C), Color(0xFF160D33)]),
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

  /// AYRICALIKLAR: VIP (kalıcı, harcamaya göre seviye) ve ELITE (aylık üyelik)
  /// iki ayrı kart. Hangisinin ne verdiği, bugün ne alındığı açıkça görünür.
  Widget _vip() {
    final vip = _map(_hub['vip']);
    final elite = _map(_hub['elite_member']);
    final level = _int(vip['level']);
    final accent = _vipAccent(level);
    final eliteOn = elite['active'] == true;
    final vipCard = _privCard(
      accent: accent,
      icon: Icons.workspace_premium_rounded,
      title: level > 0 ? 'VIP $level' : 'VIP',
      badge: level > 0 ? ('${vip['tier'] ?? ''}'.isEmpty ? _vipTierName(level) : '${vip['tier']}'.toUpperCase()) : 'KALICI',
      subtitle: level == 0
          ? 'İlk alışverişinle VIP 1 açılır ve hiç düşmez.'
          : _int(vip['next_threshold_points']) > 0
              ? 'Sonraki VIP seviyesine ${_compact(_int(vip['points_to_next']))} puan'
              : 'En üst VIP seviyesindesin.',
      progress: (vip['progress'] is num ? (vip['progress'] as num).toDouble() : 0.0),
      perks: const [
        ('Günlük VIP bonusu', 'Seviyen arttıkça büyür'),
        ('Reklamsız oyun', 'VIP 1 ve üstü'),
        ('VIP rozeti ve isim rengi', 'Masada ve profilde'),
        ('Kalıcı seviye', 'Toplam alışverişine göre yükselir, düşmez'),
      ],
      button: FilledButton.icon(
        onPressed: level == 0 || vip['daily_claimed'] == true || _busy ? null : _claimVip,
        icon: const Icon(Icons.card_giftcard_rounded, size: 16),
        label: Text(level == 0 ? 'VIP 1 GEREKLİ' : vip['daily_claimed'] == true ? 'BUGÜN ALINDI' : 'GÜNLÜK VIP BONUSU', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w900)),
      ),
    );
    final eliteCard = _privCard(
      accent: const Color(0xFFB48CFF),
      icon: Icons.diamond_rounded,
      title: 'ELITE',
      badge: eliteOn ? '${_int(elite['days_left'])} GÜN KALDI' : 'AYLIK ÜYELİK',
      subtitle: eliteOn ? 'Üyeliğin aktif • ${_int(elite['months'])}. ay' : '30 günlük üyelik. VIP seviyenden bağımsızdır.',
      progress: eliteOn ? (_int(elite['days_left']) / 30).clamp(0.0, 1.0).toDouble() : 0.0,
      perks: [for (final p in _list(elite['perks']).map(_map)) ('${p['title']}', '${p['detail']}')],
      button: eliteOn
          ? FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFFB48CFF), foregroundColor: const Color(0xFF1C1030)),
              onPressed: elite['daily_claimed'] == true || _busy ? null : _claimElite,
              icon: const Icon(Icons.redeem_rounded, size: 16),
              label: Text(elite['daily_claimed'] == true ? 'BUGÜN ALINDI' : 'ELITE SANDIĞINI AÇ', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w900)),
            )
          : FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFFB48CFF), foregroundColor: const Color(0xFF1C1030)),
              onPressed: _busy ? null : () => unawaited(_purchase('${elite['sku'] ?? 'okeyx.elite.monthly'}', false)),
              icon: const Icon(Icons.diamond_rounded, size: 16),
              label: Text('ELITE OL • ${_commerce.product('${elite['sku'] ?? 'okeyx.elite.monthly'}')?.price ?? '30 GÜN'}', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w900)),
            ),
    );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _title('AYRICALIKLAR'),
      LayoutBuilder(builder: (context, c) => c.maxWidth > 640
          ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: vipCard), const SizedBox(width: 10), Expanded(child: eliteCard)])
          : Column(children: [vipCard, const SizedBox(height: 10), eliteCard])),
      const SizedBox(height: 8),
      const Text('VIP ve ELITE oyun kurallarında hiçbir avantaj sağlamaz; yalnız ödül, görünüm ve kolaylık verir.', style: TextStyle(fontSize: 10.5, color: Colors.white54)),
    ]);
  }

  Widget _privCard({required Color accent, required IconData icon, required String title, required String badge, required String subtitle, required double progress, required List<(String, String)> perks, required Widget button}) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [accent.withValues(alpha: .22), const Color(0xFF150D2A), const Color(0xFF0F0A1E)]),
          border: Border.all(color: accent.withValues(alpha: .55), width: 1.4),
          boxShadow: [BoxShadow(color: accent.withValues(alpha: .18), blurRadius: 22)],
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            TweenAnimationBuilder<double>(
              tween: Tween(begin: .6, end: 1),
              duration: const Duration(milliseconds: 900),
              curve: Curves.elasticOut,
              builder: (_, k, child) => Transform.scale(scale: k, child: child),
              child: Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(shape: BoxShape.circle, gradient: RadialGradient(colors: [accent, accent.withValues(alpha: .35)]), boxShadow: [BoxShadow(color: accent.withValues(alpha: .5), blurRadius: 16)]),
                child: Icon(icon, color: const Color(0xFF160E2D), size: 28),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: accent, letterSpacing: 1)),
              Text(subtitle, style: const TextStyle(fontSize: 10, color: Colors.white70)),
            ])),
            _Badge(badge),
          ]),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: progress.clamp(0.0, 1.0)),
              duration: const Duration(milliseconds: 900),
              curve: Curves.easeOutCubic,
              builder: (_, v, __) => LinearProgressIndicator(value: v, minHeight: 7, backgroundColor: Colors.white10, valueColor: AlwaysStoppedAnimation(accent)),
            ),
          ),
          const SizedBox(height: 10),
          for (final p in perks)
            Padding(
              padding: const EdgeInsets.only(bottom: 5),
              child: Row(children: [
                Icon(Icons.check_circle_rounded, size: 15, color: accent),
                const SizedBox(width: 7),
                Expanded(child: Text.rich(TextSpan(children: [
                  TextSpan(text: p.$1, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 11)),
                  TextSpan(text: '  ${p.$2}', style: const TextStyle(fontSize: 10, color: Colors.white54)),
                ]))),
              ]),
            ),
          const SizedBox(height: 6),
          SizedBox(width: double.infinity, height: 40, child: button),
        ]),
      );

  Future<void> _claimElite() => _run(() async {
        final out = await widget.api.claimEliteDaily();
        if (out['ok'] == true) {
          final r = _map(out['reward']);
          _toast('ELITE sandığı: +${_compact(_int(r['coins']))} altın • +${_compact(_int(r['salon_chips']))} salon jetonu • +${_int(r['tickets'])} bilet');
          unawaited(GameAudio.sfx('coin_shower', enabled: widget.soundEnabled, volume: .8));
        } else {
          _toast('${out['code'] ?? 'Alınamadı'}' == 'already_claimed' ? 'Bugünkü ELITE sandığını aldın.' : 'ELITE üyelik gerekli.');
        }
        await _load();
        widget.onWalletChanged?.call();
      });

  Widget _pass() {
    final pass = _map(_hub['pass']);
    final tasks = _list(pass['tasks']).map(_map).toList();
    final level = _int(pass['level']);
    final maxLevel = _int(pass['max_level']);
    final premiumActive = pass['premium'] == true;
    final claimedFree = _list(pass['claimed_free']).map(_int).toSet();
    final claimedPremium = _list(pass['claimed_premium']).map(_int).toSet();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        _titleWidget('${pass['title'] ?? 'OKEY PASS'}'),
        const Spacer(),
        _Badge(premiumActive ? 'PREMIUM AKTİF' : 'ÜCRETSİZ'),
      ]),
      const SizedBox(height: 7),
      if (!premiumActive) ...[
        Container(
          width:double.infinity,
          padding:const EdgeInsets.all(12),
          decoration:BoxDecoration(gradient:const LinearGradient(colors:[Color(0xFF332165),Color(0xFF8A5B1D),Color(0xFF1C1236)]),borderRadius:BorderRadius.circular(16),border:Border.all(color:OkeyXColors.gold.withValues(alpha:.72))),
          child:Row(children:[
            const Icon(Icons.workspace_premium_rounded,color:OkeyXColors.gold,size:34),const SizedBox(width:10),
            const Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('OKEY PASS PREMIUM',style:TextStyle(fontSize:12,fontWeight:FontWeight.w900)),SizedBox(height:3),Text('Premium ödül yolunu aç • kazandığın seviyelerde iki ödülü birden topla.',maxLines:2,style:TextStyle(fontSize:10.0,color:Colors.white70))])),
            const SizedBox(width:8),
            FilledButton(onPressed:_busy?null:()=>_purchase('okeyx.pass.s1',false),child:const Text("PASS'I AÇ\n₺149,90",textAlign:TextAlign.center,style:TextStyle(fontSize:10.0,fontWeight:FontWeight.w900))),
          ]),
        ),
        const SizedBox(height:8),
      ] else ...[
        Container(width:double.infinity,padding:const EdgeInsets.symmetric(horizontal:10,vertical:8),decoration:BoxDecoration(color:OkeyXColors.gold.withValues(alpha:.10),borderRadius:BorderRadius.circular(12),border:Border.all(color:OkeyXColors.gold.withValues(alpha:.32))),child:const Row(children:[Icon(Icons.verified_rounded,color:OkeyXColors.gold,size:17),SizedBox(width:7),Text('Premium ödül yolu açık',style:TextStyle(fontSize:10.5,fontWeight:FontWeight.w900))])),
        const SizedBox(height:8),
      ],
      _card(width: double.infinity, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text('SEVİYE $level / $maxLevel', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900)),
          const Spacer(),
          Text('${_int(pass['points'])} PASS XP', style: const TextStyle(fontSize: 10.5, color: OkeyXColors.gold)),
        ]),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: LinearProgressIndicator(
            value: ((_int(pass['points']) % (_int(pass['level_points']) == 0 ? 1 : _int(pass['level_points']))) / (_int(pass['level_points']) == 0 ? 1 : _int(pass['level_points']))).clamp(0.0, 1.0).toDouble(),
            minHeight: 7,
            backgroundColor: Colors.white10,
            valueColor: const AlwaysStoppedAnimation(Color(0xFFB0DBC1)),
          ),
        ),
      ])),
      const SizedBox(height: 9),
      _title('PASS GÖREVLERİ'),
      ...tasks.map((task) => Container(
        margin: const EdgeInsets.only(bottom: 6),
        child: _card(
          width: double.infinity,
          child: Row(children: [
            Icon(task['complete'] == true ? Icons.task_alt_rounded : Icons.pending_actions_rounded, color: task['complete'] == true ? OkeyXColors.mint : Colors.white38, size: 19),
            const SizedBox(width: 8),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${task['title']}', style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900)),
              Text('${_int(task['progress'])}/${_int(task['target'])} • +${_int(task['points'])} Pass XP', style: const TextStyle(fontSize: 9.5, color: Colors.white54)),
            ])),
            FilledButton.tonal(
              onPressed: task['complete'] == true && task['claimed'] != true && !_busy ? () => _claimPassTask('${task['id']}') : null,
              child: Text(task['claimed'] == true ? 'ALINDI' : 'AL', style: const TextStyle(fontSize: 9.5)),
            ),
          ]),
        ),
      )),
      const SizedBox(height: 6),
      Row(children: [
        _titleWidget('SEZON ÖDÜLLERİ'),
        const Spacer(),
        const Text('Ücretsiz + Premium ödül yolu', style: TextStyle(fontSize: 9.5, color: Colors.white54)),
      ]),
      const SizedBox(height: 6),
      SizedBox(
        height: 232,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: maxLevel,
          separatorBuilder: (_, __) => const SizedBox(width: 6),
          itemBuilder: (_, i) {
            final n = i + 1;
            final free = _map(_map(pass['free_rewards'])['$n']);
            final premium = _map(_map(pass['premium_rewards'])['$n']);
            final unlocked = n <= level;
            return Container(
              width: 152,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: unlocked ? const Color(0xCC251849) : const Color(0xAA130D26),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: unlocked ? OkeyXColors.gold.withValues(alpha: .42) : Colors.white10),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Text('LV $n', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, color: unlocked ? Colors.white : Colors.white38)),
                  const Spacer(),
                  Icon(unlocked ? Icons.lock_open_rounded : Icons.lock_rounded, size: 12, color: unlocked ? OkeyXColors.mint : Colors.white24),
                ]),
                const SizedBox(height: 6),
                _passRewardLane(
                  label: 'ÜCRETSİZ',
                  reward: free,
                  unlocked: unlocked,
                  claimed: claimedFree.contains(n),
                  enabled: true,
                  onClaim: free.isEmpty || !unlocked || claimedFree.contains(n) || _busy ? null : () => _claimPassLevel(n, false),
                ),
                const SizedBox(height: 5),
                _passRewardLane(
                  label: 'PREMIUM',
                  reward: premium,
                  unlocked: unlocked,
                  claimed: claimedPremium.contains(n),
                  enabled: premiumActive,
                  onClaim: premium.isEmpty || !unlocked || !premiumActive || claimedPremium.contains(n) || _busy ? null : () => _claimPassLevel(n, true),
                ),
              ]),
            );
          },
        ),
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

  Widget _passRewardLane({
    required String label,
    required Map<String, dynamic> reward,
    required bool unlocked,
    required bool claimed,
    required bool enabled,
    required VoidCallback? onClaim,
  }) {
    final hasReward = reward.isNotEmpty;
    final locked = !unlocked || !enabled;
    return Container(
      padding: const EdgeInsets.all(7),
      decoration: BoxDecoration(
        color: label == 'PREMIUM' ? OkeyXColors.gold.withValues(alpha: .06) : Colors.white.withValues(alpha: .035),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: label == 'PREMIUM' ? OkeyXColors.gold.withValues(alpha: .18) : Colors.white10),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: TextStyle(fontSize: 10.5, color: label == 'PREMIUM' ? OkeyXColors.gold : OkeyXColors.mint, fontWeight: FontWeight.w900)),
        const SizedBox(height: 2),
        Row(children: [
          Icon(_rewardIcon(reward), size: 12, color: locked ? Colors.white24 : Colors.white70),
          const SizedBox(width: 3),
          Expanded(child: Text(hasReward ? _rewardText(reward) : '—', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: locked ? Colors.white24 : Colors.white70))),
        ]),
        if (hasReward) ...[
          const SizedBox(height: 3),
          SizedBox(
            height: 27,
            width: double.infinity,
            child: TextButton(
              onPressed: onClaim,
              child: Text(claimed ? 'ALINDI' : !enabled ? 'PREMIUM' : unlocked ? 'AL' : 'KİLİTLİ', style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900)),
            ),
          ),
        ],
      ]),
    );
  }

  IconData _rewardIcon(Map<String, dynamic> reward) {
    if (reward['item'] != null) return Icons.auto_awesome_rounded;
    if (_int(reward['diamonds']) > 0) return Icons.diamond_rounded;
    if (_int(reward['tickets']) > 0) return Icons.confirmation_number_rounded;
    return Icons.monetization_on_rounded;
  }

  Widget _emptyState(IconData icon, String title, String subtitle) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: const Color(0x881D1339), borderRadius: BorderRadius.circular(16), border: Border.all(color: Colors.white10)),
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

  Color _vipAccent(int level) => level >= 200
      ? const Color(0xFFFF8FD8)
      : level >= 100
          ? const Color(0xFFB0DBC1)
          : level >= 50
              ? const Color(0xFF7EE8FF)
              : level >= 10
                  ? OkeyXColors.gold
                  : level > 0
                      ? const Color(0xFFCF8E5B)
                      : OkeyXColors.mint;

  String _vipTierName(int level) => level >= 200
      ? 'EFSANE'
      : level >= 100
          ? 'KRALİYET'
          : level >= 50
              ? 'ELMAS'
              : level >= 10
                  ? 'ALTIN'
                  : level > 0
                      ? 'BRONZ'
                      : 'BAŞLANGIÇ';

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
        _toast(out['ok'] == true ? 'VIP günlük bonusu alındı.' : 'Bugünkü VIP bonusu zaten alındı.');
        if (out['ok'] == true) { unawaited(GameAudio.sfx('coin_count', enabled: widget.soundEnabled, volume: .84)); Future<void>.delayed(const Duration(milliseconds: 120), () => unawaited(GameAudio.sfx('reward', enabled: widget.soundEnabled, volume: .78))); }
        await _load(); widget.onWalletChanged?.call();
      });

  Future<void> _claimPassTask(String id) => _run(() async {
        final out = await widget.api.claimPassTask(id);
        _toast(out['ok'] == true ? '+${_int(out['points'])} Pass XP' : '${out['code']}');
        if (out['ok'] == true) unawaited(GameAudio.sfx('reward', enabled: widget.soundEnabled, volume: .74));
        await _load();
      });

  Future<void> _claimPassLevel(int level, bool premium) => _run(() async {
        final out = await widget.api.claimPassLevel(level, premium: premium);
        _toast(out['ok'] == true ? 'Sezon ödülü alındı.' : '${out['code']}');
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

  /// Ödüllü reklam şeridi (madde 24F): altın her zaman, elmas yalnız panelden
  /// miktar verildiyse görünür. Ödül sunucuda Google doğrulamasından sonra verilir.
  Widget _rewardedAdStrip(Map<String, dynamic> ads) {
    final used = _int(ads['rewarded_claims']);
    final limit = _int(ads['rewarded_daily_limit']);
    final can = ads['can_rewarded'] == true;
    final diamonds = _int(ads['diamond_amount']);
    final left = (limit - used).clamp(0, 999);
    Widget btn(String label, IconData icon, Color color, String kind) => Expanded(
          child: FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: color.withValues(alpha: .18), foregroundColor: Colors.white, side: BorderSide(color: color.withValues(alpha: .6)), padding: const EdgeInsets.symmetric(vertical: 10)),
            onPressed: can && !_busy ? () => unawaited(_rewardAd(kind)) : null,
            icon: Icon(icon, color: color, size: 18),
            label: Text(label, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 12)),
          ),
        );
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: const LinearGradient(colors: [Color(0xFF123126), Color(0xFF0D2219)]),
        border: Border.all(color: OkeyXColors.gold.withValues(alpha: .35)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.ondemand_video_rounded, color: OkeyXColors.gold, size: 20),
          const SizedBox(width: 7),
          const Expanded(child: Text('REKLAM İZLE, ÖDÜL KAZAN', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13))),
          Text(can ? 'Bugün $left hak' : (left == 0 ? 'Yarın yenilenir' : 'Biraz bekle'), style: const TextStyle(color: Colors.white60, fontSize: 11, fontWeight: FontWeight.w800)),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          btn('+${_compact(_int(ads['coin_amount']))} ALTIN', Icons.monetization_on_rounded, OkeyXColors.gold, 'coins'),
          if (diamonds > 0) ...[const SizedBox(width: 8), btn('+$diamonds ELMAS', Icons.diamond_rounded, OkeyXColors.cyan, 'diamonds')],
        ]),
      ]),
    );
  }

  Future<void> _rewardAd(String kind) => _run(() async {
        final out = await _ads.showRewarded(widget.api, rewardKind: kind);
        final code = '${out['code'] ?? ''}';
        _toast(out['ok'] == true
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

  void _toast(String text) {
    if (!mounted) return;
    setState(() => _status = text);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 2)));
  }

  Widget _card({required double width, required Widget child}) => SizedBox(width: width, child: OkxPanel(radius: 16, padding: const EdgeInsets.all(11), child: child));
  Widget _title(String text) => Padding(padding: const EdgeInsets.only(bottom: 6), child: _titleWidget(text));
  Widget _titleWidget(String text) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 4, height: 16, decoration: BoxDecoration(borderRadius: BorderRadius.circular(2), gradient: okxGoldRim)),
        const SizedBox(width: 7),
        Text(text, style: const TextStyle(fontSize: 12.5, color: Color(0xFFFFE08A), fontWeight: FontWeight.w900, letterSpacing: 1.2)),
      ]);
  Widget _cosmeticIcon(String category) => Container(width: 36, height: 36, decoration: BoxDecoration(color: OkeyXColors.mint.withValues(alpha: .09), borderRadius: BorderRadius.circular(11)), child: Icon(switch (category) { 'rack' => Icons.horizontal_rule_rounded, 'tiles' => Icons.grid_view_rounded, 'cloth' => Icons.texture_rounded, 'frame' => Icons.crop_square_rounded, 'avatar' => Icons.face_rounded, 'emoji_pack' => Icons.emoji_emotions_rounded, 'sound_pack' => Icons.surround_sound_rounded, 'music_kit' => Icons.library_music_rounded, 'victory_fx' => Icons.celebration_rounded, 'spawn_fx' => Icons.login_rounded, 'title' => Icons.workspace_premium_rounded, _ => Icons.auto_awesome_rounded }, color: OkeyXColors.mint, size: 20));

  String _grantText(Map<String, dynamic> p) {
    final bits = <String>[];
    if (_int(p['coins']) > 0) bits.add('${_compact(_int(p['coins']))} altın');
    if (_int(p['diamonds']) > 0) bits.add('${_int(p['diamonds'])} elmas');
    if (_int(p['tickets']) > 0) bits.add('${_int(p['tickets'])} bilet');
    final vouchers = _map(p['slot_vouchers']);
    final voucherCount = vouchers.values.fold<int>(0, (sum, value) => sum + _int(value));
    if (voucherCount > 0) bits.add('$voucherCount Oyun Bileti');
    if (p['premium_pass'] == true) bits.add('Premium Pass');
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

  String _moneyMinor(int v) => v <= 0 ? '—' : '₺${(v / 100).toStringAsFixed(2).replaceAll('.', ',')}';
  static int _int(dynamic v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;
  static Map<String, dynamic> _map(dynamic v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
  static List<dynamic> _list(dynamic v) => v is List ? v : const [];
}

class _Badge extends StatelessWidget {
  final String text;
  const _Badge(this.text);
  @override
  Widget build(BuildContext context) => Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3), decoration: BoxDecoration(gradient: purpleGradient, borderRadius: BorderRadius.circular(99), border: Border.all(color: const Color(0xFFFFD86B), width: 1.2)), child: Text(text, style: const TextStyle(fontSize: 10, color: Colors.white, fontWeight: FontWeight.w900)));
}

/// AdMob yükleme hatasını oyuncuya anlaşılır söyler; destek için kodu da yazar.
String adLoadFailedMessage(String detail) {
  final code = int.tryParse(RegExp(r'code: ?(-?\d+)').firstMatch(detail)?.group(1) ?? '');
  return switch (code) {
    3 => 'Google şu an gösterilecek reklam göndermedi (kod 3). Biraz sonra tekrar dene.',
    2 => 'Reklam için internet bağlantısı kurulamadı (kod 2).',
    null => 'Şu an reklam yüklenemedi. Biraz sonra tekrar dene.',
    _ => 'Şu an reklam yüklenemedi (kod $code). Biraz sonra tekrar dene.',
  };
}
