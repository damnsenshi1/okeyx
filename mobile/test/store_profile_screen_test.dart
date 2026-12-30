// Mağaza ve Profil (yeni tasarım): her raf ve sayfa küçük telefonda ve tablette
// taşmadan çizilir; fiyat Google Play'den gelir, dokununca doğru ürün istenir.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:okeyx_mobile/features/auth/profile_repository.dart';
import 'package:okeyx_mobile/features/community/player_profile_sheet.dart';
import 'package:okeyx_mobile/features/home/profile_overview.dart';
import 'package:okeyx_mobile/features/lobby/lobby_api.dart';
import 'package:okeyx_mobile/features/phase4/commerce_service.dart';
import 'package:okeyx_mobile/features/phase4/phase4_screen.dart';
import 'package:okeyx_mobile/widgets/night_ui.dart';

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

const _profile = PlayerProfile(userId: 'x', displayName: 'Furkan', avatarUrl: null, avatarSeed: null, isGuest: false, level: 26, xp: 216425, rating: 1000, coins: 1, diamonds: 0, gamesPlayed: 214, wins: 81);

class _FakeApi extends LobbyApiClient {
  _FakeApi(this.hub) : super(_profile);
  final Map<String, dynamic> hub;
  @override
  Future<Map<String, dynamic>> phase4Hub() async => hub;
  @override
  Future<List<Map<String, dynamic>>> giftCatalog() async => const [];
  @override
  Future<Map<String, dynamic>> publicAccount(String playerId) async => {
        'name': 'Ayşe',
        'level': 18,
        'vip_level': 2,
        'chips': 850000,
        'online': true,
        'stats': {'games': 340, 'wins': 150, 'losses': 190, 'best_streak': 7},
        'league': {'tier': 'Gümüş', 'city': 'İzmir'},
      };
}

class _FakeCommerce extends CommerceService {
  _FakeCommerce(this.prices);
  final Map<String, String> prices;
  final bought = <(String, bool)>[];
  @override
  Future<void> initialize({void Function(Map<String, dynamic>)? onVerified, void Function(String)? onStatus, VoidCallback? onProductsChanged}) async {}
  @override
  Future<Map<String, ProductDetails>> loadProducts(Iterable<String> ids, {Iterable<String> consumableIds = const []}) async => const {};
  @override
  ProductDetails? product(String sku) => prices[sku] == null ? null : ProductDetails(id: sku, title: sku, description: '', price: prices[sku]!, rawPrice: 1, currencyCode: 'TRY');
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
  final hub = jsonDecode(File('test/fixtures/magaza_ornek.json').readAsStringSync()) as Map<String, dynamic>;
  final prices = {for (final p in hub['billing_products'] as List) if (p['price_hint'] != null) '${p['sku']}': '${p['price_hint']}'};

  Widget app(Widget child) => MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(fontFamily: 'Nunito', brightness: Brightness.dark),
        home: Scaffold(body: NightScene(child: child)),
      );

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 350)));
    await tester.pump(const Duration(milliseconds: 200));
  }

  for (final (name, size, dpr) in const [('2400x1080', Size(800, 360), 2.0), ('dar', Size(640, 320), 2.0), ('tablet', Size(1024, 768), 1.0)]) {
    Future<void> screen(WidgetTester tester) async {
      await _fonts();
      tester.view.physicalSize = size * dpr;
      tester.view.devicePixelRatio = dpr;
      addTearDown(tester.view.reset);
    }

    testWidgets('mağaza $name', (tester) async {
      await screen(tester);
      final commerce = _FakeCommerce(prices);
      await tester.pumpWidget(app(Phase4Screen(api: _FakeApi(hub), compact: size.height < 470, soundEnabled: false, commerce: commerce, onBack: () {})));
      await settle(tester);
      Future<void> shot(String id) async {
        expect(tester.takeException(), isNull, reason: '$name $id');
        if (goldens) await expectLater(find.byType(NightScene), matchesGoldenFile('goldens/magaza_${name}_$id.png'));
      }

      await shot('altin');
      expect(find.text('5 milyon'), findsOneWidget);
      expect(find.text('Avantajlı'), findsOneWidget);
      await tester.tap(find.text('₺39,90').first);
      await settle(tester);
      expect(commerce.bought, [('okeyx.gold.50000', true)]);

      for (final (label, id) in const [('Elmas', 'elmas'), ('Fırsatlar', 'firsat'), ('Istaka ve taş', 'istaka'), ('Örtü', 'ortu'), ('Çerçeve', 'cerceve'), ('Karakter', 'karakter'), ('Diğer', 'diger')]) {
        await tester.ensureVisible(find.text(label).first);
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(find.text(label).first);
        await settle(tester);
        await shot(id);
      }
      for (final (label, id) in const [('Envanter', 'envanter'), ('VIP', 'vip'), ('Okey Pass', 'pass')]) {
        await tester.tap(find.text(label).last);
        await settle(tester);
        await shot(id);
      }
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('mağaza $name: fiyat gelmediyse satın alma kapalı', (tester) async {
      await screen(tester);
      final commerce = _FakeCommerce(const {});
      await tester.pumpWidget(app(Phase4Screen(api: _FakeApi(hub), compact: true, soundEnabled: false, commerce: commerce)));
      await settle(tester);
      await tester.tap(find.text('Yakında').first);
      await settle(tester);
      expect(commerce.bought, isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('profil $name', (tester) async {
      await screen(tester);
      var look = 0;
      await tester.pumpWidget(app(Padding(
        padding: const EdgeInsets.fromLTRB(12, 58, 12, 12),
        child: ProfileOverview(
          onChangeLook: () => look++,
          onBadges: () {},
          data: const ProfileOverviewData(
            name: 'Furkan',
            avatarId: 'avatar_genc',
            frameId: 'frame_defne',
            subtitle: 'Kurucu • İstanbul',
            level: 26,
            levelProgress: .64,
            levelText: 'Seviye 26, sonraki seviyeye 1.800 puan',
            games: 214,
            wins: 81,
            bestStreak: 6,
            league: 'Altın',
            rackId: 'rack_ceviz',
            clothId: 'cloth_zumrut_kadife',
            rackName: 'Ceviz ıstaka',
            clothName: 'Zümrüt kadife',
            frameName: 'Defne çerçeve',
            badges: [('badge_okey101', '101'), ('badge_tac', 'Taç'), ('badge_yildiz', 'Yıldız'), ('badge_yonca', 'Yonca')],
          ),
        ),
      )));
      await settle(tester);
      expect(tester.takeException(), isNull);
      expect(find.text('%38'), findsOneWidget);
      if (goldens) await expectLater(find.byType(NightScene), matchesGoldenFile('goldens/profil_$name.png'));
      await tester.tap(find.text('Görünümü değiştir'));
      expect(look, 1);
    });

    testWidgets('oyuncu profili $name', (tester) async {
      await screen(tester);
      await tester.pumpWidget(app(Builder(builder: (context) => Center(child: TextButton(onPressed: () => showPlayerProfileSheet(context, api: _FakeApi(hub), playerId: 'y'), child: const Text('aç'))))));
      await tester.tap(find.text('aç'));
      await settle(tester);
      expect(tester.takeException(), isNull);
      if (goldens) await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/oyuncu_$name.png'));
    });
  }

  testWidgets('alınan günlük paket o gün bir daha alınamaz', (tester) async {
    tester.view.physicalSize = const Size(1600, 720);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final copy = jsonDecode(jsonEncode(hub)) as Map<String, dynamic>;
    for (final o in copy['offers'] as List) {
      if (o['id'] == 'daily_mini') o['bought_today'] = true;
    }
    final commerce = _FakeCommerce(prices);
    await tester.pumpWidget(app(Phase4Screen(api: _FakeApi(copy), compact: true, soundEnabled: false, commerce: commerce, onBack: () {})));
    await settle(tester);
    await tester.tap(find.text('Fırsatlar'));
    await settle(tester);
    expect(find.text('Bugün alındı'), findsOneWidget);
    await tester.tap(find.text('Bugün alındı'));
    await settle(tester);
    expect(commerce.bought, isEmpty);
    expect(tester.takeException(), isNull);
  });

  for (final passOpen in [true, false]) {
    testWidgets('Okey Pass ${passOpen ? 'açıkken satılmaz' : 'kapalıyken satılır'}', (tester) async {
      tester.view.physicalSize = const Size(1600, 720);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      final copy = jsonDecode(jsonEncode(hub)) as Map<String, dynamic>;
      copy['pass'] = {...(copy['pass'] as Map? ?? const {}), 'premium': passOpen};
      for (final c in copy['cosmetics'] as List) {
        c['owned'] = false;
      }
      final commerce = _FakeCommerce({...prices, 'okeyx.pass.s1': '₺123,45'});
      await tester.pumpWidget(app(Phase4Screen(api: _FakeApi(copy), compact: true, soundEnabled: false, commerce: commerce, onBack: () {})));
      await settle(tester);
      await tester.tap(find.text('Fırsatlar'));
      await settle(tester);
      expect(find.text('Sende var'), passOpen ? findsOneWidget : findsNothing);
      expect(find.text('₺123,45'), passOpen ? findsNothing : findsOneWidget);
      if (passOpen) {
        await tester.tap(find.text('Sende var'));
        await settle(tester);
        expect(commerce.bought, isEmpty);
      }
      expect(tester.takeException(), isNull);
    });
  }

  test('satılan altın yuvarlanmaz', () {
    expect([500000, 1000000, 2250000, 1500000, 2050000].map(packCoins), ['500.000', '1 Mn', '2,25 Mn', '1,5 Mn', '2,05 Mn']);
  });

  test('reklam hesabı onay beklerken teknik yazı görünmez', () {
    final text = adLoadFailedMessage('nBa(code: 3, domain: com.google.android.gms.ads, message: Account not approved yet. <https://x>, responseInfo: null)');
    expect(text, 'Reklamlar henüz açılmadı, Google onayı bekleniyor.');
    expect(adLoadFailedMessage('(code: 3, message: No fill., x)'), contains('kod 3'));
  });
}
