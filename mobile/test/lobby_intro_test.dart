// Lobiye sinematik giriş: kamera süzülüşü, ardından isimli karşılama şeridi.
// Taşma/hata olmadan çizilir; CI'da OKEYX_GOLDENS=1 ile kare görüntüleri üretir.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:okeyx_mobile/features/home/lobby_intro.dart';

Future<void> _loadFonts() async {
  for (final f in const [('NunitoBlack', 'assets/fonts/NunitoBlack.ttf'), ('Nunito', 'assets/fonts/Nunito-900.ttf')]) {
    final loader = FontLoader(f.$1)..addFont(rootBundle.load(f.$2));
    await loader.load();
  }
  final root = Platform.environment['FLUTTER_ROOT'];
  final icons = root == null ? null : File('$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  if (icons != null && icons.existsSync()) {
    final loader = FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())));
    await loader.load();
  }
}

void main() {
  final goldens = Platform.environment.containsKey('OKEYX_GOLDENS');
  testWidgets('lobi girişi oynar, karşılama şeridi isimle çıkar ve kendiliğinden kapanır', (tester) async {
    if (goldens) await _loadFonts();
    tester.view.physicalSize = const Size(800, 360) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    LobbyIntroGate.shownThisLaunch = false;
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(fontFamily: 'Nunito', brightness: Brightness.dark),
      home: const Scaffold(
        body: LobbyIntroGate(name: 'Furkan', sound: false, child: ColoredBox(color: Color(0xFF123126), child: Center(child: Text('LOBİ')))),
      ),
    ));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
    await tester.pump(const Duration(milliseconds: 1200));
    expect(tester.takeException(), isNull);
    if (goldens) await expectLater(find.byType(LobbyIntroGate), matchesGoldenFile('goldens/giris_1_kamera.png'));
    await tester.pump(const Duration(milliseconds: 2900)); // ~4,1 sn
    expect(find.textContaining('Furkan'), findsOneWidget);
    if (goldens) await expectLater(find.byType(LobbyIntroGate), matchesGoldenFile('goldens/giris_2_karsilama.png'));
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('Hoş geldin'), findsNothing);
    expect(find.text('LOBİ'), findsOneWidget);
  });

  // Sahip bildirimi 24.12.2026: açılışta ekrana dokununca oyun donuyordu.
  testWidgets('dokununca donmaz: manzara açılır, giriş biter, lobi dokunulur', (tester) async {
    LobbyIntroGate.shownThisLaunch = false;
    var taps = 0;
    await tester.pumpWidget(MaterialApp(
      home: LobbyIntroGate(name: 'Furkan', sound: false, child: Center(child: ElevatedButton(onPressed: () => taps++, child: const Text('LOBİ')))),
    ));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tapAt(const Offset(60, 60));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.text('LOBİ'));
    expect(taps, 1);
    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('Hoş geldin'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('aynı açılışta ikinci kez oynamaz', (tester) async {
    LobbyIntroGate.shownThisLaunch = true;
    await tester.pumpWidget(const MaterialApp(home: LobbyIntroGate(name: 'X', sound: false, child: Text('LOBİ'))));
    expect(find.textContaining('Hoş geldin'), findsNothing);
  });
}
