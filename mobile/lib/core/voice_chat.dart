import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'live_hub.dart';
import 'game_audio.dart';

/// Masa içi sesli sohbet (4 kişilik mesh).
///
/// * Sinyalleşme OkeyX canlı hattı ile (HTTP gönder, canlı soketten al);
///   ses eşler arası (WebRTC). Supabase Realtime aboneliği bazı cihazlarda
///   kurulamadığı için iki taraf da birbirini duymuyordu.
/// * [join] mikrofon izni istemeden masayı DİNLEMEYE başlar; böylece biri
///   konuştuğunda mikrofonunu açmamış oyuncular da duyar.
/// * [setMic] mikrofonu açar/kapatır (bas-konuş ve sürekli açık için).
/// * Kanal gerçekten abone olmadan mesaj gönderilmez (eski sürümde ilk teklif
///   kayboluyor, bağlantı hiç kurulmuyordu).
class VoiceChatService {
  VoiceChatService({
    required this.client,
    required this.roomId,
    required this.playerId,
    required this.onSpeakingChanged,
    required this.onError,
    this.onRemoteMic,
    required this.sendSignal,
    this.sendSignalBatch,
    this.reportDiag,
  });

  /// Tanı kaydı (sunucuya): bağlantı kuruldu/koptu, hangi yol (doğrudan/aracı).
  /// Gerçek cihazda sesin neden gitmediğini görebilmek için.
  final Future<void> Function(Map<String, dynamic> diag)? reportDiag;

  /// Sinyali sunucunun canlı hattına gönderir (to boşsa masadaki herkese).
  final Future<void> Function(String to, Map<String, dynamic> data) sendSignal;
  final Future<bool> Function(String to, List<Map<String, dynamic>> data)? sendSignalBatch;

  /// Dinlemiyorken biri mikrofonunu açınca haber verir (ses moduna dokunmadan).
  final ValueChanged<String>? onRemoteMic;

  final SupabaseClient client;
  final String roomId;
  final String playerId;
  final ValueChanged<Set<String>> onSpeakingChanged;
  final ValueChanged<String> onError;

  static const _turnUrl = String.fromEnvironment('OKEYX_TURN_URL');
  static const _turnUser = String.fromEnvironment('OKEYX_TURN_USER');
  static const _turnCredential = String.fromEnvironment('OKEYX_TURN_CREDENTIAL');
  static const _deviceChannel = MethodChannel('com.senshilabs.okeyx_mobile/share');
  /// WebRTC fabrikası bir kez kurulur. İlk Helper çağrısı varsayılan görüşme
  /// hattını (ahize) seçmesin diye yapılandırma ondan önce bir kez yapılır.
  static Future<void>? _routeReady;

  RealtimeChannel? _channel;
  MediaStream? _localStream;
  // Sunucudan gelen kısa ömürlü TURN bilgisi (Cloudflare). Mobil veride
  // doğrudan bağlantı kurulamayınca ses bu aracı üzerinden akar.
  List<Map<String, dynamic>> _remoteIce = const [];
  Completer<void>? _iceWait;

  /// Eşler oluşturulmadan önce çağrılmalı; sonradan gelenler yeni eşlerde kullanılır.
  void setIceServers(List<Map<String, dynamic>> servers) {
    _remoteIce = List<Map<String, dynamic>>.from(servers);
    if (_iceWait != null && !_iceWait!.isCompleted) _iceWait!.complete();
  }

  /// TURN bilgisinin gelmesini en fazla [max] kadar bekle (gelmezse STUN ile devam).
  Future<void> waitForIce({Duration max = const Duration(seconds: 4)}) async {
    if (_remoteIce.isNotEmpty) return;
    _iceWait ??= Completer<void>();
    try {
      await _iceWait!.future.timeout(max);
    } catch (_) {}
  }
  final Map<String, RTCPeerConnection> _peers = {};
  final Map<String, bool> _makingOffer = {};
  final Set<String> _knownPlayers = {};
  final Set<String> _muted = {};
  final Set<String> _speaking = {};
  Timer? _levelTimer;
  bool _joined = false;
  bool _micOn = false;
  bool _disposed = false;

  bool get joined => _joined;
  bool get micOn => _micOn;
  /// Mobil veride sesin geçebilmesi için aracı (TURN) sunucu bilgisi geldi mi?
  bool get hasRelay => _remoteIce.any((s) => '${s['urls'] ?? s['url'] ?? ''}'.contains('turn'));
  bool get enabled => _joined;
  Set<String> get mutedPlayers => Set.unmodifiable(_muted);

  List<Map<String, dynamic>> get _iceServers {
    final out = <Map<String, dynamic>>[
      {'urls': 'stun:stun.l.google.com:19302'},
      {'urls': 'stun:stun1.l.google.com:19302'},
    ];
    out.addAll(_remoteIce);
    if (_turnUrl.trim().isNotEmpty) {
      out.add({
        'urls': _turnUrl.trim(),
        if (_turnUser.trim().isNotEmpty) 'username': _turnUser.trim(),
        if (_turnCredential.trim().isNotEmpty) 'credential': _turnCredential.trim(),
      });
    }
    return out;
  }

  /// Yalnızca sinyal kanalını izle: ses donanımına dokunmaz, oyun sesleri etkilenmez.
  Future<void> watch() async {
    if (_disposed) return;
    await _subscribe();
  }

  /// Oyun sesini görüşme moduna düşürme. Medya hattı hoparlörden çıkar;
  /// görüşme modu (inCommunication) Android'de ahizeye kilitler ve müzik durur.
  Future<void> _keepGameAudio() async {
    try {
      await (_routeReady ??= _configureVoiceRoute());
    } catch (e) {
      _routeReady = null;
      debugPrint('OKEYX_VOICE_ROUTE $e');
    }
    _kickLoudspeaker();
    unawaited(GameAudio.setVoiceDucked(false));
    unawaited(GameAudio.setVolumes());
  }

  Future<void> _configureVoiceRoute() async {
    if (WebRTC.platformIsAndroid) {
      final cfg = AndroidAudioConfiguration(
        manageAudioFocus: false,
        androidAudioMode: AndroidAudioMode.normal,
        androidAudioFocusMode: AndroidAudioFocusMode.gainTransientMayDuck,
        androidAudioStreamType: AndroidAudioStreamType.music,
        androidAudioAttributesUsageType: AndroidAudioAttributesUsageType.media,
        androidAudioAttributesContentType: AndroidAudioAttributesContentType.speech,
        forceHandleAudioRouting: true,
      );
      await WebRTC.initialize(options: {
        'androidAudioConfiguration': cfg.toMap(),
      });
      await Helper.setAndroidAudioConfiguration(cfg);
    } else if (WebRTC.platformIsIOS) {
      await WebRTC.initialize();
      await Helper.setAppleAudioConfiguration(AppleAudioConfiguration(
        appleAudioCategory: AppleAudioCategory.playAndRecord,
        appleAudioCategoryOptions: {
          AppleAudioCategoryOption.defaultToSpeaker,
          AppleAudioCategoryOption.allowBluetooth,
          AppleAudioCategoryOption.mixWithOthers,
        },
        appleAudioMode: AppleAudioMode.videoChat,
      ));
    }
  }

  void _kickLoudspeaker() {
    for (final ms in const [0, 280, 900, 2000]) {
      Future<void>.delayed(Duration(milliseconds: ms), () {
        if (_disposed) return;
        unawaited(_forceLoudspeaker());
      });
    }
  }

  Future<void> _forceLoudspeaker() async {
    try {
      await Helper.setSpeakerphoneOn(true);
    } catch (_) {}
    if (!WebRTC.platformIsAndroid) return;
    try {
      await _deviceChannel.invokeMethod<void>('forceLoudspeaker');
    } catch (_) {}
  }

  Future<void> _releaseLoudspeaker() async {
    if (!WebRTC.platformIsAndroid) return;
    try {
      await _deviceChannel.invokeMethod<void>('clearLoudspeaker');
    } catch (_) {}
  }

  /// Masayı dinlemeye başla (mikrofon izni gerekmez).
  Future<void> join(Iterable<String> peers) async {
    if (_disposed) return;
    if (!_joined) {
      _joined = true;
      await _keepGameAudio();
      await _subscribe();
      _startLevelMeter();
      await _broadcast({'data': {'type': 'presence', 'enabled': true}});
    }
    await syncPeers(peers);
  }

  /// Eski arayüz uyumluluğu: dinle + mikrofonu aç.
  Future<void> enable(Iterable<String> peers) async {
    await join(peers);
    await setMic(true);
  }

  /// Mikrofonu aç/kapat. İlk açılışta izin istenir ve tüm eşlerle yeniden anlaşılır.
  Future<void> setMic(bool on) async {
    if (_disposed) return;
    if (on) await _keepGameAudio();
    if (on && _localStream == null) {
      try {
        _localStream = await navigator.mediaDevices.getUserMedia({
          'audio': {
            'echoCancellation': true,
            'noiseSuppression': true,
            'autoGainControl': true,
            'channelCount': 1,
          },
          'video': false,
        });
      } catch (e) {
        onError('Mikrofon açılamadı. Ayarlardan mikrofon iznini kontrol et.');
        rethrow;
      }
      for (final entry in _peers.entries.toList()) {
        for (final track in _localStream!.getAudioTracks()) {
          await entry.value.addTrack(track, _localStream!);
        }
        await _makeOffer(entry.key, entry.value);
      }
    }
    // getUserMedia bazı cihazlarda sesi görüşme moduna (ahize) alır.
    // Medya hattına ve hoparlöre geri çek; oyun sesi susmasın.
    if (on) _kickLoudspeaker();
    for (final track in _localStream?.getAudioTracks() ?? <MediaStreamTrack>[]) {
      track.enabled = on;
      // Bazı Android cihazlarda yalnızca enabled=false yetmiyor: mikrofonu da sustur.
      try {
        await Helper.setMicrophoneMute(!on, track);
      } catch (_) {}
    }
    _micOn = on;
  }

  Future<void> disable() async {
    if (!_joined && _localStream == null) return;
    try {
      await _broadcast({'data': {'type': 'presence', 'enabled': false}});
    } catch (_) {}
    _joined = false;
    _micOn = false;
    unawaited(GameAudio.setVoiceDucked(false));
    unawaited(_releaseLoudspeaker());
    for (final pc in _peers.values.toList()) {
      try {
        await pc.close();
      } catch (_) {}
    }
    _peers.clear();
    _makingOffer.clear();
    for (final timer in _candidateTimers.values) { timer.cancel(); }
    _candidateTimers.clear();
    _outgoingCandidates.clear();
    for (final track in _localStream?.getTracks() ?? <MediaStreamTrack>[]) {
      try {
        track.stop();
      } catch (_) {}
    }
    try {
      await _localStream?.dispose();
    } catch (_) {}
    _localStream = null;
    final channel = _channel;
    _channel = null;
    await _liveSub?.cancel();
    _liveSub = null;
    if (channel != null) {
      try {
        await client.removeChannel(channel);
      } catch (_) {}
    }
    _levelTimer?.cancel();
    _levelTimer = null;
    _speaking.clear();
    onSpeakingChanged(Set.unmodifiable(_speaking));
  }

  final Map<String, List<MediaStreamTrack>> _remoteTracks = {};

  /// Uzak oyuncuyu sustur: izi kapat ve çalma sesini sıfırla (iki yolla da).
  Future<void> _applyRemoteMute(MediaStreamTrack track, bool muted) async {
    track.enabled = !muted;
    try {
      await Helper.setVolume(muted ? 0.0 : 1.0, track);
    } catch (_) {}
  }

  Future<void> setMuted(String targetPlayerId, bool muted) async {
    if (muted) {
      _muted.add(targetPlayerId);
    } else {
      _muted.remove(targetPlayerId);
    }
    final pc = _peers[targetPlayerId];
    if (pc != null) {
      for (final receiver in await pc.getReceivers()) {
        final track = receiver.track;
        if (track != null && track.kind == 'audio') await _applyRemoteMute(track, muted);
      }
    }
    for (final track in _remoteTracks[targetPlayerId] ?? const <MediaStreamTrack>[]) {
      await _applyRemoteMute(track, muted);
    }
  }

  Future<void> syncPeers(Iterable<String> peerIds) async {
    if (!_joined || _disposed) return;
    final next = peerIds.where((e) => e.isNotEmpty && e != playerId).toSet();
    _knownPlayers
      ..clear()
      ..addAll(next);
    final stale = _peers.keys.where((id) => !next.contains(id)).toList();
    for (final id in stale) {
      try {
        await _peers.remove(id)?.close();
      } catch (_) {}
    }
    for (final id in next) {
      if (_peers.containsKey(id)) continue;
      final pc = await _createPeer(id);
      _peers[id] = pc;
      // Kararlı sıralama: aynı anda katılan iki oyuncu çakışan teklif göndermez.
      if (playerId.compareTo(id) < 0) await _makeOffer(id, pc);
    }
  }

  StreamSubscription<Map<String, dynamic>>? _liveSub;

  // Sinyaller eş başına SIRAYLA işlenir: aday (candidate) teklif işlenmeden önce
  // gelirse kaybolmasın diye. Mobil veride aracı (TURN) adayları tam da bu
  // yüzden düşüyor, bağlantı hiç kurulamıyordu.
  final Map<String, Future<void>> _signalChain = {};
  final Map<String, List<RTCIceCandidate>> _pendingCandidates = {};
  final Map<String, List<Map<String, dynamic>>> _outgoingCandidates = {};
  final Map<String, Timer> _candidateTimers = {};
  final Map<String, Future<void>> _candidateFlushes = {};

  void _enqueueSignal(Map<String, dynamic> payload) {
    final from = '${payload['from'] ?? ''}';
    final prev = _signalChain[from] ?? Future<void>.value();
    _signalChain[from] = prev.then((_) => _handleSignal(payload)).catchError((Object e) {
      debugPrint('OKEYX_VOICE_QUEUE $e');
    });
  }

  Future<void> _flushCandidates(String remoteId, RTCPeerConnection pc) async {
    final list = _pendingCandidates.remove(remoteId);
    if (list == null) return;
    for (final c in list) {
      try {
        await pc.addCandidate(c);
      } catch (e) {
        debugPrint('OKEYX_VOICE_CAND $e');
      }
    }
  }

  Future<void> _subscribe() async {
    if (_liveSub != null) return;
    _liveSub = LiveHub.instance.events.listen((ev) {
      if ('${ev['type']}' != 'voice_signal' || '${ev['room_id']}' != roomId) return;
      _enqueueSignal(Map<String, dynamic>.from(ev));
    });
    // Eski sürüm uyumluluğu için Supabase kanalını da DİNLE (göndermeyiz).
    try {
      final channel = client.channel('okeyx_voice_$roomId');
      channel.onBroadcast(event: 'signal', callback: (payload) => _enqueueSignal(Map<String, dynamic>.from(payload)));
      channel.subscribe();
      _channel = channel;
    } catch (_) {}
  }

  Future<RTCPeerConnection> _createPeer(String remoteId) async {
    final pc = await createPeerConnection({
      'iceServers': _iceServers,
      'sdpSemantics': 'unified-plan',
      'iceTransportPolicy': 'all',
      'iceCandidatePoolSize': 2,
      'bundlePolicy': 'max-bundle',
      'continualGatheringPolicy': 'gather_continually',
    }, {
      'mandatory': {},
      'optional': [
        {'DtlsSrtpKeyAgreement': true},
      ],
    });
    // Mikrofonu açmamış oyuncu da karşı tarafı duyabilsin diye alıcı hattı hep var.
    await pc.addTransceiver(
      kind: RTCRtpMediaType.RTCRtpMediaTypeAudio,
      init: RTCRtpTransceiverInit(direction: TransceiverDirection.RecvOnly),
    );
    for (final track in _localStream?.getAudioTracks() ?? <MediaStreamTrack>[]) {
      await pc.addTrack(track, _localStream!);
    }
    pc.onIceCandidate = (candidate) {
      if (candidate.candidate == null) return;
      _queueCandidate(remoteId, {
        'type': 'candidate',
        'candidate': candidate.candidate,
        'sdpMid': candidate.sdpMid,
        'sdpMLineIndex': candidate.sdpMLineIndex,
      });
    };
    pc.onTrack = (event) {
      final track = event.track;
      if (track.kind != 'audio') return;
      _remoteTracks.putIfAbsent(remoteId, () => <MediaStreamTrack>[]).add(track);
      track.enabled = true;
      unawaited(Helper.setVolume(1.0, track).catchError((_) {}));
      unawaited(_applyRemoteMute(track, _muted.contains(remoteId)));
      // Karşı taraf sesi gelince hoparlörü yeniden zorla (bazı cihazlar ahizeye alıyor).
      _kickLoudspeaker();
    };
    pc.onConnectionState = (state) {
      if (state == RTCPeerConnectionState.RTCPeerConnectionStateConnected ||
          state == RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
        unawaited(_diag(remoteId, pc, state == RTCPeerConnectionState.RTCPeerConnectionStateConnected ? 'connected' : 'failed'));
      }
      if (state == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
        // 8 sn sonra gerçekten ses paketleri akıyor mu, ölç ve kaydet.
        Future<void>.delayed(const Duration(seconds: 8), () => _diag(remoteId, pc, 'media'));
      }
      if (state == RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
        // Bağlantı koptu: kısa süre sonra yeniden dene.
        Future<void>.delayed(const Duration(seconds: 2), () async {
          if (!_joined || _disposed || _peers[remoteId] != pc) return;
          try {
            await pc.close();
          } catch (_) {}
          final fresh = await _createPeer(remoteId);
          _peers[remoteId] = fresh;
          await _makeOffer(remoteId, fresh);
        });
      }
      if (state == RTCPeerConnectionState.RTCPeerConnectionStateFailed ||
          state == RTCPeerConnectionState.RTCPeerConnectionStateClosed ||
          state == RTCPeerConnectionState.RTCPeerConnectionStateDisconnected) {
        if (_speaking.remove(remoteId)) onSpeakingChanged(Set.unmodifiable(_speaking));
      }
    };
    return pc;
  }

  Future<void> _makeOffer(String remoteId, RTCPeerConnection pc) async {
    try {
      _makingOffer[remoteId] = true;
      final offer = await pc.createOffer({'offerToReceiveAudio': 1});
      await pc.setLocalDescription(offer);
      await _sendTo(remoteId, {'type': 'offer', 'sdp': offer.sdp});
    } catch (e) {
      debugPrint('OKEYX_VOICE_OFFER $e');
    } finally {
      _makingOffer[remoteId] = false;
    }
  }

  Future<void> _handleSignal(Map<String, dynamic> payload) async {
    if (_disposed) return;
    final from = '${payload['from'] ?? ''}';
    if (!_joined) {
      final raw = payload['data'];
      if (raw is Map && raw['type'] == 'presence' && raw['enabled'] == true && from.isNotEmpty && from != playerId) {
        onRemoteMic?.call(from);
      }
      return;
    }
    final to = '${payload['to'] ?? ''}';
    if (from.isEmpty || from == playerId || (to.isNotEmpty && to != playerId)) return;
    final dataRaw = payload['data'];
    final data = dataRaw is Map ? Map<String, dynamic>.from(dataRaw) : <String, dynamic>{};
    final type = '${data['type'] ?? ''}';
    if (type == 'presence') {
      if (data['enabled'] == true) {
        _knownPlayers.add(from);
        var pc = _peers[from];
        if (pc == null) {
          pc = await _createPeer(from);
          _peers[from] = pc;
        }
        if (playerId.compareTo(from) < 0) await _makeOffer(from, pc);
      } else {
        try {
          await _peers.remove(from)?.close();
        } catch (_) {}
      }
      return;
    }
    var pc = _peers[from];
    if (pc == null) {
      pc = await _createPeer(from);
      _peers[from] = pc;
    }
    try {
      if (type == 'offer') {
        // Çakışma: iki taraf aynı anda teklif ettiyse "kibar" taraf geri adım atar.
        final polite = playerId.compareTo(from) > 0;
        final collision = _makingOffer[from] == true || pc.signalingState == RTCSignalingState.RTCSignalingStateHaveLocalOffer;
        if (collision && !polite) return;
        if (collision) {
          await pc.setLocalDescription(RTCSessionDescription('', 'rollback'));
        }
        await pc.setRemoteDescription(RTCSessionDescription('${data['sdp'] ?? ''}', 'offer'));
        await _flushCandidates(from, pc);
        final answer = await pc.createAnswer({'offerToReceiveAudio': 1});
        await pc.setLocalDescription(answer);
        await _sendTo(from, {'type': 'answer', 'sdp': answer.sdp});
      } else if (type == 'answer') {
        if (pc.signalingState == RTCSignalingState.RTCSignalingStateHaveLocalOffer) {
          await pc.setRemoteDescription(RTCSessionDescription('${data['sdp'] ?? ''}', 'answer'));
          await _flushCandidates(from, pc);
        }
      } else if (type == 'candidate') {
        final candidate = '${data['candidate'] ?? ''}';
        if (candidate.isNotEmpty) {
          final c = RTCIceCandidate(candidate, data['sdpMid'] as String?, (data['sdpMLineIndex'] as num?)?.toInt());
          final remote = await pc.getRemoteDescription();
          if (remote == null) {
            // Teklif/yanıt henüz işlenmedi: adayı beklet, kaybetme.
            _pendingCandidates.putIfAbsent(from, () => <RTCIceCandidate>[]).add(c);
          } else {
            await pc.addCandidate(c);
          }
        }
      }
    } catch (e) {
      debugPrint('OKEYX_VOICE_SIGNAL[$type/$from] $e');
    }
  }

  Future<void> _sendTo(String remoteId, Map<String, dynamic> data) =>
      _broadcast({'to': remoteId, 'data': data});

  void _queueCandidate(String remoteId, Map<String, dynamic> candidate) {
    if (_disposed || !_joined) return;
    final batch = _outgoingCandidates.putIfAbsent(remoteId, () => <Map<String, dynamic>>[]);
    batch.add(candidate);
    if (batch.length >= 4) {
      unawaited(_flushOutgoingCandidates(remoteId));
    } else {
      _candidateTimers.putIfAbsent(remoteId, () => Timer(const Duration(milliseconds: 120), () {
        _candidateTimers.remove(remoteId);
        unawaited(_flushOutgoingCandidates(remoteId));
      }));
    }
  }

  Future<void> _flushOutgoingCandidates(String remoteId) async {
    _candidateTimers.remove(remoteId)?.cancel();
    final previous = _candidateFlushes[remoteId];
    if (previous != null) await previous;
    final items = _outgoingCandidates.remove(remoteId);
    if (items == null || items.isEmpty || _disposed || !_joined) return;
    final operation = () async {
      final sendBatch = sendSignalBatch;
      if (sendBatch != null) {
        try {
          if (await sendBatch(remoteId, items)) return;
        } catch (e) {
          debugPrint('OKEYX_VOICE_BATCH $e');
          return;
        }
      }
      for (final item in items) {
        if (_disposed || !_joined) break;
        await _sendTo(remoteId, item);
      }
    }();
    _candidateFlushes[remoteId] = operation;
    try {
      await operation;
    } finally {
      if (identical(_candidateFlushes[remoteId], operation)) _candidateFlushes.remove(remoteId);
      if ((_outgoingCandidates[remoteId]?.isNotEmpty ?? false) && !_disposed && _joined) {
        unawaited(_flushOutgoingCandidates(remoteId));
      }
    }
  }

  Future<void> _broadcast(Map<String, dynamic> message) async {
    final data = message['data'] is Map ? Map<String, dynamic>.from(message['data'] as Map) : Map<String, dynamic>.from(message);
    try {
      await sendSignal('${message['to'] ?? ''}', data);
    } catch (e) {
      debugPrint('OKEYX_VOICE_SIGNAL $e');
    }
  }

  final Set<String> _diagSent = {};

  Future<void> _diag(String remoteId, RTCPeerConnection pc, String state) async {
    final report = reportDiag;
    if (report == null || _disposed) return;
    final key = '$remoteId:$state';
    if (state != 'media' && !_diagSent.add(key)) return;
    String local = '', remote = '', proto = '';
    var relayCands = 0, srflxCands = 0, hostCands = 0;
    num bytesIn = 0, packetsIn = 0, bytesOut = 0, levelIn = 0, lostIn = 0;
    var inboundTracks = 0, outboundTracks = 0;
    try {
      final stats = await pc.getStats();
      final byId = {for (final r in stats) r.id: r.values};
      for (final r in stats) {
        final v = r.values;
        if (r.type == 'local-candidate') {
          final t = '${v['candidateType'] ?? ''}';
          if (t == 'relay') relayCands++;
          if (t == 'srflx') srflxCands++;
          if (t == 'host') hostCands++;
        }
        if (r.type == 'inbound-rtp' && '${v['kind'] ?? v['mediaType'] ?? ''}' == 'audio') {
          inboundTracks++;
          bytesIn += (v['bytesReceived'] as num?) ?? 0;
          packetsIn += (v['packetsReceived'] as num?) ?? 0;
          lostIn += (v['packetsLost'] as num?) ?? 0;
          final lv = v['audioLevel'];
          if (lv is num && lv > levelIn) levelIn = lv;
        }
        if (r.type == 'outbound-rtp' && '${v['kind'] ?? v['mediaType'] ?? ''}' == 'audio') {
          outboundTracks++;
          bytesOut += (v['bytesSent'] as num?) ?? 0;
        }
        if (r.type == 'candidate-pair' && (v['state'] == 'succeeded' && (v['nominated'] == true || '${v['nominated']}' == 'true'))) {
          local = '${byId[v['localCandidateId']]?['candidateType'] ?? ''}';
          remote = '${byId[v['remoteCandidateId']]?['candidateType'] ?? ''}';
          proto = '${byId[v['localCandidateId']]?['protocol'] ?? ''}';
        }
      }
    } catch (_) {}
    final turnCount = _iceServers.where((e) => '${e['urls']}'.contains('turn')).length;
    try {
      await report({
        'state': state,
        'peer': remoteId.length > 8 ? remoteId.substring(0, 8) : remoteId,
        'local': local,
        'remote': remote,
        'proto': proto,
        'relay_cands': relayCands,
        'srflx_cands': srflxCands,
        'host_cands': hostCands,
        'turn_servers': turnCount,
        'mic': _micOn,
        'in_tracks': inboundTracks,
        'out_tracks': outboundTracks,
        'bytes_in': bytesIn,
        'packets_in': packetsIn,
        'lost_in': lostIn,
        'level_in': levelIn,
        'bytes_out': bytesOut,
        'remote_tracks': (_remoteTracks[remoteId] ?? const []).length,
        'remote_enabled': (_remoteTracks[remoteId] ?? const []).where((t) => t.enabled).length,
      });
    } catch (_) {}
  }

  void _startLevelMeter() {
    _levelTimer?.cancel();
    _levelTimer = Timer.periodic(const Duration(milliseconds: 280), (_) {
      unawaited(_pollAudioLevels());
    });
  }

  Future<void> _pollAudioLevels() async {
    if (!_joined || _disposed) return;
    final nowSpeaking = <String>{};
    // Döngüde await var: bu sırada eş katılır/ayrılırsa harita değişir.
    // Kopya üzerinde dön (1.1.12 çökmesi: Concurrent modification during iteration).
    for (final entry in _peers.entries.toList()) {
      final remoteId = entry.key;
      if (_muted.contains(remoteId)) continue;
      try {
        final reports = await entry.value.getStats();
        var active = false;
        var localActive = false;
        for (final report in reports) {
          final values = report.values;
          final kind = '${values['kind'] ?? values['mediaType'] ?? ''}'.toLowerCase();
          if (kind.isNotEmpty && kind != 'audio') continue;
          final raw = values['audioLevel'];
          final level = raw is num ? raw.toDouble() : double.tryParse('$raw') ?? 0;
          if (report.type == 'inbound-rtp' && level >= .012) active = true;
          if (report.type == 'media-source' && level >= .02) localActive = true;
        }
        if (active) nowSpeaking.add(remoteId);
        if (localActive && _micOn) nowSpeaking.add(playerId);
      } catch (_) {}
    }
    if (setEquals(nowSpeaking, _speaking)) return;
    _speaking
      ..clear()
      ..addAll(nowSpeaking);
    onSpeakingChanged(Set.unmodifiable(_speaking));
  }

  Future<void> dispose() async {
    _disposed = true;
    _levelTimer?.cancel();
    _levelTimer = null;
    await disable();
  }
}
