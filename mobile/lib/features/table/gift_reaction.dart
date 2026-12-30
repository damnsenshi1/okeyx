import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../widgets/live_character.dart';
import '../../widgets/living_pet.dart';

/// Hediyeye göre karakter tepkisi (sahip isteği 20.12.2026: "karakterler
/// hediyeye göre tepki versin"). Her hediye bir tepki türüne düşer; tür hem
/// canlı karakterin yüz ifadesini hem avatarın hareketini belirler.
enum GiftReaction {
  /// Yumruk, tava, terlik…: acıyla sağa sola sarsılır.
  hit,
  /// Bomba, şimşek: savrulur, başı döner.
  boom,
  /// Domates, yumurta, pasta, çamur, su: ezilip şaşırır.
  splat,
  /// Kokulu çorap, soğan: geri çekilir, burun kıvırır.
  stink,
  /// Palyaço burnu, lastik tavuk/ördek, muz: önce şaşırır, sonra güler.
  silly,
  /// Gül, kalp, öpücük: kalp atışıyla büyüyüp küçülür.
  love,
  /// Çay, kahve, simit, lokum…: keyifle zıplar.
  happy,
  /// Taç, kupa, para yağmuru, havai fişek, davul-zurna: sevinçle zıplar.
  celebrate,
  /// Hayalet, ejderha: irkilip geri sıçrar.
  scared,
}

const _byId = <String, GiftReaction>{
  'punch': GiftReaction.hit,
  'slipper': GiftReaction.hit,
  'fish': GiftReaction.hit,
  'plunger': GiftReaction.hit,
  'rolling_pin': GiftReaction.hit,
  'pan': GiftReaction.hit,
  'watermelon': GiftReaction.hit,
  'cabbage': GiftReaction.hit,
  'snowball': GiftReaction.hit,
  'pillow': GiftReaction.hit,
  'bomb': GiftReaction.boom,
  'lightning': GiftReaction.boom,
  'tomato': GiftReaction.splat,
  'egg': GiftReaction.splat,
  'pie': GiftReaction.splat,
  'water': GiftReaction.splat,
  'mud': GiftReaction.splat,
  'smelly_sock': GiftReaction.stink,
  'onion': GiftReaction.stink,
  'clown': GiftReaction.silly,
  'rubber_chicken': GiftReaction.silly,
  'rubber_duck': GiftReaction.silly,
  'censored_banana': GiftReaction.silly,
  'rose': GiftReaction.love,
  'heart': GiftReaction.love,
  'kiss': GiftReaction.love,
  'diamond_ring': GiftReaction.love,
  'tea': GiftReaction.happy,
  'coffee': GiftReaction.happy,
  'simit': GiftReaction.happy,
  'lokum': GiftReaction.happy,
  'doner': GiftReaction.happy,
  'ayran': GiftReaction.happy,
  'nazar': GiftReaction.happy,
  'balloon': GiftReaction.happy,
  'cake': GiftReaction.happy,
  'tesbih': GiftReaction.happy,
  'fener': GiftReaction.happy,
  'ghost': GiftReaction.scared,
  'dragon': GiftReaction.scared,
  'fire': GiftReaction.celebrate,
  'applause': GiftReaction.celebrate,
};

GiftReaction giftReactionFor(String id, String style) =>
    _byId[id] ??
    switch (style) {
      'stick' => GiftReaction.hit,
      'big' || 'fun' => GiftReaction.celebrate,
      _ => GiftReaction.happy,
    };

(CharMood, PetEvent) giftReactionMood(GiftReaction r) => switch (r) {
      GiftReaction.hit => (CharMood.hurt, PetEvent.surprised),
      GiftReaction.boom => (CharMood.hurt, PetEvent.surprised),
      GiftReaction.splat => (CharMood.surprised, PetEvent.surprised),
      GiftReaction.stink => (CharMood.sad, PetEvent.lose),
      GiftReaction.silly => (CharMood.happy, PetEvent.surprised),
      GiftReaction.love => (CharMood.love, PetEvent.win),
      GiftReaction.happy => (CharMood.happy, PetEvent.win),
      GiftReaction.celebrate => (CharMood.celebrate, PetEvent.win),
      GiftReaction.scared => (CharMood.surprised, PetEvent.surprised),
    };

/// Tepkinin zaman çizgisi (sahip isteği 30.12.2026: "hediye tepkilerini
/// kapatıyor, hediyeden sonra ya da daha uzun olsun, daha gerçekçi olsun").
///   vuruş  → hediye koltuğa ulaşır, avatar o an sarsılır
///   şaşkın → hediye yüzü örterken
///   asıl   → yüz açılınca, [giftReactionHoldMs] boyunca
const int giftReactionHoldMs = 4300;

/// Hediye atıldıktan kaç ms sonra koltuğa ulaşır. Büyük hediye ekranı kaplar,
/// tepki gösteri bitince başlar.
int giftImpactMs(String style, {bool reduced = false}) => reduced ? 0 : style == 'big' ? 2900 : 760;

/// Yapışan hediyenin yüzde kaldığı süre.
const int giftStuckMs = 1700;

/// Şaşkınlık anı: yapışan hediyede yüz açılana kadar sürer.
int giftShockMs(String style) => style == 'stick' ? giftStuckMs - 200 : 650;

(CharMood, PetEvent) giftReactionAt(GiftReaction r, int elapsedMs, int shockMs) {
  final main = giftReactionMood(r);
  return elapsedMs < shockMs && r != GiftReaction.happy ? (CharMood.surprised, main.$2) : main;
}

int giftReactionMotionMs(GiftReaction r) => switch (r) {
      GiftReaction.boom => 1400,
      GiftReaction.celebrate => 1500,
      GiftReaction.love => 1600,
      GiftReaction.stink => 1300,
      _ => 1100,
    };

/// Avatarın hediye anındaki hareketi; [v] 0→1 ilerler, sonunda yerine oturur.
Widget giftReactionTransform(GiftReaction r, double v, double size, Widget child) {
  final d = 1 - v;
  final bell = math.sin(v * math.pi);
  switch (r) {
    case GiftReaction.hit:
      return Transform.translate(
        // Tek savruluş ve yaylanarak dönüş.
        offset: Offset(math.sin(v * 15) * size * .17 * d * d, 0),
        child: Transform.rotate(angle: math.sin(v * 15) * .17 * d * d, child: Transform.scale(scale: 1 - .05 * bell, child: child)),
      );
    case GiftReaction.boom:
      return Transform.translate(
        offset: Offset(math.sin(v * 20) * size * .14 * d * d, -math.sin(v * 13).abs() * size * .12 * d * d),
        child: Transform.rotate(angle: math.sin(v * 11) * .26 * d, child: Transform.scale(scale: 1 + .16 * math.sin(v * math.pi * 3) * d, child: child)),
      );
    case GiftReaction.splat:
      // Ezilme: önce yassılaşır, sonra yaylanarak toparlanır.
      final sq = math.sin(v * math.pi * 2.5) * d;
      return Transform(
        alignment: Alignment.bottomCenter,
        transform: Matrix4.diagonal3Values(1 + .14 * sq, 1 - .18 * sq, 1),
        child: child,
      );
    case GiftReaction.stink:
      return Transform.translate(
        offset: Offset(-size * .10 * bell, 0),
        child: Transform.rotate(angle: -.22 * bell + math.sin(v * 26) * .04 * d, child: child),
      );
    case GiftReaction.silly:
      return Transform.translate(
        offset: Offset(0, -size * .10 * math.sin(v * math.pi * 2).abs() * d),
        child: Transform.rotate(angle: math.sin(v * 14) * .18 * d, child: child),
      );
    case GiftReaction.love:
      // İki kalp atışı.
      final beat = math.max(0.0, math.sin(v * math.pi * 4)) * d;
      return Transform.scale(scale: 1 + .16 * beat, child: child);
    case GiftReaction.happy:
      return Transform.translate(
        offset: Offset(0, -size * .12 * math.sin(v * math.pi * 2).abs() * d),
        child: Transform.scale(scale: 1 + .06 * bell, child: child),
      );
    case GiftReaction.celebrate:
      return Transform.translate(
        offset: Offset(0, -size * .16 * math.sin(v * math.pi * 3).abs() * d),
        child: Transform.rotate(angle: math.sin(v * math.pi * 3) * .10 * d, child: Transform.scale(scale: 1 + .08 * bell, child: child)),
      );
    case GiftReaction.scared:
      return Transform.translate(
        offset: Offset(math.sin(v * 60) * size * .03 * d, size * .06 * bell),
        child: Transform.scale(scale: 1 - .14 * bell, child: child),
      );
  }
}
