import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/app_theme.dart';
import '../../design/okx_assets.dart';
import '../../design/store_art.dart';
import '../../widgets/night_ui.dart';
import '../../widgets/okx_ds.dart';
import '../../widgets/okx_kit.dart';
import '../../widgets/real_rack.dart';
import '../../widgets/tile_widget.dart';
import 'road3d.dart';
import 'vip_lounge.dart' show vipAmount;

int _int(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;
Map<String, dynamic> _map(Object? v) => v is Map ? Map<String, dynamic>.from(v) : const {};
List<dynamic> _list(Object? v) => v is List ? v : const [];

const _ruby = Color(0xFFFF5A4E);

/// "250 bin", "1,3 milyon": yolun altındaki kısa ödül yazısı.
String passCoins(int n) => n >= 1000000 ? vipAmount(n) : n >= 1000 && n % 1000 == 0 ? '${n ~/ 1000} bin' : okxFormat(n);

/// Bir seviyenin ödül adı: "250 bin altın", "15 elmas", "Buz Kristali".
String passRewardText(Map<String, dynamic> r) {
  if (r['item'] != null) return '${r['item_name'] ?? ''}'.replaceFirst(RegExp(r' (Çerçeve|Örtü|Istaka|Taşlar|Taşları)$'), '');
  if (_int(r['cup_tickets']) > 0) return '${_int(r['cup_tickets'])} kupa bileti';
  if (_int(r['diamonds']) > 0) return '${_int(r['diamonds'])} elmas';
  return passCoins(_int(r['coins']));
}

/// Kozmetik türünün oyuncunun anlayacağı kısa adı.
String rewardKind(String category) => switch (category) {
      'frame' => 'Çerçeve',
      'cloth' => 'Masa örtüsü',
      'tiles' => 'Taş takımı',
      'rack' => 'Istaka',
      'avatar' => 'Karakter',
      'title' => 'Unvan',
      'badge' => 'Rozet',
      'emoji_pack' => 'Çıkartma',
      'chat_fx' => 'Sohbet balonu',
      'victory_fx' => 'Zafer efekti',
      'spawn_fx' => 'Giriş efekti',
      _ => 'Eşya',
    };

String passTimeLeft(int seconds) {
  final days = seconds ~/ 86400;
  if (days >= 1) return '$days gün kaldı';
  final hours = seconds ~/ 3600;
  return hours >= 1 ? '$hours saat kaldı' : 'Son dakikalar';
}

/// Ödülün 3 boyutlu görseli; kozmetikler oyundaki gerçek görünümleriyle çizilir.
class PassRewardArt extends StatelessWidget {
  const PassRewardArt({super.key, required this.reward, required this.size});
  final Map<String, dynamic> reward;
  final double size;

  @override
  Widget build(BuildContext context) {
    Widget img(String path) => Image.asset(path, height: size, width: size, fit: BoxFit.contain, alignment: Alignment.bottomCenter, filterQuality: FilterQuality.medium, errorBuilder: (_, __, ___) => Icon(Icons.card_giftcard_rounded, color: Night.gold, size: size * .7));
    final id = '${reward['item'] ?? ''}';
    if (id.isNotEmpty) {
      final art = storeArt(id);
      return SizedBox(
        width: size * 1.15,
        height: size,
        child: switch ('${reward['item_category']}') {
          'frame' => Center(child: okxFrameStyle(id) == null ? img(OkxAssets.chest) : OkxFramedAvatar(name: 'Sen', frameId: id, size: size * .62)),
          'cloth' => Center(
              child: Transform(
                alignment: Alignment.center,
                transform: Matrix4.identity()
                  ..setEntry(3, 2, .002)
                  ..rotateX(.7),
                child: Container(
                  width: size * 1.12,
                  height: size * .78,
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(size * .4), border: Border.all(color: const Color(0xFF6A3E1C), width: 4), boxShadow: const [BoxShadow(color: Color(0x99000000), blurRadius: 8, offset: Offset(0, 6))]),
                  child: OkxFelt(theme: id, borderRadius: BorderRadius.circular(size * .36), child: const SizedBox.expand()),
                ),
              ),
            ),
          'tiles' => Center(
              child: Stack(clipBehavior: Clip.none, alignment: Alignment.bottomCenter, children: [
                for (var i = 0; i < 2; i++)
                  Transform(
                    alignment: Alignment.bottomCenter,
                    transform: Matrix4.identity()
                      ..translateByDouble((i - .5) * size * .44, 0, 0, 1)
                      ..rotateZ((i - .5) * .24),
                    child: SizedBox(width: size * .60, height: size * .86, child: TileWidget(tile: GameTile(id: 'pw$i', number: const [1, 13][i], colorIndex: const [0, 1][i]), skinId: id)),
                  ),
              ]),
            ),
          'rack' => Center(
              child: SizedBox(
                width: size * 1.15,
                height: size * .62,
                child: FittedBox(child: SizedBox(width: 190, height: 92, child: RealRack(style: realRackStyle(equipped: id), row0: const SizedBox(), row1: const SizedBox()))),
              ),
            ),
          _ => art != null ? img(art) : img(OkxAssets.giftArt),
        },
      );
    }
    final coins = _int(reward['coins']), gems = _int(reward['diamonds']);
    if (_int(reward['cup_tickets']) > 0) return img('assets/okx/road/ticket.webp');
    if (gems > 0) return img('assets/okx/road/gem_${gems >= 20 ? 2 : 1}.webp');
    return img('assets/okx/road/coins_${coins >= 600000 ? 3 : coins >= 200000 ? 2 : 1}.webp');
  }
}

/// Dönen Okey Pass taşı (24 karelik gerçek 3D tur).
class PassTile3D extends StatefulWidget {
  const PassTile3D({super.key, required this.pulse, required this.height});
  final Animation<double> pulse;
  final double height;

  @override
  State<PassTile3D> createState() => _PassTile3DState();
}

class _PassTile3DState extends State<PassTile3D> {
  static const _frames = 24;
  static String _path(int i) => 'assets/okx/road/pass_${'$i'.padLeft(2, '0')}.webp';
  bool _cached = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_cached) return;
    _cached = true;
    for (var i = 0; i < _frames; i++) {
      precacheImage(AssetImage(_path(i)), context, onError: (_, __) {});
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: widget.pulse,
        builder: (_, __) {
          // Taş önü dönükken bekler, sonra hızla yarım tur atar (iki yüzü aynıdır).
          final t = (widget.pulse.value * 2) % 1;
          final turn = t < .45 ? 0.0 : Curves.easeInOutCubic.transform((t - .45) / .55);
          return Image.asset(_path((turn * _frames).floor() % _frames), height: widget.height, fit: BoxFit.contain, gaplessPlayback: true, filterQuality: FilterQuality.medium, errorBuilder: (_, __, ___) => Image.asset(OkxAssets.trophyArt, height: widget.height));
        },
      );
}

/// Okey Pass ekranı: solda kürsüde dönen Pass taşı, sağda iki sıralı 3D ödül yolu.
class PassRoad extends StatefulWidget {
  const PassRoad({super.key, required this.pass, required this.topInset, required this.edge, required this.busy, required this.onOffer, required this.onClaim, required this.onClaimAll, required this.onTasks});
  final Map<String, dynamic> pass;
  final double topInset;
  final double edge;
  final bool busy;
  final VoidCallback onOffer;
  final void Function(int level, bool premium) onClaim;
  final VoidCallback onClaimAll;
  final VoidCallback onTasks;

  @override
  State<PassRoad> createState() => _PassRoadState();
}

class _PassRoadState extends State<PassRoad> with SingleTickerProviderStateMixin, RoadPulse {
  ScrollController? _scroll;

  int get _level => _int(widget.pass['level']);
  bool get _open => widget.pass['premium'] == true;

  @override
  void dispose() {
    _scroll?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final w = c.maxWidth, h = c.maxHeight;
        // VIP salonuyla aynı oda, gece ve yakut ışığıyla. Kürsü merkezi (555, 446).
        final scale = math.max(w / 1920, h / 819);
        final centerX = w * .165;
        final left = (centerX - 555 * scale).clamp(w - 1920 * scale, 0.0);
        final top = h - 819 * scale;
        final standX = left + 555 * scale, standTop = top + 446 * scale;
        final roadLeft = w * .345;
        final tileH = math.min(standTop - widget.topInset + 6, w * .27);
        return Stack(clipBehavior: Clip.hardEdge, children: [
          Positioned(
            left: left,
            top: top,
            width: 1920 * scale,
            height: 819 * scale,
            child: Image.asset('assets/okx/vip/salon.webp', fit: BoxFit.fill, color: const Color(0xFF7A1424), colorBlendMode: BlendMode.color, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
          ),
          const Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [Color(0x330A0205), Color(0xB30A0205), Color(0xD90A0205)], stops: [.12, .42, .8])))),
          Positioned(left: 0, right: 0, top: 0, height: widget.topInset + 16, child: const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xCC0A0205), Color(0x000A0205)])))),
          Positioned(
            left: standX - tileH / 2,
            top: standTop - tileH + 4,
            width: tileH,
            height: tileH,
            child: Center(child: Living3D(pulse: pulse, glow: _ruby, quiet: false, turn: .10, child: PassTile3D(pulse: pulse, height: tileH))),
          ),
          Positioned(
            left: 8,
            width: roadLeft - 16,
            top: standTop + 30 * scale,
            bottom: 10,
            child: FittedBox(child: _standing()),
          ),
          Positioned(left: roadLeft, right: 0, top: widget.topInset, bottom: 6, child: _road(w - roadLeft, h - widget.topInset - 6)),
        ]);
      });

  Widget _standing() {
    final left = _int(widget.pass['seconds_left']);
    return SizedBox(
      width: 236,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text('${widget.pass['title'] ?? 'Okey Pass'}', maxLines: 1, style: const TextStyle(fontFamily: OkeyXFonts.classicSerif, fontWeight: FontWeight.w800, fontSize: 23, height: 1.1, color: Night.goldText, shadows: [Shadow(color: Colors.black, blurRadius: 6)])),
        const SizedBox(height: 3),
        Text(passTimeLeft(left), style: const TextStyle(fontSize: 14, height: 1.2, fontWeight: FontWeight.w800, color: Night.text, shadows: [Shadow(color: Colors.black, blurRadius: 4)])),
        const SizedBox(height: 10),
        SizedBox(
          width: 210,
          child: _open
              ? NightButton(label: widget.pass['next_season_paid'] == true ? 'Bu ve gelecek sezon açık' : 'Pass açık', height: 42, fontSize: 15, leading: const Icon(Icons.verified_rounded, size: 19, color: Night.gold), onTap: widget.onOffer)
              : Bobbing(pulse: pulse, glow: Night.gold, child: SizedBox(width: 210, child: NightButton(label: "Pass'ı aç", style: NightButtonStyle.gold, height: 44, fontSize: 17, onTap: widget.busy ? null : widget.onOffer))),
        ),
      ]),
    );
  }

  Widget _road(double width, double height) {
    final pass = widget.pass;
    final max = _int(pass['max_level']);
    final progress = pass['level_progress'] is num ? (pass['level_progress'] as num).toDouble().clamp(0.0, 1.0) : 0.0;
    final waiting = _int(pass['waiting']);
    final ready = _list(pass['tasks']).map(_map).where((t) => t['complete'] == true && t['claimed'] != true).length;
    final toNext = _int(pass['points_to_next']);
    final step = (height * .36).clamp(92.0, 170.0);
    _scroll ??= ScrollController(initialScrollOffset: ((_level - 1.2) * step).clamp(0.0, math.max(0.0, max * step + 24 - width)));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: EdgeInsets.only(right: widget.edge),
        child: SizedBox(
          height: 38,
          child: Row(children: [
            Expanded(
              child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(toNext == 0 ? 'Seviye $_level, yolun sonundasın' : 'Seviye $_level, sonrakine $toNext puan', style: const TextStyle(fontSize: 14, height: 1.2, fontWeight: FontWeight.w900, color: Night.text)),
                ),
                const SizedBox(height: 4),
                Container(
                  height: 10,
                  padding: const EdgeInsets.all(1.5),
                  decoration: BoxDecoration(color: const Color(0xE6100405), borderRadius: BorderRadius.circular(6), border: Border.all(color: const Color(0x99E7BE70))),
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: progress),
                    duration: const Duration(milliseconds: 900),
                    curve: Curves.easeOutCubic,
                    builder: (_, v, __) => Align(alignment: Alignment.centerLeft, child: FractionallySizedBox(widthFactor: v, child: DecoratedBox(decoration: BoxDecoration(gradient: Night.goldFill, borderRadius: BorderRadius.circular(5)), child: const SizedBox.expand()))),
                  ),
                ),
              ]),
            ),
            const SizedBox(width: 10),
            SizedBox(width: 116, child: NightButton(label: ready > 0 ? 'Görevler ($ready)' : 'Görevler', height: 34, fontSize: 13, onTap: widget.onTasks)),
            const SizedBox(width: 7),
            SizedBox(width: 126, child: NightButton(label: waiting > 0 ? 'Hepsini al ($waiting)' : 'Hepsi alındı', height: 34, fontSize: 13, style: waiting > 0 ? NightButtonStyle.gold : NightButtonStyle.outline, onTap: waiting > 0 && !widget.busy ? widget.onClaimAll : null)),
          ]),
        ),
      ),
      const SizedBox(height: 4),
      Expanded(
        child: LayoutBuilder(builder: (context, c) {
          const line = 28.0;
          final lane = (c.maxHeight - line) / 2;
          return Stack(children: [
            // İki sıranın zemini: üstte yakut Pass, altta ceviz ücretsiz yol.
            Positioned(left: 0, right: 0, top: 0, height: lane, child: _floor(const [Color(0x8C5A0E18), Color(0x336B1220)], 'PASS', _open ? null : Icons.lock_rounded)),
            Positioned(left: 0, right: 0, bottom: 0, height: lane, child: _floor(const [Color(0x8C1C120A), Color(0x33281A0F)], 'ÜCRETSİZ', null)),
            ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (r) => const LinearGradient(colors: [Colors.transparent, Colors.white, Colors.white], stops: [.0, .06, 1]).createShader(r),
              child: ListView.builder(
                controller: _scroll,
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.only(left: 22, right: 18),
                itemExtent: step,
                itemCount: max,
                itemBuilder: (_, i) {
                  final n = i + 1;
                  return Column(children: [
                    SizedBox(height: lane, child: _cell(n, true, lane, step)),
                    SizedBox(height: line, child: _milestone(n, max)),
                    SizedBox(height: lane, child: _cell(n, false, lane, step)),
                  ]);
                },
              ),
            ),
          ]);
        }),
      ),
    ]);
  }

  static Widget _floor(List<Color> colors, String label, IconData? icon) => DecoratedBox(
        decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: colors), borderRadius: const BorderRadius.horizontal(left: Radius.circular(16))),
        child: Align(
          alignment: Alignment.centerLeft,
          child: RotatedBox(
            quarterTurns: 3,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                if (icon != null) Icon(icon, size: 11, color: Night.goldText),
                Text(label, style: const TextStyle(fontSize: 11, height: 1.2, letterSpacing: 1, fontWeight: FontWeight.w900, color: Night.goldText)),
              ]),
            ),
          ),
        ),
      );

  Widget _milestone(int n, int max) {
    final reached = n <= _level, here = n == _level;
    Color line(bool on) => on ? const Color(0xFFE7BE70) : const Color(0x3DFFFFFF);
    return Stack(alignment: Alignment.center, children: [
      Row(children: [
        Expanded(child: Container(height: 4, color: n == 1 ? Colors.transparent : line(reached))),
        Expanded(child: Container(height: 4, color: n == max ? Colors.transparent : line(n < _level))),
      ]),
      Bobbing(
        pulse: pulse,
        active: here,
        glow: Night.gold,
        child: Container(
          width: here ? 34 : 28,
          height: here ? 26 : 22,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            gradient: reached ? Night.goldFill : const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF4A3B38), Color(0xFF2A1F1E)]),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: reached ? const Color(0xFFFFF0C8) : const Color(0x66E7BE70)),
            boxShadow: const [BoxShadow(color: Color(0x99000000), blurRadius: 4, offset: Offset(0, 2))],
          ),
          child: Text('$n', style: TextStyle(fontSize: here ? 15 : 13, height: 1, fontWeight: FontWeight.w900, color: reached ? Night.ink : const Color(0xFFD8CBB8))),
        ),
      ),
    ]);
  }

  Widget _cell(int n, bool premium, double lane, double step) {
    final reward = _map(_map(widget.pass[premium ? 'premium_rewards' : 'free_rewards'])['$n']);
    if (reward.isEmpty) return const SizedBox.shrink();
    final claimed = _list(widget.pass[premium ? 'claimed_premium' : 'claimed_free']).map(_int).contains(n);
    final reached = n <= _level;
    final ready = reached && !claimed && (!premium || _open);
    final special = reward['item'] != null;
    final text = passRewardText(reward);
    final artH = lane - 17;
    final plinth = claimed ? 'off' : premium ? 'pass' : 'free';
    final base = math.min(step * .86, artH * 1.02);
    Widget art = PassRewardArt(reward: reward, size: math.min(artH * .60, base * .62));
    if (claimed) art = Opacity(opacity: .38, child: art);
    return Semantics(
      button: true,
      label: 'Seviye $n, ${premium ? 'Pass' : 'ücretsiz'}: $text${claimed ? ', alındı' : ready ? ', al' : ''}',
      child: ExcludeSemantics(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.busy || claimed
              ? null
              : ready
                  ? () => widget.onClaim(n, premium)
                  : premium && !_open
                      ? widget.onOffer
                      : null,
          child: Column(children: [
            SizedBox(
              height: artH,
              child: Depth3D(
                scroll: _scroll!,
                center: 22 + (n - .5) * step,
                child: Stack(clipBehavior: Clip.none, alignment: Alignment.bottomCenter, children: [
                  if (special && !claimed)
                    Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(gradient: RadialGradient(colors: [(premium ? _ruby : Night.gold).withValues(alpha: .42), Colors.transparent], radius: .62)))),
                  Image.asset('assets/okx/road/plinth_$plinth.webp', width: base, fit: BoxFit.fitWidth, filterQuality: FilterQuality.medium, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
                  Padding(
                    padding: EdgeInsets.only(bottom: base * .27),
                    child: Bobbing(pulse: pulse, active: ready, phase: n * .17, glow: Night.gold, child: art),
                  ),
                  if (claimed) const Positioned(bottom: 6, child: _Seal(icon: Icons.check_rounded, color: Color(0xFF1F9A55))),
                  if (!claimed && premium && !_open) const Positioned(right: 6, bottom: 4, child: _Seal(icon: Icons.lock_rounded, color: Color(0xFF7A1424))),
                  if (ready) const Positioned(bottom: 3, child: _TakeTag()),
                ]),
              ),
            ),
            SizedBox(
              height: 17,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: FittedBox(fit: BoxFit.scaleDown, child: Text(text, style: TextStyle(fontSize: 13, height: 1.2, fontWeight: FontWeight.w900, color: claimed ? const Color(0xFFA79A90) : special ? Night.goldText : Night.text, shadows: const [Shadow(color: Colors.black, blurRadius: 3)]))),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

class _Seal extends StatelessWidget {
  const _Seal({required this.icon, required this.color});
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        width: 20,
        height: 20,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle, border: Border.all(color: const Color(0xFFE7BE70), width: 1.3)),
        child: Icon(icon, size: 13, color: Colors.white),
      );
}

class _TakeTag extends StatelessWidget {
  const _TakeTag();

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 1.5),
        decoration: BoxDecoration(gradient: Night.goldFill, borderRadius: BorderRadius.circular(20), boxShadow: const [BoxShadow(color: Color(0x99000000), blurRadius: 4, offset: Offset(0, 2))]),
        child: const Text('Al', style: TextStyle(fontSize: 13, height: 1.2, fontWeight: FontWeight.w900, color: Night.ink)),
      );
}

Widget _stage(BuildContext context, {required Widget child, Animation<double>? confetti}) => Material(
      type: MaterialType.transparency,
      child: Stack(fit: StackFit.expand, children: [
        const ColoredBox(color: Color(0xFF0E0306)),
        Image.asset('assets/okx/vip/salon.webp', fit: BoxFit.cover, alignment: Alignment.topLeft, color: const Color(0xFF7A1424), colorBlendMode: BlendMode.color, opacity: const AlwaysStoppedAnimation(.5), errorBuilder: (_, __, ___) => const SizedBox.shrink()),
        const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [Color(0x800E0306), Color(0xE00E0306)]))),
        const DecoratedBox(decoration: BoxDecoration(gradient: RadialGradient(center: Alignment(-.55, 0), radius: .7, colors: [Color(0x59C3202F), Color(0x00C3202F)]))),
        if (confetti != null) IgnorePointer(child: RepaintBoundary(child: CustomPaint(painter: RoadConfetti(confetti)))),
        SafeArea(child: Padding(padding: const EdgeInsets.all(12), child: Center(child: FittedBox(child: SizedBox(width: 800, height: 350, child: child))))),
      ]),
    );

/// Pass tanıtımı. Satın alma istenirse true döner.
Future<bool> showPassOffer(BuildContext context, {required Map<String, dynamic> pass, required String? price}) async =>
    await showGeneralDialog<bool>(context: context, barrierColor: const Color(0xCC0A0502), transitionDuration: const Duration(milliseconds: 200), pageBuilder: (_, __, ___) => PassOffer(pass: pass, price: price)) == true;

class PassOffer extends StatefulWidget {
  const PassOffer({super.key, required this.pass, required this.price});
  final Map<String, dynamic> pass;
  final String? price;

  @override
  State<PassOffer> createState() => _PassOfferState();
}

class _PassOfferState extends State<PassOffer> with SingleTickerProviderStateMixin, RoadPulse {
  @override
  Widget build(BuildContext context) {
    final rows = _map(widget.pass['premium_rewards']).values.map(_map).toList();
    final coins = rows.fold(0, (s, r) => s + _int(r['coins'])), gems = rows.fold(0, (s, r) => s + _int(r['diamonds'])), tickets = rows.fold(0, (s, r) => s + _int(r['cup_tickets']));
    final items = rows.where((r) => r['item'] != null).toList();
    final open = widget.pass['premium'] == true;
    final reached = _int(widget.pass['level']);
    Widget total(Widget art, String text) => Expanded(
          child: Container(
            height: 82,
            margin: const EdgeInsets.only(right: 5),
            padding: const EdgeInsets.fromLTRB(4, 5, 4, 5),
            decoration: BoxDecoration(color: const Color(0xD93A0A12), borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0x8CE7BE70))),
            child: Column(children: [Expanded(child: Center(child: art)), FittedBox(child: Text(text, style: const TextStyle(fontSize: 13, height: 1.25, fontWeight: FontWeight.w900, color: Night.text)))]),
          ),
        );
    return _stage(
      context,
      child: Row(children: [
        SizedBox(width: 250, child: Center(child: Living3D(pulse: pulse, glow: _ruby, turn: .10, child: PassTile3D(pulse: pulse, height: 270)))),
        const SizedBox(width: 18),
        Expanded(
          child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Okey Pass, ${widget.pass['title']}', style: const TextStyle(fontFamily: OkeyXFonts.classicSerif, fontWeight: FontWeight.w800, fontSize: 28, height: 1.15, color: Night.goldText)),
            Text(open ? 'Pass bu sezon için açık. Oynadıkça üst sıradaki ödüller senin.' : reached > 1 ? 'Şimdi açarsan geçtiğin $reached seviyenin Pass ödüllerini hemen alırsın.' : 'Oynadıkça ilerlersin, her seviyede bir Pass ödülü alırsın.', style: const TextStyle(fontSize: 15, height: 1.35, fontWeight: FontWeight.w700, color: Night.text)),
            const SizedBox(height: 9),
            Row(children: [
              total(const PassRewardArt(reward: {'coins': 1000000}, size: 50), passCoins(coins)),
              total(const PassRewardArt(reward: {'diamonds': 40}, size: 50), '$gems elmas'),
              if (tickets > 0) total(const PassRewardArt(reward: {'cup_tickets': 1}, size: 46), '$tickets bilet'),
              for (final r in items) total(PassRewardArt(reward: r, size: 42), rewardKind('${r['item_category']}')),
            ]),
            const SizedBox(height: 9),
            Wrap(spacing: 16, runSpacing: 3, children: [
              for (final p in _list(widget.pass['perks']).map(_map))
                SizedBox(
                  width: 240,
                  child: Row(children: [
                    const Icon(Icons.check_circle_rounded, size: 17, color: Night.gold),
                    const SizedBox(width: 6),
                    Flexible(child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text.rich(TextSpan(children: [TextSpan(text: '${p['title']}  ', style: const TextStyle(fontWeight: FontWeight.w900, color: Night.text)), TextSpan(text: '${p['detail']}', style: const TextStyle(fontWeight: FontWeight.w700, color: Color(0xFFD9C4B4)))]), style: const TextStyle(fontSize: 14, height: 1.3)))),
                  ]),
                ),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              if (!open) ...[
                SizedBox(width: 250, child: NightButton(label: widget.price == null ? 'Fiyat Google Play\'den bekleniyor' : "Pass'ı aç, ${widget.price}", style: NightButtonStyle.gold, height: 48, fontSize: 18, onTap: widget.price == null ? null : () => Navigator.of(context).pop(true))),
                const SizedBox(width: 9),
              ],
              SizedBox(width: 120, child: NightButton(label: open ? 'Tamam' : 'Kapat', height: 48, fontSize: 15, onTap: () => Navigator.of(context).pop(false))),
            ]),
            const SizedBox(height: 7),
            Text('Tek ödeme, yalnız bu sezon için. Kendiliğinden yenilenmez. Sezon: ${passTimeLeft(_int(widget.pass['seconds_left']))}.', style: const TextStyle(fontSize: 13, height: 1.3, fontWeight: FontWeight.w700, color: Color(0xFFD9C4B4))),
          ]),
        ),
      ]),
    );
  }
}

/// Pass açılınca çıkan kutlama. "Ödülleri al" denirse true döner.
Future<bool> showPassOpened(BuildContext context, Map<String, dynamic> pass) async =>
    await showGeneralDialog<bool>(context: context, barrierColor: const Color(0xCC0A0502), transitionDuration: const Duration(milliseconds: 220), pageBuilder: (_, __, ___) => PassOpened(pass: pass)) == true;

class PassOpened extends StatefulWidget {
  const PassOpened({super.key, required this.pass});
  final Map<String, dynamic> pass;

  @override
  State<PassOpened> createState() => _PassOpenedState();
}

class _PassOpenedState extends State<PassOpened> with SingleTickerProviderStateMixin, RoadPulse {
  @override
  Widget build(BuildContext context) {
    final waiting = _int(widget.pass['waiting']);
    return _stage(
      context,
      confetti: pulse,
      child: Row(children: [
        SizedBox(width: 330, child: Center(child: TweenAnimationBuilder<double>(tween: Tween(begin: .5, end: 1), duration: const Duration(milliseconds: 900), curve: Curves.easeOutBack, builder: (_, k, child) => Transform.scale(scale: k, child: child), child: Living3D(pulse: pulse, glow: _ruby, turn: .10, child: PassTile3D(pulse: pulse, height: 300))))),
        const SizedBox(width: 26),
        Expanded(
          child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Pass açıldı!', style: TextStyle(fontFamily: OkeyXFonts.classicSerif, fontWeight: FontWeight.w800, fontSize: 40, height: 1.1, color: Night.goldText)),
            const SizedBox(height: 6),
            Text('${widget.pass['title']} boyunca üst sıradaki ödüller de senin.${waiting > 0 ? ' Şimdiden $waiting ödülün hazır.' : ''}', style: const TextStyle(fontSize: 18, height: 1.35, fontWeight: FontWeight.w700, color: Night.text)),
            const SizedBox(height: 20),
            Row(children: [
              SizedBox(width: 220, child: NightButton(label: waiting > 0 ? 'Ödülleri al' : 'Tamam', style: NightButtonStyle.gold, height: 50, fontSize: 18, onTap: () => Navigator.of(context).pop(waiting > 0))),
              if (waiting > 0) ...[const SizedBox(width: 10), SizedBox(width: 120, child: NightButton(label: 'Sonra', height: 50, fontSize: 16, onTap: () => Navigator.of(context).pop(false)))],
            ]),
          ]),
        ),
      ]),
    );
  }
}

/// Sezon görevleri penceresi; "Al" denen görevin kimliği döner.
Future<String?> showPassTasks(BuildContext context, List<Map<String, dynamic>> tasks) => showDialog<String>(
      context: context,
      builder: (d) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(14),
        child: Container(
          width: 470,
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
          decoration: BoxDecoration(
            gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF4A0D18), Color(0xFF17060A)]),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: const Color(0xFFE7BE70), width: 1.5),
            boxShadow: const [BoxShadow(color: Color(0xCC000000), blurRadius: 24)],
          ),
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                const Expanded(child: Text('Sezon görevleri', style: TextStyle(fontFamily: OkeyXFonts.classicSerif, fontWeight: FontWeight.w800, fontSize: 22, height: 1.2, color: Night.goldText))),
                IconButton(tooltip: 'Kapat', onPressed: () => Navigator.of(d).pop(), icon: const Icon(Icons.close_rounded, color: Night.goldText)),
              ]),
              const Text('Maç başı 80, galibiyet 70, el başı 10 Pass puanı kendiliğinden gelir. Bu görevler ek puan verir.', style: TextStyle(fontSize: 13.5, height: 1.35, fontWeight: FontWeight.w700, color: Color(0xFFD9C4B4))),
              for (final t in tasks)
                Container(
                  margin: const EdgeInsets.only(top: 8),
                  padding: const EdgeInsets.fromLTRB(12, 7, 8, 7),
                  decoration: BoxDecoration(color: const Color(0x66200509), borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0x4DE7BE70))),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${t['title']}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: Night.text)),
                        const SizedBox(height: 4),
                        ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(minHeight: 6, value: _int(t['target']) == 0 ? 0 : (_int(t['progress']) / _int(t['target'])).clamp(0.0, 1.0), backgroundColor: const Color(0xFF2A0A10), valueColor: const AlwaysStoppedAnimation(Night.gold))),
                        const SizedBox(height: 3),
                        Text('${_int(t['progress'])}/${_int(t['target'])}, ${_int(t['points'])} puan', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFFD9C4B4))),
                      ]),
                    ),
                    const SizedBox(width: 12),
                    SizedBox(width: 96, child: NightButton(label: t['claimed'] == true ? 'Alındı' : 'Al', height: 36, fontSize: 14, style: t['complete'] == true && t['claimed'] != true ? NightButtonStyle.gold : NightButtonStyle.outline, onTap: t['complete'] == true && t['claimed'] != true ? () => Navigator.of(d).pop('${t['id']}') : null)),
                  ]),
                ),
            ]),
          ),
        ),
      ),
    );
