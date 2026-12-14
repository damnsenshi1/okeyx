import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// Seri panosunda bir perin hücresi (satır, sütun). Sütun = taş genişliği adımı.
class MeldCell {
  const MeldCell(this.row, this.col, [this.len = 0]);
  final int row;
  final int col;

  /// Yerleştirildiği andaki taş sayısı (eşitlikte sayılmaz).
  final int len;

  @override
  bool operator ==(Object other) => other is MeldCell && other.row == row && other.col == col;

  @override
  int get hashCode => Object.hash(row, col);

  @override
  String toString() => 'MeldCell($row, $col)';
}

/// 101 Okey Plus tarzı sabit ızgara yerleşimi.
///
/// * [melds]: masadaki perler, masadaki sırasıyla: kimlik → taş sayısı.
/// * [cols]: bir satırdaki hücre (taş) sayısı.
/// * [previous]: önceki yerleşim. Hâlâ sığan per YERİNDE KALIR (yeni per gelince
///   eskiler kaymaz; taş işlenince per yerinde sağa uzar).
/// * Her per kendi taşları + 1 boşluk hücresi kaplar. Yeni yerleştirilen per
///   ayrıca sağında [reserve] hücre işleme payı ister; bu pay başka yeni perlere
///   verilmez (satır sonunda pay kırpılır).
/// * Yeri artık sığmayan per (uzayıp başka pere çarptıysa, sütun sayısı
///   küçüldüyse) ilk boş yere taşınır.
Map<String, MeldCell> placeMeldsOnGrid({
  required List<MapEntry<String, int>> melds,
  required int cols,
  Map<String, MeldCell> previous = const {},
  int reserve = 1,
}) {
  final out = <String, MeldCell>{};
  if (cols <= 0) return out;
  final hard = <int, List<bool>>{};
  final soft = <int, List<bool>>{};
  List<bool> rowOf(Map<int, List<bool>> m, int r) => m.putIfAbsent(r, () => List<bool>.filled(cols, false));
  bool freeHard(int r, int c0, int n) {
    if (c0 < 0 || n <= 0 || c0 + n > cols) return false;
    final row = hard[r];
    if (row == null) return true;
    for (var c = c0; c < c0 + n; c++) {
      if (row[c]) return false;
    }
    return true;
  }

  bool freeAll(int r, int c0, int n) {
    if (!freeHard(r, c0, n)) return false;
    final row = soft[r];
    if (row == null) return true;
    for (var c = c0; c < c0 + n; c++) {
      if (row[c]) return false;
    }
    return true;
  }

  void place(String id, int r, int c0, int len) {
    final body = math.min(len + 1, cols - c0); // taşlar + boşluk hücresi
    final h = rowOf(hard, r);
    for (var c = c0; c < c0 + body; c++) {
      h[c] = true;
    }
    final s = rowOf(soft, r);
    for (var c = c0 + body; c < math.min(cols, c0 + body + reserve); c++) {
      if (!h[c]) s[c] = true;
    }
    out[id] = MeldCell(r, c0, len);
  }

  // 1) Önceki yerinde hâlâ sığanlar yerinde kalır. Önce boyu değişmeyenler,
  //    sonra uzayanlar: uzayan per komşusunu yerinden itemez, kendisi taşınır.
  for (final grownPass in [false, true]) {
    for (final m in melds) {
      final p = previous[m.key];
      if (p == null || p.col < 0 || p.row < 0 || out.containsKey(m.key)) continue;
      final len = math.max(1, m.value);
      if ((len > p.len) != grownPass) continue;
      if (p.col + len > cols) continue;
      if (freeHard(p.row, p.col, math.min(len + 1, cols - p.col))) place(m.key, p.row, p.col, len);
    }
  }
  // 2) Yeni (ya da yerinden çıkan) perler: satır satır ilk boş yer.
  for (final m in melds) {
    if (out.containsKey(m.key)) continue;
    final len = math.min(math.max(1, m.value), cols);
    for (var r = 0; r < 500; r++) {
      var done = false;
      for (var c = 0; c + len <= cols; c++) {
        final want = math.min(len + 1 + reserve, cols - c);
        if (freeAll(r, c, want)) {
          place(m.key, r, c, len);
          done = true;
          break;
        }
      }
      if (done) break;
    }
  }
  return out;
}

/// Yerleşimin kullandığı satır sayısı.
int meldGridRowCount(Map<String, MeldCell> placed) =>
    placed.isEmpty ? 0 : placed.values.map((c) => c.row).reduce(math.max) + 1;

/// Düzenli pano kutusu: satır, sütun ve kapladığı sütun sayısı.
class MeldSlot {
  const MeldSlot(this.row, this.col, this.span);
  final int row;
  final int col;
  final int span;

  @override
  bool operator ==(Object other) => other is MeldSlot && other.row == row && other.col == col && other.span == span;

  @override
  int get hashCode => Object.hash(row, col, span);

  @override
  String toString() => 'MeldSlot($row, $col, $span)';
}

/// Düzenli pano (sahip kararı 14.12): alan [cols] eşit sütuna bölünür, her
/// per bir kutunun SOLUNA hizalanır, perler masadaki sırayla soldan sağa,
/// yukarıdan aşağıya dizilir. Kutuya ([cap] taş) sığmayan per aynı satırda
/// gerektiği kadar kutu kaplar. Boşluk bırakmamak için kısa per ilk boş
/// kutuya, uzun per ilk yeterli boş satır parçasına konur. Yeni per sona
/// eklendiğinden eskiler yerinden oynamaz.
List<MeldSlot> packMeldColumns(List<int> lengths, {required int cap, int cols = 2}) {
  final out = <MeldSlot>[];
  if (cols <= 0) return out;
  final c = math.max(1, cap);
  final used = <int, List<bool>>{};
  List<bool> rowOf(int r) => used.putIfAbsent(r, () => List<bool>.filled(cols, false));
  for (final len in lengths) {
    final span = math.min(cols, math.max(1, (math.max(1, len) + c - 1) ~/ c));
    var placed = false;
    for (var r = 0; !placed && r < 1000; r++) {
      final row = rowOf(r);
      for (var col = 0; col + span <= cols; col++) {
        var free = true;
        for (var k = col; k < col + span; k++) {
          if (row[k]) {
            free = false;
            break;
          }
        }
        if (!free) continue;
        for (var k = col; k < col + span; k++) {
          row[k] = true;
        }
        out.add(MeldSlot(r, col, span));
        placed = true;
        break;
      }
    }
  }
  return out;
}

/// Kutu düzeninin satır sayısı.
int meldSlotRows(List<MeldSlot> slots) => slots.isEmpty ? 0 : slots.map((s) => s.row).reduce(math.max) + 1;

/// Bir pano düzeni: kaç sütun, taş genişliği ve her perin kutusu.
class MeldFit {
  const MeldFit({required this.cols, required this.tw, required this.slots, required this.cellW, required this.rowH, required this.fits});
  final int cols;
  final double tw;
  final List<MeldSlot> slots;
  final double cellW;
  final double rowH;
  final bool fits;
}

/// Panoya en okunaklı düzeni seçer (sahip isteği 14.12: "perler çoğalınca
/// taşlar küçülüyor ama alanın yarısı boş kalıyor, son sıra taşıyor").
///
/// İstenen sütun sayısı ([cols]) taşlar rahat boyda ([comfort] × [startTw])
/// kalarak sığıyorsa o kullanılır (az perde düzen değişmez). Değilse
/// [cols]..[maxCols] arasındaki her sütun sayısı için sığan en büyük taş boyu
/// bulunur ve en büyük taşı veren düzen seçilir (eşitlikte az sütun): boş kalan
/// genişlik kullanılır, taşlar gereksiz küçülmez. Hiçbiri sığmazsa en çok
/// sütunlu en küçük düzen döner ([fits]=false).
MeldFit fitMeldColumns(
  List<int> lengths, {
  required double width,
  required double height,
  required int cols,
  required int maxCols,
  required double startTw,
  required double minTw,
  double gapX = 8,
  double gapY = 4,
  double chipPad = 7,
  double tileStep = 1.5,
  double rowExtra = 7,
  double aspect = 1.42,
  double comfort = .72,
}) {
  MeldFit tryCols(int c) {
    var tw = startTw;
    while (true) {
      final cellW = (width - gapX * (c - 1)) / c;
      final cap = math.max(1, ((cellW - chipPad) / (tw + tileStep)).floor());
      final rowH = tw * aspect + rowExtra + gapY;
      final slots = packMeldColumns(lengths, cap: cap, cols: c);
      // En uzun per tüm sütunlara yayılsa bile tek satıra sığmalı (yoksa per
      // kutusunda alt satıra kırılır, ör. dar çift alanında 3 / 3).
      final ok = lengths.every((l) => l <= cap * c) && meldSlotRows(slots) * rowH - gapY <= height + 1;
      if (ok || tw <= minTw) return MeldFit(cols: c, tw: tw, slots: slots, cellW: cellW, rowH: rowH, fits: ok);
      tw = math.max(minTw, tw - .5);
    }
  }

  final first = math.max(1, cols);
  final last = math.max(first, maxCols);
  final base = tryCols(first);
  if (base.fits && base.tw >= startTw * comfort) return base;
  MeldFit? best = base.fits ? base : null;
  MeldFit widest = base;
  for (var c = first + 1; c <= last; c++) {
    final f = tryCols(c);
    widest = f;
    if (f.fits && (best == null || f.tw > best.tw)) best = f;
  }
  return best ?? widest;
}

/// 101 Plus düzeni (sahip isteği 14.12, referans görsel): perler panonun
/// ızgarasına soldan sağa art arda dizilir; her taş bir hücreye oturur, iki
/// per arasında bir boş hücre kalır, satır dolunca alt satıra geçilir.
/// Dönen [MeldSlot]'ta [MeldSlot.span] perin kapladığı hücre sayısıdır.
List<MeldSlot> flowMelds(List<int> lengths, int cols) {
  final out = <MeldSlot>[];
  final c = math.max(1, cols);
  var row = 0, col = 0;
  for (final len in lengths) {
    final l = math.min(math.max(1, len), c);
    if (col > 0 && col + l > c) {
      row++;
      col = 0;
    }
    out.add(MeldSlot(row, col, l));
    col += l + 1;
    if (col >= c) {
      row++;
      col = 0;
    }
  }
  return out;
}

/// Izgara düzeninin ölçüsü: taş genişliği, hücre adımları ve yerleşim.
class MeldFlow {
  const MeldFlow({required this.tw, required this.cols, required this.pitchX, required this.pitchY, required this.slots, required this.fits});
  final double tw;
  final int cols;
  final double pitchX;
  final double pitchY;
  final List<MeldSlot> slots;
  final bool fits;
}

/// Bütün perlerin panoya sığdığı EN BÜYÜK taş boyunu bulur. Hücre genişliği
/// taş + [step], satır adımı taş yüksekliği + [rowGap]. [originX]/[originY]
/// ilk hücrenin panodaki yeri (per kutusunun kenar payı için).
MeldFlow fitMeldFlow(
  List<int> lengths, {
  required double width,
  required double height,
  required double startTw,
  required double minTw,
  double step = 1.0,
  double aspect = 1.42,
  double rowGap = 6,
  double originX = 4,
  double originY = 2,
  List<String>? ids,
  MeldFlowMemo? memo,
}) {
  var tw = startTw;
  while (true) {
    final pitchX = tw + step;
    final pitchY = tw * aspect + rowGap;
    final cols = math.max(1, ((width - originX - 3) / pitchX).floor());
    // Kimlik verildiyse kararlı yerleşim: aynı sütun sayısında önceki yerler korunur.
    final slots = ids == null
        ? flowMelds(lengths, cols)
        : flowMeldsStable(ids, lengths, cols, memo != null && memo.cols == cols ? memo.slots : const {});
    final rows = meldSlotRows(slots);
    final fits = lengths.every((l) => l <= cols) && originY + rows * pitchY - (rowGap - 5) <= height + 1;
    if (fits || tw <= minTw) return MeldFlow(tw: tw, cols: cols, pitchX: pitchX, pitchY: pitchY, slots: slots, fits: fits);
    tw = math.max(minTw, tw - .25);
  }
}

/// Seri ve çift alanının genişlik paylaşımı (sahip isteği 14.12: "gerçekten
/// sığsın, görünsün de"). İki alanın toplam genişliği [total] sabittir; seri
/// payı [minShare]..[maxShare] arasında denenir ve İKİ ALANDAKİ taşlardan
/// küçük olanı en büyük yapan pay seçilir (eşitlikte varsayılan [preferShare]
/// paya en yakın olan). Böylece çok çift açılınca çift alanı genişler, seri
/// alanı boşuna geniş kalmaz; tersi de geçerli. [pad] alanın iç kenar payı.
({double seriW, double pairW, double seriTw, double pairTw}) splitMeldZones(
  List<int> seri,
  List<int> pairs, {
  required double total,
  required double height,
  required double startTw,
  double minTw = 4,
  double pad = 16,
  double preferShare = 386 / 550,
  double minShare = .20,
  double maxShare = .92,
}) {
  double twOf(List<int> l, double w) => l.isEmpty ? startTw : fitMeldFlow(l, width: w - pad, height: height, startTw: startTw, minTw: minTw).tw;
  ({double seriW, double pairW, double seriTw, double pairTw})? best;
  double bestScore = -1, bestDist = 9;
  for (var i = (minShare * 100).round(); i <= (maxShare * 100).round(); i++) {
    final share = i / 100;
    final a = total * share, b = total - a;
    final ts = twOf(seri, a), tp = twOf(pairs, b);
    final score = math.min(ts, tp);
    final dist = (share - preferShare).abs();
    if (score > bestScore + 1e-9 || ((score - bestScore).abs() <= 1e-9 && dist < bestDist)) {
      bestScore = score;
      bestDist = dist;
      best = (seriW: a, pairW: b, seriTw: ts, pairTw: tp);
    }
  }
  return best!;
}


/// Bir panonun son yerleşimi (kararlı yerleşim için hatırlanır).
class MeldFlowMemo {
  MeldFlowMemo(this.cols, this.slots);
  final int cols;
  final Map<String, MeldSlot> slots;

  /// [fit] sonucundan hatırlanacak yerleşim.
  static MeldFlowMemo of(MeldFlow fit, List<String> ids) => MeldFlowMemo(fit.cols, {for (var i = 0; i < ids.length && i < fit.slots.length; i++) ids[i]: fit.slots[i]});
}

/// Kararlı ızgara yerleşimi (denetim 14.12: "taş işlenince perler yer
/// değiştiriyor"). Izgara kuralı aynı: her taş bir hücre, iki per arasında en
/// az bir boş hücre. Farkı: masada zaten duran perler yerinde kalır.
///  1. Önceki yerleşimdeki her satır soldan sağa yeniden kurulur; her per
///     eski sütununda durur. Soldaki per taş işlenip uzadıysa sağdakiler
///     yalnızca gerektiği kadar (genelde bir hücre) sağa kayar.
///  2. Satırına artık sığmayan per ve yeni açılan perler, yukarıdan aşağıya,
///     soldan sağa ilk boş yere konur (boşluklar dolar, pano sıkı kalır).
/// [prev] boşsa (ilk çizim ya da sütun sayısı değişti) yalnız 2. adım çalışır.
List<MeldSlot> flowMeldsStable(List<String> ids, List<int> lengths, int cols, Map<String, MeldSlot> prev) {
  final c = math.max(1, cols);
  final n = math.min(ids.length, lengths.length);
  final occ = <int, List<bool>>{};
  List<bool> rowOf(int r) => occ.putIfAbsent(r, () => List<bool>.filled(c, false));
  bool free(int r, int col, int l) {
    if (r < 0 || col < 0 || col + l > c) return false;
    final row = rowOf(r);
    for (var k = col; k < col + l; k++) {
      if (row[k]) return false;
    }
    if (col > 0 && row[col - 1]) return false;
    if (col + l < c && row[col + l]) return false;
    return true;
  }

  void mark(int r, int col, int l) {
    final row = rowOf(r);
    for (var k = col; k < col + l; k++) {
      row[k] = true;
    }
  }

  final out = List<MeldSlot?>.filled(n, null);
  int lenOf(int i) => math.min(math.max(1, lengths[i]), c);
  // 1) Eski satırlar: her per eski sütununda; gerekirse sağa kayar.
  final byRow = <int, List<int>>{};
  for (var i = 0; i < n; i++) {
    final p = prev[ids[i]];
    if (p != null) byRow.putIfAbsent(p.row, () => []).add(i);
  }
  for (final r in byRow.keys.toList()..sort()) {
    final row = byRow[r]!..sort((a, b) => prev[ids[a]]!.col.compareTo(prev[ids[b]]!.col));
    var cursor = 0;
    for (final i in row) {
      final l = lenOf(i);
      final col = math.max(prev[ids[i]]!.col, cursor);
      if (col + l > c) continue; // satırına sığmadı → 2. adım
      mark(r, col, l);
      out[i] = MeldSlot(r, col, l);
      cursor = col + l + 1;
    }
  }
  // 2) Kalanlar ilk boş yere.
  for (var i = 0; i < n; i++) {
    if (out[i] != null) continue;
    final l = lenOf(i);
    for (var r = 0; out[i] == null && r < 1000; r++) {
      for (var col = 0; col + l <= c; col++) {
        if (free(r, col, l)) {
          mark(r, col, l);
          out[i] = MeldSlot(r, col, l);
          break;
        }
      }
    }
  }
  return [for (final x in out) x!];
}

/// Per panosunun delikleri: taş boyunda hafif çukurlar; her taş tam bir
/// deliğe oturur. Oyuncu masası ve izleme ekranı aynı çizimi kullanır.
class MeldHolesPainter extends CustomPainter {
  const MeldHolesPainter({required this.originX, required this.originY, required this.pitchX, required this.pitchY, required this.tileW, required this.tileH});
  final double originX, originY, pitchX, pitchY, tileW, tileH;

  @override
  void paint(Canvas canvas, Size size) {
    final hole = Paint()..color = const Color(0x2E000000);
    final rim = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .8
      ..color = const Color(0x1AFFFFFF);
    final r = Radius.circular(math.max(1.5, tileW * .12));
    for (var y = originY; y + tileH <= size.height + .5; y += pitchY) {
      for (var x = originX; x + tileW <= size.width + .5; x += pitchX) {
        final rr = RRect.fromRectAndRadius(Rect.fromLTWH(x, y, tileW, tileH), r);
        canvas.drawRRect(rr, hole);
        canvas.drawRRect(rr, rim);
      }
    }
  }

  @override
  bool shouldRepaint(covariant MeldHolesPainter old) => old.pitchX != pitchX || old.pitchY != pitchY || old.originX != originX || old.originY != originY || old.tileW != tileW || old.tileH != tileH;
}
