// Ayarlar (yeni tasarım): altı bölüm de küçük telefonda ve tablette taşmadan
// çizilir; açma-kapama dokunuşu ayarı değiştirir.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:okeyx_mobile/core/remote_config.dart';
import 'package:okeyx_mobile/features/auth/auth_service.dart';
import 'package:okeyx_mobile/features/auth/profile_repository.dart';
import 'package:okeyx_mobile/features/settings/settings_screen.dart';
import 'package:okeyx_mobile/widgets/night_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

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

class _FakeRepository extends ProfileRepository {
  _FakeRepository() : super(SupabaseClient('https://ornek.invalid', 'anahtar', authOptions: const AuthClientOptions(autoRefreshToken: false)));
  UserPreferences? saved;
  @override
  Future<void> savePreferences(UserPreferences value) async => saved = value;
}

const _profile = PlayerProfile(userId: 'x', displayName: 'Furkan', avatarUrl: null, avatarSeed: null, isGuest: false, level: 26, xp: 216425, rating: 1000, coins: 1, diamonds: 0, gamesPlayed: 214, wins: 81);

void main() {
  final goldens = Platform.environment.containsKey('OKEYX_GOLDENS');
  const tabs = ['Profil', 'Oyun ve görünüm', 'Ses ve titreşim', 'Bildirimler', 'Hesap ve güvenlik', 'Destek ve yasal'];
  for (final (name, size, dpr) in const [('2400x1080', Size(800, 360), 2.0), ('dar', Size(600, 320), 2.0), ('tablet', Size(1024, 768), 1.0)]) {
    testWidgets('ayarlar $name: altı bölüm taşmadan', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await _fonts();
      tester.view.physicalSize = size * dpr;
      tester.view.devicePixelRatio = dpr;
      addTearDown(tester.view.reset);
      final repo = _FakeRepository();
      await tester.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(fontFamily: 'Nunito', brightness: Brightness.dark),
        home: SettingsScreen(
          profile: _profile,
          preferences: const UserPreferences(),
          repository: repo,
          auth: AuthService(),
          remoteConfig: const MobileRemoteConfig(),
          publicId: '101 482 73',
          league101: 'Altın',
          leagueDuz: 'Gümüş',
          onSupportTicket: (_, __, ___) async => const {},
          onProfileChanged: (_) {},
          onPreferencesChanged: (_) {},
        ),
      ));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
      await tester.pump(const Duration(milliseconds: 400));
      for (final (i, tab) in tabs.indexed) {
        await tester.tap(find.bySemanticsLabel(tab).first);
        await tester.pump();
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
        await tester.pump(const Duration(milliseconds: 400));
        if (goldens) await expectLater(find.byType(SettingsScreen), matchesGoldenFile('goldens/ayarlar_${name}_${i + 1}.png'));
        expect(tester.takeException(), isNull, reason: tab);
      }
      await tester.tap(find.bySemanticsLabel(tabs[2]).first);
      await tester.pump(const Duration(milliseconds: 300));
      final before = const UserPreferences().vibrationEnabled;
      final row = find.widgetWithText(NightRow, 'Titreşim');
      await tester.ensureVisible(row);
      await tester.tap(find.descendant(of: row, matching: find.byType(NightSwitch)));
      await tester.pump(const Duration(milliseconds: 300));
      expect(repo.saved?.vibrationEnabled, !before);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    });
  }
}
