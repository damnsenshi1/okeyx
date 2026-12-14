import 'package:flutter_test/flutter_test.dart';
import 'package:okeyx_mobile/features/table/meld_grid.dart';

MapEntry<String, int> m(String id, int len) => MapEntry(id, len);

void main() {
  group('101 Plus tarzı per panosu (placeMeldsOnGrid)', () {
    test('perler soldan sağa, sığmayan alt satıra; her perin yanında boşluk ve işleme payı', () {
      final p = placeMeldsOnGrid(melds: [m('a', 3), m('b', 4), m('c', 3)], cols: 12);
      expect(p['a'], const MeldCell(0, 0)); // 0-2 taş, 3 boşluk, 4 işleme payı
      expect(p['b'], const MeldCell(0, 5)); // 5-8 taş, 9 boşluk, 10 pay
      expect(p['c'], const MeldCell(1, 0)); // 11'den 3 taşlık yer yok → alt satır
      expect(meldGridRowCount(p), 2);
    });

    test('yeni per gelince eski perler yerinden OYNAMAZ', () {
      final first = placeMeldsOnGrid(melds: [m('a', 3), m('b', 4)], cols: 14);
      final second = placeMeldsOnGrid(melds: [m('x', 5), m('a', 3), m('b', 4)], cols: 14, previous: first);
      expect(second['a'], first['a']);
      expect(second['b'], first['b']);
      expect(second.containsKey('x'), isTrue);
    });

    test('taş işlenince per yerinde uzar (işleme payını kullanır), komşusu kaymaz', () {
      final first = placeMeldsOnGrid(melds: [m('a', 3), m('b', 3)], cols: 20);
      final grown = placeMeldsOnGrid(melds: [m('a', 4), m('b', 3)], cols: 20, previous: first);
      expect(grown['a'], first['a']);
      expect(grown['b'], first['b']);
    });

    test('uzayıp komşusuna çarpan per yeni bir boş yere taşınır, komşu yerinde kalır', () {
      final first = placeMeldsOnGrid(melds: [m('a', 3), m('b', 3)], cols: 20);
      final grown = placeMeldsOnGrid(melds: [m('a', 6), m('b', 3)], cols: 20, previous: first);
      expect(grown['b'], first['b']);
      expect(grown['a'], isNot(first['a']));
    });

    test('yeni per başka bir perin işleme payına konmaz', () {
      final p = placeMeldsOnGrid(melds: [m('a', 3), m('b', 2)], cols: 9);
      // a: 0-2, boşluk 3, pay 4. b (2 taş + boşluk + pay = 4) 5'ten başlar.
      expect(p['b'], const MeldCell(0, 5));
    });

    test('perler hiçbir zaman üst üste binmez ve satırdan taşmaz', () {
      final melds = [for (var i = 0; i < 24; i++) m('p$i', 2 + i % 5)];
      final p = placeMeldsOnGrid(melds: melds, cols: 17);
      final used = <String>{};
      for (final e in melds) {
        final c = p[e.key]!;
        expect(c.col + e.value <= 17, isTrue);
        for (var k = 0; k < e.value; k++) {
          expect(used.add('${c.row}:${c.col + k}'), isTrue, reason: '${e.key} başka perle çakıştı');
        }
      }
    });

    test('sütun sayısı küçülünce artık sığmayan per yeniden yerleşir', () {
      final first = placeMeldsOnGrid(melds: [m('a', 3), m('b', 5)], cols: 14);
      final narrow = placeMeldsOnGrid(melds: [m('a', 3), m('b', 5)], cols: 8, previous: first);
      expect(narrow['a'], first['a']);
      expect(narrow['b']!.col + 5 <= 8, isTrue);
    });
  });

  group('düzenli pano (packMeldColumns): 2 eşit sütun', () {
    test('perler soldan sağa, yukarıdan aşağıya; her biri kutusunun solunda', () {
      final p = packMeldColumns([3, 4, 3, 5], cap: 6);
      expect(p, const [MeldSlot(0, 0, 1), MeldSlot(0, 1, 1), MeldSlot(1, 0, 1), MeldSlot(1, 1, 1)]);
    });

    test('kutuya sığmayan uzun per bütün satırı kaplar', () {
      final p = packMeldColumns([3, 8, 4], cap: 6);
      expect(p[0], const MeldSlot(0, 0, 1));
      expect(p[1], const MeldSlot(1, 0, 2));
      // Kısa per üstteki boş kutuya girer: boşluk kalmaz.
      expect(p[2], const MeldSlot(0, 1, 1));
      expect(meldSlotRows(p), 2);
    });

    test('yeni per sona eklenince eski perlerin kutusu değişmez', () {
      final a = packMeldColumns([3, 4, 5], cap: 6);
      final b = packMeldColumns([3, 4, 5, 3], cap: 6);
      expect(b.sublist(0, 3), a);
    });

    test('kutular hiçbir zaman çakışmaz ve satırdan taşmaz', () {
      final lens = [for (var i = 0; i < 30; i++) 2 + (i * 7) % 12];
      final p = packMeldColumns(lens, cap: 5);
      final used = <String>{};
      for (final s in p) {
        expect(s.col + s.span <= 2, isTrue);
        for (var k = 0; k < s.span; k++) {
          expect(used.add('${s.row}:${s.col + k}'), isTrue);
        }
      }
    });

    test('tek sütun (çift alanı): her çift kendi satırında', () {
      final p = packMeldColumns([2, 2, 2], cap: 4, cols: 1);
      expect(p, const [MeldSlot(0, 0, 1), MeldSlot(1, 0, 1), MeldSlot(2, 0, 1)]);
    });
  });

  group('fitMeldColumns: kalabalık panoda boş genişlik kullanılır', () {
    // Ekran görüntüsündeki 101 masası: 12 seri, pano ~560×300.
    const crowded = [6, 4, 4, 4, 3, 4, 3, 3, 3, 3, 3, 3];

    test('az per: 2 sütun kalır, taşlar büyük', () {
      final f = fitMeldColumns(const [3, 4, 3], width: 560, height: 300, cols: 2, maxCols: 4, startTw: 30, minTw: 12);
      expect(f.cols, 2);
      expect(f.tw, 30);
      expect(f.fits, isTrue);
    });

    test('çok per (telefondaki seri alanı ~295×163): sütun eklenir, taşlar büyür, hepsi sığar', () {
      final two = fitMeldColumns(crowded, width: 295, height: 163, cols: 2, maxCols: 2, startTw: 30, minTw: 9);
      final f = fitMeldColumns(crowded, width: 295, height: 163, cols: 2, maxCols: 4, startTw: 30, minTw: 9);
      expect(f.fits, isTrue);
      expect(f.cols, greaterThan(2));
      expect(f.tw, greaterThan(two.tw * 1.25)); // 2 sütunda ~11.5, şimdi ~15.5
      expect(meldSlotRows(f.slots) * f.rowH - 4, lessThanOrEqualTo(164));
    });

    test('çiftler: önce tek sütun, kalabalıkta sütun eklenir', () {
      final few = fitMeldColumns(const [2, 2, 2], width: 300, height: 300, cols: 1, maxCols: 3, startTw: 30, minTw: 12);
      expect(few.cols, 1);
      final many = fitMeldColumns(List<int>.filled(9, 2), width: 300, height: 300, cols: 1, maxCols: 3, startTw: 30, minTw: 12);
      expect(many.fits, isTrue);
      expect(many.cols, greaterThan(1));
      expect(many.tw, greaterThanOrEqualTo(30 * .72));
    });
  });

  group('101 Plus ızgara düzeni (flowMelds / fitMeldFlow)', () {
    test('perler soldan sağa art arda, arada bir boş hücre, satır dolunca alta', () {
      // 12 hücrelik satır: 3+1+4+1 = 9, sonraki 3'lük per 9..11'e sığar; 4'lük alta iner.
      expect(flowMelds(const [3, 4, 3, 4], 12), const [MeldSlot(0, 0, 3), MeldSlot(0, 4, 4), MeldSlot(0, 9, 3), MeldSlot(1, 0, 4)]);
    });

    test('kalabalık masa (12 seri, ~295×163): hepsi sığar, taşlar eskisinden büyük', () {
      const crowded = [6, 4, 4, 4, 3, 4, 3, 3, 3, 3, 3, 3];
      final f = fitMeldFlow(crowded, width: 295, height: 163, startTw: 30, minTw: 9);
      expect(f.fits, isTrue);
      expect(f.tw, greaterThan(14)); // eski düzende ~9-10'du ve son sıra taşıyordu
      // Hiçbir per satırdan taşmaz.
      for (final s in f.slots) {
        expect(s.col + s.span, lessThanOrEqualTo(f.cols));
      }
    });

    test('az per: taşlar en büyük boyda kalır', () {
      final f = fitMeldFlow(const [3, 3], width: 295, height: 163, startTw: 30, minTw: 9);
      expect(f.tw, 30);
      expect(f.fits, isTrue);
    });
  });
}
