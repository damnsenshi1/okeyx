import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../widgets/okx_kit.dart';
import '../../widgets/okx_ds.dart';
import '../../design/okx_assets.dart';
import 'package:flutter/services.dart';

import '../../core/app_theme.dart';
import '../../core/game_audio.dart';
import '../lobby/lobby_api.dart';
import 'neighbor_help_sheet.dart';
import 'fun_art.dart';
import 'fun_fx.dart';
import 'mascot_poses.dart';

/// Eğlence Köyü: evcil dost (kedi/köpek) + çiftlik + mama/yem ekonomisi.
///
/// Döngü: mama/yem → (her gün ücretsiz 3+3, maç sonu, slot, mağaza)
///   • Evcil dost mama ile beslenir; tok dost her gün ALTIN getirir, seviye atlar
///     ve masada avatarının yanında oturur.
///   • Çiftlik: buğday/mısır ek → hasatta YEM; tavuk/inek yemle beslenir →
///     yumurta/süt → SALON JETONU.
/// Bütün hesap sunucuda; ekran yalnız durumu gösterir ve eylem gönderir.
class FunVillageScreen extends StatefulWidget {
  const FunVillageScreen({super.key, required this.api, this.soundEnabled = true, this.onWalletChanged, this.friends = const [], this.initialTab = 0});
  final LobbyApiClient api;
  final bool soundEnabled;
  final VoidCallback? onWalletChanged;
  final List<Map<String, dynamic>> friends;
  final int initialTab;

  @override
  State<FunVillageScreen> createState() => _FunVillageScreenState();
}

Map<String, dynamic> _m(dynamic v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
List<dynamic> _l(dynamic v) => v is List ? v : const [];
int _i(dynamic v, {int fallback = 0}) => v is int ? v : v is num ? v.toInt() : int.tryParse('$v') ?? fallback;
double _d(dynamic v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;

String _money(int v) => okxShort(v);

String _dur(int s) {
  if (s <= 0) return 'HAZIR';
  if (s < 60) return '$s sn';
  if (s < 3600) return '${s ~/ 60} dk';
  final h = s ~/ 3600, m = (s % 3600) ~/ 60;
  return m > 0 ? '$h sa $m dk' : '$h sa';
}

String _err(String code) => switch (code) {
      'pet_cooldown' => 'Biraz bekle, dostun daha yeni ilgilendi.',
      'already_claimed' => 'Bugünkü ödülü zaten aldın.',
      'insufficient_coins' => 'Yeterli altının yok.',
      'plot_busy' => 'Bu tarla dolu.',
      'nothing_ready' => 'Toplanacak ürün yok.',
      'already_watered' => 'Bu tarla zaten sulandı.',
      'already_helped_today' => 'Bu arkadaşına bugün zaten yardım ettin.',
      'nothing_to_help' => 'Komşunun şu an yardıma ihtiyacı yok; biraz sonra tekrar bak.',
      'friends_only' => 'Yalnız arkadaşlarının çiftliğine yardım edebilirsin.',
      'animal_max' => 'Bu hayvandan en fazla sayıya ulaştın.',
      'plot_max' => 'Bütün tarlalar açık.',
      'help_daily_limit' => 'Bugünkü yardım hakkın doldu.',
      'no_pet_food' => 'Maman bitti! Mağazadan al ya da maç oynayarak kazan.',
      'no_feed' => 'Yemin bitti! Buğday/mısır hasat et ya da mağazadan al.',
      'animal_not_hungry' => 'Hayvanların tok.',
      'food_full' => 'Ambarın dolu.',
      'food_pack_invalid' => 'Bu paket artık yok.',
      _ => 'İşlem tamamlanamadı.',
    };

(int, double) _petProgress(int xp) {
  var lvl = 1, need = 120, left = xp;
  while (left >= need && lvl < 50) {
    left -= need;
    lvl++;
    need = 120 + (lvl - 1) * 40;
  }
  return (lvl, (left / need).clamp(0.0, 1.0));
}

/// Ekranda geçici efekt (parçacık / yükselen yazı), alana göre kesir konumlu.
class _Fx {
  _Fx(this.area, this.pos, this.child, this.size);
  final String area; // 'stage' | 'farm' | 'top'
  final Offset pos; // 0..1
  final Widget child;
  final Size size;
  final Key key = UniqueKey();
}

/// Sulama kabı animasyonu: süzülerek gelir, 1 sn eğik durup su döker, gider.
class _WateringCanFx extends StatefulWidget {
  const _WateringCanFx();
  @override
  State<_WateringCanFx> createState() => _WateringCanFxState();
}

class _WateringCanFxState extends State<_WateringCanFx> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600))..forward();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (context, child) {
          final t = _c.value;
          final inT = Curves.easeOutBack.transform((t / .2).clamp(0.0, 1.0));
          final out = ((t - .82) / .18).clamp(0.0, 1.0);
          final tilt = t < .2 ? 0.0 : (t < .3 ? (t - .2) / .1 : (t > .8 ? 1 - (t - .8) / .2 : 1.0));
          final wobble = t > .3 && t < .8 ? math.sin(t * math.pi * 14) * .03 : 0.0;
          return Opacity(
            opacity: (1 - out).clamp(0.0, 1.0),
            child: Transform.translate(
              offset: Offset(-30 * (1 - inT), -20 * (1 - inT) - 10 * out),
              child: Transform.rotate(angle: .55 * tilt + wobble, alignment: Alignment.center, child: child),
            ),
          );
        },
        child: const FunArt('watering_can', size: 110),
      );
}

const _cardBg = Color(0xE6122019);
const _gold = Color(0xFFFFD86A);
const _mint = Color(0xFF6CF2B4);
const _violet = Color(0xFFC6A8FF);

// Çiftlik sahnesindeki 9 tarlanın (sol, üst, sağ, alt) kesirleri: görsele göre ölçüldü.
const _plotRects = <List<double>>[
  [.2243, .3103, .4067, .4516], [.4169, .3103, .5861, .4516], [.5981, .3103, .7835, .4516],
  [.1722, .4697, .3917, .6408], [.3989, .4697, .6112, .6408], [.6178, .4697, .8373, .6408],
  [.1029, .6567, .3660, .8927], [.3738, .6567, .6292, .8927], [.6382, .6567, .8959, .8927],
];
// Hayvan yerleri (merkez x, ayak y). Her hayvanın kendi şeridi var, gövdeler
// üst üste binmez: tavuklar kümesin altında sağ kenarda kademeli, inekler ahırın
// yanında biri arkada (küçük) biri önde. Çizim sırası ayak y'sine göre (öndeki üstte).
const _chickenSpots = <Offset>[Offset(.947, .555), Offset(.968, .725), Offset(.944, .895)];
const _cowSpots = <Offset>[Offset(.098, .575), Offset(.058, .985)];
const _sceneAspect = 1672 / 941;

class _FunVillageScreenState extends State<FunVillageScreen> with TickerProviderStateMixin {
  late int _tab = widget.initialTab.clamp(0, 1);
  late final AnimationController _clock = AnimationController(vsync: this, duration: const Duration(seconds: 8))..repeat();
  Map<String, dynamic> _pets = const {};
  Map<String, dynamic> _farm = const {};
  Map<String, dynamic> _food = const {};
  // Çiftlik hayvanı kısa animasyonları: id -> (eat|joy|talk, başlangıç).
  final Map<String, (String, DateTime)> _animalFx = {};
  void _animalAct(Object? id, String act) => setState(() => _animalFx['$id'] = (act, DateTime.now()));
  String _petKind = '';
  bool _busy = false;
  bool _loaded = false;
  Timer? _tick;
  int _since = 0; // son yüklemeden beri geçen saniye (geri sayımlar için)
  final List<_Fx> _fx = [];
  // Evcil dost sahnesi tetikleyicisi
  String _stageAction = '';
  int _stageKey = 0;
  DateTime _lastTouch = DateTime.now();

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _since++);
      if (_since % 30 == 0) unawaited(_load(silent: true));
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    _clock.dispose();
    super.dispose();
  }

  // ───────────────────────── veri ─────────────────────────
  Future<void> _load({bool silent = false}) async {
    try {
      final r = await Future.wait([widget.api.pets(), widget.api.farm()]);
      if (!mounted) return;
      setState(() {
        _pets = r[0];
        _farm = r[1];
        final f = _m(r[1]['food']).isNotEmpty ? _m(r[1]['food']) : _m(r[0]['food']);
        if (f.isNotEmpty) _food = f;
        _since = 0;
        _loaded = true;
        final kinds = _l(_pets['pets']).map((p) => '${_m(p)['kind']}').toList();
        if (!kinds.contains(_petKind)) _petKind = kinds.isNotEmpty ? kinds.first : '';
      });
    } catch (_) {
      if (mounted) setState(() => _loaded = true);
      if (!silent) _toast('Bağlantı kurulamadı.');
    }
  }

  void _takeFood(Map<String, dynamic> out) {
    final f = _m(out['food']);
    if (f.isNotEmpty) setState(() => _food = f);
  }

  int get _petFood => _i(_m(_food['inventory'])['pet_food']);
  int get _feed => _i(_m(_food['inventory'])['feed']);
  bool get _freeReady => _food.isNotEmpty && _food['free_claimed'] != true;
  bool get _night {
    final h = DateTime.now().hour;
    return h >= 23 || h < 7;
  }

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text), behavior: SnackBarBehavior.floating, duration: const Duration(milliseconds: 1900)));
  }

  void _sfx(String name, [double v = .7]) => unawaited(GameAudio.sfx(name, enabled: widget.soundEnabled, volume: v));

  Future<Map<String, dynamic>?> _run(Future<Map<String, dynamic>> Function() call) async {
    if (_busy) return null;
    setState(() => _busy = true);
    try {
      final out = await call();
      _takeFood(out);
      if (out['ok'] != true) {
        final code = '${out['code'] ?? ''}';
        _toast(_err(code));
        if (code == 'no_pet_food' || code == 'no_feed') unawaited(_openShop());
        return null;
      }
      return out;
    } catch (_) {
      _toast('Bağlantı kurulamadı.');
      return null;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _addFx(String area, Offset pos, Widget child, {Size size = const Size(160, 160)}) {
    final fx = _Fx(area, pos, child, size);
    setState(() => _fx.add(fx));
    Future<void>.delayed(const Duration(milliseconds: 1700), () {
      if (mounted) setState(() => _fx.remove(fx));
    });
  }

  void _particles(String area, Offset pos, String kind, {int count = 14, double size = 170}) =>
      _addFx(area, pos, FunParticles(kind: kind, count: count), size: Size(size, size));

  void _floater(String area, Offset pos, String text, {Color color = _gold, String? icon}) =>
      _addFx(area, pos, FunFloater(text: text, color: color, icon: icon), size: const Size(260, 60));

  List<Widget> _fxLayer(String area, Size box) => [
        for (final f in _fx.where((x) => x.area == area))
          Positioned(
            key: f.key,
            left: f.pos.dx * box.width - f.size.width / 2,
            top: f.pos.dy * box.height - f.size.height / 2,
            width: f.size.width,
            height: f.size.height,
            child: Center(child: f.child),
          ),
      ];

  // ───────────────────────── mama / yem ─────────────────────────
  Future<void> _claimFree() async {
    final out = await _run(() => widget.api.claimFreeFood());
    if (out == null) return;
    HapticFeedback.mediumImpact();
    _sfx('chest_open', .8);
    final got = _m(out['got']);
    _particles('top', const Offset(.5, .5), 'sparkles', count: 18, size: 220);
    _floater('top', const Offset(.42, .9), '+${_i(got['pet_food'])}', icon: 'pet_food');
    Future<void>.delayed(const Duration(milliseconds: 220), () {
      if (mounted) _floater('top', const Offset(.58, .9), '+${_i(got['feed'])}', icon: 'feed');
    });
  }

  Future<void> _openShop() async {
    final packs = _l(_food['shop']).map(_m).toList();
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF1E0B45),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (sheet) => StatefulBuilder(
        builder: (sheet, setSheet) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                const Text('MAMA & YEM PAZARI', style: TextStyle(fontFamily: OkeyXFonts.number, fontSize: 18, color: _gold, letterSpacing: 1)),
                const Spacer(),
                _countPill('pet_food', _petFood),
                const SizedBox(width: 6),
                _countPill('feed', _feed),
              ]),
              const SizedBox(height: 4),
              const Text(
                'Her gün 3 mama + 3 yem hediye • Biten her maç +1 mama (kazanırsan +1 yem) • Slotta mama/yem düşebilir • Buğday ve mısır hasadı yem verir',
                style: TextStyle(fontSize: 11, color: OkeyXColors.muted, height: 1.3),
              ),
              const SizedBox(height: 12),
              Row(children: [
                for (final p in packs)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: _packCard(p, () async {
                        Navigator.of(sheet).pop();
                        final out = await _run(() => widget.api.buyFood('${p['id']}'));
                        if (out == null) return;
                        HapticFeedback.lightImpact();
                        _sfx('coin_count', .8);
                        widget.onWalletChanged?.call();
                        _floater('top', const Offset(.5, .9), '+${_i(p['qty'])}', icon: '${p['item']}');
                        unawaited(_load(silent: true));
                      }),
                    ),
                  ),
              ]),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _packCard(Map<String, dynamic> p, VoidCallback onBuy) {
    final item = '${p['item']}';
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 10, 8, 8),
      decoration: BoxDecoration(
        gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF1F3A2C), Color(0xFF12241B)]),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: item == 'pet_food' ? const Color(0x66FF7A9A) : const Color(0x66F2C14E), width: 1.4),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
          FunArt(item, size: 62),
          Positioned(
            right: -6,
            bottom: -2,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(color: const Color(0xFF0B1610), borderRadius: BorderRadius.circular(99), border: Border.all(color: _gold)),
              child: Text('x${_i(p['qty'])}', style: const TextStyle(fontFamily: OkeyXFonts.number, fontSize: 13, color: _gold)),
            ),
          ),
        ]),
        const SizedBox(height: 6),
        Text('${p['title']}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 12.5)),
        const SizedBox(height: 6),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFE2B24A), foregroundColor: const Color(0xFF2A1A04), padding: const EdgeInsets.symmetric(vertical: 6), minimumSize: const Size(0, 32)),
            onPressed: _busy ? null : onBuy,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const FunArt('coin', size: 16),
              const SizedBox(width: 4),
              Text(_money(_i(p['price'])), style: const TextStyle(fontFamily: OkeyXFonts.number, fontSize: 14)),
            ]),
          ),
        ),
      ]),
    );
  }

  Widget _countPill(String item, int n, {VoidCallback? onTap}) => GestureDetector(
        onTap: onTap,
        child: Container(
          height: 34,
          padding: const EdgeInsets.fromLTRB(4, 2, 10, 2),
          decoration: BoxDecoration(color: const Color(0xCC0B1610), borderRadius: BorderRadius.circular(99), border: Border.all(color: const Color(0x55FFD86A))),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            FunArt(item, size: 28),
            const SizedBox(width: 3),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 350),
              transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
              child: Text('$n', key: ValueKey('$item$n'), style: const TextStyle(fontFamily: OkeyXFonts.number, fontSize: 15, color: Colors.white)),
            ),
            if (onTap != null) ...[
              const SizedBox(width: 4),
              Container(width: 16, height: 16, decoration: const BoxDecoration(color: _gold, shape: BoxShape.circle), child: const Icon(Icons.add_rounded, size: 14, color: Color(0xFF2A1A04))),
            ],
          ]),
        ),
      );

  // ───────────────────────── üst çubuk ─────────────────────────
  Widget _topBar() {
    Widget tab(int i, String label, IconData icon, {bool compact = false}) {
      final on = _tab == i;
      return GestureDetector(
        onTap: () {
          if (_tab == i) return;
          HapticFeedback.selectionClick();
          _sfx('ui_tap', .5);
          setState(() => _tab = i);
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          padding: EdgeInsets.symmetric(horizontal: compact ? 7 : 14, vertical: 7),
          decoration: BoxDecoration(
            gradient: on ? okxGoldRim : null,
            borderRadius: BorderRadius.circular(99),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: compact ? 14 : 16, color: on ? const Color(0xFF2A1A04) : OkeyXColors.muted),
            SizedBox(width: compact ? 3 : 5),
            Text(label, style: TextStyle(fontWeight: FontWeight.w900, fontSize: compact ? 10.5 : 12.5, letterSpacing: compact ? .2 : .6, color: on ? const Color(0xFF2A1A04) : OkeyXColors.muted)),
          ]),
        ),
      );
    }

    return LayoutBuilder(builder: (context, c) {
      final box = Size(c.maxWidth, 52);
      final narrow = c.maxWidth < 880;
      final compact = c.maxWidth < 420;
      return SizedBox(
        height: 52,
        child: Stack(clipBehavior: Clip.none, children: [
          Positioned.fill(
            child: compact
                ? Row(children: [
                    const SizedBox(width: 4),
                    OkxRoundIconButton(icon: OkxIcon.back, size: 36, tooltip: 'Geri', onTap: () => Navigator.maybePop(context)),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(color: const Color(0xCC170A3C), borderRadius: BorderRadius.circular(99), border: Border.all(color: const Color(0xAAE2B24A), width: 1.3)),
                        child: Row(children: [
                          Expanded(child: tab(0, 'DOSTUM', Icons.pets_rounded, compact: true)),
                          Expanded(child: tab(1, 'ÇİFTLİK', Icons.agriculture_rounded, compact: true)),
                        ]),
                      ),
                    ),
                    PopupMenuButton<String>(
                      tooltip: 'Eğlence seçenekleri',
                      onSelected: (choice) {
                        if (choice == 'daily') unawaited(_claimFree());
                        if (choice == 'shop') unawaited(_openShop());
                        if (choice == 'help') _help();
                      },
                      itemBuilder: (context) => [
                        if (_freeReady) const PopupMenuItem(value: 'daily', child: Text('Günlük hediyeyi al')),
                        PopupMenuItem(value: 'shop', child: Text('Mama $_petFood • Yem $_feed')),
                        const PopupMenuItem(value: 'help', child: Text('Nasıl işler?')),
                      ],
                    ),
                    const SizedBox(width: 2),
                  ])
                : Row(children: [
                    const SizedBox(width: 4),
                    OkxRoundIconButton(icon: OkxIcon.back, size: 38, tooltip: 'Geri', onTap: () => Navigator.maybePop(context)),
                    const SizedBox(width: 6),
                    if (!narrow) ...[
                      const OkxRibbon('Eğlence Köyü', height: 34),
                      const SizedBox(width: 10),
                    ],
                    Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(color: const Color(0xCC170A3C), borderRadius: BorderRadius.circular(99), border: Border.all(color: const Color(0xAAE2B24A), width: 1.3)),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [tab(0, 'DOSTUM', Icons.pets_rounded), tab(1, 'ÇİFTLİK', Icons.agriculture_rounded)]),
                    ),
                    const Spacer(),
                    if (_freeReady) _freeGiftChip(narrow),
                    const SizedBox(width: 8),
                    _countPill('pet_food', _petFood, onTap: () => unawaited(_openShop())),
                    const SizedBox(width: 6),
                    _countPill('feed', _feed, onTap: () => unawaited(_openShop())),
                    const SizedBox(width: 6),
                    const SizedBox(width: 2),
                    OkxRoundIconButton(icon: OkxIcon.help, size: 36, tooltip: 'Nasıl oynanır?', onTap: _help),
                    const SizedBox(width: 4),
                  ]),
          ),
          ..._fxLayer('top', box),
        ]),
      );
    });
  }

  Widget _freeGiftChip(bool narrow) => AnimatedBuilder(
        animation: _clock,
        builder: (context, child) {
          final k = (math.sin(_clock.value * math.pi * 8) + 1) / 2;
          return Transform.scale(scale: 1 + .05 * k, child: Container(
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), boxShadow: [BoxShadow(color: _gold.withValues(alpha: .25 + .35 * k), blurRadius: 10 + 8 * k)]),
            child: child,
          ));
        },
        child: GestureDetector(
          onTap: _busy ? null : () => unawaited(_claimFree()),
          child: Container(
            height: 34,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(gradient: const LinearGradient(colors: [Color(0xFFFF8FB0), Color(0xFFE2457A)]), borderRadius: BorderRadius.circular(99), border: Border.all(color: Colors.white70)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.card_giftcard_rounded, size: 17, color: Colors.white),
              const SizedBox(width: 5),
              Text(narrow ? 'HEDİYE' : 'GÜNLÜK HEDİYE', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 11.5, color: Colors.white, letterSpacing: .5)),
            ]),
          ),
        ),
      );

  void _help() => showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          backgroundColor: const Color(0xFF1E0B45),
          title: const Text('Eğlence Köyü nasıl işler?'),
          content: const SingleChildScrollView(
            child: Text(
              '🐾 DOSTUM\n'
              '• Dostunu mamayla besle, sev, oynat, yıka. Tok ve mutlu dost her gün ALTIN getirir.\n'
              '• Bakıldıkça seviye atlar, günlük ödülü büyür.\n'
              '• Tok dostun masada avatarının yanında oturur; herkes görür.\n\n'
              '🌾 ÇİFTLİK\n'
              '• Tarlaya ek, sula (%20 erken olgunlaşır), olunca topla → SALON JETONU.\n'
              '• Buğday ve mısır hasadı YEM verir.\n'
              '• Tavuk ve inek yemle beslenir: 1 yem = 3 yumurta ya da 2 süt. Toplayınca jeton gelir, sonra tekrar acıkırlar.\n\n'
              '🎁 MAMA & YEM\n'
              '• Her gün 3 mama + 3 yem hediye.\n'
              '• Biten her maç +1 mama, kazanırsan +1 yem. Slotta da düşebilir.\n'
              '• Daha fazlası pazarda altınla.',
              style: TextStyle(height: 1.4),
            ),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('TAMAM'))],
        ),
      );

  // ───────────────────────── EVCİL DOST ─────────────────────────
  Future<void> _adopt(String kind) async {
    final ctrl = TextEditingController(text: kind == 'cat' ? 'Pamuk' : 'Karamel');
    final name = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: const Color(0xFF1E0B45),
        title: Text(kind == 'cat' ? 'Kedini sahiplen' : 'Köpeğini sahiplen'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Image.asset(kind == 'cat' ? 'assets/fun/cat_happy.webp' : 'assets/fun/dog_happy.webp', height: 110),
          TextField(controller: ctrl, maxLength: 16, decoration: const InputDecoration(labelText: 'Adı ne olsun?')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('VAZGEÇ')),
          FilledButton(onPressed: () => Navigator.pop(c, ctrl.text.trim()), child: const Text('SAHİPLEN')),
        ],
      ),
    );
    if (name == null) return;
    final out = await _run(() => widget.api.adoptPet(kind, name));
    if (out != null) {
      HapticFeedback.mediumImpact();
      _sfx('reward');
      setState(() => _petKind = kind);
      await _load(silent: true);
      _stage('love');
    }
  }

  void _stage(String action) => setState(() {
        _stageAction = action;
        _stageKey++;
        _lastTouch = DateTime.now();
      });

  Future<void> _petAction(String kind, String action) async {
    _lastTouch = DateTime.now();
    final out = await _run(() => widget.api.petAction(kind, action));
    if (out == null) return;
    HapticFeedback.lightImpact();
    _stage(action);
    final cat = kind == 'cat';
    switch (action) {
      case 'feed':
        // Kap yere konur, çıtır çıtır yer, sonra memnun bir ses.
        _sfx('pet_crunch', .75);
        Future<void>.delayed(const Duration(milliseconds: 1500), () => _sfx(cat ? 'pet_purr' : 'pet_lap', .55));
        _floater('stage', const Offset(.5, .28), '-1', icon: 'pet_food', color: Colors.white);
      case 'play':
        _sfx('pet_squeak', .7);
        Future<void>.delayed(const Duration(milliseconds: 650), () => _sfx(cat ? 'pet_meow' : 'pet_bark', .6));
      case 'bath':
        _sfx('pet_bubbles', .7);
      default:
        _sfx('pet_love', .7);
        Future<void>.delayed(const Duration(milliseconds: 900), () => _sfx(cat ? 'pet_purr' : 'pet_bark', cat ? .6 : .45));
    }
    final pet = _m(out['pet']);
    if (pet.isNotEmpty) {
      setState(() {
        final list = _l(_pets['pets']).map(_m).toList();
        final idx = list.indexWhere((p) => p['kind'] == pet['kind']);
        if (idx >= 0) list[idx] = pet;
        _pets = {..._pets, 'pets': list};
        _since = 0;
      });
    }
    if (out['leveled_up'] == true) {
      final bonus = _i(out['level_bonus']);
      Future<void>.delayed(const Duration(milliseconds: 600), () {
        if (!mounted) return;
        _sfx('reward', .9);
        HapticFeedback.heavyImpact();
        _particles('stage', const Offset(.4, .45), 'sparkles', count: 24, size: 320);
        _floater('stage', const Offset(.4, .25), bonus > 0 ? 'SEVİYE ${_i(pet['level'])}! +$bonus' : 'SEVİYE ${_i(pet['level'])}!', color: _mint);
      });
    }
  }

  Future<void> _petCollect(String kind) async {
    final out = await _run(() => widget.api.petCollect(kind));
    if (out == null) return;
    final coins = _i(out['coins']);
    HapticFeedback.mediumImpact();
    _sfx('coin_shower', .8);
    _stage('love');
    _particles('stage', const Offset(.4, .5), 'coins', count: 22, size: 300);
    _floater('stage', const Offset(.4, .3), '+${_money(coins)}', icon: 'coin');
    widget.onWalletChanged?.call();
    await _load(silent: true);
  }

  Widget _petTab() {
    final pets = _l(_pets['pets']).map(_m).toList();
    if (pets.isEmpty) return _adoptView(const ['cat', 'dog']);
    final pet = pets.firstWhere((p) => p['kind'] == _petKind, orElse: () => pets.first);
    final kind = '${pet['kind']}';
    final mood = '${pet['mood']}';
    final idle = DateTime.now().difference(_lastTouch).inSeconds;
    final sleeping = kind == 'cat' && (_night || (idle > 25 && (mood == 'happy' || mood == 'ok')));
    final owned = pets.map((p) => '${p['kind']}').toSet();
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          flex: 11,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(22),
            child: LayoutBuilder(builder: (context, c) {
              final box = Size(c.maxWidth, c.maxHeight);
              return Stack(children: [
                Positioned.fill(child: CustomPaint(painter: PetRoomPainter(night: _night))),
                Positioned.fill(
                  child: _PetStage(
                    kind: kind,
                    mood: mood,
                    sleeping: sleeping,
                    clock: _clock,
                    action: _stageAction,
                    actionKey: _stageKey,
                    onTap: () {
                      _lastTouch = DateTime.now();
                      _sfx(sleeping ? 'pet_yawn' : (kind == 'cat' ? 'pet_meow' : 'pet_bark'), .5);
                      HapticFeedback.selectionClick();
                      _stage('tap');
                      _particles('stage', const Offset(.4, .42), 'hearts', count: 6, size: 200);
                    },
                  ),
                ),
                // isim levhası
                Positioned(
                  left: 12,
                  top: 10,
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(10, 5, 12, 5),
                    decoration: BoxDecoration(color: const Color(0xCC1A0F06), borderRadius: BorderRadius.circular(99), border: Border.all(color: const Color(0x66FFD86A))),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(kind == 'cat' ? Icons.pets_rounded : Icons.pets_rounded, size: 15, color: _gold),
                      const SizedBox(width: 5),
                      Text('${pet['name']}', style: const TextStyle(fontFamily: OkeyXFonts.number, fontSize: 15, color: Colors.white)),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(gradient: const LinearGradient(colors: [Color(0xFFFFE08A), Color(0xFFE2B24A)]), borderRadius: BorderRadius.circular(99)),
                        child: Text('Sv ${_i(pet['level'])}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 11, color: Color(0xFF2A1A04))),
                      ),
                    ]),
                  ),
                ),
                // dost seçici
                Positioned(
                  right: 10,
                  top: 10,
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    _poseGalleryButton(kind),
                    for (final p in pets)
                      _petSwitch('${p['kind']}', '${p['kind']}' == kind),
                    for (final k in const ['cat', 'dog'])
                      if (!owned.contains(k)) _adoptMini(k),
                  ]),
                ),
                ..._fxLayer('stage', box),
              ]);
            }),
          ),
        ),
        const SizedBox(width: 10),
        SizedBox(width: 290, child: _petPanel(pet, sleeping)),
      ]),
    );
  }

  static const _poseNames = <String, String>{
    'happy': 'Mutlu', 'love': 'Sevgi', 'play': 'Oyun', 'surprised': 'Şaşkın', 'wink': 'Göz kırpma', 'sad': 'Üzgün',
    'eating': 'Yemek', 'sleep': 'Uyku', 'yawn': 'Esneme', 'celebrate': 'Kutlama', 'curious': 'Meraklı', 'attention': 'Dikkat',
    'clean': 'Banyo', 'angry': 'Kızgın', 'content': 'Memnun', 'request': 'İstek',
  };

  /// Dostun 16 pozu (kedi + köpek = 32): dokununca dost o pozu yapar.
  Widget _poseGalleryButton(String kind) => GestureDetector(
        onTap: () => unawaited(_openPoseGallery(kind)),
        child: Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(color: const Color(0xCC1A0F06), borderRadius: BorderRadius.circular(99), border: Border.all(color: _gold.withValues(alpha: .7))),
          child: const Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.photo_library_rounded, color: _gold, size: 18),
            SizedBox(width: 5),
            Text('POZLAR', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12, color: Colors.white, letterSpacing: .6)),
          ]),
        ),
      );

  Future<void> _openPoseGallery(String kind) async {
    var showKind = kind;
    final picked = await showDialog<String>(
      context: context,
      builder: (c) => StatefulBuilder(builder: (c, setD) {
        final size = MediaQuery.of(c).size;
        return Dialog(
          backgroundColor: const Color(0xFF1E0B45),
          insetPadding: const EdgeInsets.all(16),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: const BorderSide(color: _gold)),
          child: SizedBox(
            width: math.min(size.width - 32, 720),
            height: math.min(size.height - 32, 420),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
              child: Column(children: [
                Row(children: [
                  const Text('POZLAR', style: TextStyle(fontFamily: OkeyXFonts.number, fontSize: 18, color: _gold, letterSpacing: 1)),
                  const SizedBox(width: 10),
                  for (final k in const ['cat', 'dog'])
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(label: Text(k == 'cat' ? 'KEDİ' : 'KÖPEK'), selected: showKind == k, onSelected: (_) => setD(() => showKind = k)),
                    ),
                  const Spacer(),
                  IconButton(onPressed: () => Navigator.pop(c), icon: const Icon(Icons.close_rounded)),
                ]),
                Expanded(
                  child: GridView.count(
                    crossAxisCount: size.width > 600 ? 8 : 4,
                    mainAxisSpacing: 6,
                    crossAxisSpacing: 6,
                    childAspectRatio: .82,
                    children: [
                      for (final pose in mascotPoses)
                        GestureDetector(
                          onTap: showKind == kind ? () => Navigator.pop(c, pose) : null,
                          child: Container(
                            decoration: BoxDecoration(color: const Color(0x22FFFFFF), borderRadius: BorderRadius.circular(14), border: Border.all(color: _gold.withValues(alpha: .35))),
                            padding: const EdgeInsets.all(4),
                            child: Column(children: [
                              Expanded(child: Image.asset(mascotPoseAsset(showKind, pose), fit: BoxFit.contain, cacheHeight: 220, errorBuilder: (_, __, ___) => const Icon(Icons.pets_rounded, color: Colors.white38))),
                              Text(_poseNames[pose] ?? pose, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800)),
                            ]),
                          ),
                        ),
                    ],
                  ),
                ),
                Text(showKind == kind ? 'Bir poza dokun: dostun o pozu yapsın.' : 'Diğer dostun pozları (sahiplenince oynatabilirsin).', style: const TextStyle(fontSize: 10.5, color: Colors.white60)),
              ]),
            ),
          ),
        );
      }),
    );
    if (picked == null || !mounted) return;
    _sfx(picked == 'sleep' || picked == 'yawn' ? 'pet_yawn' : (kind == 'cat' ? 'pet_meow' : 'pet_bark'), .55);
    _stage('pose:$picked');
  }

  Widget _petSwitch(String kind, bool on) => GestureDetector(
        onTap: () => setState(() {
          _petKind = kind;
          _lastTouch = DateTime.now();
        }),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          margin: const EdgeInsets.only(left: 6),
          width: 44,
          height: 44,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: const Color(0xCC1A0F06),
            border: Border.all(color: on ? _gold : Colors.white24, width: on ? 2.4 : 1.2),
            boxShadow: on ? [BoxShadow(color: _gold.withValues(alpha: .45), blurRadius: 10)] : null,
          ),
          child: ClipOval(child: Image.asset(kind == 'cat' ? 'assets/fun/cat_happy.webp' : 'assets/fun/dog_happy.webp', fit: BoxFit.cover, alignment: Alignment.topCenter, cacheWidth: 140)),
        ),
      );

  Widget _adoptMini(String kind) => GestureDetector(
        onTap: _busy ? null : () => unawaited(_adopt(kind)),
        child: Container(
          margin: const EdgeInsets.only(left: 6),
          width: 44,
          height: 44,
          decoration: BoxDecoration(shape: BoxShape.circle, color: const Color(0x991A0F06), border: Border.all(color: Colors.white38)),
          child: Stack(alignment: Alignment.center, children: [
            Opacity(opacity: .45, child: ClipOval(child: Image.asset(kind == 'cat' ? 'assets/fun/cat_happy.webp' : 'assets/fun/dog_happy.webp', fit: BoxFit.cover, alignment: Alignment.topCenter, cacheWidth: 140))),
            const Icon(Icons.add_circle_rounded, color: _gold, size: 22),
          ]),
        ),
      );

  Widget _adoptView(List<String> kinds) => Padding(
        padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(22),
          child: Stack(children: [
            Positioned.fill(child: CustomPaint(painter: PetRoomPainter(night: false))),
            Column(children: [
              const SizedBox(height: 14),
              const Text('BİR DOST SAHİPLEN', style: TextStyle(fontFamily: OkeyXFonts.number, fontSize: 22, color: Color(0xFF5A2E0E), letterSpacing: 1)),
              const Text('Besle, sev, oynat • her gün altın getirsin • masada yanında otursun', style: TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF7A4A22), fontSize: 12)),
              Expanded(
                child: LayoutBuilder(builder: (context, constraints) {
                  final imageHeight = (constraints.maxHeight - 68).clamp(96.0, 170.0).toDouble();
                  final compact = constraints.maxWidth < 440;
                  return Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                    for (final k in kinds)
                      SizedBox(
                        width: compact ? constraints.maxWidth / kinds.length : null,
                        child: GestureDetector(
                          onTap: _busy ? null : () => unawaited(_adopt(k)),
                          child: AnimatedBuilder(
                            animation: _clock,
                            builder: (context, child) {
                              final ph = _clock.value * math.pi * 2 * 4 + (k == 'dog' ? 1.6 : 0);
                              return Transform.translate(offset: Offset(0, -6 * math.sin(ph).abs()), child: child);
                            },
                            child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                              Image.asset(
                                k == 'cat' ? 'assets/fun/cat_happy.webp' : 'assets/fun/dog_happy.webp',
                                height: imageHeight,
                                width: compact ? constraints.maxWidth / kinds.length - 12 : null,
                                fit: compact ? BoxFit.contain : null,
                                cacheHeight: 420,
                              ),
                              const SizedBox(height: 6),
                              SizedBox(
                                width: compact ? constraints.maxWidth / kinds.length - 12 : null,
                                child: FilledButton.icon(
                                  onPressed: _busy ? null : () => unawaited(_adopt(k)),
                                  style: FilledButton.styleFrom(backgroundColor: const Color(0xFFE2457A), padding: EdgeInsets.symmetric(horizontal: compact ? 6 : 16)),
                                  icon: const Icon(Icons.favorite_rounded, size: 16),
                                  label: Text(compact ? (k == 'cat' ? 'KEDİ' : 'KÖPEK') : (k == 'cat' ? 'KEDİ SAHİPLEN' : 'KÖPEK SAHİPLEN'), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w900)),
                                ),
                              ),
                              const SizedBox(height: 14),
                            ]),
                          ),
                        ),
                      ),
                  ]);
                }),
              ),
            ]),
          ]),
        ),
      );

  Widget _petPanel(Map<String, dynamic> pet, bool sleeping) {
    final kind = '${pet['kind']}';
    final mood = '${pet['mood']}';
    final cds = _m(pet['cooldowns']);
    int left(String a) => math.max(0, _i(cds[a]) - _since);
    final (lvl, frac) = _petProgress(_i(pet['xp']));
    final moodText = sleeping
        ? 'Mışıl mışıl uyuyor… 💤'
        : switch (mood) { 'happy' => 'Çok mutlu! 😻', 'hungry' => 'Karnı aç, mama istiyor!', 'sad' => 'Canı sıkılıyor, oyun ister', _ => 'Keyfi yerinde' };
    final claimed = pet['daily_claimed'] == true;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: _cardBg, borderRadius: BorderRadius.circular(22), border: Border.all(color: const Color(0x33FFD86A))),
      child: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(moodText, style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13.5, color: mood == 'hungry' ? const Color(0xFFFF9A8A) : mood == 'sad' ? const Color(0xFFFFC56B) : _mint)),
          const SizedBox(height: 8),
          _bar('Tokluk', _d(pet['hunger']) / 100, const [Color(0xFFFFB35C), Color(0xFFFF7A3D)], Icons.restaurant_rounded),
          const SizedBox(height: 6),
          _bar('Keyif', _d(pet['joy']) / 100, const [Color(0xFFFF8FB0), Color(0xFFE2457A)], Icons.favorite_rounded),
          const SizedBox(height: 6),
          _bar('Seviye $lvl', frac, const [Color(0xFF9CF7C9), Color(0xFF2FBF7A)], Icons.star_rounded),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: _actionBtn('BESLE', 'bowl_full', left('feed'), () => unawaited(_petAction(kind, 'feed')), badge: '$_petFood', hot: mood == 'hungry')),
            const SizedBox(width: 6),
            Expanded(child: _actionBtn('SEV', 'heart', left('pet'), () => unawaited(_petAction(kind, 'pet')))),
          ]),
          const SizedBox(height: 6),
          Row(children: [
            Expanded(child: _actionBtn('OYNAT', 'ball', left('play'), () => unawaited(_petAction(kind, 'play')), hot: mood == 'sad')),
            const SizedBox(width: 6),
            Expanded(child: _actionBtn('YIKA', 'bubble', left('bath'), () => unawaited(_petAction(kind, 'bath')))),
          ]),
          const SizedBox(height: 10),
          _rewardButton(
            claimed ? 'Yarın: +${_money(_i(pet['daily_reward']))}' : 'GÜNLÜK ÖDÜL  +${_money(_i(pet['daily_reward']))}',
            claimed || _busy ? null : () => unawaited(_petCollect(kind)),
            hot: !claimed,
          ),
          const SizedBox(height: 8),
          Row(children: [
            const Icon(Icons.info_outline_rounded, size: 14, color: OkeyXColors.muted),
            const SizedBox(width: 5),
            Expanded(
              child: Text(
                mood == 'hungry' ? 'Aç dost masaya gelmez. Besle, yanında otursun!' : 'Tok dostun masada avatarının yanında oturuyor.',
                style: const TextStyle(fontSize: 10.5, color: OkeyXColors.muted, height: 1.25),
              ),
            ),
          ]),
        ]),
      ),
    );
  }

  Widget _bar(String label, double v, List<Color> colors, IconData icon) => Row(children: [
        Icon(icon, size: 15, color: colors.last),
        const SizedBox(width: 6),
        SizedBox(width: 64, child: Text(label, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: OkeyXColors.muted))),
        Expanded(
          child: Container(
            height: 12,
            decoration: BoxDecoration(color: const Color(0x55000000), borderRadius: BorderRadius.circular(99), border: Border.all(color: Colors.white12)),
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: v.clamp(0.0, 1.0)),
              duration: const Duration(milliseconds: 700),
              curve: Curves.easeOutCubic,
              builder: (context, x, _) => FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: math.max(.04, x),
                child: Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(colors: colors),
                    borderRadius: BorderRadius.circular(99),
                    boxShadow: [BoxShadow(color: colors.last.withValues(alpha: .5), blurRadius: 6)],
                  ),
                  child: Align(alignment: Alignment.topCenter, child: Container(height: 3, margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 1.5), decoration: BoxDecoration(color: Colors.white38, borderRadius: BorderRadius.circular(9)))),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 6),
        SizedBox(width: 30, child: Text('${(v * 100).clamp(0, 100).round()}', textAlign: TextAlign.right, style: const TextStyle(fontFamily: OkeyXFonts.number, fontSize: 12, color: Colors.white70))),
      ]);

  Widget _actionBtn(String label, String art, int wait, VoidCallback onTap, {String? badge, bool hot = false}) {
    final ready = wait <= 0 && !_busy;
    return GestureDetector(
      onTap: ready ? onTap : (wait > 0 ? () => _toast('$label için ${_dur(wait)} bekle') : null),
      child: AnimatedBuilder(
        animation: _clock,
        builder: (context, child) {
          final k = hot && ready ? (math.sin(_clock.value * math.pi * 10) + 1) / 2 : 0.0;
          return Transform.scale(scale: 1 + .04 * k, child: child);
        },
        child: Container(
          height: 54,
          decoration: BoxDecoration(
            gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: ready ? (hot ? const [Color(0xFF3B6E4E), Color(0xFF1C4430)] : const [Color(0xFF2A4A38), Color(0xFF172E22)]) : const [Color(0xFF222A26), Color(0xFF181E1B)]),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: hot && ready ? _gold : (ready ? const Color(0x55FFFFFF) : Colors.white10), width: hot && ready ? 1.6 : 1),
          ),
          child: Stack(clipBehavior: Clip.none, children: [
            Row(children: [
              const SizedBox(width: 6),
              Opacity(opacity: ready ? 1 : .45, child: art == 'bubble' ? const Icon(Icons.water_drop_rounded, size: 32, color: Color(0xFF8AD8FF)) : FunArt(art, size: 36)),
              const SizedBox(width: 4),
              Expanded(
                child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(label, style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13, letterSpacing: .6, color: ready ? Colors.white : Colors.white38)),
                  if (wait > 0) Text(_dur(wait), style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: OkeyXColors.muted)),
                ]),
              ),
            ]),
            if (badge != null)
              Positioned(
                right: 6,
                top: 6,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(color: const Color(0xFF0B1610), borderRadius: BorderRadius.circular(99), border: Border.all(color: _gold)),
                  child: Text(badge, style: const TextStyle(fontFamily: OkeyXFonts.number, fontSize: 11, color: _gold)),
                ),
              ),
          ]),
        ),
      ),
    );
  }

  Widget _rewardButton(String text, VoidCallback? onTap, {bool hot = false, String icon = 'coin'}) => GestureDetector(
        onTap: onTap,
        child: AnimatedBuilder(
          animation: _clock,
          builder: (context, child) {
            final k = hot && onTap != null ? (math.sin(_clock.value * math.pi * 6) + 1) / 2 : 0.0;
            return Container(
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), boxShadow: [if (k > 0) BoxShadow(color: _gold.withValues(alpha: .2 + .3 * k), blurRadius: 8 + 10 * k)]),
              child: child,
            );
          },
          child: Container(
            height: 46,
            decoration: BoxDecoration(
              gradient: onTap != null ? const LinearGradient(colors: [Color(0xFFFFE08A), Color(0xFFE2B24A), Color(0xFFB9862A)]) : null,
              color: onTap == null ? const Color(0xFF1B2620) : null,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              FunArt(icon, size: 24),
              const SizedBox(width: 6),
              Flexible(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontFamily: OkeyXFonts.number, fontSize: 14.5, color: onTap != null ? const Color(0xFF2A1A04) : OkeyXColors.muted))),
            ]),
          ),
        ),
      );

  // ───────────────────────── ÇİFTLİK ─────────────────────────
  int _plotLeft(Map<String, dynamic> p) => math.max(0, _i(p['seconds_left']) - _since);

  Future<void> _plotTap(int slot, Map<String, dynamic> plot, Offset at) async {
    if (plot['empty'] == true) {
      final crop = await _pickCrop();
      if (crop == null) return;
      final out = await _run(() => widget.api.farmOp('plant', slot: slot, crop: crop));
      if (out != null) {
        HapticFeedback.lightImpact();
        _sfx('tile_drop', .6);
        _particles('farm', at, 'crumbs', count: 10, size: 120);
        await _load(silent: true);
      }
      return;
    }
    final left = _plotLeft(plot);
    if (left <= 0) {
      final out = await _run(() => widget.api.farmOp('harvest', slot: slot));
      if (out != null) _afterHarvest(out, at);
      return;
    }
    if (plot['watered'] != true) {
      final out = await _run(() => widget.api.farmOp('water', slot: slot));
      if (out != null) {
        // Sulama kabı tarlanın üstüne gelir, eğilir, su döker; gerçek su sesi.
        _sfx('farm_water', .75);
        _addFx('farm', at - const Offset(.035, .09), const _WateringCanFx(), size: const Size(150, 150));
        Future<void>.delayed(const Duration(milliseconds: 380), () {
          if (mounted) _particles('farm', at, 'drops', count: 18, size: 150);
        });
        Future<void>.delayed(const Duration(milliseconds: 900), () {
          if (mounted) _floater('farm', at, '%20 HIZLI', color: const Color(0xFF8AD8FF));
        });
        await _load(silent: true);
      }
    } else {
      _toast('${plot['name']} büyüyor • ${_dur(left)}');
    }
  }

  void _afterHarvest(Map<String, dynamic> out, Offset at) {
    final got = _i(out['salon_chips_gained']);
    final feed = _i(out['feed_gained']);
    HapticFeedback.mediumImpact();
    _sfx('coin_shower', .75);
    _particles('farm', at, 'chips', count: 16, size: 200);
    _floater('farm', at, '+${_money(got)}', icon: 'chip', color: _violet);
    if (feed > 0) {
      Future<void>.delayed(const Duration(milliseconds: 260), () {
        if (mounted) _floater('farm', at + const Offset(0, .08), '+$feed', icon: 'feed');
      });
    }
    if (out['capped'] == true) _toast('Bugünkü çiftlik jeton sınırına ulaştın; ürünler yine de toplandı.');
    widget.onWalletChanged?.call();
    unawaited(_load(silent: true));
  }

  Future<String?> _pickCrop() {
    final crops = _l(_farm['crops']).map(_m).toList();
    return showModalBottomSheet<String>(
      context: context,
      backgroundColor: const Color(0xFF1E0B45),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('NE EKELİM?', style: TextStyle(fontFamily: OkeyXFonts.number, fontSize: 18, color: _gold, letterSpacing: 1)),
            const SizedBox(height: 10),
            Row(children: [
              for (final cr in crops)
                Expanded(
                  child: GestureDetector(
                    onTap: () => Navigator.pop(c, '${cr['id']}'),
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      padding: const EdgeInsets.fromLTRB(6, 8, 6, 8),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF26452F), Color(0xFF14261C)]),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: _i(cr['feed']) > 0 ? const Color(0x99F2C14E) : Colors.white12),
                      ),
                      child: Column(children: [
                        SizedBox(width: 58, height: 58, child: CustomPaint(painter: FunArtPainter('crop:${cr['id']}', stage: 1))),
                        Text('${cr['name']}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13)),
                        Text(_dur(_i(cr['seconds'])), style: const TextStyle(fontSize: 11, color: OkeyXColors.muted, fontWeight: FontWeight.w700)),
                        const SizedBox(height: 4),
                        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                          const FunArt('chip', size: 14),
                          const SizedBox(width: 2),
                          Text(_money(_i(cr['reward'])), style: const TextStyle(fontFamily: OkeyXFonts.number, fontSize: 12, color: _violet)),
                        ]),
                        if (_i(cr['feed']) > 0)
                          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                            const FunArt('feed', size: 16),
                            const SizedBox(width: 2),
                            Text('+${_i(cr['feed'])} yem', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 11, color: Color(0xFFF2C14E))),
                          ]),
                      ]),
                    ),
                  ),
                ),
            ]),
          ]),
        ),
      ),
    );
  }

  Future<void> _harvestAll() async {
    final out = await _run(() => widget.api.farmOp('harvest'));
    if (out != null) _afterHarvest(out, const Offset(.5, .55));
  }

  Future<void> _animalTap(Map<String, dynamic> a, Offset at) async {
    final kind = '${a['kind']}';
    if (_i(a['stored']) > 0) {
      final out = await _run(() => widget.api.farmOp('collect_animals'));
      if (out == null) return;
      final items = _m(out['items']);
      HapticFeedback.mediumImpact();
      _animalAct(a['id'], 'joy');
      _sfx(kind == 'chicken' ? 'farm_cluck' : 'farm_moo', .7);
      Future<void>.delayed(const Duration(milliseconds: 380), () => _sfx(kind == 'chicken' ? 'gift_egg' : 'coin_count', .6));
      _particles('farm', at, kind == 'chicken' ? 'feathers' : 'sparkles', count: 12, size: 180);
      _floater('farm', at - const Offset(0, .06), '+${_i(items['egg']) + _i(items['milk'])}', icon: kind == 'chicken' ? 'egg' : 'milk', color: Colors.white);
      Future<void>.delayed(const Duration(milliseconds: 280), () {
        if (mounted) _floater('farm', at + const Offset(0, .02), '+${_money(_i(out['salon_chips_gained']))}', icon: 'chip', color: _violet);
      });
      widget.onWalletChanged?.call();
      await _load(silent: true);
      return;
    }
    if (a['hungry'] == true) {
      final out = await _run(() => widget.api.farmOp('feed_animals', kind: '${a['id']}'));
      if (out == null) return;
      HapticFeedback.lightImpact();
      _animalAct(a['id'], 'eat');
      _sfx('farm_munch', .75);
      Future<void>.delayed(const Duration(milliseconds: 1400), () {
        if (mounted) _sfx(kind == 'chicken' ? 'farm_cluck' : 'farm_moo', .55);
      });
      _particles('farm', at, 'crumbs', count: 14, size: 150);
      _floater('farm', at - const Offset(0, .05), '-1', icon: 'feed', color: Colors.white);
      await _load(silent: true);
      return;
    }
    _animalAct(a['id'], 'talk');
    _sfx(kind == 'chicken' ? 'farm_cluck' : 'farm_moo', .6);
    _particles('farm', at, 'hearts', count: 5, size: 120);
    final next = math.max(0, _i(a['seconds_to_next']) - _since);
    _toast('${a['name']}: sıradaki ${kind == 'chicken' ? 'yumurta' : 'süt'} ${_dur(next)} sonra • yemde ${_i(a['left_in_feed'])} ürün kaldı');
  }

  Future<void> _feedAll() async {
    final out = await _run(() => widget.api.farmOp('feed_animals'));
    if (out == null) return;
    HapticFeedback.lightImpact();
    for (final id in _l(out['fed'])) {
      _animalAct(id is Map ? id['id'] : id, 'eat');
    }
    _sfx('farm_munch', .75);
    Future<void>.delayed(const Duration(milliseconds: 1300), () => _sfx('farm_moo', .45));
    _floater('farm', const Offset(.5, .5), '-${_l(out['fed']).length}', icon: 'feed', color: Colors.white);
    await _load(silent: true);
  }

  Future<void> _buyAnimal(String kind, int price) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: const Color(0xFF1E0B45),
        title: Text(kind == 'chicken' ? 'Tavuk al' : 'İnek al'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Image.asset(kind == 'chicken' ? 'assets/fun/chicken.webp' : 'assets/fun/cow.webp', height: 110),
          const SizedBox(height: 8),
          Text(kind == 'chicken' ? '1 yem = 3 yumurta (saatte 1). İlk yemi hediye!' : '1 yem = 2 süt (4 saatte 1). İlk yemi hediye!', textAlign: TextAlign.center),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('VAZGEÇ')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text('${_money(price)} ALTIN')),
        ],
      ),
    );
    if (ok != true) return;
    final out = await _run(() => widget.api.farmOp('buy_animal', kind: kind));
    if (out == null) return;
    HapticFeedback.mediumImpact();
    _sfx(kind == 'chicken' ? 'farm_cluck' : 'farm_moo', .8);
    Future<void>.delayed(const Duration(milliseconds: 500), () => _sfx('reward', .6));
    widget.onWalletChanged?.call();
    await _load(silent: true);
  }

  Future<void> _buyPlot(int price) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: const Color(0xFF1E0B45),
        title: const Text('Yeni tarla aç'),
        content: Text('${_money(price)} altına yeni bir tarla açılsın mı?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('VAZGEÇ')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('AÇ')),
        ],
      ),
    );
    if (ok != true) return;
    final out = await _run(() => widget.api.farmOp('buy_plot'));
    if (out == null) return;
    _sfx('reward', .8);
    widget.onWalletChanged?.call();
    await _load(silent: true);
  }

  Future<void> _helpFriend() async {
    final id = await showNeighborHelp(context, widget.api, fallbackFriends: [for (final f in widget.friends) _m(f)]);
    if (id == null || id.isEmpty) return;
    final out = await _run(() => widget.api.farmOp('help', friendId: id));
    if (out != null) {
      final animals = out['kind'] == 'animals';
      _sfx(animals ? 'pet_purr' : 'farm_water');
      _floater('farm', const Offset(.5, .5), '+${_money(_i(out['salon_chips_gained']))}', icon: 'chip', color: _violet);
      _toast(animals ? 'Komşunun hayvanlarına baktın, ürünleri erken gelecek.' : 'Komşunun tarlasını suladın.');
    }
  }

  Widget _farmTab() {
    final plots = _l(_farm['plots']).map(_m).toList();
    final animals = _l(_farm['animals']).map(_m).toList();
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          child: LayoutBuilder(builder: (context, c) {
            var w = c.maxWidth, h = w / _sceneAspect;
            if (h > c.maxHeight) {
              h = c.maxHeight;
              w = h * _sceneAspect;
            }
            final box = Size(w, h);
            return Center(
              child: SizedBox(
                width: w,
                height: h,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: Stack(clipBehavior: Clip.none, children: [
                    Positioned.fill(child: Image.asset('assets/fun/farm_scene.webp', fit: BoxFit.fill, filterQuality: FilterQuality.medium)),
                    for (var i = 0; i < _plotRects.length; i++) _plotWidget(i, plots, box),
                    ..._animalWidgets(animals, box),
                    ..._fxLayer('farm', box),
                  ]),
                ),
              ),
            );
          }),
        ),
        const SizedBox(width: 10),
        SizedBox(width: 214, child: _farmPanel(plots, animals)),
      ]),
    );
  }

  Widget _plotWidget(int i, List<Map<String, dynamic>> plots, Size box) {
    final r = _plotRects[i];
    final rect = Rect.fromLTRB(r[0] * box.width, r[1] * box.height, r[2] * box.width, r[3] * box.height);
    final center = Offset((r[0] + r[2]) / 2, (r[1] + r[3]) / 2);
    Widget child;
    VoidCallback? onTap;
    if (i < plots.length) {
      final p = plots[i];
      final empty = p['empty'] == true;
      final left = empty ? 0 : _plotLeft(p);
      final total = empty ? 1 : math.max(1, (_i(p['seconds_left']) / math.max(.001, 1 - _d(p['progress']))).round());
      final stage = empty ? 0.0 : (1 - left / total).clamp(0.0, 1.0);
      final ready = !empty && left <= 0;
      onTap = _busy ? null : () => unawaited(_plotTap(i, p, center));
      child = _PlotView(
        clock: _clock,
        crop: empty ? '' : '${p['crop']}',
        stage: ready ? 1.0 : stage,
        ready: ready,
        watered: p['watered'] == true,
        empty: empty,
        label: empty ? 'EK' : (ready ? 'TOPLA' : _dur(left)),
        seed: i,
      );
    } else if (i == plots.length && _farm['next_plot_price'] != null) {
      final price = _i(_farm['next_plot_price']);
      onTap = _busy ? null : () => unawaited(_buyPlot(price));
      child = _LockedPlot(price: price, buyable: true);
    } else {
      child = const _LockedPlot(price: 0, buyable: false);
    }
    return Positioned.fromRect(
      rect: rect,
      child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: child),
    );
  }

  List<Widget> _animalWidgets(List<Map<String, dynamic>> animals, Size box) {
    final out = <Widget>[];
    final shop = {for (final s in _l(_farm['shop']).map(_m)) '${s['id']}': s};
    final layers = <(double, Widget)>[];
    for (final kind in const ['cow', 'chicken']) {
      final mine = animals.where((a) => a['kind'] == kind).toList();
      final spots = kind == 'cow' ? _cowSpots : _chickenSpots;
      for (var j = 0; j < spots.length; j++) {
        final spot = spots[j];
        // Arkadaki (yukarıdaki) hayvan biraz küçük: derinlik hissi.
        final depth = (.82 + (spot.dy - .5) * .45).clamp(.8, 1.05);
        final hFrac = (kind == 'cow' ? .21 : .14) * depth;
        final ah = box.height * hFrac;
        final aw = ah * (kind == 'cow' ? 484 / 560 : 444 / 560);
        if (j < mine.length) {
          final a = mine[j];
          final at = Offset(spot.dx, spot.dy - hFrac * .55);
          final fx = _animalFx['${a['id']}'];
          layers.add((spot.dy, Positioned(
            left: spot.dx * box.width - aw / 2 - 20,
            top: spot.dy * box.height - ah - 34,
            width: aw + 40,
            height: ah + 34,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _busy ? null : () => unawaited(_animalTap(a, at)),
              child: _AnimalView(
                kind: kind,
                clock: _clock,
                phase: j * 1.7 + (kind == 'cow' ? .5 : 0),
                hungry: a['hungry'] == true,
                stored: _i(a['stored']),
                nextIn: math.max(0, _i(a['seconds_to_next']) - _since),
                every: _i(a['every'], fallback: 3600),
                width: aw,
                height: ah,
                act: fx?.$1 ?? '',
                actAt: fx?.$2,
              ),
            ),
          )));
        } else if (j == mine.length && shop[kind] != null) {
          final s = shop[kind]!;
          final price = _i(s['price']);
          layers.add((spot.dy, Positioned(
            left: spot.dx * box.width - aw / 2 - 40,
            top: spot.dy * box.height - ah - 6,
            width: aw + 80,
            height: ah + 30,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _busy ? null : () => unawaited(_buyAnimal(kind, price)),
              child: AnimatedBuilder(
                animation: _clock,
                builder: (context, child) {
                  final k = (math.sin(_clock.value * math.pi * 2 * 3 + j) + 1) / 2;
                  return Opacity(opacity: .6 + .2 * k, child: child);
                },
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  SizedBox(
                    width: aw,
                    height: ah,
                    child: ColorFiltered(
                      colorFilter: const ColorFilter.matrix(<double>[.6, .3, .1, 0, 10, .2, .7, .1, 0, 10, .2, .3, .5, 0, 10, 0, 0, 0, .85, 0]),
                      child: Image.asset(kind == 'cow' ? 'assets/fun/cow.webp' : 'assets/fun/chicken.webp', fit: BoxFit.contain, alignment: Alignment.bottomCenter, cacheHeight: 300),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                    decoration: BoxDecoration(color: const Color(0xF20B1610), borderRadius: BorderRadius.circular(99), border: Border.all(color: _gold)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(Icons.add_rounded, size: 13, color: _gold),
                      Text(kind == 'cow' ? 'İNEK ' : 'TAVUK ', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 10, color: Colors.white)),
                      const FunArt('coin', size: 12),
                      const SizedBox(width: 2),
                      Text(_money(price), style: const TextStyle(fontFamily: OkeyXFonts.number, fontSize: 11, color: _gold)),
                    ]),
                  ),
                ]),
              ),
            ),
          )));
        }
      }
    }
    layers.sort((a, b) => a.$1.compareTo(b.$1));
    out.addAll(layers.map((e) => e.$2));
    return out;
  }

  Widget _farmPanel(List<Map<String, dynamic>> plots, List<Map<String, dynamic>> animals) {
    final ready = plots.where((p) => p['empty'] != true && _plotLeft(p) <= 0).length;
    final hungry = animals.where((a) => a['hungry'] == true).length;
    final earned = _i(_farm['earned_today']), cap = math.max(1, _i(_farm['daily_cap']));
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: _cardBg, borderRadius: BorderRadius.circular(22), border: Border.all(color: const Color(0x33FFD86A))),
      child: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const Icon(Icons.agriculture_rounded, color: _gold, size: 18),
            const SizedBox(width: 5),
            Expanded(
              child: FittedBox(
                alignment: Alignment.centerLeft,
                fit: BoxFit.scaleDown,
                child: Text('Çiftlik Sv ${_i(_farm['level'], fallback: 1)}', style: const TextStyle(fontFamily: OkeyXFonts.number, fontSize: 15, color: Colors.white)),
              ),
            ),
          ]),
          const SizedBox(height: 6),
          _bar('Bugün', earned / cap, const [Color(0xFFD6C2FF), Color(0xFF8E5CF7)], Icons.stars_rounded),
          Text('${_money(earned)} / ${_money(cap)} salon jetonu', style: const TextStyle(fontSize: 10.5, color: OkeyXColors.muted)),
          const SizedBox(height: 10),
          _rewardButton(ready > 0 ? 'HEPSİNİ TOPLA ($ready)' : 'OLGUN ÜRÜN YOK', ready > 0 && !_busy ? () => unawaited(_harvestAll()) : null, hot: ready > 0, icon: 'crop:wheat'),
          const SizedBox(height: 6),
          _rewardButton(hungry > 0 ? 'HAYVANLARI BESLE ($hungry)' : 'HAYVANLAR TOK', hungry > 0 && !_busy ? () => unawaited(_feedAll()) : null, hot: hungry > 0, icon: 'feed'),
          const SizedBox(height: 6),
          OutlinedButton.icon(
            onPressed: _busy ? null : () => unawaited(_helpFriend()),
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40), side: const BorderSide(color: Color(0x557FD3FF))),
            icon: const Icon(Icons.water_drop_rounded, size: 16, color: Color(0xFF7FD3FF)),
            label: const Text('KOMŞUYA YARDIM', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12)),
          ),
          const SizedBox(height: 10),
          _chainRow(),
        ]),
      ),
    );
  }

  Widget _chainRow() {
    Widget step(String art, String label) => Column(mainAxisSize: MainAxisSize.min, children: [
          art.startsWith('img:') ? Image.asset(art.substring(4), height: 26, cacheHeight: 80) : FunArt(art, size: 26),
          Text(label, style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: OkeyXColors.muted)),
        ]);
    const arrow = Icon(Icons.chevron_right_rounded, size: 14, color: OkeyXColors.muted);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
      decoration: BoxDecoration(color: const Color(0x33000000), borderRadius: BorderRadius.circular(14)),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          step('crop:wheat', 'Ek'),
          arrow,
          step('feed', 'Yem'),
          arrow,
          step('img:assets/fun/chicken.webp', 'Besle'),
          arrow,
          step('egg', 'Ürün'),
          arrow,
          step('chip', 'Jeton'),
        ]),
      ),
    );
  }

  // ───────────────────────── iskelet ─────────────────────────
  @override
  Widget build(BuildContext context) {
    // Sistemde "animasyonları kapat" açıksa sürekli animasyonlar durur (erişilebilirlik;
    // ekran turu aracı da ancak ekran durgunken okuyabiliyor).
    final calm = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (calm && _clock.isAnimating) {
      _clock.stop();
    } else if (!calm && !_clock.isAnimating) {
      _clock.repeat();
    }
    return Scaffold(
      backgroundColor: const Color(0xFF0D0819),
      body: Container(
        // Royal Night köy: gün batımı moru gökyüzünden koyu çayıra geçiş.
        decoration: const BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF2A1462), Color(0xFF4A1F6E), Color(0xFF1C3A3A), Color(0xFF0B1A14)], stops: [0, .35, .75, 1]),
        ),
        child: SafeArea(
          child: Column(children: [
            _topBar(),
            Expanded(
              child: !_loaded
                  ? const Center(child: CircularProgressIndicator())
                  : AnimatedSwitcher(
                      duration: const Duration(milliseconds: 320),
                      transitionBuilder: (c, a) => FadeTransition(opacity: a, child: SlideTransition(position: Tween(begin: const Offset(.03, 0), end: Offset.zero).animate(a), child: c)),
                      child: KeyedSubtree(key: ValueKey(_tab), child: _tab == 0 ? _petTab() : _farmTab()),
                    ),
            ),
          ]),
        ),
      ),
    );
  }
}

// ═══════════════════════ Evcil dost sahnesi ═══════════════════════
class _PetStage extends StatefulWidget {
  const _PetStage({required this.kind, required this.mood, required this.sleeping, required this.clock, required this.action, required this.actionKey, required this.onTap});
  final String kind;
  final String mood;
  final bool sleeping;
  final Animation<double> clock;
  final String action;
  final int actionKey;
  final VoidCallback onTap;

  @override
  State<_PetStage> createState() => _PetStageState();
}

class _PetStageState extends State<_PetStage> with TickerProviderStateMixin {
  late final AnimationController _act = AnimationController(vsync: this, duration: const Duration(milliseconds: 1800))..addListener(_syncPose);
  String _running = '';
  final List<_Fx> _local = [];
  // Gerçek animasyon: her eylem bir poz dizisi oynatır; boşta dost kendi kendine
  // göz kırpar, etrafı merak eder, esner. Poz değişince görsel yumuşak geçer.
  String _pose = '';
  Timer? _idleTimer;
  int _idleStep = 0;
  static const _idleCycle = ['happy', 'wink', 'curious', 'happy', 'attention', 'love', 'content', 'surprised', 'happy', 'celebrate', 'yawn'];

  @override
  void initState() {
    super.initState();
    _idleTimer = Timer.periodic(const Duration(milliseconds: 3200), (_) {
      if (!mounted || _act.isAnimating) return;
      _idleStep = (_idleStep + 1) % _idleCycle.length;
      _syncPose();
    });
  }

  String _precached = '';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _precache();
  }

  void _precache() {
    if (_precached == widget.kind) return;
    _precached = widget.kind;
    // Poz geçişleri takılmasın: dostun tüm pozları önceden belleğe alınır.
    for (final pose in mascotPoses) {
      unawaited(precacheImage(ResizeImage(AssetImage(mascotPoseAsset(widget.kind, pose)), height: 700), context, onError: (_, __) {}));
    }
  }

  String _sequencePose(String action, double a) => action.startsWith('pose:') ? action.substring(5) : switch (action) {
        'feed' => a < .14 ? 'request' : (a < .80 ? 'eating' : 'content'),
        'play' => a < .18 ? 'attention' : (a < .78 ? 'play' : 'celebrate'),
        'bath' => a < .12 ? 'surprised' : (a < .82 ? 'clean' : 'content'),
        'tap' => widget.sleeping ? 'yawn' : (a < .5 ? 'surprised' : 'wink'),
        _ => a < .65 ? 'love' : 'content',
      };

  void _syncPose() {
    String next;
    if (_act.isAnimating && _running.isNotEmpty) {
      next = _sequencePose(_running, _act.value);
    } else if (widget.sleeping) {
      next = 'sleep';
    } else if (widget.mood == 'hungry') {
      next = _idleStep.isEven ? 'request' : 'sad';
    } else if (widget.mood == 'sad') {
      next = 'sad';
    } else {
      next = _idleCycle[_idleStep];
    }
    if (next != _pose && mounted) setState(() => _pose = next);
  }

  @override
  void didUpdateWidget(covariant _PetStage old) {
    super.didUpdateWidget(old);
    if (old.sleeping != widget.sleeping || old.mood != widget.mood || old.kind != widget.kind) {
      if (old.kind != widget.kind) _precache();
      WidgetsBinding.instance.addPostFrameCallback((_) => _syncPose());
    }
    if (old.actionKey != widget.actionKey && widget.action.isNotEmpty) {
      _running = widget.action;
      _act.duration = Duration(milliseconds: widget.action.startsWith('pose:') ? 3200 : switch (widget.action) { 'feed' => 2800, 'play' => 2200, 'bath' => 2200, 'tap' => 900, _ => 1700 });
      _act.forward(from: 0).whenComplete(_syncPose);
      final kind = switch (widget.action) { 'bath' => 'bubbles', 'pet' || 'love' => 'hearts', 'play' => 'sparkles', _ => '' };
      if (kind.isNotEmpty) {
        final fx = _Fx('stage', const Offset(.4, .5), FunParticles(kind: kind, count: kind == 'bubbles' ? 22 : 12, duration: const Duration(milliseconds: 1600)), const Size(320, 320));
        setState(() => _local.add(fx));
        Future<void>.delayed(const Duration(milliseconds: 1800), () {
          if (mounted) setState(() => _local.remove(fx));
        });
      }
      if (widget.action == 'feed') {
        Future<void>.delayed(const Duration(milliseconds: 700), () {
          if (!mounted) return;
          final fx = _Fx('stage', const Offset(.52, .78), const FunParticles(kind: 'crumbs', count: 12, duration: Duration(milliseconds: 1100)), const Size(160, 160));
          setState(() => _local.add(fx));
          Future<void>.delayed(const Duration(milliseconds: 1300), () {
            if (mounted) setState(() => _local.remove(fx));
          });
        });
      }
    }
  }

  @override
  void dispose() {
    _idleTimer?.cancel();
    _act.dispose();
    super.dispose();
  }

  String get _image {
    if (_pose.isEmpty) WidgetsBinding.instance.addPostFrameCallback((_) => _syncPose());
    return mascotPoseAsset(widget.kind, _pose.isEmpty ? (widget.sleeping ? 'sleep' : 'happy') : _pose);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final w = c.maxWidth, h = c.maxHeight;
      final petH = h * .7;
      final sad = widget.mood == 'hungry' || widget.mood == 'sad';
      final dogSleep = widget.kind == 'dog' && widget.sleeping;
      return Stack(clipBehavior: Clip.none, children: [
        // gölge
        Positioned(
          left: w * .4 - petH * .42,
          top: h * .9 - petH * .07,
          width: petH * .84,
          height: petH * .14,
          child: const DecoratedBox(decoration: ShapeDecoration(shape: OvalBorder(), gradient: RadialGradient(colors: [Color(0x66000000), Color(0x00000000)]))),
        ),
        // dost
        Positioned(
          left: w * .4 - petH * .55,
          top: h * .9 - petH,
          width: petH * 1.1,
          height: petH,
          child: GestureDetector(
            onTap: widget.onTap,
            child: AnimatedBuilder(
              animation: Listenable.merge([widget.clock, _act]),
              builder: (context, child) {
                final t = widget.clock.value;
                final a = _act.value;
                final breathe = math.sin(t * math.pi * 2 * (widget.sleeping ? 3 : 5));
                var sx = 1 + .012 * breathe, sy = 1 - .018 * breathe;
                var dy = 0.0, rot = 0.0, dx = 0.0;
                if (_act.isAnimating || a > 0 && a < 1) {
                  switch (_running) {
                    case 'tap':
                    case 'pet':
                    case 'love':
                      final j = math.sin(a * math.pi);
                      dy = -petH * .12 * j;
                      sy *= 1 + .08 * j;
                      sx *= 1 - .05 * j;
                      if (a < .15 || a > .85) {
                        sy *= .92;
                        sx *= 1.06;
                      }
                    case 'feed':
                      // kaba eğil, ham ham
                      final lean = a < .25 ? a / .25 : (a > .85 ? (1 - a) / .15 : 1.0);
                      rot = .1 * lean;
                      dx = petH * .06 * lean;
                      dy = petH * .04 * lean + petH * .015 * math.sin(a * math.pi * 14) * lean;
                    case 'play':
                      final hop = (math.sin(a * math.pi * 3)).abs();
                      dy = -petH * .16 * hop;
                      rot = .08 * math.sin(a * math.pi * 3);
                    case 'bath':
                      rot = .07 * math.sin(a * math.pi * 10) * (1 - a);
                  }
                } else if (!widget.sleeping && !sad) {
                  // arada bir kendiliğinden zıpla / kafa salla
                  final ph = (t * 4) % 1;
                  if (ph < .08) dy = -petH * .05 * math.sin(ph / .08 * math.pi);
                  rot = .025 * math.sin(t * math.pi * 2 * 2);
                } else if (sad) {
                  rot = -.03;
                  dy = petH * .02;
                }
                Widget img = child!;
                if (widget.kind == 'dog' && (sad || dogSleep)) {
                  img = ColorFiltered(
                    colorFilter: ColorFilter.matrix(_saturation(dogSleep ? .55 : .5, dogSleep ? .8 : .92)),
                    child: img,
                  );
                }
                return Transform.translate(
                  offset: Offset(dx, dy),
                  child: Transform.rotate(
                    angle: rot,
                    alignment: Alignment.bottomCenter,
                    child: Transform(alignment: Alignment.bottomCenter, transform: Matrix4.diagonal3Values(sx, sy, 1), child: img),
                  ),
                );
              },
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 240),
                switchInCurve: Curves.easeOut,
                layoutBuilder: (cur, prev) => Stack(alignment: Alignment.bottomCenter, children: [...prev, if (cur != null) cur]),
                transitionBuilder: (c, a) => FadeTransition(opacity: a, child: ScaleTransition(scale: Tween(begin: .97, end: 1.0).animate(a), alignment: Alignment.bottomCenter, child: c)),
                child: Image.asset(
                  _image,
                  key: ValueKey(_image),
                  fit: BoxFit.contain,
                  alignment: Alignment.bottomCenter,
                  cacheHeight: 700,
                  filterQuality: FilterQuality.medium,
                  errorBuilder: (_, __, ___) => Image.asset(mascotPoseFallback(widget.kind), fit: BoxFit.contain, alignment: Alignment.bottomCenter),
                ),
              ),
            ),
          ),
        ),
        // mama kabı (besleme sırasında kayarak gelir)
        AnimatedBuilder(
          animation: _act,
          builder: (context, _) {
            if (_running != 'feed' || !_act.isAnimating) return const SizedBox.shrink();
            final a = _act.value;
            final slide = a < .18 ? Curves.easeOutBack.transform(a / .18) : (a > .88 ? 1 - (a - .88) / .12 : 1.0);
            final full = a < .7;
            final bw = petH * .34;
            return Positioned(
              left: w * .4 + petH * .1 + (1 - slide) * w * .5,
              top: h * .9 - bw * .8,
              width: bw,
              height: bw,
              child: FunArt(full ? 'bowl_full' : 'bowl_empty', size: bw),
            );
          },
        ),
        // top (oyun)
        AnimatedBuilder(
          animation: _act,
          builder: (context, _) {
            if (_running != 'play' || !_act.isAnimating) return const SizedBox.shrink();
            final a = _act.value;
            final bx = w * (.95 - a * .75);
            final by = h * .88 - (math.sin(a * math.pi * 3)).abs() * h * .35;
            final bs = petH * .16;
            return Positioned(left: bx - bs / 2, top: by - bs, width: bs, height: bs, child: Transform.rotate(angle: -a * 12, child: FunArt('ball', size: bs)));
          },
        ),
        // ruh hali balonu
        Positioned(
          left: w * .4 + petH * .3,
          top: h * .9 - petH * 1.02,
          child: AnimatedBuilder(
            animation: widget.clock,
            builder: (context, _) {
              final t = widget.clock.value;
              final bob = math.sin(t * math.pi * 2 * 3) * 4;
              if (widget.sleeping) {
                return Transform.translate(offset: Offset(0, bob), child: _zzz(t));
              }
              if (!sad) return const SizedBox.shrink();
              return Transform.translate(
                offset: Offset(0, bob),
                child: _bubble(widget.mood == 'hungry' ? const FunArt('bowl_empty', size: 34) : const FunArt('ball', size: 30)),
              );
            },
          ),
        ),
        for (final f in _local)
          Positioned(
            key: f.key,
            left: f.pos.dx * w - f.size.width / 2,
            top: f.pos.dy * h - f.size.height / 2,
            width: f.size.width,
            height: f.size.height,
            child: f.child,
          ),
      ]);
    });
  }

  static List<double> _saturation(double s, double bright) {
    const rw = .2126, gw = .7152, bw = .0722;
    final a = (1 - s) * rw, b = (1 - s) * gw, c = (1 - s) * bw;
    return <double>[
      (a + s) * bright, b * bright, c * bright, 0, 0,
      a * bright, (b + s) * bright, c * bright, 0, 0,
      a * bright, b * bright, (c + s) * bright, 0, 0,
      0, 0, 0, 1, 0,
    ];
  }

  Widget _bubble(Widget child) => Container(
        padding: const EdgeInsets.all(7),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          boxShadow: const [BoxShadow(color: Color(0x55000000), blurRadius: 8, offset: Offset(0, 3))],
        ),
        child: child,
      );

  Widget _zzz(double t) => SizedBox(
        width: 70,
        height: 60,
        child: Stack(children: [
          for (var i = 0; i < 3; i++)
            Builder(builder: (context) {
              final ph = ((t * 3) + i / 3) % 1;
              return Positioned(
                left: 6 + ph * 40 + i * 4,
                top: 44 - ph * 44,
                child: Opacity(
                  opacity: (ph < .2 ? ph / .2 : (1 - ph)).clamp(0.0, 1.0),
                  child: Text('Z', style: TextStyle(fontFamily: OkeyXFonts.number, fontSize: 14 + ph * 12, color: const Color(0xFFBFD8FF), shadows: const [Shadow(color: Colors.black54, blurRadius: 4)])),
                ),
              );
            }),
        ]),
      );
}

// ═══════════════════════ Tarla ═══════════════════════
class _PlotView extends StatelessWidget {
  const _PlotView({required this.clock, required this.crop, required this.stage, required this.ready, required this.watered, required this.empty, required this.label, required this.seed});
  final Animation<double> clock;
  final String crop;
  final double stage;
  final bool ready;
  final bool watered;
  final bool empty;
  final String label;
  final int seed;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final w = c.maxWidth, h = c.maxHeight;
      return Stack(clipBehavior: Clip.none, children: [
        Positioned.fill(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: w * .05, vertical: h * .08),
            child: RepaintBoundary(child: CustomPaint(painter: _SoilOnly(watered && !empty))),
          ),
        ),
        if (!empty)
          Positioned.fill(
            child: AnimatedBuilder(
              animation: clock,
              builder: (context, _) {
                final t = clock.value;
                final sway = math.sin(t * math.pi * 2 * 2 + seed) * .04;
                final bounce = ready ? (math.sin(t * math.pi * 2 * 6 + seed)).abs() * h * .05 : 0.0;
                return Transform.translate(
                  offset: Offset(0, -bounce),
                  child: CustomPaint(painter: _CropRow(crop, stage, sway)),
                );
              },
            ),
          ),
        if (ready)
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: clock,
                builder: (context, _) => CustomPaint(painter: _Twinkle(clock.value, seed)),
              ),
            ),
          ),
        if (empty)
          Center(
            child: AnimatedBuilder(
              animation: clock,
              builder: (context, child) {
                final k = (math.sin(clock.value * math.pi * 2 * 4 + seed) + 1) / 2;
                return Transform.scale(scale: .92 + .1 * k, child: Opacity(opacity: .75 + .25 * k, child: child));
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(color: const Color(0xCC0B1610), borderRadius: BorderRadius.circular(99), border: Border.all(color: const Color(0xFF9CF7C9))),
                child: const Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.add_rounded, size: 15, color: Color(0xFF9CF7C9)),
                  Text('EK', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12, color: Color(0xFF9CF7C9))),
                ]),
              ),
            ),
          ),
        if (!empty)
          Positioned(
            left: 0,
            right: 0,
            bottom: -2,
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  gradient: ready ? const LinearGradient(colors: [Color(0xFFFFE08A), Color(0xFFE2B24A)]) : null,
                  color: ready ? null : const Color(0xD90B1610),
                  borderRadius: BorderRadius.circular(99),
                  border: Border.all(color: ready ? Colors.white : Colors.white24),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (!ready) ...[
                    SizedBox(width: 11, height: 11, child: CircularProgressIndicator(value: stage, strokeWidth: 2.2, color: const Color(0xFF9CF7C9), backgroundColor: Colors.white12)),
                    const SizedBox(width: 4),
                  ],
                  Text(label, style: TextStyle(fontWeight: FontWeight.w900, fontSize: 10.5, color: ready ? const Color(0xFF2A1A04) : Colors.white)),
                ]),
              ),
            ),
          ),
        if (!empty && !ready && !watered)
          Positioned(
            right: w * .04,
            top: h * .02,
            child: AnimatedBuilder(
              animation: clock,
              builder: (context, child) => Transform.translate(offset: Offset(0, math.sin(clock.value * math.pi * 2 * 5 + seed) * 3), child: child),
              child: Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(color: const Color(0xFF2B8BD8), shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 1.5), boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 4)]),
                child: const Icon(Icons.water_drop_rounded, size: 14, color: Colors.white),
              ),
            ),
          ),
      ]);
    });
  }
}

class _SoilOnly extends CustomPainter {
  _SoilOnly(this.wet);
  final bool wet;
  @override
  void paint(Canvas canvas, Size size) => paintSoil(canvas, Offset.zero & size, wet: wet);
  @override
  bool shouldRepaint(covariant _SoilOnly old) => old.wet != wet;
}

class _CropRow extends CustomPainter {
  _CropRow(this.crop, this.stage, this.sway);
  final String crop;
  final double stage;
  final double sway;

  @override
  void paint(Canvas canvas, Size s) {
    final cw = s.width * .3, ch = s.height * .86;
    for (var i = 0; i < 3; i++) {
      final cx = s.width * (.2 + i * .3);
      canvas.save();
      canvas.translate(cx, s.height * .84);
      canvas.rotate(sway * (i.isEven ? 1 : -1));
      canvas.translate(-cw / 2, -ch);
      paintCrop(canvas, Size(cw, ch), crop, stage);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _CropRow old) => old.crop != crop || old.stage != stage || old.sway != sway;
}

class _Twinkle extends CustomPainter {
  _Twinkle(this.t, this.seed);
  final double t;
  final int seed;
  @override
  void paint(Canvas canvas, Size s) {
    final rnd = math.Random(seed * 31 + 7);
    for (var i = 0; i < 5; i++) {
      final ph = (t * 4 + rnd.nextDouble()) % 1;
      final a = math.sin(ph * math.pi);
      paintSparkle(canvas, Offset(s.width * (.1 + rnd.nextDouble() * .8), s.height * (.05 + rnd.nextDouble() * .6)), 4 + 5 * a, const Color(0xFFFFF1A8), alpha: a);
    }
  }

  @override
  bool shouldRepaint(covariant _Twinkle old) => old.t != t;
}

class _LockedPlot extends StatelessWidget {
  const _LockedPlot({required this.price, required this.buyable});
  final int price;
  final bool buyable;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(4),
        child: DecoratedBox(
          decoration: BoxDecoration(color: buyable ? const Color(0x33000000) : const Color(0x55000000), borderRadius: BorderRadius.circular(14)),
          child: Center(
            child: buyable
                ? Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(color: const Color(0xE60B1610), borderRadius: BorderRadius.circular(99), border: Border.all(color: _gold)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(Icons.lock_open_rounded, size: 14, color: _gold),
                      const SizedBox(width: 3),
                      const FunArt('coin', size: 13),
                      const SizedBox(width: 2),
                      Text(_money(price), style: const TextStyle(fontFamily: OkeyXFonts.number, fontSize: 12, color: _gold)),
                    ]),
                  )
                : const Icon(Icons.lock_rounded, size: 18, color: Colors.white54),
          ),
        ),
      );
}

// ═══════════════════════ Çiftlik hayvanı ═══════════════════════
class _AnimalView extends StatelessWidget {
  const _AnimalView({required this.kind, required this.clock, required this.phase, required this.hungry, required this.stored, required this.nextIn, required this.every, required this.width, required this.height, this.act = '', this.actAt});
  final String act;
  final DateTime? actAt;
  final String kind;
  final Animation<double> clock;
  final double phase;
  final bool hungry;
  final int stored;
  final int nextIn;
  final int every;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final chicken = kind == 'chicken';
    return AnimatedBuilder(
      animation: clock,
      builder: (context, child) {
        final t = clock.value * math.pi * 2;
        // Kısa eylem animasyonu: yem yeme (baş eğip kemirme), sevinç (zıplama), ses (gerinme).
        final ms = actAt == null ? 99999 : DateTime.now().difference(actAt!).inMilliseconds;
        final dur = switch (act) { 'eat' => 2600, 'joy' => 1100, 'talk' => 900, _ => 0 };
        final active = ms < dur;
        final p = active ? ms / dur : 0.0;
        final eating = active && act == 'eat';
        // gezinme: ileri-geri, yön değiştirirken döner (eylem sırasında durur)
        final still = hungry || active;
        final walk = math.sin(t + phase);
        final dir = math.cos(t + phase) >= 0 ? 1.0 : -1.0;
        final dx = still ? 0.0 : walk * width * (chicken ? .14 : .05);
        final step = still ? 0.0 : (math.sin(t * (chicken ? 14 : 8) + phase)).abs();
        final peck = chicken && !still && ((clock.value * 3 + phase) % 1) < .12;
        final env = active ? math.sin(math.pi * p) : 0.0;
        final eatTilt = eating ? (chicken ? .42 : .16) * math.min(1.0, env * 2.2) + .05 * math.sin(ms / 1000 * math.pi * 2 * (chicken ? 5 : 2.4)) * env : 0.0;
        final hop = active && act == 'joy' ? (math.sin(p * math.pi * 3)).abs() * height * .16 * (1 - p) : 0.0;
        final stretch = active && act == 'talk' ? 1 + .08 * math.sin(p * math.pi) : 1.0;
        return Stack(clipBehavior: Clip.none, children: [
          // gölge
          Positioned(
            left: 20 + dx + width * .12,
            bottom: 0,
            width: width * .76,
            height: height * .09,
            child: const DecoratedBox(decoration: ShapeDecoration(shape: OvalBorder(), gradient: RadialGradient(colors: [Color(0x55000000), Color(0x00000000)]))),
          ),
          Positioned(
            left: 20 + dx,
            bottom: height * .02 + step * height * .035 + hop,
            width: width,
            height: height,
            child: Transform.rotate(
              angle: eating ? eatTilt * dir : (peck ? .35 * dir : (hungry ? -.04 : 0)),
              alignment: Alignment.bottomCenter,
              child: Transform(
                alignment: Alignment.bottomCenter,
                transform: Matrix4.diagonal3Values(dir * (2 - stretch), stretch, 1),
                child: hungry
                    ? ColorFiltered(colorFilter: const ColorFilter.matrix(<double>[.75, .2, .05, 0, 0, .1, .8, .05, 0, 0, .1, .2, .65, 0, 0, 0, 0, 0, 1, 0]), child: child)
                    : child,
              ),
            ),
          ),
          if (eating)
            Positioned(
              left: 20 + width * (dir > 0 ? .62 : .08),
              bottom: 0,
              width: width * .32,
              height: width * .32,
              child: Opacity(opacity: math.min(1.0, env * 3), child: FunArt('feed', size: width * .32)),
            ),
          // durum balonu
          Positioned(
            left: 20 + dx + width / 2 - 26,
            top: -2 + math.sin(t * 3 + phase) * 3,
            width: 52,
            height: 34,
            child: Center(child: _status()),
          ),
        ]);
      },
      child: Image.asset(chicken ? 'assets/fun/chicken.webp' : 'assets/fun/cow.webp', fit: BoxFit.contain, alignment: Alignment.bottomCenter, cacheHeight: 360, filterQuality: FilterQuality.medium),
    );
  }

  Widget _status() {
    if (stored > 0) {
      return Container(
        padding: const EdgeInsets.fromLTRB(3, 2, 7, 2),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(99), boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 5, offset: Offset(0, 2))]),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          FunArt(kind == 'chicken' ? 'egg' : 'milk', size: 22),
          Text('$stored', style: const TextStyle(fontFamily: OkeyXFonts.number, fontSize: 13, color: Color(0xFF2A1A04))),
        ]),
      );
    }
    if (hungry) {
      return Container(
        padding: const EdgeInsets.fromLTRB(3, 2, 7, 2),
        decoration: BoxDecoration(color: const Color(0xFFFFF1E0), borderRadius: BorderRadius.circular(99), border: Border.all(color: const Color(0xFFE2457A), width: 1.4)),
        child: const Row(mainAxisSize: MainAxisSize.min, children: [
          FunArt('feed', size: 20),
          Text('AÇ', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 10.5, color: Color(0xFFB0163F))),
        ]),
      );
    }
    final frac = every <= 0 ? 0.0 : (1 - nextIn / every).clamp(0.0, 1.0);
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: const BoxDecoration(color: Color(0xCC0B1610), shape: BoxShape.circle),
      child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(value: frac, strokeWidth: 2.6, color: const Color(0xFF9CF7C9), backgroundColor: Colors.white12)),
    );
  }
}
