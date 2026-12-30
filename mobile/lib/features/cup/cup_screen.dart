import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/app_theme.dart';
import '../../core/game_audio.dart';
import '../../widgets/night_ui.dart';
import '../../widgets/okx_kit.dart';
import '../lobby/lobby_api.dart';
import '../phase4/pass_road.dart' show passCoins, passTimeLeft;
import '../phase4/road3d.dart';

int _int(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;
Map<String, dynamic> _map(Object? v) => v is Map ? Map<String, dynamic>.from(v) : const {};
List<Map<String, dynamic>> _rows(Object? v) => v is List ? v.map(_map).toList() : const [];

const kTicketArt = 'assets/okx/road/ticket.webp';
const kCupArt = 'assets/okx/road/cup.webp';

/// "50 bin altın", "750 bin altın ve 10 elmas".
String cupPrizeText(int coins, int diamonds) => [
      if (coins > 0) '${passCoins(coins)} altın',
      if (diamonds > 0) '$diamonds elmas',
    ].join(' ve ');

/// Kupa uçlarının hata kodları.
String cupErrorText(Object error) {
  final raw = '$error'.replaceFirst('LobbyApiException: ', '').split(':').first;
  return const {
        'no_cup_ticket': 'Kupaya girmek için biletin yok.',
        'cup_closed': 'Kupa şu an kapalı, biraz sonra tekrar bak.',
        'other_table_open': 'Süren bir maçın var. Önce onu bitir.',
        'already_claimed': 'Bugünkü biletini aldın, yarın yenisi gelir.',
        'daily_limit': 'Elmasla günde en çok 10 bilet alınır.',
        'insufficient_diamonds': 'Elmasın yetmiyor.',
        'account_banned': 'Hesabın yönetim tarafından askıya alındı.',
      }[raw] ??
      'Şu an olmadı, bağlantını kontrol edip tekrar dene.';
}

/// Boğaz Kupası: üç basamak, haftanın şampiyonları ve bilet.
class CupScreen extends StatefulWidget {
  const CupScreen({super.key, required this.api, required this.onPlay, required this.onStore, this.sound = true});
  final LobbyApiClient api;

  /// Masayı açar; masa kapanınca tamamlanır.
  final Future<void> Function(GameSession session) onPlay;
  final VoidCallback onStore;
  final bool sound;

  @override
  State<CupScreen> createState() => _CupScreenState();
}

class _CupScreenState extends State<CupScreen> with SingleTickerProviderStateMixin, RoadPulse {
  Map<String, dynamic> _cup = const {};
  bool _busy = false;
  bool _failed = false;

  List<Map<String, dynamic>> get _stages => _rows(_cup['stages']);
  Map<String, dynamic> get _run => _map(_cup['run']);
  int get _stage => _int(_run['stage']);
  int get _tickets => _int(_cup['tickets']);
  bool get _daily => _cup['daily_ready'] == true;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final cup = await widget.api.cup();
      if (mounted) setState(() => (_cup = cup, _failed = false));
    } catch (_) {
      if (mounted) setState(() => _failed = _cup.isEmpty);
    }
  }

  void _toast(String text) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 3)));
  }

  Future<void> _guard(Future<void> Function() task) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await task();
    } catch (error) {
      _toast(cupErrorText(error));
      await _load();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _takeDaily() => _guard(() async {
        final out = await widget.api.cupDaily();
        if (out['ok'] != true) throw '${out['code']}';
        unawaited(GameAudio.sfx('reward', enabled: widget.sound, volume: .8));
        if (mounted) setState(() => _cup = _map(out['cup']));
        _toast('Günlük biletin hesabında.');
      });

  Future<void> _play() async {
    var again = false;
    await _guard(() async {
      final before = _int(_map(_cup['last'])['at']);
      final session = await widget.api.cupPlay();
      if (!mounted) return;
      await widget.onPlay(session);
      await _load();
      final last = _map(_cup['last']);
      if (mounted && last.isNotEmpty && _int(last['at']) != before) again = await showCupResult(context, last, tickets: _tickets, sound: widget.sound);
    });
    if (again && mounted) await _play();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Night.base,
        body: Stack(fit: StackFit.expand, children: [
          const _Bosphorus(),
          SafeArea(
            child: LayoutBuilder(builder: (context, c) {
              // Sahne tek ölçekte çizilir: küçük telefonda da tablette de aynı oran.
              final scale = math.min(c.maxHeight / 372, c.maxWidth / 760);
              final size = Size(c.maxWidth / scale, c.maxHeight / scale);
              return FittedBox(
                child: SizedBox.fromSize(
                  size: size,
                  child: Padding(padding: const EdgeInsets.fromLTRB(14, 9, 14, 10), child: _cup.isEmpty ? _empty() : _body(size)),
                ),
              );
            }),
          ),
          if (_busy)
            const Positioned.fill(child: AbsorbPointer(child: ColoredBox(color: Color(0x55020C1D), child: Center(child: CircularProgressIndicator(color: Night.gold))))),
        ]),
      );

  Widget _header() => Row(children: [
        Expanded(child: NightHeader(title: 'Boğaz Kupası', onBack: () => unawaited(Navigator.of(context).maybePop()))),
        IconButton(tooltip: 'Nasıl oynanır?', onPressed: () => unawaited(_explain()), icon: const Icon(Icons.info_outline_rounded, size: 24, color: Night.goldText)),
        if (_cup.isNotEmpty) ...[const SizedBox(width: 4), _TicketPill(count: _tickets, onTap: _toStore)],
      ]);

  void _toStore() {
    Navigator.of(context).pop();
    widget.onStore();
  }

  Widget _empty() => Column(children: [
        _header(),
        Expanded(
          child: Center(
            child: !_failed
                ? const CircularProgressIndicator(color: Night.gold)
                : Column(mainAxisSize: MainAxisSize.min, children: [
                    const Text('Kupa yüklenemedi. Bağlantını kontrol et.', style: TextStyle(fontSize: 15, color: Night.text, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 12),
                    SizedBox(width: 160, child: NightButton(label: 'Tekrar dene', style: NightButtonStyle.gold, onTap: () => unawaited(_load()))),
                  ]),
          ),
        ),
      ]);

  Widget _body(Size size) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _header(),
        const SizedBox(height: 4),
        Expanded(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(
              child: Column(children: [
                Expanded(child: _stairs()),
                const SizedBox(height: 6),
                _actions(),
              ]),
            ),
            const SizedBox(width: 14),
            SizedBox(width: 214, child: _board()),
          ]),
        ),
      ]);

  // ───────── Basamaklar ─────────
  Widget _stairs() => LayoutBuilder(builder: (context, c) {
        final stages = _stages;
        final step = c.maxWidth / 3.25;
        final rise = math.min(19.0, c.maxHeight * .08);
        final centers = [for (var i = 0; i < stages.length; i++) Offset(step * (.52 + i * 1.08), c.maxHeight - 50 - i * rise)];
        return Stack(clipBehavior: Clip.none, children: [
          Positioned.fill(child: CustomPaint(painter: _Trail(centers, _run.isEmpty ? 0 : _stage, pulse))),
          for (final (i, s) in stages.indexed)
            Positioned(
              left: centers[i].dx - step / 2,
              width: step,
              top: 0,
              bottom: c.maxHeight - centers[i].dy - 50,
              child: _step(i, s, step, last: i == stages.length - 1),
            ),
        ]);
      });

  Widget _step(int i, Map<String, dynamic> s, double w, {required bool last}) {
    final running = _run.isNotEmpty;
    final done = running && i < _stage;
    final here = running && i == _stage;
    final base = w * (last ? .78 : .70);
    return LayoutBuilder(builder: (context, c) {
      final artH = last ? math.min(c.maxHeight - 50 - base * .26, w * 1.05) : math.min(c.maxHeight - 50 - base * .45, w * .60);
      Widget art = Image.asset(last ? kCupArt : 'assets/okx/road/coins_${i + 1}.webp', height: artH, fit: BoxFit.contain, filterQuality: FilterQuality.medium);
      if (last) art = Living3D(pulse: pulse, glow: const Color(0xFFFFC94D), turn: .36, child: art);
      if (done) art = Opacity(opacity: .45, child: art);
      return Semantics(
        label: '${s['name']}: ${cupPrizeText(_int(s['coins']), _int(s['diamonds']))}${done ? ', geçildi' : here ? ', sıradaki maçın' : ''}',
        child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
          Expanded(
            child: Stack(clipBehavior: Clip.none, alignment: Alignment.bottomCenter, children: [
              Image.asset('assets/okx/road/plinth_${last ? 'pass' : here || done || !running ? 'free' : 'off'}.webp', width: base, fit: BoxFit.fitWidth),
              Positioned(bottom: base * (last ? .33 : .30), child: last ? art : Bobbing(pulse: pulse, active: here || (!running && i == 0), phase: i * .2, glow: Night.gold, child: art)),
              if (done) const Positioned(bottom: 4, child: _Round(icon: Icons.check_rounded)),
              if (here) const Positioned(bottom: 2, child: _Here()),
            ]),
          ),
          SizedBox(
            height: 50,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text('${s['name']}', style: TextStyle(fontFamily: OkeyXFonts.classicSerif, fontWeight: FontWeight.w800, fontSize: 16.5, height: 1.2, color: here || last ? Night.goldText : Night.text, shadows: const [Shadow(color: Colors.black, blurRadius: 5)])),
                Text(_int(s['pass']) == 1 ? 'Birinci kazanır' : 'İlk ${_int(s['pass'])} geçer', style: const TextStyle(fontSize: 12.5, height: 1.2, fontWeight: FontWeight.w700, color: Color(0xFFC9D5E8), shadows: [Shadow(color: Colors.black, blurRadius: 4)])),
                Text(cupPrizeText(_int(s['coins']), _int(s['diamonds'])), style: const TextStyle(fontSize: 13.5, height: 1.25, fontWeight: FontWeight.w900, color: Night.goldText, shadows: [Shadow(color: Colors.black, blurRadius: 4)])),
              ]),
            ),
          ),
        ]),
      );
    });
  }

  // ───────── Düğmeler ─────────
  Widget _actions() {
    final running = _run.isNotEmpty;
    final open = _cup['enabled'] == true;
    final (label, tap) = running
        ? ('${_stages[_stage.clamp(0, 2)]['name']} maçına gir', () => unawaited(_play()))
        : !open
            ? ('Kupa şu an kapalı', null)
            : _tickets > 0
                ? ('1 biletle kupaya gir', () => unawaited(_play()))
                : _daily
                    ? ('Bugünkü biletini al', () => unawaited(_takeDaily()))
                    : ('Bilet al', _toStore);
    final note = running
        ? _int(_run['coins']) > 0
            ? 'Bu kupada ${cupPrizeText(_int(_run['coins']), 0)} kazandın. Elensen de senindir.'
            : 'Kupan sürüyor, istediğin zaman kaldığın turdan devam edersin.'
        : _tickets > 0 || _daily
            ? 'Bir bilet bütün kupaya yeter. Maç başlamadan çıkarsan biletin geri gelir.'
            : 'Her gün 1 bilet bedava. Maç, dost ve slottan da bilet düşebilir.';
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        SizedBox(width: 252, child: NightButton(label: label, style: NightButtonStyle.gold, height: 44, fontSize: 16.5, onTap: _busy ? null : tap)),
        if (_daily && open && (running || _tickets > 0)) ...[
          const SizedBox(width: 9),
          SizedBox(width: 150, child: NightButton(label: 'Günlük bilet al', height: 44, fontSize: 14, onTap: _busy ? null : () => unawaited(_takeDaily()))),
        ],
      ]),
      const SizedBox(height: 4),
      FittedBox(fit: BoxFit.scaleDown, child: Text(note, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Color(0xFFC9D5E8), shadows: [Shadow(color: Colors.black, blurRadius: 4)]))),
    ]);
  }

  // ───────── Haftanın şampiyonları ─────────
  Widget _board() {
    final week = _map(_cup['week']);
    final rows = _rows(week['rows']);
    final me = _map(week['me']);
    final previous = _rows(_cup['previous']);
    return Container(
      padding: const EdgeInsets.fromLTRB(11, 9, 11, 9),
      decoration: BoxDecoration(color: const Color(0xD9081B38), borderRadius: BorderRadius.circular(18), border: Border.all(color: const Color(0x73E7BE70), width: 1.2)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('Haftanın şampiyonları', maxLines: 1, style: TextStyle(fontFamily: OkeyXFonts.classicSerif, fontWeight: FontWeight.w800, fontSize: 16, height: 1.2, color: Night.goldText)),
        Text('${passTimeLeft(_int(week['ends_in']))}, ilk 10 ödüllenir', maxLines: 1, style: const TextStyle(fontSize: 12, height: 1.35, fontWeight: FontWeight.w700, color: Night.muted)),
        const SizedBox(height: 6),
        Expanded(
          child: rows.isEmpty
              ? Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(previous.isEmpty ? 'Bu hafta henüz kupa alan yok. İlk şampiyon sen ol!' : 'Geçen haftanın şampiyonu\n${previous.first['name']}', textAlign: TextAlign.center, style: const TextStyle(fontSize: 13.5, height: 1.4, fontWeight: FontWeight.w800, color: Night.text)),
                  ]),
                )
              : ListView.builder(padding: EdgeInsets.zero, itemCount: rows.length, itemExtent: 29, itemBuilder: (_, i) => _place(rows[i])),
        ),
        if (me.isNotEmpty && _int(me['rank']) > 7) _place({...me, 'me': true}),
        const Divider(height: 11, color: Color(0x40E7BE70)),
        const Text('Birincinin altın kupası bir hafta masada görünür.', maxLines: 2, style: TextStyle(fontSize: 11.5, height: 1.25, fontWeight: FontWeight.w700, color: Night.muted)),
      ]),
    );
  }

  Widget _place(Map<String, dynamic> r) {
    final rank = _int(r['rank']), mine = r['me'] == true;
    const medal = [Color(0xFFFFD66B), Color(0xFFD5DCE6), Color(0xFFDD9A62)];
    return Container(
      margin: const EdgeInsets.only(bottom: 3),
      padding: const EdgeInsets.symmetric(horizontal: 7),
      decoration: BoxDecoration(color: mine ? const Color(0x4DE7BE70) : const Color(0x26FFFFFF), borderRadius: BorderRadius.circular(8)),
      child: Row(children: [
        SizedBox(width: 22, child: Text('$rank', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900, color: rank <= 3 ? medal[rank - 1] : Night.muted))),
        Expanded(child: Text('${r['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: mine ? Night.goldText : Night.text))),
        Image.asset(kCupArt, height: 18, cacheHeight: 54),
        const SizedBox(width: 3),
        Text('${_int(r['titles'])}', style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900, color: Night.goldText)),
      ]),
    );
  }

  Future<void> _explain() => showDialog<void>(
        context: context,
        builder: (d) => _CupDialog(
          width: 610,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Expanded(child: _DialogTitle('Kupa nasıl oynanır?')),
              SizedBox(width: 104, child: NightButton(label: 'Tamam', style: NightButtonStyle.gold, height: 38, onTap: () => Navigator.of(d).pop())),
            ]),
            const SizedBox(height: 8),
            for (final line in const [
              ('Üç maç', 'Çeyrek final, yarı final ve final. İlk iki turda dört kişiden ilk ikisi geçer, finali birinci kazanır.'),
              ('Bir bilet', 'Bütün kupaya yeter. Masaların giriş ücreti yoktur, boş koltuğa bot oturur.'),
              ('Ara verme', 'Turlar arasında çıkabilir, sonra devam edebilirsin. Maç sürerken masadan kalkarsan elenirsin.'),
              ('Bilet kazanma', 'Her gün 1 bilet bedava. Okey Pass yolu ve VIP günlük paketi bilet verir; maç sonu, dostun ve slottan ara sıra düşer. Mağazada Biletler rafı vardır.'),
              ('Haftalık sıralama', 'En çok kupa alan ilk 10 oyuncu bilet ve unvan kazanır.'),
            ])
              Padding(
                padding: const EdgeInsets.only(bottom: 7),
                child: Text.rich(
                  TextSpan(children: [TextSpan(text: '${line.$1}: ', style: const TextStyle(color: Night.goldText, fontWeight: FontWeight.w900)), TextSpan(text: line.$2)]),
                  style: const TextStyle(fontSize: 14.5, height: 1.35, fontWeight: FontWeight.w700, color: Night.text),
                ),
              ),
          ]),
        ),
      );
}

/// Maçtan dönünce tur sonucu. Oyuncu sıradaki maça geçmek isterse true döner.
Future<bool> showCupResult(BuildContext context, Map<String, dynamic> last, {required int tickets, bool sound = true}) async {
  final passed = last['passed'] == true;
  unawaited(GameAudio.sfx(passed ? 'win' : 'game_go', enabled: sound, volume: .8));
  return await showDialog<bool>(context: context, barrierColor: const Color(0xB3020C1D), builder: (_) => _CupResult(last: last, tickets: tickets)) ?? false;
}

class _CupResult extends StatefulWidget {
  const _CupResult({required this.last, required this.tickets});
  final Map<String, dynamic> last;
  final int tickets;

  @override
  State<_CupResult> createState() => _CupResultState();
}

class _CupResultState extends State<_CupResult> with TickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(vsync: this, duration: const Duration(seconds: 6));
  late final AnimationController _rain = AnimationController(vsync: this, duration: const Duration(milliseconds: 3600));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) || _pulse.isAnimating) return;
    _pulse.repeat();
    if (widget.last['passed'] == true) _rain.forward();
  }

  @override
  void dispose() {
    _pulse.dispose();
    _rain.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.last;
    final champion = r['champion'] == true, passed = r['passed'] == true;
    final next = r['next'];
    final total = cupPrizeText(_int(r['total_coins']), _int(r['total_diamonds']));
    final (title, text) = champion
        ? ('Kupa senin!', 'Boğaz Kupası\'nı kazandın. Bu koşuda toplam $total aldın.')
        : passed
            ? ('${next}desin!', '${r['stage_name']} masasını ${r['rank']}. bitirdin ve ${cupPrizeText(_int(r['coins']), _int(r['diamonds']))} kazandın.')
            : ('Kupa burada bitti', '${r['stage_name']} masasını ${r['rank']}. bitirdin.${total.isEmpty ? ' Bir dahakine!' : ' Kazandığın $total senin.'}');
    return Stack(children: [
      _CupDialog(
        width: 430,
        child: Row(children: [
          SizedBox(
            width: 128,
            height: 150,
            child: Center(
              child: passed
                  ? Living3D(pulse: _pulse, glow: const Color(0xFFFFC94D), child: Image.asset(champion ? kCupArt : 'assets/okx/road/coins_3.webp', height: champion ? 146 : 108))
                  : Opacity(opacity: .55, child: Image.asset(kCupArt, height: 120)),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              _DialogTitle(title),
              const SizedBox(height: 7),
              Text(text, style: const TextStyle(fontSize: 15, height: 1.35, fontWeight: FontWeight.w700, color: Night.text)),
              const SizedBox(height: 14),
              Row(children: [
                Expanded(child: NightButton(label: next != null ? 'Sonra' : 'Tamam', height: 42, onTap: () => Navigator.of(context).pop(false))),
                if (next != null || widget.tickets > 0) ...[
                  const SizedBox(width: 8),
                  Expanded(flex: 2, child: NightButton(label: next != null ? 'Devam et' : 'Yeniden gir (1 bilet)', style: NightButtonStyle.gold, height: 42, onTap: () => Navigator.of(context).pop(true))),
                ],
              ]),
            ]),
          ),
        ]),
      ),
      if (passed) Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: RoadConfetti(_rain)))),
    ]);
  }
}

class _CupDialog extends StatelessWidget {
  const _CupDialog({required this.child, required this.width});
  final Widget child;
  final double width;

  @override
  Widget build(BuildContext context) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(14),
        child: Container(
          width: width,
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
          decoration: BoxDecoration(
            gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF183A6B), Color(0xFF07162F)]),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Night.gold, width: 1.5),
          ),
          child: SingleChildScrollView(child: child),
        ),
      );
}

class _DialogTitle extends StatelessWidget {
  const _DialogTitle(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Text(text, style: const TextStyle(fontFamily: OkeyXFonts.classicSerif, fontWeight: FontWeight.w800, fontSize: 23, height: 1.15, color: Night.goldText));
}

/// Boğaz manzarası, altına doğru gece laciverti.
class _Bosphorus extends StatelessWidget {
  const _Bosphorus();

  @override
  Widget build(BuildContext context) => Stack(fit: StackFit.expand, children: [
        Image.asset('assets/okx/backgrounds/login_scene.webp', fit: BoxFit.cover, alignment: const Alignment(0, -.35), errorBuilder: (_, _, _) => const SizedBox.shrink()),
        const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xB3020C1D), Color(0x73041430), Color(0xF2020C1D)], stops: [0, .42, .92]))),
      ]);
}

class _TicketPill extends StatelessWidget {
  const _TicketPill({required this.count, required this.onTap});
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: '$count biletin var, bilet al',
        child: ExcludeSemantics(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: Container(
              height: 42,
              padding: const EdgeInsets.fromLTRB(8, 0, 6, 0),
              decoration: BoxDecoration(color: const Color(0xD9081B38), borderRadius: BorderRadius.circular(21), border: Border.all(color: const Color(0xA6E7BE70), width: 1.3)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Image.asset(kTicketArt, height: 34),
                const SizedBox(width: 6),
                Text(okxFormat(count), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: Night.goldText)),
                const SizedBox(width: 7),
                Container(width: 28, height: 28, decoration: const BoxDecoration(gradient: Night.goldFill, shape: BoxShape.circle), child: const Icon(Icons.add_rounded, size: 21, color: Night.ink)),
              ]),
            ),
          ),
        ),
      );
}

class _Round extends StatelessWidget {
  const _Round({required this.icon});
  final IconData icon;

  @override
  Widget build(BuildContext context) => Container(
        width: 24,
        height: 24,
        decoration: BoxDecoration(color: const Color(0xFF1F9A55), shape: BoxShape.circle, border: Border.all(color: Night.gold, width: 1.4)),
        child: Icon(icon, size: 16, color: Colors.white),
      );
}

class _Here extends StatelessWidget {
  const _Here();

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
        decoration: BoxDecoration(gradient: Night.goldFill, borderRadius: BorderRadius.circular(9), boxShadow: const [BoxShadow(color: Color(0x99000000), blurRadius: 5, offset: Offset(0, 2))]),
        child: const Text('Sıradaki', style: TextStyle(fontSize: 12.5, height: 1.3, fontWeight: FontWeight.w900, color: Night.ink)),
      );
}

/// Basamakları birleştiren ışıklı iz; geçilen bölüm altın, kalanı sönük.
class _Trail extends CustomPainter {
  _Trail(this.points, this.reached, this.pulse) : super(repaint: pulse);
  final List<Offset> points;
  final int reached;
  final Animation<double> pulse;

  @override
  void paint(Canvas canvas, Size size) {
    for (var i = 0; i + 1 < points.length; i++) {
      final a = points[i].translate(0, -26), b = points[i + 1].translate(0, -26);
      final lit = i < reached;
      for (var k = 0; k < 9; k++) {
        final t = (k + 1) / 10;
        final p = Offset.lerp(a, b, t)!.translate(0, -math.sin(t * math.pi) * 9);
        final wave = (math.sin((pulse.value * 3 - (i + t) * .5) * math.pi * 2) + 1) / 2;
        canvas.drawCircle(p, 2.1 + wave, Paint()..color = (lit ? const Color(0xFFFFD978) : Colors.white).withValues(alpha: lit ? .6 + .4 * wave : .18 + .30 * wave));
      }
    }
  }

  @override
  bool shouldRepaint(_Trail old) => old.reached != reached || old.points.length != points.length || (points.isNotEmpty && old.points.last != points.last);
}
