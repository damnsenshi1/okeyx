import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// Maç sonu sesleri: altın alan "KAZANDIN" + zafer fanfarı, kaybeden üzgün ses.
void main() {
  test('maç sonu ses dosyaları pakette var ve boş değil', () {
    for (final n in ['win_match', 'lose_match']) {
      final f = File('assets/sfx/$n.ogg');
      expect(f.existsSync(), isTrue, reason: '$n.ogg yok');
      expect(f.lengthSync(), greaterThan(2000), reason: '$n.ogg boş');
    }
  });

  test('masa ekranı altın alanı (2. dahil) kazanan sayar ve yeni sesleri çalar', () {
    final src = File('lib/features/table/table_screen.dart').readAsStringSync();
    expect(src.contains("viewerDelta > 0 || winningSeats.contains(viewerSeat)"), isTrue);
    expect(src.contains("viewerWon ? 'win_match' : 'lose_match'"), isTrue);
    expect(src.contains('firstPlace || viewerDelta > 0'), isTrue);
  });
}
