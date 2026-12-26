// Madde 22: giriş ve kayıt ekranları küçük yatay telefonda taşmadan, e-posta
// formu klavye kapalıyken kaydırma gerektirmeden sığar.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:okeyx_mobile/core/remote_config.dart';
import 'package:okeyx_mobile/features/auth/auth_service.dart';
import 'package:okeyx_mobile/features/auth/login_screen.dart';

Future<void> _loadFonts() async {
  for (final f in const [('NunitoBlack', 'assets/fonts/NunitoBlack.ttf'), ('Nunito', 'assets/fonts/Nunito-800.ttf'), ('Fraunces', 'assets/fonts/Fraunces-700.ttf')]) {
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
  for (final (name, size, dpr) in const [('2400x1080', Size(800, 360), 3.0), ('dar_640', Size(640, 300), 2.0), ('tablet', Size(1024, 768), 1.5)]) {
    testWidgets('giriş ve kayıt $name taşmadan sığar', (tester) async {
      if (goldens) await _loadFonts();
      tester.view.physicalSize = size * dpr;
      tester.view.devicePixelRatio = dpr;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(fontFamily: 'Nunito', brightness: Brightness.dark),
        home: LoginScreen(auth: AuthService(), remoteConfig: const MobileRemoteConfig()),
      ));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pump(const Duration(seconds: 2));
      expect(tester.takeException(), isNull);
      // Üç giriş yolu da ekranda ve kaydırmadan görünür.
      for (final label in ['Google ile devam et', 'Misafir olarak oyna', 'E-posta ile giriş']) {
        final r = tester.getRect(find.text(label));
        expect(r.top >= 0 && r.bottom <= size.height && r.right <= size.width, isTrue, reason: label);
      }
      if (goldens) await expectLater(find.byType(LoginScreen), matchesGoldenFile('goldens/giris_ekrani_$name.png'));
      await tester.tap(find.text('E-posta ile giriş'));
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
      expect(find.text('GİRİŞ YAP'), findsOneWidget);
      // Giriş düğmesi kaydırmadan ekranda görünür.
      final r = tester.getRect(find.text('GİRİŞ YAP'));
      expect(r.bottom, lessThanOrEqualTo(size.height));
      if (goldens) await expectLater(find.byType(LoginScreen), matchesGoldenFile('goldens/giris_eposta_$name.png'));
      await tester.tap(find.text('KAYIT'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull);
      expect(tester.getRect(find.text('HESAP OLUŞTUR')).bottom, lessThanOrEqualTo(size.height));
      if (goldens) await expectLater(find.byType(LoginScreen), matchesGoldenFile('goldens/giris_kayit_$name.png'));
    });
  }
}
