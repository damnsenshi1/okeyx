import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/app_theme.dart';
import '../../design/okx_assets.dart';
import '../../widgets/chat_feed.dart';
import '../../widgets/gift_art.dart';
import '../../widgets/night_ui.dart';
import '../../widgets/okx_ds.dart';
import '../../widgets/okx_kit.dart';
import '../lobby/lobby_api.dart';
import 'dm_screen.dart';
import '../../widgets/vip_plate.dart';

/// Profil kartına eklenebilen bağlama özel düğme (ör. masada "Hediye At", "Masadan At").
class ProfileAction {
  const ProfileAction(this.label, this.icon, this.onTap, {this.danger = false, this.primary = false});
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final bool danger;
  final bool primary;
}

/// Profilden doğrudan atılabilen hediye (masada).
class ProfileGift {
  const ProfileGift(this.id, this.name, this.category, this.icon);
  final String id;
  final String name;
  final String category;
  final Widget icon;
}

/// Her yerden aynı oyuncu profili: masa, arkadaşlar, sohbet, sıralama, oda kartı.
/// [seed] elde olan bilgilerle kart hemen açılır; sunucudan güncel profil gelince tazelenir.
Future<void> showPlayerProfileSheet(
  BuildContext context, {
  required LobbyApiClient api,
  required String playerId,
  Map<String, dynamic> seed = const {},
  List<ProfileAction> actions = const [],
  bool social = true,
  List<ProfileGift> gifts = const [],
  void Function(String giftId)? onGift,
}) async {
  // Madde 8: masa dışında (lobi, sohbet, arkadaşlar, bekleme alanı) da profilden
  // hediye gönderilir; aynı sunucu sistemi (ücretsiz hediyeler, geçmişe yazılır).
  if (onGift == null && social && playerId.isNotEmpty && playerId != api.profile.userId) {
    try {
      final catalog = await api.giftCatalog().timeout(const Duration(seconds: 3));
      const treats = {'tea', 'coffee', 'simit', 'lokum', 'doner', 'ayran'};
      gifts = [
        for (final g in catalog)
          if (g['reaction'] != true && ((g['cost'] as num?) ?? 0) == 0)
            ProfileGift('${g['id']}', '${g['name'] ?? g['id']}', treats.contains(g['id']) ? 'İkram' : (g['persistent'] == true ? 'Özel' : 'Sevgi'), GiftArtIcon('${g['id']}', size: 38)),
      ];
      if (gifts.isNotEmpty) {
        final messenger = ScaffoldMessenger.maybeOf(context);
        onGift = (id) async {
          try {
            final out = await api.sendProfileGift(playerId, id);
            messenger?.showSnackBar(SnackBar(content: Text(out['ok'] == true ? 'Hediyen gönderildi.' : (out['code'] == 'gifts_off' ? 'Bu oyuncu hediyeleri kapatmış.' : 'Hediye gönderilemedi.'))));
          } catch (_) {
            messenger?.showSnackBar(const SnackBar(content: Text('Hediye gönderilemedi.')));
          }
        };
      }
    } catch (_) {}
  }
  if (!context.mounted) return;
  final giftsFinal = gifts;
  final onGiftFinal = onGift;
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Profil',
    barrierColor: const Color(0xB3060312),
    transitionDuration: const Duration(milliseconds: 260),
    transitionBuilder: (c, a, _, child) {
      final v = Curves.easeOutBack.transform(a.value.clamp(0.0, 1.0));
      return Opacity(opacity: a.value.clamp(0.0, 1.0), child: Transform.scale(scale: .9 + .1 * v, child: child));
    },
    pageBuilder: (ctx, _, __) => _PlayerProfileSheet(api: api, playerId: playerId, seed: seed, actions: actions, social: social, gifts: onGiftFinal == null ? const [] : giftsFinal, onGift: onGiftFinal),
  );
}

class _PlayerProfileSheet extends StatefulWidget {
  const _PlayerProfileSheet({required this.api, required this.playerId, required this.seed, required this.actions, required this.social, this.gifts = const [], this.onGift});
  final LobbyApiClient api;
  final String playerId;
  final Map<String, dynamic> seed;
  final List<ProfileAction> actions;
  final bool social;
  final List<ProfileGift> gifts;
  final void Function(String giftId)? onGift;
  @override
  State<_PlayerProfileSheet> createState() => _PlayerProfileSheetState();
}

class _PlayerProfileSheetState extends State<_PlayerProfileSheet> {
  late Map<String, dynamic> p = Map<String, dynamic>.from(widget.seed);
  bool _loading = true;
  // Masada hediye atılabiliyorsa profil doğrudan "Hediye At" sekmesiyle açılır.
  late int _tab = _canGift ? 3 : 0;
  String _giftCat = '';

  bool get _canGift => widget.gifts.isNotEmpty && widget.onGift != null && widget.playerId != widget.api.profile.userId;
  String _note = '';

  static int _i(dynamic v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;
  static Map<String, dynamic> _m(dynamic v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};

  bool get _me => widget.playerId == widget.api.profile.userId;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    if (widget.playerId.isEmpty) {
      setState(() => _loading = false);
      return;
    }
    try {
      final out = await widget.api.publicAccount(widget.playerId);
      if (!mounted) return;
      setState(() {
        p = {...p, ...out};
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Map<String, dynamic> get _stats {
    final s = _m(p['stats']);
    return s.isNotEmpty ? s : _m(p['public_stats']);
  }

  Future<void> _run(Future<Map<String, dynamic>> Function() call, String ok) async {
    try {
      final out = await call();
      if (!mounted) return;
      setState(() => _note = out['ok'] == false ? 'İşlem yapılamadı.' : ok);
    } catch (_) {
      if (mounted) setState(() => _note = 'Bağlantı sorunu, tekrar dene.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final w = math.min(680.0, size.width - 32);
    final h = math.min(420.0, size.height - 24);
    final name = '${p['name'] ?? 'Oyuncu'}';
    final level = _i(p['level']);
    final vip = _i(p['vip_level']);
    final frame = '${p['profile_frame'] ?? _m(p['loadout'])['frame'] ?? ''}';
    final online = p['online'] == true || (p['connected'] == true && p['bot'] != true);
    final st = _stats;
    final games = _i(st['games']), wins = _i(st['wins']);
    final losses = _i(st['losses']) > 0 ? _i(st['losses']) : math.max(0, games - wins);
    final rate = games > 0 ? (wins * 100 / games).round() : 0;
    final league = _m(p['league']);
    final city = '${league['city'] ?? _m(p['public_stats'])['city'] ?? ''}';
    final tierName = '${league['tier'] ?? _m(p['public_stats'])['tier'] ?? 'Bronz'}';
    final targetId = widget.playerId;
    return Center(
      child: Material(
        color: Colors.transparent,
        child: SizedBox(
          width: w,
          height: h,
          child: Container(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFA0E2347), Color(0xFA06142B)]),
              border: Border.all(color: const Color(0x80E7BE70), width: 1.4),
              boxShadow: const [BoxShadow(color: Color(0x99000000), blurRadius: 30, offset: Offset(0, 12))],
            ),
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              // Sol: kimlik
              SizedBox(
                width: math.min(210.0, w * .34),
                child: Column(children: [
                  Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
                    Container(
                      width: 118,
                      height: 118,
                      decoration: BoxDecoration(shape: BoxShape.circle, gradient: RadialGradient(colors: [OkeyXColors.gold.withValues(alpha: .28), Colors.transparent])),
                    ),
                    OkxFramedAvatar(name: name, imageUrl: p['avatar_url'] as String?, frameId: frame, avatarId: '${_m(p['loadout'])['avatar'] ?? ''}', size: 92, online: online),
                    Positioned(bottom: -4, right: 6, child: OkxRankBadge(tier: OkxRankBadge.tierForLevel(level), size: 38)),
                  ]),
                  const SizedBox(height: 10),
                  chatName(name, '${p['name_color'] ?? ''}'.isEmpty ? null : '${p['name_color']}', size: 19, fallback: OkeyXColors.cream),
                  const SizedBox(height: 4),
                  Wrap(alignment: WrapAlignment.center, spacing: 5, runSpacing: 4, children: [
                    _pill('LV $level', gold: true),
                    if (vip > 0) VipPlate(level: vip, height: 22),
                    if (p['elite'] == true) const VipPlate.pass(height: 22),
                    if (p['bot'] == true && targetId.isEmpty) _pill('BOT'),
                  ]),
                  const SizedBox(height: 6),
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.circle, size: 8, color: online ? OkeyXColors.neon : Colors.white24),
                    const SizedBox(width: 5),
                    Text(online ? 'Çevrimiçi' : 'Çevrimdışı', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: online ? OkeyXColors.neon : Colors.white38)),
                    if (city.isNotEmpty && city != '—') Text(' • $city', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white54)),
                  ]),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                    decoration: BoxDecoration(color: Colors.black.withValues(alpha: .3), borderRadius: BorderRadius.circular(99), border: Border.all(color: OkeyXColors.gold.withValues(alpha: .4))),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Image.asset(OkxAssets.coinsPile, width: 22, height: 22, errorBuilder: (_, __, ___) => const Icon(Icons.paid_rounded, color: OkeyXColors.gold, size: 18)),
                      const SizedBox(width: 6),
                      Text(okxFormat(_i(p['chips'])), style: const TextStyle(fontFamily: OkeyXFonts.number, fontSize: 15, color: Color(0xFFFFE3A0))),
                    ]),
                  ),
                ]),
              ),
              const SizedBox(width: 14),
              // Sağ: sekmeler + içerik + düğmeler
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(color: Colors.black.withValues(alpha: .28), borderRadius: BorderRadius.circular(99)),
                        child: Row(children: [
                          if (_canGift) _tabBtn(3, 'Hediye At'),
                          _tabBtn(0, 'İstatistik'),
                          _tabBtn(1, 'Hediyeler'),
                          _tabBtn(2, 'Başarımlar'),
                        ]),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OkxCloseButton(size: 32, onTap: () => Navigator.of(context).pop()),
                  ]),
                  const SizedBox(height: 10),
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 200),
                      child: KeyedSubtree(
                        key: ValueKey(_tab),
                        child: switch (_tab) {
                          1 => _giftsTab(),
                          3 => _sendGiftTab(),
                          2 => _achievementsTab(),
                          _ => _statsTab(games, wins, losses, rate, _i(st['best_streak']), _i(st['current_streak']), tierName),
                        },
                      ),
                    ),
                  ),
                  if (_note.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(_note, textAlign: TextAlign.center, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: OkeyXColors.neon))),
                  if (_loading) const LinearProgressIndicator(minHeight: 2),
                  const SizedBox(height: 6),
                  if (!_me && targetId.isNotEmpty) _actions(targetId, name),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _sendGiftTab() {
    final cats = <String>[];
    for (final g in widget.gifts) {
      if (!cats.contains(g.category)) cats.add(g.category);
    }
    final cat = cats.contains(_giftCat) ? _giftCat : (cats.isEmpty ? '' : cats.first);
    final list = widget.gifts.where((g) => g.category == cat).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SizedBox(
        height: 28,
        child: ListView(scrollDirection: Axis.horizontal, children: [
          for (final c in cats)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: GestureDetector(
                onTap: () => setState(() => _giftCat = c),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(99),
                    color: c == cat ? OkeyXColors.gold.withValues(alpha: .22) : Colors.white.withValues(alpha: .06),
                    border: Border.all(color: c == cat ? OkeyXColors.gold : Colors.white24),
                  ),
                  child: Text(c, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: c == cat ? OkeyXColors.gold : Colors.white70)),
                ),
              ),
            ),
        ]),
      ),
      const SizedBox(height: 8),
      Expanded(
        child: GridView.builder(
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 74, mainAxisSpacing: 6, crossAxisSpacing: 6, childAspectRatio: .86),
          itemCount: list.length,
          itemBuilder: (_, i) {
            final g = list[i];
            return GestureDetector(
              onTap: () {
                Navigator.of(context).pop();
                widget.onGift!(g.id);
              },
              child: Container(
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), color: Colors.black.withValues(alpha: .26), border: Border.all(color: Colors.white12)),
                padding: const EdgeInsets.all(4),
                child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Expanded(child: Center(child: g.icon)),
                  Text(g.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: Colors.white70)),
                ]),
              ),
            );
          },
        ),
      ),
      const Padding(
        padding: EdgeInsets.only(top: 4),
        child: Text('Ücretsiz • dokun, gitsin', textAlign: TextAlign.center, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: OkeyXColors.muted)),
      ),
    ]);
  }

  Widget _actions(String targetId, String name) {
    final buttons = <Widget>[
      for (final a in widget.actions)
        _actBtn(a.label, a.icon, () {
          Navigator.of(context).pop();
          a.onTap();
        }, primary: a.primary, danger: a.danger),
      if (widget.social) ...[
        if ('${p['relationship'] ?? 'none'}' == 'friend')
          _actBtn('Arkadaşsın', Icons.check_rounded, () {}, primary: true)
        else if ('${p['relationship'] ?? ''}' == 'sent')
          _actBtn('İstek gönderildi', Icons.schedule_rounded, () {})
        else if ('${p['relationship'] ?? ''}' == 'incoming') ...[
          _actBtn('İsteği kabul et', Icons.person_add_alt_1_rounded, () => _run(() => widget.api.friendAccept(targetId), 'Arkadaşlık kabul edildi.'), primary: true),
          _actBtn('Reddet', Icons.close_rounded, () => _run(() => widget.api.friendDecline(targetId), 'İstek reddedildi.'), danger: true),
        ] else
          _actBtn('Arkadaş Ekle', Icons.person_add_alt_1_rounded, () => _run(() => widget.api.friendRequest(targetId), 'Arkadaşlık isteği gönderildi.')),
        _actBtn('Mesaj', Icons.chat_rounded, () {
          Navigator.of(context).pop();
          Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => DmThreadScreen(api: widget.api, otherId: targetId, otherName: name, otherAvatar: p['avatar_url'] as String?)));
        }),
        _actBtn('Engelle', Icons.block_rounded, () async {
          final ok = await okxConfirm(context, title: 'Engellensin mi?', message: '$name sana mesaj, hediye ve davet gönderemez; masana oturamaz.', confirm: 'ENGELLE');
          if (ok == true) await _run(() => widget.api.setBlock(targetId, true), '$name engellendi.');
        }, danger: true),
        _actBtn('Şikâyet', Icons.flag_rounded, () => _run(() => widget.api.report(targetId, 'profile_report'), 'Şikâyetin ekibe iletildi.'), danger: true),
      ],
    ];
    return Wrap(spacing: 6, runSpacing: 6, alignment: WrapAlignment.end, children: buttons);
  }

  Widget _actBtn(String label, IconData icon, VoidCallback onTap, {bool primary = false, bool danger = false}) => GestureDetector(
        onTap: onTap,
        child: Container(
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(99),
            gradient: primary ? const LinearGradient(colors: [Color(0xFFFFE08A), Color(0xFFE9A93A)]) : null,
            color: primary ? null : (danger ? const Color(0x33FF4D6A) : Colors.white.withValues(alpha: .08)),
            border: Border.all(color: primary ? const Color(0xFFFFF1C2) : (danger ? const Color(0x88FF4D6A) : Colors.white24)),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 15, color: primary ? const Color(0xFF2A1A05) : (danger ? const Color(0xFFFF8FA2) : OkeyXColors.cream)),
            const SizedBox(width: 5),
            Text(label, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w900, color: primary ? const Color(0xFF2A1A05) : (danger ? const Color(0xFFFF8FA2) : OkeyXColors.cream))),
          ]),
        ),
      );

  Widget _pill(String text, {bool gold = false, Color? color}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          gradient: gold ? const LinearGradient(colors: [Color(0xFFFFE08A), Color(0xFFE9A93A)]) : null,
          color: gold ? null : (color ?? Colors.white).withValues(alpha: .14),
          borderRadius: BorderRadius.circular(99),
        ),
        child: Text(text, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: gold ? const Color(0xFF2A1A05) : (color ?? Colors.white70))),
      );

  Widget _tabBtn(int i, String label) => Expanded(
        child: GestureDetector(
          onTap: () => setState(() => _tab = i),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            height: 30,
            alignment: Alignment.center,
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), gradient: _tab == i ? const LinearGradient(colors: [Color(0xFFFBE2A6), Color(0xFFDBA751)]) : null),
            child: Text(label, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w900, color: _tab == i ? Night.ink : const Color(0xFFC3CFE2))),
          ),
        ),
      );

  Widget _statCard(IconData icon, Color color, String value, String label) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        decoration: BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Night.card, Night.field]),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0x1FE7BE70)),
        ),
        child: Row(children: [
          Container(width: 30, height: 30, decoration: BoxDecoration(shape: BoxShape.circle, color: color.withValues(alpha: .22)), child: Icon(icon, size: 17, color: color)),
          const SizedBox(width: 8),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
              FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(value, style: const TextStyle(fontFamily: OkeyXFonts.classicSerif, fontWeight: FontWeight.w700, fontSize: 18, height: 1.2, color: Night.goldText))),
              Text(label, maxLines: 1, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Night.muted)),
            ]),
          ),
        ]),
      );

  Widget _statsTab(int games, int wins, int losses, int rate, int best, int cur, String tier) {
    final byMode = _m(p['stats_by_mode']);
    Widget modeBar(String label, Map<String, dynamic> m, Color c) {
      final g = _i(m['games']), w = _i(m['wins']);
      final r = g > 0 ? w / g : 0.0;
      return Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Row(children: [
          SizedBox(width: 62, child: Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: c))),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: Stack(children: [
                Container(height: 10, color: Colors.white10),
                FractionallySizedBox(widthFactor: r.clamp(0.0, 1.0), child: Container(height: 10, decoration: BoxDecoration(gradient: LinearGradient(colors: [c, c.withValues(alpha: .6)])))),
              ]),
            ),
          ),
          const SizedBox(width: 8),
          Text('$w/$g', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Colors.white70)),
        ]),
      );
    }
    final okey = _m(byMode['okey101']), duz = _m(byMode['duz']);
    return ListView(padding: EdgeInsets.zero, children: [
      GridView(
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, mainAxisExtent: 58, mainAxisSpacing: 7, crossAxisSpacing: 7),
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        children: [
          _statCard(Icons.sports_esports_rounded, const Color(0xFF6FC3FF), okxFormat(games), 'Maç'),
          _statCard(Icons.emoji_events_rounded, OkeyXColors.gold, okxFormat(wins), 'Galibiyet'),
          _statCard(Icons.insights_rounded, OkeyXColors.neon, '%$rate', 'Kazanma'),
          _statCard(Icons.trending_down_rounded, const Color(0xFFFF7A8A), okxFormat(losses), 'Mağlubiyet'),
          _statCard(Icons.local_fire_department_rounded, const Color(0xFFFF9A2E), okxFormat(best), 'En uzun seri'),
          _statCard(Icons.workspace_premium_rounded, const Color(0xFFB48CFF), tier, 'Lig'),
        ],
      ),
      if (okey.isNotEmpty || duz.isNotEmpty) ...[
        const SizedBox(height: 6),
        if (okey.isNotEmpty) modeBar('101 Okey', okey, const Color(0xFFFF5F7A)),
        if (duz.isNotEmpty) modeBar('Klasik', duz, const Color(0xFF3CCF8E)),
      ],
      if (cur > 1) Padding(padding: const EdgeInsets.only(top: 8), child: Text('🔥 Şu an $cur maçlık galibiyet serisinde!', textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: Color(0xFFFFB36B)))),
    ]);
  }

  Widget _giftsTab() {
    final gifts = (p['gifts_received'] is List) ? (p['gifts_received'] as List).map(_m).toList() : <Map<String, dynamic>>[];
    if (gifts.isEmpty) return const Center(child: Text('Henüz hediye koleksiyonu yok.', style: TextStyle(color: Colors.white38, fontSize: 12)));
    return GridView.count(
      crossAxisCount: 6,
      mainAxisSpacing: 8,
      crossAxisSpacing: 8,
      children: [
        for (final g in gifts)
          Container(
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: .06), borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.white12)),
            alignment: Alignment.center,
            child: Tooltip(message: '${g['name'] ?? ''}', child: GiftArtIcon('${g['gift_type'] ?? g['id'] ?? 'gift'}', size: 34)),
          ),
      ],
    );
  }

  Widget _achievementsTab() {
    final list = (p['achievements'] is List) ? (p['achievements'] as List) : const [];
    if (list.isEmpty) return const Center(child: Text('Başarımlar oynadıkça açılır.', style: TextStyle(color: Colors.white38, fontSize: 12)));
    return ListView(padding: EdgeInsets.zero, children: [
      for (final raw in list)
        Container(
          margin: const EdgeInsets.only(bottom: 6),
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(color: Colors.white.withValues(alpha: .05), borderRadius: BorderRadius.circular(12)),
          child: Row(children: [
            const OkxIconView(OkxIcon.achievement, size: 26),
            const SizedBox(width: 8),
            Expanded(child: Text(raw is Map ? '${raw['title'] ?? raw['name'] ?? raw['id'] ?? ''}' : '$raw', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800))),
          ]),
        ),
    ]);
  }
}
