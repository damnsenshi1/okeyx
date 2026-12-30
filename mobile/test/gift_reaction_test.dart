import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:okeyx_mobile/features/table/gift_reaction.dart';
import 'package:okeyx_mobile/widgets/live_character.dart';

// Sahip isteği 20.12.2026: karakterler hediyeye göre farklı tepki versin.
void main() {
  giftTimeline();
  test('hediyeler farklı tepkilere düşer', () {
    expect(giftReactionFor('punch', 'stick'), GiftReaction.hit);
    expect(giftReactionFor('bomb', 'stick'), GiftReaction.boom);
    expect(giftReactionFor('tomato', 'stick'), GiftReaction.splat);
    expect(giftReactionFor('smelly_sock', 'stick'), GiftReaction.stink);
    expect(giftReactionFor('clown', 'stick'), GiftReaction.silly);
    expect(giftReactionFor('rose', 'float'), GiftReaction.love);
    expect(giftReactionFor('tea', 'float'), GiftReaction.happy);
    expect(giftReactionFor('crown', 'big'), GiftReaction.celebrate);
    expect(giftReactionFor('ghost', 'float'), GiftReaction.scared);
    // Listede olmayan yeni hediye türüne göre makul tepki alır.
    expect(giftReactionFor('yeni_atilan', 'stick'), GiftReaction.hit);
    expect(giftReactionFor('yeni_ikram', 'float'), GiftReaction.happy);
  });

  test('her tepkinin yüz ifadesi ve hareketi var', () {
    expect(giftReactionMood(GiftReaction.hit).$1, CharMood.hurt);
    expect(giftReactionMood(GiftReaction.love).$1, CharMood.love);
    expect(giftReactionMood(GiftReaction.celebrate).$1, CharMood.celebrate);
    expect(giftReactionMood(GiftReaction.stink).$1, CharMood.sad);
    const child = SizedBox(width: 10, height: 10);
    for (final r in GiftReaction.values) {
      expect(giftReactionMotionMs(r), greaterThan(800));
      for (final v in [0.0, .3, .7, 1.0]) {
        expect(giftReactionTransform(r, v, 60, child), isA<Widget>());
      }
    }
  });
}

void giftTimeline() {
  test('asıl tepki hediye yüzü açtıktan sonra başlar', () {
    // Yapışan hediye 560 ms'de konar, giftStuckMs durur; tepki sayacı 760'ta başlar.
    expect(giftImpactMs('stick') + giftShockMs('stick'), greaterThanOrEqualTo(560 + giftStuckMs));
    expect(giftImpactMs('big'), 2900);
    expect(giftReactionAt(GiftReaction.hit, 300, 1500).$1, CharMood.surprised);
    expect(giftReactionAt(GiftReaction.hit, 1501, 1500).$1, CharMood.hurt);
    expect(giftReactionHoldMs, greaterThan(4000));
  });
  test('hareketler sonunda yerine oturur', () {
    for (final r in GiftReaction.values) {
      expect(giftReactionMotionMs(r), lessThan(2000));
    }
    for (final m in CharMood.values) {
      for (var s = 0.0; s < 8; s += .05) {
        final p = artPose(m, s, s, 7);
        expect([p.lean, p.head, p.hop, p.squash, p.nod].every((x) => x.abs() < .22), isTrue, reason: '$m $s');
      }
    }
  });
}
