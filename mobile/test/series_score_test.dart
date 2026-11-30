import 'package:flutter_test/flutter_test.dart';
import 'package:okeyx_mobile/features/table/series_score.dart';

/// X/101 açılış göstergesi: ıstakadaki geçerli perlerin anlık puanı.
/// Aynı örnekler sunucuda backend/tests/test_v28_series_score.py ile doğrulanır.
const cols = 18;
const rows = 2;

Map<String, dynamic> t(String id, int n, String c, {bool joker = false}) => {'id': id, 'n': n, 'c': c, 'joker': joker};

// 120 puanlık dizilim: 13'lü dört renk (52) + kırmızı 9-12 (42) + siyah 5-8 (26)
final hand = <Map<String, dynamic>>[
  t('r13', 13, 'red'), t('k13', 13, 'black'), t('b13', 13, 'blue'), t('y13', 13, 'yellow'),
  t('r9', 9, 'red'), t('r10', 10, 'red'), t('r11', 11, 'red'), t('r12', 12, 'red'),
  t('k5', 5, 'black'), t('k6', 6, 'black'), t('k7', 7, 'black'), t('k8', 8, 'black'),
  t('y2', 2, 'yellow'), t('b4', 4, 'blue'),
];

List<String?> rack(List<List<String>> groups, {List<String> loose = const []}) {
  final slots = List<String?>.filled(rows * cols, null);
  var i = 0;
  for (final g in groups) {
    for (final id in g) {
      slots[i++] = id;
    }
    i++; // grup arası boş yuva
  }
  var j = cols; // alt sıra: dağınık taşlar, aralarında boşluk
  for (final id in loose) {
    slots[j] = id;
    j += 2;
  }
  return slots;
}

int score(List<String?> slots, {List<Map<String, dynamic>>? h, Set<String> starts = const {}, List<List<String>> hints = const []}) =>
    rackSeriesScore(slots: slots, rows: rows, cols: cols, hand: h ?? hand, groupStarts: starts, hintGroups: hints);

void main() {
  final full = [
    ['r13', 'k13', 'b13', 'y13'],
    ['r9', 'r10', 'r11', 'r12'],
    ['k5', 'k6', 'k7', 'k8'],
  ];

  test('tam dizilim 120', () {
    expect(score(rack(full, loose: ['y2', 'b4'])), 120);
  });

  test('per bozulunca puan hemen düşer (120 → 94)', () {
    // siyah 6 serinin ortasından alınıp dağınık taşlara konur: 5 | 7-8 geçersiz
    final broken = [
      ['r13', 'k13', 'b13', 'y13'],
      ['r9', 'r10', 'r11', 'r12'],
      ['k5'],
      ['k7', 'k8'],
    ];
    expect(score(rack(broken, loose: ['y2', 'b4', 'k6'])), 94);
  });

  test('per bozup 100\'ün altına inince 100/101 değil gerçek değer', () {
    // kırmızı 12 ve siyah 8 dizilimden çıkar: 52 + 30 + 18 = 100
    final rearranged = [
      ['r13', 'k13', 'b13', 'y13'],
      ['r9', 'r10', 'r11'],
      ['k5', 'k6', 'k7'],
    ];
    expect(score(rack(rearranged, loose: ['y2', 'b4', 'r12', 'k8'])), 100);
  });

  test('taş eklenince puan artar, geri alınınca düşer', () {
    final withK9 = [...hand, t('k9', 9, 'black')];
    final grown = [
      ['r13', 'k13', 'b13', 'y13'],
      ['r9', 'r10', 'r11', 'r12'],
      ['k5', 'k6', 'k7', 'k8', 'k9'],
    ];
    expect(score(rack(grown, loose: ['y2', 'b4']), h: withK9), 129);
    expect(score(rack(full, loose: ['y2', 'b4', 'k9']), h: withK9), 120);
  });

  test('elden çıkan (atılan / işlenen) taş sayılmaz', () {
    final withoutR12 = hand.where((x) => x['id'] != 'r12').toList();
    // ıstaka yuvası henüz eski kimliği tutuyor olsa bile
    expect(score(rack(full, loose: ['y2', 'b4']), h: withoutR12), 52 + 30 + 26);
  });

  test('geçersiz gruplar sayılmaz', () {
    final bad = [
      ['r9', 'k6', 'b13'], // karışık
      ['r10', 'y2', 'r11'], // renk karışık
      ['k5', 'k7'], // 2 taş
    ];
    expect(score(rack(bad, loose: ['b4'])), 0);
    expect(scoreMeld([t('a', 5, 'red'), t('b', 5, 'red'), t('c', 5, 'blue')]), isNull); // aynı renk iki 5
    expect(scoreMeld([t('a', 12, 'red'), t('b', 13, 'red'), t('c', 1, 'red')]), isNull); // 13'ten sonra 1 yok
  });

  test('okey boşluğu doldurur ve en yüksek değeri alır (sunucuyla aynı)', () {
    expect(scoreMeld([t('a', 9, 'red'), t('j', 1, 'red', joker: true), t('c', 11, 'red')]), 30);
    expect(scoreMeld([t('a', 5, 'blue'), t('b', 6, 'blue'), t('j', 1, 'red', joker: true)]), 18);
    expect(scoreMeld([t('a', 12, 'black'), t('b', 13, 'black'), t('j', 1, 'red', joker: true)]), 36);
    expect(scoreMeld([t('a', 7, 'red'), t('b', 7, 'blue'), t('j', 1, 'red', joker: true)]), 21);
  });

  test('oyuncunun grup sınırı per böler', () {
    final slots = rack([
      ['k5', 'k6', 'k7', 'k8'],
    ]);
    expect(score(slots), 26);
    expect(score(slots, starts: {'k7'}), 0); // 5-6 | 7-8
  });

  test('sunucu ipucu grubu ıstakada bitişik değilse göstergeye karışmaz', () {
    final broken = [
      ['r13', 'k13', 'b13', 'y13'],
      ['r9', 'r10', 'r11', 'r12'],
      ['k5'],
      ['k7', 'k8'],
    ];
    final slots = rack(broken, loose: ['y2', 'b4', 'k6']);
    // Eski ipucu hâlâ siyah 5-8'i öneriyor: dizilimde bitişik olmadığı için sayılmaz.
    expect(score(slots, hints: full), 94);
    // Dizilimle örtüşen ipucu sayılır, ama toplam dizilimi geçemez.
    expect(score(rack(full), hints: full), 120);
  });

  test('her çağrı sıfırdan hesaplanır (önceki değer tutulmaz)', () {
    final a = rack(full, loose: ['y2', 'b4']);
    expect(score(a), 120);
    a[a.indexOf('k6')] = null;
    expect(score(a), 94);
  });

  test('SERİ AÇ yalnız geçerli perleri gönderir, dağınık taşlar elde kalır', () {
    final byId = {for (final x in hand) '${x['id']}': x};
    // seri + yanına konmuş dağınık taşlar tek grupta
    final melds = bestOrderedMelds(['r9', 'r10', 'r11', 'r12', 'y2', 'b4'], byId);
    expect(melds, [
      ['r9', 'r10', 'r11', 'r12'],
    ]);
    expect(bestOrderedMelds(['y2', 'k6', 'b4'], byId), isEmpty);
    final two = bestOrderedMelds(['k5', 'k6', 'k7', 'r13', 'k13', 'b13'], byId);
    expect(two, [
      ['k5', 'k6', 'k7'],
      ['r13', 'k13', 'b13'],
    ]);
  });
}
