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

  // Sahip bildirimi 20.12.2026: "param var, menüye basıyorum altının yok diyor".
  test('maç sonu MENÜ altın kontrolü yapmaz, yalnız TEKRAR OYNA yapar', () {
    final poor = st(phase: 'finished', finished: true);
    expect(matchEndNeedsCoins('menu', poor, 10), isFalse);
    expect(matchEndNeedsCoins(null, poor, 10), isFalse);
    expect(matchEndNeedsCoins('rematch', poor, null), isTrue);
    final rich = st(phase: 'finished', finished: true, chips: 29400000000, required: 50000000);
    expect(matchEndNeedsCoins('rematch', rich, 29400000000), isFalse);
    expect(matchEndNeedsCoins('rematch', rich, 10), isTrue);
  });

  // Sahip bildirimi 24.12.2026: ilk "lobiye dön" başarılıydı, sonraki basışlar
  // 401 alıp "gönderilemedi" diyordu; oyuncu masada kalıyordu.
  test('zaten çıkılmış masa hatası lobiye geçirir, bağlantı hatası geçirmez', () {
    expect(leaveErrorMeansAlreadyLeft('invalid_reconnect_token'), isTrue);
    expect(leaveErrorMeansAlreadyLeft('GameApiException: room_not_found'), isTrue);
    expect(leaveErrorMeansAlreadyLeft('http_401'), isTrue);
    expect(leaveErrorMeansAlreadyLeft('SocketException: Failed host lookup'), isFalse);
    expect(leaveErrorMeansAlreadyLeft('TimeoutException'), isFalse);
  });
}
