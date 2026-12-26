// Masa kur (yeni tasarım): tek ekranda bütün seçenekler, taşma yok; seçimler
// oda kurma isteğine aynen gider.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:okeyx_mobile/features/lobby/create_table_screen.dart';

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

void main() {
  final goldens = Platform.environment.containsKey('OKEYX_GOLDENS');
  for (final (name, size, dpr) in const [('2400x1080', Size(800, 360), 2.0), ('dar', Size(640, 320), 2.0), ('tablet', Size(1024, 768), 1.0)]) {
    testWidgets('masa kur $name', (tester) async {
      await _fonts();
      tester.view.physicalSize = size * dpr;
      tester.view.devicePixelRatio = dpr;
      addTearDown(tester.view.reset);
      TableSetup? out;
      await tester.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(fontFamily: 'Nunito', brightness: Brightness.dark),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => out = await Navigator.of(context).push<TableSetup>(MaterialPageRoute(builder: (_) => const CreateTableScreen(initial: TableSetup(), playerName: 'Furkan', balance: 1400000, avatar: CircleAvatar(radius: 22)))),
            child: const Text('aç'),
          ),
        ),
      ));
      await tester.tap(find.text('aç'));
      await tester.pumpAndSettle();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
      await tester.pumpAndSettle();
      if (goldens) await expectLater(find.byType(CreateTableScreen), matchesGoldenFile('goldens/masakur_${name}_101.png'));
      expect(tester.takeException(), isNull);
      expect(find.text('20.000'), findsOneWidget);

      Future<void> tap(String text) async {
        await tester.ensureVisible(find.text(text).first);
        await tester.tap(find.text(text).first);
        await tester.pumpAndSettle();
      }

      await tap('Turbo ×10');
      expect(find.text('200.000'), findsOneWidget);
      await tap('Klasik Okey');
      expect(find.text('Katlama'), findsNothing); // Klasikte katlama ve turbo yok
      expect(find.text('20.000'), findsOneWidget);
      await tap('3 El');
      await tap('45 sn');
      await tap('Eşli');
      await tap('Botla doldur');
      await tap('Herkese açık');
      if (goldens) await expectLater(find.byType(CreateTableScreen), matchesGoldenFile('goldens/masakur_${name}_klasik.png'));
      expect(tester.takeException(), isNull);
      await tap('Masayı kur');
      expect(out, isNull); // şifreli masa şifresiz kurulmaz
      await tester.ensureVisible(find.byType(TextField));
      await tester.enterText(find.byType(TextField), '1234');
      await tester.pumpAndSettle();
      await tap('Masayı kur');
      final s = out!;
      expect((s.variant, s.turbo, s.rounds, s.turnSeconds, s.teamMode, s.botFill, s.password, s.entryFee), ('duz', false, 3, 45, 'paired', true, '1234', 5000));
      expect(s.name, 'Furkan Masası');
    });
  }
}
