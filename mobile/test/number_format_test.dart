import 'package:flutter_test/flutter_test.dart';
import 'package:okeyx_mobile/widgets/okx_kit.dart';

void main() {
  test('Türkçe kısa sayı biçimi tüm basamaklarda doğru', () {
    expect(okxShort(950), '950');
    expect(okxShort(12500), '12.500');
    expect(okxShort(250000), '250.000');
    expect(okxShort(1000000), '1 Mn');
    expect(okxShort(2500000), '2,5 Mn');
    expect(okxShort(459680000), '459 Mn');
    expect(okxShort(5000000000), '5 Mr');
    expect(okxShort(500000000000), '500 Mr');
    expect(okxShort(1200000000000), '1,2 Tn');
    expect(okxShort(3000000000000000), '3 Ktr');
    expect(okxShort(1000000000000000000), '1 Kn');
    expect(okxShort(-2500000), '-2,5 Mn');
  });

  test('Kısa tutar girişi: 5m, 2,5mn, 500bin, 1mr, 250k', () {
    expect(okxParseAmount('5m'), 5000000);
    expect(okxParseAmount('2,5 mn'), 2500000);
    expect(okxParseAmount('2.5M'), 2500000);
    expect(okxParseAmount('500bin'), 500000);
    expect(okxParseAmount('250k'), 250000);
    expect(okxParseAmount('1mr'), 1000000000);
    expect(okxParseAmount('1 milyar'), 1000000000);
    expect(okxParseAmount('1.250.000'), 1250000);
    expect(okxParseAmount('abc'), 0);
  });
}
