// Okey Pass yolu: her telefonda taşmadan çizilir; ödül, toplu alma, tanıtım ve
// görev pencereleri doğru isteği gönderir.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:okeyx_mobile/features/auth/profile_repository.dart';
import 'package:okeyx_mobile/features/lobby/lobby_api.dart';
import 'package:okeyx_mobile/features/phase4/commerce_service.dart';
import 'package:okeyx_mobile/features/phase4/pass_road.dart';
import 'package:okeyx_mobile/features/phase4/phase4_screen.dart';
import 'package:okeyx_mobile/widgets/night_ui.dart';

const _profile = PlayerProfile(userId: 'x', displayName: 'Furkan', avatarUrl: null, avatarSeed: null, isGuest: false, level: 26, xp: 1, rating: 1000, coins: 1, diamonds: 0, gamesPlayed: 1, wins: 1);

class _Api extends LobbyApiClient {
  _Api(this.hub) : super(_profile);
  final Map<String, dynamic> hub;
  final calls = <String>[];
  @override
  Future<Map<String, dynamic>> phase4Hub() async => Map.of(hub);
  @override
  Future<List<Map<String, dynamic>>> giftCatalog() async => const [];
  @override
  Future<Map<String, dynamic>> claimPassAll() async {
    calls.add('hepsi');
    return {'ok': true, 'count': 8, 'coins': 1500000, 'diamonds': 35, 'tickets': 0, 'items': ['frame_buz']};
  }

  @override
  Future<Map<String, dynamic>> claimPassLevel(int level, {bool premium = false}) async {
    calls.add('$level${premium ? 'P' : 'F'}');
    return {'ok': true, 'reward': {'coins': 250000}};
  }

  @override
  Future<Map<String, dynamic>> claimPassTask(String taskId) async {
    calls.add(taskId);
    return {'ok': true, 'points': 220};
  }
}

class _Commerce extends CommerceService {
  final bought = <(String, bool)>[];
  void Function(Map<String, dynamic>)? verified;
  @override
  Future<void> initialize({void Function(Map<String, dynamic>)? onVerified, void Function(String)? onStatus, VoidCallback? onProductsChanged}) async => verified = onVerified;
  @override
  Future<Map<String, ProductDetails>> loadProducts(Iterable<String> ids, {Iterable<String> consumableIds = const []}) async => const {};
  @override
  ProductDetails? product(String sku) => ProductDetails(id: sku, title: sku, description: '', price: '₺99,90', rawPrice: 1, currencyCode: 'TRY');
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
  final passes = jsonDecode(File('test/fixtures/pass_ornek.json').readAsStringSync()) as Map<String, dynamic>;

  test('yazılar', () {
    expect(passCoins(250000), '250 bin');
    expect(passCoins(1300000), '1,3 milyon');
    expect(passTimeLeft(3 * 86400 + 5), '3 gün kaldı');
    expect(passTimeLeft(7200), '2 saat kaldı');
    expect(passRewardText({'item': 'frame_buz', 'item_name': 'Buz Kristali Çerçeve'}), 'Buz Kristali');
  });

  Future<void> settle(WidgetTester tester, [int n = 6]) async {
    for (var i = 0; i < n; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 350)));
    await tester.pump(const Duration(milliseconds: 200));
  }

  for (final (name, size, dpr) in const [('2400x1080', Size(873, 393), 2.0), ('kucuk', Size(800, 360), 2.0), ('dar', Size(640, 320), 2.0), ('tablet', Size(1024, 768), 1.0)]) {
    testWidgets('Okey Pass $name', (tester) async {
      for (final f in const [('NunitoBlack', 'assets/fonts/NunitoBlack.ttf'), ('Nunito', 'assets/fonts/Nunito-800.ttf'), ('Fraunces', 'assets/fonts/Fraunces-700.ttf')]) {
        await (FontLoader(f.$1)..addFont(rootBundle.load(f.$2))).load();
      }
      final root = Platform.environment['FLUTTER_ROOT'];
      final icons = root == null ? null : File('$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
      if (icons != null && icons.existsSync()) await (FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())))).load();
      tester.view.physicalSize = size * dpr;
      tester.view.devicePixelRatio = dpr;
      addTearDown(tester.view.reset);
      final api = _Api({...hub, 'pass': passes['orta']});
      final commerce = _Commerce();
      await tester.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(fontFamily: 'Nunito', brightness: Brightness.dark),
        home: Scaffold(body: NightScene(child: Phase4Screen(api: api, compact: size.height < 470, initialTab: 3, soundEnabled: false, commerce: commerce, onBack: () {}))),
      ));
      await settle(tester);
      Future<void> shot(String id) async {
        expect(tester.takeException(), isNull, reason: '$name $id');
        if (goldens) await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/pass_${name}_$id.png'));
      }

      Future<void> toastGone() async {
        for (var i = 0; i < 8; i++) {
          await tester.pump(const Duration(seconds: 1));
        }
      }

      expect(find.text('Seviye 11, sonrakine 60 puan'), findsOneWidget);
      await shot('kapali');
      // Pass kapalıyken üst sıradaki ödül tanıtımı açar.
      await tester.tap(find.text("Pass'ı aç"));
      await settle(tester);
      expect(find.text('10 milyon'), findsOneWidget);
      expect(find.text('200 elmas'), findsOneWidget);
      expect(find.text('10 bilet'), findsOneWidget);
      await shot('tanitim');
      await tester.tap(find.text("Pass'ı aç, ₺99,90"));
      await settle(tester);
      expect(commerce.bought, [('okeyx.pass.s1', true)]);
      // Google onayı gelince kutlama çıkar, bekleyen ödüller tek seferde alınır.
      api.hub['pass'] = passes['acik'];
      commerce.verified!(const {});
      await settle(tester);
      expect(find.text('Pass açıldı!'), findsOneWidget);
      await shot('acildi');
      await tester.tap(find.text('Ödülleri al'));
      await settle(tester);
      expect(api.calls, ['hepsi']);
      await toastGone();
      await shot('acik');
      await tester.tap(find.text('700 bin'));
      await settle(tester);
      expect(api.calls.last, '11P');
      await toastGone();
      await tester.tap(find.textContaining('Görevler'));
      await settle(tester);
      await shot('gorevler');
      await tester.tap(find.widgetWithText(NightButton, 'Al').first);
      await settle(tester);
      expect(api.calls.last, 'pass_play_3');
      await toastGone();
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 8));
    });
  }

  for (final who in const ['yeni', 'son']) {
    testWidgets('Okey Pass uç durum: $who', (tester) async {
      tester.view.physicalSize = const Size(1600, 720);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(theme: ThemeData(fontFamily: 'Nunito', brightness: Brightness.dark), home: Scaffold(body: Phase4Screen(api: _Api({...hub, 'pass': passes[who]}), compact: true, initialTab: 3, soundEnabled: false, commerce: _Commerce()))));
      await settle(tester);
      expect(tester.takeException(), isNull);
      expect(find.text(who == 'son' ? 'Seviye 30, yolun sonundasın' : 'Hepsini al (1)'), findsOneWidget);
      if (goldens) await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/pass_uc_$who.png'));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 8));
    });
  }
}
