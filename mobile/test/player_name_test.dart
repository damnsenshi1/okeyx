import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:okeyx_mobile/core/player_name_text.dart';
import 'package:okeyx_mobile/core/remote_config.dart';
import 'package:okeyx_mobile/features/auth/auth_service.dart';
import 'package:okeyx_mobile/features/auth/login_screen.dart';
import 'package:okeyx_mobile/features/auth/profile_repository.dart';
import 'package:okeyx_mobile/features/settings/settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _profile = PlayerProfile(userId: 'u1', displayName: 'Ali', avatarUrl: null, avatarSeed: 'teal', isGuest: false, level: 3, xp: 10, rating: 1000, coins: 5, diamonds: 1, gamesPlayed: 0, wins: 0);

class _Repo implements ProfileRepository {
  final saved = <String>[];
  @override
  Future<PlayerProfile> updateProfile({required String displayName, String? avatarUrl, String? avatarSeed}) async {
    saved.add(displayName);
    return _profile.copyWith(displayName: displayName);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('sunucu kodları Türkçe söylenir', () {
    expect(playerNameProblem('name_taken'), 'Bu ad alınmış.');
    expect(playerNameSuggestions({'suggestions': ['a', 'b', 'c', 'd']}), ['a', 'b', 'c']);
  });

  for (final size in const [Size(800, 360), Size(600, 320)]) {
    testWidgets('ayarlar ${size.width.toInt()}: alınmış ad kaydedilmez, öneriye dokununca alınır', (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final repo = _Repo();
      final claims = <String>[];
      Future<Map<String, dynamic>> check(String n) async => n == 'Furkan'
          ? {'ok': false, 'code': 'name_taken', 'suggestions': ['FurkanUsta', 'Furkan53', 'Furkan101']}
          : {'ok': true, 'name': n};
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData(brightness: Brightness.dark),
        home: SettingsScreen(
          onCheckName: check,
          onClaimName: (n) { claims.add(n); return check(n); },
          profile: _profile,
          preferences: const UserPreferences(),
          repository: repo,
          auth: AuthService(),
          remoteConfig: const MobileRemoteConfig(),
          onProfileChanged: (_) {},
          onPreferencesChanged: (_) {},
        ),
      ));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.enterText(find.byType(TextField).first, 'Furkan');
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pump();
      expect(find.text('Bu ad alınmış.'), findsOneWidget);
      await tester.ensureVisible(find.text('Kaydet').first);
      await tester.tap(find.text('Kaydet').first);
      await tester.pump(const Duration(milliseconds: 100));
      expect(repo.saved, isEmpty);
      await tester.ensureVisible(find.text('Furkan53'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('Furkan53'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(repo.saved, ['Furkan53']);
      expect(claims, ['Furkan', 'Furkan53']);
      expect(find.text('Bu ad alınmış.'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
    });
  }

  testWidgets('kayıt: alınmış adla hesap açılmaz', (tester) async {
    tester.view.physicalSize = const Size(800, 360);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var asked = '';
    await tester.pumpWidget(MaterialApp(home: LoginScreen(
      auth: AuthService(),
      remoteConfig: const MobileRemoteConfig(),
      checkName: (n) async { asked = n; return {'ok': false, 'code': 'name_taken', 'suggestions': ['Furkan53']}; },
    )));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('E-posta ile giriş'));
    await tester.pump(const Duration(milliseconds: 500));
    final reg = find.textContaining(RegExp('kayıt|üye ol|KAYIT', caseSensitive: false));
    await tester.ensureVisible(reg.first);
    await tester.tap(reg.first);
    await tester.pump(const Duration(milliseconds: 500));
    final f = find.byType(TextFormField);
    expect(f, findsNWidgets(3));
    await tester.enterText(f.at(0), 'Furkan');
    await tester.enterText(f.at(1), 'a@b.co');
    await tester.enterText(f.at(2), 'parola123');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump(const Duration(milliseconds: 300));
    expect(asked, 'Furkan');
    expect(find.textContaining('Bu ad alınmış. Boşta: Furkan53'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
