import 'package:flutter/material.dart';

import '../core/app_theme.dart';
import 'okx_kit.dart';

/// Masa giriş ücreti seçici: yana kaydırmalı çip satırı yerine tek bir düğme;
/// dokununca açılır pencerede normal ve YÜKSEK masalar ızgara halinde seçilir.
/// Hızlı başlat ve masa kur ekranlarında aynı bileşen kullanılır.
class OkxFeePicker extends StatelessWidget {
  const OkxFeePicker({
    super.key,
    required this.value,
    required this.onChanged,
    this.turbo = false,
    this.balance,
    this.height = 38,
  });

  static const low = [1000, 5000, 10000, 25000, 100000];
  static const high = [250000, 500000, 1000000, 5000000];

  final int value;
  final ValueChanged<int> onChanged;
  final bool turbo;
  final int? balance;
  final double height;

  @override
  Widget build(BuildContext context) {
    final isHigh = value >= 250000;
    return Material(
      color: Colors.transparent,
      child: LayoutBuilder(builder: (context, constraints) {
        final compact = constraints.maxWidth < 190;
        return InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () async {
            final picked = await showOkxFeeSheet(context, value: value, turbo: turbo, balance: balance);
            if (picked != null) onChanged(picked);
          },
          child: Container(
            height: height,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: const Color(0x66000000),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: isHigh ? const Color(0xFFE2B24A) : OkeyXColors.line, width: isHigh ? 1.6 : 1),
            ),
            child: Row(children: [
              const OkxCoin(size: 16),
              SizedBox(width: compact ? 4 : 7),
              Flexible(child: Text(okxShort(value), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: OkeyXColors.cream))),
              if (isHigh && !compact) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                  decoration: BoxDecoration(color: const Color(0x33E2B24A), borderRadius: BorderRadius.circular(6)),
                  child: const Text('YÜKSEK', style: TextStyle(fontSize: 9, fontWeight: FontWeight.w900, color: Color(0xFFFFE08A), letterSpacing: .6)),
                ),
              ],
              const Spacer(),
              if (turbo && compact)
                const Tooltip(message: 'Turbo masada 10 kat bakiye gerekir', child: Icon(Icons.bolt_rounded, color: Color(0xFFFFD45A), size: 17))
              else if (turbo)
                Flexible(child: Text('gerekli ${okxShort(value * 10)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: OkeyXColors.muted))),
              const SizedBox(width: 4),
              const Icon(Icons.expand_more_rounded, color: Color(0xFFFFE08A), size: 20),
            ]),
          ),
        );
      }),
    );
  }
}

Future<int?> showOkxFeeSheet(BuildContext context, {required int value, bool turbo = false, int? balance}) {
  Widget tile(BuildContext c, int fee, bool high) {
    final need = turbo ? fee * 10 : fee;
    final short = balance != null && balance < need;
    final sel = fee == value;
    return SizedBox(
      width: 108,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => Navigator.pop(c, fee),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              gradient: sel
                  ? const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFFE36B), Color(0xFFFFA928)])
                  : LinearGradient(colors: high ? const [Color(0xFF3A2410), Color(0xFF1E1208)] : const [Color(0xFF1C2A24), Color(0xFF101A16)]),
              border: Border.all(color: sel ? const Color(0xFFFFF1B0) : (high ? const Color(0xFFE2B24A) : OkeyXColors.line), width: high || sel ? 1.6 : 1),
            ),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                if (high) Icon(Icons.workspace_premium_rounded, size: 14, color: sel ? const Color(0xFF3A2410) : const Color(0xFFFFD36B)),
                if (high) const SizedBox(width: 3),
                Text(okxShort(fee), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: sel ? const Color(0xFF2A1A08) : OkeyXColors.cream)),
              ]),
              const SizedBox(height: 2),
              Text(
                short ? '${okxShort(need)} gerekir' : (turbo ? 'turbo: ${okxShort(need)}' : 'giriş'),
                style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: sel ? const Color(0xFF4A3010) : (short ? const Color(0xFFFF8A80) : OkeyXColors.muted)),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  return showDialog<int>(
    context: context,
    barrierColor: const Color(0xAA000000),
    builder: (c) => Dialog(
      backgroundColor: const Color(0xF2141A22),
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: const BorderSide(color: Color(0x66E2B24A))),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Text('MASA GİRİŞİ', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900, letterSpacing: 1.4, color: Color(0xFFFFE08A))),
              const Spacer(),
              if (balance != null) ...[const OkxCoin(size: 14), const SizedBox(width: 4), Text(okxShort(balance), style: const TextStyle(fontWeight: FontWeight.w800, color: OkeyXColors.cream))],
              const SizedBox(width: 6),
              IconButton(visualDensity: VisualDensity.compact, onPressed: () => Navigator.pop(c), icon: const Icon(Icons.close_rounded, color: Colors.white70)),
            ]),
            const SizedBox(height: 4),
            const Text('NORMAL MASALAR', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, letterSpacing: 1.2, color: OkeyXColors.muted)),
            const SizedBox(height: 6),
            Wrap(spacing: 8, runSpacing: 8, children: [for (final f in OkxFeePicker.low) tile(c, f, false)]),
            const SizedBox(height: 12),
            const Text('👑 YÜKSEK MASALAR', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, letterSpacing: 1.2, color: Color(0xFFFFD36B))),
            const SizedBox(height: 6),
            Wrap(spacing: 8, runSpacing: 8, children: [for (final f in OkxFeePicker.high) tile(c, f, true)]),
            if (turbo) ...[
              const SizedBox(height: 10),
              const Text('Turbo masada masa ücretinin 10 katı bakiye gerekir.', style: TextStyle(fontSize: 10.5, color: OkeyXColors.muted, fontWeight: FontWeight.w700)),
            ],
          ]),
        ),
      ),
    ),
  );
}
