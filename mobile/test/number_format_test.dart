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
}
