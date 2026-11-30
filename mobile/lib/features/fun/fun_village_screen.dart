import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/app_theme.dart';
import '../../core/game_audio.dart';
import '../lobby/lobby_api.dart';
import '../../widgets/animated_frame.dart';

/// Eğlence Köyü: evcil dost (kedi/köpek) + çiftlik.
/// Dost günlük ALTIN verir, çiftlik SALON JETONU (slot) verir.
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

String _money(int v) {
  if (v >= 1000000) return '${(v / 1000000).toStringAsFixed(v % 1000000 == 0 ? 0 : 1)}M';
  if (v >= 1000) return '${(v / 1000).toStringAsFixed(v % 1000 == 0 ? 0 : 1)}K';
  return '$v';
}

String _dur(int s) {
  if (s <= 0) return 'HAZIR';
  if (s < 60) return '$s sn';
  if (s < 3600) return '${s ~/ 60} dk ${s % 60 > 0 ? '${s % 60} sn' : ''}'.trim();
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
      'nothing_to_help' => 'Arkadaşının sulanacak tarlası yok.',
      'friends_only' => 'Yalnız arkadaşlarının çiftliğine yardım edebilirsin.',
      'animal_max' => 'Bu hayvandan en fazla sayıya ulaştın.',
      'plot_max' => 'Bütün tarlalar açık.',
      'help_daily_limit' => 'Bugünkü yardım hakkın doldu.',
      _ => 'İşlem tamamlanamadı.',
    };

class _FunVillageScreenState extends State<FunVillageScreen> with TickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 2, vsync: this, initialIndex: widget.initialTab.clamp(0, 1));
  // Tek "saat" denetleyicisi: bütün çizimler buna bağlı (setState yok, kasma yok).
  late final AnimationController _clock = AnimationController(vsync: this, duration: const Duration(seconds: 6))..repeat();
  Map<String, dynamic> _pets = const {};
  Map<String, dynamic> _farm = const {};
  bool _busy = false;
  String _reaction = '';
  int _reactionKey = 0;
  final List<_Burst> _bursts = [];
  Timer? _tick;
  int _secondsSinceLoad = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _secondsSinceLoad++);
      if (_secondsSinceLoad % 30 == 0) unawaited(_load(silent: true));
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    _clock.dispose();
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    try {
      final r = await Future.wait([widget.api.pets(), widget.api.farm()]);
      if (!mounted) return;
      setState(() {
        _pets = r[0];
        _farm = r[1];
        _secondsSinceLoad = 0;
      });
    } catch (e) {
      if (!silent && mounted) _toast('Bağlantı kurulamadı.');
    }
  }

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text), behavior: SnackBarBehavior.floating, duration: const Duration(milliseconds: 1800)));
  }

  void _sfx(String name, [double v = .7]) => unawaited(GameAudio.sfx(name, enabled: widget.soundEnabled, volume: v));

  Future<Map<String, dynamic>?> _run(Future<Map<String, dynamic>> Function() call) async {
    if (_busy) return null;
    setState(() => _busy = true);
    try {
      final out = await call();
      if (out['ok'] != true) {
        _toast(_err('${out['code'] ?? ''}'));
        return null;
      }
      return out;
    } catch (e) {
      _toast(_err('$e'));
      return null;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _burst(String kind, int amount) {
    setState(() => _bursts.add(_Burst(kind, amount, UniqueKey())));
  }

  // ───────────────────────── EVCİL DOST ─────────────────────────
  Future<void> _adopt(String kind) async {
    final ctrl = TextEditingController(text: kind == 'cat' ? 'Pamuk' : 'Karabaş');
    final name = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: const Color(0xFF16261E),
        title: Text(kind == 'cat' ? 'Kedini sahiplen' : 'Köpeğini sahiplen'),
        content: TextField(controller: ctrl, maxLength: 16, decoration: const InputDecoration(labelText: 'Adı')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('VAZGEÇ')),
          FilledButton(onPressed: () => Navigator.pop(c, ctrl.text.trim()), child: const Text('SAHİPLEN')),
        ],
      ),
    );
    if (name == null) return;
    final out = await _run(() => widget.api.adoptPet(kind, name));
    if (out != null) {
      _sfx('reward');
      _react('love');
      await _load(silent: true);
    }
  }

  void _react(String kind) => setState(() {
        _reaction = kind;
        _reactionKey++;
      });

  Future<void> _petAction(String kind, String action) async {
    final out = await _run(() => widget.api.petAction(kind, action));
    if (out == null) return;
    _react(switch (action) { 'feed' => 'food', 'play' => 'ball', 'bath' => 'bubbles', _ => 'love' });
    _sfx(switch (action) { 'feed' => 'gift_coffee', 'play' => 'gift_pop', 'bath' => 'gift_splash', _ => 'gift_kiss' }, .65);
    if (out['leveled_up'] == true) {
      _toast('Dostun seviye atladı! Günlük ödülü büyüdü.');
      _sfx('reward');
    }
    await _load(silent: true);
  }

  Future<void> _petCollect(String kind) async {
    final out = await _run(() => widget.api.petCollect(kind));
    if (out == null) return;
    final coins = _i(out['coins']);
    _burst('coin', coins);
    _sfx('coin_shower', .8);
    _toast('+${_money(coins)} altın');
    widget.onWalletChanged?.call();
    await _load(silent: true);
  }

  Widget _petsTab() {
    final pets = _l(_pets['pets']).map(_m).toList();
    final owned = pets.map((p) => '${p['kind']}').toSet();
    return ListView(padding: const EdgeInsets.all(12), children: [
      _infoStrip(Icons.pets_rounded, 'Dostunu besle, sev, oynat. Keyfi yerinde olursa her gün ALTIN getirir.', 'Bugün ${_money(_i(_pets['earned_today']))} / ${_money(_i(_pets['daily_cap']))}'),
      const SizedBox(height: 10),
      for (final p in pets) Padding(padding: const EdgeInsets.only(bottom: 12), child: _petCard(p)),
      if (owned.length < 2)
        Row(children: [
          for (final k in const ['cat', 'dog'])
            if (!owned.contains(k))
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: _adoptCard(k),
                ),
              ),
        ]),
    ]);
  }

  Widget _adoptCard(String kind) => _card(
        child: Column(children: [
          SizedBox(height: 120, child: _PetView(kind: kind, mood: 'happy', clock: _clock, reaction: '', reactionKey: 0)),
          Text(kind == 'cat' ? 'KEDİ' : 'KÖPEK', style: const TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1)),
          const SizedBox(height: 6),
          FilledButton.icon(onPressed: _busy ? null : () => unawaited(_adopt(kind)), icon: const Icon(Icons.favorite_rounded, size: 16), label: const Text('SAHİPLEN')),
        ]),
      );

  Widget _petCard(Map<String, dynamic> p) {
    final kind = '${p['kind']}';
    final mood = '${p['mood']}';
    final cds = _m(p['cooldowns']);
    int left(String a) => math.max(0, _i(cds[a]) - _secondsSinceLoad);
    final moodText = switch (mood) { 'happy' => 'Çok mutlu', 'hungry' => 'Acıktı!', 'sad' => 'Canı sıkılıyor', _ => 'Keyfi yerinde' };
    return _card(
      glow: mood == 'happy' ? OkeyXColors.mint : mood == 'ok' ? OkeyXColors.gold : OkeyXColors.danger,
      child: LayoutBuilder(builder: (context, c) {
        final wide = c.maxWidth > 560;
        final art = SizedBox(height: wide ? 210 : 180, child: _PetView(kind: kind, mood: mood, clock: _clock, reaction: _reaction, reactionKey: _reactionKey));
        final info = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text('${p['name']}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900))),
            _pill('SV ${_i(p['level'], fallback: 1)}', OkeyXColors.gold),
          ]),
          Text('${p['kind_name']} • $moodText', style: TextStyle(fontSize: 11, color: Colors.white.withValues(alpha: .6), fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          _bar('TOKLUK', _d(p['hunger']) / 100, const Color(0xFFFFB14D)),
          const SizedBox(height: 5),
          _bar('KEYİF', _d(p['joy']) / 100, const Color(0xFFFF7AA8)),
          const SizedBox(height: 10),
          Wrap(spacing: 6, runSpacing: 6, children: [
            _actionBtn(Icons.restaurant_rounded, 'BESLE', left('feed'), () => _petAction(kind, 'feed')),
            _actionBtn(Icons.favorite_rounded, 'SEV', left('pet'), () => _petAction(kind, 'pet')),
            _actionBtn(Icons.sports_baseball_rounded, 'OYNAT', left('play'), () => _petAction(kind, 'play')),
            _actionBtn(Icons.bathtub_rounded, 'YIKA', left('bath'), () => _petAction(kind, 'bath')),
          ]),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: p['daily_claimed'] == true ? Colors.white12 : OkeyXColors.gold, foregroundColor: const Color(0xFF1B140A)),
              onPressed: _busy || p['daily_claimed'] == true ? null : () => unawaited(_petCollect(kind)),
              icon: const Icon(Icons.savings_rounded, size: 18),
              label: Text(p['daily_claimed'] == true ? 'BUGÜN ALINDI' : 'GÜNLÜK HEDİYE • ${_money(_i(p['daily_reward']))} ALTIN', style: const TextStyle(fontWeight: FontWeight.w900)),
            ),
          ),
        ]);
        return wide
            ? Row(children: [Expanded(flex: 5, child: art), const SizedBox(width: 12), Expanded(flex: 6, child: info)])
            : Column(children: [art, const SizedBox(height: 8), info]);
      }),
    );
  }

  Widget _actionBtn(IconData icon, String label, int wait, VoidCallback onTap) => SizedBox(
        height: 38,
        child: OutlinedButton.icon(
          style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: BorderSide(color: wait > 0 ? Colors.white12 : OkeyXColors.mint.withValues(alpha: .55)), padding: const EdgeInsets.symmetric(horizontal: 10)),
          onPressed: _busy || wait > 0 ? null : onTap,
          icon: Icon(icon, size: 16),
          label: Text(wait > 0 ? _dur(wait) : label, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900)),
        ),
      );

  // ───────────────────────── ÇİFTLİK ─────────────────────────
  Future<void> _plotTap(int slot, Map<String, dynamic> plot) async {
    if (plot['empty'] == true) {
      final crop = await _pickCrop();
      if (crop == null) return;
      final out = await _run(() => widget.api.farmOp('plant', slot: slot, crop: crop));
      if (out != null) {
        _sfx('tile_drop', .6);
        await _load(silent: true);
      }
      return;
    }
    final left = math.max(0, _i(plot['seconds_left']) - _secondsSinceLoad);
    if (left <= 0) {
      final out = await _run(() => widget.api.farmOp('harvest', slot: slot));
      if (out != null) _afterHarvest(out);
      return;
    }
    if (plot['watered'] != true) {
      final out = await _run(() => widget.api.farmOp('water', slot: slot));
      if (out != null) {
        _sfx('gift_splash', .6);
        _toast('Sulandı • %20 daha erken olgunlaşacak');
        await _load(silent: true);
      }
    } else {
      _toast('${plot['name']} büyüyor • ${_dur(left)}');
    }
  }

  void _afterHarvest(Map<String, dynamic> out) {
    final got = _i(out['salon_chips_gained']);
    _burst('chip', got);
    _sfx('coin_shower', .75);
    _toast(out['capped'] == true ? '+${_money(got)} salon jetonu • bugünkü sınıra ulaştın' : '+${_money(got)} salon jetonu');
    widget.onWalletChanged?.call();
    unawaited(_load(silent: true));
  }

  Future<String?> _pickCrop() => showModalBottomSheet<String>(
        context: context,
        backgroundColor: const Color(0xFF13211A),
        builder: (c) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('NE EKELİM?', style: TextStyle(fontWeight: FontWeight.w900, color: OkeyXColors.gold, letterSpacing: 1)),
              const SizedBox(height: 8),
              for (final cr in _l(_farm['crops']).map(_m))
                ListTile(
                  dense: true,
                  leading: SizedBox(width: 40, height: 40, child: CustomPaint(painter: _CropPainter('${cr['id']}', 1, 0))),
                  title: Text('${cr['name']}', style: const TextStyle(fontWeight: FontWeight.w900)),
                  subtitle: Text('${_dur(_i(cr['seconds']))} • +${_money(_i(cr['reward']))} salon jetonu'),
                  onTap: () => Navigator.pop(c, '${cr['id']}'),
                ),
            ]),
          ),
        ),
      );

  Future<void> _harvestAll() async {
    final out = await _run(() => widget.api.farmOp('harvest'));
    if (out != null) _afterHarvest(out);
  }

  Future<void> _collectAnimals() async {
    final out = await _run(() => widget.api.farmOp('collect_animals'));
    if (out != null) _afterHarvest(out);
  }

  Future<void> _buy(String op, {String kind = ''}) async {
    final out = await _run(() => widget.api.farmOp(op, kind: kind));
    if (out != null) {
      _sfx('reward');
      widget.onWalletChanged?.call();
      await _load(silent: true);
    }
  }

  Future<void> _helpFriend() async {
    if (widget.friends.isEmpty) {
      _toast('Yardım etmek için önce arkadaş ekle.');
      return;
    }
    final id = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: const Color(0xFF13211A),
      builder: (c) => SafeArea(
        child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(12), children: [
          const Text('KİMİN TARLASINI SULAYALIM?', style: TextStyle(fontWeight: FontWeight.w900, color: OkeyXColors.gold)),
          for (final f in widget.friends)
            ListTile(
              leading: const Icon(Icons.water_drop_rounded, color: Color(0xFF7FD3FF)),
              title: Text('${f['name'] ?? 'Arkadaş'}'),
              onTap: () => Navigator.pop(c, '${f['id'] ?? f['player_id'] ?? ''}'),
            ),
        ]),
      ),
    );
    if (id == null || id.isEmpty) return;
    final out = await _run(() => widget.api.farmOp('help', friendId: id));
    if (out != null) {
      _sfx('gift_splash');
      _burst('chip', _i(out['salon_chips_gained']));
      _toast('Arkadaşının tarlasını suladın • +${_money(_i(out['salon_chips_gained']))} salon jetonu');
    }
  }

  Widget _farmTab() {
    final plots = _l(_farm['plots']).map(_m).toList();
    final animals = _l(_farm['animals']).map(_m).toList();
    final shop = _l(_farm['shop']).map(_m).toList();
    final ready = plots.where((p) => p['empty'] != true && math.max(0, _i(p['seconds_left']) - _secondsSinceLoad) == 0).length;
    final stored = animals.fold<int>(0, (a, x) => a + _i(x['stored']));
    final nextPlot = _farm['next_plot_price'];
    return ListView(padding: const EdgeInsets.all(12), children: [
      _infoStrip(Icons.agriculture_rounded, 'Ek, sula, topla. Ürünler SALON JETONU getirir (şans salonunda oynanır).', 'Bugün ${_money(_i(_farm['earned_today']))} / ${_money(_i(_farm['daily_cap']))}'),
      const SizedBox(height: 10),
      Row(children: [
        Expanded(child: FilledButton.icon(onPressed: _busy || ready == 0 ? null : () => unawaited(_harvestAll()), icon: const Icon(Icons.agriculture_rounded, size: 18), label: Text(ready > 0 ? 'HEPSİNİ TOPLA ($ready)' : 'OLGUN ÜRÜN YOK'))),
        const SizedBox(width: 8),
        OutlinedButton.icon(onPressed: _busy ? null : () => unawaited(_helpFriend()), icon: const Icon(Icons.water_drop_rounded, size: 16), label: const Text('ARKADAŞA YARDIM')),
      ]),
      const SizedBox(height: 10),
      _card(
        padding: const EdgeInsets.all(10),
        child: LayoutBuilder(builder: (context, c) {
          final cols = c.maxWidth > 520 ? 5 : 3;
          return GridView.count(
            crossAxisCount: cols,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: .92,
            children: [
              for (var i = 0; i < plots.length; i++) _plotTile(i, plots[i]),
              if (nextPlot != null)
                InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: _busy ? null : () => unawaited(_buy('buy_plot')),
                  child: Container(
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.white24)),
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      const Icon(Icons.add_rounded, color: Colors.white54),
                      const Text('YENİ TARLA', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900)),
                      Text('${_money(_i(nextPlot))} altın', style: const TextStyle(fontSize: 10, color: OkeyXColors.gold)),
                    ]),
                  ),
                ),
            ],
          );
        }),
      ),
      const SizedBox(height: 12),
      Row(children: [
        const Expanded(child: Text('AHIR', style: TextStyle(fontWeight: FontWeight.w900, color: OkeyXColors.gold, letterSpacing: 1))),
        FilledButton.tonalIcon(onPressed: _busy || stored == 0 ? null : () => unawaited(_collectAnimals()), icon: const Icon(Icons.egg_rounded, size: 16), label: Text(stored > 0 ? 'TOPLA ($stored)' : 'BEKLENİYOR')),
      ]),
      const SizedBox(height: 6),
      SizedBox(
        height: 150,
        child: ListView(scrollDirection: Axis.horizontal, children: [
          for (final a in animals) _animalTile(a),
          for (final s in shop)
            if (_i(s['owned']) < _i(s['max'])) _shopTile(s),
        ]),
      ),
    ]);
  }

  Widget _plotTile(int i, Map<String, dynamic> p) {
    final empty = p['empty'] == true;
    final left = empty ? 0 : math.max(0, _i(p['seconds_left']) - _secondsSinceLoad);
    final total = empty ? 1 : math.max(1, (_i(p['seconds_left']) / math.max(.001, 1 - _d(p['progress']))).round());
    final prog = empty ? 0.0 : (1 - left / total).clamp(0.0, 1.0);
    final ready = !empty && left == 0;
    return GestureDetector(
      onTap: _busy ? null : () => unawaited(_plotTap(i, p)),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF7A4E2B), Color(0xFF4E2F18)]),
          border: Border.all(color: ready ? OkeyXColors.gold : p['watered'] == true ? const Color(0xFF7FD3FF) : const Color(0xFF2B1A0D), width: ready ? 2 : 1.2),
          boxShadow: [if (ready) BoxShadow(color: OkeyXColors.gold.withValues(alpha: .35), blurRadius: 12)],
        ),
        child: Stack(children: [
          Positioned.fill(child: CustomPaint(painter: _SoilPainter(watered: p['watered'] == true))),
          if (!empty)
            Positioned.fill(
              child: AnimatedBuilder(
                animation: _clock,
                builder: (_, __) => CustomPaint(painter: _CropPainter('${p['crop']}', prog, _clock.value)),
              ),
            ),
          Positioned(
            left: 4,
            right: 4,
            bottom: 4,
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 2),
              decoration: BoxDecoration(color: Colors.black.withValues(alpha: .45), borderRadius: BorderRadius.circular(8)),
              child: Text(empty ? 'EK' : ready ? 'TOPLA!' : _dur(left), textAlign: TextAlign.center, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: ready ? OkeyXColors.gold : Colors.white)),
            ),
          ),
          if (p['helped_by'] != null)
            const Positioned(right: 4, top: 4, child: Icon(Icons.volunteer_activism_rounded, size: 14, color: Color(0xFF7FD3FF))),
        ]),
      ),
    );
  }

  Widget _animalTile(Map<String, dynamic> a) {
    final stored = _i(a['stored']);
    final maxStore = _i(a['max_store']);
    final wait = math.max(0, _i(a['seconds_to_next']) - _secondsSinceLoad);
    final status = stored >= maxStore ? 'DOLU • $stored' : '$stored/$maxStore • ${_dur(wait)}';
    return _animalBox(a, stored, status);
  }

  Widget _animalBox(Map<String, dynamic> a, int stored, String status) => Container(
        width: 120,
        margin: const EdgeInsets.only(right: 8),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(color: const Color(0xFF1C2E24), borderRadius: BorderRadius.circular(14), border: Border.all(color: stored > 0 ? OkeyXColors.gold : Colors.white12)),
        child: Column(children: [
          Expanded(child: AnimatedBuilder(animation: _clock, builder: (_, __) => CustomPaint(size: Size.infinite, painter: _AnimalPainter('${a['kind']}', _clock.value, stored)))),
          Text('${a['name']}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900)),
          Text(status, style: TextStyle(fontSize: 9.5, color: Colors.white.withValues(alpha: .6))),
        ]),
      );

  Widget _shopTile(Map<String, dynamic> s) => Container(
        width: 120,
        margin: const EdgeInsets.only(right: 8),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(color: const Color(0xFF14231B), borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.white12)),
        child: Column(children: [
          Expanded(child: Opacity(opacity: .55, child: CustomPaint(size: Size.infinite, painter: _AnimalPainter('${s['id']}', 0, 0)))),
          Text('${s['name']} AL', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900)),
          Text('${_dur(_i(s['every']))}de +${_money(_i(s['reward']))}', style: TextStyle(fontSize: 9, color: Colors.white.withValues(alpha: .55))),
          const SizedBox(height: 4),
          SizedBox(height: 26, child: FilledButton(onPressed: _busy ? null : () => unawaited(_buy('buy_animal', kind: '${s['id']}')), child: Text('${_money(_i(s['price']))} altın', style: const TextStyle(fontSize: 10)))),
        ]),
      );

  // ───────────────────────── ortak parçalar ─────────────────────────
  Widget _card({required Widget child, Color? glow, EdgeInsets padding = const EdgeInsets.all(12)}) => AnimatedFrame(
        radius: 18,
        width: glow == null ? 1.4 : 2,
        colors: glow == null
            ? const [Color(0xFF6FBF8E), Color(0xFF2E6B48), Color(0xFF173826)]
            : [Color.lerp(glow, Colors.white, .5)!, glow, Color.lerp(glow, Colors.black, .5)!],
        period: Duration(milliseconds: glow == null ? 6000 : 3600),
        background: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF1D3328), Color(0xFF111E17)]),
        padding: padding,
        child: child,
      );

  Widget _pill(String t, Color c) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(color: c.withValues(alpha: .14), borderRadius: BorderRadius.circular(10), border: Border.all(color: c.withValues(alpha: .5))),
        child: Text(t, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: c)),
      );

  Widget _bar(String label, double v, Color c) => Row(children: [
        SizedBox(width: 56, child: Text(label, style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w900, color: Colors.white60))),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: v.clamp(0.0, 1.0)),
              duration: const Duration(milliseconds: 600),
              curve: Curves.easeOutCubic,
              builder: (_, x, __) => LinearProgressIndicator(value: x, minHeight: 9, backgroundColor: Colors.white10, valueColor: AlwaysStoppedAnimation(x < .25 ? OkeyXColors.danger : c)),
            ),
          ),
        ),
        const SizedBox(width: 6),
        SizedBox(width: 30, child: Text('${(v * 100).round()}', textAlign: TextAlign.right, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w900))),
      ]);

  Widget _infoStrip(IconData icon, String text, String trailing) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(color: Colors.white.withValues(alpha: .04), borderRadius: BorderRadius.circular(12)),
        child: Row(children: [
          Icon(icon, size: 18, color: OkeyXColors.mint),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 11, color: Colors.white70))),
          const SizedBox(width: 8),
          Text(trailing, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: OkeyXColors.gold)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0C1712),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0F1D16),
        title: const Text('EĞLENCE KÖYÜ', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1)),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Center(child: Text('${_money(_i(_farm['coins']))} altın • ${_money(_i(_farm['salon_chips']))} jeton', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: OkeyXColors.gold))),
          ),
        ],
        bottom: TabBar(controller: _tabs, indicatorColor: OkeyXColors.gold, tabs: const [Tab(text: 'EVCİL DOST'), Tab(text: 'ÇİFTLİK')]),
      ),
      body: Stack(children: [
        TabBarView(controller: _tabs, children: [_petsTab(), _farmTab()]),
        for (final b in _bursts)
          Positioned.fill(
            child: IgnorePointer(
              child: _BurstFx(key: b.key, kind: b.kind, amount: b.amount, onDone: () => setState(() => _bursts.remove(b))),
            ),
          ),
      ]),
    );
  }
}

class _Burst {
  _Burst(this.kind, this.amount, this.key);
  final String kind;
  final int amount;
  final Key key;
}

/// Ödül patlaması: altın/jeton yağmuru + büyük "+X" yazısı.
class _BurstFx extends StatefulWidget {
  const _BurstFx({super.key, required this.kind, required this.amount, required this.onDone});
  final String kind;
  final int amount;
  final VoidCallback onDone;
  @override
  State<_BurstFx> createState() => _BurstFxState();
}

class _BurstFxState extends State<_BurstFx> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500))
    ..forward().whenComplete(() {
      if (mounted) widget.onDone();
    });

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: CustomPaint(painter: _BurstPainter(_c, widget.kind, widget.amount)),
      );
}

class _BurstPainter extends CustomPainter {
  _BurstPainter(this.anim, this.kind, this.amount) : super(repaint: anim);
  final Animation<double> anim;
  final String kind;
  final int amount;

  @override
  void paint(Canvas canvas, Size s) {
    final t = anim.value;
    final c = Offset(s.width / 2, s.height * .45);
    final rnd = math.Random(7);
    final gold = kind == 'coin';
    for (var i = 0; i < 26; i++) {
      final a = rnd.nextDouble() * math.pi * 2;
      final sp = 120 + rnd.nextDouble() * 200;
      final p = Curves.easeOutCubic.transform(t);
      final pos = c + Offset(math.cos(a) * sp * p, math.sin(a) * sp * p * .7 + 260 * t * t);
      final r = 7 + rnd.nextDouble() * 6;
      final alpha = (1 - t).clamp(0.0, 1.0);
      canvas.drawCircle(pos, r, Paint()..color = (gold ? const Color(0xFFFFC93C) : const Color(0xFFB48CFF)).withValues(alpha: alpha));
      canvas.drawCircle(pos, r * .55, Paint()..color = (gold ? const Color(0xFFFFF1A8) : const Color(0xFFE8DCFF)).withValues(alpha: alpha));
    }
    final tp = TextPainter(
      text: TextSpan(text: '+${_money(amount)}', style: TextStyle(fontSize: 44, fontWeight: FontWeight.w900, color: (gold ? const Color(0xFFFFD86A) : const Color(0xFFD6C2FF)).withValues(alpha: (1 - t * t).clamp(0.0, 1.0)), shadows: const [Shadow(color: Colors.black54, blurRadius: 8)])),
      textDirection: TextDirection.ltr,
    )..layout();
    final scale = .6 + .5 * Curves.elasticOut.transform((t / .5).clamp(0.0, 1.0));
    canvas.save();
    canvas.translate(c.dx, c.dy - 40 * t);
    canvas.scale(scale);
    tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _BurstPainter old) => false;
}

/// Kedi/köpek: nefes alır, göz kırpar, kuyruk sallar; ruh haline göre yüz ifadesi.
/// Eylemde tepki: kalpler (sev), mama kabı (besle), top (oynat), köpük (yıka).
class _PetView extends StatefulWidget {
  const _PetView({required this.kind, required this.mood, required this.clock, required this.reaction, required this.reactionKey});
  final String kind;
  final String mood;
  final Animation<double> clock;
  final String reaction;
  final int reactionKey;
  @override
  State<_PetView> createState() => _PetViewState();
}

class _PetViewState extends State<_PetView> with SingleTickerProviderStateMixin {
  late final AnimationController _react = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600));

  @override
  void didUpdateWidget(covariant _PetView old) {
    super.didUpdateWidget(old);
    if (old.reactionKey != widget.reactionKey && widget.reaction.isNotEmpty) _react.forward(from: 0);
  }

  @override
  void dispose() {
    _react.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: CustomPaint(size: Size.infinite, painter: _PetPainter(widget.kind, widget.mood, widget.clock, _react, widget.reaction)),
      );
}

class _PetPainter extends CustomPainter {
  _PetPainter(this.kind, this.mood, this.clock, this.react, this.reaction) : super(repaint: Listenable.merge([clock, react]));
  final String kind;
  final String mood;
  final Animation<double> clock;
  final Animation<double> react;
  final String reaction;

  @override
  void paint(Canvas canvas, Size s) {
    final t = clock.value * 6; // saniye
    final rt = react.value;
    final u = math.min(s.width, s.height) / 200;
    final c = Offset(s.width / 2, s.height * .58);
    final cat = kind == 'cat';
    final body = cat ? const Color(0xFFF2A65A) : const Color(0xFFC98B52);
    final dark = cat ? const Color(0xFFC57A33) : const Color(0xFF8E5A2E);
    final light = cat ? const Color(0xFFFFE2BF) : const Color(0xFFF2D9B8);
    final happy = mood == 'happy' || (reaction.isNotEmpty && rt > 0 && rt < 1);
    final sad = mood == 'sad' || mood == 'hungry';
    final breathe = 1 + .025 * math.sin(t * 2.2);
    final hop = reaction == 'ball' && rt > 0 && rt < 1 ? -math.sin(rt * math.pi * 3).abs() * 22 * u : 0.0;

    // gölge
    canvas.drawOval(Rect.fromCenter(center: c + Offset(0, 62 * u), width: 150 * u * (1 + hop / (120 * u)), height: 18 * u), Paint()..color = Colors.black.withValues(alpha: .28));
    canvas.save();
    canvas.translate(0, hop);

    // kuyruk
    final wag = math.sin(t * (happy ? 9 : 2.5)) * (happy ? .5 : .2);
    canvas.save();
    canvas.translate(c.dx + 52 * u, c.dy + 20 * u);
    canvas.rotate(-.9 + wag);
    final tail = Path()
      ..moveTo(0, 0)
      ..quadraticBezierTo(18 * u, -30 * u, cat ? 6 * u : 14 * u, cat ? -62 * u : -44 * u);
    canvas.drawPath(tail, Paint()
      ..color = dark
      ..style = PaintingStyle.stroke
      ..strokeWidth = (cat ? 11 : 13) * u
      ..strokeCap = StrokeCap.round);
    canvas.restore();

    // gövde
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.scale(1, breathe);
    canvas.drawOval(Rect.fromCenter(center: Offset(0, 22 * u), width: 120 * u, height: 92 * u), Paint()..shader = RadialGradient(colors: [light, body, dark], stops: const [0, .55, 1]).createShader(Rect.fromCenter(center: Offset(-10 * u, 10 * u), width: 150 * u, height: 120 * u)));
    canvas.drawOval(Rect.fromCenter(center: Offset(0, 34 * u), width: 58 * u, height: 54 * u), Paint()..color = light.withValues(alpha: .9));
    // ayaklar
    for (final x in [-30.0, 30.0]) {
      canvas.drawOval(Rect.fromCenter(center: Offset(x * u, 62 * u), width: 30 * u, height: 16 * u), Paint()..color = light);
    }
    canvas.restore();

    // kafa
    final tilt = sad ? .08 : math.sin(t * 1.3) * .05;
    canvas.save();
    canvas.translate(c.dx, c.dy - 46 * u);
    canvas.rotate(tilt);
    if (cat) {
      for (final sx in [-1.0, 1.0]) {
        final ear = Path()..addPolygon([Offset(sx * 18 * u, -26 * u), Offset(sx * 44 * u, -56 * u), Offset(sx * 48 * u, -14 * u)], true);
        canvas.drawPath(ear, Paint()..color = body);
        final inner = Path()..addPolygon([Offset(sx * 26 * u, -28 * u), Offset(sx * 42 * u, -48 * u), Offset(sx * 43 * u, -20 * u)], true);
        canvas.drawPath(inner, Paint()..color = const Color(0xFFFFB3B3));
      }
    } else {
      final flop = math.sin(t * 3) * .08;
      for (final sx in [-1.0, 1.0]) {
        canvas.save();
        canvas.translate(sx * 40 * u, -18 * u);
        canvas.rotate(sx * (.35 + flop) + (sad ? sx * .25 : 0));
        canvas.drawOval(Rect.fromCenter(center: Offset(0, 22 * u), width: 26 * u, height: 54 * u), Paint()..color = dark);
        canvas.restore();
      }
    }
    canvas.drawCircle(Offset.zero, 46 * u, Paint()..shader = RadialGradient(colors: [light, body]).createShader(Rect.fromCircle(center: Offset(-12 * u, -14 * u), radius: 60 * u)));
    if (!cat) canvas.drawOval(Rect.fromCenter(center: Offset(0, 14 * u), width: 54 * u, height: 40 * u), Paint()..color = light);
    if (cat) {
      // çizgiler
      for (final dx in [-10.0, 0.0, 10.0]) {
        canvas.drawLine(Offset(dx * u, -44 * u), Offset(dx * u * 1.2, -32 * u), Paint()
          ..color = dark
          ..strokeWidth = 3 * u
          ..strokeCap = StrokeCap.round);
      }
    }
    // gözler (kırpma)
    final blink = (t % 3.7) < .14;
    for (final sx in [-1.0, 1.0]) {
      final e = Offset(sx * 17 * u, -4 * u);
      if (blink || (happy && reaction == 'love' && rt > 0 && rt < 1)) {
        canvas.drawArc(Rect.fromCenter(center: e, width: 16 * u, height: 12 * u), math.pi, math.pi, false, Paint()
          ..color = const Color(0xFF2A1A10)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3 * u
          ..strokeCap = StrokeCap.round);
      } else {
        canvas.drawOval(Rect.fromCenter(center: e, width: 15 * u, height: (sad ? 13 : 18) * u), Paint()..color = const Color(0xFF2A1A10));
        canvas.drawCircle(e + Offset(-3 * u, -4 * u), 3.2 * u, Paint()..color = Colors.white);
        if (sad) {
          canvas.drawLine(e + Offset(-sx * 9 * u, -14 * u), e + Offset(sx * 6 * u, -10 * u), Paint()
            ..color = dark
            ..strokeWidth = 3 * u
            ..strokeCap = StrokeCap.round);
        }
      }
    }
    // burun + ağız
    canvas.drawPath(Path()..addPolygon([Offset(-6 * u, 9 * u), Offset(6 * u, 9 * u), Offset(0, 16 * u)], true), Paint()..color = cat ? const Color(0xFFE5737A) : const Color(0xFF2A1A10));
    final mouth = Paint()
      ..color = const Color(0xFF2A1A10)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6 * u
      ..strokeCap = StrokeCap.round;
    if (sad) {
      canvas.drawArc(Rect.fromCenter(center: Offset(0, 28 * u), width: 20 * u, height: 12 * u), math.pi * 1.1, math.pi * .8, false, mouth);
    } else {
      canvas.drawArc(Rect.fromCenter(center: Offset(-6 * u, 17 * u), width: 12 * u, height: 12 * u), .1, math.pi * .8, false, mouth);
      canvas.drawArc(Rect.fromCenter(center: Offset(6 * u, 17 * u), width: 12 * u, height: 12 * u), math.pi * .1, math.pi * .8, false, mouth);
      if (happy && !cat) canvas.drawOval(Rect.fromCenter(center: Offset(4 * u, 28 * u), width: 11 * u, height: 14 * u), Paint()..color = const Color(0xFFFF7A95));
    }
    // yanaklar
    for (final sx in [-1.0, 1.0]) {
      canvas.drawCircle(Offset(sx * 30 * u, 12 * u), 7 * u, Paint()..color = const Color(0xFFFF8FA0).withValues(alpha: happy ? .5 : .25));
    }
    if (cat) {
      for (final sx in [-1.0, 1.0]) {
        for (final dy in [-2.0, 4.0]) {
          canvas.drawLine(Offset(sx * 24 * u, (12 + dy) * u), Offset(sx * 52 * u, (8 + dy * 1.6) * u), Paint()
            ..color = Colors.white.withValues(alpha: .7)
            ..strokeWidth = 1.4 * u);
        }
      }
    }
    canvas.restore();
    canvas.restore();

    // açlık/üzüntü göstergesi
    if (mood == 'hungry' && (reaction.isEmpty || rt >= 1)) {
      final bob = math.sin(t * 2) * 4 * u;
      _bubble(canvas, c + Offset(70 * u, -110 * u + bob), u, 'food');
    }

    // tepki
    if (rt > 0 && rt < 1) {
      switch (reaction) {
        case 'love':
          for (var i = 0; i < 6; i++) {
            final q = ((rt - i * .08) / .7).clamp(0.0, 1.0);
            if (q <= 0) continue;
            final pos = c + Offset((i - 2.5) * 22 * u + math.sin(q * 6 + i) * 8 * u, -90 * u - q * 90 * u);
            _heart(canvas, pos, (10 + i % 3 * 3) * u * (1 - q * .3), (1 - q).clamp(0.0, 1.0));
          }
        case 'food':
          final bowl = c + Offset(-80 * u, 54 * u);
          canvas.drawOval(Rect.fromCenter(center: bowl, width: 52 * u, height: 22 * u), Paint()..color = const Color(0xFFE5222E));
          canvas.drawOval(Rect.fromCenter(center: bowl + Offset(0, -6 * u), width: 44 * u, height: 12 * u), Paint()..color = const Color(0xFF8E5A2E));
          for (var i = 0; i < 4; i++) {
            final q = ((rt - i * .1) / .6).clamp(0.0, 1.0);
            canvas.drawCircle(bowl + Offset((i - 1.5) * 9 * u, -10 * u - q * 30 * u), 4 * u, Paint()..color = const Color(0xFFC98B52).withValues(alpha: 1 - q));
          }
        case 'ball':
          final q = rt;
          final bx = c.dx - 110 * u + q * 220 * u;
          final by = c.dy + 50 * u - (math.sin(q * math.pi * 3)).abs() * 60 * u;
          canvas.drawCircle(Offset(bx, by), 12 * u, Paint()..color = const Color(0xFF4FA3F7));
          canvas.drawArc(Rect.fromCircle(center: Offset(bx, by), radius: 12 * u), q * 12, math.pi, false, Paint()
            ..color = Colors.white
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3 * u);
        case 'bubbles':
          final rnd = math.Random(3);
          for (var i = 0; i < 12; i++) {
            final q = ((rt - rnd.nextDouble() * .3) / .7).clamp(0.0, 1.0);
            if (q <= 0) continue;
            final pos = c + Offset((rnd.nextDouble() - .5) * 140 * u, -20 * u - q * 120 * u);
            canvas.drawCircle(pos, (5 + rnd.nextDouble() * 8) * u, Paint()
              ..color = const Color(0xFFBFE8FF).withValues(alpha: (1 - q) * .9)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2 * u);
          }
      }
    }
  }

  void _heart(Canvas c, Offset at, double s, double a) {
    final p = Path()
      ..moveTo(at.dx, at.dy + s * .35)
      ..cubicTo(at.dx - s * .9, at.dy - s * .15, at.dx - s * .45, at.dy - s * .85, at.dx, at.dy - s * .38)
      ..cubicTo(at.dx + s * .45, at.dy - s * .85, at.dx + s * .9, at.dy - s * .15, at.dx, at.dy + s * .35)
      ..close();
    c.drawPath(p, Paint()..color = const Color(0xFFFF4D7A).withValues(alpha: a));
  }

  void _bubble(Canvas c, Offset at, double u, String what) {
    c.drawCircle(at, 22 * u, Paint()..color = Colors.white.withValues(alpha: .92));
    c.drawCircle(at + Offset(-20 * u, 24 * u), 5 * u, Paint()..color = Colors.white.withValues(alpha: .92));
    c.drawOval(Rect.fromCenter(center: at + Offset(0, 4 * u), width: 26 * u, height: 10 * u), Paint()..color = const Color(0xFFE5222E));
    c.drawCircle(at + Offset(0, -4 * u), 5 * u, Paint()..color = const Color(0xFFC98B52));
  }

  @override
  bool shouldRepaint(covariant _PetPainter old) => old.kind != kind || old.mood != mood || old.reaction != reaction;
}

class _SoilPainter extends CustomPainter {
  _SoilPainter({required this.watered});
  final bool watered;
  @override
  void paint(Canvas canvas, Size s) {
    final p = Paint()
      ..color = Colors.black.withValues(alpha: .18)
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    for (var i = 1; i < 4; i++) {
      final y = s.height * (.25 + i * .14);
      canvas.drawLine(Offset(s.width * .12, y), Offset(s.width * .88, y), p);
    }
    if (watered) {
      canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero & s, const Radius.circular(14)), Paint()..color = const Color(0xFF2E6FA8).withValues(alpha: .18));
    }
  }

  @override
  bool shouldRepaint(covariant _SoilPainter old) => old.watered != watered;
}

/// Ekin: büyüme evresine göre filiz → fide → olgun ürün; olgunken parlar ve hafifçe sallanır.
class _CropPainter extends CustomPainter {
  _CropPainter(this.crop, this.progress, this.t);
  final String crop;
  final double progress;
  final double t;

  @override
  void paint(Canvas canvas, Size s) {
    final base = Offset(s.width / 2, s.height * .72);
    final u = s.shortestSide / 100;
    final sway = math.sin(t * math.pi * 2 * 2 + base.dx) * (progress >= 1 ? .08 : .04);
    final leaf = Paint()..color = const Color(0xFF5FBF4A);
    final stem = Paint()
      ..color = const Color(0xFF3E8E35)
      ..strokeWidth = 4 * u
      ..strokeCap = StrokeCap.round;
    if (progress < .2) {
      canvas.drawOval(Rect.fromCenter(center: base, width: 14 * u, height: 8 * u), Paint()..color = const Color(0xFF3A2414));
      canvas.drawOval(Rect.fromCenter(center: base + Offset(0, -4 * u), width: 6 * u, height: 10 * u), leaf);
      return;
    }
    final h = (18 + 42 * progress.clamp(0.0, 1.0)) * u;
    canvas.save();
    canvas.translate(base.dx, base.dy);
    canvas.rotate(sway);
    canvas.drawLine(Offset.zero, Offset(0, -h), stem);
    for (final sx in [-1.0, 1.0]) {
      canvas.save();
      canvas.translate(0, -h * .45);
      canvas.rotate(sx * .9);
      canvas.drawOval(Rect.fromCenter(center: Offset(0, -9 * u), width: 9 * u, height: 20 * u), leaf);
      canvas.restore();
    }
    if (progress >= .6) {
      final ripe = progress >= 1;
      final k = ripe ? 1.0 : (progress - .6) / .4 * .7 + .3;
      final top = Offset(0, -h);
      switch (crop) {
        case 'wheat':
          for (var i = 0; i < 5; i++) {
            canvas.drawOval(Rect.fromCenter(center: top + Offset((i.isEven ? -1 : 1) * 4 * u, i * 5 * u), width: 8 * u * k, height: 11 * u * k), Paint()..color = ripe ? const Color(0xFFE8C14A) : const Color(0xFFB9C95A));
          }
        case 'tomato':
          for (final o in [Offset(-9 * u, 6 * u), Offset(8 * u, 10 * u), Offset(0, -2 * u)]) {
            canvas.drawCircle(top + o, 8 * u * k, Paint()..color = ripe ? const Color(0xFFE53935) : const Color(0xFF9CCC65));
          }
        case 'corn':
          canvas.drawOval(Rect.fromCenter(center: top + Offset(6 * u, 12 * u), width: 13 * u * k, height: 30 * u * k), Paint()..color = ripe ? const Color(0xFFFFD54F) : const Color(0xFFDCE775));
          canvas.drawOval(Rect.fromCenter(center: top + Offset(9 * u, 14 * u), width: 9 * u * k, height: 32 * u * k), leaf);
        case 'strawberry':
          for (final o in [Offset(-8 * u, 8 * u), Offset(9 * u, 6 * u)]) {
            final p = Path()
              ..moveTo(top.dx + o.dx - 7 * u * k, top.dy + o.dy)
              ..quadraticBezierTo(top.dx + o.dx, top.dy + o.dy + 16 * u * k, top.dx + o.dx + 7 * u * k, top.dy + o.dy)
              ..close();
            canvas.drawPath(p, Paint()..color = ripe ? const Color(0xFFE5223F) : const Color(0xFFF8BBD0));
          }
        default: // sunflower
          for (var i = 0; i < 10; i++) {
            final a = i / 10 * math.pi * 2;
            canvas.drawOval(Rect.fromCenter(center: top + Offset(math.cos(a) * 11 * u * k, math.sin(a) * 11 * u * k), width: 9 * u * k, height: 9 * u * k), Paint()..color = const Color(0xFFFFC93C));
          }
          canvas.drawCircle(top, 8 * u * k, Paint()..color = const Color(0xFF6B4423));
      }
      if (ripe) {
        final tw = (math.sin(t * math.pi * 4) + 1) / 2;
        canvas.drawPath(_star(top + Offset(14 * u, -10 * u), 5 * u * (.6 + .4 * tw)), Paint()..color = Colors.white.withValues(alpha: .6 + .4 * tw));
      }
    }
    canvas.restore();
  }

  Path _star(Offset at, double r) {
    final p = Path();
    for (var i = 0; i < 8; i++) {
      final a = -math.pi / 2 + i * math.pi / 4;
      final rr = i.isEven ? r : r * .35;
      final q = at + Offset(math.cos(a) * rr, math.sin(a) * rr);
      i == 0 ? p.moveTo(q.dx, q.dy) : p.lineTo(q.dx, q.dy);
    }
    return p..close();
  }

  @override
  bool shouldRepaint(covariant _CropPainter old) => old.progress != progress || old.t != t || old.crop != crop;
}

class _AnimalPainter extends CustomPainter {
  _AnimalPainter(this.kind, this.t, this.stored);
  final String kind;
  final double t;
  final int stored;

  @override
  void paint(Canvas canvas, Size s) {
    final u = s.shortestSide / 100;
    final c = Offset(s.width / 2, s.height * .55);
    final peck = kind == 'chicken' ? (math.sin(t * math.pi * 2 * 3) > .7 ? 6 * u : 0.0) : 0.0;
    if (kind == 'chicken') {
      canvas.drawOval(Rect.fromCenter(center: c, width: 54 * u, height: 42 * u), Paint()..color = Colors.white);
      canvas.drawCircle(c + Offset(-22 * u, -16 * u + peck), 14 * u, Paint()..color = Colors.white);
      canvas.drawCircle(c + Offset(-24 * u, -30 * u + peck), 6 * u, Paint()..color = const Color(0xFFE5222E));
      canvas.drawPath(Path()..addPolygon([c + Offset(-36 * u, -16 * u + peck), c + Offset(-46 * u, -12 * u + peck), c + Offset(-36 * u, -10 * u + peck)], true), Paint()..color = const Color(0xFFF08C00));
      canvas.drawCircle(c + Offset(-26 * u, -19 * u + peck), 2.4 * u, Paint()..color = Colors.black);
      for (var i = 0; i < stored; i++) {
        canvas.drawOval(Rect.fromCenter(center: c + Offset((14 + i * 12) * u, 24 * u), width: 10 * u, height: 13 * u), Paint()..color = const Color(0xFFFFF3DC));
      }
    } else {
      final chew = math.sin(t * math.pi * 2 * 2) * 2 * u;
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: c, width: 70 * u, height: 40 * u), Radius.circular(16 * u)), Paint()..color = Colors.white);
      canvas.drawCircle(c + Offset(-8 * u, -4 * u), 9 * u, Paint()..color = const Color(0xFF2A2A2A));
      canvas.drawCircle(c + Offset(18 * u, 8 * u), 7 * u, Paint()..color = const Color(0xFF2A2A2A));
      canvas.drawOval(Rect.fromCenter(center: c + Offset(-40 * u, -8 * u), width: 30 * u, height: 26 * u), Paint()..color = Colors.white);
      canvas.drawOval(Rect.fromCenter(center: c + Offset(-46 * u, -2 * u + chew), width: 18 * u, height: 12 * u), Paint()..color = const Color(0xFFFFB3C1));
      canvas.drawCircle(c + Offset(-38 * u, -14 * u), 2.4 * u, Paint()..color = Colors.black);
      for (final x in [-24.0, 24.0]) {
        canvas.drawRect(Rect.fromLTWH(c.dx + x * u - 4 * u, c.dy + 16 * u, 8 * u, 14 * u), Paint()..color = Colors.white);
      }
      for (var i = 0; i < stored; i++) {
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(c.dx + (22 + i * 12) * u, c.dy - 34 * u, 9 * u, 15 * u), Radius.circular(2 * u)), Paint()..color = const Color(0xFFEAF4FF));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _AnimalPainter old) => old.t != t || old.stored != stored || old.kind != kind;
}
