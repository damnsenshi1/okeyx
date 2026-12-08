import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:okeyx_mobile/features/table/gift_fx.dart';
import 'package:okeyx_mobile/widgets/gift_art.dart';

void main() {
  test('new gift art and full-screen effects paint without errors', () {
    for (final id in ['disco_ball', 'party_popper']) {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      GiftArt.draw(canvas, id, const Offset(200, 300), 96, t: .5);
      GiftShowPainter(id: id, t: .5).paint(canvas, const Size(400, 800));
      recorder.endRecording().dispose();
    }
  });
}
