// Kupa masası: sonuç ekranı turu anlatır ve kupaya döndürür; şampiyonun
// kupası masada görünür.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:okeyx_mobile/features/auth/profile_repository.dart';
import 'package:okeyx_mobile/features/table/quick_match_waiting_view.dart';
import 'package:okeyx_mobile/features/table/table_screen.dart';
import 'package:okeyx_mobile/widgets/vip_plate.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _profile = PlayerProfile(userId: 'ornek-oyuncu', displayName: 'Furkan', avatarUrl: null, avatarSeed: null, isGuest: false, level: 26, xp: 0, rating: 1000, coins: 1400000, diamonds: 0, gamesPlayed: 1, wins: 1);

Map<String, dynamic> _fixture() => Map<String, dynamic>.from(jsonDecode(File('test/fixtures/masa_ornek.json').readAsStringSync()) as Map)
  ..['server_time_ms'] = DateTime.now().millisecondsSinceEpoch
  ..['entry_fee'] = 0
  ..['quick_match'] = true;

Map<String, dynamic> _finished({Map<String, dynamic>? result, bool drop = false}) => _fixture()
  ..['phase'] = 'finished'
  ..['match_finished'] = true
  ..['max_rounds'] = 1
  ..['round_index'] = 1
  ..['settled'] = true
  ..['settlement'] = {
    'result_kind': 'solo',
    'winner_seat': 1,
    'winner_seats': [1],
    'rankings': [
      for (final (i, s) in const [1, 0, 2, 3].indexed) {'rank': i + 1, 'seat': s, 'name': 'Oyuncu $s', 'score': i * 60 - 40, 'remaining': i * 20, 'delta': 0, 'balance_after': s == 0 ? 1400000 : null},
    ],
  }
  ..addAll({
    if (result != null) 'cup': {'stage': 0, 'name': 'Çeyrek final', 'pass': 2, 'coins': 50000, 'diamonds': 0, 'final': false, 'result': result},
    if (drop) 'cup_ticket_drop': 1,
  });

void main() {
  final goldens = Platform.environment.containsKey('OKEYX_GOLDENS');

  Future<void> show(WidgetTester tester, Map<String, dynamic> state) async {
    SharedPreferences.setMockInitialValues({});
    for (final f in const [('NunitoBlack', 'assets/fonts/NunitoBlack.ttf'), ('Nunito', 'assets/fonts/Nunito-800.ttf'), ('Fraunces', 'assets/fonts/Fraunces-700.ttf')]) {
      await (FontLoader(f.$1)..addFont(rootBundle.load(f.$2))).load();
    }
    tester.view.physicalSize = const Size(1600, 720);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(debugShowCheckedModeBanner: false, theme: ThemeData(fontFamily: 'Nunito', brightness: Brightness.dark), home: TableScreen(profile: _profile, preferences: const UserPreferences(), debugState: state)));
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await tester.pump(const Duration(milliseconds: 400));
    }
  }

  Future<void> done(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 20));
  }

  testWidgets('ikinci gelen turu geçer: kazandı görünür, tekrar oyna yoktur', (tester) async {
    await show(tester, _finished(result: {'stage': 0, 'stage_name': 'Çeyrek final', 'rank': 2, 'passed': true, 'champion': false, 'coins': 50000, 'diamonds': 0, 'next': 'Yarı final'}));
    expect(find.text('Yarı finaldesin!'), findsOneWidget);
    expect(find.textContaining('KUPAYA DÖN'), findsOneWidget);
    expect(find.textContaining('TEKRAR OYNA'), findsNothing);
    expect(find.text('MENÜ'), findsNothing);
    expect(find.text('Geçti'), findsNWidgets(2));
    expect(find.text('Elendi'), findsNWidgets(2));
    if (goldens) await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/kupa_masa_gecti.png'));
    expect(tester.takeException(), isNull);
    await done(tester);
  });

  testWidgets('elenen oyuncu', (tester) async {
    await show(tester, _finished(result: {'stage': 0, 'stage_name': 'Çeyrek final', 'rank': 3, 'passed': false, 'champion': false, 'coins': 0, 'diamonds': 0, 'next': null}));
    expect(find.text('Bu turda elendin'), findsOneWidget);
    expect(find.textContaining('KUPAYA DÖN'), findsOneWidget);
    if (goldens) await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/kupa_masa_elendi.png'));
    await done(tester);
  });

  testWidgets('normal maçta düşen bilet görünür, düğmeler değişmez', (tester) async {
    await show(tester, _finished(drop: true));
    expect(find.text('Bir Boğaz Kupası bileti buldun!'), findsOneWidget);
    expect(find.textContaining('TEKRAR OYNA'), findsOneWidget);
    expect(find.text('MENÜ'), findsOneWidget);
    if (goldens) await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/kupa_masa_bilet.png'));
    expect(tester.takeException(), isNull);
    await done(tester);
  });

  testWidgets('haftanın şampiyonu masada kupasıyla oturur', (tester) async {
    final state = _fixture()..['turn_deadline_ms'] = DateTime.now().millisecondsSinceEpoch + 30000;
    state['players'] = [for (final p in state['players'] as List) {...Map<String, dynamic>.from(p as Map), 'cup_champion': p['seat'] != 0}];
    await show(tester, state);
    expect(find.byType(CupMark), findsNWidgets(3));
    expect(tester.takeException(), isNull);
    if (goldens) await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/kupa_masa_sampiyon.png'));
    await done(tester);
  });

  testWidgets('bekleme ekranı kupayı ve turu yazar', (tester) async {
    final now = ValueNotifier(0);
    await tester.pumpWidget(MaterialApp(home: QuickMatchWaitingView(cup: const {'name': 'Yarı final'}, entryFee: 0, variantLabel: 'KATLAMASIZ', turbo: false, assisted: true, occupiedCount: 1, botCount: 0, tableReady: false, fillAtMs: 9000, nowMs: now, top: const SizedBox(), left: const SizedBox(), right: const SizedBox(), bottom: const SizedBox())));
    expect(find.text('BOĞAZ KUPASI'), findsOneWidget);
    expect(find.text('Yarı final'), findsOneWidget);
  });
}
