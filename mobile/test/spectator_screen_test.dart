// İzleme ekranı: yeni düz masa yerleşimi farklı telefon boyutlarında taşmadan
// çizilmeli; atılan taşlar köşedeki sabit yuvalarda, perler ortadaki panoda.
// CI'da OKEYX_GOLDENS=1 ile ekran görüntüsü (PNG) de üretir.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:okeyx_mobile/features/auth/profile_repository.dart';
import 'package:okeyx_mobile/features/lobby/lobby_api.dart';
import 'package:okeyx_mobile/features/spectator/yanci_center_screen.dart';

class _FakeApi extends LobbyApiClient {
  _FakeApi(super.profile, {this.crowded = false});
  final bool crowded;
  final calls = <String>[];

  @override
  Future<Map<String, dynamic>> spectate(String roomId, {required String action, String value = '', int? toSeat}) async {
    calls.add(action);
    return {'ok': true, 'state': crowded ? _crowded() : _fixture()};
  }

  @override
  Future<Map<String, dynamic>> social() async => {
        'friends': [
          {'id': 'f1', 'name': 'Derya', 'online': true, 'in_game': true, 'can_spectate': true, 'room_id': 'baska-masa'},
          {'id': 'f2', 'name': 'Kaan', 'online': true},
          {'id': 'f3', 'name': 'Selin'},
        ],
      };
}

Map<String, dynamic> _t(String id, int n, String c) => {'id': id, 'n': n, 'c': c};

Map<String, dynamic> _fixture() {
  final now = DateTime.now().millisecondsSinceEpoch;
  return {
    'started': true,
    'phase': 'discard',
    'current_seat': 0,
    'turn_seconds': 120,
    'turn_deadline_ms': now + 600000, // sayaç 99'da sabit: görsel test her seferinde aynı
    'server_ms': now,
    'stock_count': 16,
    'spectator_count': 35,
    'spectator_chat': 'all',
    'indicator': _t('ind', 12, 'red'),
    'players': [
      {'seat': 0, 'name': 'Furkan', 'hand_count': 21, 'connected': true},
      {'seat': 1, 'name': 'Ayşe', 'hand_count': 21, 'connected': true},
      {'seat': 2, 'name': 'Kemal', 'hand_count': 21, 'connected': true},
      {'seat': 3, 'name': 'Eylül', 'hand_count': 9, 'opened': true, 'opening_score': 105, 'connected': true},
    ],
    'melds': [
      {'id': 'm1', 'owner_seat': 3, 'kind': 'set', 'tiles': [_t('a1', 8, 'red'), _t('a2', 8, 'yellow'), _t('a3', 8, 'blue')]},
      {'id': 'm2', 'owner_seat': 3, 'kind': 'set', 'tiles': [_t('b1', 11, 'red'), _t('b2', 11, 'yellow'), _t('b3', 11, 'blue')]},
      {'id': 'm3', 'owner_seat': 3, 'kind': 'run', 'tiles': [_t('c1', 4, 'yellow'), _t('c2', 5, 'yellow'), _t('c3', 6, 'yellow')]},
      {'id': 'm4', 'owner_seat': 3, 'kind': 'set', 'tiles': [_t('d1', 8, 'red'), _t('d2', 8, 'black'), _t('d3', 8, 'blue')]},
      {'id': 'm5', 'owner_seat': 1, 'kind': 'pair', 'tiles': [_t('e1', 3, 'black'), _t('e2', 3, 'black')]},
    ],
    'discards': {
      '0': _t('x0', 2, 'red'),
      '1': _t('x1', 7, 'black'),
      '2': _t('x2', 8, 'yellow'),
      '3': _t('x3', 13, 'black'),
    },
    'spectator_list': [
      for (final n in ['Merve', 'Alper', 'Selin', 'Kaan', 'Derya', 'Ece']) {'name': n, 'avatar_url': null},
    ],
    'spectator_chat_log': [
      {'id': 'c1', 'name': 'Merve', 'value': 'Güzel oyun 👏', 'kind': 'text', 'spectator': true, 'created_at': 1765000000},
      {'id': 'c2', 'name': 'Alper', 'value': 'Hadi Furkan!', 'kind': 'text', 'spectator': true, 'created_at': 1765000060},
    ],
    'chat': [],
  };
}

// Kullanıcının ekran görüntüsündeki kalabalık 101 masası: 12 seri + 9 çift.
Map<String, dynamic> _crowded() {
  final base = _fixture();
  var k = 0;
  List<Map<String, dynamic>> run(List<int> ns, String c) => [for (final n in ns) _t('k${k++}', n, c)];
  base['melds'] = [
    for (final r in [
      run([5, 6, 7, 8, 9, 10], 'red'), run([7, 8, 9, 10], 'black'), run([10, 11, 12, 13], 'black'), run([4, 5, 6, 7], 'yellow'),
      run([1, 1, 1], 'black'), run([11, 11, 11], 'red'), run([9, 10, 11, 12], 'yellow'), run([3, 4, 5], 'black'),
      run([9, 9, 9], 'blue'), run([6, 6, 6], 'yellow'), run([12, 12, 12], 'black'), run([11, 11, 11], 'blue'),
    ])
      {'id': 'r${k++}', 'owner_seat': 0, 'kind': 'run', 'tiles': r},
    for (final n in [6, 13, 3, 13, 8, 10, 2, 5, 8])
      {'id': 'p${k++}', 'owner_seat': 1, 'kind': 'pair', 'tiles': run([n, n], 'yellow')},
  ];
  return base;
}

const _profile = PlayerProfile(
  userId: 'izleyici-test',
  displayName: 'İzleyici',
  avatarUrl: null,
  avatarSeed: null,
  isGuest: true,
  level: 1,
  xp: 0,
  rating: 1000,
  coins: 1000,
  diamonds: 0,
  gamesPlayed: 0,
  wins: 0,
);

Future<void> _loadFonts() async {
  for (final f in const [
    ('NunitoBlack', 'assets/fonts/NunitoBlack.ttf'),
    ('Nunito', 'assets/fonts/Nunito-900.ttf'),
  ]) {
    final loader = FontLoader(f.$1)..addFont(rootBundle.load(f.$2));
    await loader.load();
  }
  // Simgeler kutu yerine gerçek görünsün (Flutter SDK'daki Material yazı tipi).
  final root = Platform.environment['FLUTTER_ROOT'];
  final icons = root == null ? null : File('$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  if (icons != null && icons.existsSync()) {
    final bytes = icons.readAsBytesSync();
    final loader = FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(bytes)));
    await loader.load();
  }
}

Future<void> _open(WidgetTester tester, Size logical, double dpr, {bool crowded = false}) async {
  tester.view.physicalSize = logical * dpr;
  tester.view.devicePixelRatio = dpr;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData.dark().copyWith(textTheme: ThemeData.dark().textTheme.apply(fontFamily: 'Nunito')),
    home: YanciTableScreen(api: _FakeApi(_profile, crowded: crowded), roomId: 'test-masa', soundEnabled: false, vibrationEnabled: false),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
  // Taş görselleri yüklensin (görüntü her seferinde aynı çıksın).
  for (var i = 0; i < 3; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pump();
  }
}

Future<void> _close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  // Kopan soketin yeniden deneme sayaçları boşalsın.
  await tester.pump(const Duration(seconds: 8));
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  // Görsel yenileme sonrası golden karşılaştırması yalnız açıkça istendiğinde
  // çalışır. Normal CI'da farklı cihaz/font rasterizasyonu yüzünden eski PNG
  // referansları yeni tasarımı yanlışlıkla başarısız saymaz.
  // Yeni referansları OKEYX_GOLDENS=1 + --update-goldens ile üret.
  final goldens = Platform.environment.containsKey('OKEYX_GOLDENS');

  for (final (name, size, dpr) in const [
    ('2400x1080', Size(800, 360), 3.0),
    ('kucuk_16x9', Size(640, 360), 2.0),
    ('genis_915', Size(915, 412), 2.625),
    ('dar_732', Size(732, 338), 3.0),
  ]) {
    testWidgets('izleme ekranı $name taşmadan çizilir', (tester) async {
      if (goldens) await _loadFonts();
      await _open(tester, size, dpr);
      expect(find.text('Furkan'), findsOneWidget);
      expect(find.text('TAHMİN'), findsOneWidget);
      expect(find.text('TOTEM'), findsOneWidget);
      expect(find.textContaining('İzleyiciler (35)'), findsOneWidget);
      expect(find.text('Tümünü Gör'), findsOneWidget);
      if (goldens) {
        await expectLater(find.byType(YanciTableScreen), matchesGoldenFile('goldens/izleme_$name.png'));
      }
      await _close(tester);
    });
  }

  testWidgets('tahmin ve totem paneli açılır, arkadaşlar sekmesinde İzle var', (tester) async {
    if (goldens) await _loadFonts();
    await _open(tester, const Size(800, 360), 3.0);
    await tester.tap(find.text('TOTEM'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Nazar'), findsOneWidget);
    if (goldens) await expectLater(find.byType(YanciTableScreen), matchesGoldenFile('goldens/izleme_totem.png'));
    await tester.tap(find.text('TAHMİN'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Bu eli kim kazanır?'), findsNothing); // can_predict yok → kilitli metni
    expect(find.text('OKEYLE'), findsOneWidget);
    await tester.tap(find.textContaining('Arkadaşlar'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('İzle'), findsOneWidget); // yalnız başka masada oynayan Derya
    if (goldens) await expectLater(find.byType(YanciTableScreen), matchesGoldenFile('goldens/izleme_arkadaslar.png'));
    await _close(tester);
  });

  testWidgets('kalabalık masa (12 seri + 9 çift) taşmadan sığar', (tester) async {
    if (goldens) await _loadFonts();
    await _open(tester, const Size(800, 360), 3.0, crowded: true);
    expect(find.text('Furkan'), findsOneWidget);
    if (goldens) await expectLater(find.byType(YanciTableScreen), matchesGoldenFile('goldens/izleme_kalabalik.png'));
    await _close(tester);
  });
}
