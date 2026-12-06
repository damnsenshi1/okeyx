import 'dart:ui' show FrameTiming;

import 'package:flutter/scheduler.dart';

/// Hafif mod: cihaz kareleri yetiştiremiyorsa (zayıf telefon ya da yazılımsal
/// ekran kartlı emülatör) sürekli oynayan süs animasyonları kendiliğinden kapanır.
abstract final class OkxPerf {
  static bool low = false;
  static bool _watching = false;
  static final List<void Function()> _listeners = [];

  static void onLow(void Function() f) {
    if (low) {
      f();
    } else {
      _listeners.add(f);
    }
  }

  static void removeListener(void Function() f) => _listeners.remove(f);

  /// İlk ~120 karenin ortalama çizim süresine bakar; 24 ms'yi aşarsa hafif moda geçer.
  static void watch() {
    if (_watching || low) return;
    _watching = true;
    final samples = <int>[];
    late TimingsCallback cb;
    cb = (List<FrameTiming> timings) {
      for (final t in timings) {
        samples.add(t.totalSpan.inMicroseconds);
      }
      if (samples.length >= 120) {
        SchedulerBinding.instance.removeTimingsCallback(cb);
        samples.sort();
        final median = samples[samples.length ~/ 2];
        if (median > 24000) {
          low = true;
          for (final f in List.of(_listeners)) {
            f();
          }
          _listeners.clear();
        }
      }
    };
    SchedulerBinding.instance.addTimingsCallback(cb);
  }
}
