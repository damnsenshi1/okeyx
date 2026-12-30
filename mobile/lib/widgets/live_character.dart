// Canlı karakterler (Aralık 2026, sahip isteği: "oyun içi hareket eden karakterler").
//
// Her karakter parça parça vektör olarak çizilir (gövde, boyun, baş, saç, kaş,
// göz, ağız, kollar, aksesuar) ve ayrı ayrı oynatılır:
//   • boşta: nefes alır, göz kırpar, etrafa bakar, başını hafifçe eğer
//   • sıra kendisindeyken: düşünür (eli çenesinde, gözleri yukarıda)
//   • kazanınca: kollarını kaldırıp zıplar, güler
//   • kaybedince: üzülür, başı öne düşer
//   • şaşırınca / sevinince / sevgi: ayrı mimikler
// Hareketleri azalt açıkken yalnız sabit poz çizilir.
import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

/// [hurt]: masada kendisine yumruk/domates gibi "atılan" hediye geldi.
enum CharMood { idle, think, happy, celebrate, sad, surprised, love, hurt }

enum _Hair { short, quiff, slick, long, bald }

enum _Hat { none, kasket, fes, cap }

enum _Beard { none, mustache, thinMustache, fullWhite, stubble }

class LiveCharacterSpec {
  final String name;
  final Color skin;
  final Color hair;
  final _Hair hairStyle;
  final _Hat hat;
  final Color hatColor;
  final _Beard beard;
  final bool glasses;
  final bool female;
  final Color outfit;
  final Color outfitAccent;
  final bool tie;
  final List<Color> bg;
  const LiveCharacterSpec({
    required this.name,
    required this.skin,
    required this.hair,
    required this.hairStyle,
    this.hat = _Hat.none,
    this.hatColor = const Color(0xFF5B3A22),
    this.beard = _Beard.none,
    this.glasses = false,
    this.female = false,
    required this.outfit,
    required this.outfitAccent,
    this.tie = false,
    required this.bg,
  });
}

/// Mağazadaki canlı karakterler (kategori: avatar).
const Map<String, LiveCharacterSpec> kLiveCharacters = {
  'avatar_canli_kahveci': LiveCharacterSpec(
    name: 'Kahveci Rıza',
    skin: Color(0xFFE2A77C),
    hair: Color(0xFF2B1D16),
    hairStyle: _Hair.short,
    hat: _Hat.fes,
    hatColor: Color(0xFFB3202A),
    beard: _Beard.mustache,
    outfit: Color(0xFF7A1F23),
    outfitAccent: Color(0xFFF1E3C6),
    bg: [Color(0xFF3A6E52), Color(0xFF10281D)],
  ),
  'avatar_canli_genc': LiveCharacterSpec(
    name: 'Genç Usta Emre',
    skin: Color(0xFFF0C29E),
    hair: Color(0xFF5A3420),
    hairStyle: _Hair.quiff,
    beard: _Beard.stubble,
    outfit: Color(0xFF1F8A5B),
    outfitAccent: Color(0xFFE8F6EE),
    bg: [Color(0xFF2E5C9A), Color(0xFF111C3D)],
  ),
  'avatar_canli_beyefendi': LiveCharacterSpec(
    name: 'Beyefendi Nihat',
    skin: Color(0xFFE9B48F),
    hair: Color(0xFF3B3B42),
    hairStyle: _Hair.slick,
    beard: _Beard.thinMustache,
    glasses: true,
    outfit: Color(0xFF1C2647),
    outfitAccent: Color(0xFFF7F7F2),
    tie: true,
    bg: [Color(0xFF6B4FA0), Color(0xFF1F1240)],
  ),
  'avatar_canli_zeyna': LiveCharacterSpec(
    name: 'Zeyna',
    skin: Color(0xFFF3C7A6),
    hair: Color(0xFF221410),
    hairStyle: _Hair.long,
    female: true,
    outfit: Color(0xFF0F7B66),
    outfitAccent: Color(0xFFE9C46A),
    bg: [Color(0xFFB0476B), Color(0xFF3A0F2A)],
  ),
  'avatar_canli_dede': LiveCharacterSpec(
    name: 'Bilge Dede',
    skin: Color(0xFFDDA684),
    hair: Color(0xFFEDEDED),
    hairStyle: _Hair.bald,
    hat: _Hat.kasket,
    hatColor: Color(0xFF5E5A55),
    beard: _Beard.fullWhite,
    glasses: true,
    outfit: Color(0xFF6B4A2E),
    outfitAccent: Color(0xFFD8C3A0),
    bg: [Color(0xFF8A6A2C), Color(0xFF2E2108)],
  ),
};

bool isLiveCharacter(String? id) => id != null && (kLiveCharacters.containsKey(id) || kArtCharacters.containsKey(id));

/// Resimli canlı karakterler (sahibin gönderdiği ifade setleri). Her ruh hâli
/// ayrı bir çizim; geçişler yumuşak, üstüne nefes/zıplama/sarsılma hareketi.
const Map<String, String> kArtCharacters = {
  'avatar_canli_leyla': 'leyla',
  'avatar_canli_can': 'can',
};

String artCharacterAsset(String id, CharMood mood) {
  final who = kArtCharacters[id] ?? 'leyla';
  final m = switch (mood) {
    CharMood.idle => 'idle',
    CharMood.happy => 'happy',
    CharMood.celebrate => 'celebrate',
    CharMood.think => 'think',
    CharMood.surprised => 'surprised',
    CharMood.sad => 'sad',
    CharMood.love => 'love',
    CharMood.hurt => 'angry',
  };
  return 'assets/store/chars/char_${who}_$m.webp';
}

/// Daire içine sığan canlı karakter. [moodKey] değişince tepki yeniden oynar.
class LiveCharacter extends StatefulWidget {
  final String id;
  final double size;
  final CharMood mood;
  final Object? moodKey;
  final bool reduced;
  /// Önizlemede ruh hâlleri sırayla gösterilir.
  final bool showcase;
  const LiveCharacter({super.key, required this.id, required this.size, this.mood = CharMood.idle, this.moodKey, this.reduced = false, this.showcase = false});

  @override
  State<LiveCharacter> createState() => _LiveCharacterState();
}

class _LiveCharacterState extends State<LiveCharacter> with SingleTickerProviderStateMixin {
  // Pil ve akıcılık için sürekli değil, aralıklı canlanır: tepki değişince
  // ~4 sn, boştayken 7–11 sn'de bir ~2,5 sn (göz kırpma, bakınma, nefes).
  // Aradaki sürede son kare sabit kalır; ekran "durgun" olabilir.
  late final Ticker _ticker;
  final ValueNotifier<double> _time = ValueNotifier<double>(0);
  double _base = 0; // önceki pencerelerden biriken süre
  double _moodStart = 0;
  late final int _seed = widget.id.hashCode & 0xffff;
  Timer? _sleep;
  Timer? _next;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((elapsed) => _time.value = _base + elapsed.inMicroseconds / 1e6);
    if (!widget.reduced) _wake(widget.showcase ? 4.8 : 2.6);
  }

  void _wake(double seconds) {
    if (!mounted || widget.reduced) return;
    _sleep?.cancel();
    _next?.cancel();
    if (!_ticker.isActive) _ticker.start();
    _sleep = Timer(Duration(milliseconds: (seconds * 1000).round()), _rest);
  }

  void _rest() {
    if (!mounted) return;
    if (_ticker.isActive) {
      _base = _time.value;
      _ticker.stop();
    }
    // Tüm karakterler aynı 10 sn'lik saatte canlanır (pencere başı); aradaki
    // ~7 sn'de masa tamamen durgun kalır.
    final gap = 10000 - DateTime.now().millisecondsSinceEpoch % 10000;
    _next = Timer(Duration(milliseconds: gap + 20), () => _wake(widget.showcase ? 4.8 : 2.5));
  }

  @override
  void didUpdateWidget(covariant LiveCharacter old) {
    super.didUpdateWidget(old);
    if (old.mood != widget.mood || old.moodKey != widget.moodKey) {
      _moodStart = _time.value;
      _wake(widget.mood == CharMood.idle ? 1.2 : 4.6);
    }
    if (old.reduced != widget.reduced) {
      if (widget.reduced) {
        _sleep?.cancel();
        _next?.cancel();
        if (_ticker.isActive) {
          _base = _time.value;
          _ticker.stop();
        }
      } else {
        _wake(2.5);
      }
    }
  }

  @override
  void dispose() {
    _sleep?.cancel();
    _next?.cancel();
    _ticker.dispose();
    _time.dispose();
    super.dispose();
  }

  CharMood _moodAt(double t) {
    if (!widget.showcase) return widget.mood;
    const cycle = [CharMood.idle, CharMood.happy, CharMood.think, CharMood.celebrate, CharMood.surprised, CharMood.love, CharMood.hurt, CharMood.sad];
    return cycle[(t / 2.4).floor() % cycle.length];
  }

  @override
  Widget build(BuildContext context) {
    if (kArtCharacters.containsKey(widget.id)) {
      return RepaintBoundary(
        child: SizedBox(
          width: widget.size,
          height: widget.size,
          child: ClipOval(
            child: ValueListenableBuilder<double>(
              valueListenable: _time,
              builder: (context, t, _) => _ArtCharacterFrame(id: widget.id, mood: _moodAt(t), t: t, since: (t - (widget.showcase ? (t ~/ 2.4) * 2.4 : _moodStart)).clamp(0.0, 999.0), seed: _seed, still: widget.reduced, size: widget.size),
            ),
          ),
        ),
      );
    }
    final spec = kLiveCharacters[widget.id] ?? kLiveCharacters.values.first;
    return RepaintBoundary(
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: ClipOval(
          child: CustomPaint(
            painter: _CharacterPainter(
              spec: spec,
              time: _time,
              moodOf: _moodAt,
              moodStart: () => widget.showcase ? (_time.value ~/ 2.4) * 2.4 : _moodStart,
              seed: _seed,
              still: widget.reduced,
            ),
          ),
        ),
      ),
    );
  }
}

class _CharacterPainter extends CustomPainter {
  final LiveCharacterSpec spec;
  final ValueNotifier<double> time;
  final CharMood Function(double) moodOf;
  final double Function() moodStart;
  final int seed;
  final bool still;
  _CharacterPainter({required this.spec, required this.time, required this.moodOf, required this.moodStart, required this.seed, required this.still}) : super(repaint: time);

  static Color _shade(Color c, double f) => Color.lerp(c, f < 0 ? Colors.black : Colors.white, f.abs())!;

  @override
  void paint(Canvas canvas, Size size) {
    final t = still ? 0.0 : time.value;
    final mood = moodOf(t);
    final since = (t - moodStart()).clamp(0.0, 999.0);
    final k = size.width / 100;
    canvas.save();
    canvas.scale(k);

    // ── Arka plan ─────────────────────────────────────────────
    final bgRect = const Rect.fromLTWH(0, 0, 100, 100);
    canvas.drawRect(bgRect, Paint()..shader = RadialGradient(center: const Alignment(0, -.35), radius: .9, colors: spec.bg).createShader(bgRect));
    // yumuşak ışık halesi
    canvas.drawCircle(const Offset(50, 40), 34, Paint()..color = Colors.white.withValues(alpha: .07));

    // ── Hareket değerleri ─────────────────────────────────────
    final ph = (seed % 100) / 100 * math.pi * 2;
    final breath = still ? 0.0 : math.sin(t * 2 * math.pi / 3.6 + ph);
    // Tepki eğrisi: ilk 0,35 sn'de girer.
    final enter = Curves.easeOutBack.transform((since / .35).clamp(0.0, 1.0));
    double bounce = 0;
    double headTilt = still ? 0 : math.sin(t * .7 + ph) * .035;
    double headDrop = 0;
    var lookX = still ? 0.0 : math.sin(t * .53 + ph * 2) * .8;
    var lookY = still ? 0.0 : math.sin(t * .31 + ph) * .25;
    switch (mood) {
      case CharMood.celebrate:
        bounce = still ? -3 : -(math.sin(since * math.pi * 2 * 1.6).abs()) * 5 * enter;
        headTilt = still ? 0 : math.sin(since * 6) * .06;
        lookX = 0;
        lookY = -.2;
      case CharMood.think:
        lookX = .9;
        lookY = -.9;
        headTilt = .08 + (still ? 0 : math.sin(t * 1.2) * .02);
      case CharMood.sad:
        headDrop = 2.5 * enter;
        headTilt = -.05;
        lookY = .9;
        lookX = still ? 0 : math.sin(t * .4) * .3;
      case CharMood.surprised:
        bounce = -2.2 * (1 - (since / .5).clamp(0.0, 1.0)) * enter;
        lookX = 0;
        lookY = -.2;
      case CharMood.happy:
      case CharMood.love:
        headTilt = still ? .04 : math.sin(t * 2.2) * .07;
      case CharMood.hurt:
        // Darbe: baş sağa sola sarsılır, sönümlenir.
        final decay = (1 - since / 1.4).clamp(0.0, 1.0);
        headTilt = still ? .06 : math.sin(since * 38) * .16 * decay;
        bounce = still ? 0 : 1.5 * decay;
        lookX = 0;
        lookY = .3;
      case CharMood.idle:
        break;
    }
    // Göz kırpma: 3–5 sn'de bir, 0,14 sn.
    final blinkPeriod = 3.4 + (seed % 7) * .25;
    final bp = still ? 1.0 : (t + ph) % blinkPeriod;
    final blink = bp < .14 ? (1 - (bp / .07 - 1).abs()) : 0.0; // 0 açık → 1 kapalı

    final bodyDy = bounce - breath * .9;
    final headDy = bounce - breath * 1.3 + headDrop;

    // ── Gövde ─────────────────────────────────────────────────
    canvas.save();
    canvas.translate(0, bodyDy);
    _drawBody(canvas, mood, since, enter, t);
    canvas.restore();

    // ── Baş ───────────────────────────────────────────────────
    canvas.save();
    canvas.translate(50, 44 + headDy);
    canvas.rotate(headTilt);
    canvas.translate(-50, -44);
    _drawHead(canvas, mood, blink, lookX, lookY, since, t);
    canvas.restore();

    // ── Ön kollar (düşünme / kutlama) ────────────────────────
    canvas.save();
    canvas.translate(0, bodyDy);
    _drawArms(canvas, mood, enter, since, t, headDy);
    canvas.restore();

    // ── Süs efektleri ────────────────────────────────────────
    if (mood == CharMood.love) _hearts(canvas, since);
    if (mood == CharMood.celebrate) _confetti(canvas, since);
    if (mood == CharMood.think) _thinkDots(canvas, t);
    if (mood == CharMood.sad) _tear(canvas, since, headDy);
    if (mood == CharMood.hurt) _dizzy(canvas, since, headDy);

    canvas.restore();
  }

  // ───────────────────────── gövde ─────────────────────────
  void _drawBody(Canvas canvas, CharMood mood, double since, double enter, double t) {
    final skinDark = _shade(spec.skin, -.18);
    // boyun
    final neck = RRect.fromRectAndRadius(const Rect.fromLTWH(43.5, 58, 13, 16), const Radius.circular(4));
    canvas.drawRRect(neck, Paint()..color = skinDark);
    // omuzlar / gövde
    final body = Path()
      ..moveTo(8, 104)
      ..cubicTo(9, 86, 20, 75, 36, 72)
      ..quadraticBezierTo(50, 78, 64, 72)
      ..cubicTo(80, 75, 91, 86, 92, 104)
      ..close();
    final bodyRect = const Rect.fromLTWH(8, 70, 84, 34);
    canvas.drawPath(body, Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [_shade(spec.outfit, .12), _shade(spec.outfit, -.25)]).createShader(bodyRect));
    // yaka / iç giysi
    if (spec.female) {
      final neckline = Path()
        ..moveTo(38, 72.5)
        ..quadraticBezierTo(50, 86, 62, 72.5)
        ..quadraticBezierTo(50, 78, 38, 72.5)
        ..close();
      canvas.drawPath(neckline, Paint()..color = skinDark);
      // kolye
      canvas.drawArc(const Rect.fromLTWH(40, 68, 20, 16), .35, math.pi - .7, false, Paint()
        ..color = spec.outfitAccent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1);
      canvas.drawCircle(const Offset(50, 83.6), 1.7, Paint()..color = spec.outfitAccent);
    } else {
      final shirt = Path()
        ..moveTo(40, 72)
        ..lineTo(50, 90)
        ..lineTo(60, 72)
        ..quadraticBezierTo(50, 77, 40, 72)
        ..close();
      canvas.drawPath(shirt, Paint()..color = spec.outfitAccent);
      // yaka uçları
      final collarPaint = Paint()..color = _shade(spec.outfitAccent, -.12);
      canvas.drawPath(Path()..moveTo(40, 72)..lineTo(46, 80)..lineTo(50, 76)..close(), collarPaint);
      canvas.drawPath(Path()..moveTo(60, 72)..lineTo(54, 80)..lineTo(50, 76)..close(), collarPaint);
      if (spec.tie) {
        final tie = Path()
          ..moveTo(48.4, 77)
          ..lineTo(51.6, 77)
          ..lineTo(53, 92)
          ..lineTo(50, 96)
          ..lineTo(47, 92)
          ..close();
        canvas.drawPath(tie, Paint()..color = const Color(0xFFB3202A));
        canvas.drawPath(Path()..moveTo(48, 74.5)..lineTo(52, 74.5)..lineTo(51.4, 77.6)..lineTo(48.6, 77.6)..close(), Paint()..color = const Color(0xFF8E1820));
      } else {
        // düğmeler
        for (var i = 0; i < 2; i++) {
          canvas.drawCircle(Offset(50, 84 + i * 6.0), .9, Paint()..color = _shade(spec.outfit, -.35));
        }
      }
      // ceket kenarı
      final lapel = Paint()
        ..color = _shade(spec.outfit, -.3)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1;
      canvas.drawLine(const Offset(40, 72), const Offset(49, 104), lapel);
      canvas.drawLine(const Offset(60, 72), const Offset(51, 104), lapel);
    }
    // omuz parıltısı
    canvas.drawPath(
      Path()
        ..moveTo(18, 84)
        ..quadraticBezierTo(26, 76, 36, 74),
      Paint()
        ..color = Colors.white.withValues(alpha: .16)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round,
    );
  }

  // ───────────────────────── baş ─────────────────────────
  void _drawHead(Canvas canvas, CharMood mood, double blink, double lookX, double lookY, double since, double t) {
    final skin = spec.skin;
    final skinDark = _shade(skin, -.16);
    final hair = spec.hair;

    // uzun saç arkası
    if (spec.hairStyle == _Hair.long) {
      final back = Path()
        ..moveTo(30, 40)
        ..cubicTo(27, 56, 30, 70, 27, 80)
        ..quadraticBezierTo(31, 85, 36, 81)
        ..quadraticBezierTo(41, 84, 45, 76)
        ..lineTo(55, 76)
        ..quadraticBezierTo(59, 84, 64, 81)
        ..quadraticBezierTo(69, 85, 73, 80)
        ..cubicTo(70, 70, 73, 56, 70, 40)
        ..close();
      canvas.drawPath(back, Paint()..color = _shade(hair, -.1));
    }

    // kulaklar
    for (final sx in const [-1.0, 1.0]) {
      final ear = Rect.fromCenter(center: Offset(50 + sx * 19.6, 46), width: 6, height: 9);
      canvas.drawOval(ear, Paint()..color = skinDark);
      canvas.drawOval(ear.deflate(1.6), Paint()..color = _shade(skin, -.28));
      if (spec.female) {
        // altın küpe
        canvas.drawCircle(Offset(50 + sx * 19.8, 52.5), 1.6, Paint()..color = const Color(0xFFE9C46A));
        canvas.drawCircle(Offset(50 + sx * 19.8, 52.5), .6, Paint()..color = Colors.white.withValues(alpha: .7));
      }
    }

    // yüz
    final face = Path()
      ..moveTo(31, 40)
      ..cubicTo(31, 25, 40, 20, 50, 20)
      ..cubicTo(60, 20, 69, 25, 69, 40)
      ..cubicTo(69, 54, 62, 64, 50, 65)
      ..cubicTo(38, 64, 31, 54, 31, 40)
      ..close();
    final faceRect = const Rect.fromLTWH(31, 20, 38, 45);
    canvas.drawPath(face, Paint()..shader = RadialGradient(center: const Alignment(-.25, -.3), radius: .95, colors: [_shade(skin, .12), skin, skinDark]).createShader(faceRect));

    // yanaklar
    final blushA = mood == CharMood.love || mood == CharMood.celebrate ? .42 : (mood == CharMood.happy ? .3 : .16);
    for (final sx in const [-1.0, 1.0]) {
      canvas.drawCircle(Offset(50 + sx * 10.5, 51.5), 4.2, Paint()
        ..color = const Color(0xFFFF6B6B).withValues(alpha: blushA)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.6));
    }

    // sakal (yüzün altında kalan dolgu)
    if (spec.beard == _Beard.fullWhite) {
      final beard = Path()
        ..moveTo(33, 47)
        ..cubicTo(33, 62, 40, 73, 50, 74)
        ..cubicTo(60, 73, 67, 62, 67, 47)
        ..quadraticBezierTo(60, 56, 50, 56)
        ..quadraticBezierTo(40, 56, 33, 47)
        ..close();
      canvas.drawPath(beard, Paint()..color = spec.hair);
      canvas.drawPath(beard, Paint()
        ..color = Colors.black.withValues(alpha: .08)
        ..style = PaintingStyle.stroke
        ..strokeWidth = .6);
    } else if (spec.beard == _Beard.stubble) {
      final stub = Path()
        ..moveTo(35, 50)
        ..cubicTo(36, 60, 42, 64.5, 50, 65)
        ..cubicTo(58, 64.5, 64, 60, 65, 50)
        ..quadraticBezierTo(58, 58, 50, 58)
        ..quadraticBezierTo(42, 58, 35, 50)
        ..close();
      canvas.drawPath(stub, Paint()..color = _shade(spec.hair, .1).withValues(alpha: .22));
    }

    // burun
    canvas.drawPath(
      Path()
        ..moveTo(50, 44)
        ..quadraticBezierTo(48.2, 50.5, 50.6, 51.2),
      Paint()
        ..color = _shade(skin, -.3)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..strokeCap = StrokeCap.round,
    );

    _drawEyes(canvas, mood, blink, lookX, lookY);
    _drawBrows(canvas, mood);
    _drawMouth(canvas, mood, since, t);
    if (spec.beard == _Beard.mustache || spec.beard == _Beard.fullWhite || spec.beard == _Beard.thinMustache) _drawMustache(canvas, mood);
    if (spec.glasses) _drawGlasses(canvas);
    _drawHairFront(canvas);
    _drawHat(canvas, t);
  }

  void _drawEyes(Canvas canvas, CharMood mood, double blink, double lookX, double lookY) {
    final dark = const Color(0xFF2A1A12);
    for (final sx in const [-1.0, 1.0]) {
      final c = Offset(50 + sx * 7.6, 42.5);
      if (mood == CharMood.happy || mood == CharMood.celebrate || mood == CharMood.love) {
        // mutlu kapalı gözler (yukarı kavis)
        final p = Path()
          ..moveTo(c.dx - 3.4, c.dy + 1)
          ..quadraticBezierTo(c.dx, c.dy - 3, c.dx + 3.4, c.dy + 1);
        canvas.drawPath(p, Paint()
          ..color = dark
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..strokeCap = StrokeCap.round);
        if (spec.female) _lashes(canvas, c, sx, closed: true);
        continue;
      }
      if (mood == CharMood.hurt) {
        final pe = Paint()
          ..color = dark
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..strokeCap = StrokeCap.round;
        // ">" ve "<" sıkılmış gözler
        canvas.drawPath(Path()..moveTo(c.dx - sx * 3, c.dy - 2.4)..lineTo(c.dx + sx * 2, c.dy)..lineTo(c.dx - sx * 3, c.dy + 2.4), pe);
        continue;
      }
      final wide = mood == CharMood.surprised ? 1.25 : 1.0;
      final rx = (spec.female ? 3.5 : 3.2) * wide;
      final ry = (spec.female ? 3.3 : 2.8) * wide * (1 - blink * .92);
      final white = Rect.fromCenter(center: c, width: rx * 2, height: math.max(.3, ry * 2));
      canvas.drawOval(white, Paint()..color = const Color(0xFFFFFCF5));
      if (ry > .8) {
        canvas.save();
        canvas.clipPath(Path()..addOval(white));
        final pc = c + Offset(lookX * 1.2, lookY * .9);
        final pr = mood == CharMood.surprised ? 1.6 : 2.1;
        canvas.drawCircle(pc, pr, Paint()..color = spec.female ? const Color(0xFF5B3A1E) : const Color(0xFF3B2618));
        canvas.drawCircle(pc, pr * .5, Paint()..color = const Color(0xFF120A06));
        canvas.drawCircle(pc + const Offset(-.7, -.8), .65, Paint()..color = Colors.white);
        canvas.restore();
      }
      // üst göz kapağı çizgisi
      canvas.drawArc(white, math.pi * 1.08, math.pi * .84, false, Paint()
        ..color = dark
        ..style = PaintingStyle.stroke
        ..strokeWidth = spec.female ? 1.3 : 1.0
        ..strokeCap = StrokeCap.round);
      if (spec.female) _lashes(canvas, c, sx, closed: false);
    }
  }

  void _lashes(Canvas canvas, Offset c, double sx, {required bool closed}) {
    final p = Paint()
      ..color = const Color(0xFF1A0E08)
      ..strokeWidth = .8
      ..strokeCap = StrokeCap.round;
    final base = closed ? c + Offset(sx * 3.2, .6) : c + Offset(sx * 3.3, -1.4);
    canvas.drawLine(base, base + Offset(sx * 1.6, -1.2), p);
    canvas.drawLine(base + Offset(-sx * 1.1, -.9), base + Offset(sx * .6, -2.4), p);
  }

  void _drawBrows(Canvas canvas, CharMood mood) {
    final color = spec.hairStyle == _Hair.bald ? spec.hair : _shade(spec.hair, -.05);
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = spec.female ? 1.2 : 1.9
      ..strokeCap = StrokeCap.round;
    for (final sx in const [-1.0, 1.0]) {
      final inner = Offset(50 + sx * 4, 36.5);
      final outer = Offset(50 + sx * 11, 36.8);
      var innerY = 0.0, outerY = 0.0, archY = -1.3;
      switch (mood) {
        case CharMood.sad:
        case CharMood.hurt:
          innerY = -2.2;
          outerY = .8;
          archY = -.4;
        case CharMood.surprised:
          innerY = -2.6;
          outerY = -2.4;
          archY = -2.2;
        case CharMood.think:
          // bir kaş yukarıda
          innerY = sx > 0 ? -2.2 : .4;
          outerY = sx > 0 ? -2.6 : .2;
        case CharMood.celebrate:
        case CharMood.happy:
        case CharMood.love:
          innerY = -1.2;
          outerY = -1.2;
        case CharMood.idle:
          break;
      }
      final a = inner + Offset(0, innerY);
      final b = outer + Offset(0, outerY);
      final mid = Offset((a.dx + b.dx) / 2, (a.dy + b.dy) / 2 + archY);
      canvas.drawPath(Path()..moveTo(a.dx, a.dy)..quadraticBezierTo(mid.dx, mid.dy, b.dx, b.dy), p);
    }
  }

  void _drawMouth(Canvas canvas, CharMood mood, double since, double t) {
    final lip = spec.female ? const Color(0xFFC2384B) : _shade(spec.skin, -.42);
    final stroke = Paint()
      ..color = lip
      ..style = PaintingStyle.stroke
      ..strokeWidth = spec.female ? 1.6 : 1.3
      ..strokeCap = StrokeCap.round;
    const c = Offset(50, 56.5);
    switch (mood) {
      case CharMood.celebrate:
      case CharMood.happy:
        // açık gülüş
        final open = mood == CharMood.celebrate ? 1.0 : .7;
        final m = Path()
          ..moveTo(c.dx - 5.5, c.dy - 1)
          ..quadraticBezierTo(c.dx, c.dy + 1.2, c.dx + 5.5, c.dy - 1)
          ..quadraticBezierTo(c.dx, c.dy + 6.5 * open, c.dx - 5.5, c.dy - 1)
          ..close();
        canvas.drawPath(m, Paint()..color = const Color(0xFF5A1620));
        canvas.save();
        canvas.clipPath(m);
        canvas.drawRect(Rect.fromLTWH(c.dx - 6, c.dy - 1.5, 12, 2.6), Paint()..color = Colors.white);
        canvas.drawCircle(Offset(c.dx, c.dy + 5 * open), 2.6, Paint()..color = const Color(0xFFE0606F));
        canvas.restore();
        if (spec.female) canvas.drawPath(m, stroke..strokeWidth = 1);
      case CharMood.love:
        canvas.drawPath(Path()..moveTo(c.dx - 4, c.dy)..quadraticBezierTo(c.dx, c.dy + 3.2, c.dx + 4, c.dy), stroke);
      case CharMood.sad:
        canvas.drawPath(Path()..moveTo(c.dx - 4, c.dy + 2)..quadraticBezierTo(c.dx, c.dy - 1.6, c.dx + 4, c.dy + 2), stroke);
      case CharMood.surprised:
        final r = 2.2 + (1 - (since / .4).clamp(0.0, 1.0)) * .8;
        canvas.drawOval(Rect.fromCenter(center: c + const Offset(0, 1), width: r * 1.7, height: r * 2.2), Paint()..color = const Color(0xFF5A1620));
      case CharMood.think:
        // yana kaymış düşünceli ağız
        canvas.drawPath(Path()..moveTo(c.dx - 2, c.dy + .6)..quadraticBezierTo(c.dx + 1.5, c.dy + .2, c.dx + 4.5, c.dy - .8), stroke);
      case CharMood.hurt:
        // "Ah!" zikzak ağız
        final z = Path()..moveTo(c.dx - 4.5, c.dy + 1.2);
        for (var i = 1; i <= 6; i++) {
          z.lineTo(c.dx - 4.5 + i * 1.5, c.dy + (i.isOdd ? -.6 : 1.4));
        }
        canvas.drawPath(z, stroke);
      case CharMood.idle:
        canvas.drawPath(Path()..moveTo(c.dx - 4, c.dy)..quadraticBezierTo(c.dx, c.dy + 2.2, c.dx + 4, c.dy), stroke);
    }
  }

  void _drawMustache(Canvas canvas, CharMood mood) {
    final color = spec.beard == _Beard.fullWhite ? spec.hair : _shade(spec.hair, .05);
    if (spec.beard == _Beard.thinMustache) {
      final p = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3
        ..strokeCap = StrokeCap.round;
      canvas.drawPath(Path()..moveTo(45, 54)..quadraticBezierTo(50, 52, 55, 54), p);
      return;
    }
    final up = mood == CharMood.happy || mood == CharMood.celebrate ? -1.0 : (mood == CharMood.sad ? 1.2 : 0.0);
    final m = Path()
      ..moveTo(50, 52.4)
      ..cubicTo(46, 51, 42, 52, 40.5, 55 + up)
      ..cubicTo(43, 54.6, 46.5, 55.2, 50, 54.4)
      ..cubicTo(53.5, 55.2, 57, 54.6, 59.5, 55 + up)
      ..cubicTo(58, 52, 54, 51, 50, 52.4)
      ..close();
    canvas.drawPath(m, Paint()..color = color);
  }

  void _drawGlasses(Canvas canvas) {
    final frame = Paint()
      ..color = spec.hairStyle == _Hair.bald ? const Color(0xFF8A6A2C) : const Color(0xFF1B1B1F)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1;
    for (final sx in const [-1.0, 1.0]) {
      final r = RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(50 + sx * 7.6, 43), width: 10.5, height: 8.4), const Radius.circular(3.6));
      canvas.drawRRect(r, Paint()..color = Colors.white.withValues(alpha: .1));
      canvas.drawRRect(r, frame);
    }
    canvas.drawLine(const Offset(47.4, 42.4), const Offset(52.6, 42.4), frame);
    canvas.drawLine(const Offset(37.6, 42.2), const Offset(31.4, 41), frame);
    canvas.drawLine(const Offset(62.4, 42.2), const Offset(68.6, 41), frame);
  }

  void _drawHairFront(Canvas canvas) {
    final hair = spec.hair;
    final paint = Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [_shade(hair, .14), hair]).createShader(const Rect.fromLTWH(28, 14, 44, 30));
    final shine = Paint()
      ..color = Colors.white.withValues(alpha: .18)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round;
    switch (spec.hairStyle) {
      case _Hair.short:
        final p = Path()
          ..moveTo(30.5, 40)
          ..cubicTo(29, 24, 40, 17, 50, 17.5)
          ..cubicTo(61, 17, 71, 24, 69.5, 40)
          ..quadraticBezierTo(66, 30, 58, 28)
          ..quadraticBezierTo(50, 31, 41, 28)
          ..quadraticBezierTo(34, 30, 30.5, 40)
          ..close();
        canvas.drawPath(p, paint);
      case _Hair.quiff:
        final p = Path()
          ..moveTo(30.5, 41)
          ..cubicTo(28, 26, 36, 18, 46, 16)
          ..cubicTo(52, 11, 64, 12, 66, 19)
          ..cubicTo(71, 24, 71, 32, 69.5, 41)
          ..quadraticBezierTo(66, 31, 57, 29.5)
          ..quadraticBezierTo(48, 33, 40, 29)
          ..quadraticBezierTo(33, 31, 30.5, 41)
          ..close();
        canvas.drawPath(p, paint);
        canvas.drawPath(Path()..moveTo(47, 18)..quadraticBezierTo(55, 13.5, 62, 17), shine);
      case _Hair.slick:
        final p = Path()
          ..moveTo(30.5, 40)
          ..cubicTo(29, 25, 38, 18, 50, 18)
          ..cubicTo(62, 18, 71, 25, 69.5, 40)
          ..quadraticBezierTo(67, 29, 56, 25.5)
          ..lineTo(43, 26)
          ..quadraticBezierTo(34, 29, 30.5, 40)
          ..close();
        canvas.drawPath(p, paint);
        // yan ayrım
        canvas.drawLine(const Offset(43, 20), const Offset(43.5, 26), Paint()
          ..color = _shade(hair, -.3)
          ..strokeWidth = .8);
        canvas.drawPath(Path()..moveTo(47, 20.5)..quadraticBezierTo(57, 19, 64, 24), shine);
      case _Hair.long:
        final p = Path()
          ..moveTo(29, 46)
          ..cubicTo(27, 26, 38, 16.5, 50, 16.5)
          ..cubicTo(62, 16.5, 73, 26, 71, 46)
          ..quadraticBezierTo(69, 32, 60, 27)
          ..quadraticBezierTo(52, 33, 40, 29)
          ..quadraticBezierTo(32, 34, 29, 46)
          ..close();
        canvas.drawPath(p, paint);
        canvas.drawPath(Path()..moveTo(38, 21)..quadraticBezierTo(48, 17, 58, 19.5), shine);
      case _Hair.bald:
        // yan beyaz saçlar
        for (final sx in const [-1.0, 1.0]) {
          final side = Path()
            ..moveTo(50 + sx * 19.5, 34)
            ..quadraticBezierTo(50 + sx * 22, 40, 50 + sx * 19.8, 47)
            ..quadraticBezierTo(50 + sx * 17.6, 41, 50 + sx * 18, 34)
            ..close();
          canvas.drawPath(side, Paint()..color = hair);
        }
    }
  }

  void _drawHat(Canvas canvas, double t) {
    switch (spec.hat) {
      case _Hat.none:
        return;
      case _Hat.fes:
        final fes = Path()
          ..moveTo(37, 27)
          ..lineTo(39.5, 12)
          ..quadraticBezierTo(50, 9.5, 60.5, 12)
          ..lineTo(63, 27)
          ..quadraticBezierTo(50, 30.5, 37, 27)
          ..close();
        canvas.drawPath(fes, Paint()..shader = LinearGradient(colors: [_shade(spec.hatColor, -.2), _shade(spec.hatColor, .15), _shade(spec.hatColor, -.25)]).createShader(const Rect.fromLTWH(37, 10, 26, 20)));
        canvas.drawOval(const Rect.fromLTWH(39.5, 9.6, 21, 4.4), Paint()..color = _shade(spec.hatColor, -.1));
        // püskül sallanır
        final sway = still ? 0.0 : math.sin(t * 2.4) * 1.6;
        final tassel = Paint()
          ..color = const Color(0xFF1B1B1F)
          ..strokeWidth = 1.2
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(const Offset(50, 11.8), Offset(57 + sway, 15), tassel);
        canvas.drawLine(Offset(57 + sway, 15), Offset(58.5 + sway * 1.3, 22), tassel..strokeWidth = 2);
      case _Hat.kasket:
        final cap = Path()
          ..moveTo(30, 31)
          ..cubicTo(30, 18, 42, 14.5, 51, 15)
          ..cubicTo(62, 15, 71, 20, 70.5, 31)
          ..close();
        canvas.drawPath(cap, Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [_shade(spec.hatColor, .15), _shade(spec.hatColor, -.15)]).createShader(const Rect.fromLTWH(30, 14, 41, 18)));
        // siper
        final brim = Path()
          ..moveTo(29, 31)
          ..quadraticBezierTo(50, 26, 72, 31)
          ..quadraticBezierTo(52, 36, 29, 31)
          ..close();
        canvas.drawPath(brim, Paint()..color = _shade(spec.hatColor, -.3));
        canvas.drawCircle(const Offset(51, 15.6), 1.1, Paint()..color = _shade(spec.hatColor, -.35));
      case _Hat.cap:
        break;
    }
  }

  // ───────────────────────── kollar ─────────────────────────
  void _drawArms(Canvas canvas, CharMood mood, double enter, double since, double t, double headDy) {
    final sleeve = Paint()
      ..color = _shade(spec.outfit, -.05)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 8.5
      ..strokeCap = StrokeCap.round;
    final hand = Paint()..color = _shade(spec.skin, -.06);
    if (mood == CharMood.think) {
      // sağ el çenede
      final e = enter.clamp(0.0, 1.0);
      final from = const Offset(80, 104);
      final elbow = Offset(74, 92 - 4 * e);
      final palm = Offset(lerp(74, 55.5, e), lerp(100, 63.5 + headDy, e));
      canvas.drawPath(Path()..moveTo(from.dx, from.dy)..quadraticBezierTo(elbow.dx, elbow.dy, palm.dx + 2, palm.dy + 3), sleeve);
      canvas.drawCircle(palm, 4.3, hand);
      canvas.drawCircle(palm + const Offset(-2.2, -2.6), 1.6, hand); // işaret parmağı
    } else if (mood == CharMood.celebrate) {
      final wave = still ? 0.0 : math.sin(since * math.pi * 2 * 1.6) * 3;
      for (final sx in const [-1.0, 1.0]) {
        // Kollar yanlara açılıp yumruklar başın iki yanında havaya kalkar
        // (daire içinde kalır, kesilmez).
        final shoulder = Offset(50 + sx * 24, 79);
        final fist = Offset(50 + sx * (31 + wave * .5), lerp(96, 27 + wave * .6, enter));
        final elbow = Offset(50 + sx * 39, lerp(94, 60, enter));
        canvas.drawPath(Path()..moveTo(shoulder.dx, shoulder.dy)..quadraticBezierTo(elbow.dx, elbow.dy, fist.dx, fist.dy + 3.5), sleeve);
        canvas.drawCircle(fist, 4.4, hand);
        canvas.drawCircle(fist + Offset(sx * -1.6, -1.8), 1.2, Paint()..color = Colors.white.withValues(alpha: .25));
      }
    } else if (mood == CharMood.love) {
      // iki el göğüste
      for (final sx in const [-1.0, 1.0]) {
        canvas.drawCircle(Offset(50 + sx * 5, 86), 3.8, hand);
      }
    }
  }

  // ───────────────────────── efektler ─────────────────────────
  void _hearts(Canvas canvas, double since) {
    for (var i = 0; i < 3; i++) {
      final p = ((since * .55) + i / 3) % 1;
      final x = 24 + i * 26 + math.sin(p * 6 + i) * 3;
      final y = 36 - p * 30;
      final a = (1 - p).clamp(0.0, 1.0);
      _heart(canvas, Offset(x, y), 3 + i * .6, const Color(0xFFFF4D6D).withValues(alpha: a));
    }
  }

  void _heart(Canvas canvas, Offset c, double s, Color color) {
    final p = Path()
      ..moveTo(c.dx, c.dy + s * .9)
      ..cubicTo(c.dx - s * 1.6, c.dy - s * .2, c.dx - s * .8, c.dy - s * 1.4, c.dx, c.dy - s * .5)
      ..cubicTo(c.dx + s * .8, c.dy - s * 1.4, c.dx + s * 1.6, c.dy - s * .2, c.dx, c.dy + s * .9)
      ..close();
    canvas.drawPath(p, Paint()..color = color);
  }

  void _confetti(Canvas canvas, double since) {
    const colors = [Color(0xFFFFD166), Color(0xFF06D6A0), Color(0xFFEF476F), Color(0xFF4CC9F0), Color(0xFFF8F9FA)];
    for (var i = 0; i < 16; i++) {
      final p = ((since * .45) + i * .0625) % 1;
      final x = (i * 37 % 100) + math.sin(p * 8 + i) * 4;
      final y = -4 + p * 70;
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(p * 9 + i);
      canvas.drawRect(const Rect.fromLTWH(-1.4, -.7, 2.8, 1.4), Paint()..color = colors[i % colors.length].withValues(alpha: (1 - p * .7)));
      canvas.restore();
    }
  }

  void _thinkDots(Canvas canvas, double t) {
    for (var i = 0; i < 3; i++) {
      final on = still || ((t * 2.2).floor() % 4) > i;
      canvas.drawCircle(Offset(74 + i * 6.0, 18 - i * 3.0), 1.6 + i * .7, Paint()..color = Colors.white.withValues(alpha: on ? .85 : .25));
    }
  }

  void _tear(Canvas canvas, double since, double headDy) {
    final p = (since * .6) % 1;
    final y = 46 + headDy + p * 12;
    canvas.drawPath(
      Path()
        ..moveTo(41, y - 2.4)
        ..quadraticBezierTo(39.4, y, 41, y + 1.2)
        ..quadraticBezierTo(42.6, y, 41, y - 2.4)
        ..close(),
      Paint()..color = const Color(0xFF8FD3FF).withValues(alpha: (1 - p).clamp(0.0, 1.0)),
    );
  }

  void _dizzy(Canvas canvas, double since, double headDy) {
    // Başın üstünde dönen yıldızlar ve darbe parlaması.
    final flash = (1 - since / .35).clamp(0.0, 1.0);
    if (flash > 0) canvas.drawCircle(Offset(50, 40 + headDy), 30 + (1 - flash) * 12, Paint()..color = Colors.white.withValues(alpha: .35 * flash));
    for (var i = 0; i < 3; i++) {
      final a = since * 5 + i * math.pi * 2 / 3;
      final p = Offset(50 + math.cos(a) * 16, 17 + headDy + math.sin(a) * 4);
      _star(canvas, p, 2.6, const Color(0xFFFFD166));
    }
  }

  void _star(Canvas canvas, Offset c, double r, Color color) {
    final path = Path();
    for (var i = 0; i < 10; i++) {
      final rr = i.isEven ? r : r * .45;
      final a = -math.pi / 2 + i * math.pi / 5;
      final pt = c + Offset(math.cos(a) * rr, math.sin(a) * rr);
      if (i == 0) {
        path.moveTo(pt.dx, pt.dy);
      } else {
        path.lineTo(pt.dx, pt.dy);
      }
    }
    canvas.drawPath(path..close(), Paint()..color = color);
  }

  static double lerp(double a, double b, double t) => a + (b - a) * t;

  @override
  bool shouldRepaint(covariant _CharacterPainter old) => old.spec != spec || old.still != still;
}


/// Çözülmüş karakter çizimleri: ifade değişirken boş kare görünmez.
final Map<String, ui.Image> _artImages = {};
final Set<String> _artLoading = {};

/// Resimli karakter karesi. Çizim tek parça kaymaz: ağın alt sırası (gövde)
/// yerinde durur, omuz ve baş kendi payı kadar eğilir, göğüs nefes alır.
class _ArtCharacterFrame extends StatefulWidget {
  final String id;
  final CharMood mood;
  final double t;
  final double since;
  final int seed;
  final bool still;
  final double size;
  const _ArtCharacterFrame({required this.id, required this.mood, required this.t, required this.since, required this.seed, required this.still, required this.size});

  @override
  State<_ArtCharacterFrame> createState() => _ArtCharacterFrameState();
}

class _ArtCharacterFrameState extends State<_ArtCharacterFrame> {
  late CharMood _shown = widget.mood;
  CharMood? _from;
  double _changedAt = -9;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Yalnız görünen ifade hemen, tepkide en çok kullanılanlar ardından yüklenir.
    for (final m in {widget.mood, CharMood.idle, CharMood.surprised, CharMood.happy, CharMood.hurt, CharMood.love}) {
      _load(artCharacterAsset(widget.id, m));
    }
  }

  void _load(String asset) {
    if (_artImages.containsKey(asset) || !_artLoading.add(asset)) return;
    final stream = AssetImage(asset).resolve(createLocalImageConfiguration(context));
    late final ImageStreamListener listener;
    listener = ImageStreamListener((info, _) {
      _artImages[asset] = info.image;
      stream.removeListener(listener);
      if (mounted) setState(() {});
    }, onError: (_, _) {
      _artLoading.remove(asset);
      stream.removeListener(listener);
    });
    stream.addListener(listener);
  }

  @override
  void didUpdateWidget(covariant _ArtCharacterFrame old) {
    super.didUpdateWidget(old);
    if (old.mood != widget.mood || old.id != widget.id) {
      _load(artCharacterAsset(widget.id, widget.mood));
      _from = _shown;
      _shown = widget.mood;
      _changedAt = widget.t;
    }
  }

  @override
  Widget build(BuildContext context) {
    final bg = switch (widget.mood) {
      CharMood.celebrate || CharMood.happy || CharMood.love => const [Color(0xFF8A2B4E), Color(0xFF2A0F2E)],
      CharMood.hurt => const [Color(0xFF8A2020), Color(0xFF2A0808)],
      CharMood.sad => const [Color(0xFF2F4A7A), Color(0xFF0E1630)],
      _ => const [Color(0xFF1F6B4F), Color(0xFF0A2A1E)],
    };
    final now = _artImages[artCharacterAsset(widget.id, _shown)];
    final before = _from == null ? null : _artImages[artCharacterAsset(widget.id, _from!)];
    final fade = widget.still ? 1.0 : ((widget.t - _changedAt) / .16).clamp(0.0, 1.0);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      decoration: BoxDecoration(gradient: RadialGradient(center: const Alignment(0, -.3), radius: .95, colors: bg)),
      child: CustomPaint(
        painter: _ArtPainter(
          image: now ?? before ?? _artImages[artCharacterAsset(widget.id, CharMood.idle)],
          // Yeni ifade eskisinin ÜSTÜNE açılır; arada karakter saydamlaşmaz.
          under: now != null && fade < 1 ? before : null,
          fade: now == null ? 1 : Curves.easeOut.transform(fade),
          pose: artPose(widget.mood, widget.t, widget.since, widget.seed, still: widget.still),
        ),
      ),
    );
  }
}

/// Bir andaki duruş. Uzunluklar karakter boyunun oranıdır.
class ArtPose {
  final double lean, head, hop, squash, breath, nod;
  const ArtPose({this.lean = 0, this.head = 0, this.hop = 0, this.squash = 0, this.breath = 0, this.nod = 0});
}

/// Sönümlü yay: darbeden sonra gidip gelerek durulur.
double _spring(double t, {double freq = 2.2, double damp = 3.2}) => t < 0 ? 0 : math.exp(-damp * t) * math.sin(t * freq * 2 * math.pi);

ArtPose artPose(CharMood mood, double t, double since, int seed, {bool still = false}) {
  if (still) return const ArtPose();
  final ph = (seed % 100) / 100 * math.pi * 2;
  final breath = math.sin(t * 2 * math.pi / 3.6 + ph);
  // Birbirine denk gelmeyen iki yavaş salınım: kurulmuş oyuncak gibi tekrar etmez.
  final sway = math.sin(t * .83 + ph) * .6 + math.sin(t * 1.37 + ph * 2) * .4;
  final enter = Curves.easeOutCubic.transform((since / .45).clamp(0.0, 1.0));
  switch (mood) {
    case CharMood.idle:
      return ArtPose(breath: breath, lean: sway * .012, head: sway * .030);
    case CharMood.think:
      return ArtPose(breath: breath, lean: .012 * enter, head: (.055 + math.sin(t * .9) * .015) * enter, nod: -.010 * enter);
    case CharMood.happy:
      return ArtPose(breath: breath, lean: math.sin(since * 2.3) * .018, head: math.sin(since * 2.3 + .5) * .055, hop: .025 * math.max(0, _spring(since, freq: 1.4, damp: 2.4)));
    case CharMood.love:
      return ArtPose(breath: breath, lean: math.sin(since * 1.5) * .022, head: .045 * enter + math.sin(since * 1.5 + .6) * .035);
    case CharMood.celebrate:
      // Kahkaha: omuzlar titrer, ara ara soluklanır.
      final laugh = math.max(0.0, math.sin(since * 1.9 + .6));
      return ArtPose(breath: breath, hop: .020 * laugh * (1 + math.sin(since * 17)) / 2, squash: .018 * laugh * math.sin(since * 17), lean: math.sin(since * 1.1) * .016, head: -.035 * enter + math.sin(since * 1.9) * .03, nod: -.012 * enter);
    case CharMood.surprised:
      // Geri irkilir, sonra yavaşça toparlanır.
      final jolt = math.exp(-1.6 * since);
      return ArtPose(breath: breath * .5 + math.sin(t * 5) * .35 * jolt, lean: -.050 * enter * (.35 + .65 * jolt), head: -.045 * enter * jolt + _spring(since, freq: 1.8) * .03, hop: .035 * math.max(0, _spring(since, freq: 1.3, damp: 4)), squash: -.025 * jolt * enter);
    case CharMood.hurt:
      // Darbe yana savurur; ardından öfkeyle dikilir ve burnundan solur.
      final anger = ((since - .7) / .6).clamp(0.0, 1.0);
      return ArtPose(breath: breath * (1 - anger) + math.sin(since * 5.2) * 1.25 * anger, lean: _spring(since, freq: 1.7, damp: 3) * .11, head: _spring(since - .05, freq: 1.7, damp: 2.6) * .20 + math.sin(since * 5.2) * .008 * anger, squash: .035 * math.max(0, _spring(since, freq: 1.7, damp: 5)), nod: .014 * anger);
    case CharMood.sad:
      // Omuzlar düşer, iç çeker.
      final sigh = math.max(0.0, math.sin(since * 1.25 - .4));
      return ArtPose(breath: sigh * 1.3, lean: .010 * enter, head: (.050 + math.sin(since * .8) * .012) * enter, squash: .022 * enter - .012 * sigh, nod: .020 * enter);
  }
}

class _ArtPainter extends CustomPainter {
  final ui.Image? image, under;
  final double fade;
  final ArtPose pose;
  const _ArtPainter({required this.image, required this.under, required this.fade, required this.pose});

  static const _cols = 6, _rows = 12;
  static final Uint16List _indices = () {
    final out = <int>[];
    for (var y = 0; y < _rows; y++) {
      for (var x = 0; x < _cols; x++) {
        final a = y * (_cols + 1) + x, b = a + _cols + 1;
        out.addAll([a, a + 1, b, a + 1, b + 1, b]);
      }
    }
    return Uint16List.fromList(out);
  }();

  @override
  void paint(Canvas canvas, Size size) {
    if (under != null) _draw(canvas, size, under!, 1);
    if (image != null) _draw(canvas, size, image!, under == null ? 1 : fade);
  }

  void _draw(Canvas canvas, Size size, ui.Image img, double opacity) {
    // Yüzün tamamı ve omuzlar daireye sığar.
    final h = size.height * 1.36, w = h * img.width / img.height;
    final left = (size.width - w) / 2, top = size.height * .07 - pose.hop * h;
    final positions = Float32List((_cols + 1) * (_rows + 1) * 2), uv = Float32List(positions.length);
    final neck = Offset(size.width / 2, top + h * .56);
    var k = 0;
    for (var y = 0; y <= _rows; y++) {
      final v = y / _rows;
      // 0: gövde altı (sabit), 1: baş tepesi.
      final up = 1 - v;
      final bend = up * up * (3 - 2 * up);
      final inHead = ((.60 - v) / .16).clamp(0.0, 1.0);
      final turn = inHead * inHead * (3 - 2 * inHead) * pose.head;
      final chest = math.exp(-math.pow((v - .78) / .16, 2)) * pose.breath * .010;
      final c = math.cos(turn), s = math.sin(turn);
      for (var x = 0; x <= _cols; x++) {
        final u = x / _cols;
        var px = left + w * (u + (u - .5) * (chest + pose.squash * .6));
        var py = top + h * (v - pose.breath * .006 * bend + pose.squash * up + pose.nod * bend);
        final dx = px - neck.dx, dy = py - neck.dy;
        px = neck.dx + dx * c - dy * s + pose.lean * bend * h;
        py = neck.dy + dx * s + dy * c;
        positions[k] = px;
        positions[k + 1] = py;
        uv[k] = u * img.width;
        uv[k + 1] = v * img.height;
        k += 2;
      }
    }
    final paint = Paint()
      ..isAntiAlias = true
      ..color = Color.fromRGBO(0, 0, 0, opacity)
      ..shader = ui.ImageShader(img, TileMode.decal, TileMode.decal, Matrix4.identity().storage, filterQuality: FilterQuality.medium);
    canvas.drawVertices(ui.Vertices.raw(ui.VertexMode.triangles, positions, textureCoordinates: uv, indices: _indices), BlendMode.srcOver, paint);
  }

  @override
  bool shouldRepaint(covariant _ArtPainter old) => old.image != image || old.under != under || old.fade != fade || old.pose != pose;
}
