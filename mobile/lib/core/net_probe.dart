import 'dart:async';
import 'dart:io';

import 'api_endpoint.dart';

/// Bağlantı koptuğunda sorunun nerede olduğunu ayırır:
/// - [NetCause.internet]: genel internete de çıkılamıyor → oyuncunun ağı.
/// - [NetCause.server]: internet var ama oyun sunucusu yanıt vermiyor.
/// - [NetCause.ok]: ikisi de yanıt veriyor (anlık kopma, yeniden bağlanılıyor).
enum NetCause { ok, internet, server, unknown }

class NetProbe {
  static Future<bool> _reach(Uri uri, {Duration timeout = const Duration(seconds: 4)}) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final req = await client.getUrl(uri).timeout(timeout);
      final res = await req.close().timeout(timeout);
      await res.drain<void>().timeout(timeout, onTimeout: () {});
      return res.statusCode > 0 && res.statusCode < 500;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }

  /// Son başarılı sunucu yanıt süresi (ms); ölçülemediyse -1.
  static int lastServerMs = -1;

  static Future<NetCause> diagnose() async {
    final base = Uri.tryParse(ApiEndpoint.baseUrl);
    if (base == null) return NetCause.unknown;
    // Önce sunucu: yanıt verirse hemen dön (internet kontrolünü bekleme).
    final sw = Stopwatch()..start();
    final internetCheck = _reach(Uri.parse('https://clients3.google.com/generate_204'));
    final server = await _reach(base.replace(path: '/healthz', query: null));
    sw.stop();
    if (server) {
      lastServerMs = sw.elapsedMilliseconds;
      unawaited(internetCheck.then((_) {}, onError: (_) {}));
      return NetCause.ok;
    }
    lastServerMs = -1;
    final internet = await internetCheck;
    if (!internet) return NetCause.internet;
    return NetCause.server;
  }

  static String explain(NetCause cause) {
    switch (cause) {
      case NetCause.internet:
        return 'İnternet bağlantın kopmuş ya da çok zayıf. Sunucu çalışıyor; bağlantın gelince otomatik devam eder.';
      case NetCause.server:
        return 'İnternetin çalışıyor, oyun sunucusu yanıt vermiyor. Sorun bizde; birkaç saniye içinde tekrar denenecek.';
      case NetCause.ok:
        return 'Sunucu ve internet yanıt veriyor. Masana yeniden bağlanılıyor…';
      case NetCause.unknown:
        return 'Bağlantı kontrol ediliyor…';
    }
  }
}
