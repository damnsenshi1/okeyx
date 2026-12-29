/// Oyuncu adı denetiminin oyuncuya gösterilen metni (sunucu kodu → Türkçe).
String playerNameProblem(String code) => switch (code) {
      'name_taken' => 'Bu ad alınmış.',
      'name_reserved' => 'Bu ad kullanılamıyor.',
      'name_not_allowed' => 'Bu ad uygun değil.',
      'name_too_short' => 'En az 2 harf ya da rakam yaz.',
      _ => 'Ad kaydedilemedi. Biraz sonra tekrar dene.',
    };

List<String> playerNameSuggestions(Map<String, dynamic> reply) =>
    [for (final s in (reply['suggestions'] as List? ?? const [])) '$s'].take(3).toList();
