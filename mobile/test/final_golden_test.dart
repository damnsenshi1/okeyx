import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:okeyx_mobile/features/notifications/notifications_panel.dart';
import 'package:okeyx_mobile/widgets/real_rack.dart';
import 'package:okeyx_mobile/widgets/tile_widget.dart';

/// 1.1.15 görsel kanıt: CI'da `OKEYX_GOLDENS=1 --update-goldens` ile PNG üretir.
/// Obsidyen set (madde 30) ve yeni bildirim paneli (madde 2/29).
Future<void> _loadFonts() async {
  for (final f in const [
    ('NunitoBlack', 'assets/fonts/NunitoBlack.ttf'),
    ('Nunito', 'assets/fonts/Nunito-900.ttf'),
  ]) {
    final loader = FontLoader(f.$1)..addFont(rootBundle.load(f.$2));
    await loader.load();
  }
}

Widget _row(List<(int, int)> tiles, String skin) => Row(children: [
      for (final t in tiles)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: .5),
          child: AspectRatio(aspectRatio: .68, child: TileWidget(tile: GameTile(id: 't${t.$1}-${t.$2}', number: t.$1, colorIndex: t.$2), skinId: skin)),
        ),
    ]);

void main() {
  testWidgets('obsidyen set görsel', (tester) async {
    if (!Platform.environment.containsKey('OKEYX_GOLDENS')) return;
    await _loadFonts();
    tester.view.physicalSize = const Size(1100, 520);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        backgroundColor: const Color(0xFF1C1529),
        body: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(children: [
            for (final skin in const ['tiles_obsidian', 'tiles_royal'])
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: SizedBox(
                  width: 1000,
                  child: AspectRatio(
                    aspectRatio: RealRackGeometry.aspect,
                    child: RealRack(
                      style: skin == 'tiles_obsidian' ? 'obsidian' : 'royal',
                      active: true,
                      row0: _row(const [(11, 1), (12, 1), (13, 1), (7, 3), (8, 3), (9, 3)], skin),
                      row1: _row(const [(8, 2), (9, 0), (13, 0), (11, 2), (1, 1), (5, 1), (7, 1), (1, 0), (2, 0), (5, 0)], skin),
                    ),
                  ),
                ),
              ),
          ]),
        ),
      ),
    ));
    await tester.runAsync(() async {
      final ctx = tester.element(find.byType(Scaffold));
      for (final a in const ['assets/textures/walnut.jpg', 'assets/tiles/blank_obsidian.webp', 'assets/tiles/blank_royal.webp']) {
        await precacheImage(AssetImage(a), ctx);
      }
    });
    await tester.pumpAndSettle();
    await expectLater(find.byType(Scaffold), matchesGoldenFile('goldens/obsidyen.png'));
  });

  testWidgets('bildirim paneli görsel', (tester) async {
    if (!Platform.environment.containsKey('OKEYX_GOLDENS')) return;
    await _loadFonts();
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final rows = <Map<String, dynamic>>[
      {'id': 'a', 'kind': 'invite', 'title': 'Masa daveti', 'message': 'Ali seni 101 masasına çağırıyor.', 'read': false, 'created_at': now - 30, 'data': {'room_id': 'r1'}},
      {'id': 'b', 'kind': 'social_transfer', 'title': 'Altın geldi 🪙', 'message': 'Veli sana toplam 3.500 altın gönderdi (2 kez).', 'read': false, 'created_at': now - 300, 'data': {'count': 2}},
      {'id': 'c', 'kind': 'friend_request', 'title': 'Arkadaşlık isteği', 'message': 'Ayşe seni arkadaş olarak eklemek istiyor.', 'read': false, 'created_at': now - 900, 'data': {'from_id': 'x'}},
      {'id': 'd', 'kind': 'friend_request', 'title': 'Arkadaşlık isteği', 'message': 'Can seni arkadaş olarak eklemek istiyor.', 'read': true, 'created_at': now - 4000, 'data': {'from_id': 'y', 'settled': true}},
      {'id': 'e', 'kind': 'support', 'title': 'Destek yanıtı', 'message': 'Talebin çözüldü.', 'read': true, 'created_at': now - 90000, 'data': {}},
    ];
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Builder(builder: (context) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          showNotificationsPanel(
            context,
            rows: () => rows,
            onMarkAllRead: () async {},
            onAction: (_, __) async {},
            onOpen: (_) async {},
            onDelete: (_) async {},
            onClearAll: () async {},
          );
        });
        return const Scaffold(backgroundColor: Color(0xFF120C22));
      }),
    ));
    await tester.pumpAndSettle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/bildirimler.png'));
  });
}
