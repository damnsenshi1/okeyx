// Oyun masasının tamamı gerçek ekran koduyla çizilir (sunucusuz, örnek durum).
// Taş dizilimi simetrisi ve taşma burada denetlenir; OKEYX_GOLDENS ile görüntü alınır.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:okeyx_mobile/features/auth/profile_repository.dart';
import 'package:okeyx_mobile/features/table/table_screen.dart';
import 'package:okeyx_mobile/widgets/real_rack.dart';
import 'package:okeyx_mobile/widgets/tile_widget.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _profile = PlayerProfile(userId: 'ornek-oyuncu', displayName: 'Furkan', avatarUrl: null, avatarSeed: null, isGuest: false, level: 26, xp: 0, rating: 1000, coins: 1400000, diamonds: 0, gamesPlayed: 1, wins: 1);

Future<void> _fonts() async {
  for (final f in const [('NunitoBlack', 'assets/fonts/NunitoBlack.ttf'), ('Nunito', 'assets/fonts/Nunito-800.ttf'), ('Fraunces', 'assets/fonts/Fraunces-700.ttf')]) {
    await (FontLoader(f.$1)..addFont(rootBundle.load(f.$2))).load();
  }
  final root = Platform.environment['FLUTTER_ROOT'];
  final icons = root == null ? null : File('$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  if (icons != null && icons.existsSync()) {
    await (FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())))).load();
  }
}

Map<String, dynamic> _state({Map<String, String> loadout = const {}}) {
  final s = Map<String, dynamic>.from(jsonDecode(File('test/fixtures/masa_ornek.json').readAsStringSync()) as Map);
  s['server_time_ms'] = DateTime.now().millisecondsSinceEpoch;
  s['turn_deadline_ms'] = DateTime.now().millisecondsSinceEpoch + 30000;
  if (loadout.isNotEmpty) {
    final players = (s['players'] as List).map((p) => Map<String, dynamic>.from(p as Map)).toList();
    final me = players.firstWhere((p) => p['seat'] == 0);
    me['loadout'] = {...Map<String, dynamic>.from(me['loadout'] as Map? ?? const {}), ...loadout};
    s['players'] = players;
  }
  return s;
}

void main() {
  final goldens = Platform.environment.containsKey('OKEYX_GOLDENS');
  for (final (name, size, dpr, loadout) in const [
    ('masa_yeni_2400x1080', Size(800, 360), 3.0, <String, String>{}),
    ('masa_yeni_dar', Size(640, 360), 2.0, <String, String>{}),
    ('masa_yeni_tablet', Size(1024, 768), 1.5, <String, String>{}),
    ('masa_yeni_kaplamali', Size(800, 360), 3.0, {'cloth': 'cloth_yildizli_gece', 'rack': 'rack_royal', 'tiles': 'tiles_royal'}),
  ]) {
    testWidgets('$name taşmadan çizilir ve taşlar simetrik dizilir', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await _fonts();
      tester.view.physicalSize = size * dpr;
      tester.view.devicePixelRatio = dpr;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(fontFamily: 'Nunito', brightness: Brightness.dark),
        home: TableScreen(profile: _profile, preferences: const UserPreferences(), debugState: _state(loadout: loadout)),
      ));
      for (var i = 0; i < 12; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
        await tester.pump(const Duration(milliseconds: 500));
      }
      if (goldens) await expectLater(find.byType(TableScreen), matchesGoldenFile('goldens/$name.png'));
      expect(tester.takeException(), isNull);

      final rack = find.byType(RealRack);
      final rects = [
        for (final e in find.descendant(of: rack, matching: find.byType(TileWidget)).evaluate()) tester.getRect(find.byElementPredicate((x) => x == e)),
      ]..sort((a, b) => a.left.compareTo(b.left));
      expect(rects.length, 22);
      final rackRect = tester.getRect(rack);
      final top = rects.where((r) => r.center.dy < rackRect.center.dy).toList();
      final bottom = rects.where((r) => r.center.dy >= rackRect.center.dy).toList();
      // İki sıra aynı hizadan başlar.
      expect(top.first.left, moreOrLessEquals(bottom.first.left, epsilon: .6));
      for (final row in [top, bottom]) {
        final steps = [for (var i = 1; i < row.length; i++) row[i].left - row[i - 1].left];
        final step = steps.reduce((a, b) => a < b ? a : b);
        for (final s in steps) {
          // Yan yana taşlar eşit aralıkta; gruplar arası tam yarım taş boşluk.
          expect((s - step).abs() < .6 || (s - step * 1.5).abs() < .6, isTrue, reason: 'adım $s, taş aralığı $step');
        }
        // Taş sıranın dikey ortasında: ıstakadan taşmaz.
        expect(row.every((r) => r.top >= rackRect.top - .5 && r.bottom <= rackRect.bottom + .5), isTrue);
      }

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 20));
    });
  }

  // Sahip bildirimi 26.12.2026: atılan taşın "izi" eski yerde çiziliyordu.
  // Her karede taşın yalnız bir kopyası olur ve gerçek yığına iner.
  for (final (seat, name) in const [(1, 'sağ'), (2, 'karşı'), (3, 'sol')]) {
    testWidgets('$name oyuncunun attığı taş tek uçuşla kendi yığınına iner', (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(2400, 1080);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      Widget app(Map<String, dynamic> state) => MaterialApp(
            theme: ThemeData(brightness: Brightness.dark),
            home: TableScreen(profile: _profile, preferences: const UserPreferences(), debugState: state),
          );
      Map<String, dynamic> event(int seq, String type) => {'seq': seq, 'type': type, 'seat': seat, 'message': '', 'data': <String, dynamic>{}};
      Finder tile(String id) => find.byWidgetPredicate((w) => w is TileWidget && w.tile.id == id);
      Finder back() => find.byWidgetPredicate((w) => w is TileWidget && const {'fx-back', 'fly-back'}.contains(w.tile.id));

      final first = _state()..['last_event'] = event(1, 'x');
      await tester.pumpWidget(app(first));
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 500));
      }
      final old = '${((first['discards'] as Map)['$seat'] as Map)['id']}';
      expect(tile(old), findsOneWidget);
      final pile = tester.getCenter(tile(old));

      // Desteden çeker: en çok bir kapalı taş uçar.
      final draw = _state()
        ..['state_version'] = 4
        ..['last_event'] = event(2, 'draw_stock');
      await tester.pumpWidget(app(draw));
      var flew = 0;
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 25));
        final n = back().evaluate().length;
        expect(n, lessThanOrEqualTo(1));
        flew += n;
      }
      expect(flew, greaterThan(0));
      expect(back(), findsNothing);

      // Atar: taşın iki kopyası hiçbir karede birlikte görünmez.
      final next = _state();
      final thrown = {'id': 'black-9-test', 'n': 9, 'c': 'black', 'joker': false, 'fake': false, 'star': false};
      next['state_version'] = 5;
      next['last_event'] = event(3, 'discard');
      next['discards'] = {...Map<String, dynamic>.from(next['discards'] as Map), '$seat': thrown};
      final trails = Map<String, dynamic>.from(next['discard_trails'] as Map);
      trails['$seat'] = [...trails['$seat'] as List, thrown];
      next['discard_trails'] = trails;
      await tester.pumpWidget(app(next));
      var seen = 0;
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        final n = tile('black-9-test').evaluate().length;
        expect(n, lessThanOrEqualTo(1), reason: 'kare $i');
        seen += n;
      }
      expect(seen, greaterThan(0));
      expect((tester.getCenter(tile('black-9-test')) - pile).distance, lessThan(12));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 20));
    });
  }

  // Sahip bildirimi 29.12.2026: "sağdan taşımı alıyorlar, açtıktan sonra görüyorum".
  testWidgets('attığım taş alınınca yerden kalkar ve ALDI yazar; alıp hemen açsa da', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(2400, 1080);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    Widget app(Map<String, dynamic> state) => MaterialApp(theme: ThemeData(brightness: Brightness.dark), home: TableScreen(profile: _profile, preferences: const UserPreferences(), debugState: state));
    final mine = {'id': 'black-9-test', 'n': 9, 'c': 'black', 'joker': false, 'fake': false, 'star': false};
    final first = _state();
    first['last_event'] = {'seq': 1, 'type': 'discard', 'seat': 0, 'message': '', 'data': <String, dynamic>{}};
    first['discards'] = {...Map<String, dynamic>.from(first['discards'] as Map), '0': mine};
    first['discard_trails'] = {...Map<String, dynamic>.from(first['discard_trails'] as Map), '0': [mine]};
    await tester.pumpWidget(app(first));
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
    Finder tile() => find.byWidgetPredicate((w) => w is TileWidget && w.tile.id == 'black-9-test');
    expect(tile(), findsOneWidget);
    final pile = tester.getCenter(tile());

    // Sunucu "aldı" ve "açtı" olaylarını tek yayında gönderir: son olay açılıştır.
    final next = _state();
    final took = {'seq': 2, 'type': 'take_left', 'seat': 1, 'message': '', 'data': <String, dynamic>{}};
    final opened = {'seq': 3, 'type': 'opened', 'seat': 1, 'message': '', 'data': {'mode': 'series', 'value': 105}};
    next['state_version'] = 9;
    next['events'] = [took, opened];
    next['last_event'] = opened;
    next['discards'] = Map<String, dynamic>.from(next['discards'] as Map)..remove('0');
    next['discard_trails'] = {...Map<String, dynamic>.from(next['discard_trails'] as Map), '0': <dynamic>[]};
    await tester.pumpWidget(app(next));
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.text('ALDI'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 600));
    for (final e in tile().evaluate()) {
      final c = (e.renderObject! as RenderBox).localToGlobal((e.size! / 2).bottomRight(Offset.zero));
      expect((c - pile).distance, greaterThan(20), reason: 'taş hâlâ yerde duruyor');
    }
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('ALDI'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 20));
  });

  // Taş hangi perin üstünde görünüyorsa o pere işlenir (parmak daha aşağıdadır).
  testWidgets('ıstaka taşı bırakılırken görünen taşın ortası hedef alınır', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(2400, 1080);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(theme: ThemeData(brightness: Brightness.dark), home: TableScreen(profile: _profile, preferences: const UserPreferences(), debugState: _state())));
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
    final drags = tester.widgetList<Draggable<String>>(find.byWidgetPredicate((w) => w is Draggable<String> && !'${w.data}'.startsWith('__')));
    expect(drags, isNotEmpty);
    for (final d in drags) {
      final box = tester.element(find.byWidget(d));
      final anchor = d.dragAnchorStrategy(d, box, Offset.zero), size = tester.getSize(find.byWidget(d));
      expect((anchor + d.feedbackOffset - Offset(anchor.dx, size.height / 2)).distance, lessThan(size.height * .06));
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 20));
  });
}
