// Masadaki evcil dost artık canlı (sahip isteği, Aralık 2026): nefes alır,
// kendi kendine poz değiştirir (oyuncu seçmez), sahibinin sırası gelince dikkat
// kesilir, sahibi kazanınca zıplayarak kutlar, kaybedince üzülür. Pozlar arasında
// yumuşak geçiş ve küçük bir sıçrama vardır. Hareketleri azalt açıkken sabit durur.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../features/fun/mascot_poses.dart';

enum PetEvent { none, turn, win, lose, surprised }

class LivingPet extends StatefulWidget {
  final String kind; // cat | dog
  final double height;
  final String mood; // sunucudan: happy, hungry, sad, sleep…
  final PetEvent event;
  final bool reduced;
  const LivingPet({super.key, required this.kind, required this.height, this.mood = 'happy', this.event = PetEvent.none, this.reduced = false});

  @override
  State<LivingPet> createState() => _LivingPetState();
}

class _LivingPetState extends State<LivingPet> with TickerProviderStateMixin {
  late final AnimationController _breath = AnimationController(vsync: this, duration: const Duration(milliseconds: 700));
  late final AnimationController _hop = AnimationController(vsync: this, duration: const Duration(milliseconds: 520));
  Timer? _timer;
  int _step = 0;
  String _pose = 'happy';

  /// Eski poz sönmeden aynı poza dönülürse iki resim aynı anahtarı taşımasın.
  int _poseSeq = 0;

  static const _idle = ['happy', 'wink', 'curious', 'content', 'happy', 'attention', 'play', 'clean', 'happy', 'love', 'yawn', 'curious'];
  static const _hungry = ['request', 'sad', 'request', 'eating'];
  static const _win = ['celebrate', 'love', 'celebrate', 'play'];
  static const _lose = ['sad', 'sad', 'angry', 'sad'];

  @override
  void initState() {
    super.initState();
    // Denetleyiciler ekran kapanırken ilk kez kurulmasın.
    _breath;
    _hop;
    _step = widget.kind.hashCode.abs() % _idle.length;
    _pose = _computePose();
    if (!widget.reduced) _startTimer();
  }

  void _startTimer() {
    _timer?.cancel();
    // Karakterlerle aynı saat: 10 sn'lik döngünün 5. saniyesinde poz değişir
    // (kısa sıçrama + esneme); geri kalan sürede dost sabit durur.
    final now = DateTime.now().millisecondsSinceEpoch;
    final wait = (15000 - now % 10000) % 10000;
    _timer = Timer(Duration(milliseconds: wait + 20), () {
      if (!mounted) return;
      _step++;
      _setPose(_computePose());
      _startTimer();
    });
  }

  String _computePose() {
    switch (widget.event) {
      case PetEvent.win:
        return _win[_step % _win.length];
      case PetEvent.lose:
        return _lose[_step % _lose.length];
      case PetEvent.turn:
        return _step.isEven ? 'attention' : 'curious';
      case PetEvent.surprised:
        return 'surprised';
      case PetEvent.none:
        break;
    }
    if (widget.mood == 'sleep') return 'sleep';
    if (widget.mood == 'hungry') return _hungry[_step % _hungry.length];
    if (widget.mood == 'sad') return _step % 3 == 2 ? 'angry' : 'sad';
    return _idle[_step % _idle.length];
  }

  void _setPose(String next) {
    if (next == _pose) return;
    setState(() {
      _pose = next;
      _poseSeq++;
    });
    if (!widget.reduced) {
      _hop.forward(from: 0);
      _breath.forward(from: 0).then((_) {
        if (mounted) _breath.reverse();
      });
    }
  }

  @override
  void didUpdateWidget(covariant LivingPet old) {
    super.didUpdateWidget(old);
    if (old.reduced != widget.reduced) {
      if (widget.reduced) {
        _timer?.cancel();
        _breath.stop();
      } else {
        _startTimer();
      }
    }
    if (old.event != widget.event || old.mood != widget.mood || old.kind != widget.kind) {
      _step = 0;
      _setPose(_computePose());
      if (widget.event == PetEvent.win && !widget.reduced) _hop.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _breath.dispose();
    _hop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final h = widget.height;
    final image = Image.asset(
      mascotPoseAsset(widget.kind, _pose),
      key: ValueKey('pet-$_pose-$_poseSeq'),
      height: h,
      cacheHeight: (h * 3).round(),
      filterQuality: FilterQuality.medium,
      gaplessPlayback: true,
      errorBuilder: (_, __, ___) => Image.asset(mascotPoseFallback(widget.kind), height: h),
    );
    if (widget.reduced) return SizedBox(height: h, child: image);
    // Kendi katmanında: nefes/zıplama karesi masanın tamamını yeniden çizdirmez.
    return RepaintBoundary(child: AnimatedBuilder(
      animation: Listenable.merge([_breath, _hop]),
      builder: (context, child) {
        final b = Curves.easeInOut.transform(_breath.value);
        final hop = math.sin(_hop.value * math.pi);
        final celebrate = widget.event == PetEvent.win ? 1.6 : 1.0;
        return Transform.translate(
          offset: Offset(0, -hop * h * .14 * celebrate),
          child: Transform(
            alignment: Alignment.bottomCenter,
            transform: Matrix4.diagonal3Values(1 + b * .02 - hop * .04, 1 - b * .03 + hop * .07, 1),
            child: child,
          ),
        );
      },
      child: SizedBox(
        height: h,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 260),
          switchInCurve: Curves.easeOut,
          switchOutCurve: Curves.easeIn,
          layoutBuilder: (current, previous) => Stack(alignment: Alignment.bottomCenter, children: [...previous, if (current != null) current]),
          child: image,
        ),
      ),
    ));
  }
}
