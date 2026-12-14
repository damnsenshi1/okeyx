import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:okeyx_mobile/features/tutorial/guided_tutorial.dart';
import 'package:okeyx_mobile/widgets/tile_widget.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _pump(WidgetTester t, String mode) async {
  // Yatay telefon: 800×360 mantıksal piksel.
  t.view.physicalSize = const Size(2400, 1080);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  // Lobideki gibi bir sayfanın üstüne açılır (kapanınca geri dönülecek yer olsun).
  final nav = GlobalKey<NavigatorState>();
  await t.pumpWidget(MaterialApp(navigatorKey: nav, home: const Scaffold(body: SizedBox())));
  unawaited(nav.currentState!.push(MaterialPageRoute<String>(builder: (_) => GuidedTutorialScreen(mode: mode, userId: 'test-user', sound: false))));
  await t.pump();
  await t.pump(const Duration(milliseconds: 500));
}

GuidedTutorialScreenState _st(WidgetTester t) => t.state(find.byType(GuidedTutorialScreen));

Future<void> _tap(WidgetTester t, String key) async {
  await t.tap(find.byKey(Key(key)));
  await t.pump(const Duration(milliseconds: 300));
}

Future<void> _drag(WidgetTester t, String tileId, String targetKey) async {
  final from = t.getCenter(find.byKey(Key('tut-tile-$tileId')));
  final to = t.getCenter(find.byKey(Key(targetKey)));
  final g = await t.startGesture(from);
  await t.pump(const Duration(milliseconds: 20));
  await g.moveBy(const Offset(0, -24));
  await t.pump(const Duration(milliseconds: 20));
  await g.moveTo(to);
  await t.pump(const Duration(milliseconds: 20));
  await g.up();
  await t.pump(const Duration(milliseconds: 300));
}

/// Bağımsız per doğrulayıcı (öğretici senaryolarının kurala uygunluğu için).
/// okeyFace: okeyin temsil ettiği taş; klasik: 12-13-1 geçerli.
bool _validMeld(List<GameTile> g, {required bool klasik}) {
  if (g.length < 3) return false;
  final real = g.where((t) => !t.isJoker).toList();
  final jokers = g.length - real.length;
  if (real.isEmpty) return true;
  final sameNumber = real.every((t) => t.number == real.first.number);
  if (sameNumber) {
    final colors = real.map((t) => t.colorIndex).toSet();
    return g.length <= 4 && colors.length == real.length;
  }
  if (real.map((t) => t.colorIndex).toSet().length != 1) return false;
  // Okeyler sırayla kendi yerlerinde: dizi sırası korunur.
  bool seq(List<int?> nums) {
    int? start;
    for (var i = 0; i < nums.length; i++) {
      final n = nums[i];
      if (n == null) continue;
      start ??= n - i;
      if (n != start + i) return false;
    }
    return start != null && start >= 1 && start + nums.length - 1 <= (klasik ? 14 : 13);
  }

  final nums = [for (final t in g) t.isJoker ? null : t.number];
  if (seq(nums)) return jokers <= 2;
  // Klasik: 1 en sonda 14 sayılabilir (12-13-1).
  if (klasik) return seq([for (final n in nums) n == 1 ? 14 : n]);
  return false;
}

List<List<GameTile>> _rackGroups(List<GameTile?> slots) {
  final out = <List<GameTile>>[];
  for (var row = 0; row < 2; row++) {
    var cur = <GameTile>[];
    for (var c = 0; c < tutRackCols; c++) {
      final t = slots[row * tutRackCols + c];
      if (t == null) {
        if (cur.isNotEmpty) out.add(cur);
        cur = <GameTile>[];
      } else {
        cur.add(t);
      }
    }
    if (cur.isNotEmpty) out.add(cur);
  }
  return out;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('101 öğreticisi baştan sona elle oynanır ve kurallara uygun biter', (t) async {
    await _pump(t, '101');
    final s = _st(t);
    expect(t.takeException(), isNull, reason: 'ekran 800×360 yatay telefonda taşmadan çizilmeli');
    expect(s.rackOpenScore, 76);

    await _tap(t, 'tut-indicator');
    expect(s.step, 1);
    await _tap(t, 'tut-deck');
    expect(s.step, 2);
    await _drag(t, 'y12', 'tut-slot-8');
    expect(s.step, 3);
    expect(s.rackOpenScore, 88);
    await _drag(t, 'b8', 'tut-slot-13');
    expect(s.step, 4);
    expect(s.rackOpenScore, 112, reason: '101 açılışı için 112 ≥ 101');

    await _tap(t, 'tut-open');
    expect(s.step, 5);
    expect(s.melds.length, 3);
    for (final m in s.melds) {
      expect(_validMeld(m, klasik: false), isTrue, reason: 'masaya inen per geçerli olmalı: ${m.map((x) => x.id)}');
    }
    expect(s.melds.fold<int>(0, (a, m) => a + m.fold<int>(0, (b, x) => b + x.number)), greaterThanOrEqualTo(101));

    await _drag(t, 'r9', 'tut-meld-0');
    expect(s.step, 6);
    expect(s.melds[0].map((x) => x.number).toList(), [9, 10, 11, 12, 13]);
    expect(_validMeld(s.melds[0], klasik: false), isTrue);

    await _drag(t, 'k2', 'tut-discard');
    expect(s.step, 7);
    expect(s.discarded?.id, 'k2');

    for (var i = 0; i < 3; i++) {
      await _tap(t, 'tut-next');
    }
    expect(s.done, isTrue);
    expect(find.byKey(const Key('tut-practice')), findsOneWidget);
    await _tap(t, 'tut-finish-close');
    expect(await TutorialProgress.seen('test-user', '101'), isTrue);
    expect(t.takeException(), isNull);
  });

  testWidgets('Klasik öğreticisi: okey, 12-13-1, çek, tamamla, bitir; son el geçerli', (t) async {
    await _pump(t, 'klasik');
    final s = _st(t);
    expect(t.takeException(), isNull);

    await _tap(t, 'tut-indicator');
    await _drag(t, 'okey', 'tut-slot-5');
    await _drag(t, 'r1', 'tut-slot-2');
    await _tap(t, 'tut-deck');
    await _drag(t, 'k13', 'tut-slot-14');
    expect(s.step, 5);
    await _drag(t, 'y2', 'tut-finish');
    expect(s.finished?.id, 'y2');

    // Bitişte ıstakada 14 taş kalır ve hepsi geçerli per (Klasik kuralı).
    final left = s.slots.whereType<GameTile>().toList();
    expect(left.length, 14);
    final groups = _rackGroups(s.slots);
    for (final g in groups) {
      expect(_validMeld(g, klasik: true), isTrue, reason: 'geçersiz per: ${g.map((x) => x.id)}');
    }
    expect(groups.fold<int>(0, (a, g) => a + g.length), 14);

    await _tap(t, 'tut-next');
    expect(s.done, isTrue);
    await _tap(t, 'tut-finish-close');
    expect(await TutorialProgress.seen('test-user', 'klasik'), isTrue);
    expect(t.takeException(), isNull);
  });

  testWidgets('ATLA öğreticiyi kapatır ve görüldü sayar', (t) async {
    await _pump(t, '101');
    expect(await TutorialProgress.seen('test-user', '101'), isFalse);
    await _tap(t, 'tut-skip');
    await t.pump(const Duration(milliseconds: 600)); // kapanma geçişi
    expect(await TutorialProgress.seen('test-user', '101'), isTrue);
    expect(find.byType(GuidedTutorialScreen), findsNothing);
  });

  testWidgets('yanlış yere bırakılan taş ilerletmez, ipucu gösterir', (t) async {
    await _pump(t, '101');
    final s = _st(t);
    await _tap(t, 'tut-indicator');
    await _tap(t, 'tut-deck');
    // Beklenen: sarı 12 → 8. yuva. Yanlış yuvaya bırak.
    await _drag(t, 'y12', 'tut-slot-4');
    expect(s.step, 2);
    expect(s.wrong, isNotNull);
    expect(s.slots[20]?.id, 'y12', reason: 'taş yerinde kalmalı');
    // Yanlış hedefe dokunmak da ilerletmez.
    await _tap(t, 'tut-indicator');
    expect(s.step, 2);
  });

  testWidgets('101 tarafında açılış için 101 sınırı: 88 iken SERİ AÇ çalışmaz', (t) async {
    await _pump(t, '101');
    final s = _st(t);
    await _tap(t, 'tut-indicator');
    await _tap(t, 'tut-deck');
    await _drag(t, 'y12', 'tut-slot-8');
    expect(s.rackOpenScore, 88);
    await _tap(t, 'tut-open');
    expect(s.melds, isEmpty);
    expect(s.step, 3);
  });
}
