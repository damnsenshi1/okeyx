import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/app_theme.dart';
import '../../design/okx_assets.dart';
import '../../widgets/night_ui.dart';
import '../../widgets/okx_kit.dart';
import 'pass_road.dart' show PassRewardArt, rewardKind;
import 'road3d.dart';

int _int(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;
Map<String, dynamic> _map(Object? v) => v is Map ? Map<String, dynamic>.from(v) : const {};
List<dynamic> _list(Object? v) => v is List ? v : const [];

/// "1 milyon", "7,2 milyon", "250.000" gibi okunaklı ödül yazısı.
String vipAmount(int n) {
  for (final (div, name) in const [(1000000000, 'milyar'), (1000000, 'milyon')]) {
    if (n >= div) {
      final part = '${n % div * 100 ~/ div}'.padLeft(2, '0').replaceFirst(RegExp(r'0+$'), '');
      return '${n ~/ div}${part.isEmpty ? '' : ',$part'} $name';
    }
  }
  return okxFormat(n);
}

/// Kuruşu VIP puanına çevirir. Yolda fiyat değil puan görünür (sahip kararı
/// 30.12.2026); oranı (i) penceresi açıkça yazar.
int vipPoints(int minor, Object? perTry) => ((minor / 100) * (perTry is num && perTry > 0 ? perTry : 10)).ceil();

const vipTierNames = ['Bronz', 'Gümüş', 'Altın', 'Platin', 'Elmas', 'Efsane'];
const _tierArt = ['bronze', 'silver', 'gold', 'platinum', 'diamond', 'legend'];
const _tierGlow = [Color(0xFFD98A55), Color(0xFF9DB9E8), Color(0xFFFFC94D), Color(0xFF5FE3E0), Color(0xFFB58CFF), Color(0xFFFF6A5C)];

int vipTierIndex(int level) => ((level - 1) ~/ 5).clamp(0, 5);

/// VIP arması: kademeye göre metal ve taş, taşın üstünde seviye numarası.
class VipCrest extends StatelessWidget {
  const VipCrest({super.key, required this.level, required this.height, this.dimmed = false});
  final int level;
  final double height;
  final bool dimmed;

  static const _aspect = 1020 / 1180;

  @override
  Widget build(BuildContext context) {
    final shown = math.max(1, level);
    Widget art = Image.asset(
      'assets/okx/vip/${_tierArt[vipTierIndex(shown)]}.webp',
      fit: BoxFit.fill,
      filterQuality: FilterQuality.medium,
      errorBuilder: (_, __, ___) => Image.asset(OkxAssets.vipBadge, fit: BoxFit.contain),
    );
    if (dimmed) {
      art = ColorFiltered(
        colorFilter: const ColorFilter.matrix([.26, .30, .06, 0, 0, .24, .32, .06, 0, 0, .22, .32, .10, 0, 0, 0, 0, 0, 1, 0]),
        child: art,
      );
    }
    final fontSize = height * ('$shown'.length > 1 ? .235 : .30);
    TextStyle style(Paint? paint) => TextStyle(fontFamily: OkeyXFonts.classicSerif, fontWeight: FontWeight.w800, fontSize: fontSize, height: 1, foreground: paint, shadows: paint == null ? const [Shadow(color: Color(0xE6000000), blurRadius: 5, offset: Offset(0, 2))] : null);
    return Semantics(
      label: 'VIP $shown arması',
      child: ExcludeSemantics(
        child: SizedBox(
          height: height,
          width: height * _aspect,
          child: Stack(fit: StackFit.expand, children: [
            art,
            Align(
              // Taşın merkezi görselin %55,5 yüksekliğinde.
              alignment: const Alignment(0, .13),
              child: MediaQuery.withNoTextScaling(
                child: Stack(alignment: Alignment.center, children: [
                  Text('$shown', style: style(null).copyWith(color: Colors.transparent)),
                  ShaderMask(
                    blendMode: BlendMode.srcIn,
                    shaderCallback: (r) => LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: dimmed ? const [Color(0xFFD5DAE3), Color(0xFF8C95A6)] : const [Color(0xFFFFF6D6), Color(0xFFF1C668)]).createShader(r),
                    child: Text('$shown', style: style(null).copyWith(shadows: const [], color: Colors.white)),
                  ),
                ]),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

/// VIP ekranı: salonda kürsü üstünde arma, sağda ayrıcalıklar ve hediyeler,
/// altta VIP 1'den en üst seviyeye kayan yol. Bütün sayılar sunucudan gelir.
class VipLounge extends StatefulWidget {
  const VipLounge({super.key, required this.vip, required this.topInset, required this.edge, required this.busy, required this.onGift, required this.onDaily, required this.onStore, required this.onPass, this.passActive = false});
  final Map<String, dynamic> vip;
  final double topInset;
  final double edge;
  final bool busy;
  final VoidCallback onGift;
  final VoidCallback onDaily;
  final VoidCallback onStore;
  final VoidCallback onPass;
  final bool passActive;

  @override
  State<VipLounge> createState() => _VipLoungeState();
}

class _VipLoungeState extends State<VipLounge> with SingleTickerProviderStateMixin, RoadPulse {
  static const _step = 112.0;
  int? _picked;
  ScrollController? _path;

  int get _level => _int(widget.vip['level']);
  List<Map<String, dynamic>> get _ladder => _list(widget.vip['ladder']).map(_map).toList();

  @override
  void didUpdateWidget(VipLounge old) {
    super.didUpdateWidget(old);
    if (_int(old.vip['level']) != _level) _picked = null;
  }

  @override
  void dispose() {
    _path?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final w = c.maxWidth, h = c.maxHeight;
        final ladder = _ladder;
        final selected = (_picked ?? math.max(1, _level)).clamp(1, ladder.length);
        final row = ladder[selected - 1];
        final pathH = (h * .26).clamp(84.0, 150.0);
        // Salon görseli 1920x819; kürsünün üst merkezi (555, 425), genişliği 470.
        final scale = math.max(w / 1920, h / 819);
        final centerX = w * .245;
        final left = (centerX - 555 * scale).clamp(w - 1920 * scale, 0.0);
        final top = h - 819 * scale;
        final standX = left + 555 * scale;
        final standTop = top + 446 * scale;
        final crestTop = widget.topInset - 4;
        final crestH = math.min(standTop - crestTop, w * .34);
        final standW = 430 * scale;
        final panelLeft = math.max(standX + 235 * scale + 12, w * .44);
        final glow = _tierGlow[vipTierIndex(selected)];
        return Stack(clipBehavior: Clip.hardEdge, children: [
          Positioned(
            left: left,
            top: top,
            width: 1920 * scale,
            height: 819 * scale,
            child: Image.asset('assets/okx/vip/salon.webp', fit: BoxFit.fill, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: widget.topInset + 20,
            child: const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xCC0A0603), Color(0x000A0603)]))),
          ),
          Positioned(
            left: standX - crestH * .75,
            top: standTop - crestH * 1.05,
            width: crestH * 1.5,
            height: crestH * 1.2,
            child: IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(gradient: RadialGradient(colors: [glow.withValues(alpha: .42), glow.withValues(alpha: 0)])))),
          ),
          Positioned(
            left: standX - crestH / 2,
            top: standTop - crestH,
            width: crestH,
            height: crestH,
            child: Center(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                child: Living3D(
                  key: ValueKey(selected),
                  pulse: pulse,
                  glow: glow,
                  quiet: selected > _level,
                  child: VipCrest(level: selected, height: crestH, dimmed: selected > _level),
                ),
              ),
            ),
          ),
          Positioned(
            left: standX - standW / 2,
            width: standW,
            top: standTop + 34 * scale,
            bottom: math.max(pathH + 7, h - (top + 640 * scale)),
            child: FittedBox(child: _standing(selected, row, ladder)),
          ),
          Positioned(
            left: panelLeft,
            right: widget.edge,
            top: widget.topInset,
            bottom: pathH + 8,
            child: Center(child: FittedBox(child: SizedBox(width: 404, child: _panel(selected, row)))),
          ),
          Positioned(left: 0, right: 0, bottom: 0, height: pathH, child: _pathBar(ladder, selected, w, pathH)),
        ]);
      });

  Widget _standing(int selected, Map<String, dynamic> row, List<Map<String, dynamic>> ladder) {
    final spent = _int(widget.vip['lifetime_spend_minor']);
    final top = _level >= ladder.length;
    final goal = selected > _level ? selected : math.min(_level + 1, ladder.length);
    final need = _int(ladder[goal - 1]['spend_minor']);
    final left = math.max(0, need - spent);
    final (text, progress) = _level == 0 && selected == 1
        ? ('İlk alışverişinle açılır', 0.0)
        : top && selected <= _level
            ? ('En üst seviyedesin', 1.0)
            : ('VIP $goal için ${okxFormat(vipPoints(left, widget.vip['points_per_try']))} puan kaldı', need == 0 ? 0.0 : (spent / need).clamp(0.0, 1.0));
    return SizedBox(
      width: 212,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text('VIP $selected', style: const TextStyle(fontFamily: OkeyXFonts.classicSerif, fontWeight: FontWeight.w800, fontSize: 24, height: 1.1, color: Night.goldText, shadows: [Shadow(color: Colors.black, blurRadius: 6)])),
        const SizedBox(height: 3),
        Text(text, maxLines: 1, style: const TextStyle(fontSize: 14, height: 1.2, fontWeight: FontWeight.w800, color: Night.text, shadows: [Shadow(color: Colors.black, blurRadius: 4)])),
        const SizedBox(height: 6),
        Container(
          height: 13,
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(color: const Color(0xE60B0704), borderRadius: BorderRadius.circular(8), border: Border.all(color: const Color(0x99E7BE70))),
          child: Align(
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: progress <= 0 ? 0.0 : progress.clamp(.04, 1.0),
              child: DecoratedBox(decoration: BoxDecoration(gradient: Night.goldFill, borderRadius: BorderRadius.circular(6)), child: const SizedBox.expand()),
            ),
          ),
        ),
      ]),
    );
  }

  void _explain() {
    final rate = widget.vip['points_per_try'];
    showDialog<void>(
      context: context,
      builder: (d) => Dialog(
        backgroundColor: Colors.transparent,
        child: Container(
          width: 420,
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
          decoration: BoxDecoration(
            gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF14382A), Color(0xFF07130E)]),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: const Color(0xFFE7BE70), width: 1.5),
          ),
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('VIP puanı', style: TextStyle(fontFamily: OkeyXFonts.classicSerif, fontWeight: FontWeight.w800, fontSize: 22, color: Night.goldText)),
              const SizedBox(height: 8),
              Text('Mağaza alışverişlerin VIP puanı kazandırır: 1 TL = ${okxFormat(vipPoints(100, rate))} puan. Puanın ve seviyen silinmez, yalnız para iadesinde o alışverişin puanı düşer.', style: const TextStyle(fontSize: 15, height: 1.4, fontWeight: FontWeight.w700, color: Night.text)),
              const SizedBox(height: 6),
              Text('Şu an ${okxFormat(_int(widget.vip['elite_points']))} puanın var. VIP oyunda avantaj vermez; hediye, süs ve kolaylık sağlar.', style: const TextStyle(fontSize: 15, height: 1.4, fontWeight: FontWeight.w700, color: Night.text)),
              const SizedBox(height: 12),
              Align(alignment: Alignment.centerRight, child: SizedBox(width: 120, child: NightButton(label: 'Tamam', style: NightButtonStyle.gold, height: 40, fontSize: 15, onTap: () => Navigator.of(d).pop()))),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _panel(int selected, Map<String, dynamic> row) {
    final reached = selected <= _level;
    final waiting = _list(widget.vip['gifts_waiting']).map(_int).toList();
    final claimed = _list(widget.vip['gifts_claimed']).map(_int).toSet();
    final current = reached && selected == _level;
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(child: Text(reached ? 'VIP $selected ayrıcalıkların' : 'VIP $selected ayrıcalıkları', style: const TextStyle(fontFamily: OkeyXFonts.classicSerif, fontWeight: FontWeight.w700, fontSize: 18, color: Night.goldText))),
        IconButton(
          tooltip: 'VIP puanı nasıl kazanılır?',
          visualDensity: VisualDensity.compact,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints.tightFor(width: 34, height: 30),
          onPressed: _explain,
          icon: const Icon(Icons.info_outline_rounded, size: 20, color: Night.goldText),
        ),
        const SizedBox(width: 4),
        _PassLink(active: widget.passActive, onTap: widget.onPass),
      ]),
      const SizedBox(height: 7),
      Row(children: [
        _perk(OkxAssets.coinsPile, '${okxFormat(_int(row['daily_coins']))} altın', 'Her gün', true),
        const SizedBox(width: 6),
        _perk('assets/okx/icons/play.webp', 'Reklamsız geçiş', 'Maç aralarında', true),
        const SizedBox(width: 6),
        _perk(OkxAssets.vipBadge, 'Rozet ve renk', 'Masada, profilde', true),
      ]),
      const SizedBox(height: 6),
      Row(children: [
        _perk('assets/okx/vip/${_tierArt[vipTierIndex(selected)]}.webp', '${vipTierNames[vipTierIndex(selected)]} arma', 'Bu kademede', true),
        if (row['item'] != null) ...[const SizedBox(width: 6), _itemPerk(row, open: reached)],
      ]),
      const SizedBox(height: 8),
      IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(flex: 6, child: _giftCard(selected, row, reached: reached, waiting: waiting, claimed: claimed)),
          const SizedBox(width: 7),
          Expanded(flex: 5, child: _dailyCard(row, reached: reached, current: current)),
        ]),
      ),
    ]);
  }

  static BoxDecoration _box({bool strong = false}) => BoxDecoration(
        color: strong ? const Color(0xF2123527) : const Color(0xE00B1F18),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: strong ? const Color(0xFFE7BE70) : const Color(0x59E7BE70), width: strong ? 1.5 : 1),
      );

  Widget _perk(String art, String title, String sub, bool open) => Expanded(
        child: Container(
          height: 46,
          padding: const EdgeInsets.symmetric(horizontal: 7),
          decoration: _box(),
          child: Row(children: [
            SizedBox(width: 27, height: 31, child: Image.asset(open ? art : 'assets/okx/icons/lock.webp', fit: BoxFit.contain, errorBuilder: (_, __, ___) => const Icon(Icons.star_rounded, color: Night.gold, size: 22))),
            const SizedBox(width: 6),
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text(title, style: TextStyle(fontSize: 12.5, height: 1.2, fontWeight: FontWeight.w900, color: open ? Night.text : const Color(0xFFC6CEC8))),
                  Text(sub, style: const TextStyle(fontSize: 11, height: 1.2, fontWeight: FontWeight.w700, color: Color(0xFFB4C2B8))),
                ]),
              ),
            ),
          ]),
        ),
      );

  /// Seçili seviyenin kendi eşyası; her seviyede başkadır.
  Widget _itemPerk(Map<String, dynamic> row, {required bool open}) => Expanded(
        flex: 2,
        child: Container(
          height: 46,
          padding: const EdgeInsets.symmetric(horizontal: 9),
          decoration: _box(strong: true),
          child: Row(children: [
            SizedBox(width: 48, height: 40, child: Center(child: PassRewardArt(reward: row, size: 38))),
            const SizedBox(width: 9),
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text('${row['item_name']}', style: const TextStyle(fontSize: 13.5, height: 1.2, fontWeight: FontWeight.w900, color: Night.goldText)),
                  Text('VIP ${_int(row['level'])} eşyası: ${rewardKind('${row['item_category']}')}', style: const TextStyle(fontSize: 11.5, height: 1.2, fontWeight: FontWeight.w700, color: Color(0xFFD2DDD5))),
                ]),
              ),
            ),
            if (!open) Image.asset('assets/okx/icons/lock.webp', width: 20, height: 22, fit: BoxFit.contain),
          ]),
        ),
      );

  Widget _giftCard(int selected, Map<String, dynamic> row, {required bool reached, required List<int> waiting, required Set<int> claimed}) {
    final open = reached && waiting.isNotEmpty;
    final many = open && waiting.length > 1;
    final rows = open ? _ladder.where((r) => waiting.contains(_int(r['level']))).toList() : [row];
    final coins = rows.fold(0, (s, r) => s + _int(r['coins'])), gems = rows.fold(0, (s, r) => s + _int(r['diamonds']));
    return Container(
      padding: const EdgeInsets.fromLTRB(9, 7, 9, 8),
      decoration: _box(strong: true),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Image.asset(open ? OkxAssets.chestOpen : OkxAssets.chest, width: 40, height: 36, fit: BoxFit.contain),
          const SizedBox(width: 6),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(many ? '${waiting.length} seviye hediyen' : open ? 'VIP ${waiting.first} hediyen' : 'VIP $selected hediyesi', style: const TextStyle(fontSize: 13.5, height: 1.2, fontWeight: FontWeight.w900, color: Night.goldText)),
                Text('${vipAmount(coins)} altın, ${okxFormat(gems)} elmas', style: const TextStyle(fontSize: 12.5, height: 1.25, fontWeight: FontWeight.w800, color: Night.text)),
              ]),
            ),
          ),
        ]),
        const Spacer(),
        const SizedBox(height: 6),
        SizedBox(
          width: double.infinity,
          child: _level == 0
              ? NightButton(label: 'Mağazaya git', style: NightButtonStyle.gold, height: 32, fontSize: 13.5, onTap: widget.onStore)
              : NightButton(
                  label: open ? (many ? 'Hepsini al' : 'Hediyeyi al') : claimed.contains(selected) ? 'Alındı' : 'VIP $selected olunca',
                  style: open ? NightButtonStyle.gold : NightButtonStyle.outline,
                  height: 32,
                  fontSize: 13.5,
                  onTap: open && !widget.busy ? widget.onGift : null,
                ),
        ),
      ]),
    );
  }

  Widget _dailyCard(Map<String, dynamic> row, {required bool reached, required bool current}) {
    final done = widget.vip['daily_claimed'] == true;
    // Günlük paket hep bulunulan seviyeden ödenir; başka seviyeye bakarken yalnız miktar görünür.
    return Container(
      padding: const EdgeInsets.fromLTRB(9, 7, 9, 8),
      decoration: _box(),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Image.asset(OkxAssets.giftArt, width: 32, height: 36, fit: BoxFit.contain),
          const SizedBox(width: 6),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Günlük paket', style: TextStyle(fontSize: 13.5, height: 1.2, fontWeight: FontWeight.w900, color: Night.goldText)),
                Text('${okxFormat(_int(row['daily_coins']))} altın${_int(row['daily_tickets']) > 0 ? ' + ${_int(row['daily_tickets'])} bilet' : ''}', style: const TextStyle(fontSize: 12.5, height: 1.25, fontWeight: FontWeight.w800, color: Night.text)),
              ]),
            ),
          ),
        ]),
        const Spacer(),
        const SizedBox(height: 6),
        SizedBox(
          width: double.infinity,
          child: NightButton(
            label: !current ? 'VIP $selectedLabel' : done ? 'Bugün alındı' : 'Bugünkünü al',
            style: current && !done ? NightButtonStyle.gold : NightButtonStyle.outline,
            height: 32,
            fontSize: 13.5,
            onTap: current && !done && !widget.busy ? widget.onDaily : null,
          ),
        ),
      ]),
    );
  }

  String get selectedLabel => '${_picked ?? math.max(1, _level)} paketi';

  Widget _pathBar(List<Map<String, dynamic>> ladder, int selected, double width, double height) {
    _path ??= ScrollController(initialScrollOffset: ((math.max(1, _level) - .5) * _step + 12 - width / 2).clamp(0.0, math.max(0.0, ladder.length * _step + 24 - width)));
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xB3120A05), Color(0xF20A0502)]),
        border: Border(top: BorderSide(color: Color(0x80E7BE70))),
      ),
      child: ListView.builder(
        controller: _path,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        itemExtent: _step,
        itemCount: ladder.length,
        itemBuilder: (_, i) {
          final level = i + 1;
          final reached = level <= _level, here = level == _level, on = level == selected;
          final artH = height - 32;
          Color line(bool open) => open ? const Color(0xFFE7BE70) : const Color(0x40FFFFFF);
          return Semantics(
            button: true,
            selected: on,
            label: 'VIP $level${here ? ', buradasın' : ''}',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() => _picked = level),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                SizedBox(
                  height: artH,
                  child: Stack(clipBehavior: Clip.none, alignment: Alignment.bottomCenter, children: [
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: artH * .16,
                      child: Row(children: [
                        Expanded(child: Container(height: 3, color: i == 0 ? Colors.transparent : line(reached))),
                        Expanded(child: Container(height: 3, color: level == ladder.length ? Colors.transparent : line(level < _level))),
                      ]),
                    ),
                    Depth3D(
                      scroll: _path!,
                      center: 12 + (i + .5) * _step,
                      child: Stack(clipBehavior: Clip.none, alignment: Alignment.bottomCenter, children: [
                        Image.asset(reached ? 'assets/okx/road/plinth_pass.webp' : 'assets/okx/road/plinth_off.webp', width: artH * 1.12, fit: BoxFit.fitWidth, filterQuality: FilterQuality.medium, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
                        Padding(
                          padding: EdgeInsets.only(bottom: artH * .30),
                          child: Bobbing(pulse: pulse, active: here || on, phase: i * .13, glow: here ? Night.gold : null, child: VipCrest(level: level, height: artH * .74, dimmed: !reached)),
                        ),
                      ]),
                    ),
                  ]),
                ),
                const SizedBox(height: 1),
                Text('VIP $level', maxLines: 1, style: TextStyle(fontSize: 12, height: 1.15, fontWeight: FontWeight.w900, color: on ? Night.goldText : reached ? Night.text : const Color(0xFFC2B8AC))),
                Text(here ? 'Buradasın' : level == 1 ? 'Başlangıç' : '${okxFormat(vipPoints(_int(ladder[i]['spend_minor']), widget.vip['points_per_try']))} puan', maxLines: 1, style: TextStyle(fontSize: 11, height: 1.15, fontWeight: FontWeight.w800, color: here ? const Color(0xFF7FE39A) : const Color(0xFFC2B8AC))),
              ]),
            ),
          );
        },
      ),
    );
  }
}

class _PassLink extends StatelessWidget {
  const _PassLink({required this.active, required this.onTap});
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        child: Material(
          color: const Color(0xE64A0D14),
          shape: const StadiumBorder(side: BorderSide(color: Color(0xFFE7BE70), width: 1.2)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 6, 6, 6),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(active ? 'Pass açık' : 'Okey Pass', style: const TextStyle(fontSize: 12.5, height: 1.15, fontWeight: FontWeight.w900, color: Color(0xFFFFE9C2))),
                const Icon(Icons.chevron_right_rounded, size: 17, color: Color(0xFFFFE9C2)),
              ]),
            ),
          ),
        ),
      );
}

/// Seviye atlayınca çıkan tebrik ekranı. "Hediyemi al" denirse true döner.
Future<bool> showVipCelebration(BuildContext context, Map<String, dynamic> vip) async {
  final out = await showGeneralDialog<bool>(
    context: context,
    barrierDismissible: false,
    barrierColor: const Color(0xCC0A0502),
    transitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (_, __, ___) => VipCelebration(vip: vip),
  );
  return out == true;
}

class VipCelebration extends StatefulWidget {
  const VipCelebration({super.key, required this.vip});
  final Map<String, dynamic> vip;

  @override
  State<VipCelebration> createState() => _VipCelebrationState();
}

class _VipCelebrationState extends State<VipCelebration> with SingleTickerProviderStateMixin {
  late final AnimationController _run = AnimationController(vsync: this, duration: const Duration(milliseconds: 3600));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_run.isAnimating || _run.isCompleted) return;
    if (MediaQuery.of(context).disableAnimations) {
      _run.value = 1;
    } else {
      _run.forward();
    }
  }

  @override
  void dispose() {
    _run.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vip = widget.vip;
    final level = _int(vip['level']);
    final ladder = _list(vip['ladder']).map(_map).toList();
    final waiting = _list(vip['gifts_waiting']).map(_int).toSet();
    final rows = ladder.where((r) => waiting.contains(_int(r['level']))).toList();
    final coins = rows.fold(0, (s, r) => s + _int(r['coins'])), gems = rows.fold(0, (s, r) => s + _int(r['diamonds']));
    final items = rows.where((r) => r['item'] != null).toList();
    final here = ladder[level - 1];
    final next = level < ladder.length ? ladder[level] : null;
    final need = _int(here['spend_minor']);
    TextSpan strong(String t) => TextSpan(text: t, style: const TextStyle(fontWeight: FontWeight.w900, color: Night.goldText));
    return Material(
      type: MaterialType.transparency,
      child: LayoutBuilder(builder: (context, c) {
        final wide = c.maxWidth > c.maxHeight;
        return Stack(fit: StackFit.expand, children: [
          const ColoredBox(color: Color(0xFF0A0502)),
          Image.asset('assets/okx/vip/salon.webp', fit: BoxFit.cover, alignment: Alignment.topLeft, opacity: const AlwaysStoppedAnimation(.28), errorBuilder: (_, __, ___) => const SizedBox.shrink()),
          IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(gradient: RadialGradient(center: Alignment(wide ? -.46 : 0, wide ? 0 : -.4), radius: .8, colors: [_tierGlow[vipTierIndex(level)].withValues(alpha: .38), Colors.transparent])))),
          IgnorePointer(child: RepaintBoundary(child: CustomPaint(painter: RoadConfetti(_run)))),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Center(
                child: FittedBox(
                  child: SizedBox(
                    width: 800,
                    height: 350,
                    child: Row(children: [
                      SizedBox(
                        width: 350,
                        child: Center(
                          child: ScaleTransition(
                            scale: Tween(begin: .5, end: 1.0).animate(CurvedAnimation(parent: _run, curve: const Interval(0, .28, curve: Curves.easeOutBack))),
                            child: VipCrest(level: level, height: 338),
                          ),
                        ),
                      ),
                      const SizedBox(width: 26),
                      Expanded(
                        child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                          const Text('Tebrikler!', style: TextStyle(fontFamily: OkeyXFonts.classicSerif, fontWeight: FontWeight.w800, fontSize: 40, height: 1.1, color: Night.goldText)),
                          const SizedBox(height: 4),
                          Text.rich(TextSpan(children: [TextSpan(text: need == 0 ? 'İlk alışverişini yaptın, ' : '${okxFormat(vipPoints(need, vip['points_per_try']))} VIP puanına ulaştın, '), strong('VIP $level'), const TextSpan(text: ' oldun.')]), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Night.text)),
                          const SizedBox(height: 12),
                          if (rows.isNotEmpty)
                            Row(children: [
                              _prize(OkxAssets.coinsPile, '${vipAmount(coins)} altın'),
                              const SizedBox(width: 9),
                              _prize(OkxAssets.gemsPile, '${okxFormat(gems)} elmas'),
                              if (items.length == 1) ...[
                                const SizedBox(width: 9),
                                _prize('', '${items.first['item_name']}', PassRewardArt(reward: items.first, size: 50)),
                              ] else if (items.length > 1) ...[
                                const SizedBox(width: 9),
                                _prize(OkxAssets.chestOpen, '${items.length} yeni eşya'),
                              ],
                            ]),
                          const SizedBox(height: 11),
                          Text.rich(TextSpan(children: [strong('Günlük paketin: '), TextSpan(text: 'her gün ${okxFormat(_int(here['daily_coins']))} altın')]), style: const TextStyle(fontSize: 15.5, height: 1.4, fontWeight: FontWeight.w700, color: Night.text)),
                          if (next != null) Text.rich(TextSpan(children: [strong('Sıradaki: '), TextSpan(text: 'VIP ${_int(next['level'])} hediyesi ${vipAmount(_int(next['coins']))} altın, ${okxFormat(_int(next['diamonds']))} elmas')]), style: const TextStyle(fontSize: 15.5, height: 1.4, fontWeight: FontWeight.w700, color: Night.text)),
                          const SizedBox(height: 13),
                          Row(children: [
                            SizedBox(width: 220, child: NightButton(label: rows.isEmpty ? 'Tamam' : 'Hediyemi al', style: NightButtonStyle.gold, height: 48, fontSize: 18, onTap: () => Navigator.of(context).pop(rows.isNotEmpty))),
                            if (rows.isNotEmpty) ...[const SizedBox(width: 10), SizedBox(width: 120, child: NightButton(label: 'Sonra', height: 48, fontSize: 16, onTap: () => Navigator.of(context).pop(false)))],
                          ]),
                        ]),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ]);
      }),
    );
  }

  static Widget _prize(String art, String label, [Widget? child]) => Expanded(
        child: Container(
          height: 92,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
          decoration: _VipLoungeState._box(strong: true),
          child: Column(children: [
            Expanded(child: child ?? Image.asset(art, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const Icon(Icons.card_giftcard_rounded, color: Night.gold))),
            const SizedBox(height: 4),
            FittedBox(fit: BoxFit.scaleDown, child: Text(label, style: const TextStyle(fontSize: 16, height: 1.2, fontWeight: FontWeight.w900, color: Night.text))),
          ]),
        ),
      );
}
