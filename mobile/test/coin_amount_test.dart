import 'package:flutter_test/flutter_test.dart';
import 'package:okeyx_mobile/core/coin_amount.dart';

void main() {
  test('kısa tutarlar', () {
    expect(parseCoinAmount('1500'), 1500);
    expect(parseCoinAmount('1.500.000'), 1500000);
    expect(parseCoinAmount('500k'), 500000);
    expect(parseCoinAmount('500 bin'), 500000);
    expect(parseCoinAmount('2m'), 2000000);
    expect(parseCoinAmount('2,5M'), 2500000);
    expect(parseCoinAmount('2.5 mn'), 2500000);
    expect(parseCoinAmount('3 milyon'), 3000000);
    expect(parseCoinAmount('1mr'), 1000000000);
    expect(parseCoinAmount('1,25 Mr'), 1250000000);
    expect(parseCoinAmount('2b'), 2000000000);
    expect(parseCoinAmount('1 milyar'), 1000000000);
  });
  test('geçersiz', () {
    expect(parseCoinAmount(''), 0);
    expect(parseCoinAmount('m'), 0);
    expect(parseCoinAmount('abc'), 0);
    expect(parseCoinAmount('-5m'), 0);
    expect(parseCoinAmount('5x'), 0);
  });
}
