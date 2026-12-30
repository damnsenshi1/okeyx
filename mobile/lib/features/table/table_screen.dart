import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/coin_amount.dart';
import '../../core/buzz.dart';
import '../../core/app_theme.dart';
import '../../core/game_audio.dart';
import '../../core/live_features.dart';
import '../../core/voice_chat.dart';
import '../../core/net_probe.dart';
import '../../widgets/reconnect_splash.dart';
import '../../widgets/chat_feed.dart';
import '../../widgets/cosmetic_fx.dart';
import '../../widgets/gift_art.dart';
import '../../widgets/okx_kit.dart';
import '../../core/cosmetic_catalog.dart';
import '../../widgets/tile_widget.dart';
import '../../widgets/premium_radio_panel.dart';
import '../../widgets/real_rack.dart';
import '../auth/profile_repository.dart';
import '../lobby/lobby_api.dart';
import '../community/player_profile_sheet.dart';
import 'game_api.dart';
import 'gift_fx.dart';
import 'gift_reaction.dart';
import 'table_extras.dart';
import 'table_skin.dart';
import 'series_score.dart';
import 'table_fx.dart';
import 'match_intro.dart';
import '../../widgets/okx_ds.dart';
import '../../design/okx_assets.dart';
import '../../widgets/okx_3d.dart';
import 'meld_grid.dart';
import 'quick_match_waiting_view.dart';
import '../../design/store_art.dart';
import '../../widgets/live_character.dart';
import '../../widgets/living_pet.dart';
import '../../widgets/animated_sticker.dart';
import '../../widgets/vip_plate.dart';

class TableScreen extends StatefulWidget {
  final PlayerProfile profile;
  final UserPreferences preferences;
  final Future<void> Function()? onClose;
  final GameSession? initialSession;
  final ValueChanged<UserPreferences>? onPreferencesChanged;
  /// Masa kurarken seçilen otomatik ayarlar (yalnız masa sahibi için):
  /// boş koltukları bu zorlukta botla doldur / herkes hazır olunca başlat.
  final String? autoBotLevel;
  final bool autoStart;

  /// Yalnız görsel test: sunucuya bağlanmadan bu masa durumunu çizer.
  @visibleForTesting
  final Map<String, dynamic>? debugState;

  const TableScreen({
    super.key,
    required this.profile,
    required this.preferences,
    this.onClose,
    this.initialSession,
    this.onPreferencesChanged,
    this.autoBotLevel,
    this.autoStart = false,
    this.debugState,
  });

  @override
  State<TableScreen> createState() => _TableScreenState();
}

class _TableScreenState extends State<TableScreen> with WidgetsBindingObserver {
  late final GameApiClient _api;
  Map<String, dynamic> _state = const {};
  /// Boğaz Kupası masasıysa tur bilgisi, değilse boş.
  Map<String, dynamic> get _cup => _map(_state['cup']);
  bool _autoFilled = false;
  bool _autoStarted = false;
  final TableFxController _fx = TableFxController();
  Timer? _clock;
  bool _loading = true;
  bool _busy = false;
  bool _online = false;
  // Sohbet paneli açıkken yeni mesajları canlı göstermek için.
  final ValueNotifier<int> _chatTick = ValueNotifier<int>(0);
  String _lastChatTickId = '';
  // Bağlantı koptuğu an (ms). 0 = bağlı. Yeniden bağlanma kartı buna bakar.
  int _offlineSinceMs = 0;
  NetCause _netCause = NetCause.unknown;
  bool _probingNet = false;
  bool _finishedLeaveScheduled = false;
  String _connection = 'BAĞLANIYOR';
  String _error = '';
  String? _selectedTileId;
  static const int _rackCols = 18;
  static const int _rackRows = 2;
  static const int _rackSlotCount = _rackCols * _rackRows;

  final GlobalKey _surfaceKey = GlobalKey();
  final GlobalKey _rackKey = GlobalKey();
  final List<String?> _rackSlots = List<String?>.filled(_rackSlotCount, null);
  final List<GlobalKey> _rackSlotKeys =
      List<GlobalKey>.generate(_rackSlotCount, (_) => GlobalKey());
  final Set<String> _rackGroupStarts = <String>{};
  // Yardımsız modda gerçek okey basılı tutulup arka yüzüne çevrilebilir.
  // İsim eski sürümden kalma; sette bulunması artık 'kapalı' anlamına gelir.
  final Set<String> _revealedJokerIds = <String>{};
  List<String> _longPressRackGroupIds = const <String>[];
  Offset? _longPressStartGlobal;
  Offset _longPressRackGroupDelta = Offset.zero;
  bool _longPressRackGroupMoved = false;
  String? _rackHandKey;
  bool _rackManuallyEdited = false;
  String? _draggingRackId;
  String? _rackDropPulseId;
  // Desteden okey çekilince ıstakadaki taşın etrafında altın ışık.
  String? _okeyGlowId;
  bool _okeyGlowGold = true;
  String? _lastRackTapId;
  int _lastRackTapMs = 0;
  final ValueNotifier<int> _nowMsNotifier =
      ValueNotifier<int>(DateTime.now().millisecondsSinceEpoch);
  int _seenEventSequence = 0;
  String _lastStateRevision = '';
  String _eventText = '';
  String _eventType = '';
  String? _shownRoundKey;
  String? _seenChatId;
  String? _seenReactionId;
  String _giftText = '';
  String _giftKind = '';
  int? _giftFromSeat;
  int? _giftToSeat;
  String? _giftEventId;
  int? _impactSeat;
  final Map<int, GlobalKey> _avatarKeys = {};
  // Bekleme odasındaki koltuk avatarları (hediye oraya uçsun diye ayrı anahtar).
  final Map<int, GlobalKey> _waitingAvatarKeys = {};
  bool _reactionsPrimed = false;
  int _canakSeenAt = -1;
  Map<String, dynamic>? _canakBreak;
  // El bitti anı: kazanan avatarı + konfeti (sonuç penceresinden önce ~1,5 sn).
  (Map<String, dynamic>, String)? _roundBurst;
  bool _quickOpen = false;
  // Okey / açılış eşiği "hissetme" anı (yalnız bende).
  ({Map<String, dynamic> tile, String title, String subtitle, bool gold, VoidCallback done})? _feel;
  String? _feelThresholdHand;
  String? _canOpenFlash;
  final Set<String> _peekJokerIds = <String>{};
  List<List<Map<String, dynamic>>> _lastLocalSeriesGroups = const [];
  String _impactKind = '';
  String? _impactEventId;
  int? _rageSeat;
  String? _rageEventKey;
  final Map<int, String> _chatBubbles = <int, String>{};
  final Map<int, String> _chatBubbleIds = <int, String>{};
  int _lastTurnSeat = -1;
  int _turnCueSeq = 0;
  bool _showTurnCue = false;
  int _turnStartedAtMs = 0;
  bool _turnReminded = false;
  int _turboFxSeq = 0;
  int _turboFxCount = 1;
  int _lastWarningSecond = -1;
  int _timeoutRefreshDeadline = 0;
  int _drawRevealSeq = 0;
  Map<String, dynamic>? _drawRevealTile;
  // ───── Yumuşak taş hareketi: uçuşlar, ıstakada yer açma, dizilme ─────
  final GlobalKey _fxLayerKey = GlobalKey();
  // Istaka sürüklemesi yalnız ıstakayı yeniden çizer (bütün masa değil): yağ gibi akış.
  final ValueNotifier<int> _rackTick = ValueNotifier<int>(0);
  // Sürüklenen taş ve üzerinde gezilen yuva: yalnız ilgili küçük parçalar
  // yeniden çizilir; masa ve ıstaka sürükleme boyunca hiç kurulmaz.
  final ValueNotifier<String?> _dragIdN = ValueNotifier<String?>(null);
  final ValueNotifier<int> _hoverSlotN = ValueNotifier<int>(-1);
  List<Rect>? _rackDragRects;
  /// Sürüklerken canlı yer açma. Sahip kararı (14.12, 101 Okey Plus videosu):
  /// KAPALI — sürüklerken hiçbir komşu kıpırdamaz, hedefte iz yoktur.
  static const bool _rackLiveShift = false;
  /// Bir sonraki ıstaka değişiminin kayma süresi (null = mesafeye göre).
  /// Sürükle-bırakta ~40 ms: taş bir karede yerine oturur.
  int? _rackFlipMsNext;
  int? _rackFlipMs;
  Timer? _pendingTapMove;
  /// Sürüklenen taş parmağın üstüne kalkar: parmak taşın alt kenarında durur,
  /// rakam görünür kalır. Hedef yuva parmağa değil kalkan taşın merkezine göre seçilir.
  static const double _rackLiftAnchor = .92;
  Size? _dragTileSize;
  final ValueNotifier<({Map<String, int> slots, int target})> _rackPreviewN =
      ValueNotifier<({Map<String, int> slots, int target})>((slots: const <String, int>{}, target: -1));
  final List<_TileFlight> _flights = <_TileFlight>[];
  int _flightSeq = 0;
  final Set<String> _flyHidden = <String>{};
  // Gizlenme zamanı: uçuş herhangi bir nedenle inmezse taş en geç 2,5 sn sonra görünür.
  final Map<String, int> _flyHiddenAt = <String, int>{};
  final Set<String> _flipInIds = <String>{};
  final Set<String> _flownDiscardIds = <String>{};
  // Attığımız taş, sunucu onaylayana kadar yığında yerel olarak durur (boş çerçeve/ikinci kopya yok).
  Map<String, dynamic>? _myOptimisticDiscard;

  /// Sunucunun onayladığı son atışım. Onaydan sonra yerde ne olduğunu yalnız
  /// sunucu söyler: rakip taşı hemen alırsa kopyası 3 sn yerde kalıyordu.
  String _confirmedDiscardId = '';
  /// "Taşını aldı" işareti (koltuk → taş).
  final Map<int, Map<String, dynamic>> _takenBadges = <int, Map<String, dynamic>>{};
  final Map<int, GlobalKey> _discardKeys = <int, GlobalKey>{};
  final GlobalKey _deckKey = GlobalKey();
  final GlobalKey _seriZoneKey = GlobalKey();
  final GlobalKey _ciftZoneKey = GlobalKey();
  Map<String, Offset> _rackFlip = const <String, Offset>{};
  int _rackFlipSeq = 0;
  double _rackTileW = 0, _rackTileH = 0;
  final Map<int, String> _incomingDiscard = <int, String>{};
  (int, String, Map<String, (Rect, Map<String, dynamic>)>)? _meldSnap;
  final bool _drawRevealHot = false;
  String? _openingSplashKey;
  int _openingSplashSeat = -1;
  String _openingSplashMode = '';
  int _openingSplashValue = 0;
  int _lastIntroUntilMs = 0;
  int _lastIntroCountdown = -1;
  int _dealSequence = 0;
  bool _dealAnimating = false;
  bool _autoRematchScheduled = false;
  String? _playedMusicKitRoundKey;
  String _activeSoundPack = 'sound_classic';
  final Map<int,String> _penaltyBadges=<int,String>{};
  final Map<int, _StuckGift> _stuckGifts = <int, _StuckGift>{};
  /// Sunucu güncellemesi gelmeden izin hemen görünmesi için: koltuk → (hediye → bitiş sn).
  final Map<int, Map<String, int>> _localTraces = <int, Map<String, int>>{};
  final Map<String, int> _giftCooldownUntil = <String, int>{};
  String? _giftId;
  _BigGift? _bigGift;
  late bool _soundEnabled;
  late bool _musicEnabled;
  late bool _ambienceEnabled;
  late bool _radioEnabled;
  late String _tableRadioStation;
  late bool _vibrationEnabled;
  late double _sfxVolume;
  late double _radioVolume;
  OkeyXNowPlaying _radioNowPlaying = const OkeyXNowPlaying('', '');
  late double _ambienceVolume;
  late String _rackSize;
  late bool _bigNumbersLocal;
  OkeyXLiveFeatures _liveFeatures = const OkeyXLiveFeatures();
  VoiceChatService? _voiceChat;
  bool _voiceEnabled = false;
  bool _voiceMicOn = false;
  int _micPulse = 0;
  String? _voiceInvite;
  bool _voiceAutoTried = false;
  bool _voiceBusy = false;
  final Set<String> _voiceMutedPlayers = <String>{};
  Set<String> _voiceSpeakingPlayers = <String>{};
  int _fidgetTicks = 0;
  bool _fidgetCoinFace = false;

  /// Uygulama arka plandan dönünce masayı hemen yenile ve soketi yeniden kur
  /// (telefon uyku/ağ değişimi sonrası el ve sıra bilgisi doğru gelsin).
  DateTime? _backgroundAt;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      _backgroundAt ??= DateTime.now();
      return;
    }
    if (state == AppLifecycleState.resumed && mounted) {
      final away = _backgroundAt == null ? Duration.zero : DateTime.now().difference(_backgroundAt!);
      _backgroundAt = null;
      // Arka planda biriken uçuş/animasyon kalıntıları temizlenir; masa sunucudaki
      // gerçek durumdan yeniden çizilir (taş görünmez kalmasın).
      if (away > const Duration(seconds: 2)) {
        setState(() {
          _flights.clear();
          _flyHidden.clear();
          _flyHiddenAt.clear();
          _myOptimisticDiscard = null;
        });
      }
      unawaited(_api.resumeFromBackground(away));
    }
  }

  @override
  void didUpdateWidget(covariant TableScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Yalnız görsel testler: yeni örnek durum, sunucudan gelmiş gibi işlenir.
    final debugState = widget.debugState;
    if (debugState != null && !identical(debugState, oldWidget.debugState)) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _receiveState(debugState));
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_loadAutoReady());
    _soundEnabled = widget.preferences.soundEnabled;
    _musicEnabled = widget.preferences.musicEnabled;
    _ambienceEnabled = widget.preferences.tableAmbienceEnabled;
    _radioEnabled = widget.preferences.radioEnabled;
    _tableRadioStation = widget.preferences.radioStation;
    _vibrationEnabled = widget.preferences.vibrationEnabled;
    _sfxVolume = widget.preferences.sfxVolume;
    _radioVolume = widget.preferences.radioVolume;
    _ambienceVolume = widget.preferences.ambienceVolume;
    Future<void>.delayed(const Duration(milliseconds: 1200), () => unawaited(GiftArt.warmUp()));
    Future<void>.delayed(const Duration(milliseconds: 400), CosmeticFx.warmUp);
    Future<void>.delayed(const Duration(milliseconds: 2500), () => unawaited(GameAudio.prewarmGifts()));
    _rackSize = widget.preferences.rackSize;
    _bigNumbersLocal = widget.preferences.bigTileNumbers;
    unawaited(_initTableAudio());
    _api = GameApiClient(
      profile: widget.profile,
      onState: _receiveState,
      initialSession: widget.initialSession,
      onKicked: (code) {
        if (!mounted) return;
        unawaited(_onKicked(code));
      },
      onConnection: (online, message) {
        if (!mounted) return;
        final wasOnline = _online;
        setState(() {
          _online = online;
          _connection = message;
          if (!online && _offlineSinceMs == 0) _offlineSinceMs = DateTime.now().millisecondsSinceEpoch;
          if (online && message.startsWith('CANLI')) {
            _offlineSinceMs = 0;
            _netCause = NetCause.unknown;
          }
        });
        if (!online && wasOnline) _diagnoseNet();
      },
    );
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final now = DateTime.now().millisecondsSinceEpoch;
      _nowMsNotifier.value = now;
      final introUntil = _integer(_state['intro_until_ms']);
      final introLeft = introUntil > now ? ((introUntil - now) / 1000).ceil().clamp(1, 5).toInt() : 0;
      if (introLeft > 0 && introLeft != _lastIntroCountdown) {
        _lastIntroCountdown = introLeft;
        unawaited(GameAudio.sfx('countdown', enabled: _soundEnabled, volume: .58));
        if (_vibrationEnabled && introLeft <= 3) unawaited(Buzz.light());
      } else if (introLeft == 0) {
        _lastIntroCountdown = -1;
      }
      final left = _secondsLeftAt(now);
      // Sıra sendeyken 10 sn hamle yapmazsan "SIRA SENDE" tekrar belirir,
      // ses ve titreşimle hatırlatılır (dalgınlıkta sıra kaçmasın).
      if (_myTurn && _state['started'] == true && !_introActive && _turnStartedAtMs > 0 && now - _turnStartedAtMs > 10000 && !_turnReminded && left > 5) {
        _turnReminded = true;
        final cue = ++_turnCueSeq;
        if (mounted) setState(() => _showTurnCue = true);
        unawaited(GameAudio.sfx('turn', enabled: _soundEnabled, volume: 1));
        if (_vibrationEnabled) unawaited(Buzz.heavy());
        Future<void>.delayed(const Duration(milliseconds: 2200), () {
          if (mounted && cue == _turnCueSeq) setState(() => _showTurnCue = false);
        });
      }
      if (_myTurn && left > 0 && left <= 5 && _lastWarningSecond != left) {
        _lastWarningSecond = left;
        unawaited(GameAudio.sfx('warning', enabled: _soundEnabled, volume: .56));
        if (_vibrationEnabled) {
          unawaited(Buzz.medium());
        }
      } else if (!_myTurn || left > 5) {
        _lastWarningSecond = -1;
      }
      // Süre doldu: sayaç 0'da kalmasın, sunucunun otomatik taş atmasını hemen çek.
      if (_myTurn && _state['started'] == true && !_introActive && left <= 0) {
        final deadline = _integer(_state['turn_deadline_ms']);
        if (deadline > 0 && deadline != _timeoutRefreshDeadline) {
          _timeoutRefreshDeadline = deadline;
          unawaited(_api.refresh());
        }
      }
    });
    unawaited(_start());
    Future<void>.delayed(const Duration(milliseconds: 1200), () {
      if (mounted) unawaited(GameAudio.prewarm());
    });
  }

  @override
  void dispose() {
    _rackTick.dispose();
    _dragIdN.dispose();
    _hoverSlotN.dispose();
    _rackPreviewN.dispose();
    _pendingTapMove?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _clock?.cancel();
    _nowMsNotifier.dispose();
    _chatTick.dispose();
    unawaited(_api.dispose());
    unawaited(_voiceChat?.dispose());
    unawaited(GameAudio.setVoiceDucked(false));
    unawaited(GameAudio.stopAmbience());
    // Yalnız masanın açtığı radyo kapanır; lobiye dönüşte lobi kendi radyosunu açar.
    unawaited(GameAudio.stopRadio(owner: 'table'));
    super.dispose();
  }

  Iterable<String> _voicePeerIds([Map<String,dynamic>? snapshot]) {
    final source = snapshot ?? _state;
    return _list(source['players'])
        .map(_map)
        .where((p) => p['bot'] != true && p['connected'] != false)
        .map((p) => '${p['player_id'] ?? ''}'.trim())
        .where((id) => id.isNotEmpty && id != widget.profile.userId);
  }

  late final LobbyApiClient _voiceApi = LobbyApiClient(widget.profile);

  VoiceChatService _ensureVoice(String roomId) {
    final existing = _voiceChat;
    if (existing != null) return existing;
    final created = _createVoice(roomId);
    _voiceChat = created;
    // TURN bilgisini hemen iste: eşler kurulmadan önce hazır olsun.
    unawaited(() async {
      try {
        final ice = await _voiceApi.voiceIce().timeout(const Duration(seconds: 6));
        created.setIceServers(ice);
      } catch (_) {
        created.setIceServers(const []);
      }
    }());
    return created;
  }

  VoiceChatService _createVoice(String roomId) => VoiceChatService(
        client: Supabase.instance.client,
        sendSignal: (to, data) async {
          await _voiceApi.voiceSignal(roomId, to: to, data: data);
        },
        sendSignalBatch: (to, data) =>
            _voiceApi.voiceSignalBatch(roomId, to: to, data: data),
        roomId: roomId,
        playerId: widget.profile.userId,
        onSpeakingChanged: (speaking) {
          if (!mounted) return;
          setState(() => _voiceSpeakingPlayers = speaking);
          unawaited(GameAudio.setVoiceDucked(speaking.any((id) => id != widget.profile.userId)));
        },
        onError: (message) {
          if (mounted) _tableNotice(message);
        },
        onRemoteMic: (from) {
          if (!mounted || _voiceEnabled) return;
          final p = _list(_state['players']).map(_map).firstWhere((x) => '${x['player_id']}' == from, orElse: () => const <String, dynamic>{});
          // Biri mikrofonu açınca masa OTOMATİK dinlenir (mikrofon izni gerekmez).
          // Eskiden yalnız 8 sn'lik "DİNLE" daveti çıkıyordu; basmayan hiç duymuyordu.
          unawaited(_autoListen(roomId, '${p['name'] ?? 'Bir oyuncu'}'));
        },
        reportDiag: (diag) async {
          try { await _voiceApi.voiceDiag(roomId, diag); } catch (_) {}
        },
      );

  Future<void> _autoListen(String roomId, String who) async {
    if (_voiceEnabled || _voiceBusy) return;
    _voiceBusy = true;
    try {
      final voice = _ensureVoice(roomId);
      await voice.waitForIce();
      await voice.join(_voicePeerIds()).timeout(const Duration(seconds: 10));
      _voiceEnabled = true;
      if (mounted) _tableNotice('$who konuşuyor • masa sesi açıldı');
    } catch (_) {
      if (mounted) setState(() => _voiceInvite = who);
    } finally {
      _voiceBusy = false;
      if (mounted) setState(() {});
    }
  }

  /// Dinlemeden önce yalnızca kanalı izle: biri mikrofon açarsa "dinle" daveti çıkar.
  Future<void> _autoJoinVoice() async {
    if (_voiceEnabled || _voiceBusy || _voiceAutoTried) return;
    final roomId = '${_state['room_id'] ?? _api.roomId ?? ''}'.trim();
    if (roomId.isEmpty) return;
    _voiceAutoTried = true;
    try {
      await _ensureVoice(roomId).watch();
    } catch (_) {}
  }

  /// Dokun: mikrofonu aç/kapat. Basılı tut: bas-konuş.
  Future<void> _toggleVoice({bool? talk}) async {
    if (_voiceBusy) return;
    final roomId = '${_state['room_id'] ?? _api.roomId ?? ''}'.trim();
    if (roomId.isEmpty) {
      _tableNotice('Sesli sohbet için önce masaya bağlan.');
      return;
    }
    setState(() => _voiceBusy = true);
    try {
      final voice = _ensureVoice(roomId);
      await voice.waitForIce();
      if (!voice.joined) {
        // Bağlantı takılırsa düğme sonsuza dek kilitli kalmasın.
        await voice.join(_voicePeerIds()).timeout(const Duration(seconds: 10));
        _voiceEnabled = true;
      }
      final next = talk ?? !_voiceMicOn;
      await voice.setMic(next).timeout(const Duration(seconds: 6));
      if (!mounted) return;
      setState(() => _voiceMicOn = next);
      try { await LobbyApiClient(widget.profile).setVoice(enabled: next); } catch (_) {}
      if (talk == null) _tableNotice(next ? 'Mikrofon açık. Herkes seni duyuyor.' : 'Mikrofon kapalı. Masayı dinlemeye devam ediyorsun.');
      if (_vibrationEnabled) unawaited(Buzz.light());
    } catch (_) {
      if (mounted) _tableNotice('Mikrofon izni verilmedi veya sesli sohbet başlatılamadı.');
    } finally {
      if (mounted) setState(() => _voiceBusy = false);
    }
  }

  Future<void> _syncVoicePeers(Map<String,dynamic> snapshot) async {
    if (!_voiceEnabled) return;
    try { await _voiceChat?.syncPeers(_voicePeerIds(snapshot)); } catch (_) {}
  }

  Future<void> _toggleVoiceMute(String targetId, String name) async {
    if (targetId.isEmpty) return;
    final muted = !_voiceMutedPlayers.contains(targetId);
    if (muted) {
      _voiceMutedPlayers.add(targetId);
    } else {
      _voiceMutedPlayers.remove(targetId);
    }
    if (mounted) setState(() {});
    try { await _voiceChat?.setMuted(targetId, muted); } catch (_) {}
    try { await LobbyApiClient(widget.profile).setVoice(mutePlayerId:targetId, muted:muted); } catch (_) {}
    _tableNotice(muted ? '$name sesi kapatıldı.' : '$name sesi açıldı.');
  }

  // ═══════════════════════ KAHVEHANE MASA DÜZENİ ═══════════════════════
  // Tüm konumlar onaylanan taslağın 1000×450 çerçevesinden ölçeklenir
  // (bkz. _Frame). Böylece telefon, katlanabilir ve tablette aynı düzen korunur.

  bool get _bigNumbers => _bigNumbersLocal;
  /// Hediye ve kozmetik (giriş/bitiş) efektleri: yalnız "Animasyonlar: SADE"
  /// ya da "Hediye animasyonları" kapalıyken sadeleşir. "Düşük cihaz modu"
  /// bunları KAPATMAZ (yalnız dağıtma/ışık gibi ağır efektleri kapatır).
  bool get _reducedFx => _reducedMotion || !widget.preferences.giftAnimations;

  String? _avatarUrlOf(Map<String, dynamic> player) {
    final seat = _integer(player['seat'], fallback: -9);
    final own = seat == _viewerSeat ? (widget.profile.avatarUrl ?? '') : '';
    final url = own.isNotEmpty ? own : '${player['avatar_url'] ?? ''}'.trim();
    return url.isEmpty || url == 'null' ? null : url;
  }

  /// Koltuktaki canlı karakterin ve evcil dostun o anki tepkisi: sırası gelen
  /// düşünür, kazanan kutlar, kaybeden üzülür, açmış olan keyiflidir.
  (CharMood, PetEvent) _seatMood(int seat, Map<String, dynamic> player) {
    // Hediye tepkisi önce gelir: yumruk/domates gibi atılanlarda acıyla sarsılır,
    // çiçek/ikram gibi güzel hediyelerde sevinir. Süre hediye ulaşınca başlar.
    final hit = _seatHits[seat];
    if (hit != null) {
      final passed = DateTime.now().millisecondsSinceEpoch - hit.$1;
      if (passed < hit.$4 + giftReactionHoldMs) return giftReactionAt(hit.$2, passed, hit.$4);
    }
    final phase = '${_state['phase']}';
    if (phase == 'finished' && _state['started'] == true) {
      final settlement = _map(_state['settlement']);
      final winners = _list(settlement['winner_seats']).map((e) => _integer(e)).toSet();
      final ws = _integer(settlement['winner_seat'], fallback: _integer(_state['winner_seat'], fallback: -1));
      if (ws < 0 && winners.isEmpty) return (CharMood.idle, PetEvent.none);
      return seat == ws || winners.contains(seat) ? (CharMood.celebrate, PetEvent.win) : (CharMood.sad, PetEvent.lose);
    }
    if (_isSeatActive(seat)) return (CharMood.think, PetEvent.turn);
    if (player['opened'] == true) return (CharMood.happy, PetEvent.none);
    return (CharMood.idle, PetEvent.none);
  }

  Widget? _cosmeticIcon(String id, double size, {CharMood mood = CharMood.idle, Object? moodKey}) => isLiveCharacter(id)
      ? LiveCharacter(id: id, size: size, mood: mood, moodKey: moodKey, reduced: _reducedFx)
      : switch (id) {
        'avatar_fox' => Icon(Icons.pets_rounded, size: size * .52, color: const Color(0xFFFFD17A)),
        'avatar_samurai' => Icon(Icons.shield_rounded, size: size * .52, color: const Color(0xFFE5E9F4)),
        'avatar_cat' => Icon(Icons.pets_rounded, size: size * .52, color: const Color(0xFFFFF1C7)),
        'avatar_phoenix' => Icon(Icons.local_fire_department_rounded, size: size * .55, color: const Color(0xFFFFB36B)),
        _ => storeArt(id) != null && id.startsWith('avatar_') ? ClipOval(child: Image.asset(storeArt(id)!, width: size, height: size, fit: BoxFit.cover)) : null,
      };

  Widget _gameSurface() => LayoutBuilder(
        builder: (context, constraints) {
          final f = _Frame(constraints.maxWidth, constraints.maxHeight);
          // Istakanın üst kenarı (Okey Plus oranında daha alçak ıstaka): açılış
          // çubuğu hemen üstüne iner, seri/çift alanları açılan yer kadar uzar.
          final rackTopY = f.h - f.y(12) - (f.w - 2 * _rackInset(f)) / RealRackGeometry.aspect;
          final openBarTop = math.max(f.y(245), rackTopY - f.y(51));
          final zoneH = math.max(f.y(180), openBarTop - f.y(65));
          final phase = '${_state['phase']}';
          final started = _state['started'] == true;
          final canTakeLeft = _canMove && phase == 'draw';
          final hint = _leftHint();
          final gap = f.s(8);
          return Stack(
            key: _surfaceKey,
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(child: RepaintBoundary(child: OkxFelt(theme: _feltTheme, photo: true))),
              Positioned.fill(child: TableWoodEdge(thickness: f.s(6.5), radius: f.s(22))),
              // Üst çubuk
              // Üst bilgi şeridi karşıdaki oyuncunun avatarına binmesin: genişlik sınırlı, gerekirse küçülür.
              Positioned(left: f.x(24), top: f.y(15), child: ConstrainedBox(constraints: BoxConstraints(maxWidth: f.x(f.w < 700 ? 292 : 322)), child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: _stakeHud(f)))),
              // Turbo: masaya yeni işlenen her yıldızlı taş için bir yıldız,
              // seri alanından çarpana uçar ve ×N rozeti büyüyerek güncellenir.
              if (_turboFxSeq > 0)
                for (var k = 0; k < _turboFxCount.clamp(1, 6); k++)
                  TweenAnimationBuilder<double>(
                    key: ValueKey('turbo-star-fly-$_turboFxSeq-$k'),
                    tween: Tween(begin: 0.0, end: 1.0),
                    duration: Duration(milliseconds: 820 + k * 140),
                    curve: Curves.easeInOutCubic,
                    builder: (context, raw, child) {
                      final delay = k * 140 / (820 + k * 140);
                      final progress = ((raw - delay) / (1 - delay)).clamp(0.0, 1.0).toDouble();
                      if (progress <= 0 || progress >= 1) return const SizedBox.shrink();
                      final sx = f.x(400 + k * 24), sy = f.y(150);
                      final ex = f.x(112), ey = f.y(14);
                      final x = sx + (ex - sx) * progress;
                      final y = sy + (ey - sy) * progress - math.sin(progress * math.pi) * f.y(60);
                      return Positioned(left: x - 22, top: y - 22, child: Transform.rotate(angle: progress * math.pi * 1.2, child: Transform.scale(scale: .8 + .7 * math.sin(progress * math.pi), child: CustomPaint(size: const Size(44, 44), painter: _GlowStarPainter(progress)))));
                    },
                  ),
              // Varışta çarpan rozetinin üstünde "+N" yükselir.
              if (_turboFxSeq > 0)
                TweenAnimationBuilder<double>(
                  key: ValueKey('turbo-plus-$_turboFxSeq'),
                  tween: Tween(begin: 0.0, end: 1.0),
                  duration: Duration(milliseconds: 1500 + _turboFxCount.clamp(1, 6) * 140),
                  builder: (context, raw, _) {
                    final q = ((raw - .55) / .45).clamp(0.0, 1.0);
                    if (q <= 0 || q >= 1) return const SizedBox.shrink();
                    return Positioned(left: f.x(150), top: f.y(30) - q * f.y(26), child: Opacity(opacity: (1 - q).clamp(0.0, 1.0), child: Transform.scale(scale: .8 + .5 * Curves.easeOutBack.transform(q.clamp(0, 1)), child: Text('+$_turboFxCount', style: const TextStyle(fontFamily: OkeyXFonts.number, fontSize: 24, color: Color(0xFFFFE27A), shadows: [Shadow(color: Color(0xFFFF9A2E), blurRadius: 14), Shadow(color: Colors.black54, blurRadius: 3, offset: Offset(0, 2))])))));
                  },
                ),
              Positioned(
                right: f.x(22),
                top: f.y(14),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  _roundIcon(Icons.card_giftcard_rounded, _state['gifts_enabled'] == false ? null : () => unawaited(_openGiftPicker()), f, color: const Color(0xFFFFC75A)),
                  SizedBox(width: gap),
                  Stack(clipBehavior: Clip.none, children: [
                    _roundIcon(Icons.chat_bubble_rounded, _state['chat_enabled'] == false ? null : () => unawaited(_showChatPanel()), f),
                    if (_list(_state['chat']).map(_map).any((e) => '${e['kind']}' != 'gift'))
                      const Positioned(right: 1, top: 1, child: CircleAvatar(radius: 4, backgroundColor: OkeyXColors.cyan)),
                  ]),
                  SizedBox(width: gap * 2),
                  _pingIcon(f),
                  SizedBox(width: gap),
                  // Menü: puan tablosu, ayarlar, masadan çık (üst çubuk sadeleşir).
                  _roundIcon(Icons.menu_rounded, () => unawaited(_showSideMenu()), f),
                ]),
              ),
              // Seri ve çift alanları (ıstaka genişliğinde, ıstakaya kadar)
              // Sahip kararı 14.12 (akşam): seri alanı geniş solda, çift alanı dar
              // sağda, oran SABİT. İki alandaki taşlar aynı boyda: kalabalık alan
              // küçülürse diğeri de aynı boya iner, pano tek parça düzgün görünür.
              ...(() {
                final startTw = f.s(24).clamp(14.0, 28.0).toDouble();
                double twOf(List<Map<String, dynamic>> ms, double w) => ms.isEmpty
                    ? startTw
                    : fitMeldFlow([for (final m in ms) math.max(1, _list(m['tiles']).length)], width: w - 16, height: zoneH - 18, startTw: startTw, minTw: 4).tw;
                _boardTw = _isDuz ? startTw : math.min(twOf(_meldsOf(pairs: false), f.x(386)), twOf(_meldsOf(pairs: true), f.x(156)));
                return [
                  Positioned(left: f.x(214), top: f.y(60), width: f.x(386), height: zoneH, child: RepaintBoundary(child: _seriZone(f))),
                  Positioned(left: f.x(608), top: f.y(60), width: f.x(156), height: zoneH, child: RepaintBoundary(child: _ciftZone(f))),
                ];
              })(),
              // Deste ve gösterge
              Positioned(left: f.x(770), top: f.y(64), width: f.x(46), child: _deckColumn(f)),
              // Turn guidance is conveyed by the active stock/discard hit target;
              // avoid floating text pills that cover tiles or player controls.
              ..._opponents(f),
              // Atılan taşlar: her oyuncunun kendi sağında; dört köşe masanın
              // ortasına göre simetrik (138 ↔ 862).
              _positionedDiscard(_relativeSeat(2), f, cx: 138, cy: 107),
              _positionedDiscard(_relativeSeat(1), f, cx: 862, cy: 107),
              _positionedDiscard(_relativeSeat(3), f, cx: 138, cy: 262, canTake: canTakeLeft),
              _positionedDiscard(_viewerSeat, f, cx: 862, cy: 262),
              // Açılış çubuğu / soldan alma ipucu
              if (started)
                Positioned(
                  left: f.x(214),
                  top: openBarTop,
                  width: f.x(572),
                  height: f.y(47),
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 180),
                    child: KeyedSubtree(
                      key: ValueKey('openbar-${hint == null ? 'plain' : hint['tile_id']}'),
                      // Taş sürükleyince ıstaka yalnız _rackTick ile yenilenir;
                      // sayaç da onu dinler, per bozulunca/kurulunca anında değişir.
                      child: ValueListenableBuilder<int>(
                        valueListenable: _rackTick,
                        builder: (context, _, __) => _openBar(f, leftHint: hint),
                      ),
                    ),
                  ),
                ),
              // Istaka: 101 Plus düzeni — neredeyse tam genişlik, düz önden.
              // Istaka boyutu ayarı: küçük / normal / büyük (taşlar ıstakayla büyür).
              Positioned(left: _rackInset(f), right: _rackInset(f), bottom: f.y(12), child: RepaintBoundary(child: AspectRatio(aspectRatio: RealRackGeometry.aspect, child: ValueListenableBuilder<int>(valueListenable: _rackTick, builder: (_, __, ___) => _rack(f.k < .8))))),
              // Sıra sendeyken ıstakanın çevresinde sarı neon LED (ayrı katman).
              Positioned(
                left: _rackInset(f),
                right: _rackInset(f),
                bottom: f.y(12),
                child: IgnorePointer(
                  child: AspectRatio(
                    aspectRatio: RealRackGeometry.aspect,
                    child: Stack(clipBehavior: Clip.none, children: [
                      Positioned(left: -5, top: -5, right: -5, bottom: -5, child: NeonFrame(active: _myTurn && started && !_introActive && '${_state['phase']}' != 'finished', radius: 12, thickness: 2, color: const Color(0xFF5DF2A6), reduced: _reducedFx)),
                    ]),
                  ),
                ),
              ),
              // Sol sütun: ben (avatar + altın) ve ÇİFT DİZ
              Positioned(left: f.x(13), top: f.y(286), width: f.x(86), child: _meCompact(f)),
              // Yardımsız masada otomatik dizme düğmeleri yoktur (101 ve Klasik).
              if (_assisted)
              Positioned(
                left: f.x(13),
                bottom: f.y(13),
                width: _sideButtonWidth(f),
                height: f.y(76),
                child: _tallButton('ÇİFT', 'DİZ', Icons.copy_all_rounded, started ? () => _sortRackLocal(false) : null, f),
              ),
              // Sağ sütun: mikrofon + emoji ve SERİ DİZ
              Positioned(
                right: f.x(13),
                top: f.y(290),
                width: f.x(86),
                // Dar telefonda iki düğme sütundan taşmasın: gerekirse birlikte küçülür.
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    _voiceButton(f),
                    SizedBox(width: f.s(5)),
                    _roundIcon(Icons.emoji_emotions_rounded, _state['chat_enabled'] == false ? null : () => unawaited(_showChatPanel()), f),
                  ]),
                ),
              ),
              if (_assisted)
              Positioned(
                right: f.x(13),
                bottom: f.y(13),
                width: _sideButtonWidth(f),
                height: f.y(76),
                child: _tallButton('SERİ', 'DİZ', Icons.view_week_rounded, started ? () => _sortRackLocal(true) : null, f),
              ),
              // Hazır mesajlar: mikrofon + emoji sütununun hemen ÜSTÜNDE (sahip kararı:
              // ıstakanın sağ ucunu kapatmasın, ıstakanın tamamı taşlara kalsın).
              if (_state['chat_enabled'] != false && started) ...[
                Positioned(
                  right: f.x(13),
                  width: f.x(86),
                  top: f.y(290) - f.s(34).clamp(30.0, 48.0) - 8,
                  child: Center(child: _quickToggle()),
                ),
                // Liste düğmenin ÜSTÜNE doğru açılır: ekranın altından taşmaz.
                if (_quickOpen)
                  Positioned(
                    right: f.x(13),
                    bottom: f.y(450 - 290) + f.s(34).clamp(30.0, 48.0) + 14,
                    child: _quickList(),
                  ),
              ],
              ..._chatBubbleWidgets(f),
            ],
          );
        },
      );

  static const _quickLines = ['Hadi 🙂', 'Güzel hamle 👏', 'Şanslıydın 🍀', 'Bol şans!', 'İyi oyun 🤝'];

  Widget _quickPill(String text, VoidCallback onTap, {bool main = false}) => GestureDetector(
        onTap: onTap,
        child: Container(
          margin: const EdgeInsets.only(top: 4),
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
          decoration: BoxDecoration(
            color: main ? const Color(0xF20C1322) : const Color(0xF50A101E),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: main ? const Color(0xFFD2A050) : const Color(0x80D2A050), width: 1.3),
            boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 6, offset: Offset(0, 2))],
          ),
          child: Text(text, style: TextStyle(fontSize: main ? 11 : 10.5, fontWeight: FontWeight.w800, color: OkeyXColors.cream)),
        ),
      );

  Widget _quickToggle() => _quickPill(_quickOpen ? '✕' : '💬', () => setState(() => _quickOpen = !_quickOpen), main: true);

  Widget _quickList() => Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
        for (final line in _quickLines)
          _quickPill(line, () {
            setState(() => _quickOpen = false);
            unawaited(_sendChat('quick', line));
          }),
      ]);

  static const _hudText = TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: .4, color: OkeyXColors.cream);

  Widget _stakeHud(_Frame f) {
    final stake = _integer(_state['entry_fee']);
    final x = _integer(_state['multiplier']).clamp(1, 99);
    final variant = _isDuz ? 'KLASİK OKEY' : (_state['variant'] == 'fold' ? '101 KATLAMALI' : '101 KATLAMASIZ');
    final canak = _map(_state['canak']);
    final round = _integer(_state['round_index']);
    final maxRounds = _integer(_state['max_rounds']);
    Widget sep() => Container(width: 1, height: 12, margin: const EdgeInsets.symmetric(horizontal: 8), color: OkeyXColors.line2);
    return TablePlate(
      radius: 999,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      shadows: const [BoxShadow(color: Color(0x66000000), blurRadius: 10, offset: Offset(0, 4))],
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        const OkxCoin(size: 14),
        const SizedBox(width: 6),
        Text(_formatNumber(stake), style: _hudText),
        if (_state['turbo'] == true) ...[sep(), AnimatedSwitcher(duration: const Duration(milliseconds: 650), transitionBuilder: (child, animation) => FadeTransition(opacity: animation, child: ScaleTransition(scale: Tween<double>(begin: 2.1, end: 1).animate(CurvedAnimation(parent: animation, curve: Curves.elasticOut)), child: child)), child: Text(x > 1 ? 'TURBO ×$x' : 'TURBO', key: ValueKey('turbo-$x'), style: _hudText.copyWith(color: OkeyXColors.gold, fontSize: 13, fontWeight: FontWeight.w900)))],
        sep(),
        Text(variant, style: _hudText),
        // Tek dokunuşla el geçmişi (puan tablosu).
        if (maxRounds > 0) ...[sep(), GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => unawaited(_showScoreTable()), child: Row(mainAxisSize: MainAxisSize.min, children: [Text('EL ${math.max(1, round)}/$maxRounds', style: _hudText), const SizedBox(width: 3), const Icon(Icons.leaderboard_rounded, size: 13, color: OkeyXColors.gold)]))],
        if (canak['enabled'] == true) ...[sep(), _canakBadge()],
      ]),
    );
  }

  Widget _roundIcon(IconData icon, VoidCallback? onTap, _Frame f, {Color color = const Color(0xFFFFE9B0)}) {
    final size = f.s(34).clamp(30.0, 48.0).toDouble();
    return GestureDetector(
      onTap: onTap,
      child: TablePlate(
        radius: 999,
        width: size,
        height: size,
        padding: EdgeInsets.zero,
        shadows: const [BoxShadow(color: Color(0x66000000), blurRadius: 8, offset: Offset(0, 3))],
        child: Center(child: Icon(icon, size: size * .48, color: color)),
      ),
    );
  }

  Widget _squareButton(IconData icon, String label, VoidCallback? onTap, _Frame f, {bool active = false, bool small = false, bool dot = false}) {
    // Daha büyük ve okunur: yazı tam sığsın diye biraz geniş dikdörtgen.
    final s = f.s(small ? 44 : 50).clamp(40.0, 64.0).toDouble();
    return GestureDetector(
      onTap: onTap,
      child: Opacity(
        opacity: onTap == null ? .45 : 1,
        child: TablePlate(
          radius: 14,
          width: label.isEmpty ? s : s * 1.32,
          height: s,
          padding: EdgeInsets.zero,
          borderColor: active ? OkeyXColors.cyan : OkeyXColors.line2,
          shadows: const [BoxShadow(color: Color(0x73000000), blurRadius: 10, offset: Offset(0, 5))],
          child: Stack(clipBehavior: Clip.none, children: [
            Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(icon, size: s * (label.isEmpty ? .5 : .42), color: active ? OkeyXColors.cyan : const Color(0xFFFFE9B0)),
                if (label.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1, style: TextStyle(fontSize: s * .22, fontWeight: FontWeight.w900, letterSpacing: .3, color: OkeyXColors.cream))),
                  ),
                ],
              ]),
            ),
            if (dot) const Positioned(right: 5, top: 5, child: CircleAvatar(radius: 3.5, backgroundColor: OkeyXColors.cyan)),
          ]),
        ),
      ),
    );
  }

  /// Mikrofon: dokun = aç/kapat, basılı tut = bas-konuş. Konuşurken nabız gibi atar.
  Widget _voiceButton(_Frame f) {
    final talking = _voiceMicOn && _voiceSpeakingPlayers.contains(widget.profile.userId);
    return GestureDetector(
      onLongPressStart: _voiceBusy ? null : (_) => unawaited(_toggleVoice(talk: true)),
      onLongPressEnd: _voiceBusy ? null : (_) => unawaited(_toggleVoice(talk: false)),
      child: Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
        if (_voiceMicOn)
          // Nabız halkası yer kaplamaz (Positioned + ölçek): büyürken yandaki
          // düğmeleri itmez. Positioned doğrudan Stack'in çocuğu olmalı.
          Positioned.fill(
            child: IgnorePointer(
              child: TweenAnimationBuilder<double>(
                key: ValueKey('mic-pulse-$_micPulse'),
                tween: Tween(begin: 0, end: 1),
                duration: Duration(milliseconds: talking ? 700 : 1600),
                onEnd: () { if (mounted && _voiceMicOn) setState(() => _micPulse++); },
                builder: (context, v, _) => Transform.scale(
                  scale: 1 + .25 * v,
                  child: DecoratedBox(decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: OkeyXColors.mint.withValues(alpha: (1 - v) * .8), width: 2))),
                ),
              ),
            ),
          ),
        _squareButton(
          _voiceMicOn ? Icons.mic_rounded : Icons.mic_off_rounded,
          '',
          _voiceBusy ? null : () => unawaited(_toggleVoice()),
          f,
          active: _voiceMicOn,
          small: true,
        ),
      ]),
    );
  }

  // ───────────── Seri ve çift alanları ─────────────

  List<Map<String, dynamic>> _meldsOf({required bool pairs}) =>
      _list(_state['melds']).map(_map).where((m) => (m['kind'] == 'pair') == pairs).toList();

  Widget _zoneShell({required String label, required bool gold, required Widget child, bool board = false, bool grid = true}) => Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: DecoratedBox(
              // board: 101 Plus tarzı koyu lacivert pano, ince altın kenar.
              decoration: BoxDecoration(
                color: board ? null : const Color(0x33000F14),
                gradient: board ? const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xEB051627), Color(0xE6072036)]) : null,
                borderRadius: BorderRadius.circular(14),
                boxShadow: board ? const [BoxShadow(color: Color(0x59000000), blurRadius: 10, offset: Offset(0, 4))] : null,
              ),
            ),
          ),
          const Positioned.fill(child: GoldOutline(radius: 14)),
          // İnce ızgara (perlerin dizildiği düzenli alan hissi)
          // Perler varken ızgarayı per düzeni kendisi çizer (taşlarla hizalı).
          if (grid) const Positioned.fill(child: IgnorePointer(child: ClipRRect(borderRadius: BorderRadius.all(Radius.circular(14)), child: CustomPaint(painter: _ZoneGridPainter())))),
          Positioned.fill(child: Padding(padding: const EdgeInsets.fromLTRB(8, 12, 8, 6), child: child)),
          Positioned(
            left: 16,
            top: -10,
            child: TablePlate(
              radius: 9,
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 2.5),
              shadows: const [],
              child: Text(label, style: const TextStyle(fontSize: 10, height: 1.15, fontWeight: FontWeight.w800, letterSpacing: 1.1, color: Color(0xFFF6E7C6))),
            ),
          ),
        ],
      );

  // Dar alanda yazı harf harf kırılmasın: tek parça küçülür.
  Widget _zoneEmpty(String text) => Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: FittedBox(fit: BoxFit.scaleDown, child: Text(text, textAlign: TextAlign.center, softWrap: false, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Color(0x80FFECBE)))),
        ),
      );

  Widget _miniSeatAvatar(Map<String, dynamic> player, double size) {
    final name = '${player['name'] ?? '?'}';
    final url = _avatarUrlOf(player);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: const Color(0xFF101A2C),
        border: Border.all(color: const Color(0xFFC8963F), width: 1.2),
        image: url == null ? null : DecorationImage(image: NetworkImage(url), fit: BoxFit.cover),
      ),
      child: url == null ? Text(name.isEmpty ? '?' : name.substring(0, 1).toUpperCase(), style: TextStyle(fontSize: size * .5, fontWeight: FontWeight.w800, color: OkeyXColors.cream, fontFamily: OkeyXFonts.serif)) : null,
    );
  }

  Widget _ownerHeader(int seat, String text, {bool dim = false}) {
    final p = _playerAtSeat(seat);
    final name = seat == _viewerSeat ? 'SEN' : '${p['name'] ?? 'Oyuncu'}'.toUpperCase();
    return Padding(
      padding: const EdgeInsets.only(top: 3, bottom: 4),
      child: Opacity(
        opacity: dim ? .55 : 1,
        child: Row(children: [
          _miniSeatAvatar(p.isEmpty ? {'name': name, 'seat': seat} : p, 16),
          const SizedBox(width: 6),
          Flexible(child: Text('$name • $text', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, letterSpacing: .8, color: Color(0xB3FFECBE)))),
        ]),
      ),
    );
  }

  /// Perlerin önünde duran küçük oyuncu rozeti (avatar + puan).
  Widget _meldChip(Map<String, dynamic> meld, double tw) {
    final owner = _integer(meld['owner_seat']);
    final tiles = _list(meld['tiles']).map(_map).toList();
    final meldKey = '${meld['id'] ?? tiles.map((t) => t['id']).join('-')}';
    final meldId = '${meld['id'] ?? ''}';
    return Builder(builder: (targetContext) => DragTarget<String>(
      onWillAcceptWithDetails: (d) => meldId.isNotEmpty && !d.data.startsWith('__') && _myTurn && !_busy && _viewer['opened'] == true && '${_state['phase']}' == 'discard',
      onAcceptWithDetails: (d) {
        if (_vibrationEnabled) unawaited(Buzz.light());
        // Taş perin hangi ucuna / hangi taşın üstüne bırakıldı?
        // • Sol yarı → başa, sağ yarı → sona (okey de orada kalır).
        // • Masadaki okeyin TAM üstüne bırakılan gerçek taş → okeyi alır.
        final payload = <String, dynamic>{'tile_id': d.data, 'meld_id': meldId};
        final box = targetContext.findRenderObject();
        if (box is RenderBox && box.hasSize && tiles.isNotEmpty) {
          final size = _dragTileSize ?? Size(tw, tw * 1.4);
          final local = box.globalToLocal(d.offset + size.center(Offset.zero));
          payload['side'] = local.dx < box.size.width / 2 ? 'start' : 'end';
          final idx = ((local.dx - 4) / (tw + 1.5)).floor().clamp(0, tiles.length - 1);
          final dragged = _serverHand.firstWhere((t) => '${t['id']}' == d.data, orElse: () => const <String, dynamic>{});
          if (tiles[idx]['joker'] == true && dragged['joker'] != true) payload['swap'] = true;
        }
        unawaited(meld['kind'] == 'pair' ? _dropOnPairs(d.data, meldId) : _act('layoff', payload));
      },
      builder: (context, cand, _) => ValueListenableBuilder<String?>(
        valueListenable: _dragIdN,
        child: _meldChipBody(meld, tiles, owner, meldKey, tw),
        builder: (context, dragId, body) {
          // Taş tutulurken: bu taşın işlenebileceği perler yeşil parlar.
          final fits = dragId != null && meldId.isNotEmpty && _canLayoffHere(dragId, meld, tiles);
          final over = cand.isNotEmpty;
          return AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(9),
              border: Border.all(color: over ? const Color(0xFFFFD45A) : (fits ? const Color(0xFF5DF2A6) : Colors.transparent), width: 1.6),
              boxShadow: over
                  ? const [BoxShadow(color: Color(0xAAFFD45A), blurRadius: 14, spreadRadius: 1)]
                  : (fits ? const [BoxShadow(color: Color(0x885DF2A6), blurRadius: 12, spreadRadius: .5)] : null),
            ),
            child: body,
          );
        },
      ),
    ));
  }

  /// Okey taşının (gösterge +1) rengi ve sayısı.
  (String, int)? get _okeyFace {
    final ind = _map(_state['indicator']);
    if (ind.isEmpty) return null;
    final n = _integer(ind['n']);
    return ('${ind['c']}', n >= 13 ? 1 : n + 1);
  }

  /// İstemci ön kontrolü (yalnız ışık için; asıl karar sunucuda): sürüklenen taş
  /// bu perin başına/sonuna ya da (dörtlüye tamamlamak için) gruba eklenebilir mi?
  bool _canLayoffHere(String dragId, Map<String, dynamic> meld, List<Map<String, dynamic>> tiles) {
    if (!_myTurn || _viewer['opened'] != true || '${_state['phase']}' != 'discard' || dragId.startsWith('__')) return false;
    if (meld['pairs'] == true || '${meld['kind'] ?? meld['type'] ?? ''}'.contains('pair') || tiles.length < 3) return false;
    final t = _serverHand.firstWhere((x) => '${x['id']}' == dragId, orElse: () => const <String, dynamic>{});
    if (t.isEmpty) return false;
    if (t['joker'] == true) return true;
    var c = '${t['c']}', n = _integer(t['n']);
    if (t['fake'] == true) {
      final o = _okeyFace;
      if (o == null) return false;
      c = o.$1;
      n = o.$2;
    }
    (String, int)? face(Map<String, dynamic> x) {
      if (x['joker'] == true) return null;
      if (x['fake'] == true) return _okeyFace;
      return ('${x['c']}', _integer(x['n']));
    }
    final faces = tiles.map(face).toList();
    final known = faces.whereType<(String, int)>().toList();
    if (known.isEmpty) return false;
    final kind = '${meld['kind'] ?? ''}';
    final sameNumber = known.every((f) => f.$2 == known.first.$2);
    final sameColor = known.every((f) => f.$1 == known.first.$1);
    final isSet = kind == 'set' || (kind != 'run' && sameNumber && !sameColor);
    if (isSet) {
      // Grup (aynı sayı, farklı renk): en fazla 4 taş.
      return tiles.length < 4 && n == known.first.$2 && !known.any((f) => f.$1 == c);
    }
    if (!sameColor || c != known.first.$1) return false;
    // Seri: ilk bilinen taştan başlangıç değeri çıkarılır (okeyler aradaki boşlukları doldurur).
    final i = faces.indexWhere((f) => f != null);
    final start = faces[i]!.$2 - i;
    final end = start + tiles.length - 1;
    return (n == start - 1 && n >= 1) || (n == end + 1 && n <= 13);
  }

  /// Açmış (eş olmayan) bir rakip varsa masadaki okeyim alınabilir.
  bool get _okeyAtRisk => _list(_state['players']).map(_map).any((p) {
        final seat = _integer(p['seat'], fallback: -1);
        if (seat < 0 || seat == _viewerSeat || p['opened'] != true) return false;
        if (_state['team_mode'] == 'paired' && seat % 2 == _viewerSeat % 2) return false;
        return true;
      });

  Widget _meldChipBody(Map<String, dynamic> meld, List<Map<String, dynamic>> tiles, int owner, String meldKey, double tw) {
    return Container(
      padding: const EdgeInsets.fromLTRB(4, 2, 3, 3),
      decoration: BoxDecoration(color: const Color(0x2E000000), borderRadius: BorderRadius.circular(8)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        for (var i = 0; i < tiles.length; i++)
          Padding(
            padding: const EdgeInsets.only(right: 1.0),
            // Yeni açılan per: taşlar sırayla yukarıdan masaya dizilir.
            child: TweenAnimationBuilder<double>(
              key: ValueKey('meld-$meldKey-${tiles[i]['id']}'),
              tween: Tween(begin: 0, end: 1),
              duration: _reducedFx ? Duration.zero : Duration(milliseconds: 260 + i * 70),
              curve: Interval((i * 70) / (260 + i * 70), 1, curve: Curves.easeOutBack),
              builder: (context, v, child) => Opacity(
                opacity: v.clamp(0.0, 1.0).toDouble(),
                child: Transform.translate(offset: Offset(0, -tw * .9 * (1 - v)), child: child),
              ),
              child: SizedBox(
                width: tw,
                height: tw * 1.42,
                child: Stack(clipBehavior: Clip.none, children: [
                  Positioned.fill(child: TileWidget(tile: _tile({...tiles[i], 'face_down': tiles[i]['joker'] == true && !_manualOkeyClose}), skinId: _tileSkinForSeat(owner), bigNumber: _bigNumbers || tw < 18)),
                  // Benim perimdeki okey, açmış bir rakip tarafından alınabilir (alınırsa +101).
                  if (owner == _viewerSeat && tiles[i]['joker'] == true && _okeyAtRisk && _list(_state['okey_risk_meld_ids']).map((e) => '$e').contains('${meld['id'] ?? ''}'))
                    Positioned(right: -tw * .18, top: -tw * .2, child: DangerBang(size: tw * .46, reduced: _reducedFx)),
                ]),
              ),
            ),
          ),
      ]),
    );
  }

  String _meldGridId(Map<String, dynamic> m) => '${m['id'] ?? _list(m['tiles']).map(_map).map((t) => t['id']).join('-')}';

  /// 101 Plus ızgara düzeni (sahip isteği 14.12, referans görsel): perler
  /// panonun ızgarasına soldan sağa art arda dizilir; her taş tam bir hücreye
  /// oturur, iki per arasında bir boş hücre kalır, satır dolunca alt satıra
  /// geçilir. Taş boyu, bütün perler sığacak en büyük boydur; panonun hiçbir
  /// yanı boşuna boş kalmaz, son sıra taşmaz. Izgara çizgileri taşlarla hizalı.
  // Panoların son yerleşimi: masadaki perler taş işlenince/yeni per gelince yerinden oynamasın.
  final Map<String, MeldFlowMemo> _meldMemo = {};
  // İki per alanının ortak taş boyu (her çizimde güncellenir).
  double _boardTw = 40;

  Widget _meldFlow(_Frame f, List<Map<String, dynamic>> melds, {required String zone}) => LayoutBuilder(builder: (context, c) {
        final lengths = [for (final m in melds) math.max(1, _list(m['tiles']).length)];
        final ids = [for (final m in melds) _meldGridId(m)];
        // Per kutusunun kenar payı (_meldChipBody: sol 4, üst 2, alt 3).
        const originX = 4.0, originY = 2.0;
        final fit = fitMeldFlow(
          lengths,
          width: c.maxWidth,
          height: c.maxHeight,
          startTw: math.min(f.s(24).clamp(14.0, 28.0).toDouble(), _boardTw),
          // Alt sınır yok denecek kadar küçük: her durumda sığar (telefon
          // simülasyonu testi). Gerçekçi masalarda taş 10+ kalır.
          minTw: 4,
          originX: originX,
          originY: originY,
          ids: ids,
          memo: _meldMemo[zone],
        );
        _meldMemo[zone] = MeldFlowMemo.of(fit, ids);
        return Stack(clipBehavior: Clip.none, children: [
          for (var i = 0; i < melds.length; i++)
            AnimatedPositioned(
              key: ValueKey('mf-${_meldGridId(melds[i])}'),
              duration: _reducedFx ? Duration.zero : const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              left: originX + fit.slots[i].col * fit.pitchX - 4,
              top: originY + fit.slots[i].row * fit.pitchY - 2,
              child: _meldChip(melds[i], fit.tw),
            ),
        ]);
      });

  Widget _seriZone(_Frame f) {
    final melds = _meldsOf(pairs: false);
    final started = _state['started'] == true;
    final notOpenedHint = started && !_isDuz && _viewer['opened'] != true && melds.isEmpty;
    return KeyedSubtree(key: _seriZoneKey, child: _zoneShell(
      label: 'SERİ ALANI',
      gold: false,
      board: true,
      grid: melds.isEmpty || _isDuz,
      child: _isDuz
          ? _zoneEmpty('Klasik Okeyde açılış yok.\n14 taşı diz, son taşla bitir.')
          : melds.isEmpty
              ? (notOpenedHint
                  ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [_ownerHeader(_viewerSeat, 'HENÜZ AÇMADIN', dim: true), Expanded(child: _zoneEmpty('Açılan seriler burada görünür'))])
                  : _zoneEmpty('Açılan seriler burada görünür'))
              : _meldFlow(f, melds, zone: 'seri'),
    ));
  }

  Widget _ciftZone(_Frame f) {
    final melds = _meldsOf(pairs: true);
    // Alanın boş yerine bırakılan taş da çift olarak işlenir.
    return DragTarget<String>(
      onWillAcceptWithDetails: (d) => melds.isNotEmpty && !d.data.startsWith('__') && _myTurn && !_busy && _viewer['opened'] == true && '${_state['phase']}' == 'discard',
      onAcceptWithDetails: (d) => unawaited(_dropOnPairs(d.data)),
      builder: (context, _, __) => KeyedSubtree(key: _ciftZoneKey, child: _zoneShell(
      label: 'ÇİFT ALANI',
      gold: true,
      grid: melds.isEmpty,
      child: melds.isEmpty
          ? _zoneEmpty(_isDuz ? 'Klasik Okey' : 'Çift açanlar\nburada görünür')
          // Tek sütun: çiftler alt alta; sığmazsa önce küçülür, en son 2 sütun.
          : _meldFlow(f, melds, zone: 'cift'),
    )));
  }

  // ───────────── Deste ve gösterge ─────────────

  Widget _deckColumn(_Frame f) {
    final tw = f.s(36).clamp(26.0, 54.0).toDouble();
    final th = tw * 1.45;
    final stock = _integer(_state['stock_count']);
    final canDraw = _canMove && '${_state['phase']}' == 'draw' && stock > 0;
    final indicator = _map(_state['indicator']);
    const back = GameTile(id: 'deck-back', number: 1, colorIndex: 2, faceDown: true);
    final layers = stock >= 3 ? 3 : (stock <= 0 ? 1 : stock);
    Widget label(String t, {Color color = const Color(0xA6FFECBE)}) => Padding(
          padding: const EdgeInsets.only(top: 6),
          child: FittedBox(fit: BoxFit.scaleDown, child: Text(t, maxLines: 1, style: TextStyle(fontSize: 9, fontWeight: FontWeight.w800, letterSpacing: 1.5, color: color))),
        );
    Widget pile(bool ghost) => SizedBox(
          width: tw,
          height: th + 7,
          child: Stack(clipBehavior: Clip.none, children: [
            for (var i = 0; i < layers; i++)
              Positioned(
                left: 0,
                top: (layers - 1 - i) * 3.5,
                width: tw,
                height: th,
                child: const TileWidget(tile: back),
              ),
            // Çekme sırası sendeyse destenin çevresinde sarı neon LED.
            if (canDraw && !ghost)
              Positioned(left: -4, top: -4, right: -4, bottom: -4, child: NeonFrame(active: true, radius: tw * .2, thickness: 2.6, reduced: _reducedFx)),
          ]),
        );
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Draggable<String>(
        data: '__stock__',
        maxSimultaneousDrags: canDraw && !_busy ? 1 : 0,
        dragAnchorStrategy: pointerDragAnchorStrategy,
        rootOverlay: true,
        hitTestBehavior: HitTestBehavior.opaque,
        feedback: Material(color: Colors.transparent, child: SizedBox(width: tw, height: th, child: const TileWidget(tile: back))),
        childWhenDragging: pile(true), // deste yerinde durur; soluk iz yok
        onDragEnd: (details) => _handleExternalDragEnd('__stock__', details, tw, th),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: canDraw ? () => _drawStockInto(null) : null,
          child: KeyedSubtree(key: _deckKey, child: pile(false)),
        ),
      ),
      const SizedBox(height: 6),
      FittedBox(fit: BoxFit.scaleDown, child: StockCounter(count: stock, size: tw * 1.05, reduced: _reducedFx)),
      SizedBox(height: f.s(10)),
      if (indicator.isNotEmpty) SizedBox(width: tw, height: th, child: TileWidget(tile: _tile(indicator), bigNumber: _bigNumbers)),
      label('GÖSTERGE'),
    ]);
  }

  /// Masa çanağı (üst bilgi çubuğunda): okeyle ya da çiftten biten kırar, kırılmazsa birikir.
  Widget _canakBadge() {
    final c = _map(_state['canak']);
    final pot = _integer(c['pot']);
    return Tooltip(
      message: 'Çanak okey: her el başında ${_compactMoney(_integer(c['fee']))} altın çanağa girer. Okey atarak ya da çiftten biten çanağı kırar ve hepsini alır.',
      triggerMode: TooltipTriggerMode.tap,
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        const Text('🏺', style: TextStyle(fontSize: 13, height: 1)),
        const SizedBox(width: 4),
        TweenAnimationBuilder<double>(
          tween: Tween(end: pot.toDouble()),
          duration: const Duration(milliseconds: 700),
          builder: (context, v, _) => Text('ÇANAK ${_compactMoney(v.round())}', style: _hudText.copyWith(color: OkeyXColors.gold, fontWeight: FontWeight.w900)),
        ),
      ]),
    );
  }

  Widget _canakBreakOverlay() {
    final c = _canakBreak ?? const <String, dynamic>{};
    final amount = _integer(c['amount']);
    final how = '${c['kind']}' == 'okey' ? 'OKEY ATARAK BİTİRDİ' : 'ÇİFTTEN BİTİRDİ';
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 3200),
      builder: (context, t, _) {
        final pop = Curves.elasticOut.transform((t / .35).clamp(0.0, 1.0));
        final fade = t > .85 ? (1 - (t - .85) / .15) : 1.0;
        return Opacity(
          opacity: fade.clamp(0.0, 1.0),
          child: Container(
            color: Colors.black.withValues(alpha: .45 * fade),
            alignment: Alignment.center,
            child: Stack(alignment: Alignment.center, children: [
              // Kırılan çanaktan saçılan altınlar
              for (var i = 0; i < 18; i++)
                Transform.translate(
                  offset: Offset(math.cos(i * 0.349) * 170 * Curves.easeOut.transform(t.clamp(0.0, 1.0)), math.sin(i * 0.349) * 110 * Curves.easeOut.transform(t.clamp(0.0, 1.0)) + 60 * t * t),
                  child: Opacity(opacity: (1 - t).clamp(0.0, 1.0), child: const Text('🪙', style: TextStyle(fontSize: 22))),
                ),
              Transform.scale(
                scale: .4 + .6 * pop,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 16),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFFE36B), Color(0xFFFFA928)]),
                    boxShadow: const [BoxShadow(color: Color(0xAA000000), blurRadius: 24, offset: Offset(0, 10))],
                  ),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const Text('🏺💥', style: TextStyle(fontSize: 34)),
                    const Text('ÇANAK KIRILDI!', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900, letterSpacing: 1.2, color: Color(0xFF1C1237))),
                    const SizedBox(height: 4),
                    Text('${c['name'] ?? ''} • $how', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Color(0xFF2D1D58))),
                    const SizedBox(height: 6),
                    Text('+${_compactMoney(amount)} altın', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: Color(0xFF341C75))),
                  ]),
                ),
              ),
            ]),
          ),
        );
      },
    );
  }

  // ───────────── Rakipler ve avatarlar ─────────────

  List<Widget> _opponents(_Frame f) {
    final av = f.s(46).clamp(36.0, 66.0).toDouble();
    final sideAv = f.s(40).clamp(34.0, 48.0).toDouble();
    return [
      Positioned(left: 0, right: 0, top: f.y(9) + 6, child: Align(alignment: Alignment.topCenter, child: _opponent(_playerAtSeat(_relativeSeat(2)), f.s(36).clamp(30.0, 50.0).toDouble(), f, side: 0))),
      // Kenarlardan pay: avatar çerçevesi (%26 taşar) ve süre halkası ekrana sığsın.
      Positioned(left: f.x(16) + sideAv * .2 + 4, top: f.y(150), child: _opponent(_playerAtSeat(_relativeSeat(3)), sideAv, f, side: -1)),
      Positioned(right: f.x(10) + sideAv * .2 + 6, top: f.y(150), child: _opponent(_playerAtSeat(_relativeSeat(1)), sideAv, f, side: 1)),
    ];
  }

  Widget _seatTag(String text, {bool gold = false, bool mint = false, bool danger = false}) {
    final color = danger ? OkeyXColors.danger : gold ? const Color(0xFFFFD98A) : mint ? OkeyXColors.mint : OkeyXColors.muted;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .14),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: .42)),
      ),
      child: Text(text, style: TextStyle(fontSize: 9, fontWeight: FontWeight.w900, letterSpacing: .6, color: color)),
    );
  }

  Widget _levelPill(int level) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
        decoration: BoxDecoration(
          gradient: const LinearGradient(colors: [Color(0xFF17452F), Color(0xFF0B2A1E)]),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: const Color(0xCC5E9C78)),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.star_rounded, size: 10, color: Color(0xFFFFD45A)),
          const SizedBox(width: 2),
          Text('$level', style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w900, color: Colors.white, height: 1.1)),
        ]),
      );

  Widget _coinPill(int chips) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 10, height: 10, decoration: const BoxDecoration(shape: BoxShape.circle, gradient: RadialGradient(colors: [Color(0xFFFFE89A), Color(0xFFD99A1E)]))),
        const SizedBox(width: 3),
        Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: Text(_compactMoney(chips), maxLines: 1, softWrap: false, style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w900, color: Color(0xFFFFE3A0), height: 1.1)))),
      ]);

  Widget _streakPill(int streak) => _seatTag('🔥$streak', gold: true);

  /// Açılış rozeti: seriyle açan "SERİ 140", çiftle açan iki küçük aynı renk taş.
  Widget _openTag(Map<String, dynamic> player) {
    if ('${player['opening_mode']}' == 'pairs') return PairTilesTag(pairs: _integer(player['opening_pairs']));
    return _seatTag('SERİ ${_integer(player['opening_score'])}', gold: true);
  }

  Widget _opponent(Map<String, dynamic> player, double av, _Frame f, {required int side}) {
    if (player.isEmpty) return const SizedBox.shrink();
    final seat = _integer(player['seat']);
    final name = '${player['name'] ?? 'Oyuncu'}';
    final vip = _integer(player['vip_level']);
    final opened = player['opened'] == true;
    final pairs = '${player['opening_mode']}' == 'pairs';
    final streak = _integer(_map(player['public_stats'])['current_streak']);
    final hand = _integer(player['hand_count']);
    final nearFinish = hand > 0 && hand <= 1 && opened;
    final plate = ConstrainedBox(
      // Sol ve sağ oyuncu kartı aynı boyda: yazılar aynı büyüklükte görünür.
      constraints: side == 0
          ? BoxConstraints(maxWidth: f.s(250).clamp(180.0, 300.0).toDouble(), minWidth: f.s(84).clamp(70.0, 110.0).toDouble())
          : BoxConstraints.tightFor(width: f.s(100).clamp(f.w < 700 ? 64.0 : 86.0, 118.0).toDouble()),
      child: TablePlate(
        radius: 12,
        padding: side == 0 ? const EdgeInsets.fromLTRB(10, 5, 10, 6) : const EdgeInsets.fromLTRB(8, 5, 8, 6),
        shadows: const [BoxShadow(color: Color(0x66000000), blurRadius: 10, offset: Offset(0, 4))],
        child: side == 0
            // Karşıdaki oyuncu: tek satır, seri alanının üstüne binmesin.
            ? FittedBox(fit: BoxFit.scaleDown, child: Row(mainAxisSize: MainAxisSize.min, children: [
                // İsim her zaman görünür: önce isim, sonra küçük etiketler (LV üstte yok, yer açmak için).
                ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 40, maxWidth: 110),
                  // Mağazadan alınan isim rengi + rozet masada da görünür.
                  child: cosmeticName(name, _map(player['loadout']), size: 12, fallback: vip > 0 ? const Color(0xFFFFE3A0) : OkeyXColors.cream),
                ),
                if (vip > 0) ...[const SizedBox(width: 3), VipEmblem(level: vip, height: 17)],
                if (player['cup_champion'] == true) ...[const SizedBox(width: 3), const CupMark(height: 18)],
                if (_state['team_mode'] == 'paired') ...[const SizedBox(width: 5), _seatTag('EŞİN', mint: true)],
                const SizedBox(width: 6),
                _levelPill(_integer(player['level'])),
                const SizedBox(width: 5),
                _coinPill(_integer(player['chips'])),
                if (opened) ...[const SizedBox(width: 5), _openTag(player)],
                if (streak >= 2) ...[const SizedBox(width: 4), _streakPill(streak)],
                if (nearFinish) ...[const SizedBox(width: 4), _seatTag('SON TAŞ', danger: true)],
              ]))
            : Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: side == 1 ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            Row(mainAxisSize: MainAxisSize.min, children: [
              Flexible(child: cosmeticName(name, _map(player['loadout']), size: 12.5, fallback: vip > 0 ? const Color(0xFFFFE3A0) : OkeyXColors.cream)),
              if (vip > 0) ...[const SizedBox(width: 4), VipEmblem(level: vip, height: 18)],
              if (player['cup_champion'] == true) ...[const SizedBox(width: 3), const CupMark(height: 19)],
            ]),
            const SizedBox(height: 4),
            // Seviye ve altın her zaman aynı düzende; taş sayısı gösterilmez.
            FittedBox(fit: BoxFit.scaleDown, alignment: side == 1 ? Alignment.centerRight : Alignment.centerLeft, child: Row(mainAxisSize: MainAxisSize.min, children: [
              _levelPill(_integer(player['level'])),
              const SizedBox(width: 5),
              _coinPill(_integer(player['chips'])),
            ])),
            // Üçüncü satır her kartta var (açmayanda boş): bütün kartlar aynı yükseklikte.
            const SizedBox(height: 4),
            SizedBox(
              height: 17,
              child: (opened || nearFinish || streak >= 2)
                  ? FittedBox(fit: BoxFit.scaleDown, alignment: side == 1 ? Alignment.centerRight : Alignment.centerLeft, child: Row(mainAxisSize: MainAxisSize.min, children: [
                      if (opened) _openTag(player),
                      if (streak >= 2) ...[const SizedBox(width: 4), _streakPill(streak)],
                      if (nearFinish) ...[const SizedBox(width: 4), _seatTag('SON TAŞ', danger: true)],
                    ]))
                  : const SizedBox.shrink(),
            ),
          ],
        ),
      ),
    );
    final avatar = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => unawaited(_showPlayerCard(player)),
      child: _seatAvatar(player, av, timerBelow: side == 0),
    );
    // Sırası gelen oyuncunun kartı neon çerçeveyle parlar (eski büyük
    // SIRA SENDE yazısının yerine).
    final glowPlate = _TurnGlow(active: _isSeatActive(seat), reduced: _reducedFx, radius: 12, child: plate);
    final row = Row(
      mainAxisSize: MainAxisSize.min,
      children: side == 1 ? [glowPlate, SizedBox(width: av * .18), avatar] : [avatar, SizedBox(width: av * .26), glowPlate],
    );
    return Stack(clipBehavior: Clip.none, children: [
      row,
      // "SIRA SENDE" uyarısı oyuncunun kendi profilinden (avatarından) çıkar:
      // ortada yüzen yazı yerine avatarın üstünde küçük, parlayan bir rozet.
      if (seat == _viewerSeat && _showTurnCue && _isSeatActive(seat))
        Positioned(
          left: side == 1 ? null : 0,
          right: side == 1 ? 0 : null,
          bottom: av + 6,
          child: IgnorePointer(
            child: TweenAnimationBuilder<double>(
              key: ValueKey('turn-cue-$_turnCueSeq'),
              tween: Tween(begin: 0, end: 1),
              duration: Duration(milliseconds: _reducedFx ? 1 : 320),
              curve: Curves.easeOutBack,
              builder: (context, v, child) => Opacity(
                opacity: v.clamp(0.0, 1.0).toDouble(),
                child: Transform.translate(offset: Offset(0, (1 - v) * av * .45), child: Transform.scale(scale: .6 + .4 * v, alignment: Alignment.bottomLeft, child: child)),
              ),
              child: _turnCuePill(),
            ),
          ),
        ),
      if (_takenBadges[seat] != null && _penaltyBadges[seat] == null)
        Positioned(
          left: 0,
          right: 0,
          bottom: -4,
          child: Center(
            child: Container(
              key: ValueKey('taken-$seat'),
              padding: const EdgeInsets.fromLTRB(4, 3, 7, 3),
              decoration: BoxDecoration(color: const Color(0xF2101A2C), borderRadius: BorderRadius.circular(9), border: Border.all(color: OkeyXColors.gold, width: 1.2)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                SizedBox(width: 17, height: 24, child: TileWidget(tile: _tile({..._takenBadges[seat]!, 'useful': false}), skinId: _tileSkinForSeat((seat + 3) % 4), bigNumber: true)),
                const SizedBox(width: 5),
                const Text('ALDI', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: Color(0xFFFFE08A))),
              ]),
            ),
          ),
        ),
      if (_penaltyBadges[seat] != null)
        Positioned(
          left: side == 1 ? null : av * .7,
          right: side == 1 ? av * .7 : null,
          bottom: -10,
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: const Duration(milliseconds: 240),
            builder: (context, v, child) => Transform.scale(scale: .7 + .3 * v, child: child),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(color: OkeyXColors.danger, borderRadius: BorderRadius.circular(9), boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 6)]),
              child: Text(_penaltyBadges[seat]!, style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w900, color: Colors.white)),
            ),
          ),
        ),
    ]);
  }

  Widget _timerChip(int left) {
    final danger = left <= 5;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
      decoration: BoxDecoration(
        color: const Color(0xFF0B0717),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: danger ? OkeyXColors.danger : const Color(0xFF7CF2B8), width: 1.5),
      ),
      child: Text('$left', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, color: danger ? OkeyXColors.danger : OkeyXColors.mint, height: 1.2)),
    );
  }

  Widget _seatAvatar(Map<String, dynamic> player, double size, {bool timerBelow = false}) {
    final seat = _integer(player['seat'], fallback: -9);
    if (seat < 0 || seat > 3) return _seatAvatarInner(player, size, timerBelow: timerBelow);
    return KeyedSubtree(key: _avatarKeys.putIfAbsent(seat, () => GlobalKey()), child: _seatAvatarInner(player, size, timerBelow: timerBelow));
  }

  /// Sunucudan gelen + bu cihazda az önce görülen hediye izleri.
  /// Dönüş: (izler, rozetler). İz: avatarın üstüne çizilen leke/is/taban izi.
  /// Rozet: (hediye kimliği, kalıcı mı) — ikramlar ve kalıcı büyük hediye.
  (List<String>, List<(String, bool)>) _giftMarks(Map<String, dynamic> player) {
    final b = _map(player['gift_badges']);
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final seat = _integer(player['seat'], fallback: -9);
    final temp = <(String, int)>[];
    for (final x in _list(b['temporary']).map(_map)) {
      final id = '${x['gift_type'] ?? ''}';
      final exp = _integer(x['expires_at']);
      if (id.isNotEmpty && exp > now) temp.add((id, exp));
    }
    for (final e in (_localTraces[seat] ?? const <String, int>{}).entries) {
      if (e.value > now && !temp.any((x) => x.$1 == e.key)) temp.add((e.key, e.value));
    }
    temp.sort((a, b) => a.$2.compareTo(b.$2));
    final traces = <String>[];
    final badges = <(String, bool)>[];
    final perm = _map(b['permanent']);
    if (perm.isNotEmpty && '${perm['gift_type'] ?? ''}'.isNotEmpty) badges.add(('${perm['gift_type']}', true));
    for (final x in temp.reversed) {
      if (GiftTracePainter.traceIds.contains(x.$1)) {
        if (traces.length < 2) traces.add(x.$1);
      } else if (badges.length < 3) {
        badges.add((x.$1, false));
      }
    }
    return (traces.reversed.toList(), badges);
  }

  // Varsayılan (en büyük) ıstaka masanın izin verdiği tam genişlik; daha
  // büyüğü açılış çubuğuna ve yan düğmelere binerdi.
  double _rackInset(_Frame f) => switch (_rackSize) {
        'small' => f.x(150),
        'medium' => f.x(122),
        _ => f.x(105),
      };
  double _sideButtonWidth(_Frame f) => f.x(86);

  Widget _turnCuePill() => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(99),
          gradient: const LinearGradient(colors: [Color(0xFF3CF2A8), Color(0xFF12B57A)]),
          border: Border.all(color: const Color(0xFFFFE08A), width: 1.4),
          boxShadow: const [BoxShadow(color: Color(0x8834E7A0), blurRadius: 14, spreadRadius: 1), BoxShadow(color: Colors.black45, blurRadius: 6, offset: Offset(0, 2))],
        ),
        child: const Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.touch_app_rounded, size: 15, color: Color(0xFF06291C)),
          SizedBox(width: 5),
          Text('SIRA SENDE', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w900, letterSpacing: .6, color: Color(0xFF06291C))),
        ]),
      );

  bool _isSeatActive(int seat) {
    final phase = '${_state['phase']}';
    return _state['started'] == true && seat == _integer(_state['current_seat']) && !const {'waiting', 'finished'}.contains(phase) && !_introActive;
  }

  Widget _seatAvatarInner(Map<String, dynamic> player, double size, {bool timerBelow = false}) {
    final seat = _integer(player['seat'], fallback: -9);
    final active = _isSeatActive(seat);
    final pid = '${player['player_id'] ?? ''}'.trim();
    final speaking = _voiceEnabled && pid.isNotEmpty && _voiceSpeakingPlayers.contains(pid);
    final muted = pid.isNotEmpty && _voiceMutedPlayers.contains(pid);
    final online = player['connected'] != false && player['bot'] != true;
    final cosmetic = '${_map(player['loadout'])['avatar'] ?? ''}'.trim();
    final stuck = _stuckGifts[seat];
    final marks = _giftMarks(player);
    final name = '${player['name'] ?? (seat == _viewerSeat ? widget.profile.displayName : 'Oyuncu')}';
    Widget avatar(double? ring) => OkxAvatar(
          name: name,
          imageUrl: _avatarUrlOf(player),
          size: size,
          ring: ring,
          online: online,
          highlight: speaking,
          child: _cosmeticIcon(cosmetic, size, mood: _seatMood(seat, player).$1, moodKey: _seatHits[seat]?.$3),
        );
    final framed = okxFrameStyle(_frameOf(player)) != null;
    // Süre halkası ve sayaç çerçevenin ÜSTÜNDE ve dışında çizilir: 3D çerçeve
    // artık süreyi örtmez. Çerçevesiz avatarda eski ince halka kalır.
    final core = active && !framed
        ? ValueListenableBuilder<int>(
            valueListenable: _nowMsNotifier,
            builder: (context, now, _) {
              final total = _integer(_state['turn_seconds'], fallback: 35).clamp(5, 300);
              final left = _secondsLeftAt(now);
              return avatar(left <= 0 ? 0.0 : left / total);
            },
          )
        : avatar(null);
    // Hediye darbesi: fotoğraflı/karakterli her avatar kısa bir sarsılma yapar.
    final hitKey = _seatHits[seat]?.$3;
    final hitKind = _seatHits[seat]?.$2 ?? GiftReaction.happy;
    // Hediyeye göre ayrı hareket: darbede sarsılma, bombada savrulma, domateste
    // ezilme, kokuda geri çekilme, sevgide kalp atışı, kutlamada zıplama.
    final shaken = hitKey == null || _reducedFx
        ? core
        : TweenAnimationBuilder<double>(
            key: ValueKey('hit-$hitKey'),
            tween: Tween(begin: 0, end: 1),
            duration: Duration(milliseconds: giftReactionMotionMs(hitKind)),
            builder: (context, v, child) => giftReactionTransform(hitKind, v, size, child!),
            child: core,
          );
    // Sarsılma yalnız kendi katmanını (RepaintBoundary) yeniden çizer, masanın tamamını değil.
    final timerLayer = !active
        ? null
        : Positioned(
            left: -size * .5,
            right: -size * .5,
            top: -size * .5,
            bottom: -size * .5,
            child: IgnorePointer(
              child: ValueListenableBuilder<int>(
                valueListenable: _nowMsNotifier,
                builder: (context, now, _) {
                  final total = _integer(_state['turn_seconds'], fallback: 35).clamp(5, 300);
                  final left = _secondsLeftAt(now);
                  final danger = left <= 5;
                  // Süre halkası çerçeveye oturur; dışarı taşmaz (eskiden 1,72× ile ekran kenarından taşıyordu).
                  final ringBox = framed ? size * 1.30 : size * 1.10;
                  final chipOffset = (framed ? size * .70 : size * .56) + 9;
                  return Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
                    if (framed)
                      SizedBox(
                        width: ringBox,
                        height: ringBox,
                        child: CustomPaint(painter: _TurnRingPainter(fraction: left / total, danger: danger)),
                      ),
                    Transform.translate(
                      // Sayaç avatarın üstünde: altında isim/altın satırı var, oraya
                      // çizilince "7,8 Mr" ile üst üste biniyordu (13.12). timerBelow
                      // yalnız üstte kenara yapışık bir koltuk için kullanılır.
                      offset: Offset(0, timerBelow ? chipOffset : -chipOffset),
                      child: _timerChip(left),
                    ),
                  ]);
                },
              ),
            ),
          );
    return SizedBox(
      width: size,
      height: size,
      child: Stack(clipBehavior: Clip.none, children: [
        // Masa giriş efekti (mağaza): avatarın ARKASINDA oynar; isim etiketinin
        // üstüne binmez. Herkes görür.
        if (_introActive && !_reducedFx && '${_map(player['loadout'])['spawn_fx'] ?? 'spawn_classic'}' != 'spawn_classic')
          Positioned(
            left: -size * .55,
            right: -size * .55,
            top: -size * .7,
            bottom: -size * .35,
            child: RepaintBoundary(child: CosmeticFx(key: ValueKey('spawn-$seat-$_lastIntroUntilMs'), kind: 'spawn', id: '${_map(player['loadout'])['spawn_fx']}', duration: const Duration(milliseconds: 2000))),
          ),
       RepaintBoundary(child: shaken),
        // Profil çerçevesi (mağaza): lobideki ve profildeki görselin aynısı,
        // avatarın ÜSTÜNE (ortası şeffaf) çizilir; eskiden arkada kalıp görünmüyordu.
        if (okxFrameStyle(_frameOf(player)) != null)
          Positioned(
            // 1,6 kat: çerçeve avatarın dış halkasına oturur, yüzü kapatmaz.
            left: -size * .3,
            right: -size * .3,
            top: -size * .3,
            bottom: -size * .3,
            child: IgnorePointer(child: RepaintBoundary(child: okxFrameOverlay(_frameOf(player)))),
          ),
        if (timerLayer != null) timerLayer,
        // Elde biriken ceza: avatarın sağ üst köşesinde, tam boy ve okunaklı.
        if (_integer(player['penalty']) > 0)
          Positioned(
            right: -size * .34,
            top: -size * .16,
            child: IgnorePointer(child: PenaltyBadge(amount: _integer(player['penalty']), fontSize: (size * .24).clamp(10.0, 14.0).toDouble())),
          ),
        // Hediye izi: avatar dairesinin İÇİNE çizilir (terlik tabanı, is, leke…).
        if (marks.$1.isNotEmpty)
          Positioned.fill(child: IgnorePointer(child: RepaintBoundary(child: CustomPaint(painter: GiftTracePainter(marks.$1))))),
        // Fırlatılan hediye yüze "tak" diye çarpar, sonra düşer; geride iz kalır.
        if (stuck != null)
          Positioned.fill(
            child: IgnorePointer(child: _StuckGiftBadge(key: ValueKey(stuck.key), id: stuck.id, size: size, reduced: _reducedFx)),
          ),
        // İkramlar ve kalıcı hediye: avatarın alt kenarında, avatar genişliğini
        // aşmayan küçük rozetler (ekran kenarındaki oyuncuda taşmaz).
        if (marks.$2.isNotEmpty)
          Positioned(
            left: 0,
            right: 0,
            bottom: -size * .08,
            child: IgnorePointer(
              child: Row(mainAxisAlignment: MainAxisAlignment.center, mainAxisSize: MainAxisSize.min, children: [
                for (final b in marks.$2)
                  Container(
                    width: size * .3,
                    height: size * .3,
                    margin: EdgeInsets.symmetric(horizontal: size * .005),
                    padding: EdgeInsets.all(size * .035),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: const Color(0xF2100B1F),
                      border: Border.all(color: b.$2 ? OkeyXColors.gold : Colors.white24, width: b.$2 ? 1.4 : 1),
                      boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 4, offset: Offset(0, 2))],
                    ),
                    child: GiftArtIcon(b.$1, size: size * .23),
                  ),
              ]),
            ),
          ),
        // Eğlence Köyü: tok (beslenmiş) evcil dost avatarın sağ altında oturur, herkes görür.
        if (_map(player['pet'])['kind'] == 'cat' || _map(player['pet'])['kind'] == 'dog')
          Positioned(
            right: -size * .34,
            bottom: -size * .16,
            child: IgnorePointer(
              // Canlı dost: nefes alır, kendi poz değiştirir; sıra, galibiyet ve
              // yenilgiye tepki verir.
              child: LivingPet(
                kind: '${_map(player['pet'])['kind']}',
                height: size * .52,
                mood: '${_map(player['pet'])['mood'] ?? 'happy'}',
                event: _seatMood(seat, player).$2,
                reduced: _reducedFx,
              ),
            ),
          ),
        if (_voiceEnabled && pid.isNotEmpty && seat != _viewerSeat)
          Positioned(
            left: -3,
            bottom: -3,
            child: GestureDetector(
              onTap: () => unawaited(_toggleVoiceMute(pid, name)),
              child: Container(
                width: size * .34,
                height: size * .34,
                decoration: BoxDecoration(
                  color: const Color(0xFF100B1F),
                  shape: BoxShape.circle,
                  border: Border.all(color: speaking ? OkeyXColors.cyan : OkeyXColors.line2),
                ),
                child: Icon(muted ? Icons.mic_off_rounded : Icons.mic_rounded, size: size * .2, color: muted ? OkeyXColors.dim : (speaking ? OkeyXColors.cyan : OkeyXColors.muted)),
              ),
            ),
          ),
      ]),
    );
  }

  /// Istakanın iki yanındaki uzun düğme (101 Plus tarzı ÇİFT DİZ / SERİ DİZ).
  Widget _tallButton(String l1, String l2, IconData icon, VoidCallback? onTap, _Frame f) => GestureDetector(
        onTap: onTap == null
            ? null
            : () {
                if (_vibrationEnabled) unawaited(Buzz.light());
                onTap();
              },
        child: Opacity(
          opacity: onTap == null ? .4 : 1,
          // Royal Night: SERİ mor, ÇİFT zümrüt; altın metal çerçeve.
          child: Container(
            padding: const EdgeInsets.all(1.8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(15),
              gradient: okxGoldRim,
              boxShadow: const [BoxShadow(color: Color(0x80000000), blurRadius: 10, offset: Offset(0, 5))],
            ),
            child: Container(
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(13), gradient: l1 == 'SERİ' ? purpleGradient : greenGradient),
              child: Stack(fit: StackFit.expand, children: [
                const Align(
                  alignment: Alignment.topCenter,
                  child: FractionallySizedBox(heightFactor: .45, widthFactor: 1, child: DecoratedBox(decoration: BoxDecoration(borderRadius: BorderRadius.vertical(top: Radius.circular(13)), gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x55FFFFFF), Color(0x08FFFFFF)])))),
                ),
                Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Icon(icon, size: 22, color: Colors.white),
                        Text(l1, style: const TextStyle(fontSize: 17, height: 1.05, fontWeight: FontWeight.w900, color: Colors.white, letterSpacing: .5, shadows: [Shadow(color: Color(0x99000000), blurRadius: 2, offset: Offset(0, 1))])),
                        Text(l2, style: const TextStyle(fontSize: 17, height: 1.05, fontWeight: FontWeight.w900, color: Color(0xFFFFE9B0), letterSpacing: .5, shadows: [Shadow(color: Color(0x99000000), blurRadius: 2, offset: Offset(0, 1))])),
                      ]),
                    ),
                  ),
                ),
              ]),
            ),
          ),
        ),
      );

  /// Ben: küçük avatar (sıra halkası dahil) + ad ve altın.
  Widget _meCompact(_Frame f) {
    final size = f.s(46).clamp(36.0, 64.0).toDouble();
    final coins = _integer(_state['viewer_chips'], fallback: widget.profile.coins);
    final me = _viewer.isEmpty ? <String, dynamic>{'name': widget.profile.displayName, 'seat': _viewerSeat} : _viewer;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      GestureDetector(onTap: () => unawaited(_showPlayerProfile(me)), child: _seatAvatar(me, size)),
      const SizedBox(height: 2),
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const OkxCoin(size: 11),
          const SizedBox(width: 3),
          Text(_formatNumber(coins), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: OkeyXColors.cream, shadows: [Shadow(color: Colors.black87, blurRadius: 4)])),
          // Açılış etiketi altın satırının yanında: altta kalınca ÇİFT DİZ düğmesi kapatıyordu.
          if (_viewer['opened'] == true) ...[
            const SizedBox(width: 5),
            _openTag(_viewer),
          ],
        ]),
      ),
    ]);
  }

  Widget _meBlock(_Frame f) {
    final size = f.s(52).clamp(40.0, 76.0).toDouble();
    final coins = _integer(_state['viewer_chips'], fallback: widget.profile.coins);
    final me = _viewer.isEmpty ? <String, dynamic>{'name': widget.profile.displayName, 'seat': _viewerSeat} : _viewer;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      GestureDetector(onTap: () => unawaited(_showPlayerProfile(me)), child: _seatAvatar(me, size)),
      SizedBox(height: size * .2),
      TablePlate(
        radius: 12,
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        shadows: const [BoxShadow(color: Color(0x66000000), blurRadius: 10, offset: Offset(0, 4))],
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(widget.profile.displayName, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: OkeyXColors.cream)),
          FittedBox(fit: BoxFit.scaleDown, child: Row(mainAxisSize: MainAxisSize.min, children: [
            const OkxCoin(size: 11),
            const SizedBox(width: 4),
            Text(_formatNumber(coins), style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: OkeyXColors.muted)),
            if (_viewer['opened'] == true) ...[
              const SizedBox(width: 5),
              _openTag(_viewer),
            ],
          ])),
        ]),
      ),
    ]);
  }

  // ───────────── Sohbet balonları ─────────────

  List<Widget> _chatBubbleWidgets(_Frame f) {
    final widgets = <Widget>[];
    final surfaceObject = _surfaceKey.currentContext?.findRenderObject();
    final surface = surfaceObject is RenderBox && surfaceObject.hasSize ? surfaceObject : null;
    for (final entry in _chatBubbles.entries) {
      final seat = entry.key;
      final relative = (seat - _viewerSeat + 4) % 4;
      final bubbleWidth = f.s(200).clamp(120.0, 200.0).toDouble();
      final bubbleHeight = f.s(48).clamp(36.0, 48.0).toDouble();
      final avatarObject = _avatarKeys[seat]?.currentContext?.findRenderObject();
      if (surface != null && avatarObject is RenderBox && avatarObject.hasSize && avatarObject.attached) {
        try {
          final avatarOrigin = avatarObject.localToGlobal(Offset.zero);
          final avatarTopLeft = surface.globalToLocal(avatarOrigin);
          final avatarRect = avatarTopLeft & avatarObject.size;
          // Sohbet balonu her zaman oyuncunun avatarına bağlıdır. Alt ve üst
          // koltuklarda dikey, yan koltuklarda yatay konumlanır; ekran dışına
          // çıkarsa otomatik olarak güvenli alana çekilir.
          var left = switch (relative) {
            1 => avatarRect.left - bubbleWidth - 10,
            3 => avatarRect.right + 10,
            _ => avatarRect.center.dx - bubbleWidth / 2,
          };
          var top = switch (relative) {
            0 => avatarRect.top - bubbleHeight - 12,
            2 => avatarRect.bottom + 12,
            _ => avatarRect.center.dy - bubbleHeight / 2,
          };
          left = left.clamp(4.0, math.max(4.0, surface.size.width - bubbleWidth - 4)).toDouble();
          top = top.clamp(4.0, math.max(4.0, surface.size.height - bubbleHeight - 4)).toDouble();
          final bubbleAlignment = switch (relative) {
            1 => Alignment.centerRight,
            3 => Alignment.centerLeft,
            _ => Alignment.center,
          };
          widgets.add(Positioned(
            left: left,
            top: top,
            child: SizedBox(
              width: bubbleWidth,
              child: Align(
                alignment: bubbleAlignment,
                child: _tableChatBubble(entry.value, relative, maxWidth: bubbleWidth),
              ),
            ),
          ));
          continue;
        } catch (_) {
          // Avatar henüz layout almadıysa aşağıdaki oran tabanlı yedek kullanılır.
        }
      }
      // İlk frame / profil anahtarı henüz hazır değilse güvenli yedek konum.
      final bubble = _tableChatBubble(entry.value, relative, maxWidth: bubbleWidth);
      switch (relative) {
        case 0:
          widgets.add(Positioned(left: f.x(96), top: f.y(300), child: bubble));
          break;
        case 1:
          widgets.add(Positioned(right: f.x(150), top: f.y(156), child: bubble));
          break;
        case 2:
          widgets.add(Positioned(left: 0, right: 0, top: f.y(66), child: Align(alignment: Alignment.topCenter, child: bubble)));
          break;
        case 3:
          widgets.add(Positioned(left: f.x(150), top: f.y(156), child: bubble));
          break;
      }
    }
    return widgets;
  }

  Widget _tableChatBubble(String text, int relative, {double maxWidth = 200}) {
    // Çıkartma: balon yerine büyük, canlı görsel (girişte zıplar, sallanır, yıldız saçar).
    final sticker = okxSticker(text);
    if (sticker != null) {
      return IgnorePointer(child: RepaintBoundary(child: AnimatedSticker(key: ValueKey('seat-st-$text-${_chatBubbleIds.values.join()}'), asset: sticker, size: 76, liveFor: const Duration(seconds: 4), reduced: _reducedFx)));
    }
    const bg = Color(0xFFF3E8C8);
    const edge = Color(0xFFE2B64F);
    var tailAlign = Alignment.bottomCenter;
    var tailOffset = const Offset(0, 5);
    if (relative == 1) {
      tailAlign = Alignment.centerRight;
      tailOffset = const Offset(5, 0);
    } else if (relative == 2) {
      tailAlign = Alignment.topCenter;
      tailOffset = const Offset(0, -5);
    } else if (relative == 3) {
      tailAlign = Alignment.centerLeft;
      tailOffset = const Offset(-5, 0);
    }
    return IgnorePointer(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: .6, end: 1),
        duration: _reducedFx ? Duration.zero : const Duration(milliseconds: 220),
        curve: Curves.easeOutBack,
        builder: (context, v, child) => Transform.scale(scale: v, child: child),
        child: Stack(clipBehavior: Clip.none, children: [
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
              decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(13), border: Border.all(color: edge, width: 1.2), boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 9, offset: Offset(0, 3)), BoxShadow(color: Color(0x22E2B64F), blurRadius: 8)]),
              child: Text(text, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFF173A29), fontSize: 11.5, fontWeight: FontWeight.w800)),
            ),
          ),
          Positioned.fill(
            child: Align(
              alignment: tailAlign,
              child: Transform.translate(
                offset: tailOffset,
                child: Transform.rotate(angle: .785398, child: Container(width: 10, height: 10, decoration: BoxDecoration(color: bg, border: Border.all(color: edge, width: 1)))),
              ),
            ),
          ),
        ]),
      ),
    );
  }

  // ───────────── Atılan taşlar ─────────────

  Widget _positionedDiscard(int seat, _Frame f, {required double cx, required double cy, bool canTake = false}) {
    final trails = _map(_state['discard_trails']);
    var trail = _list(trails['$seat']).map(_map).where((x) => x.isNotEmpty).toList();
    if (trail.isEmpty) {
      final latest = _map(_map(_state['discards'])['$seat']);
      if (latest.isNotEmpty) trail = <Map<String, dynamic>>[latest];
    }
    final tw = f.s(34).clamp(26.0, 50.0).toDouble();
    final th = tw * 1.45;
    final mine = seat == _viewerSeat;
    // Taş atılmadan önce de yerler belli olsun: her oyuncunun atma yeri silik bir
    // yuva olarak görünür; sıra bizdeyken bizim yuvamız parlar ve taş buraya sürüklenebilir.
    final dKey = _discardKeys.putIfAbsent(seat, () => GlobalKey());
    final optimistic = mine && '${_myOptimisticDiscard?['id']}' != _confirmedDiscardId ? _myOptimisticDiscard : null;
    if (optimistic != null && (trail.isEmpty || '${trail.last['id']}' != '${optimistic['id']}')) {
      trail = <Map<String, dynamic>>[...trail, optimistic];
    }
    // Uçarak gelen taş inene kadar yığında görünmez (iki kez görünmesin).
    final incoming = _incomingDiscard[seat];
    if (incoming != null && trail.isNotEmpty && ('${trail.last['id']}' == incoming || incoming == '__taken__${trail.last['id']}')) {
      trail = trail.sublist(0, trail.length - 1);
    }
    if (trail.isEmpty) {
      return Positioned(left: f.x(cx) - tw / 2 - 6, top: f.y(cy) - th / 2 - 6, child: KeyedSubtree(key: dKey, child: mine ? _myDiscardTarget(tw, th, null) : _emptyDiscardSlot(tw, th, false)));
    }
    if (trail.length > 3) trail = trail.sublist(trail.length - 3);
    final value = trail.last;
    final useful = '${_state['left_useful_tile_id'] ?? ''}' == '${value['id']}';
    final reason = useful ? '${_state['left_useful_reason'] ?? 'İŞİNE YARAR'}' : '';
    final pileBase = _discardPileView(trail, seat, tw, th, useful: useful, canTake: canTake, reason: reason);
    final pile = useful && !_reducedFx ? _UsefulDiscardPulse(child: pileBase) : pileBase;
    return Positioned(
      left: f.x(cx) - tw / 2 - 6,
      top: f.y(cy) - th / 2 - 6,
      child: KeyedSubtree(key: dKey, child: canTake
          ? Draggable<String>(
              data: '__left__',
              maxSimultaneousDrags: !_busy ? 1 : 0,
              dragAnchorStrategy: pointerDragAnchorStrategy,
              rootOverlay: true,
              hitTestBehavior: HitTestBehavior.opaque,
              feedback: Material(
                color: Colors.transparent,
                child: SizedBox(width: tw, height: th, child: TileWidget(tile: _tile({...value, 'useful': false}), skinId: _tileSkinForSeat(seat), bigNumber: _bigNumbers)),
              ),
              childWhenDragging: const SizedBox.shrink(), // alınan taşın soluk kopyası kalmaz
              onDragEnd: (details) => _handleExternalDragEnd('__left__', details, tw, th),
              child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => _takeLeftInto(null), child: pile),
            )
          : (mine ? _myDiscardTarget(tw, th, pile) : pile)),
    );
  }

  bool get _discardArmed => _draggingRackId != null && _canDiscardTile(_draggingRackId!);

  Widget _emptyDiscardSlot(double tw, double th, bool armed) => AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        width: tw + 12,
        height: th + 12,
        padding: const EdgeInsets.all(6),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          // Boş yuva yalnız taş sürüklenirken (atılabilir) belirir; diğer zamanlarda
          // görünmez. Eskiden silik bir çerçeve hep duruyordu ve ıstakanın üstünde
          // "gölge" gibi görünüyordu (rakip taşı alınca / taş uçarken ara ara).
          decoration: armed
              ? BoxDecoration(
                  borderRadius: BorderRadius.circular(tw * .18),
                  color: const Color(0x33FFD45A),
                  border: Border.all(color: const Color(0xFFFFD45A), width: 2),
                  boxShadow: const [BoxShadow(color: Color(0x66FFC24A), blurRadius: 16)],
                )
              : const BoxDecoration(),
          alignment: Alignment.center,
          child: Text(armed ? 'AT' : '', style: TextStyle(fontFamily: OkeyXFonts.number, fontSize: tw * .34, color: const Color(0xFFFFE7A0))),
        ),
      );

  /// Bizim atma yerimiz: ıstakadan sürüklenen taş buraya bırakılınca atılır.
  Widget _myDiscardTarget(double tw, double th, Widget? pile) => DragTarget<String>(
        onWillAcceptWithDetails: (d) => !d.data.startsWith('__') && _canDiscardTile(d.data),
        onAcceptWithDetails: (d) => unawaited(_discardTile(d.data, dropTopLeft: d.offset)),
        builder: (context, cand, _) => ValueListenableBuilder<String?>(
          valueListenable: _dragIdN,
          builder: (context, __, ___) {
            final armed = _discardArmed || cand.isNotEmpty;
            // Taş atma alanının üstüne gelince alan hafifçe büyür: "bırak, atılır".
            final hot = cand.isNotEmpty;
            final Widget body = pile == null
                ? _emptyDiscardSlot(tw, th, armed)
                : AnimatedContainer(
                    duration: const Duration(milliseconds: 140),
                    decoration: armed ? BoxDecoration(borderRadius: BorderRadius.circular(tw * .2), boxShadow: [BoxShadow(color: const Color(0xFFFFC24A).withValues(alpha: hot ? .85 : .45), blurRadius: hot ? 22 : 18, spreadRadius: hot ? 2 : 1)]) : null,
                    child: pile,
                  );
            return AnimatedScale(scale: hot ? 1.08 : 1.0, duration: const Duration(milliseconds: 120), curve: Curves.easeOutCubic, child: body);
          },
        ),
      );

  Widget _discardPileView(List<Map<String, dynamic>> trail, int seat, double tw, double th, {bool useful = false, bool canTake = false, String reason = ''}) {
    final count = trail.length;
    final glow = useful || canTake;
    return TweenAnimationBuilder<double>(
      key: ValueKey('discard-pile-$seat-${trail.last['id']}-$count'),
      // Uçarak gelen taş zaten yerine indi: yığında ikinci bir "iniş" oynamaz.
      duration: _reducedFx || _flownDiscardIds.contains('${trail.last['id']}') ? Duration.zero : const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
      tween: Tween(begin: 0, end: 1),
      // Atılan taş çuhaya yumuşakça oturur: dönme/zıplama yok.
      builder: (context, v, child) => Opacity(
        opacity: (.4 + .6 * v).clamp(0.0, 1.0),
        child: Transform.translate(offset: Offset(0, -th * .08 * (1 - v)), child: Transform.scale(scale: 1.04 - .04 * v, child: child)),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(
          width: tw + 12,
          height: th + 12,
          // Yalnız en son atılan taş görünür (altında yığın görüntüsü yok).
          child: Stack(clipBehavior: Clip.none, children: [
            for (var i = count - 1; i < count; i++)
              Positioned(
                left: 6.0,
                top: 6.0,
                width: tw,
                height: th,
                child: Opacity(
                  opacity: 1,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(tw * .16),
                      boxShadow: i == count - 1 && glow
                          ? [
                              BoxShadow(color: const Color(0xFFFFC24A).withValues(alpha: .85), spreadRadius: 2.2),
                              BoxShadow(color: const Color(0xFFFFC24A).withValues(alpha: .45), blurRadius: 18),
                            ]
                          : const [],
                    ),
                    child: TileWidget(tile: _tile({...trail[i], 'useful': false}), skinId: _tileSkinForSeat(seat), bigNumber: _bigNumbers),
                  ),
                ),
              ),
          ]),
        ),
      ]),
    );
  }

  // ───────────── Soldan al ipucu ─────────────

  Map<String, dynamic>? _leftHint() {
    if (!_assisted || !_canMove || _busy || '${_state['phase']}' != 'draw' || _viewer['opened'] == true || _isDuz) return null;
    final opp = _map(_state['left_opening_opportunity']);
    if (opp.isEmpty) return null;
    final latest = _map(_map(_state['discards'])['${_relativeSeat(3)}']);
    if (latest.isEmpty || '${latest['id']}' != '${opp['tile_id']}') return null;
    return {...opp, 'tile': latest};
  }

  String _tileColorName(Map<String, dynamic> t) => switch ('${t['c']}') {
        'red' => 'kırmızı',
        'blue' => 'mavi',
        'black' => 'siyah',
        'yellow' => 'sarı',
        _ => '',
      };

  Widget _leftHintBar(Map<String, dynamic> hint, _Frame f) {
    final kind = '${hint['kind'] ?? ''}';
    final tile = _map(hint['tile']);
    final pairsOnly = kind == 'pairs';
    final value = pairsOnly
        ? '${_integer(hint['current_pair_count'])}/5 → ${_integer(hint['pair_count'])}/5'
        : '${_integer(hint['current_series_score'])} → ${_integer(hint['series_score'])}';
    final tileName = tile['joker'] == true ? 'okey' : '${_tileColorName(tile)} ${_integer(tile['n'])}'.trim();
    return TablePlate(
      radius: 14,
      padding: const EdgeInsets.fromLTRB(10, 4, 5, 4),
      borderColor: OkeyXColors.cyan.withValues(alpha: .55),
      shadows: [BoxShadow(color: OkeyXColors.cyan.withValues(alpha: .18), blurRadius: 18)],
      child: Row(children: [
        const Icon(Icons.auto_awesome_rounded, size: 16, color: OkeyXColors.cyan),
        const SizedBox(width: 7),
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Text.rich(TextSpan(children: [
                const TextSpan(text: 'Soldaki '),
                TextSpan(text: tileName, style: const TextStyle(color: OkeyXColors.mint, fontWeight: FontWeight.w900)),
                TextSpan(text: hint['improves'] == true ? ' işine yarar' : (pairsOnly ? ' ile çift açabilirsin' : ' ile açabilirsin')),
              ]), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: OkeyXColors.cream)),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(color: const Color(0x66000000), borderRadius: BorderRadius.circular(8)),
                child: Text(value, style: const TextStyle(fontFamily: OkeyXFonts.number, fontSize: 12, color: OkeyXColors.cream)),
              ),
            ]),
          ),
        ),
        const SizedBox(width: 6),
        OkxButton.ghost(label: 'SADECE AL', height: 28, fontSize: 10.5, padding: const EdgeInsets.symmetric(horizontal: 10), onTap: _busy ? null : () => _takeLeftInto(null)),
        const SizedBox(width: 6),
        OkxButton.green(label: 'AL VE AÇ', icon: Icons.layers_rounded, height: 28, fontSize: 10.5, padding: const EdgeInsets.symmetric(horizontal: 10), onTap: _busy ? null : () => unawaited(_takeLeftAndOpen(kind))),
      ]),
    );
  }

  Future<void> _takeLeftAndOpen(String kind) async {
    await _takeLeftIntoSlot(null);
    if (!mounted || '${_state['phase']}' != 'discard') return;
    if (kind != 'pairs' && _actions['open_series'] == true) {
      await _openSeriesRespectingRack();
    } else if (kind != 'series' && _actions['open_pairs'] == true) {
      await _openPairsRespectingRack();
    } else {
      _tableNotice('Taş alındı. Taşları dizip SERİ AÇ’a bas.');
    }
  }

  // ───────────── Açılış çubuğu ve aksiyonlar ─────────────

  // Masa düğmeleri parmakla rahat basılsın: daha yüksek, daha büyük yazı;
  // basılabilir olan düğme renkli, basılamayan sönük.
  Widget _barButton(String label, IconData icon, bool enabled, VoidCallback action, {bool primary = false, bool green = false}) => Padding(
        padding: const EdgeInsets.only(left: 6),
        child: OkxButton(
          label: label,
          icon: icon,
          height: 38,
          fontSize: 12.5,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          style: green && enabled ? OkxButtonStyle.green : primary || enabled ? OkxButtonStyle.brass : OkxButtonStyle.ghost,
          onTap: enabled && !_busy ? action : null,
        ),
      );

  Widget _infoBar(String title, String detail, {bool ready = false}) => TablePlate(
        radius: 10,
        padding: const EdgeInsets.fromLTRB(9, 4, 9, 4),
        shadows: const [BoxShadow(color: Color(0x59000000), blurRadius: 7, offset: Offset(0, 2))],
        child: Row(children: [
          Text(title, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, color: ready ? const Color(0xFF3CCF8E) : const Color(0xFFFFD98A))),
          const SizedBox(width: 7),
          Expanded(child: Text(detail, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: OkeyXColors.muted))),
        ]),
      );

  /// 101 açılış sayacı: büyük rakam, pirinç çerçeve, dolan altın şerit.
  /// Hazır olunca zümrüt ışık; hiçbir zaman ıstakanın üstüne taşmaz.
  Widget _openingMeterBar(int value, int target, {required bool canOpen, int pairs = -1, int pairTarget = 5, bool pairReady = false}) {
    final t = target <= 0 ? 1 : target;
    final ready = canOpen;
    final reached = value >= t;
    final p = (value / t).clamp(0.0, 1.0).toDouble();
    const emerald = Color(0xFF3CCF8E);
    final accent = ready || reached ? emerald : value >= t * .8 ? const Color(0xFFFFC24A) : const Color(0xFFFFE3A0);
    return LayoutBuilder(builder: (context, c) {
      final tight = c.maxWidth < 190;
      Widget shrink(Widget w) => tight ? Flexible(flex: 3, child: w) : w;
      return AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        padding: const EdgeInsets.fromLTRB(9, 2, 9, 3),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(11),
          gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF1A2234), Color(0xFF070C18)]),
          border: Border.all(color: ready ? emerald : const Color(0xFFD2A050), width: ready ? 1.8 : 1.5),
          boxShadow: [
            const BoxShadow(color: Color(0x80000000), blurRadius: 8, offset: Offset(0, 3)),
            if (ready) BoxShadow(color: emerald.withValues(alpha: .45), blurRadius: 14),
          ],
        ),
        child: Row(children: [
          shrink(FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
              _FlashCount(
                value: value,
                reduced: _reducedFx,
                builder: (v, flash) => Text('$v', style: TextStyle(fontFamily: OkeyXFonts.number, fontSize: 21, height: 1, color: flash ?? accent, shadows: [Shadow(color: (flash ?? accent).withValues(alpha: .45), blurRadius: 8)])),
              ),
              Text(' / $t', style: const TextStyle(fontFamily: OkeyXFonts.number, fontSize: 12, height: 1, color: Color(0xB3FFE9B0))),
            ]),
          )),
          // Çift sayısı da hep görünür: seri puanının yanında ÇİFT x/5.
          if (pairs >= 0) ...[
            const SizedBox(width: 7),
            shrink(Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8),
                color: (pairReady || pairs >= pairTarget ? emerald : const Color(0xFF6CE5FF)).withValues(alpha: .14),
                border: Border.all(color: (pairReady || pairs >= pairTarget ? emerald : const Color(0xFF6CE5FF)).withValues(alpha: .7)),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                  Text('ÇİFT $pairs/$pairTarget', style: TextStyle(fontFamily: OkeyXFonts.number, fontSize: 14, height: 1, letterSpacing: .4, color: pairReady || pairs >= pairTarget ? emerald : const Color(0xFF6CE5FF))),
                ]),
              ),
            )),
          ],
          const SizedBox(width: 8),
          Expanded(
            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (!tight)
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    ready ? 'AÇABİLİRSİN' : reached ? 'PERLERİ DÜZENLE' : '${t - value} KALDI',
                    maxLines: 1,
                    softWrap: false,
                    style: TextStyle(fontSize: 8.5, fontWeight: FontWeight.w900, letterSpacing: .7, color: accent),
                  ),
                ),
              const SizedBox(height: 3),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: SizedBox(
                  height: 6,
                  child: Stack(fit: StackFit.expand, children: [
                    const ColoredBox(color: Color(0x66000000)),
                    FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: p,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(colors: ready || reached ? const [Color(0xFF1F8F5D), emerald] : const [Color(0xFFFFA928), Color(0xFFFFE36B)]),
                        ),
                      ),
                    ),
                  ]),
                ),
              ),
            ]),
          ),
        ]),
      );
    });
  }

  Widget _openBar(_Frame f, {Map<String, dynamic>? leftHint}) {
    final phase = '${_state['phase']}';
    if (_state['started'] != true || phase == 'finished' || phase == 'waiting') return const SizedBox.shrink();
    final arrangedScore = _localRackSeriesScore();
    final arrangedPairs = _localRackPairCount();
    // Puan sunucudaki 101 kuralıyla aynı hesaplanır (okey, temsil edebildiği
    // en yüksek değeri alır). Soldan alınan taşla açılış önizlemesi de sayılır.
    // X/101 yalnız ıstakada ŞU AN geçerli dizili perleri gösterir; sunucunun
    // elden bulabildiği en iyi açılış (yardımlı ipucu) göstergeye karışmaz.
    // Per bozulunca, taş eklenip çıkarılınca her çizimde yeniden hesaplanır.
    final score = arrangedScore;
    final pairs = _assisted ? math.max(arrangedPairs, _integer(_state['opening_preview_pairs'])) : arrangedPairs;
    final threshold = _integer(_state['min_opening_score'], fallback: 101);
    final pairThreshold = _integer(_state['min_opening_pairs'], fallback: 5);
    final opened = _viewer['opened'] == true;
    final pairOpened = opened && '${_viewer['opening_mode']}' == 'pairs';
    final rackValue = _integer(_viewer['rack_value']);
    final handCount = _integer(_viewer['hand_count'], fallback: _serverHand.length);

    final buttons = <Widget>[];
    // Klasik Okey: göstergenin aynısı eldeyse ilk turda GÖSTERGE (ödül).
    if (_isDuz && _actions['show_indicator'] == true) {
      buttons.add(_barButton('GÖSTERGE!', Icons.visibility_rounded, true, () async {
        final out = await _act('show_indicator');
        if (out?['ok'] == true) {
          unawaited(GameAudio.sfx('coin_shower', enabled: _soundEnabled, volume: .8));
          final bonus = _integer(_map(out?['payload'])['bonus']);
          if (bonus > 0) _tableNotice('Göstergeyi gösterdin • +${_compactMoney(bonus)} altın');
        }
      }, primary: true));
    }
    if (_myTurn && phase == 'discard') {
      if (_isDuz) {
        buttons.add(_barButton('BİTİR', Icons.emoji_events_rounded, _actions['finish'] == true, () => unawaited(_duzFinish()), primary: true));
      } else {
        if (_actions['return_left'] == true) {
          buttons.add(_barButton('GERİ BIRAK', Icons.keyboard_return_rounded, true, () => _act('return_left')));
        } else if (_actions['undo_opening'] == true || _actions['undo_layoff'] == true) {
          buttons.add(_barButton('GERİ TOPLA', Icons.restore_rounded, true, () => _act(_actions['undo_opening'] == true ? 'undo_opening' : 'undo_layoff')));
        }
        // Yardımsız masada işleme elle yapılır (taşı pere sürükle).
        if (_assisted && (opened || _actions['auto_layoff'] == true)) {
          buttons.add(_barButton('HEPSİNİ İŞLE', Icons.call_merge_rounded, _actions['auto_layoff'] == true, () => _act('auto_layoff'), green: true));
        } else if (!_assisted && opened && !pairOpened) {
          buttons.add(_barButton('İŞLE', Icons.call_merge_rounded, true, () => _tableNotice('İşlemek için taşı masadaki perin üstüne sürükle.'), green: true));
        }
        // Pair-opening is a distinct 101 lane: once a player opens pairs,
        // do not offer a misleading series-opening action.
        // Açmamış oyuncuya SERİ AÇ; seriyle açmış oyuncuya yalnız gerçekten
        // yeni per kurabildiğinde YENİ PER (ör. iki 3 + soldan gelen 3).
        if (!pairOpened && !opened) {
          final canOpenSeries = _actions['open_series'] == true;
          final seriesLabel = canOpenSeries ? 'SERİ AÇ' : score < threshold ? 'SERİ AÇ −${threshold - score}' : 'DİZİMİ DÜZENLE';
          buttons.add(_barButton(seriesLabel, Icons.layers_rounded, canOpenSeries, () => unawaited(_openSeriesRespectingRack()), primary: true));
        } else if (opened && !pairOpened && _actions['open_series'] == true) {
          buttons.add(_barButton('YENİ PER', Icons.layers_rounded, true, () => unawaited(_openSeriesRespectingRack()), primary: true));
        }
        // Seriyle açan oyuncu, masada çift alanı varsa ÇİFT EKLE ile çift işler.
        final pairArea = _list(_state['melds']).any((m) => '${_map(m)['kind']}' == 'pair');
        final addMode = pairOpened || (opened && pairArea);
        buttons.add(_barButton(
          addMode ? 'ÇİFT EKLE' : 'ÇİFT AÇ $pairs/$pairThreshold',
          Icons.copy_all_rounded,
          addMode ? _actions['add_pairs'] == true : _actions['open_pairs'] == true,
          () => addMode ? _addPairsRespectingRack() : _openPairsRespectingRack(),
        ));
      }
    } else if (_myTurn && phase == 'draw') {
      if (leftHint != null) {
        final kind = '${leftHint['kind'] ?? ''}';
        buttons.add(_barButton('SADECE AL', Icons.call_received_rounded, true, () => _takeLeftInto(null)));
        buttons.add(_barButton('AL VE AÇ', Icons.auto_awesome_rounded, true, () => unawaited(_takeLeftAndOpen(kind)), primary: true));
      } else {
        // Draw phase is communicated by the stock itself (ruby pulse/glow and
        // tap target). Do not fill the action rail with inert ÇEK/AT buttons.
      }
    } else if (!_isDuz && phase != 'finished' && phase != 'waiting') {
      // Keep the action rail in a predictable place even while another seat
      // is drawing or discarding. Disabled controls explain the next action.
      if (pairOpened) {
        buttons.add(_barButton('ÇİFT MODU', Icons.copy_all_rounded, false, () {}, primary: true));
      } else if (opened) {
        // Seriyle açmış oyuncuya artık "SERİ AÇ" gösterilmez: sırası gelince işler.
        buttons.add(_barButton('İŞLE', Icons.call_merge_rounded, false, () {}, primary: true));
      } else {
        final seriesLabel = score < threshold ? 'SERİ AÇ −${threshold - score}' : 'SIRA BEKLENİYOR';
        buttons.add(_barButton(seriesLabel, Icons.layers_rounded, false, () {}, primary: true));
        buttons.add(_barButton('ÇİFT $pairs/$pairThreshold', Icons.copy_all_rounded, false, () {}));
      }
    }

    final Widget meter;
    if (_isDuz) {
      meter = _infoBar('KLASİK OKEY', _state['duz_can_finish'] == true ? 'BİTİR’e bas!' : 'Taş çek • diz • son taşla bitir', ready: _state['duz_can_finish'] == true);
    } else if (opened) {
      meter = _infoBar(
        pairOpened ? 'ÇİFT AÇTIN • ${_integer(_viewer['opening_pairs'])}' : 'AÇTIN • ${_integer(_viewer['opening_score'])}',
        'Elinde $handCount taş • $rackValue puan',
        ready: true,
      );
    } else {
      meter = _openingMeterBar(score, threshold, canOpen: _actions['open_series'] == true, pairs: pairs, pairTarget: pairThreshold, pairReady: _actions['open_pairs'] == true);
    }

    return LayoutBuilder(builder: (context, constraints) {
      // Çubuk ıstakanın üstündeki 42 tasarım pikseline sığar. İkinci satıra
      // geçmez; işlem butonları kendi yatay kaydırma alanında kalır.
      final available = constraints.maxWidth;
      final meterWidth = (available * (buttons.isEmpty ? .56 : .42)).clamp(150.0, 300.0).toDouble();
      return SizedBox(
        height: constraints.maxHeight.isFinite ? constraints.maxHeight : f.y(44),
        child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          SizedBox(width: meterWidth, height: f.y(36), child: meter),
          const SizedBox(width: 5),
          Expanded(
            child: buttons.isEmpty
                ? const SizedBox.shrink()
                // Kaydırma yok: butonlar satıra sığar, gerekirse yazıları küçülür.
                : Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                    for (final b in buttons) Flexible(child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerRight, child: b)),
                  ]),
          ),
        ]),
      );
    });
  }

  // ───────────── Istaka ─────────────

  String get _viewerRackStyle {
    for (final raw in _list(_state['players'])) {
      final p = _map(raw);
      if (_integer(p['seat']) == _viewerSeat) {
        return realRackStyle(equipped: '${_map(p['loadout'])['rack'] ?? ''}', local: widget.preferences.rackStyle);
      }
    }
    return realRackStyle(local: widget.preferences.rackStyle);
  }

  Widget _rack(bool compact) {
    final byId = <String, Map<String, dynamic>>{
      for (final tile in _serverHand) '${tile['id']}': tile,
    };
    return KeyedSubtree(
      key: _rackKey,
      child: RealRack(
        style: _viewerRackStyle,
        active: _myTurn && _state['started'] == true,
        row0: _rackSlotRow(0, byId, compact),
        row1: _rackSlotRow(_rackCols, byId, compact),
      ),
    );
  }

  // ───────────── Oyuncu kartı ve hediyeler ─────────────

  int _giftCooldownLeft(String id, int nowMs) {
    // Hediyeye özel bekleme ve gönderen başına genel bekleme (sunucuyla aynı kural):
    // bir hediye atınca 5 sn (gösteri 10 sn) hiçbir hediye atılamaz.
    final until = math.max(_giftCooldownUntil[id] ?? 0, _giftGlobalUntil);
    return until > nowMs ? ((until - nowMs) / 1000).ceil() : 0;
  }

  int _giftGlobalUntil = 0;

  Future<void> _showPlayerCard(Map<String, dynamic> player) async {
    final seat = _integer(player['seat']);
    final pid = '${player['player_id'] ?? ''}'.trim();
    final name = '${player['name'] ?? 'Oyuncu'}';
    final mine = seat == _viewerSeat;
    final isHost = _viewerSeat == _integer(_state['owner_seat']);
    final waiting = '${_state['phase']}' == 'waiting' || _state['started'] != true;
    final giftsOn = _state['gifts_enabled'] != false;
    // Her yerdeki ortak profil kartı; masaya özel düğmeler eklenir.
    await showPlayerProfileSheet(
      context,
      api: _voiceApi,
      playerId: pid,
      seed: player,
      social: !mine && pid.isNotEmpty,
      // Hediye listesi profilin içinde: dokunulan hediye doğrudan bu oyuncuya gider.
      gifts: !mine && giftsOn && seat >= 0 ? _profileGifts() : const [],
      onGift: !mine && giftsOn && seat >= 0 ? (id) => unawaited(_sendGift(id, seat)) : null,
      actions: [
        if (!mine && pid.isNotEmpty) ProfileAction(_mutedIds.contains(pid) ? 'Sesini Aç' : 'Sessize Al', Icons.volume_off_rounded, () => unawaited(_toggleTableMute(pid, name))),
        if (!mine && pid.isNotEmpty) ProfileAction('Altın Gönder', Icons.paid_rounded, () => unawaited(_sendCoinsAtTable(pid, name))),
        if (!mine && isHost && waiting && seat >= 0) ProfileAction('Masadan At', Icons.logout_rounded, () => unawaited(_confirmKickPlayer(seat, name)), danger: true),
      ],
    );
  }

  static const _treatGiftIds = {'tea', 'coffee', 'simit', 'lokum', 'doner', 'ayran'};

  List<ProfileGift> _profileGifts() => [
        for (final g in _kGifts)
          if (g.style != 'big')
          ProfileGift(
            g.id,
            g.name,
            g.style == 'stick' ? 'Şaka' : _treatGiftIds.contains(g.id) ? 'İkram' : g.style == 'float' ? 'Sevgi' : 'Eğlence',
            GiftArtIcon(g.id, size: 38),
          ),
      ];

  Future<void> _legacyPlayerCard(Map<String, dynamic> player) async {
    final seat = _integer(player['seat']);
    if (seat == _viewerSeat) {
      await _showPlayerProfile(player);
      return;
    }
    final relative = (seat - _viewerSeat + 4) % 4;
    final align = switch (relative) {
      1 => const Alignment(.92, -.15),
      2 => const Alignment(0, -.55),
      _ => const Alignment(-.92, -.15),
    };
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'kapat',
      barrierColor: const Color(0x66000000),
      transitionDuration: _reducedFx ? Duration.zero : const Duration(milliseconds: 200),
      transitionBuilder: (context, anim, _, child) => FadeTransition(
        opacity: anim,
        child: ScaleTransition(scale: Tween<double>(begin: .92, end: 1).animate(CurvedAnimation(parent: anim, curve: Curves.easeOutBack)), alignment: align, child: child),
      ),
      pageBuilder: (dialogContext, _, __) => SafeArea(
        child: Align(
          alignment: align,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Material(
              color: Colors.transparent,
              child: _PlayerCardBody(
                state: this,
                player: player,
                onClose: () => Navigator.of(dialogContext).pop(),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// En son hediye atılan koltuk: hızlı şerit o kişiyle açılır.
  int _lastGiftSeat = -99;

  Future<void> _openGiftPicker({int? targetSeat}) async {
    final others = [_relativeSeat(1), _relativeSeat(2), _relativeSeat(3)].map(_playerAtSeat).where((p) => p.isNotEmpty).toList();
    if (others.isEmpty) {
      _tableNotice('Masada hediye gönderecek kimse yok.');
      return;
    }
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'kapat',
      transitionDuration: _reducedFx ? Duration.zero : const Duration(milliseconds: 160),
      transitionBuilder: (context, anim, _, child) => FadeTransition(opacity: anim, child: child),
      barrierColor: const Color(0x22000000),
      pageBuilder: (dialogContext, _, __) => SafeArea(
        child: Align(
          // Hızlı şerit masanın ortasında, ıstakanın üstünde açılır; masa görünür kalır.
          alignment: const Alignment(0, .30),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            child: Material(
              color: Colors.transparent,
              child: _PlayerCardBody(
                state: this,
                player: others.firstWhere((p) => targetSeat != null ? _integer(p['seat']) == targetSeat : _integer(p['seat']) == _lastGiftSeat, orElse: () => others.first),
                giftMode: true,
                targets: others,
                onClose: () => Navigator.of(dialogContext).pop(),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<bool> _sendGift(String giftId, int toSeat) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (_giftCooldownLeft(giftId, now) > 0) {
      _tableNotice('Yeni hediye için ${_giftCooldownLeft(giftId, now)} sn bekle.');
      return false;
    }
    final ok = await _sendChat('gift', giftId, toSeat: toSeat);
    if (ok) {
      if (toSeat >= 0) _lastGiftSeat = toSeat;
      final big = _kGifts.any((g) => g.id == giftId && g.style == 'big');
      final at = DateTime.now().millisecondsSinceEpoch;
      _giftCooldownUntil[giftId] = at + (big ? 6000 : 3000);
      final wait = big ? 10000 : 5000;
      _giftGlobalUntil = at + (toSeat == -1 ? math.min(10000, (wait * 1.5).round()) : wait);
      if (mounted) setState(() {});
    }
    return ok;
  }

  // ───────────── Hediye efektleri ─────────────

  Offset _reactionAnchor(int? seat, Size size) {
    if (seat == null) return Offset(size.width * .5, size.height * .45);
    final relative = (seat - _viewerSeat + 4) % 4;
    final p = switch (relative) {
      0 => const Offset(64, 356),
      1 => const Offset(958, 173),
      2 => const Offset(447, 35),
      _ => const Offset(42, 173),
    };
    // Üst oyuncu ortalanmış satırda; avatar, isim plakasının solunda durur.
    return Offset(p.dx / 1000 * size.width, p.dy / 450 * size.height);
  }

  /// Hediyenin uçacağı/çarpacağı noktayı, oyuncunun gerçek avatar
  /// konumundan bulur (ekran boyutundan bağımsız). Bulunamazsa koltuk
  /// haritasındaki yaklaşık konuma düşer.
  Offset _giftAnchor(int? seat, Size size, BuildContext overlayContext) {
    if (seat != null && seat >= 0) {
      // Önce bekleme odası koltuğu (açıksa), sonra masadaki avatar.
      for (final key in [_waitingAvatarKeys[seat], _avatarKeys[seat]]) {
        try {
          final avatar = key?.currentContext?.findRenderObject();
          final overlay = overlayContext.findRenderObject();
          if (avatar is RenderBox && overlay is RenderBox && avatar.hasSize && overlay.hasSize && avatar.attached && overlay.attached) {
            final global = avatar.localToGlobal(avatar.size.center(Offset.zero));
            return overlay.globalToLocal(global);
          }
        } catch (_) {}
      }
    }
    return _reactionAnchor(seat, size);
  }

  Widget _giftOverlay() => LayoutBuilder(
        builder: (context, constraints) {
          final size = Size(constraints.maxWidth, constraints.maxHeight);
          final def = _giftByIdOrName(_giftId, _giftKind);
          if (def?.style == 'big') return const SizedBox.shrink();
          final tableGift = _giftToSeat == -1;
          final fxId = def?.id ?? _giftKind.toLowerCase();
          final thrown = def?.style == 'stick';
          return TweenAnimationBuilder<double>(
            key: ValueKey('${_giftEventId ?? ''}-$_giftKind'),
            tween: Tween(begin: 0.0, end: 1.0),
            // Hediye animasyonu "azaltılmış efekt" modunda da oynar (hediyenin kendisi bu).
            duration: const Duration(milliseconds: 2600),
            onEnd: () {
              // Efekt bitti: son kare ekranda takılı kalmasın.
              final id = _giftEventId;
              Future<void>.delayed(const Duration(milliseconds: 60), () {
                if (mounted && _giftEventId == id && _giftKind.isNotEmpty) {
                  setState(() { _giftKind = ''; _giftText = ''; _giftToSeat = null; _giftFromSeat = null; _impactSeat = null; _impactKind = ''; });
                }
              });
            },
            builder: (context, value, _) {
              if (value >= .995) return const SizedBox.shrink();
              final from = _giftAnchor(_giftFromSeat, size, context);
              final to = tableGift ? Offset(size.width * .5, size.height * .40) : _giftAnchor(_giftToSeat, size, context);
              const flight = .30;
              // Atılanlar hızlanarak gider; ikram ve sevgi hediyeleri yavaşlayarak süzülür.
              final travel = (thrown ? Curves.easeInCubic : Curves.easeOutCubic).transform((value / flight).clamp(0.0, 1.0));
              final point = Offset.lerp(from, to, travel) ?? to;
              final arc = math.sin(math.pi * travel) * math.min(thrown ? 110.0 : 50.0, (to - from).distance * (thrown ? .30 : .15));
              final artSize = math.max(40.0, size.shortestSide * .12);
              final impact = ((value - flight) / (1 - flight)).clamp(0.0, 1.0);
              final targets = tableGift ? [_viewerSeat, _relativeSeat(1), _relativeSeat(2), _relativeSeat(3)].map((s) => _giftAnchor(s, size, context)).toList() : [to];
              return Stack(clipBehavior: Clip.none, children: [
                if (value < flight)
                  Positioned(
                    left: point.dx - artSize / 2,
                    top: point.dy - artSize / 2 - arc,
                    child: Transform.rotate(
                      angle: thrown ? travel * math.pi * 4 : math.sin(travel * math.pi) * .08,
                      child: Transform.scale(
                        scale: thrown ? .7 + .5 * math.sin(travel * math.pi) : .75 + .25 * travel,
                        child: GiftArtIcon(fxId, size: artSize),
                      ),
                    ),
                  ),
                if (value >= flight)
                  for (final t in targets)
                    Positioned(
                      left: t.dx - artSize * 2,
                      top: t.dy - artSize * 2,
                      width: artSize * 4,
                      height: artSize * 4,
                      // Ekranın sağ yarısındaki oyuncuda efekt ekranın ortasına doğru
                      // açılır; üstteki oyuncuda yükselen efektler aşağı kaydırılır.
                      child: CustomPaint(painter: _GiftFxPainter(kind: fxId, t: impact, unit: artSize, dir: t.dx > size.width * .5 ? -1 : 1, lift: math.max(0.0, artSize * 1.8 - t.dy))),
                    ),
              ]);
            },
          );
        },
      );

  /// Büyük hediye: TikTok tarzı tam ekran kısa gösteri.
  Widget _bigGiftOverlay() {
    final big = _bigGift;
    if (big == null) return const SizedBox.shrink();
    return IgnorePointer(
      child: TweenAnimationBuilder<double>(
        key: ValueKey(big.key),
        tween: Tween(begin: 0, end: 1),
        duration: _reducedFx ? const Duration(milliseconds: 1) : const Duration(milliseconds: 2800),
        builder: (context, v, _) {
          final appear = Curves.easeOutBack.transform((v / .22).clamp(0.0, 1.0));
          final fade = v < .82 ? 1.0 : (1 - (v - .82) / .18).clamp(0.0, 1.0);
          return Opacity(
            opacity: fade,
            child: Stack(alignment: Alignment.center, children: [
              Positioned.fill(child: ColoredBox(color: Color.fromRGBO(0, 0, 0, .45 * appear.clamp(0.0, 1.0)))),
              Positioned.fill(child: GiftShow(key: ValueKey('show-${big.key}'), id: big.id, reduced: _reducedFx)),
              Positioned(
                bottom: 40,
                left: 0,
                right: 0,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                Opacity(
                  opacity: ((v - .12) / .2).clamp(0.0, 1.0),
                  child: OkxLeather(
                    radius: 999,
                    stitch: true,
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                    borderColor: OkeyXColors.gold,
                    child: Text.rich(
                      TextSpan(children: [
                        TextSpan(text: big.from, style: const TextStyle(color: Color(0xFFFFE3A0))),
                        TextSpan(text: big.to.isEmpty ? '  masaya  ' : '  →  '),
                        if (big.to.isNotEmpty) TextSpan(text: big.to, style: const TextStyle(color: Color(0xFFFFE3A0))),
                        TextSpan(text: '  •  ${big.name}', style: const TextStyle(color: OkeyXColors.mint)),
                      ]),
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: OkeyXColors.cream),
                    ),
                  ),
                ),
              ]),
              ),
            ]),
          );
        },
      ),
    );
  }

  // ───────────── Açılış duyurusu ─────────────

  /// El açma bildirimi: ekranın ortasını kapatan büyük kutu yerine üst
  /// kısımda ince altın şerit ("Eylül Seri Açtı! (+101)"), kısa sürede kaybolur.
  Widget _openingSplash() {
    final player = _playerAtSeat(_openingSplashSeat);
    final pairs = _openingSplashMode == 'pairs';
    final value = _openingSplashValue;
    final mine = _openingSplashSeat == _viewerSeat;
    final name = mine ? 'Sen' : '${player['name'] ?? 'Oyuncu'}';
    final text = '$name ${pairs ? 'Çift' : 'Seri'} Açtı!';
    final badge = pairs ? '$value çift' : '+$value';
    return IgnorePointer(
      child: LayoutBuilder(builder: (context, c) {
        final f = _Frame(c.maxWidth, c.maxHeight);
        return Align(
          alignment: const Alignment(0, -.46),
          child: TweenAnimationBuilder<double>(
            key: ValueKey(_openingSplashKey),
            duration: _reducedFx ? Duration.zero : const Duration(milliseconds: 220),
            tween: Tween(begin: 0, end: 1),
            curve: Curves.easeOutCubic,
            builder: (context, v, child) => Opacity(opacity: v.clamp(0.0, 1.0), child: Transform.translate(offset: Offset(0, -10 * (1 - v)), child: child)),
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: f.s(14).clamp(10.0, 18.0).toDouble(), vertical: f.s(6).clamp(4.0, 8.0).toDouble()),
              decoration: BoxDecoration(
                gradient: const LinearGradient(colors: [Color(0xFFFFF0B8), Color(0xFFE9B450), Color(0xFFFFE7A0)]),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFA8661C), width: 1.2),
                boxShadow: const [BoxShadow(color: Color(0x88000000), blurRadius: 10, offset: Offset(0, 4))],
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                _miniSeatAvatar(player.isEmpty ? {'name': name} : player, 20),
                const SizedBox(width: 7),
                Text(text, style: TextStyle(fontFamily: OkeyXFonts.serif, fontWeight: FontWeight.w700, fontSize: f.s(17).clamp(13.0, 20.0).toDouble(), color: const Color(0xFF2A1A08))),
                const SizedBox(width: 6),
                Text('($badge)', style: TextStyle(fontFamily: OkeyXFonts.number, fontSize: f.s(15).clamp(12.0, 18.0).toDouble(), color: const Color(0xFF6B3A06))),
              ]),
            ),
          ),
        );
      }),
    );
  }

  Widget _eventBanner() {
    final penalty = _eventType == 'rule_penalty' || _eventType == 'useful_discard' || _eventType == 'okey_discard' || _eventType == 'okey_taken';
    return TweenAnimationBuilder<double>(
      key: ValueKey('$_seenEventSequence-$_eventType-$_eventText'),
      duration: _reducedFx ? Duration.zero : const Duration(milliseconds: 260),
      tween: Tween(begin: 0, end: 1),
      curve: Curves.easeOutBack,
      builder: (context, value, child) => Transform.translate(offset: Offset(0, -14 * (1 - value)), child: Opacity(opacity: value.clamp(0.0, 1.0), child: child)),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 460),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: penalty ? const Color(0xF27A2218) : const Color(0xF2150D2A),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: penalty ? OkeyXColors.danger : OkeyXColors.line2),
          boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 12)],
        ),
        child: Text(_eventText, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12, color: Color(0xFFFFE9B0))),
      ),
    );
  }

  // Efekt katmanı konumları (1000×450 taslak çerçevesinin oranları).
  Offset _fxSeatAnchor(int seat) {
    final relative = (seat - _viewerSeat + 4) % 4;
    return switch (relative) {
      0 => const Offset(.64, .80),
      1 => const Offset(.958, .385),
      2 => const Offset(.447, .078),
      _ => const Offset(.042, .385),
    };
  }

  Future<void> _initTableAudio() async {
    // Lobby music never leaks into the table. Table ambience and radio are
    // explicit, independently controllable table audio sources.
    await GameAudio.stopLobby();
    await GameAudio.setVolumes(
      music: widget.preferences.musicVolume,
      radio: _radioVolume,
      ambience: _ambienceVolume,
      sfx: _sfxVolume,
    );
    final live = await LiveFeatureService().load();
    if (!mounted) return;
    setState(() => _liveFeatures = live);
    await _applyTableAudio();
  }

  Future<void> _applyTableAudio() async {
    if (_radioEnabled && _liveFeatures.radioEnabled) {
      await GameAudio.stopAmbience();
      final station = _liveFeatures.station(_tableRadioStation);
      try {
        await GameAudio.startRadio(source: station.source, remote: station.remote, owner: 'table');
      } catch (_) {
        _radioEnabled = false;
      }
      return;
    }
    await GameAudio.stopRadio();
    if (_ambienceEnabled) {
      await GameAudio.startAmbience();
    } else {
      await GameAudio.stopAmbience();
    }
  }


  // Masadan açılıp kapatılabilen animasyon tercihi (lobideki ayarla aynı).
  bool? _reducedMotionLocal;
  bool get _reducedMotion => _reducedMotionLocal ?? widget.preferences.reducedMotionEnabled;

  UserPreferences get _tablePreferences => widget.preferences.copyWith(
        reducedMotionEnabled: _reducedMotion,
        soundEnabled: _soundEnabled,
        vibrationEnabled: _vibrationEnabled,
        radioEnabled: _radioEnabled,
        radioStation: _tableRadioStation,
        sfxVolume: _sfxVolume,
        radioVolume: _radioVolume,
        ambienceVolume: _ambienceVolume,
        tableAmbienceEnabled: _ambienceEnabled,
        rackSize: _rackSize,
        bigTileNumbers: _bigNumbersLocal,
      );

  void _notifyTablePreferences() {
    widget.onPreferencesChanged?.call(_tablePreferences);
  }

  void _setTableSfxVolume(double value) {
    setState(() => _sfxVolume = value.clamp(0.0, 1.0).toDouble());
    unawaited(GameAudio.setVolumes(sfx: _sfxVolume));
  }

  void _setTableRadioVolume(double value) {
    setState(() => _radioVolume = value.clamp(0.0, 1.0).toDouble());
    unawaited(GameAudio.setVolumes(radio: _radioVolume));
  }

  void _setTableAmbienceVolume(double value) {
    setState(() => _ambienceVolume = value.clamp(0.0, 1.0).toDouble());
    unawaited(GameAudio.setVolumes(ambience: _ambienceVolume));
  }

  Future<void> _showTableRadioPicker() async {
    if (!_liveFeatures.radioEnabled || _liveFeatures.radioStations.isEmpty) {
      _tableNotice('Radyo kanalları şu anda yüklenemedi.');
      return;
    }
    if (_radioEnabled) {
      final station = _liveFeatures.station(_tableRadioStation);
      final nowPlaying = await RadioNowPlayingService.fetch(station);
      if (mounted && nowPlaying.available) {
        setState(() => _radioNowPlaying = nowPlaying);
      }
    }
    if (!mounted) return;
    final selected = await showDialog<String>(
      context: context,
      barrierColor: const Color(0xCC00070C),
      builder: (_) => Dialog(
        insetPadding: const EdgeInsets.all(8),
        backgroundColor: Colors.transparent,
        child: PremiumRadioPanel(
          stations: _liveFeatures.radioStations,
          activeStationId: _tableRadioStation,
          playing: _radioEnabled,
          nowPlaying: _radioNowPlaying,
          title: 'MASA RADYOSU',
          subtitle: 'Oyun kesilmeden istasyonunu değiştir',
          compact: MediaQuery.sizeOf(context).height < 470,
        ),
      ),
    );
    if (selected == null) return;
    if (selected == '__off__') {
      setState(() => _radioEnabled = false);
      await _applyTableAudio();
      _notifyTablePreferences();
      return;
    }
    final stationId = selected == '__play__' ? _tableRadioStation : selected;
    final station = _liveFeatures.station(stationId);
    setState(() { _radioEnabled = true; _tableRadioStation = stationId; });
    await GameAudio.stopAmbience();
    try {
      await GameAudio.startRadio(source: station.source, remote: station.remote, owner: 'table');
      _tableNotice('${station.title} açıldı.');
      _notifyTablePreferences();
    } catch (_) {
      if (mounted) setState(() => _radioEnabled = false);
      _notifyTablePreferences();
      _tableNotice('${station.title} şu an yayında değil. Başka bir radyo seçebilirsin.');
    }
  }

  // Kept temporarily for migration readability; the live route above is the
  // fixed, paged, scroll-free premium panel.
  String _stateRevision(Map<String, dynamic> value) {
    final players = _list(value['players']).map(_map).toList();
    final viewerSeat = _integer(value['viewer_seat']);
    final viewer = players.firstWhere((p) => _integer(p['seat']) == viewerSeat, orElse: () => const <String, dynamic>{});
    final hand = _list(viewer['hand']).map((t) => '${_map(t)['id']}').join(',');
    final melds = _list(value['melds']).map((m) {
      final mm = _map(m);
      return '${mm['id']}:${_list(mm['tiles']).map((t) => '${_map(t)['id']}').join(',')}';
    }).join('|');
    final discards = _map(value['discards']).entries.map((e) => '${e.key}:${_map(e.value)['id'] ?? ''}').join('|');
    final lastEvent = _map(value['last_event']);
    final chat = _list(value['chat']);
    final reactions = _list(value['reactions']);
    final chatId = chat.isEmpty ? '' : '${_map(chat.last)['id']}';
    final reactionId = reactions.isEmpty ? '' : '${_map(reactions.last)['id']}';
    final settlement = _map(value['settlement']);
    // Hazır, isim, bağlantı, bot ve kozmetik değişiklikleri de ekranı yenilemeli.
    final playerPulse=players.map((p)=>'${p['seat']}:${p['afk_bot']}:${p['hand_count']}:${p['chips']}:${_map(p['public_stats'])['current_streak']}:${p['ready']}:${p['name']}:${p['player_id']}:${p['connected']}:${p['empty']}:${p['explicit_bot']}:${p['bot']}:${p['avatar_url']}:${p['level']}:${_map(p['loadout']).values.join(',')}').join('|');
    final canak = _map(value['canak']);
    return '${value['state_version']}:${value['owner_seat']}:${value['viewer_seat']}:${value['viewer_chips']}:${canak['pot']}:${_map(canak['last'])['at']}:${value['phase']}:${value['current_seat']}:${value['turn_no']}:${value['stock_count']}:${value['multiplier']}:${value['intro_until_ms']}:${lastEvent['seq'] ?? 0}:$chatId:$reactionId:$hand:$melds:$discards:${value['viewer_afk_bot']}:$playerPulse:${settlement['status'] ?? ''}:${_list(settlement['rankings']).length}';
  }

  Future<void> _start() async {
    final debugState = widget.debugState;
    if (debugState != null) {
      await Future<void>.delayed(Duration.zero);
      _online = true;
      _receiveState(debugState);
      return;
    }
    try {
      await _api.startOrRestore();
      if (!mounted) return;
      setState(() {
        _loading = false;
        _online = true;
        _connection = 'CANLI';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = _friendlyCode('$error');
      });
    }
  }

  String _tileImpactSfx(Map<String,dynamic> player,{String fallback='discard_soft'}) {
    final id='${_map(player['loadout'])['tiles']??'tiles_classic'}';
    if(id.contains('marble'))return 'tile_material_marble';
    if(id.contains('neon'))return 'tile_material_neon';
    if(id.contains('royal')||id.contains('ember'))return 'tile_material_royal';
    if(id.contains('ice'))return 'tile_material_ice';
    return fallback;
  }

  // --- Masa efektleri: rakip hamlelerinde uçan taş + duman -------------------
  // Konumlar ekranın oranı olarak verilir (yaklaşık yerleşim; gerçek cihazda
  // ince ayar gerekirse yalnızca bu iki tablo değişir).
  /// Dağıtım: oyun başlayınca masa ortasından ıstakaya ve rakip koltuklarına taşlar saçılır.
  // Dağıtım ritmi: her koltuğa sırayla 3'lü kapalı deste uçar.
  static const int _dealStepMs = 55;
  static const int _dealFlightMs = 360;
  int get _dealRounds => _isDuz ? 5 : 7;

  /// Gerçek masadaki gibi tam dağıtım: tur tur her oyuncuya 3'lü desteler
  /// uçar (101'de 7 tur = 21 taş, Klasik'te 5 tur), en sonda gösterge açılır.
  /// Kendi ıstakandaki taşlar, kendi destene düştüğü anda belirir.
  void _fxDeal() {
    if (_reducedMotion || widget.preferences.dataSaverEnabled) return;
    for (var round = 0; round < _dealRounds; round++) {
      for (var k = 0; k < 4; k++) {
        final seat = (_viewerSeat + k) % 4;
        final step = round * 4 + k;
        Future<void>.delayed(Duration(milliseconds: _dealStepMs * step), () {
          if (!mounted) return;
          try {
            _fx.flyTileFrac(
              tile: const GameTile(id: 'fx-deal', number: 1, colorIndex: 2, faceDown: true),
              from: const Offset(.5, .40),
              to: _fxSeatAnchor(seat),
              puffOnLand: false,
              duration: const Duration(milliseconds: _dealFlightMs),
            );
            if (k == 0) unawaited(GameAudio.sfx(round.isEven ? 'tile_drop' : 'tile_pick', enabled: _soundEnabled, volume: .55));
          } catch (_) {}
        });
      }
    }
    final total = _dealStepMs * _dealRounds * 4 + _dealFlightMs;
    Future<void>.delayed(Duration(milliseconds: total), () {
      if (mounted) unawaited(GameAudio.sfx('rack_slide', enabled: _soundEnabled, volume: .72));
    });
  }

  /// Istakadaki taşın, kendi destesi ıstakaya ulaştığı ana göre gecikmesi.
  int _dealRevealDelay(int slot) {
    final rank = (slot % _rackCols) + (slot ~/ _rackCols) * _rackCols;
    final round = (rank ~/ 3).clamp(0, _dealRounds - 1);
    return round * 4 * _dealStepMs + _dealFlightMs;
  }

  /// Rakip taş çekince / soldan alınca taş o oyuncuya süzülür. Yerler ekrandaki
  /// gerçek öğelerden ölçülür: sabit oran yazılınca düzen değiştiğinde taş eski
  /// yere inip "iz" bırakıyordu (sahip bildirimi 26.12.2026).
  /// Atılan taşın uçuşu yalnız _queueStateFlights'ta, bizim hamlelerimizinki
  /// kendi işlevlerinde; ikinci bir uçuş başlatılmaz.
  void _fxOnTableEvent(String type, int seat) {
    if (_state['started'] != true || _viewerSeat < 0 || seat == _viewerSeat) return;
    if (const {'discard', 'useful_discard', 'okey_discard', 'duz_okey'}.contains(type)) {
      if (_vibrationEnabled) unawaited(HapticFeedback.selectionClick());
      return;
    }
    if (type != 'draw_stock' && type != 'take_left') return;
    final leftSeat = (seat + 3) % 4;
    final left = type == 'take_left';
    final taken = left ? _map(_map(_state['discards'])['$leftSeat']) : const <String, dynamic>{};
    if (left && taken.isEmpty) return;
    if (left) {
      // Hangi taşın alındığı koltukta kısa süre yazar; uçuş kaçsa da görülür.
      _takenBadges[seat] = taken;
      Future<void>.delayed(const Duration(milliseconds: 2200), () {
        if (mounted && identical(_takenBadges[seat], taken)) setState(() => _takenBadges.remove(seat));
      });
    }
    final deck = _fxRect(_deckKey);
    if (_reducedFx) return;
    final from = left ? _discardTileRect(leftSeat) : (deck == null ? null : Rect.fromLTWH(deck.left, deck.top, deck.width, deck.width * 1.45));
    final avatarKey = _avatarKeys[seat];
    final avatar = avatarKey == null ? null : _fxRect(avatarKey);
    if (from == null || avatar == null) return;
    final to = Rect.fromCenter(center: avatar.center, width: from.width * .7, height: from.height * .7);
    _fly(from, to, tile: left ? taken : null, faceDown: !left, ms: left ? 420 : 340, arc: 16, fadeOut: true, skinId: left ? _tileSkinForSeat(leftSeat) : null);
  }

  void _receiveState(Map<String, dynamic> value) {
    if (!mounted || value.isEmpty) return;
    final revision = _stateRevision(value);
    if (revision == _lastStateRevision) return;
    _lastStateRevision = revision;
    final viewerSeatForAudio = _integer(value['viewer_seat']);
    final viewerForAudio = _list(value['players']).map(_map).firstWhere((p) => _integer(p['seat']) == viewerSeatForAudio, orElse: () => const <String,dynamic>{});
    final nextSoundPack = '${_map(viewerForAudio['loadout'])['sound_pack'] ?? 'sound_classic'}';
    final viewerLoadoutForAudio=_map(viewerForAudio['loadout']);
    GameAudio.setMaterialProfile(
      tiles:'${viewerLoadoutForAudio['tiles'] ?? 'tiles_ivory'}',
      rack:'${viewerLoadoutForAudio['rack'] ?? 'rack_classic'}',
    );
    if (nextSoundPack != _activeSoundPack) {
      _activeSoundPack = nextSoundPack;
      GameAudio.setSoundPack(nextSoundPack);
    }
    try {
      // Dağıtım animasyonu intro bitince _fxDeal ile ve ıstaka açılışıyla eşzamanlı oynar.
    } catch (_) {}
    try {
      if ('${_state['phase']}' != 'finished' && '${value['phase']}' == 'finished' &&
          !_reducedMotion && !widget.preferences.dataSaverEnabled) {
        _fx.confetti();
      }
    } catch (_) {}
    final previousMultiplier = _integer(_state['multiplier'], fallback: 1);
    final nextMultiplier = _integer(value['multiplier'], fallback: 1);
    if (value['turbo'] == true && nextMultiplier > previousMultiplier && _state.isNotEmpty) {
      _turboFxSeq++;
      _turboFxCount = nextMultiplier - previousMultiplier;
      unawaited(GameAudio.sfx('star_rise', enabled: _soundEnabled, volume: .8));
      final count = _turboFxCount.clamp(1, 6);
      Future<void>.delayed(Duration(milliseconds: 780 + (count - 1) * 140), () => GameAudio.sfx('star_land', enabled: _soundEnabled, volume: .85));
    }
    final previousTurn = _lastTurnSeat;
    final previousIntro = _integer(_state['intro_until_ms']);
    final currentIntro = _integer(value['intro_until_ms']);
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final previousAfk = _state['viewer_afk_bot'] == true;
    final previousPlayers=_list(_state['players']).map(_map).toList();
    final lastEvent = _map(value['last_event']);
    final sequence = _integer(lastEvent['seq']);
    final chatRows = _list(value['chat']).map(_map).where((e) => '${e['kind']}' != 'gift').toList();
    if (chatRows.isNotEmpty && '${chatRows.last['id']}' != '${_lastChatTickId}') {
      _lastChatTickId = '${chatRows.last['id']}';
      Future<void>.microtask(() => _chatTick.value++);
    }
    if (chatRows.isNotEmpty) {
      _handleChatEvent(chatRows.last, rebuild: false);
    }
    final canakLast = _map(_map(value['canak'])['last']);
    final canakAt = _integer(canakLast['at']);
    if (_canakSeenAt < 0) {
      _canakSeenAt = canakAt;
    } else if (canakAt > _canakSeenAt) {
      _canakSeenAt = canakAt;
      _canakBreak = canakLast;
      unawaited(GameAudio.sfx('coin_shower', enabled: _soundEnabled));
      if (_vibrationEnabled) unawaited(Buzz.heavy());
      Future<void>.delayed(const Duration(milliseconds: 3400), () {
        if (mounted) setState(() => _canakBreak = null);
      });
    }
    final reactionRows = _list(value['reactions']).map(_map).toList();
    if (!_reactionsPrimed) {
      // Masaya ilk girişte eski hediyeleri yeniden oynatma.
      _reactionsPrimed = true;
      if (reactionRows.isNotEmpty) {
        _seenReactionId = '${reactionRows.last['id'] ?? ''}';
        _lastQueuedGiftId = _seenReactionId ?? '';
      }
      for (final r in reactionRows) {
        _markGift('${r['id'] ?? ''}');
      }
    } else if (reactionRows.isNotEmpty) {
      // Aynı anda birden çok hediye gelebilir: hepsi sırayla oynar, kaybolmaz.
      var added = false;
      for (final r in reactionRows) {
        final id = '${r['id'] ?? ''}';
        if (!_markGift(id)) continue;
        if (_isMutedEvent(r)) continue; // sessize alınan oyuncunun hediyeleri oynamaz
        _giftQueue.add(r);
        _lastQueuedGiftId = id;
        added = true;
      }
      if (added) {
        trimGiftQueue(_giftQueue, (g) => _giftByIdOrName('${g['gift_id'] ?? ''}', '${g['value'] ?? ''}')?.style == 'big');
        Future<void>.microtask(_pumpGiftQueue);
      }
    }
    for(final next in _list(value['players']).map(_map)){
      final seat=_integer(next['seat']);
      final before=previousPlayers.firstWhere((p)=>_integer(p['seat'])==seat,orElse:()=>const <String,dynamic>{});
      if(before.isNotEmpty&&before['afk_bot']!=true&&next['afk_bot']==true){
        _rageSeat=seat;
        _rageEventKey='rage-$seat-${DateTime.now().millisecondsSinceEpoch}';
        unawaited(GameAudio.sfx('rage_robot',enabled:_soundEnabled,volume:.86));
        Future<void>.delayed(const Duration(milliseconds:2100),(){if(mounted&&_rageSeat==seat)setState((){_rageSeat=null;_rageEventKey=null;});});
      }
    }

    final prevSeenEvent = _seenEventSequence;
    if (sequence > _seenEventSequence && '${lastEvent['type'] ?? ''}' != 'opened' && prevSeenEvent > 0) {
      // Açılıştan hemen sonra taş atılırsa son olay "discard" olur; arada kalan
      // açılışı da kaçırmadan "Seri/Çift açtı!" olarak göster.
      final missed = _list(value['events']).map(_map).where((e) => '${e['type']}' == 'opened' && _integer(e['seq']) > prevSeenEvent).toList();
      if (missed.isNotEmpty) {
        final ev = missed.last;
        final data = _map(ev['data']);
        final mode = '${data['mode'] ?? ''}';
        _openingSplashKey = '${_integer(ev['seq'])}-$mode-${data['value'] ?? ''}';
        _openingSplashSeat = _integer(ev['seat']);
        _openingSplashMode = mode;
        _openingSplashValue = _integer(data['value']);
        unawaited(GameAudio.sfx(mode == 'pairs' ? 'pair_open' : 'series_open', enabled: _soundEnabled, volume: .64));
        final key = _openingSplashKey;
        Future<void>.delayed(const Duration(milliseconds: 1000), () {
          if (mounted && _openingSplashKey == key) setState(() => _openingSplashKey = null);
        });
      }
    }
    // Okey alındı cezası, hemen arkasından gelen taş atma olayının altında
    // kaybolmasın: kaçırılan okey_taken olayı öne alınır (sessiz ceza yok).
    var shownEvent = lastEvent;
    if (sequence > _seenEventSequence && prevSeenEvent > 0 && '${lastEvent['type'] ?? ''}' != 'okey_taken') {
      final stolen = _list(value['events']).map(_map).where((e) => '${e['type']}' == 'okey_taken' && _integer(e['seq']) > prevSeenEvent).toList();
      if (stolen.isNotEmpty) shownEvent = stolen.last;
    }
    if (sequence > _seenEventSequence) {
      _seenEventSequence = sequence;
      final lastEvent = shownEvent;
      _eventType = '${lastEvent['type'] ?? ''}';
      final eventSeat = _integer(lastEvent['seat']);
      const silentTableEvents={'draw_stock','take_left','return_left','discard'};
      _eventText = silentTableEvents.contains(_eventType) ? '' : '${lastEvent['message'] ?? ''}';
      if(const {'rule_penalty','useful_discard','okey_discard','okey_taken','duz_okey'}.contains(_eventType)){
        final data=_map(lastEvent['data']);
        final fromData=_integer(data['penalty']);
        final shown=fromData>0?fromData:101;
        final badge=_eventType=='okey_taken'?'OKEYİN ALINDI +$shown':(_eventType=='okey_discard'||_eventType=='duz_okey')?'OKEY +$shown':_eventType=='useful_discard'?'İŞLER +$shown':'+101';
        _penaltyBadges[eventSeat]=badge;
        if(_eventType=='okey_taken')unawaited(GameAudio.sfx('warning',enabled:_soundEnabled,volume:.85));
        Future<void>.delayed(const Duration(milliseconds:3000),(){if(mounted&&_penaltyBadges[eventSeat]==badge)setState(()=>_penaltyBadges.remove(eventSeat));});
      }
      // Local actions already play instantly on touch. Server events add the
      // corresponding physical table sound for the other three players so a
      // multiplayer table never feels silent.
      // Alıp hemen açan oyuncuda son olay "açtı" olur; arada kalan taş alma da gösterilir.
      if (_eventType != 'take_left' && prevSeenEvent > 0) {
        for (final e in _list(value['events']).map(_map)) {
          if ('${e['type']}' == 'take_left' && _integer(e['seq']) > prevSeenEvent) {
            try { _fxOnTableEvent('take_left', _integer(e['seat'])); } catch (_) {}
          }
        }
      }
      try { _fxOnTableEvent(_eventType, eventSeat); } catch (_) {}
      if (eventSeat != _viewerSeat) {
        switch (_eventType) {
          case 'draw_stock':
            unawaited(GameAudio.sfx('tile_pick', enabled: _soundEnabled, volume: .82));
            break;
          case 'take_left':
            unawaited(GameAudio.sfx('take_left', enabled: _soundEnabled, volume: .84));
            break;
          case 'return_left':
            unawaited(GameAudio.sfx('tile_drop', enabled: _soundEnabled, volume: .78));
            break;
          case 'discard':
          case 'useful_discard':
          case 'okey_discard':
          case 'duz_okey':
            unawaited(GameAudio.sfx('discard', enabled: _soundEnabled, volume: .86));
            break;
        }
      }
      if (_eventType == 'opened') {
        final data = _map(lastEvent['data']);
        final mode = '${data['mode'] ?? ''}';
        _openingSplashKey = '$sequence-$mode-${data['value'] ?? ''}';
        _openingSplashSeat = _integer(lastEvent['seat']);
        _openingSplashMode = mode;
        _openingSplashValue = _integer(data['value']);
        // Arkasından hemen başka hamle (taş atma vb.) gelse de yazı kesin silinir.
        final splashKey = _openingSplashKey;
        Future<void>.delayed(const Duration(milliseconds: 1000), () {
          if (mounted && _openingSplashKey == splashKey) setState(() => _openingSplashKey = null);
        });
        unawaited(GameAudio.sfx(
          mode == 'pairs' ? 'pair_open' : 'series_open',
          enabled: _soundEnabled,
          volume: .64,
        ));
      } else if (_eventType == 'one_tile') {
        final seat = _integer(lastEvent['seat']);
        final bubbleId = 'one-tile-$sequence';
        _chatBubbles[seat] = 'TEK TAŞ KALDI!';
        _chatBubbleIds[seat] = bubbleId;
        unawaited(GameAudio.sfx('turn', enabled: _soundEnabled, volume: .52));
        Future<void>.delayed(const Duration(milliseconds: 2400), () {
          if (!mounted || _chatBubbleIds[seat] != bubbleId) return;
          setState(() {
            _chatBubbles.remove(seat);
            _chatBubbleIds.remove(seat);
          });
        });
      }
      if (_vibrationEnabled &&
          _eventType != 'draw_stock' &&
          _eventType != 'take_left' &&
          _eventType != 'return_left' &&
          _eventType != 'discard') {
        unawaited(
          _eventType == 'one_tile' || _eventType == 'opened'
              ? Buzz.medium()
              : _eventType == 'rule_penalty' ||
                      _eventType == 'useful_discard' ||
                      _eventType == 'okey_discard' ||
                      _eventType == 'duz_okey'
                  ? Buzz.heavy()
                  : Buzz.light(),
        );
      }
      Future<void>.delayed(
        _eventType == 'opened' ? const Duration(milliseconds: 2100) : const Duration(seconds: 3),
        () {
          if (mounted && _seenEventSequence == sequence) {
            setState(() {
              _eventText = '';
              _eventType = '';
              if (_openingSplashKey?.startsWith('$sequence-') == true) {
                _openingSplashKey = null;
              }
            });
          }
        },
      );
    }

    try {
      _queueStateFlights(_state, value);
    } catch (_) {}
    setState(() {
      _releaseDiscardFlights(value);
      _state = value;
      _loading = false;
      if (previousIntro > 0 && currentIntro <= 0) {
        _dealSequence++;
        _dealAnimating = !(_reducedMotion || widget.preferences.dataSaverEnabled);
        if (_viewerSeat >= 0) _fxDeal();
        Future<void>.delayed(Duration(milliseconds: _dealStepMs * _dealRounds * 4 + _dealFlightMs + 400), () {
          if (mounted && _dealAnimating) setState(() => _dealAnimating = false);
        });
      }
      final serverHand = _serverHand;
      final serverIds = serverHand.map((tile) => '${tile['id']}').toList();
      final ids = serverIds.toSet();
      _syncRackSlots(serverHand, serverIds);
      if (_selectedTileId != null && !ids.contains(_selectedTileId)) {
        _selectedTileId = null;
      }
    });

    unawaited(_syncVoicePeers(value));
    if (value['started'] == true) unawaited(_autoJoinVoice());
    _checkOutOfCoins(value);
    _checkSettingsChanged(value);
    _maybeAutoReady(value);

    final currentTurn = _integer(value['current_seat']);
    final introJustEnded = previousIntro > 0 && currentIntro <= nowMs;
    final turnChanged = currentTurn != previousTurn;
    if (turnChanged || '${value['phase']}' != '${_state['phase']}') {
      _turnStartedAtMs = DateTime.now().millisecondsSinceEpoch;
      _turnReminded = false;
    }
    if (turnChanged) {
      debugPrint('OKEYX_TURN: room=${value['room_id']} seat=$currentTurn phase=${value['phase']} deadline=${value['turn_deadline_ms']}');
      _lastTurnSeat = currentTurn;
      _lastWarningSecond = -1;
    }
    // İlk oyuncu seat 0 olduğunda da sessiz kalmasın. Countdown devam ederken
    // cue göstermiyoruz; intro biter bitmez veya gerçek sıra değişiminde tetiklenir.
    final shouldCueViewer = currentTurn == _viewerSeat && currentIntro <= nowMs && (turnChanged || introJustEnded);
    if (shouldCueViewer) {
      final cue = ++_turnCueSeq;
      if (mounted) setState(() => _showTurnCue = true);
      unawaited(GameAudio.sfx('turn', enabled: _soundEnabled, volume: .92));
      if (_vibrationEnabled) unawaited(Buzz.heavy());
      Future<void>.delayed(const Duration(milliseconds: 2200), () {
        if (!mounted || cue != _turnCueSeq) return;
        setState(() => _showTurnCue = false);
      });
    } else if (turnChanged && currentTurn != _viewerSeat && _showTurnCue && mounted) {
      setState(() => _showTurnCue = false);
    }
    final introUntil = _integer(value['intro_until_ms']);
    if (introUntil > DateTime.now().millisecondsSinceEpoch && introUntil != _lastIntroUntilMs) {
      _lastIntroUntilMs = introUntil;
      unawaited(GameAudio.sfx('game_start', enabled: _soundEnabled, volume: .64));
      final spawn='${_map(viewerForAudio['loadout'])['spawn_fx'] ?? 'spawn_classic'}';
      if(spawn=='spawn_lightning')unawaited(GameAudio.sfx('spawn_lightning',enabled:_soundEnabled,volume:.82));
      if(spawn=='spawn_fire'||spawn=='spawn_royal')unawaited(GameAudio.sfx('spawn_fire',enabled:_soundEnabled,volume:.82));
    }
    if (!previousAfk && value['viewer_afk_bot'] == true) {
      debugPrint('OKEYX_AFK_ENTER: room=${value['room_id']} viewer=$_viewerSeat');
      unawaited(GameAudio.sfx('afk', enabled: _soundEnabled, volume: .60));
    } else if (previousAfk && value['viewer_afk_bot'] != true) {
      debugPrint('OKEYX_AFK_RETURN: room=${value['room_id']} viewer=$_viewerSeat');
    }
    if ('${value['phase']}' == 'finished') {
      _queueRoundResult();
      final isOwner=_viewerSeat==_integer(value['owner_seat']);
      if(value['match_finished']==true&&value['auto_rematch']==true&&isOwner&&!_autoRematchScheduled){
        _autoRematchScheduled=true;
        Future<void>.delayed(const Duration(seconds:5),()async{if(!mounted)return;try{await _requestRematch();}finally{_autoRematchScheduled=false;}});
      }
    } else {_autoRematchScheduled=false;}
  }

  final List<Map<String, dynamic>> _giftQueue = <Map<String, dynamic>>[];
  /// Koltuğa gelen son hediye: (koltuğa ulaşma ms, tepki türü, sohbet id, şaşkınlık ms).
  final Map<int, (int, GiftReaction, String, int)> _seatHits = <int, (int, GiftReaction, String, int)>{};
  String _lastQueuedGiftId = '';
  // Oynatılan/kuyruğa alınan her hediye ayrı ayrı izlenir: tek bir "son id"
  // işaretçisi, araya giren başka oyuncunun hediyesini atlatıyordu.
  final Set<String> _seenGiftIds = <String>{};
  bool _markGift(String id) {
    if (id.isEmpty || _seenGiftIds.contains(id)) return false;
    _seenGiftIds.add(id);
    if (_seenGiftIds.length > 200) _seenGiftIds.remove(_seenGiftIds.first);
    return true;
  }
  bool _giftPlaying = false;

  /// Her hediyenin çarpma/varış sesi.
  static String _giftSound(String id) => giftSoundFor(id);

  /// Hediye kuyruğu: biri bitmeden diğeri başlamaz (büyükler 2,9 sn, diğerleri 1,1 sn).
  void _pumpGiftQueue() {
    if (_giftPlaying || _giftQueue.isEmpty || !mounted) return;
    final next = _giftQueue.removeAt(0);
    _giftPlaying = true;
    try {
      _handleChatEvent(next);
    } catch (e) {
      debugPrint('OKEYX_GIFT_ERROR: $e');
    }
    final def = _giftByIdOrName('${next['gift_id'] ?? ''}', '${next['value'] ?? ''}');
    final wait = def?.style == 'big' ? 2900 : 850;
    Future<void>.delayed(Duration(milliseconds: _reducedFx ? 200 : wait), () {
      _giftPlaying = false;
      _pumpGiftQueue();
    });
  }

  void _handleChatEvent(Map<String, dynamic> newest, {bool rebuild = true}) {
    final chatId = '${newest['id'] ?? ''}';
    final kind = '${newest['kind'] ?? ''}';
    if (chatId.isEmpty) return;
    if (kind == 'gift') {
      if (chatId == _seenReactionId) return;
      _seenReactionId = chatId;
    } else {
      if (chatId == _seenChatId) return;
      _seenChatId = chatId;
    }
    final seat = _integer(newest['seat']);

    void apply() {
      if (kind == 'gift') {
        final giftName = '${newest['value'] ?? 'Hediye'}';
        final giftId = '${newest['gift_id'] ?? ''}';
        final def = _giftByIdOrName(giftId, giftName);
        final toSeatRaw = newest['to_seat'] == null ? null : _integer(newest['to_seat']);
        _giftEventId = chatId;
        _giftId = def?.id ?? giftId;
        _giftKind = giftName;
        // Hedefli her hediye (büyükler dahil) hedefteki karakteri kendine göre tepki verdirir.
        if (def != null && toSeatRaw != null && toSeatRaw >= 0) {
          final reactSeat = toSeatRaw;
          final shock = giftShockMs(def.style);
          bool mine() => mounted && _seatHits[reactSeat]?.$3 == chatId;
          Future<void>.delayed(Duration(milliseconds: giftImpactMs(def.style, reduced: _reducedFx)), () {
            if (!mounted) return;
            setState(() => _seatHits[reactSeat] = (DateTime.now().millisecondsSinceEpoch, giftReactionFor(def.id, def.style), chatId, shock));
            // Yüz açılınca asıl tepki, süre dolunca masadaki hâli.
            Future<void>.delayed(Duration(milliseconds: shock + 20), () {
              if (mine()) setState(() {});
            });
            Future<void>.delayed(Duration(milliseconds: shock + giftReactionHoldMs + 20), () {
              if (mine()) setState(() => _seatHits.remove(reactSeat));
            });
          });
        }
        if (def != null && def.style == 'big') {
          final toName = toSeatRaw == null || toSeatRaw < 0 ? '' : '${newest['to_name'] ?? ''}';
          _bigGift = _BigGift(def.id, def.name, '${newest['name'] ?? 'Oyuncu'}', toName, chatId, def.id);
          Future<void>.delayed(const Duration(milliseconds: 2900), () {
            if (mounted && _bigGift?.key == chatId) setState(() => _bigGift = null);
          });
        } else if (def != null && toSeatRaw != null && toSeatRaw >= 0) {
          final stickSeat = toSeatRaw;
          final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
          // İz/rozet: yüze atılanların izi 5 sn sonra silinir, ikramlar 5 dk (sunucuyla aynı).
          _localTraces.putIfAbsent(stickSeat, () => <String, int>{})[def.id] = nowSec + (def.style == 'stick' ? 5 : 300);
          if (def.style == 'stick') {
            Future<void>.delayed(const Duration(milliseconds: 5600), () {
              if (mounted) setState(() {});
            });
          }
          if (def.style == 'stick') {
            Future<void>.delayed(Duration(milliseconds: _reducedFx ? 0 : 560), () {
              if (!mounted) return;
              setState(() => _stuckGifts[stickSeat] = _StuckGift(def.id, chatId));
              Future<void>.delayed(const Duration(milliseconds: giftStuckMs), () {
                if (mounted && _stuckGifts[stickSeat]?.key == chatId) setState(() => _stuckGifts.remove(stickSeat));
              });
            });
          }
        }
        _giftFromSeat = seat;
        _giftToSeat = newest['to_seat'] == null ? null : _integer(newest['to_seat']);
        if(_giftToSeat!=null&&_giftToSeat!=-1){
          _impactSeat=_giftToSeat;
          _impactKind=giftName;
          _impactEventId=chatId;
        }
        final toName = '${newest['to_name'] ?? ''}'.trim();
        final tableGift = _giftToSeat == -1;
        _giftText = tableGift
            ? '${newest['name'] ?? 'Oyuncu'} • Masaya $giftName'
            : toName.isEmpty
                ? '${newest['name'] ?? 'Oyuncu'} • $giftName'
                : '${newest['name'] ?? 'Oyuncu'} → $toName • $giftName';
      } else {
        final value = '${newest['value'] ?? ''}'.trim();
        if (newest['system'] == true && value.isNotEmpty) {
          // "X masadan ayrıldı" gibi masa duyuruları.
          Future<void>.microtask(() => _tableNotice(value));
        } else if (newest['spectator'] == true && value.isNotEmpty) {
          // İzleyici masaya yazdı (masa sahibi "oyuncularla" seçtiyse).
          Future<void>.microtask(() => _tableNotice('İzleyici ${newest['name'] ?? ''}: $value'));
        } else if (value.isNotEmpty && !_isMutedEvent(newest)) {
          _chatBubbles[seat] = value;
          _chatBubbleIds[seat] = chatId;
        }
      }
    }

    if (rebuild && mounted) {
      setState(apply);
    } else {
      apply();
    }

    if (kind == 'gift') {
      final giftDef = _giftByIdOrName(_giftId, _giftKind);
      final sound = _giftSound(giftDef?.id ?? _giftKind.toLowerCase());
      // Ses, hediye hedefe çarptığı anda (uçuşun sonunda) çalar.
      unawaited(GameAudio.sfx('gift_whoosh', enabled: _soundEnabled, volume: .55));
      unawaited(Future<void>.delayed(Duration(milliseconds: giftDef?.style == 'big' ? 0 : 760), () => GameAudio.sfx(sound, enabled: _soundEnabled, volume: sound == 'gift_slipper' ? .95 : .8)));
      if (_vibrationEnabled) {
        final heavy = sound == 'gift_slipper' || sound == 'gift_fish' || giftDef?.style == 'big';
        unawaited(heavy ? Buzz.heavy() : Buzz.medium());
      }
      Future<void>.delayed(const Duration(milliseconds: 2700), () {
        if (!mounted || _giftEventId != chatId) return;
        setState(() {
          _giftText = '';
          _giftKind = '';
          _giftFromSeat = null;
          _giftToSeat = null;
          _giftEventId = null;
          _giftId = null;
          _impactSeat=null;
          _impactKind='';
          _impactEventId=null;
        });
      });
    } else {
      if(_isMutedEvent(newest)){
        // sessize alınan oyuncu: ses yok
      }else if(kind=='voice'){
        unawaited(GameAudio.voiceLine('${newest['value'] ?? ''}',enabled:_soundEnabled));
        if(_vibrationEnabled)unawaited(Buzz.light());
      }else{
        unawaited(GameAudio.sfx('chat', enabled: _soundEnabled, volume: .522));
      }
      Future<void>.delayed(const Duration(milliseconds: 2800), () {
        if (!mounted || _chatBubbleIds[seat] != chatId) return;
        setState(() {
          _chatBubbles.remove(seat);
          _chatBubbleIds.remove(seat);
        });
      });
    }
  }

  /// Rövanş: başarısız olsa bile oyuncuyu masadan ATMAZ. Başka bir oyuncu
  /// (ya da otomatik rövanş) maçı zaten yeniden başlattıysa yeni maça devam
  /// eder; gerçekten masa kapandıysa lobiye dönülür.
  Future<void> _requestRematch() async {
    for (var i = 0; i < 20 && _busy; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    if (!mounted) return;
    // Başkası önce TEKRAR OYNA derse masa bekleme odasına döner. Hızlı masada
    // bizim isteğimiz yine gitmeli; gitmezse "hazır değil" görünüp koltuk bota kalıyordu.
    final waitingForMe = _state['quick_match'] == true && '${_state['phase']}' == 'waiting' && _state['started'] != true;
    if (_state['match_finished'] != true && !waitingForMe) return; // yeni maç zaten başladı
    try {
      _busy = true;
      await _api.action('rematch');
    } catch (error) {
      final text = '$error';
      if (text.contains('room_not_found') || text.contains('active_game_not_found')) {
        _busy = false;
        if (mounted) await _closeTable('lobby');
        return;
      }
      // match_not_finished: başka biri rövanşı başlattı; durum yayını gelecek.
      if (!text.contains('match_not_finished') && mounted) {
        setState(() => _error = _friendlyCode(text));
      }
    } finally {
      _busy = false;
      if (mounted) setState(() {});
    }
  }

  int? get _pingMs {
    final m = RegExp(r'(\d+)ms').firstMatch(_connection);
    return m == null ? null : int.tryParse(m.group(1)!);
  }

  Widget _pingIcon(_Frame f) {
    final ms = _pingMs;
    final color = !_online
        ? OkeyXColors.danger
        : ms == null
            ? const Color(0xFFFFE9B0)
            : ms <= 120
                ? const Color(0xFF4CE38A)
                : ms <= 260
                    ? const Color(0xFFFFC845)
                    : const Color(0xFFFF5A5A);
    final hint = !_online
        ? 'Bağlantı yok. İnternetini kontrol et; oyun otomatik yeniden bağlanır.'
        : ms == null
            ? _connection
            : 'Sunucuya gidiş-dönüş: ${ms}ms. ${ms <= 120 ? 'Bağlantın iyi.' : ms <= 260 ? 'Orta: hafif gecikme olabilir.' : 'Zayıf: gecikme büyük ihtimalle internetinden ya da sunucu yoğunluğundan.'}';
    return Semantics(
      button: true,
      label: hint,
      child: Stack(clipBehavior: Clip.none, children: [
        _roundIcon(_online ? Icons.wifi_rounded : Icons.wifi_off_rounded, () => _tableNotice(hint), f, color: color),
        if (_online && ms != null)
          Positioned(
            bottom: -f.s(6),
            left: 0,
            right: 0,
            child: Center(
              child: Container(
                padding: EdgeInsets.symmetric(horizontal: f.s(4), vertical: f.s(1)),
                decoration: BoxDecoration(color: const Color(0xDD0F0A1D), borderRadius: BorderRadius.circular(6), border: Border.all(color: color.withValues(alpha: .8), width: 1)),
                child: Text('$ms', style: TextStyle(fontSize: f.s(9), fontWeight: FontWeight.w900, color: color, height: 1.1)),
              ),
            ),
          ),
      ]),
    );
  }

  Future<Map<String, dynamic>?> _act(String kind, [Map<String, dynamic>? payload]) async {
    if (_busy) return null;
    final fastGesture = const {'draw_stock', 'discard', 'take_left', 'return_left'}.contains(kind);
    _busy = true;
    if (mounted && !fastGesture) {
      setState(() => _error = '');
    } else {
      _error = '';
    }
    if (_vibrationEnabled) unawaited(Buzz.light());
    if (const {'open_series', 'open_pairs', 'add_pairs', 'layoff', 'auto_layoff'}.contains(kind) && !_reducedFx) {
      final snap = <String, (Rect, Map<String, dynamic>)>{};
      for (final t in _serverHand) {
        final id = '${t['id']}';
        final r = _rackTileRect(_rackSlots.indexOf(id));
        if (r != null) snap[id] = (r, t);
      }
      _meldSnap = (DateTime.now().millisecondsSinceEpoch, kind, snap);
    }
    try {
      return await _api.action(kind, payload);
    } catch (error) {
      if (mounted) {
        setState(() => _error = _friendlyCode('$error'));
        if (_vibrationEnabled) unawaited(Buzz.heavy());
      }
      return null;
    } finally {
      _busy = false;
      // Server state broadcasts repaint the table after fast gestures; avoid a
      // redundant full-screen rebuild on every draw/discard round trip.
      if (mounted && !fastGesture) setState(() {});
    }
  }


  List<List<String>> _manualSeriesGroupsFromRack() {
    // SERİ DİZ is an assisted preview, not a declaration. If the player has
    // not touched the rack after assisted sorting, let the server's exact
    // solver choose a legal 101 opening while deliberately keeping one final
    // discard tile. This prevents the old 'rest' segment from being sent as a
    // fake manual meld and triggering must_keep_finish_tile.
    if (!_rackManuallyEdited) return const <List<String>>[];
    final groups = <List<String>>[];
    var hasManualBoundary = false;
    for (var row = 0; row < _rackRows; row++) {
      final start = row * _rackCols;
      var current = <String>[];
      void flush() {
        if (current.length >= 3) groups.add(List<String>.from(current));
        current = <String>[];
      }
      for (var col = 0; col < _rackCols; col++) {
        final id = _rackSlots[start + col];
        if (id == null) {
          if (current.isNotEmpty) { hasManualBoundary = true; flush(); }
          continue;
        }
        if (current.isNotEmpty && _rackGroupStarts.contains(id)) {
          hasManualBoundary = true;
          flush();
        }
        current.add(id);
      }
      flush();
    }
    // A completely packed rack with no explicit boundaries is the untouched
    // deal, not a manual declaration. In that case keep assisted auto-open.
    if (!(hasManualBoundary || _rackGroupStarts.isNotEmpty)) return const <List<String>>[];
    // Göstergeyle (X/101) aynı: her grup geçerli perlere bölünür, per olmayan
    // dağınık taşlar gönderilmez (yoksa sunucu bütün eli açmak istendi sanıp
    // "son taşı elde bırak" diye reddediyordu).
    final byId = <String, Map<String, dynamic>>{for (final t in _serverHand) '${t['id']}': t};
    return [for (final g in groups) ...bestOrderedMelds(g, byId)];
  }

  Future<void> _openSeriesRespectingRack() async {
    final groups=_manualSeriesGroupsFromRack();
    var out=await _act('open_series',groups.isEmpty?null:<String,dynamic>{'groups':groups});
    // Assisted mode is supposed to help, not trap the player because a visual
    // rack boundary accidentally swallowed the mandatory finish tile. Retry
    // with the exact server solver when the manual preview cannot be opened.
    final code='${out?['code'] ?? ''}';
    final openedAlready=_viewer['opened']==true;
    if((_assisted||openedAlready)&&groups.isNotEmpty&&out?['ok']!=true&&const {'must_keep_finish_tile','invalid_meld','left_tile_must_be_used','below_opening_threshold','run_not_consecutive','run_color_mismatch','set_number_mismatch'}.contains(code)){
      out=await _act('open_series');
    }
    if(out?['ok']==true)unawaited(GameAudio.sfx('series_open',enabled:_soundEnabled,volume:.78));
  }

  Map<String, dynamic> get _viewer {
    for (final player in _list(_state['players'])) {
      final map = _map(player);
      if (_integer(map['seat']) == _integer(_state['viewer_seat'])) return map;
    }
    return const {};
  }

  List<Map<String, dynamic>> get _serverHand =>
      _list(_viewer['hand']).map(_map).toList();

  List<Map<String, dynamic>> get _hand {
    final hand = _serverHand;
    final byId = <String, Map<String, dynamic>>{
      for (final tile in hand) '${tile['id']}': tile,
    };
    final ordered = <Map<String, dynamic>>[];
    for (final id in _rackSlots) {
      if (id == null) continue;
      final tile = byId.remove(id);
      if (tile != null) ordered.add(tile);
    }
    ordered.addAll(byId.values);
    return ordered;
  }

  bool get _canArrangeRack =>
      _state['started'] == true && '${_state['phase']}' != 'finished';
  Map<String, dynamic> get _actions => _map(_state['available_actions']);
  bool get _isDuz => '${_state['variant']}' == 'duz' || '${_state['game_type']}' == 'duz';

  /// Düz Okey: seçili taşı ortaya kapatarak eli bitir. Seçim yoksa
  /// (yardımlı modda) sunucunun bulduğu bitiren taş kullanılır.
  Future<void> _duzFinish() async {
    final options = (_state['duz_finish_tile_ids'] is List)
        ? (_state['duz_finish_tile_ids'] as List).map((e) => '$e').toList()
        : const <String>[];
    final tileId = _selectedTileId ?? (options.isNotEmpty ? options.first : null);
    if (tileId == null) {
      setState(() => _error = 'Bitirmek için ortaya atacağın taşı seç.');
      return;
    }
    final out = await _act('finish', {'tile_id': tileId});
    if (out != null && mounted) setState(() => _selectedTileId = null);
  }
  int get _viewerSeat => _integer(_state['viewer_seat']);
  bool get _myTurn => _integer(_state['current_seat']) == _viewerSeat;
  bool get _canMove =>
      _myTurn &&
      '${_state['phase']}' != 'finished' &&
      _state['started'] == true;
  bool get _assisted => _state['assisted'] != false;
  // Klasik Okey'de okey elle kapatılır; 101'de okey her zaman ters (kapalı) gelir.
  /// Yardımlı masalarda okey her yerde kapalı (ters) görünür: ıstakada ve
  /// yere açılmış seri/çiftlerde. Yardımsız masada okey açık gelir; oyuncu
  /// dokunarak kendisi kapatabilir.
  bool get _manualOkeyClose => !_assisted;

  List<List<String>> _rackVisualGroups({int minimum = 1}) =>
      rackVisualGroups(_rackSlots, rows: _rackRows, cols: _rackCols, groupStarts: _rackGroupStarts, minimum: minimum);

  int? _scoreLocalMeld(List<Map<String, dynamic>> tiles) => scoreMeld(tiles);

  int _localRackSeriesScore() => rackSeriesScore(
        slots: _rackSlots,
        rows: _rackRows,
        cols: _rackCols,
        hand: _serverHand,
        groupStarts: _rackGroupStarts,
        hintGroups: _assisted ? _list(_state['assisted_series_groups']).map((raw) => _list(raw).map((e) => '$e').toList()).toList() : const [],
      );

  /// Istakada yan yana duran çiftler (okey hangi taşın yanındaysa onunla
  /// eşleşir). Çift açarken sunucuya TAM bu dizilim gönderilir.
  List<List<String>> _rackPairs() {
    final byId = <String, Map<String, dynamic>>{for (final t in _serverHand) '${t['id']}': t};
    bool joker(String id) => byId[id]?['joker'] == true;
    bool same(String a, String b) {
      final x = byId[a], y = byId[b];
      if (x == null || y == null) return false;
      if (x['joker'] == true && y['joker'] == true) return false;
      if (x['joker'] == true || y['joker'] == true) return true;
      return _integer(x['n']) == _integer(y['n']) && '${x['c']}' == '${y['c']}';
    }

    final out = <List<String>>[];
    // Oyuncunun boşlukla ayırdığı her grup ayrı ele alınır: okeyi hangi taşın
    // yanına koyduysa (aynı grupta) onunla eşleşir.
    for (final g in _rackVisualGroups(minimum: 2)) {
      if (g.length == 2) {
        if (same(g[0], g[1])) out.add([g[0], g[1]]);
        continue;
      }
      // Uzun grupta önce doğal çiftler, sonra okey kalan komşusuyla.
      final used = <int>{};
      for (var i = 0; i + 1 < g.length; i++) {
        if (used.contains(i) || used.contains(i + 1)) continue;
        if (!joker(g[i]) && !joker(g[i + 1]) && same(g[i], g[i + 1])) {
          out.add([g[i], g[i + 1]]);
          used..add(i)..add(i + 1);
        }
      }
      for (var i = 0; i < g.length; i++) {
        if (!joker(g[i]) || used.contains(i)) continue;
        // Önce sağ komşu (okey çoğunlukla eşinin soluna konur), yoksa sol.
        for (final j in [i + 1, i - 1]) {
          if (j < 0 || j >= g.length || used.contains(j) || joker(g[j])) continue;
          out.add(j > i ? [g[i], g[j]] : [g[j], g[i]]);
          used..add(i)..add(j);
          break;
        }
      }
    }
    return out;
  }

  /// Çift alanına bırakılan taş. Okeyin eşini oyun seçmez: ıstakada hangi
  /// taşın yanındaysa onunla işlenir, yanında taş yoksa oyuncuya söylenir.
  Future<void> _dropOnPairs(String id, [String meldId = '']) async {
    final tile = _serverHand.firstWhere((t) => '${t['id']}' == id, orElse: () => const <String, dynamic>{});
    if (tile.isEmpty) return;
    final pair = _rackPairs().where((p) => p.contains(id)).firstOrNull;
    final withOkey = pair != null && pair.any((x) => _serverHand.any((t) => '${t['id']}' == x && t['joker'] == true));
    if (tile['joker'] == true && pair == null) {
      _tableNotice('Okeyi, çift yapmak istediğin taşın yanına koy; sonra çift alanına bırak.');
      return;
    }
    if (pair != null && (tile['joker'] == true || withOkey)) {
      await _act('add_pairs', <String, dynamic>{'pairs': [pair]});
      return;
    }
    if (meldId.isNotEmpty) {
      await _act('layoff', <String, dynamic>{'tile_id': id, 'meld_id': meldId});
    } else {
      await _act('layoff_pair', <String, dynamic>{'tile_id': id});
    }
  }

  /// Çift ekle: ıstakada dizilen çiftler (okeyin eşi dahil) aynen işlenir;
  /// dizilmiş çift yoksa sunucu kendisi bulur.
  Future<void> _addPairsRespectingRack() async {
    final pairs = _rackPairs();
    if (pairs.isEmpty) {
      if (!_assisted) {
        _tableNotice('Eklemek istediğin çifti ıstakada yan yana diz.');
        return;
      }
      await _act('add_pairs');
      return;
    }
    await _act('add_pairs', <String, dynamic>{'pairs': pairs});
  }

  Future<void> _openPairsRespectingRack() async {
    final need = math.max(1, _integer(_state['min_opening_pairs'], fallback: 5));
    final pairs = _rackPairs();
    Map<String, dynamic>? out;
    if (pairs.length >= need) {
      out = await _act('open_pairs', <String, dynamic>{'pairs': pairs});
      if (out?['ok'] == true) return;
      // Oyuncunun kendi dizdiği çiftler (okeyi hangi taşla eşlediği dahil)
      // sunucunun planıyla DEĞİŞTİRİLMEZ. Yalnız soldan alınan taş çiftlerde
      // yoksa yardımlı modda sunucu planı denenir.
      if (!_assisted || '${out?['code'] ?? ''}' != 'left_tile_must_be_used') return;
    }
    await _act('open_pairs');
  }

  int _localRackPairCount() {
    final byId = <String, Map<String, dynamic>>{for (final t in _serverHand) '${t['id']}': t};
    var pairs = 0;
    for (var row = 0; row < _rackRows; row++) {
      final start = row * _rackCols;
      var col = 0;
      while (col < _rackCols - 1) {
        final aId = _rackSlots[start + col];
        final bId = _rackSlots[start + col + 1];
        final a = aId == null ? null : byId[aId];
        final b = bId == null ? null : byId[bId];
        if (a != null && b != null) {
          final same = (a['joker'] == true || b['joker'] == true) ||
              (_integer(a['n']) == _integer(b['n']) && '${a['c']}' == '${b['c']}');
          if (same) { pairs++; col += 2; continue; }
        }
        col++;
      }
    }
    return pairs;
  }

  List<String> _rackGroupForTile(String id) {
    final slot = _rackSlots.indexOf(id);
    if (slot < 0) return const <String>[];
    final byId = <String, Map<String, dynamic>>{for (final t in _serverHand) '${t['id']}': t};
    final rowStart = (slot ~/ _rackCols) * _rackCols;
    final rowEnd = rowStart + _rackCols - 1;
    var left = slot;
    while (left > rowStart) {
      final currentId = _rackSlots[left];
      if (currentId != null && _rackGroupStarts.contains(currentId)) break;
      if (_rackSlots[left - 1] == null) break;
      left--;
    }
    var right = slot;
    while (right < rowEnd) {
      final nextId = _rackSlots[right + 1];
      if (nextId == null || _rackGroupStarts.contains(nextId)) break;
      right++;
    }
    final ids = <String>[];
    for (var i = left; i <= right; i++) {
      final value = _rackSlots[i];
      if (value != null) ids.add(value);
    }
    final wholeTiles = ids.map((value) => byId[value]).whereType<Map<String, dynamic>>().toList();
    if (wholeTiles.length == ids.length && _scoreLocalMeld(wholeTiles) != null) return ids;

    // Çevresinde tek taşlar olsa bile basılan taşın içinde bulunduğu geçerli
    // per/seriyi bul. Böylece oyuncu boşluk bırakmayı unutsa da tüm satır değil,
    // yalnız gerçek per taşınır.
    final pressed = slot - left;
    List<String> best = const <String>[];
    var bestScore = -1;
    for (var a = 0; a <= pressed; a++) {
      for (var b = pressed; b < ids.length; b++) {
        final length = b - a + 1;
        if (length < 3) continue;
        final candidate = ids.sublist(a, b + 1);
        final tiles = candidate.map((value) => byId[value]).whereType<Map<String, dynamic>>().toList();
        if (tiles.length != candidate.length) continue;
        final score = _scoreLocalMeld(tiles);
        if (score == null) continue;
        if (candidate.length > best.length || (candidate.length == best.length && score > bestScore)) {
          best = candidate;
          bestScore = score;
        }
      }
    }
    return best.isNotEmpty ? best : <String>[id];
  }

  void _moveRackGroupToSlot(List<String> ids, int targetSlot) {
    if (!_canArrangeRack || ids.length < 2 || targetSlot < 0 || targetSlot >= _rackSlotCount) return;
    final positions = ids.map(_rackSlots.indexOf).toList();
    if (positions.any((p) => p < 0)) return;
    positions.sort();
    final sourceRow = positions.first ~/ _rackCols;
    if (positions.any((p) => p ~/ _rackCols != sourceRow)) return;
    for (var i = 1; i < positions.length; i++) {
      if (positions[i] != positions[i - 1] + 1) return;
    }

    final length = ids.length;
    final sourceStartCol = positions.first % _rackCols;
    final targetRow = targetSlot ~/ _rackCols;
    var targetCol = (targetSlot % _rackCols).clamp(0, _rackCols - length).toInt();
    if (targetRow == sourceRow &&
        targetCol >= sourceStartCol &&
        targetCol < sourceStartCol + length) {
      return;
    }

    setState(() {
      final rows = List<List<String?>>.generate(
        _rackRows,
        (r) => List<String?>.from(_rackSlots.sublist(r * _rackCols, (r + 1) * _rackCols)),
      );
      final source = rows[sourceRow];
      source.removeRange(sourceStartCol, sourceStartCol + length);
      source.addAll(List<String?>.filled(length, null));

      if (targetRow == sourceRow) {
        if (targetCol > sourceStartCol) targetCol = (targetCol - length).clamp(0, _rackCols - length).toInt();
        source.insertAll(targetCol, ids);
        source.removeRange(_rackCols, _rackCols + length);
      } else {
        final target = rows[targetRow];
        var removable = length;
        for (var i = target.length - 1; i >= 0 && removable > 0; i--) {
          if (target[i] == null) {
            target.removeAt(i);
            if (i < targetCol) targetCol--;
            removable--;
          }
        }
        if (removable > 0) return;
        targetCol = targetCol.clamp(0, target.length).toInt();
        target.insertAll(targetCol, ids);
      }

      for (var r = 0; r < _rackRows; r++) {
        for (var c = 0; c < _rackCols; c++) {
          _rackSlots[r * _rackCols + c] = rows[r][c];
        }
      }
      _rackManuallyEdited = true;
      _rackGroupStarts.removeWhere(ids.contains);
      final newFirst = _rackSlots.indexOf(ids.first);
      if (newFirst >= 0 && newFirst % _rackCols > 0 && _rackSlots[newFirst - 1] != null) {
        _rackGroupStarts.add(ids.first);
      }
      final after = newFirst + length;
      if (newFirst >= 0 && after < _rackSlotCount && after ~/ _rackCols == newFirst ~/ _rackCols) {
        final afterId = _rackSlots[after];
        if (afterId != null) _rackGroupStarts.add(afterId);
      }
    });
    unawaited(GameAudio.sfx('rack_slide', enabled: _soundEnabled, volume: .76));
    if (_vibrationEnabled) unawaited(Buzz.medium());
  }

  int _relativeSeat(int offset) => (_viewerSeat + offset) % 4;

  int _secondsLeftAt(int nowMs) {
    final deadline = _integer(_state['turn_deadline_ms']);
    if (deadline <= 0) return 0;
    return ((deadline - nowMs) / 1000).ceil().clamp(0, 999).toInt();
  }

  bool get _introActive =>
      _integer(_state['intro_until_ms']) > DateTime.now().millisecondsSinceEpoch;

  Map<String, dynamic> _playerAtSeat(int seat) => _list(_state['players'])
      .map(_map)
      .firstWhere((p) => _integer(p['seat']) == seat, orElse: () => const <String, dynamic>{});

  Widget _introOverlay() => MatchIntro(
        untilMs: _integer(_state['intro_until_ms']),
        players: _list(_state['players']).map(_map).toList(),
        viewerSeat: _viewerSeat,
        modeLabel: _isDuz ? 'KLASİK OKEY' : '101 OKEY',
        stakeLabel: '${_compactMoney(_integer(_state['entry_fee']))} ALTIN',
        accent: _isDuz ? const Color(0xFF17A86A) : const Color(0xFFC21E4A),
        turbo: _state['turbo'] == true,
        sound: _soundEnabled,
        reduced: _reducedFx,
        avatarOf: _avatarUrlOf,
      );

  Future<void> _leaveDuringIntro() async {
    try {
      await _api.leave();
    } catch (_) {}
    await _closeTable('left');
  }

  /// Bot devraldı. Ekranın rastgele bir yerine dokunmak kontrolü geri ALMAZ
  /// (yanlışlıkla dönüp yine süre doldurmasın); yalnız OYUNA DÖN düğmesi.
  Widget _afkOverlay() => Material(
        color: const Color(0xB0040010),
        child: Center(
          child: Container(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 14),
            decoration: BoxDecoration(
              color: const Color(0xF220153E),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: OkeyXColors.gold),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.smart_toy_rounded, color: OkeyXColors.gold, size: 38),
                const SizedBox(height: 8),
                const Text('BOT SENİN YERİNE OYNUYOR', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                const SizedBox(height: 4),
                const Text('Süren üst üste 3 kez doldu. Bot yalnızca çekip taş atar.', style: TextStyle(fontSize: 9, color: Colors.white60)),
                const SizedBox(height: 12),
                OkxButton.green(
                  label: 'OYUNA DÖN',
                  icon: Icons.play_arrow_rounded,
                  height: 40,
                  fontSize: 13,
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  onTap: _busy
                      ? null
                      : () async {
                          await _act('return_to_game');
                          _tableNotice('Kontrol tekrar sende.');
                        },
                ),
              ],
            ),
          ),
        ),
      );

  void _syncRackSlots(
    List<Map<String, dynamic>> hand,
    List<String> serverIds,
  ) {
    // Yeni dağıtım (_dealSequence) da anahtara girer: "EL 1/1" maçta rövanşta
    // el numarası yine 1 olduğu için yeni el eski el sanılıyor, önceki maçtan
    // kalan gizleme işaretleri yeni dağıtılan taşları görünmez yapıyordu.
    final handKey =
        '${_state['room_id']}:${_integer(_state['round_index'])}:$_viewerSeat:$_dealSequence:${_integer(_state['match_seq'])}';
    final serverSet = serverIds.toSet();
    final newHand = _rackHandKey != handKey;
    _revealedJokerIds.retainAll(serverSet);

    if (newHand) {
      _rackHandKey = handKey;
      // Taş kimlikleri her elde yeniden kullanılır: önceki elden kalan
      // gizleme/çevirme/kayma işaretleri yeni eldeki taşları görünmez yapmasın.
      _flyHidden.clear();
      _flyHiddenAt.clear();
      _flipInIds.clear();
      _rackFlip = const <String, Offset>{};
      _okeyGlowId = null;
      _rackGroupStarts.clear();
      _rackManuallyEdited = false;
      for (var i = 0; i < _rackSlotCount; i++) {
        _rackSlots[i] = i < serverIds.length ? serverIds[i] : null;
      }
    } else {
      // Sunucudan çıkan taş sadece bulunduğu fiziksel yuvadan silinir.
      // Kullanıcının bıraktığı boşluklar ve per araları asla sıkıştırılmaz.
      final vacated = <int>[];
      for (var i = 0; i < _rackSlotCount; i++) {
        final id = _rackSlots[i];
        if (id != null && !serverSet.contains(id)) {
          _rackSlots[i] = null;
          vacated.add(i);
        }
      }
      // Okey değiştirme: masadaki okeyi kendi taşınla alınca okey, verdiğin
      // taşın boşalttığı yuvaya oturur (ıstakada rastgele bir yere düşmez).
      final incoming = serverIds.where((id) => !_rackSlots.contains(id)).toList();
      if (vacated.length == 1 && incoming.length == 1) {
        _rackSlots[vacated.first] = incoming.first;
      }

      // Yeni çekilen taş per aralarındaki ilk boşluğa sokulmaz.
      // Yeni taş ıstakanın sağ-alt tarafındaki boş yuvaya gelir.
      _rackGroupStarts.retainAll(serverSet);

      final present = _rackSlots.whereType<String>().toSet();
      for (final id in serverIds) {
        if (present.contains(id)) continue;
        final empty = _defaultIncomingRackSlot();
        if (empty >= 0) {
          _rackSlots[empty] = id;
          present.add(id);
        }
      }
    }

    // El dağıtılınca taşlar kendiliğinden en yüksek puanlı seri dizilimine
    // girer; oyuncu sonra istediği taşı istediği yere sürükleyebilir.
    if (newHand && hand.isNotEmpty && !_isDuz) {
      _applyRackArrangement(_seriesArrangementForRack(hand));
    }
  }

  void _applyRackArrangement((List<String>, Set<String>, int) result) {
    _rackManuallyEdited = false;
    for (var i = 0; i < _rackSlotCount; i++) {
      _rackSlots[i] = null;
    }

    final order = result.$1;
    if (order.isEmpty) {
      _rackGroupStarts.clear();
      return;
    }

    // 101 Plus hissi: perler arasında tam bir "boş taş yuvası" bırakmıyoruz.
    // Taşlar fiziksel yuvalarda ardışık kalıyor; grup başlangıçları ayrı
    // metadata olarak saklanıyor ve renderer yalnızca küçük bir görsel aralık
    // ekliyor. Bu sayede SERİ/ÇİFT DİZ sonrası çekilen taş perleri birleştirmez
    // ama aralar da bir taş genişliği kadar açılmaz.
    _rackGroupStarts
      ..clear()
      ..addAll(result.$2);

    final firstRowCount = result.$3.clamp(1, _rackCols).toInt();
    var topCol = 0;
    var bottomCol = 0;
    // Sahip isteği (20.12): perler arasında GERÇEK bir boş yuva olsun (SERİ/ÇİFT
    // DİZ sonrası da). Her grup bir boşlukla ayrılır; sıraya sığmayan grup alt
    // sıraya geçer (grup bölünmez). Yer yetmezse eski bitişik dizilime dönülür.
    final groups = <List<String>>[];
    for (final id in order) {
      if (groups.isEmpty || result.$2.contains(id)) groups.add(<String>[]);
      groups.last.add(id);
    }
    final placed = <int, String>{};
    var row = 0, col = 0;
    var fits = true;
    for (final g in groups) {
      if (col > 0) col++;
      if (col + g.length > _rackCols) {
        row++;
        col = 0;
      }
      if (row >= _rackRows || g.length > _rackCols) {
        fits = false;
        break;
      }
      for (final id in g) {
        placed[row * _rackCols + col++] = id;
      }
    }
    if (fits) {
      placed.forEach((slot, id) => _rackSlots[slot] = id);
      return;
    }
    for (var i = 0; i < order.length && i < _rackSlotCount; i++) {
      if (i < firstRowCount && topCol < _rackCols) {
        _rackSlots[topCol++] = order[i];
      } else if (bottomCol < _rackCols) {
        _rackSlots[_rackCols + bottomCol++] = order[i];
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) unawaited(_requestLeaveTable());
        },
        child: Scaffold(
          backgroundColor: OkeyXColors.ink,
          body: SafeArea(
            child: Stack(
              children: [
                Positioned.fill(child: TableFxLayer(controller: _fx, child: _gameSurface())),
                if (!_loading && _state['started'] != true && '${_state['phase']}' == 'waiting')
                  Positioned.fill(child: _waitingRoomOverlay()),
                if (_loading) Positioned.fill(child: _loadingPanel()),
                if (_error.isNotEmpty && !_loading && !_error.contains('Masa artık mevcut değil'))
                  Positioned(
                    left:0,right:0,top:58,
                    child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:560),child:_errorBanner())),
                  ),
                if (_error.contains('Masa artık mevcut değil') && _roomGoneConfirmed)
                  Positioned.fill(child: _roomFinishedSplash()),
                if (_error.contains('Masa artık mevcut değil') && !_roomGoneConfirmed)
                  Positioned.fill(child: _reconnectingPill()),
                if (!_error.contains('Masa artık mevcut değil'))
                  Positioned.fill(child: ValueListenableBuilder<int>(valueListenable: _nowMsNotifier, builder: (_, __, ___) => Stack(fit: StackFit.expand, children: _connectionOverlay()))),
                if (_eventText.isNotEmpty && _eventType != 'opened' && _eventType != 'one_tile')
                  Positioned(
                    top: 58,
                    left: 0,
                    right: 0,
                    child: IgnorePointer(child: Center(child: _eventBanner())),
                  ),
                // Taş uçuşları (atma, çekme, açma/işleme, rakip atışı).
                // Uçan taşlar ayrı katmanda: atış kareleri masanın geri kalanını yeniden çizdirmez.
                Positioned.fill(child: RepaintBoundary(child: _flightLayer())),
                if (_openingSplashKey != null)
                  Positioned.fill(child: _openingSplash()),
                if (_drawRevealTile != null)
                  Positioned.fill(child: _drawRevealOverlay()),
                if (_feel != null)
                  Positioned.fill(
                    child: DrawFeelOverlay(
                      key: ValueKey('feel-${_feel!.tile['id']}'),
                      reveal: TileWidget(tile: _tile({..._feel!.tile, 'useful': false, 'face_down': false}), skinId: _viewerTileSkin, bigNumber: _bigNumbers),
                      title: _feel!.title,
                      subtitle: _feel!.subtitle,
                      gold: _feel!.gold,
                      onReveal: () => unawaited(GameAudio.sfx('hot_draw', enabled: _soundEnabled, volume: .8)),
                      onDone: _feel!.done,
                    ),
                  ),
                if (_canOpenFlash != null)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: Align(
                        // Üst şerit (el açma şeridiyle aynı hizada), dokunmayı kesmez.
                        alignment: const Alignment(0, -.46),
                        child: TweenAnimationBuilder<double>(
                          key: ValueKey(_canOpenFlash),
                          tween: Tween(begin: 0, end: 1),
                          duration: const Duration(milliseconds: 200),
                          curve: Curves.easeOut,
                          builder: (context, v, child) => Opacity(opacity: v, child: Transform.translate(offset: Offset(0, 6 * (1 - v)), child: child)),
                          child: FeelCaption(
                            title: _canOpenFlash!.split('  ').first,
                            subtitle: _canOpenFlash!.contains('  ') ? _canOpenFlash!.split('  ').last : '',
                            accent: OkeyXColors.mint,
                          ),
                        ),
                      ),
                    ),
                  ),
                if (_introActive)
                  Positioned.fill(child: _introOverlay()),
                if (_state['viewer_afk_bot'] == true)
                  Positioned.fill(child: _afkOverlay()),
                if (_giftKind.isNotEmpty)
                  Positioned.fill(
                    child: IgnorePointer(child: RepaintBoundary(child: _giftOverlay())),
                  ),
                if (_bigGift != null)
                  Positioned.fill(child: RepaintBoundary(child: _bigGiftOverlay())),
                if (_canakBreak != null)
                  Positioned.fill(child: IgnorePointer(child: _canakBreakOverlay())),
                if (_roundBurst != null)
                  Positioned.fill(
                    child: RoundEndBurst(
                      key: ValueKey('burst-${_roundBurst!.$1['seat']}-${_state['round_index']}'),
                      avatar: _playerAvatar(_roundBurst!.$1, radius: 42),
                      title: roundWinnerBannerTitle(
                        winnerSeat: _integer(_roundBurst!.$1['seat'], fallback: -1),
                        viewerSeat: _viewerSeat,
                        winnerName: '${_roundBurst!.$1['name'] ?? ''}',
                      ),
                      subtitle: _roundBurst!.$2,
                    ),
                  ),
                if (_voiceInvite != null && !_voiceEnabled)
                  Positioned(
                    top: 56,
                    left: 0,
                    right: 0,
                    child: Center(child: GestureDetector(
                      onTap: () async {
                        final roomId = '${_state['room_id'] ?? _api.roomId ?? ''}'.trim();
                        setState(() => _voiceInvite = null);
                        try {
                          final v = _ensureVoice(roomId);
                          await v.waitForIce();
                          await v.join(_voicePeerIds());
                          if (mounted) setState(() => _voiceEnabled = true);
                          _tableNotice('Masayı dinliyorsun. Konuşmak için mikrofona dokun ya da basılı tut.');
                        } catch (_) {}
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(colors: [Color(0xFF231743), Color(0xFF150E28)]),
                          borderRadius: BorderRadius.circular(99),
                          border: Border.all(color: OkeyXColors.mint.withValues(alpha: .7)),
                          boxShadow: const [BoxShadow(color: Color(0x88000000), blurRadius: 12)],
                        ),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          const Icon(Icons.headset_mic_rounded, size: 16, color: OkeyXColors.mint),
                          const SizedBox(width: 8),
                          Text('$_voiceInvite mikrofonu açtı • DİNLE', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: OkeyXColors.cream)),
                        ]),
                      ),
                    )),
                  ),

                if ('${_state['phase']}' == 'finished' &&
                    _shownRoundKey != null)
                  Positioned.fill(child: _finishCelebration()),
                if (_busy)
                  const Positioned(
                    top: 4,
                    left: 4,
                    child: SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2, color: OkeyXColors.gold),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );

  /// Masada kullanılan örtü: mağazadan alınıp takılan örtü varsa o, yoksa ayarlardaki tema.
  String get _feltTheme {
    final cloth = '${_map(_viewer['loadout'])['cloth'] ?? ''}';
    return cloth.startsWith('cloth_') && cloth != 'cloth_green' ? cloth : widget.preferences.tableTheme;
  }
  String _tileSkinForSeat(int seat){for(final raw in _list(_state['players'])){final p=_map(raw);if(_integer(p['seat'])==seat){final v='${_map(p['loadout'])['tiles']??'tiles_ivory'}';return v.isEmpty?'tiles_ivory':v;}}return 'tiles_ivory';}
  String get _viewerTileSkin=>_tileSkinForSeat(_viewerSeat);

  int _parseTableTransferAmount(String raw) => parseCoinAmount(raw);


  Future<void> _sendCoinsAtTable(String targetId, String name) async {
    if (_busy || targetId.isEmpty || targetId == widget.profile.userId) return;
    final wallet = _integer(_state['viewer_chips'], fallback: widget.profile.coins);
    final controller=TextEditingController();
    final amount = await showDialog<int>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setLocal) {
          final parsed=_parseTableTransferAmount(controller.text);
          final valid=parsed>=1 && parsed<=wallet;
          return OkxAlert(
            title: Row(children: [
              const Icon(Icons.paid_rounded, color: OkeyXColors.gold),
              const SizedBox(width: 7),
              Expanded(child: Text('$name • Altın Gönder', maxLines: 1, overflow: TextOverflow.ellipsis)),
            ]),
            content: SizedBox(
              width: 420,
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Bakiyen ${_compactMoney(wallet)} • Günlük gönderim limiti yok.', style: const TextStyle(fontSize: 11, color: Colors.white60)),
                const SizedBox(height: 10),
                TextField(
                  controller: controller,
                  autofocus: true,
                  // Sahip isteği: rakam klavyesi değil, harf klavyesi; "5m", "2,5m", "1mr" yazılabilsin.
                  keyboardType: TextInputType.text,
                  autocorrect: false,
                  enableSuggestions: false,
                  onChanged: (_) => setLocal(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Gönderilecek altın',
                    hintText: 'Örn. 500K • 2,5M • 1Mr',
                    prefixIcon: Icon(Icons.monetization_on_rounded),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  parsed<1?'Miktarı yaz.':parsed>wallet?'Bakiyen yetersiz.':'Gönderilecek: ${_compactMoney(parsed)} altın',
                  style: TextStyle(fontSize: 9, color: valid ? OkeyXColors.mint : OkeyXColors.danger, fontWeight: FontWeight.w900),
                ),
              ]),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('VAZGEÇ')),
              FilledButton.icon(
                onPressed: valid ? () => Navigator.pop(dialogContext, parsed) : null,
                icon: const Icon(Icons.send_rounded, size: 15),
                label: const Text('GÖNDER'),
              ),
            ],
          );
        },
      ),
    );
    controller.dispose();
    if (amount == null || amount <= 0 || !mounted) return;
    setState(() => _busy = true);
    try {
      final out = await _api.transferCoins(targetId, amount);
      if (!mounted) return;
      if (out['ok'] == true) {
        final next = _integer(out['sender_chips'], fallback: wallet - amount);
        setState(() => _state = {..._state, 'viewer_chips': next});
        if (_vibrationEnabled) unawaited(Buzz.medium());
        unawaited(GameAudio.sfx('reward', enabled: _soundEnabled, volume: .56));
        _tableNotice('$name kullanıcısına ${_compactMoney(amount)} altın gönderildi.');
      } else {
        final code = '${out['code'] ?? 'transfer_failed'}';
        _tableNotice(switch (code) {
          'friends_only' => 'Altın göndermek için önce arkadaş olmalısınız.',
          'insufficient_balance' => 'Bakiyen yetersiz.',
          _ => 'Altın gönderilemedi • $code',
        });
      }
    } catch (error) {
      if (mounted) _tableNotice(_friendlyCode('$error'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _titleLabel(String id) => switch (id) {
        'title_bogaz_sampiyonu' => 'Boğaz Şampiyonu',
        'title_bogaz_ustasi' => 'Boğaz Ustası',
        'title_okey_hunter' => 'Okey Avcısı',
        'title_zumrut' => 'Zümrüt Usta',
        'title_turkuaz' => 'Turkuaz Şah',
        'title_lacivert' => 'Gece Kartalı',
        'title_yakut' => 'Yakut Yürek',
        'title_sultan' => 'Masa Sultanı',
        'title_pair_master' => 'Çift Ustası',
        'title_series_master' => 'Seri Ustası',
        'title_night_owl' => 'Gece Kuşu',
        'title_table_legend' => 'Masa Efsanesi',
        'title_comeback' => 'Geri Dönüş Ustası',
        'title_veteran' => '101 Veteranı',
        'title_lucky' => 'Şanslı Taş',
        'title_bosphorus' => 'Boğazın Kralı',
        _ => 'OkeyX Oyuncusu',
      };

  Future<void> _sendGiftFromCard(BuildContext dialogContext,String gift,int seat) async {
    Navigator.pop(dialogContext);
    await _sendChat('gift',gift,toSeat:seat);
  }

  Future<void> _addTableFriend(String targetId,String name) async {
    try{
      final out=await _api.friendRequest(targetId);
      if(!mounted)return;
      final code='${out['code'] ?? ''}';
      _tableNotice(out['ok']==true?(code=='accepted'?'$name artık arkadaşın.':code=='already_pending'||code=='already_requested'||code=='already_friends'?'$name için yeni istek yok.':'$name için arkadaşlık isteği gönderildi.'):_friendlyCode(code));
    }catch(error){if(mounted)setState(()=>_error=_friendlyCode('$error'));}
  }

  Future<void> _acceptTableFriend(String targetId,String name) async {
    try{
      final out=await _api.friendAccept(targetId);
      if(!mounted)return;
      _tableNotice(out['ok']==true?'$name artık arkadaşın.':_friendlyCode('${out['code'] ?? ''}'));
    }catch(error){if(mounted)setState(()=>_error=_friendlyCode('$error'));}
  }

  Future<void> _showPlayerProfile(Map<String, dynamic> player) async {
    if (!mounted || player.isEmpty) return;
    final name = '${player['name'] ?? 'Oyuncu'}';
    final stats = _map(player['public_stats']);
    final loadout=_map(player['loadout']);
    final frame='${player['profile_frame'] ?? loadout['frame'] ?? ''}';
    final accent=_cosmeticAccent(frame,_integer(player['vip_level']));
    final games = _integer(stats['games']);
    final wins = _integer(stats['wins']);
    final losses = _integer(stats['losses']);
    final streak = _integer(stats['best_streak']);
    final rate = games > 0 ? ((wins * 100) / games).round() : 0;
    final chips = _integer(player['chips']);
    final targetId='${player['player_id'] ?? ''}';
    final rel='${player['relationship'] ?? 'none'}';
    final friendLabel=rel=='friend'?'ARKADAŞSIN':rel=='sent'?'İSTEK GÖNDERİLDİ':rel=='incoming'?'İSTEĞİ KABUL ET':'ARKADAŞ EKLE';
    final friendBusy=rel=='friend'||rel=='sent';
    final title=_titleLabel('${loadout['title'] ?? ''}');
    final music=_musicKitLabel('${loadout['music_kit'] ?? ''}');
    await showDialog<void>(
      context: context,
      barrierColor:const Color(0xCC00070C),
      builder: (dialogContext) {
        final size=MediaQuery.sizeOf(dialogContext);
        return Dialog(
          backgroundColor:Colors.transparent,
          insetPadding:const EdgeInsets.all(18),
          child:ConstrainedBox(
            constraints:BoxConstraints(maxWidth:560,maxHeight:size.height*.90),
            child:Container(
              decoration:BoxDecoration(gradient:const LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,colors:[Color(0xFF211640),Color(0xFF150E28),Color(0xFF0F0A1D)]),borderRadius:BorderRadius.circular(24),border:Border.all(color:accent.withValues(alpha:.42)),boxShadow:[BoxShadow(color:accent.withValues(alpha:.16),blurRadius:34),const BoxShadow(color:Colors.black54,blurRadius:28,offset:Offset(0,12))]),
              child:SingleChildScrollView(
                padding:const EdgeInsets.all(16),
                child:Column(mainAxisSize:MainAxisSize.min,children:[
                  Row(children:[
                    Container(padding:const EdgeInsets.all(2.5),decoration:BoxDecoration(shape:BoxShape.circle,border:Border.all(color:accent,width:2.4),boxShadow:[BoxShadow(color:accent.withValues(alpha:.32),blurRadius:14)]),child:_playerAvatar(player,radius:27)),
                    const SizedBox(width:11),
                    Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                      Row(children:[Flexible(child:Text(name,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:17,fontWeight:FontWeight.w900))),if(_integer(player['vip_level'])>0)...[const SizedBox(width:6),VipPlate(level:_integer(player['vip_level']),height:18)],if(player['elite']==true)...[const SizedBox(width:6),const VipPlate.pass(height:18)]]),
                      Text('$title • LV ${_integer(player['level'])}',style:TextStyle(fontSize:9,color:accent,fontWeight:FontWeight.w800)),
                      Text('${stats['tier'] ?? 'Başlangıç'} • ${stats['city'] ?? 'Konum gizli'}',style:TextStyle(fontSize:9,color:Colors.white.withValues(alpha:.45))),
                    ])),
                    IconButton(onPressed:()=>Navigator.pop(dialogContext),icon:const Icon(Icons.close_rounded)),
                  ]),
                  const SizedBox(height:11),
                  Row(children:[
                    Expanded(child:_loadoutShowcase(Icons.library_music_rounded,'MÜZİK KİTİ',music,const Color(0xFFADDABF))),const SizedBox(width:6),
                    Expanded(child:_loadoutShowcase(Icons.grid_view_rounded,'TAŞ SETİ',_cosmeticShortLabel('${loadout['tiles'] ?? 'tiles_classic'}'),const Color(0xFF73D9FF))),const SizedBox(width:6),
                    Expanded(child:_loadoutShowcase(Icons.table_bar_rounded,'ISTAKA',_cosmeticShortLabel('${loadout['rack'] ?? 'rack_classic'}'),OkeyXColors.gold)),
                  ]),
                  const SizedBox(height:9),
                  Row(children:[Expanded(child:_profileStatCard('OYUN','$games',Icons.sports_esports_rounded)),const SizedBox(width:7),Expanded(child:_profileStatCard('GALİBİYET','$wins',Icons.emoji_events_rounded)),const SizedBox(width:7),Expanded(child:_profileStatCard('ORAN','%$rate',Icons.query_stats_rounded))]),
                  const SizedBox(height:7),
                  Row(children:[Expanded(child:_profileStatCard('MAĞLUBİYET','$losses',Icons.trending_down_rounded)),const SizedBox(width:7),Expanded(child:_profileStatCard('EN İYİ SERİ','$streak',Icons.local_fire_department_rounded)),const SizedBox(width:7),Expanded(child:_profileStatCard('ALTIN',_compactMoney(chips),Icons.monetization_on_rounded))]),
                  if (_map(_map(player['gift_badges'])['permanent']).isNotEmpty || _giftMarks(player).$1.isNotEmpty || _giftMarks(player).$2.isNotEmpty) ...[
                    const SizedBox(height:8),
                    Row(children:[
                      if (_map(_map(player['gift_badges'])['permanent']).isNotEmpty) ...[
                        GiftArtIcon('${_map(_map(player['gift_badges'])['permanent'])['gift_type'] ?? ''}',size:24),
                        const SizedBox(width:6),
                        Expanded(child:Text('Kalıcı: ${_map(_map(player['gift_badges'])['permanent'])['name']} • ${_map(_map(player['gift_badges'])['permanent'])['from_name'] ?? ''}',maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:10.5,color:OkeyXColors.gold,fontWeight:FontWeight.w800))),
                      ] else const Spacer(),
                      for (final id in [..._giftMarks(player).$1, ..._giftMarks(player).$2.where((x) => !x.$2).map((x) => x.$1)]) Padding(padding:const EdgeInsets.only(left:4),child:GiftArtIcon(id,size:22)),
                    ]),
                  ],
                  if (_list(player['gifts_received']).isNotEmpty) ...[
                    const SizedBox(height:10),
                    const Align(alignment:Alignment.centerLeft,child:Text('HEDİYE KOLEKSİYONU',style:TextStyle(fontSize:9,color:OkeyXColors.gold,fontWeight:FontWeight.w900))),
                    const SizedBox(height:5),
                    SizedBox(height:40,child:ListView(scrollDirection:Axis.horizontal,children:[for(final raw in _list(player['gifts_received']).take(10)) Padding(padding:const EdgeInsets.only(right:6),child:Tooltip(message:'${_map(raw)['name'] ?? 'Hediye'}',child:Container(width:38,alignment:Alignment.center,decoration:BoxDecoration(color:Colors.white10,borderRadius:BorderRadius.circular(10)),child:_GiftArt(kind:'${_map(raw)['name'] ?? 'Hediye'}',size:27))))])),
                  ],
                  const SizedBox(height:10),
                  Row(children:[
                    if(targetId.isNotEmpty) Expanded(child:FilledButton.tonalIcon(onPressed:friendBusy?null:(){Navigator.pop(dialogContext);unawaited(rel=='incoming'?_acceptTableFriend(targetId,name):_addTableFriend(targetId,name));},icon:const Icon(Icons.person_add_alt_1_rounded,size:15),label:Text(friendLabel,style:const TextStyle(fontSize:9,fontWeight:FontWeight.w900)))),
                    if(targetId.isNotEmpty) const SizedBox(width:7),
                    Expanded(child:OutlinedButton.icon(onPressed:(){Navigator.pop(dialogContext);unawaited(_openGiftPicker(targetSeat:_integer(player['seat'])));},icon:const Icon(Icons.local_cafe_rounded,size:15),label:const Text('HEDİYE GÖNDER',style:TextStyle(fontSize:9,fontWeight:FontWeight.w900)))),
                  ]),
                  if(targetId.isNotEmpty) ...[
                    const SizedBox(height:7),
                    SizedBox(width:double.infinity,child:OutlinedButton.icon(
                      onPressed:(){Navigator.pop(dialogContext);unawaited(_sendCoinsAtTable(targetId,name));},
                      icon:const Icon(Icons.paid_rounded,size:15,color:OkeyXColors.gold),
                      label:const Text('ARKADAŞA ALTIN GÖNDER',style:TextStyle(fontSize:9,fontWeight:FontWeight.w900,color:OkeyXColors.gold)),
                    )),
                  ],
                ]),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _miniProfileBadge(String text,Color color)=>Container(padding:const EdgeInsets.symmetric(horizontal:6,vertical:2),decoration:BoxDecoration(color:color.withValues(alpha:.10),borderRadius:BorderRadius.circular(7),border:Border.all(color:color.withValues(alpha:.35))),child:Text(text,style:TextStyle(fontSize:9,color:color,fontWeight:FontWeight.w900)));
  Widget _loadoutShowcase(IconData icon,String label,String value,Color color)=>Container(padding:const EdgeInsets.symmetric(horizontal:8,vertical:8),decoration:BoxDecoration(color:color.withValues(alpha:.06),borderRadius:BorderRadius.circular(12),border:Border.all(color:color.withValues(alpha:.18))),child:Row(children:[Icon(icon,size:16,color:color),const SizedBox(width:6),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(label,style:const TextStyle(fontSize:9,color:Colors.white38,fontWeight:FontWeight.w900)),Text(value,maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:9,fontWeight:FontWeight.w900))]))]));
  String _musicKitLabel(String id)=>switch(id){'music_kit_istanbul'=>'Gece İstanbul','music_kit_anadolu'=>'Anadolu Synth','music_kit_retro'=>'Retro Okey','music_kit_tokyo'=>'Tokyo Night','music_kit_ege'=>'Ege Akşamı','music_kit_bosphorus'=>'Boğaz Neon','music_kit_arcade'=>'Arcade 101','music_kit_sakura'=>'Sakura Beat','music_kit_finalboss'=>'Final Boss','music_kit_karadeniz'=>'Karadeniz Horonu','music_kit_arabesk'=>'Arabesk Gece','music_kit_rumeli'=>'Rumeli Bandosu','music_kit_kahvehane'=>'Kahvehane Sazı','music_kit_lounge'=>'Lounge Caz','music_kit_epic'=>'Destansı Zafer','music_kit_lofi'=>'Lo-fi Kahve',_=>'OkeyX Klasik'};
  String _cosmeticShortLabel(String id)=>id.replaceFirst(RegExp(r'^(rack|tiles|cloth|frame)_'),'').replaceAll('_',' ').toUpperCase();

  Widget _profileStatCard(String title, String value, IconData icon) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
        decoration: BoxDecoration(color: Colors.white.withValues(alpha: .045), borderRadius: BorderRadius.circular(12), border: Border.all(color: Colors.white10)),
        child: Column(children: [
          Icon(icon, size: 15, color: OkeyXColors.cyan),
          const SizedBox(height: 4),
          Text(value, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900)),
          Text(title, style: const TextStyle(fontSize: 9, color: Colors.white38, fontWeight: FontWeight.w800)),
        ]),
      );

  void _tableNotice(String text) {
    if (!mounted) return;
    final sequence = ++_seenEventSequence;
    setState(() {
      _eventText = text;
      _eventType = 'info';
    });
    Future<void>.delayed(const Duration(seconds: 2), () {
      if (mounted && _seenEventSequence == sequence) {
        setState(() {
          _eventText = '';
          _eventType = '';
        });
      }
    });
  }

  Future<void> _setTableSafety(String targetId, String action) async {
    try {
      if (action == 'mute') {
        await _api.setMute(targetId, true);
        _tableNotice('Oyuncu susturuldu.');
      } else {
        await _api.setBlock(targetId, true);
        _tableNotice('Oyuncu engellendi.');
      }
    } catch (error) {
      if (mounted) setState(() => _error = _friendlyCode('$error'));
    }
  }

  Future<void> _reportTablePlayer(String targetId) async {
    final reason = await showDialog<String>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: const Text('Şikâyet nedeni'),
        children: [
          for (final reason in const ['Hakaret / taciz', 'Spam', 'Hile şüphesi', 'Uygunsuz isim', 'Diğer'])
            SimpleDialogOption(onPressed: () => Navigator.pop(dialogContext, reason), child: Text(reason)),
        ],
      ),
    );
    if (reason == null) return;
    try {
      await _api.reportPlayer(targetId, reason);
      _tableNotice('Şikâyet gönderildi.');
    } catch (error) {
      if (mounted) setState(() => _error = _friendlyCode('$error'));
    }
  }

  Widget _rackSlotRow(
    int rowStart,
    Map<String, Map<String, dynamic>> byId,
    bool compact,
  ) =>
      LayoutBuilder(
        builder: (context, constraints) {
          final screen = MediaQuery.sizeOf(context);
          final narrow = screen.width <= 900 || screen.height <= 520;
          // Sahip isteği (20 Aralık): yuvalar düz bir ızgara; üst/alt sıra alt alta
          // hizalı, 18 yuva ıstakanın tam genişliğine yayılır. Grup sınırları
          // taşları kaydırmaz (kaydırmak komşu taşları "ayrık" gösteriyordu: alt
          // sırada yan yana 5-6 birleşmemiş görünüyordu); yalnız o sırada ince
          // altın bir ayraç çizilir.
          final dividerCols = <int>{
            for (var col = 1; col < _rackCols; col++)
              if (_rackSlots[rowStart + col] != null && _rackSlots[rowStart + col - 1] != null && _rackGroupStarts.contains(_rackSlots[rowStart + col])) col,
          };
          var tileHeight = constraints.maxHeight
              .clamp(20.0, narrow ? 69.0 : 80.0)
              .toDouble();
          final rackInset = compact ? 8.0 : 12.0;
          // Simetrik (sahip isteği 26.12): soldaki ve sağdaki pay eşit, iki
          // sıra aynı hizadan başlar; gruplar arası tam yarım taş.
          final startX = rackInset / 2;
          final usable = constraints.maxWidth - rackInset;
          final slotStep = usable / _rackCols;
          // Taş görselinin iki yanında ~%4 şeffaf pay var: yuva sıkışıksa taşlar
          // bitişik, genişse yuvanın ortasında eşit aralıkla durur.
          var tileWidth = (slotStep / .955)
              .clamp(tileHeight * .62, tileHeight * .80)
              .clamp(narrow ? 20.0 : 26.0, narrow ? 60.0 : 64.0)
              .toDouble();
          if (tileWidth * .955 > slotStep) {
            final factor = (slotStep / (tileWidth * .955)).clamp(.3, 1.0).toDouble();
            tileWidth *= factor;
            tileHeight *= factor;
          }

          _rackTileW = tileWidth;
          _rackTileH = tileHeight.clamp(1.0, constraints.maxHeight).toDouble();
          // Perler arası tek boş yuva (iki dolu yuvanın arası) dar çizilir
          // (sahip: "boşluklar büyük ve saçma"). Mantıksal yuvalar aynı kalır;
          // genişlik yalnız bırakınca değişir ve sütunlar kayarak yerine geçer,
          // sürükleme sırasında hiçbir şey zıplamaz.
          bool filled(int col) => col >= 0 && col < _rackCols && _rackSlots[rowStart + col] != null;
          final widths = List<double>.generate(_rackCols, (col) => !filled(col) && filled(col - 1) && filled(col + 1) ? slotStep * .5 : slotStep);
          final lefts = <double>[];
          var cursorX = startX;
          for (var col = 0; col < _rackCols; col++) {
            lefts.add(cursorX);
            cursorX += widths[col];
          }

          return SizedBox(
            width: constraints.maxWidth,
            height: constraints.maxHeight,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                for (var col = 0; col < _rackCols; col++)
                  AnimatedPositioned(
                    key: ValueKey('rack-col-${rowStart + col}'),
                    duration: _reducedFx ? Duration.zero : const Duration(milliseconds: 170),
                    curve: Curves.easeOutCubic,
                    left: lefts[col],
                    top: 0,
                    width: widths[col],
                    height: constraints.maxHeight,
                    child: _rackSlotTarget(
                      rowStart + col,
                      byId[_rackSlots[rowStart + col]],
                      tileWidth,
                      constraints.maxHeight,
                      tileHeight,
                    ),
                  ),
                for (final col in dividerCols)
                  Positioned(
                    left: lefts[col] - 1.5,
                    top: constraints.maxHeight * .14,
                    width: 3,
                    height: constraints.maxHeight * .72,
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(2),
                          gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x00FFE08A), Color(0xFFFFD166), Color(0x00FFE08A)]),
                          boxShadow: const [BoxShadow(color: Color(0x66FFC24A), blurRadius: 4)],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      );

  Widget _rackSlotTarget(
    int slot,
    Map<String, dynamic>? json,
    double tileWidth,
    double rowHeight,
    double tileHeight,
  ) {
    final id = json == null ? null : '${json['id']}';
    final h = tileHeight.clamp(1.0, rowHeight).toDouble();
    // Okey Plus gibi: sürüklerken hiçbir komşu kıpırdamaz. Yalnız hedef yuva
    // ince bir çerçeveyle parlar; bırakınca yer değişimi tek hamlede olur.
    final Widget content = json == null
        ? GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _selectedTileId == null ? null : () => _moveSelectedTo(slot),
            child: const SizedBox.expand(),
          )
        : Center(
            child: OverflowBox(
              minWidth: tileWidth,
              maxWidth: tileWidth,
              child: SizedBox(
                width: tileWidth,
                height: h,
                child: KeyedSubtree(
                  key: ValueKey('rack-slot-$slot-$id'),
                  child: _flipWrap(id!, _rackTile(json, tileWidth, h, slot)),
                ),
              ),
            ),
          );
    return DragTarget<String>(
      key: _rackSlotKeys[slot],
      hitTestBehavior: HitTestBehavior.opaque,
      // Istakadaki taşlar burada değil, bırakılınca kalkan taşın merkezine göre
      // yerleşir (görünen hedef = düşülen yer). Yalnız deste/yan taş burada.
      onWillAcceptWithDetails: (details) => details.data != id && details.data.startsWith('__'),
      onAcceptWithDetails: (details) {
        final data = details.data;
        final after = _dropIsAfter(slot, details.offset);
        _hoverSlotN.value = -1;
        if (data == '__stock__') {
          unawaited(_drawStockIntoSlot(slot, insertAfter: after));
        } else if (data == '__left__') {
          unawaited(_takeLeftIntoSlot(slot, insertAfter: after));
        } else {
          _moveRackTileToSlot(data, slot, insertAfter: after);
        }
      },
      // Sahip geri bildirimi (13 Aralık): sürüklerken ıstakada sarı çerçeve/iz kalmaz.
      // Hedefi parmaktaki taşın kendisi gösterir; bırakınca taş yerine yumuşakça oturur.
      builder: (context, candidates, rejected) => ValueListenableBuilder<({Map<String, int> slots, int target})>(
        valueListenable: _rackPreviewN,
        child: content,
        builder: (context, preview, child) {
          var delta = Offset.zero;
          final rects = _rackDragRects;
          final to = id == null ? null : preview.slots[id];
          if (to != null && to != slot && rects != null && to < rects.length && id != _draggingRackId) {
            // Merkezden merkeze: dar ayraç yuvasına kayan taş da tam ortalanır.
            final box = _rackSlotKeys[slot].currentContext?.findRenderObject();
            if (box is RenderBox && box.attached) delta = box.globalToLocal(rects[to].center) - box.size.center(Offset.zero);
          }
          return Stack(clipBehavior: Clip.none, fit: StackFit.expand, children: [
            if (_rackLiveShift && preview.target == slot) Center(child: _rackGhost(tileWidth, h)),
            TweenAnimationBuilder<Offset>(
              key: ValueKey('shift-$slot-$id'),
              tween: Tween<Offset>(begin: Offset.zero, end: delta),
              duration: _reducedFx ? Duration.zero : const Duration(milliseconds: 150),
              curve: Curves.easeOutCubic,
              builder: (context, o, c) => o == Offset.zero ? c! : Transform.translate(offset: o, child: c),
              child: child,
            ),
          ]);
        },
      ),
    );
  }

  /// Hedef yuvadaki ince cam iz (kalın sarı çerçeve değil).
  Widget _rackGhost(double w, double h) => IgnorePointer(
        child: Container(
          width: w * .94,
          height: h * .94,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(w * .16),
            color: const Color(0x1AFFFFFF),
            border: Border.all(color: const Color(0x99BFF6FF), width: 1.3),
            boxShadow: const [BoxShadow(color: Color(0x4434E7FF), blurRadius: 10)],
          ),
        ),
      );

  Rect? _rackGlobalRect() {
    final box = _rackKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize || !box.attached) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  /// Bırakılan taş ıstakaya mı ait: kalkan taş yüzünden biraz yukarıdan
  /// bırakmak da ıstaka sayılır (yanlışlıkla atış olmasın).
  double get _rackDropMargin => math.max(8.0, _rackTileH * .45);

  void _updateRackPreview(String id, Offset center) {
    final rack = _rackGlobalRect();
    final target = rack != null && rack.inflate(_rackDropMargin).contains(center) ? _nearestRackSlot(center) : -1;
    if (target != _hoverSlotN.value) _hoverSlotN.value = target;
    if (target == _rackPreviewN.value.target) return;
    if (target < 0 || !_rackLiveShift) {
      _rackPreviewN.value = (slots: const <String, int>{}, target: target);
      return;
    }
    final from = _rackSlots.indexOf(id);
    final next = from == target ? List<String?>.from(_rackSlots) : _droppedRack(_rackSlots, id, from, target);
    _rackPreviewN.value = (slots: {for (var i = 0; i < next.length; i++) if (next[i] != null) next[i]!: i}, target: target);
  }

  Widget _rackTile(
    Map<String, dynamic> json,
    double width,
    double height,
    int slot,
  ) {
    final id = '${json['id']}';
    final selected = _selectedTileId == id || _longPressRackGroupIds.contains(id);
    final pendingLeft = '${_viewer['pending_left_tile_id'] ?? ''}' == id;
    final pendingPreview = _map(_state['pending_left_opening']);
    final pendingCanOpen = pendingLeft && pendingPreview['can_open'] == true;
    final dropPulse = _rackDropPulseId == id;
    final penaltyIds = _list(_state['penalty_tile_ids']).map((e) => '$e').toSet();
    final renderJson = <String, dynamic>{
      ...json,
      'useful': penaltyIds.contains(id),
      // Okeyi kapatma: yardımsız masada oyuncu dokunarak elle kapatır;
      // yardımlı masalarda okey ıstakaya kapalı (ters) gelir, dokununca kısa
      // süre açılıp tekrar kapanır.
      'face_down': json['joker'] == true && (_manualOkeyClose ? _revealedJokerIds.contains(id) : !_peekJokerIds.contains(id)),
    };
    final groupDelta = _longPressRackGroupIds.contains(id) ? _longPressRackGroupDelta : Offset.zero;
    Widget tile = AnimatedContainer(
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeOutCubic,
      transform: Matrix4.translationValues(groupDelta.dx, ((selected || pendingCanOpen) ? -3 : 0) + groupDelta.dy - (_longPressRackGroupIds.contains(id) ? 6 : 0), 0),
      padding: (selected || pendingLeft) ? const EdgeInsets.all(1.5) : EdgeInsets.zero,
      decoration: (selected || pendingLeft)
          ? BoxDecoration(
              border: Border.all(color: pendingLeft || _longPressRackGroupIds.contains(id) ? OkeyXColors.gold : const Color(0xFF3CCF8E), width: pendingCanOpen ? 2.8 : 2),
              boxShadow: _longPressRackGroupIds.contains(id) ? const [BoxShadow(color: Color(0x80000000), blurRadius: 12, offset: Offset(0, 8))] : (pendingCanOpen ? [BoxShadow(color: OkeyXColors.gold.withValues(alpha: .48), blurRadius: 14, spreadRadius: 1)] : null),
              borderRadius: BorderRadius.circular(8),
            )
          : null,
      width: width,
      height: height,
      child: Stack(clipBehavior: Clip.none, children:[
        Positioned.fill(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 360),
            transitionBuilder: (child, animation) => AnimatedBuilder(
              animation: animation,
              child: child,
              builder: (context, c) {
                // Taş kendi ekseninde döner: yarıya kadar eski yüz, sonra yeni yüz.
                final angle = (1 - animation.value) * math.pi / 2;
                return Transform(alignment: Alignment.center, transform: Matrix4.identity()..setEntry(3, 2, .002)..rotateY(angle), child: c);
              },
            ),
            child: KeyedSubtree(
              key: ValueKey('face-$id-${renderJson['face_down']}'),
              child: TileWidget(tile: _tile(renderJson), skinId: _viewerTileSkin, bigNumber: _bigNumbers),
            ),
          ),
        ),
        if (pendingLeft) Positioned(right:-3,top:-5,child:Container(padding:const EdgeInsets.symmetric(horizontal:3,vertical:1),decoration:BoxDecoration(color:OkeyXColors.gold,borderRadius:BorderRadius.circular(6)),child:Text(pendingCanOpen?'AÇ':'KULLAN',style:const TextStyle(fontSize:9,color:Color(0xFF1D1338),fontWeight:FontWeight.w900)))),
      ]),
    );
    if (_dealAnimating && _dealSequence > 0) {
      tile = _DealInTile(
        key: ValueKey('deal-$_dealSequence-$id'),
        delayMs: _dealRevealDelay(slot),
        child: tile,
      );
    }
    tile = AnimatedScale(duration: const Duration(milliseconds: 120), curve: Curves.easeOutBack, scale: dropPulse ? 1.055 : 1.0, child: tile);
    if (_okeyGlowId == id) {
      // Yeni gelen özel taş: ince çerçeve iki kez nefes alıp söner, üstünde
      // küçük bir işaret bir kez iner. Kaba parlama yok.
      tile = NewTileMarker(key: ValueKey('newtile-$id'), color: _okeyGlowGold ? const Color(0xFFFFD23A) : OkeyXColors.mint, reduced: _reducedFx, child: tile);
    }
    if (_flipInIds.contains(id)) {
      // Desteden gelen taş yuvasına inerken kendi ekseninde dönüp açılır.
      tile = TweenAnimationBuilder<double>(
        key: ValueKey('flipin-$id'),
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
        builder: (context, v, child) => Transform(alignment: Alignment.center, transform: Matrix4.identity()..setEntry(3, 2, .002)..rotateY((1 - v) * math.pi / 2), child: child),
        child: tile,
      );
    }
    if (_flyHidden.contains(id)) {
      final now = DateTime.now().millisecondsSinceEpoch;
      final at = _flyHiddenAt.putIfAbsent(id, () => now);
      if (now - at < 2500) {
        tile = Opacity(opacity: 0, child: tile);
        Future<void>.delayed(Duration(milliseconds: 2600 - (now - at)), () {
          if (mounted && _flyHidden.contains(id)) {
            _flyHidden.remove(id);
            _flyHiddenAt.remove(id);
            _rackTick.value++;
          }
        });
      } else {
        _flyHidden.remove(id);
        _flyHiddenAt.remove(id);
      }
    } else {
      _flyHiddenAt.remove(id);
    }

    return _FastDraggable<String>(
      data: id,
      maxSimultaneousDrags: _canArrangeRack ? 1 : 0,
      dragAnchorStrategy: (draggable, context, position) => Offset(width / 2, height * _rackLiftAnchor),
      rootOverlay: true,
      // Taş parmağın üstünde durur; hangi pere bırakıldığı parmağa değil görünen
      // taşın ortasına göre bulunur. Eskiden taş bir üst sıradaki perin üstünde
      // görünürken alttaki pere işleniyordu.
      feedbackOffset: Offset(0, height * (.5 - _rackLiftAnchor)),
      hitTestBehavior: HitTestBehavior.opaque,
      feedback: Material(
        color: Colors.transparent,
        child: Transform.scale(
          scale: 1.0,
          child: Container(
            width: width,
            height: height,
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), boxShadow: const [BoxShadow(color: Color(0x47000000), blurRadius: 8, offset: Offset(0, 5))]),
            child: TileWidget(tile: _tile(renderJson), skinId: _viewerTileSkin, bigNumber: _bigNumbers),
          ),
        ),
      ),
      // Sürüklenen taşın ıstakada soluk kopyası kalmaz (madde 28: "gölge/çift taş").
      childWhenDragging: Opacity(opacity: 0, child: tile),
      onDragStarted: () {
        // Bütün masayı yeniden kurmak yok: yalnız iki küçük bildirim değişir.
        _dragTileSize = Size(width, height);
        _draggingRackId = id;
        _rackDragRects = _captureRackSlotRects();
        _selectedTileId = null;
        _dragIdN.value = id;
        _hoverSlotN.value = slot;
        _rackPreviewN.value = (slots: const <String, int>{}, target: slot);
        unawaited(GameAudio.sfx('tile_pick', enabled: _soundEnabled, volume: .62));
      },
      onDragUpdate: (details) => _updateRackPreview(id, details.globalPosition + Offset(0, height * (.5 - _rackLiftAnchor))),
      onDragEnd: (details) {
        _hoverSlotN.value = -1;
        _handleRackDragEnd(id, details, width, height);
        _draggingRackId = null;
        _rackPreviewN.value = (slots: const <String, int>{}, target: -1);
        _rackDragRects = null;
        _dragIdN.value = null;
      },
      child: _QuickLongPress(
        onTap: () => _handleRackTap(id),
        onLongPressStart: (details) {
          final group = _rackGroupForTile(id);
          setState(() {
            _longPressRackGroupIds = group.length >= 2 ? group : <String>[id];
            _longPressStartGlobal = details.globalPosition;
            _longPressRackGroupDelta = Offset.zero;
            _longPressRackGroupMoved = false;
          });
          if (_vibrationEnabled) unawaited(Buzz.light());
        },
        onLongPressMoveUpdate: (details) {
          final start = _longPressStartGlobal;
          if (start == null) return;
          final delta = details.globalPosition - start;
          final firstMove = delta.distance >= 10 && !_longPressRackGroupMoved;
          setState(() {
            _longPressRackGroupDelta = delta;
            if (delta.distance >= 10) _longPressRackGroupMoved = true;
          });
          if (firstMove && _vibrationEnabled) unawaited(Buzz.light());
        },
        onLongPressEnd: (details) {
          final group = List<String>.from(_longPressRackGroupIds);
          final moved = _longPressRackGroupMoved;
          setState(() {
            _longPressRackGroupIds = const <String>[];
            _longPressStartGlobal = null;
            _longPressRackGroupDelta = Offset.zero;
            _longPressRackGroupMoved = false;
          });
          if (moved && group.length >= 2) {
            final target = _nearestRackSlot(details.globalPosition);
            if (target >= 0) _moveRackGroupToSlot(group, target);
            return;
          }
          if (json['joker'] == true) {
            if (_manualOkeyClose) {
              setState(() {
                if (!_revealedJokerIds.add(id)) _revealedJokerIds.remove(id);
              });
            } else {
              setState(() => _peekJokerIds.add(id));
              Future<void>.delayed(const Duration(milliseconds: 1600), () {
                if (mounted) setState(() => _peekJokerIds.remove(id));
              });
            }
            unawaited(GameAudio.sfx('tile_pick', enabled: _soundEnabled, volume: .7));
            if (_vibrationEnabled) unawaited(Buzz.light());
          }
        },
        child: tile,
      ),
    );
  }

  void _handleRackTap(String id) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final doubleTap = _lastRackTapId == id && now - _lastRackTapMs <= 300;
    _lastRackTapId = id;
    _lastRackTapMs = now;

    if (doubleTap && _canDiscardTile(id)) {
      // Çift dokunuş: bekleyen taşıma iptal, seçili taş yerinde kalır.
      _pendingTapMove?.cancel();
      _pendingTapMove = null;
      if (_selectedTileId != null) setState(() => _selectedTileId = null);
      unawaited(_discardTile(id));
      return;
    }
    // Bir taş seçiliyken başka taşa dokunmak: seçili taş oraya geçer. Atma
    // sırasındaysan bu dokunuş çift dokunuşun ilki olabilir: taşıma 300 ms
    // bekler; ikinci dokunuş gelirse o taş atılır, seçili taş hiç kıpırdamaz.
    final sel = _selectedTileId;
    if (sel != null && sel != id && _rackSlots.contains(sel)) {
      _pendingTapMove?.cancel();
      if (_canDiscardTile(id)) {
        _pendingTapMove = Timer(const Duration(milliseconds: 300), () {
          _pendingTapMove = null;
          if (!mounted || _selectedTileId != sel || !_rackSlots.contains(id)) return;
          _moveSelectedTo(_rackSlots.indexOf(id));
        });
      } else {
        _lastRackTapId = null;
        _moveSelectedTo(_rackSlots.indexOf(id));
      }
      return;
    }
    if (!_canArrangeRack) return;
    setState(() => _selectedTileId = _selectedTileId == id ? null : id);
    if (_selectedTileId != null) unawaited(GameAudio.sfx('tile_pick', enabled: _soundEnabled, volume: .5));
  }

  void _moveSelectedTo(int target) {
    final sel = _selectedTileId;
    if (sel == null || !_canArrangeRack || target < 0 || target >= _rackSlotCount) return;
    final from = _rackSlots.indexOf(sel);
    if (from < 0 || from == target) {
      setState(() => _selectedTileId = null);
      return;
    }
    _rackChangeAnimated(() {
      _rackGroupStarts.remove(sel);
      _rackManuallyEdited = true;
      _rackSlots.setAll(0, _droppedRack(_rackSlots, sel, from, target));
      _selectedTileId = null;
    }, rackOnly: true);
    unawaited(GameAudio.sfx('tile_drop', enabled: _soundEnabled, volume: .8));
  }

  bool _canDiscardTile(String id) =>
      _canMove &&
      !_busy &&
      '${_state['phase']}' == 'discard' &&
      _viewer['pending_left_tile_id'] == null &&
      _hand.any((tile) => '${tile['id']}' == id);

  Future<void> _discardTile(String id, {Offset? dropTopLeft, Size? dropSize}) async {
    if (!_canDiscardTile(id)) return;
    // İşler taş uyarısı: masadaki bir pere eklenebilen taşı atmak 101'de ceza yazar.
    final penaltyIds = _list(_state['penalty_tile_ids']).map((e) => '$e').toSet();
    // Son taşla bitiş: uyarı ve "Bu taş işler" sesi yok. Bitiş kontrolü önce gelir.
    final finishingDiscard = _hand.length <= 1;
    if (penaltyIds.contains(id) && !finishingDiscard) {
      if (_vibrationEnabled) unawaited(Buzz.heavy());
      unawaited(GameAudio.sfx('warning', enabled: _soundEnabled, volume: .8));
      final go = await _confirmUsefulDiscard();
      if (go != true || !mounted || !_canDiscardTile(id)) return;
    }
    _confirmedDiscardId = '';
    setState(() => _selectedTileId = null);
    // Physical feedback must happen on the finger gesture, not after a
    // round-trip through the multiplayer server.
    unawaited(GameAudio.sfx(_tileImpactSfx(_viewer), enabled: _soundEnabled, volume: .94));
    // Anında tepki: taş sunucuyu beklemeden atma yerine süzülür; reddedilirse
    // ıstakadaki yerine yumuşakça geri döner.
    final tileJson = _serverHand.firstWhere((t) => '${t['id']}' == id, orElse: () => const <String, dynamic>{});
    // Sürükleyip bırakınca taş parmağın bıraktığı yerden yığına süzülür; ıstakaya
    // geri sıçrayıp ikinci kez uçmaz (eskiden iki taş görünüyordu).
    final dropLocal = dropTopLeft == null ? null : _toFxLocal(dropTopLeft);
    final rackRect = _rackTileRect(_rackSlots.indexOf(id));
    final from = dropLocal != null && rackRect != null
        ? Rect.fromLTWH(dropLocal.dx, dropLocal.dy, (dropSize ?? rackRect.size).width, (dropSize ?? rackRect.size).height)
        : rackRect;
    final to = _discardTileRect(_viewerSeat);
    _TileFlight? fl;
    if (!_reducedFx && from != null && to != null && tileJson.isNotEmpty) {
      _flyHidden.add(id);
      _flownDiscardIds.add(id);
      final dist = (from.center - to.center).distance;
      fl = _fly(from, to, tile: tileJson, ms: dropLocal != null ? (120 + dist * .25).clamp(120, 200).toInt() : 200, arc: dropLocal != null ? 4 : 12);
      // İnince taş doğrudan yığında görünür; uçan kopya kaybolur.
      fl.onLand = () {
        if (!mounted || !_flyHidden.contains(id)) return;
        // Taş yere indi: gizleme işareti kalkar. Aksi halde aynı kimlikli taş
        // sonraki elde ıstakaya gelince görünmez kalıyordu.
        _flyHidden.remove(id);
        _flyHiddenAt.remove(id);
        if (_confirmedDiscardId == id) return;
        setState(() => _myOptimisticDiscard = tileJson);
        Future<void>.delayed(const Duration(milliseconds: 3000), () {
          if (mounted && '${_myOptimisticDiscard?['id']}' == id) setState(() => _myOptimisticDiscard = null);
        });
      };
    }
    final out = await _act('discard', {'tile_id': id});
    if (out != null && out['ok'] != false && mounted) {
      setState(() {
        _confirmedDiscardId = id;
        _myOptimisticDiscard = null;
      });
    }
    if (fl != null && (out == null || out['ok'] == false) && mounted) {
      setState(() {
        _flights.remove(fl);
        _flyHidden.remove(id);
        _flownDiscardIds.remove(id);
        if ('${_myOptimisticDiscard?['id']}' == id) _myOptimisticDiscard = null;
      });
      final back = _fly(to!, rackRect ?? from!, tile: tileJson, ms: 220, arc: 10);
      back.onLand = () => GameAudio.sfx('tile_drop', enabled: _soundEnabled, volume: .6);
    }
  }

  Future<bool?> _confirmUsefulDiscard() => showGeneralDialog<bool>(
        context: context,
        barrierDismissible: true,
        barrierLabel: 'İşler taş',
        barrierColor: const Color(0x99000000),
        transitionDuration: const Duration(milliseconds: 200),
        transitionBuilder: (context, a, _, child) => Transform.scale(scale: .85 + .15 * Curves.easeOutBack.transform(a.value), child: Opacity(opacity: a.value, child: child)),
        pageBuilder: (context, _, __) => Center(
          child: Material(
            color: Colors.transparent,
            child: Container(
              width: 400,
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(22),
                gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF5A1030), Color(0xFF1A1134)]),
                border: Border.all(color: const Color(0xFFFF5470), width: 1.6),
                boxShadow: const [BoxShadow(color: Color(0x88FF2436), blurRadius: 30)],
              ),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Row(children: [
                  Icon(Icons.warning_amber_rounded, color: Color(0xFFFFCB45), size: 30),
                  SizedBox(width: 10),
                  Expanded(child: Text('Bu taş işler!', style: TextStyle(fontFamily: OkeyXFonts.number, fontSize: 21, color: Colors.white))),
                ]),
                const SizedBox(height: 8),
                const Text('Bu taş masadaki bir pere eklenebiliyor. Atarsan ceza (101 puan) yazılır. Yine de atmak istiyor musun?', style: TextStyle(fontSize: 13.5, height: 1.4, fontWeight: FontWeight.w600, color: Color(0xFFFFE3EA))),
                const SizedBox(height: 14),
                Row(children: [
                  Expanded(child: OkxButton.ghost(label: 'VAZGEÇ', height: 46, expand: true, onTap: () => Navigator.of(context).pop(false))),
                  const SizedBox(width: 10),
                  Expanded(child: OkxButton(label: 'YİNE DE AT', style: OkxButtonStyle.red, height: 46, expand: true, onTap: () => Navigator.of(context).pop(true))),
                ]),
              ]),
            ),
          ),
        ),
      );

  bool _dropIsAfter(int slot, Offset globalOffset) {
    if (slot < 0 || slot >= _rackSlotKeys.length) return false;
    final context = _rackSlotKeys[slot].currentContext;
    final box = context?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return false;
    final origin = box.localToGlobal(Offset.zero);
    return globalOffset.dx > origin.dx + box.size.width / 2;
  }

  void _moveRackTileToSlot(
    String draggedId,
    int targetSlot, {
    bool? insertAfter,
    Offset? dropTopLeft,
    Map<String, int>? visualSlots,
  }) {
    if (!_canArrangeRack || targetSlot < 0 || targetSlot >= _rackSlotCount) return;
    final from = _rackSlots.indexOf(draggedId);
    if (from < 0) return;
    // Bırakılan taş parmaktan yuvasına kayarak oturur (anında belirmez).
    final glide = dropTopLeft == null ? null : _rackGlideDelta(targetSlot, dropTopLeft);
    if (from == targetSlot) {
      if (glide != null) {
        _rackFlipMs = 40;
        _rackFlip = {draggedId: glide};
        _rackFlipSeq++;
        _rackTick.value++;
      }
      return;
    }
    // Otomatik dizilmiş perlerin grup sınırlarını tek bir manuel sürüklemede
    // komple silme. Önceki sürümde bir taşı oynatınca bütün per boşlukları
    // birleşiyordu. Sadece taşın kendisi grup başlangıcıysa eski işareti kaldır.
    _rackGroupStarts.remove(draggedId);
    _rackManuallyEdited = true;
    // Bırakılan taş zaten parmağın altında: o anında yerine oturur, yalnız
    // yerinden edilen komşu kısa bir kaymayla en yakın boşluğa geçer.
    // Okey Plus gibi: bırakılan taş ~40 ms'de (bir kare) oturur, zıplamaz;
    // yerinden edilen taş da aynı hızla en yakın boşluğa geçer.
    _rackFlipMsNext = 40;
    _rackChangeAnimated(() {
      _rackSlots.setAll(0, _droppedRack(_rackSlots, draggedId, from, targetSlot));
    }, except: draggedId, rackOnly: true, visualBefore: visualSlots, extraFlips: glide == null ? null : {draggedId: glide});
    unawaited(GameAudio.sfx('tile_drop', enabled: _soundEnabled, volume: .86));
  }

  /// Okey Plus kuralı: boş yuvaya bırakılan taş oraya gider. Dolu yuvaya
  /// bırakılırsa oradaki taş aynı sıradaki EN YAKIN boşluğa geçer (eşitlikte
  /// sürüklenen taşın geldiği yöne); başka hiçbir taş kıpırdamaz.
  List<String?> _droppedRack(List<String?> base, String id, int from, int target) =>
      swapIntoRackSlot(base, id, from, target, _rackCols) ?? _insertedRack(base, id, from, target);

  /// Taşı hedef yuvaya koyunca ıstakanın yeni hâli (ekranı değiştirmez).
  /// Sürüklerken komşu taşların yer açması da bununla önizlenir.
  List<String?> _insertedRack(
    List<String?> base,
    String id,
    int from,
    int targetSlot, {
    bool? insertAfter,
  }) {
    final next = List<String?>.from(base);
    {
      if (from >= 0 && from < next.length) {
        next[from] = null;
      }

      // Boş yuvaya bırakıldıysa taş doğrudan oraya gider. Bu, gerçek
      // ıstakadaki gibi oyuncunun istediği yerde fiziksel boşluk bırakmasını
      // sağlar; hiçbir otomatik sıkıştırma yapılmaz.
      if (next[targetSlot] == null) {
        next[targetSlot] = id;
        return next;
      }

      final rowStart = (targetSlot ~/ _rackCols) * _rackCols;
      final rowEnd = rowStart + _rackCols - 1;
      final placeAfter = insertAfter ?? (from >= 0 && from < targetSlot);
      var insertAt = targetSlot + (placeAfter ? 1 : 0);
      insertAt = insertAt.clamp(rowStart, rowEnd).toInt();

      // Sadece hedef satırdaki taşları kaydır. Önceki sürüm bütün 30 yuvayı
      // kaydırdığı için üstten alta/alttan üste taşlar "uçuyordu".
      var emptyRight = -1;
      for (var i = insertAt; i <= rowEnd; i++) {
        if (next[i] == null) {
          emptyRight = i;
          break;
        }
      }

      var emptyLeft = -1;
      for (var i = insertAt; i >= rowStart; i--) {
        if (next[i] == null) {
          emptyLeft = i;
          break;
        }
      }

      if (emptyRight >= 0) {
        for (var i = emptyRight; i > insertAt; i--) {
          next[i] = next[i - 1];
        }
        next[insertAt] = id;
        return next;
      }

      if (emptyLeft >= 0) {
        for (var i = emptyLeft; i < insertAt; i++) {
          next[i] = next[i + 1];
        }
        next[insertAt] = id;
        return next;
      }

      // Hedef satır tamamen doluysa taşları diğer satıra zincirleme itme.
      // Bunun yerine hedef taş ile sürüklenen taş yer değiştirir.
      final displaced = next[targetSlot];
      next[targetSlot] = id;
      if (from >= 0 && from < next.length && from != targetSlot) {
        next[from] = displaced;
      }
      return next;
    }
  }

  int _nearestRackSlot(Offset globalOffset) {
    final cachedRects = _rackDragRects;
    if (cachedRects != null) {
      return nearestRackSlotIndex(
        slotRects: cachedRects,
        globalOffset: globalOffset,
        rows: _rackRows,
        columns: _rackCols,
      );
    }
    var best = -1;
    var bestDistance = double.infinity;
    for (var slot = 0; slot < _rackSlotKeys.length; slot++) {
      final context = _rackSlotKeys[slot].currentContext;
      final box = context?.findRenderObject();
      if (box is! RenderBox || !box.hasSize) continue;
      final origin = box.localToGlobal(Offset.zero);
      final rect = origin & box.size;
      if (rect.inflate(5).contains(globalOffset)) return slot;
      final center = rect.center;
      final dx = center.dx - globalOffset.dx;
      final dy = center.dy - globalOffset.dy;
      final distance = dx * dx + dy * dy;
      if (distance < bestDistance) {
        bestDistance = distance;
        best = slot;
      }
    }
    return best;
  }

  List<Rect>? _captureRackSlotRects() {
    final rects = <Rect>[];
    for (final key in _rackSlotKeys) {
      final box = key.currentContext?.findRenderObject();
      if (box is! RenderBox || !box.hasSize || !box.attached) return null;
      rects.add(box.localToGlobal(Offset.zero) & box.size);
    }
    return rects;
  }

  void _handleExternalDragEnd(
    String source,
    DraggableDetails details,
    double feedbackWidth,
    double feedbackHeight,
  ) {
    if (details.wasAccepted) return;
    final context = _rackKey.currentContext;
    final box = context?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    final origin = box.localToGlobal(Offset.zero);
    final rackRect = origin & box.size;
    final center = details.offset + Offset(feedbackWidth / 2, feedbackHeight / 2);
    if (!rackRect.inflate(8).contains(center)) return;

    final target = _nearestRackSlot(center);
    if (target < 0) return;
    final after = _dropIsAfter(target, center);
    if (source == '__stock__') {
      unawaited(_drawStockIntoSlot(target, insertAfter: after));
    } else if (source == '__left__') {
      unawaited(_takeLeftIntoSlot(target, insertAfter: after));
    }
  }

  void _handleRackDragEnd(
    String id,
    DraggableDetails details,
    double tileWidth,
    double tileHeight,
  ) {
    if (details.wasAccepted) return;
    final context = _rackKey.currentContext;
    final box = context?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    final origin = box.localToGlobal(Offset.zero);
    final rackRect = origin & box.size;
    final feedbackCenter = details.offset + Offset(tileWidth / 2, tileHeight / 2);

    // Grup boşluğuna veya iki drop-zone arasındaki birkaç piksele bırakılmış
    // olsa bile en yakın gerçek yuvayı bul. Mobilde "tutmadı" hissini keser.
    // Görünen hedef (cam iz) neyse taş oraya gider.
    if (rackRect.inflate(_rackDropMargin).contains(feedbackCenter)) {
      final preview = _rackPreviewN.value;
      final target = preview.target >= 0 ? preview.target : _nearestRackSlot(feedbackCenter);
      if (target >= 0) {
        _moveRackTileToSlot(
          id,
          target,
          insertAfter: _dropIsAfter(target, feedbackCenter),
          dropTopLeft: details.offset,
          visualSlots: preview.slots.isEmpty ? null : preview.slots,
        );
      }
      return;
    }

    if (_canDiscardTile(id)) {
      unawaited(_discardTile(id, dropTopLeft: details.offset, dropSize: Size(tileWidth, tileHeight)));
    }
  }

  /// Ekran koordinatındaki bir noktayı uçuş katmanına çevirir.
  Offset? _toFxLocal(Offset global) {
    final layer = _fxLayerKey.currentContext?.findRenderObject();
    if (layer is! RenderBox || !layer.attached) return null;
    try {
      return layer.globalToLocal(global);
    } catch (_) {
      return null;
    }
  }

  int _defaultIncomingRackSlot() {
    // Yeni çekilen taş per aralarındaki ilk boşluğa değil, ıstakanın sağ
    // tarafındaki en boş noktaya gelir. Böylece SERİ/ÇİFT DİZ görünümü
    // çekişten sonra bozulmaz.
    for (var i = _rackSlotCount - 1; i >= _rackCols; i--) {
      if (_rackSlots[i] == null) return i;
    }
    for (var i = _rackCols - 1; i >= 0; i--) {
      if (_rackSlots[i] == null) return i;
    }
    return -1;
  }

  // ───────────── Yumuşak taş hareketi ─────────────

  Rect? _fxRect(GlobalKey key) {
    final box = key.currentContext?.findRenderObject();
    final layer = _fxLayerKey.currentContext?.findRenderObject();
    if (box is! RenderBox || layer is! RenderBox || !box.hasSize || !box.attached || !layer.attached) return null;
    try {
      return box.localToGlobal(Offset.zero, ancestor: layer) & box.size;
    } catch (_) {
      return null;
    }
  }

  Rect? _rackTileRect(int slot) {
    if (slot < 0 || slot >= _rackSlotKeys.length) return null;
    final r = _fxRect(_rackSlotKeys[slot]);
    if (r == null) return null;
    final w = _rackTileW > 0 ? _rackTileW : r.width / .955;
    final h = _rackTileH > 0 ? _rackTileH : r.height;
    return Rect.fromCenter(center: r.center, width: w, height: h);
  }

  Rect? _discardTileRect(int seat) {
    final k = _discardKeys[seat];
    if (k == null) return null;
    final r = _fxRect(k);
    if (r == null || r.width <= 12) return null;
    final tw = r.width - 12;
    return Rect.fromLTWH(r.left + 6, r.top + 6, tw, tw * 1.45);
  }

  _TileFlight _fly(Rect from, Rect to, {Map<String, dynamic>? tile, bool faceDown = false, int ms = 300, double arc = 0, double endScale = 1, bool fadeOut = false, int delayMs = 0, bool hold = false, String? waitDiscardId, bool hand = false, String? skinId}) {
    final fl = _TileFlight(id: ++_flightSeq, from: from, to: to, tile: tile, faceDown: faceDown, ms: ms, arc: arc, endScale: endScale, fadeOut: fadeOut, delayMs: delayMs, hold: hold, waitDiscardId: waitDiscardId, hand: hand, skinId: skinId);
    setState(() => _flights.add(fl));
    if (hold) {
      // Güvenlik: sunucu hiç cevap vermezse uçuş ekranda takılı kalmasın.
      Future<void>.delayed(Duration(milliseconds: ms + delayMs + 2500), () {
        if (!mounted || !_flights.contains(fl)) return;
        setState(() {
          _flights.remove(fl);
          if (fl.waitDiscardId != null) _flyHidden.remove(fl.waitDiscardId);
        });
      });
    }
    return fl;
  }

  void _landFlight(_TileFlight fl) {
    if (!mounted || fl.landed) return;
    fl.landed = true;
    final cb = fl.onLand;
    fl.onLand = null;
    cb?.call();
    if (!fl.hold && _flights.contains(fl)) setState(() => _flights.remove(fl));
  }

  Widget _flightLayer() => IgnorePointer(
        child: Stack(key: _fxLayerKey, clipBehavior: Clip.none, children: [
          for (final fl in _flights)
            TweenAnimationBuilder<double>(
              key: ValueKey('flight-${fl.id}'),
              tween: Tween(begin: 0, end: 1),
              duration: Duration(milliseconds: fl.ms + fl.delayMs),
              onEnd: () => _landFlight(fl),
              builder: (context, raw, _) {
                final total = (fl.ms + fl.delayMs).toDouble();
                final t = fl.ms <= 0 ? 1.0 : ((raw * total - fl.delayMs) / fl.ms).clamp(0.0, 1.0);
                final e = Curves.easeOutCubic.transform(t);
                final r = Rect.lerp(fl.from, fl.to, e)!;
                final bump = math.sin(math.pi * e);
                final lift = bump * fl.arc;
                final scale = (1 + (fl.endScale - 1) * e) * (1 + .06 * bump);
                final opacity = fl.fadeOut ? (1 - ((e - .65) / .35).clamp(0.0, 1.0)) : 1.0;
                final face = !fl.faceDown && fl.tile != null;
                final child = face
                    ? TileWidget(tile: _tile({...fl.tile!, 'useful': false, 'face_down': false}), skinId: fl.skinId ?? _viewerTileSkin, bigNumber: _bigNumbers)
                    : const TileWidget(tile: GameTile(id: 'fly-back', number: 1, colorIndex: 2, faceDown: true));
                return Positioned(
                  left: r.left,
                  top: r.top - lift,
                  width: r.width,
                  height: r.height,
                  child: Opacity(
                    opacity: opacity,
                    child: Transform.scale(
                      scale: scale,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(r.width * .16),
                          boxShadow: [BoxShadow(color: const Color(0x66000000), blurRadius: 3 + 9 * bump, offset: Offset(0, 2 + 7 * bump))],
                        ),
                        child: fl.hand
                            ? Stack(clipBehavior: Clip.none, children: [
                                Positioned.fill(child: child),
                                // El: taşın üst kenarını tutan parmaklar.
                                Positioned(
                                  left: r.width * .05,
                                  top: -r.height * .42,
                                  child: Opacity(
                                    opacity: (1 - ((e - .8) / .2).clamp(0.0, 1.0)),
                                    child: Text('🤏', style: TextStyle(fontSize: r.width * .95, height: 1, shadows: const [Shadow(color: Color(0x88000000), blurRadius: 4, offset: Offset(0, 2))])),
                                  ),
                                ),
                              ])
                            : child,
                      ),
                    ),
                  ),
                );
              },
            ),
        ]),
      );

  /// Istakadaki değişikliği (dizme vb.) taşlar yeni yerlerine kayarak gitsin diye uygular.
  /// Bırakma noktasından hedef yuvadaki taş konumuna, yuvanın kendi
  /// koordinatlarında fark (kayarak oturma animasyonu için).
  Offset? _rackGlideDelta(int slot, Offset dropTopLeftGlobal) {
    if (_reducedFx || slot < 0 || slot >= _rackSlotKeys.length) return null;
    final box = _rackSlotKeys[slot].currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    final tileTopLeft = Offset((box.size.width - _rackTileW) / 2, (box.size.height - _rackTileH) / 2);
    final d = box.globalToLocal(dropTopLeftGlobal) - tileTopLeft;
    return d.distance < 1 ? null : d;
  }

  void _rackChangeAnimated(VoidCallback change, {String? except, bool rackOnly = false, Map<String, int>? visualBefore, Map<String, Offset>? extraFlips}) {
    _rackFlipMs = _rackFlipMsNext;
    _rackFlipMsNext = null;
    void apply(VoidCallback fn) {
      if (rackOnly) {
        fn();
        _rackTick.value++;
      } else {
        setState(fn);
      }
    }
    if (_reducedFx) {
      apply(change);
      return;
    }
    // Canlı yer açma önizlemesi varsa komşular zaten oradalar: animasyon
    // ekranda göründükleri yerden başlar (geri sıçrama olmaz).
    final before = <String, int>{
      for (var i = 0; i < _rackSlots.length; i++)
        if (_rackSlots[i] != null) _rackSlots[i]!: visualBefore?[_rackSlots[i]!] ?? i,
    };
    final rects = <int, Rect?>{};
    Rect? rectOf(int slot) => rects.putIfAbsent(slot, () => _fxRect(_rackSlotKeys[slot]));
    for (final i in before.values) {
      rectOf(i);
    }
    for (var i = 0; i < _rackSlotKeys.length; i++) {
      rectOf(i);
    }
    change();
    final flips = <String, Offset>{};
    for (var i = 0; i < _rackSlots.length; i++) {
      final id = _rackSlots[i];
      if (id == null || id == except) continue;
      final old = before[id];
      if (old == null || old == i) continue;
      final r0 = rects[old], r1 = rects[i];
      if (r0 != null && r1 != null) flips[id] = r0.topLeft - r1.topLeft;
    }
    // Tek kurulum: yer değişimi ve kayma animasyonu aynı karede başlar.
    if (extraFlips != null) flips.addAll(extraFlips);
    apply(() {
      if (flips.isNotEmpty) {
        _rackFlip = flips;
        _rackFlipSeq++;
      }
    });
  }

  Widget _flipWrap(String id, Widget child) {
    final delta = _rackFlip[id];
    if (delta == null) return child;
    return TweenAnimationBuilder<double>(
      key: ValueKey('flip-$_rackFlipSeq-$id'),
      tween: Tween(begin: 1, end: 0),
      duration: Duration(milliseconds: _rackFlipMs ?? 140 + (delta.distance / 8).clamp(0, 110).round()),
      curve: Curves.easeOutCubic,
      builder: (context, v, c) => Transform.translate(offset: delta * v, child: c),
      child: child,
    );
  }

  /// Sunucudan yeni durum geldiğinde: rakiplerin attığı taş avatarından yere
  /// süzülür; açılan/işlenen taşlarımız ıstakadan masadaki yerine kayar.
  void _queueStateFlights(Map<String, dynamic> prev, Map<String, dynamic> next) {
    if (_reducedFx || prev.isEmpty) return;
    final viewer = _integer(next['viewer_seat']);
    final prevDiscards = _map(prev['discards']);
    final nextDiscards = _map(next['discards']);
    for (final entry in nextDiscards.entries) {
      final seat = int.tryParse(entry.key) ?? -1;
      if (seat < 0 || seat == viewer) continue;
      final tile = _map(entry.value);
      final id = '${tile['id'] ?? ''}';
      if (id.isEmpty || id == '${_map(prevDiscards[entry.key])['id'] ?? ''}') continue;
      _incomingDiscard[seat] = id;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final to = _discardTileRect(seat);
        final avatarKey = _avatarKeys[seat];
        final av = avatarKey == null ? null : _fxRect(avatarKey);
        if (to == null || av == null) {
          setState(() => _incomingDiscard.remove(seat));
          return;
        }
        final from = Rect.fromCenter(center: av.center, width: to.width * .8, height: to.height * .8);
        final fl = _fly(from, to, tile: tile, ms: 200, arc: 16, skinId: _tileSkinForSeat(seat));
        fl.onLand = () {
          if (mounted && _incomingDiscard[seat] == id) setState(() => _incomingDiscard.remove(seat));
        };
        // Güvenlik: uçuş herhangi bir nedenle inmezse atılan taş gizli kalmasın.
        Future<void>.delayed(const Duration(milliseconds: 1200), () {
          if (mounted && _incomingDiscard[seat] == id) setState(() => _incomingDiscard.remove(seat));
        });
      });
    }
    // Açma / işleme: elimizden çıkan taşlar
    final snap = _meldSnap;
    if (snap != null && DateTime.now().millisecondsSinceEpoch - snap.$1 < 4000) {
      final nextViewer = _list(next['players']).map(_map).firstWhere((p) => _integer(p['seat']) == viewer, orElse: () => const <String, dynamic>{});
      final nextIds = _list(nextViewer['hand']).map((t) => '${_map(t)['id']}').toSet();
      final gone = snap.$3.keys.where((id) => !nextIds.contains(id)).toList();
      if (gone.isNotEmpty && nextIds.isNotEmpty) {
        _meldSnap = null;
        final pairIds = <String>{
          for (final m in _list(next['melds']).map(_map))
            if (m['kind'] == 'pair')
              for (final t in _list(m['tiles'])) '${_map(t)['id']}',
        };
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          final seri = _fxRect(_seriZoneKey);
          final cift = _fxRect(_ciftZoneKey);
          var i = 0;
          for (final id in gone) {
            final (from, json) = snap.$3[id]!;
            final zone = pairIds.contains(id) ? cift : seri;
            if (zone == null) continue;
            final target = Rect.fromCenter(center: zone.center + Offset(((i % 7) - 3) * from.width * .5, 0), width: from.width * .7, height: from.height * .7);
            _fly(from, target, tile: json, ms: 360, arc: 24, fadeOut: true, delayMs: i * 35);
            i++;
          }
        });
      }
    }
  }

  void _releaseDiscardFlights(Map<String, dynamic> next) {
    final mine = '${_map(_map(next['discards'])['${_integer(next['viewer_seat'])}'])['id'] ?? ''}';
    if (mine.isNotEmpty) _confirmedDiscardId = mine;
    if (_myOptimisticDiscard != null && '${_myOptimisticDiscard!['id']}' == mine) _myOptimisticDiscard = null;
    if (_flights.isEmpty) return;
    final done = _flights.where((f) => f.waitDiscardId != null && f.waitDiscardId == mine).toList();
    if (done.isEmpty) return;
    for (final f in done) {
      _flights.remove(f);
      _flyHidden.remove(f.waitDiscardId);
    }
  }

  Future<void> _drawStockInto(String? beforeId) async {
    final slot = beforeId == null ? null : _rackSlots.indexOf(beforeId);
    await _drawStockIntoSlot(slot == null || slot < 0 ? null : slot);
  }

  Future<void> _drawStockIntoSlot(
    int? targetSlot, {
    bool? insertAfter,
  }) async {
    if (!_canMove || '${_state['phase']}' != 'draw' || _busy) return;
    final beforeHand = List<Map<String, dynamic>>.from(_serverHand);
    final beforeScore = _integer(_state['opening_preview_score']);
    final beforePairs = _integer(_state['opening_preview_pairs']);
    final oldIds = beforeHand.map((e) => '${e['id']}').toSet();
    unawaited(GameAudio.sfx('tile_pick', enabled: _soundEnabled, volume: .88));
    _TileFlight? fl;
    final landSlot = targetSlot ?? _defaultIncomingRackSlot();
    if (targetSlot == null && !_reducedFx) {
      final deck = _fxRect(_deckKey);
      final to = _rackTileRect(landSlot);
      if (deck != null && to != null) {
        fl = _fly(Rect.fromLTWH(deck.left, deck.top, deck.width, deck.width * 1.45), to, faceDown: true, ms: 200, arc: 22, hold: true);
      }
    }
    final out = await _act('draw_stock');
    if (out == null) {
      if (fl != null && mounted) setState(() => _flights.remove(fl));
      return;
    }
    final newIds = _serverHand
        .map((e) => '${e['id']}')
        .where((id) => !oldIds.contains(id))
        .toList();
    final payloadId = '${_map(out['payload'])['tile'] ?? ''}';
    final id = payloadId.isNotEmpty
        ? payloadId
        : (newIds.isNotEmpty ? newIds.first : '');
    if (id.isEmpty) {
      if (fl != null && mounted) setState(() => _flights.remove(fl));
      return;
    }
    _placeExternalTileAtSlot(id, fl != null ? landSlot : targetSlot, insertAfter: insertAfter);
    final drawn = _serverHand.firstWhere((t) => '${t['id']}' == id, orElse: () => const <String, dynamic>{});
    final hot = drawn.isNotEmpty && _isExcitingDraw(drawn, beforeHand, beforeScore, beforePairs);
    // Hissetme anı oynadıysa taş ıstakaya inince zarif bir işaretle belirtilir.
    var marked = drawn['joker'] == true;
    void reveal() {
      if (!mounted) return;
      setState(() {
        if (fl != null) _flights.remove(fl);
        _flyHidden.remove(id);
        _flipInIds.add(id);
        Future<void>.delayed(const Duration(milliseconds: 500), () => _flipInIds.remove(id));
        if (hot) _rackDropPulseId = id;
        if (marked) {
          _okeyGlowId = id;
          _okeyGlowGold = drawn['joker'] == true;
        }
      });
      if (marked) {
        Future<void>.delayed(const Duration(milliseconds: 2000), () { if (mounted && _okeyGlowId == id) setState(() => _okeyGlowId = null); });
      }
      unawaited(GameAudio.sfx(hot ? 'hot_draw' : 'tile_drop', enabled: _soundEnabled, volume: hot ? .55 : .7));
      if (hot) {
        if (_vibrationEnabled) unawaited(Buzz.medium());
        Future<void>.delayed(const Duration(milliseconds: 420), () { if (mounted && _rackDropPulseId == id) setState(() => _rackDropPulseId = null); });
      }
    }
    // Desteden okey ya da açılış eşiğini geçiren taş: elle hissetme anı.
    final crossing = drawn.isEmpty ? null : _openingCrossing(beforeScore, beforePairs);
    final isOkey = drawn['joker'] == true;
    if (crossing != null) marked = true;
    // Açılış eşiğini geçiren (okey olmayan) çekme: tam ekran sahne yerine
    // ıstakanın üstünde kısa şerit; oyuncu taşlarını oynatmaya devam eder.
    // Desteden OKEY ya da açılışa (101 / çift) taşıyan taş: elin desteye
    // uzanıp taşı ovaladığı "hissetme" anı (sahip isteği 14.12 akşam). Dokununca
    // atlanır; "animasyonları azalt" açıksa yalnız kısa üst şerit gösterilir.
    if ((isOkey || crossing != null) && drawn.isNotEmpty) {
      if (_reducedMotion) {
        final text = isOkey ? 'OKEY ÇEKTİN!${crossing == null ? '' : '  ${crossing.$1}'}' : '${crossing!.$1}  ${crossing.$2}';
        setState(() => _canOpenFlash = text);
        Future<void>.delayed(const Duration(milliseconds: 1000), () {
          if (mounted && _canOpenFlash == text) setState(() => _canOpenFlash = null);
        });
      } else {
        setState(() {
          _flyHidden.add(id);
          _feel = (
            tile: drawn,
            title: isOkey ? 'OKEY!' : crossing!.$1,
            subtitle: isOkey ? (crossing == null ? 'Desteden okey çektin' : '${crossing.$1} • ${crossing.$2}') : crossing!.$2,
            gold: isOkey,
            done: () {
              if (!mounted) return;
              setState(() => _feel = null);
              reveal();
            },
          );
        });
        return;
      }
    }
    if (fl != null && !fl.landed) {
      // Sunucu uçuştan hızlı döndü: taş, uçuş yuvaya inince görünür.
      setState(() => _flyHidden.add(id));
      fl.onLand = reveal;
    } else {
      reveal();
    }
  }

  Future<void> _takeLeftInto(String? beforeId) async {
    final slot = beforeId == null ? null : _rackSlots.indexOf(beforeId);
    await _takeLeftIntoSlot(slot == null || slot < 0 ? null : slot);
  }

  Future<void> _takeLeftIntoSlot(
    int? targetSlot, {
    bool? insertAfter,
  }) async {
    if (!_canMove || '${_state['phase']}' != 'draw' || _busy) return;
    final oldIds = _serverHand.map((e) => '${e['id']}').toSet();
    final beforeScore = _integer(_state['opening_preview_score']);
    final beforePairs = _integer(_state['opening_preview_pairs']);
    unawaited(GameAudio.sfx('take_left', enabled: _soundEnabled, volume: .88));
    _TileFlight? fl;
    final landSlot = targetSlot ?? _defaultIncomingRackSlot();
    final leftSeat = _relativeSeat(3);
    final leftTop = _map(_map(_state['discards'])['$leftSeat']);
    if (targetSlot == null && !_reducedFx && leftTop.isNotEmpty) {
      final from = _discardTileRect(leftSeat);
      final to = _rackTileRect(landSlot);
      if (from != null && to != null) {
        fl = _fly(from, to, tile: leftTop, ms: 200, arc: 18, hold: true, skinId: _tileSkinForSeat(leftSeat));
        setState(() => _incomingDiscard[leftSeat] = '__taken__${leftTop['id']}');
      }
    }
    final out = await _act('take_left');
    if (fl != null && mounted) setState(() => _incomingDiscard.remove(leftSeat));
    if (out == null) {
      if (fl != null && mounted) setState(() => _flights.remove(fl));
      return;
    }
    final newIds = _serverHand
        .map((e) => '${e['id']}')
        .where((id) => !oldIds.contains(id))
        .toList();
    final payloadId = '${_map(out['payload'])['tile'] ?? ''}';
    final id = payloadId.isNotEmpty
        ? payloadId
        : (newIds.isNotEmpty ? newIds.first : '');
    if (id.isEmpty) {
      if (fl != null && mounted) setState(() => _flights.remove(fl));
      return;
    }
    _placeExternalTileAtSlot(id, fl != null ? landSlot : targetSlot, insertAfter: insertAfter);
    // Yandan alınan taş açıkta olduğu için hissetme yok: kısa "AÇABİLİRSİN!" parlaması.
    final crossing = _openingCrossing(beforeScore, beforePairs);
    if (crossing != null && mounted) {
      final text = '${crossing.$1}  ${crossing.$2}';
      setState(() => _canOpenFlash = text);
      unawaited(GameAudio.sfx('hot_draw', enabled: _soundEnabled, volume: .6));
      Future<void>.delayed(const Duration(milliseconds: 1000), () {
        if (mounted && _canOpenFlash == text) setState(() => _canOpenFlash = null);
      });
    }
    if (fl != null) {
      void reveal() {
        if (!mounted) return;
        setState(() {
          _flights.remove(fl);
          _flyHidden.remove(id);
        });
      }
      if (!fl.landed) {
        setState(() => _flyHidden.add(id));
        fl.onLand = reveal;
      } else {
        reveal();
      }
    }
  }

  void _placeExternalTileAtSlot(
    String id,
    int? targetSlot, {
    bool? insertAfter,
  }) {
    if (!mounted) return;
    final existing = _rackSlots.indexOf(id);

    // Dokunarak çekmede _syncRackSlots yeni taşı zaten sağ-alt boş yuvaya
    // yerleştirmiş olur. Onu tekrar ilk boşluğa taşıma.
    if (targetSlot == null && existing >= 0) return;

    final target = targetSlot ?? _defaultIncomingRackSlot();
    if (target < 0 || target >= _rackSlotCount) return;
    if (existing == target) return;
    final next = _insertedRack(_rackSlots, id, existing, target, insertAfter: insertAfter);
    _rackSlots.setAll(0, next);
    _rackTick.value++;
  }

  /// Çekilen taş açılış eşiğini ilk kez geçirdiyse (99 → 104 gibi) açıklama döner.
  /// Elde bir kez; açmış oyuncuda ya da önizleme yoksa null.
  (String, String)? _openingCrossing(int beforeScore, int beforePairs) {
    if (_viewer['opened'] == true || _feelThresholdHand == _rackHandKey) return null;
    final minScore = _integer(_state['min_opening_score'], fallback: 101);
    final minPairs = _integer(_state['min_opening_pairs'], fallback: 5);
    final afterScore = _integer(_state['opening_preview_score']);
    final afterPairs = _integer(_state['opening_preview_pairs']);
    if (beforeScore < minScore && afterScore >= minScore) {
      _feelThresholdHand = _rackHandKey;
      return ('AÇABİLİRSİN!', '$beforeScore → $afterScore');
    }
    if (beforePairs < minPairs && afterPairs >= minPairs) {
      _feelThresholdHand = _rackHandKey;
      return ('ÇİFT AÇABİLİRSİN!', '$beforePairs → $afterPairs çift');
    }
    return null;
  }

  bool _isExcitingDraw(
    Map<String, dynamic> drawn,
    List<Map<String, dynamic>> beforeHand,
    int beforeScore,
    int beforePairs,
  ) {
    if (!_assisted) return false;
    if (drawn['joker'] == true) return true;
    final afterScore = _integer(_state['opening_preview_score']);
    final afterPairs = _integer(_state['opening_preview_pairs']);
    if (afterScore > beforeScore || afterPairs > beforePairs) return true;
    final n = _integer(drawn['n']);
    final c = '${drawn['c']}';
    final sameColor = beforeHand
        .where((t) => '${t['c']}' == c && t['joker'] != true)
        .map((t) => _integer(t['n']))
        .toSet();
    if ((sameColor.contains(n - 1) && sameColor.contains(n + 1)) ||
        (sameColor.contains(n - 2) && sameColor.contains(n - 1)) ||
        (sameColor.contains(n + 1) && sameColor.contains(n + 2))) {
      return true;
    }
    final colorsAtNumber = beforeHand
        .where((t) => _integer(t['n']) == n && t['joker'] != true)
        .map((t) => '${t['c']}')
        .toSet();
    return colorsAtNumber.length >= 2 && !colorsAtNumber.contains(c);
  }

  Widget _drawRevealOverlay() {
    final json = _drawRevealTile;
    if (json == null || !_drawRevealHot) return const SizedBox.shrink();
    return IgnorePointer(
      child: Align(
        alignment: const Alignment(0, .30),
        child: TweenAnimationBuilder<double>(
          key: ValueKey(_drawRevealSeq),
          duration: (_reducedMotion || widget.preferences.dataSaverEnabled) ? Duration.zero : const Duration(milliseconds: 430),
          tween: Tween(begin: 0, end: 1),
          curve: Curves.easeOutBack,
          builder: (context, value, child) => Transform.translate(
            offset: Offset(0, 24 * (1 - value)),
            child: Transform.scale(scale: .82 + (.18 * value), child: Opacity(opacity: value.clamp(0, 1), child: child)),
          ),
          child: Container(
            width: 66,
            height: 92,
            padding: const EdgeInsets.all(5),
            decoration: BoxDecoration(
              color: const Color(0xD91D133A),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: OkeyXColors.gold, width: 1.4),
              boxShadow: const [BoxShadow(color: Color(0x88F4C542), blurRadius: 22, spreadRadius: 1)],
            ),
            child: TileWidget(tile: _tile({...json, 'useful': false}), skinId: _viewerTileSkin),
          ),
        ),
      ),
    );
  }

  int _colorRank(Map<String, dynamic> t) => switch ('${t['c']}') {
        'red' => 0,
        'yellow' => 1,
        'black' => 2,
        'blue' => 3,
        _ => 4,
      };

  void _sortRackLocal(bool series) {
    if (_serverHand.isEmpty) return;
    debugPrint('OKEYX_RACK_SORT: mode=${series ? 'series' : 'pairs'} hand=${_serverHand.length}');
    final result =
        series ? _seriesArrangementForRack(_serverHand) : _pairArrangement(_serverHand);
    _rackChangeAnimated(() {
      _applyRackArrangement(result);
      _selectedTileId = null;
    });
    unawaited(GameAudio.sfx('rack_slide', enabled: _soundEnabled, volume: .80));
    if (_vibrationEnabled) {
      unawaited(Buzz.light());
    }
  }

  (List<String>, Set<String>, int) _pairArrangement(List<Map<String, dynamic>> hand) {
    final buckets = <String, List<Map<String, dynamic>>>{};
    final jokers = <Map<String, dynamic>>[];
    for (final t in hand) {
      if (t['joker'] == true) {
        jokers.add(t);
      } else {
        final key = '${t['c']}-${t['n']}';
        buckets.putIfAbsent(key, () => []).add(t);
      }
    }
    final pairs = <List<Map<String, dynamic>>>[];
    final rest = <Map<String, dynamic>>[];
    for (final arr in buckets.values) {
      var i = 0;
      while (i + 1 < arr.length) {
        pairs.add([arr[i], arr[i + 1]]);
        i += 2;
      }
      if (i < arr.length) rest.add(arr[i]);
    }
    while (jokers.isNotEmpty && rest.isNotEmpty) {
      pairs.add([rest.removeAt(0), jokers.removeAt(0)]);
    }
    while (jokers.length >= 2) {
      pairs.add([jokers.removeAt(0), jokers.removeAt(0)]);
    }
    rest.addAll(jokers);
    pairs.sort((a, b) {
      final n = _integer(a.first['n']).compareTo(_integer(b.first['n']));
      return n != 0 ? n : _colorRank(a.first).compareTo(_colorRank(b.first));
    });
    rest.sort((a, b) {
      final c = _colorRank(a).compareTo(_colorRank(b));
      return c != 0 ? c : _integer(a['n']).compareTo(_integer(b['n']));
    });
    final order = <String>[];
    final starts = <String>{};
    for (var i = 0; i < pairs.length; i++) {
      final g = pairs[i];
      if (i > 0) starts.add('${g.first['id']}');
      order.addAll(g.map((e) => '${e['id']}'));
    }
    if (rest.isNotEmpty) {
      if (order.isNotEmpty) starts.add('${rest.first['id']}');
      order.addAll(rest.map((e) => '${e['id']}'));
    }
    final rowBreak = _packedFirstRowCount(
      pairs.map((g) => g.length).toList(),
      rest.length,
    );
    return (order, starts, rowBreak);
  }

  (List<String>, Set<String>, int) _seriesArrangementForRack(
    List<Map<String, dynamic>> hand,
  ) {
    final rawGroups = _list(_state['assisted_series_groups']);
    if (rawGroups.isEmpty) return _seriesArrangement(hand);

    final byId = <String, Map<String, dynamic>>{
      for (final tile in hand) '${tile['id']}': tile,
    };
    final groups = <List<Map<String, dynamic>>>[];
    for (final raw in rawGroups) {
      final group = <Map<String, dynamic>>[];
      for (final value in _list(raw)) {
        final tile = byId['$value'];
        if (tile != null) group.add(tile);
      }
      if (group.length >= 3) groups.add(group);
    }
    if (groups.isEmpty) return _seriesArrangement(hand);
    // Sunucu önerisi açılış için bir taşı elde tutar; yerel çözücü eli tamamen
    // değerlendirir. Daha yüksek puanlı dizilimi göster.
    final local = _seriesArrangement(hand);
    if (_arrangementScore(_lastLocalSeriesGroups) > _arrangementScore(groups)) return local;

    final used = groups.expand((g) => g).map((t) => '${t['id']}').toSet();
    final rest = hand.where((t) => !used.contains('${t['id']}')).toList()
      ..sort((a, b) {
        final c = _colorRank(a).compareTo(_colorRank(b));
        return c != 0 ? c : _integer(a['n']).compareTo(_integer(b['n']));
      });
    final order = <String>[];
    final starts = <String>{};
    for (var i = 0; i < groups.length; i++) {
      final group = groups[i];
      if (i > 0) starts.add('${group.first['id']}');
      order.addAll(group.map((e) => '${e['id']}'));
    }
    if (rest.isNotEmpty) {
      if (order.isNotEmpty) starts.add('${rest.first['id']}');
      order.addAll(rest.map((e) => '${e['id']}'));
    }
    final rowBreak = _packedFirstRowCount(
      groups.map((g) => g.length).toList(),
      rest.length,
    );
    return (order, starts, rowBreak);
  }

  /// SERİ DİZ çözücüsü: eldeki taşlardan toplam puanı en yüksek geçerli per
  /// kombinasyonunu bulur. Tüm alt seriler (ör. 3-4-5-6-7 içinden 3-4-5 + 6-7-8),
  /// 3'lü/4'lü renk perleri ve okeyle tamamlanan boşluklar denenir. Okey,
  /// yerine geçtiği taşın puanını alır. Eşitlikte daha çok taş kullanan,
  /// sonra daha az okey harcayan plan seçilir. 12-13-1 geçersizdir.
  (List<String>, Set<String>, int) _seriesArrangement(List<Map<String, dynamic>> hand) {
    final jokers = hand.where((t) => t['joker'] == true).toList();
    final natural = hand.where((t) => t['joker'] != true).toList();
    // aday: (taşlar, puan, kullanılan okey sayısı)
    final candidates = <(List<Map<String, dynamic>>, int, int)>[];
    final seen = <String>{};
    void add(List<Map<String, dynamic>> tiles, int score, int jk) {
      final key = (tiles.map((t) => '${t['id']}').toList()..sort()).join(',') + '|$jk';
      if (seen.add(key)) candidates.add((tiles, score, jk));
    }
    final jCount = jokers.length.clamp(0, 2).toInt();
    // Seriler: her renk için 1..13 arası her pencere; eksikleri okey doldurur.
    for (final color in ['red', 'yellow', 'black', 'blue']) {
      final byN = <int, List<Map<String, dynamic>>>{};
      for (final t in natural.where((x) => '${x['c']}' == color)) {
        byN.putIfAbsent(_integer(t['n']), () => []).add(t);
      }
      for (var start = 1; start <= 11; start++) {
        for (var end = start + 2; end <= 13; end++) {
          final tiles = <Map<String, dynamic>>[];
          var missing = 0;
          var score = 0;
          for (var n = start; n <= end; n++) {
            score += n;
            final arr = byN[n];
            if (arr == null || arr.isEmpty) {
              missing++;
              tiles.add(const {'__joker_slot': true});
            } else {
              tiles.add(arr.first);
            }
          }
          if (missing > jCount || missing >= tiles.length - 1) continue;
          add(tiles, score, missing);
          // Aynı taştan ikincisi varsa ikinci kopyayla da aday üret (iki ayrı seri için).
          final dup = <Map<String, dynamic>>[];
          var ok = false;
          for (var n = start; n <= end; n++) {
            final arr = byN[n];
            if (arr == null || arr.isEmpty) {
              dup.add(const {'__joker_slot': true});
            } else if (arr.length > 1) {
              dup.add(arr[1]);
              ok = true;
            } else {
              dup.add(arr.first);
            }
          }
          if (ok) add(dup, score, missing);
        }
      }
    }
    // Renk perleri: aynı sayı, farklı renkler (3 ya da 4), eksik renk okeyle.
    for (var n = 1; n <= 13; n++) {
      final byColor = <String, List<Map<String, dynamic>>>{};
      for (final t in natural.where((x) => _integer(x['n']) == n)) {
        byColor.putIfAbsent('${t['c']}', () => []).add(t);
      }
      final colors = byColor.keys.toList();
      for (var mask = 1; mask < (1 << colors.length); mask++) {
        final pick = <Map<String, dynamic>>[];
        final pick2 = <Map<String, dynamic>>[];
        var hasDup = false;
        for (var i = 0; i < colors.length; i++) {
          if (mask & (1 << i) == 0) continue;
          final arr = byColor[colors[i]]!;
          pick.add(arr.first);
          if (arr.length > 1) {
            pick2.add(arr[1]);
            hasDup = true;
          } else {
            pick2.add(arr.first);
          }
        }
        for (var size = 3; size <= 4; size++) {
          final need = size - pick.length;
          if (need < 0 || need > jCount || pick.length < 2) continue;
          final slots = List<Map<String, dynamic>>.filled(need, const {'__joker_slot': true});
          add([...pick, ...slots], n * size, need);
          if (hasDup) add([...pick2, ...slots], n * size, need);
        }
      }
    }

    var best = <(List<Map<String, dynamic>>, int, int)>[];
    var bestKey = (-1, -1, 0);
    var budget = 250000;
    void dfs(int index, Set<String> used, int jokersUsed, List<(List<Map<String, dynamic>>, int, int)> groups, int score, int tiles) {
      if (--budget < 0) return;
      final key = (score, tiles, -jokersUsed);
      if (key.$1 > bestKey.$1 || (key.$1 == bestKey.$1 && (key.$2 > bestKey.$2 || (key.$2 == bestKey.$2 && key.$3 > bestKey.$3)))) {
        bestKey = key;
        best = List.of(groups);
      }
      for (var j = index; j < candidates.length; j++) {
        final c = candidates[j];
        if (jokersUsed + c.$3 > jokers.length) continue;
        var clash = false;
        for (final t in c.$1) {
          if (t['__joker_slot'] == true) continue;
          if (used.contains('${t['id']}')) {
            clash = true;
            break;
          }
        }
        if (clash) continue;
        final next = {...used, for (final t in c.$1) if (t['__joker_slot'] != true) '${t['id']}'};
        dfs(j + 1, next, jokersUsed + c.$3, [...groups, c], score + c.$2, tiles + c.$1.length);
      }
    }
    dfs(0, <String>{}, 0, const [], 0, 0);

    // Okey yuvalarına gerçek okeyleri yerleştir.
    final jokerQueue = List.of(jokers);
    final groupsOut = <List<Map<String, dynamic>>>[];
    for (final g in best) {
      groupsOut.add([for (final t in g.$1) t['__joker_slot'] == true ? jokerQueue.removeAt(0) : t]);
    }
    // Uzun per başa.
    groupsOut.sort((a, b) => b.length.compareTo(a.length));
    _lastLocalSeriesGroups = groupsOut;
    final used = groupsOut.expand((g) => g).map((t) => '${t['id']}').toSet();
    final rest = hand.where((t) => !used.contains('${t['id']}')).toList()
      ..sort((a, b) {
        final c = _colorRank(a).compareTo(_colorRank(b));
        return c != 0 ? c : _integer(a['n']).compareTo(_integer(b['n']));
      });
    final order = <String>[];
    final starts = <String>{};
    for (var i = 0; i < groupsOut.length; i++) {
      final g = groupsOut[i];
      if (i > 0) starts.add('${g.first['id']}');
      order.addAll(g.map((e) => '${e['id']}'));
    }
    if (rest.isNotEmpty) {
      if (order.isNotEmpty) starts.add('${rest.first['id']}');
      order.addAll(rest.map((e) => '${e['id']}'));
    }
    final rowBreak = _packedFirstRowCount(groupsOut.map((g) => g.length).toList(), rest.length);
    return (order, starts, rowBreak);
  }

  /// Bir dizilimin per puanı (sunucu önerisiyle karşılaştırmak için).
  int _arrangementScore(List<List<Map<String, dynamic>>> groups) {
    var total = 0;
    for (final g in groups) {
      final naturals = g.where((t) => t['joker'] != true).toList();
      if (naturals.isEmpty) continue;
      final sameNumber = naturals.every((t) => _integer(t['n']) == _integer(naturals.first['n']));
      if (sameNumber && naturals.map((t) => '${t['c']}').toSet().length == naturals.length) {
        total += _integer(naturals.first['n']) * g.length;
      } else {
        final ns = naturals.map((t) => _integer(t['n'])).toList()..sort();
        final start = (ns.first - g.indexWhere((t) => t['joker'] != true)).clamp(1, 13);
        for (var i = 0; i < g.length; i++) {
          total += start + i;
        }
      }
    }
    return total;
  }

  int _packedFirstRowCount(List<int> groupLengths, int singles) {
    var used = 0;
    var wrappedToSecondRow = false;
    for (final len in groupLengths) {
      if (used > 0 && used + len > _rackCols) {
        wrappedToSecondRow = true;
        break;
      }
      if (len > _rackCols) return _rackCols;
      used += len;
      if (used == _rackCols) return _rackCols;
    }
    if (wrappedToSecondRow) return used.clamp(1, _rackCols).toInt();
    final fill = (_rackCols - used).clamp(0, singles).toInt();
    return (used + fill).clamp(1, _rackCols).toInt();
  }

  /// "AÇILIŞ  87/101" gibi etiketli, ilerleme çubuklu sayaç.
  Widget _playerAvatar(Map<String, dynamic> player, {required double radius}) {
    final name = '${player['name'] ?? 'Oyuncu'}';
    final loadout = _map(player['loadout']);
    return _cosmeticAvatar(
      size: radius * 2,
      displayName: name,
      avatarUrl: '${player['avatar_url'] ?? ''}'.trim(),
      cosmeticId: '${loadout['avatar'] ?? ''}'.trim(),
    );
  }

  Widget _cosmeticAvatar({
    required double size,
    required String displayName,
    String avatarUrl = '',
    String cosmeticId = '',
  }) {
    Widget fallback() => Text(
          displayName.isEmpty ? 'O' : displayName.substring(0, 1).toUpperCase(),
          style: TextStyle(fontWeight: FontWeight.w900, fontSize: size * .38),
        );

    Widget child;
    switch (cosmeticId) {
      case 'avatar_fox':
        child = Icon(Icons.pets_rounded, size: size * .55, color: const Color(0xFFFFD17A));
        break;
      case 'avatar_samurai':
        child = Icon(Icons.shield_rounded, size: size * .56, color: const Color(0xFFE5E9F4));
        break;
      case 'avatar_cat':
        child = Icon(Icons.pets_rounded, size: size * .55, color: const Color(0xFFFFF1C7));
        break;
      case 'avatar_phoenix':
        child = Icon(Icons.local_fire_department_rounded, size: size * .59, color: const Color(0xFFFFB36B));
        break;
      default:
        final packAvatar = cosmeticId.startsWith('avatar_') ? storeArt(cosmeticId) : null;
        child = isLiveCharacter(cosmeticId)
            ? LiveCharacter(id: cosmeticId, size: size, reduced: _reducedFx)
            : packAvatar != null
            // Aralık 2026 paketi avatarları (kendi altın çerçeveleri görselin içinde).
            ? Image.asset(packAvatar, width: size, height: size, fit: BoxFit.cover)
            : avatarUrl.isEmpty
            ? fallback()
            : Image.network(
                avatarUrl,
                width: size,
                height: size,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => Center(child: fallback()),
              );
    }
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: cosmeticId == 'avatar_fox'
            ? const Color(0xFF7A3E17)
            : cosmeticId == 'avatar_samurai'
                ? const Color(0xFF3D3553)
                : cosmeticId == 'avatar_cat'
                    ? const Color(0xFF6E5368)
                    : cosmeticId == 'avatar_phoenix'
                        ? const Color(0xFF6E2F20)
                        : const Color(0xFF3B6D55),
        shape: BoxShape.circle,
      ),
      child: child,
    );
  }

  Widget _avatar(double size) {
    final loadout = _map(_viewer['loadout']);
    return _cosmeticAvatar(
      size: size,
      displayName: widget.profile.displayName,
      avatarUrl: widget.profile.avatarUrl ?? '',
      cosmeticId: '${loadout['avatar'] ?? ''}'.trim(),
    );
  }

  Future<void> _showFidgetPanel() async {
    var taps=0;
    var selected='tespih';
    await showDialog<void>(
      context:context,
      builder:(dialogContext)=>StatefulBuilder(builder:(context,setLocal)=>Dialog(
        backgroundColor:const Color(0xF51A1133),
        shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(24),side:BorderSide(color:OkeyXColors.gold.withValues(alpha:.45))),
        child:SizedBox(width:430,height:245,child:Padding(padding:const EdgeInsets.all(14),child:Column(children:[
          Row(children:[const Icon(Icons.toys_rounded,color:OkeyXColors.gold),const SizedBox(width:8),const Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text('MASA ALTI OYUNCAKLARI',style:TextStyle(fontSize:13,fontWeight:FontWeight.w900)),Text('Sadece sende görünür; gerçek ıstaka ve oyun akışı değişmez.',style:TextStyle(fontSize:9,color:Colors.white54))])),IconButton(onPressed:()=>Navigator.pop(dialogContext),icon:const Icon(Icons.close_rounded))]),
          const SizedBox(height:8),
          Expanded(child:Row(children:[
            Expanded(child:_fidgetChoice(Icons.blur_circular_rounded,'TESPİH ÇEK','tespih',selected,taps,(){selected='tespih';taps++;setLocal((){});unawaited(GameAudio.sfx('fidget_bead',enabled:_soundEnabled,volume:.68));if(_vibrationEnabled)unawaited(Buzz.light());})),
            const SizedBox(width:10),
            Expanded(child:_fidgetChoice(Icons.monetization_on_rounded,'ÇİP ÇEVİR','chip',selected,taps,(){selected='chip';taps++;setLocal((){});unawaited(GameAudio.sfx('coin_flip',enabled:_soundEnabled,volume:.72));if(_vibrationEnabled)unawaited(Buzz.light());})),
          ])),
        ]))),
      )),
    );
  }

  Widget _fidgetChoice(IconData icon,String title,String id,String selected,int taps,VoidCallback onTap)=>Material(color:Colors.transparent,child:InkWell(onTap:onTap,borderRadius:BorderRadius.circular(20),child:AnimatedContainer(duration:const Duration(milliseconds:140),decoration:BoxDecoration(gradient:LinearGradient(colors:id==selected?[OkeyXColors.gold.withValues(alpha:.18),const Color(0xFF241747)]:[Colors.white.withValues(alpha:.035),const Color(0xFF150E28)]),borderRadius:BorderRadius.circular(20),border:Border.all(color:id==selected?OkeyXColors.gold:Colors.white12)),child:Column(mainAxisAlignment:MainAxisAlignment.center,children:[TweenAnimationBuilder<double>(key:ValueKey('$id-$taps'),tween:Tween(begin:0,end:1),duration:const Duration(milliseconds:320),curve:Curves.elasticOut,builder:(context,v,child)=>Transform.rotate(angle:id=='chip'?v*math.pi*2:math.sin(v*math.pi*3)*.28,child:Transform.scale(scale:.72+.28*v,child:child)),child:Icon(icon,size:46,color:id==selected?OkeyXColors.gold:Colors.white54)),const SizedBox(height:8),Text(title,style:const TextStyle(fontSize:9,fontWeight:FontWeight.w900)),Text('DOKUN • $taps',style:const TextStyle(fontSize:9,color:Colors.white38))]))));

  List<String> _chatEmojiSet() {
    final pack='${_map(_viewer['loadout'])['emoji_pack'] ?? ''}';
    return switch(pack){
      'emoji_party' => const ['🥳','🎉','🔥','👏','🕺','💃','✨','🏆','😂','😎'],
      'emoji_cafe' => const ['☕','🫖','🧿','🍀','👏','🤝','😄','🪑','😂','❤️'],
      'emoji_troll' => const ['😈','🤡','😏','🙃','👀','🫠','😂','🧂','🐔','🩴'],
      'emoji_neon' => const ['💜','💙','🩵','⚡','🌌','✨','🔥','😎','🎵','⭐'],
      'emoji_okx' || 'emoji_kemal' || 'emoji_ikram' || 'emoji_leylacan' => [...kStickerPacks[pack]!,'😂','🔥','👏'],
      _ => const ['😂','😎','🔥','👏','🤝','😱','🍀','⭐'],
    };
  }

  ChatLine _tableChatLine(Map<String, dynamic> e) {
    final seat = _integer(e['seat'], fallback: -1);
    final p = seat >= 0 ? _playerAtSeat(seat) : const <String, dynamic>{};
    return ChatLine(
      id: '${e['id'] ?? ''}',
      playerId: '${e['player_id'] ?? ''}',
      name: e['spectator'] == true ? 'İzleyici • ${e['name'] ?? ''}' : '${e['name'] ?? 'Oyuncu'}',
      text: '${e['value'] ?? ''}',
      at: _integer(e['created_at']),
      avatarUrl: p.isEmpty ? (e['avatar_url'] == null ? null : '${e['avatar_url']}') : _avatarUrlOf(p),
      mine: seat == _viewerSeat,
    );
  }

  List<ChatLine> _tableChatLines() => _list(_state['chat']).map(_map).where((e) => '${e['kind']}' != 'gift' && !_isMutedEvent(e)).map(_tableChatLine).toList();

  // ───────────── Sessize alma (yalnız bu cihazda; oyun sürer) ─────────────
  final Set<String> _mutedIds = <String>{};

  bool _isMutedEvent(Map<String, dynamic> e) {
    if (_mutedIds.isEmpty) return false;
    var pid = '${e['player_id'] ?? e['from_id'] ?? ''}';
    if (pid.isEmpty) {
      final seat = _integer(e['seat'] ?? e['from_seat'], fallback: -1);
      if (seat >= 0) pid = '${_playerAtSeat(seat)['player_id'] ?? ''}';
    }
    return pid.isNotEmpty && _mutedIds.contains(pid);
  }

  Future<void> _toggleTableMute(String pid, String name) async {
    final on = !_mutedIds.contains(pid);
    setState(() => on ? _mutedIds.add(pid) : _mutedIds.remove(pid));
    _chatTick.value++;
    _tableNotice(on ? '$name sessize alındı: sohbeti, sesi ve hediyeleri sana görünmez.' : '$name artık duyulabilir.');
    try { await _api.setMute(pid, on); } catch (_) {}
  }

  Future<void> _reportChatLine(ChatLine l) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => OkxAlert(
        title: const Text('Mesajı şikâyet et'),
        content: Text('"${l.text}"\n\n${l.name} hakkında sohbet şikâyeti oluşturulsun mu? Şikâyet yetkililerce incelenir; otomatik ceza verilmez.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('VAZGEÇ')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('ŞİKÂYET ET')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      final out = await LobbyApiClient(widget.profile).fileComplaint(l.playerId, 'chat', text: 'Masa sohbeti: ${l.text}', roomId: _api.roomId);
      _tableNotice(out['ok'] == true ? 'Şikâyetin alındı. Teşekkürler.' : 'Şikâyet gönderilemedi.');
    } catch (_) {
      _tableNotice('Şikâyet gönderilemedi.');
    }
  }

  Future<void> _showChatPanel() async {
    if (!mounted) return;
    if(_state['chat_enabled']==false){_tableNotice('Bu masada sohbet kapalı.');return;}
    final controller = TextEditingController();
    const quick = [
      'İyi oyun!',
      'Bol şans!',
      'Güzel el.',
      'Hadi bakalım 😄',
      'Tebrikler!',
      'Eline sağlık.',
      'Okey sende mi?',
      'Çift gidiyorum 😄',
      'Son taş!',
      'Devam devam 🔥',
    ];
    // 24 oyuncu kaydı; 'Son taş!' yalnız eski sürümlerden gelince çalınır.
    final voiceLines=GameAudio.voiceLines.keys.where((l)=>l!='Son taş!').toList();
    final emojis = _chatEmojiSet();
    var tab = 0; // 0 sohbet, 1 sesli, 2 ifade
    try {
      // Sohbet: sağ altta kompakt panel. Masa görünmeye devam eder; sekmeler sayesinde
      // sesli replikler aşağıda kaybolmaz, hazır sözler yazı kutusunun hemen üstündedir.
      await showGeneralDialog<void>(
        context: context,
        barrierDismissible: true,
        barrierLabel: 'Sohbet',
        barrierColor: const Color(0x1A000000),
        transitionDuration: const Duration(milliseconds: 240),
        transitionBuilder: (c, a, _, child) => FadeTransition(
          opacity: a,
          child: SlideTransition(position: Tween(begin: const Offset(.18, .08), end: Offset.zero).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)), child: child),
        ),
        pageBuilder: (sheetContext, _, __) {
          final size = MediaQuery.sizeOf(sheetContext);
          final pad = MediaQuery.paddingOf(sheetContext);
          final w = math.min(380.0, size.width * .36).clamp(280.0, 420.0).toDouble();
          final h = math.min(size.height - pad.vertical - 16, 420.0);
          return Align(
            alignment: Alignment.bottomRight,
            child: Padding(
              padding: EdgeInsets.fromLTRB(0, 0, 10 + pad.right, 8 + pad.bottom),
              child: SizedBox(
                width: w,
                height: h,
                child: Material(
                  color: Colors.transparent,
                  child: StatefulBuilder(builder: (sheetContext, setSheetState) {
                    Future<void> send(String kind, String value) async {
                      await _sendChat(kind, value);
                      if (sheetContext.mounted) setSheetState(() {});
                    }
                    Widget tabBtn(int i, IconData icon, String label) => Expanded(
                          child: GestureDetector(
                            onTap: () => setSheetState(() => tab = i),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 160),
                              height: 30,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(99),
                                gradient: tab == i ? const LinearGradient(colors: [Color(0xFFFFE08A), Color(0xFFE9A93A)]) : null,
                              ),
                              child: Row(mainAxisSize: MainAxisSize.min, children: [
                                Icon(icon, size: 15, color: tab == i ? const Color(0xFF2A1A05) : Colors.white70),
                                const SizedBox(width: 4),
                                Text(label, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w900, color: tab == i ? const Color(0xFF2A1A05) : Colors.white70)),
                              ]),
                            ),
                          ),
                        );
                    final feed = ValueListenableBuilder<int>(
                      valueListenable: _chatTick,
                      builder: (_, __, ___) => ChatFeed(
                        compact: true,
                        bubbles: true,
                        window: 40,
                        live: _tableChatLines(),
                        emptyText: 'Masaya ilk sözü sen söyle 👋',
                        onAvatarTap: (l) {
                          final pl = _list(_state['players']).map(_map).firstWhere((x) => '${x['player_id'] ?? ''}' == l.playerId, orElse: () => const <String, dynamic>{});
                          if (pl.isNotEmpty) unawaited(_showPlayerCard(pl));
                        },
                        loadOlder: (before) async {
                          final out = await _api.chatHistory(before: before);
                          final rows = _list(out['messages']).map(_map).map(_tableChatLine).toList();
                          return (rows, out['has_more'] == true);
                        },
                        onLongPress: (l) {
                          if (!l.mine && l.playerId.isNotEmpty) unawaited(_reportChatLine(l));
                        },
                      ),
                    );
                    Future<void> submit() async {
                      final text = controller.text.trim();
                      if (text.isEmpty) return;
                      controller.clear();
                      await send('text', text);
                    }
                    final body = switch (tab) {
                      1 => GridView.count(
                          crossAxisCount: 2,
                          childAspectRatio: 3.6,
                          mainAxisSpacing: 6,
                          crossAxisSpacing: 6,
                          padding: const EdgeInsets.only(top: 4, bottom: 4),
                          children: [
                            for (final line in voiceLines)
                              _chatPill(line, icon: Icons.volume_up_rounded, gold: true, onTap: () async {
                                await send('voice', line);
                                if (sheetContext.mounted) setSheetState(() => tab = 0);
                              }),
                          ],
                        ),
                      2 => GridView.count(
                          crossAxisCount: 6,
                          mainAxisSpacing: 6,
                          crossAxisSpacing: 6,
                          padding: const EdgeInsets.only(top: 4),
                          children: [
                            for (final emoji in emojis)
                              GestureDetector(
                                onTap: () async {
                                  await send('emoji', emoji);
                                  if (sheetContext.mounted) setSheetState(() => tab = 0);
                                },
                                child: Container(
                                  alignment: Alignment.center,
                                  padding: const EdgeInsets.all(3),
                                  decoration: BoxDecoration(color: Colors.white.withValues(alpha: .06), borderRadius: BorderRadius.circular(12), border: okxSticker(emoji) != null ? Border.all(color: OkeyXColors.gold.withValues(alpha: .45)) : null),
                                  // Çıkartma kodları (":okx_…:") görsel olarak ve canlı çizilir.
                                  child: okxSticker(emoji) != null
                                      // Seçicide çıkartmalar durağan (onlarca animasyon aynı anda masayı yavaşlatıyordu).
                                      ? Image.asset(okxSticker(emoji)!, fit: BoxFit.contain, cacheWidth: 160, filterQuality: FilterQuality.medium)
                                      : Text(emoji, style: const TextStyle(fontSize: 22)),
                                ),
                              ),
                          ],
                        ),
                      _ => feed,
                    };
                    return OkxPanel(
                      padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                      child: Column(children: [
                        Row(children: [
                          const OkxIconView(OkxIcon.emoji, size: 22),
                          const SizedBox(width: 6),
                          const Text('Masa Sohbeti', style: TextStyle(fontFamily: OkeyXFonts.number, fontSize: 15, color: OkeyXColors.gold)),
                          const Spacer(),
                          OkxCloseButton(size: 30, onTap: () => Navigator.pop(sheetContext)),
                        ]),
                        const SizedBox(height: 6),
                        Container(
                          padding: const EdgeInsets.all(3),
                          decoration: BoxDecoration(color: Colors.black.withValues(alpha: .28), borderRadius: BorderRadius.circular(99)),
                          child: Row(children: [
                            tabBtn(0, Icons.forum_rounded, 'Sohbet'),
                            tabBtn(1, Icons.record_voice_over_rounded, 'Sesli'),
                            tabBtn(2, Icons.emoji_emotions_rounded, 'İfade'),
                          ]),
                        ),
                        const SizedBox(height: 6),
                        Expanded(child: body),
                        if (tab == 0) ...[
                          SizedBox(
                            height: 30,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              itemCount: quick.length,
                              separatorBuilder: (_, __) => const SizedBox(width: 6),
                              itemBuilder: (_, i) => _chatPill(quick[i], onTap: () => send('quick', quick[i])),
                            ),
                          ),
                          const SizedBox(height: 6),
                        ],
                        Row(children: [
                          Expanded(
                            child: Container(
                              height: 40,
                              padding: const EdgeInsets.symmetric(horizontal: 12),
                              decoration: BoxDecoration(color: Colors.black.withValues(alpha: .32), borderRadius: BorderRadius.circular(99), border: Border.all(color: OkeyXColors.gold.withValues(alpha: .45))),
                              alignment: Alignment.centerLeft,
                              child: TextField(
                                controller: controller,
                                maxLength: 120,
                                textInputAction: TextInputAction.send,
                                style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                                decoration: const InputDecoration(counterText: '', hintText: 'Mesaj yaz…', isDense: true, border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none, filled: false),
                                onTap: () => setSheetState(() => tab = 0),
                                onSubmitted: (_) => submit(),
                              ),
                            ),
                          ),
                          const SizedBox(width: 7),
                          GestureDetector(
                            onTap: submit,
                            child: Container(
                              width: 40,
                              height: 40,
                              decoration: const BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(colors: [Color(0xFFFFE08A), Color(0xFFE9A93A)]), boxShadow: [BoxShadow(color: Color(0x66000000), blurRadius: 6, offset: Offset(0, 2))]),
                              child: const Icon(Icons.send_rounded, size: 19, color: Color(0xFF2A1A05)),
                            ),
                          ),
                        ]),
                      ]),
                    );
                  }),
                ),
              ),
            ),
          );
        },
      );
    } finally {
      controller.dispose();
    }
  }

  Widget _chatPill(String text, {IconData? icon, bool gold = false, required VoidCallback onTap}) => GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(99),
            color: gold ? const Color(0x33FFC845) : Colors.white.withValues(alpha: .08),
            border: Border.all(color: gold ? const Color(0x88FFC845) : Colors.white24),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (icon != null) ...[Icon(icon, size: 13, color: OkeyXColors.gold), const SizedBox(width: 4)],
            Flexible(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800))),
          ]),
        ),
      );

  Future<bool> _sendChat(String kind, String value, {int? toSeat}) async {
    try {
      final out = await _api.chat(kind, value, toSeat: toSeat);
      if (out['ok'] == false) {
        final code = '${out['code'] ?? 'gift_failed'}';
        _tableNotice(code == 'insufficient_coins' ? 'Bu hediye için yeterli altının yok.' : _friendlyCode(code).isEmpty ? 'Hediye gönderilemedi.' : _friendlyCode(code));
        return false;
      }
      final event = _map(out['event']);
      if (event.isNotEmpty && mounted) {
        final id = '${event['id'] ?? ''}';
        if (kind == 'gift') {
          final reactions = _list(_state['reactions']).map(_map).toList();
          if (id.isNotEmpty && !reactions.any((row) => '${row['id'] ?? ''}' == id)) {
            reactions.add(event);
            setState(() => _state = {..._state, 'reactions': reactions});
          }
          // Kendi hediyen de diğer oyuncularınkiyle aynı sıradan oynar:
          // sunucudan geri geldiğinde ikinci kez oynamaz, başkasınınkiyle çakışmaz.
          if (_markGift(id)) {
            _giftQueue.add(event);
            _lastQueuedGiftId = id;
            trimGiftQueue(_giftQueue, (g) => _giftByIdOrName('${g['gift_id'] ?? ''}', '${g['value'] ?? ''}')?.style == 'big');
            _pumpGiftQueue();
          }
          if (_vibrationEnabled) unawaited(Buzz.light());
          return true;
        } else {
          final chat = _list(_state['chat']).map(_map).where((e) => '${e['kind']}' != 'gift').toList();
          if (id.isNotEmpty && !chat.any((row) => '${row['id'] ?? ''}' == id)) {
            chat.add(event);
            setState(() => _state = {..._state, 'chat': chat});
          }
        }
        _handleChatEvent(event);
      }
      if (_vibrationEnabled) unawaited(Buzz.light());
      return true;
    } catch (error) {
      if ('$error'.contains('gift_cooldown')) {
        _tableNotice('Bu hediyeyi birkaç saniye sonra tekrar atabilirsin.');
      } else if (mounted) {
        setState(() => _error = _friendlyCode('$error'));
      }
      return false;
    }
  }

  Widget _waitingRoomOverlay() {
    final players = _list(_state['players']).map(_map).toList();
    final isHost = _viewerSeat == _integer(_state['owner_seat']);
    final quickMatch = _state['quick_match'] == true;
    final derivedOccupied = players.where((p) {
      final seat = _integer(p['seat'], fallback: -1);
      if (seat < 0 || seat > 3) return false;
      return p['empty'] != true || p['explicit_bot'] == true;
    }).length.clamp(0, 4);
    final occupiedCount = _integer(_state['occupied_count'], fallback: derivedOccupied).clamp(0, 4).toInt();
    final emptyCount = _integer(_state['empty_count'], fallback: 4 - occupiedCount).clamp(0, 4).toInt();
    final botCount = _integer(_state['bot_count'], fallback: players.where((p) => p['explicit_bot'] == true).length).clamp(0, 4).toInt();
    // Eski sunucu 'ready' alanını göndermez: o durumda herkes hazır sayılır.
    final readySupported = _list(_state['players']).map(_map).any((p) => p.containsKey('ready'));
    final notReadyCount = !readySupported ? 0 : _list(_state['players']).map(_map).where((p) => p['ready'] != true && p['bot'] != true && '${p['player_id'] ?? ''}'.isNotEmpty).length;
    final offlineNotReady = !readySupported ? 0 : _list(_state['players']).map(_map).where((p) => p['ready'] != true && p['bot'] != true && '${p['player_id'] ?? ''}'.isNotEmpty && p['connected'] != true).length;
    final myReady = !readySupported || _viewer['ready'] == true;
    final tableReady = occupiedCount == 4 && notReadyCount == 0;
    final humanCount = _integer(
      _state['human_count'],
      fallback: players.where((p) => p['bot'] != true).length,
    ).clamp(0, 4).toInt();
    final required = _integer(_state['required_balance'], fallback: _integer(_state['entry_fee']) * (_state['turbo'] == true ? 10 : 1));
    final current = _integer(_state['viewer_chips'], fallback: widget.profile.coins);
    final shortViewport = MediaQuery.sizeOf(context).height < 760;
    Map<String, dynamic> at(int seat) => players.firstWhere((x) => _integer(x['seat']) == seat, orElse: () => const <String, dynamic>{});
    // Masa kurulurken seçilen otomatik ayarlar (sunucudaki gerçek işlemler).
    if (isHost && !quickMatch && !_busy) {
      if (widget.autoBotLevel != null && !_autoFilled && emptyCount > 0) {
        _autoFilled = true;
        WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_autoFillBots(widget.autoBotLevel!)));
      } else if (widget.autoStart && !_autoStarted && tableReady && current >= required) {
        _autoStarted = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) unawaited(_startMatchFromWaiting(required, current));
        });
      }
    }
    if (quickMatch) {
      return _quickMatchWaitingOverlay(
        players: players,
        humanCount: humanCount,
        occupiedCount: occupiedCount,
        botCount: botCount,
        tableReady: tableReady,
      );
    }
    // Royal Night bekleme odası: Boğaz gecesi arka planı, altın kenarlı mor
    // panel, ahşap-altın masa, çerçeveli avatarlar ve büyük hazır düğmesi.
    return ColoredBox(
      color: OkeyXColors.ink,
      child: Stack(fit: StackFit.expand, children: [
        OkxArt(OkxAssets.lobbyBackground, fit: BoxFit.cover, quality: FilterQuality.low, placeholder: const DecoratedBox(decoration: okeyXBackdrop)),
        const DecoratedBox(decoration: BoxDecoration(gradient: RadialGradient(center: Alignment(0, -.1), radius: 1.2, colors: [Color(0x99130832), Color(0xE60B051D)]))),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 960, maxHeight: 480),
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: OkxPanel(
              radius: 28,
              padding: const EdgeInsets.all(12),
              child: Row(children: [
                Expanded(
                  flex: 7,
                  // Masa ve koltuklar sabit bir tuvalde çizilip ekrana ölçeklenir;
                  // koltuklar masa adının üstüne binmez, yazılar kesilmez.
                  child: FittedBox(
                    fit: BoxFit.contain,
                    child: SizedBox(
                      width: 640,
                      height: 360,
                      child: Stack(children: [
                        Positioned(
                          left: 130, top: 78, width: 380, height: 204,
                          child: Container(
                            padding: const EdgeInsets.all(3),
                            decoration: BoxDecoration(borderRadius: BorderRadius.circular(113), gradient: okxGoldRim, boxShadow: const [BoxShadow(color: Color(0xAA000000), blurRadius: 28, offset: Offset(0, 14)), BoxShadow(color: Color(0x33FFC845), blurRadius: 30)]),
                            child: Container(
                            padding: const EdgeInsets.all(10),
                            decoration: walnutDecoration(radius: BorderRadius.circular(110), rack: widget.preferences.rackStyle),
                            child: OkxFelt(theme: _feltTheme, borderRadius: BorderRadius.circular(100), child: Center(child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 28),
                              child: Column(mainAxisSize: MainAxisSize.min, children: [
                                FittedBox(fit: BoxFit.scaleDown, child: Text('${_state['room_name'] ?? 'OkeyX Masası'}', maxLines: 1, style: const TextStyle(fontFamily: OkeyXFonts.serif, fontSize: 21, fontWeight: FontWeight.w700, color: OkeyXColors.cream))),
                                const SizedBox(height: 6),
                                FittedBox(fit: BoxFit.scaleDown, child: Text(
                                  '${_isDuz ? 'KLASİK OKEY' : _state['variant'] == 'fold' ? '101 KATLAMALI' : '101 KATLAMASIZ'}  •  ${_state['turbo'] == true ? 'TURBO' : 'NORMAL'}  •  ${_state['assisted'] == false ? 'YARDIMSIZ' : 'YARDIMLI'}${_state['team_mode'] == 'paired' ? '  •  EŞLİ' : ''}',
                                  maxLines: 1,
                                  style: const TextStyle(fontSize: 10, color: Color(0xCCFFE3A0), fontWeight: FontWeight.w900, letterSpacing: .6),
                                )),
                              ]),
                            ))),
                          ),
                          ),
                        ),
                        Positioned(left: 265, top: 0, child: _waitingSeat(at((_viewerSeat + 2) % 4), rel: 2)),
                        Positioned(left: 265, bottom: 0, child: _waitingSeat(at(_viewerSeat), mine: true, rel: 0)),
                        Positioned(left: 0, top: 128, child: _waitingSeat(at((_viewerSeat + 3) % 4), rel: 3)),
                        Positioned(right: 0, top: 128, child: _waitingSeat(at((_viewerSeat + 1) % 4), rel: 1)),
                      ]),
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  flex: 4,
                  child: LayoutBuilder(
                    builder: (context, lobbyConstraints) => SingleChildScrollView(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(minHeight: lobbyConstraints.maxHeight),
                        child: IntrinsicHeight(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Center(child: OkxRibbon(quickMatch ? 'Hızlı Eşleşme' : 'Oda Bekleme', height: 36)),
                              const SizedBox(height: 6),
                              if (quickMatch)
                                ValueListenableBuilder<int>(
                                  valueListenable: _nowMsNotifier,
                                  builder: (context, now, _) {
                                    final deadline = _integer(_state['quick_fill_at_ms']);
                                    final seconds = deadline > 0 ? ((deadline - now) / 1000).ceil().clamp(0, 15) : 0;
                                    final status = tableReady
                                        ? '4/4 koltuk dolu • oyun başlatılabilir'
                                        : humanCount >= 4
                                            ? 'Masa hazırlanıyor'
                                            : seconds > 0
                                                ? 'Botlar $seconds sn içinde yerleşecek'
                                                : (_state['quick_fill_error'] != null ? 'Bakiye kontrolü gerekli' : 'Botlar yerleşiyor');
                                    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                      Text('$humanCount gerçek oyuncu', style: const TextStyle(fontSize: 20, height: 1.02, fontWeight: FontWeight.w900)),
                                      const SizedBox(height: 3),
                                      Text('$occupiedCount/4 koltuk dolu${botCount > 0 ? ' • $botCount bot' : ''}', style: const TextStyle(fontSize: 9.5, color: OkeyXColors.gold, fontWeight: FontWeight.w800)),
                                      const SizedBox(height: 3),
                                      Text(status, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, color: tableReady ? OkeyXColors.gold : seconds > 0 ? OkeyXColors.gold : OkeyXColors.mint)),
                                    ]);
                                  },
                                )
                              else
                                Text('$occupiedCount/4 KOLTUK DOLU', style: OkxText.display.copyWith(fontSize: 22)),
                                if (botCount > 0) Padding(padding: const EdgeInsets.only(top: 3), child: Text('${occupiedCount - botCount} oyuncu • $botCount bot', style: const TextStyle(fontSize: 10, color: OkeyXColors.gold, fontWeight: FontWeight.w800))),
                              if (!quickMatch) ...[
                                const SizedBox(height:5),
                                Text(
                                  isHost
                                      ? (tableReady ? 'Herkes hazır • başlatma sende.' : emptyCount > 0 ? '$emptyCount boş koltuk' : '$notReadyCount oyuncu hazır değil')
                                      : (myReady ? 'Hazırsın • masa sahibi başlatacak.' : 'Hazırsan HAZIRIM\'a bas.'),
                                  maxLines:1,
                                  overflow:TextOverflow.ellipsis,
                                  style:const TextStyle(fontSize:11,color:OkeyXColors.muted,fontWeight:FontWeight.w800),
                                ),
                                if(current < required) ...[const SizedBox(height:5),_waitingMetric('BAKİYE EKSİK','${_compactMoney(required-current)} altın',Icons.account_balance_wallet_rounded,warning:true)],
                                const SizedBox(height:8),
                                Row(children:[
                                  Expanded(child:OkxButton.ghost(label:'SOHBET',icon:Icons.chat_bubble_rounded,height:38,fontSize:11.5,padding:const EdgeInsets.symmetric(horizontal:8),onTap:_showChatPanel)),
                                  const SizedBox(width:6),
                                  Expanded(child:OkxButton.ghost(label:'AYAR',icon:Icons.tune_rounded,height:38,fontSize:11.5,padding:const EdgeInsets.symmetric(horizontal:8),onTap:isHost?_showRoomSettingsDialog:null)),
                                ]),
                                // Davet herkese açık: masadaki her oyuncu kendi arkadaşını çağırabilir.
                                const SizedBox(height:6),
                                Row(children:[
                                  Expanded(child:OkxButton.purple(label:'DAVET',icon:Icons.person_add_alt_1_rounded,height:38,fontSize:11.5,padding:const EdgeInsets.symmetric(horizontal:8),onTap:emptyCount==0?null:(widget.profile.isGuest?_showAccountLinkRequired:_showInviteFriendDialog))),
                                  if(isHost) ...[
                                    const SizedBox(width:6),
                                    Expanded(child:OkxButton.purple(label:'BOT EKLE',icon:Icons.smart_toy_rounded,height:38,fontSize:11.5,padding:const EdgeInsets.symmetric(horizontal:8),onTap:_busy||emptyCount==0?null:_showBotFillMenu)),
                                  ],
                                ]),
                                const SizedBox(height:6),
                                _autoToggleChip(
                                  label: isHost ? 'OTOMATİK BAŞLAT' : 'OTOMATİK HAZIR',
                                  hint: isHost ? 'Herkes hazır olunca oyun kendiliğinden başlar' : 'Bekleme odasına girince hazır olursun',
                                  value: isHost ? _state['auto_rematch'] == true : _autoReady,
                                  onChanged: _busy ? null : (v) => unawaited(isHost ? _setAutoStart(v) : _setAutoReady(v)),
                                ),
                                const SizedBox(height:8),
                                Row(children:[
                                  Expanded(flex:4,child:OkxButton.red(label:'AYRIL',icon:Icons.logout_rounded,height:52,fontSize:12,padding:const EdgeInsets.symmetric(horizontal:8),onTap:_busy?null:_leaveWaitingRoom)),
                                  const SizedBox(width:6),
                                  Expanded(flex:7,child:_ReadyCta(
                                    height: shortViewport ? 52 : 56,
                                    glowing: tableReady || myReady,
                                    style: current<required ? OkxButtonStyle.brass : isHost ? (tableReady ? OkxButtonStyle.brass : OkxButtonStyle.purple) : (myReady ? OkxButtonStyle.green : OkxButtonStyle.brass),
                                    icon: current<required?Icons.shopping_bag_rounded:(isHost?(tableReady?Icons.play_arrow_rounded:Icons.hourglass_bottom_rounded):(myReady?Icons.check_circle_rounded:Icons.front_hand_rounded)),
                                    label: current<required?'ALTIN AL':isHost?(tableReady?'OYUNU BAŞLAT':emptyCount>0?'$emptyCount KOLTUK BOŞ':offlineNotReady==notReadyCount?'$notReadyCount BAĞLANTISIZ • BAŞLAT':'$notReadyCount HAZIR BEKLENİYOR'):(!readySupported?'MASA SAHİBİ BAŞLATACAK':myReady?'HAZIRIM ✓':'HAZIRIM'),
                                    onTap:_busy?null:(current<required?_leaveForStore:(isHost?(tableReady?()=>_startMatchFromWaiting(required,current):(emptyCount==0&&notReadyCount>0&&offlineNotReady==notReadyCount?()=>unawaited(_forceStart(notReadyCount)):null)):(readySupported?()=>unawaited(_toggleReady(!myReady)):null))),
                                  )),
                                ]),
                                if(!isHost && readySupported && myReady)
                                  Padding(padding: const EdgeInsets.only(top: 4), child: Text('İptal etmek için tekrar dokun.', textAlign: TextAlign.center, style: OkxText.subtitle.copyWith(fontSize: 10.5))),
                              ] else ...[
                                const SizedBox(height:9),
                                Row(children:[
                                  Expanded(child:_waitingCompactMetric('GİRİŞ','${_compactMoney(_integer(_state['entry_fee']))}',Icons.monetization_on_rounded,OkeyXColors.gold)),const SizedBox(width:5),
                                  Expanded(child:_waitingCompactMetric('KOLTUK','$occupiedCount/4',Icons.event_seat_rounded,OkeyXColors.gold)),const SizedBox(width:5),
                                  Expanded(child:_waitingCompactMetric('BOT','$botCount',Icons.smart_toy_rounded,OkeyXColors.gold)),
                                ]),
                                const SizedBox(height:8),
                                Row(children: [
                                  Expanded(child: OkxButton.ghost(label:'SOHBET',icon:Icons.chat_bubble_rounded,height:38,fontSize:11.5,padding:const EdgeInsets.symmetric(horizontal:8),onTap:_showChatPanel)),
                                  if (isHost) ...[
                                    const SizedBox(width:6),
                                    Expanded(child: OkxButton.purple(label:'BOT EKLE',icon:Icons.smart_toy_rounded,height:38,fontSize:11.5,padding:const EdgeInsets.symmetric(horizontal:8),onTap:_busy || emptyCount == 0 ? null : _showBotFillMenu)),
                                  ],
                                ]),
                                const SizedBox(height:8),
                                Row(children: [
                                  Expanded(flex:4, child: OkxButton.red(label:'ÇIK',icon:Icons.logout_rounded,height:52,fontSize:12,padding:const EdgeInsets.symmetric(horizontal:8),onTap:_busy?null:_leaveWaitingRoom)),
                                  const SizedBox(width:6),
                                  Expanded(flex:7, child: ValueListenableBuilder<int>(
                                    valueListenable: _nowMsNotifier,
                                    builder: (context, now, _) {
                                      final deadline = _integer(_state['quick_fill_at_ms']);
                                      final seconds = deadline > 0 ? ((deadline - now) / 1000).ceil().clamp(0, 15) : 0;
                                      final insufficient = current < required;
                                      final canHostStart = isHost && tableReady;
                                      final label = insufficient
                                          ? 'ALTIN AL'
                                          : canHostStart
                                              ? 'OYUNU BAŞLAT'
                                              : humanCount >= 4
                                                  ? 'MASA HAZIRLANIYOR'
                                                  : seconds > 0
                                                      ? 'BOTLAR $seconds SN İÇİNDE YERLEŞECEK'
                                                      : 'BOTLAR YERLEŞİYOR';
                                      return _ReadyCta(
                                        height: 52,
                                        glowing: canHostStart,
                                        style: insufficient || canHostStart ? OkxButtonStyle.brass : OkxButtonStyle.purple,
                                        icon: insufficient ? Icons.shopping_bag_rounded : canHostStart ? Icons.play_arrow_rounded : Icons.smart_toy_rounded,
                                        label: label,
                                        onTap: insufficient
                                            ? _leaveForStore
                                            : canHostStart && !_busy
                                                ? () => _startMatchFromWaiting(required, current)
                                                : null,
                                      );
                                    },
                                  )),
                                ]),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ]),
            ),
            ),
          ),
        ),
      ]),
    );
  }

  Widget _waitingModePill(String text, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(color: color.withValues(alpha: .08), borderRadius: BorderRadius.circular(8), border: Border.all(color: color.withValues(alpha: .26))),
        child: Text(text, style: TextStyle(fontSize: 9, color: color, fontWeight: FontWeight.w900)),
      );

  Widget _waitingCompactMetric(String label, String value, IconData icon, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 6),
        decoration: BoxDecoration(color: Colors.white.withValues(alpha: .025), borderRadius: BorderRadius.circular(11), border: Border.all(color: Colors.white10)),
        child: Row(children: [Icon(icon, size: 13, color: color), const SizedBox(width: 4), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(label, style: const TextStyle(fontSize: 9.5, color: OkeyXColors.muted, fontWeight: FontWeight.w900)), Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900))]))]),
      );

  Widget _quickMatchWaitingOverlay({
    required List<Map<String, dynamic>> players,
    required int humanCount,
    required int occupiedCount,
    required int botCount,
    required bool tableReady,
  }) {
    Map<String, dynamic> seatPlayer(int relative) {
      final seat = (_viewerSeat + relative) % 4;
      return players.firstWhere((p) => _integer(p['seat'], fallback: -1) == seat,
        orElse: () => <String, dynamic>{'seat': seat, 'empty': true});
    }
    return QuickMatchWaitingView(
      cup: _cup,
      entryFee: _integer(_state['entry_fee']),
      variantLabel: _isDuz ? 'KLASİK OKEY' : (_state['variant'] == 'fold' ? 'KATLAMALI' : 'KATLAMASIZ'),
      turbo: _state['turbo'] == true,
      assisted: _state['assisted'] != false,
      occupiedCount: occupiedCount,
      botCount: botCount,
      tableReady: tableReady,
      fillAtMs: _integer(_state['quick_fill_at_ms']),
      nowMs: _nowMsNotifier,
      top: _waitingSeat(seatPlayer(2), rel: 2),
      left: _waitingSeat(seatPlayer(3), rel: 3),
      right: _waitingSeat(seatPlayer(1), rel: 1),
      bottom: _waitingSeat(seatPlayer(0), mine: true, rel: 0),
      onCancel: _busy ? null : _leaveWaitingRoom,
    );
  }

  Widget _waitingSeat(Map<String, dynamic> player, {bool mine = false, int rel = 0}) {
    final bot = player['bot'] == true;
    final empty = player['empty'] == true;
    final quickMatch = _state['quick_match'] == true;
    final rawName = '${player['name'] ?? 'Boş Koltuk'}';
    final name = empty ? (quickMatch ? 'Bekleniyor' : 'Boş koltuk') : rawName;
    final explicitBot = player['explicit_bot'] == true;
    final seat = _integer(player['seat'], fallback: -1);
    final isHost = _viewerSeat == _integer(_state['owner_seat']);
    final ownerSeat = _integer(_state['owner_seat']);
    final kickable = isHost && !mine && !bot && seat >= 0;
    final botLevel = '${player['bot_level'] ?? 'medium'}';
    final paired = _state['team_mode'] == 'paired';
    // Eşli oyunda karşıdaki koltuk (rel 2) eşin, yanlar rakip.
    final partner = paired && rel == 2;
    final rival = paired && (rel == 1 || rel == 3);
    final teamColor = partner || (paired && mine) ? OkeyXColors.gold : rival ? const Color(0xFF6FA8FF) : OkeyXColors.gold;
    final connected = player['connected'] == true || bot || mine;
    // Hazır durumu: oyuncu HAZIRIM'a basar; masa sahibi ve botlar hep hazırdır.
    final ready = player['ready'] == true || bot || !player.containsKey('ready');
    final (statusText, statusColor) = empty
        ? (quickMatch ? ('ARANIYOR…', const Color(0xCCFFE3A0)) : isHost ? ('DAVET / BOT / GEÇ', const Color(0x99FFE3A0)) : ('BURAYA OTUR', OkeyXColors.mint))
        : !connected
            ? ('BAĞLANIYOR…', const Color(0xFFFFB86B))
            : ready
                ? ('HAZIR ✓', OkeyXColors.mint)
                : ('HAZIR DEĞİL', const Color(0xFFFFB86B));
    final roleText = empty
        ? ''
        : mine
            ? (paired ? 'SEN • TAKIM A' : 'SEN')
            : partner
                ? 'EŞİN • TAKIM A'
                : rival
                    ? 'RAKİP • TAKIM B'
                    : explicitBot
                        ? '${botLevel == 'hard' ? 'ZOR' : botLevel == 'easy' ? 'KOLAY' : 'NORMAL'} BOT'
                        : seat == ownerSeat
                            ? 'MASA SAHİBİ'
                            : 'OYUNCU';
    final frameId = '${player['profile_frame'] ?? _map(player['loadout'])['frame'] ?? ''}';
    final vip = _integer(player['vip_level']);
    final avatarId = '${_map(player['loadout'])['avatar'] ?? ''}';
    // Bekleme odasında da hediye hedef koltuğa uçar ve karakter tepki verir
    // (sahip bildirimi 20.12.2026: su balonu AYAR düğmesine düşüyordu).
    final waitingHit = empty || seat < 0 ? null : _seatHits[seat];
    final waitingPassed = waitingHit == null ? 0 : DateTime.now().millisecondsSinceEpoch - waitingHit.$1;
    final waitingLive = waitingHit != null && waitingPassed < waitingHit.$4 + giftReactionHoldMs;
    final waitingMood = waitingLive ? giftReactionAt(waitingHit.$2, waitingPassed, waitingHit.$4).$1 : CharMood.idle;
    final avatarCore = (!empty && !bot) ? SizedBox(width: 66, height: 66, child: Center(child: OkxFramedAvatar(name: rawName, imageUrl: _avatarUrlOf(player), avatarId: avatarId, frameId: frameId.isEmpty ? (vip > 0 ? 'frame_vip' : null) : frameId, size: 46, online: connected)))
        // Botun canlı karakteri varsa robot simgesi yerine o görünür.
        : (!empty && isLiveCharacter(avatarId)) ? SizedBox(width: 66, height: 66, child: Center(child: OkxAvatar(name: rawName, size: 54, child: LiveCharacter(id: avatarId, size: 54, mood: waitingMood, moodKey: waitingHit?.$3, reduced: _reducedFx)))) : Container(
      width: 54,
      height: 54,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: empty ? null : const RadialGradient(colors: [Color(0xFF241748), Color(0xFF120C23)]),
        color: empty ? const Color(0x33000000) : null,
        border: Border.all(color: empty ? const Color(0x66E8C478) : teamColor, width: empty ? 1.4 : 2.2),
        boxShadow: empty ? null : [BoxShadow(color: teamColor.withValues(alpha: .35), blurRadius: 12)],
      ),
      child: empty
          ? const Icon(Icons.add_rounded, size: 26, color: Color(0xCCE8C478))
          : bot
              ? Icon(Icons.smart_toy_rounded, size: 24, color: teamColor)
              : null,
    );
    final keyed = seat < 0 || empty ? avatarCore : KeyedSubtree(key: _waitingAvatarKeys.putIfAbsent(seat, () => GlobalKey()), child: avatarCore);
    final avatar = !waitingLive || _reducedFx
        ? keyed
        : TweenAnimationBuilder<double>(
            key: ValueKey('wait-hit-${waitingHit.$3}'),
            tween: Tween(begin: 0, end: 1),
            duration: Duration(milliseconds: giftReactionMotionMs(waitingHit.$2)),
            builder: (context, v, child) => giftReactionTransform(waitingHit.$2, v, 54, child!),
            child: keyed,
          );
    final card = SizedBox(
      width: 110,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
          if (vip > 0 && !empty && !bot) Positioned(left: -7, top: -7, child: VipAura(level: vip, size: 80, still: _reducedFx)),
          avatar,
          if (seat == ownerSeat && !empty) const Positioned(top: -16, child: OkxArt(OkxAssets.sqPrivate, width: 30, height: 24, placeholder: Icon(Icons.workspace_premium_rounded, size: 18, color: OkeyXColors.gold))),
          if (vip > 0 && !empty && !bot)
            Positioned(left: -17, bottom: -6, child: VipPlate(level: vip, height: 17, shine: !_reducedFx)),
          if (!empty)
            Positioned(
              right: -4,
              bottom: -4,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: ready && connected ? OkeyXColors.mint : const Color(0xFFFFB86B),
                  border: Border.all(color: const Color(0xFF0E091B), width: 2),
                  boxShadow: ready && connected ? [BoxShadow(color: OkeyXColors.mint.withValues(alpha: .6), blurRadius: 10)] : null,
                ),
                child: Icon(ready && connected ? Icons.check_rounded : Icons.hourglass_top_rounded, size: 13, color: const Color(0xFF0E091B)),
              ),
            ),
        ]),
        const SizedBox(height: 5),
        Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w900, color: empty ? const Color(0xCCE8C478) : OkeyXColors.cream)),
        if (roleText.isNotEmpty)
          Text(roleText, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: .6, color: rival ? const Color(0xFF9CC3FF) : const Color(0xFFE8C478))),
        const SizedBox(height: 3),
        // Hazır olunca rozet zıplayarak yeşile döner.
        TweenAnimationBuilder<double>(
          key: ValueKey('ready-$seat-$ready-$connected-$empty'),
          tween: Tween(begin: .7, end: 1),
          duration: const Duration(milliseconds: 420),
          curve: Curves.elasticOut,
          builder: (context, v, child) => Transform.scale(scale: v, child: child),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
            decoration: BoxDecoration(
              color: statusColor.withValues(alpha: .18),
              borderRadius: BorderRadius.circular(99),
              border: Border.all(color: statusColor.withValues(alpha: .7), width: 1.2),
              boxShadow: ready && connected && !empty ? [BoxShadow(color: statusColor.withValues(alpha: .45), blurRadius: 10)] : null,
            ),
            child: Text(statusText, maxLines: 1, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: .5, color: statusColor)),
          ),
        ),
      ]),
    );
    final bubble = _chatBubbles[seat];
    final wrapped = Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [card, if (bubble != null && bubble.isNotEmpty) Positioned(top: -39, child: _tableChatBubble(bubble, seat == _viewerSeat ? 0 : 2))]);
    if (empty && isHost && seat >= 0) return InkWell(borderRadius: BorderRadius.circular(18), onTap: () => _openSeatActions(seat), child: wrapped);
    if (empty && !isHost && !quickMatch && seat >= 0) return InkWell(borderRadius: BorderRadius.circular(18), onTap: () => unawaited(_sitAt(seat)), child: wrapped);
    if (explicitBot && isHost && seat >= 0) return InkWell(borderRadius: BorderRadius.circular(18), onTap: () => _showBotSeatMenu(seat), child: wrapped);
    if (!bot && seat >= 0) return InkWell(borderRadius: BorderRadius.circular(18), onTap: () => _showPlayerCard(player), onLongPress: kickable ? () => _confirmKickPlayer(seat, name) : null, child: wrapped);
    return wrapped;
  }

  Future<void> _toggleReady(bool ready) async {
    try {
      final out = await _api.setReady(ready);
      if (out['ok'] == true) {
        unawaited(GameAudio.sfx(ready ? 'reward' : 'ui_tap', enabled: _soundEnabled, volume: .7));
        if (_vibrationEnabled) unawaited(Buzz.medium());
        if (mounted) setState(() {});
      } else {
        _tableNotice(out['code'] == 'waiting_only' ? 'Oyun başladı, hazır durumu artık gerekmiyor.' : 'Hazır durumu gönderilemedi (${out['code'] ?? 'hata'}).');
      }
    } catch (e) {
      _tableNotice('Hazır durumu gönderilemedi: ${_friendlyCode('$e')}');
    }
  }

  /// Oyuncu (ya da masa sahibi) bekleme odasında boş bir koltuğa geçer.
  /// Eşli oyunda karşıdaki koltuk eşi olur; böylece kiminle eş olacağını seçer.
  Future<void> _sitAt(int seat) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final out = await _api.changeSeat(seat);
      if (out['ok'] == true) {
        unawaited(GameAudio.sfx('tile_drop', enabled: _soundEnabled, volume: .7));
        if (_vibrationEnabled) unawaited(Buzz.light());
        _tableNotice('${seat + 1}. koltuğa geçtin.');
      } else {
        _tableNotice(out['code'] == 'seat_not_free' ? 'Bu koltuk az önce doldu.' : 'Koltuk değiştirilemedi.');
      }
    } catch (_) {
      _tableNotice('Koltuk değiştirilemedi. Bağlantını kontrol et.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openSeatActions(int seat) async {
    if (_busy) return;
    final choice = await showGeneralDialog<String>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Koltuk seç',
      barrierColor: const Color(0x99000000),
      transitionDuration: const Duration(milliseconds: 180),
      pageBuilder: (dialogContext, _, __) => SafeArea(
        minimum: const EdgeInsets.all(8),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620, maxHeight: 390),
            child: Material(
              color: Colors.transparent,
              child: Container(
                padding: const EdgeInsets.fromLTRB(14, 11, 14, 13),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(colors: [Color(0xF21D1339), Color(0xF2120C24)]),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: OkeyXColors.ruby.withValues(alpha: .38)),
                  boxShadow: const [BoxShadow(color: Color(0xAA000000), blurRadius: 28, offset: Offset(0, 12))],
                ),
                child: LayoutBuilder(
                  builder: (context, c) => SingleChildScrollView(
                    physics: const ClampingScrollPhysics(),
                    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        const Icon(Icons.event_seat_rounded, color: OkeyXColors.ruby),
                        const SizedBox(width: 7),
                        Text('${seat + 1}. KOLTUK', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
                        const Spacer(),
                        IconButton(onPressed: () => Navigator.pop(dialogContext), icon: const Icon(Icons.close_rounded)),
                      ]),
                      const Text('Bu koltuğa arkadaş çağır, bot ekle veya gerçek oyuncuya açık bırak.', style: TextStyle(fontSize: 9, color: Colors.white54)),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          _seatActionCard(dialogContext, value: 'friend', title: 'ARKADAŞ', subtitle: 'Masaya davet et', icon: Icons.person_add_alt_1_rounded, color: OkeyXColors.mint, width: 134),
                          _seatActionCard(dialogContext, value: 'easy', title: 'KOLAY BOT', subtitle: 'Sakin tempo', icon: Icons.sentiment_satisfied_alt_rounded, color: OkeyXColors.mint, width: 134),
                          _seatActionCard(dialogContext, value: 'medium', title: 'NORMAL BOT', subtitle: 'Dengeli oyun', icon: Icons.smart_toy_rounded, color: OkeyXColors.cyan, width: 134),
                          _seatActionCard(dialogContext, value: 'hard', title: 'ZOR BOT', subtitle: 'Daha güçlü', icon: Icons.psychology_alt_rounded, color: OkeyXColors.gold, width: 134),
                          _seatActionCard(dialogContext, value: 'move', title: 'BURAYA GEÇ', subtitle: 'Kendi yerini değiştir', icon: Icons.event_seat_rounded, color: OkeyXColors.ruby, width: 134),
                          _seatActionCard(dialogContext, value: 'open', title: 'AÇIK BIRAK', subtitle: 'Oyuncu bekle', icon: Icons.public_rounded, color: Colors.white60, width: 134),
                        ],
                      ),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      transitionBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: ScaleTransition(scale: Tween<double>(begin: .96, end: 1).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)), child: child)),
    );
    if (choice == null || choice == 'open') return;
    if (choice == 'move') {
      await _sitAt(seat);
      return;
    }
    if (choice == 'friend') {
      if (widget.profile.isGuest) {
        _showAccountLinkRequired();
      } else {
        await _showInviteFriendDialog();
      }
      return;
    }
    await _setBotSeat(seat, choice);
  }

  Widget _seatActionCard(BuildContext dialogContext, {required String value, required String title, required String subtitle, required IconData icon, required Color color, required double width}) => Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => Navigator.pop(dialogContext, value),
          borderRadius: BorderRadius.circular(16),
          child: Ink(
            width: width,
            height: 74,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: color.withValues(alpha: .07),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: color.withValues(alpha: .24)),
            ),
            child: Row(children: [
              Container(width: 34, height: 34, decoration: BoxDecoration(shape: BoxShape.circle, color: color.withValues(alpha: .12)), child: Icon(icon, color: color, size: 18)),
              const SizedBox(width: 8),
              Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w900)),
                Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 9, color: Colors.white38)),
              ])),
            ]),
          ),
        ),
      );

  Future<void> _setBotSeat(int seat, String level) async {
    try {
      setState(() => _busy = true);
      final out = await _api.manageRoom(action: 'add_bot', targetSeat: seat, botLevel: level);
      final st = _map(out['state']);
      if (st.isNotEmpty && mounted) setState(() => _state = st);
      if (_vibrationEnabled) unawaited(Buzz.medium());
    } catch (e) {
      if (mounted) setState(() => _error = _friendlyCode('$e'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _showBotFillMenu() async {
    if (_busy) return;
    final players = _list(_state['players']).map(_map).toList();
    final emptySeats = players.where((p) => p['empty'] == true && _integer(p['seat'], fallback: -1) >= 0 && _integer(p['seat']) != _viewerSeat).map((p) => _integer(p['seat'])).toList();
    if (emptySeats.isEmpty) {
      _tableNotice('Boş koltuk yok. Botun üstüne dokunarak zorluğunu değiştirebilirsin.');
      return;
    }
    final choice = await showGeneralDialog<String>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Bot ekle',
      barrierColor: const Color(0x99000000),
      transitionDuration: const Duration(milliseconds: 180),
      pageBuilder: (dialogContext, _, __) => SafeArea(
        minimum: const EdgeInsets.all(8),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 700, maxHeight: 360),
            child: Material(
              color: Colors.transparent,
              child: Container(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 13),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(colors: [Color(0xF21D1339), Color(0xF2120C24)]),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: OkeyXColors.gold.withValues(alpha: .28)),
                  boxShadow: const [BoxShadow(color: Color(0xAA000000), blurRadius: 30, offset: Offset(0, 12))],
                ),
                child: LayoutBuilder(builder: (context, c) {
                  final cardWidth = c.maxWidth < 520 ? (c.maxWidth - 8) / 2 : (c.maxWidth - 16) / 3;
                  return SingleChildScrollView(
                    physics: const ClampingScrollPhysics(),
                    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        const Icon(Icons.smart_toy_rounded, color: OkeyXColors.gold),
                        const SizedBox(width: 7),
                        const Expanded(child: Text('BOT EKLE', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15))),
                        Text('${emptySeats.length} boş koltuk', style: const TextStyle(fontSize: 9, color: Colors.white54)),
                        IconButton(onPressed: () => Navigator.pop(dialogContext), icon: const Icon(Icons.close_rounded)),
                      ]),
                      const Text('Botları eklemek maçı başlatmaz. Koltuklar dolunca OYUNU BAŞLAT düğmesine sen basarsın.', style: TextStyle(fontSize: 9, color: Colors.white60)),
                      const SizedBox(height: 10),
                      Wrap(spacing: 8, runSpacing: 8, children: [
                        _botFillCard(dialogContext, value: 'easy', title: 'KOLAY', subtitle: 'Sakin tempo', icon: Icons.sentiment_satisfied_alt_rounded, color: OkeyXColors.mint, width: cardWidth, count: emptySeats.length),
                        _botFillCard(dialogContext, value: 'medium', title: 'NORMAL', subtitle: 'Dengeli oyun', icon: Icons.smart_toy_rounded, color: OkeyXColors.cyan, width: cardWidth, count: emptySeats.length),
                        _botFillCard(dialogContext, value: 'hard', title: 'ZOR', subtitle: 'Daha güçlü rakip', icon: Icons.psychology_alt_rounded, color: OkeyXColors.gold, width: cardWidth, count: emptySeats.length),
                      ]),
                      const SizedBox(height: 9),
                      const Row(children: [Icon(Icons.info_outline_rounded, size: 12, color: Colors.white38), SizedBox(width: 5), Expanded(child: Text('Tek bir koltuğa farklı zorluk eklemek için masadaki boş koltuğa dokun.', style: TextStyle(fontSize: 9, color: Colors.white38)))]),
                    ]),
                  );
                }),
              ),
            ),
          ),
        ),
      ),
      transitionBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: ScaleTransition(scale: Tween<double>(begin: .96, end: 1).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)), child: child)),
    );
    if (choice == null) return;
    setState(() => _busy = true);
    try {
      for (final seat in emptySeats) {
        final out = await _api.manageRoom(action: 'add_bot', targetSeat: seat, botLevel: choice);
        final st = _map(out['state']);
        if (st.isNotEmpty && mounted) setState(() => _state = st);
      }
      if (_vibrationEnabled) unawaited(Buzz.medium());
      _tableNotice('${emptySeats.length} koltuk ${choice == 'hard' ? 'zor' : choice == 'easy' ? 'kolay' : 'normal'} botla doldu • OYUNU BAŞLAT düğmesine sen bas.');
    } catch (e) {
      if (mounted) setState(() => _error = _friendlyCode('$e'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _botFillCard(BuildContext dialogContext, {required String value, required String title, required String subtitle, required IconData icon, required Color color, required double width, required int count}) => Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => Navigator.pop(dialogContext, value),
          borderRadius: BorderRadius.circular(17),
          child: Ink(
            width: width,
            height: 92,
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: [color.withValues(alpha: .10), Colors.black12]),
              borderRadius: BorderRadius.circular(17),
              border: Border.all(color: color.withValues(alpha: .30)),
            ),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(icon, color: color, size: 25),
              const SizedBox(height: 5),
              Text('$title BOT', maxLines: 1, style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w900)),
              Text('$count koltuğu doldur • $subtitle', maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: const TextStyle(fontSize: 9, color: Colors.white54)),
            ]),
          ),
        ),
      );

  Future<void> _showBotSeatMenu(int seat) async {
    if (_busy) return;
    final current = _list(_state['players']).map(_map).firstWhere((x) => _integer(x['seat']) == seat, orElse: () => const {});
    final explicit = current['explicit_bot'] == true;
    final choice = await showGeneralDialog<String>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Bot ayarı',
      barrierColor: const Color(0x99000000),
      pageBuilder: (dialogContext, _, __) => SafeArea(
        minimum: const EdgeInsets.all(8),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560, maxHeight: 340),
            child: Material(
              color: Colors.transparent,
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(gradient: const LinearGradient(colors: [Color(0xF21D1339), Color(0xF2120C24)]), borderRadius: BorderRadius.circular(22), border: Border.all(color: OkeyXColors.cyan.withValues(alpha: .25))),
                child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Row(children: [const Icon(Icons.smart_toy_rounded, color: OkeyXColors.gold), const SizedBox(width: 7), Expanded(child: Text(explicit ? 'BOT AYARI' : 'BOT EKLE', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15))), IconButton(onPressed: () => Navigator.pop(dialogContext), icon: const Icon(Icons.close_rounded))]),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    if (explicit) _seatActionCard(dialogContext, value: 'remove', title: 'BOTU KALDIR', subtitle: 'Koltuk boşalsın', icon: Icons.person_remove_rounded, color: OkeyXColors.danger, width: 120),
                    _seatActionCard(dialogContext, value: 'easy', title: 'KOLAY', subtitle: 'Sakin tempo', icon: Icons.sentiment_satisfied_alt_rounded, color: OkeyXColors.mint, width: 120),
                    _seatActionCard(dialogContext, value: 'medium', title: 'NORMAL', subtitle: 'Dengeli oyun', icon: Icons.smart_toy_rounded, color: OkeyXColors.cyan, width: 120),
                    _seatActionCard(dialogContext, value: 'hard', title: 'ZOR', subtitle: 'Güçlü rakip', icon: Icons.psychology_alt_rounded, color: OkeyXColors.gold, width: 120),
                  ]),
                ])),
              ),
            ),
          ),
        ),
      ),
    );
    if (choice == null) return;
    try {
      final out = await _api.manageRoom(action: choice == 'remove' ? 'remove_bot' : 'add_bot', targetSeat: seat, botLevel: choice == 'remove' ? null : choice);
      final st = _map(out['state']);
      if (st.isNotEmpty && mounted) setState(() => _state = st);
      if (choice != 'remove') _tableNotice('Bot hazır • Maçı sen başlatacaksın.');
    } catch (e) {
      if (mounted) setState(() => _error = _friendlyCode('$e'));
    }
  }



  Widget _waitingMetric(String label, String value, IconData icon, {bool warning = false}) => Padding(
        padding: const EdgeInsets.only(bottom: 5),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
          decoration: BoxDecoration(color: warning ? const Color(0x331D1339) : Colors.white.withValues(alpha: .035), borderRadius: BorderRadius.circular(11), border: Border.all(color: warning ? OkeyXColors.gold.withValues(alpha: .34) : Colors.white10)),
          child: Row(children: [Icon(icon, size: 14, color: warning ? OkeyXColors.gold : Color(0x73FFFFFF)), const SizedBox(width: 7), Expanded(child: Text(label, style: const TextStyle(fontSize: 9, color: Color(0x73FFFFFF), fontWeight: FontWeight.w900))), Text(value, style: TextStyle(fontSize: 9, fontWeight: FontWeight.w900, color: warning ? OkeyXColors.gold : Colors.white))]),
        ),
      );

  Future<void> _autoFillBots(String level) async {
    if (!mounted) return;
    final empty = _list(_state['players']).map(_map).where((p) => p['empty'] == true && _integer(p['seat'], fallback: -1) >= 0 && _integer(p['seat']) != _viewerSeat).map((p) => _integer(p['seat'])).toList();
    if (empty.isEmpty) return;
    setState(() => _busy = true);
    try {
      for (final seat in empty) {
        final out = await _api.manageRoom(action: 'add_bot', targetSeat: seat, botLevel: level);
        final st = _map(out['state']);
        if (st.isNotEmpty && mounted) setState(() => _state = st);
      }
      _tableNotice('Boş koltuklar botla doldu.');
    } catch (e) {
      if (mounted) setState(() => _error = _friendlyCode('$e'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _startMatchFromWaiting(int required, int current) async {
    if (current < required) {
      await _leaveForStore();
      return;
    }
    await _act('start_match');
  }

  /// Masa sahibi, HAZIRIM'a basmayan (ya da eski sürüm kullanan) oyuncuları
  /// beklemeden onay alarak oyunu başlatabilir.
  Future<void> _forceStart(int notReady) async {
    final go = await showDialog<bool>(
      context: context,
      builder: (c) => OkxAlert(
        title: const Text('Herkes hazır değil'),
        content: Text('$notReady oyuncu henüz HAZIRIM demedi. Yine de başlatılsın mı?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('BEKLE')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('YİNE DE BAŞLAT')),
        ],
      ),
    );
    if (go == true && mounted) await _act('start_match', {'force': true});
  }

  Future<void> _leaveWaitingRoom() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final out = await _api.leave();
      if (out['ok'] != true) {
        if (mounted) setState(() => _error = 'Odadan ayrılamadın: ${out['code'] ?? 'hata'}');
        return;
      }
      await widget.onClose?.call();
      if (mounted) Navigator.of(context).pop('lobby');
    } catch (error) {
      // Koltuk zaten boşaltılmışsa oyuncu bekleme odasında kilitli kalmaz.
      if (leaveErrorMeansAlreadyLeft('$error')) {
        await _closeTable('lobby');
        return;
      }
      if (mounted) setState(() => _error = _friendlyCode('$error'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _leaveForStore({bool force = false}) async {
    if (_busy && !force) return;
    if (_leavingForStore) return;
    _leavingForStore = true;
    setState(() => _busy = true);
    try { await _api.leave(); } catch (_) {}
    await widget.onClose?.call();
    if (mounted) Navigator.of(context).pop('store');
  }

  bool _leavingForStore = false;
  bool _outOfCoinsShown = false;
  bool _resultOpen = false;

  /// Bu masanın gerektirdiği altın yoksa oyuncu masada bekletilmez: maç
  /// dışındayken (bekleme odası ya da maç sonu) kısa bir uyarıyla masadan
  /// çıkarılır ve doğrudan altın paketlerine götürülür. Maç sürerken
  /// dokunulmaz; hesaplaşma bitince kontrol edilir.
  int _settingsRev = -1;

  // Otomatik hazır: oyuncunun bu cihazdaki tercihi. Bekleme odasına her
  // girişte (maç sonu dahil) HAZIRIM kendiliğinden gönderilir.
  static const _autoReadyKey = 'okeyx_auto_ready';
  bool _autoReady = false;
  bool _autoReadySent = false;

  Future<void> _loadAutoReady() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final v = prefs.getBool(_autoReadyKey) ?? false;
      if (mounted) setState(() => _autoReady = v);
      _maybeAutoReady(_state);
    } catch (_) {}
  }

  Future<void> _setAutoReady(bool v) async {
    setState(() { _autoReady = v; _autoReadySent = false; });
    try { (await SharedPreferences.getInstance()).setBool(_autoReadyKey, v); } catch (_) {}
    if (v) _maybeAutoReady(_state);
  }

  Future<void> _setAutoStart(bool v) async {
    try {
      final out = await _api.manageRoom(action: 'settings', autoRematch: v);
      final st = _map(out['state']);
      if (st.isNotEmpty && mounted) setState(() => _state = st);
      if (out['ok'] != true) _tableNotice(_friendlyCode('${out['code']}'));
    } catch (e) {
      _tableNotice(_friendlyCode('$e'));
    }
  }

  void _maybeAutoReady(Map<String, dynamic> st) {
    final waiting = '${st['phase']}' == 'waiting' && st['started'] != true;
    if (!waiting) { _autoReadySent = false; return; }
    if (!_autoReady || _autoReadySent || st['quick_match'] == true || st['practice'] == true) return;
    if (_viewerSeat < 0 || _viewerSeat == _integer(st['owner_seat'])) return;
    if (tableOutOfCoins(st)) return;
    final me = _list(st['players']).map(_map).firstWhere((p) => _integer(p['seat'], fallback: -1) == _viewerSeat, orElse: () => const <String, dynamic>{});
    if (!me.containsKey('ready') || me['ready'] == true) return;
    _autoReadySent = true;
    unawaited(_toggleReady(true));
  }

  // Not: bekleme panelinde IntrinsicHeight içinde durur; Switch/FittedBox/Tooltip
  // iç ölçü hesaplayamadığı için yayın derlemesinde görünmüyordu. Yalnız düz
  // kutularla çizilmiş bir anahtar.
  Widget _autoToggleChip({required String label, required String hint, required bool value, ValueChanged<bool>? onChanged}) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onChanged == null ? null : () => onChanged(!value),
      child: Container(
        height: 34,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          color: value ? const Color(0x3326D07C) : const Color(0x22FFFFFF),
          border: Border.all(color: value ? OkeyXColors.mint : const Color(0x44FFFFFF)),
        ),
        child: Row(children: [
          Icon(value ? Icons.bolt_rounded : Icons.bolt_outlined, size: 16, color: value ? OkeyXColors.mint : Colors.white54),
          const SizedBox(width: 6),
          Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: value ? Colors.white : Colors.white70))),
          Container(
            width: 34,
            height: 18,
            padding: const EdgeInsets.all(2),
            alignment: value ? Alignment.centerRight : Alignment.centerLeft,
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), color: value ? OkeyXColors.mint : const Color(0x55FFFFFF)),
            child: Container(width: 14, height: 14, decoration: const BoxDecoration(shape: BoxShape.circle, color: Colors.white)),
          ),
        ]),
      ),
    );
  }


  /// Kurucu masa ayarını değiştirince herkese (kurucu dahil) bir kez,
  /// oyunu engellemeyen kısa bir "Masa ayarları değişti" bildirimi.
  void _checkSettingsChanged(Map<String, dynamic> st) {
    if (st['settings_rev'] == null) return;
    final rev = _integer(st['settings_rev']);
    final previous = _settingsRev;
    _settingsRev = rev;
    if (previous < 0 || rev <= previous || !mounted) return;
    ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
    // Sahip isteği: bildirim ekranın ÜSTÜNDE görünsün (alt kısımda ıstakayı örtüyordu).
    final screen = MediaQuery.sizeOf(context);
    final side = math.max(8.0, (screen.width - 300) / 2);
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
      behavior: SnackBarBehavior.floating,
      duration: const Duration(milliseconds: 2200),
      margin: EdgeInsets.fromLTRB(side, 0, side, math.max(8.0, screen.height - 96 - MediaQuery.paddingOf(context).top)),
      dismissDirection: DismissDirection.up,
      elevation: 6,
      backgroundColor: const Color(0xF21C1237),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: OkeyXColors.gold, width: 1)),
      content: const Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.tune_rounded, color: OkeyXColors.gold, size: 18),
        SizedBox(width: 8),
        Flexible(child: Text('Masa ayarları değişti', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900))),
      ]),
    ));
  }

  void _checkOutOfCoins(Map<String, dynamic> st) {
    if (_outOfCoinsShown || _leavingForStore || _resultOpen || !mounted) return;
    if (!tableOutOfCoins(st)) return;
    // Maç sonu sonuç ekranı açıksa önce o kapanır; seçim oradan gelir.
    if ('${st['phase']}' == 'finished') return;
    unawaited(_outOfCoins(st));
  }

  Future<void> _outOfCoins(Map<String, dynamic> st) async {
    if (_outOfCoinsShown || !mounted) return;
    _outOfCoinsShown = true;
    final required = _integer(st['required_balance']);
    final chips = _integer(st['viewer_chips']);
    final turbo = st['turbo'] == true;
    final stake = _integer(st['entry_fee']);
    unawaited(GameAudio.sfx('lose', enabled: _soundEnabled, volume: .5));
    // Seçim oyuncunun: dokunmazsa 8 sn sonra lobiye döner (mağazaya zorlamaz).
    final pick = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        Future<void>.delayed(const Duration(seconds: 8), () {
          if (Navigator.of(dialogContext).canPop()) Navigator.of(dialogContext).pop('lobby');
        });
        // Premium "altın yetmiyor" ekranı: gereken / bakiye kartları, eksik
        // miktar çubuğu, 4 sn geri sayım halkası ve altın paketleri düğmesi.
        final missing = math.max(0, required - chips);
        final ratio = required <= 0 ? 1.0 : (chips / required).clamp(0.0, 1.0);
        Widget stat(String label, int value, Color color) => Expanded(
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 10),
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), color: const Color(0x33000000), border: Border.all(color: color.withValues(alpha: .55))),
                child: Column(children: [
                  Text(label, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: Colors.white60, letterSpacing: .6)),
                  const SizedBox(height: 3),
                  Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    const OkxCoin(size: 16),
                    const SizedBox(width: 5),
                    Flexible(child: FittedBox(child: Text(okxFormat(value), style: TextStyle(fontFamily: OkeyXFonts.number, fontSize: 18, color: color)))),
                  ]),
                ]),
              ),
            );
        return Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(24), gradient: okxGoldRim, boxShadow: const [BoxShadow(color: Color(0x88000000), blurRadius: 30, offset: Offset(0, 12)), BoxShadow(color: Color(0x55FFC24A), blurRadius: 24)]),
              child: Container(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(22), gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF3A1F6E), Color(0xFF1A0E38)])),
                child: SingleChildScrollView(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: 1),
                      duration: const Duration(milliseconds: 700),
                      curve: Curves.elasticOut,
                      builder: (context, v, child) => Transform.scale(scale: .5 + .5 * v, child: child),
                      child: Stack(alignment: Alignment.center, children: [
                        Container(width: 74, height: 74, decoration: const BoxDecoration(shape: BoxShape.circle, gradient: RadialGradient(colors: [Color(0x66FFD166), Color(0x00FFD166)]))),
                        const OkxCoin(size: 46),
                        Positioned(right: 6, bottom: 8, child: Container(padding: const EdgeInsets.all(3), decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFFE5484D)), child: const Icon(Icons.priority_high_rounded, size: 14, color: Colors.white))),
                      ]),
                    ),
                    const SizedBox(height: 4),
                    ShaderMask(
                      shaderCallback: (r) => const LinearGradient(colors: [Color(0xFFFFF1B8), Color(0xFFFFC94A), Color(0xFFE0A43A)]).createShader(r),
                      child: const Text('ALTININ YETMİYOR', style: TextStyle(fontFamily: OkeyXFonts.number, fontSize: 22, color: Colors.white, letterSpacing: 1.2)),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      turbo
                          ? 'Turbo masada yeni maça başlamak için bakiyenin masa bedelinin (${okxFormat(stake)}) 10 katı olması gerekir.'
                          : 'Bu masada yeni maça başlamak için biraz daha altın gerekiyor.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w700, fontSize: 12.5),
                    ),
                    const SizedBox(height: 12),
                    Row(children: [stat('MASA İÇİN GEREKEN', required, const Color(0xFFFFD166)), const SizedBox(width: 8), stat('SENİN BAKİYEN', chips, const Color(0xFFFF8B9D))]),
                    const SizedBox(height: 10),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Stack(children: [
                        Container(height: 10, color: const Color(0x33FFFFFF)),
                        FractionallySizedBox(widthFactor: ratio, child: Container(height: 10, decoration: const BoxDecoration(gradient: LinearGradient(colors: [Color(0xFFFF8B9D), Color(0xFFFFD166)])))),
                      ]),
                    ),
                    const SizedBox(height: 5),
                    Text('Eksik: ${okxFormat(missing)} altın', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w900, color: Color(0xFFFFD166))),
                    const SizedBox(height: 12),
                    Row(children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Color(0x88FFE3A0)), padding: const EdgeInsets.symmetric(vertical: 12), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
                          onPressed: () => Navigator.of(dialogContext).pop('lobby'),
                          icon: const Icon(Icons.home_rounded, size: 18),
                          label: const Text('LOBİYE DÖN', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: .4)),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(backgroundColor: OkeyXColors.gold, foregroundColor: const Color(0xFF2A1A05), padding: const EdgeInsets.symmetric(vertical: 12), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
                          onPressed: () => Navigator.of(dialogContext).pop('store'),
                          icon: const Icon(Icons.storefront_rounded, size: 18),
                          label: const Text('ALTIN AL', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: .4)),
                        ),
                      ),
                    ]),
                    const SizedBox(height: 6),
                    TweenAnimationBuilder<double>(
                      tween: Tween(begin: 1, end: 0),
                      duration: const Duration(seconds: 8),
                      builder: (context, v, _) => Text('${(v * 8).ceil()} sn içinde lobiye dönülüyor', style: const TextStyle(fontSize: 10.5, color: Colors.white54, fontWeight: FontWeight.w800)),
                    ),
                  ]),
                ),
              ),
            ),
          ),
        );
      },
    );
    if (pick == 'store') {
      await _leaveForStore(force: true);
    } else {
      try { await _api.leave(); } catch (_) {}
      await _closeTable('lobby');
    }
  }

  void _showAccountLinkRequired() {
    if (!mounted) return;
    setState(() => _error = 'Arkadaşlık ve masa daveti için Google veya e-posta hesabını bağla.');
  }

  Future<void> _showInviteFriendDialog() async {
    try {
      final raw = await _api.friends();
      if (!mounted) return;
      // Çevrimiçi olanlar önde, masadakiler sonra, çevrimdışılar en sonda.
      int rank(Map<String, dynamic> f) => f['in_game'] == true ? 1 : (f['online'] == true ? 0 : 2);
      final friends = [...raw]..sort((x, y) {
          final c = rank(x).compareTo(rank(y));
          return c != 0 ? c : '${x['name']}'.toLowerCase().compareTo('${y['name']}'.toLowerCase());
        });
      // Pencere açık kalır: art arda birden fazla arkadaş davet edilebilir.
      final invited = <String>{};
      final sending = <String>{};
      var query = '';
      const gold = Color(0xFFE6B450);
      String idOf(Map<String, dynamic> f) => '${f['id'] ?? f['user_id'] ?? ''}'.trim();
      Future<void> invite(String id, String name, StateSetter setDialog) async {
        setDialog(() => sending.add(id));
        Map<String, dynamic> out = const {};
        try { out = await _api.inviteFriend(id); } catch (_) {}
        if (!mounted) return;
        setDialog(() {
          sending.remove(id);
          if (out['ok'] == true) invited.add(id);
        });
        if (out['ok'] != true) _tableNotice('Davet gönderilemedi: ${_friendlyCode('${out['code'] ?? 'hata'}')}');
      }
      await showDialog<void>(
        context: context,
        barrierColor: const Color(0xC0000805),
        builder: (dialogContext) => StatefulBuilder(builder: (dialogContext, setDialog) {
          final size = MediaQuery.sizeOf(dialogContext);
          final shown = friends.where((f) => query.isEmpty || '${f['name'] ?? ''}'.toLowerCase().contains(query.toLowerCase())).toList();
          final invitable = friends.where((f) => f['online'] == true && f['in_game'] != true && idOf(f).isNotEmpty && !invited.contains(idOf(f))).toList();
          final onlineCount = friends.where((f) => f['online'] == true).length;
          return Dialog(
            backgroundColor: Colors.transparent,
            insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 14),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: 620, maxHeight: size.height * .9),
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(24),
                  gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF103326), Color(0xFF081A13)]),
                  border: Border.all(color: gold.withValues(alpha: .7), width: 1.4),
                  boxShadow: const [BoxShadow(color: Color(0xAA000000), blurRadius: 30, offset: Offset(0, 14))],
                ),
                padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Row(children: [
                    Container(
                      width: 36, height: 36,
                      decoration: BoxDecoration(shape: BoxShape.circle, color: gold.withValues(alpha: .15), border: Border.all(color: gold.withValues(alpha: .6))),
                      child: const Icon(Icons.group_add_rounded, color: gold, size: 20),
                    ),
                    const SizedBox(width: 10),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Text('ARKADAŞLARINI DAVET ET', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: Color(0xFFFFE08A), letterSpacing: .5)),
                      Text('$onlineCount çevrimiçi • ${friends.length} arkadaş', style: const TextStyle(fontSize: 11.5, color: Color(0xFF9FC9B4), fontWeight: FontWeight.w700)),
                    ])),
                    if (invitable.length > 1)
                      TextButton.icon(
                        onPressed: () async {
                          for (final f in invitable) {
                            await invite(idOf(f), '${f['name'] ?? 'Oyuncu'}', setDialog);
                          }
                          _tableNotice('Çevrimiçi arkadaşlarına davet gitti.');
                        },
                        icon: const Icon(Icons.campaign_rounded, size: 18, color: gold),
                        label: const Text('HEPSİNİ ÇAĞIR', style: TextStyle(fontWeight: FontWeight.w900, color: gold, fontSize: 12)),
                      ),
                    IconButton(onPressed: () => Navigator.pop(dialogContext), icon: const Icon(Icons.close_rounded, size: 22, color: Colors.white70)),
                  ]),
                  if (friends.length > 6) ...[
                    const SizedBox(height: 6),
                    SizedBox(
                      height: 38,
                      child: TextField(
                        onChanged: (v) => setDialog(() => query = v.trim()),
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                        decoration: InputDecoration(
                          isDense: true,
                          prefixIcon: const Icon(Icons.search_rounded, size: 18),
                          hintText: 'Arkadaş ara',
                          filled: true,
                          fillColor: Colors.white.withValues(alpha: .05),
                          contentPadding: const EdgeInsets.symmetric(vertical: 8),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: gold.withValues(alpha: .3))),
                          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: gold.withValues(alpha: .25))),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  if (friends.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 26),
                      child: Column(children: [
                        Icon(Icons.group_off_rounded, color: Colors.white38, size: 34),
                        SizedBox(height: 8),
                        Text('Henüz arkadaşın yok.', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: Colors.white70)),
                        Text('Oyunda tanıştığın oyunculara profilinden istek gönderebilirsin.', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: Colors.white54)),
                      ]),
                    )
                  else
                    Flexible(child: GridView.builder(
                      shrinkWrap: true,
                      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 300, mainAxisExtent: 58, crossAxisSpacing: 8, mainAxisSpacing: 8),
                      itemCount: shown.length,
                      itemBuilder: (_, i) {
                        final friend = shown[i];
                        final online = friend['online'] == true;
                        final inGame = friend['in_game'] == true;
                        final id = idOf(friend);
                        final name = '${friend['name'] ?? 'Oyuncu'}';
                        final done = invited.contains(id);
                        final busy = sending.contains(id);
                        final canInvite = id.isNotEmpty && online && !inGame && !done && !busy;
                        final status = inGame ? 'Masada' : (online ? 'Çevrimiçi' : 'Çevrimdışı');
                        final statusColor = inGame ? const Color(0xFFFFB86B) : (online ? OkeyXColors.mint : Colors.white38);
                        return Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                          decoration: BoxDecoration(
                            color: done ? OkeyXColors.mint.withValues(alpha: .08) : Colors.white.withValues(alpha: .04),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: done ? OkeyXColors.mint.withValues(alpha: .5) : (online ? gold.withValues(alpha: .28) : Colors.white10)),
                          ),
                          child: Row(children: [
                            Opacity(opacity: online ? 1 : .55, child: OkxFramedAvatar(name: name, imageUrl: '${friend['avatar_url'] ?? ''}'.isEmpty ? null : '${friend['avatar_url']}', size: 38, online: online)),
                            const SizedBox(width: 9),
                            Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w900)),
                              Row(children: [
                                Container(width: 7, height: 7, decoration: BoxDecoration(shape: BoxShape.circle, color: statusColor)),
                                const SizedBox(width: 5),
                                Text(status, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: statusColor)),
                              ]),
                            ])),
                            SizedBox(
                              height: 32,
                              child: FilledButton(
                                style: FilledButton.styleFrom(
                                  backgroundColor: done ? OkeyXColors.mint.withValues(alpha: .25) : gold,
                                  foregroundColor: done ? Colors.white : const Color(0xFF2A1A05),
                                  disabledBackgroundColor: Colors.white.withValues(alpha: done ? .0 : .07),
                                  disabledForegroundColor: done ? OkeyXColors.mint : Colors.white38,
                                  padding: const EdgeInsets.symmetric(horizontal: 12),
                                ),
                                onPressed: canInvite ? () => unawaited(invite(id, name, setDialog)) : null,
                                child: Text(done ? 'ÇAĞRILDI ✓' : busy ? '…' : (canInvite ? 'ÇAĞIR' : status.toUpperCase()), style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w900)),
                              ),
                            ),
                          ]),
                        );
                      },
                    )),
                ]),
              ),
            ),
          );
        }),
      );
    } catch (error) {
      if (mounted) setState(() => _error = _friendlyCode('$error'));
    }
  }

  Future<void> _confirmKickPlayer(int seat, String name) async {
    final ok = await showDialog<bool>(context:context,builder:(dialogContext)=>OkxAlert(
      title: const Text('Oyuncuyu masadan çıkar'),
      content: Text('$name bekleme odasından çıkarılsın mı?'),
      actions:[TextButton(onPressed:()=>Navigator.pop(dialogContext,false),child:const Text('VAZGEÇ')),FilledButton(onPressed:()=>Navigator.pop(dialogContext,true),child:const Text('ÇIKAR'))],
    ));
    if(ok!=true)return;
    try{final out=await _api.manageRoom(action:'kick',targetSeat:seat);if(mounted)setState(()=>_error=out['ok']==true?'$name masadan çıkarıldı.':'Oyuncu çıkarılamadı.');}catch(error){if(mounted)setState(()=>_error=_friendlyCode('$error'));}
  }

  Future<void> _showRoomSettingsDialog() async {
    final name=TextEditingController(text:'${_state['room_name'] ?? 'OkeyX Masası'}');
    var seconds=_integer(_state['turn_seconds'],fallback:35).clamp(15,90);
    var turbo=_state['turbo']==true;
    var assisted=_state['assisted']!=false;
    var chatEnabled=_state['chat_enabled']!=false;
    var giftsEnabled=_state['gifts_enabled']!=false;
    var autoRematch=_state['auto_rematch']==true;
    var variant='${_state['variant'] ?? 'non_fold'}';
    var teamMode='${_state['team_mode'] ?? 'solo'}';
    var rounds=_integer(_state['max_rounds'],fallback:3).clamp(1,3);
    var entry=_integer(_state['entry_fee'],fallback:5000);
    const fees=<int>[1000,5000,10000,25000,100000,250000,500000,1000000,5000000];
    if(!fees.contains(entry)) entry=5000;
    final wasLocked=_state['locked']==true;
    var lockOn=wasLocked;
    final pass=TextEditingController();
    try{
      final save=await showDialog<bool>(context:context,builder:(dialogContext)=>StatefulBuilder(builder:(context,setLocal)=>OkxAlert(
        backgroundColor:const Color(0xFF1A1134),
        title:const Row(children:[Icon(Icons.tune_rounded,color:OkeyXColors.gold),SizedBox(width:8),Text('Masa ayarları')]),
        content:SizedBox(width:430,child:SingleChildScrollView(padding:const EdgeInsets.only(top:12),child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
          // Üstte boşluk: kayan etiket ('Masa adı') kırpılmasın.
          TextField(controller:name,maxLength:28,decoration:const InputDecoration(labelText:'Masa adı',counterText:'',prefixIcon:Icon(Icons.edit_rounded,size:18))),
          SwitchListTile(contentPadding:EdgeInsets.zero,dense:true,title:const Text('Şifreli masa'),subtitle:Text(lockOn?(wasLocked?'Şifre var • değiştirmek için yenisini yaz':'Yeni şifre belirle'):'Herkes katılabilir'),value:lockOn,onChanged:(v)=>setLocal(()=>lockOn=v)),
          if(lockOn) TextField(controller:pass,maxLength:24,obscureText:true,decoration:InputDecoration(labelText:wasLocked?'Yeni şifre (boş bırakırsan aynı kalır)':'Masa şifresi (en az 3)',counterText:'',prefixIcon:const Icon(Icons.lock_rounded,size:18))),
          const SizedBox(height:6),
          Row(children:[const Text('Hamle süresi'),const Spacer(),Text('$seconds sn',style:const TextStyle(fontWeight:FontWeight.w900))]),
          Slider(value:seconds.toDouble(),min:15,max:90,divisions:15,label:'$seconds sn',onChanged:(v)=>setLocal(()=>seconds=v.round())),
          const Text('GİRİŞ',style:TextStyle(fontSize:9,color:OkeyXColors.gold,fontWeight:FontWeight.w900)),
          const SizedBox(height:5),
          Wrap(spacing:6,runSpacing:5,children:[for(final fee in fees) ChoiceChip(label:FittedBox(fit:BoxFit.scaleDown,child:Text(_compactMoney(fee),maxLines:1)),selected:entry==fee,onSelected:(_)=>setLocal(()=>entry=fee))]),
          const SizedBox(height:9),
          Row(children:[Expanded(child:DropdownButtonFormField<String>(initialValue:variant,decoration:const InputDecoration(labelText:'Kural'),items:const [DropdownMenuItem(value:'non_fold',child:Text('Katlamasız')),DropdownMenuItem(value:'fold',child:Text('Katlamalı'))],onChanged:(v)=>setLocal(()=>variant=v ?? variant))),const SizedBox(width:8),Expanded(child:DropdownButtonFormField<String>(initialValue:teamMode,decoration:const InputDecoration(labelText:'Takım'),items:const [DropdownMenuItem(value:'solo',child:Text('Herkes tek')),DropdownMenuItem(value:'paired',child:Text('Eşli'))],onChanged:(v)=>setLocal(()=>teamMode=v ?? teamMode)))]),
          const SizedBox(height:7),
          Row(children:[const Text('El sayısı'),const Spacer(),for(final n in const [1,2,3]) Padding(padding:const EdgeInsets.only(left:5),child:ChoiceChip(label:Text('$n'),selected:rounds==n,onSelected:(_)=>setLocal(()=>rounds=n)))]),
          SwitchListTile(contentPadding:EdgeInsets.zero,dense:true,title:const Text('Turbo'),subtitle:Text(turbo?'Giriş için 10× rezerv gerekir':'Standart masa'),value:turbo,onChanged:(v)=>setLocal(()=>turbo=v)),
          SwitchListTile(contentPadding:EdgeInsets.zero,dense:true,title:const Text('Yardımlı'),subtitle:const Text('İşler taş / dizme yardımı'),value:assisted,onChanged:(v)=>setLocal(()=>assisted=v)),
          SwitchListTile(contentPadding:EdgeInsets.zero,dense:true,title:const Text('Sohbet'),value:chatEnabled,onChanged:(v)=>setLocal(()=>chatEnabled=v)),
          SwitchListTile(contentPadding:EdgeInsets.zero,dense:true,title:const Text('Masa hediyeleri'),value:giftsEnabled,onChanged:(v)=>setLocal(()=>giftsEnabled=v)),
          SwitchListTile(contentPadding:EdgeInsets.zero,dense:true,title:const Text('Otomatik başlat'),subtitle:const Text('Maç bitince bekleme odası açılır; herkes hazır olunca oyun kendiliğinden başlar.',style:TextStyle(fontSize:11)),value:autoRematch,onChanged:(v)=>setLocal(()=>autoRematch=v)),
          const Text('Oyun başladıktan sonra masa kuralları kilitlenir.',style:TextStyle(fontSize:9,color:Colors.white38)),
        ]))),
        actions:[TextButton(onPressed:()=>Navigator.pop(dialogContext,false),child:const Text('VAZGEÇ')),FilledButton(onPressed:()=>Navigator.pop(dialogContext,true),child:const Text('KAYDET'))],
      )));
      if(save==true){
        // Şifre: kapatıldıysa kaldır, yeni yazıldıysa değiştir, aksi hâlde dokunma.
        String? password;
        if(!lockOn&&wasLocked){password='';}
        else if(lockOn&&pass.text.trim().isNotEmpty){password=pass.text.trim();}
        else if(lockOn&&!wasLocked){if(mounted)setState(()=>_error='Şifreli masa için en az 3 karakterlik şifre yaz.');return;}
        final out=await _api.manageRoom(action:'settings',roomName:name.text,turnSeconds:seconds,turbo:turbo,variant:variant,teamMode:teamMode,entryFee:entry,rounds:rounds,assisted:assisted,chatEnabled:chatEnabled,giftsEnabled:giftsEnabled,autoRematch:autoRematch,password:password);
        if(out['ok']!=true){if(mounted)setState(()=>_error=_friendlyCode('${out['code'] ?? 'settings_failed'}'));return;}
        final state=_map(out['state']);if(state.isNotEmpty)_receiveState(state);
      }
    }catch(error){if(mounted)setState(()=>_error=_friendlyCode('$error'));}finally{name.dispose();pass.dispose();}
  }


  Widget _loadingPanel() => ColoredBox(
        color: const Color(0xEE0E091B),
        child: Center(
          child: Container(
            constraints: const BoxConstraints(maxWidth:420),
            padding: const EdgeInsets.symmetric(horizontal:24,vertical:20),
            decoration:BoxDecoration(
              gradient:const LinearGradient(colors:[Color(0xE8231743),Color(0xEF130D26)]),
              borderRadius:BorderRadius.circular(24),
              border:Border.all(color:OkeyXColors.cyan.withValues(alpha:.25)),
              boxShadow:const [BoxShadow(color:Colors.black54,blurRadius:24,offset:Offset(0,12))],
            ),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const _TableLoadingTiles(),
              const SizedBox(height: 12),
              Text(_error.isEmpty ? 'MASA HAZIRLANIYOR' : 'BAĞLANTI BEKLİYOR', style:const TextStyle(fontSize:13,fontWeight:FontWeight.w900,letterSpacing:.8)),
              const SizedBox(height:4),
              Text(_error.isEmpty ? 'Taşlar karışıyor • oyuncular senkronlanıyor' : _error, textAlign:TextAlign.center,style: TextStyle(fontSize:9,color:_error.isEmpty?Colors.white54:OkeyXColors.gold,fontWeight:FontWeight.w700)),
              const SizedBox(height:10),
              ClipRRect(borderRadius:BorderRadius.circular(99),child:const LinearProgressIndicator(minHeight:5)),
              if (_error.isNotEmpty) Padding(padding:const EdgeInsets.only(top:10),child:FilledButton.icon(onPressed:_start,icon:const Icon(Icons.refresh_rounded,size:15),label:const Text('TEKRAR DENE'))),
            ]),
          ),
        ),
      );

  // Sunucu güncellenirken (1–2 dk) masa kısa süre bulunamayabilir. Hemen
  // "masa kapandı" demek yerine ~95 sn boyunca yeniden bağlanmayı dene.
  bool _roomGoneConfirmed = false;
  bool _roomCheckRunning = false;

  void _verifyRoomGone() {
    if (_roomCheckRunning || _roomGoneConfirmed) return;
    _roomCheckRunning = true;
    () async {
      // Sunucu güncellemesi 1–2 dk sürebilir: ~95 sn boyunca masayı ara.
      for (var i = 0; i < 24; i++) {
        await Future<void>.delayed(Duration(seconds: i < 2 ? 2 : 4));
        if (!mounted) return;
        try {
          final ok = await _api.probeRoom();
          if (!mounted) return;
          if (ok) {
            setState(() {
              _error = '';
              _roomCheckRunning = false;
            });
            _tableNotice('Bağlantı geri geldi, oyuna devam.');
            return;
          }
        } catch (_) {}
      }
      if (mounted) {
        setState(() {
          _roomGoneConfirmed = true;
          _roomCheckRunning = false;
        });
      }
    }();
  }

  /// Bağlantı kopukken ya da çok zayıfken ekranın ortasındaki kart.
  /// Kısa titremelerde (≤1.2 sn) gösterilmez; oyun akışı bölünmesin.
  List<Widget> _connectionOverlay() {
    if (_loading || _state.isEmpty) return const <Widget>[];
    final phase = '${_state['phase'] ?? ''}';
    if (phase == 'finished' || _state['match_finished'] == true) return const <Widget>[];
    final now = _nowMsNotifier.value;
    final ms = _pingMs;
    if (!_online && _offlineSinceMs > 0 && now - _offlineSinceMs >= 1200) {
      final away = now - _offlineSinceMs;
      return [
        Positioned.fill(
          child: ReconnectSplash(
            kind: ReconnectKind.reconnecting,
            detail: NetProbe.explain(_netCause),
            attempt: _api.reconnectAttempts,
            onLeave: away > 20000 ? () => unawaited(_closeTable()) : null,
          ),
        ),
      ];
    }
    if (_online && ms != null && ms >= 4000) {
      return [
        Positioned.fill(
          child: ReconnectSplash(
            kind: ReconnectKind.weak,
            dim: false,
            detail: 'Sunucudan ${(ms / 1000).toStringAsFixed(1)} sn yanıt gelmedi. ${NetProbe.explain(_netCause)}',
          ),
        ),
      ];
    }
    if (_online && ms != null && ms > 600) {
      return [
        Positioned(
          top: 62, left: 0, right: 0,
          child: IgnorePointer(
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(color: const Color(0xE61A1408), borderRadius: BorderRadius.circular(14), border: Border.all(color: OkeyXColors.amber.withValues(alpha: .6))),
                child: Text('Bağlantı zayıf • ${ms}ms', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: OkeyXColors.amber)),
              ),
            ),
          ),
        ),
      ];
    }
    return const <Widget>[];
  }

  void _diagnoseNet() {
    if (_probingNet) return;
    _probingNet = true;
    () async {
      try {
        final cause = await NetProbe.diagnose();
        if (mounted) setState(() => _netCause = cause);
      } finally {
        _probingNet = false;
      }
      // Kopukluk sürüyorsa teşhisi 8 sn'de bir tazele.
      await Future<void>.delayed(const Duration(seconds: 8));
      if (mounted && (!_online || (_pingMs ?? 0) >= 4000)) _diagnoseNet();
    }();
  }

  /// Masa sunucuda artık yoksa maç bitmiştir: kısa bilgi, sonra lobi.
  Widget _roomFinishedSplash() {
    if (!_finishedLeaveScheduled) {
      _finishedLeaveScheduled = true;
      Future<void>.delayed(const Duration(milliseconds: 2600), () {
        if (mounted) unawaited(_closeTable('lobby'));
      });
    }
    return ReconnectSplash(kind: ReconnectKind.finished, onLeave: () => unawaited(_closeTable()));
  }

  Widget _reconnectingPill() {
    WidgetsBinding.instance.addPostFrameCallback((_) => _verifyRoomGone());
    return ReconnectSplash(kind: ReconnectKind.reconnecting, detail: NetProbe.explain(_netCause));
  }

  Widget _errorBanner() => Material(
        color: const Color(0xF0180F30),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: Color(0xAAD9A94A), width: 1.2)),
        elevation: 8,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          child: Row(
            children: [
              const Icon(Icons.info_rounded, size: 17, color: Color(0xFFFFD98A)),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  _error,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 10, fontWeight: FontWeight.w800),
                ),
              ),
              if (_error.contains('Masa artık mevcut değil') || _error.contains('Aktif masa bulunamadı'))
                TextButton(onPressed: _closeTable, child: const Text('LOBİYE DÖN', style: TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w900))),
              IconButton(
                onPressed: () => setState(() => _error = ''),
                icon: const Icon(Icons.close, size: 16),
              ),
            ],
          ),
        ),
      );

  Widget _rageQuitOverlay()=>LayoutBuilder(builder:(context,constraints){
    final size=Size(constraints.maxWidth,constraints.maxHeight);
    final anchor=_reactionAnchor(_rageSeat,size);
    return TweenAnimationBuilder<double>(
      key:ValueKey(_rageEventKey),
      tween:Tween(begin:0,end:1),
      duration:(_reducedMotion||widget.preferences.dataSaverEnabled)?Duration.zero:const Duration(milliseconds:1900),
      curve:Curves.bounceOut,
      builder:(context,v,_)=>Stack(children:[
        Positioned(left:(anchor.dx-25).clamp(2.0,size.width-50),top:(-60+(anchor.dy-44+60)*v).clamp(-60.0,size.height-50),child:Transform.rotate(angle:(1-v)*-.8,child:Container(width:50,height:50,decoration:BoxDecoration(shape:BoxShape.circle,color:const Color(0xFF2B1C54),border:Border.all(color:OkeyXColors.cyan,width:2),boxShadow:const [BoxShadow(color:Color(0x8866E8FF),blurRadius:15)]),child:const Icon(Icons.smart_toy_rounded,color:OkeyXColors.cyan,size:28)))),
        if(v>.58)Positioned(left:(anchor.dx-70).clamp(2.0,size.width-140),top:(anchor.dy+17).clamp(2.0,size.height-27),width:140,child:Opacity(opacity:(1-v).clamp(.15,1),child:Container(padding:const EdgeInsets.symmetric(horizontal:7,vertical:4),decoration:BoxDecoration(color:const Color(0xE9191032),borderRadius:BorderRadius.circular(10),border:Border.all(color:OkeyXColors.cyan)),child:const Text('ROBOT KASKI İNDİ • BOT DEVİRDE',textAlign:TextAlign.center,style:TextStyle(fontSize:9,fontWeight:FontWeight.w900,color:OkeyXColors.cyan))))),
      ]),
    );
  });

  Widget _finishCelebration() {
    final flags = _map(_state['round_finish_flags']);
    final pair = flags['pair_finish'] == true;
    final joker = flags['joker_finish'] == true;
    final single = flags['single_turn_finish'] == true;
    final cancelled = '${_state['round_end_reason']}'.contains('cancel');
    // Eli bitiren: önce durumdaki winner_seat, yoksa sonuç kaydı / son el geçmişi.
    final history = _list(_state['round_history']);
    final winnerSeat = _integer(_state['winner_seat'], fallback: _integer(_map(_state['settlement'])['winner_seat'], fallback: history.isEmpty ? -1 : _integer(_map(history.last)['winner_seat'], fallback: -1)));
    final winner = _list(_state['players']).map(_map).firstWhere((p) => _integer(p['seat']) == winnerSeat, orElse: () => const <String,dynamic>{});
    final victoryFx = '${_map(winner['loadout'])['victory_fx'] ?? 'victory_fx_classic'}';
    final baseIcon = joker ? Icons.auto_awesome_rounded : pair ? Icons.looks_two_rounded : cancelled ? Icons.block_rounded : Icons.emoji_events_rounded;
    final icon = switch(victoryFx){
      'victory_fx_crown'=>Icons.workspace_premium_rounded,
      'victory_fx_ice'=>Icons.ac_unit_rounded,
      'victory_fx_ember'=>Icons.local_fire_department_rounded,
      'victory_fx_rose'=>Icons.local_florist_rounded,
      'victory_fx_neon'=>Icons.bolt_rounded,
      _=>baseIcon,
    };
    final name = '${winner['name'] ?? ''}'.trim();
    // Koltuk numarası kaysa da (yerine bot oynarken vb.) kazanan hesap bensem "KAZANDIN".
    final viewerWonRound = !cancelled && winnerSeat >= 0 && (winnerSeat == _viewerSeat || ('${winner['player_id'] ?? ''}'.isNotEmpty && '${winner['player_id']}' == widget.profile.userId));
    final text = cancelled
        ? 'EL İPTAL'
        : viewerWonRound
            ? (joker ? 'OKEY DARBESİ!' : pair ? 'ÇİFT BİTİRDİN!' : single ? 'TEK ELDE ŞOV!' : 'ELİ KAZANDIN!')
            : (name.isEmpty ? 'EL BİTTİ' : '$name KAZANDI');
    final ruleColor = cancelled
        ? const Color(0xFFB9B4C7)
        : viewerWonRound
            ? (joker ? const Color(0xFFFFD64D) : pair ? const Color(0xFF8BFFCB) : const Color(0xFFFF8B9D))
            : const Color(0xFF9AA3B8);
    final color = switch(victoryFx){
      'victory_fx_gold'=>const Color(0xFFFFC54D),
      'victory_fx_mint'=>const Color(0xFF74F1C2),
      'victory_fx_neon'=>const Color(0xFF66E8FF),
      'victory_fx_rose'=>const Color(0xFFFF8FB5),
      'victory_fx_ice'=>const Color(0xFFA7EEFF),
      'victory_fx_ember'=>const Color(0xFFFF8955),
      'victory_fx_crown'=>const Color(0xFFFFD76A),
      _=>ruleColor,
    };
    final reduced=_reducedMotion;
    return IgnorePointer(
      child: ColoredBox(
        color: const Color(0xA6040010),
        child: Stack(
          alignment: Alignment.center,
          children: [
            if((joker||pair||single)&&!cancelled&&!reduced)
              for(var ring=0;ring<3;ring++)
                TweenAnimationBuilder<double>(
                  key:ValueKey('shock-$_shownRoundKey-$ring'),
                  tween:Tween(begin:0,end:1),
                  duration:Duration(milliseconds:820+ring*190),
                  curve:Curves.easeOut,
                  builder:(context,v,_)=>Opacity(opacity:(1-v).clamp(0,1),child:Transform.scale(scale:.3+v*(1.45+ring*.30),child:Container(width:150,height:150,decoration:BoxDecoration(shape:BoxShape.circle,border:Border.all(color:color.withValues(alpha:.9),width:3-ring*.55),boxShadow:[BoxShadow(color:color.withValues(alpha:.25),blurRadius:18)])))),
                ),
            if((joker||pair||single)&&!cancelled&&!reduced)
              for(var i=0;i<8;i++)
                TweenAnimationBuilder<double>(
                  key:ValueKey('fly-tile-$_shownRoundKey-$i'),
                  tween:Tween(begin:0,end:1),
                  duration:Duration(milliseconds:850+(i%3)*150),
                  curve:Curves.easeOutCubic,
                  builder:(context,v,child){final a=(i/8)*math.pi*2;return Transform.translate(offset:Offset(math.cos(a)*185*v,math.sin(a)*105*v-46*v),child:Transform.rotate(angle:(i.isEven?1:-1)*v*4.5,child:Opacity(opacity:(1-v*.75).clamp(0,1),child:child)));},
                  child:Container(width:23,height:32,alignment:Alignment.center,decoration:BoxDecoration(color:const Color(0xFFFFFBEB),borderRadius:BorderRadius.circular(4),border:Border.all(color:color),boxShadow:const [BoxShadow(color:Colors.black54,blurRadius:4)]),child:Text('${(i%13)+1}',style:TextStyle(color:[const Color(0xFFD12C37),const Color(0xFF245FB4),const Color(0xFF141414),const Color(0xFFE09A16)][i%4],fontSize:11,fontWeight:FontWeight.w900))),
                ),
            // Kazananın mağazadan aldığı bitiş efekti (herkes görür).
            if(!cancelled && !reduced)
              Positioned.fill(child: CosmeticFx(key: ValueKey('vfx-$victoryFx-$_shownRoundKey'), kind: 'victory', id: victoryFx, duration: const Duration(milliseconds: 2400))),
            TweenAnimationBuilder<double>(
              key: ValueKey(_shownRoundKey),
              duration: reduced ? Duration.zero : const Duration(milliseconds: 720),
              tween: Tween(begin: 0, end: 1),
              curve: Curves.elasticOut,
              builder: (context, value, child) => Opacity(
                opacity: value.clamp(0, 1),
                child: Transform.scale(scale: .25 + (.75 * value), child: child),
              ),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 30, vertical: 18),
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: [color.withValues(alpha: .34), Colors.black87]),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: color, width: 2),
                  boxShadow: [BoxShadow(color: color.withValues(alpha: .45), blurRadius: 30)],
                ),
                child: Column(mainAxisSize:MainAxisSize.min,children:[
                  if(joker&&!cancelled)TweenAnimationBuilder<double>(tween:Tween(begin:-1,end:0),duration:reduced?Duration.zero:const Duration(milliseconds:560),curve:Curves.bounceOut,builder:(context,v,child)=>Transform.translate(offset:Offset(0,v*120),child:Transform.rotate(angle:v*.6,child:child)),child:Container(width:34,height:48,alignment:Alignment.center,decoration:BoxDecoration(color:const Color(0xFFFFFBEB),borderRadius:BorderRadius.circular(6),border:Border.all(color:color,width:2)),child:const Text('★',style:TextStyle(color:Color(0xFFE83945),fontSize:23,fontWeight:FontWeight.w900)))),
                  if(joker&&!cancelled)const SizedBox(height:7),
                  Row(mainAxisSize: MainAxisSize.min, children: [Icon(icon, color: color, size: 42),const SizedBox(width: 13),ConstrainedBox(constraints: const BoxConstraints(maxWidth: 280), child: Text(text, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: TextStyle(color: color,fontSize: viewerWonRound ? 25 : 22,fontWeight:FontWeight.w900,letterSpacing:1.1)))]),
                  if (!cancelled && name.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(viewerWonRound ? name : 'Kazanan: $name', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: Colors.white))),
                  if(joker&&!cancelled)const Padding(padding:EdgeInsets.only(top:4),child:Text('ŞOK DALGASI • TAŞLAR HAVADA',style:TextStyle(fontSize:9,color:Colors.white60,fontWeight:FontWeight.w900,letterSpacing:.8))),
                ]),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _musicKitAsset(String id)=>switch(id){
    'music_kit_anadolu'=>'music_kit_anadolu.ogg',
    'music_kit_retro'=>'music_kit_retro.ogg',
    'music_kit_tokyo'=>'music_kit_tokyo.ogg',
    'music_kit_istanbul'=>'music_kit_istanbul.ogg',
    'music_kit_ege'=>'music_kit_ege.ogg',
    'music_kit_bosphorus'=>'music_kit_bosphorus.ogg',
    'music_kit_arcade'=>'music_kit_arcade.ogg',
    'music_kit_sakura'=>'music_kit_sakura.ogg',
    'music_kit_finalboss'=>'music_kit_finalboss.ogg',
    'music_kit_karadeniz'||'music_kit_arabesk'||'music_kit_rumeli'||'music_kit_kahvehane'||'music_kit_lounge'||'music_kit_epic'||'music_kit_lofi'=>'$id.ogg',
    _=>'victory_soft.ogg'
  };
  void _playWinnerKit(){if(_state['match_finished']!=true)return;final key='${_state['room_id']}-${_state['round_index']}-${_state['winner_seat']}';if(_playedMusicKitRoundKey==key)return;_playedMusicKitRoundKey=key;final settlement=_map(_state['settlement']);final ws=_integer(settlement['winner_seat'],fallback:_integer(_state['winner_seat'],fallback:-1));if(ws<0||(ws!=_viewerSeat&&!widget.preferences.opponentMusicKits))return;final winner=_list(_state['players']).map(_map).firstWhere((x)=>_integer(x['seat'])==ws,orElse:()=>const<String,dynamic>{});final kit='${_map(winner['loadout'])['music_kit']??'music_kit_classic'}';unawaited(GameAudio.playMusicKit(_musicKitAsset(kit),enabled:widget.preferences.musicEnabled||widget.preferences.radioEnabled));}

  void _queueRoundResult() {
    final key =
        '${_state['room_id']}-${_state['round_index']}-${_state['round_end_reason']}';
    if (_shownRoundKey == key) return;
    _shownRoundKey = key;
    _playWinnerKit();
    final flags=_map(_state['round_finish_flags']);
    final cinematic=flags['joker_finish']==true||flags['pair_finish']==true||flags['single_turn_finish']==true;
    if(cinematic){
      unawaited(GameAudio.sfx('shockwave',enabled:_soundEnabled,volume:.94));
      Future<void>.delayed(const Duration(milliseconds:180),()=>unawaited(GameAudio.sfx('glass_break',enabled:_soundEnabled,volume:.74)));
    }
    if (_vibrationEnabled) {
      unawaited(Buzz.heavy());
    }
    final wait = _reducedMotion || widget.preferences.dataSaverEnabled
        ? const Duration(milliseconds: 80)
        : Duration(milliseconds:cinematic?980:420);
    Future<void>.delayed(wait, () {
      if (mounted && '${_state['phase']}' == 'finished') {
        unawaited(_showRoundResult());
      }
    });
  }

  Future<void> _showRoundResult() async {
    final players = _list(_state['players']).map(_map).toList();
    final scores = _map(_state['round_scores']);
    final totals = _map(_state['total_scores']);
    final breakdown = _map(_state['round_breakdown']);
    final finished = _state['match_finished'] == true;
    final flags = _map(_state['round_finish_flags']);
    final settlement = _map(_state['settlement']);
    final rankings = _list(settlement['rankings']).map(_map).toList();
    final viewerSeat = _integer(_state['viewer_seat']);
    final viewerSettlement = rankings.firstWhere(
      (row) => _integer(row['seat']) == viewerSeat,
      orElse: () => const <String, dynamic>{},
    );
    final viewerDelta = _integer(viewerSettlement['delta']);
    if (finished && settlement.isNotEmpty) {
      debugPrint('OKEYX_SETTLEMENT: room=${_state['room_id']} stake=${settlement['stake']} multiplier=${settlement['multiplier']} delta=$viewerDelta commission=${viewerSettlement['commission']} balance=${viewerSettlement['balance_after']}');
    }
    final viewerRank = _integer(viewerSettlement['rank'], fallback: 99);
    final winningSeats = _list(settlement['winner_seats']).map((e) => _integer(e)).toSet();
    // 101: maçta kimse açmadıysa masa ücretleri iade edilir (kazanan/kaybeden yok).
    final refunded = finished && const {'refund_nobody_opened', 'refund_tie'}.contains('${settlement['result_kind']}');
    // Maç sonu: altın alan herkes (Turbo'da 1. ve 2.) KAZANDIN görür; altın
    // kaybeden KAYBETTİN. Sonuç kaydı yoksa yalnız 1. kazanır.
    final cupResult = _map(_cup['result']);
    final viewerWon = finished && cupResult.isNotEmpty ? cupResult['passed'] == true : finished && !refunded && (viewerDelta > 0 || winningSeats.contains(viewerSeat) || (settlement.isEmpty && viewerRank <= 1));
    if (finished && !refunded) {
      unawaited(GameAudio.sfx(viewerWon ? 'win_match' : 'lose_match', enabled: _soundEnabled, volume: viewerWon ? .80 : .75));
      if (viewerWon && viewerDelta > 0) {
        Future<void>.delayed(const Duration(milliseconds: 650), () => unawaited(GameAudio.sfx('coin_shower', enabled: _soundEnabled, volume: .7)));
      }
    }

    final rows = <Map<String, dynamic>>[];
    if (rankings.isNotEmpty) {
      final sorted = List<Map<String, dynamic>>.from(rankings)
        ..sort((a, b) => _integer(a['rank']).compareTo(_integer(b['rank'])));
      for (final r in sorted) {
        final seat = _integer(r['seat']);
        final p = players.firstWhere((x) => _integer(x['seat']) == seat, orElse: () => const <String, dynamic>{});
        rows.add({
          'rank': _integer(r['rank']),
          'seat': seat,
          'name': r['name'] ?? p['name'] ?? 'Oyuncu',
          'remaining': _integer(r['remaining_points'], fallback: _integer(r['remaining'], fallback: _integer(_map(breakdown['$seat'])['remaining_points'], fallback: _integer(_map(breakdown['$seat'])['rack'])))),
          'remaining_count': _integer(r['remaining_tile_count'], fallback: _integer(_map(breakdown['$seat'])['remaining_tile_count'])),
          'round_score': _integer(scores['$seat']),
          'total': _integer(totals['$seat']),
          'delta': _integer(r['delta']),
          'note': _map(breakdown['$seat'])['note'] ?? '',
          'bd': _map(breakdown['$seat']),
          'opening_mode': p['opening_mode'],
          'opening_value': p['opening_mode'] == 'pairs' ? _integer(p['opening_pairs']) : _integer(p['opening_score']),
        });
      }
    } else {
      final temp = <Map<String, dynamic>>[];
      for (final p in players) {
        final seat = _integer(p['seat']);
        temp.add({
          'seat': seat,
          'name': p['name'] ?? 'Oyuncu',
          'remaining': _integer(_map(breakdown['$seat'])['remaining_points'], fallback: _integer(_map(breakdown['$seat'])['rack'])),
          'remaining_count': _integer(_map(breakdown['$seat'])['remaining_tile_count']),
          'round_score': _integer(scores['$seat']),
          'total': _integer(totals['$seat']),
          'delta': 0,
          'note': _map(breakdown['$seat'])['note'] ?? '',
          'bd': _map(breakdown['$seat']),
          'opening_mode': p['opening_mode'],
          'opening_value': p['opening_mode'] == 'pairs' ? _integer(p['opening_pairs']) : _integer(p['opening_score']),
        });
      }
      temp.sort((a, b) {
        final c = _integer(a['round_score']).compareTo(_integer(b['round_score']));
        return c != 0 ? c : _integer(a['remaining']).compareTo(_integer(b['remaining']));
      });
      for (var i = 0; i < temp.length; i++) {
        rows.add({...temp[i], 'rank': i + 1});
      }
    }
    // Eşitlik (kural B): sıralama puanı eşit olanlar elde kalan taş toplamına göre ayrılır.
    for (final r in rows) {
      r['tie'] = rows.where((o) => _integer(o['total']) == _integer(r['total'])).length > 1;
    }

    final winnerSeat = _integer(settlement['winner_seat'], fallback: _integer(_state['winner_seat'], fallback: -1));
    final winner = players.firstWhere((p) => _integer(p['seat']) == winnerSeat, orElse: () => const <String, dynamic>{});
    final title = _state['round_end_reason'] == 'four_pairs_cancelled'
        ? 'EL İPTAL EDİLDİ'
        : refunded
            ? ('${settlement['result_kind']}' == 'refund_tie' ? 'BERABERE • ÜCRETLER İADE' : 'KİMSE AÇMADI • ÜCRETLER İADE')
            : finished
            ? (viewerWon ? 'KAZANDIN!' : 'KAYBETTİN')
            : winner.isNotEmpty
                ? (winnerSeat == viewerSeat ? 'ELİ KAZANDIN!' : '${winner['name']} ELİ KAZANDI')
                : 'EL TAMAMLANDI';
    final finishTag = flags['joker_finish'] == true
        ? 'OKEYLE BİTİŞ'
        : flags['pair_finish'] == true
            ? 'ÇİFT BİTİŞ'
            : flags['single_turn_finish'] == true
                ? 'TEK ELDE BİTİŞ'
                : _state['round_end_reason'] == 'stock_empty'
                    ? 'DESTE TÜKENDİ • PUANLAR HESAPLANDI'
                    : 'NORMAL BİTİŞ';

    // El bitirme anı: kazananın avatarı ortada, kısa konfeti; sonra sonuç.
    if (winner.isNotEmpty && _state['round_end_reason'] == 'finish' && !_reducedFx) {
      setState(() => _roundBurst = (winner, winnerSeat == viewerSeat ? 'Eli sen bitirdin!' : 'Turun kazananı'));
      unawaited(GameAudio.sfx('game_go', enabled: _soundEnabled, volume: .7));
      await Future<void>.delayed(const Duration(milliseconds: 640));
      if (!mounted) return;
      setState(() => _roundBurst = null);
    }
    final nameOf = <int, String>{for (final p in players) _integer(p['seat']): '${p['name'] ?? 'Oyuncu'}'};
    final fun = finished
        ? funMatchStats(_list(_state['round_history']).map(_map).toList())
            .map((e) => (e.$2, e.$3, nameOf[e.$1] ?? 'Oyuncu', e.$4))
            .toList()
        : const <(String, String, String, String)>[];

    // Sonuç ekranında harf yerine oyuncunun fotoğrafı / avatarı / canlı karakteri.
    for (final r in rows) {
      final p = players.firstWhere((x) => _integer(x['seat'], fallback: -1) == _integer(r['seat'], fallback: -2), orElse: () => const <String, dynamic>{});
      if (p.isEmpty) continue;
      r['avatar_url'] = _avatarUrlOf(p);
      r['avatar_id'] = '${_map(p['loadout'])['avatar'] ?? ''}';
      r['frame_id'] = '${p['profile_frame'] ?? ''}';
    }
    _resultOpen = true;
    final choice = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _RoundResultDialog(
        funStats: fun,
        victoryFx: '${_map(winner['loadout'])['victory_fx'] ?? 'victory_fx_classic'}',
        title: title,
        finishTag: finishTag,
        cup: finished ? _cup : const {},
        ticketDrop: finished && _integer(_state['cup_ticket_drop']) > 0,
        rows: rows,
        matchFinished: finished,
        backToWaiting: finished && _state['quick_match'] != true && _state['practice'] != true,
        roundIndex: _integer(_state['round_index']),
        maxRounds: _integer(_state['max_rounds']),
        turbo: _state['turbo'] == true,
        // Çok elli turbo maçta ödeme bütün ellerin çarpanlarının toplamıyla yapılır.
        multiplier: (finished && _integer(settlement['multiplier']) > 0 ? _integer(settlement['multiplier']) : _integer(_state['multiplier'])).clamp(1, 999).toInt(),
        stake: _integer(_state['entry_fee']),
        variant: _state['variant'] == 'fold' ? 'Katlamalı' : 'Katlamasız',
        viewerSeat: viewerSeat,
        viewerCommission: _integer(viewerSettlement['commission']),
        viewerBalance: viewerSettlement['balance_after'] == null ? null : _integer(viewerSettlement['balance_after']),
      ),
    );
    _resultOpen = false;

    if (!mounted) return;
    if (!finished) {
      if (choice == 'next') {
        _shownRoundKey = null;
        // Sunucu 30 sn sonra yeni eli kendisi başlatır; başladıysa tekrar isteme.
        if ('${_state['phase']}' == 'finished') await _act('new_hand');
      } else {
        // Maç sürüyor: menüye dönmek masadan ayrılmaktır (uyarılı, ücretli).
        _shownRoundKey = null;
        await _requestLeaveTable();
      }
      return;
    }
    // MENÜ her zaman lobiye götürür (sahip bildirimi 20.12.2026: "param var,
    // menüye basıyorum altının yok diyor"). Altın kontrolü yalnız TEKRAR
    // OYNA / bekleme odası için yapılır.
    if (matchEndNeedsCoins(choice, _state, viewerSettlement['balance_after'] == null ? null : _integer(viewerSettlement['balance_after']))) {
      // Altını bu masada yeni maça yetmiyor: nedenini göster, seçimi oyuncuya bırak.
      _shownRoundKey = null;
      await _outOfCoins({..._state, if (viewerSettlement['balance_after'] != null) 'viewer_chips': viewerSettlement['balance_after']});
      return;
    }
    if (choice == 'rematch') {
      _shownRoundKey = null;
      await _requestRematch();
    } else {
      // Maç bitti, MENÜ: koltuğu sunucuda da bırak. Aksi halde oyuncu her
      // açılışta bu bekleme odasına geri çekiliyordu.
      try {
        await _api.leave();
      } catch (_) {}
      await _closeTable('lobby');
    }
  }

  Widget _settlementLine(String label, String value, {bool strong = false, bool? highlight}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            Expanded(child: Text(label, style: TextStyle(fontSize: strong ? 8.5 : 7.5, color: strong ? Colors.white : Colors.white54, fontWeight: strong ? FontWeight.w900 : FontWeight.w600))),
            Text(
              value,
              style: TextStyle(
                fontSize: strong ? 10 : 8,
                fontWeight: FontWeight.w900,
                color: highlight == null ? Colors.white : (highlight ? OkeyXColors.mint : OkeyXColors.danger),
              ),
            ),
          ],
        ),
      );

  String _formatNumber(int value) => _compactMoney(value);

  String _compactMoney(int value) => okxShort(value);
  String _money(int value) => '${value.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.')} altın';
  String _signedMoney(int value) => '${value >= 0 ? '+' : '-'}${_money(value.abs())}';

  /// Sağ üst menü: puan tablosu, masa ayarları, çıkış.
  Future<void> _showSideMenu() async {
    if (!mounted) return;
    final maxRounds = _integer(_state['max_rounds'], fallback: 1);
    final roundIndex = _integer(_state['round_index'], fallback: 1);
    final choice = await showGeneralDialog<String>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Menü',
      barrierColor: const Color(0x99000000),
      transitionDuration: const Duration(milliseconds: 220),
      transitionBuilder: (context, a, _, child) => SlideTransition(
        position: Tween(begin: const Offset(0, -.08), end: Offset.zero).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)),
        child: FadeTransition(opacity: a, child: child),
      ),
      pageBuilder: (context, _, __) => SafeArea(
        child: Align(
          alignment: Alignment.topRight,
          child: Padding(
            padding: const EdgeInsets.only(top: 54, right: 10),
            child: Material(
              color: Colors.transparent,
              child: Container(
                width: 260,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF281A4F), Color(0xFF160E2D)]),
                  border: Border.all(color: OkeyXColors.gold.withValues(alpha: .45)),
                  boxShadow: const [BoxShadow(color: Color(0xAA000000), blurRadius: 24, offset: Offset(0, 10))],
                ),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  _menuRow(context, 'score', Icons.leaderboard_rounded, 'PUAN TABLOSU', 'El $roundIndex / $maxRounds'),
                  _menuRow(context, 'settings', Icons.settings_rounded, 'MASA AYARLARI', 'Ses, titreşim, hediye, sohbet'),
                  if (_isOwner && !_isQuickMatch)
                    _menuRow(context, 'spectators', Icons.visibility_rounded, 'İZLEYİCİLER', '${_integer(_state['spectator_count'])} izleyici • ${_state['allow_spectators'] == true ? 'açık' : 'kapalı'}'),
                  _menuRow(context, 'leave', Icons.logout_rounded, 'MASADAN ÇIK', null, danger: true),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
    if (!mounted || choice == null) return;
    switch (choice) {
      case 'score':
        await _showScoreTable();
      case 'settings':
        await _showTableMenu();
      case 'spectators':
        await _showSpectatorSettings();
      case 'leave':
        await _requestLeaveTable();
    }
  }

  bool get _isOwner => _integer(_state['owner_seat']) == _viewerSeat;
  bool get _isQuickMatch => _state['quick_match'] == true;

  /// Masa sahibi: izlemeyi aç/kapat ve izleyici sohbetinin kimlere gideceği.
  /// Özel ve şifreli masalar varsayılan olarak izlemeye kapalıdır.
  Future<void> _showSpectatorSettings() async {
    var policy = const {'open', 'friends', 'closed'}.contains('${_state['spectate_policy']}') ? '${_state['spectate_policy']}' : (_state['allow_spectators'] == true ? 'open' : 'closed');
    var mode = '${_state['spectator_chat'] ?? 'all'}';
    // Yatay ekranda AlertDialog içerik ve düğmeleri üst üste bindiriyordu
    // (düğmeler basılmıyordu). Sabit başlık + kaydırılabilir gövde + sabit alt şerit.
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(builder: (c, setD) {
        final allow = policy != 'closed';
        Widget chatChoice(String id, String title, String sub, IconData icon, {bool forPolicy = false}) {
          final sel = forPolicy ? policy == id : mode == id;
          final enabled = forPolicy || allow;
          return Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: enabled ? () => setD(() => forPolicy ? policy = id : mode = id) : null,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                padding: const EdgeInsets.fromLTRB(10, 9, 10, 9),
                decoration: BoxDecoration(
                  color: sel && enabled ? OkeyXColors.gold.withValues(alpha: .14) : Colors.white.withValues(alpha: .03),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: sel && enabled ? OkeyXColors.gold.withValues(alpha: .75) : Colors.white12, width: sel ? 1.6 : 1),
                ),
                child: Opacity(
                  opacity: enabled ? 1 : .4,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    Icon(icon, size: 18, color: sel ? OkeyXColors.gold : OkeyXColors.muted),
                    const SizedBox(height: 4),
                    Text(title, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: sel ? OkeyXColors.gold : OkeyXColors.cream)),
                    Text(sub, maxLines: 2, style: const TextStyle(fontSize: 9.5, color: OkeyXColors.muted, height: 1.2)),
                  ]),
                ),
              ),
            ),
          );
        }
        return Dialog(
          backgroundColor: const Color(0xFF160E2D),
          insetPadding: const EdgeInsets.symmetric(horizontal: 40, vertical: 16),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: BorderSide(color: OkeyXColors.gold.withValues(alpha: .3))),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: 620, maxHeight: MediaQuery.sizeOf(c).height - 32),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 8, 4),
                child: Row(children: [
                  const Icon(Icons.visibility_rounded, color: OkeyXColors.gold, size: 20),
                  const SizedBox(width: 8),
                  const Expanded(child: Text('İzleyiciler', style: TextStyle(fontFamily: OkeyXFonts.serif, fontSize: 19, fontWeight: FontWeight.w800))),
                  Text('${_integer(_state['spectator_count'])} izleyici', style: const TextStyle(fontSize: 11, color: OkeyXColors.muted, fontWeight: FontWeight.w800)),
                  IconButton(onPressed: () => Navigator.pop(c, false), icon: const Icon(Icons.close_rounded, size: 19)),
                ]),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    const Text('KİM İZLEYEBİLİR', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: .8, color: OkeyXColors.gold)),
                    const SizedBox(height: 6),
                    Row(children: [
                      chatChoice('open', 'Herkes', 'Canlı listede görünür', Icons.public_rounded, forPolicy: true),
                      const SizedBox(width: 8),
                      chatChoice('friends', 'Arkadaşlar', 'Masadakilerin arkadaşları', Icons.people_alt_rounded, forPolicy: true),
                      const SizedBox(width: 8),
                      chatChoice('closed', 'Kimse', 'İzleyiciler çıkarılır', Icons.visibility_off_rounded, forPolicy: true),
                    ]),
                    const SizedBox(height: 4),
                    const Text('İzleyiciler elleri asla göremez; yalnız yere açılan perleri ve atılan taşları görür.', style: TextStyle(fontSize: 10, color: OkeyXColors.muted)),
                    const SizedBox(height: 10),
                    const Text('İZLEYİCİ SOHBETİ', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: .8, color: OkeyXColors.gold)),
                    const SizedBox(height: 6),
                    Row(children: [
                      chatChoice('all', 'Oyuncularla', 'İzleyiciler masadakilerle konuşur', Icons.forum_rounded),
                      const SizedBox(width: 8),
                      chatChoice('spectators', 'Kendi aralarında', 'Oyuncular görmez', Icons.groups_rounded),
                      const SizedBox(width: 8),
                      chatChoice('off', 'Kapalı', 'İzleyiciler yazamaz', Icons.speaker_notes_off_rounded),
                    ]),
                  ]),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 4, 18, 14),
                child: Row(children: [
                  Expanded(child: OkxButton.ghost(label: 'VAZGEÇ', height: 42, expand: true, onTap: () => Navigator.pop(c, false))),
                  const SizedBox(width: 10),
                  Expanded(child: OkxButton(label: 'KAYDET', icon: Icons.check_rounded, height: 42, expand: true, onTap: () => Navigator.pop(c, true))),
                ]),
              ),
            ]),
          ),
        );
      }),
    );
    if (ok != true || !mounted) return;
    try {
      final out = await _api.setSpectators(policy: policy, chatMode: mode);
      if (out['ok'] == true) {
        _receiveState(_map(out['state']));
        _tableNotice(switch (policy) { 'open' => 'Masa herkesin izlemesine açık.', 'friends' => 'Masayı yalnız arkadaşlar izleyebilir.', _ => 'Masa izlemeye kapatıldı; izleyiciler çıkarıldı.' });
      }
    } catch (_) {
      _tableNotice('İzleme ayarı kaydedilemedi.');
    }
  }

  Widget _menuRow(BuildContext ctx, String id, IconData icon, String title, String? sub, {bool danger = false}) => InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => Navigator.of(ctx).pop(id),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          child: Row(children: [
            Icon(icon, color: danger ? OkeyXColors.danger : OkeyXColors.gold, size: 22),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(title, style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13, letterSpacing: .4, color: danger ? OkeyXColors.danger : Colors.white)),
                if (sub != null) Text(sub, style: const TextStyle(fontSize: 10.5, color: Colors.white60, fontWeight: FontWeight.w600)),
              ]),
            ),
            const Icon(Icons.chevron_right_rounded, color: Colors.white38),
          ]),
        ),
      );

  /// El el puan tablosu (2 ve 3 elli maçlarda maçın gidişatı).
  Future<void> _showScoreTable() async {
    final history = _list(_state['round_history']).map(_map).where((h) => h['cancelled'] != true).toList();
    final totals = _map(_state['total_scores']);
    final maxRounds = _integer(_state['max_rounds'], fallback: 1);
    final players = [for (var seat = 0; seat < 4; seat++) _playerAtSeat(seat)];
    final paired = '${_state['team_mode'] ?? ''}' == 'paired';
    String nameOf(int seat) {
      final p = players[seat];
      final n = '${p['name'] ?? 'Oyuncu'}';
      return seat == _viewerSeat ? '$n (sen)' : n;
    }
    // Düşük puan iyidir (101'de ceza puanı): sıralama toplam puana göre artan.
    final order = [0, 1, 2, 3]..sort((a, b) => _integer(totals['$a']).compareTo(_integer(totals['$b'])));
    await showDialog<void>(
      context: context,
      barrierColor: const Color(0xCC05070D),
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 40, vertical: 16),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 640),
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF281A4F), Color(0xFF130D26)]),
            border: Border.all(color: OkeyXColors.gold.withValues(alpha: .5)),
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              const Icon(Icons.leaderboard_rounded, color: OkeyXColors.gold),
              const SizedBox(width: 8),
              Expanded(child: Text('PUAN TABLOSU • ${history.length} / $maxRounds EL', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15, letterSpacing: .6, color: Colors.white))),
              IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(Icons.close_rounded, color: Colors.white70)),
            ]),
            const SizedBox(height: 6),
            Flexible(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  headingRowHeight: 34,
                  dataRowMinHeight: 34,
                  dataRowMaxHeight: 40,
                  columnSpacing: 22,
                  headingTextStyle: const TextStyle(fontWeight: FontWeight.w900, fontSize: 11, color: OkeyXColors.gold, letterSpacing: .5),
                  dataTextStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: Colors.white),
                  columns: [
                    const DataColumn(label: Text('OYUNCU')),
                    for (var i = 0; i < maxRounds; i++) DataColumn(numeric: true, label: Text('${i + 1}. EL')),
                    const DataColumn(numeric: true, label: Text('TOPLAM')),
                  ],
                  rows: [
                    for (final seat in order)
                      DataRow(
                        color: WidgetStatePropertyAll(seat == _viewerSeat ? const Color(0x2254E2BE) : Colors.transparent),
                        cells: [
                          DataCell(Row(mainAxisSize: MainAxisSize.min, children: [
                            if (seat == order.first && history.isNotEmpty) const Padding(padding: EdgeInsets.only(right: 4), child: Text('👑')),
                            Text(nameOf(seat)),
                            if (paired) Text(seat % 2 == _viewerSeat % 2 ? '  • EŞİN' : '', style: const TextStyle(fontSize: 10, color: OkeyXColors.mint)),
                          ])),
                          for (var i = 0; i < maxRounds; i++)
                            DataCell(Text(i < history.length ? '${_integer(_map(history[i]['scores'])['$seat'])}' : '—', style: TextStyle(color: i < history.length && _integer(history[i]['winner_seat'], fallback: -1) == seat ? OkeyXColors.mint : Colors.white))),
                          DataCell(Text('${_integer(totals['$seat'])}', style: const TextStyle(fontFamily: OkeyXFonts.number, color: OkeyXColors.gold))),
                        ],
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 6),
            const Text('Düşük puan kazandırır. Yeşil: o eli bitiren.', style: TextStyle(fontSize: 10.5, color: Colors.white54, fontWeight: FontWeight.w600)),
          ]),
        ),
      ),
    );
  }

  Future<void> _showTableMenu() async {
    if (!mounted) return;
    final active = _state['started'] == true && '${_state['phase']}' != 'finished' && '${_state['phase']}' != 'waiting';
    final turbo = _state['turbo'] == true;
    final stake = _integer(_state['entry_fee']);
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setLocal) => Dialog(
          backgroundColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          insetPadding: const EdgeInsets.symmetric(horizontal: 48, vertical: 18),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 680,
              maxHeight: (MediaQuery.sizeOf(dialogContext).height - 20).clamp(300.0, 620.0),
            ),
            child: OkxPanel(
              radius: 24,
              padding: EdgeInsets.zero,
              child: SingleChildScrollView(
              physics: const ClampingScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Row(children: [
                  const OkxIconView(OkxIcon.gear, size: 34),
                  const SizedBox(width: 8),
                  const OkxRibbon('Oyun Menüsü', height: 36),
                  const SizedBox(width: 8),
                  const Expanded(child: Text('Ses, radyo ve masa ayarları', maxLines: 2, style: TextStyle(fontSize: 11, color: OkeyXColors.muted, fontWeight: FontWeight.w700))),
                  OkxCloseButton(onTap: () => Navigator.pop(dialogContext)),
                ]),
                const SizedBox(height: 7),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(colors: [Colors.white.withValues(alpha: .035), OkeyXColors.mint.withValues(alpha: .025)]),
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(color: Colors.white10),
                  ),
                  child: Row(children: [
                    Expanded(child: Text('${turbo ? 'Turbo ×${_integer(_state['multiplier']).clamp(1, 99)}' : 'Standart'} • ${_state['variant'] == 'fold' ? 'Katlamalı' : 'Katlamasız'} • ${_state['team_mode'] == 'paired' ? 'Eşli' : 'Tek'} • ${_assisted ? 'Yardımlı' : 'Yardımsız'}', style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800))),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                      decoration: BoxDecoration(color: OkeyXColors.gold.withValues(alpha: .10), borderRadius: BorderRadius.circular(9)),
                      child: Text('🟡 ${_formatNumber(stake)}', style: const TextStyle(fontSize: 10.5, color: OkeyXColors.gold, fontWeight: FontWeight.w900)),
                    ),
                  ]),
                ),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(child: _menuQuickTile(
                    _soundEnabled ? Icons.volume_up_rounded : Icons.volume_off_rounded,
                    'OYUN SESİ',
                    _soundEnabled ? 'Açık' : 'Kapalı',
                    () {
                      setState(() => _soundEnabled = !_soundEnabled);
                      setLocal(() {});
                      _notifyTablePreferences();
                    },
                  )),
                  const SizedBox(width: 6),
                  Expanded(child: _menuQuickTile(
                    _ambienceEnabled ? Icons.surround_sound_rounded : Icons.spatial_audio_off_rounded,
                    'MASA AMBİYANSI',
                    _ambienceEnabled ? 'Açık' : 'Kapalı',
                    () {
                      setState(() => _ambienceEnabled = !_ambienceEnabled);
                      setLocal(() {});
                      unawaited(_applyTableAudio());
                      _notifyTablePreferences();
                    },
                  )),
                  const SizedBox(width: 6),
                  Expanded(child: _menuQuickTile(
                    _radioEnabled ? Icons.graphic_eq_rounded : Icons.radio_rounded,
                    'OKEYX RADYO',
                    _radioEnabled ? 'Çalıyor' : 'Kapalı',
                    () {
                      Navigator.pop(dialogContext);
                      unawaited(_showTableRadioPicker());
                    },
                  )),
                  const SizedBox(width: 6),
                  Expanded(child: _menuQuickTile(
                    Icons.vibration_rounded,
                    'TİTREŞİM',
                    _vibrationEnabled ? 'Açık' : 'Kapalı',
                    () {
                      setState(() => _vibrationEnabled = !_vibrationEnabled);
                      setLocal(() {});
                      _notifyTablePreferences();
                    },
                  )),
                ]),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(child: _menuQuickTile(
                    Icons.animation_rounded,
                    'ANİMASYONLAR',
                    _reducedMotion ? 'Kapalı' : 'Açık',
                    () {
                      setState(() => _reducedMotionLocal = !_reducedMotion);
                      setLocal(() {});
                      _notifyTablePreferences();
                    },
                  )),
                  const SizedBox(width: 6),
                  Expanded(child: _menuQuickTile(
                    _voiceMicOn ? Icons.mic_rounded : Icons.mic_off_rounded,
                    'MİKROFON',
                    _voiceBusy ? 'Bağlanıyor…' : (_voiceMicOn ? 'Açık' : 'Kapalı'),
                    () async {
                      await _toggleVoice();
                      setLocal(() {});
                    },
                  )),
                ]),
                const SizedBox(height: 8),
                _voicePanel(setLocal),
                const SizedBox(height: 8),
                _menuVolumeSlider(
                  icon: Icons.graphic_eq_rounded,
                  label: 'Oyun sesleri',
                  value: _sfxVolume,
                  enabled: _soundEnabled,
                  onChanged: (v) { _setTableSfxVolume(v); setLocal(() {}); },
                  onChangeEnd: (_) => _notifyTablePreferences(),
                ),
                const SizedBox(height: 8),
                // Lobideki ayarların masada değiştirilebilen kısmı.
                Container(
                  padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                  decoration: BoxDecoration(color: Colors.white.withValues(alpha: .035), borderRadius: BorderRadius.circular(13), border: Border.all(color: Colors.white10)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('ISTAKA VE TAŞ BOYUTU', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w900, letterSpacing: .6, color: OkeyXColors.gold)),
                    const SizedBox(height: 6),
                    Row(children: [
                      for (final o in const [('small', 'Küçük'), ('medium', 'Orta'), ('normal', 'Büyük')]) ...[
                        Expanded(child: _menuChoice(o.$2, _rackSize == o.$1, () {
                          setState(() => _rackSize = o.$1);
                          setLocal(() {});
                          _notifyTablePreferences();
                        })),
                        if (o.$1 != 'normal') const SizedBox(width: 6),
                      ],
                    ]),
                    const SizedBox(height: 8),
                    Row(children: [
                      const Expanded(child: Text('Taş rakamları', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800))),
                      Expanded(child: _menuChoice('Normal', !_bigNumbersLocal, () { setState(() => _bigNumbersLocal = false); setLocal(() {}); _notifyTablePreferences(); })),
                      const SizedBox(width: 6),
                      Expanded(child: _menuChoice('İri', _bigNumbersLocal, () { setState(() => _bigNumbersLocal = true); setLocal(() {}); _notifyTablePreferences(); })),
                    ]),
                  ]),
                ),


                if (active && turbo) ...[
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                    decoration: BoxDecoration(color: OkeyXColors.gold.withValues(alpha: .07), borderRadius: BorderRadius.circular(10), border: Border.all(color: OkeyXColors.gold.withValues(alpha: .25))),
                    child: const Row(children: [
                      Icon(Icons.lock_rounded, color: OkeyXColors.gold, size: 14),
                      SizedBox(width: 6),
                      Expanded(child: Text('Turbo maç başladı. Maç bitene kadar gönüllü çıkış kapalı.', style: TextStyle(fontSize: 10.5, color: Colors.white70))),
                    ]),
                  ),
                ],
                const SizedBox(height: 9),
                Row(children: [
                  Expanded(child: FilledButton.tonal(onPressed: () => Navigator.pop(dialogContext), child: const Text('OYUNA DÖN'))),
                  const SizedBox(width: 8),
                  Expanded(child: FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: active && turbo ? const Color(0xFF322161) : OkeyXColors.danger),
                    onPressed: active && turbo ? null : () { Navigator.pop(dialogContext); unawaited(_requestLeaveTable()); },
                    icon: Icon(active && turbo ? Icons.lock_rounded : Icons.logout_rounded, size: 15),
                    label: Text(active && turbo ? 'ÇIKIŞ KİLİTLİ' : 'MASADAN AYRIL'),
                  )),
                ]),
              ]),
            ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _menuVolumeSlider({
    required IconData icon,
    required String label,
    required double value,
    required bool enabled,
    required ValueChanged<double> onChanged,
    required ValueChanged<double> onChangeEnd,
  }) => Container(
        padding: const EdgeInsets.fromLTRB(9, 2, 8, 2),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: .025),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.white10),
        ),
        child: Row(children: [
          Icon(icon, size: 15, color: enabled ? OkeyXColors.mint : Colors.white30),
          const SizedBox(width: 7),
          SizedBox(width: 88, child: Text(label, style: TextStyle(fontSize: 9, color: enabled ? Colors.white70 : Colors.white30, fontWeight: FontWeight.w900))),
          Expanded(
            child: Slider(
              value: value.clamp(0.0, 1.0).toDouble(),
              min: 0,
              max: 1,
              onChanged: enabled ? onChanged : null,
              onChangeEnd: enabled ? onChangeEnd : null,
            ),
          ),
          SizedBox(width: 34, child: Text('%${(value * 100).round()}', textAlign: TextAlign.right, style: TextStyle(fontSize: 9, color: enabled ? OkeyXColors.mint : Colors.white24, fontWeight: FontWeight.w900))),
        ]),
      );

  String _frameOf(Map<String, dynamic> player) {
    final f = '${player['profile_frame'] ?? _map(player['loadout'])['frame'] ?? ''}'.trim();
    return f.isEmpty || f == 'frame_none' ? '' : f;
  }

  Color _cosmeticAccent(String itemId, int vipLevel) {
    if (itemId.isEmpty && vipLevel <= 0) return Colors.white24;
    final explicit=switch(itemId){
      'frame_mint'=>OkeyXColors.mint,
      'frame_gold'=>OkeyXColors.gold,
      'frame_bosphorus'=>const Color(0xFF69D7EE),
      'frame_sakura'=>const Color(0xFFFF9FBE),
      'frame_neon'=>const Color(0xFF5AF2D7),
      'frame_royal'=>const Color(0xFFBAE0C9),
      'frame_ice'=>const Color(0xFFA5F0FF),
      'frame_ember'=>const Color(0xFFFF8B55),
      'frame_dragon'=>const Color(0xFFFF7059),
      'frame_veteran'=>const Color(0xFFFFD36C),
      'frame_founder'=>const Color(0xFFFFE18A),
      _=>null,
    };
    if(explicit!=null)return explicit;
    const palette = <Color>[Color(0xFFFFD76A), Color(0xFF62E9C0), Color(0xFF7EE8FF), Color(0xFFB0DBC1), Color(0xFFFF8FD8)];
    final seed = itemId.isNotEmpty ? itemId.codeUnits.fold<int>(0, (a, b) => a + b) : vipLevel;
    return palette[seed.abs() % palette.length];
  }

  Widget _menuChoice(String label, bool selected, VoidCallback onTap) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          height: 34,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? OkeyXColors.gold.withValues(alpha: .16) : Colors.white.withValues(alpha: .03),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: selected ? OkeyXColors.gold.withValues(alpha: .7) : Colors.white12),
          ),
          child: Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: selected ? OkeyXColors.gold : OkeyXColors.cream)),
        ),
      );

  /// Sesli sohbet durumu ve oyuncu başına susturma (madde 14). Susturma yalnız
  /// bu cihazda o oyuncunun sesini kapatır; diğerlerini etkilemez.
  Widget _voicePanel(StateSetter setLocal) {
    final others = _list(_state['players']).map(_map).where((p) {
      final pid = '${p['player_id'] ?? ''}';
      return pid.isNotEmpty && p['bot'] != true && _integer(p['seat'], fallback: -1) != _viewerSeat;
    }).toList();
    final voice = _voiceChat;
    final joined = voice?.joined == true;
    final relay = voice?.hasRelay == true;
    final status = !joined
        ? 'Sesli sohbete bağlı değilsin. Mikrofonu açınca bağlanırsın.'
        : relay
            ? 'Bağlı • mobil veride de çalışır (aracı sunucu hazır)'
            : 'Bağlı • aracı sunucu yok: mobil veride ses gitmeyebilir';
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(color: Colors.white.withValues(alpha: .035), borderRadius: BorderRadius.circular(13), border: Border.all(color: Colors.white10)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('SESLİ SOHBET', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w900, letterSpacing: .6, color: OkeyXColors.gold)),
        const SizedBox(height: 4),
        Row(children: [
          Icon(joined ? (relay ? Icons.check_circle_rounded : Icons.warning_amber_rounded) : Icons.headset_off_rounded, size: 15, color: joined ? (relay ? OkeyXColors.mint : const Color(0xFFFFB86B)) : Colors.white54),
          const SizedBox(width: 6),
          Expanded(child: Text(status, style: const TextStyle(fontSize: 10.5, color: Colors.white70, fontWeight: FontWeight.w700))),
        ]),
        if (others.isNotEmpty) ...[
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final p in others)
              Builder(builder: (context) {
                final pid = '${p['player_id']}';
                final name = '${p['name'] ?? 'Oyuncu'}';
                final muted = _voiceMutedPlayers.contains(pid);
                return FilterChip(
                  selected: muted,
                  showCheckmark: false,
                  avatar: Icon(muted ? Icons.volume_off_rounded : Icons.volume_up_rounded, size: 16, color: muted ? const Color(0xFFFF8A80) : OkeyXColors.mint),
                  label: Text(muted ? '$name • susturuldu' : name, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
                  onSelected: (_) async {
                    await _toggleVoiceMute(pid, name);
                    setLocal(() {});
                  },
                );
              }),
          ]),
        ],
      ]),
    );
  }

  Widget _menuQuickTile(IconData icon, String title, String value, VoidCallback onTap) => Material(
        color: Colors.white.withValues(alpha: .035),
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: Colors.white12)),
            child: Row(children: [Icon(icon, size: 16, color: Colors.white70), const SizedBox(width: 6), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title, style: const TextStyle(fontSize: 9, color: Colors.white54, fontWeight: FontWeight.w900)), Text(value, style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w900))]))]),
          ),
        ),
      );

  Future<void> _requestLeaveTable() async {
    final phase = '${_state['phase']}';
    final active = _state['started'] == true && phase != 'finished' && phase != 'waiting';
    final turbo = _state['turbo'] == true;
    final stake = _integer(_state['entry_fee']);
    if (_introActive) {
      await _leaveDuringIntro();
      return;
    }
    if (active && turbo) {
      _tableNotice('Turbo maçta masadan çıkılamaz. Uygulamayı kapatırsan yerine bot oynar; el bitince masadan çıkarılırsın ve maç sonucu hesabına yazılır.');
      unawaited(GameAudio.sfx('warning', enabled: _soundEnabled, volume: .52));
      return;
    }
    if (active) {
      final leave = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => OkxAlert(
          backgroundColor: const Color(0xFF1D1339),
          title: const Text('Masadan ayrıl?'),
          content: Text(_cup.isNotEmpty ? 'Kupa maçın sürüyor. Şimdi kalkarsan kupadan elenirsin; önceki turlarda kazandığın senindir.' : 'Maç devam ediyor. Ayrılırsan ${_compact(stake)} altın masa bedelini kaybedersin ve koltuğunu bot devralır.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('OYUNA DÖN')),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: OkeyXColors.danger),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('AYRIL'),
            ),
          ],
        ),
      );
      if (leave != true) return;
    }
    try {
      final out = await _api.leave();
      if (out['ok'] != true && '${out['code']}' == 'turbo_leave_locked') {
        _tableNotice('Turbo maç aktifken çıkış kilitli.');
        return;
      }
      if (out['ok'] != true && '${out['code']}' == 'leave_forfeit_insufficient_balance') {
        _tableNotice('Masa bedelini ödeyecek altının yok; maçı bitirmen gerekiyor.');
        return;
      }
    } catch (error) {
      // Ayrılma isteği sunucuya ulaşmadıysa oyuncu masada kalır; aksi halde
      // koltuk sahipsiz kalıp bota geçer ve oyuncu "atıldım" sanır.
      // Sunucu "zaten çıktın" diyorsa (koltuk anahtarı geçersiz / oda yok)
      // doğrudan lobiye geçilir (sahip bildirimi 24.12.2026: lobiye dön
      // diyince hata verip masada kalıyordu, oyuncular uygulamayı kapattı).
      if (active && !leaveErrorMeansAlreadyLeft('$error')) {
        _tableNotice('Ayrılma isteği gönderilemedi. Bağlantıyı kontrol edip tekrar dene.');
        return;
      }
    }
    await _closeTable('left');
  }

  bool _kickedShown = false;

  /// Masadan çıkarıldık: açık bir uyarı göster, sonra lobiye dön.
  Future<void> _onKicked(String code) async {
    if (_kickedShown || !mounted) return;
    _kickedShown = true;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xF51A1133),
        title: const Text('Masadan çıkarıldın', style: TextStyle(fontWeight: FontWeight.w900)),
        content: Text(_friendlyCode(code).isEmpty ? 'Masa sahibi seni masadan çıkardı.' : _friendlyCode(code)),
        actions: [TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('LOBİYE DÖN'))],
      ),
    );
    if (!mounted) return;
    await _closeTable('lobby');
  }

  bool _closingTable = false;

  Future<void> _closeTable([String? result]) async {
    if (_closingTable) return;
    _closingTable = true;
    try {
      await widget.onClose?.call();
    } catch (_) {}
    if (!mounted) return;
    // Üstte açık pencere (el sonu, menü, uyarı) varsa önce onlar kapanır;
    // eskiden pop yalnız pencereyi kapatıyor, oyuncu masada kalıyordu.
    final route = ModalRoute.of(context);
    final nav = Navigator.of(context);
    if (route != null && !route.isCurrent) nav.popUntil((r) => r == route);
    if (mounted) nav.pop(result);
  }

  GameTile _tile(Map<String, dynamic> json) {
    final id = '${json['id'] ?? 'tile'}';
    return GameTile(
      id: id,
      number: _integer(json['n']).clamp(1, 13).toInt(),
      colorIndex: switch ('${json['c']}') {
        'red' => 0,
        'blue' => 1,
        'black' => 2,
        'yellow' => 3,
        _ => 2,
      },
      isJoker: json['joker'] == true,
      isFakeJoker: json['fake'] == true,
      faceDown: json['face_down'] == true,
      useful: json['useful'] == true,
      turboStar: _state['turbo'] == true && json['star'] == true,
    );
  }

  String _friendlyCode(String raw) {
    final code = raw.replaceFirst('GameApiException: ', '');
    final key = code.split(':').first;
    // Bekleme odası durumları hata değildir; geri sayım zaten görünür.
    if (key == 'quick_match_waiting_for_players' || key == 'round_intro') return '';
    final messages = {
      'account_session_replaced': 'Hesabın başka bir cihazda açıldı. Bu cihazdaki oturum kapatıldı.',
      'below_opening_threshold': 'Açılış ${_integer(_state['min_opening_score'], fallback: 101)} puanın altında kaldı. +101 ceza.',
      'not_enough_pairs': 'Çift açmak için en az ${_integer(_state['min_opening_pairs'], fallback: 5)} çift gerekli. +101 ceza.',
      'must_use_left_tile_first':
          'Soldan aldığın taşı kullanmalı veya geri bırakmalısın.',
      'must_use_left_tile':
          'Önce KULLAN yazılı taşı işle. Başka taşa geçemezsin.',
      'no_new_series': 'Bu taşlarla yeni bir per kurulamadı.',
      'no_101_opening': 'Açılacak per bulunamadı.',
      'no_matching_pair': 'Bu taşın çifti yok.',
      'tile_does_not_replace_okey': 'Bu taş yerdeki okeyin yerine geçmiyor.',
      'no_opening_to_undo': 'Geri toplanacak açılış yok.',
      'hand_not_complete': 'El bitmedi. 14 taşın hepsi per ya da 7 çift olmalı.',
      'left_tile_must_be_in_opening':
          'Soldan alınan taş açılışta kullanılmalı.',
      'okey_needs_partner': 'Okeyi, çift yapmak istediğin taşın yanına koy; sonra çift alanına bırak.',
      'rematch_not_chosen': 'TEKRAR OYNA seçilmediği için masa sensiz devam etti.',
      'illegal_layoff': 'Bu taş o pere işlenemez, ıstakana geri döndü.',
      'must_keep_finish_tile': 'Bitmek için son taşı elde bırakıp atmalısın.',
      'must_discard_first': 'Eli 22 taşla başlattın; çekmeden bir taş at.',
      'not_your_turn': 'Sıra sende değil.',
      'chat_cooldown': 'Biraz yavaş 😄 Mesaj/reaksiyon için bir an bekle.',
      'gift_not_found': 'Bu masa reaksiyonu bulunamadı.',
      'round_intro': 'Yeni el hazırlanıyor.',
      'game_finished': 'Bu masa tamamlandı.',
      'room_not_found': 'Masa artık mevcut değil. Lobiye dönüp başka bir masaya katılabilirsin.',
      'host_only': 'Bu işlemi yalnızca masa sahibi yapabilir.',
      'empty_seats': 'Başlatmak için 4 koltuğun da dolu olması gerekiyor.',
      'players_not_ready': 'Herkes HAZIRIM demeden masa başlatılamaz.',
      'bad_room_password': 'Masa şifresi 3-24 karakter olmalı.',
      'seat_has_player': 'Bu koltukta zaten bir oyuncu var.',
      'invalid_seat': 'Bu koltuk seçilemiyor.',
      'room_player_insufficient_balance': 'Masadaki bir oyuncunun bakiyesi bu masa için yetersiz.',
      'turbo_leave_locked': 'Turbo masada el bitmeden ayrılamazsın.',
      'leave_forfeit_insufficient_balance': 'Ayrılma cezası için bakiyen yetersiz.',
      'manual_play_required': 'Yardımsız masada işlemeyi elle yap: taşı pere sürükle.',
      'player_kicked': 'Masa sahibi seni masadan çıkardı.',
      'message_rejected': 'Mesaj gönderilemedi. Daha nazik bir ifade dene.',
      'socket_action_failed': 'Hamle iletilemedi. Bağlantı yenileniyor, tekrar dene.',
      'state_invariant_error': 'Masa durumu yenilendi. Hamleni tekrar yapabilirsin.',
      'cannot_gift_self': 'Kendine hediye gönderemezsin.',
      'insufficient_coins': 'Bu işlem için yeterli altının yok.',
      'account_banned': 'Hesabın yönetim tarafından askıya alındı.',
      'invite_locked': 'Davet gönderme yetkin yönetim tarafından kapatıldı.',
      'gift_locked': 'Hediye gönderme yetkin yönetim tarafından kapatıldı.',
      'active_game_not_found': 'Aktif masa bulunamadı. Lobiye dön.',
      'SUPABASE_URL is not configured':
          'Backend Supabase bağlantısı yapılandırılmamış.',
      'invalid_token': 'Oturum doğrulanamadı. Uygulamaya yeniden giriş yap.',
      'not_enough_chips': 'Bu masa için gerekli minimum altına sahip değilsin. Daha düşük masa seç veya altın paketlerine göz at.',
      'insufficient_balance': 'Bu işlem için yeterli altının yok. Bakiyene uygun seçeneklere göz at.',
      'account_link_required': 'Arkadaş servisi bu oturumda hazır değil. Oturumu yenileyip tekrar dene.',
      'social_rpc_401': 'Arkadaş servisi oturumu doğrulayamadı. Girişini yenileyip tekrar dene.',
      'social_rpc_403': 'Arkadaş servisi bu işlem için izin vermedi. Oturumu yenileyip tekrar dene.',
      'social_service_unavailable': 'Arkadaş servisine ulaşılamadı. Bağlantıyı yenileyip tekrar dene.',
      'already_pending': 'Arkadaşlık isteğin zaten bekliyor.',
      'already_friends': 'Bu oyuncu zaten arkadaşın.',
      // Kural motorunun nedenleri (eskiden hepsi "İşlem tamamlanamadı" diye görünüyordu).
      'must_draw_first': 'Önce desteden ya da soldan taş çek.',
      'bad_phase': 'Şu an bu hamle yapılamaz; sıranı bekle ya da önce taş çek/at.',
      'must_open_first': 'Bunu yapmak için önce elini açmalısın.',
      'already_opened_use_add_pairs': 'Zaten açtın. Yeni çiftleri ÇİFT İŞLE ile ekle.',
      'wrong_opening_mode': 'Seri açtıysan çift, çift açtıysan seri açamazsın.',
      'pair_area_not_open': 'Çift alanı henüz açılmadı.',
      'pair_mismatch': 'Bu iki taş çift değil.',
      'no_new_pair': 'Eklenecek yeni çift bulunamadı.',
      'invalid_meld': 'Bu taşlar geçerli bir per oluşturmuyor.',
      'run_color_mismatch': 'Seri aynı renkten olmalı.',
      'run_not_consecutive': 'Seri ardışık sayılardan olmalı.',
      'run_duplicate_number': 'Seride aynı sayı iki kez olamaz.',
      'run_size': 'Seri en az 3 taş olmalı.',
      'set_duplicate_color': 'Aynı sayılı perde renkler farklı olmalı.',
      'set_number_mismatch': 'Aynı sayılı perde sayılar eşit olmalı.',
      'set_size': 'Aynı sayılı per 3 ya da 4 taş olmalı.',
      'duplicate_or_empty_groups': 'Seçilen gruplarda tekrar eden taş var.',
      'duplicate_tile_id': 'Aynı taş iki kez seçildi.',
      'tile_not_in_hand': 'Bu taş artık elinde değil; masa yenilendi.',
      'no_tile': 'Taş bulunamadı; masa yenilendi.',
      'one_tile': 'Bunun için tek taş seç.',
      'meld_not_found': 'Per bulunamadı; masa yenilendi.',
      'missing_tile_or_meld': 'Taşı bir pere bırak.',
      'layoff_tile_not_found': 'İşlenecek taş bulunamadı.',
      'no_okey_on_meld': 'Bu perde değiştirilecek okey yok.',
      'cannot_replace_okey_with_okey': 'Okeyi okeyle değiştiremezsin.',
      'no_layoff_to_undo': 'Geri alınacak işleme yok.',
      'cannot_undo_breaks_meld': 'Bu geri alma bir peri bozar.',
      'opening_changed_cannot_undo': 'Açılış değişti, geri alınamaz.',
      'no_pending_left_tile': 'Soldan alınmış taş yok.',
      'left_tile_already_used': 'Soldan aldığın taş zaten kullanıldı.',
      'left_tile_missing_from_hand': 'Soldan aldığın taş elinde görünmüyor; masa yenilendi.',
      'left_tile_must_be_used': 'Soldan aldığın taşı kullanmalısın.',
      'left_tile_must_be_used_after_open': 'Açtıktan sonra soldan aldığın taş geri bırakılamaz; bir pere ya da çifte işle.',
      'no_left_discard': 'Soldan alınacak taş yok.',
      'no_101_opening_with_left': 'Soldan aldığın taşla 101 açılış çıkmıyor.',
      'no_pair_opening_with_left': 'Soldan aldığın taşla çift açılış çıkmıyor.',
      'cannot_show_indicator': 'Göstergeyi yalnız ilk hamlende gösterebilirsin.',
      'finish_only_duz': 'Bu masada yalnız düz bitiş yapılabilir.',
      'finish_open_below_threshold': 'Bitirmek için açılış eşiğini geçmelisin.',
      'not_in_duz': 'Bu hamle yalnız Klasik Okey\'de geçerli.',
      'only_host_can_start': 'Masayı yalnız masa sahibi başlatabilir.',
      'already_started': 'Masa zaten başladı.',
      'match_not_started': 'Maç henüz başlamadı.',
      'round_not_finished': 'El henüz bitmedi.',
      'match_not_finished': 'Maç henüz bitmedi.',
      'too_many_actions': 'Çok hızlı hamle; bir an bekle.',
      'sync_rate_limited': 'Çok hızlı; bir an bekle.',
      'invalid_reconnect_token': 'Masa oturumu yenilendi. Tekrar dene.',
      'gift_cooldown': 'Biraz bekle, sonra yeni hediye gönderebilirsin.',
      'gift_too_fast': 'Çok hızlı hediye; bir an bekle.',
      'gifts_off': 'Bu oyuncu hediye almayı kapatmış.',
      'gifts_disabled': 'Bu masada hediyeler kapalı.',
      'gifts_locked': 'Hediye gönderme yetkin kapalı.',
      'chat_disabled': 'Bu masada sohbet kapalı.',
      'account_muted': 'Sohbetin geçici olarak kapatıldı.',
      'message_too_long': 'Mesaj çok uzun.',
      'chat_spam_detected': 'Aynı mesajı tekrar tekrar gönderme.',
      'chat_link_not_allowed': 'Sohbette bağlantı paylaşılamaz.',
      'room_full': 'Masa dolu.',
      'room_already_started': 'Masa başladı; izleyici olarak girebilirsin.',
      'seat_not_free': 'Bu koltuk dolu.',
      'waiting_only': 'Bu ayar yalnız oyun başlamadan değiştirilebilir.',
      'settings_waiting_only': 'Masa ayarları yalnız oyun başlamadan değişir.',
      'rule_error': 'Bu hamle kurallara uymuyor.',
      'unknown_action': 'Uygulaman eski olabilir; GÜNCELLE\'ye bas.',
    };
    final lower = key.toLowerCase();
    if (lower.contains('socketexception') || lower.contains('timeout') || lower.contains('connection')) return 'Bağlantı zayıf. Masa yeniden bağlanıyor…';
    // Bilinmeyen kodda kısa kod gösterilir: bildirildiğinde hangi hata olduğu anlaşılsın.
    final shortKey = key.length > 32 ? key.substring(0, 32) : key;
    return messages[key] ?? 'İşlem şu an tamamlanamadı. Lütfen tekrar dene. (kod: $shortKey)';
  }

  String _compact(int value) => _compactMoney(value);

  Map<String, dynamic> _map(dynamic value) =>
      value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};
  List<dynamic> _list(dynamic value) =>
      value is List ? value : const <dynamic>[];
  int _integer(dynamic value, {int fallback = 0}) =>
      value is num ? value.toInt() : int.tryParse('$value') ?? fallback;
}


class _DealInTile extends StatefulWidget {
  final int delayMs;
  final Widget child;

  const _DealInTile({super.key, required this.delayMs, required this.child});

  @override
  State<_DealInTile> createState() => _DealInTileState();
}

class _DealInTileState extends State<_DealInTile> with SingleTickerProviderStateMixin {
  // Tek denetleyici + geçiş widget'ları: kare başına yeniden kurulum yok,
  // taş görseli RepaintBoundary'de önbellekli kalır (dağıtım "kaymak" gibi).
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 180));
  late final Animation<double> _fade = CurvedAnimation(parent: _c, curve: const Interval(0, .7, curve: Curves.easeOut));
  late final Animation<Offset> _slide = Tween(begin: const Offset(0, -.55), end: Offset.zero).animate(CurvedAnimation(parent: _c, curve: Curves.easeOutBack));
  Timer? _timer;
  Timer? _safety;

  @override
  void initState() {
    super.initState();
    _timer = Timer(Duration(milliseconds: widget.delayMs), () {
      if (mounted) _c.forward();
    });
    // Güvenlik: animasyon herhangi bir nedenle oynamazsa taş yine de görünür.
    _safety = Timer(Duration(milliseconds: widget.delayMs + 900), () {
      if (mounted && _c.value < 1) _c.value = 1;
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _safety?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
        opacity: _fade,
        child: SlideTransition(position: _slide, child: RepaintBoundary(child: widget.child)),
      );
}

/// Yalnız görsel test (golden) için: el/maç sonu ekranını masa olmadan çizer.
@visibleForTesting
Widget debugRoundResultDialog({
  required String title,
  required List<Map<String, dynamic>> rows,
  required bool matchFinished,
  bool turbo = false,
  int multiplier = 1,
  int stake = 1000,
  int viewerSeat = 0,
  int roundIndex = 1,
  int maxRounds = 3,
  int? viewerBalance,
  String finishTag = 'NORMAL BİTİŞ',
}) =>
    _RoundResultDialog(
      title: title,
      finishTag: finishTag,
      rows: rows,
      matchFinished: matchFinished,
      roundIndex: roundIndex,
      maxRounds: maxRounds,
      turbo: turbo,
      multiplier: multiplier,
      stake: stake,
      variant: 'Katlamasız',
      viewerSeat: viewerSeat,
      viewerCommission: 0,
      viewerBalance: viewerBalance,
    );

/// Maçtan düşen kupa bileti: sonuç ekranında küçük altın şerit.
class _TicketDrop extends StatelessWidget {
  const _TicketDrop();

  @override
  Widget build(BuildContext context) => Center(
        child: Container(
          padding: const EdgeInsets.fromLTRB(8, 3, 13, 3),
          decoration: BoxDecoration(color: const Color(0x40FFD23A), borderRadius: BorderRadius.circular(999), border: Border.all(color: const Color(0xAAFFD23A))),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Image.asset('assets/okx/road/ticket.webp', height: 30),
            const SizedBox(width: 7),
            const Text('Bir Boğaz Kupası bileti buldun!', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w900, color: Color(0xFFFFE7A0))),
          ]),
        ),
      );
}

class _RoundResultDialog extends StatefulWidget {
  final String title;
  final String finishTag;
  /// Boğaz Kupası maçı: tur ve oyuncunun sonucu (`result`).
  final Map<String, dynamic> cup;
  /// Bu maçtan kupa bileti düştü.
  final bool ticketDrop;
  final List<Map<String, dynamic>> rows;
  final bool matchFinished;
  /// Özel masa: maç sonu bekleme odasına dönülür (herkes HAZIRIM der).
  final bool backToWaiting;
  final int roundIndex;
  final int maxRounds;
  final bool turbo;
  final int multiplier;
  final int stake;
  final String variant;
  final int viewerSeat;
  final int viewerCommission;
  final int? viewerBalance;
  /// Kazananın kuşandığı bitiş efekti (mağaza).
  final String victoryFx;
  /// Maç sonu eğlenceli etiketler: (emoji, başlık, oyuncu, açıklama).
  final List<(String, String, String, String)> funStats;

  const _RoundResultDialog({
    this.victoryFx = 'victory_fx_classic',
    this.funStats = const <(String, String, String, String)>[],
    this.cup = const {},
    this.ticketDrop = false,
    required this.title,
    required this.finishTag,
    required this.rows,
    required this.matchFinished,
    this.backToWaiting = false,
    required this.roundIndex,
    required this.maxRounds,
    required this.turbo,
    required this.multiplier,
    required this.stake,
    required this.variant,
    required this.viewerSeat,
    required this.viewerCommission,
    required this.viewerBalance,
  });

  @override
  State<_RoundResultDialog> createState() => _RoundResultDialogState();
}

class _RoundResultDialogState extends State<_RoundResultDialog> {
  /// Sonuç satırının açıklaması: yazılan el puanı ve nedeni (kalan taş adedi yok).
  /// Açmayan 202 (elden bitişte 404), açan elde kalan (çift ×2), bitiren −202/−404.
  String _scoreReason(Map<String, dynamic> row) {
    final bd = row['bd'] is Map ? Map<String, dynamic>.from(row['bd'] as Map) : const <String, dynamic>{};
    if (bd.isEmpty) return '';
    int n(dynamic v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;
    final base = n(bd['base']);
    final penalty = n(bd['penalty']);
    final okey = n(bd['okey_points']);
    final parts = <String>[];
    if (bd['duz'] == true) {
      if (bd['finisher'] == true) {
        parts.add('Bitirdi');
      } else if (bd['stock_empty'] == true && base == 0) {
        parts.add('Deste bitti');
      } else if (base > 0) {
        parts.add('Rakip bitirdi: $base');
      }
    } else if (bd['finisher'] == true) {
      parts.add('${bd['elden_finish'] == true ? 'Elden bitti' : 'Bitirdi'}: $base');
    } else if (bd['partner'] == true) {
      parts.add('Eşi bitirdi: 0');
    } else if (bd['opened'] != true) {
      parts.add('Açmadı: $base');
    } else if (bd['opening_mode'] == 'pairs') {
      final natural = ((base - okey) / 2).round();
      parts.add(okey > 0 ? 'Elde kalan: $natural ×2 + okey $okey = $base' : 'Elde kalan: $natural ×2 = $base');
    } else {
      parts.add('Elde kalan: $base');
    }
    if (penalty > 0) {
      // Cezanın nedeni yazılır: "Okeyin alındı +101", "İşler taş attı +101"…
      final reasons = bd['penalty_reasons'] is List ? (bd['penalty_reasons'] as List).whereType<Map>().toList() : const <Map>[];
      if (reasons.isEmpty) {
        parts.add('ceza +$penalty');
      } else {
        final grouped = <String, int>{};
        for (final r in reasons) {
          final label = '${r['label'] ?? 'Ceza'}';
          grouped[label] = (grouped[label] ?? 0) + n(r['amount']);
        }
        for (final e in grouped.entries) {
          parts.add('${e.key} +${e.value}');
        }
      }
    }
    if (row['tie'] == true && bd['finisher'] != true) parts.add('Eşitlikte elde kalan: ${n(row['remaining'])}');
    return parts.join(' • ');
  }

  late int _left = 6;
  Timer? _timer;
  final GlobalKey _shareCardKey=GlobalKey();
  bool _sharing=false;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if(_sharing)return;
      if (_left <= 1) {
        _timer?.cancel();
        Navigator.of(context).pop(widget.matchFinished ? (widget.backToWaiting ? 'rematch' : 'menu') : 'next');
      } else {
        setState(() => _left--);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  static int _i(dynamic value) => value is num ? value.toInt() : int.tryParse('$value') ?? 0;
  static String _fmt(int value) => okxShort(value);
  static String _delta(int value) => '${value >= 0 ? '+' : '-'}${_fmt(value.abs())}';

  Future<void> _shareResult() async {
    if(_sharing)return;
    setState(()=>_sharing=true);
    try{
      await Future<void>.delayed(const Duration(milliseconds:40));
      final boundary=_shareCardKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if(boundary==null)return;
      final image=await boundary.toImage(pixelRatio:2.4);
      final data=await image.toByteData(format:ui.ImageByteFormat.png);
      if(data==null)return;
      final bytes=data.buffer.asUint8List();
      final shareText='${widget.title} • ${widget.finishTag} • OkeyX 101';
      if(Platform.isAndroid){
        final file=File('${Directory.systemTemp.path}${Platform.pathSeparator}okeyx-mac-sonucu-${DateTime.now().millisecondsSinceEpoch}.png');
        await file.writeAsBytes(bytes, flush:true);
        const channel=MethodChannel('com.senshilabs.okeyx_mobile/share');
        await channel.invokeMethod<void>('shareImage', <String,dynamic>{
          'path':file.path,
          'text':shareText,
          'chooserTitle':'OkeyX maç sonucunu paylaş',
        });
      }else{
        // Android dışındaki yerel testlerde paylaşım özelliği build'i bloklamasın.
        // Platforma özel paylaşım kanalı eklendiğinde aynı kart kullanılabilir.
        debugPrint('OkeyX share card hazır: $shareText (${bytes.length} bytes)');
      }
    }catch(e){
      debugPrint('OKEYX_SHARE_FAIL $e');
      if(mounted){
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('Paylaşım açılamadı, tekrar dene.')));
      }
    }finally{if(mounted)setState(()=>_sharing=false);}
  }

  @override
  Widget build(BuildContext context) {
    final mine = widget.rows.firstWhere(
      (r) => _i(r['seat']) == widget.viewerSeat,
      orElse: () => const <String, dynamic>{},
    );
    final cupResult = widget.cup['result'] is Map ? Map<String, dynamic>.from(widget.cup['result'] as Map) : const <String, dynamic>{};
    final cupPassed = cupResult['passed'] == true;
    final viewerDelta = cupResult.isNotEmpty ? _i(cupResult['coins']) : _i(mine['delta']);
    final myRank = _i(mine['rank']);
    final top = widget.rows.firstWhere((r) => _i(r['rank']) == 1, orElse: () => const <String, dynamic>{});
    // Eşli oyunda birinci gelen eşinse yine "Kazandın"; tekli oyunda yalnızca birinci kazanır.
    final teamWon = mine['team'] != null && top['team'] != null && '${mine['team']}' == '${top['team']}';
    final firstPlace = myRank <= 1 || teamWon;
    // Maç sonunda altın alan (Turbo'da 2. de) kazanmış sayılır.
    final won = cupResult.isNotEmpty ? cupPassed : widget.title.contains('KAZANDIN') && (!widget.matchFinished || firstPlace || viewerDelta > 0);
    final placed = !won && widget.matchFinished && myRank > 1 && viewerDelta > 0;
    final lost = !won && !placed && (widget.title.contains('KAYBETTİN') || (widget.matchFinished && viewerDelta < 0));
    final heroRow = won ? mine : (widget.rows.isNotEmpty ? widget.rows.first : mine);
    final heroName = '${heroRow['name'] ?? 'Oyuncu'}';
    final balance = widget.viewerBalance;
    final showCoins = widget.matchFinished && viewerDelta > 0 && balance != null;
    final titleText = cupResult.isNotEmpty
        ? (cupResult['champion'] == true ? 'Kupa senin!' : cupPassed ? '${cupResult['next']}desin!' : 'Bu turda elendin')
        : won
        ? 'Kazandın!'
        : placed
            ? '$myRank. oldun'
            : lost
            ? 'Bu sefer olmadı'
            : _titleCase(widget.title);
    return Dialog.fullscreen(
      backgroundColor: Colors.transparent,
      child: OkxRoom(
        child: SafeArea(
          child: LayoutBuilder(builder: (context, c) {
            final compact = c.maxHeight < 430;
            final wide = c.maxWidth > c.maxHeight * 1.12;
            return Stack(children: [
              Positioned.fill(
                child: IgnorePointer(
                  child: Align(
                    alignment: const Alignment(0, -1.1),
                    child: CustomPaint(size: Size(c.maxWidth, c.maxHeight * .9), painter: _RaysPainter(alpha: won ? .16 : .07)),
                  ),
                ),
              ),
              if (widget.victoryFx.isNotEmpty && widget.victoryFx != 'victory_fx_classic')
                Positioned.fill(child: CosmeticFx(kind: 'victory', id: widget.victoryFx, duration: const Duration(milliseconds: 3200))),
              Positioned.fill(
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(16, compact ? 6 : 16, 16, 12),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 980),
                      child: RepaintBoundary(
                        key: _shareCardKey,
                        child: wide
                            ? _landscapeResult(won: won, lost: lost, compact: compact, heroName: heroName, heroRow: heroRow, titleText: titleText, viewerDelta: viewerDelta, mine: mine)
                            : Column(mainAxisSize: MainAxisSize.min, children: [
                          SizedBox(
                            width: compact ? 120 : 150,
                            height: compact ? 96 : 120,
                            child: Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
                              if (won) Positioned.fill(child: OkxArt(OkxAssets.laurel, fit: BoxFit.contain, placeholder: const SizedBox.shrink())),
                              _resultAvatar(heroRow, heroName, compact ? 54 : 70, highlight: won, mood: CharMood.celebrate),
                              if (won) Positioned(top: -10, child: OkxArt(OkxAssets.sqPrivate, width: 46, height: 36, placeholder: const Icon(Icons.workspace_premium_rounded, size: 26, color: OkeyXColors.gold))),
                            ]),
                          ),
                          if (won) const OkxRibbon('Kazanan', height: 34),
                          SizedBox(height: compact ? 8 : 12),
                          ShaderMask(
                            shaderCallback: (r) => LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: lost ? const [Color(0xFFF4EAD2), Color(0xFF9AC7AC)] : const [Color(0xFFFFF0B8), Color(0xFFE3A740), Color(0xFFA8661C)],
                            ).createShader(r),
                            child: Text(titleText, textAlign: TextAlign.center, style: TextStyle(fontFamily: OkeyXFonts.serif, fontWeight: FontWeight.w700, fontSize: compact ? 30 : 40, height: 1.1, color: Colors.white)),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${widget.finishTag} • ${widget.matchFinished ? 'MAÇ SONU' : 'EL'} ${widget.roundIndex}/${widget.maxRounds}${widget.turbo ? ' • TURBO ×${widget.multiplier}' : ''}'.toUpperCase(),
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, letterSpacing: 1.8, color: OkeyXColors.cream),
                          ),
                          if (widget.matchFinished && mine.isNotEmpty && (widget.cup.isEmpty || viewerDelta > 0)) ...[
                            const SizedBox(height: 6),
                            Row(mainAxisSize: MainAxisSize.min, children: [
                              OkxCoin(size: compact ? 22 : 28),
                              const SizedBox(width: 8),
                              TweenAnimationBuilder<double>(
                                tween: Tween(begin: 0, end: viewerDelta.toDouble()),
                                duration: const Duration(milliseconds: 1100),
                                curve: Curves.easeOutCubic,
                                builder: (context, v, _) => Text(
                                  '${v >= 0 ? '+' : '-'}${okxFormat(v.round().abs())}',
                                  style: TextStyle(fontFamily: OkeyXFonts.number, fontSize: compact ? 24 : 30, color: viewerDelta >= 0 ? const Color(0xFFFFE3A0) : OkeyXColors.danger),
                                ),
                              ),
                            ]),
                          ],
                          SizedBox(height: compact ? 10 : 16),
                          Column(children: [for (final row in widget.rows) _resultRow(row, compact)]),
                          if (widget.matchFinished && widget.funStats.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Wrap(alignment: WrapAlignment.center, spacing: 6, runSpacing: 6, children: [
                              for (final f in widget.funStats)
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: const Color(0x33FFD23A),
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(color: const Color(0x88FFD23A)),
                                  ),
                                  child: Text('${f.$1} ${f.$2}: ${f.$3} • ${f.$4}', style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: Color(0xFFFFE7A0))),
                                ),
                            ]),
                          ],
                          if (widget.ticketDrop) const Padding(padding: EdgeInsets.only(top: 8), child: _TicketDrop()),
                          if (widget.matchFinished && widget.viewerCommission > 0) ...[
                            const SizedBox(height: 6),
                            Text('Masa ${_fmt(widget.stake)} • komisyon ${_fmt(widget.viewerCommission)}', style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: OkeyXColors.muted)),
                          ],
                          SizedBox(height: compact ? 10 : 16),
                          Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [
                            if (widget.cup.isEmpty) OkxButton.red(label: 'MENÜ', icon: Icons.home_rounded, height: 42, onTap: () => Navigator.of(context).pop('menu')),
                            OkxButton.ghost(label: 'PAYLAŞ', icon: _sharing ? Icons.hourglass_top_rounded : Icons.ios_share_rounded, height: 42, onTap: _sharing ? null : () => unawaited(_shareResult())),
                            if (widget.cup.isNotEmpty) OkxButton(label: 'KUPAYA DÖN $_left', icon: Icons.emoji_events_rounded, height: 42, style: OkxButtonStyle.green, onTap: () => Navigator.of(context).pop('menu')) else OkxButton(
                              label: widget.matchFinished ? (widget.backToWaiting ? 'BEKLEME ODASI $_left' : 'TEKRAR OYNA $_left') : 'SONRAKİ EL $_left',
                              icon: Icons.replay_rounded,
                              height: 42,
                              style: widget.matchFinished ? OkxButtonStyle.green : OkxButtonStyle.brass,
                              onTap: () => Navigator.of(context).pop(widget.matchFinished ? 'rematch' : 'next'),
                            ),
                          ]),
                        ]),
                      ),
                    ),
                  ),
                ),
              ),
              if (balance != null && widget.matchFinished)
                Positioned(
                  // Yatay ekranda sağ üstte skor tablosunun üstüne biniyordu;
                  // sol sütunun boş üst köşesine alındı.
                  right: wide ? null : 14,
                  left: wide ? 14 : null,
                  top: 10,
                  child: OkxLeather(
                    radius: 999,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                    borderColor: OkeyXColors.gold.withValues(alpha: .6),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      const OkxCoin(size: 18),
                      const SizedBox(width: 8),
                      TweenAnimationBuilder<double>(
                        tween: Tween(begin: (balance - (showCoins ? viewerDelta : 0)).toDouble(), end: balance.toDouble()),
                        duration: const Duration(milliseconds: 1300),
                        curve: const Interval(.45, 1, curve: Curves.easeOutCubic),
                        builder: (context, v, _) => Text(okxFormat(v.round()), style: const TextStyle(fontFamily: OkeyXFonts.number, fontSize: 15, color: OkeyXColors.cream)),
                      ),
                    ]),
                  ),
                ),
              if (won && widget.matchFinished) const Positioned.fill(child: IgnorePointer(child: OkxCoinRain(count: 30, duration: Duration(milliseconds: 2800)))),
              if (won)
                for (var i = 0; i < 42; i++)
                  TweenAnimationBuilder<double>(
                    key: ValueKey('result-confetti-${widget.roundIndex}-$i'),
                    tween: Tween(begin: 0, end: 1),
                    duration: Duration(milliseconds: 1900 + (i % 7) * 260),
                    curve: Interval((i % 6) * .05, 1, curve: Curves.easeIn),
                    builder: (context, v, child) => Positioned(
                      left: (c.maxWidth * ((i * 37 % 97) / 100) + math.sin(v * math.pi * 3 + i) * 22).clamp(0.0, c.maxWidth - 12).toDouble(),
                      top: -24 + (c.maxHeight + 48) * v,
                      child: IgnorePointer(child: Opacity(opacity: v > .85 ? ((1 - v) / .15).clamp(0.0, 1.0).toDouble() : 1, child: Transform.rotate(angle: v * (i.isEven ? 9 : -9), child: child))),
                    ),
                    child: Container(
                      width: 6 + (i % 3) * 2.0,
                      height: 10 + (i % 4) * 2.0,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(1.5),
                        color: const [Color(0xFFFFD15C), Color(0xFF3CCF8E), Color(0xFFFFE36B), Color(0xFFE85A4F), Color(0xFF5BC0EB), Color(0xFFFFFFFF)][i % 6],
                      ),
                    ),
                  ),
              if (showCoins)
                for (var i = 0; i < 9; i++)
                  TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: 1),
                    duration: Duration(milliseconds: 900 + i * 70),
                    curve: Interval((i * .05).clamp(0.0, .5), 1, curve: Curves.easeInOutCubic),
                    builder: (context, v, child) {
                      final from = Offset(c.maxWidth / 2 - 30 + (i % 3) * 18, compact ? 150 : 200);
                      final to = wide ? const Offset(60, 24) : Offset(c.maxWidth - 120, 24);
                      final p = Offset.lerp(from, to, v)!;
                      final lift = math.sin(v * math.pi) * (60 + i * 6);
                      return Positioned(
                        left: p.dx,
                        top: p.dy - lift,
                        child: Opacity(opacity: v < .05 || v > .97 ? 0 : 1, child: child),
                      );
                    },
                    child: const IgnorePointer(child: OkxCoin(size: 22)),
                  ),
            ]);
          }),
        ),
      ),
    );
  }

  Widget _landscapeResult({required bool won, required bool lost, required bool compact, required String heroName, required Map<String, dynamic> heroRow, required String titleText, required int viewerDelta, required Map<String, dynamic> mine}) {
    final finishLine = '${widget.finishTag} • ${widget.matchFinished ? 'MAÇ SONU' : 'EL'} ${widget.roundIndex}/${widget.maxRounds}${widget.turbo ? ' • TURBO ×${widget.multiplier}' : ''}'.toUpperCase();
    return Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
      Expanded(flex: 4, child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 18, 8),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          // Royal Night: kazanana defne çelengi, taç ve kurdele.
          SizedBox(
            width: compact ? 120 : 150,
            height: compact ? 92 : 118,
            child: Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
              if (won) Positioned.fill(child: OkxArt(OkxAssets.laurel, fit: BoxFit.contain, placeholder: const SizedBox.shrink())),
              _resultAvatar(heroRow, heroName, compact ? 54 : 70, highlight: won, mood: CharMood.celebrate),
              if (won) Positioned(top: -12, child: OkxArt(OkxAssets.sqPrivate, width: compact ? 40 : 50, height: compact ? 32 : 40, placeholder: const Icon(Icons.workspace_premium_rounded, size: 28, color: OkeyXColors.gold))),
            ]),
          ),
          if (won) ...[const SizedBox(height: 2), const OkxRibbon('Kazanan', height: 34)],
          const SizedBox(height: 8),
          ShaderMask(shaderCallback: (r) => LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: lost ? const [Color(0xFFF4EAD2), Color(0xFF9AC7AC)] : const [Color(0xFFFFF0B8), Color(0xFFE3A740), Color(0xFFA8661C)]).createShader(r), child: Text(titleText, textAlign: TextAlign.center, style: TextStyle(fontFamily: OkeyXFonts.serif, fontWeight: FontWeight.w700, fontSize: compact ? 27 : 38, height: 1.05, color: Colors.white))),
          const SizedBox(height: 7),
          Text(finishLine, textAlign: TextAlign.center, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, letterSpacing: 1.1, color: OkeyXColors.cream)),
          if (widget.matchFinished && mine.isNotEmpty && (widget.cup.isEmpty || viewerDelta > 0)) ...[
            const SizedBox(height: 12),
            Row(mainAxisSize: MainAxisSize.min, children: [
              OkxCoin(size: 24), const SizedBox(width: 8),
              TweenAnimationBuilder<double>(tween: Tween(begin: 0, end: viewerDelta.toDouble()), duration: const Duration(milliseconds: 1400), curve: Curves.easeOutCubic, builder: (context, v, _) => Text('${v >= 0 ? '+' : '-'}${okxFormat(v.round().abs())}', style: TextStyle(fontFamily: OkeyXFonts.number, fontSize: 25, color: viewerDelta >= 0 ? const Color(0xFFFFE3A0) : OkeyXColors.danger))),
            ]),
          ],
        ]),
      )),
      Container(width: 1, height: 250, color: OkeyXColors.gold.withValues(alpha: .22)),
      const SizedBox(width: 14),
      Expanded(flex: 6, child: Padding(
        padding: const EdgeInsets.fromLTRB(0, 8, 10, 8),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Column(children: [for (final row in widget.rows) _resultRow(row, compact)]),
          if (widget.matchFinished && widget.viewerCommission > 0) ...[
            const SizedBox(height: 7),
            Text('Masa ${_fmt(widget.stake)} • komisyon ${_fmt(widget.viewerCommission)}', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: OkeyXColors.muted)),
          ],
          if (widget.ticketDrop) const Padding(padding: EdgeInsets.only(top: 9), child: _TicketDrop()),
          const SizedBox(height: 14),
          Row(children: [
            if (widget.cup.isEmpty) ...[Expanded(flex: 3, child: OkxButton.red(label: 'MENÜ', icon: Icons.home_rounded, height: 44, onTap: () => Navigator.of(context).pop('menu'))),
            const SizedBox(width: 7)],
            Expanded(flex: 3, child: OkxButton.ghost(label: 'PAYLAŞ', icon: _sharing ? Icons.hourglass_top_rounded : Icons.ios_share_rounded, height: 44, onTap: _sharing ? null : () => unawaited(_shareResult()))),
            const SizedBox(width: 7),
            if (widget.cup.isNotEmpty) Expanded(flex: 4, child: OkxButton(label: 'KUPAYA DÖN $_left', icon: Icons.emoji_events_rounded, height: 44, style: OkxButtonStyle.green, onTap: () => Navigator.of(context).pop('menu'))) else Expanded(flex: 4, child: OkxButton(label: widget.matchFinished ? (widget.backToWaiting ? 'BEKLEME ODASI $_left' : 'TEKRAR OYNA $_left') : 'SONRAKİ EL $_left', icon: Icons.replay_rounded, height: 44, style: widget.matchFinished ? OkxButtonStyle.green : OkxButtonStyle.brass, onTap: () => Navigator.of(context).pop(widget.matchFinished ? 'rematch' : 'next'))),
          ]),
        ]),
      )),
    ]);
  }

  static String _titleCase(String s) {
    final lower = s.toLowerCase().replaceAll('i̇', 'i');
    return lower.isEmpty ? s : lower.substring(0, 1).toUpperCase() + lower.substring(1);
  }

  static const _medals = <int, List<Color>>{
    1: [Color(0xFFFFF1A8), Color(0xFFFFC531), Color(0xFFB27412)],
    2: [Color(0xFFF4F6FA), Color(0xFFBFC6D3), Color(0xFF7D8696)],
    3: [Color(0xFFFFD2A6), Color(0xFFD08A4E), Color(0xFF8A4F22)],
  };

  /// Sonuç ekranı avatarı: canlı karakter (kazanan kutlar, kaybeden üzülür),
  /// paket avatarı, fotoğraf ve profil çerçevesi; hiçbiri yoksa baş harf.
  Widget _resultAvatar(Map<String, dynamic> row, String name, double size, {bool highlight = false, CharMood mood = CharMood.idle}) {
    final id = '${row['avatar_id'] ?? ''}';
    final url = row['avatar_url'] is String ? row['avatar_url'] as String : null;
    final frame = '${row['frame_id'] ?? ''}';
    if (isLiveCharacter(id)) {
      return OkxAvatar(name: name, size: size, highlight: highlight, child: LiveCharacter(id: id, size: size, mood: mood, moodKey: 'result'));
    }
    if (frame.isNotEmpty && frame != 'null' && !highlight) {
      return OkxFramedAvatar(name: name, imageUrl: url, avatarId: id, frameId: frame, size: size);
    }
    return OkxAvatar(name: name, imageUrl: url, avatarId: id, size: size, highlight: highlight);
  }

  /// Sıralama satırı: madalyalı kart, sırayla sağdan kayarak gelir; birinci parlar.
  Widget _resultRow(Map<String, dynamic> row, bool compact) {
    final rank = _i(row['rank']);
    final delta = _i(row['delta']);
    final mine = _i(row['seat']) == widget.viewerSeat;
    final name = '${row['name'] ?? 'Oyuncu'}';
    final round = _i(row['round_score']);
    final total = _i(row['total']);
    final medal = _medals[rank];
    final valueColor = widget.matchFinished
        ? (delta >= 0 ? OkeyXColors.mint : OkeyXColors.danger)
        : (round <= 0 ? OkeyXColors.mint : (round > 150 ? OkeyXColors.danger : OkeyXColors.cream));
    final order = (rank - 1).clamp(0, 3);
    final card = Container(
      margin: EdgeInsets.symmetric(vertical: compact ? 2.5 : 3.5),
      padding: const EdgeInsets.all(1.6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: rank == 1 ? okxGoldRim : null,
        color: rank == 1 ? null : (mine ? const Color(0x66FFD278) : const Color(0x22FFFFFF)),
        boxShadow: [if (rank == 1) const BoxShadow(color: Color(0x66FFC24A), blurRadius: 16), const BoxShadow(color: Color(0x55000000), blurRadius: 6, offset: Offset(0, 3))],
      ),
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 10, vertical: compact ? 4 : 7),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14.4),
          gradient: LinearGradient(colors: rank == 1 ? const [Color(0xFF4A2A10), Color(0xFF2A1660)] : mine ? const [Color(0xFF3A2A60), Color(0xFF221448)] : const [Color(0xFF2A1A55), Color(0xFF170C38)]),
        ),
        child: Row(children: [
          // Madalya
          Container(
            width: compact ? 28 : 32,
            height: compact ? 28 : 32,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: medal == null ? null : LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: medal),
              color: medal == null ? const Color(0x33FFFFFF) : null,
              boxShadow: medal == null ? null : [BoxShadow(color: medal[1].withValues(alpha: .5), blurRadius: 8)],
            ),
            child: Text('$rank', style: TextStyle(fontFamily: OkeyXFonts.number, fontSize: compact ? 14 : 16, color: medal == null ? Colors.white70 : const Color(0xFF2A1A05))),
          ),
          const SizedBox(width: 8),
          _resultAvatar(row, name, compact ? 30 : 38, highlight: rank == 1, mood: rank == 1 ? CharMood.celebrate : (widget.matchFinished && delta < 0 ? CharMood.sad : CharMood.happy)),
          const SizedBox(width: 9),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Flexible(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: compact ? 13 : 15, fontWeight: FontWeight.w900, color: rank == 1 ? const Color(0xFFFFE9B0) : OkeyXColors.cream))),
                if (rank == 1) Container(margin: const EdgeInsets.only(left: 6), padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1), decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), gradient: const LinearGradient(colors: [Color(0xFFFFE08A), Color(0xFFE0A43A)])), child: const Text('KAZANAN', style: TextStyle(fontSize: 9, fontWeight: FontWeight.w900, color: Color(0xFF2A1A05)))),
                if (mine) Container(margin: const EdgeInsets.only(left: 6), padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1), decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), color: OkeyXColors.gold), child: const Text('SEN', style: TextStyle(fontSize: 9, fontWeight: FontWeight.w900, color: Color(0xFF2A1A05)))),
              ]),
              Text(_scoreReason(row), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: OkeyXColors.muted)),
            ]),
          ),
          const SizedBox(width: 8),
          Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
            Text(widget.cup.isNotEmpty ? (rank > _i(widget.cup['pass']) ? 'Elendi' : widget.cup['final'] == true ? 'Şampiyon' : 'Geçti') : widget.matchFinished ? _delta(delta) : '$total', style: TextStyle(fontFamily: OkeyXFonts.number, fontSize: compact ? 15 : 17, color: widget.cup.isNotEmpty ? (rank > _i(widget.cup['pass']) ? OkeyXColors.muted : OkeyXColors.mint) : valueColor)),
            Text('El $round', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: OkeyXColors.muted)),
          ]),
        ]),
      ),
    );
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 280 + order * 70),
      curve: Interval((order * 70) / (280 + order * 70), 1, curve: Curves.easeOutBack),
      builder: (context, v, child) => Opacity(opacity: v.clamp(0.0, 1.0), child: Transform.translate(offset: Offset(80 * (1 - v), 0), child: child)),
      child: card,
    );
  }
}

class _UsefulDiscardPulse extends StatefulWidget {
  final Widget child;
  const _UsefulDiscardPulse({required this.child});
  @override State<_UsefulDiscardPulse> createState()=>_UsefulDiscardPulseState();
}
class _UsefulDiscardPulseState extends State<_UsefulDiscardPulse> with SingleTickerProviderStateMixin{
  late final AnimationController c;
  @override void initState(){super.initState();c=AnimationController(vsync:this,duration:const Duration(milliseconds:850))..repeat(reverse:true);}
  @override void dispose(){c.dispose();super.dispose();}
  @override Widget build(BuildContext context) => RepaintBoundary(child: _paintIsolated(context));

  // Sürekli oynayan animasyon kendi katmanında çizilir: her karede
  // bütün ekran değil yalnız bu parça boyanır (kasma/geç dokunma).
  Widget _paintIsolated(BuildContext context)=>AnimatedBuilder(animation:c,builder:(_,child)=>Transform.scale(scale:1+(c.value*.035),child:Opacity(opacity:.92+(c.value*.08),child:child)),child:widget.child);
}

class _TableLoadingTiles extends StatefulWidget {
  const _TableLoadingTiles();
  @override State<_TableLoadingTiles> createState()=>_TableLoadingTilesState();
}
class _TableLoadingTilesState extends State<_TableLoadingTiles> with SingleTickerProviderStateMixin{
  late final AnimationController c;
  @override void initState(){super.initState();c=AnimationController(vsync:this,duration:const Duration(milliseconds:1150))..repeat();}
  @override void dispose(){c.dispose();super.dispose();}
  @override Widget build(BuildContext context) => RepaintBoundary(child: _paintIsolated(context));

  // Sürekli oynayan animasyon kendi katmanında çizilir: her karede
  // bütün ekran değil yalnız bu parça boyanır (kasma/geç dokunma).
  Widget _paintIsolated(BuildContext context)=>AnimatedBuilder(animation:c,builder:(_,__)=>Row(mainAxisSize:MainAxisSize.min,children:[for(var i=0;i<3;i++) Padding(padding:const EdgeInsets.symmetric(horizontal:4),child:Transform.translate(offset:Offset(0,-5*math.sin((c.value*math.pi*2)+(i*.9))),child:Container(width:34,height:48,alignment:Alignment.center,decoration:BoxDecoration(gradient:const LinearGradient(colors:[Color(0xFFFFFEF7),Color(0xFFE8DAC7)]),borderRadius:BorderRadius.circular(7),border:Border.all(color:OkeyXColors.gold.withValues(alpha:.65)),boxShadow:[BoxShadow(color:OkeyXColors.cyan.withValues(alpha:.15),blurRadius:9)]),child:Text('${i+1}',style:TextStyle(fontSize:17,fontWeight:FontWeight.w900,color:[const Color(0xFFD32929),const Color(0xFF236FCE),const Color(0xFFC99414)][i])))))]));
}

class _TableGrid extends StatelessWidget {
  const _TableGrid();

  @override
  Widget build(BuildContext context) => CustomPaint(painter: _GridPainter());
}

class _GridPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: .07)
      ..strokeWidth = 1;
    const step = 32.0;
    for (double x = step; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
    for (double y = step; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _GiftArt extends StatelessWidget {
  final String kind;
  final double size;
  const _GiftArt({required this.kind, required this.size});

  @override
  Widget build(BuildContext context) {
    final def = _giftByIdOrName(kind, kind);
    if (def != null) {
      return SizedBox.square(
        dimension: size,
        child: DecoratedBox(
          decoration: const BoxDecoration(shape: BoxShape.circle),
          child: GiftArtIcon(def.id, size: size),
        ),
      );
    }
    return SizedBox.square(
      dimension: size,
      child: DecoratedBox(
        decoration: const BoxDecoration(),
        child: CustomPaint(painter: _GiftPainter(kind)),
      ),
    );
  }
}

class _GiftPainter extends CustomPainter {
  final String kind;
  const _GiftPainter(this.kind);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final c = Offset(w / 2, h / 2);
    final outline = Paint()
      ..color = const Color(0xFFF4E9D2)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.2, w * .055).toDouble()
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final mint = Paint()..color = OkeyXColors.mint;
    final gold = Paint()..color = OkeyXColors.gold;
    final red = Paint()..color = const Color(0xFFE84D5B);
    final blue = Paint()..color = const Color(0xFF4DA3E8);
    final dark = Paint()..color = const Color(0xFF182D23);

    void sparkle(Offset p, double r, Paint paint) {
      canvas.drawCircle(p, r, paint);
      canvas.drawLine(Offset(p.dx - r * 1.8, p.dy), Offset(p.dx + r * 1.8, p.dy), outline..strokeWidth = math.max(1, r * .55).toDouble());
      canvas.drawLine(Offset(p.dx, p.dy - r * 1.8), Offset(p.dx, p.dy + r * 1.8), outline);
    }

    final k = kind.toLowerCase();
    if (k.contains('çay') || k == 'tea') {
      final glass = Path()
        ..moveTo(w * .30, h * .30)
        ..lineTo(w * .70, h * .30)
        ..lineTo(w * .62, h * .76)
        ..lineTo(w * .38, h * .76)
        ..close();
      canvas.drawPath(glass, Paint()..color = const Color(0xFFB44425));
      canvas.drawPath(glass, outline);
      canvas.drawLine(Offset(w * .30, h * .82), Offset(w * .70, h * .82), outline);
      for (final x in [.42, .58]) {
        final steam = Path()
          ..moveTo(w * x, h * .26)
          ..cubicTo(w * (x - .05), h * .18, w * (x + .05), h * .13, w * x, h * .07);
        canvas.drawPath(steam, outline..color = Colors.white70);
      }
      return;
    }
    if (k.contains('kahve') || k == 'coffee') {
      final cup = RRect.fromRectAndRadius(Rect.fromLTWH(w * .22, h * .34, w * .48, h * .34), Radius.circular(w * .08));
      canvas.drawRRect(cup, Paint()..color = const Color(0xFFF5E6C8));
      canvas.drawRRect(cup, outline..color = const Color(0xFF7B4A2E));
      canvas.drawCircle(Offset(w * .73, h * .48), w * .11, outline);
      canvas.drawLine(Offset(w * .18, h * .76), Offset(w * .78, h * .76), outline);
      final steam = Path()
        ..moveTo(w * .40, h * .31)
        ..cubicTo(w * .31, h * .23, w * .49, h * .18, w * .40, h * .09)
        ..moveTo(w * .55, h * .31)
        ..cubicTo(w * .46, h * .23, w * .64, h * .18, w * .55, h * .09);
      canvas.drawPath(steam, outline..color = Colors.white70);
      return;
    }
    if (k.contains('nazar')) {
      canvas.drawCircle(c, w * .39, blue);
      canvas.drawCircle(c, w * .27, Paint()..color = Colors.white);
      canvas.drawCircle(c, w * .16, Paint()..color = const Color(0xFF184A9D));
      canvas.drawCircle(c, w * .075, dark);
      return;
    }
    if (k.contains('gül') || k == 'rose') {
      canvas.drawLine(Offset(w * .50, h * .46), Offset(w * .45, h * .90), Paint()..color = const Color(0xFF4FA668)..strokeWidth = w * .08..strokeCap = StrokeCap.round);
      canvas.drawOval(Rect.fromCenter(center: Offset(w * .35, h * .70), width: w * .25, height: h * .13), Paint()..color = const Color(0xFF4FA668));
      for (var i = 0; i < 6; i++) {
        final a = i * math.pi / 3;
        canvas.drawCircle(Offset(w * .50 + math.cos(a) * w * .13, h * .31 + math.sin(a) * h * .10), w * .14, red);
      }
      canvas.drawCircle(Offset(w * .50, h * .31), w * .12, Paint()..color = const Color(0xFFC82F46));
      return;
    }
    if (k.contains('simit')) {
      canvas.drawCircle(c, w * .34, Paint()..color = const Color(0xFFD5913A));
      canvas.drawCircle(c, w * .17, dark);
      for (var i = 0; i < 12; i++) {
        final a = i * math.pi * 2 / 12;
        canvas.drawCircle(Offset(c.dx + math.cos(a) * w * .27, c.dy + math.sin(a) * w * .27), w * .025, Paint()..color = const Color(0xFFF3DCA7));
      }
      return;
    }
    if (k.contains('pasta') || k == 'cake') {
      final body = RRect.fromRectAndRadius(Rect.fromLTWH(w * .18, h * .43, w * .64, h * .34), Radius.circular(w * .06));
      canvas.drawRRect(body, Paint()..color = const Color(0xFFFFD0D8));
      canvas.drawRRect(body, outline..color = const Color(0xFF7D4150));
      canvas.drawRect(Rect.fromLTWH(w * .24, h * .35, w * .52, h * .13), Paint()..color = const Color(0xFFF7F0E8));
      canvas.drawRect(Rect.fromLTWH(w * .47, h * .18, w * .06, h * .18), gold);
      final flame = Path()..moveTo(w*.50,h*.06)..quadraticBezierTo(w*.60,h*.16,w*.50,h*.19)..quadraticBezierTo(w*.40,h*.16,w*.50,h*.06)..close();
      canvas.drawPath(flame, red);
      return;
    }
    if (k.contains('kupa') || k == 'trophy') {
      final bowl = Path()
        ..moveTo(w * .28, h * .18)
        ..lineTo(w * .72, h * .18)
        ..quadraticBezierTo(w * .68, h * .55, w * .50, h * .57)
        ..quadraticBezierTo(w * .32, h * .55, w * .28, h * .18)
        ..close();
      canvas.drawPath(bowl, gold);
      canvas.drawLine(Offset(w * .50, h * .55), Offset(w * .50, h * .78), Paint()..color = OkeyXColors.gold..strokeWidth = w*.09);
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(w*.31,h*.76,w*.38,h*.12), Radius.circular(w*.03)), gold);
      canvas.drawArc(Rect.fromLTWH(w*.12,h*.22,w*.26,h*.28), math.pi*.55, math.pi*1.05, false, outline..color=OkeyXColors.gold);
      canvas.drawArc(Rect.fromLTWH(w*.62,h*.22,w*.26,h*.28), -math.pi*.60, math.pi*1.05, false, outline);
      return;
    }
    if (k.contains('havai') || k.contains('firework')) {
      for (var j = 0; j < 3; j++) {
        final center = [Offset(w*.34,h*.42), Offset(w*.67,h*.34), Offset(w*.55,h*.69)][j];
        final paint = [gold,mint,red][j];
        for (var i = 0; i < 8; i++) {
          final a = i * math.pi / 4;
          final p1 = Offset(center.dx + math.cos(a) * w*.08, center.dy + math.sin(a) * w*.08);
          final p2 = Offset(center.dx + math.cos(a) * w*.24, center.dy + math.sin(a) * w*.24);
          canvas.drawLine(p1,p2,Paint()..color=paint.color..strokeWidth=math.max(1.1,w*.035).toDouble()..strokeCap=StrokeCap.round);
        }
        sparkle(center, w*.025, paint);
      }
      return;
    }
    if (k.contains('domates') || k == 'tomato') {
      canvas.drawCircle(Offset(w * .50, h * .58), w * .32, Paint()..color = const Color(0xFFE23B30));
      canvas.drawCircle(Offset(w * .39, h * .47), w * .08, Paint()..color = Colors.white.withValues(alpha: .38));
      final leaf = Paint()..color = const Color(0xFF3E9B4F);
      for (var i = 0; i < 5; i++) {
        final a = -math.pi / 2 + (i - 2) * .75;
        canvas.drawOval(Rect.fromCenter(center: Offset(w * .50 + math.cos(a) * w * .13, h * .31 + math.sin(a) * h * .06), width: w * .20, height: h * .08), leaf);
      }
      return;
    }
    if (k.contains('yumurta') || k == 'egg') {
      final eggRect = Rect.fromCenter(center: Offset(w * .50, h * .55), width: w * .50, height: h * .68);
      canvas.drawOval(eggRect, Paint()..color = const Color(0xFFFFF3D6));
      canvas.drawOval(eggRect, Paint()..color = const Color(0xFFD9BE86)..style = PaintingStyle.stroke..strokeWidth = math.max(1.0, w * .035).toDouble());
      canvas.drawOval(Rect.fromCenter(center: Offset(w * .40, h * .42), width: w * .10, height: h * .16), Paint()..color = Colors.white.withValues(alpha: .7));
      return;
    }
    if (k.contains('kalp') || k == 'heart') {
      final heart = Path()
        ..moveTo(w * .50, h * .84)
        ..cubicTo(w * .04, h * .52, w * .16, h * .14, w * .50, h * .38)
        ..cubicTo(w * .84, h * .14, w * .96, h * .52, w * .50, h * .84)
        ..close();
      canvas.drawPath(heart, Paint()..color = const Color(0xFFE63E62));
      canvas.drawCircle(Offset(w * .34, h * .40), w * .06, Paint()..color = Colors.white.withValues(alpha: .5));
      return;
    }
    if (k.contains('ateş') || k == 'fire') {
      final flame = Path()
        ..moveTo(w * .50, h * .08)
        ..cubicTo(w * .82, h * .38, w * .90, h * .62, w * .67, h * .85)
        ..cubicTo(w * .58, h * .94, w * .42, h * .94, w * .33, h * .85)
        ..cubicTo(w * .10, h * .62, w * .30, h * .40, w * .50, h * .08)
        ..close();
      canvas.drawPath(flame, Paint()..color = const Color(0xFFFF6A1F));
      final inner = Path()
        ..moveTo(w * .50, h * .40)
        ..cubicTo(w * .68, h * .58, w * .70, h * .72, w * .58, h * .84)
        ..cubicTo(w * .52, h * .89, w * .48, h * .89, w * .42, h * .84)
        ..cubicTo(w * .30, h * .72, w * .36, h * .58, w * .50, h * .40)
        ..close();
      canvas.drawPath(inner, Paint()..color = const Color(0xFFFFD54A));
      return;
    }
    // Generic premium parcel: still a drawn object, never an emoji glyph.
    final box = RRect.fromRectAndRadius(Rect.fromLTWH(w*.20,h*.32,w*.60,h*.48), Radius.circular(w*.06));
    canvas.drawRRect(box, mint);
    canvas.drawRRect(box, outline..color=Colors.white70);
    canvas.drawRect(Rect.fromLTWH(w*.46,h*.32,w*.08,h*.48), gold);
    canvas.drawRect(Rect.fromLTWH(w*.20,h*.48,w*.60,h*.08), gold);
    canvas.drawCircle(Offset(w*.43,h*.25),w*.10,gold);
    canvas.drawCircle(Offset(w*.57,h*.25),w*.10,gold);
  }

  @override
  bool shouldRepaint(covariant _GiftPainter oldDelegate) => oldDelegate.kind != kind;
}


class _WaitingTablePattern extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = Colors.white.withValues(alpha: .035)
      ..strokeWidth = 1;
    for (var i = 1; i < 9; i++) {
      final x = size.width * i / 9;
      canvas.drawLine(
        Offset(x, size.height * .12),
        Offset(x, size.height * .88),
        line,
      );
    }
    for (var i = 1; i < 5; i++) {
      final y = size.height * i / 5;
      canvas.drawLine(
        Offset(size.width * .08, y),
        Offset(size.width * .92, y),
        line,
      );
    }
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = OkeyXColors.gold.withValues(alpha: .10);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(size.width * .5, size.height * .5),
        width: size.width * .52,
        height: size.height * .40,
      ),
      ring,
    );
  }

  @override
  bool shouldRepaint(covariant _WaitingTablePattern oldDelegate) => false;
}

/// Onaylı taslağın 1000×450 çerçevesini gerçek ekran boyutuna ölçekler.
class _Frame {
  _Frame(this.w, this.h)
      : sx = w / 1000,
        sy = h / 450,
        k = math.min(w / 1000, h / 450);
  final double w, h, sx, sy, k;
  double x(double v) => v * sx;
  double y(double v) => v * sy;
  double s(double v) => v * k;
}

/// Masadaki hediye kataloğu (sunucudaki GIFT_CATALOG ile aynı kimlikler).
/// style: 'stick' avatara yapışır, 'big' tam ekran gösteri, 'float' süzülür.
class _GiftDef {
  final String id;
  final String name;
  final String style;
  const _GiftDef(this.id, this.name, this.style);
}

const _kGifts = <_GiftDef>[
  // Fırlatmalık (avatara yapışır)
  _GiftDef('slipper', 'Terlik', 'stick'),
  _GiftDef('tomato', 'Domates', 'stick'),
  _GiftDef('egg', 'Yumurta', 'stick'),
  _GiftDef('pie', 'Yüze Pasta', 'stick'),
  _GiftDef('water', 'Su Balonu', 'stick'),
  _GiftDef('fish', 'Balık Tokadı', 'stick'),
  _GiftDef('rubber_chicken', 'Lastik Tavuk', 'stick'),
  _GiftDef('punch', 'Yumruk', 'stick'),
  _GiftDef('clown', 'Palyaço Burnu', 'stick'),
  _GiftDef('bomb', 'Bomba', 'stick'),
  _GiftDef('plunger', 'Pompa', 'stick'),
  _GiftDef('censored_banana', 'Sansürlü Muz', 'stick'),
  _GiftDef('rolling_pin', 'Oklava', 'stick'),
  _GiftDef('pan', 'Tava', 'stick'),
  _GiftDef('watermelon', 'Karpuz', 'stick'),
  _GiftDef('cabbage', 'Lahana', 'stick'),
  _GiftDef('snowball', 'Kartopu', 'stick'),
  _GiftDef('pillow', 'Yastık', 'stick'),
  _GiftDef('rubber_duck', 'Lastik Ördek', 'stick'),
  _GiftDef('smelly_sock', 'Kokulu Çorap', 'stick'),
  _GiftDef('onion', 'Soğan', 'stick'),
  _GiftDef('mud', 'Çamur Topu', 'stick'),
  // İkramlık (süzülür)
  _GiftDef('tea', 'Çay', 'float'),
  _GiftDef('coffee', 'Türk Kahvesi', 'float'),
  _GiftDef('simit', 'Simit', 'float'),
  _GiftDef('lokum', 'Lokum', 'float'),
  _GiftDef('doner', 'Döner', 'float'),
  _GiftDef('ayran', 'Ayran', 'float'),
  _GiftDef('rose', 'Gül', 'float'),
  _GiftDef('heart', 'Kalp', 'float'),
  _GiftDef('kiss', 'Öpücük', 'float'),
  _GiftDef('nazar', 'Nazar Boncuğu', 'float'),
  _GiftDef('balloon', 'Balon', 'float'),
  _GiftDef('ghost', 'Hayalet', 'float'),
  _GiftDef('fire', 'Ateş', 'float'),
  _GiftDef('applause', 'Alkış', 'float'),
  // Büyük efekt (sekme değil): profil hediye listesinde Gösteri yok, yalnız Eğlence.
  _GiftDef('crown', 'Altın Taç', 'big'),
  _GiftDef('trophy', 'Altın Kupa', 'big'),
  _GiftDef('diamond_ring', 'Pırlanta Yüzük', 'big'),
  _GiftDef('money_rain', 'Para Yağmuru', 'big'),
  _GiftDef('gold_rain', 'Altın Yağmuru', 'big'),
  _GiftDef('confetti', 'Konfeti', 'big'),
  _GiftDef('fireworks', 'Havai Fişek', 'big'),
  _GiftDef('cake', 'Pasta', 'big'),
  _GiftDef('rocket', 'Roket', 'big'),
  _GiftDef('sports_car', 'Spor Araba', 'big'),
  _GiftDef('unicorn', 'Unicorn', 'big'),
  _GiftDef('lightning', 'Şimşek', 'big'),
  _GiftDef('dragon', 'Ejderha', 'big'),
  _GiftDef('disco_ball', 'Disko Küresi', 'big'),
  _GiftDef('party_popper', 'Konfeti Patlatıcı', 'big'),
  _GiftDef('davul', 'Davul', 'fun'),
  _GiftDef('fener', 'Fener', 'fun'),
  _GiftDef('duduk', 'Düdük', 'fun'),
  _GiftDef('maytap', 'Maytap', 'fun'),
  _GiftDef('zurna', 'Zurna', 'fun'),
  _GiftDef('halay', 'Halay', 'fun'),
  _GiftDef('tesbih', 'Tesbih', 'fun'),
  _GiftDef('kemence', 'Kemençe', 'fun'),
];


_GiftDef? _giftByIdOrName(String? id, String? name) {
  for (final g in _kGifts) {
    if (id != null && id.isNotEmpty && g.id == id) return g;
  }
  for (final g in _kGifts) {
    if (name != null && g.name == name) return g;
  }
  return null;
}


class _StuckGift {
  final String id;
  final String key;
  const _StuckGift(this.id, this.key);
}

class _BigGift {
  final String id0;
  final String name;
  final String from;
  final String to;
  final String key;
  final String id;
  const _BigGift(this.id0, this.name, this.from, this.to, this.key, [this.id = '']);
}

/// Avatara "tak" diye çarpan hediye: büyük gelir, yüze yapışır, titrer,
/// sonra kayıp düşer. Geride avatarın üstünde gerçek bir iz kalır.
class _StuckGiftBadge extends StatefulWidget {
  final String id;
  final double size;
  final bool reduced;
  const _StuckGiftBadge({super.key, required this.id, required this.size, this.reduced = false});

  @override
  State<_StuckGiftBadge> createState() => _StuckGiftBadgeState();
}

class _StuckGiftBadgeState extends State<_StuckGiftBadge> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2200));

  @override
  void initState() {
    super.initState();
    if (widget.reduced) {
      _c.value = .99;
    } else {
      _c.forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (context, _) => CustomPaint(painter: _StuckPainter(widget.id, _c.value)),
      );
}

class _StuckPainter extends CustomPainter {
  _StuckPainter(this.id, this.t);
  final String id;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final s = size.shortestSide;
    // 0–.16 çarpma (büyükten küçülerek), .16–.6 yapışık + titreme, .6–1 kayıp düşer.
    if (t < .16) {
      final q = Curves.easeIn.transform(t / .16);
      GiftArt.draw(canvas, id, c, s * (1.6 - .8 * q), angle: -.4 + q * .2);
      return;
    }
    if (id == 'bomb') {
      // Bomba yüzde patlar: alev halkası + duman bulutu.
      final q = ((t - .16) / .84).clamp(0.0, 1.0);
      final r = s * (.25 + .55 * Curves.easeOut.transform(q));
      canvas.drawCircle(c, r, Paint()
        ..shader = RadialGradient(colors: [
          const Color(0xFFFFF3A0).withValues(alpha: (1 - q)),
          const Color(0xFFFF7A1A).withValues(alpha: (1 - q) * .9),
          const Color(0x00FF3D00),
        ]).createShader(Rect.fromCircle(center: c, radius: r)));
      GiftArt.draw(canvas, 'smoke', c - Offset(0, s * .3 * q), s * (.6 + .5 * q), opacity: (1 - q) * .9, t: q);
      return;
    }
    final stuckEnd = .6;
    final wob = t < stuckEnd ? math.sin((t - .16) * 40) * (stuckEnd - t) * .25 : 0.0;
    if (t < stuckEnd) {
      // Darbe anında kısa "ezilme" (squash) ve sıçrayan damlalar/parçalar.
      final hit = ((t - .16) / .12).clamp(0.0, 1.0);
      final squash = 1 - .22 * math.sin(hit * math.pi);
      canvas.save();
      canvas.translate(c.dx, c.dy);
      canvas.scale(1 / squash, squash);
      canvas.translate(-c.dx, -c.dy);
      GiftArt.draw(canvas, id, c, s * .8, angle: -.2 + wob);
      canvas.restore();
      final burst = ((t - .16) / .34).clamp(0.0, 1.0);
      final col = _burstColor(id);
      if (col != null && burst < 1) {
        final rnd = math.Random(id.hashCode);
        final paint = Paint()..color = col.withValues(alpha: (1 - burst) * .95);
        for (var i = 0; i < 12; i++) {
          final a = rnd.nextDouble() * math.pi * 2;
          final d = s * (.25 + .5 * Curves.easeOut.transform(burst)) * (.6 + rnd.nextDouble() * .6);
          canvas.drawCircle(c + Offset(math.cos(a) * d, math.sin(a) * d + burst * burst * s * .2), s * (.035 + rnd.nextDouble() * .03) * (1 - burst * .5), paint);
        }
      }
      if (const {'pan', 'rolling_pin', 'punch'}.contains(id)) {
        // Sersemlik: başın üstünde dönen yıldızlar.
        for (var i = 0; i < 4; i++) {
          final ang = t * 22 + i * math.pi / 2;
          final o = c + Offset(math.cos(ang) * s * .42, -s * .48 + math.sin(ang) * s * .1);
          canvas.drawPath(GiftArt.star(5, s * .07, s * .03, at: o), Paint()..color = const Color(0xFFFFE14D));
        }
      }
      // çarpma halkası
      final q = ((t - .16) / .3).clamp(0.0, 1.0);
      if (q < 1) {
        canvas.drawCircle(c, s * (.4 + .3 * q), Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3 * (1 - q)
          ..color = Colors.white.withValues(alpha: .7 * (1 - q)));
      }
      return;
    }
    final q = Curves.easeIn.transform((t - stuckEnd) / (1 - stuckEnd));
    GiftArt.draw(canvas, id, c + Offset(s * .1 * q, s * .9 * q), s * .8, angle: -.2 + q * 1.4, opacity: 1 - q);
  }

  static Color? _burstColor(String id) => switch (id) {
        'tomato' || 'watermelon' => const Color(0xFFE0263A),
        'egg' || 'pie' || 'snowball' || 'pillow' => const Color(0xFFFFFBF2),
        'water' => const Color(0xFF7FD3FF),
        'mud' => const Color(0xFF6B4423),
        'cabbage' => const Color(0xFF8CCB5A),
        'smelly_sock' => const Color(0xFF7BD14A),
        'onion' => const Color(0xFFB45FA0),
        _ => null,
      };

  @override
  bool shouldRepaint(covariant _StuckPainter old) => old.t != t || old.id != id;
}

/// Duyurular ve büyük hediyelerin arkasındaki ışık huzmeleri.
class _RaysPainter extends CustomPainter {
  final double alpha;
  const _RaysPainter({required this.alpha});

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.longestSide * .6;
    final paint = Paint()
      ..shader = RadialGradient(colors: [Color.fromRGBO(255, 214, 140, alpha), const Color(0x00FFD68C)]).createShader(Rect.fromCircle(center: c, radius: r));
    for (var i = 0; i < 14; i++) {
      final a = i / 14 * math.pi * 2;
      final path = Path()
        ..moveTo(c.dx, c.dy)
        ..lineTo(c.dx + math.cos(a - .07) * r, c.dy + math.sin(a - .07) * r)
        ..lineTo(c.dx + math.cos(a + .07) * r, c.dy + math.sin(a + .07) * r)
        ..close();
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _RaysPainter oldDelegate) => oldDelegate.alpha != alpha;
}

/// Avatara dokununca açılan küçük profil kartı + hediye ızgarası.
class _PlayerCardBody extends StatefulWidget {
  final _TableScreenState state;
  final Map<String, dynamic> player;
  final bool giftMode;
  final List<Map<String, dynamic>> targets;
  final VoidCallback onClose;

  const _PlayerCardBody({
    required this.state,
    required this.player,
    required this.onClose,
    this.giftMode = false,
    this.targets = const [],
  });

  @override
  State<_PlayerCardBody> createState() => _PlayerCardBodyState();
}

class _PlayerCardBodyState extends State<_PlayerCardBody> {
  late bool _gifts = widget.giftMode;
  late Map<String, dynamic> _target = widget.player;
  String _selected = 'coffee';
  bool _everyone = false;
  bool _sending = false;

  _TableScreenState get t => widget.state;

  static int _i(dynamic v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;
  static Map<String, dynamic> _m(dynamic v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};

  Future<void> _send({bool everyone = false}) async {
    if (_sending) return;
    setState(() => _sending = true);
    final ok = await t._sendGift(_selected, everyone ? -1 : _i(_target['seat']));
    if (!mounted) return;
    setState(() {
      _sending = false;
      if (ok) {
        _sentFlash = _selected;
        _recent.remove(_selected);
        _recent.insert(0, _selected);
        if (_recent.length > 6) _recent.removeLast();
      }
    });
    if (ok) {
      if (t._vibrationEnabled) unawaited(HapticFeedback.lightImpact());
      // Hediye paneli açık kalır: art arda atılabilir. Profil kartından gelindiyse kapanır.
      if (!widget.giftMode) widget.onClose();
      Future<void>.delayed(const Duration(milliseconds: 900), () {
        if (mounted && _sentFlash == _selected) setState(() => _sentFlash = null);
      });
    }
  }

  String? _sentFlash;
  static final List<String> _recent = <String>[];
  bool _all = false;
  static const _favDefaults = ['tea', 'rose', 'heart', 'simit', 'slipper', 'tomato', 'davul', 'kiss'];

  List<String> get _quickIds {
    final known = {for (final g in _kGifts) if (g.style != 'big') g.id};
    final out = <String>[];
    for (final id in [..._recent, ..._favDefaults]) {
      if (known.contains(id) && !out.contains(id)) out.add(id);
      if (out.length == 8) break;
    }
    return out;
  }

  Widget _quickGiftStrip() {
    final targets = widget.targets.isNotEmpty ? widget.targets : [widget.player];
    final byId = {for (final g in _kGifts) g.id: g};
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        const OkxIconView(OkxIcon.gift, size: 20),
        const SizedBox(width: 6),
        const Text('Hediye', style: TextStyle(fontFamily: OkeyXFonts.number, fontSize: 14, color: OkeyXColors.gold)),
        const SizedBox(width: 10),
        // Kime: küçük avatarlar (seçili altın halkalı).
        Expanded(
          child: SizedBox(
            height: 40,
            child: ListView(scrollDirection: Axis.horizontal, children: [
              if (targets.length > 1)
                _miniTarget(const Icon(Icons.groups_rounded, size: 18, color: OkeyXColors.gold), 'Herkese', _everyone, () => setState(() => _everyone = true)),
              for (final p in targets)
                _miniTarget(
                  OkxAvatar(name: '${p['name'] ?? 'Oyuncu'}', imageUrl: t._avatarUrlOf(p), size: 30),
                  '${p['name'] ?? 'Oyuncu'}',
                  !_everyone && _i(p['seat']) == _i(_target['seat']),
                  () => setState(() {
                    _everyone = false;
                    _target = p;
                  }),
                ),
            ]),
          ),
        ),
        _closeButton(),
      ]),
      const SizedBox(height: 6),
      SizedBox(
        height: 66,
        child: ValueListenableBuilder<int>(
          valueListenable: t._nowMsNotifier,
          builder: (context, _, __) {
            final now = DateTime.now().millisecondsSinceEpoch;
            return Row(children: [
              for (final id in _quickIds)
                if (byId[id] != null)
                  Expanded(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 2.5), child: _giftCell(byId[id]!, t._giftCooldownLeft(id, now)))),
              const SizedBox(width: 4),
              GestureDetector(
                onTap: () => setState(() => _all = true),
                child: Container(
                  width: 52,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    gradient: const LinearGradient(colors: [Color(0xFFFFE08A), Color(0xFFE9A93A)]),
                  ),
                  child: const Column(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.apps_rounded, size: 20, color: Color(0xFF2A1A05)),
                    Text('TÜMÜ', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w900, color: Color(0xFF2A1A05))),
                  ]),
                ),
              ),
            ]);
          },
        ),
      ),
    ]);
  }

  Widget _miniTarget(Widget child, String label, bool selected, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.only(right: 6),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            padding: const EdgeInsets.fromLTRB(3, 3, 9, 3),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              color: selected ? OkeyXColors.gold.withValues(alpha: .22) : Colors.white.withValues(alpha: .05),
              border: Border.all(color: selected ? OkeyXColors.gold : Colors.white12, width: selected ? 1.6 : 1),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              SizedBox(width: 30, height: 30, child: ClipOval(child: Center(child: child))),
              const SizedBox(width: 5),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 70),
                child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, color: selected ? OkeyXColors.gold : OkeyXColors.muted)),
              ),
            ]),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final width = _gifts ? math.min(440.0, math.max(320.0, screen.width * .40)) : math.min(340.0, math.max(270.0, screen.width * .40));
    if (_gifts && !_all) {
      // Hızlı şerit (sahip kararı): kime + son/sevilen 8 hediye + Tümü. Masayı kapatmaz.
      return SizedBox(
        width: math.min(620.0, screen.width * .62),
        child: OkxPanel(padding: const EdgeInsets.fromLTRB(12, 8, 10, 10), child: _quickGiftStrip()),
      );
    }
    if (_gifts) {
      // Tümü: ekranın ~1/3'ü kadar küçük panel; ızgara içinde kayar.
      return SizedBox(
        width: width,
        height: math.min(screen.height * .66, 400.0),
        child: OkxPanel(padding: const EdgeInsets.fromLTRB(12, 10, 12, 10), child: _giftView()),
      );
    }
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: width, maxHeight: screen.height - 24),
      child: OkxPanel(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
        child: AnimatedSize(
          duration: const Duration(milliseconds: 180),
          child: SingleChildScrollView(child: _gifts ? _giftView() : _profileView()),
        ),
      ),
    );
  }

  Widget _closeButton() => GestureDetector(
        onTap: widget.onClose,
        child: Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(color: const Color(0x66000000), shape: BoxShape.circle, border: Border.all(color: OkeyXColors.line)),
          child: const Icon(Icons.close_rounded, size: 17, color: OkeyXColors.muted),
        ),
      );

  Widget _chip(String text, {bool gold = false}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          gradient: gold ? brassGradient : null,
          color: gold ? null : const Color(0x40000000),
          borderRadius: BorderRadius.circular(999),
          border: gold ? null : Border.all(color: OkeyXColors.line2),
        ),
        child: Text(text, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: .6, color: gold ? okxTextDark : OkeyXColors.muted)),
      );

  Widget _stat(String label, String value) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 7),
          decoration: BoxDecoration(color: const Color(0x40000000), borderRadius: BorderRadius.circular(11), border: Border.all(color: OkeyXColors.line)),
          child: Column(children: [
            Text(value, maxLines: 1, style: const TextStyle(fontFamily: OkeyXFonts.number, fontSize: 14, color: OkeyXColors.cream)),
            const SizedBox(height: 2),
            Text(label, maxLines: 1, style: const TextStyle(fontSize: 8.5, fontWeight: FontWeight.w800, letterSpacing: .6, color: OkeyXColors.muted)),
          ]),
        ),
      );

  Widget _profileView() {
    final p = widget.player;
    final name = '${p['name'] ?? 'Oyuncu'}';
    final stats = _m(p['public_stats']);
    final games = _i(stats['games']);
    final wins = _i(stats['wins']);
    final rate = games > 0 ? ((wins * 100) / games).round() : 0;
    final gifts = (p['gifts_received'] is List) ? (p['gifts_received'] as List) : const [];
    final giftCount = _i(stats['gifts_received']) > 0 ? _i(stats['gifts_received']) : gifts.length;
    final targetId = '${p['player_id'] ?? ''}'.trim();
    final rel = '${p['relationship'] ?? 'none'}';
    final friendLabel = rel == 'friend' ? 'ARKADAŞSIN' : rel == 'sent' ? 'İSTEK GÖNDERİLDİ' : rel == 'incoming' ? 'İSTEĞİ KABUL ET' : 'ARKADAŞ EKLE';
    final isBot = p['bot'] == true && targetId.isEmpty;
    final tier = '${stats['tier'] ?? ''}'.trim();
    final city = '${stats['city'] ?? ''}'.trim();
    final giftsOn = t._state['gifts_enabled'] != false;
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        GestureDetector(
          onTap: () {
            widget.onClose();
            unawaited(t._showPlayerProfile(p));
          },
          child: Padding(padding: const EdgeInsets.all(6), child: OkxAvatar(name: name, imageUrl: t._avatarUrlOf(p), size: 54, online: p['connected'] != false && !isBot)),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const SizedBox(height: 4),
            Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontFamily: OkeyXFonts.serif, fontSize: 20, fontWeight: FontWeight.w700, color: OkeyXColors.cream)),
            const SizedBox(height: 5),
            Row(mainAxisSize: MainAxisSize.min, children: [
              Container(width: 13, height: 13, decoration: const BoxDecoration(shape: BoxShape.circle, gradient: RadialGradient(colors: [Color(0xFFFFE89A), Color(0xFFD99A1E)]))),
              const SizedBox(width: 5),
              Text(t._compactMoney(_i(p['chips'])), style: const TextStyle(fontFamily: OkeyXFonts.number, fontSize: 14, color: Color(0xFFFFE3A0))),
              const SizedBox(width: 4),
              const Text('altın', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: OkeyXColors.muted)),
            ]),
            const SizedBox(height: 5),
            Wrap(spacing: 5, runSpacing: 4, children: [
              _chip('LV ${_i(p['level'])}', gold: true),
              if (_i(p['vip_level']) > 0) VipPlate(level: _i(p['vip_level']), height: 20),
              if (p['elite'] == true) const VipPlate.pass(height: 20),
              _chip('101 • ${('${stats['league_101'] ?? ''}'.trim().isEmpty ? (tier.isEmpty ? 'BRONZ' : tier) : '${stats['league_101']}').toUpperCase()}'),
              _chip('KLASİK • ${('${stats['league_duz'] ?? ''}'.trim().isEmpty ? 'BRONZ' : '${stats['league_duz']}').toUpperCase()}'),
              if (city.isNotEmpty) _chip(city.toUpperCase()),
              if (isBot) _chip('BOT'),
            ]),
          ]),
        ),
        _closeButton(),
      ]),
      const SizedBox(height: 10),
      Row(children: [
        _stat('GALİBİYET', okxFormat(wins)),
        const SizedBox(width: 6),
        _stat('OYUN', okxFormat(games)),
        const SizedBox(width: 6),
        _stat('ORAN', '%$rate'),
        const SizedBox(width: 6),
        _stat('HEDİYE', okxFormat(giftCount)),
      ]),
      const SizedBox(height: 6),
      Row(children: [
        _stat('KAYIP', okxFormat(_i(stats['losses']))),
        const SizedBox(width: 6),
        _stat('EN İYİ SERİ', okxFormat(_i(stats['best_streak']))),
        const SizedBox(width: 6),
        _stat('ŞU AN', _i(stats['current_streak']) > 0 ? '🔥${_i(stats['current_streak'])}' : '—'),
      ]),
      if (gifts.isNotEmpty) ...[
        const SizedBox(height: 8),
        SizedBox(
          height: 26,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            for (final raw in gifts.take(12))
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: GiftArtIcon(_giftByIdOrName('${_m(raw)['gift_type'] ?? ''}', '${_m(raw)['name'] ?? ''}')?.id ?? 'gift', size: 22),
              ),
          ]),
        ),
      ],
      const SizedBox(height: 10),
      OkxButton(
        label: 'HEDİYE GÖNDER',
        icon: Icons.card_giftcard_rounded,
        height: 38,
        expand: true,
        onTap: giftsOn ? () => setState(() => _gifts = true) : null,
      ),
      const SizedBox(height: 7),
      Row(children: [
        Expanded(
          child: OkxButton.ghost(
            label: friendLabel,
            icon: Icons.person_add_alt_1_rounded,
            height: 34,
            fontSize: 11,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            expand: true,
            onTap: targetId.isEmpty || rel == 'friend' || rel == 'sent'
                ? null
                : () {
                    widget.onClose();
                    unawaited(rel == 'incoming' ? t._acceptTableFriend(targetId, name) : t._addTableFriend(targetId, name));
                  },
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: OkxButton.ghost(
            label: 'SESSİZE AL',
            icon: Icons.volume_off_rounded,
            height: 34,
            fontSize: 11,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            expand: true,
            onTap: targetId.isEmpty
                ? null
                : () {
                    widget.onClose();
                    unawaited(t._setTableSafety(targetId, 'mute'));
                  },
          ),
        ),
      ]),
      if (targetId.isNotEmpty) ...[
        const SizedBox(height: 4),
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          TextButton.icon(
            onPressed: () {
              widget.onClose();
              unawaited(t._sendCoinsAtTable(targetId, name));
            },
            icon: const Icon(Icons.paid_rounded, size: 15, color: OkeyXColors.gold),
            label: const Text('ALTIN GÖNDER', style: TextStyle(fontSize: 11, color: OkeyXColors.gold)),
          ),
          TextButton.icon(
            onPressed: () {
              widget.onClose();
              unawaited(t._reportTablePlayer(targetId));
            },
            icon: const Icon(Icons.flag_rounded, size: 15, color: OkeyXColors.danger),
            label: const Text('ŞİKÂYET ET', style: TextStyle(fontSize: 11, color: OkeyXColors.danger)),
          ),
        ]),
      ],
    ]);
  }

  static const _giftCats = <(String, IconData)>[('Şaka', Icons.sports_handball_rounded), ('İkram', Icons.local_cafe_rounded), ('Sevgi', Icons.favorite_rounded), ('Yöresel', Icons.music_note_rounded)];
  static const _treatIds = {'tea', 'coffee', 'simit', 'lokum', 'doner', 'ayran'};
  int _cat = 0;

  List<_GiftDef> _giftsOf(int cat) => _kGifts.where((g) => switch (cat) {
        0 => g.style == 'stick',
        1 => _treatIds.contains(g.id),
        2 => g.style == 'float' && !_treatIds.contains(g.id),
        // Gösteri sekmesi sahibin kararıyla kaldırıldı (büyük ekran gösterileri panelde yok).
        _ => g.style == 'fun',
      }).toList();

  Widget _giftView() {
    final targets = widget.targets.isNotEmpty ? widget.targets : [widget.player];
    final gifts = _giftsOf(_cat);
    final targetName = _everyone ? 'masadaki herkese' : '${_target['name'] ?? 'Oyuncu'} adlı oyuncuya';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        if (!widget.giftMode || _all) ...[
          OkxRoundIconButton(icon: OkxIcon.back, size: 30, onTap: () => setState(() => _all ? _all = false : _gifts = false)),
          const SizedBox(width: 8),
        ],
        const OkxIconView(OkxIcon.gift, size: 26),
        const SizedBox(width: 8),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Hediye Gönder', style: TextStyle(fontFamily: OkeyXFonts.number, fontSize: 17, color: OkeyXColors.gold)),
            Text('Ücretsiz • dokununca $targetName gider', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: OkeyXColors.muted)),
          ]),
        ),
        _closeButton(),
      ]),
      const SizedBox(height: 10),
      // Kime: yuvarlak avatarlar, altında isim. Seçili olan altın halkalı.
      SizedBox(
        height: 62,
        child: ListView(scrollDirection: Axis.horizontal, children: [
          if (targets.length > 1)
            _targetAvatar(
              label: 'Herkese',
              child: const Icon(Icons.groups_rounded, size: 24, color: OkeyXColors.gold),
              selected: _everyone,
              onTap: () => setState(() => _everyone = true),
            ),
          for (final p in targets)
            _targetAvatar(
              label: '${p['name'] ?? 'Oyuncu'}',
              child: OkxAvatar(name: '${p['name'] ?? 'Oyuncu'}', imageUrl: t._avatarUrlOf(p), size: 40),
              selected: !_everyone && _i(p['seat']) == _i(_target['seat']),
              onTap: () => setState(() {
                _everyone = false;
                _target = p;
              }),
            ),
        ]),
      ),
      if (_recent.isNotEmpty) ...[
        const SizedBox(height: 6),
        Row(children: [
          const Text('SON', style: TextStyle(fontSize: 9.5, letterSpacing: 1.4, fontWeight: FontWeight.w900, color: OkeyXColors.dim)),
          const SizedBox(width: 8),
          for (final id in _recent.take(6))
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: GestureDetector(
                onTap: () {
                  setState(() => _selected = id);
                  unawaited(_send(everyone: _everyone));
                },
                child: Container(
                  width: 34,
                  height: 34,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: .06), border: Border.all(color: OkeyXColors.gold.withValues(alpha: .35))),
                  child: GiftArtIcon(id, size: 24),
                ),
              ),
            ),
        ]),
      ],
      const SizedBox(height: 8),
      SizedBox(
        height: 32,
        child: ListView(scrollDirection: Axis.horizontal, children: [
          for (var i = 0; i < _giftCats.length; i++)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: GestureDetector(
                onTap: () => setState(() => _cat = i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    gradient: _cat == i ? const LinearGradient(colors: [Color(0xFFFFE08A), Color(0xFFE9A93A)]) : null,
                    color: _cat == i ? null : Colors.white.withValues(alpha: .06),
                    border: Border.all(color: _cat == i ? const Color(0xFFFFF1C2) : Colors.white12),
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(_giftCats[i].$2, size: 14, color: _cat == i ? const Color(0xFF2A1A05) : Colors.white70),
                    const SizedBox(width: 5),
                    Text(_giftCats[i].$1, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w900, color: _cat == i ? const Color(0xFF2A1A05) : Colors.white70)),
                    const SizedBox(width: 4),
                    Text('${_giftsOf(i).length}', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: _cat == i ? const Color(0x992A1A05) : Colors.white38)),
                  ]),
                ),
              ),
            ),
        ]),
      ),
      const SizedBox(height: 8),
      Expanded(
        child: ValueListenableBuilder<int>(
          valueListenable: t._nowMsNotifier,
          builder: (context, now, _) => LayoutBuilder(builder: (context, box) {
            final cols = math.max(3, (box.maxWidth / 92).floor());
            return GridView.count(
              crossAxisCount: cols,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: .9,
              padding: const EdgeInsets.only(bottom: 4),
              children: [for (final g in gifts) _giftCell(g, t._giftCooldownLeft(g.id, DateTime.now().millisecondsSinceEpoch))],
            );
          }),
        ),
      ),
    ]);
  }

  Widget _targetAvatar({required String label, required Widget child, required bool selected, required VoidCallback onTap}) => GestureDetector(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.only(right: 10),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              width: 44,
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: const Color(0xFF2A1B52),
                border: Border.all(color: selected ? OkeyXColors.gold : Colors.white24, width: selected ? 2.5 : 1),
                boxShadow: selected ? const [BoxShadow(color: Color(0x66FFC845), blurRadius: 12)] : null,
              ),
              child: ClipOval(child: child),
            ),
            const SizedBox(height: 3),
            SizedBox(
              width: 58,
              child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: selected ? OkeyXColors.gold : OkeyXColors.muted)),
            ),
          ]),
        ),
      );

  Widget _giftCell(_GiftDef g, int cooldown) {
    final flash = _sentFlash == g.id;
    final big = g.style == 'big';
    return GestureDetector(
      // Tek dokunuş: dokunduğun hediye hemen gider.
      onTap: () {
        if (cooldown > 0) {
          t._tableNotice('${g.name} için $cooldown sn bekle.');
          return;
        }
        setState(() => _selected = g.id);
        unawaited(_send(everyone: _everyone));
      },
      child: AnimatedScale(
        scale: flash ? 1.06 : 1,
        duration: const Duration(milliseconds: 160),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: big ? const [Color(0x40FFD27A), Color(0x22000000)] : const [Color(0x26FFFFFF), Color(0x14000000)],
            ),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: flash ? OkeyXColors.mint : (big ? OkeyXColors.gold.withValues(alpha: .55) : Colors.white12), width: flash ? 2 : 1),
            boxShadow: flash ? const [BoxShadow(color: Color(0x5532E6A0), blurRadius: 14)] : const [],
          ),
          child: Stack(children: [
            Positioned.fill(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(4, 8, 4, 6),
                child: Column(children: [
                  Expanded(child: FittedBox(child: GiftArtIcon(g.id, size: 46))),
                  const SizedBox(height: 4),
                  Text(g.name, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: OkeyXColors.cream)),
                ]),
              ),
            ),
            if (big)
              const Positioned(right: 6, top: 5, child: Icon(Icons.auto_awesome_rounded, size: 13, color: OkeyXColors.gold)),
            if (flash)
              const Positioned(left: 6, top: 5, child: Icon(Icons.check_circle_rounded, size: 15, color: OkeyXColors.mint)),
            if (cooldown > 0)
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(color: const Color(0xB3000000), borderRadius: BorderRadius.circular(15)),
                  child: Center(
                    child: Text('0:${cooldown.toString().padLeft(2, '0')}', style: const TextStyle(fontFamily: OkeyXFonts.number, fontSize: 16, color: OkeyXColors.cream)),
                  ),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}





/// Hediye çarpma efekti. [t] 0→1 çarpma anından itibaren ilerler.
/// Domates/yumurta profilde patlar ve akar, terlik vurup sekerek düşer,
/// çay/kahve bardağından buhar tüter, gül yaprakları dökülür, nazar halkası yayılır.
class _GiftFxPainter extends CustomPainter {
  _GiftFxPainter({required this.kind, required this.t, required this.unit, this.dir = 1, this.lift = 0});

  final String kind;
  final double t;
  final double unit;
  /// −1: efekt sola (ekranın ortasına) doğru açılır. Yazılar ters dönmez.
  final double dir;
  /// Üst kenardaki oyuncuda yükselen efektlerin aşağı kayma miktarı.
  final double lift;

  static final _rand = math.Random(7);
  static final List<double> _lobes = List.generate(14, (_) => .72 + _rand.nextDouble() * .5);
  static final List<Offset> _bits = List.generate(16, (_) => Offset(_rand.nextDouble() * 2 - 1, _rand.nextDouble() * 2 - 1));

  double get _fade => t < .78 ? 1.0 : (1 - (t - .78) / .22).clamp(0.0, 1.0);

  void _emoji(Canvas canvas, Offset c, double size, {double angle = 0, double opacity = 1, String? id}) {
    GiftArt.draw(canvas, id ?? kind, c, size * 1.1, angle: angle, opacity: opacity, t: t);
  }

  /// Yazıyı (PAT!, BOOM!…) aynalamadan çizer.
  void _label(Canvas canvas, TextPainter tp, Offset topLeft) {
    if (dir >= 0) {
      tp.paint(canvas, topLeft);
      return;
    }
    final cx = topLeft.dx + tp.width / 2;
    canvas.save();
    canvas.translate(cx, 0);
    canvas.scale(-1, 1);
    canvas.translate(-cx, 0);
    tp.paint(canvas, topLeft);
    canvas.restore();
  }

  Path _blob(Offset c, double r) {
    final path = Path();
    final n = _lobes.length;
    for (var i = 0; i <= n; i++) {
      final a = i / n * math.pi * 2;
      final rr = r * _lobes[i % n];
      final p = c + Offset(math.cos(a) * rr, math.sin(a) * rr * .86);
      if (i == 0) {
        path.moveTo(p.dx, p.dy);
      } else {
        final pa = (i - .5) / n * math.pi * 2;
        final ctrl = c + Offset(math.cos(pa) * r * 1.18, math.sin(pa) * r * 1.0);
        path.quadraticBezierTo(ctrl.dx, ctrl.dy, p.dx, p.dy);
      }
    }
    return path..close();
  }

  void _splat(Canvas canvas, Offset c, {required Color main, required Color dark, Color? yolk}) {
    final pop = Curves.easeOutBack.transform((t / .16).clamp(0.0, 1.0));
    final r = unit * .62 * pop;
    final a = _fade;
    // Fırlayan parçalar
    if (t < .45) {
      final q = t / .45;
      final paint = Paint()..color = main.withValues(alpha: (1 - q) * a);
      for (final b in _bits) {
        final p = c + Offset(b.dx * unit * 1.5 * q, b.dy * unit * 1.2 * q + q * q * unit * .6);
        canvas.drawCircle(p, unit * .07 * (1 - q * .5), paint);
      }
    }
    // Akan damlalar
    final drip = Paint()..color = main.withValues(alpha: a);
    for (var i = 0; i < 4; i++) {
      final x = c.dx + (i - 1.5) * r * .42;
      final len = unit * (.35 + i % 2 * .25) * Curves.easeIn.transform(((t - .12) / .7).clamp(0.0, 1.0));
      final w = unit * (.10 - i % 2 * .03);
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x - w / 2, c.dy, w, r * .5 + len), Radius.circular(w / 2)), drip);
      canvas.drawCircle(Offset(x, c.dy + r * .5 + len), w * .62, drip);
    }
    canvas.drawPath(_blob(c + Offset(0, unit * .04), r * 1.04), Paint()..color = dark.withValues(alpha: .55 * a));
    canvas.drawPath(_blob(c, r), Paint()..color = main.withValues(alpha: a));
    if (yolk != null) {
      canvas.drawCircle(c + Offset(r * .08, r * .04), r * .42, Paint()..color = yolk.withValues(alpha: a));
      canvas.drawCircle(c + Offset(-r * .06, -r * .1), r * .12, Paint()..color = Colors.white.withValues(alpha: .7 * a));
    } else {
      // domates çekirdekleri
      final seed = Paint()..color = const Color(0xFFFFE08A).withValues(alpha: .9 * a);
      for (var i = 0; i < 7; i++) {
        final b = _bits[i];
        canvas.drawOval(Rect.fromCenter(center: c + Offset(b.dx * r * .55, b.dy * r * .45), width: unit * .07, height: unit * .045), seed);
      }
    }
    canvas.drawCircle(c + Offset(-r * .35, -r * .35), r * .16, Paint()..color = Colors.white.withValues(alpha: .35 * a));
  }

  void _steam(Canvas canvas, Offset base) {
    final a = _fade;
    for (var k = 0; k < 3; k++) {
      final phase = (t * 1.6 + k / 3) % 1.0;
      final path = Path();
      for (var j = 0; j <= 18; j++) {
        final y = -j / 18 * unit * 1.25;
        final x = math.sin(j / 18 * math.pi * 2 + t * 8 + k) * unit * .10 + (k - 1) * unit * .16;
        final p = base + Offset(x, y - phase * unit * .35);
        j == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
      }
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = unit * .07
          ..strokeCap = StrokeCap.round
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, unit * .05)
          ..color = Colors.white.withValues(alpha: .55 * (1 - phase) * a),
      );
    }
  }

  static const _rising = {'heart', 'kalp', 'kiss', 'balloon', 'ghost', 'fire', 'applause', 'rose', 'gül', 'nazar', 'nazar boncuğu'};

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero) + Offset(0, _rising.contains(kind) ? lift : 0);
    final a = _fade;
    canvas.save();
    if (dir < 0) {
      canvas.translate(c.dx, 0);
      canvas.scale(-1, 1);
      canvas.translate(-c.dx, 0);
    }
    _paintKind(canvas, c, a);
    canvas.restore();
  }

  void _paintKind(Canvas canvas, Offset c, double a) {
    switch (kind) {
      case 'tomato':
      case 'domates':
        _splat(canvas, c, main: const Color(0xFFD7261C), dark: const Color(0xFF7A0E08));
      case 'egg':
      case 'yumurta':
        // kabuk parçaları
        if (t < .3) {
          final q = t / .3;
          final shell = Paint()..color = const Color(0xFFF4EBDD).withValues(alpha: 1 - q);
          for (var i = 0; i < 6; i++) {
            final b = _bits[i];
            final p = c + Offset(b.dx * unit * 1.1 * q, b.dy * unit * .9 * q - unit * .3 * q);
            canvas.drawPath(Path()..addPolygon([p, p + Offset(unit * .12, unit * .02), p + Offset(unit * .04, unit * .11)], true), shell);
          }
        }
        _splat(canvas, c, main: const Color(0xFFFBF6EA), dark: const Color(0xFF8D8AA8), yolk: const Color(0xFFFFB81F));
      case 'slipper':
      case 'terlik':
      case 'fish':
      case 'rubber_chicken':
      case 'punch':
      case 'plunger':
        // PAT! yıldızı + terlik geri seker
        if (t < .4) {
          final q = Curves.easeOut.transform(t / .4);
          final star = Path();
          for (var i = 0; i < 16; i++) {
            final ang = i / 16 * math.pi * 2;
            final rr = (i.isEven ? 1.0 : .55) * unit * (.5 + .55 * q);
            final p = c + Offset(math.cos(ang) * rr, math.sin(ang) * rr);
            i == 0 ? star.moveTo(p.dx, p.dy) : star.lineTo(p.dx, p.dy);
          }
          star.close();
          canvas.drawPath(star, Paint()..color = const Color(0xFFFFD34D).withValues(alpha: 1 - q));
          final tp = TextPainter(
            text: TextSpan(text: 'PAT!', style: TextStyle(fontFamily: OkeyXFonts.number, fontSize: unit * .42 * (.8 + .4 * q), color: const Color(0xFF7A1408).withValues(alpha: 1 - q * .6))),
            textDirection: TextDirection.ltr,
          )..layout();
          _label(canvas, tp, c - Offset(tp.width / 2, tp.height / 2));
        }
        // Fırlatılan nesne yüzde kalır (yapışma animasyonu avatarda oynar);
        // burada ikinci bir terlik başka yöne sekmez, yalnız darbe efekti var.
        // baş dönmesi yıldızları
        for (var i = 0; i < 3; i++) {
          final ang = t * math.pi * 4 + i * math.pi * 2 / 3;
          _drawSpark(canvas, c + Offset(math.cos(ang) * unit * .55, -unit * .55 + math.sin(ang) * unit * .16), unit * .1, a);
        }
      case 'tea':
      case 'coffee':
      case 'çay':
      case 'türk kahvesi':
        // İkram: fincan tabağıyla yavaşça önüne konur, buharı tüter. Çarpma/yıldız yok.
        final land = Curves.easeOutCubic.transform((t / .28).clamp(0.0, 1.0));
        final cup = c + Offset(unit * .7, unit * .25 - (1 - land) * unit * .25);
        _servedGlow(canvas, cup + Offset(0, unit * .3), a * land);
        canvas.drawOval(Rect.fromCenter(center: cup + Offset(0, unit * .3), width: unit * .9, height: unit * .22), Paint()..color = const Color(0xFFF4F1EA).withValues(alpha: a * land));
        _emoji(canvas, cup, unit * .78, opacity: a * land, id: kind == 'çay' ? 'tea' : (kind == 'türk kahvesi' ? 'coffee' : kind));
        _steam(canvas, cup - Offset(0, unit * .38));
        _afiyet(canvas, cup, a);
      case 'rose':
      case 'gül':
        _emoji(canvas, c + Offset(unit * .75, unit * .1), unit * .7 * Curves.easeOutBack.transform((t / .2).clamp(0.0, 1.0)), opacity: a);
        for (var i = 0; i < 12; i++) {
          final b = _bits[i];
          final fall = (t * 1.2 + i / 12) % 1.0;
          final p = c + Offset(b.dx * unit * 1.2 + math.sin(fall * 6 + i) * unit * .15, -unit * 1.3 + fall * unit * 2.4);
          canvas.save();
          canvas.translate(p.dx, p.dy);
          canvas.rotate(fall * 6 + i);
          canvas.drawOval(Rect.fromCenter(center: Offset.zero, width: unit * .16, height: unit * .1), Paint()..color = const Color(0xFFE23B5C).withValues(alpha: .85 * a * (1 - fall * .4)));
          canvas.restore();
        }
      case 'nazar':
      case 'nazar boncuğu':
        for (var k = 0; k < 3; k++) {
          final q = ((t * 1.4) - k * .18).clamp(0.0, 1.0);
          canvas.drawCircle(c, unit * (.4 + q * 1.3), Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = unit * .07 * (1 - q)
            ..color = const Color(0xFF3FA9F5).withValues(alpha: (1 - q) * a));
        }
        _emoji(canvas, c + Offset(unit * .7, -unit * .3), unit * .6, opacity: a);
      case 'pie': {
        // Yüze pasta: krema ve vişne
        _splat(canvas, c, main: const Color(0xFFFFF3E8), dark: const Color(0xFFE79AB6), yolk: const Color(0xFFD7263A));
      }
      case 'water': {
        // Su balonu: mavi sıçrama + uçuşan damlalar
        _splat(canvas, c, main: const Color(0xCC4FB8FF), dark: const Color(0xFF1C6FB8));
        for (var i = 0; i < 12; i++) {
          final b = _bits[i];
          final q = Curves.easeOut.transform(t);
          final p = c + Offset(b.dx * unit * 1.5 * q, b.dy * unit * 1.2 * q + unit * .8 * q * q);
          canvas.drawOval(Rect.fromCenter(center: p, width: unit * .1, height: unit * .15), Paint()..color = const Color(0xFF8FD3FF).withValues(alpha: a * (1 - q * .7)));
        }
      }
      case 'bomb': {
        // Bomba: fitil → patlama halkası → duman
        if (t < .18) {
          _emoji(canvas, c, unit * .8, angle: math.sin(t * 80) * .15, opacity: a);
          _drawSpark(canvas, c + Offset(unit * .25, -unit * .38), unit * .12 * (1 + math.sin(t * 90)), a);
        } else {
          final q = ((t - .18) / .82).clamp(0.0, 1.0);
          final r = unit * (.3 + 1.4 * Curves.easeOut.transform(q));
          canvas.drawCircle(c, r, Paint()..shader = RadialGradient(colors: [const Color(0xFFFFF3A0).withValues(alpha: (1 - q) * a), const Color(0xFFFF7A1A).withValues(alpha: (1 - q) * .9 * a), const Color(0x00FF3D00)]).createShader(Rect.fromCircle(center: c, radius: r)));
          for (var i = 0; i < 8; i++) {
            final b = _bits[i];
            canvas.drawCircle(c + Offset(b.dx, b.dy) * unit * 1.2 * q, unit * (.18 + .2 * q), Paint()..color = const Color(0xFF4A4458).withValues(alpha: .55 * (1 - q) * a));
          }
          if (q < .6) {
            final tp = TextPainter(text: TextSpan(text: 'BOOM!', style: TextStyle(fontFamily: OkeyXFonts.number, fontSize: unit * .5, color: const Color(0xFFFFE14D).withValues(alpha: 1 - q / .6), shadows: const [Shadow(color: Color(0xFFB8300A), blurRadius: 6)])), textDirection: TextDirection.ltr)..layout();
            _label(canvas, tp, c - Offset(tp.width / 2, unit * 1.1));
          }
        }
      }
      case 'clown': {
        // Palyaço burnu yapışır, HONK!
        final pop = Curves.elasticOut.transform((t / .35).clamp(0.0, 1.0));
        canvas.drawCircle(c, unit * .28 * pop, Paint()..color = const Color(0xFFE5222E).withValues(alpha: a));
        canvas.drawCircle(c + Offset(-unit * .08, -unit * .09), unit * .08 * pop, Paint()..color = Colors.white.withValues(alpha: .7 * a));
        if (t > .15 && t < .7) {
          final q = (t - .15) / .55;
          final tp = TextPainter(text: TextSpan(text: 'HONK!', style: TextStyle(fontFamily: OkeyXFonts.number, fontSize: unit * (.32 + .12 * q), color: const Color(0xFFFFD34D).withValues(alpha: 1 - q))), textDirection: TextDirection.ltr)..layout();
          _label(canvas, tp, c + Offset(unit * .3, -unit * (.9 + .3 * q)));
        }
      }
      case 'censored_banana': {
        _emoji(canvas, c, unit * .9, angle: -.3, opacity: a);
        final bar = Rect.fromCenter(center: c, width: unit * 1.3, height: unit * .3);
        canvas.drawRect(bar, Paint()..color = Colors.black.withValues(alpha: a));
        final tp = TextPainter(text: TextSpan(text: 'SANSÜR', style: TextStyle(fontSize: unit * .17, fontWeight: FontWeight.w900, letterSpacing: 1.5, color: Colors.white.withValues(alpha: a))), textDirection: TextDirection.ltr)..layout();
        _label(canvas, tp, c - Offset(tp.width / 2, tp.height / 2));
      }
      case 'heart':
      case 'kalp':
      case 'kiss': {
        // Yükselen kalpler
        for (var i = 0; i < 7; i++) {
          final b = _bits[i];
          final q = ((t - i * .06) / .8).clamp(0.0, 1.0);
          if (q <= 0) continue;
          final p = c + Offset(b.dx * unit * .6 + math.sin(q * 6 + i) * unit * .15, -q * unit * 1.6);
          _emoji(canvas, p, unit * (i == 0 ? .8 : .34), opacity: (1 - q) * a, id: i == 0 ? (kind == 'kalp' ? 'heart' : kind) : 'heart');
        }
      }
      case 'balloon': {
        // Balon yükselir, en üstte patlar
        if (t < .7) {
          final q = t / .7;
          _emoji(canvas, c + Offset(math.sin(q * 8) * unit * .15, -q * unit * 1.5), unit * .8, angle: math.sin(q * 6) * .15, opacity: a);
        } else {
          final q = (t - .7) / .3;
          final top = c + Offset(0, -unit * 1.5);
          for (var i = 0; i < 10; i++) {
            final b = _bits[i];
            _drawSpark(canvas, top + Offset(b.dx, b.dy) * unit * .8 * q, unit * .1 * (1 - q), a);
          }
          final tp = TextPainter(text: TextSpan(text: 'PAT!', style: TextStyle(fontFamily: OkeyXFonts.number, fontSize: unit * .35, color: const Color(0xFFFF5A7A).withValues(alpha: 1 - q))), textDirection: TextDirection.ltr)..layout();
          _label(canvas, tp, top - Offset(tp.width / 2, tp.height / 2));
        }
      }
      case 'ghost': {
        final sway = math.sin(t * math.pi * 4) * unit * .4;
        _emoji(canvas, c + Offset(sway, -unit * .5 - t * unit * .6), unit * .9, angle: math.sin(t * 12) * .12, opacity: a * (t < .85 ? .9 : .9 * (1 - (t - .85) / .15)));
        if (t > .2 && t < .75) {
          final tp = TextPainter(text: TextSpan(text: 'BÖÖ!', style: TextStyle(fontFamily: OkeyXFonts.number, fontSize: unit * .34, color: Colors.white.withValues(alpha: .9 * a))), textDirection: TextDirection.ltr)..layout();
          _label(canvas, tp, c + Offset(sway + unit * .4, -unit * 1.3));
        }
      }
      case 'fire': {
        for (var i = 0; i < 9; i++) {
          final b = _bits[i];
          final q = ((t * 1.6 + i * .11) % 1.0);
          final p = c + Offset(b.dx * unit * .5, -q * unit * 1.2);
          _emoji(canvas, p, unit * (.55 - .3 * q), opacity: (1 - q) * a, id: 'fire');
        }
      }
      case 'applause': {
        _emoji(canvas, c + Offset(0, -unit * .35), unit * .95, opacity: a);
        for (var i = 0; i < 5; i++) {
          final ang = -math.pi / 2 + (i - 2) * .55;
          final q = Curves.easeOut.transform(((t - i * .05) / .5).clamp(0.0, 1.0));
          _drawSpark(canvas, c + Offset(0, -unit * .35) + Offset(math.cos(ang), math.sin(ang)) * unit * (.6 + .5 * q), unit * .09 * (1 - q * .5), a);
        }
        final tp = TextPainter(text: TextSpan(text: 'BRAVO!', style: TextStyle(fontFamily: OkeyXFonts.number, fontSize: unit * .34, color: const Color(0xFFFFD34D).withValues(alpha: a))), textDirection: TextDirection.ltr)..layout();
        _label(canvas, tp, c + Offset(-tp.width / 2, unit * .35));
      }
      case 'simit':
      case 'lokum':
      case 'doner':
      case 'ayran': {
        // İkram: tabak oyuncunun önüne yavaşça süzülüp konur (kafaya atılmaz);
        // sıcak ışık, buhar (döner) ve yükselen küçük kalpler + "Afiyet olsun!".
        final land = Curves.easeOutCubic.transform((t / .3).clamp(0.0, 1.0));
        final plate = c + Offset(unit * .6, unit * .45 - (1 - land) * unit * .3);
        _servedGlow(canvas, plate + Offset(0, unit * .18), a * land);
        canvas.drawOval(Rect.fromCenter(center: plate + Offset(0, unit * .18), width: unit * .95, height: unit * .26), Paint()..color = const Color(0xFFF4F1EA).withValues(alpha: a * land));
        canvas.drawOval(Rect.fromCenter(center: plate + Offset(0, unit * .18), width: unit * .95, height: unit * .26), Paint()..color = const Color(0xFFE0A63A).withValues(alpha: a * land)..style = PaintingStyle.stroke..strokeWidth = 2);
        _emoji(canvas, plate - Offset(0, unit * .08), unit * .6, opacity: a * land);
        if (kind == 'doner') _steam(canvas, plate - Offset(0, unit * .45));
        _afiyet(canvas, plate, a);
      }
      case 'davul': {
        // "Düm-tek": her vuruşta davul zıplar, deri halka halka titreşir.
        final beat = math.pow(math.sin(t * math.pi * 6).abs(), 3).toDouble();
        for (var i = 0; i < 3; i++) {
          final q = ((t * 3 + i / 3) % 1);
          canvas.drawCircle(c, unit * (.5 + q * .9), Paint()..style = PaintingStyle.stroke..strokeWidth = 3 * (1 - q)..color = const Color(0xFFF2C14E).withValues(alpha: (1 - q) * .7 * a));
        }
        _emoji(canvas, c + Offset(0, -unit * .12 * beat), unit * (1.0 + .08 * beat), opacity: a);
        final tp = TextPainter(text: TextSpan(text: (t * 6).floor().isEven ? 'DÜM!' : 'TEK!', style: TextStyle(fontFamily: OkeyXFonts.number, fontSize: unit * .3, color: Colors.white.withValues(alpha: a))), textDirection: TextDirection.ltr)..layout();
        _label(canvas, tp, c + Offset(-tp.width / 2, -unit * 1.05));
      }
      case 'zurna':
      case 'kemence':
      case 'duduk': {
        // Çalgı sallanarak çalar; notalar/ses dalgaları yükselir.
        final sway = math.sin(t * math.pi * (kind == 'kemence' ? 3 : 5)) * .12;
        _emoji(canvas, c, unit * 1.05, angle: sway, opacity: a);
        for (var i = 0; i < 6; i++) {
          final q = ((t * 1.6 + i / 6) % 1);
          final p = c + Offset(unit * (.45 + q * .5) * (i.isEven ? 1 : -.7), -unit * (.3 + q * 1.1));
          final col = const [Color(0xFFFFE7A0), Color(0xFFFF8AB0), Color(0xFF8AE3FF)][i % 3].withValues(alpha: (1 - q) * a);
          canvas.drawOval(Rect.fromCenter(center: p, width: unit * .13, height: unit * .095), Paint()..color = col);
          canvas.drawLine(p + Offset(unit * .06, 0), p + Offset(unit * .06, -unit * .2), Paint()..color = col..strokeWidth = 2);
        }
      }
      case 'fener': {
        // Fener yavaşça yükselir, sıcak ışığı masaya yayılır.
        final rise = Curves.easeOut.transform((t / .5).clamp(0.0, 1.0));
        final p = c + Offset(0, unit * (.3 - .5 * rise));
        canvas.drawCircle(p, unit * (1.1 + .1 * math.sin(t * 20)), Paint()..shader = RadialGradient(colors: [Color.fromRGBO(255, 190, 90, .45 * a), const Color(0x00FFB050)]).createShader(Rect.fromCircle(center: p, radius: unit * 1.2)));
        _emoji(canvas, p, unit * 1.0, angle: math.sin(t * math.pi * 4) * .06, opacity: a);
      }
      case 'maytap': {
        // Maytap yanar: uçtan dört yana kıvılcım saçılır.
        _emoji(canvas, c, unit * 1.0, opacity: a);
        for (var i = 0; i < 18; i++) {
          final b = _bits[i % _bits.length];
          final q = ((t * 2.2 + i * .053) % 1);
          final p = c + Offset(-unit * .3, -unit * .45) + Offset(b.dx, b.dy - .4) * unit * q * 1.2;
          canvas.drawCircle(p, unit * .045 * (1 - q), Paint()..color = const [Color(0xFFFFFFFF), Color(0xFFFFD45A), Color(0xFFFF9A3A)][i % 3].withValues(alpha: (1 - q) * a));
        }
      }
      case 'halay': {
        // Halay başı mendil sallar: figürler zıplar, kırmızı mendil parçaları uçuşur.
        final hop = math.sin(t * math.pi * 8).abs();
        _emoji(canvas, c + Offset(0, -hop * unit * .12), unit * 1.1, opacity: a);
        for (var i = 0; i < 8; i++) {
          final b = _bits[i];
          final q = ((t * 1.4 + i * .12) % 1);
          canvas.drawRect(Rect.fromCenter(center: c + Offset(b.dx, b.dy) * unit * (.4 + q), width: unit * .07, height: unit * .045), Paint()..color = const Color(0xFFE2283A).withValues(alpha: (1 - q) * a));
        }
      }
      case 'tesbih': {
        // Tesbih el içinde döner, taneler tek tek parlar.
        _emoji(canvas, c, unit * 1.0, angle: math.sin(t * math.pi * 2) * .25, opacity: a);
        final k = (t * 22).floor() % 22;
        final ang = -math.pi / 2 + k / 22 * math.pi * 2;
        _drawSpark(canvas, c + Offset(math.cos(ang) * unit * .36, math.sin(ang) * unit * .28 - unit * .06), unit * .08, a);
      }
      default:
        _emoji(canvas, c + Offset(0, -unit * .7 - t * unit * .4), unit * .75 * Curves.easeOutBack.transform((t / .25).clamp(0.0, 1.0)), opacity: a);
        for (var i = 0; i < 10; i++) {
          final b = _bits[i];
          _drawSpark(canvas, c + Offset(b.dx, b.dy) * unit * (0.4 + t * 1.1), unit * .09 * (1 - t), a);
        }
    }
  }

  /// İkramın altında yumuşak, sıcak bir ışık havuzu.
  void _servedGlow(Canvas canvas, Offset p, double a) {
    final rect = Rect.fromCenter(center: p, width: unit * 1.6, height: unit * .6);
    canvas.drawOval(rect, Paint()..shader = RadialGradient(colors: [Color.fromRGBO(255, 214, 140, .45 * a), const Color(0x00FFD68C)]).createShader(rect));
  }

  /// Yükselen küçük kalpler ve "Afiyet olsun!" yazısı (yiyecek/içecek ikramı).
  void _afiyet(Canvas canvas, Offset base, double a) {
    for (var i = 0; i < 3; i++) {
      final q = ((t - .25 - i * .12) / .55).clamp(0.0, 1.0);
      if (q <= 0 || q >= 1) continue;
      final p = base + Offset((i - 1) * unit * .28 + math.sin(q * 6 + i) * unit * .06, -unit * .4 - q * unit * .8);
      final r = unit * .07 * (1 - q * .3);
      final heart = Path()
        ..moveTo(p.dx, p.dy + r * 1.1)
        ..cubicTo(p.dx - r * 1.6, p.dy - r * .2, p.dx - r * .6, p.dy - r * 1.4, p.dx, p.dy - r * .5)
        ..cubicTo(p.dx + r * .6, p.dy - r * 1.4, p.dx + r * 1.6, p.dy - r * .2, p.dx, p.dy + r * 1.1);
      canvas.drawPath(heart, Paint()..color = const Color(0xFFFF6B8E).withValues(alpha: (1 - q) * a));
    }
    final lq = ((t - .3) / .25).clamp(0.0, 1.0);
    if (lq > 0) {
      final tp = TextPainter(
        text: TextSpan(text: 'Afiyet olsun!', style: TextStyle(fontSize: unit * .2, fontWeight: FontWeight.w900, color: const Color(0xFFFFE9B0).withValues(alpha: lq * a), shadows: const [Shadow(color: Colors.black87, blurRadius: 4)])),
        textDirection: TextDirection.ltr,
      )..layout();
      _label(canvas, tp, base + Offset(-tp.width / 2, unit * .5));
    }
  }

  void _drawSpark(Canvas canvas, Offset p, double r, double a) {
    final path = Path();
    for (var i = 0; i < 8; i++) {
      final ang = i / 8 * math.pi * 2;
      final rr = i.isEven ? r : r * .38;
      final q = p + Offset(math.cos(ang) * rr, math.sin(ang) * rr);
      i == 0 ? path.moveTo(q.dx, q.dy) : path.lineTo(q.dx, q.dy);
    }
    canvas.drawPath(path..close(), Paint()..color = const Color(0xFFFFE08A).withValues(alpha: a));
  }

  @override
  bool shouldRepaint(_GiftFxPainter old) => old.t != t || old.kind != kind || old.unit != unit || old.dir != dir || old.lift != lift;
}


/// Istakada per taşıma için hızlı (280 ms) basılı tutma algılayıcı.
/// Varsayılan 500 ms çok uzun geldiği için perler zor yakalanıyordu.
class _QuickLongPress extends StatelessWidget {
  const _QuickLongPress({required this.child, required this.onTap, required this.onLongPressStart, required this.onLongPressMoveUpdate, required this.onLongPressEnd});

  final Widget child;
  final VoidCallback onTap;
  final GestureLongPressStartCallback onLongPressStart;
  final GestureLongPressMoveUpdateCallback onLongPressMoveUpdate;
  final GestureLongPressEndCallback onLongPressEnd;

  @override
  Widget build(BuildContext context) => RawGestureDetector(
        behavior: HitTestBehavior.opaque,
        gestures: <Type, GestureRecognizerFactory>{
          TapGestureRecognizer: GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
            () => TapGestureRecognizer(),
            (r) => r.onTap = onTap,
          ),
          LongPressGestureRecognizer: GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
            () => LongPressGestureRecognizer(duration: const Duration(milliseconds: 350)),
            (r) => r
              ..onLongPressStart = onLongPressStart
              ..onLongPressMoveUpdate = onLongPressMoveUpdate
              ..onLongPressEnd = onLongPressEnd,
          ),
        },
        child: child,
      );
}

class _ZoneGridPainter extends CustomPainter {
  const _ZoneGridPainter();
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = const Color(0x14FFFFFF)
      ..strokeWidth = 1;
    const step = 22.0;
    for (var x = step; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), p);
    }
    for (var y = step; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), p);
    }
  }

  @override
  bool shouldRepaint(covariant _ZoneGridPainter oldDelegate) => false;
}


/// Sırası gelen oyuncunun kartı/avatarı için neon çerçeve. Sıra geldiğinde
/// kısa bir "parlama" yapar, sonra yumuşak nefes alır. Sıra değilken hiçbir
/// şey çizmez ve yer kaplamaz.
class _TurnGlow extends StatefulWidget {
  const _TurnGlow({required this.active, required this.child, this.radius = 12, this.reduced = false});
  final bool active;
  final Widget child;
  final double radius;
  final bool reduced;

  @override
  State<_TurnGlow> createState() => _TurnGlowState();
}

class _TurnGlowState extends State<_TurnGlow> with TickerProviderStateMixin {
  late final AnimationController _breath = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500));
  late final AnimationController _burst = AnimationController(vsync: this, duration: const Duration(milliseconds: 520));

  @override
  void initState() {
    super.initState();
    // Denetleyiciler ekran kapanırken ilk kez kurulmasın (kapanışta hata veriyordu).
    _breath;
    _burst;
    if (widget.active) _start();
  }

  void _start() {
    if (widget.reduced) return;
    _burst.forward(from: 0);
    _breath.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(covariant _TurnGlow old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) _start();
    if (!widget.active && old.active) {
      _breath.stop();
      _burst.reset();
    }
  }

  @override
  void dispose() {
    _breath.dispose();
    _burst.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.active) return widget.child;
    // Nefes ışığı sürekli oynar: kendi katmanında çizilir, oyuncu kartı ise
    // ayrı katmanda bir kez çizilip yeniden kullanılır. Böylece sıra kimdeyse
    // her karede bütün masa yeniden boyanmaz.
    return RepaintBoundary(child: AnimatedBuilder(
      animation: Listenable.merge([_breath, _burst]),
      builder: (context, child) {
        final b = widget.reduced ? .6 : _breath.value;
        final burst = widget.reduced ? 0.0 : Curves.easeOut.transform(1 - _burst.value) * (_burst.isAnimating ? 1 : 0);
        // Belirgin ama göz almayan: ince çizgi, yumuşak ve kısa ışık.
        final glow = OkeyXColors.neon.withValues(alpha: .10 + .10 * b + .16 * burst);
        final deco = BoxDecoration(
          borderRadius: BorderRadius.circular(widget.radius + 2),
          border: Border.all(color: OkeyXColors.neon.withValues(alpha: .50 + .22 * b + .2 * burst), width: 1.3 + .6 * burst),
          boxShadow: [BoxShadow(color: glow, blurRadius: 5 + 4 * b + 8 * burst)],
        );
        return Transform.scale(
          scale: 1 + .03 * burst,
          child: Stack(clipBehavior: Clip.none, children: [
            child!,
            Positioned(left: -2, right: -2, top: -2, bottom: -2, child: IgnorePointer(child: DecoratedBox(decoration: deco))),
          ]),
        );
      },
      child: RepaintBoundary(child: widget.child),
    ));
  }
}


/// Mağaza çerçevesi: iki tonlu parlak halka + çerçeveye özgü süs (statik,
/// RepaintBoundary içinde bir kez çizilir; kare başına maliyeti yoktur).
class _FrameRingPainter extends CustomPainter {
  _FrameRingPainter(this.color, this.id);
  final Color color;
  final String id;

  @override
  void paint(Canvas canvas, Size s) {
    final c = s.center(Offset.zero);
    final r = s.shortestSide / 2;
    final rect = Rect.fromCircle(center: c, radius: r * .93);
    final light = Color.lerp(color, Colors.white, .55)!;
    final dark = Color.lerp(color, Colors.black, .45)!;
    canvas.drawCircle(c, r * .93, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = r * .13
      ..shader = SweepGradient(colors: [light, color, dark, color, light]).createShader(rect));
    canvas.drawCircle(c, r * .99, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = r * .03
      ..color = light.withValues(alpha: .8));
    canvas.drawCircle(c, r * .86, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = r * .025
      ..color = Colors.black.withValues(alpha: .35));
    // süsler: üstte amblem + yanlarda taşlar
    final gem = Paint()..color = light;
    for (final a in const [-2.4, -.74, 2.4, .74]) {
      final p = c + Offset(math.cos(a) * r * .93, math.sin(a) * r * .93);
      canvas.drawCircle(p, r * .06, Paint()..color = dark);
      canvas.drawCircle(p, r * .04, gem);
    }
    final top = c + Offset(0, -r * .93);
    final emblem = switch (id) {
      'frame_gold' || 'frame_veteran' || 'frame_founder' || 'frame_royal' => 'crown',
      'frame_ember' || 'frame_dragon' => 'fire',
      'frame_neon' => 'lightning',
      'frame_sakura' => 'rose',
      _ => '',
    };
    if (emblem.isNotEmpty) {
      GiftArt.draw(canvas, emblem, top, r * .42);
    } else {
      canvas.drawPath(GiftArt.star(4, r * .14, r * .04, at: top), Paint()..color = light);
    }
  }

  @override
  bool shouldRepaint(covariant _FrameRingPainter old) => old.color != color || old.id != id;
}


/// Bekleme odasının büyük eylem düğmesi (HAZIRIM / OYUNU BAŞLAT). Hazır ya da
/// başlatılabilir durumdayken altın ışık nabız gibi atar.
class _ReadyCta extends StatefulWidget {
  final String label;
  final IconData icon;
  final VoidCallback? onTap;
  final OkxButtonStyle style;
  final bool glowing;
  final double height;
  const _ReadyCta({required this.label, required this.icon, required this.onTap, required this.style, required this.glowing, this.height = 54});

  @override
  State<_ReadyCta> createState() => _ReadyCtaState();
}

class _ReadyCtaState extends State<_ReadyCta> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant _ReadyCta oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    if (widget.glowing && !okxReduceMotion(context)) {
      if (!_c.isAnimating) _c.repeat(reverse: true);
    } else {
      _c.stop();
      _c.value = 0;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(child: _paintIsolated(context));

  // Sürekli oynayan animasyon kendi katmanında çizilir: her karede
  // bütün ekran değil yalnız bu parça boyanır (kasma/geç dokunma).
  Widget _paintIsolated(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, child) => DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(widget.height),
          boxShadow: widget.glowing ? [BoxShadow(color: const Color(0xFFFFC845).withValues(alpha: .25 + .35 * _c.value), blurRadius: 14 + 12 * _c.value, spreadRadius: 1)] : null,
        ),
        child: child,
      ),
      child: OkxButton(label: widget.label, icon: widget.icon, style: widget.style, height: widget.height, fontSize: 14, expand: true, padding: const EdgeInsets.symmetric(horizontal: 10), onTap: widget.onTap),
    );
  }
}

/// Turbo yıldızı: parlak altın, iç ışıklı, arkasında hale ve kıvılcım izi.
class _GlowStarPainter extends CustomPainter {
  _GlowStarPainter(this.t);
  final double t;
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    canvas.drawCircle(c, r, Paint()..shader = RadialGradient(colors: [const Color(0xAAFFD45A), const Color(0x00FFB52E)]).createShader(Rect.fromCircle(center: c, radius: r)));
    Path star(double ro, double ri) {
      final p = Path();
      for (var i = 0; i < 10; i++) {
        final a = -math.pi / 2 + i * math.pi / 5;
        final rr = i.isEven ? ro : ri;
        final pt = c + Offset(math.cos(a), math.sin(a)) * rr;
        i == 0 ? p.moveTo(pt.dx, pt.dy) : p.lineTo(pt.dx, pt.dy);
      }
      return p..close();
    }
    final outer = star(r * .62, r * .27);
    canvas.drawPath(outer.shift(const Offset(0, 2)), Paint()..color = const Color(0x66000000));
    canvas.drawPath(outer, Paint()..shader = const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFFFF6C8), Color(0xFFFFC531), Color(0xFFC77A12)]).createShader(Rect.fromCircle(center: c, radius: r * .62)));
    canvas.drawPath(star(r * .36, r * .16), Paint()..color = const Color(0x99FFFFFF));
    canvas.drawPath(outer, Paint()..style = PaintingStyle.stroke..strokeWidth = 1.2..color = const Color(0xFF8A5A14));
    // parıltı çizgileri
    final sp = Paint()..color = Colors.white.withValues(alpha: .7 * math.sin(t * math.pi))..strokeWidth = 1.4..strokeCap = StrokeCap.round;
    canvas.drawLine(c + Offset(-r, 0), c + Offset(r, 0), sp);
    canvas.drawLine(c + Offset(0, -r), c + Offset(0, r), sp);
  }
  @override
  bool shouldRepaint(_GlowStarPainter old) => old.t != t;
}

/// Ekranda süzülen tek bir taş (atma, çekme, açma, rakip atışı).
class _TileFlight {
  _TileFlight({
    required this.id,
    required this.from,
    required this.to,
    this.tile,
    this.faceDown = false,
    this.ms = 300,
    this.arc = 0,
    this.endScale = 1,
    this.fadeOut = false,
    this.delayMs = 0,
    this.hold = false,
    this.waitDiscardId,
    this.hand = false,
    this.skinId,
  });
  /// Taşın sahibinin kaplaması; boşsa bizimki.
  final String? skinId;
  final int id;
  final Rect from, to;
  final Map<String, dynamic>? tile;
  final bool faceDown;
  final int ms;
  final double arc, endScale;
  final bool fadeOut;
  final int delayMs;
  final bool hold;
  final String? waitDiscardId;
  /// Okey Plus gibi: taşı bir el alıp ıstakaya getirir.
  final bool hand;
  bool landed = false;
  VoidCallback? onLand;
}


/// Istaka taşı için Draggable: varsayılan 18 px yerine 5 px eşikle başlar.
/// Parmak kıpırdar kıpırdamaz taş peşinden gelir; "yapışıp sonra zıplama" yok.
class _FastDraggable<T extends Object> extends Draggable<T> {
  const _FastDraggable({
    super.key,
    required super.child,
    required super.feedback,
    super.data,
    super.childWhenDragging,
    super.dragAnchorStrategy,
    super.feedbackOffset,
    super.maxSimultaneousDrags,
    super.onDragStarted,
    super.onDragUpdate,
    super.onDragEnd,
    super.rootOverlay,
    super.hitTestBehavior,
  });

  @override
  MultiDragGestureRecognizer createRecognizer(GestureMultiDragStartCallback onStart) =>
      ImmediateMultiDragGestureRecognizer(allowedButtonsFilter: allowedButtonsFilter)
        ..gestureSettings = const DeviceGestureSettings(touchSlop: 10)
        ..onStart = onStart;
}


/// Çerçeveli avatarın dışında, çerçevenin üstünde dönen süre halkası.
class _TurnRingPainter extends CustomPainter {
  const _TurnRingPainter({required this.fraction, required this.danger});
  final double fraction;
  final bool danger;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size;
    final stroke = (size.width * .035).clamp(2.0, 4.0);
    final rect = r.deflate(stroke);
    final color = danger ? const Color(0xFFFF4D5E) : const Color(0xFF7CF2B8);
    canvas.drawArc(rect, 0, math.pi * 2, false, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = const Color(0x88000000));
    canvas.drawArc(rect, -math.pi / 2, math.pi * 2 * fraction.clamp(0.0, 1.0), false, Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = stroke
      ..color = color
      ..maskFilter = const MaskFilter.blur(BlurStyle.solid, 2));
  }

  @override
  bool shouldRepaint(covariant _TurnRingPainter old) => old.fraction != fraction || old.danger != danger;
}

/// Açılış sayacı rakamı: değer değişince 150 ms'de sayarak yeni değere gider,
/// artışta yeşil, azalışta kırmızı kısa bir parlama yapar (per kurunca /
/// bozunca etkisi bir bakışta görünür).
class _FlashCount extends StatefulWidget {
  const _FlashCount({required this.value, required this.builder, this.reduced = false});
  final int value;
  final bool reduced;
  final Widget Function(int value, Color? flash) builder;

  @override
  State<_FlashCount> createState() => _FlashCountState();
}

class _FlashCountState extends State<_FlashCount> with SingleTickerProviderStateMixin {
  // 400 ms: ilk 150 ms sayma, parlama 400 ms boyunca söner.
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 400), value: 1);
  late int _from = widget.value;
  int _dir = 0;

  double get _countT => Curves.easeOutCubic.transform((_c.value / .375).clamp(0.0, 1.0));
  int get _shown => (_from + (widget.value - _from) * _countT).round();

  @override
  void didUpdateWidget(covariant _FlashCount old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value) {
      final shown = (_from + (old.value - _from) * _countT).round();
      _from = shown;
      _dir = widget.value > shown ? 1 : -1;
      if (widget.reduced) {
        _c.value = 1;
      } else {
        _c.forward(from: 0);
      }
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final t = _c.value;
          final base = _dir > 0 ? const Color(0xFF5DF2A6) : const Color(0xFFFF6B6B);
          // Rakam şeffaflaşmaz: ~240 ms tam renk, sonra normal rengine döner.
          final flash = _dir == 0 || t >= .6 ? null : base;
          return Transform.scale(
            scale: 1 + .12 * (1 - _countT),
            child: widget.builder(_shown, flash),
          );
        },
      );
}

/// Ayrılma hatası aslında "zaten masadan çıktın" mı demek? (Koltuk anahtarı
/// geçersiz, oda yok, koltuk boş.) Öyleyse oyuncu lobiye geçirilir.
bool leaveErrorMeansAlreadyLeft(String error) {
  const codes = ['room_not_found', 'invalid_reconnect_token', 'seat_not_found', 'not_seated', 'http_401', 'http_404'];
  return codes.any(error.contains);
}

/// Maç sonu seçiminden sonra "altın yetmiyor" ekranı gerekir mi? MENÜ her
/// zaman doğrudan lobiye gider; yalnız TEKRAR OYNA bakiyeye bakar.
bool matchEndNeedsCoins(String? choice, Map<String, dynamic> st, int? balanceAfter) {
  if (choice != 'rematch') return false;
  if (tableOutOfCoins(st)) return true;
  final required = int.tryParse('${st['required_balance'] ?? ''}') ?? 0;
  return balanceAfter != null && required > 0 && balanceAfter < required;
}

/// Masadaki oyuncunun bu masa için altını yetmiyor mu (maç dışında)?
bool tableOutOfCoins(Map<String, dynamic> st) {
  if (st['practice'] == true || st['spectator'] == true) return false;
  final required = int.tryParse('${st['required_balance'] ?? ''}') ?? 0;
  if (required <= 0) return false;
  if (st['viewer_chips'] == null) return false;
  final chips = int.tryParse('${st['viewer_chips']}') ?? 0;
  final phase = '${st['phase']}';
  final betweenMatches = phase == 'waiting' || (phase == 'finished' && st['match_finished'] == true);
  return betweenMatches && chips < required;
}

/// Hediye kuyruğu (madde 5): aynı anda çok hediye gelince sıra uzayıp
/// dakikalarca gecikmesin. En fazla [max] bekleyen tutulur; fazlası için önce
/// en eski KÜÇÜK hediyeler atlanır (büyük hediyeler ve sıranın sonu korunur).
/// Atlanan hediyeler sohbet geçmişinde görünmeye devam eder.
void trimGiftQueue(List<Map<String, dynamic>> queue, bool Function(Map<String, dynamic>) isBig, {int max = 6}) {
  while (queue.length > max) {
    final i = queue.indexWhere((g) => !isBig(g));
    if (i < 0 || i >= queue.length - 1) {
      queue.removeAt(0);
    } else {
      queue.removeAt(i);
    }
  }
}
