import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../design/okx_assets.dart';
import '../../widgets/okx_kit.dart';
import '../../core/app_theme.dart';

/// Hızlı oyun eşleşme bekleme ekranı (premium: koyu zümrüt + altın). Masa
/// ortada küçük bir çuha masa, bilgi paneli masanın üstünde koyu cam. Tüm
/// sahne 1200x640 tuvalde çizilip ekrana sığdırılır.
class QuickMatchWaitingView extends StatelessWidget {
  const QuickMatchWaitingView({super.key, required this.entryFee, required this.variantLabel, required this.turbo, required this.assisted,
      required this.occupiedCount, required this.botCount, required this.tableReady, required this.fillAtMs, required this.nowMs,
      required this.top, required this.left, required this.right, required this.bottom, this.onCancel, this.cup = const {}});
  /// Boğaz Kupası masasıysa tur bilgisi (ad, geçen sayısı).
  final Map<String, dynamic> cup;
  final int entryFee;
  final String variantLabel;
  final bool turbo, assisted, tableReady;
  final int occupiedCount, botCount, fillAtMs;
  final ValueNotifier<int> nowMs;
  final Widget top, left, right, bottom;
  final VoidCallback? onCancel;

  static Widget _chip(String label) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
    decoration: BoxDecoration(color: const Color(0x2234E7A0), borderRadius: BorderRadius.circular(14),
      border: Border.all(color: const Color(0x6634E7A0))),
    child: Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: Color(0xFFBFF5DC), letterSpacing: .4)),
  );

  @override
  Widget build(BuildContext context) {
    // Premium bekleme ekranı: koyu zümrüt/altın tasarım dili. Masa ekranın
    // ortasında küçük bir çuha masa; bilgi paneli masanın üstünde yarı saydam
    // koyu cam. Tüm sahne 1200x640 tuvalde çizilip ekrana sığdırılır.
    const gold = Color(0xFFE6B450);
    const goldHi = Color(0xFFFFE08A);
    return ColoredBox(
      color: const Color(0xFF04140E),
      child: Stack(fit: StackFit.expand, children: [
        OkxArt(OkxAssets.lobbyBackground, fit: BoxFit.cover, quality: FilterQuality.low,
          placeholder: const DecoratedBox(decoration: okeyXBackdrop)),
        const DecoratedBox(decoration: BoxDecoration(gradient: RadialGradient(
          center: Alignment(0, 0), radius: 1.05,
          colors: [Color(0x88072A1D), Color(0xF2030E0A)],
        ))),
        Center(child: LayoutBuilder(builder: (context, constraints) {
          // Tuval 1200x640: üst ve alt koltuk ekrana kenar boşluğuyla sığar.
          final width = math.min(constraints.maxWidth, constraints.maxHeight * 1200 / 640);
          return SizedBox(width: width, height: constraints.maxHeight,
            child: FittedBox(fit: BoxFit.contain, child: SizedBox(width: 1200, height: 640,
              child: Stack(clipBehavior: Clip.none, children: [
                // Masa: altın kenarlı ahşap çerçeve + yeşil çuha (eski hâlinden belirgin küçük).
                Positioned(left: 300, right: 300, top: 168, bottom: 168, child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(170),
                    gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter,
                      colors: [Color(0xFF6B4426), Color(0xFF3E2512)]),
                    border: Border.all(color: gold.withValues(alpha: .85), width: 3),
                    boxShadow: const [
                      BoxShadow(color: Color(0xAA000000), blurRadius: 40, offset: Offset(0, 22)),
                      BoxShadow(color: Color(0x33E6B450), blurRadius: 30, spreadRadius: 2),
                    ],
                  ),
                  padding: const EdgeInsets.all(16),
                  child: Container(decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(154),
                    gradient: const RadialGradient(radius: .95, colors: [Color(0xFF1F7A4F), Color(0xFF125237), Color(0xFF0A3524)]),
                    border: Border.all(color: const Color(0x66FFE08A), width: 1.4),
                  )),
                )),
                // Bilgi paneli (masanın üstünde koyu cam).
                Positioned(left: 370, right: 370, top: 204, child: Container(
                  padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(24),
                    gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter,
                      colors: [Color(0xEE0F2C21), Color(0xEE071A13)]),
                    border: Border.all(color: gold.withValues(alpha: .75), width: 1.6),
                    boxShadow: const [BoxShadow(color: Color(0x99000000), blurRadius: 24, offset: Offset(0, 10))],
                  ),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    ShaderMask(
                      shaderCallback: (r) => const LinearGradient(colors: [goldHi, gold, Color(0xFFB98A2E)]).createShader(r),
                      child: Text(cup.isEmpty ? 'HIZLI OYUN' : 'BOĞAZ KUPASI', style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w900, color: Colors.white, letterSpacing: 3)),
                    ),
                    const SizedBox(height: 6),
                    Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Icon(cup.isEmpty ? Icons.monetization_on_rounded : Icons.emoji_events_rounded, color: gold, size: 26),
                      const SizedBox(width: 6),
                      Text(cup.isEmpty ? okxFormat(entryFee) : '${cup['name']}', style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900, color: goldHi)),
                    ]),
                    const SizedBox(height: 8),
                    ValueListenableBuilder<int>(valueListenable: nowMs, builder: (context, now, _) {
                      final deadline = fillAtMs;
                      final seconds = deadline > 0 ? ((deadline - now) / 1000).ceil().clamp(0, 15) : 0;
                      final dots = '.' * (1 + (now ~/ 450) % 3);
                      final message = tableReady ? 'Oyuncular hazır, oyun başlıyor'
                        : seconds > 0 ? 'Oyuncular aranıyor$dots  $seconds sn'
                        : 'Masa hazırlanıyor$dots';
                      return Text(message, textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Color(0xFFDDEFE5)));
                    }),
                    const SizedBox(height: 10),
                    Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      _chip(variantLabel), const SizedBox(width: 6),
                      _chip(turbo ? 'TURBO' : 'NORMAL'), const SizedBox(width: 6),
                      _chip(assisted ? 'YARDIMLI' : 'YARDIMSIZ'),
                    ]),
                    const SizedBox(height: 8),
                    Text('$occupiedCount/4 koltuk dolu${botCount > 0 ? ' • $botCount bot' : ''}',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Color(0xFF8FB5A3))),
                  ]),
                )),
                Positioned(left: 545, top: 22, child: top),
                Positioned(left: 150, top: 236, child: left),
                Positioned(right: 150, top: 236, child: right),
                Positioned(left: 545, bottom: 18, child: bottom),
                Positioned(right: 40, top: 22, child: GestureDetector(
                  onTap: onCancel,
                  child: Container(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                    decoration: BoxDecoration(color: const Color(0xCC07150F), borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: gold.withValues(alpha: .6))),
                    child: const Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.close_rounded, color: goldHi, size: 18), SizedBox(width: 5),
                      Text('İPTAL', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 13, letterSpacing: .6)),
                    ]))),
                ),
              ])))); 
        })),
      ]),
    );
  }
}
