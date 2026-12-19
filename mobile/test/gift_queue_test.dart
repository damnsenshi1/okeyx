import 'package:flutter_test/flutter_test.dart';
import 'package:okeyx_mobile/features/table/table_screen.dart';

// Madde 5: eş zamanlı çok hediyede kuyruk uzamaz; büyük hediyeler ve son gelen korunur.
void main() {
  bool big(Map<String, dynamic> g) => g['big'] == true;

  test('kuyruk en fazla 6, önce eski küçükler atlanır', () {
    final q = [
      for (var i = 0; i < 10; i++) {'id': 'k$i', 'big': i == 1 || i == 3},
    ];
    trimGiftQueue(q, big);
    expect(q.length, 6);
    expect(q.map((g) => g['id']), containsAll(['k1', 'k3', 'k9']));
  });

  test('kısa kuyruk değişmez', () {
    final q = [
      {'id': 'a'},
      {'id': 'b'},
    ];
    trimGiftQueue(q, big);
    expect(q.map((g) => g['id']).toList(), ['a', 'b']);
  });

  test('hepsi büyükse en eskisi atlanır', () {
    final q = [for (var i = 0; i < 8; i++) {'id': 'b$i', 'big': true}];
    trimGiftQueue(q, big);
    expect(q.first['id'], 'b2');
    expect(q.length, 6);
  });
}
