/// 101 Okey açılış göstergesi (X/101) için ıstaka puanı.
///
/// Gösterge yalnız ıstakada O AN geçerli duran perleri sayar: her çağrıda
/// sıfırdan hesaplanır, önceki değer tutulmaz. Bozulmuş ya da geçersiz
/// gruplar 0 sayılır. Puanlama sunucudaki `Rules.validate_meld` ile aynıdır:
///   • aynı sayı / farklı renk (3-4 taş): sayı × taş adedi
///   • aynı renk ardışık seri (1..13, 13'ten sonra 1 gelmez): temsil edilen
///     sayıların toplamı; okey boşluğu doldurur ve iki uca da konabiliyorsa en
///     yüksek değeri alır.
/// Taşlar sunucudan normalize gelir (sahte okey temsil ettiği renk/sayıdadır),
/// gerçek okey `joker: true` taşır.
library;

int _n(dynamic v) => v is int ? v : v is num ? v.toInt() : int.tryParse('$v') ?? 0;

/// Tek bir perin puanı; geçersizse null.
int? scoreMeld(List<Map<String, dynamic>> tiles) {
  if (tiles.length < 3) return null;
  final naturals = tiles.where((t) => t['joker'] != true).toList();
  if (naturals.isEmpty) return null;
  final jokers = tiles.length - naturals.length;

  // Aynı sayı / farklı renk per.
  final numbers = naturals.map((t) => _n(t['n'])).toSet();
  final colors = naturals.map((t) => '${t['c']}').toList();
  if ((tiles.length == 3 || tiles.length == 4) && numbers.length == 1 && colors.toSet().length == colors.length) {
    return numbers.first * tiles.length;
  }

  // Aynı renk, 1..13 içinde sarmalanmayan seri. Okey eksikleri tamamlar.
  if (colors.toSet().length != 1) return null;
  final nums = naturals.map((t) => _n(t['n'])).toList()..sort();
  if (nums.toSet().length != nums.length) return null;
  final length = tiles.length;
  var best = -1;
  for (var start = 1; start <= 14 - length; start++) {
    final seq = List<int>.generate(length, (i) => start + i);
    if (!nums.every(seq.contains)) continue;
    final missing = seq.where((n) => !nums.contains(n)).length;
    if (missing != jokers) continue;
    final score = seq.fold<int>(0, (a, b) => a + b);
    if (score > best) best = score;
  }
  return best >= 0 ? best : null;
}

/// Yan yana duran taş dizisini ardışık perlere bölmenin en yüksek puanı.
/// Hiçbir parçaya giremeyen taşlar 0 sayılır.
int bestOrderedMeldScore(List<String> ids, Map<String, Map<String, dynamic>> byId) {
  final memo = <int, int>{};
  int solve(int index) {
    if (index >= ids.length) return 0;
    final cached = memo[index];
    if (cached != null) return cached;
    var best = solve(index + 1);
    for (var end = index + 2; end < ids.length; end++) {
      final candidate = ids.sublist(index, end + 1);
      final tiles = candidate.map((value) => byId[value]).whereType<Map<String, dynamic>>().toList();
      if (tiles.length != candidate.length) continue;
      final score = scoreMeld(tiles);
      if (score == null) continue;
      final combined = score + solve(end + 1);
      if (combined > best) best = combined;
    }
    memo[index] = best;
    return best;
  }

  return solve(0);
}

/// Istakadaki görsel gruplar: boş yuva ya da oyuncunun koyduğu grup sınırı ayırır.
List<List<String>> rackVisualGroups(List<String?> slots, {required int rows, required int cols, Set<String> groupStarts = const {}, int minimum = 1}) {
  final groups = <List<String>>[];
  for (var row = 0; row < rows; row++) {
    final start = row * cols;
    var current = <String>[];
    void flush() {
      if (current.length >= minimum) groups.add(List<String>.from(current));
      current = <String>[];
    }

    for (var col = 0; col < cols; col++) {
      final i = start + col;
      final id = i < slots.length ? slots[i] : null;
      if (id == null) {
        flush();
        continue;
      }
      if (current.isNotEmpty && groupStarts.contains(id)) flush();
      current.add(id);
    }
    flush();
  }
  return groups;
}

/// Istakada şu an dizili geçerli perlerin toplam puanı (X/101 göstergesi).
/// [hand]: sunucudaki güncel el; elde olmayan (atılmış, işlenmiş) taşlar sayılmaz.
/// [hintGroups]: yardımlı masada sunucunun önerdiği gruplar; yalnız ıstakada aynı
/// sırada BİTİŞİK duruyorlarsa (yani oyuncu gerçekten öyle dizdiyse) sayılır.
int rackSeriesScore({
  required List<String?> slots,
  required int rows,
  required int cols,
  required List<Map<String, dynamic>> hand,
  Set<String> groupStarts = const {},
  List<List<String>> hintGroups = const [],
}) {
  final byId = <String, Map<String, dynamic>>{for (final t in hand) '${t['id']}': t};
  var visual = 0;
  for (final ids in rackVisualGroups(slots, rows: rows, cols: cols, groupStarts: groupStarts, minimum: 3)) {
    visual += bestOrderedMeldScore(ids, byId);
  }
  if (hintGroups.isEmpty) return visual;

  var hinted = 0;
  final used = <String>{};
  for (final ids in hintGroups) {
    if (ids.length < 3) continue;
    if (ids.any((id) => !byId.containsKey(id) || used.contains(id))) continue;
    final pos = ids.map(slots.indexOf).toList();
    if (pos.any((p) => p < 0)) continue;
    final sorted = [...pos]..sort();
    if ((sorted.first ~/ cols) != (sorted.last ~/ cols)) continue;
    var contiguous = true;
    for (var i = 1; i < sorted.length; i++) {
      if (sorted[i] != sorted[i - 1] + 1) {
        contiguous = false;
        break;
      }
    }
    if (!contiguous) continue;
    final ordered = [for (final p in sorted) slots[p]!];
    final score = scoreMeld(ordered.map((id) => byId[id]!).toList());
    if (score == null) continue;
    hinted += score;
    used.addAll(ids);
  }
  return hinted > visual ? hinted : visual;
}

/// [bestOrderedMeldScore] ile aynı bölme, ama perlerin kendisini döndürür.
/// SERİ AÇ'ta sunucuya yalnız bunlar gönderilir: gösterge ne sayıyorsa açılış da
/// onu kullanır, dağınık taşlar elde kalır.
List<List<String>> bestOrderedMelds(List<String> ids, Map<String, Map<String, dynamic>> byId) {
  final memo = <int, (int, List<List<String>>)>{};
  (int, List<List<String>>) solve(int index) {
    if (index >= ids.length) return (0, const []);
    final cached = memo[index];
    if (cached != null) return cached;
    var best = solve(index + 1);
    for (var end = index + 2; end < ids.length; end++) {
      final candidate = ids.sublist(index, end + 1);
      final tiles = candidate.map((value) => byId[value]).whereType<Map<String, dynamic>>().toList();
      if (tiles.length != candidate.length) continue;
      final score = scoreMeld(tiles);
      if (score == null) continue;
      final rest = solve(end + 1);
      if (score + rest.$1 > best.$1) best = (score + rest.$1, [candidate, ...rest.$2]);
    }
    memo[index] = best;
    return best;
  }

  return solve(0).$2;
}
