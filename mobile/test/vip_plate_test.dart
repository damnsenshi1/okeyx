// VIP plakası: her kademe kendi metaliyle, küçük boyda okunur çizilir.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:okeyx_mobile/widgets/vip_plate.dart';

void main() {
  test('kademeler', () => expect([1, 5, 6, 11, 16, 21, 26, 40].map((n) => VipTierLook.of(n).name), ['Bronz', 'Bronz', 'Gümüş', 'Altın', 'Platin', 'Elmas', 'Efsane', 'Efsane']));

  testWidgets('altı kademe', (tester) async {
    await (FontLoader('Nunito')..addFont(rootBundle.load('assets/fonts/Nunito-900.ttf'))).load();
    tester.view.physicalSize = const Size(1500, 720);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(fontFamily: 'Nunito', brightness: Brightness.dark),
      home: Scaffold(
        backgroundColor: const Color(0xFF1B1140),
        body: Center(
          child: Wrap(spacing: 14, runSpacing: 22, children: [
            for (final n in const [5, 8, 13, 18, 23, 30])
              SizedBox(
                width: 140,
                height: 90,
                child: Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
                  VipAura(level: n, size: 80),
                  const CircleAvatar(radius: 26, backgroundColor: Color(0xFF3A2B6B), child: Icon(Icons.person, size: 34)),
                  Positioned(bottom: 2, left: 22, child: VipPlate(level: n, height: 17, shine: true)),
                  Positioned(top: 0, right: 0, child: VipPlate(level: n, height: 13)),
                ]),
              ),
          ]),
        ),
      ),
    ));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 500)));
    await tester.pump(const Duration(milliseconds: 700));
    expect(tester.takeException(), isNull);
    expect(find.text('VIP 5'), findsNWidgets(2));
    if (Platform.environment.containsKey('OKEYX_GOLDENS')) await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/tmp_plaka.png'));
    await tester.pumpWidget(const SizedBox());
  });
}
