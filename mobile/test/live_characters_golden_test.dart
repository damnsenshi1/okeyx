// Canlı karakterler (5 karakter × 7 tepki), canlı evcil dostlar ve Aralık
// mağaza paketinin tüm görselleri hatasız çizilir. CI'da OKEYX_GOLDENS=1 ile
// görüntü üretilir (görsel denetim için).
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:okeyx_mobile/design/store_art.dart';
import 'package:okeyx_mobile/widgets/live_character.dart';
import 'package:okeyx_mobile/widgets/living_pet.dart';

Future<void> _loadFonts() async {
  for (final f in const [('Nunito', 'assets/fonts/Nunito-900.ttf')]) {
    final loader = FontLoader(f.$1)..addFont(rootBundle.load(f.$2));
    await loader.load();
  }
}

Future<void> _precacheAll(WidgetTester tester, Iterable<String> assets) async {
  final ctx = tester.element(find.byType(Scaffold));
  await tester.runAsync(() async {
    for (final a in assets) {
      await precacheImage(AssetImage(a), ctx, onError: (_, __) {});
    }
  });
}

void main() {
  final goldens = Platform.environment.containsKey('OKEYX_GOLDENS');

  testWidgets('canlı karakterler tüm tepkileri çizer', (tester) async {
    if (goldens) await _loadFonts();
    tester.view.physicalSize = const Size(860, 760) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    const moods = CharMood.values;
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(fontFamily: 'Nunito', brightness: Brightness.dark),
      home: Scaffold(
        backgroundColor: const Color(0xFF14102A),
        body: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(children: [
            for (final id in [...kLiveCharacters.keys, ...kArtCharacters.keys])
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(children: [
                  SizedBox(width: 110, child: Text(kLiveCharacters[id]?.name ?? id, style: const TextStyle(fontSize: 11, color: Colors.white))),
                  for (final m in moods)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Column(children: [
                        LiveCharacter(id: id, size: 74, mood: m),
                        Text(m.name, style: const TextStyle(fontSize: 8, color: Colors.white60)),
                      ]),
                    ),
                ]),
              ),
          ]),
        ),
      ),
    ));
    await _precacheAll(tester, [for (final id in kArtCharacters.keys) for (final m in CharMood.values) artCharacterAsset(id, m)]);
    await tester.pump(const Duration(milliseconds: 900));
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(tester.takeException(), isNull);
    if (goldens) await expectLater(find.byType(Scaffold), matchesGoldenFile('goldens/canli_karakterler.png'));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('canlı evcil dost olaylara göre poz değiştirir', (tester) async {
    tester.view.physicalSize = const Size(600, 200) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        backgroundColor: Color(0xFF1B4A35),
        body: Row(children: [
          LivingPet(kind: 'cat', height: 120),
          LivingPet(kind: 'dog', height: 120, event: PetEvent.win),
          LivingPet(kind: 'cat', height: 120, event: PetEvent.lose),
          LivingPet(kind: 'dog', height: 120, event: PetEvent.turn, reduced: true),
        ]),
      ),
    ));
    await _precacheAll(tester, [for (final k in const ['cat', 'dog']) for (final p in const ['happy', 'celebrate', 'sad', 'attention']) 'assets/fun/mascots/${k}_$p.webp']);
    await tester.pump(const Duration(milliseconds: 600));
    // Yeniden boyutlanan webp'lerin çözülmesi gerçek zamanda biter.
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
      await tester.pump(const Duration(milliseconds: 300));
    }
    await tester.pump(const Duration(seconds: 3));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
    if (goldens) await expectLater(find.byType(Scaffold), matchesGoldenFile('goldens/canli_dostlar.png'));
    // Zamanlayıcılar kapansın.
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Aralık mağaza paketinin tüm görselleri yüklenir', (tester) async {
    if (goldens) await _loadFonts();
    tester.view.physicalSize = const Size(1100, 760) * 1.5;
    tester.view.devicePixelRatio = 1.5;
    addTearDown(tester.view.reset);
    final entries = kStoreArt.entries.toList();
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(fontFamily: 'Nunito', brightness: Brightness.dark),
      home: Scaffold(
        backgroundColor: const Color(0xFF14102A),
        body: Padding(
          padding: const EdgeInsets.all(6),
          child: Wrap(spacing: 4, runSpacing: 4, children: [
            for (final e in entries)
              SizedBox(
                width: 84,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  SizedBox(
                    width: 84,
                    height: 58,
                    child: Image.asset(e.value, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const ColoredBox(color: Colors.red, child: Center(child: Text('EKSİK')))),
                  ),
                  Text(e.key, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 7.5, color: Colors.white70)),
                ]),
              ),
          ]),
        ),
      ),
    ));
    await _precacheAll(tester, entries.map((e) => e.value));
    await tester.pump();
    expect(tester.takeException(), isNull);
    // Her görsel paket içinde gerçekten var (eksik dosya testi düşürür).
    for (final e in entries) {
      final data = await tester.runAsync(() => rootBundle.load(e.value));
      expect(data!.lengthInBytes, greaterThan(500), reason: e.key);
    }
    expect(find.text('EKSİK'), findsNothing);
    if (goldens) await expectLater(find.byType(Scaffold), matchesGoldenFile('goldens/magaza_paketi.png'));
  });
}
