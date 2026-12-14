// Per panosu önizlemesi (yalnız OKEYX_GOLDENS=1 ile PNG üretir).
// Masa ekranındaki pano ile aynı ölçü formülleri (table_screen: seri x214,
// toplam 550 birim, zoneH), aynı yerleşim (splitMeldZones + fitMeldFlow),
// aynı per kutusu payları (sol 4, üst 2, sağ 3, alt 3; taş arası 1) ve
// aynı delik çizimiyle 2400×1080 telefonda (800×360, orta ıstaka) çizilir.
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:okeyx_mobile/features/table/meld_grid.dart';
import 'package:okeyx_mobile/widgets/tile_widget.dart';

class _Holes extends CustomPainter {
  const _Holes(this.pitchX, this.pitchY, this.tileW, this.tileH);
  final double pitchX, pitchY, tileW, tileH;
  @override
  void paint(Canvas canvas, Size size) {
    final hole = Paint()..color = const Color(0x2E000000);
    final rim = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .8
      ..color = const Color(0x1AFFFFFF);
    final r = Radius.circular(math.max(1.5, tileW * .12));
    for (var y = 2.0; y + tileH <= size.height + .5; y += pitchY) {
      for (var x = 4.0; x + tileW <= size.width + .5; x += pitchX) {
        final rr = RRect.fromRectAndRadius(Rect.fromLTWH(x, y, tileW, tileH), r);
        canvas.drawRRect(rr, hole);
        canvas.drawRRect(rr, rim);
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

Widget _zone(String label, List<List<(int, int)>> melds, double w, double h, double startTw, {required bool board}) {
  final inner = Size(w - 16, h - 18);
  final lengths = [for (final m in melds) m.length];
  final fit = melds.isEmpty ? null : fitMeldFlow(lengths, width: inner.width, height: inner.height, startTw: startTw, minTw: 4);
  return SizedBox(
    width: w,
    height: h,
    child: Stack(clipBehavior: Clip.none, children: [
      Positioned.fill(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: board ? const Color(0xC7142A4A) : const Color(0x2E1A1133),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: board ? const Color(0x8CC9973F) : const Color(0x4DFFCE6E), width: 1.4),
          ),
        ),
      ),
      if (fit != null)
        Positioned.fill(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 12, 8, 6),
            child: Stack(clipBehavior: Clip.none, children: [
              Positioned.fill(child: CustomPaint(painter: _Holes(fit.pitchX, fit.pitchY, fit.tw, fit.tw * 1.42))),
              for (var i = 0; i < melds.length; i++)
                Positioned(
                  left: 4 + fit.slots[i].col * fit.pitchX - 4,
                  top: 2 + fit.slots[i].row * fit.pitchY - 2,
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(4, 2, 3, 3),
                    decoration: BoxDecoration(color: const Color(0x2E000000), borderRadius: BorderRadius.circular(8)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      for (final t in melds[i])
                        Padding(
                          padding: const EdgeInsets.only(right: 1.0),
                          child: SizedBox(
                            width: fit.tw,
                            height: fit.tw * 1.42,
                            child: TileWidget(tile: GameTile(id: 'p$i-${t.$1}-${t.$2}-${melds[i].indexOf(t)}', number: t.$1, colorIndex: t.$2 < 0 ? 3 : t.$2, isJoker: t.$2 == -1, isFakeJoker: t.$2 == -2), bigNumber: fit.tw < 18),
                          ),
                        ),
                    ]),
                  ),
                ),
            ]),
          ),
        ),
      Positioned(
        left: 12,
        top: -8,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(color: board ? const Color(0xFF1E1043) : const Color(0xFF241748), borderRadius: BorderRadius.circular(6), border: Border.all(color: board ? const Color(0x33FFECBE) : const Color(0x66FFCE6E))),
          child: Text(label, style: TextStyle(fontSize: 9, fontWeight: FontWeight.w900, letterSpacing: 1.6, color: board ? const Color(0xFFBFE9D2) : const Color(0xFFFFD98A))),
        ),
      ),
    ]),
  );
}

Widget _board(List<List<(int, int)>> seri, List<List<(int, int)>> pairs, String title) {
  const w = 800.0, h = 360.0;
  const sx = w / 1000, sy = h / 450;
  final k = math.min(sx, sy);
  const inset = 122 * sx; // orta ıstaka
  final rackTop = h - 5 * sy - (w - 2 * inset) / 6.4;
  final openBar = math.max(245 * sy, rackTop - 51 * sy);
  final zoneH = math.max(180 * sy, openBar - 65 * sy);
  final startTw = (38 * k).clamp(16.0, 44.0).toDouble();
  final z = splitMeldZones([for (final m in seri) m.length], [for (final m in pairs) m.length], total: 550 * sx - 8, height: zoneH - 18, startTw: startTw);
  return Container(
    width: w,
    height: h,
    color: const Color(0xFF8A3A0E),
    child: Stack(children: [
      Positioned(left: 214 * sx, top: 60 * sy, child: _zone('SERİ ALANI', seri, z.seriW, zoneH, startTw, board: true)),
      Positioned(left: 214 * sx + z.seriW + 8, top: 60 * sy, child: _zone('ÇİFT ALANI', pairs, z.pairW, zoneH, startTw, board: false)),
      Positioned(left: 10, bottom: 10, child: Text('$title  •  seri taş ${z.seriTw.toStringAsFixed(1)}  çift taş ${z.pairTw.toStringAsFixed(1)}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Colors.white))),
      // Istakanın yeri (ölçü için).
      Positioned(left: inset, right: inset, top: rackTop, bottom: 5 * sy, child: const DecoratedBox(decoration: BoxDecoration(color: Color(0xFF5A3415)))),
    ]),
  );
}

// Okey (yıldız) taşı: renk -1, sahte okey: renk -2.
List<(int, int)> _run(int from, int to, int c) => [for (var n = from; n <= to; n++) (n, c)];
List<(int, int)> _set(int n, List<int> cs) => [for (final c in cs) (n, c)];
List<(int, int)> _pair(int n, int c) => [(n, c), (n, c)];

Future<void> _fonts() async {
  final nunito = FontLoader('Nunito');
  for (final w in const [500, 600, 700, 800, 900]) {
    nunito.addFont(rootBundle.load('assets/fonts/Nunito-$w.ttf'));
  }
  await nunito.load();
  await (FontLoader('NunitoBlack')..addFont(rootBundle.load('assets/fonts/NunitoBlack.ttf'))).load();
}

void main() {
  final goldens = Platform.environment.containsKey('OKEYX_GOLDENS');
  // Renk: 0 kırmızı, 1 mavi, 2 siyah, 3 sarı.
  final screenshot = (
    [
      // Ekran görüntüsündeki gibi okey yıldızlı perler.
      [(5, 0), (6, 0), (7, -1), (8, 0), (9, 0), (10, 0)], [(7, -1), (8, 2), (9, 2), (10, 2)], _run(10, 13, 2), [(4, 3), (5, 3), (6, -2), (7, -1)],
      _set(1, [3, 2, 1]), _set(11, [0, 3, 1]), _run(9, 12, 3), _run(3, 5, 2), _set(9, [0, 3, 2, 1]), [(6, -1), (6, -1), (6, 1)], _set(12, [3, 2, 1]), _set(11, [0, 2, 1]),
    ],
    [_pair(6, 3), _pair(13, 0), _pair(3, 0), _pair(13, 3), _pair(8, 3), _pair(10, 3), _pair(2, 3), _pair(5, 1), _pair(8, 1)],
  );
  // Dört kişi açmış gerçekçi masa: 3 oyuncu seri açmış (101+), biri çift açmış;
  // perlere taş işlenmiş, okeyler perlerde.
  final dortKisi = (
    [
      // 1. oyuncu (seri, 108)
      _run(9, 13, 0), _set(7, [0, 1, 2]), [(3, 3), (4, 3), (5, -1), (6, 3)], _set(12, [0, 1, 3]),
      // 2. oyuncu (seri, 104)
      _run(1, 5, 1), _set(10, [0, 1, 2, 3]), _run(8, 11, 2), [(13, 0), (13, -1), (13, 2)],
      // 3. oyuncu (seri, 115)
      _run(6, 12, 3), _set(9, [0, 2, 3]), _run(2, 4, 0), _set(11, [1, 2, 3]), [(6, 2), (7, 2), (8, -1)],
    ],
    // 4. oyuncu (çift, 6 çift) + işlenen çiftler
    [_pair(4, 0), _pair(9, 1), _pair(12, 2), _pair(2, 3), _pair(7, 3), _pair(10, 2), _pair(5, 1)],
  );
  final cases = <String, (List<List<(int, int)>>, List<List<(int, int)>>)>{
    'dort_kisi_acmis': dortKisi,
    'az_per': ([_run(5, 8, 0), _set(11, [0, 3, 1]), _run(3, 5, 2)], [_pair(6, 3), _pair(13, 0)]),
    'ekran_goruntusu_12seri_9cift': screenshot,
    'cok_cift_6seri_28cift': ([[(5, 0), (6, -1), (7, 0), (8, 0)], _set(11, [0, 3, 1]), _run(3, 5, 2), _run(9, 12, 3), _set(7, [0, 2, 1]), _run(1, 3, 1)], [for (var i = 0; i < 28; i++) _pair(1 + i % 13, i % 4)]),
    'cok_seri_20seri_10cift': ([for (var i = 0; i < 20; i++) _run(1 + i % 9, 3 + i % 9 + (i % 3), i % 4)], [for (var i = 0; i < 10; i++) _pair(1 + i, i % 4)]),
  };
  for (final c in cases.entries) {
    testWidgets('per panosu önizleme ${c.key}', (tester) async {
      if (!goldens) return;
      await _fonts();
      // Telefondaki gerçek piksel yoğunluğu (×3): 800×360 düzen 2400×1080 piksele
      // büyütülerek çizilir; küçük rakamlar telefonda nasılsa öyle görünür.
      tester.view.physicalSize = const Size(2400, 1080);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(debugShowCheckedModeBanner: false, theme: ThemeData(fontFamily: 'Nunito'), home: Scaffold(body: SizedBox.expand(child: FittedBox(fit: BoxFit.contain, alignment: Alignment.topLeft, child: _board(c.value.$1, c.value.$2, c.key))))));
      // Taş görselleri (fildişi gövde) yüklensin: ilk çizim boş gövdeyle çıkmasın.
      for (var i = 0; i < 3; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
        await tester.pump();
      }
      await expectLater(find.byType(Scaffold), matchesGoldenFile('goldens/pano_${c.key}.png'));
    });
  }
}
