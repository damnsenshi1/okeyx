import 'package:flutter/services.dart';

/// Google Play Games girişi (madde 1). Yalnız Android'de ve proje kimliği
/// tanımlıysa (OKEYX_PGS_APP_ID) çalışır; aksi halde [available] false döner.
class PlayGames {
  static const _ch = MethodChannel('okeyx/play_games');

  /// Sunucu tarafı erişim için Google Cloud "Web uygulaması" OAuth istemci kimliği.
  static const serverClientId = String.fromEnvironment('OKEYX_PGS_SERVER_CLIENT_ID');

  static Future<bool> available() async {
    try {
      return await _ch.invokeMethod<bool>('available') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// [silent]: oyuncuya pencere açmadan yalnız mevcut oturumu dener.
  static Future<Map<String, dynamic>> signIn({bool silent = false}) async {
    try {
      final out = await _ch.invokeMethod<Map<Object?, Object?>>('signIn', {
        'silent': silent,
        if (serverClientId.isNotEmpty) 'serverClientId': serverClientId,
      });
      return {for (final e in (out ?? const {}).entries) '${e.key}': e.value};
    } catch (e) {
      return {'signed_in': false, 'error': '$e'};
    }
  }
}
