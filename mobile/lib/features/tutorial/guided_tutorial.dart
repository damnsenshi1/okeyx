import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/app_theme.dart';
import '../../core/game_audio.dart';
import '../../widgets/okx_kit.dart';
import '../../widgets/tile_widget.dart';

/// Öğreticinin görülüp görülmediği (hesap başına, mod başına). Atlamak da
/// "görüldü" sayılır: bir daha kendiliğinden açılmaz, lobiden her zaman açılır.
class TutorialProgress {
  static String _key(String userId, String mode) => 'okeyx_tutorial_v2_${mode}_$userId';

  static Future<bool> seen(String userId, String mode) async {
    try {
      return (await SharedPreferences.getInstance()).getBool(_key(userId, mode)) ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> mark(String userId, String mode) async {
    try {
      await (await SharedPreferences.getInstance()).setBool(_key(userId, mode), true);
    } catch (_) {}
  }
}

/// Öğreticide renkler: TileWidget.numberColors sırası (kırmızı, mavi, siyah, sarı).
const tutRed = 0, tutBlue = 1, tutBlack = 2, tutYellow = 3;

GameTile tutTile(String id, int n, int c, {bool joker = false}) => GameTile(id: id, number: n, colorIndex: c, isJoker: joker);

enum TutAct { tap, drag, info }

/// Bir öğretici adımı. [target]: 'deck' | 'indicator' | 'open' | 'discard' |
/// 'finish' | 'slot:<i>' | 'meld:<i>'. Sürükleme adımında [tileId] taşınacak taş.
class TutStep {
  const TutStep(this.title, this.text, this.act, {this.target, this.tileId});
  final String title;
  final String text;
  final TutAct act;
  final String? target;
  final String? tileId;
}

/// Senaryo: başlangıç ıstakası, desteden gelecek taş, adımlar ve bilgi kartları.
class TutScript {
  const TutScript({
    required this.mode,
    required this.title,
    required this.indicator,
    required this.rack,
    required this.deckTile,
    required this.deckSlot,
    required this.steps,
    this.openTarget = 0,
    this.openMelds = const [],
  });
  final String mode; // '101' | 'klasik'
  final String title;
  final GameTile indicator;
  final List<GameTile?> rack; // 22 yuva: 0-10 üst sıra, 11-21 alt sıra
  final GameTile deckTile;
  final int deckSlot;
  final List<TutStep> steps;
  final int openTarget;
  /// SERİ AÇ'ta masaya inen perler (ıstaka yuva aralıkları).
  final List<List<int>> openMelds;
}

const int tutRackCols = 11;

/// 101 senaryosu. Gösterge mavi 6 → okey mavi 7.
/// Başlangıç: kırmızı 10-11-12-13 (46) + sarı 9-10-11 (30) = 76.
/// Desteden sarı 12 → 88, mavi 8 ile 8'li grup (24) → 112 ≥ 101: SERİ AÇ.
TutScript tutorial101() {
  final rack = List<GameTile?>.filled(22, null);
  rack[0] = tutTile('r10', 10, tutRed);
  rack[1] = tutTile('r11', 11, tutRed);
  rack[2] = tutTile('r12', 12, tutRed);
  rack[3] = tutTile('r13', 13, tutRed);
  rack[5] = tutTile('y9', 9, tutYellow);
  rack[6] = tutTile('y10', 10, tutYellow);
  rack[7] = tutTile('y11', 11, tutYellow);
  rack[11] = tutTile('k8', 8, tutBlack);
  rack[12] = tutTile('y8', 8, tutYellow);
  rack[15] = tutTile('k2', 2, tutBlack);
  rack[16] = tutTile('r9', 9, tutRed);
  rack[17] = tutTile('b3', 3, tutBlue);
  rack[18] = tutTile('b8', 8, tutBlue);
  return TutScript(
    mode: '101',
    title: '101 OKEY ÖĞRETİCİ',
    indicator: tutTile('ind', 6, tutBlue),
    rack: rack,
    deckTile: tutTile('y12', 12, tutYellow),
    deckSlot: 20,
    openTarget: 101,
    openMelds: const [
      [0, 1, 2, 3],
      [5, 6, 7, 8],
      [11, 12, 13],
    ],
    steps: const [
      TutStep('Gösterge ve okey', 'Ortadaki gösterge MAVİ 6. Bir fazlası, yani MAVİ 7 bu elin OKEY\'idir ve her taşın yerine geçer. Göstergeye dokun.', TutAct.tap, target: 'indicator'),
      TutStep('Taş çek', 'Sıra sende. Desteye dokunup bir taş çek.', TutAct.tap, target: 'deck'),
      TutStep('Seri diz', 'Aynı renkte art arda en az 3 taş SERİ olur. Sarı 12\'yi sarı 9-10-11\'in yanına sürükle.', TutAct.drag, target: 'slot:8', tileId: 'y12'),
      TutStep('Grup diz', 'Aynı sayıda, FARKLI renkte 3 ya da 4 taş GRUP olur. Mavi 8\'i diğer 8\'lerin yanına sürükle.', TutAct.drag, target: 'slot:13', tileId: 'b8'),
      TutStep('101 ile aç', 'Dizdiğin perlerin toplamı 101\'i geçti (112). SERİ AÇ\'a basıp perlerini masaya indir.', TutAct.tap, target: 'open'),
      TutStep('İşle', 'Açtıktan sonra masadaki perlere taş ekleyebilirsin. Kırmızı 9\'u masadaki kırmızı 10-11-12-13\'e sürükle.', TutAct.drag, target: 'meld:0', tileId: 'r9'),
      TutStep('Taş at', 'Her tur sonunda bir taş atarsın. Siyah 2\'yi atma yerine sürükle.', TutAct.drag, target: 'discard', tileId: 'k2'),
      TutStep('Çiftle açmak', 'Seri yerine en az 5 ÇİFT (aynı renk, aynı sayı) ile de açabilirsin. Çift açtıysan el sonunda elindeki taşların toplamı iki katı yazılır.', TutAct.info),
      TutStep('Dikkat: cezalar', 'Masadaki bir pere işlenebilecek taşı ya da okeyi atarsan +101 ceza yazılır. Soldan aldığın taşı o tur kullanamazsan da +101. 99 ya da 100 ile açılmaz; 101\'de 12-13-1 seri sayılmaz.', TutAct.info),
      TutStep('El sonu puanları', 'Eli bitiren −202 yazar, okeyle bitirirse −404. Açmamış rakip +202 (okeyle bitişte +404) yazar. Açmış rakip elinde kalan taşların toplamını yazar. Maç sonunda en düşük puan kazanır.', TutAct.info),
    ],
  );
}

/// Klasik Okey senaryosu. Gösterge sarı 3 → okey sarı 4.
TutScript tutorialKlasik() {
  // Üst sıra: kırmızı 12-13 _ | mavi 4 _ 6 | kırmızı 1, okey, sarı 2
  // Alt sıra: siyah 10-11-12 _ | 9'lu grup | (çekilen taş 20'ye gelir)
  final rack = List<GameTile?>.filled(22, null);
  rack[0] = tutTile('r12', 12, tutRed);
  rack[1] = tutTile('r13', 13, tutRed);
  rack[4] = tutTile('b4', 4, tutBlue);
  rack[6] = tutTile('b6', 6, tutBlue);
  rack[8] = tutTile('r1', 1, tutRed);
  rack[9] = tutTile('okey', 4, tutYellow, joker: true);
  rack[10] = tutTile('y2', 2, tutYellow);
  rack[11] = tutTile('k10', 10, tutBlack);
  rack[12] = tutTile('k11', 11, tutBlack);
  rack[13] = tutTile('k12', 12, tutBlack);
  rack[16] = tutTile('r9', 9, tutRed);
  rack[17] = tutTile('k9', 9, tutBlack);
  rack[18] = tutTile('b9', 9, tutBlue);
  rack[19] = tutTile('y9', 9, tutYellow);
  return TutScript(
    mode: 'klasik',
    title: 'KLASİK OKEY ÖĞRETİCİ',
    indicator: tutTile('ind', 3, tutYellow),
    rack: rack,
    deckTile: tutTile('k13', 13, tutBlack),
    deckSlot: 20,
    steps: const [
      TutStep('Gösterge ve okey', 'Klasik Okey\'de 14 taşla oynanır, masaya açma yoktur. Gösterge SARI 3, okey SARI 4: her taşın yerine geçer. Göstergeye dokun.', TutAct.tap, target: 'indicator'),
      TutStep('Okeyi kullan', 'Okey (sarı 4) mavi 5\'in yerine geçebilir. Okeyi mavi 4 ile mavi 6\'nın arasına sürükle.', TutAct.drag, target: 'slot:5', tileId: 'okey'),
      TutStep('12-13-1', 'Klasik Okey\'de 1, 13\'ün arkasına konabilir. Kırmızı 1\'i kırmızı 12-13\'ün yanına sürükle.', TutAct.drag, target: 'slot:2', tileId: 'r1'),
      TutStep('Taş çek', 'Sıra sende. Desteye dokunup bir taş çek.', TutAct.tap, target: 'deck'),
      TutStep('Serini tamamla', 'Siyah 13\'ü siyah 10-11-12\'nin yanına sürükle.', TutAct.drag, target: 'slot:14', tileId: 'k13'),
      TutStep('Bitir', 'Elindeki 14 taşın tamamı per oldu. Artan 15. taşı (sarı 2) ortadaki BİTİR alanına sürükle.', TutAct.drag, target: 'finish', tileId: 'y2'),
      TutStep('7 çift ile de bitir', '14 taşın 7 çift (aynı renk, aynı sayı) olursa da bitirebilirsin. Okeyi atarak ya da çiftle bitirmek kazancı katlar.', TutAct.info),
    ],
  );
}

/// Elle oynanan öğretici (101 Okey Plus tarzı): senaryolu bir el, ekranda el
/// işareti neye dokunulacağını / neyin nereye sürükleneceğini gösterir.
/// Sunucuya bağlanmaz. Sağ üstte her zaman ATLA.
class GuidedTutorialScreen extends StatefulWidget {
  const GuidedTutorialScreen({super.key, required this.mode, required this.userId, this.onPractice, this.sound = true});
  final String mode; // '101' | 'klasik'
  final String userId;
  final VoidCallback? onPractice;
  final bool sound;

  @override
  State<GuidedTutorialScreen> createState() => GuidedTutorialScreenState();
}

class GuidedTutorialScreenState extends State<GuidedTutorialScreen> with SingleTickerProviderStateMixin {
  late final TutScript script = widget.mode == 'klasik' ? tutorialKlasik() : tutorial101();
  late final List<GameTile?> slots = List<GameTile?>.from(script.rack);
  final List<List<GameTile>> melds = [];
  GameTile? discarded;
  GameTile? finished;
  bool deckDrawn = false;
  bool indicatorSeen = false;
  int step = 0;
  bool done = false;
  String? wrong;
  Timer? _wrongTimer;

  final Map<String, GlobalKey> _keys = {};
  final GlobalKey _rootKey = GlobalKey();
  late final AnimationController _hand = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..repeat();
  Rect? _from;
  Rect? _to;

  GlobalKey keyFor(String name) => _keys.putIfAbsent(name, () => GlobalKey(debugLabel: name));
  TutStep? get current => done || step >= script.steps.length ? null : script.steps[step];

  /// 101: ıstakada geçerli dizili perlerin toplamı (açılış sayacı).
  int get rackOpenScore {
    var total = 0;
    for (var row = 0; row < 2; row++) {
      var run = <GameTile>[];
      void flush() {
        if (run.length >= 3 && _validMeld(run)) total += run.fold<int>(0, (a, t) => a + t.number);
        run = <GameTile>[];
      }

      for (var c = 0; c < tutRackCols; c++) {
        final t = slots[row * tutRackCols + c];
        if (t == null) {
          flush();
        } else {
          run.add(t);
        }
      }
      flush();
    }
    return total;
  }

  static bool _validMeld(List<GameTile> g) {
    final sameNumber = g.every((t) => t.number == g.first.number);
    final colors = g.map((t) => t.colorIndex).toSet();
    if (sameNumber) return g.length <= 4 && colors.length == g.length;
    if (colors.length != 1) return false;
    for (var i = 1; i < g.length; i++) {
      if (g[i].number != g[i - 1].number + 1) return false;
    }
    return true;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
  }

  @override
  void dispose() {
    _hand.dispose();
    _wrongTimer?.cancel();
    super.dispose();
  }

  Rect? _rectOf(String name) {
    final ctx = _keys[name]?.currentContext;
    final root = _rootKey.currentContext?.findRenderObject();
    final box = ctx?.findRenderObject();
    if (box is! RenderBox || root is! RenderBox || !box.attached || !box.hasSize) return null;
    final o = root.globalToLocal(box.localToGlobal(Offset.zero));
    return o & box.size;
  }

  void _measure() {
    if (!mounted) return;
    final s = current;
    Rect? from, to;
    if (s != null && s.act != TutAct.info) {
      to = _rectOf(s.target!);
      if (s.act == TutAct.drag) from = _rectOf('tile:${s.tileId}');
    }
    if (from != _from || to != _to) {
      setState(() {
        _from = from;
        _to = to;
      });
    }
  }

  void _sfx(String name, [double v = .7]) {
    if (widget.sound) unawaited(GameAudio.sfx(name, enabled: true, volume: v));
  }

  void _advance() {
    setState(() {
      step++;
      wrong = null;
      if (step >= script.steps.length) done = true;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
  }

  void _hint(String text) {
    _wrongTimer?.cancel();
    setState(() => wrong = text);
    _wrongTimer = Timer(const Duration(milliseconds: 1600), () {
      if (mounted) setState(() => wrong = null);
    });
  }

  /// Dokunma hedefleri: yalnız bu adımın hedefi ilerletir.
  void tap(String target) {
    final s = current;
    if (s == null || s.act != TutAct.tap || s.target != target) {
      if (s != null && s.act != TutAct.info) _hint('Parlayan yeri takip et');
      return;
    }
    switch (target) {
      case 'indicator':
        indicatorSeen = true;
        _sfx('tile_pick', .5);
      case 'deck':
        deckDrawn = true;
        slots[script.deckSlot] = script.deckTile;
        _sfx('tile_drop', .8);
      case 'open':
        for (final range in script.openMelds) {
          melds.add([for (final i in range) slots[i]!]);
          for (final i in range) {
            slots[i] = null;
          }
        }
        _sfx('hot_draw', .6);
    }
    _advance();
  }

  /// Sürükleme hedefleri: doğru taş doğru yere bırakılınca ilerler.
  bool accepts(String target, String tileId) {
    final s = current;
    return s != null && s.act == TutAct.drag && s.target == target && s.tileId == tileId;
  }

  void drop(String target, String tileId) {
    if (!accepts(target, tileId)) {
      _hint('Taşı parlayan yere bırak');
      return;
    }
    final from = slots.indexWhere((t) => t?.id == tileId);
    final tile = slots[from]!;
    slots[from] = null;
    if (target.startsWith('slot:')) {
      slots[int.parse(target.substring(5))] = tile;
    } else if (target.startsWith('meld:')) {
      final m = melds[int.parse(target.substring(5))];
      if (tile.number < m.first.number) {
        m.insert(0, tile);
      } else {
        m.add(tile);
      }
    } else if (target == 'discard') {
      discarded = tile;
    } else if (target == 'finish') {
      finished = tile.copyWith(faceDown: true);
    }
    _sfx('tile_drop', .85);
    _advance();
  }

  Future<void> _close({bool practice = false}) async {
    await TutorialProgress.mark(widget.userId, script.mode);
    if (!mounted) return;
    Navigator.of(context).pop(practice ? 'practice' : 'done');
    if (practice) widget.onPractice?.call();
  }

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
    return Scaffold(
      backgroundColor: const Color(0xFF2A1208),
      body: SafeArea(
        child: LayoutBuilder(builder: (context, c) {
          // Taş boyu hem genişliğe (11 yuva) hem yüksekliğe göre: üst çubuk + açıklama +
          // sayaç ≈170 px sabit, kalan yükseklik ıstakanın 2 sırası ve masa alanına bölünür.
          final tw = math.min((c.maxWidth - 40) / (tutRackCols + .6), (c.maxHeight - 215) / 4.2).clamp(18.0, 64.0).toDouble();
          return Stack(key: _rootKey, children: [
            Positioned.fill(
              child: DecoratedBox(
                decoration: const BoxDecoration(
                  gradient: RadialGradient(center: Alignment(0, -.2), radius: 1.1, colors: [Color(0xFFB4521A), Color(0xFF6A2A0C)]),
                ),
              ),
            ),
            Column(children: [
              _topBar(),
              _banner(),
              Expanded(child: _tableArea(tw)),
              if (script.mode == '101') _openRow(),
              _rack(tw),
              const SizedBox(height: 6),
            ]),
            if (!done && current?.act != TutAct.info && _to != null) _handPointer(),
            if (current?.act == TutAct.info) _infoCard(current!),
            if (done) _doneCard(),
          ]);
        }),
      ),
    );
  }

  Widget _topBar() => Padding(
        padding: const EdgeInsets.fromLTRB(14, 6, 8, 0),
        child: Row(children: [
          const Icon(Icons.school_rounded, color: OkeyXColors.gold, size: 20),
          const SizedBox(width: 8),
          Text(script.title, style: const TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1.2, color: OkeyXColors.gold)),
          const SizedBox(width: 14),
          Expanded(
            child: Row(children: [
              for (var i = 0; i < script.steps.length; i++)
                Container(
                  width: 18,
                  height: 5,
                  margin: const EdgeInsets.only(right: 4),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(3),
                    color: i < step || done ? const Color(0xFF3CCF8E) : (i == step ? OkeyXColors.gold : const Color(0x40FFFFFF)),
                  ),
                ),
            ]),
          ),
          TextButton(
            key: const Key('tut-skip'),
            onPressed: () => unawaited(_close()),
            child: const Text('ATLA', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1.2, color: Colors.white70)),
          ),
        ]),
      );

  Widget _banner() {
    final s = current;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 200),
      child: Container(
        key: ValueKey('banner-$step-$done-$wrong'),
        margin: const EdgeInsets.fromLTRB(14, 4, 14, 6),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: const Color(0xE61E1440),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: wrong != null ? const Color(0xFFFF6B6B) : const Color(0xFFC9973F)),
        ),
        child: Row(children: [
          Text(done ? 'TAMAM' : '${step + 1}/${script.steps.length}', style: const TextStyle(fontWeight: FontWeight.w900, color: OkeyXColors.gold)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              wrong ?? (done ? 'Öğretici bitti!' : '${s!.title}: ${s.text}'),
              key: const Key('tut-banner'),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, height: 1.3, fontWeight: FontWeight.w700, color: wrong != null ? const Color(0xFFFFB3B3) : Colors.white),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _glow({required bool on, required Widget child}) => AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          boxShadow: on ? const [BoxShadow(color: Color(0xAA5DF2A6), blurRadius: 16, spreadRadius: 1)] : null,
        ),
        child: child,
      );

  bool _isTarget(String name) => current?.target == name && current?.act != TutAct.info;

  Widget _tile(GameTile t, double tw) => SizedBox(width: tw, height: tw * 1.42, child: TileWidget(tile: t));

  Widget _tableArea(double tw) {
    final small = tw * .72;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: const Color(0xC7142A4A),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0x8CC9973F), width: 1.4),
            ),
            child: script.mode == 'klasik'
                ? Center(
                    child: Text('Klasik Okey\'de masaya per açılmaz.\nElindeki 14 taşı diz, son taşla bitir.',
                        textAlign: TextAlign.center, style: TextStyle(color: Colors.white.withValues(alpha: .7), fontWeight: FontWeight.w700)),
                  )
                : LayoutBuilder(builder: (context, bc) => FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.topLeft,
                    child: SizedBox(width: bc.maxWidth, child: Wrap(spacing: 10, runSpacing: 8, children: [
                    for (var i = 0; i < melds.length; i++)
                      DragTarget<String>(
                        key: keyFor('meld:$i'),
                        onWillAcceptWithDetails: (d) => true,
                        onAcceptWithDetails: (d) => drop('meld:$i', d.data),
                        builder: (context, cand, _) => _glow(
                          on: _isTarget('meld:$i'),
                          child: Container(
                            key: Key('tut-meld-$i'),
                            padding: const EdgeInsets.all(3),
                            decoration: BoxDecoration(color: const Color(0x2E000000), borderRadius: BorderRadius.circular(8)),
                            child: Row(mainAxisSize: MainAxisSize.min, children: [
                              for (final t in melds[i]) Padding(padding: const EdgeInsets.only(right: 1.5), child: _tile(t, small)),
                            ]),
                          ),
                        ),
                      ),
                  ])))),
          ),
        ),
        const SizedBox(width: 12),
        // Gösterge + deste + atma alanı: alan dar kalırsa birlikte küçülür (taşmaz).
        FittedBox(fit: BoxFit.scaleDown, child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          Row(mainAxisSize: MainAxisSize.min, children: [
            Column(mainAxisSize: MainAxisSize.min, children: [
              GestureDetector(
                key: keyFor('indicator'),
                onTap: () => tap('indicator'),
                child: _glow(on: _isTarget('indicator'), child: KeyedSubtree(key: const Key('tut-indicator'), child: _tile(script.indicator, tw * .9))),
              ),
              const SizedBox(height: 3),
              Text(indicatorSeen ? 'OKEY: ${_okeyName()}' : 'GÖSTERGE', style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w900, letterSpacing: 1, color: Color(0xFFFFE3A0))),
            ]),
            const SizedBox(width: 12),
            Column(mainAxisSize: MainAxisSize.min, children: [
              GestureDetector(
                key: keyFor('deck'),
                onTap: () => tap('deck'),
                child: _glow(
                  on: _isTarget('deck'),
                  child: KeyedSubtree(
                    key: const Key('tut-deck'),
                    child: _tile(const GameTile(id: 'deck', number: 1, colorIndex: 2, faceDown: true), tw * .9),
                  ),
                ),
              ),
              const SizedBox(height: 3),
              const Text('DESTE', style: TextStyle(fontSize: 9, fontWeight: FontWeight.w900, letterSpacing: 1, color: Color(0xFFFFE3A0))),
            ]),
          ]),
          const SizedBox(width: 12),
          _dropZone(script.mode == 'klasik' ? 'finish' : 'discard', tw),
        ])),
      ]),
    );
  }

  String _okeyName() {
    final i = script.indicator;
    const names = ['KIRMIZI', 'MAVİ', 'SİYAH', 'SARI'];
    return '${names[i.colorIndex]} ${i.number >= 13 ? 1 : i.number + 1}';
  }

  Widget _dropZone(String name, double tw) {
    final shown = name == 'finish' ? finished : discarded;
    return DragTarget<String>(
      key: keyFor(name),
      onWillAcceptWithDetails: (d) => true,
      onAcceptWithDetails: (d) => drop(name, d.data),
      builder: (context, cand, _) => _glow(
        on: _isTarget(name),
        child: AnimatedScale(
          scale: cand.isNotEmpty ? 1.08 : 1,
          duration: const Duration(milliseconds: 120),
          child: Container(
            key: Key('tut-$name'),
            width: tw * 1.4,
            height: tw * 1.6,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: const Color(0x33000000),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0x99FFE3A0), width: 1.2),
            ),
            child: shown != null ? _tile(shown, tw) : Text(name == 'finish' ? 'BİTİR' : 'AT', style: const TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1.4, color: Color(0xFFFFE3A0))),
          ),
        ),
      ),
    );
  }

  Widget _openRow() {
    final score = rackOpenScore;
    final ready = score >= script.openTarget;
    final opened = melds.isNotEmpty;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 4),
      child: Row(children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(color: const Color(0xF2160E2B), borderRadius: BorderRadius.circular(10), border: Border.all(color: ready ? const Color(0xFF3CCF8E) : const Color(0xCCD9A94A))),
          child: Text(opened ? 'AÇTIN • 112' : '$score / ${script.openTarget}',
              key: const Key('tut-score'), style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16, color: ready || opened ? const Color(0xFF3CCF8E) : const Color(0xFFFFE3A0))),
        ),
        const Spacer(),
        if (!opened)
          KeyedSubtree(
            key: keyFor('open'),
            child: _glow(
              on: _isTarget('open'),
              child: OkxButton.green(key: const Key('tut-open'), label: 'SERİ AÇ', icon: Icons.layers_rounded, height: 38, onTap: ready ? () => tap('open') : null),
            ),
          ),
      ]),
    );
  }

  Widget _rack(double tw) {
    final th = tw * 1.42;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 14),
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
      decoration: BoxDecoration(
        gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF8A4A1E), Color(0xFF5E2E10)]),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFC9973F), width: 1.4),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        for (var row = 0; row < 2; row++)
          Padding(
            padding: EdgeInsets.only(top: row == 0 ? 0 : 6),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              for (var c = 0; c < tutRackCols; c++) _slot(row * tutRackCols + c, tw, th),
            ]),
          ),
      ]),
    );
  }

  Widget _slot(int i, double tw, double th) {
    final t = slots[i];
    final name = 'slot:$i';
    return DragTarget<String>(
      key: keyFor(name),
      onWillAcceptWithDetails: (d) => true,
      onAcceptWithDetails: (d) => drop(name, d.data),
      builder: (context, cand, _) => Container(
        key: Key('tut-slot-$i'),
        width: tw + 2,
        height: th,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(6),
          boxShadow: _isTarget(name) ? const [BoxShadow(color: Color(0x885DF2A6), blurRadius: 12)] : null,
          border: _isTarget(name) ? Border.all(color: const Color(0xFF5DF2A6), width: 1.4) : null,
        ),
        child: t == null
            ? null
            : Draggable<String>(
                key: keyFor('tile:${t.id}'),
                data: t.id,
                maxSimultaneousDrags: 1,
                dragAnchorStrategy: (d, ctx, p) => Offset(tw / 2, th * .92),
                feedback: Material(
                  color: Colors.transparent,
                  child: Container(
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(6), boxShadow: const [BoxShadow(color: Color(0x47000000), blurRadius: 8, offset: Offset(0, 5))]),
                    child: _tile(t, tw),
                  ),
                ),
                childWhenDragging: const SizedBox.shrink(),
                child: KeyedSubtree(key: Key('tut-tile-${t.id}'), child: _tile(t, tw)),
              ),
      ),
    );
  }

  Widget _handPointer() => IgnorePointer(
        child: AnimatedBuilder(
          animation: _hand,
          builder: (context, _) {
            final to = _to!;
            final v = _hand.value;
            Offset p;
            if (_from != null) {
              final e = Curves.easeInOut.transform((v / .75).clamp(0.0, 1.0));
              p = Offset.lerp(_from!.center, to.center, e)!;
            } else {
              p = to.center + Offset(0, -8 * math.sin(v * math.pi * 2).abs());
            }
            return Stack(children: [
              Positioned(
                left: p.dx - 6,
                top: p.dy - 2,
                child: Opacity(
                  opacity: _from != null && v > .9 ? (1 - (v - .9) * 10) : 1,
                  child: const Icon(Icons.touch_app_rounded, size: 40, color: Colors.white, shadows: [Shadow(color: Color(0xCC000000), blurRadius: 8)]),
                ),
              ),
            ]);
          },
        ),
      );

  Widget _card({required String title, required String text, required List<Widget> actions}) => Positioned.fill(
        child: ColoredBox(
          color: const Color(0x99000000),
          child: Center(
            child: Container(
              constraints: const BoxConstraints(maxWidth: 520),
              margin: const EdgeInsets.all(16),
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 14),
              decoration: BoxDecoration(color: const Color(0xF21E1440), borderRadius: BorderRadius.circular(18), border: Border.all(color: OkeyXColors.gold)),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: OkeyXColors.gold)),
                const SizedBox(height: 8),
                Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 14, height: 1.4, fontWeight: FontWeight.w600)),
                const SizedBox(height: 14),
                Wrap(spacing: 10, runSpacing: 8, alignment: WrapAlignment.center, children: actions),
              ]),
            ),
          ),
        ),
      );

  Widget _infoCard(TutStep s) => _card(title: s.title, text: s.text, actions: [
        OkxButton(key: const Key('tut-next'), label: 'DEVAM', icon: Icons.arrow_forward_rounded, height: 40, onTap: _advance),
      ]);

  Widget _doneCard() => _card(
        title: 'Hazırsın!',
        text: script.mode == 'klasik'
            ? 'Klasik Okey\'in temelini öğrendin. Şimdi bahissiz antrenman masasında dene.'
            : '101 Okey\'in temelini öğrendin. Şimdi bahissiz antrenman masasında dene.',
        actions: [
          OkxButton(key: const Key('tut-practice'), label: 'ANTRENMANA BAŞLA', icon: Icons.play_arrow_rounded, height: 42, onTap: () => unawaited(_close(practice: true))),
          OkxButton.ghost(key: const Key('tut-finish-close'), label: 'LOBİYE DÖN', height: 42, onTap: () => unawaited(_close())),
        ],
      );
}

/// Öğretici seçimi (lobi "Öğretici Masa" ve ilk giriş). Dönüş: '101' | 'klasik' | 'cards' | null.
Future<String?> showTutorialChooser(BuildContext context, {bool firstRun = false}) => showModalBottomSheet<String>(
      context: context,
      backgroundColor: const Color(0xF21E1440),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 12),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(firstRun ? 'Hangi oyunu öğrenmek istersin?' : 'ÖĞRETİCİ MASA',
                textAlign: TextAlign.center, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: OkeyXColors.gold)),
            const SizedBox(height: 12),
            OkxButton(key: const Key('choose-101'), label: '101 OKEY • 2 dk', icon: Icons.layers_rounded, height: 46, onTap: () => Navigator.of(context).pop('101')),
            const SizedBox(height: 8),
            OkxButton.green(key: const Key('choose-klasik'), label: 'KLASİK OKEY • 1 dk', icon: Icons.grid_view_rounded, height: 46, onTap: () => Navigator.of(context).pop('klasik')),
            const SizedBox(height: 8),
            OkxButton.ghost(key: const Key('choose-cards'), label: firstRun ? 'ATLA' : 'KURAL KARTLARI', height: 42, onTap: () => Navigator.of(context).pop(firstRun ? null : 'cards')),
          ]),
        ),
      ),
    );
