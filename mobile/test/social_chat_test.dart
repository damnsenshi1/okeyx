import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:okeyx_mobile/core/app_theme.dart';
import 'package:okeyx_mobile/widgets/chat_feed.dart';

/// 20.11.24 sohbet: sunucu mesajından ekran modeli (kozmetik, yanıt,
/// çıkartma, özel mesaj) ve balonların telefon boyutunda taşmadan çizimi.
void main() {
  final rich = <String, dynamic>{
    'id': 'm1',
    'player_id': 'p1',
    'name': 'Zeynep',
    'text': 'Geliyorum',
    'at': 1764950000,
    'reply': {'id': 'm0', 'name': 'Ali', 'text': 'Masa açan var mı?'},
    'cosmetics': {
      'badge': {'id': 'badge_crown', 'emoji': '👑'},
      'name_color': {'id': 'name_gold', 'color': '#FFD45A'},
      'title': {'id': 'title_okey_hunter', 'name': 'Okey Avcısı'},
      'frame': {'id': 'frame_gold'},
      'chat_fx': {'id': 'chat_fx_glow'},
      'elite': true,
    },
  };

  test('sunucu mesajı → ekran modeli', () {
    final l = ChatLine.fromMessage(rich, myId: 'p2', badge: 'VIP 3');
    expect(l.mine, isFalse);
    expect(l.replyName, 'Ali');
    expect(l.replyText, 'Masa açan var mı?');
    expect(l.badgeEmoji, '👑');
    expect(l.nameColor, '#FFD45A');
    expect(l.title, 'Okey Avcısı');
    expect(l.frameId, 'frame_gold');
    expect(l.chatFx, 'chat_fx_glow');
    expect(l.elite, isTrue);
    expect(l.badge, 'VIP 3');
    // Özel mesaj: "from" alanı ve "mine" bayrağı
    final dm = ChatLine.fromMessage({'id': 'd1', 'from': 'p2', 'name': 'Ben', 'text': '', 'at': 1, 'sticker': {'emoji': '🍵', 'label': 'Çaylar benden'}}, myId: 'p2', seen: true);
    expect(dm.mine, isTrue);
    expect(dm.stickerEmoji, '🍵');
    expect(dm.seen, isTrue);
    // Kozmetiği olmayan mesaj
    final plain = ChatLine.fromMessage({'id': 'x', 'player_id': 'p3', 'name': 'A', 'text': 'selam', 'at': 1}, myId: 'p2');
    expect(plain.badgeEmoji, isNull);
    expect(plain.nameColor, isNull);
    expect(chatFrameColor(null), isNull);
    expect(chatFrameColor('frame_gold'), isNotNull);
  });

  testWidgets('zengin balonlar telefon boyutunda taşmadan çizilir', (tester) async {
    tester.view.physicalSize = const Size(915, 412);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final lines = [
      ChatLine.fromMessage(rich, myId: 'p2', badge: 'YETKİLİ'),
      ChatLine.fromMessage({...rich, 'id': 'm2', 'text': '', 'reply': null, 'sticker': {'emoji': '🏆', 'label': 'Kazandım!'}, 'cosmetics': {'name_color': {'color': 'rainbow'}, 'chat_fx': {'id': 'chat_fx_royal'}}}, myId: 'p2'),
      ChatLine.fromMessage({'id': 'm3', 'player_id': 'p2', 'name': 'Ben', 'text': 'çok uzun bir mesaj ' * 12, 'at': 1764950100, 'deleted': false}, myId: 'p2', seen: true),
      ChatLine.fromMessage({'id': 'm4', 'player_id': 'p1', 'name': 'Zeynep', 'text': '', 'at': 1764950200, 'deleted': true}, myId: 'p2'),
    ];
    await tester.pumpWidget(MaterialApp(theme: buildOkeyXTheme(), home: Scaffold(body: SizedBox(width: 600, child: ChatFeed(live: lines)))));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
    expect(find.text('Kazandım!'), findsOneWidget);
    expect(find.text('Bu mesaj silindi.'), findsOneWidget);
    expect(find.textContaining('Ali: Masa açan'), findsOneWidget);
    expect(find.text('«Okey Avcısı»'), findsOneWidget);
    expect(find.text('ELITE'), findsWidgets);
    expect(find.byIcon(Icons.done_all_rounded), findsOneWidget);
  });

  testWidgets('seçili sohbet mesajları görsel olarak işaretlenir ve dokunmayı iletir', (tester) async {
    final own = ChatLine.fromMessage({...rich, 'player_id': 'p2'}, myId: 'p2');
    String? tapped;
    await tester.pumpWidget(MaterialApp(
      theme: buildOkeyXTheme(),
      home: Scaffold(
        body: ChatFeed(
          live: [own],
          selectedIds: const {'m1'},
          onTap: (line) => tapped = line.id,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Geliyorum'));
    expect(tapped, 'm1');
    expect(tester.takeException(), isNull);
  });
}
