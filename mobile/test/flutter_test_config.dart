// Görsel testler (sahip isteği 14.12, denetim maddesi 3): referans görüntüler
// test/goldens/ içinde kayıtlı; her test çalıştırmasında karşılaştırılır,
// fark varsa test KALIR. Yazı tipi kenar yumuşatması gibi çok küçük piksel
// farkları (%0,5'e kadar) yok sayılır; gerçek bir yerleşim bozulması bundan
// çok daha büyük fark üretir.
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  final current = goldenFileComparator;
  if (current is LocalFileComparator) {
    goldenFileComparator = _TolerantComparator(Uri.parse('${current.basedir}okeyx_test.dart'), .005);
  }
  await testMain();
}

class _TolerantComparator extends LocalFileComparator {
  _TolerantComparator(super.testFile, this.tolerance);
  final double tolerance;

  @override
  Future<bool> compare(Uint8List imageBytes, Uri golden) async {
    final result = await GoldenFileComparator.compareLists(imageBytes, await getGoldenBytes(golden));
    if (result.passed || result.diffPercent <= tolerance) {
      result.dispose();
      return true;
    }
    final error = await generateFailureOutput(result, golden, basedir);
    result.dispose();
    throw FlutterError(error);
  }
}
