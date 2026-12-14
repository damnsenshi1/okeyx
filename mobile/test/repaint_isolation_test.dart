// Sürekli oynayan süs animasyonları (avatar çerçevesi, OYNA parlaması) kendi
// katmanında boyanmalı: yanlarındaki ekran parçaları her karede yeniden
// boyanırsa telefon kasar ve dokunuşlar geç algılanır.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:okeyx_mobile/widgets/animated_frame.dart';
import 'package:okeyx_mobile/widgets/okx_ds.dart';

class _PaintCounter extends CustomPainter {
  _PaintCounter(this.onPaint);
  final VoidCallback onPaint;
  @override
  void paint(Canvas canvas, Size size) => onPaint();
  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

Future<int> _siblingPaintsWhile(WidgetTester tester, Widget animated) async {
  var paints = 0;
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: Column(children: [
        SizedBox(width: 200, height: 80, child: CustomPaint(painter: _PaintCounter(() => paints++))),
        SizedBox(width: 200, height: 80, child: animated),
      ]),
    ),
  ));
  final before = paints;
  // 2 saniye boyunca 60 kare: animasyon her karede ilerler.
  for (var i = 0; i < 120; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
  return paints - before;
}

void main() {
  testWidgets('avatar çerçevesi animasyonu yanındaki ekranı yeniden boyatmaz', (tester) async {
    final n = await _siblingPaintsWhile(tester, const AnimatedFrame(child: SizedBox.expand()));
    expect(n, 0);
  });

  testWidgets('OYNA düğmesi parlaması yanındaki ekranı yeniden boyatmaz', (tester) async {
    final n = await _siblingPaintsWhile(tester, OkxPlayButton(onTap: () {}));
    expect(n, 0);
  });
}
