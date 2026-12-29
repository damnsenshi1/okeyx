// Boğaz Kupası ekranı: her telefonda taşmaz; bilet, maç, sonuç ve mağaza akışı
// doğru isteği gönderir.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:okeyx_mobile/features/auth/profile_repository.dart';
import 'package:okeyx_mobile/features/cup/cup_screen.dart';
import 'package:okeyx_mobile/features/lobby/lobby_api.dart';
import 'package:okeyx_mobile/features/phase4/commerce_service.dart';
import 'package:okeyx_mobile/features/phase4/phase4_screen.dart';
import 'package:okeyx_mobile/widgets/night_ui.dart';

const _profile = PlayerProfile(userId: 'x', displayName: 'Furkan', avatarUrl: null, avatarSeed: null, isGuest: false, level: 26, xp: 1, rating: 1000, coins: 1, diamonds: 0, gamesPlayed: 1, wins: 1);

class _Api extends LobbyApiClient {
  _Api(this.state, {this.hub = const {}}) : super(_profile);
  Map<String, dynamic> state;
  final Map<String, dynamic> hub;
  final calls = <String>[];
  String? error;
  @override
  Future<Map<String, dynamic>> cup() async => state;
  @override
  Future<Map<String, dynamic>> cupDaily() async {
    calls.add('günlük');
    return {'ok': true, 'count': 1, 'cup': state = {...state, 'tickets': 1, 'daily_ready': false}};
  }

  @override
  Future<GameSession> cupPlay() async {
    calls.add('maç');
    if (error != null) throw LobbyApiException(error!);
    return const GameSession(roomId: 'r', seat: 0, reconnectToken: 't', state: {});
  }

  @override
  Future<Map<String, dynamic>> cupBuyTickets(String packId) async {
    calls.add(packId);
    return {'ok': true, 'count': 5};
  }

  @override
  Future<Map<String, dynamic>> phase4Hub() async => Map.of(hub);
  @override
  Future<List<Map<String, dynamic>>> giftCatalog() async => const [];
}

class _Commerce extends CommerceService {
  final bought = <(String, bool)>[];
  @override
  Future<void> initialize({void Function(Map<String, dynamic>)? onVerified, void Function(String)? onStatus, VoidCallback? onProductsChanged}) async {}
  @override
  Future<Map<String, ProductDetails>> loadProducts(Iterable<String> ids, {Iterable<String> consumableIds = const []}) async => const {};
  @override
  ProductDetails? product(String sku) => ProductDetails(id: sku, title: sku, description: '', price: '₺79,90', rawPrice: 1, currencyCode: 'TRY');
  @override
  Future<CommerceResult> buy(String sku, {required bool consumable}) async {
    bought.add((sku, consumable));
    return const CommerceResult(true, '');
  }

  @override
  Future<void> dispose() async {}
}

void main() {
  final goldens = Platform.environment.containsKey('OKEYX_GOLDENS');
  Map<String, dynamic> fixture(String n) => jsonDecode(File('test/fixtures/$n.json').readAsStringSync()) as Map<String, dynamic>;
  final cups = fixture('kupa_ornek').map((k, v) => MapEntry(k, Map<String, dynamic>.from(v as Map)));

  Future<void> settle(WidgetTester tester, [int n = 6]) async {
    for (var i = 0; i < n; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 350)));
    await tester.pump(const Duration(milliseconds: 200));
  }

  Future<void> prepare(WidgetTester tester, Size size, double dpr) async {
    for (final f in const [('NunitoBlack', 'assets/fonts/NunitoBlack.ttf'), ('Nunito', 'assets/fonts/Nunito-800.ttf'), ('Fraunces', 'assets/fonts/Fraunces-700.ttf')]) {
      await (FontLoader(f.$1)..addFont(rootBundle.load(f.$2))).load();
    }
    final root = Platform.environment['FLUTTER_ROOT'];
    final icons = root == null ? null : File('$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    if (icons != null && icons.existsSync()) await (FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())))).load();
    tester.view.physicalSize = size * dpr;
    tester.view.devicePixelRatio = dpr;
    addTearDown(tester.view.reset);
  }

  Future<void> done(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 8));
  }

  final theme = ThemeData(fontFamily: 'Nunito', brightness: Brightness.dark);

  test('yazılar', () {
    expect(cupPrizeText(750000, 10), '750 bin altın ve 10 elmas');
    expect(cupErrorText('LobbyApiException: no_cup_ticket'), 'Kupaya girmek için biletin yok.');
    expect(cupErrorText('bilinmeyen'), contains('tekrar dene'));
  });

  for (final (name, size, dpr) in const [('2400x1080', Size(873, 393), 2.0), ('kucuk', Size(800, 360), 2.0), ('dar', Size(640, 320), 2.0), ('tablet', Size(1024, 768), 1.0)]) {
    testWidgets('Kupa $name', (tester) async {
      await prepare(tester, size, dpr);
      Future<void> shot(String id) async {
        expect(tester.takeException(), isNull, reason: '$name $id');
        if (goldens) await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/kupa_${name}_$id.png'));
      }

      for (final id in const ['yeni', 'biletli', 'yari', 'final']) {
        await tester.pumpWidget(MaterialApp(key: ValueKey(id), debugShowCheckedModeBanner: false, theme: theme, home: CupScreen(api: _Api(cups[id]!), sound: false, onPlay: (_) async {}, onStore: () {})));
        await settle(tester);
        await shot(id);
      }
      expect(find.text('Final maçına gir'), findsOneWidget);
      await tester.tap(find.byTooltip('Nasıl oynanır?'));
      await settle(tester);
      await shot('bilgi');
      await done(tester);
    });
  }

  testWidgets('günlük bilet, maç ve sonuç', (tester) async {
    await prepare(tester, const Size(873, 393), 2);
    final api = _Api({...cups['yeni']!});
    var played = 0;
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: theme,
      home: CupScreen(api: api, sound: false, onStore: () {}, onPlay: (_) async => api.state = cups[const ['yari', 'elendi', 'sampiyon'][played++]]!),
    ));
    await settle(tester);
    await tester.tap(find.text('Bugünkü biletini al'));
    await settle(tester);
    expect(api.calls, ['günlük']);
    await tester.tap(find.text('1 biletle kupaya gir'));
    await settle(tester);
    expect(find.text('Yarı finaldesin!'), findsOneWidget);
    if (goldens) await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/kupa_sonuc_gecti.png'));
    // "Devam et" sıradaki maçı açar; bu kez elenir, kazandığı yazılır.
    await tester.tap(find.text('Devam et'));
    await settle(tester);
    expect(find.text('Kupa burada bitti'), findsOneWidget);
    expect(find.textContaining('50 bin altın senin'), findsOneWidget);
    if (goldens) await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/kupa_sonuc_elendi.png'));
    await tester.tap(find.text('Yeniden gir (1 bilet)'));
    await settle(tester, 3);
    expect(find.text('Kupa senin!'), findsOneWidget);
    if (goldens) await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/kupa_sonuc_sampiyon.png'));
    await tester.tap(find.text('Tamam'));
    await settle(tester);
    expect(api.calls, ['günlük', 'maç', 'maç', 'maç']);
    expect(find.text('Kupa senin!'), findsNothing);
    // Sunucu hatası oyuncunun anlayacağı dille çıkar.
    api.error = 'other_table_open';
    await tester.tap(find.text('1 biletle kupaya gir'));
    await settle(tester);
    expect(find.text('Süren bir maçın var. Önce onu bitir.'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await done(tester);
  });

  testWidgets('bilet bitince mağazaya götürür', (tester) async {
    await prepare(tester, const Size(800, 360), 2);
    var store = 0;
    await tester.pumpWidget(MaterialApp(
      theme: theme,
      home: Builder(builder: (context) => TextButton(onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => CupScreen(api: _Api(cups['bitti']!), sound: false, onPlay: (_) async {}, onStore: () => store++))), child: const Text('aç'))),
    ));
    await tester.tap(find.text('aç'));
    await settle(tester);
    await tester.tap(find.text('Bilet al'));
    await settle(tester);
    expect(store, 1);
    expect(find.byType(CupScreen), findsNothing);
    await done(tester);
  });

  testWidgets('mağazada Biletler rafı', (tester) async {
    await prepare(tester, const Size(873, 393), 2);
    final api = _Api(const {}, hub: fixture('magaza_ornek'));
    api.hub['wallet'] = {...api.hub['wallet'] as Map, 'diamonds': 120};
    final commerce = _Commerce();
    await tester.pumpWidget(MaterialApp(debugShowCheckedModeBanner: false, theme: theme, home: Scaffold(body: NightScene(child: Phase4Screen(api: api, compact: true, initialShelf: 'tickets', soundEnabled: false, commerce: commerce, onBack: () {})))));
    await settle(tester);
    expect(find.text('kupa bileti'), findsNWidgets(5));
    expect(find.textContaining('2 biletin var'), findsOneWidget);
    expect(tester.takeException(), isNull);
    if (goldens) await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/kupa_magaza.png'));
    await tester.tap(find.text('100 elmas'));
    await settle(tester);
    expect(api.calls, ['t5']);
    await tester.tap(find.text('₺79,90').at(1));
    await settle(tester);
    expect(commerce.bought, [('okeyx.ticket.10', true)]);
    await done(tester);
  });
}
