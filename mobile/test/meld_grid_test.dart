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
}
