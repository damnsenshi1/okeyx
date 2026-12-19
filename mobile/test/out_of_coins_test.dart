import 'package:flutter_test/flutter_test.dart';
import 'package:okeyx_mobile/features/table/table_screen.dart';

// Aşama 1: altını masaya yetmeyen oyuncu maç dışındayken masadan çıkarılır.
void main() {
  Map<String, dynamic> st({String phase = 'waiting', bool finished = false, int chips = 500, int required = 1000, bool practice = false}) => {
        'phase': phase,
        'match_finished': finished,
        'viewer_chips': chips,
        'required_balance': required,
        'practice': practice,
      };

  test('bekleme odasında altın yetmiyorsa çıkarılır', () {
    expect(tableOutOfCoins(st()), isTrue);
    expect(tableOutOfCoins(st(chips: 1000)), isFalse);
  });

  test('maç bitince altın yetmiyorsa çıkarılır, maç sürerken dokunulmaz', () {
    expect(tableOutOfCoins(st(phase: 'finished', finished: true)), isTrue);
    expect(tableOutOfCoins(st(phase: 'finished', finished: false)), isFalse); // el arası
    expect(tableOutOfCoins(st(phase: 'play')), isFalse);
  });

  test('alıştırma, ücretsiz masa ve bilinmeyen bakiye çıkarmaz', () {
    expect(tableOutOfCoins(st(practice: true)), isFalse);
    expect(tableOutOfCoins(st(required: 0)), isFalse);
    expect(tableOutOfCoins({'phase': 'waiting', 'required_balance': 1000}), isFalse);
  });
}
