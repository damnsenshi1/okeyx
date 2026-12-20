/// Kısa altın tutarı çözücü (oyuncudan oyuncuya gönderim, masa içi ve dışı).
///
/// Kabul edilenler (büyük/küçük harf, boşluk önemsiz):
///   1500 · 1.500 · 1,500        → 1.500
///   500k · 500 bin              → 500.000
///   2m · 2,5m · 2.5 mn · 3 milyon → milyon
///   1mr · 1,25 mr · 2b · 1 milyar → milyar
/// Geçersiz/negatif girişte 0 döner.
int parseCoinAmount(String raw) {
  var s = raw.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '');
  if (s.isEmpty) return 0;
  const suffixes = <String, int>{
    'milyar': 1000000000,
    'milyon': 1000000,
    'mr': 1000000000,
    'mn': 1000000,
    'bin': 1000,
    'b': 1000000000,
    'm': 1000000,
    'k': 1000,
  };
  var multiplier = 1;
  var suffix = false;
  for (final e in suffixes.entries) {
    if (s.endsWith(e.key)) {
      multiplier = e.value;
      s = s.substring(0, s.length - e.key.length);
      suffix = true;
      break;
    }
  }
  if (s.isEmpty) return 0;
  if (suffix) {
    // "2,5m" / "2.5m" ondalık; "1.500k" gibi binlik ayırıcı da olabilir.
    final seps = RegExp(r'[.,]').allMatches(s).length;
    if (seps == 1) {
      final sep = s.contains(',') ? ',' : '.';
      final tail = s.split(sep).last;
      s = tail.length == 3 && multiplier == 1000 ? s.replaceAll(sep, '') : s.replaceAll(',', '.');
    } else {
      s = s.replaceAll('.', '').replaceAll(',', '');
    }
  } else {
    s = s.replaceAll('.', '').replaceAll(',', '');
  }
  if (!RegExp(r'^\d+(\.\d+)?$').hasMatch(s)) return 0;
  final value = double.tryParse(s);
  if (value == null || !value.isFinite || value <= 0) return 0;
  final out = (value * multiplier).round();
  return out > 9000000000000 ? 9000000000000 : out;
}
