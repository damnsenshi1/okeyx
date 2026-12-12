import 'dart:ui' as ui;
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:okeyx_mobile/features/table/gift_fx.dart';
import 'package:okeyx_mobile/widgets/gift_art.dart';

const _giftIds = {
  'slipper',
  'tomato',
  'egg',
  'pie',
  'water',
  'fish',
  'rubber_chicken',
  'punch',
  'clown',
  'bomb',
  'plunger',
  'censored_banana',
  'rolling_pin',
  'pan',
  'watermelon',
  'cabbage',
  'snowball',
  'pillow',
  'rubber_duck',
  'smelly_sock',
  'onion',
  'mud',
  'tea',
  'coffee',
  'simit',
  'lokum',
  'doner',
  'ayran',
  'rose',
  'heart',
  'kiss',
  'nazar',
  'balloon',
  'ghost',
  'fire',
  'applause',
  'crown',
  'trophy',
  'diamond_ring',
  'money_rain',
  'gold_rain',
  'confetti',
  'fireworks',
  'cake',
  'rocket',
  'sports_car',
  'unicorn',
  'lightning',
  'dragon',
  'disco_ball',
  'party_popper',
  'davul',
  'fener',
  'duduk',
  'maytap',
  'zurna',
  'halay',
  'tesbih',
  'kemence',
};

void main() {
  test('every table gift art and animation paints without errors', () {
    for (final id in _giftIds) {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      GiftArt.draw(canvas, id, const Offset(200, 300), 96, t: .5);
      GiftShowPainter(id: id, t: .5).paint(canvas, const Size(400, 800));
      recorder.endRecording().dispose();
    }
  });

  test('every table gift has its own existing sound effect', () {
    expect(giftSoundEffects.keys.toSet(), _giftIds);
    expect(giftSoundEffects.values.toSet(), hasLength(_giftIds.length));
    for (final sound in giftSoundEffects.values) {
      expect(
        File('assets/sfx/$sound.ogg').existsSync(),
        isTrue,
        reason: '$sound.ogg is missing',
      );
    }
    expect(giftSoundFor('gül'), giftSoundEffects['rose']);
  });
}
