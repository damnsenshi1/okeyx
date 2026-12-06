import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'api_endpoint.dart';

/// Oyuncunun sunucuyla canlı hattı: davetler, global/kulüp sohbeti, destek
/// yanıtları ve bildirimler buradan anında gelir. Kopunca kendini artan
/// beklemeyle yeniden bağlar; bağlı değilken uygulama eski yoklamaya döner.
class LiveHub {
  LiveHub._();
  static final LiveHub instance = LiveHub._();

  final StreamController<Map<String, dynamic>> _events = StreamController<Map<String, dynamic>>.broadcast();
  Stream<Map<String, dynamic>> get events => _events.stream;

  WebSocket? _socket;
  Timer? _ping;
  Timer? _retry;
  int _attempt = 0;
  String? _playerId;
  String? _token;
  bool _connecting = false;
  bool _stopped = true;
  int online = 0;

  bool get connected => _socket?.readyState == WebSocket.open;

  /// Aynı kimlikle tekrar çağrılması zararsızdır.
  void start(String playerId, String token) {
    if (playerId.isEmpty || token.isEmpty) return;
    final same = playerId == _playerId && token == _token;
    _playerId = playerId;
    _token = token;
    _stopped = false;
    if (same && (connected || _connecting)) return;
    unawaited(_connect());
  }

  void stop() {
    _stopped = true;
    _retry?.cancel();
    _ping?.cancel();
    unawaited(_socket?.close());
    _socket = null;
  }

  /// Uygulama ön plana dönünce hemen dene (bekleme süresini atla).
  void kick() {
    if (_stopped || connected || _connecting) return;
    _retry?.cancel();
    _attempt = 0;
    unawaited(_connect());
  }

  Future<void> _connect() async {
    if (_stopped || _connecting || _playerId == null || _token == null) return;
    _connecting = true;
    try {
      final base = Uri.parse(ApiEndpoint.baseUrl);
      final uri = base.replace(
        scheme: base.scheme == 'https' ? 'wss' : 'ws',
        path: '/api/live/ws',
        queryParameters: {'player_id': _playerId!},
      );
      final ws = await WebSocket.connect(uri.toString(), headers: {'x-account-token': _token!}).timeout(const Duration(seconds: 8));
      if (_stopped) {
        await ws.close();
        return;
      }
      _socket = ws;
      _attempt = 0;
      _ping?.cancel();
      _ping = Timer.periodic(const Duration(seconds: 20), (_) {
        try {
          _socket?.add('ping');
        } catch (_) {}
      });
      _events.add(const {'type': 'live_connected'});
      ws.listen(
        (raw) {
          if (raw is! String || raw == 'pong') return;
          try {
            final decoded = jsonDecode(raw);
            if (decoded is Map) {
              final ev = Map<String, dynamic>.from(decoded);
              if (ev['type'] == 'hello') online = (ev['online'] as num?)?.toInt() ?? online;
              _events.add(ev);
            }
          } catch (_) {}
        },
        onDone: _lost,
        onError: (_) => _lost(),
        cancelOnError: true,
      );
    } catch (_) {
      _lost();
    } finally {
      _connecting = false;
    }
  }

  void _lost() {
    _ping?.cancel();
    _socket = null;
    _events.add(const {'type': 'live_disconnected'});
    if (_stopped) return;
    _retry?.cancel();
    _attempt = (_attempt + 1).clamp(1, 6).toInt();
    final ms = (1000 * (1 << (_attempt - 1))).clamp(1000, 30000).toInt();
    _retry = Timer(Duration(milliseconds: ms), () => unawaited(_connect()));
  }
}
