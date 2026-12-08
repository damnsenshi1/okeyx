import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:okeyx_mobile/features/home/reward_fx.dart';

void main() {
  testWidgets('daily wheel fits phone and landscape layouts', (tester) async {
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    for (final size in [const Size(360, 640), const Size(400, 844), const Size(800, 360)]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: PrizeWheelDialog(
            reward: 1500,
            segments: const [500, 1000, 1500, 2500, 5000],
            reducedMotion: true,
            sound: false,
          ),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 16));
      expect(tester.takeException(), isNull, reason: 'wheel overflow at $size');
    }
  });
}
