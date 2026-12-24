import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:okeyx_mobile/features/notifications/notifications_panel.dart';
import 'package:okeyx_mobile/features/table/table_screen.dart';
import 'package:okeyx_mobile/widgets/gift_art.dart';
import 'package:okeyx_mobile/widgets/okx_kit.dart';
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
    tester.view.physicalSize = const Size(1100, 640);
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
            // Turbo yıldızlı taşlar: yıldız rakamı örtmemeli (madde 24/26).
            SizedBox(
              height: 90,
              child: Row(children: [
                for (final t in const [(11, 0, 'tiles_obsidian'), (1, 1, 'tiles_royal'), (13, 2, 'tiles_ivory'), (10, 3, 'tiles_obsidian'), (7, 0, 'tiles_ivory')])
                  Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: AspectRatio(aspectRatio: .68, child: TileWidget(tile: GameTile(id: 's${t.$1}', number: t.$1, colorIndex: t.$2, turboStar: true), skinId: t.$3)),
                  ),
              ]),
            ),
            // Mücevherli kaplamalar, gerçek örtünün üstünde (sahip bildirimi 24.12.2026).
            const SizedBox(height: 8),
            Expanded(
              child: OkxFelt(
                theme: 'cloth_yildizli_gece',
                photo: true,
                child: Center(
                  child: SizedBox(
                    height: 100,
                    child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      for (final skin in const ['tiles_obsidyen_altin', 'tiles_zumrut_mermer', 'tiles_yesil_neon', 'tiles_ceviz', 'tiles_sedef'])
                        for (final t in const [(8, 2), (12, 0), (5, 1)])
                          Padding(padding: const EdgeInsets.only(right: 1), child: AspectRatio(aspectRatio: .68, child: TileWidget(tile: GameTile(id: '$skin${t.$1}', number: t.$1, colorIndex: skin == 'tiles_ceviz' && t.$1 == 5 ? 3 : t.$2), skinId: skin))),
                    ]),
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
      for (final a in const ['assets/textures/walnut.jpg', 'assets/tiles/blank_obsidian.webp', 'assets/tiles/blank_royal.webp', 'assets/tiles/blank_ivory.webp', 'assets/store/cloth/cloth_yildizli_gece.webp', 'assets/tiles/blank_obsidyen_altin.webp', 'assets/tiles/blank_zumrut_mermer.webp', 'assets/tiles/blank_yesil_neon.webp', 'assets/tiles/blank_ceviz.webp', 'assets/tiles/blank_sedef.webp']) {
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

  for (final view in const [(0, 'kazanan'), (2, 'kaybeden')]) {
    testWidgets('el sonu ekranı ${view.$2}', (tester) async {
      if (!Platform.environment.containsKey('OKEYX_GOLDENS')) return;
      await _loadFonts();
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1;
      final rows = <Map<String, dynamic>>[
        {'rank': 1, 'seat': 0, 'name': 'Furkan', 'remaining': 0, 'round_score': -101, 'total': -101, 'delta': 16500, 'bd': {'base': -101}, 'avatar_id': 'avatar_canli_kahveci'},
        {'rank': 2, 'seat': 1, 'name': 'Ali', 'remaining': 10, 'round_score': 10, 'total': 10, 'delta': 2500, 'bd': {'base': 10}, 'avatar_id': 'avatar_canli_zeyna'},
        {'rank': 3, 'seat': 2, 'name': 'Veli', 'remaining': 20, 'round_score': 20, 'total': 20, 'delta': -14000, 'bd': {'base': 20}},
        {'rank': 4, 'seat': 3, 'name': 'Ayşe', 'remaining': 80, 'round_score': 80, 'total': 80, 'delta': -14000, 'bd': {'base': 80}},
      ];
      await tester.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          backgroundColor: const Color(0xFF0E3B2A),
          body: Center(
            child: debugRoundResultDialog(
              title: view.$1 == 0 ? 'KAZANDIN!' : 'KAYBETTİN',
              rows: rows,
              matchFinished: true,
              turbo: true,
              multiplier: 14,
              viewerSeat: view.$1,
              roundIndex: 3,
              viewerBalance: 1250000,
              finishTag: 'OKEYLE BİTİŞ',
            ),
          ),
        ),
      ));
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await expectLater(find.byType(Scaffold), matchesGoldenFile('goldens/el_sonu_${view.$2}.png'));
    });
  }

  testWidgets('hediye çizimleri görsel', (tester) async {
    if (!Platform.environment.containsKey('OKEYX_GOLDENS')) return;
    await _loadFonts();
    tester.view.physicalSize = const Size(1240, 900);
    tester.view.devicePixelRatio = 1;
    final ids = GiftArt.ids.toList();
    await tester.pumpWidget(MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        backgroundColor: const Color(0xFF1C1236),
        body: Wrap(spacing: 6, runSpacing: 6, children: [
          for (final id in ids)
            SizedBox(
              width: 110,
              height: 112,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                GiftArtIcon(id, size: 80),
                const SizedBox(height: 4),
                Text(id, maxLines: 1, overflow: TextOverflow.clip, style: const TextStyle(color: Colors.white, fontSize: 11, height: 1.1)),
              ]),
            ),
        ]),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 50));
    await expectLater(find.byType(Scaffold), matchesGoldenFile('goldens/hediyeler.png'));
  });
}
