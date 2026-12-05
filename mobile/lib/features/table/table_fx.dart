// mobile/lib/features/table/table_fx.dart
// Masa üstü efekt katmanı: taş uçuşu (yay, 3D çevirme, gölge, iniş ezilmesi)
// ve gerçek parçacık dumanı. Emoji/yazı karakteri kullanmaz.
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../widgets/tile_widget.dart';

/// Bir GlobalKey'in ekran koordinatındaki merkezi.
Offset centerOfKey(GlobalKey key) {
  final box = key.currentContext?.findRenderObject() as RenderBox?;
  if (box == null || !box.attached) return Offset.zero;
  return box.localToGlobal(box.size.center(Offset.zero));
}

class TableFxController {
  _TableFxLayerState? _state;

  /// Taşı [from] noktasından [to] noktasına uçurur (ekran koordinatları).
  /// [flip] true ise kapalı taş uçarken açılır (desteden çekme).
  void flyTile({
    required GameTile tile,
    required Offset from,
    required Offset to,
    Size size = const Size(44, 62),
    String skinId = 'tiles_ivory',
    bool flip = false,
    bool puffOnLand = true,
    Duration duration = const Duration(milliseconds: 560),
    VoidCallback? onLand,
  }) {
    final s = _state;
    if (s == null) {
      onLand?.call();
      return;
    }
    s._fly(tile, from, to, size, skinId, flip, puffOnLand, duration, onLand);
  }

  /// Verilen ekran noktasında duman çıkarır.
  void puff(Offset at, {Color color = const Color(0xFFCFD4DA)}) =>
      _state?._puff(at, color);

  /// Konumlar katmanın genişlik/yüksekliğinin oranı (0..1) olarak verilir.
  void flyTileFrac({
    required GameTile tile,
    required Offset from,
    required Offset to,
    Size size = const Size(34, 48),
    String skinId = 'tiles_ivory',
    bool flip = false,
    bool puffOnLand = true,
    Duration duration = const Duration(milliseconds: 520),
    VoidCallback? onLand,
  }) {
    final s = _state;
    if (s == null) {
      onLand?.call();
      return;
    }
    final area = s._layerSize();
    s._fly(tile, Offset(from.dx * area.width, from.dy * area.height),
        Offset(to.dx * area.width, to.dy * area.height), size, skinId, flip,
        puffOnLand, duration, onLand, local: true);
  }

  /// Kazanma kutlaması: masanın üstünde altın/turkuaz/kırmızı konfeti patlamaları.
  void confetti() {
    const colors = [Color(0xFFFFC531), Color(0xFF5EF0D0), Color(0xFFFF5C3D), Color(0xFFFFFFFF)];
    const spots = [Offset(.25, .35), Offset(.75, .35), Offset(.50, .25), Offset(.35, .55), Offset(.65, .55), Offset(.50, .45)];
    for (var i = 0; i < spots.length * 2; i++) {
      Future<void>.delayed(Duration(milliseconds: 90 * i), () {
        puffFrac(spots[i % spots.length], color: colors[i % colors.length]);
      });
    }
  }

  void puffFrac(Offset at, {Color color = const Color(0xFFCFD4DA)}) {
    final s = _state;
    if (s == null) return;
    final area = s._layerSize();
    s._puff(Offset(at.dx * area.width, at.dy * area.height), color, global: false);
  }
}

class TableFxLayer extends StatefulWidget {
  const TableFxLayer({super.key, required this.controller, required this.child});
  final TableFxController controller;
  final Widget child;

  @override
  State<TableFxLayer> createState() => _TableFxLayerState();
}

class _TableFxLayerState extends State<TableFxLayer> {
  final Map<int, Widget> _fx = {};
  int _nextId = 0;

  @override
  void initState() {
    super.initState();
    widget.controller._state = this;
  }

  @override
  void didUpdateWidget(TableFxLayer old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller._state = null;
      widget.controller._state = this;
    }
  }

  @override
  void dispose() {
    if (widget.controller._state == this) widget.controller._state = null;
    super.dispose();
  }

  Offset _local(Offset global) {
    final box = context.findRenderObject() as RenderBox?;
    return box == null ? global : box.globalToLocal(global);
  }

  bool get _reduced => MediaQuery.of(context).disableAnimations;

  void _add(Widget Function(int id) build) {
    final id = _nextId++;
    setState(() => _fx[id] = build(id));
  }

  void _remove(int id) {
    if (mounted) setState(() => _fx.remove(id));
  }

  Size _layerSize() {
    final box = context.findRenderObject() as RenderBox?;
    return (box != null && box.hasSize) ? box.size : MediaQuery.of(context).size;
  }

  void _fly(GameTile tile, Offset from, Offset to, Size size, String skinId,
      bool flip, bool puffOnLand, Duration duration, VoidCallback? onLand,
      {bool local = false}) {
    if (_reduced) {
      onLand?.call();
      return;
    }
    final f = local ? from : _local(from);
    final t = local ? to : _local(to);
    _add((id) => _FlyingTileFx(
          key: ValueKey('fly$id'),
          tile: tile,
          from: f,
          to: t,
          size: size,
          skinId: skinId,
          flip: flip,
          duration: duration,
          onLand: () {
            if (puffOnLand) HapticFeedback.selectionClick();
            if (puffOnLand) _softLand(t, size);
            onLand?.call();
          },
          onDone: () => _remove(id),
        ));
  }

  /// Okey Plus tarzı yumuşak iniş: toz/duman yok; taşın altında kısa, sönük bir ışık
  /// halkası açılıp kaybolur.
  void _softLand(Offset at, Size size) {
    if (_reduced) return;
    _add((id) => _SoftLandFx(key: ValueKey('land$id'), origin: at, tileSize: size, onDone: () => _remove(id)));
  }

  void _puff(Offset at, Color color, {bool global = true}) {
    if (_reduced) return;
    final p = global ? _local(at) : at;
    _add((id) => _PuffFx(
          key: ValueKey('puff$id'),
          origin: p,
          color: color,
          onDone: () => _remove(id),
        ));
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(child: widget.child),
        if (_fx.isNotEmpty)
          Positioned.fill(
            child: IgnorePointer(
              child: Stack(clipBehavior: Clip.none, children: _fx.values.toList()),
            ),
          ),
      ],
    );
  }
}

class _FlyingTileFx extends StatefulWidget {
  const _FlyingTileFx({
    super.key,
    required this.tile,
    required this.from,
    required this.to,
    required this.size,
    required this.skinId,
    required this.flip,
    required this.duration,
    required this.onLand,
    required this.onDone,
  });
  final GameTile tile;
  final Offset from;
  final Offset to;
  final Size size;
  final String skinId;
  final bool flip;
  final Duration duration;
  final VoidCallback onLand;
  final VoidCallback onDone;

  @override
  State<_FlyingTileFx> createState() => _FlyingTileFxState();
}

class _FlyingTileFxState extends State<_FlyingTileFx>
    with SingleTickerProviderStateMixin {
  static const _flightShare = .86;
  late final AnimationController _c =
      AnimationController(vsync: this, duration: widget.duration);
  bool _landed = false;

  @override
  void initState() {
    super.initState();
    _c.addListener(() {
      if (!_landed && _c.value >= _flightShare) {
        _landed = true;
        widget.onLand();
      }
    });
    _c.forward().whenComplete(() {
      if (mounted) widget.onDone();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  // Akıcılık: taş görseli bir kez kurulur ve RepaintBoundary içinde
  // önbelleğe alınır; her karede yalnızca konum/dönüş matrisi değişir
  // (yeniden yerleşim, Opacity katmanı ya da taş yeniden çizimi yok).
  late final Widget _front = RepaintBoundary(child: TileWidget(tile: widget.flip ? widget.tile.copyWith(faceDown: false) : widget.tile, skinId: widget.skinId));
  late final Widget _back = widget.flip ? RepaintBoundary(child: TileWidget(tile: widget.tile.copyWith(faceDown: true), skinId: widget.skinId)) : _front;

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    final dist = (widget.to - widget.from).distance;
    // Yumuşak kayış: taş masada süzülür, zıplamaz (Okey Plus hissi).
    final maxLift = math.min(14.0, dist * .05);
    return Positioned(
      left: 0,
      top: 0,
      width: s.width,
      height: s.height,
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final t = _c.value;
          final p = Curves.easeOutQuart.transform((t / _flightShare).clamp(0.0, 1.0));
          final land = ((t - _flightShare) / (1 - _flightShare)).clamp(0.0, 1.0);
          final ground = Offset.lerp(widget.from, widget.to, p)!;
          final arc = math.sin(math.pi * p);
          // İniş: sekme ve ezilme yok; taş kadife gibi yerine oturur.
          final lift = arc * maxLift;
          final squash = 0.0 * land;
          final flipAngle = widget.flip ? (1 - p) * math.pi : 0.0;
          final showBack = flipAngle > math.pi / 2;
          final lifted = 1 + arc * .05;
          final shadowScale = 1 - arc * .3;
          final shadowA = .32 * (1 - arc * .5);
          final m = Matrix4.identity()
            ..translate(ground.dx - s.width / 2, ground.dy - lift - s.height / 2)
            ..translate(s.width / 2, s.height / 2)
            ..setEntry(3, 2, .0012)
            ..rotateY(showBack ? flipAngle - math.pi : flipAngle)
            ..scale(lifted + squash, lifted - squash, 1.0)
            ..translate(-s.width / 2, -s.height / 2);
          return Stack(clipBehavior: Clip.none, children: [
            // Gölge: yer düzleminde kalır, taş yükseldikçe küçülür ve açılır.
            Transform.translate(
              offset: Offset(ground.dx - s.width * .45, ground.dy + s.height * .30),
              child: Transform.scale(
                scale: shadowScale,
                child: SizedBox(
                  width: s.width * .9,
                  height: s.height * .22,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.all(Radius.elliptical(s.width * .45, s.height * .11)),
                      gradient: RadialGradient(colors: [Color.fromRGBO(0, 0, 0, shadowA), const Color(0x00000000)]),
                    ),
                  ),
                ),
              ),
            ),
            Transform(transform: m, child: SizedBox(width: s.width, height: s.height, child: showBack ? _back : _front)),
          ]);
        },
      ),
    );
  }
}

class _Particle {
  _Particle(this.dx, this.rise, this.size, this.delay, this.spark);
  final double dx;
  final double rise;
  final double size;
  final double delay;
  final bool spark;
}

class _PuffFx extends StatefulWidget {
  const _PuffFx({super.key, required this.origin, required this.color, required this.onDone});
  final Offset origin;
  final Color color;
  final VoidCallback onDone;

  @override
  State<_PuffFx> createState() => _PuffFxState();
}

class _PuffFxState extends State<_PuffFx> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 650));
  late final List<_Particle> _ps;

  @override
  void initState() {
    super.initState();
    final rnd = math.Random();
    _ps = [
      // Taş çuhaya inince hafif toz; abartılı duman yok.
      for (var i = 0; i < 7; i++)
        _Particle((rnd.nextDouble() - .5) * 44, 10 + rnd.nextDouble() * 18,
            5 + rnd.nextDouble() * 7, rnd.nextDouble() * .15, false),
      for (var i = 0; i < 3; i++)
        _Particle((rnd.nextDouble() - .5) * 60, 8 + rnd.nextDouble() * 16,
            3 + rnd.nextDouble() * 3, rnd.nextDouble() * .1, true),
    ];
    _c.forward().whenComplete(() {
      if (mounted) widget.onDone();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: RepaintBoundary(
        child: CustomPaint(painter: _PuffPainter(_c, _ps, widget.origin, widget.color)),
      ),
    );
  }
}

class _PuffPainter extends CustomPainter {
  _PuffPainter(this.anim, this.ps, this.origin, this.color) : super(repaint: anim);
  final Animation<double> anim;
  double get t => anim.value;
  final List<_Particle> ps;
  final Offset origin;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    for (final p in ps) {
      final q = ((t - p.delay) / (1 - p.delay)).clamp(0.0, 1.0);
      if (q <= 0) continue;
      final ease = Curves.easeOutCubic.transform(q);
      final pos = origin + Offset(p.dx * ease, -p.rise * ease);
      if (p.spark) {
        canvas.drawCircle(
          pos,
          p.size * .22 * (1 - q * .6),
          Paint()..color = const Color(0xFFFFD27A).withValues(alpha: 1 - q),
        );
      } else {
        final fade = q < .18 ? q / .18 : (1 - q) / .82;
        final r = p.size * (.5 + 1.7 * q);
        // Bulanıklık filtresi yerine yumuşak radyal gradyan (çok daha ucuz).
        canvas.drawCircle(
          pos,
          r * 1.3,
          Paint()
            ..shader = RadialGradient(colors: [color.withValues(alpha: .46 * fade), color.withValues(alpha: 0)]).createShader(Rect.fromCircle(center: pos, radius: r * 1.3)),
        );
      }
    }
  }

  @override
  bool shouldRepaint(_PuffPainter old) => old.origin != origin || old.color != color;
}

class _SoftLandFx extends StatefulWidget {
  const _SoftLandFx({super.key, required this.origin, required this.tileSize, required this.onDone});
  final Offset origin;
  final Size tileSize;
  final VoidCallback onDone;
  @override
  State<_SoftLandFx> createState() => _SoftLandFxState();
}

class _SoftLandFxState extends State<_SoftLandFx> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 420))..forward().whenComplete(() { if (mounted) widget.onDone(); });
  @override
  void dispose() { _c.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => Positioned.fill(child: RepaintBoundary(child: CustomPaint(painter: _SoftLandPainter(_c, widget.origin, widget.tileSize))));
}

class _SoftLandPainter extends CustomPainter {
  _SoftLandPainter(this.anim, this.origin, this.tile) : super(repaint: anim);
  final Animation<double> anim;
  final Offset origin;
  final Size tile;
  @override
  void paint(Canvas canvas, Size size) {
    final q = Curves.easeOutCubic.transform(anim.value);
    final a = (1 - anim.value) * .30;
    final rect = Rect.fromCenter(center: origin + Offset(0, tile.height * .32), width: tile.width * (1.0 + .7 * q), height: tile.height * (.30 + .18 * q));
    canvas.drawOval(rect, Paint()..shader = RadialGradient(colors: [Color.fromRGBO(255, 236, 190, a), const Color(0x00FFECBE)]).createShader(rect));
    final rr = RRect.fromRectAndRadius(Rect.fromCenter(center: origin, width: tile.width * (1 + .14 * q), height: tile.height * (1 + .10 * q)), Radius.circular(tile.width * .16));
    canvas.drawRRect(rr, Paint()..style = PaintingStyle.stroke..strokeWidth = 1.6..color = Color.fromRGBO(255, 225, 150, a * 1.4));
  }
  @override
  bool shouldRepaint(_SoftLandPainter old) => false;
}
