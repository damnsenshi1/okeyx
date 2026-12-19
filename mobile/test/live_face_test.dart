import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:okeyx_mobile/widgets/live_face.dart';
import 'package:okeyx_mobile/features/table/gift_fx.dart';

void main() {
  test('private draw contents never drive public faces', () {
    for (final event in [
      'draw_stock',
      'joker',
      'opening_preview_score',
      'hand',
      'take_left',
      'unknown',
    ]) {
      expect(publicExpression(active: true, event: event), Expression.thinking);
      expect(publicExpression(active: false, event: event), Expression.idle);
    }
    expect(publicExpression(active: false, event: 'opened'), Expression.happy);
    expect(publicExpression(active: true, winner: false), Expression.sad);
    expect(publicExpression(active: true, winner: true), Expression.victory);
    for (final gift in giftSoundEffects.keys) {
      expect(
        publicExpression(active: false, gift: gift),
        isNot(Expression.idle),
      );
    }
  });

  testWidgets(
    'four seats paint each expression together and respect reduced motion',
    (tester) async {
      for (final mood in Expression.values) {
        await tester.pumpWidget(
          MaterialApp(
            home: Row(
              children: [
                for (var seat = 0; seat < 4; seat++)
                  LiveFace(
                    persona: Persona.values[(seat + mood.index) % 5],
                    expression: mood,
                    size: 54,
                    reduced: seat == 3,
                  ),
              ],
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pump(const Duration(milliseconds: 600));
        expect(find.byType(LiveFace), findsNWidgets(4));
        expect(tester.takeException(), isNull);
      }
    },
  );
}
