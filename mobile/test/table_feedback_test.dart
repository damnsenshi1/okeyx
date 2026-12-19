import 'package:flutter_test/flutter_test.dart';
import 'package:okeyx_mobile/features/table/table_feedback.dart';

void main() {
  test(
    'changing settings once, duplicate and out-of-order messages, new session',
    () {
      final s = SettingsRevision();
      expect(s.observe('a', 10), isFalse);
      expect(s.observe('a', 11), isTrue);
      expect(s.observe('a', 11), isFalse);
      expect(s.observe('a', 8), isFalse);
      expect(s.observe('a', 11), isFalse);
      expect(s.observe('b', 20), isFalse);
    },
  );
  test('ready never starts a short or unready table', () {
    WaitingAction? decide({
      bool host = true,
      bool quick = false,
      bool ready = false,
      bool funded = true,
      int occupied = 4,
      int pending = 0,
    }) => waitingAction(
      host: host,
      enabled: true,
      waiting: true,
      quick: quick,
      funded: funded,
      ready: ready,
      occupied: occupied,
      pending: pending,
      supported: true,
    );
    for (var seats = 1; seats < 4; seats++) {
      expect(decide(occupied: seats), isNull);
    }
    expect(decide(pending: 1), isNull);
    expect(decide(quick: true), isNull);
    expect(decide(funded: false), isNull);
    expect(decide(host: false, ready: true), isNull);
    expect(decide(host: false), WaitingAction.ready);
    expect(decide(), WaitingAction.start);
  });
  test(
    '99 to 101, pairs, repeated crossing, already open and higher limit',
    () {
      (String, String)? draw({
        int old = 99,
        int pairs = 4,
        int min = 101,
        bool opened = false,
      }) => openingFeedback(
        score: 101,
        pairs: pairs,
        oldScore: old,
        oldPairs: 4,
        minScore: min,
        minPairs: 5,
        opened: opened,
      );
      expect(draw()?.$2, '99 → 101');
      expect(draw(old: 101), isNull);
      expect(draw(old: 101, pairs: 5)?.$1, contains('ÇİFT'));
      expect(draw()?.$2, '99 → 101');
      expect(draw(min: 102), isNull);
      expect(draw(opened: true), isNull);
      expect(draw(pairs: 5)?.$1, contains('VEYA'));
    },
  );
  test('reward, explicit team winner, classic loser, refund', () {
    expect(
      paidWinner(
        refunded: false,
        delta: 5,
        declared: false,
        fallbackFirst: false,
      ),
      isTrue,
    );
    expect(
      paidWinner(
        refunded: false,
        delta: 0,
        declared: true,
        fallbackFirst: false,
      ),
      isTrue,
    );
    expect(
      paidWinner(
        refunded: false,
        delta: -5,
        declared: false,
        fallbackFirst: false,
      ),
      isFalse,
    );
    expect(
      paidWinner(refunded: true, delta: 5, declared: true, fallbackFirst: true),
      isFalse,
    );
  });
  test('queued gift follows the player, never a replacement', () {
    final event = {'to_player_id': 'a', 'to_seat': 1};
    final players = [
      {'player_id': 'b', 'seat': 1},
      {'player_id': 'a', 'seat': 3},
    ];
    expect(giftRecipient(event, players), 3);
    expect(giftRecipient(event, players.take(1)), isNull);
    expect(giftRecipient({'to_seat': -1}, players), -1);
    expect(giftInterval('halay', 'big').inMilliseconds, greaterThan(3200));
    expect(giftInterval('tea', 'float').inMilliseconds, greaterThan(2600));
  });
}
