import 'package:flutter/material.dart';

import '../core/app_theme.dart';
import 'okx_kit.dart';

/// Küçük, zarif masa daveti: sağ üstte belirir, oyunu ve ıstakayı kapatmaz.
/// Gönderen avatarı + adı, mod bilgisi, Kabul/Reddet ve süre çubuğu.
class InviteToast extends StatefulWidget {
  const InviteToast({
    super.key,
    required this.fromName,
    required this.mode,
    required this.onAccept,
    required this.onDecline,
    required this.onTimeout,
    this.avatarUrl,
    this.seconds = 40,
  });

  final String fromName;
  final String mode;
  final String? avatarUrl;
  final int seconds;
  final VoidCallback onAccept;
  final VoidCallback onDecline;
  final VoidCallback onTimeout;

  @override
  State<InviteToast> createState() => _InviteToastState();
}

class _InviteToastState extends State<InviteToast> with TickerProviderStateMixin {
  late final AnimationController _life = AnimationController(vsync: this, duration: Duration(seconds: widget.seconds))..forward();
  late final AnimationController _in = AnimationController(vsync: this, duration: const Duration(milliseconds: 320))..forward();
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _life.addStatusListener((s) {
      if (s == AnimationStatus.completed) _finish(widget.onTimeout);
    });
  }

  void _finish(VoidCallback cb) {
    if (_done) return;
    _done = true;
    _in.reverse().whenComplete(cb);
  }

  @override
  void dispose() {
    _life.dispose();
    _in.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final curve = CurvedAnimation(parent: _in, curve: Curves.easeOutCubic, reverseCurve: Curves.easeIn);
    return Positioned(
      top: 0,
      right: 0,
      child: SafeArea(
        child: AnimatedBuilder(
          animation: curve,
          builder: (context, child) => Transform.translate(
            offset: Offset(40 * (1 - curve.value), 0),
            child: Opacity(opacity: curve.value.clamp(0, 1).toDouble(), child: child),
          ),
          child: Material(
            color: Colors.transparent,
            child: Container(
              width: 300,
              margin: const EdgeInsets.only(top: 8, right: 10),
              padding: const EdgeInsets.fromLTRB(11, 10, 11, 9),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xF21B3026), Color(0xF20C1511)]),
                border: Border.all(color: OkeyXColors.neon.withValues(alpha: .58), width: 1.2),
                boxShadow: const [
                  BoxShadow(color: Color(0xCC000000), blurRadius: 24, offset: Offset(0, 10)),
                  BoxShadow(color: Color(0x333DFF9A), blurRadius: 22, spreadRadius: -7),
                ],
              ),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Row(children: [
                  OkxAvatar(name: widget.fromName, imageUrl: widget.avatarUrl, size: 34),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                      Text(widget.fromName, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w900, color: OkeyXColors.cream)),
                      const SizedBox(height: 1),
                      Text('Masaya çağırıyor • ${widget.mode}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: OkeyXColors.muted)),
                    ]),
                  ),
                  _round(Icons.close_rounded, OkeyXColors.danger, () => _finish(widget.onDecline)),
                  const SizedBox(width: 6),
                  _round(Icons.check_rounded, OkeyXColors.neon, () => _finish(widget.onAccept)),
                ]),
                const SizedBox(height: 6),
                AnimatedBuilder(
                  animation: _life,
                  builder: (_, __) => ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: LinearProgressIndicator(minHeight: 2, value: 1 - _life.value, backgroundColor: const Color(0x223DFF9A), color: OkeyXColors.neon),
                  ),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  Widget _round(IconData icon, Color color, VoidCallback onTap) => InkResponse(
        onTap: onTap,
        radius: 22,
        child: Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(shape: BoxShape.circle, color: color.withValues(alpha: .14), border: Border.all(color: color.withValues(alpha: .7))),
          child: Icon(icon, size: 18, color: color),
        ),
      );
}
