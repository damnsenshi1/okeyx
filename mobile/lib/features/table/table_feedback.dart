// These decisions only consume public settlement data or the viewer's own preview.
bool paidWinner({
  required bool refunded,
  required int delta,
  required bool declared,
  required bool fallbackFirst,
}) => !refunded && (delta > 0 || declared || fallbackFirst);

(String, String)? openingFeedback({
  required int score,
  required int pairs,
  required int oldScore,
  required int oldPairs,
  required int minScore,
  required int minPairs,
  required bool opened,
}) {
  if (opened) return null;
  final series = oldScore < minScore && score >= minScore;
  final doubles = oldPairs < minPairs && pairs >= minPairs;
  if (series && doubles)
    return ('SERİ VEYA ÇİFT AÇABİLİRSİN!', '$score puan • $pairs çift');
  if (series) return ('AÇABİLİRSİN!', '$oldScore → $score');
  if (doubles) return ('ÇİFT AÇABİLİRSİN!', '$oldPairs → $pairs çift');
  return null;
}

class SettingsRevision {
  int? _last;
  String? _room;
  bool observe(String room, int revision) {
    final before = _room == room ? _last : null;
    if (before != null && revision <= before) return false;
    _room = room;
    _last = revision;
    return before != null;
  }
}

// Includes flight, impact, sound tail and sticky badge. Never shorten audio
// when the player has requested reduced motion.
Duration giftInterval(String id, String style) => Duration(
  milliseconds: id == 'halay'
      ? 4100
      : const {'trophy', 'diamond_ring', 'party_popper'}.contains(id)
      ? 3500
      : 2950,
);

int? giftRecipient(
  Map<String, dynamic> event,
  Iterable<Map<String, dynamic>> players,
) {
  final seat = event['to_seat'] as int?;
  final id = event['to_player_id'];
  if (seat == null || seat == -1 || id == null || id == '') return seat;
  for (final p in players) {
    if (p['player_id'] == id) return p['seat'] as int?;
  }
  return null;
}

enum WaitingAction { ready, start }

WaitingAction? waitingAction({
  required bool host,
  required bool enabled,
  required bool waiting,
  required bool quick,
  required bool funded,
  required bool ready,
  required int occupied,
  required int pending,
  required bool supported,
}) {
  if (!enabled || !waiting || quick || !funded || !supported) return null;
  if (host) return occupied == 4 && pending == 0 ? WaitingAction.start : null;
  return ready ? null : WaitingAction.ready;
}
