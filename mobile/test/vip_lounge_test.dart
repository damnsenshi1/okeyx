// VIP ekranı ve tebrik ekranı: her telefonda taşmadan çizilir, hediye bir kez
// istenir, başka seviyeye bakınca o seviyenin ödülü görünür.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:okeyx_mobile/features/auth/profile_repository.dart';
import 'package:okeyx_mobile/features/lobby/lobby_api.dart';
import 'package:okeyx_mobile/features/phase4/commerce_service.dart';
import 'package:okeyx_mobile/features/phase4/phase4_screen.dart';
import 'package:okeyx_mobile/features/phase4/vip_lounge.dart';
import 'package:okeyx_mobile/widgets/night_ui.dart';

const _profile = PlayerProfile(userId: 'x', displayName: 'Furkan', avatarUrl: null, avatarSeed: null, isGuest: false, level: 26, xp: 1, rating: 1000, coins: 1, diamonds: 0, gamesPlayed: 1, wins: 1);

class _Api extends LobbyApiClient {
  _Api(this.hub) : super(_profile);
  final Map<String, dynamic> hub;
  int gifts = 0, dailyCalls = 0;
  @override
  Future<Map<String, dynamic>> phase4Hub() async => Map.of(hub);
  @override
  Future<List<Map<String, dynamic>>> giftCatalog() async => const [];
  @override
  Future<Map<String, dynamic>> claimVipGift() async {
    gifts++;
    final vip = Map<String, dynamic>.from(hub['vip'] as Map);
    hub['vip'] = {...vip, 'gifts_claimed': vip['gifts_waiting'], 'gifts_waiting': const []};
    return {'ok': true, 'coins': 1250000, 'diamonds': 25};
  }

  @override
  Future<Map<String, dynamic>> claimVipDaily() async {
    dailyCalls++;
    hub['vip'] = {...Map<String, dynamic>.from(hub['vip'] as Map), 'daily_claimed': true};
    return {'ok': true};
  }
}

class _Commerce extends CommerceService {
  @override
  Future<void> initialize({void Function(Map<String, dynamic>)? onVerified, void Function(String)? onStatus, VoidCallback? onProductsChanged}) async {}
  @override
  Future<Map<String, ProductDetails>> loadProducts(Iterable<String> ids, {Iterable<String> consumableIds = const []}) async => const {};
  @override
  Future<void> dispose() async {}
}

void main() {
  final goldens = Platform.environment.containsKey('OKEYX_GOLDENS');
  final hub = jsonDecode(File('test/fixtures/magaza_ornek.json').readAsStringSync()) as Map<String, dynamic>;
  final vips = jsonDecode(File('test/fixtures/vip_ornek.json').readAsStringSync()) as Map<String, dynamic>;

  test('yazılar', () {
    expect(vipAmount(250000), '250.000');
    expect(vipAmount(7200000), '7,2 milyon');
    expect(vipAmount(1250000), '1,25 milyon');
    expect(vipAmount(1050000), '1,05 milyon');
    expect(vipAmount(2000000000), '2 milyar');
    expect(vipPoints(10000, 10.0), 1000);
    expect(vipPoints(12005, null), 1201);
    expect([1, 5, 6, 30, 31].map(vipTierIndex), [0, 0, 1, 5, 5]);
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 350)));
    await tester.pump(const Duration(milliseconds: 200));
  }

  for (final (name, size, dpr) in const [('2400x1080', Size(873, 393), 2.0), ('kucuk', Size(800, 360), 2.0), ('dar', Size(640, 320), 2.0), ('tablet', Size(1024, 768), 1.0)]) {
    for (final who in const ['yeni', 'vip2', 'vip7', 'vip30']) {
      testWidgets('VIP $name $who', (tester) async {
        for (final f in const [('NunitoBlack', 'assets/fonts/NunitoBlack.ttf'), ('Nunito', 'assets/fonts/Nunito-800.ttf'), ('Fraunces', 'assets/fonts/Fraunces-700.ttf')]) {
          await (FontLoader(f.$1)..addFont(rootBundle.load(f.$2))).load();
        }
        final root = Platform.environment['FLUTTER_ROOT'];
        final icons = root == null ? null : File('$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
        if (icons != null && icons.existsSync()) await (FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())))).load();
        tester.view.physicalSize = size * dpr;
        tester.view.devicePixelRatio = dpr;
        addTearDown(tester.view.reset);
        final api = _Api({...hub, 'vip': vips[who]});
        await tester.pumpWidget(MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(fontFamily: 'Nunito', brightness: Brightness.dark),
          home: Scaffold(body: NightScene(child: Phase4Screen(api: api, compact: size.height < 470, initialTab: 2, soundEnabled: false, commerce: _Commerce(), onBack: () {}))),
        ));
        await settle(tester);
        Future<void> shot(String id) async {
          expect(tester.takeException(), isNull, reason: '$name $who $id');
          if (goldens) await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/vip_${name}_${who}_$id.png'));
        }

        if (who == 'yeni') {
          expect(find.text('Tebrikler!'), findsNothing);
          expect(find.text('Mağazaya git'), findsOneWidget);
          await shot('ekran');
        } else {
          expect(find.text('Tebrikler!'), findsOneWidget);
          await shot('tebrik');
          await tester.tap(find.text('Hediyemi al'));
          await settle(tester);
          expect(api.gifts, 1);
          expect(find.text('Tebrikler!'), findsNothing);
          for (var i = 0; i < 8; i++) {
            await tester.pump(const Duration(seconds: 1));
          }
          await shot('ekran');
          await tester.tap(find.text('Bugünkünü al'));
          await settle(tester);
          expect(api.dailyCalls, 1);
          expect(find.text('Bugün alındı'), findsOneWidget);
        }
        if (who == 'vip2') {
          expect(find.text('VIP 3 için 1.200 puan kaldı'), findsOneWidget);
          for (var i = 0; i < 8; i++) {
            await tester.pump(const Duration(seconds: 1));
          }
          expect(find.textContaining(' TL'), findsNothing);
          await tester.tap(find.byIcon(Icons.info_outline_rounded));
          await settle(tester);
          expect(find.textContaining('1 TL = 10 puan'), findsOneWidget);
          await shot('puan');
          await tester.tap(find.text('Tamam'));
          await settle(tester);
          await tester.tap(find.text('VIP 4'));
          await settle(tester);
          expect(find.text('VIP 4 için 4.200 puan kaldı'), findsOneWidget);
          expect(find.text('3 milyon altın, 60 elmas'), findsOneWidget);
          for (var i = 0; i < 8; i++) {
            await tester.pump(const Duration(seconds: 1));
          }
          await shot('kilitli');
          await tester.tap(find.text('Pass açık').evaluate().isEmpty ? find.text('Okey Pass').last : find.text('Pass açık'));
          await settle(tester);
          expect(find.byType(VipLounge), findsNothing);
        }
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 8));
      });
    }
  }
}
