import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/api_endpoint.dart';
import '../../core/device_identity.dart';
import '../auth/profile_repository.dart';

class LobbyApiException implements Exception {
  final String code;
  final int? statusCode;
  final int? retryAfterSeconds;
  const LobbyApiException(this.code, {this.statusCode, this.retryAfterSeconds});
  @override
  String toString() => code;
}

class GameSession {
  final String roomId;
  final int seat;
  final String reconnectToken;
  final Map<String, dynamic> state;

  const GameSession({
    required this.roomId,
    required this.seat,
    required this.reconnectToken,
    required this.state,
  });

  factory GameSession.fromJson(Map<String, dynamic> json) => GameSession(
        roomId: '${json['room_id'] ?? ''}',
        seat: (json['seat'] as num?)?.toInt() ?? 0,
        reconnectToken: '${json['reconnect_token'] ?? ''}',
        state: _mapStatic(json['state']),
      );

  static Map<String, dynamic> _mapStatic(dynamic value) =>
      value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};
}

class LobbyApiClient {
  final PlayerProfile profile;
  HttpClient? _http;
  bool _voiceSignalBatchUnsupported = false;

  /// Hesap oturumu uygulama genelinde TEKTİR. Her yeni istemci örneği (masa, profil,
  /// şikâyet…) kendi başına bootstrap yaparsa sunucu oturumu döndürür ve diğer
  /// örneklerin oturumu "başka cihazda açıldı" diye kapanırdı.
  static final Map<String, String> _sharedTokens = {};
  String? get accountToken => _sharedTokens[profile.userId];
  set accountToken(String? value) {
    if (value == null || value.isEmpty) {
      _sharedTokens.remove(profile.userId);
    } else {
      _sharedTokens[profile.userId] = value;
    }
  }

  static Future<Map<String, dynamic>>? _bootstrapping;

  /// Hesap başka bir telefonda açıldı: sunucu bu cihazın girişini kalıcı olarak
  /// geçersiz saydı. AuthGate dinler, oturumu kapatır ve nedenini gösterir.
  static void Function()? onSessionReplaced;

  /// Çıkışta paylaşılan oturumları unut (aynı hesaba tekrar girişte eski jeton kullanılmasın).
  static void clearSessions() => _sharedTokens.clear();

  LobbyApiClient(this.profile) {
    _http = HttpClient()..connectionTimeout = const Duration(seconds: 3);
  }

  bool get _localGameplay {
    final uri = Uri.tryParse(ApiEndpoint.baseUrl);
    if (uri == null) return false;
    final h = uri.host;
    if (h == '127.0.0.1' || h == 'localhost' || h == '10.0.2.2') return true;
    final parts = h.split('.').map(int.tryParse).toList();
    if (parts.length != 4 || parts.any((x) => x == null)) return false;
    final a = parts[0]!, b = parts[1]!;
    return a == 10 || (a == 192 && b == 168) || (a == 172 && b >= 16 && b <= 31);
  }

  Future<Map<String, dynamic>> bootstrap() async {
    final deviceId = await DeviceIdentity.get();
    final Map<String, dynamic> out;
    if (_localGameplay) {
      // Option 2 is a developer gameplay build. Do not make entering a table
      // depend on an internet JWKS fetch; the local backend is already reached
      // through ADB reverse and validates this launcher-only secret.
      out = await _post(
        '/api/account/bootstrap-local',
        {
          'player_id': profile.userId,
          'name': profile.displayName,
          'avatar_url': profile.avatarUrl,
          'device_id': deviceId,
          'is_guest': profile.isGuest,
          'coins': profile.coins,
          'diamonds': profile.diamonds,
        },
        headers: const {'X-Local-Test-Secret': 'okeyx-local-playable-v1113'},
      );
    } else {
      final session = Supabase.instance.client.auth.currentSession;
      if (session == null) throw const LobbyApiException('supabase_session_missing');
      try {
        out = await _post(
          '/api/account/bootstrap-supabase',
          {'name': profile.displayName, 'avatar_url': profile.avatarUrl, 'device_id': deviceId, 'is_guest': profile.isGuest, 'emulator': await DeviceIdentity.isEmulator()},
          headers: {'Authorization': 'Bearer ${session.accessToken}'},
        );
      } on LobbyApiException catch (error) {
        if (error.code.contains('account_session_replaced')) onSessionReplaced?.call();
        rethrow;
      }
    }
    final token = '${out['session_token'] ?? ''}';
    if (token.isEmpty) throw const LobbyApiException('account_session_missing');
    accountToken = token;
    // Oyun kapalıyken bildirim denetimi (Android arka plan işi) bu bilgileri okur.
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('okx_bg_pid', profile.userId);
      await prefs.setString('okx_bg_token', token);
      await prefs.setString('okx_bg_api', ApiEndpoint.baseUrl);
    } catch (_) {}
    // Play Integrity (yumuşak mod): arka planda, oyunu bekletmez, kimseyi engellemez.
    if (Platform.isAndroid && !_integrityDone) Future<void>.delayed(const Duration(seconds: 8), integrityCheck);
    return out;
  }

  static bool _integrityDone = false;
  static const _cloudProject = int.fromEnvironment('OKEYX_CLOUD_PROJECT', defaultValue: 0);

  Future<void> integrityCheck() async {
    if (_integrityDone || !Platform.isAndroid) return;
    _integrityDone = true;
    try {
      final n = await _post('/api/integrity/nonce', {'player_id': profile.userId, 'account_token': accountToken});
      if (n['enabled'] != true) return;
      final nonce = '${n['nonce'] ?? ''}';
      String token = '';
      String error = '';
      try {
        token = await const MethodChannel('com.senshilabs.okeyx_mobile/share')
                .invokeMethod<String>('integrityToken', {'nonce': nonce, 'cloudProject': _cloudProject}) ??
            '';
      } catch (e) {
        error = '$e';
      }
      await _post('/api/integrity/verify', {'player_id': profile.userId, 'account_token': accountToken, 'nonce': nonce, 'token': token, 'error': error.length > 80 ? error.substring(0, 80) : error});
    } catch (_) {}
  }

  Future<Map<String, dynamic>> ensureBootstrap() async {
    if ((accountToken ?? '').isEmpty) {
      final running = _bootstrapping;
      if (running != null) return running;
      final f = bootstrap();
      _bootstrapping = f;
      try {
        return await f;
      } finally {
        _bootstrapping = null;
      }
    }
    try {
      return await account();
    } on LobbyApiException catch (error) {
      // FastAPI's shared test runtime is intentionally restartable. A session
      // token cached by the Flutter process becomes stale after a backend
      // restart even though the Supabase login is still valid. Re-bootstrap
      // transparently instead of breaking Store/Friends/Pass with generic
      // service or FormatException-style errors.
      // Anahtar tutmuyorsa karar sunucunundur: hesap başka cihazda açıldıysa
      // yeniden bağlanma `account_session_replaced` ile reddedilir (iki cihaz
      // birbirini atamaz); sunucu yalnız yenilendiyse oyuncu kesintisiz sürer.
      if (error.code.contains('invalid_account_token')) {
        accountToken = null;
        return ensureBootstrap();
      }
      if (error.code.contains('account_not_found') || error.code == 'account_session_missing') {
        accountToken = null;
        return bootstrap();
      }
      rethrow;
    }
  }

  Map<String, String> get _socialHeaders {
    final headers = Map<String, String>.from(_authHeaders);
    final session = Supabase.instance.client.auth.currentSession;
    if (session != null && session.accessToken.isNotEmpty) {
      headers['Authorization'] = 'Bearer ${session.accessToken}';
    }
    return headers;
  }

  Map<String, String> get _authHeaders {
    final token = accountToken;
    if (token == null || token.isEmpty) {
      throw const LobbyApiException('account_session_missing');
    }
    return {'X-Account-Token': token};
  }

  /// Ad boşta mı? Kayıt ekranı da sorar (oturum gerekmez). Sunucuya
  /// ulaşılamazsa boş döner; son sözü yine sunucu söyler.
  static Future<Map<String, dynamic>> checkPlayerName(String name, {String playerId = ''}) async {
    final http = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      final request = await http.postUrl(Uri.parse(ApiEndpoint.baseUrl).replace(path: '/api/player-name/check'));
      request.headers.contentType = ContentType.json;
      request.write(jsonEncode({'name': name, 'player_id': playerId}));
      final response = await request.close().timeout(const Duration(seconds: 8));
      final data = jsonDecode(await response.transform(utf8.decoder).join());
      return response.statusCode == 200 && data is Map ? Map<String, dynamic>.from(data) : const {};
    } catch (_) {
      return const {};
    } finally {
      http.close(force: true);
    }
  }

  Future<Map<String, dynamic>> claimPlayerName(String name) async {
    await ensureBootstrap();
    return _post('/api/account/${profile.userId}/name', {'name': name}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> account() =>
      _get('/api/account/${profile.userId}', headers: _authHeaders);

  /// Uygulama açıkken ~30 sn'de bir çağrılır; arkadaş listesinde
  /// "Çevrimiçi / Lobide" durumunun gerçek olmasını sağlar.
  Future<void> presencePing() async {
    try {
      await _post('/api/account/${profile.userId}/presence', const <String, dynamic>{}, headers: _authHeaders);
    } catch (_) {}
  }

  Future<List<Map<String, dynamic>>> rooms() async {
    final out = await _get('/api/lobby/rooms', query: {'player_id': profile.userId});
    return _list(out['rooms']).map(_map).toList();
  }

  Future<List<Map<String, dynamic>>> liveTables() async {
    final out = await _get('/api/lobby/live-tables');
    return _list(out['tables']).map(_map).toList();
  }

  Future<Map<String, dynamic>> spectate(
    String roomId, {
    required String action,
    String value = '',
    int? toSeat,
  }) async {
    await ensureBootstrap();
    return _post('/api/game/$roomId/spectate', {
      'player_id': profile.userId,
      'account_token': accountToken,
      'action': action,
      'value': value,
      'to_seat': toSeat,
    });
  }

  /// Son yeniden bağlanma denemesinin sonucu. 'game_finished' ise oyuncu
  /// yokken maçı bitmiştir; ana ekran bunu kısa bir kartla söyler.
  String lastReconnectCode = '';

  Future<GameSession?> reconnect() async {
    await ensureBootstrap();
    final out = await _post('/api/game/reconnect', {
      'player_id': profile.userId,
      'account_token': accountToken,
    });
    lastReconnectCode = '${out['code'] ?? (out['ok'] == true ? 'ok' : '')}';
    if (out['ok'] != true) return null;
    return GameSession.fromJson(out);
  }

  Future<GameSession> quick({
    required bool turbo,
    required String variant,
    required String teamMode,
    required int entryFee,
    required int rounds,
    required bool assisted,
  }) async {
    await ensureBootstrap();
    final out = await _post('/api/lobby/quick', {
      'name': profile.displayName,
      'player_id': profile.userId,
      'account_token': accountToken,
      'turbo': turbo,
      'variant': variant,
      'team_mode': teamMode,
      'entry_fee': entryFee,
      'rounds': rounds,
      'assisted': assisted,
    });
    return GameSession.fromJson(out);
  }

  /// Boğaz Kupası ekranı: bilet, tur, haftanın şampiyonları.
  Future<Map<String, dynamic>> cup() async {
    await ensureBootstrap();
    return _get('/api/cup/${profile.userId}', headers: _authHeaders);
  }

  Future<Map<String, dynamic>> cupDaily() async {
    await ensureBootstrap();
    return _post('/api/cup/daily', {'player_id': profile.userId}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> cupBuyTickets(String packId) async {
    await ensureBootstrap();
    return _post('/api/cup/buy', {'player_id': profile.userId, 'pack_id': packId}, headers: _authHeaders);
  }

  /// Oyuncunun sıradaki kupa maçı. Yeni kupada bir bilet harcanır.
  Future<GameSession> cupPlay() async {
    await ensureBootstrap();
    return GameSession.fromJson(await _post('/api/lobby/cup', {'name': profile.displayName, 'player_id': profile.userId, 'account_token': accountToken}));
  }

  /// Botlarla antrenman: bahissiz, anında başlar, XP/lig/turnuva puanı vermez.
  Future<GameSession> practice({String variant = 'non_fold', bool assisted = true}) async {
    await ensureBootstrap();
    final out = await _post('/api/lobby/practice', {
      'name': profile.displayName,
      'player_id': profile.userId,
      'account_token': accountToken,
      'variant': variant,
      'assisted': assisted,
    });
    return GameSession.fromJson(out);
  }

  Future<GameSession> createRoom({
    required String name,
    required bool turbo,
    required String variant,
    required String teamMode,
    required int entryFee,
    required int rounds,
    required bool assisted,
    required int turnSeconds,
    String? password,
  }) async {
    await ensureBootstrap();
    final out = await _post('/api/lobby/rooms', {
      'name': name.trim().isEmpty ? 'OkeyX Masası' : name.trim(),
      'variant': variant,
      'entry_fee': entryFee,
      'assisted': assisted,
      'turbo': turbo,
      'team_mode': teamMode,
      'rounds': rounds,
      'owner_name': profile.displayName,
      'player_id': profile.userId,
      'account_token': accountToken,
      'turn_seconds': turnSeconds,
      'password': (password ?? '').trim().isEmpty ? null : password!.trim(),
    });
    return GameSession.fromJson(out);
  }

  Future<GameSession> joinRoom(String roomId, {String? password}) async {
    await ensureBootstrap();
    final out = await _post('/api/game/$roomId/join', {
      'name': profile.displayName,
      'player_id': profile.userId,
      'account_token': accountToken,
      'password': (password ?? '').trim().isEmpty ? null : password!.trim(),
    });
    return GameSession.fromJson(out);
  }

  /// Canlı vitrin: şu an geçerli masalar, etkinlikler ve hareketler.
  Future<Map<String, dynamic>> liveNow() => _get('/api/live/now', query: {'player_id': profile.userId});

  Future<List<Map<String, dynamic>>> liveActivity() async {
    final out = await _get('/api/live/activity', query: {'limit': '18'});
    return _list(out['activity']).map(_map).toList();
  }

  Future<Map<String, dynamic>> daily() async {
    await ensureBootstrap();
    return _post('/api/account/${profile.userId}/daily', const {}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> missions() async {
    await ensureBootstrap();
    return _get('/api/account/${profile.userId}/missions', headers: _authHeaders);
  }

  Future<Map<String, dynamic>> claimMission(String id) async {
    await ensureBootstrap();
    return _post('/api/account/${profile.userId}/missions/$id/claim', const {}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> claimAchievement(String id) async {
    await ensureBootstrap();
    return _post('/api/account/${profile.userId}/achievements/$id/claim', const {}, headers: _authHeaders);
  }

  static List<Map<String, dynamic>>? _giftCatalogCache;

  /// Profil hediyeleri kataloğu (lobi/bekleme alanında profilden hediye için).
  Future<List<Map<String, dynamic>>> giftCatalog() async {
    if (_giftCatalogCache != null) return _giftCatalogCache!;
    final out = await _get('/api/social/gifts/catalog');
    final raw = out['gifts'];
    final rows = <Map<String, dynamic>>[];
    if (raw is Map) {
      for (final e in raw.entries) {
        final v = e.value;
        if (v is Map) rows.add({'id': '${e.key}', ...v.map((k, vv) => MapEntry('$k', vv))});
      }
    }
    return _giftCatalogCache = rows;
  }

  /// Masada olmadan bir oyuncunun profiline hediye gönder (madde 8).
  Future<Map<String, dynamic>> sendProfileGift(String toId, String giftType) async {
    await ensureBootstrap();
    final rid = '${DateTime.now().microsecondsSinceEpoch}-$toId-$giftType';
    return _post('/api/social/gift', {'from_id': profile.userId, 'to_id': toId, 'gift_type': giftType, 'request_id': rid.length > 80 ? rid.substring(0, 80) : rid}, headers: _authHeaders);
  }

  /// Google Play Games hesabını bağla (kod sunucuda Google'da doğrulanır).
  Future<Map<String, dynamic>> linkPlayGames(String serverAuthCode) async {
    await ensureBootstrap();
    return _post('/api/account/${profile.userId}/play-games/link', {'code': serverAuthCode}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> rewardConfig() async {
    await ensureBootstrap();
    return _get('/api/account/${profile.userId}/reward-config', headers: _authHeaders);
  }

  Future<Map<String, dynamic>> notifications() async {
    await ensureBootstrap();
    return _get('/api/account/${profile.userId}/notifications', headers: _authHeaders);
  }

  Future<Map<String, dynamic>> markNotificationsRead() async {
    await ensureBootstrap();
    return _post('/api/account/${profile.userId}/notifications/read', const {}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> markNotificationRead(String id) async {
    await ensureBootstrap();
    return _post('/api/account/${profile.userId}/notifications/${Uri.encodeComponent(id)}/read', const {}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> deleteNotification(String id) async {
    await ensureBootstrap();
    return _delete('/api/account/${profile.userId}/notifications/${Uri.encodeComponent(id)}', headers: _authHeaders);
  }

  Future<Map<String, dynamic>> clearNotifications() async {
    await ensureBootstrap();
    return _post('/api/account/${profile.userId}/notifications/clear', const {}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> social() async {
    // Supabase is the canonical friendship store. Read it first so the social
    // page does not silently look empty when the gameplay API is restarting.
    Map<String, dynamic> backend = const {};
    try {
      await ensureBootstrap();
      backend = await _get('/api/social/${profile.userId}', headers: _socialHeaders);
    } catch (_) {}

    try {
      final rows = await Supabase.instance.client.rpc('okeyx_social_connections');
      final backendPeople = <String, Map<String, dynamic>>{};
      for (final bucket in ['friends', 'requests']) {
        for (final raw in _list(backend[bucket])) {
          final row = _map(raw);
          final id = '${row['id'] ?? row['user_id'] ?? ''}'.trim();
          if (id.isNotEmpty) backendPeople[id] = row;
        }
      }
      final friends = <Map<String, dynamic>>[];
      final requests = <Map<String, dynamic>>[];
      final sentIds = <String>[];
      for (final raw in _list(rows)) {
        final row = _map(raw);
        final id = '${row['user_id'] ?? ''}'.trim();
        if (id.isEmpty) continue;
        final live = backendPeople[id] ?? const <String, dynamic>{};
        final person = <String, dynamic>{
          ...live,
          'id': id,
          'name': '${row['display_name'] ?? live['name'] ?? 'Oyuncu'}',
          'avatar_url': row['avatar_url'] ?? live['avatar_url'],
          'public_id': row['public_id'] ?? live['public_id'],
          'online': live['online'] == true,
          'in_game': live['in_game'] == true,
          'joinable': live['joinable'] == true,
        };
        switch ('${row['relationship'] ?? ''}') {
          case 'friend': friends.add(person); break;
          case 'incoming': requests.add(person); break;
          case 'sent': sentIds.add(id); break;
        }
      }
      return {
        ...backend,
        'friends': friends,
        'requests': requests,
        'sent_requests': sentIds,
        'recent_players': _list(backend['recent_players']).map(_map).toList(),
      };
    } catch (_) {
      if (backend.isNotEmpty) return backend;
      rethrow;
    }
  }

  Future<List<Map<String, dynamic>>> searchPlayers(String query) async {
    final clean = query.trim();
    if (clean.isEmpty) return const <Map<String, dynamic>>[];
    try {
      await ensureBootstrap();
      final headers = _socialHeaders;
      final out = await _get('/api/social/search', query: {'q': clean, 'player_id': profile.userId}, headers: headers);
      return _list(out['players']).map(_map).toList();
    } catch (_) {
      final rows = await Supabase.instance.client.rpc(
        'okeyx_search_players',
        params: {'p_query': clean, 'p_limit': 20},
      );
      return _list(rows).map((raw) {
        final row = _map(raw);
        return {...row, 'id': '${row['user_id'] ?? ''}', 'name': '${row['display_name'] ?? 'Oyuncu'}'};
      }).toList();
    }
  }

  Future<Map<String, dynamic>> _friendRpc(String targetId, [String? action]) async {
    final raw = action == null
        ? await Supabase.instance.client.rpc('okeyx_friend_request', params: {'p_target_user_id': targetId})
        : await Supabase.instance.client.rpc('okeyx_friend_action', params: {'p_target_user_id': targetId, 'p_action': action});
    return _map(raw);
  }

  Future<Map<String, dynamic>> transferCoins(String targetId, int amount) async {
    await ensureBootstrap();
    return _post('/api/social/transfer-coins', {
      'from_id': profile.userId,
      'to_id': targetId,
      'amount': amount,
    }, headers: _socialHeaders);
  }

  Future<Map<String, dynamic>> friendRequest(String targetId) async {
    try {
      final remote = await _friendRpc(targetId);
      if (remote['ok'] == true || remote['code'] != null) return remote;
    } catch (_) {}
    await ensureBootstrap();
    return _post('/api/social/friend-request', {'from_id': profile.userId, 'to_id': targetId}, headers: _socialHeaders);
  }

  Future<Map<String, dynamic>> acceptFriend(String fromId) async {
    try { final remote = await _friendRpc(fromId, 'accept'); if (remote['ok'] == true || remote['code'] != null) return remote; } catch (_) {}
    await ensureBootstrap();
    return _post('/api/social/friend-accept', {'player_id': profile.userId, 'from_id': fromId}, headers: _socialHeaders);
  }

  Future<Map<String, dynamic>> declineFriend(String fromId) async {
    try { final remote = await _friendRpc(fromId, 'decline'); if (remote['ok'] == true || remote['code'] != null) return remote; } catch (_) {}
    await ensureBootstrap();
    return _post('/api/social/friend-decline', {'player_id':profile.userId,'from_id':fromId}, headers:_socialHeaders);
  }

  Future<Map<String, dynamic>> friendAccept(String fromId) => acceptFriend(fromId);
  Future<Map<String, dynamic>> friendDecline(String fromId) => declineFriend(fromId);
  Future<Map<String, dynamic>> cancelFriendRequest(String id) async {
    try { final remote = await _friendRpc(id, 'cancel'); if (remote['ok'] == true || remote['code'] != null) return remote; } catch (_) {}
    await ensureBootstrap();
    return _post('/api/social/friend-cancel', {'from_id':profile.userId,'to_id':id}, headers:_socialHeaders);
  }
  Future<Map<String, dynamic>> removeFriend(String id) async {
    try { final remote = await _friendRpc(id, 'remove'); if (remote['ok'] == true || remote['code'] != null) return remote; } catch (_) {}
    await ensureBootstrap();
    return _post('/api/social/friend-remove', {'from_id':profile.userId,'to_id':id}, headers:_socialHeaders);
  }

  Future<Map<String, dynamic>> inviteFriend(String targetId, String roomId) async {
    await ensureBootstrap();
    return _post('/api/social/invite', {'from_id': profile.userId, 'to_id': targetId, 'room_id': roomId}, headers: _authHeaders);
  }

  /// Herkese açık profil. viewer_id ilişkiyi (arkadaş / istek / hiçbiri) doğru döndürür.
  Future<Map<String, dynamic>> publicAccount(String playerId) async {
    await ensureBootstrap();
    final id = Uri.encodeComponent(playerId);
    // İlişki bilgisi yalnız oturum belirteciyle verilir (sunucu 14.12). viewer_id
    // sorgu parametresi olarak gider (yolun içine yazılınca "?" kodlanıyordu).
    return _get('/api/account/public/$id', query: {'viewer_id': profile.userId}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> setBlock(String targetId, bool enabled) async {
    await ensureBootstrap();
    return _post('/api/social/block', {'player_id': profile.userId, 'target_id': targetId, 'enabled': enabled}, headers: _authHeaders);
  }

  /// Engellediğim oyuncular (Engellenenler ekranı).
  Future<List<Map<String, dynamic>>> blockedPlayers() async {
    await ensureBootstrap();
    final out = await _get('/api/social/${profile.userId}/blocked', headers: _authHeaders);
    final rows = out['blocked'];
    return rows is List ? rows.map((e) => Map<String, dynamic>.from(e as Map)).toList() : const [];
  }

  Future<Map<String, dynamic>> setMute(String targetId, bool enabled) async {
    await ensureBootstrap();
    return _post('/api/social/mute', {'player_id': profile.userId, 'target_id': targetId, 'enabled': enabled}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> report(String targetId, String reason, {String? roomId}) async {
    await ensureBootstrap();
    return _post('/api/social/report', {'player_id': profile.userId, 'target_id': targetId, 'reason': reason, 'room_id': roomId}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> spinWheel() async {
    await ensureBootstrap();
    return _post('/api/account/${profile.userId}/wheel', const {}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> openChest() async {
    await ensureBootstrap();
    return _post('/api/account/${profile.userId}/chest', const {}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> dailyRewardState() async {
    await ensureBootstrap();
    final accountState = await account();
    final daily = _map(accountState['daily']);
    final wheel = _map(accountState['wheel']);
    final chests = _map(accountState['chests']);
    final now = DateTime.now();
    String p(int v) => v.toString().padLeft(2, '0');
    final localToday = '${now.year}-${p(now.month)}-${p(now.day)}';
    final today = '${accountState['reward_day_key'] ?? localToday}';
    return {
      'ok': true,
      'daily_used': '${daily['last_claim_day'] ?? ''}' == today,
      'wheel_used': '${wheel['last_spin_day'] ?? ''}' == today,
      'chest_used': '${chests['last_free_day'] ?? ''}' == today,
      'account': accountState,
    };
  }

  Future<Map<String, dynamic>> history() async {
    await ensureBootstrap();
    return _get('/api/account/${profile.userId}/history', headers: _authHeaders);
  }

  Future<Map<String, dynamic>> referralInfo() async {
    await ensureBootstrap();
    return _get('/api/account/${profile.userId}/referral', headers: _authHeaders);
  }

  Future<Map<String, dynamic>> redeemReferral(String code, {String? deviceId}) async {
    await ensureBootstrap();
    final installId = deviceId ?? await DeviceIdentity.get();
    return _post('/api/account/referral/redeem', {'player_id': profile.userId, 'code': code, 'device_id': installId}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> leaderboard(String scope) async {
    await ensureBootstrap();
    return _get('/api/account/${profile.userId}/leaderboard', query: {'scope': scope}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> setCity(String city) async {
    await ensureBootstrap();
    return _post('/api/account/league/city', {'player_id': profile.userId, 'city': city}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> canak() => _get('/api/canak');

  Future<Map<String, dynamic>> season() async {
    await ensureBootstrap();
    return _get('/api/account/${profile.userId}/season', headers: _authHeaders);
  }

  Future<Map<String, dynamic>> claimSeason(String milestoneId) async {
    await ensureBootstrap();
    return _post('/api/account/${profile.userId}/season/$milestoneId/claim', const {}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> clubs() async {
    await ensureBootstrap();
    return _get('/api/clubs/${profile.userId}', headers: _authHeaders);
  }

  Future<Map<String, dynamic>> createClub(String name) async {
    await ensureBootstrap();
    return _post('/api/clubs/create', {'player_id': profile.userId, 'name': name}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> joinClub(String clubId) async {
    await ensureBootstrap();
    return _post('/api/clubs/join', {'player_id': profile.userId, 'club_id': clubId}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> closeClub() async {
    await ensureBootstrap();
    return _post('/api/clubs/close', {'player_id': profile.userId, 'club_id': ''}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> leaveClub() async {
    await ensureBootstrap();
    return _post('/api/clubs/leave', {'player_id': profile.userId, 'club_id': ''}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> claimClubWeekly() async {
    await ensureBootstrap();
    return _post('/api/clubs/weekly/claim', {'player_id': profile.userId, 'club_id': ''}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> claimClubTask(String taskId) async {
    await ensureBootstrap();
    return _post('/api/clubs/weekly/claim', {'player_id': profile.userId, 'club_id': '', 'task_id': taskId}, headers: _authHeaders);
  }

  // ───────── Eğlence Köyü: evcil hayvan, çiftlik, günlük sandık, ELITE ─────────
  Future<Map<String, dynamic>> funSummary() async {
    await ensureBootstrap();
    return _get('/api/fun/${profile.userId}/summary', headers: _authHeaders);
  }

  Future<Map<String, dynamic>> pets() async {
    await ensureBootstrap();
    return _get('/api/fun/${profile.userId}/pets', headers: _authHeaders);
  }

  Future<Map<String, dynamic>> adoptPet(String kind, String name) async {
    await ensureBootstrap();
    return _post('/api/fun/pets/adopt', {'player_id': profile.userId, 'kind': kind, 'name': name}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> petAction(String kind, String action) async {
    await ensureBootstrap();
    return _post('/api/fun/pets/action', {'player_id': profile.userId, 'kind': kind, 'action': action}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> petCollect(String kind) async {
    await ensureBootstrap();
    return _post('/api/fun/pets/collect', {'player_id': profile.userId, 'kind': kind}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> farm({String ownerId = ''}) async {
    await ensureBootstrap();
    return _get('/api/fun/${profile.userId}/farm', query: ownerId.isEmpty ? null : {'owner_id': ownerId}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> farmOp(String op, {int? slot, String crop = '', String kind = '', String friendId = ''}) async {
    await ensureBootstrap();
    return _post('/api/fun/farm/$op', {'player_id': profile.userId, 'slot': slot, 'crop': crop, 'kind': kind, 'friend_id': friendId}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> food() async {
    await ensureBootstrap();
    return _get('/api/fun/${profile.userId}/food', headers: _authHeaders);
  }

  Future<Map<String, dynamic>> claimFreeFood() async {
    await ensureBootstrap();
    return _post('/api/fun/food/free', {'player_id': profile.userId}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> claimFoodChest() async {
    await ensureBootstrap();
    return _post('/api/fun/food/chest', {'player_id': profile.userId}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> takeMatchFood() async {
    await ensureBootstrap();
    return _post('/api/fun/food/match_seen', {'player_id': profile.userId}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> neighbors() async {
    await ensureBootstrap();
    return _get('/api/fun/${profile.userId}/neighbors', headers: _authHeaders);
  }

  Future<Map<String, dynamic>> buyFood(String packId) async {
    await ensureBootstrap();
    return _post('/api/fun/food/buy', {'player_id': profile.userId, 'pack_id': packId}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> dailyChest() async {
    await ensureBootstrap();
    return _get('/api/fun/${profile.userId}/daily-chest', headers: _authHeaders);
  }

  Future<Map<String, dynamic>> claimDailyChest() async {
    await ensureBootstrap();
    return _post('/api/fun/daily-chest/claim', {'player_id': profile.userId}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> claimEliteDaily() async {
    await ensureBootstrap();
    return _post('/api/fun/elite/daily', {'player_id': profile.userId}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> clubChat(String text) async {
    await ensureBootstrap();
    return _post('/api/clubs/chat', {'player_id': profile.userId, 'text': text}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> phase4Hub() async {
    await ensureBootstrap();
    return _get('/api/phase4/${profile.userId}/hub', headers: _authHeaders);
  }

  Future<Map<String, dynamic>> buyCosmetic(String itemId) async {
    await ensureBootstrap();
    return _post('/api/phase4/store/buy', {'player_id': profile.userId, 'item_id': itemId}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> equipCosmetic(String itemId) async {
    await ensureBootstrap();
    return _post('/api/phase4/store/equip', {'player_id': profile.userId, 'item_id': itemId}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> unequipCategory(String category) async {
    await ensureBootstrap();
    return _post('/api/phase4/${profile.userId}/unequip', {'category': category}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> inventory() async {
    await ensureBootstrap();
    return _get('/api/phase4/${profile.userId}/inventory', headers: _authHeaders);
  }

  /// Ürün medyası yükle (madde 23): kind = image | sound | animation.
  Future<Map<String, dynamic>> staffUploadMedia(String kind, String filename, String dataB64) async {
    await ensureBootstrap();
    return _post('/api/phase4/staff/media', {'actor_id': profile.userId, 'kind': kind, 'filename': filename, 'data_b64': dataB64}, headers: _authHeaders);
  }

  // Panelden bildirim (madde 20)
  Future<Map<String, dynamic>> staffBroadcasts() async {
    await ensureBootstrap();
    return _get('/api/phase4/staff/${profile.userId}/broadcasts', headers: _authHeaders);
  }

  Future<Map<String, dynamic>> staffCreateBroadcast({required String title, required String body, String audience = 'all', DateTime? sendAt}) async {
    await ensureBootstrap();
    return _post('/api/phase4/staff/broadcasts', {
      'actor_id': profile.userId, 'title': title, 'body': body, 'audience': audience,
      if (sendAt != null) 'send_at': sendAt.millisecondsSinceEpoch / 1000,
    }, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> staffCancelBroadcast(String id) async {
    await ensureBootstrap();
    return _post('/api/phase4/staff/broadcasts/$id/cancel?actor_id=${Uri.encodeQueryComponent(profile.userId)}', const {}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> staffStore() async {
    await ensureBootstrap();
    return _get('/api/phase4/staff/store', query: {'actor_id': profile.userId}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> staffStoreSave(Map<String, dynamic> item) async {
    await ensureBootstrap();
    return _post('/api/phase4/staff/store', {'actor_id': profile.userId, 'item': item}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> staffStoreArchive(String itemId, bool archived) async {
    await ensureBootstrap();
    return _post('/api/phase4/staff/store/archive', {'actor_id': profile.userId, 'item_id': itemId, 'archived': archived}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> claimVipDaily() async {
    await ensureBootstrap();
    return _post('/api/phase4/vip/${profile.userId}/daily', const {}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> claimVipGift() async {
    await ensureBootstrap();
    return _post('/api/phase4/vip/${profile.userId}/gift', const {}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> claimLiveEvent(String eventId) async {
    await ensureBootstrap();
    return _post('/api/phase4/event/${profile.userId}/$eventId/claim', const {}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> claimPassTask(String taskId) async {
    await ensureBootstrap();
    return _post('/api/phase4/pass/task', {'player_id': profile.userId, 'task_id': taskId}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> claimPassLevel(int level, {bool premium = false}) async {
    await ensureBootstrap();
    return _post('/api/phase4/pass/claim', {'player_id': profile.userId, 'level': level, 'premium': premium}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> claimPassAll() async {
    await ensureBootstrap();
    return _post('/api/phase4/pass/${profile.userId}/claim-all', const {}, headers: _authHeaders);
  }

  /// Oyun sunucusundaki hesabı (bakiye, arkadaş, kulüp izi) kalıcı siler.
  Future<Map<String, dynamic>> deleteGameAccount() async {
    await ensureBootstrap().timeout(const Duration(seconds: 4));
    return _post('/api/account/${profile.userId}/delete', <String, dynamic>{}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> tournament() async {
    await ensureBootstrap().timeout(const Duration(seconds: 4));
    return _get('/api/tournament/${profile.userId}', headers: _authHeaders);
  }

  Future<Map<String, dynamic>> claimTournament() async {
    await ensureBootstrap().timeout(const Duration(seconds: 4));
    return _post('/api/tournament/${profile.userId}/claim', <String, dynamic>{}, headers: _authHeaders);
  }

  /// Gerçek satın alma: Google'a sunucu sorar, katalogdaki ürün uygulanır.
  Future<Map<String, dynamic>> googleVerifyPurchase(String productId, String purchaseToken) async {
    await ensureBootstrap().timeout(const Duration(seconds: 4));
    return _post('/api/phase4/store/google-verify', {
      'player_id': profile.userId,
      'product_id': productId,
      'purchase_token': purchaseToken,
    }, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> claimSalonDaily() async {
    // Hesap anahtarı gönderilmediği için sunucu 401 dönüyordu ("Salon hakkı
    // şu an alınamadı"); ayrıca 0,9 sn'lik açılış sınırı yavaş ağda düşüyordu.
    await ensureBootstrap();
    return _post('/api/phase4/salon/claim/${profile.userId}', <String, dynamic>{}, headers: _authHeaders);
  }

  // ───── Sosyal slot salonu ─────
  Future<Map<String, dynamic>> slotRoomJoin() async {
    await ensureBootstrap();
    return _post('/api/phase4/slot/room/join', {'player_id': profile.userId}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> slotRoomState() async {
    await ensureBootstrap();
    return _get('/api/phase4/slot/room', query: {'player_id': profile.userId}, headers: _authHeaders);
  }

  Future<void> slotRoomLeave() async {
    try {
      await _post('/api/phase4/slot/room/leave', {'player_id': profile.userId}, headers: _authHeaders);
    } catch (_) {}
  }

  Future<Map<String, dynamic>> slotRoomChat(String text) async {
    await ensureBootstrap();
    return _post('/api/phase4/slot/room/chat', {'player_id': profile.userId, 'text': text}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> slotRankClaim() async {
    await ensureBootstrap();
    return _post('/api/phase4/slot/rank/claim', {'player_id': profile.userId}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> playSideGame(String game, {int? choice, int? wager, bool useVoucher=false, String? action, String? challengeId, List<int>? activeLines}) async {
    // Always use the authoritative live backend. The previous slot fast-path
    // probed an optional Supabase RPC for up to two seconds before falling back,
    // which made every spin feel delayed when that RPC was not deployed.
    try {
      await ensureBootstrap().timeout(const Duration(seconds: 4));
    } on LobbyApiException catch (e) {
      // Oyun ekranı "hazırlanıyor"da takılı kalmasın: hata olarak döner.
      return {'ok': false, 'code': e.code};
    } catch (_) {
      return {'ok': false, 'code': 'network'};
    }
    try {
      return await _post('/api/phase4/side-games/play', {
        'player_id': profile.userId,
        'game': game,
        'choice': choice,
        'wager': wager,
        'use_voucher': useVoucher,
        'action': action,
        'challenge_id': challengeId,
        'active_lines': activeLines,
      }, headers: _authHeaders);
    } on LobbyApiException catch (e) {
      return {'ok': false, 'code': e.code};
    } catch (_) {
      return {'ok': false, 'code': 'network'};
    }
  }

  Future<Map<String,dynamic>> staffSnapshot() async { await ensureBootstrap(); return _get('/api/phase4/staff/${profile.userId}/snapshot',headers:_authHeaders); }
  Future<List<Map<String,dynamic>>> staffPlayers(String q) async { await ensureBootstrap(); final x=await _get('/api/phase4/staff/${profile.userId}/players',query:{'q':q},headers:_authHeaders); return _list(x['players']).map(_map).toList(); }
  Future<Map<String,dynamic>> staffDeleteAccount(String playerId,{String reason=''}) async { await ensureBootstrap(); return _post('/api/phase4/staff/delete-account',{'actor_id':profile.userId,'player_id':playerId,'reason':reason},headers:_authHeaders); }
  Future<Map<String,dynamic>> staffSanction(String id,String type,{int durationMinutes=0,String reason=''}) async { await ensureBootstrap(); return _post('/api/phase4/staff/sanction',{'actor_id':profile.userId,'player_id':id,'sanction_type':type,'duration_minutes':durationMinutes,'reason':reason},headers:_authHeaders); }
  Future<Map<String,dynamic>> staffWallet(String id,String currency,int amount,String reason) async { await ensureBootstrap(); return _post('/api/phase4/staff/wallet',{'actor_id':profile.userId,'player_id':id,'currency':currency,'amount':amount,'reason':reason},headers:_authHeaders); }
  Future<Map<String,dynamic>> staffRtp(String game,double percent,{String title=''}) async { await ensureBootstrap(); return _post('/api/phase4/staff/rtp',{'actor_id':profile.userId,'game':game,'percent':percent,'event_title':title},headers:_authHeaders); }
  Future<Map<String,dynamic>> staffSelfTestStart({int games=200,bool push=true}) async { await ensureBootstrap(); return _post('/api/phase4/staff/selftest',{'actor_id':profile.userId,'games':games,'push':push},headers:_authHeaders); }
  Future<Map<String,dynamic>> staffSim4() async { await ensureBootstrap(); return _post('/api/phase4/staff/sim4',{'actor_id':profile.userId},headers:_authHeaders); }
  Future<Map<String,dynamic>> staffSelfTestStatus() async { await ensureBootstrap(); return _get('/api/phase4/staff/${profile.userId}/selftest',headers:_authHeaders); }
  Future<Map<String,dynamic>> staffMarket() async { await ensureBootstrap(); return _get('/api/phase4/staff/${profile.userId}/market',headers:_authHeaders); }
  Future<Map<String,dynamic>> staffPatch(String kind,String target,Map<String,dynamic> patch) async { await ensureBootstrap(); return _post('/api/phase4/staff/$kind',{'actor_id':profile.userId,'target':target,'patch':patch},headers:_authHeaders); }
  Future<Map<String, dynamic>> staffCosmetics() async { await ensureBootstrap(); return _get('/api/phase4/staff/${profile.userId}/cosmetics', headers: _authHeaders); }
  Future<Map<String, dynamic>> staffGrantCosmetic(String playerId, String itemId, {String reason = ''}) async { await ensureBootstrap(); return _post('/api/phase4/staff/grant-cosmetic', {'actor_id': profile.userId, 'player_id': playerId, 'item_id': itemId, 'reason': reason}, headers: _authHeaders); }
  Future<Map<String, dynamic>> staffAssistantFaq() async { await ensureBootstrap(); return _get('/api/phase4/staff/assistant-faq', query: {'actor_id': profile.userId}, headers: _authHeaders); }
  Future<Map<String, dynamic>> staffAssistantFaqSave(List<Map<String, dynamic>> rows) async { await ensureBootstrap(); return _post('/api/phase4/staff/assistant-faq', {'actor_id': profile.userId, 'rows': rows}, headers: _authHeaders); }
  Future<Map<String,dynamic>> staffRewardConfig(Map<String,dynamic> config) async { await ensureBootstrap(); return _post('/api/phase4/staff/reward-config',{'actor_id':profile.userId,'config':config},headers:_authHeaders); }
  Future<Map<String,dynamic>> staffUpsertEvent({String? id,required String title,String subtitle='',int? startsAt,int? endsAt,bool enabled=true,String kind='seasonal',Map<String,dynamic>? config}) async { await ensureBootstrap(); return _put('/api/phase4/staff/live-events',{'id':id,'title':title,'subtitle':subtitle,'starts_at':startsAt,'ends_at':endsAt,'enabled':enabled,'kind':kind,'config':config ?? <String,dynamic>{}},query:{'actor_id':profile.userId},headers:_authHeaders); }
  Future<Map<String,dynamic>> staffDeleteEvent(String eventId) async { await ensureBootstrap(); return _delete('/api/phase4/staff/live-events/$eventId',query:{'actor_id':profile.userId},headers:_authHeaders); }

  Future<Map<String, dynamic>> matchTransitionAd() async {
    await ensureBootstrap();
    return _post('/api/phase4/ads/transition/${profile.userId}', const {}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> startAdSession(String rewardKind) async {
    await ensureBootstrap();
    return _post('/api/phase4/ads/start', {'player_id': profile.userId, 'reward_kind': rewardKind}, headers: _authHeaders);
  }

  /// Reklam açılmazsa Google'ın sebebini sunucu kaydına bildirir (en iyi çaba).
  Future<void> reportAdProblem(String code, String detail) async {
    try {
      final text = detail.length > 600 ? detail.substring(0, 600) : detail;
      await _post('/api/phase4/ads/problem', {'player_id': profile.userId, 'code': code, 'detail': text}, headers: _authHeaders);
    } catch (_) {}
  }

  Future<Map<String, dynamic>> claimAdReward(String token) async {
    await ensureBootstrap();
    return _post('/api/phase4/ads/claim', {'player_id': profile.userId, 'token': token}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> registerPush(String token) async {
    await ensureBootstrap();
    return _post('/api/account/push/register', {'player_id': profile.userId, 'token': token}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> setNotificationPrefs(Map<String, bool> prefs) async {
    await ensureBootstrap();
    return _post('/api/account/${profile.userId}/notification-prefs', prefs, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> supportTicket({required String topic, required String message, String orderId = ''}) async {
    await ensureBootstrap();
    return _post('/api/support/ticket', {'player_id': profile.userId, 'topic': topic, 'message': message, 'order_id': orderId}, headers: _authHeaders);
  }

  // ───────── Topluluk: sohbet, şikâyet, destek, yönetim ─────────
  String get playerId => profile.userId;

  Future<Map<String, dynamic>> chatHistory(String channel, {String before = '', int limit = 30}) async {
    await ensureBootstrap();
    return _get('/api/chat/$channel', query: {'player_id': profile.userId, 'before': before, 'limit': '$limit'}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> chatPost(String channel, String text, {String replyTo = '', String sticker = ''}) async {
    await ensureBootstrap();
    return _post('/api/chat/$channel', {'player_id': profile.userId, 'text': text, 'reply_to': replyTo, 'sticker': sticker}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> chatClear(String channel) async {
    await ensureBootstrap();
    return _post('/api/chat/clear', {'player_id': profile.userId, 'channel': channel}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> chatDeleteMany(String channel, List<String> messageIds) async {
    await ensureBootstrap();
    return _post('/api/chat/delete-many', {'player_id': profile.userId, 'channel': channel, 'message_ids': messageIds}, headers: _authHeaders);
  }

  /// Çıkartmalar ve hazır mesajlar (sabit katalog; bir kez yüklenip saklanır).
  static Map<String, dynamic>? _chatMetaCache;
  Future<Map<String, dynamic>> chatMeta() async {
    final cached = _chatMetaCache;
    if (cached != null) return cached;
    final out = await _get('/api/chat/meta');
    _chatMetaCache = out;
    return out;
  }

  // ───────── Özel mesaj (20.11.24) ─────────
  Future<Map<String, dynamic>> dmConversations() async {
    await ensureBootstrap();
    return _get('/api/dm/conversations', query: {'player_id': profile.userId}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> dmHistory(String otherId, {String before = '', int limit = 40}) async {
    await ensureBootstrap();
    return _get('/api/dm/history', query: {'player_id': profile.userId, 'other_id': otherId, 'before': before, 'limit': '$limit'}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> dmSend(String toId, String text, {String replyTo = '', String sticker = ''}) async {
    await ensureBootstrap();
    return _post('/api/dm/send', {'player_id': profile.userId, 'to_id': toId, 'text': text, 'reply_to': replyTo, 'sticker': sticker}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> dmDelete(String otherId, String messageId) async {
    await ensureBootstrap();
    return _post('/api/dm/delete', {'player_id': profile.userId, 'other_id': otherId, 'message_id': messageId}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> dmDeleteMany(String otherId, List<String> messageIds) async {
    await ensureBootstrap();
    return _post('/api/dm/delete-many', {'player_id': profile.userId, 'other_id': otherId, 'message_ids': messageIds}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> dmClear(String otherId) async {
    await ensureBootstrap();
    return _post('/api/dm/clear', {'player_id': profile.userId, 'other_id': otherId}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> dmHide(String otherId) async {
    await ensureBootstrap();
    return _post('/api/dm/hide', {'player_id': profile.userId, 'other_id': otherId}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> dmSetPref(String pref) async {
    await ensureBootstrap();
    return _post('/api/dm/pref', {'player_id': profile.userId, 'pref': pref}, headers: _authHeaders);
  }

  // ───────── Ceza itirazı ─────────
  Future<Map<String, dynamic>> myAppeals() async {
    await ensureBootstrap();
    return _get('/api/appeals/mine', query: {'player_id': profile.userId}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> fileAppeal(String sanctionId, String text) async {
    await ensureBootstrap();
    return _post('/api/appeals', {'player_id': profile.userId, 'sanction_id': sanctionId, 'text': text}, headers: _authHeaders);
  }

  // ───────── OkeyX Asistan ─────────
  Future<Map<String, dynamic>> assistantSend(String text) async {
    await ensureBootstrap();
    // Sunucu uyanırken ilk istek gecikebilir: bağlantı hatasında bir kez daha dene.
    try {
      return await _post('/api/assistant/message', {'player_id': profile.userId, 'text': text}, headers: _authHeaders);
    } on LobbyApiException {
      rethrow;
    } catch (_) {
      await Future<void>.delayed(const Duration(milliseconds: 600));
      return _post('/api/assistant/message', {'player_id': profile.userId, 'text': text}, headers: _authHeaders);
    }
  }

  Future<Map<String, dynamic>> assistantHistory() async {
    await ensureBootstrap();
    return _get('/api/assistant/history', query: {'player_id': profile.userId}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> assistantReset() async {
    await ensureBootstrap();
    return _post('/api/assistant/reset', {'player_id': profile.userId, 'text': '-'}, headers: _authHeaders);
  }

  // ───────── Bakiye hareketleri ─────────
  Future<Map<String, dynamic>> walletHistory() async {
    await ensureBootstrap();
    return _get('/api/account/${profile.userId}/wallet-history', headers: _authHeaders);
  }

  Future<Map<String, dynamic>> chatDelete(String channel, String messageId, {String reason = ''}) async {
    await ensureBootstrap();
    return _post('/api/chat/delete', {'player_id': profile.userId, 'channel': channel, 'message_id': messageId, 'reason': reason}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> chatReport(String channel, String messageId, {String category = 'chat', String text = ''}) async {
    await ensureBootstrap();
    return _post('/api/chat/report', {'player_id': profile.userId, 'channel': channel, 'message_id': messageId, 'category': category, 'text': text}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> fileComplaint(String targetId, String category, {String text = '', String? roomId, String evidenceNote = '', String source = 'player'}) async {
    await ensureBootstrap();
    return _post('/api/complaints', {
      'player_id': profile.userId,
      'target_id': targetId,
      'category': category,
      'text': text,
      'room_id': roomId,
      'evidence_note': evidenceNote,
      'source': source,
    }, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> communityMeta() => _get('/api/complaints/meta');

  Future<Map<String, dynamic>> openTicket({required String category, required String text, String subject = '', String orderId = '', String complaintId = ''}) async {
    await ensureBootstrap();
    return _post('/api/tickets', {'player_id': profile.userId, 'category': category, 'subject': subject, 'text': text, 'order_id': orderId, 'complaint_id': complaintId}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> myTickets() async {
    await ensureBootstrap();
    return _get('/api/tickets/mine', query: {'player_id': profile.userId}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> replyTicket(String ticketId, String text) async {
    await ensureBootstrap();
    return _post('/api/tickets/reply', {'player_id': profile.userId, 'ticket_id': ticketId, 'text': text}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> staff2Get(String path, [Map<String, String> query = const {}]) async {
    await ensureBootstrap();
    return _get('/api/staff2/$path', query: {'actor_id': profile.userId, ...query}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> staff2Players(String filter, {String q = ''}) async {
    await ensureBootstrap();
    return _get('/api/staff2/players', query: {'actor_id': profile.userId, 'filter': filter, if (q.isNotEmpty) 'q': q, 'limit': '500'}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> staff2Bulk(String op, List<String> targets, {String reason = '', int minutes = 0}) async {
    await ensureBootstrap();
    return _post('/api/staff2/bulk', {'actor_id': profile.userId, 'op': op, 'targets': targets, 'reason': reason, 'minutes': minutes}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> staff2Op(String op, {String target = '', String value = '', String status = '', String reason = '', int minutes = 0, int amount = 0, String currency = '', int rank = 0, List<String> perms = const []}) async {
    await ensureBootstrap();
    return _post('/api/staff2/op', {'actor_id': profile.userId, 'op': op, 'target': target, 'value': value, 'status': status, 'reason': reason, 'minutes': minutes, 'amount': amount, 'currency': currency, 'rank': rank, 'perms': perms}, headers: _authHeaders);
  }

  /// Sesli sohbet sinyali (WebRTC teklif/yanıt/ICE) canlı hat üzerinden.
  /// Sesli sohbet için kısa ömürlü TURN bilgisi (sunucu Cloudflare'den üretir).
  Future<List<Map<String, dynamic>>> voiceIce() async {
    await ensureBootstrap();
    final out = await _post('/api/voice/ice', {'player_id': profile.userId, 'account_token': accountToken});
    final rows = out['ice_servers'];
    if (rows is! List) return const [];
    return rows.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  Future<void> voiceSignal(String roomId, {String to = '', required Map<String, dynamic> data}) async {
    // Her ICE adayı için hesap sorgusu yapılmasın: oturum anahtarı varsa doğrudan gönder.
    if ((accountToken ?? '').isEmpty) await ensureBootstrap();
    await _post('/api/live/voice', {'player_id': profile.userId, 'room_id': roomId, 'to': to, 'data': data}, headers: _authHeaders);
  }

  /// ICE candidate paketi: yeni backend bunu eski istemcilerin anlayacağı ayrı
  /// voice_signal olaylarına açar. Eski backend 404 dönerse bu oturumda tekil
  /// sinyallere geri döner.
  Future<bool> voiceSignalBatch(String roomId, {String to = '', required List<Map<String, dynamic>> data}) async {
    if (_voiceSignalBatchUnsupported) return false;
    if ((accountToken ?? '').isEmpty) await ensureBootstrap();
    var retriedRateLimit = false;
    while (true) {
      try {
        await _post('/api/live/voice/batch', {
          'player_id': profile.userId,
          'room_id': roomId,
          'to': to,
          'data': data,
        }, headers: _authHeaders);
        return true;
      } on LobbyApiException catch (error) {
        final code = error.code.toLowerCase();
        if (error.statusCode == 404 || code.contains('not found') || code == 'http_404') {
          _voiceSignalBatchUnsupported = true;
          return false;
        }
        // A 429 response is known not to have reached the handler, so retrying
        // once after the server's Retry-After is safe and avoids losing ICE.
        if (error.statusCode == 429 && !retriedRateLimit) {
          retriedRateLimit = true;
          final delay = (error.retryAfterSeconds ?? 1).clamp(1, 60).toInt();
          await Future<void>.delayed(Duration(seconds: delay));
          continue;
        }
        rethrow;
      }
    }
  }

  /// Sesli sohbet tanı kaydı (bağlantı kuruldu/koptu, doğrudan mı aracı mı).
  Future<void> voiceDiag(String roomId, Map<String, dynamic> diag) async {
    if ((accountToken ?? '').isEmpty) return;
    await _post('/api/live/voice/diag', {'player_id': profile.userId, 'room_id': roomId, 'data': diag}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> spectatorChat(String roomId, String text) => spectate(roomId, action: 'chat', value: text);

    Future<Map<String, dynamic>> setVoice({bool? enabled, String? mutePlayerId, bool? muted}) async {
    await ensureBootstrap();
    return _post('/api/phase4/voice', {'player_id': profile.userId, 'enabled': enabled, 'mute_player_id': mutePlayerId, 'muted': muted}, headers: _authHeaders);
  }

  Future<Map<String, dynamic>> _get(
    String path, {
    Map<String, String>? query,
    Map<String, String>? headers,
  }) async {
    final base = Uri.parse(ApiEndpoint.baseUrl);
    final request = await (_http ?? HttpClient()).getUrl(base.replace(path: path, queryParameters: query));
    headers?.forEach((name, value) => request.headers.set(name, value));
    return _finish(request);
  }

  Future<Map<String, dynamic>> _post(
    String path,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
  }) async {
    final base = Uri.parse(ApiEndpoint.baseUrl);
    final request = await (_http ?? HttpClient()).postUrl(base.replace(path: path));
    request.headers.contentType = ContentType.json;
    headers?.forEach((name, value) => request.headers.set(name, value));
    request.write(jsonEncode(body));
    return _finish(request);
  }

  Future<Map<String, dynamic>> _put(
    String path,
    Map<String, dynamic> body, {
    Map<String, String>? query,
    Map<String, String>? headers,
  }) async {
    final base = Uri.parse(ApiEndpoint.baseUrl);
    final request = await (_http ?? HttpClient()).putUrl(base.replace(path: path, queryParameters: query));
    request.headers.contentType = ContentType.json;
    headers?.forEach((name, value) => request.headers.set(name, value));
    request.write(jsonEncode(body));
    return _finish(request);
  }

  Future<Map<String, dynamic>> _delete(
    String path, {
    Map<String, String>? query,
    Map<String, String>? headers,
  }) async {
    final base = Uri.parse(ApiEndpoint.baseUrl);
    final request = await (_http ?? HttpClient()).deleteUrl(base.replace(path: path, queryParameters: query));
    headers?.forEach((name, value) => request.headers.set(name, value));
    return _finish(request);
  }

  Future<Map<String, dynamic>> _finish(HttpClientRequest request) async {
    final response = await request.close().timeout(const Duration(seconds: 10));
    final text = await utf8.decoder.bind(response).join().timeout(const Duration(seconds: 10));
    dynamic decoded;
    try {
      decoded = text.isEmpty ? <String, dynamic>{} : jsonDecode(text);
    } catch (_) {
      throw LobbyApiException('invalid_server_response_${response.statusCode}');
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final retryAfterSeconds = int.tryParse(response.headers.value('retry-after') ?? '');
      if (decoded is Map && decoded['detail'] != null) {
        throw LobbyApiException(
          '${decoded['detail']}',
          statusCode: response.statusCode,
          retryAfterSeconds: retryAfterSeconds,
        );
      }
      throw LobbyApiException(
        'http_${response.statusCode}',
        statusCode: response.statusCode,
        retryAfterSeconds: retryAfterSeconds,
      );
    }
    return _map(decoded);
  }

  static Map<String, dynamic> _map(dynamic value) =>
      value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};
  static List<dynamic> _list(dynamic value) => value is List ? value : const [];

  void dispose() {
    _http?.close(force: true);
    _http = null;
  }
}
