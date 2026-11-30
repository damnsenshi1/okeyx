import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import 'api_endpoint.dart';
import 'config.dart';

/// Çökme/hata raporlayıcı: Firebase Crashlytics gerektirmeden hataları kendi
/// sunucumuza (/api/telemetry/crash) gönderir. Aynı hata tekrar tekrar
/// gönderilmez; ağ hatası oyunu asla etkilemez.
abstract final class CrashReporter {
  static String? playerId;
  static final Set<String> _sent = <String>{};
  static int _count = 0;

  static void report(Object error, StackTrace? stack, {bool fatal = false, String context = ''}) {
    final text = '$error';
    final key = '${text.length > 160 ? text.substring(0, 160) : text}|$context';
    if (_sent.contains(key) || _count >= 20) return;
    _sent.add(key);
    _count++;
    unawaited(_send(text, '${stack ?? ''}', fatal, context));
  }

  static const _native = MethodChannel('com.senshilabs.okeyx_mobile/share');
  static const _reasons = {2: 'SIGNALED', 3: 'LOW_MEMORY', 4: 'CRASH', 5: 'CRASH_NATIVE', 6: 'ANR', 7: 'INITIALIZATION_FAILURE'};

  /// Önceki oturum Dart'ın göremediği bir nedenle kapandıysa (yerel çökme,
  /// donma, bellek yetmezliği) Android'in kaydını bir kez gönderir.
  static Future<void> reportPreviousExit() async {
    if (!Platform.isAndroid) return;
    try {
      final raw = await _native.invokeMethod<List<dynamic>>('lastExits');
      for (final item in raw ?? const []) {
        final m = Map<String, dynamic>.from(item as Map);
        final reason = _reasons[m['reason']] ?? 'REASON_${m['reason']}';
        final when = DateTime.fromMillisecondsSinceEpoch((m['timestamp'] as num?)?.toInt() ?? 0).toIso8601String();
        final info = 'zaman=$when durum=${m['status']} onem=${m['importance']} pss=${m['pss_kb']}KB rss=${m['rss_kb']}KB cihaz=${m['device']}\n${m['description'] ?? ''}\n${m['trace'] ?? ''}';
        await _send('Önceki kapanış: $reason', info, true, 'android_exit:$reason');
      }
    } catch (_) {
      // Eski Android ya da kanal yoksa sessizce geç.
    }
  }

  static Future<void> _send(String error, String stack, bool fatal, String context) async {
    HttpClient? http;
    try {
      http = HttpClient()..connectionTimeout = const Duration(seconds: 4);
      final base = Uri.parse(ApiEndpoint.baseUrl);
      final req = await http.postUrl(base.replace(path: '/api/telemetry/crash'));
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode({
        'player_id': playerId,
        'app_version': '${AppConfig.versionName}+${AppConfig.buildNumber}',
        'platform': Platform.operatingSystem,
        'device': Platform.operatingSystemVersion.length > 78
            ? Platform.operatingSystemVersion.substring(0, 78)
            : Platform.operatingSystemVersion,
        'error': error.length > 590 ? error.substring(0, 590) : error,
        'stack': stack.length > 5900 ? stack.substring(0, 5900) : stack,
        'fatal': fatal,
        'context': context.length > 110 ? context.substring(0, 110) : context,
      }));
      final res = await req.close().timeout(const Duration(seconds: 6));
      await res.drain<void>();
    } catch (_) {
      // Rapor gönderilemezse sessizce geç.
    } finally {
      http?.close(force: true);
    }
  }
}
