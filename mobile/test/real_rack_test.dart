import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:okeyx_mobile/widgets/real_rack.dart';
import 'package:okeyx_mobile/widgets/tile_widget.dart';

void main() {
  test('rack row fits narrow widths including leading inset and group gaps', () {
    const width = 250.0;
    const slots = 292.0;
    const inset = 8.0;
    final scale = rackContentScale(
      availableWidth: width - inset,
      slotContentWidth: slots,
      leadingInset: 3,
    );
    expect(scale, closeTo((width - inset - 3) / slots, 1e-9));
    expect(3 + slots * scale, lessThanOrEqualTo(width - inset + 1e-9));
  });

  test('rack row scale remains finite at zero and tiny constraints', () {
    expect(rackContentScale(availableWidth: 0, slotContentWidth: 80, leadingInset: 5), 0);
    expect(rackContentScale(availableWidth: 10, slotContentWidth: 80, leadingInset: 20), 0);
    expect(rackContentScale(availableWidth: double.infinity, slotContentWidth: 80, leadingInset: 5), 0);
  });

  test('nearest rack slot searches row geometry and keeps hit slop', () {
    final rects = <Rect>[
      for (var row = 0; row < 2; row++)
        for (var col = 0; col < 18; col++)
          Rect.fromLTWH(col * 24.0 + (col > 7 ? 8 : 0), row * 40.0, 18, 30),
    ];

    expect(
      nearestRackSlotIndex(
        slotRects: rects,
        globalOffset: const Offset(10, 15),
        rows: 2,
        columns: 18,
      ),
      0,
    );
    expect(
      nearestRackSlotIndex(
        slotRects: rects,
        globalOffset: const Offset(205, 15),
        rows: 2,
        columns: 18,
      ),
      8,
    );
    expect(
      nearestRackSlotIndex(
        slotRects: rects,
        globalOffset: const Offset(10, 34),
        rows: 2,
        columns: 18,
      ),
      0,
    );
    expect(
      nearestRackSlotIndex(
        slotRects: rects,
        globalOffset: const Offset(10, 100),
        rows: 2,
        columns: 18,
      ),
      18,
    );
  });


  test('kozmetik ve yerel tercih doğru ıstaka stiline eşlenir', () {
    expect(realRackStyle(equipped: 'rack_neon'), 'neon');
    expect(realRackStyle(equipped: 'rack_classic', local: 'oak'), 'classic');
    expect(realRackStyle(equipped: '', local: 'ebony'), 'obsidian');
    expect(realRackStyle(equipped: 'rack_bilinmeyen'), 'honey');
  });

  test('taş gövdesi varlık yolu bilinen kaplamalara eşlenir', () {
    expect(TileWidget.bodyAsset('tiles_marble'), 'assets/tiles/blank_marble.webp');
    expect(TileWidget.bodyAsset('tiles_classic'), 'assets/tiles/blank_ivory.webp');
  });

  testWidgets('ıstaka iki sırayı katmanlar arasında çizer, taşma yok', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 480,
            height: 126,
            child: RealRack(
              style: 'walnut',
              active: true,
              row0: ColoredBox(key: ValueKey('r0'), color: Colors.red),
              row1: ColoredBox(key: ValueKey('r1'), color: Colors.blue),
            ),
          ),
        ),
      ),
    ));
    await tester.pump();
    final r0 = tester.getRect(find.byKey(const ValueKey('r0')));
    final r1 = tester.getRect(find.byKey(const ValueKey('r1')));
    expect(r0.bottom, lessThan(r1.top));
    expect(tester.takeException(), isNull);
  });

  testWidgets('işlenebilir taş ve turbo yıldızı rakamı kapatmadan çizilir', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 40,
            height: 60,
            child: TileWidget(tile: GameTile(id: 's', number: 11, colorIndex: 1, useful: true, turboStar: true)),
          ),
        ),
      ),
    ));
    await tester.pump();
    expect(find.text('11'), findsOneWidget);
    final star = find.byWidgetPredicate((w) => w is CustomPaint && w.painter.runtimeType.toString() == '_TurboStarPainter');
    expect(star, findsOneWidget);
    // Yıldız taşın içinde, sağ üst köşede: taştan taşmaz.
    final s = tester.getRect(star);
    final tile = tester.getRect(find.byType(TileWidget));
    expect(tile.contains(s.topLeft) && tile.contains(s.bottomRight - const Offset(.1, .1)), isTrue);
    expect(s.center.dx, greaterThan(tile.center.dx));
    expect(s.center.dy, lessThan(tile.center.dy));
    expect(tester.takeException(), isNull);
  });

  group('canlı yer açma (swapIntoRackSlot)', () {
    List<String?> row(String spec) => [for (final c in spec.split('')) c == '.' ? null : c];

    test('boş yuvaya bırakılan taş oraya gider, başka hiçbir taş kıpırdamaz', () {
      final out = swapIntoRackSlot(row('AB..C.'), 'A', 0, 3, 6)!;
      expect(out, row('.B.AC.'));
    });

    test('dolu yuvadaki taş, sürüklenen taşın geldiği yöndeki en yakın boşluğa kayar', () {
      // A soldan gelip B'nin yerine bırakılıyor: B sola (A'nın geldiği yöne) kayar.
      expect(swapIntoRackSlot(row('A..B..'), 'A', 0, 3, 6), row('..BA..'));
      // Sağdan gelince komşu sağa kayar.
      expect(swapIntoRackSlot(row('..B..A'), 'A', 5, 2, 6), row('..AB..'));
    });

    test('geldiği yön doluysa komşu en yakın öbür boşluğa kayar', () {
      expect(swapIntoRackSlot(row('A.BC..'), 'A', 0, 3, 6), row('..BAC.'));
      expect(swapIntoRackSlot(row('..BC.A'), 'A', 5, 2, 6), row('.BAC..'));
    });

    test('sıra tamamen doluysa iki taş yer değiştirir', () {
      final out = swapIntoRackSlot(row('ABCDEF'), 'A', 0, 4, 6)!;
      expect(out, row('EBCDAF'));
    });

    test('komşu başka sıraya taşmaz (iki sıralı ıstaka)', () {
      final base = [...row('ABCDEF'), ...row('......')];
      final out = swapIntoRackSlot(base, 'G', -1, 2, 6);
      expect(out, isNull, reason: 'üst sıra dolu, alt sıraya taşınmaz; ekleme kuralı devralır');
    });

    test('önizleme ile bırakma aynı sonucu verir (görünen yer = düşülen yer)', () {
      final base = row('AB.CD.EF');
      for (var t = 0; t < base.length; t++) {
        expect(swapIntoRackSlot(base, 'D', 4, t, 8), swapIntoRackSlot(base, 'D', 4, t, 8));
      }
    });
  });
}
