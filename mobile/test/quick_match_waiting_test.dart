// Hızlı oyun bekleme ekranı (premium yeniden tasarım): farklı telefon
// boyutlarında taşmadan çizilir. CI'da OKEYX_GOLDENS=1 ile PNG üretir.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:okeyx_mobile/features/table/quick_match_waiting_view.dart';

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

Widget _seat(String name, String status, {bool empty = false}) => SizedBox(
      width: 110,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 54,
          height: 54,
          decoration: BoxDecoration(shape: BoxShape.circle, color: empty ? const Color(0x33000000) : const Color(0xFF1C1237), border: Border.all(color: const Color(0xCCE8C478), width: empty ? 1.4 : 2.2)),
          child: Icon(empty ? Icons.add_rounded : Icons.person_rounded, color: const Color(0xCCE8C478)),
        ),
        const SizedBox(height: 4),
        Text(name, style: const TextStyle(color: Color(0xFFFFE3A0), fontWeight: FontWeight.w900, fontSize: 13)),
        Text(status, style: TextStyle(color: empty ? const Color(0xCCFFE3A0) : const Color(0xFF34E7A0), fontWeight: FontWeight.w900, fontSize: 10)),
      ]),
    );

void main() {
  final goldens = Platform.environment.containsKey('OKEYX_GOLDENS');
  for (final (name, size, dpr) in const [
    ('2400x1080', Size(800, 360), 3.0),
    ('kucuk_16x9', Size(640, 360), 2.0),
    ('dar_732', Size(732, 338), 3.0),
  ]) {
    testWidgets('hızlı oyun bekleme ekranı $name taşmadan çizilir', (tester) async {
      if (goldens) await _loadFonts();
      tester.view.physicalSize = size * dpr;
      tester.view.devicePixelRatio = dpr;
      addTearDown(tester.view.reset);
      final now = ValueNotifier<int>(1_000_000);
      await tester.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(fontFamily: 'Nunito', brightness: Brightness.dark),
        home: Scaffold(
          body: QuickMatchWaitingView(
            entryFee: 5000,
            variantLabel: 'KATLAMASIZ',
            turbo: false,
            assisted: true,
            occupiedCount: 1,
            botCount: 0,
            tableReady: false,
            fillAtMs: 1_012_000,
            nowMs: now,
            top: _seat('Bekleniyor', 'ARANIYOR…', empty: true),
            left: _seat('Bekleniyor', 'ARANIYOR…', empty: true),
            right: _seat('Bekleniyor', 'ARANIYOR…', empty: true),
            bottom: _seat('Furkan', 'HAZIR ✓'),
            onCancel: () {},
          ),
        ),
      ));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);
      expect(find.text('HIZLI OYUN'), findsOneWidget);
      expect(find.textContaining('Oyuncular aranıyor'), findsOneWidget);
      expect(find.text('İPTAL'), findsOneWidget);
      if (goldens) {
        await expectLater(find.byType(QuickMatchWaitingView), matchesGoldenFile('goldens/bekleme_hizli_$name.png'));
      }
    });
  }
}
