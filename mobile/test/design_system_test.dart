import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:okeyx_mobile/core/app_theme.dart';
import 'package:okeyx_mobile/design/okx_assets.dart';
import 'package:okeyx_mobile/design/okx_placeholders.dart';
import 'package:okeyx_mobile/widgets/okx_ds.dart';

/// 20.11.23 tasarım sistemi: bileşenler telefon (19.5:9) ve tablet (4:3)
/// yatay ekranda taşmadan çizilir; eksik görselde yer tutucu kullanılır.
const phone = Size(915, 412);
const tablet = Size(1180, 820);

Future<void> pumpAt(WidgetTester tester, Size size, Widget child) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(theme: buildOkeyXTheme(), home: Scaffold(body: child)));
  await tester.pump(const Duration(milliseconds: 50));
}

Widget sample() {
  var taps = 0;
  return Padding(
    padding: const EdgeInsets.all(8),
    child: Column(
      children: [
        Row(children: [
          const OkxBalance(icon: OkxIcon.coin, value: '236.37M'),
          const SizedBox(width: 8),
          OkxBalance(icon: OkxIcon.gem, value: '99.500', onPlus: () => taps++),
          const Spacer(),
          const OkxRoundIconButton(icon: OkxIcon.gift, badge: 3),
          const OkxRoundIconButton(icon: OkxIcon.settings, dot: true),
        ]),
        const SizedBox(height: 8),
        Expanded(
          child: Row(children: [
            OkxSideMenu(items: [
              for (final i in [OkxIcon.ranking, OkxIcon.vip, OkxIcon.tasks, OkxIcon.events, OkxIcon.club]) OkxNavItem(icon: i, label: i.file, onTap: () {}),
            ]),
            const SizedBox(width: 8),
            Expanded(
              child: OkxGameCard(
                tone: OkxCardTone.ruby,
                child: Column(children: [const Text('101 Okey', style: OkxText.display), const Spacer(), OkxPlayButton(onTap: () {})]),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 220,
              child: Column(children: [
                Expanded(child: OkxFeatureCard(title: 'Kazı Kazan', art: OkxAssets.cardScratch, artPlaceholder: OkxPlaceholders.scratch(), onTap: () {})),
                const SizedBox(height: 6),
                Expanded(child: OkxFeatureCard(title: 'Özel Masalar', art: OkxAssets.cardPrivate, artPlaceholder: OkxPlaceholders.privateTables(), badge: 2, onTap: () {})),
              ]),
            ),
          ]),
        ),
        const SizedBox(height: 8),
        OkxBottomNav(items: [
          OkxNavItem(icon: OkxIcon.createRoom, label: 'Oda Kur', onTap: () {}),
          OkxNavItem(icon: OkxIcon.findRoom, label: 'Oda Bul', onTap: () {}),
          OkxNavItem(icon: OkxIcon.home, label: 'Ana Sayfa', onTap: () {}, selected: true, highlight: true),
          OkxNavItem(icon: OkxIcon.friends, label: 'Arkadaşlar', onTap: () {}),
          OkxNavItem(icon: OkxIcon.messages, label: 'Mesaj', onTap: () {}, badge: 4),
          OkxNavItem(icon: OkxIcon.market, label: 'Market', onTap: () {}),
        ]),
      ],
    ),
  );
}

void main() {
  tearDown(() => OkxAssetIndex.debugSet(null));

  for (final entry in {'telefon': phone, 'tablet': tablet}.entries) {
    testWidgets('bileşenler ${entry.key} ekranında taşmadan çizilir (görsel yok → yer tutucu)', (tester) async {
      OkxAssetIndex.debugSet(<String>{});
      await pumpAt(tester, entry.value, sample());
      expect(tester.takeException(), isNull);
      expect(find.text('Ana Sayfa'), findsOneWidget);
      expect(find.byType(Image), findsNothing); // eksik görsel: Image.asset denenmez
    });
  }

  testWidgets('durum ekranları ve pencere çerçevesi', (tester) async {
    OkxAssetIndex.debugSet(<String>{});
    await pumpAt(
      tester,
      phone,
      Row(children: [
        const Expanded(child: OkxStatusView(kind: OkxStatusKind.offline, message: 'Bağlantı koptu. Yeniden bağlanılıyor…')),
        Expanded(child: OkxDialogFrame(title: 'Masa Kur', onClose: () {}, child: const Text('içerik'))),
      ]),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Masa Kur'), findsOneWidget);
  });

  testWidgets('OkxPressable dokunmayı iletir; devre dışıysa iletmez', (tester) async {
    var n = 0;
    await pumpAt(tester, phone, Column(children: [OkxPressable(onTap: () => n++, child: const Text('A')), const OkxPressable(child: Text('B'))]));
    await tester.tap(find.text('A'));
    await tester.tap(find.text('B'));
    expect(n, 1);
  });

  test('kayıt defterindeki yollar pubspec klasörlerinde, var olan dosyalar gerçekten var', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final paths = <String>[
      OkxAssets.lobbyBackground, OkxAssets.lobbyCharacter, OkxAssets.card101, OkxAssets.cardKlasik,
      OkxAssets.cardSlot, OkxAssets.cardScratch, OkxAssets.cardVillage, OkxAssets.cardPrivate,
      OkxAssets.screenBackground, OkxAssets.authBackground, OkxAssets.levelBadge, OkxAssets.vipBadge,
      for (final i in OkxIcon.values) OkxAssets.icon(i),
    ];
    for (final p in paths) {
      final dir = p.substring(0, p.lastIndexOf('/') + 1);
      expect(pubspec.contains('- $dir'), isTrue, reason: '$dir pubspec.yaml içinde yok');
    }
    // Lobi için zorunlu görseller pakette olmalı.
    for (final p in [OkxAssets.lobbyBackground, OkxAssets.lobbyCharacter, OkxAssets.card101, OkxAssets.cardKlasik]) {
      expect(File(p).existsSync(), isTrue, reason: p);
    }
  });
}
