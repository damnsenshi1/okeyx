import 'package:flutter/services.dart';

/// Oyun titreşimi. Android'de doğrudan titreşim motorunu kullanır (sistemin
/// "dokunma titreşimi" ayarı kapalı olsa da çalışır); olmazsa Flutter'ın
/// HapticFeedback'ine düşer.
abstract final class Buzz {
  static const _ch = MethodChannel('com.senshilabs.okeyx_mobile/share');

  static Future<void> _go(int ms, int amp, Future<void> Function() fallback) async {
    try {
      final ok = await _ch.invokeMethod<bool>('vibrate', {'ms': ms, 'amp': amp});
      if (ok == true) return;
    } catch (_) {}
    try {
      await fallback();
    } catch (_) {}
  }

  static Future<void> light() => _go(18, 70, HapticFeedback.selectionClick);
  static Future<void> medium() => _go(35, 150, HapticFeedback.mediumImpact);
  static Future<void> heavy() => _go(70, 255, HapticFeedback.heavyImpact);
}
