import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:okeyx_mobile/core/remote_config.dart';
import 'package:okeyx_mobile/features/auth/auth_service.dart';
import 'package:okeyx_mobile/features/auth/login_screen.dart';

void main() {
  for (final size in [
    const Size(568, 320),
    const Size(740, 360),
    const Size(915, 412),
  ]) {
    testWidgets('login and registration fit $size', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: LoginScreen(
            auth: AuthService(),
            remoteConfig: const MobileRemoteConfig(),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 2));
      await tester.tap(find.text('E-POSTA İLE GİR / KAYIT OL'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('GİRİŞ YAP'), findsOneWidget);
      await tester.tap(find.text('KAYIT'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(TextFormField), findsNWidgets(3));
      expect(find.byType(SingleChildScrollView), findsNothing);
      expect(
        tester.getRect(find.text('HESAP OLUŞTUR')).bottom,
        lessThanOrEqualTo(size.height),
      );
      expect(tester.takeException(), isNull);
    });
  }
}
