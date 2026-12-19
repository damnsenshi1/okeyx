import 'package:shared_preferences/shared_preferences.dart';
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/app_theme.dart';
import '../../core/game_audio.dart';
import '../../core/app_updater.dart';
import '../onboarding/onboarding_overlay.dart';
import '../tutorial/guided_tutorial.dart';
import 'reward_fx.dart';
import 'lobby_intro.dart';
import '../../core/live_features.dart';
import '../../core/remote_config.dart';
import '../../core/telemetry.dart';
import '../../widgets/game_mode_picker.dart';
import '../../widgets/okx_kit.dart';
import '../../core/cosmetic_catalog.dart';
import '../../widgets/fee_picker.dart';
import '../../widgets/okx_ds.dart';
import '../../design/okx_assets.dart';
import 'lobby_home.dart';
import '../../widgets/reconnect_splash.dart';
import '../../widgets/invite_toast.dart';
import '../../core/live_hub.dart';
import '../../core/network_poll_policy.dart';
import '../../core/permissions_gate.dart';
import '../live/live_screen.dart';
import '../notifications/notifications_panel.dart';
import '../community/support_screen.dart';
import '../community/chat_screen.dart';
import '../community/owner_center.dart';
import '../community/lobby_chat_dock.dart';
import '../community/assistant_screen.dart';
import '../community/blocked_screen.dart';
import '../community/player_profile_sheet.dart';
import '../community/dm_screen.dart';
import '../community/social_sheets.dart';
import '../community/wallet_history_screen.dart';
import '../../widgets/tile_widget.dart';
import '../../widgets/premium_radio_panel.dart';
import '../auth/auth_service.dart';
import '../auth/profile_repository.dart';
import '../lobby/lobby_api.dart';
import '../../core/crash_reporter.dart';
import '../../core/push_service.dart';
import '../tutorial/tutorial_screen.dart';
import '../tournament/tournament_screen.dart';
import '../phase4/phase4_screen.dart';
import '../phase4/chance_hall.dart';
import '../fun/food_reward.dart';
import '../fun/fun_village_screen.dart';
import '../fun/daily_hub_widgets.dart';
import '../../widgets/animated_frame.dart';
import '../phase4/staff_console.dart';
import '../phase4/ad_service.dart';
import '../settings/settings_screen.dart';
import '../spectator/yanci_center_screen.dart';
import '../table/table_screen.dart';

class HomeShell extends StatefulWidget {
  final PlayerBundle bundle;
  final MobileRemoteConfig remoteConfig;
  final ProfileRepository repository;
  final AuthService auth;
  final ValueChanged<PlayerBundle> onBundleChanged;

  const HomeShell({
    super.key,
    required this.bundle,
    required this.remoteConfig,
    required this.repository,
    required this.auth,
    required this.onBundleChanged,
  });

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  final AdService _interstitialAds = AdService();
  late PlayerProfile _profile = widget.bundle.profile;
  late UserPreferences _preferences = widget.bundle.preferences;
  late LobbyApiClient _api;
  Timer? _updateTimer;
  Timer? _roomTimer;
  Timer? _socialTimer;
  Timer? _alertTimer;
  bool _alertBusy = false;
  DateTime _lastAlertsPoll = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _activityTimer;
  final TextEditingController _playerSearchController = TextEditingController();

  int _selected = 0;
  String _friendTab = 'online';
  bool _loading = false;
  bool _busy = false;
  bool _refreshingLiveHub = false;
  String _message = '';

  Map<String, dynamic> _account = const {};
  List<Map<String, dynamic>> _rooms = const [];
  String _roomFilter = 'all';
  Map<String, dynamic> _missions = const {};
  Map<String, dynamic> _social = const {};
  Map<String, dynamic> _notifications = const {};
  Map<String, dynamic> _referral = const {};
  Map<String, dynamic> _canak = const {};
  Map<String, dynamic> _season = const {};
  Map<String, dynamic> _clubs = const {};
  Map<String, dynamic> _leaderboard = const {};
  Map<String, dynamic> _rewardConfig = const {};
  Map<String, dynamic> _phase4Hub = const {};
  List<Map<String, dynamic>> _activity = const [];
  int _activityIndex = 0;
  OkeyXNowPlaying _nowPlaying = const OkeyXNowPlaying('', '');
  Timer? _nowPlayingTimer;
  List<Map<String, dynamic>> _searchResults = const [];
  GameSession? _resumeSession;
  OkeyXLiveFeatures _liveFeatures = const OkeyXLiveFeatures();
  bool _staffFallback = false;
  Map<String,dynamic> _staffFallbackData = const {};

  bool _turbo = false;
  String _variant = 'non_fold';
  String _lastRuleVariant = 'non_fold';
  String _teamMode = 'solo';
  bool _assisted = true;
  int _rounds = 1;
  int _entryFee = 5000;
  int _turnSeconds = 35;
  String _leagueScope = 'global';
  String _gameCategory = 'Tümü';


  bool get _isStaff => _map(_phase4Hub['staff'])['enabled'] == true || _staffFallback;
  List<Map<String, dynamic>> get _liveEvents => _list(_phase4Hub['live_events']).map(_map).toList();
  bool get _socialLocked => _social['requires_account_link'] == true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _api = LobbyApiClient(_profile);
    CrashReporter.playerId = _profile.userId;
    _account = <String,dynamic>{
      'id': _profile.userId,
      'name': _profile.displayName,
      'chips': _profile.coins,
      'diamonds': _profile.diamonds,
      'level': _profile.level,
      'xp': _profile.xp,
      'stats': <String,dynamic>{'games': _profile.gamesPlayed, 'wins': _profile.wins},
    };
    _phase4Hub = <String,dynamic>{
      'wallet': <String,dynamic>{'coins': _profile.coins, 'diamonds': _profile.diamonds, 'tickets': 3},
    };
    unawaited(GameAudio.setVolumes(music:_preferences.musicVolume,radio:_preferences.radioVolume,ambience:_preferences.ambienceVolume,sfx:_preferences.sfxVolume));
    unawaited(GameAudio.sfx('lobby_sting', enabled: _preferences.soundEnabled, volume: .72));
    unawaited(_loadLiveAudio());
    unawaited(_loadRewardState());
    unawaited(_loadStaffFallback());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Future<void>.delayed(const Duration(milliseconds: 420), () {
        if (mounted) unawaited(_maybeOnboard());
      });
      // Güncelleme sorusu günlük ödül ekranıyla üst üste binmesin.
      Future<void>.delayed(const Duration(seconds: 9), () {
        if (mounted) unawaited(AppUpdater.checkAndPrompt(context));
      });
    });
    Future<void>.delayed(const Duration(milliseconds: 2400), () {
      if (mounted && _preferences.soundEnabled) unawaited(GameAudio.prewarm());
    });
    unawaited(_loadHub(first: true));
    // Önceki oturumda gösterilemeyen maç ödülü varsa lobiye girişte göster.
    Future<void>.delayed(const Duration(seconds: 5), () {
      if (mounted && !_tableOpen) unawaited(_showMatchFood());
    });
    Future<void>.delayed(const Duration(seconds: 9), () {
      if (mounted) unawaited(_setupPush());
    });
    // Masadayken lobi arkada açık kalır: oda listesi/canlı lobi yenilemesi yapılmaz
    // (gereksiz trafik ve pil). Varlık nabzı sürer.
    _roomTimer = Timer.periodic(const Duration(seconds: 6), (_) {
      if (mounted && _fg && !_busy && !_tableOpen && _selected == 1) unawaited(_refreshRooms());
    });
    // WebSocket bildirimi anında taşır. HTTP yalnız yedektir: canlı hatta
    // dakikada bir, kopuk hatta 12 saniyede bir yokla.
    _alertTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (!mounted || !_fg) return;
      final now = DateTime.now();
      if (now.difference(_lastAlertsPoll) < alertRefreshInterval(liveHubConnected: LiveHub.instance.connected)) return;
      _lastAlertsPoll = now;
      unawaited(_pollAlerts());
    });
    _updateTimer = Timer.periodic(const Duration(minutes: 30), (_) {
      if (mounted) unawaited(AppUpdater.checkAndPrompt(context));
    });
    _socialTimer = Timer.periodic(const Duration(seconds: 25), (_) {
      if (!_fg) return; // arka plandayken lobi yoklaması yok (trafik/pil)
      if (mounted && !_busy && !_tableOpen) unawaited(_refreshLiveHub());
      if (mounted) unawaited(_api.presencePing());
    });
    _nowPlayingTimer = Timer.periodic(const Duration(seconds: 18), (_) { if (mounted && _fg && !_tableOpen && _preferences.radioEnabled) unawaited(_refreshNowPlaying()); });
    _activityTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      // Lobi görünmüyorken (masa, izleme, mağaza vb. üstte) akış döndürülmez:
      // arkadaki büyük lobi ekranı boşuna yeniden kurulmaz.
      if (!mounted || !_fg || _tableOpen || ModalRoute.of(context)?.isCurrent == false) return;
      if (_activity.isNotEmpty) setState(() => _activityIndex = (_activityIndex + 1) % _activity.length);
    });
    _liveSub = LiveHub.instance.events.listen(_onLiveEvent);
    unawaited(_loadLastGlobalChat());
    // Asistanın "Oda Bul'u aç", "Market'i aç" gibi düğmeleri lobi ekranlarına götürür.
    AssistantScreen.navigate = (target) {
      if (!mounted) return;
      switch (target) {
        case 'find_room':
          _go(1);
        case 'store':
          _goPhase4(0);
        case 'friends':
          _go(3);
        case 'village':
          _openFunVillage();
        case 'chance':
          _go(5);
      }
    };
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_refreshDmUnread()));
  }

  StreamSubscription<Map<String, dynamic>>? _liveSub;
  // Ana Sayfa sohbet şeridi: son global mesaj (taze ise gösterilir).
  Map<String, dynamic>? _lastGlobalChat;

  void _startLiveHub() {
    final token = _api.accountToken ?? '';
    if (token.isNotEmpty) LiveHub.instance.start(_api.playerId, token);
  }

  /// Canlı hattan gelen olaylar: davet ve bildirim anında işlenir (yoklama
  /// beklenmez). Aynı bildirim kimliği ikinci kez gösterilmez.
  void _onLiveEvent(Map<String, dynamic> ev) {
    if (!mounted) return;
    final type = '${ev['type'] ?? ''}';
    if (type == 'live_connected') {
      _lastAlertsPoll = DateTime.now();
      unawaited(_pollAlerts());
      return;
    }
    if (type == 'notification') {
      final n = _map(ev['notification']);
      if (n.isEmpty) return;
      final rows = _notificationRows;
      if (rows.any((x) => '${x['id']}' == '${n['id']}')) return;
      setState(() => _notifications = {..._notifications, 'notifications': [n, ...rows]});
      _notiTick.value++;
      _checkInvites();
      unawaited(_checkWalletEvents());
    } else if (type == 'sanction') {
      _flash('Yönetim hesabına bir işlem uyguladı. Bildirimlerine bak.');
      _restrictionShown = false;
      unawaited(_refreshEconomy().then((_) => _maybeShowRestriction()));
    } else if (type == 'chat' && '${ev['channel']}' == 'global' && ev['message'] is Map) {
      setState(() => _lastGlobalChat = Map<String, dynamic>.from(ev['message'] as Map));
    } else if (type == 'dm' && '${ev['to']}' == _api.playerId) {
      setState(() => _dmUnread++);
    } else if (type == 'appeal_decided') {
      _flash(ev['accepted'] == true ? 'İtirazın kabul edildi, cezan kaldırıldı.' : 'İtirazın sonuçlandı. Bildirimlerine bak.');
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _roomTimer?.cancel();
    _updateTimer?.cancel();
    _socialTimer?.cancel();
    _alertTimer?.cancel();
    _pushInSub?.cancel();
    _activityTimer?.cancel();
    _nowPlayingTimer?.cancel();
    _pushTapSub?.cancel();
    _liveSub?.cancel();
    AssistantScreen.navigate = null;
    LiveHub.instance.stop();
    _inviteEntry?.remove();
    _inviteEntry = null;
    _playerSearchController.dispose();
    _api.dispose();
    unawaited(GameAudio.stopLobby());
    unawaited(GameAudio.stopRadio());
    unawaited(GameAudio.stopAmbience());
    super.dispose();
  }

  /// Sunucudan ilk cüzdan gelene kadar eski (telefonda kayıtlı) sayı gösterilmez.
  bool _walletSynced = false;
  int get _chips => _integer(_account['chips'], fallback: _profile.coins);
  int get _level => _integer(_account['level'], fallback: _profile.level);
  int get _xp => _integer(_account['xp'], fallback: _profile.xp);
  Map<String, dynamic> get _stats => _map(_account['stats']);
  List<Map<String, dynamic>> get _friends => _list(_social['friends']).map(_map).toList();
  List<Map<String, dynamic>> get _requests => _list(_social['requests']).map(_map).toList();
  List<Map<String, dynamic>> get _recent => _list(_social['recent_players']).map(_map).toList();
  Set<String> get _sentFriendRequests => _list(_social['sent_requests']).map((x) => '$x').toSet();
  List<Map<String, dynamic>> get _notificationRows => _list(_notifications['notifications']).map(_map).toList();


  Future<T> _safe<T>(Future<T> future, T fallback, String tag) async {
    try {
      return await future.timeout(const Duration(seconds: 4));
    } catch (e) {
      debugPrint('OKEYX_SOFT_FAIL[$tag] $e');
      return fallback;
    }
  }

  /// Yeni oyuncu karşılaması (bir kez). Hoş geldin hediyesi 1.000.000 altın
  /// sunucuda hesap açılırken yüklenir; burada kutlanır.
  Future<void> _maybeOnboard() async {
    // Karşılama yalnız gerçekten yeni oyuncuya: daha önce oynamış hesapta
    // (telefon değişse ya da uygulama yeniden kurulsa da) tekrar çıkmaz.
    // Bu an hesap sunucudan henüz gelmemiş olabilir: telefondaki sayı 0 diye
    // eski oyuncuya karşılama gösterilmesin, günlük ödül de atlanmasın diye
    // hesabın gelmesi kısa süre beklenir.
    for (var i = 0; i < 8 && !_walletSynced && mounted; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    if (!mounted) return;
    final games = _integer(_map(_account['stats'])['games'], fallback: _profile.gamesPlayed);
    if (games > 0) {
      await OkxOnboarding.markDone(_profile.userId);
    } else if (await OkxOnboarding.shouldShow(_profile.userId) && mounted) {
      // Sahip kararı (14.12): yeni oyuncuya ilk girişte 101 öğreticisi doğrudan
      // açılır (Okey Plus gibi), ATLA ile geçilir. Sonra hoş geldin ekranı.
      if (!await TutorialProgress.seen(_profile.userId, '101') && mounted) {
        final r = await _runGuidedTutorial('101');
        if (!mounted) return;
        if (r == 'practice') {
          await OkxOnboarding.markDone(_profile.userId);
          return;
        }
      }
      final next = await OkxOnboarding.show(context, userId: _profile.userId, name: _profile.displayName, sound: _preferences.soundEnabled);
      if (!mounted) return;
      if (next == 'practice') unawaited(_practicePlay());
      if (next == 'tutorial') unawaited(_openTutorial());
      return;
    }
    // Lobi girişi bitince günlük ödül (günde ilk açılışta bir kez).
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    if (!mounted) return;
    await _maybeDailySplash();
    if (mounted) unawaited(_maybeLastMatchCard());
  }

  /// Masadan çıkmış / bağlantısı kopmuş oyuncuya son maçın sonucu (bir kez).
  String? _freshChatLine() {
    final m = _lastGlobalChat;
    if (m == null || m['deleted'] == true) return null;
    final at = _integer(m['at']);
    if (at <= 0 || DateTime.now().millisecondsSinceEpoch ~/ 1000 - at > 600) return null;
    final text = '${m['text'] ?? ''}'.trim();
    if (text.isEmpty) return null;
    return '${m['name'] ?? 'Oyuncu'}: $text';
  }

  Future<void> _loadLastGlobalChat() async {
    try {
      final out = await _api.chatHistory('global', limit: 1);
      final rows = out['messages'] is List ? out['messages'] as List : const [];
      if (!mounted || rows.isEmpty) return;
      setState(() => _lastGlobalChat = Map<String, dynamic>.from(rows.last as Map));
    } catch (_) {}
  }

  Future<void> _maybeLastMatchCard() async {
    try {
      final lm = _map(_account['last_match']);
      if (lm.isEmpty || lm['away'] != true) return;
      final id = '${lm['id'] ?? ''}';
      if (id.isEmpty) return;
      final prefs = await SharedPreferences.getInstance();
      final key = 'okx_last_match_seen_${_profile.userId}';
      if (prefs.getString(key) == id) return;
      await prefs.setString(key, id);
      if (!mounted) return;
      final delta = _integer(lm['delta']);
      final left = '${lm['kind']}' == 'left';
      final rank = _integer(lm['rank']);
      final win = delta > 0;
      final color = win ? OkeyXColors.mint : (delta < 0 ? const Color(0xFFFF8FA2) : Colors.white70);
      await showDialog<void>(
        context: context,
        builder: (dc) => OkxAlert(
          title: Text(left ? 'Masadan ayrıldın' : 'Son maçın bitti'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${lm['room'] ?? 'Masa'}${lm['turbo'] == true ? ' • TURBO' : ''}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Colors.white70)),
            const SizedBox(height: 8),
            Text(
              left
                  ? 'Maç sürerken çıktığın için giriş ücretin ceza olarak düşüldü; yerine bot oynadı.'
                  : 'Sen masada yokken yerine bot oynadı${rank > 0 ? ' ve $rank. oldun' : ''}.',
              style: const TextStyle(fontSize: 13, height: 1.35),
            ),
            const SizedBox(height: 12),
            Row(children: [
              Icon(win ? Icons.trending_up_rounded : Icons.trending_down_rounded, color: color),
              const SizedBox(width: 8),
              Text('${delta > 0 ? '+' : ''}${okxFormat(delta)} altın', style: TextStyle(fontFamily: OkeyXFonts.number, fontSize: 22, color: color)),
            ]),
          ]),
          actions: [TextButton(onPressed: () => Navigator.pop(dc), child: const Text('TAMAM'))],
        ),
      );
    } catch (_) {}
  }

  Future<void> _maybeDailySplash() async {
    try {
      // Bugünkü ödül alınana kadar her açılışta çıkar (alınınca o gün bir daha çıkmaz).
      // Hesap durumu gelsin (en fazla ~4 sn bekle).
      for (var i = 0; i < 8 && _map(_account['daily']).isEmpty && mounted; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
      final daily = _map(_account['daily']);
      if (!mounted || '${daily['last_claim_day'] ?? ''}' == _todayKey) return;
      final yesterday = DateTime.now().toUtc().add(const Duration(hours: 3)).subtract(const Duration(days: 1));
      final yKey = '${yesterday.year.toString().padLeft(4, '0')}-${yesterday.month.toString().padLeft(2, '0')}-${yesterday.day.toString().padLeft(2, '0')}';
      final streak = '${daily['last_claim_day'] ?? ''}' == yKey ? _integer(daily['streak']) : 0;
      final rewards = _list(_map(_map(_rewardConfig)['daily'])['rewards']).map(_integer).toList();
      if (!mounted) return;
      await showGeneralDialog<void>(
        context: context,
        barrierDismissible: false,
        barrierLabel: 'Günlük ödül',
        barrierColor: const Color(0xCC07021A),
        transitionDuration: const Duration(milliseconds: 380),
        transitionBuilder: (c, a, _, child) => Opacity(opacity: a.value, child: Transform.scale(scale: .85 + .15 * Curves.easeOutBack.transform(a.value), child: child)),
        pageBuilder: (c, _, __) => DailyRewardSplash(
          rewards: rewards,
          streakBefore: streak,
          sound: _preferences.soundEnabled,
          onClaim: () async {
            try {
              final out = await _api.daily();
              if (out['ok'] != true) return null;
              final accountState = _map(out['account']);
              final st = _integer(out['streak'], fallback: 1);
              if (mounted) {
                setState(() => _account = {..._account, ...accountState, 'daily': {..._map(accountState['daily']), 'last_claim_day': _todayKey, 'streak': st}});
              }
              unawaited(_refreshAccountBits());
              return (_integer(out['reward']), st);
            } catch (_) {
              return null;
            }
          },
        ),
      );
    } catch (_) {}
  }

  // ignore: unused_element
  Future<void> _maybeShowWelcomeBonus() async {
    try {
      final raw = await Supabase.instance.client.rpc('okeyx_welcome_bonus_status');
      final status = _map(raw);
      if (!mounted || status['ok'] != true || status['available'] != true) return;
      final claimed = await showGeneralDialog<bool>(
        context: context,
        barrierDismissible: false,
        barrierLabel: 'Hoş geldin bonusu',
        barrierColor: const Color(0xE6040010),
        transitionDuration: (_preferences.reducedMotionEnabled || _preferences.dataSaverEnabled)
            ? Duration.zero
            : const Duration(milliseconds: 240),
        transitionBuilder: (_, animation, __, child) => FadeTransition(
          opacity: animation,
          child: ScaleTransition(
            scale: Tween<double>(begin: .94, end: 1).animate(
              CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
            ),
            child: child,
          ),
        ),
        pageBuilder: (dialogContext, _, __) => Material(
          color: Colors.transparent,
          child: SafeArea(
            minimum: const EdgeInsets.all(8),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final compact = constraints.maxHeight < 430 || constraints.maxWidth < 620;
                final dialogWidth = math.min(360.0, constraints.maxWidth - 16).clamp(250.0, 360.0).toDouble();
                final maxHeight = (constraints.maxHeight - 12).clamp(240.0, 560.0).toDouble();
                final heroSize = compact ? 50.0 : 66.0;
                return Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: dialogWidth, maxHeight: maxHeight),
                    child: Container(
                      width: dialogWidth,
                      padding: EdgeInsets.fromLTRB(compact ? 14 : 22, compact ? 11 : 18, compact ? 14 : 22, compact ? 11 : 18),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(compact ? 20 : 28),
                        gradient: const LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [Color(0xFF38246F), Color(0xFF1E143B), Color(0xFF120C22)],
                        ),
                        border: Border.all(color: OkeyXColors.gold, width: 1.5),
                        boxShadow: const [BoxShadow(color: Color(0x66F4C542), blurRadius: 28)],
                      ),
                      child: SingleChildScrollView(
                        physics: const ClampingScrollPhysics(),
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          SizedBox(
                            width: heroSize + 24,
                            height: heroSize + 12,
                            child: Stack(alignment: Alignment.center, children: [
                              Icon(Icons.auto_awesome_rounded, size: heroSize + 20, color: OkeyXColors.gold.withValues(alpha: .14)),
                              Container(
                                width: heroSize,
                                height: heroSize,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: OkeyXColors.gold.withValues(alpha: .13),
                                  border: Border.all(color: OkeyXColors.gold.withValues(alpha: .50), width: 1.3),
                                ),
                                child: Icon(Icons.monetization_on_rounded, color: OkeyXColors.gold, size: heroSize * .58),
                              ),
                            ]),
                          ),
                          Text(
                            'HOŞ GELDİN!',
                            maxLines: 1,
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: compact ? 16 : 21, fontWeight: FontWeight.w900, color: Colors.white, letterSpacing: .6),
                          ),
                          SizedBox(height: compact ? 2 : 4),
                          Text(
                            'OkeyX masalarına ilk adım hediyen hazır.',
                            maxLines: 2,
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: compact ? 7.5 : 9, color: Colors.white60, fontWeight: FontWeight.w600),
                          ),
                          SizedBox(height: compact ? 8 : 13),
                          Container(
                            width: double.infinity,
                            padding: EdgeInsets.symmetric(vertical: compact ? 7 : 11, horizontal: 8),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(15),
                              color: OkeyXColors.gold.withValues(alpha: .09),
                              border: Border.all(color: OkeyXColors.gold.withValues(alpha: .28)),
                            ),
                            child: Column(mainAxisSize: MainAxisSize.min, children: [
                              Text('BAŞLANGIÇ BONUSU', maxLines: 1, style: TextStyle(fontSize: compact ? 6 : 7.5, color: Colors.white54, fontWeight: FontWeight.w900, letterSpacing: .8)),
                              const SizedBox(height: 2),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text('10.000 ALTIN', style: TextStyle(fontSize: compact ? 21 : 27, color: OkeyXColors.gold, fontWeight: FontWeight.w900)),
                              ),
                            ]),
                          ),
                          SizedBox(height: compact ? 9 : 14),
                          SizedBox(
                            width: double.infinity,
                            height: compact ? 40 : 46,
                            child: FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: OkeyXColors.gold,
                                foregroundColor: const Color(0xFF191031),
                                padding: const EdgeInsets.symmetric(horizontal: 10),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                              ),
                              onPressed: () => Navigator.pop(dialogContext, true),
                              icon: Icon(Icons.redeem_rounded, size: compact ? 18 : 21),
                              label: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text('BONUSU AL', style: TextStyle(fontSize: compact ? 10 : 12, fontWeight: FontWeight.w900, letterSpacing: .6)),
                              ),
                            ),
                          ),
                          SizedBox(height: compact ? 4 : 7),
                          const Text(
                            'Bu hediye her hesapta yalnızca 1 kez alınabilir.',
                            maxLines: 2,
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 10.5, color: Colors.white38),
                          ),
                        ]),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      );
      if (claimed != true || !mounted) return;
      final claimRaw = await Supabase.instance.client.rpc('okeyx_claim_welcome_bonus');
      final out = _map(claimRaw);
      if (out['ok'] == true) {
        final coins = _integer(out['coins'], fallback: math.max(_chips, 10000));
        setState(() => _account = {..._account, 'chips': coins});
        if (_preferences.vibrationEnabled) unawaited(HapticFeedback.mediumImpact());
        unawaited(GameAudio.sfx('reward', enabled: _preferences.soundEnabled, volume: .9));
        await _showRewardBurst('HOŞ GELDİN BONUSU', 10000, Icons.redeem_rounded);
      }
    } catch (e) {
      debugPrint('OKEYX_WELCOME_BONUS $e');
    }
  }

  Future<void> _loadRewardState() async {
    try {
      final results = await Future.wait<dynamic>([
        _api.dailyRewardState().timeout(const Duration(seconds: 2)),
        _api.rewardConfig().timeout(const Duration(seconds: 2)),
      ]);
      final x = _map(results[0]);
      final cfg = _map(results[1]);
      if (!mounted || x['ok'] != true) return;
      if (cfg.isNotEmpty) _rewardConfig = cfg;
      final accountState = _map(x['account']);
      if (accountState.isNotEmpty) {
        setState(() => _account = {..._account, ...accountState});
        return;
      }
      final today = _todayKey;
      setState(() {
        _account = {..._account,
          'daily': {..._map(_account['daily']), if (x['daily_used']==true) 'last_claim_day': today},
          'wheel': {..._map(_account['wheel']), if (x['wheel_used']==true) 'last_spin_day': today},
          'chests': {..._map(_account['chests']), if (x['chest_used']==true) 'last_free_day': today},
        };
      });
    } catch (_) {}
  }

  Future<void> _refreshNowPlaying() async {
    if (!_preferences.radioEnabled || !_liveFeatures.radioEnabled || _liveFeatures.radioStations.isEmpty) return;
    final st = _liveFeatures.station(_preferences.radioStation);
    final np = await RadioNowPlayingService.fetch(st);
    if (mounted && np.available) setState(() => _nowPlaying = np);
  }

  Future<void> _loadStaffFallback() async {
    try {
      final row = await Supabase.instance.client
          .from('okeyx_staff_roles')
          .select('role,permissions,active')
          .eq('user_id', _profile.userId)
          .eq('active', true)
          .maybeSingle();
      if (!mounted || row == null) return;
      final data = <String,dynamic>{
        'enabled': true,
        'role': '${row['role'] ?? 'staff'}',
        'permissions': _list(row['permissions']),
        'source': 'supabase_fallback',
      };
      setState(() {
        _staffFallback = true;
        _staffFallbackData = data;
        final current = _map(_phase4Hub['staff']);
        if (current['enabled'] != true) _phase4Hub = {..._phase4Hub, 'staff': data};
      });
    } catch (e) {
      debugPrint('OKEYX_STAFF_FALLBACK $e');
    }
  }

  /// Kuşanılan müzik kitinin uzun parçası varsa ana müziğin yerine çalar;
  /// yoksa (ya da kit çıkarılınca) OkeyX varsayılan müziğine döner.
  void _applyMusicKit(Map<String,dynamic> hub) {
    final kit = _list(hub['cosmetics']).map(_map).where((c) => '${c['category']}' == 'music_kit' && c['equipped'] == true).firstOrNull;
    // Kuşanılan kit lobide KESİNTİSİZ döngü olarak çalar (yalnız kısa bir
    // jingle değil). Yönetimden parça adresi girildiyse o kullanılır.
    final id = kit == null ? '' : '${kit['id'] ?? ''}';
    final remote = kit == null ? '' : '${kit['track_url'] ?? ''}';
    final url = remote.startsWith('https://') ? remote : (id.startsWith('music_kit_') && id != 'music_kit_classic' ? 'asset:music/kits/$id.ogg' : '');
    Future<void>.microtask(() => GameAudio.setLobbyTrack(url, enabled: _preferences.musicEnabled));
  }

  Map<String,dynamic> _mergeStaffFallback(Map<String,dynamic> hub) {
    if (hub.containsKey('cosmetics')) _applyMusicKit(hub);
    if (!_staffFallback) return hub;
    final current = _map(hub['staff']);
    if (current['enabled'] == true) return hub;
    return {...hub, 'staff': _staffFallbackData};
  }

  Future<void> _loadLiveAudio() async {
    final f=await LiveFeatureService().load(); if(!mounted)return; setState(()=>_liveFeatures=f);
    await _applyAudio();
    unawaited(_refreshNowPlaying());
  }
  Future<void> _applyAudio() async {
    await GameAudio.setVolumes(
      music: _preferences.musicVolume,
      radio: _preferences.radioVolume,
      ambience: _preferences.ambienceVolume,
      sfx: _preferences.sfxVolume,
    );
    if (_preferences.radioEnabled && _liveFeatures.radioEnabled) {
      final st = _liveFeatures.station(_preferences.radioStation);
      try {
        await GameAudio.startRadio(source: st.source, remote: st.remote, owner: 'lobby');
      } catch (_) {
        await GameAudio.startLobby(enabled: _preferences.musicEnabled);
      }
    } else {
      await GameAudio.stopRadio();
      if (_preferences.musicEnabled) {
        await GameAudio.startLobby();
      } else {
        await GameAudio.stopLobby();
      }
    }
  }

  Future<void> _setHomeRadio(String? stationId) async {
    final next = _preferences.copyWith(
      radioEnabled: stationId != null,
      radioStation: stationId ?? _preferences.radioStation,
    );
    if (mounted) setState(() => _preferences = next);
    try {
      await widget.repository.savePreferences(next);
      widget.onBundleChanged(PlayerBundle(_profile, next));
      await _applyAudio();
      unawaited(_refreshNowPlaying());
    } catch (_) {
      _flash('Radyo tercihi kaydedilemedi.');
    }
  }

  Future<void> _showRadioMenu() async {
    if (!_liveFeatures.radioEnabled || _liveFeatures.radioStations.isEmpty) {
      _flash('Radyo kanalları şu anda yüklenemedi.');
      return;
    }
    if (_preferences.radioEnabled) await _refreshNowPlaying();
    if (!mounted) return;
    final selected = await showDialog<String>(
      context: context,
      barrierColor: const Color(0xCC00070C),
      builder: (_) => Dialog(
        insetPadding: const EdgeInsets.all(8),
        backgroundColor: Colors.transparent,
        child: PremiumRadioPanel(
          stations: _liveFeatures.radioStations,
          activeStationId: _preferences.radioStation,
          playing: _preferences.radioEnabled,
          nowPlaying: _nowPlaying,
        ),
      ),
    );
    if (selected == null) return;
    if (selected == '__off__') { await _setHomeRadio(null); return; }
    if (selected == '__play__') { await _setHomeRadio(_preferences.radioStation); return; }
    await _setHomeRadio(selected);
  }

  /// Dolu masayı izleyici olarak aç (koltuk almaz, hamle yapamaz).
  void _watchRoom(String roomId) {
    if (roomId.isEmpty) return;
    unawaited(Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => YanciTableScreen(api: _api, roomId: roomId, soundEnabled: _preferences.soundEnabled, vibrationEnabled: _preferences.vibrationEnabled),
    )));
  }

  int _funBadge = 0;

  Future<void> _loadFunBadge() async {
    try {
      final s = await _api.funSummary();
      if (mounted) setState(() => _funBadge = _integer(s['badge']));
    } catch (_) {}
  }

  void _openFunVillage() {
    unawaited(Navigator.of(context)
        .push<void>(PageRouteBuilder<void>(
          transitionDuration: const Duration(milliseconds: 380),
          pageBuilder: (_, __, ___) => FunVillageScreen(api: _api, soundEnabled: _preferences.soundEnabled, friends: _friends, onWalletChanged: () => unawaited(_refreshEconomy())),
          transitionsBuilder: (_, a, __, child) => FadeTransition(
            opacity: CurvedAnimation(parent: a, curve: Curves.easeOut),
            child: ScaleTransition(scale: Tween(begin: .96, end: 1.0).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)), child: child),
          ),
        ))
        .then((_) => _loadFunBadge()));
  }

  void _openYanciCenter() {
    unawaited(Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => YanciCenterScreen(
        api: _api,
        soundEnabled: _preferences.soundEnabled,
        vibrationEnabled: _preferences.vibrationEnabled,
      ),
    )));
  }

  Future<void> _loadHub({bool first = false}) async {
    // Render the lobby immediately from the cached Supabase profile. Network
    // bootstrap is background work and must never hold the whole UI hostage.
    try {
      // Oturum zaten varsa yenilenmez (her yenilemede anahtar dönerse açık istekler
      // geçersiz kalıp "başka cihazda açıldı" hatası veriyordu).
      final account = await _api.ensureBootstrap().timeout(const Duration(seconds: 12));
      final roomsFuture = _safe(_api.rooms(), <Map<String,dynamic>>[], 'rooms');
      final reconnectFuture = _safe<GameSession?>(_api.reconnect(), null, 'reconnect');
      final critical = await Future.wait<dynamic>([roomsFuture, reconnectFuture]);
      if (!mounted) return;
      setState(() {
        // Supabase profile wallet is durable; a fresh/restarted runtime must
        // not visually reset the player's balance to its in-memory defaults.
        final merged = Map<String,dynamic>.from(account);
        // Sunucu cüzdanı tek doğru kaynaktır: altın gönderince/kaybedince
        // eski (yüksek) Supabase değeri ekranda kalmasın.
        merged['chips'] = _integer(account['chips'], fallback: _profile.coins);
        // Altın, elmas, seviye ve XP'nin tek doğru kaynağı oyun sunucusudur.
        // Eskiden telefondaki profil ile "büyük olan" gösteriliyordu; eski
        // yüksek değer ekranda kalıp birkaç saniye sonra değişiyordu.
        merged['diamonds'] = _integer(account['diamonds'], fallback: _profile.diamonds);
        merged['level'] = _integer(account['level'], fallback: _profile.level);
        merged['xp'] = _integer(account['xp'], fallback: _profile.xp);
        _walletSynced = true;
        _account = {..._account, ...merged};
        _phase4Hub = {..._phase4Hub, 'wallet': <String,dynamic>{
          'coins': _integer(_account['chips'], fallback: _profile.coins),
          'diamonds': _integer(_account['diamonds'], fallback: _profile.diamonds),
          'tickets': _integer(_map(_phase4Hub['wallet'])['tickets'], fallback: 3),
        }};
        _rooms = List<Map<String, dynamic>>.from(critical[0] as List);
        _resumeSession = critical[1] as GameSession?;
        _loading = false;
        _message = '';
      });
      _autoResumeTable();
      _startLiveHub();
      WidgetsBinding.instance.addPostFrameCallback((_) => _maybeShowRestriction());
      // İlk kullanımda izinleri bir kez, açıklamasıyla iste (masaya dönülmüyorsa).
      Future<void>.delayed(const Duration(milliseconds: 1500), () {
        if (mounted && !_tableOpen && !_autoResuming) unawaited(PermissionsGate.maybeShow(context));
      });
      Future<void>.delayed(const Duration(milliseconds: 120), () {
        if (mounted) unawaited(_loadSecondaryHub());
      });
    } catch (error) {
      if (!mounted) return;
      debugPrint('OKEYX_BOOT_SOFT_FAIL $error');
      setState(() {
        _loading = false;
        _message = 'Oyun sunucusuna bağlanılamadı • tekrar dene';
      });
    }
  }

  // Uygulama kapanıp açıldığında ya da arka plandan dönüldüğünde, süren bir
  // maç varsa oyuncu doğrudan masasına geri girer.
  bool _tableOpen = false;
  /// Uygulama ön plandayken true; arka planda lobi yoklamaları durur.
  bool get _fg => WidgetsBinding.instance.lifecycleState == null || WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
  bool _autoResuming = false;
  ReconnectKind? _resumeSplash;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      LiveHub.instance.kick();
      _lastAlertsPoll = DateTime.now();
      unawaited(_pollAlerts());
      if (!_tableOpen) unawaited(_consumeLocalTap());
    }
    if (state != AppLifecycleState.resumed || _tableOpen || !mounted) return;
    unawaited(() async {
      try {
        final s = await _api.reconnect();
        if (!mounted) return;
        _resumeSession = s;
        _autoResumeTable();
      } catch (_) {}
    }());
  }

  void _announceFinishedIfAny() {
    if (!mounted || _tableOpen || _api.lastReconnectCode != 'game_finished') return;
    _api.lastReconnectCode = '';
    setState(() => _resumeSplash = ReconnectKind.finished);
    Future<void>.delayed(const Duration(milliseconds: 2400), () {
      if (mounted && _resumeSplash == ReconnectKind.finished) setState(() => _resumeSplash = null);
    });
  }

  void _autoResumeTable() {
    final s = _resumeSession;
    if (s == null) _announceFinishedIfAny();
    if (s == null || _tableOpen || _autoResuming || !mounted) return;
    final st = s.state;
    final phase = '${st['phase'] ?? ''}';
    final live = st['match_finished'] != true && phase != 'finished';
    if (!live) {
      // Oyuncu yokken maç bittiyse bunu söyle; sessizce lobide bırakma.
      if (phase == 'finished' || st['match_finished'] == true) {
        _resumeSession = null;
        setState(() => _resumeSplash = ReconnectKind.finished);
        Future<void>.delayed(const Duration(milliseconds: 2400), () {
          if (mounted) setState(() => _resumeSplash = null);
        });
      }
      return;
    }
    _autoResuming = true;
    setState(() => _resumeSplash = ReconnectKind.joining);
    Future<void>.delayed(const Duration(milliseconds: 650), () async {
      try {
        if (mounted && !_tableOpen) {
          final open = _openTable(s);
          Future<void>.delayed(const Duration(milliseconds: 400), () {
            if (mounted) setState(() => _resumeSplash = null);
          });
          await open;
        }
      } finally {
        _autoResuming = false;
        if (mounted && _resumeSplash == ReconnectKind.joining) setState(() => _resumeSplash = null);
      }
    });
  }

  Future<void> _loadSecondaryHub() async {
    try {
      final results = await Future.wait<dynamic>([
        _safe(_api.missions(), <String,dynamic>{}, 'missions'),
        _safe(_api.social(), <String,dynamic>{}, 'social'),
        _safe(_api.notifications(), <String,dynamic>{}, 'notifications'),
        _safe(_api.referralInfo(), <String,dynamic>{}, 'referral'),
        _safe(_api.canak(), <String,dynamic>{}, 'canak'),
        _safe(_api.season(), <String,dynamic>{}, 'season'),
        _safe(_api.clubs(), <String,dynamic>{}, 'clubs'),
        _safe(_api.leaderboard(_leagueScope), <String,dynamic>{}, 'leaderboard'),
        _safe(_api.history(), <String,dynamic>{}, 'history'),
        _safe(_api.phase4Hub(), <String,dynamic>{}, 'phase4'),
        _safe(_api.liveActivity(), <Map<String,dynamic>>[], 'activity'),
      ]);
      if (!mounted) return;
      setState(() {
        _missions = _map(results[0]);
        _social = _map(results[1]);
        _notifications = _map(results[2]);
        _referral = _map(results[3]);
        _canak = _map(results[4]);
        _season = _map(results[5]);
        _clubs = _map(results[6]);
        _leaderboard = _map(results[7]);
        _account = {..._account, 'history': _list(_map(results[8])['history'])};
        _phase4Hub = _mergeStaffFallback(_map(results[9]));
        _activity = List<Map<String, dynamic>>.from(results[10] as List);
        if (_activity.isEmpty) {
          _activityIndex = 0;
        } else {
          _activityIndex %= _activity.length;
        }
      });
      _checkInvites();
    } catch (_) {}
  }

  Future<void> _refreshRooms() async {
    try {
      final rooms = await _api.rooms();
      if (mounted) setState(() => _rooms = rooms);
    } catch (_) {}
  }

  Future<void> _refreshLiveHub() async {
    if (_refreshingLiveHub) return;
    _refreshingLiveHub = true;
    try {
      // Keep lightweight presence/wallet data fresh, but do not poll every
      // secondary subsystem while the player is sitting on an unrelated tab.
      final jobs = <String, Future<dynamic>>{
        'account': _api.account(),
        'social': _api.social(),
      };
      if (_resumeSession != null) jobs['reconnect'] = _api.reconnect();
      if (_selected == 5 || _selected == 6 || _selected == 7) {
        jobs['phase4'] = _api.phase4Hub();
      }
      if (_selected == 0 || _selected == 2) jobs['activity'] = _api.liveActivity();
      final keys = jobs.keys.toList(growable: false);
      final values = await Future.wait<dynamic>(jobs.values);
      if (!mounted) return;
      final data = <String, dynamic>{for (var i = 0; i < keys.length; i++) keys[i]: values[i]};
      setState(() {
        _account = {..._account, ..._map(data['account'])};
        _social = _map(data['social']);
        if (data.containsKey('reconnect')) _resumeSession = data['reconnect'] as GameSession?;
        if (data.containsKey('phase4')) _phase4Hub = _mergeStaffFallback(_map(data['phase4']));
        if (data.containsKey('activity')) {
          _activity = List<Map<String, dynamic>>.from(data['activity'] as List);
          if (_activity.isEmpty) {
            _activityIndex = 0;
          } else {
            _activityIndex %= _activity.length;
          }
        }
      });
    } catch (_) {
      // A secondary refresh must never block the playable lobby.
    } finally {
      _refreshingLiveHub = false;
    }
  }

  void _applyWalletImmediate(Map<String,dynamic> wallet){
    if(!mounted||wallet.isEmpty)return;
    setState((){
      _phase4Hub={..._phase4Hub,'wallet':wallet};
      _account={..._account,'chips':_integer(wallet['coins'],fallback:_chips),'diamonds':_integer(wallet['diamonds'],fallback:_integer(_account['diamonds']))};
    });
  }

  Future<void> _refreshEconomy() async {
    try {
      final results = await Future.wait<dynamic>([_api.account(), _api.phase4Hub(), _api.liveActivity()]);
      if (!mounted) return;
      setState(() {
        // Kısıtlama kalktıysa eski bilgi ekranda kalmasın.
        _account = {..._account, ..._map(results[0]), 'restriction': _map(results[0])['restriction']};
        _phase4Hub = _mergeStaffFallback(_map(results[1]));
        _activity = List<Map<String, dynamic>>.from(results[2] as List);
      });
      unawaited(_loadFunBadge());
    } catch (_) {}
  }

  Future<void> _refreshAccountBits() async {
    try {
      final results = await Future.wait<dynamic>([
        _api.account(),
        _api.missions(),
        _api.social(),
        _api.notifications(),
        _api.referralInfo(),
        _api.canak(),
        _api.season(),
        _api.clubs(),
        _api.leaderboard(_leagueScope),
        _api.history(),
        _api.phase4Hub(),
        _api.liveActivity(),
      ]);
      if (!mounted) return;
      final newLevel = _integer(_map(results[0])['level']);
      final shouldCelebrate = _seenLevel > 0 && newLevel > _seenLevel;
      if (newLevel > 0) _seenLevel = newLevel;
      if (shouldCelebrate) unawaited(_showLevelUp(newLevel));
      setState(() {
        _account = {..._map(results[0]), 'history': _list(_map(results[9])['history'])};
        _missions = _map(results[1]);
        _social = _map(results[2]);
        _notifications = _map(results[3]);
        _referral = _map(results[4]);
        _canak = _map(results[5]);
        _season = _map(results[6]);
        _clubs = _map(results[7]);
        _leaderboard = _map(results[8]);
        _phase4Hub = _mergeStaffFallback(_map(results[10]));
        _activity = List<Map<String, dynamic>>.from(results[11] as List);
      });
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: OkeyXColors.ink,
        body: LobbyIntroGate(name: _profile.displayName, reduced: _preferences.reducedMotionEnabled || _preferences.dataSaverEnabled, sound: _preferences.soundEnabled, child: Stack(children: [
          if (_selected == 0)
            Positioned.fill(
              child: OkxLobbyHome(
                data: _lobbyData(),
                actions: _lobbyActions(),
                coinKey: _coinKey,
                openRooms: _rooms.length,
              ),
            ),
          // Ana Sayfa'da sohbet tek yerde: sol alttaki şerit (ayrı kutu yok).
          if (_selected != 0)
            Positioned.fill(
              child: OkxRoom(
                child: SafeArea(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final compact = constraints.maxHeight < 470 || constraints.maxWidth < 850;
                      return Padding(
                        padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
                        child: Column(
                          children: [
                            OkxTopBar(data: _lobbyData(), actions: _lobbyActions(), compact: compact, coinKey: _coinKey),
                            const SizedBox(height: 6),
                            Expanded(
                              child: Stack(
                                children: [
                                  Positioned.fill(
                                    child: AnimatedSwitcher(
                                      duration: (_preferences.reducedMotionEnabled || _preferences.dataSaverEnabled) ? Duration.zero : const Duration(milliseconds: 200),
                                      child: KeyedSubtree(key: ValueKey(_selected), child: _page(_selected, compact)),
                                    ),
                                  ),
                                  // Global sohbet: her sayfada sağ altta, açılır/kapanır.
                                  if (!_loading) Positioned.fill(child: LobbyChatDock(api: _api, onOpenFull: _openChat)),
                                ],
                              ),
                            ),
                            const SizedBox(height: 6),
                            _bottomNav(compact),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          if (_loading)
            const Positioned.fill(
              child: ColoredBox(
                color: Color(0x99000000),
                child: OkxStatusView(kind: OkxStatusKind.loading, message: 'Lobi yükleniyor…'),
              ),
            ),
          if (_resumeSplash != null)
            Positioned.fill(child: ReconnectSplash(kind: _resumeSplash!)),
        ])),
      );

  // ------------------------------------------------------------ YENİ LOBİ (20.11.23)
  final GlobalKey _coinKey = GlobalKey();

  void _go(int index) {
    unawaited(GameAudio.sfx('ui_tap', enabled: _preferences.soundEnabled, volume: .65));
    if (index == 8) {
      _openFunVillage();
      return;
    }
    setState(() => _selected = index);
  }

  OkxLobbyData _lobbyData() {
    final xp = _xp;
    final nextXp = _integer(_account['next_level_xp'], fallback: 0);
    final levelStart = _integer(_account['level_xp_start'], fallback: 0);
    final progress = nextXp > levelStart ? ((xp - levelStart) / (nextXp - levelStart)).clamp(0.0, 1.0) : ((xp % 1000) / 1000).clamp(0.0, 1.0);
    final activity = _activity.isEmpty ? const <String, dynamic>{} : _activity[_activityIndex % _activity.length];
    final message = '${activity['message'] ?? ''}'.trim();
    return OkxLobbyData(
      name: _profile.displayName,
      avatarUrl: _profile.avatarUrl,
      level: _level,
      xpProgress: progress.toDouble(),
      xpText: nextXp > levelStart ? '${okxFormat(xp - levelStart)} / ${okxFormat(nextXp - levelStart)}' : '${okxFormat(xp)} XP',
      coins: !_walletSynced ? '…' : okxShort(_chips),
      diamonds: !_walletSynced ? '…' : okxShort(_integer(_account['diamonds'], fallback: _profile.diamonds)),
      vipLevel: _integer(_map(_phase4Hub['vip'])['level']),
      notifications: _integer(_notifications['unread']),
      friendRequests: _requests.length,
      villageBadge: _funBadge,
      eventBadge: _liveEvents.where((e) => e['claimable'] == true).length,
      radioOn: _preferences.radioEnabled,
      staff: _isStaff,
      // Tek şerit: son 10 dk'da global sohbette yazılan varsa o, yoksa etkinlik akışı;
      // dokununca global sohbet açılır.
      chatPreview: _freshChatLine() ?? (message.isEmpty ? 'Global sohbet' : message),
      dmUnread: _dmUnread,
      frameId: _equippedFrameId(),
      wheelReady: _wheelReady(),
    );
  }

  /// Mağaza/Envanter/VIP sekmesini doğrudan açar.
  int _phase4Tab = 0;
  void _goPhase4(int tab) {
    setState(() => _phase4Tab = tab);
    _go(6);
  }

  String? _equippedCosmetic(String category) {
    final f = _list(_phase4Hub['cosmetics']).map(_map).where((c) => '${c['category']}' == category && c['equipped'] == true).firstOrNull;
    return f == null ? null : '${f['name'] ?? f['id'] ?? ''}';
  }

  String? _equippedFrameId() {
    final f = _list(_phase4Hub['cosmetics']).map(_map).where((c) => '${c['category']}' == 'frame' && c['equipped'] == true).firstOrNull;
    return f == null ? null : '${f['id'] ?? ''}';
  }

  bool _wheelReady() {
    final wheel = _map(_account['wheel']);
    final limit = math.max(1, _integer(_map(_rewardConfig['wheel'])['daily_limit'], fallback: 1));
    final used = '${wheel['day'] ?? ''}' == _todayKey ? _integer(wheel['spins_today']) : ('${wheel['last_spin_day'] ?? ''}' == _todayKey ? 1 : 0);
    return used < limit;
  }

  OkxLobbyActions _lobbyActions() => OkxLobbyActions(
        onProfile: () => _go(9),
        onStore: () => _goPhase4(0),
        onGift: () => _go(2),
        onNotifications: _showNotifications,
        onRadio: _showRadioMenu,
        onSettings: _openSettings,
        onOperations: _isStaff ? () => _go(7) : null,
        onRanking: () => _go(2),
        onVip: () => _goPhase4(2),
        onTasks: () => _go(2),
        onEvents: () => _go(2),
        onClub: () => _go(4),
        onPlay101: () => _openModeSheet(false),
        onPlayKlasik: () => _openModeSheet(true),
        onSlot: () => _openChanceGame('slot'),
        onGameCenter: () {
          unawaited(GameAudio.sfx('ui_tap', enabled: _preferences.soundEnabled, volume: .65));
          setState(() => _selected = 5);
        },
        onScratch: () => _openChanceGame('scratch'),
        onVillage: _openFunVillage,
        onPrivateTables: () {
          _roomFilter = 'private';
          _go(1);
        },
        onCreateRoom: () {
          if (!_busy) unawaited(_createRoomDialog());
        },
        onFindRoom: () {
          _roomFilter = 'all';
          _go(1);
        },
        onHome: () => _go(0),
        onFriends: () => _go(3),
        onMessages: _openDmInbox,
        onChat: _openChat,
        onSearch: () => _go(3),
        onInvite: () => unawaited(_showReferral()),
        onWheel: () {
          if (_wheelReady()) {
            unawaited(_spinWheel());
          } else {
            _go(2);
          }
        },
      );

  Widget _bottomNav(bool compact) {
    final a = _lobbyActions();
    final d = _lobbyData();
    return OkxBottomNav(height: compact ? 50 : 58, items: [
      OkxNavItem(icon: OkxIcon.createRoom, label: 'Oda Kur', onTap: a.onCreateRoom),
      OkxNavItem(icon: OkxIcon.findRoom, label: 'Oda Bul', onTap: a.onFindRoom, selected: _selected == 1),
      OkxNavItem(icon: OkxIcon.home, label: 'Ana Sayfa', onTap: a.onHome, highlight: true),
      OkxNavItem(icon: OkxIcon.friends, label: 'Arkadaşlar', onTap: a.onFriends, selected: _selected == 3, badge: d.friendRequests),
      OkxNavItem(icon: OkxIcon.messages, label: 'Mesaj', onTap: a.onMessages, badge: d.dmUnread),
      OkxNavItem(icon: OkxIcon.market, label: 'Market', onTap: a.onStore, selected: _selected == 6),
    ]);
  }

  /// Lobiden doğrudan şans oyunu: salon verisi yoksa önce yüklenir.
  Future<void> _openChanceGame(String kind) async {
    unawaited(GameAudio.sfx('ui_tap', enabled: _preferences.soundEnabled, volume: .65));
    if (_map(_phase4Hub['side_games']).isEmpty) {
      try {
        final hub = await _api.phase4Hub();
        if (!mounted) return;
        setState(() => _phase4Hub = _mergeStaffFallback(_map(hub)));
      } catch (_) {}
    }
    if (!mounted) return;
    final hall = ChanceHall(api: _api, hub: _phase4Hub, onRefresh: _refreshEconomy, onMessage: _flash, onWalletChanged: _applyWalletImmediate, onOpenStore: () => setState(() {
      _phase4Tab = 0;
      _selected = 6;
    }), soundEnabled: _preferences.soundEnabled, vibrationEnabled: _preferences.vibrationEnabled);
    final opened = await hall.openGame(context, kind);
    if (!opened && mounted) {
      // Oyun bu an kapalıysa salona götür (orada durumu görülür).
      setState(() => _selected = 5);
    }
  }

  /// 101 / Klasik kartı: mod ayarları + HIZLI OYNA / MASA KUR / ANTRENMAN.
  /// Ayarlar mevcut lobi durumunu (_variant, _turbo, _entryFee...) kullanır.
  Future<void> _openModeSheet(bool classic) async {
    unawaited(GameAudio.sfx('ui_tap', enabled: _preferences.soundEnabled, volume: .65));
    setState(() {
      if (classic) {
        if (_variant != 'duz') _lastRuleVariant = _variant;
        _variant = 'duz';
        _turbo = false;
      } else if (_variant == 'duz') {
        _variant = _lastRuleVariant;
      }
    });
    final action = await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(builder: (context, localSet) {
        void update(VoidCallback f) {
          setState(f);
          localSet(() {});
        }

        Widget row(String label, Widget child) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(children: [
                SizedBox(width: 92, child: Text(label, style: OkxText.label.copyWith(color: const Color(0xFFFFE08A)))),
                Expanded(child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: child)),
              ]),
            );
        return OkxDialogFrame(
          title: classic ? 'Klasik Okey' : '101 Okey',
          maxWidth: 640,
          onClose: () => Navigator.pop(dialogContext),
          actions: [
            OkxButton.ghost(label: 'ANTRENMAN', icon: Icons.school_rounded, height: 42, fontSize: 12, onTap: () => Navigator.pop(dialogContext, 'practice')),
            OkxButton(label: 'MASA KUR', icon: Icons.add_rounded, height: 42, fontSize: 12, onTap: () => Navigator.pop(dialogContext, 'create')),
            SizedBox(width: 170, child: OkxPlayButton(label: 'HIZLI OYNA', height: 44, onTap: () => Navigator.pop(dialogContext, 'quick'))),
          ],
          child: SingleChildScrollView(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(
                classic ? '14 taşı diz, son taşla bitir. Açılış yok.' : 'Seri ya da çift aç, 101 puanla elini bitir.',
                style: OkxText.subtitle.copyWith(fontSize: 12.5, color: OkeyXColors.cream),
              ),
              const SizedBox(height: 12),
              if (!classic)
                row('KURAL', Row(children: [
                  OkxChip(label: 'Katlamasız', selected: _variant == 'non_fold', onTap: () => update(() => _variant = 'non_fold')),
                  const SizedBox(width: 6),
                  OkxChip(label: 'Katlamalı', selected: _variant == 'fold', onTap: () => update(() => _variant = 'fold')),
                ])),
              if (!classic)
                row('HIZ', Row(children: [
                  OkxChip(label: 'Normal', selected: !_turbo, onTap: () => update(() => _turbo = false)),
                  const SizedBox(width: 6),
                  OkxChip(label: '★ Turbo', selected: _turbo, onTap: () => update(() => _turbo = true)),
                ])),
              row('YARDIM', Row(children: [
                OkxChip(label: 'Yardımlı', selected: _assisted, onTap: () => update(() => _assisted = true)),
                const SizedBox(width: 6),
                OkxChip(label: 'Yardımsız', selected: !_assisted, onTap: () => update(() => _assisted = false)),
              ])),
              row('EL SAYISI', Row(children: [
                for (final r in const [1, 2, 3]) ...[
                  OkxChip(label: '$r El', selected: _rounds == r, onTap: () => update(() => _rounds = r)),
                  const SizedBox(width: 6),
                ],
              ])),
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(children: [
                  SizedBox(width: 92, child: Text('GİRİŞ', style: OkxText.label.copyWith(color: const Color(0xFFFFE08A)))),
                  SizedBox(width: 220, child: OkxFeePicker(value: _entryFee, turbo: _turbo && !classic, balance: _chips, onChanged: (f) => update(() => _entryFee = f))),
                ]),
              ),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  _turbo && !classic ? 'Turbo: giriş x10 • ödül x10 • $_rounds el • ${okxShort(_entryFee * 10)} giriş' : '4 oyuncu • $_rounds el • ${okxShort(_entryFee)} giriş • ${_rooms.length} açık masa',
                  style: OkxText.subtitle,
                ),
              ),
              const SizedBox(height: 4),
              GestureDetector(
                onTap: () => Navigator.pop(dialogContext, 'tutorial'),
                child: Text('Nasıl oynanır?', style: OkxText.label.copyWith(color: OkeyXColors.mint, decoration: TextDecoration.underline)),
              ),
            ]),
          ),
        );
      }),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'quick':
        if (!_busy) await _quickPlay();
      case 'create':
        if (!_busy) await _createRoomDialog();
      case 'practice':
        if (!_busy) await _practicePlay();
      case 'tutorial':
        unawaited(_openTutorial());
    }
  }

  Widget _page(int index, bool compact) => switch (index) {
        0 => _home(compact),
        9 => _home(compact),
        1 => _tables(compact),
        2 => _events(compact),
        3 => _socialPage(compact),
        4 => _clubPage(compact),
        5 => _chancePage(compact),
        6 => Phase4Screen(key: ValueKey('p4-$_phase4Tab'), api: _api, compact: compact, initialTab: _phase4Tab, soundEnabled: _preferences.soundEnabled, onWalletChanged: () => unawaited(_refreshEconomy())),
        7 => _operationsPage(compact),
        _ => _home(compact),
      };

  // ------------------------------------------------------------ ANA EKRAN
  /// "Profilim": eski ana sayfanın tüm içeriği (oyun kartı, kısayollar, canlı
  /// akış, ödüller, arkadaşlar, istatistikler, son maçlar) burada korunur.
  Widget _home(bool compact) => RefreshIndicator(
        onRefresh: _loadHub,
        color: OkeyXColors.gold,
        child: ListView(
          padding: EdgeInsets.fromLTRB(compact ? 8 : 14, compact ? 4 : 8, compact ? 10 : 16, 18),
          children: [
            _profileCard(compact),
            const SizedBox(height: 10),
            OkxScreenHeader(
              title: 'Profilim',
              subtitle: '${_profile.displayName} • Seviye $_level',
              icon: OkxIcon.profile,
              actions: [
                OkxButton.ghost(
                  label: 'HAREKETLER',
                  icon: Icons.receipt_long_rounded,
                  height: 38,
                  fontSize: 11,
                  onTap: () => Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => WalletHistoryScreen(api: _api))),
                ),
                const SizedBox(width: 6),
                OkxButton.ghost(label: 'CEZALARIM', icon: Icons.gavel_rounded, height: 38, fontSize: 11, onTap: () => unawaited(showAppealSheet(context, _api))),
                const SizedBox(width: 6),
                OkxButton.ghost(label: 'AYARLAR', icon: Icons.settings_rounded, height: 38, fontSize: 11, onTap: _openSettings),
                const SizedBox(width: 6),
                OkxButton.purple(label: 'ŞANS SALONU', icon: Icons.casino_rounded, height: 38, fontSize: 11, onTap: () => _go(5)),
              ],
            ),
            LayoutBuilder(builder: (context, c) {
              final gap = compact ? 7.0 : 10.0;
              final cards = [
                Expanded(child: _hubGameTile(
                  title: 'ŞANS SALONU',
                  subtitle: 'Slot • Kazı Kazan • Taş Tahmin',
                  badge: '5 OYUN',
                  primary: const Color(0xFF7436A8),
                  secondary: const Color(0xFF321B56),
                  icon: Icons.casino_rounded,
                  onTap: () => setState(() => _selected = 5),
                  featured: true,
                )),
                Expanded(child: _hubGameTile(
                  title: 'EĞLENCE KÖYÜ',
                  subtitle: 'Dostun • Çiftliğin • Ödüller',
                  badge: _funBadge > 0 ? '$_funBadge HAZIR' : 'KEŞFET',
                  primary: const Color(0xFF278B60),
                  secondary: const Color(0xFF12452F),
                  icon: Icons.park_rounded,
                  onTap: _openFunVillage,
                  featured: true,
                )),
                Expanded(child: _hubGameTile(
                  title: 'VIP & MARKET',
                  subtitle: 'Özel ayrıcalıklar ve koleksiyon',
                  badge: 'PREMIUM',
                  primary: const Color(0xFF9A6A25),
                  secondary: const Color(0xFF4B2B16),
                  icon: Icons.workspace_premium_rounded,
                  onTap: () => setState(() => _selected = 6),
                  featured: true,
                )),
              ];
              return SizedBox(
                height: compact ? 94 : 116,
                child: Row(children: [
                  cards[0],
                  SizedBox(width: gap),
                  cards[1],
                  SizedBox(width: gap),
                  cards[2],
                ]),
              );
            }),
            const SizedBox(height: 10),
            _liveEventStrip(compact),
            if (_liveEvents.isNotEmpty) ...[
              const SizedBox(height: 12),
              _liveEventsPanel(compact, compactMode: true),
            ],
            const SizedBox(height: 12),
            LayoutBuilder(builder: (context, c) {
              if (c.maxWidth < 680) {
                return Column(children: [
                  _rewardsCard(),
                  const SizedBox(height: 10),
                  _friendsCard(),
                ]);
              }
              return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: _rewardsCard()),
                const SizedBox(width: 10),
                Expanded(child: _friendsCard()),
              ]);
            }),
            const SizedBox(height: 14),
            const OkxLabel('İstatistiklerin'),
            const SizedBox(height: 8),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                _statCard('Oyun', _integer(_stats['games'])),
                _statCard('Galibiyet', _integer(_stats['wins'])),
                _statCard('Seri açma', _integer(_stats['series_opens'])),
                _statCard('Çift açma', _integer(_stats['pair_opens'])),
                _statCard('Okey bitiş', _integer(_stats['okey_finishes'])),
                _statCard('En iyi seri', _integer(_stats['best_streak'])),
              ],
            ),
            const SizedBox(height: 14),
            const OkxLabel('Son maçlar'),
            const SizedBox(height: 8),
            ..._historyPreview(),
          ],
        ),
      );

  Widget _heroCard(bool compact) {
    final heroH = compact ? 250.0 : 284.0;
    final classic = _variant == 'duz';
    // Her modun kendi canlı rengi: 101 Okey zümrüt-turkuaz, Klasik Okey mor-pembe.
    // 20.11.23: lobi kartlarıyla aynı tonlar (101 yakut, Klasik zümrüt).
    final colors = classic
        ? const [Color(0xFF1FA463), Color(0xFF0D6A3E), Color(0xFF063A22)]
        : const [Color(0xFFD8333A), Color(0xFF8E1220), Color(0xFF4E0912)];
    return AnimatedContainer(
      duration: const Duration(milliseconds: 450),
      curve: Curves.easeOutCubic,
      height: heroH,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(30),
        color: const Color(0xFF07121B),
        border: Border.all(color: const Color(0x66FFFFFF), width: 1.2),
        boxShadow: [
          BoxShadow(color: colors[1].withValues(alpha: .55), blurRadius: 34, spreadRadius: -6, offset: const Offset(0, 14)),
          const BoxShadow(color: Color(0x99070912), blurRadius: 24, offset: Offset(0, 12)),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(29),
        child: Stack(children: [
          const Positioned.fill(
            child: Image(
              image: AssetImage('assets/lobby/bosphorus_dusk.png'),
              fit: BoxFit.cover,
              alignment: Alignment.center,
            ),
          ),
          Positioned.fill(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 450),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  colors: [
                    colors[0].withValues(alpha: .48),
                    colors[1].withValues(alpha: .30),
                    const Color(0xA607121B),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            right: compact ? -8 : 4,
            top: compact ? 0 : 4,
            width: heroH * .76,
            height: heroH * .76,
            child: const IgnorePointer(
              child: Image(
                image: AssetImage('assets/lobby/lobby_character.png'),
                fit: BoxFit.contain,
                alignment: Alignment.topCenter,
              ),
            ),
          ),
          // Parlak üst ışık ve büyük filigran.
          Positioned.fill(child: IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.white.withValues(alpha: .18), Colors.white.withValues(alpha: 0), Colors.black.withValues(alpha: .18)], stops: const [0, .45, 1]))))),
          Positioned(right: compact ? 150 : 200, bottom: -30, child: IgnorePointer(child: Text(classic ? 'OKEY' : '101', style: TextStyle(fontFamily: OkeyXFonts.number, fontSize: compact ? 150 : 190, color: Colors.white.withValues(alpha: .07), height: 1)))),
          const Positioned.fill(child: IgnorePointer(child: _ShineSweep())),
          Padding(
          padding: EdgeInsets.fromLTRB(compact ? 16 : 26, compact ? 14 : 20, compact ? 16 : 24, compact ? 14 : 18),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        _heroTiles(compact),
                        SizedBox(width: compact ? 14 : 22),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Row(mainAxisSize: MainAxisSize.min, children: [
                                Container(width: 7, height: 7, decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFF3CCF8E), boxShadow: [BoxShadow(color: Color(0xFF3CCF8E), blurRadius: 8)])),
                                const SizedBox(width: 6),
                                Text('${_rooms.length} AÇIK MASA', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: 1.3, color: Color(0xFFB6FFE4))),
                              ]),
                              const SizedBox(height: 6),
                              FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: OkxTitle(_variant == 'duz' ? 'Klasik Okey' : '101 Okey', size: compact ? 32 : 40, color: Colors.white)),
                              const SizedBox(height: 5),
                              Text('Gerçek rakipler • boş koltuklar 15 sn’de dolar', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: compact ? 11 : 12, color: Colors.white.withValues(alpha: .88), fontWeight: FontWeight.w700)),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const Spacer(),
                    SizedBox(
                      height: compact ? 32 : 36,
                      width: compact ? 250 : 300,
                      child: OkxModeTabs(
                        height: compact ? 32 : 36,
                        classic: _variant == 'duz',
                        onChanged: (classic) => setState(() {
                          if (classic) {
                            if (_variant != 'duz') _lastRuleVariant = _variant;
                            _variant = 'duz';
                            _turbo = false;
                          } else if (_variant == 'duz') {
                            _variant = _lastRuleVariant;
                          }
                        }),
                      ),
                    ),
                    const SizedBox(height: 8),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(children: [
                        if (_variant != 'duz') ...[
                          OkxToggleChip(
                            height: compact ? 30 : 34,
                            label: _variant == 'fold' ? 'Katlamalı' : 'Katlamasız',
                            active: _variant == 'fold',
                            onTap: () => setState(() => _variant = _variant == 'fold' ? 'non_fold' : 'fold'),
                          ),
                          const SizedBox(width: 7),
                          OkxToggleChip(
                            height: compact ? 30 : 34,
                            label: _turbo ? 'Turbo' : 'Normal',
                            icon: _turbo ? Icons.bolt_rounded : null,
                            active: _turbo,
                            onTap: () => setState(() => _turbo = !_turbo),
                          ),
                          const SizedBox(width: 7),
                        ],
                        OkxToggleChip(
                          height: compact ? 30 : 34,
                          label: _assisted ? 'Yardımlı' : 'Yardımsız',
                          icon: _assisted ? Icons.auto_fix_high_rounded : null,
                          active: _assisted,
                          onTap: () => setState(() => _assisted = !_assisted),
                        ),
                        const SizedBox(width: 7),
                        OkxToggleChip(
                          height: compact ? 30 : 34,
                          label: '$_rounds El',
                          icon: Icons.layers_rounded,
                          active: true,
                          onTap: () => setState(() => _rounds = switch (_rounds) { 1 => 2, 2 => 3, _ => 1 }),
                        ),
                      ]),
                    ),
                    const SizedBox(height: 10),
                    Row(children: [
                      const Text('GİRİŞ', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: 1.5, color: Colors.white)),
                      const SizedBox(width: 8),
                      SizedBox(width: compact ? 170 : 210, child: OkxFeePicker(value: _entryFee, turbo: _turbo, balance: _chips, height: compact ? 32 : 36, onChanged: (f) => setState(() => _entryFee = f))),
                    ]),
                  ],
                ),
              ),
              SizedBox(width: compact ? 12 : 18),
              Column(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  _playButton(compact),
                  const SizedBox(height: 8),
                  Text(
                    _turbo ? 'Turbo: giriş x10 • ödül x10 • $_rounds el' : '4 oyuncu • $_rounds el',
                    style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: Colors.white),
                  ),
                ],
              ),
            ],
          ),
        ),
        ]),
      ),
    );
  }

  Widget _heroTiles(bool compact) {
    final w = compact ? 46.0 : 58.0;
    Widget tile(int n, int c, double angle, double dy) => Transform.translate(
          offset: Offset(0, dy),
          child: Transform.rotate(angle: angle, child: SizedBox(width: w, height: w * 1.42, child: TileWidget(tile: GameTile(id: 'h$n$c$angle', number: n, colorIndex: c)))),
        );
    return SizedBox(
      width: w * 2.75,
      height: w * 1.62,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned(left: 0, child: tile(1, 0, -.16, 6)),
          Positioned(right: 0, child: tile(1, 0, .16, 6)),
          tile(0, 2, 0, -2),
        ],
      ),
    );
  }

  Widget _playButton(bool compact) => GestureDetector(
        onTap: _busy ? null : _quickPlay,
        child: Container(
          width: compact ? 150 : 196,
          height: compact ? 70 : 84,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            gradient: brassGradient,
            boxShadow: const [
              BoxShadow(color: Color(0xFFA8480A), offset: Offset(0, 5)),
              BoxShadow(color: Color(0x99000000), blurRadius: 22, offset: Offset(0, 12)),
              BoxShadow(color: Color(0x80FFC845), blurRadius: 34),
            ],
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text('OYNA', style: TextStyle(fontFamily: OkeyXFonts.number, fontSize: compact ? 26 : 32, letterSpacing: 1.5, color: okxTextDark, height: 1, shadows: const [Shadow(color: Color(0x99FFF0C8), offset: Offset(0, 1.5))])),
              const SizedBox(height: 4),
              Row(mainAxisSize: MainAxisSize.min, children: [
                const OkxCoin(size: 13),
                const SizedBox(width: 5),
                Text('${okxShort(_turbo ? _entryFee * 10 : _entryFee)} giriş', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: okxTextDark)),
              ]),
            ],
          ),
        ),
      );

  Widget _shortcutRow(bool compact) {
    Widget item(IconData icon, String title, String sub, VoidCallback onTap, Gradient grad) => Expanded(
          child: GestureDetector(
            onTap: _busy ? null : onTap,
            child: OkxLeather(
              radius: 18,
              padding: EdgeInsets.symmetric(horizontal: compact ? 10 : 14, vertical: compact ? 10 : 13),
              child: Row(
                children: [
                  Container(
                    width: compact ? 38 : 44,
                    height: compact ? 38 : 44,
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(13), gradient: grad, boxShadow: [BoxShadow(color: grad.colors.last.withValues(alpha: .55), blurRadius: 12, offset: const Offset(0, 4))]),
                    child: Icon(icon, color: Colors.white, size: compact ? 21 : 23),
                  ),
                  SizedBox(width: compact ? 9 : 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: compact ? 13 : 14, fontWeight: FontWeight.w800, color: OkeyXColors.cream)),
                        const SizedBox(height: 2),
                        Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: compact ? 10 : 11, fontWeight: FontWeight.w600, color: OkeyXColors.muted)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
    return Row(
      children: [
        item(Icons.smart_toy_rounded, 'Antrenman', 'Botlarla • ücretsiz', () => unawaited(_practicePlay()), okxOrangeGradient),
        SizedBox(width: compact ? 8 : 12),
        item(Icons.add_rounded, 'Oda kur', 'Arkadaşlarını çağır', () => unawaited(_createRoomDialog()), okxPinkGradient),
        SizedBox(width: compact ? 8 : 12),
        item(Icons.search_rounded, 'Oda bul', '${_rooms.length} açık masa', () => setState(() => _selected = 1), okxCyanGradient),
        SizedBox(width: compact ? 8 : 12),
        Expanded(child: _FunVillageShortcut(compact: compact, badge: _funBadge, busy: _busy, onTap: _openFunVillage)),
      ],
    );
  }

  Widget _chanceGamesCard(bool compact) => Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          onTap: _busy ? null : () => setState(() => _selected = 5),
          borderRadius: BorderRadius.circular(18),
          child: Ink(
            padding: EdgeInsets.symmetric(horizontal: compact ? 12 : 16, vertical: compact ? 11 : 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF39215C), Color(0xFF211638), Color(0xFF171326)]),
              border: Border.all(color: const Color(0x88C26DFF)),
              boxShadow: const [BoxShadow(color: Color(0x226F2DA8), blurRadius: 14, offset: Offset(0, 5))],
            ),
            child: Row(children: [
              Container(
                width: compact ? 38 : 44,
                height: compact ? 38 : 44,
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(13), gradient: const LinearGradient(colors: [Color(0xFFB644FF), Color(0xFF6429B5)])),
                child: Icon(Icons.casino_rounded, color: Colors.white, size: compact ? 21 : 24),
              ),
              SizedBox(width: compact ? 10 : 13),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Şans Salonu', style: TextStyle(fontSize: compact ? 13 : 15, fontWeight: FontWeight.w900, color: OkeyXColors.cream)),
                  const SizedBox(height: 3),
                  Text('Slot • Kazı Kazan • Hipodrom', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: compact ? 10 : 11, fontWeight: FontWeight.w600, color: OkeyXColors.muted)),
                ]),
              ),
              const SizedBox(width: 8),
              const Icon(Icons.arrow_forward_ios_rounded, size: 15, color: Color(0xFFE4B7FF)),
            ]),
          ),
        ),
      );

  Widget _tickerBar() {
    final row = _activity.isEmpty ? const <String, dynamic>{} : _activity[_activityIndex % _activity.length];
    final text = row.isEmpty ? 'Şu an sakin • canlı masaları görmek için dokun' : '${row['message'] ?? ''}';
    return GestureDetector(onTap: _openLive, child: OkxLeather(
      radius: 14,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Row(children: [
        Container(width: 7, height: 7, decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFF3CCF8E), boxShadow: [BoxShadow(color: Color(0xFF3CCF8E), blurRadius: 8)])),
        const SizedBox(width: 7),
        const Text('CANLI', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: 1.4, color: OkeyXColors.mint)),
        const SizedBox(width: 12),
        Expanded(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 260),
            transitionBuilder: (child, a) => FadeTransition(opacity: a, child: SlideTransition(position: Tween(begin: const Offset(0, .4), end: Offset.zero).animate(a), child: child)),
            child: Text(text, key: ValueKey('${row['id'] ?? text}'), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: OkeyXColors.cream, fontWeight: FontWeight.w600)),
          ),
        ),
        const SizedBox(width: 8),
        const Text('TÜMÜ', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: 1, color: OkeyXColors.gold)),
        const Icon(Icons.chevron_right_rounded, size: 16, color: OkeyXColors.gold),
      ]),
    ));
  }

  Widget _rewardsCard() {
    final daily = _map(_account['daily']);
    final dailyDone = '${daily['last_claim_day'] ?? ''}' == _todayKey;
    final wheel = _map(_account['wheel']);
    final wheelCfg = _map(_rewardConfig['wheel']);
    final wheelLimit = math.max(1, _integer(wheelCfg['daily_limit'], fallback: 1));
    final wheelUsed = '${wheel['day'] ?? ''}' == _todayKey ? _integer(wheel['spins_today']) : ('${wheel['last_spin_day'] ?? ''}' == _todayKey ? 1 : 0);
    final chests = _map(_account['chests']);
    final keys = _integer(chests['keys']);
    final chestFreeDone = '${chests['last_free_day'] ?? ''}' == _todayKey;
    final chestLimit = math.max(1, _integer(_map(_rewardConfig['chest'])['daily_limit'], fallback: 5));
    final chestOpened = '${chests['day'] ?? ''}' == _todayKey ? _integer(chests['opened_today']) : 0;
    final chestFull = chestOpened >= chestLimit;
    final chestReady = !chestFull && (keys > 0 || !chestFreeDone);
    final ready = (dailyDone ? 0 : 1) + (wheelUsed < wheelLimit ? 1 : 0) + (chestReady ? 1 : 0);
    Widget row(IconData icon, String title, String sub, String action, bool enabled, Future<void> Function() onTap, {bool green = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Row(children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), color: const Color(0x1AFFD278), border: Border.all(color: const Color(0x4DE8C478))),
              child: Icon(icon, size: 20, color: const Color(0xFFFFD98A)),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: OkeyXColors.cream)),
                const SizedBox(height: 2),
                Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: OkeyXColors.muted)),
              ]),
            ),
            const SizedBox(width: 8),
            OkxButton(
              label: action,
              style: green ? OkxButtonStyle.green : OkxButtonStyle.brass,
              height: 32,
              fontSize: 11,
              padding: const EdgeInsets.symmetric(horizontal: 13),
              onTap: enabled && !_busy ? () => unawaited(onTap()) : null,
            ),
          ]),
        );
    return OkxLeather(
      radius: 20,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Expanded(child: OkxTitle('Bugünün ödülleri', size: 17, color: Color(0xFFFFE9B0))),
          OkxLabel('$ready hazır'),
        ]),
        const SizedBox(height: 6),
        row(Icons.calendar_month_rounded, 'Günlük ödül', dailyDone ? '$_dailyResetText sonra yenilenir' : '${_integer(daily['streak']) + 1}. gün hazır', dailyDone ? 'ALINDI' : 'AL', !dailyDone, _claimDaily, green: true),
        row(Icons.casino_rounded, 'Şans çarkı', wheelUsed < wheelLimit ? '${wheelLimit - wheelUsed} ücretsiz çevirme' : '$_dailyResetText sonra', 'ÇEVİR', wheelUsed < wheelLimit, _spinWheel),
        row(Icons.inventory_2_rounded, 'Sandık', chestFull ? '$chestOpened/$chestLimit bugün • $_dailyResetText sonra' : keys > 0 ? '$keys anahtar • $chestOpened/$chestLimit bugün' : (chestFreeDone ? '$_dailyResetText sonra ücretsiz' : 'Bugün ücretsiz'), chestFull ? 'BİTTİ' : 'AÇ', chestReady, _openChest),
      ]),
    );
  }

  Widget _friendsCard() {
    final online = _friends.where((p) => p['online'] == true || p['in_game'] == true).toList();
    final playing = online.where((p) => p['in_game'] == true).toList();
    return OkxLeather(
      radius: 20,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Expanded(child: OkxTitle('Arkadaşlar', size: 17, color: Color(0xFFFFE9B0))),
          OkxLabel('${online.length} çevrimiçi'),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          for (final p in online.take(4)) ...[
            GestureDetector(onTap: () => _openProfile(p), child: OkxAvatar(name: '${p['name'] ?? 'O'}', imageUrl: '${p['avatar_url'] ?? ''}', size: 36, online: true)),
            const SizedBox(width: 12),
          ],
          if (online.isEmpty)
            const Expanded(child: Text('Çevrimiçi arkadaşın yok.', style: TextStyle(fontSize: 11.5, color: OkeyXColors.muted, fontWeight: FontWeight.w600)))
          else
            const Spacer(),
          OkxButton.ghost(label: 'DAVET', icon: Icons.person_add_alt_1_rounded, height: 32, fontSize: 11, padding: const EdgeInsets.symmetric(horizontal: 12), onTap: () => setState(() => _selected = 3)),
        ]),
        if (playing.isNotEmpty) ...[
          const SizedBox(height: 12),
          GestureDetector(
            onTap: () => playing.first['joinable'] == true
                ? unawaited(_joinFriendRoom(playing.first))
                : (playing.first['can_spectate'] == true ? _watchRoom('${playing.first['room_id'] ?? ''}') : _flash('Bu masa dolu ve izlemeye kapalı.')),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), color: const Color(0x22C77BFF), border: Border.all(color: const Color(0x66C77BFF))),
              child: Row(children: [
                OkxAvatar(name: '${playing.first['name'] ?? 'O'}', size: 26),
                const SizedBox(width: 10),
                Expanded(child: Text('${playing.first['name'] ?? 'Arkadaşın'} ${playing.first['room_name'] ?? 'masada'} oynuyor', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: OkeyXColors.cream))),
                Text(playing.first['joinable'] == true ? 'KATIL' : (playing.first['can_spectate'] == true ? 'İZLE' : 'DOLU'), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: OkeyXColors.mint)),
              ]),
            ),
          ),
        ],
      ]),
    );
  }

  Widget _liveEventsPanel(bool compact, {bool compactMode = false}) {
    final rows = _liveEvents;
    if (rows.isEmpty) {
      if (compactMode) return const SizedBox.shrink();
      return AnimatedFrame(
        radius: 16,
        width: 1.4,
        colors: const [Color(0xFF8FB8A2), Color(0xFF3D6650), Color(0xFF20153E)],
        background: const LinearGradient(colors: [Color(0xFF191030), Color(0xFF120C22)]),
        padding: const EdgeInsets.all(14),
        child: const Row(children: [Icon(Icons.event_available_rounded, color: Colors.white38), SizedBox(width: 10), Expanded(child: Text('Şu anda etkinlik yok. Yeni etkinlikler burada görünür.', style: TextStyle(fontSize: 12, color: Colors.white60)))]),
      );
    }
    final visible = rows.take(compactMode ? 2 : 8).toList();
    final active = rows.where((e) => e['claimable'] == true || _eventActive(e)).length;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        const Icon(Icons.local_fire_department_rounded, size: 18, color: OkeyXColors.gold),
        const SizedBox(width: 6),
        const Text('ETKİNLİKLER', style: TextStyle(fontSize: 13, color: OkeyXColors.gold, fontWeight: FontWeight.w900, letterSpacing: 1)),
        const SizedBox(width: 8),
        if (active > 0)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(color: OkeyXColors.mint.withValues(alpha: .15), borderRadius: BorderRadius.circular(99), border: Border.all(color: OkeyXColors.mint.withValues(alpha: .5))),
            child: Text('$active CANLI', style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, color: OkeyXColors.mint)),
          ),
      ]),
      const SizedBox(height: 8),
      LayoutBuilder(builder: (context, c) {
        final cols = compactMode ? 1 : c.maxWidth > 1100 ? 3 : c.maxWidth > 640 ? 2 : 1;
        final w = (c.maxWidth - (cols - 1) * 10) / cols;
        return Wrap(spacing: 10, runSpacing: 10, children: [for (final e in visible) SizedBox(width: w, child: _liveEventRow(e, compact))]);
      }),
    ]);
  }

  bool _eventActive(Map<String, dynamic> e) {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    return _integer(e['starts_at']) <= now && _integer(e['ends_at']) > now;
  }

  static List<Color> _eventColors(String kind, bool active) => switch (kind) {
        'weekend' => const [Color(0xFFD6C2FF), Color(0xFFA37BFF), Color(0xFF4B2C8A)],
        'canak' => const [Color(0xFFFFE08A), Color(0xFFE2B24A), Color(0xFF7A5512)],
        'evening' => const [Color(0xFFFFC2A8), Color(0xFFFF7A50), Color(0xFF7A2E14)],
        _ => active ? const [Color(0xFFB9F5C9), Color(0xFF4FC27A), Color(0xFF321A75)] : const [Color(0xFF9DC4AE), Color(0xFF4E7A62), Color(0xFF241747)],
      };

  Widget _liveEventRow(Map<String, dynamic> event, bool compact) {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final starts = _integer(event['starts_at']);
    final ends = _integer(event['ends_at']);
    final active = starts <= now && ends > now;
    final cfg = _map(event['config']);
    final reward = _integer(cfg['reward_coins'], fallback: 25000);
    final bonus = _integer(cfg['side_game_bonus_percent'], fallback: 10);
    final xp = (cfg['xp_multiplier'] as num?)?.toDouble() ?? 1.25;
    final canak = (cfg['canak_multiplier'] as num?)?.toDouble() ?? 1.0;
    final claimable = event['claimable'] == true;
    final claimed = event['claimed'] == true;
    final leftSeconds = (active ? (ends - now).clamp(0, 31536000) : (starts - now).clamp(0, 31536000)).toInt();
    final d = Duration(seconds: leftSeconds);
    final span = d.inDays > 0 ? '${d.inDays}g ${d.inHours % 24}sa' : '${d.inHours}sa ${(d.inMinutes % 60).toString().padLeft(2, '0')}dk';
    final timeText = active ? 'BİTİŞE $span' : 'BAŞLAMASINA $span';
    final colors = _eventColors('${event['kind'] ?? ''}', active);
    final accent = colors[1];
    final icon = switch ('${event['kind'] ?? ''}') { 'weekend' => Icons.celebration_rounded, 'canak' => Icons.savings_rounded, 'evening' => Icons.nightlife_rounded, _ => active ? Icons.bolt_rounded : Icons.schedule_rounded };
    final perks = <String>[
      if (xp > 1) 'XP ×${xp.toStringAsFixed(xp.truncateToDouble() == xp ? 0 : 2)}',
      if (canak > 1) 'Çanak ×${canak.toStringAsFixed(0)}',
      if (bonus > 0) 'Salon +%$bonus',
      if (reward > 0) '+${_format(reward)} ödül',
    ];
    return AnimatedFrame(
      radius: 16,
      width: active ? 2.2 : 1.4,
      colors: colors,
      pulse: active && claimable,
      period: Duration(milliseconds: active ? 3000 : 7000),
      background: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [accent.withValues(alpha: active ? .22 : .10), const Color(0xFF160E2C), const Color(0xFF0F0A1D)]),
      padding: EdgeInsets.symmetric(horizontal: compact ? 10 : 12, vertical: compact ? 9 : 11),
      child: Row(children: [
        Container(
          width: compact ? 42 : 48,
          height: compact ? 42 : 48,
          alignment: Alignment.center,
          decoration: BoxDecoration(shape: BoxShape.circle, gradient: RadialGradient(colors: [accent.withValues(alpha: .45), accent.withValues(alpha: .08)]), border: Border.all(color: accent.withValues(alpha: .6))),
          child: Icon(icon, size: compact ? 22 : 26, color: colors.first),
        ),
        const SizedBox(width: 10),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${event['title'] ?? 'OkeyX Etkinliği'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: compact ? 13 : 14, fontWeight: FontWeight.w900, color: colors.first)),
          if ('${event['subtitle'] ?? ''}'.trim().isNotEmpty) Text('${event['subtitle']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10.5, color: Colors.white70)),
          const SizedBox(height: 4),
          Wrap(spacing: 5, runSpacing: 4, children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(99)),
              child: Text(timeText, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, color: active ? OkeyXColors.mint : Colors.white70)),
            ),
            for (final p in perks)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(color: accent.withValues(alpha: .16), borderRadius: BorderRadius.circular(99)),
                child: Text(p, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: colors.first)),
              ),
          ]),
        ])),
        const SizedBox(width: 8),
        if (active && (claimable || claimed))
          SizedBox(
            height: 36,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: claimed ? Colors.white12 : accent, foregroundColor: const Color(0xFF14100A), padding: const EdgeInsets.symmetric(horizontal: 12)),
              onPressed: claimable && !_busy ? () => _claimLiveEvent('${event['id']}') : null,
              icon: Icon(claimed ? Icons.check_rounded : Icons.redeem_rounded, size: 16),
              label: Text(claimed ? 'ALINDI' : 'ÖDÜLÜ AL', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900)),
            ),
          ),
      ]),
    );
  }

  Future<void> _claimLiveEvent(String eventId) => _runBusy(() async {
        final out = await _api.claimLiveEvent(eventId);
        if (out['ok'] == true) {
          final wallet = _map(out['wallet']);
          if (mounted) {
            setState(() {
              if (wallet.isNotEmpty) {
                _account = {..._account, 'chips': _integer(wallet['coins'], fallback: _chips)};
                _phase4Hub = {..._phase4Hub, 'wallet': wallet};
              }
            });
          }
          await _showRewardBurst('ETKİNLİK ÖDÜLÜ', _integer(out['reward_coins']), Icons.local_fire_department_rounded);
        } else {
          _flash('${out['code']}' == 'event_already_claimed' ? 'Bu etkinlik ödülünü zaten aldın.' : 'Etkinlik ödülü şu anda alınamadı.');
        }
        await _refreshAccountBits();
        unawaited(_loadRewardState());
      });

  Widget _liveEventStrip(bool compact) {
    final rows = _activity.take(compact ? 3 : 5).toList();
    if (rows.isEmpty) {
      return Container(
        height: compact ? 38 : 42,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(color: const Color(0x99130D26), borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.white10)),
        child: const Row(children: [Icon(Icons.wifi_tethering_rounded, size: 15, color: OkeyXColors.mint), SizedBox(width: 7), Text('CANLI • Yeni masalar ve oyuncu hareketleri burada akacak.', style: TextStyle(fontSize: 10.0, color: Colors.white60, fontWeight: FontWeight.w800))]),
      );
    }
    return SizedBox(
      height: compact ? 40 : 46,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: rows.length,
        separatorBuilder: (_, __) => const SizedBox(width: 6),
        itemBuilder: (context, index) {
          final row = rows[index];
          final kind = '${row['kind'] ?? ''}';
          final color = kind == 'purchase' ? OkeyXColors.gold : kind == 'big_win' || kind == 'match_win' ? const Color(0xFFFFC95C) : OkeyXColors.mint;
          final icon = kind == 'purchase' ? Icons.shopping_bag_rounded : kind == 'big_win' || kind == 'match_win' ? Icons.emoji_events_rounded : Icons.sports_esports_rounded;
          return Container(
            constraints: BoxConstraints(minWidth: compact ? 165 : 190, maxWidth: compact ? 230 : 280),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(color: const Color(0xB8160E2D), borderRadius: BorderRadius.circular(13), border: Border.all(color: color.withValues(alpha: .22))),
            child: Row(children: [Icon(icon, size: 15, color: color), const SizedBox(width: 6), Expanded(child: Text('${row['message'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 9.5, color: Colors.white70, fontWeight: FontWeight.w800)))]),
          );
        },
      ),
    );
  }

  Widget _lobbyStage(bool compact) => LayoutBuilder(
        builder: (context, constraints) {
          final narrow = constraints.maxWidth < 980;
          final stageHeight = compact ? 320.0 : 390.0;
          final sideWidth = narrow ? (compact ? 82.0 : 100.0) : (compact ? 96.0 : 112.0);
          return SizedBox(
            height: stageHeight,
            child: Container(
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: const Color(0x88E2B24A), width: 1.3),
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF1A1134), Color(0xFF241748), Color(0xFF1D1339), Color(0xFF150E28)],
                ),
                boxShadow: const [BoxShadow(color: Color(0x88000000), blurRadius: 26, offset: Offset(0, 12))],
              ),
              child: Stack(
                children: [
                  const Positioned(top: -105, left: 200, child: _LobbyGlow(size: 300, color: Color(0x1FE8C478))),
                  const Positioned(bottom: -145, right: 210, child: _LobbyGlow(size: 330, color: Color(0x44F5B94E))),
                  Positioned.fill(
                    child: Padding(
                      padding: EdgeInsets.all(compact ? 9 : 13),
                      child: Row(
                        children: [
                          SizedBox(
                            width: sideWidth,
                            child: Column(children: [Expanded(child: _rankCard(compact)), const SizedBox(height: 7), Expanded(child: _socialPulseCard(compact))]),
                          ),
                          SizedBox(width: compact ? 8 : 11),
                          Expanded(
                            child: Column(
                              children: [
                                _announcementBar(compact),
                                SizedBox(height: compact ? 7 : 9),
                                Expanded(
                                  child: Row(
                                    children: [
                                      Expanded(
                                        flex: 12,
                                        child: _premium101Hero(compact),
                                      ),
                                      SizedBox(width: compact ? 7 : 9),
                                      Expanded(
                                        flex: 12,
                                        child: _premiumClassicHero(compact),
                                      ),
                                      SizedBox(width: compact ? 7 : 9),
                                      Expanded(
                                        flex: 7,
                                        child: _gameCenterGrid(compact),
                                      ),
                                    ],
                                  ),
                                ),
                                SizedBox(height: compact ? 7 : 9),
                                _lobbyShortcuts(compact),
                              ],
                            ),
                          ),
                          SizedBox(width: compact ? 8 : 11),
                          SizedBox(width: sideWidth, child: _bonusRail(compact)),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );

  Widget _gameCategoryStrip(bool compact) {
    const categories = <(String, IconData)>[
      ('Tümü', Icons.grid_view_rounded),
      ('Masalar', Icons.table_bar_rounded),
      ('Etkinlikler', Icons.local_fire_department_rounded),
      ('Ödüller', Icons.redeem_rounded),
      ('Sosyal', Icons.groups_rounded),
    ];
    return Container(
      height: compact ? 32 : 38,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: const Color(0xB8120C22),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: Colors.white10),
      ),
      child: Row(children: [
        for (final item in categories) ...[
          Expanded(
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: () => setState(() => _gameCategory = item.$1),
                borderRadius: BorderRadius.circular(11),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: _gameCategory == item.$1 ? OkeyXColors.mint.withValues(alpha: .12) : Colors.transparent,
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(color: _gameCategory == item.$1 ? OkeyXColors.mint.withValues(alpha: .35) : Colors.transparent),
                  ),
                  child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Icon(item.$2, size: compact ? 12 : 14, color: _gameCategory == item.$1 ? OkeyXColors.mint : Colors.white38),
                    const SizedBox(width: 4),
                    Text(item.$1.toUpperCase(), style: TextStyle(fontSize: compact ? 5.8 : 6.7, fontWeight: FontWeight.w900, letterSpacing: .3, color: _gameCategory == item.$1 ? OkeyXColors.mint : Colors.white54)),
                  ]),
                ),
              ),
            ),
          ),
          if (item != categories.last) const SizedBox(width: 3),
        ],
      ]),
    );
  }

  Widget _premium101Hero(bool compact) => Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF5D4F81), Color(0xFF30205E), Color(0xFF1C1237), Color(0xFF120C24)]),
          border: Border.all(color: const Color(0x9977E9D0), width: 1.4),
          boxShadow: const [BoxShadow(color: Color(0x4400D8B4), blurRadius: 18, offset: Offset(0, 7))],
        ),
        child: Stack(children: [
          const Positioned.fill(child: Image(image: AssetImage('assets/lobby/bosphorus_dusk.png'), fit: BoxFit.cover, alignment: Alignment.centerLeft)),
          const Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.centerLeft, end: Alignment.centerRight, colors: [Color(0xB98E2637), Color(0xC52C1B32), Color(0xEE101018)])))),
          Positioned(right: -20, top: -8, bottom: -16, width: compact ? 105 : 142, child: IgnorePointer(child: Opacity(opacity: .62, child: Image.asset('assets/lobby/lobby_character.png', fit: BoxFit.contain, alignment: Alignment.bottomRight)))),
          const Positioned(top: -70, right: -45, child: _LobbyGlow(size: 190, color: Color(0x44F5C86B))),
          Positioned(right: -18, bottom: -25, child: Icon(Icons.table_bar_rounded, size: compact ? 105 : 135, color: Colors.white.withValues(alpha: .035))),
          Padding(
            padding: EdgeInsets.all(compact ? 10 : 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                  decoration: BoxDecoration(color: OkeyXColors.gold.withValues(alpha: .14), borderRadius: BorderRadius.circular(9), border: Border.all(color: OkeyXColors.gold.withValues(alpha: .36))),
                  child: const Text('ANA OYUN', style: TextStyle(fontSize: 10.5, color: OkeyXColors.gold, fontWeight: FontWeight.w900, letterSpacing: .7)),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                  decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(9), border: Border.all(color: Colors.white12)),
                  child: Text('${_rooms.length} AÇIK MASA', style: const TextStyle(fontSize: 10.5, color: Colors.white70, fontWeight: FontWeight.w900)),
                ),
              ]),
              SizedBox(height: compact ? 6 : 9),
              Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                Row(mainAxisSize: MainAxisSize.min, children: const [
                  _LobbyTileFace('1', Color(0xFFDB574E)),
                  SizedBox(width: 3),
                  _LobbyTileFace('0', Color(0xFF2F6B9A)),
                  SizedBox(width: 3),
                  _LobbyTileFace('1', Color(0xFFB68A24)),
                ]),
                const SizedBox(width: 9),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text('101 OKEY', maxLines: 1, softWrap: false, style: TextStyle(fontSize: compact ? 25 : 31, height: .9, fontWeight: FontWeight.w900, letterSpacing: .3))),
                  const SizedBox(height: 3),
                  FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(_modeSummary, maxLines: 1, style: const TextStyle(fontSize: 10.5, color: Colors.white70, fontWeight: FontWeight.w700))),
                ])),
              ]),
              SizedBox(height: compact ? 7 : 10),
              Wrap(spacing: 5, runSpacing: 5, children: [
                _heroModeChip('Standart', !_turbo, () => setState(() => _turbo = false), Icons.shield_outlined),
                _heroModeChip('Turbo', _turbo, () => setState(() => _turbo = true), Icons.bolt_rounded),
                _heroModeChip('Katlamasız', _variant == 'non_fold', () => setState(() => _variant = 'non_fold'), Icons.horizontal_rule_rounded),
                _heroModeChip('Katlamalı', _variant == 'fold', () => setState(() => _variant = 'fold'), Icons.trending_up_rounded),
                _heroModeChip(_assisted ? 'Yardımlı' : 'Yardımsız', true, () => setState(() => _assisted = !_assisted), _assisted ? Icons.auto_fix_high_rounded : Icons.psychology_alt_rounded),
              ]),
              const Spacer(),
              Row(children: [
                Expanded(child: FilledButton.icon(
                  onPressed: _busy ? null : () {
                    if (_variant == 'duz') setState(() => _variant = 'non_fold');
                    unawaited(_quickPlay());
                  },
                  icon: const Icon(Icons.bolt_rounded, size: 15),
                  label: const Text('HEMEN OYNA', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w900)),
                )),
                const SizedBox(width: 6),
                Expanded(child: OutlinedButton.icon(
                  onPressed: _busy ? null : _practicePlay,
                  icon: const Icon(Icons.smart_toy_rounded, size: 14),
                  label: const Text('ANTRENMAN', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w900)),
                )),
                const SizedBox(width: 6),
                Expanded(child: OutlinedButton.icon(
                  onPressed: _busy ? null : () => setState(() => _selected = 1),
                  icon: const Icon(Icons.search_rounded, size: 14),
                  label: const Text('ODA BUL', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900)),
                )),
                const SizedBox(width: 6),
                Expanded(child: OutlinedButton.icon(
                  onPressed: _busy ? null : _createRoomDialog,
                  icon: const Icon(Icons.add_rounded, size: 14),
                  label: const Text('ODA OLUŞTUR', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900)),
                )),
              ]),
            ]),
          ),
        ]),
      );

  Widget _premiumClassicHero(bool compact) => Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(22),
        child: InkWell(
          onTap: _busy ? null : () => setState(() {
            _variant = 'duz';
            _turbo = false;
          }),
          borderRadius: BorderRadius.circular(22),
          child: Ink(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF155D42), Color(0xFF0D392D), Color(0xFF101D1A)],
              ),
              border: Border.all(color: const Color(0xB8E2B24A), width: 1.5),
              boxShadow: const [
                BoxShadow(color: Color(0x5530D69B), blurRadius: 20, offset: Offset(0, 7)),
                BoxShadow(color: Color(0x99000000), blurRadius: 16, offset: Offset(0, 8)),
              ],
            ),
            child: Stack(children: [
              const Positioned(top: -60, right: -40, child: _LobbyGlow(size: 180, color: Color(0x4459E8B0))),
              Positioned(right: -12, bottom: -24, child: Icon(Icons.table_bar_rounded, size: compact ? 100 : 130, color: Colors.white.withValues(alpha: .045))),
              Padding(
                padding: EdgeInsets.all(compact ? 10 : 14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                      decoration: BoxDecoration(color: OkeyXColors.gold.withValues(alpha: .15), borderRadius: BorderRadius.circular(9), border: Border.all(color: OkeyXColors.gold.withValues(alpha: .45))),
                      child: const Text('KLASİK MOD', style: TextStyle(fontSize: 9, color: OkeyXColors.gold, fontWeight: FontWeight.w900, letterSpacing: .7)),
                    ),
                    const Spacer(),
                    Text(_rooms.length.toString() + ' AÇIK MASA', style: const TextStyle(fontSize: 8.5, color: Colors.white70, fontWeight: FontWeight.w900)),
                  ]),
                  SizedBox(height: compact ? 9 : 12),
                  Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                    Row(mainAxisSize: MainAxisSize.min, children: const [
                      _LobbyTileFace('7', Color(0xFF2F9B68)),
                      SizedBox(width: 3),
                      _LobbyTileFace('8', Color(0xFF2F9B68)),
                      SizedBox(width: 3),
                      _LobbyTileFace('9', Color(0xFF2F9B68)),
                    ]),
                    const SizedBox(width: 9),
                    const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text('KLASİK OKEY', maxLines: 1, softWrap: false, style: TextStyle(fontSize: 27, height: .95, fontWeight: FontWeight.w900, letterSpacing: .1))),
                      SizedBox(height: 4),
                      Text('Geleneksel oyun • 4 oyuncu', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10, color: Colors.white70, fontWeight: FontWeight.w700)),
                    ])),
                  ]),
                  SizedBox(height: compact ? 9 : 12),
                  Wrap(spacing: 5, runSpacing: 5, children: [
                    _heroModeChip('Yardımlı', _assisted, () => setState(() => _assisted = !_assisted), _assisted ? Icons.auto_fix_high_rounded : Icons.psychology_alt_rounded),
                    _heroModeChip('1 El', _rounds == 1, () => setState(() => _rounds = 1), Icons.looks_one_rounded),
                    _heroModeChip('2 El', _rounds == 2, () => setState(() => _rounds = 2), Icons.looks_two_rounded),
                  ]),
                  const Spacer(),
                  Row(children: [
                    Expanded(child: FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: OkeyXColors.gold, foregroundColor: okxTextDark, padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10)),
                      onPressed: _busy ? null : () {
                        setState(() { _variant = 'duz'; _turbo = false; });
                        unawaited(_quickPlay());
                      },
                      child: const Text('OYNA', style: TextStyle(fontSize: 9, fontWeight: FontWeight.w900, letterSpacing: .5)),
                    )),
                    const SizedBox(width: 6),
                    Expanded(child: OutlinedButton(
                      style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Color(0x88E2B24A)), padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 10)),
                      onPressed: _busy ? null : () {
                        setState(() { _variant = 'duz'; _turbo = false; _selected = 1; });
                      },
                      child: const Text('MASA BUL', style: TextStyle(fontSize: 8, fontWeight: FontWeight.w900)),
                    )),
                  ]),
                ]),
              ),
            ]),
          ),
        ),
      );

  Widget _heroModeChip(String label, bool selected, VoidCallback onTap, IconData icon) => Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(20),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            decoration: BoxDecoration(
              color: selected ? OkeyXColors.gold.withValues(alpha: .19) : Colors.black26,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: selected ? OkeyXColors.gold.withValues(alpha: .55) : Colors.white12),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: 10, color: selected ? OkeyXColors.gold : Colors.white38),
              const SizedBox(width: 3),
              Text(label, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, color: selected ? Colors.white : Colors.white54)),
            ]),
          ),
        ),
      );

  Widget _gameCenterGrid(bool compact) {
    final daily = _map(_account['daily']);
    final wheel = _map(_account['wheel']);
    final chests = _map(_account['chests']);
    final dailyReady = '${daily['last_claim_day'] ?? ''}' != _todayKey;
    final wheelLimit = math.max(1, _integer(_map(_rewardConfig['wheel'])['daily_limit'], fallback: 1));
    final wheelUsed = '${wheel['day'] ?? ''}' == _todayKey ? _integer(wheel['spins_today']) : ('${wheel['last_spin_day'] ?? ''}' == _todayKey ? 1 : 0);
    final wheelReady = wheelUsed < wheelLimit;
    final chestLimit = math.max(1, _integer(_map(_rewardConfig['chest'])['daily_limit'], fallback: 5));
    final chestOpened = '${chests['day'] ?? ''}' == _todayKey ? _integer(chests['opened_today']) : 0;
    final chestKeys = _integer(chests['keys']);
    final chestFreeReady = '${chests['last_free_day'] ?? ''}' != _todayKey;
    final chestReady = chestOpened < chestLimit && (chestKeys > 0 || chestFreeReady);
    final entries = switch (_gameCategory) {
      'Masalar' => <(IconData, String, String, String, Color, VoidCallback)>[
          (Icons.bolt_rounded, 'Hemen Oyna', _modeSummary, 'HAZIR', const Color(0xFF1C8ED8), () => unawaited(_quickPlay())),
          (Icons.smart_toy_rounded, 'Botlarla Antrenman', 'Bahissiz • anında başlar', 'ÜCRETSİZ', const Color(0xFF64568B), () => unawaited(_practicePlay())),
          (Icons.school_rounded, 'Öğretici Masa', 'Kuralları adım adım öğren', 'YENİ', const Color(0xFF3C6FD1), _openTutorial),
          (Icons.search_rounded, 'Oda Bul', '${_rooms.length} açık masa', 'CANLI', const Color(0xFF178C79), () => setState(() => _selected = 1)),
          (Icons.group_add_rounded, 'Arkadaş Masası', 'Özel oda ve davet', 'SOSYAL', const Color(0xFF62B98F), _createRoomDialog),
          (Icons.tune_rounded, 'Masa Ayarları', 'Mod ve giriş seç', 'ÖZEL', const Color(0xFFB56B31), () => setState(() => _selected = 1)),
        ],
      'Etkinlikler' => <(IconData, String, String, String, Color, VoidCallback)>[
          (Icons.local_fire_department_rounded, 'Günlük Etkinlik', _liveEvents.isEmpty ? 'Yeni etkinlikler yakında' : '${_liveEvents.length} etkinlik aktif', _liveEvents.isEmpty ? 'BUGÜN' : 'YENİ', const Color(0xFFC65174), () => setState(() => _selected = 2)),
          (Icons.redeem_rounded, 'Günlük Sandık', 'Görevleri bitir, sandığı aç', 'ÖDÜL', const Color(0xFF388C77), () => setState(() => _selected = 2)),
          (Icons.emoji_events_rounded, 'Lig Arenası', '${_map(_account['league'])['tier'] ?? 'Bronz'} ligi', 'CANLI', const Color(0xFFB77C25), () => setState(() => _selected = 2)),
          (Icons.shield_rounded, 'Kulüp Etkinliği', 'Takımınla ilerle', 'SOSYAL', const Color(0xFF5768B8), () => setState(() => _selected = 4)),
        ],
      'Ödüller' => <(IconData, String, String, String, Color, VoidCallback)>[
          (Icons.card_giftcard_rounded, 'Günlük Ödül', dailyReady ? 'Ödülün hazır' : _dailyResetText, dailyReady ? 'HAZIR' : 'ALINDI', const Color(0xFFC7962F), () => unawaited(_claimDaily())),
          (Icons.donut_large_rounded, 'Günlük Çark', wheelReady ? '$wheelUsed/$wheelLimit • dönüş hazır' : _dailyResetText, wheelReady ? 'HAZIR' : 'KULLANILDI', const Color(0xFFE47837), () { if (wheelReady) unawaited(_spinWheel()); }),
          (Icons.inventory_2_rounded, 'Şans Sandığı', '$chestOpened/$chestLimit bugün • $chestKeys anahtar', chestReady ? 'HAZIR' : (chestOpened >= chestLimit ? 'TAMAM' : 'KAPALI'), const Color(0xFF31946B), () { if (chestReady) unawaited(_openChest()); }),
          (Icons.pets_rounded, 'Eğlence Köyü', 'Evcil dost • çiftlik', 'YENİ', const Color(0xFF62B98F), _openFunVillage),
        ],
      'Sosyal' => <(IconData, String, String, String, Color, VoidCallback)>[
          (Icons.visibility_rounded, 'Yancı Koltuğu', 'Canlı masayı destekle', 'CANLI', const Color(0xFFA56A2D), _openYanciCenter),
          (Icons.groups_rounded, 'Arkadaşların', '${_friends.length} arkadaş', _requests.isNotEmpty ? '${_requests.length} İSTEK' : 'SOSYAL', const Color(0xFF66BA92), () => setState(() => _selected = 3)),
          (Icons.shield_rounded, 'Kulüp', 'Takımını büyüt', 'BİRLİKTE', const Color(0xFF2D8075), () => setState(() => _selected = 4)),
          (Icons.emoji_events_rounded, 'Haftalık Turnuva', 'Sıralama • altın ödül', 'YENİ', const Color(0xFFC08A1E), () => unawaited(Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => TournamentScreen(api: _api, onClaimed: () => unawaited(_loadHub())))))),
          (_preferences.radioEnabled ? Icons.graphic_eq_rounded : Icons.radio_rounded, 'OkeyX Radyo', _preferences.radioEnabled ? 'Canlı yayın çalıyor' : '6 canlı istasyon', _preferences.radioEnabled ? 'AÇIK' : 'CANLI', const Color(0xFF2D83AA), () => unawaited(_showRadioMenu())),
        ],
      _ => <(IconData, String, String, String, Color, VoidCallback)>[
          (Icons.pets_rounded, 'Eğlence Köyü', 'Kedi • köpek • çiftlik', 'YENİ', const Color(0xFF9A682F), _openFunVillage),
          (Icons.auto_awesome_rounded, 'Oyun Merkezi', 'Hipodrom • Şanslı Taşlar', '5 OYUN', const Color(0xFF57B487), () => setState(() => _selected = 5)),
          (Icons.local_fire_department_rounded, 'Günlük Etkinlik', _liveEvents.isEmpty ? 'Bugünün görevleri' : '${_liveEvents.length} etkinlik aktif', _liveEvents.isEmpty ? 'BUGÜN' : 'YENİ', const Color(0xFFB94F6C), () => setState(() => _selected = 2)),
          (Icons.redeem_rounded, 'Çark & Sandık', wheelReady || chestReady ? 'Ödülün hazır' : _dailyResetText, wheelReady || chestReady ? 'HAZIR' : 'KAPALI', const Color(0xFF298A6B), () => setState(() => _gameCategory = 'Ödüller')),
        ],
    };
    return Column(children: [
      Expanded(child: Row(children: [
        Expanded(child: _gameCenterMiniCard(entries[0], compact)),
        SizedBox(width: compact ? 5 : 7),
        Expanded(child: _gameCenterMiniCard(entries[1], compact)),
      ])),
      SizedBox(height: compact ? 5 : 7),
      Expanded(child: Row(children: [
        Expanded(child: _gameCenterMiniCard(entries[2], compact)),
        SizedBox(width: compact ? 5 : 7),
        Expanded(child: _gameCenterMiniCard(entries[3], compact)),
      ])),
    ]);
  }

  Widget _gameCenterMiniCard((IconData, String, String, String, Color, VoidCallback) item, bool compact) => Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: _busy ? null : item.$6,
          borderRadius: BorderRadius.circular(16),
          child: Ink(
            padding: EdgeInsets.all(compact ? 7 : 9),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [item.$5.withValues(alpha: .80), item.$5.withValues(alpha: .31), const Color(0xE9130D26)]),
              border: Border.all(color: item.$5.withValues(alpha: .55)),
              boxShadow: [BoxShadow(color: item.$5.withValues(alpha: .09), blurRadius: 10, offset: const Offset(0, 4))],
            ),
            child: Stack(children: [
              Positioned(right: -10, bottom: -12, child: Icon(item.$1, size: compact ? 44 : 58, color: Colors.white.withValues(alpha: .055))),
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Icon(item.$1, color: Colors.white, size: compact ? 16 : 19),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
                    decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(7), border: Border.all(color: Colors.white12)),
                    child: Text(item.$4, style: const TextStyle(fontSize: 9.5, color: Colors.white70, fontWeight: FontWeight.w900, letterSpacing: .35)),
                  ),
                ]),
                const Spacer(),
                Text(item.$2, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: compact ? 10.5 : 12.5, fontWeight: FontWeight.w900)),
                const SizedBox(height: 2),
                Text(item.$3, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10.0, color: Colors.white60, fontWeight: FontWeight.w700)),
              ]),
            ]),
          ),
        ),
      );

  Widget _hubGameTile({
    required String title,
    required String subtitle,
    required String badge,
    required Color primary,
    required Color secondary,
    required IconData icon,
    required VoidCallback onTap,
    bool featured = false,
    Widget? art,
  }) => Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(featured ? 22 : 17),
        child: InkWell(
          onTap: _busy ? null : onTap,
          borderRadius: BorderRadius.circular(featured ? 22 : 17),
          child: Ink(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(featured ? 22 : 17),
              gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [primary, secondary, const Color(0xFF150E28)]),
              border: Border.all(color: primary.withValues(alpha: .72), width: featured ? 1.5 : 1),
              boxShadow: [BoxShadow(color: primary.withValues(alpha: .16), blurRadius: featured ? 18 : 10, offset: const Offset(0, 5))],
            ),
            child: Stack(
              children: [
                Positioned.fill(
                  child: IgnorePointer(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(featured ? 22 : 17),
                      child: CustomPaint(painter: _HubGameArtPainter(title, featured: featured)),
                    ),
                  ),
                ),
                Positioned(right: -14, bottom: -18, child: Icon(icon, size: featured ? 112 : 68, color: Colors.white.withValues(alpha: .045))),
                Positioned(top: 9, right: 9, child: Container(padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3), decoration: BoxDecoration(color: const Color(0x7A100A1F), borderRadius: BorderRadius.circular(8), border: Border.all(color: Colors.white12)), child: Text(badge, style: const TextStyle(fontSize: 10.5, color: Colors.white70, fontWeight: FontWeight.w900, letterSpacing: .5)))),
                Positioned.fill(
                  child: Padding(
                    padding: EdgeInsets.all(featured ? 14 : 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        if (featured && art != null) ...[Align(alignment: Alignment.centerLeft, child: art), const Spacer()],
                        Icon(icon, color: featured ? OkeyXColors.gold : Colors.white, size: featured ? 27 : 19),
                        SizedBox(height: featured ? 6 : 4),
                        Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: featured ? 18 : 10.5, height: .95, fontWeight: FontWeight.w900, letterSpacing: featured ? .2 : 0)),
                        const SizedBox(height: 3),
                        Text(subtitle, maxLines: featured ? 2 : 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: featured ? 7.4 : 6.2, color: Colors.white70, fontWeight: FontWeight.w700)),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );

  Widget _rankCard(bool compact) {
    final league = _map(_account['league']);
    final tier = '${league['tier'] ?? 'Bronz'}';
    final points = _integer(league['points']);
    return Material(
      color: const Color(0xA6150E28),
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: () => setState(() => _selected = 2),
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: EdgeInsets.all(compact ? 8 : 11),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.workspace_premium_rounded, color: OkeyXColors.gold, size: compact ? 25 : 32),
              const SizedBox(height: 4),
              FittedBox(child: Text(tier.toUpperCase(), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 11))),
              Text('$points puan', style: const TextStyle(fontSize: 9.5, color: Colors.white60)),
              const SizedBox(height: 5),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: (points % 450) / 450,
                  minHeight: 4,
                  backgroundColor: Colors.white10,
                  color: OkeyXColors.gold,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _socialPulseCard(bool compact) {
    final friendCount = _friends.length;
    final requestCount = _requests.length;
    return Material(
      color: const Color(0xA6150E28),
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: () => setState(() => _selected = 3),
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: EdgeInsets.all(compact ? 8 : 11),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Icon(Icons.groups_rounded, color: const Color(0xFF9FD9FF), size: compact ? 24 : 30),
                  if (requestCount > 0)
                    Positioned(
                      right: -7,
                      top: -6,
                      child: CircleAvatar(radius: 8, backgroundColor: const Color(0xFFFF657D), child: Text('$requestCount', style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w900))),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              const FittedBox(child: Text('ARKADAŞLIK', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900))),
              Text('$friendCount arkadaş', style: const TextStyle(fontSize: 9.5, color: Colors.white60)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _announcementBar(bool compact) {
    final row = _activity.isEmpty ? const <String, dynamic>{} : _activity[_activityIndex % _activity.length];
    final text = row.isEmpty ? 'Canlı oyuncu hareketleri burada görünecek.' : '${row['message'] ?? ''}';
    return Container(
      height: compact ? 29 : 34,
      padding: EdgeInsets.symmetric(horizontal: compact ? 9 : 12),
      decoration: BoxDecoration(color: const Color(0xA40E091B), borderRadius: BorderRadius.circular(12), border: Border.all(color: OkeyXColors.mint.withValues(alpha: .16))),
      child: Row(children: [
        Container(padding: const EdgeInsets.symmetric(horizontal:6,vertical:3),decoration:BoxDecoration(color:OkeyXColors.mint.withValues(alpha:.12),borderRadius:BorderRadius.circular(8),border:Border.all(color:OkeyXColors.mint.withValues(alpha:.28))),child:const Row(children:[Icon(Icons.circle,size:5,color:OkeyXColors.mint),SizedBox(width:3),Text('CANLI',style:TextStyle(fontSize:9,fontWeight:FontWeight.w900,color:OkeyXColors.mint))])),
        const SizedBox(width: 8),
        const Icon(Icons.campaign_rounded, size: 14, color: OkeyXColors.gold),
        const SizedBox(width: 6),
        Expanded(child: AnimatedSwitcher(duration: const Duration(milliseconds: 220), child: Text(text, key: ValueKey('${row['id'] ?? text}'), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10.5, color: Colors.white70, fontWeight: FontWeight.w700)))),
      ]),
    );
  }

  Widget _mainGameCard(bool compact) => Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(22),
        child: InkWell(
          onTap: _busy ? null : _quickPlay,
          borderRadius: BorderRadius.circular(22),
          child: Ink(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF2A1B52), Color(0xFF231743), Color(0xFF191031)]),
              border: Border.all(color: const Color(0x667BEADD)),
              boxShadow: const [BoxShadow(color: Color(0x77000000), blurRadius: 22, offset: Offset(0, 10)), BoxShadow(color: Color(0x33B45EFF), blurRadius: 25)],
            ),
            child: Stack(
              children: [
                Positioned(top: -65, right: -45, child: Container(width: 190, height: 190, decoration: const BoxDecoration(shape: BoxShape.circle, gradient: RadialGradient(colors: [Color(0x335EE7F3), Color(0x005EE7F3)])))),
                Padding(
                  padding: EdgeInsets.all(compact ? 10 : 14),
                  child: Row(children: [
                    Expanded(
                      flex: 7,
                      child: Stack(alignment: Alignment.center, children: [
                        Container(
                          height: compact ? 132 : 170,
                          constraints: const BoxConstraints(maxWidth: 360),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(95),
                            gradient: const RadialGradient(colors: [Color(0xFF34158A), Color(0xFF36644E), Color(0xFF27194D)]),
                            border: Border.all(color: const Color(0xFFB9873A), width: 5),
                            boxShadow: const [BoxShadow(color: Color(0x5500D8C0), blurRadius: 30), BoxShadow(color: Color(0x88000000), blurRadius: 15, offset: Offset(0, 8))],
                          ),
                          child: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                            const Text('OKEYX', style: TextStyle(fontSize: 10.5, color: Color(0x73FFFFFF), fontWeight: FontWeight.w900, letterSpacing: 2)),
                            Text('101', style: TextStyle(fontSize: compact ? 34 : 43, height: .88, fontWeight: FontWeight.w900, color: Colors.white)),
                            const Text('OKEY ARENA', style: TextStyle(fontSize: 10.5, color: OkeyXColors.gold, fontWeight: FontWeight.w900, letterSpacing: .8)),
                            const SizedBox(height: 6),
                            Row(mainAxisSize: MainAxisSize.min, children: [
                              for (final n in const [3, 5, 8]) ...[
                                Container(width: compact ? 20 : 24, height: compact ? 28 : 32, alignment: Alignment.center, decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(4), border: Border.all(color: const Color(0xFFD9B5F2))), child: Text('$n', style: const TextStyle(color: Color(0xFF603A7B), fontSize: 10, fontWeight: FontWeight.w900))),
                                const SizedBox(width: 3),
                              ],
                            ]),
                          ])),
                        ),
                        Positioned(top: 0, child: _lobbyArenaSeat('RAKİP', Icons.person_rounded, false)),
                        Positioned(bottom: 0, child: _lobbyArenaSeat('SEN', Icons.person_rounded, true)),
                        Positioned(left: 2, child: _lobbyArenaSeat('RAKİP', Icons.person_rounded, false)),
                        Positioned(right: 2, child: _lobbyArenaSeat('RAKİP', Icons.person_rounded, false)),
                      ]),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 4,
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                        Container(padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3), decoration: BoxDecoration(color: OkeyXColors.gold.withValues(alpha: .12), borderRadius: BorderRadius.circular(8), border: Border.all(color: OkeyXColors.gold.withValues(alpha: .30))), child: const Text('ANA ARENA', style: TextStyle(fontSize: 10.5, color: OkeyXColors.gold, fontWeight: FontWeight.w900, letterSpacing: .7))),
                        const SizedBox(height: 7),
                        const Text('101 OKEY', style: TextStyle(fontSize: 19, height: .9, fontWeight: FontWeight.w900)),
                        const SizedBox(height: 5),
                        Text(_modeSummary, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 9.5, height: 1.25, color: Colors.white60, fontWeight: FontWeight.w700)),
                        const SizedBox(height: 7),
                        Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6), decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(10), border: Border.all(color: Colors.white10)), child: Row(children: [const Icon(Icons.account_balance_wallet_rounded, size: 13, color: OkeyXColors.gold), const SizedBox(width: 5), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const Text('GEREKLİ BAKİYE', style: TextStyle(fontSize: 10.0, color: Colors.white38, fontWeight: FontWeight.w900)), Text('${_format(_requiredBalance(_entryFee, _turbo))} altın', style: TextStyle(fontSize: 10.5, color: _chips >= _requiredBalance(_entryFee, _turbo) ? Colors.white : OkeyXColors.gold, fontWeight: FontWeight.w900))]))])),
                        const SizedBox(height: 7),
                        SizedBox(width: double.infinity, child: FilledButton.icon(onPressed: _busy ? null : _quickPlay, icon: const Icon(Icons.play_arrow_rounded, size: 17), label: Text(_chips >= _requiredBalance(_entryFee, _turbo) ? 'HIZLI OYNA' : 'ALTIN TAMAMLA', style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900)))),
                      ]),
                    ),
                  ]),
                ),
              ],
            ),
          ),
        ),
      );

  Widget _lobbyArenaSeat(String label, IconData icon, bool mine) => Container(
        width: 61,
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
        decoration: BoxDecoration(color: const Color(0xE8150E28), borderRadius: BorderRadius.circular(12), border: Border.all(color: mine ? OkeyXColors.mint : Colors.white12), boxShadow: const [BoxShadow(color: Color(0x55000000), blurRadius: 8, offset: Offset(0, 4))]),
        child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(icon, size: 11, color: mine ? OkeyXColors.mint : Color(0x73FFFFFF)), const SizedBox(width: 3), Expanded(child: Text(label, maxLines: 1, style: TextStyle(fontSize: 10.0, fontWeight: FontWeight.w900, color: mine ? OkeyXColors.mint : Colors.white54)))]),
      );

  Widget _modeGameCard({required IconData icon, required String title, required String detail, required Color color, required VoidCallback onTap}) => Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          onTap: _busy ? null : onTap,
          borderRadius: BorderRadius.circular(18),
          child: Ink(
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              gradient: LinearGradient(colors: [color.withValues(alpha: .78), color.withValues(alpha: .26)]),
              border: Border.all(color: color.withValues(alpha: .55)),
            ),
            child: Row(
              children: [
                Icon(icon, color: Colors.white, size: 25),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(title, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900))),
                      Text(detail, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 9.5, color: Colors.white70)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );

  Widget _bonusRail(bool compact) {
    final daily = _map(_account['daily']);
    final wheel = _map(_account['wheel']);
    final chests = _map(_account['chests']);
    final dailyDone = '${daily['last_claim_day'] ?? ''}' == _todayKey;
    final wheelDone = '${wheel['last_spin_day'] ?? ''}' == _todayKey;
    final keys = _integer(chests['keys']);
    final chestFreeDone = '${chests['last_free_day'] ?? ''}' == _todayKey;
    final chestEnabled = keys > 0 || !chestFreeDone;
    return Column(
      children: [
        Expanded(child: _bonusTile(Icons.card_giftcard_rounded, 'GÜNLÜK', dailyDone ? _dailyResetText : '${_integer(daily['streak'])}/7 hazır', OkeyXColors.gold, _claimDaily, enabled: !dailyDone)),
        const SizedBox(height: 6),
        Expanded(child: _bonusTile(Icons.casino_rounded, 'ÇARK', wheelDone ? _dailyResetText : 'Ücretsiz', const Color(0xFF87B9FF), _spinWheel, enabled: !wheelDone)),
        const SizedBox(height: 6),
        Expanded(child: _bonusTile(Icons.inventory_2_rounded, 'SANDIK', keys > 0 ? '$keys anahtar' : (chestFreeDone ? _dailyResetText : 'Ücretsiz'), const Color(0xFFB0DBC1), _openChest, enabled: chestEnabled)),
        const SizedBox(height: 6),
        Expanded(child: _bonusTile(Icons.savings_rounded, 'ÇANAK', _compactNumber(_integer(_canak['balance'])), OkeyXColors.mint, () async { setState(() => _selected = 2); })),
      ],
    );
  }

  Widget _bonusTile(IconData icon, String title, String detail, Color color, Future<void> Function() onTap, {bool enabled = true}) => Material(
        color: const Color(0xA6150E28),
        borderRadius: BorderRadius.circular(15),
        child: InkWell(
          onTap: _busy || !enabled ? null : onTap,
          borderRadius: BorderRadius.circular(15),
          child: Opacity(
            opacity: enabled ? 1 : .55,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Row(
                children: [
                  Icon(icon, size: 18, color: color),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(title, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900))),
                        Text(detail, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10.5, color: Colors.white60)),
                      ],
                    ),
                  ),
                  if (!enabled) const Icon(Icons.check_circle_rounded, size: 12, color: Colors.white38),
                ],
              ),
            ),
          ),
        ),
      );

  Widget _lobbyShortcuts(bool compact) {
    final entries = <_LobbyShortcutEntry>[
      _LobbyShortcutEntry(Icons.task_alt_rounded, 'Görevler', () => setState(() => _selected = 2)),
      _LobbyShortcutEntry(Icons.groups_rounded, 'Arkadaşlık', () => setState(() => _selected = 3)),
      _LobbyShortcutEntry(Icons.emoji_events_rounded, 'Lig', () => setState(() => _selected = 2)),
      _LobbyShortcutEntry(Icons.shield_rounded, 'Kulüp', () => setState(() => _selected = 4)),
      _LobbyShortcutEntry(Icons.auto_awesome_rounded, 'Şanslı Taşlar', () => setState(() => _selected = 5)),
      _LobbyShortcutEntry(
        _preferences.radioEnabled ? Icons.graphic_eq_rounded : Icons.radio_rounded,
        _preferences.radioEnabled ? 'Radyo • Açık' : 'OkeyX Radyo',
        () { unawaited(_showRadioMenu()); },
        active: _preferences.radioEnabled,
      ),
      _LobbyShortcutEntry(Icons.table_bar_rounded, 'Masalar', () => setState(() => _selected = 1)),
    ];
    return Container(
      height: compact ? 38 : 44,
      decoration: BoxDecoration(color: const Color(0x880E091B), borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.white12)),
      child: Row(
        children: [
          for (final entry in entries)
            Expanded(
              child: InkWell(
                onTap: entry.onTap,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds:180),
                  decoration: BoxDecoration(color: entry.active ? OkeyXColors.mint.withValues(alpha:.08) : Colors.transparent, borderRadius: BorderRadius.circular(11)),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(entry.icon, size: compact ? 14 : 17, color: entry.active ? OkeyXColors.mint : Colors.white70),
                      const SizedBox(height: 1),
                      FittedBox(child: Text(entry.label, style: TextStyle(fontSize: 10.5, color: entry.active ? OkeyXColors.mint : Colors.white60, fontWeight: FontWeight.w800))),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _tables(bool compact) => RefreshIndicator(
        onRefresh: _refreshRooms,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final rooms = _rooms.where((r) {
              final duz = r['variant'] == 'duz';
              return switch (_roomFilter) {
                'okey101' => !duz,
                'klasik' => duz,
                'turbo' => r['turbo'] == true || r['game_mode'] == 'turbo',
                'open' => _integer(r['players']) < 4 && r['locked'] != true,
                'private' => r['locked'] == true || r['private'] == true,
                _ => true,
              };
            }).toList()
              ..sort((x, y) {
                final fx = _integer(x['players']) >= 4 ? 1 : 0, fy = _integer(y['players']) >= 4 ? 1 : 0;
                if (fx != fy) return fx - fy;
                return _integer(y['players']).compareTo(_integer(x['players']));
              });
            final pad = compact ? 12.0 : 18.0;
            // Kartlar ekran genişliğine göre eşit dağılır (boş alan kalmaz).
            final inner = constraints.maxWidth - pad * 2;
            final cols = math.max(2, (inner / (compact ? 236 : 256)).floor());
            final cardW = (inner - (cols - 1) * 10) / cols;
            final cardH = compact ? 168.0 : 180.0;
            return ListView(
              padding: EdgeInsets.fromLTRB(pad, pad, pad, compact ? 74 : 92),
              children: [
                Row(children: [
                  const OkxRibbon('Oda Bul', height: 40),
                  const SizedBox(width: 10),
                  Expanded(child: Text('Canlı masalar, gerçek oyuncular', maxLines: 1, overflow: TextOverflow.ellipsis, style: OkxText.subtitle.copyWith(fontSize: 12.5))),
                  OkxButton.ghost(label: 'KODLA KATIL', icon: Icons.tag_rounded, height: 40, fontSize: 11.5, padding: const EdgeInsets.symmetric(horizontal: 12), onTap: _busy ? null : _joinByCodeDialog),
                  const SizedBox(width: 8),
                  OkxButton.green(label: 'HIZLI OYNA', icon: Icons.bolt_rounded, height: 40, fontSize: 11.5, padding: const EdgeInsets.symmetric(horizontal: 12), onTap: _busy ? null : _quickPlay),
                  const SizedBox(width: 8),
                  OkxButton.purple(label: 'MASA KUR', icon: Icons.add_rounded, height: 40, fontSize: 11.5, padding: const EdgeInsets.symmetric(horizontal: 12), onTap: _busy ? null : _createRoomDialog),
                ]),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(
                    child: SizedBox(
                      height: 34,
                      child: ListView(scrollDirection: Axis.horizontal, children: [
                        for (final f in const [('all', 'Tümü'), ('okey101', '101 Okey'), ('klasik', 'Klasik Okey'), ('turbo', '★ Turbo'), ('open', 'Boş koltuklu'), ('private', 'Şifreli / özel')])
                          Padding(
                            padding: const EdgeInsets.only(right: 7),
                            child: OkxChip(label: f.$2, selected: _roomFilter == f.$1, onTap: () => setState(() => _roomFilter = f.$1)),
                          ),
                      ]),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(width: 8, height: 8, decoration: const BoxDecoration(shape: BoxShape.circle, color: OkeyXColors.mint)),
                  const SizedBox(width: 6),
                  Text('${rooms.length} MASA', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 1.1, color: OkeyXColors.mint)),
                  const SizedBox(width: 6),
                  OkxRoundIconButton(icon: OkxIcon.history, size: 34, tooltip: 'Yenile', onTap: _refreshRooms, child: const Icon(Icons.refresh_rounded, size: 19, color: Color(0xFFFFD45A))),
                ]),
                const SizedBox(height: 12),
                if (rooms.isEmpty)
                  OkxPanel(
                    radius: 20,
                    padding: const EdgeInsets.all(14),
                    child: Row(children: [
                      const OkxArt(OkxAssets.tablePreview, width: 190, height: 76, fit: BoxFit.cover, placeholder: Icon(Icons.table_bar_rounded, size: 40, color: OkeyXColors.gold)),
                      const SizedBox(width: 14),
                      const Expanded(child: Text('Şu an bekleyen masa yok.\nHızlı oyna ya da kendi masanı kur!', style: TextStyle(fontSize: 13.5, height: 1.4, fontWeight: FontWeight.w800, color: OkeyXColors.cream))),
                      OkxButton.purple(label: 'MASA KUR', height: 42, fontSize: 12, onTap: _busy ? null : _createRoomDialog),
                    ]),
                  )
                else
                  Wrap(spacing: 10, runSpacing: 10, children: [for (final r in rooms) SizedBox(height: cardH, child: _roomCard(r, cardW))]),
              ],
            );
          },
        ),
      );

  /// Oda koduyla (masa kimliği) doğrudan katılma.
  Future<void> _joinByCodeDialog() async {
    final controller = TextEditingController();
    try {
      final code = await showDialog<String>(
        context: context,
        builder: (c) => OkxAlert(
          title: const Text('Kodla Katıl'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('Arkadaşının paylaştığı masa kodunu yaz.', textAlign: TextAlign.center),
            const SizedBox(height: 10),
            TextField(controller: controller, autofocus: true, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: 'Masa kodu', prefixIcon: Icon(Icons.tag_rounded))),
          ]),
          actions: [
            OkxButton.ghost(label: 'VAZGEÇ', height: 40, onTap: () => Navigator.pop(c)),
            OkxButton.green(label: 'KATIL', height: 40, onTap: () => Navigator.pop(c, controller.text.trim())),
          ],
        ),
      );
      if (code == null || code.isEmpty || !mounted) return;
      final match = _rooms.where((r) => '${r['room_id']}'.toLowerCase() == code.toLowerCase() || '${r['room_id']}'.toLowerCase().startsWith(code.toLowerCase())).firstOrNull;
      await _joinRoom(match ?? {'room_id': code, 'locked': false});
    } finally {
      controller.dispose();
    }
  }

  /// Masa kartı: üstte kuşbakışı mini masa (mod renginde çuha, 4 koltuk), altta bilgiler.
  /// Renk yalnız çuhada ve ince vurgu şeridinde; kart gövdesi Royal Night lacivert-mor.
  Widget _roomCard(Map<String, dynamic> room, double width) {
    final locked = room['locked'] == true;
    final players = _integer(room['players']).clamp(0, 4).toInt();
    final humans = _integer(room['human_players'], fallback: players).clamp(0, 4).toInt();
    final bots = _integer(room['bot_players']).clamp(0, 4).toInt();
    final full = players >= 4;
    final duz = room['variant'] == 'duz';
    final turbo = room['turbo'] == true || room['game_mode'] == 'turbo';
    final fee = _integer(room['entry_fee']);
    final required = _integer(room['required_balance'], fallback: fee);
    final affordable = _chips >= required;
    final rule = duz ? 'Klasik' : room['variant'] == 'fold' ? 'Katlamalı' : 'Katlamasız';
    final owner = '${room['owner_name'] ?? ''}'.trim();
    final accent = duz ? const Color(0xFF17A86A) : const Color(0xFFD02A55);
    final felt = duz ? const [Color(0xFF2FBF85), Color(0xFF0E6A45), Color(0xFF07402A)] : const [Color(0xFFE0476A), Color(0xFF8E1B3A), Color(0xFF4E0A20)];
    final status = full ? ('DOLU', const Color(0xFFFF8E86)) : locked ? ('ŞİFRELİ', const Color(0xFFFFD45A)) : ('${4 - players} BOŞ', OkeyXColors.mint);
    Widget seat(int i) {
      final filled = i < players;
      final human = i < humans;
      final bot = !human && i < humans + bots;
      return Container(
        width: 26,
        height: 26,
        padding: const EdgeInsets.all(1.6),
        decoration: BoxDecoration(shape: BoxShape.circle, gradient: filled ? okxGoldRim : null, color: filled ? null : const Color(0x55000000), border: filled ? null : Border.all(color: const Color(0x99FFE3A0), width: 1.2), boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 4, offset: Offset(0, 2))]),
        child: Container(
          decoration: BoxDecoration(shape: BoxShape.circle, color: human ? const Color(0xFF3A1E7A) : bot ? const Color(0xFF221445) : Colors.transparent),
          child: Icon(human ? Icons.person_rounded : bot ? Icons.smart_toy_rounded : Icons.add_rounded, size: 14, color: filled ? const Color(0xFFFFE9B0) : const Color(0xCCFFE9B0)),
        ),
      );
    }
    return SizedBox(
      width: width,
      child: GestureDetector(
        onTap: _busy || full ? null : () => _joinRoom(room),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            gradient: okxGoldRim,
            boxShadow: [const BoxShadow(color: Color(0x88000000), blurRadius: 12, offset: Offset(0, 6)), if (turbo) const BoxShadow(color: Color(0x55FFC845), blurRadius: 16)],
          ),
          padding: const EdgeInsets.all(1.6),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16.5),
            child: DecoratedBox(
              decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF2A1660), Color(0xFF1A0C40), Color(0xFF120830)])),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                // Mini masa
                SizedBox(
                  height: 92,
                  child: Stack(alignment: Alignment.center, children: [
                    Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(gradient: RadialGradient(colors: [accent.withValues(alpha: .28), Colors.transparent], radius: .9)))),
                    Container(
                      width: width * .58,
                      height: 54,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(40),
                        gradient: RadialGradient(colors: felt, stops: const [0, .7, 1]),
                        border: Border.all(color: const Color(0xFFB88A42), width: 3.5),
                        boxShadow: const [BoxShadow(color: Color(0x99000000), blurRadius: 10, offset: Offset(0, 5))],
                      ),
                      alignment: Alignment.center,
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        const OkxIconView(OkxIcon.coin, size: 16),
                        const SizedBox(width: 4),
                        Text(_format(fee), style: const TextStyle(fontFamily: OkeyXFonts.number, fontSize: 14, color: Color(0xFFFFE9B0), shadows: [Shadow(color: Colors.black54, blurRadius: 3)])),
                      ]),
                    ),
                    Positioned(top: 4, child: seat(1)),
                    Positioned(bottom: 4, child: seat(0)),
                    Positioned(left: width * .21 - 26, child: seat(2)),
                    Positioned(right: width * .21 - 26, child: seat(3)),
                    Positioned(
                      left: 8,
                      top: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), color: accent, boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 4)]),
                        child: Text(duz ? 'KLASİK' : '101', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: Colors.white, letterSpacing: .8)),
                      ),
                    ),
                    if (turbo) const Positioned(left: 8, top: 30, child: Icon(Icons.bolt_rounded, size: 18, color: Color(0xFFFFD45A))),
                    Positioned(
                      right: 8,
                      top: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(color: Colors.black.withValues(alpha: .4), borderRadius: BorderRadius.circular(99), border: Border.all(color: status.$2.withValues(alpha: .8))),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          if (locked) Padding(padding: const EdgeInsets.only(right: 3), child: Icon(Icons.lock_rounded, size: 11, color: status.$2)),
                          Text(status.$1, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: status.$2)),
                        ]),
                      ),
                    ),
                  ]),
                ),
                Container(height: 2, decoration: BoxDecoration(gradient: LinearGradient(colors: [Colors.transparent, accent, Colors.transparent]))),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(11, 6, 9, 8),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.end, children: [
                          Text('${room['name'] ?? 'OkeyX Masası'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: OkxText.display.copyWith(fontSize: 15.5)),
                          if (owner.isNotEmpty) Text('👑 $owner', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: Color(0xFFFFE3A0))),
                          Text('$rule • ${room['assisted'] == false ? 'Yardımsız' : 'Yardımlı'} • ${math.max(1, _integer(room['rounds']))} el', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Color(0xAAFFFFFF))),
                        ]),
                      ),
                      const SizedBox(width: 6),
                      OkxButton(
                        label: full ? 'DOLU' : affordable ? 'KATIL' : 'ALTIN AL',
                        height: 32,
                        fontSize: 11.5,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        style: full ? OkxButtonStyle.ghost : affordable ? OkxButtonStyle.green : OkxButtonStyle.brass,
                        onTap: _busy || full ? null : () => _joinRoom(room),
                      ),
                    ]),
                  ),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  Widget _events(bool compact) => RefreshIndicator(
        onRefresh: _refreshAccountBits,
        child: ListView(
          padding: EdgeInsets.all(compact ? 11 : 18),
          children: [
            Row(children: [
              const OkxIconView(OkxIcon.tasks, size: 34),
              const SizedBox(width: 6),
              const OkxRibbon('Görevler ve Etkinlikler', height: 38),
              const Spacer(),
              OkxButton.ghost(label: 'ÖDÜL GEÇMİŞİ', icon: Icons.receipt_long_rounded, height: 38, fontSize: 11.5, padding: const EdgeInsets.symmetric(horizontal: 12), onTap: () => Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => WalletHistoryScreen(api: _api)))),
            ]),
            const SizedBox(height: 10),
            DailyChestCard(api: _api, soundEnabled: _preferences.soundEnabled, strip: true, onClaimed: () => unawaited(_refreshEconomy())),
            const SizedBox(height: 12),
            _liveEventsPanel(compact),
            const SizedBox(height: 12),
            Wrap(
              spacing: 9,
              runSpacing: 9,
              children: [
                _rewardPanel(),
                _wheelPanel(),
                _chestPanel(),
                _canakPanel(),
              ],
            ),
            const SizedBox(height: 10),
            _missionsPanel(),
            const SizedBox(height: 10),
            _achievementsPanel(),
            const SizedBox(height: 10),
            _seasonPanel(),
            const SizedBox(height: 10),
            _leaguePanel(),
          ],
        ),
      );

  String get _todayKey {
    // Ödül günü sunucuyla aynı takvimden gelir (Türkiye saati). Yerel saat
    // farklıysa "hazır" görünüp sunucu reddediyordu.
    final serverKey = '${_account['reward_day_key'] ?? ''}';
    if (serverKey.length == 10) return serverKey;
    final now = DateTime.now().toUtc().add(const Duration(hours: 3));
    String p(int v) => v.toString().padLeft(2, '0');
    return '${now.year}-${p(now.month)}-${p(now.day)}';
  }

  String get _dailyResetText {
    final now = DateTime.now().toUtc().add(const Duration(hours: 3));
    final next = DateTime.utc(now.year, now.month, now.day + 1);
    final left = next.difference(now);
    final hours = left.inHours.clamp(0, 23);
    final minutes = (left.inMinutes % 60).clamp(0, 59);
    return '${hours}sa ${minutes.toString().padLeft(2, '0')}dk';
  }

  Widget _rewardPanel() {
    final daily = _map(_account['daily']);
    final claimed = '${daily['last_claim_day'] ?? ''}' == _todayKey;
    return _smallPanel(
      '7 Günlük Ödül',
      Icons.calendar_month_rounded,
      claimed ? '$_dailyResetText sonra yenilenir' : '${_integer(daily['streak'])}/7 seri • bugün hazır',
      claimed
          ? const _CooldownPill(label: 'ALINDI', icon: Icons.check_rounded)
          : OkxButton.green(label: 'ÖDÜLÜ AL', height: 36, fontSize: 11.5, padding: const EdgeInsets.symmetric(horizontal: 10), onTap: _busy ? null : _claimDaily),
    );
  }

  Widget _wheelPanel() {
    final wheel = _map(_account['wheel']);
    final cfg = _map(_rewardConfig['wheel']);
    final limit = math.max(1, _integer(cfg['daily_limit'], fallback: 1));
    final dayMatches = '${wheel['day'] ?? ''}' == _todayKey;
    final usedToday = dayMatches ? _integer(wheel['spins_today']) : ('${wheel['last_spin_day'] ?? ''}' == _todayKey ? 1 : 0);
    final canSpin = usedToday < limit;
    return _smallPanel(
      'Günlük Çark',
      Icons.casino_rounded,
      canSpin ? '$usedToday/$limit bugün • ${limit-usedToday} dönüş hazır' : '$usedToday/$limit bugün • $_dailyResetText sonra yenilenir',
      canSpin
          ? OkxButton(label: 'ÇEVİR', height: 36, fontSize: 12, padding: const EdgeInsets.symmetric(horizontal: 10), onTap: _busy ? null : _spinWheel)
          : const OkxButton.ghost(label: 'KULLANILDI', height: 36, fontSize: 11, padding: EdgeInsets.symmetric(horizontal: 8)),
    );
  }

  Widget _chestPanel() {
    final chests = _map(_account['chests']);
    final cfg = _map(_rewardConfig['chest']);
    final limit = math.max(1, _integer(cfg['daily_limit'], fallback: 5));
    final keys = _integer(chests['keys']);
    final dayMatches = '${chests['day'] ?? ''}' == _todayKey;
    final openedToday = dayMatches ? _integer(chests['opened_today']) : 0;
    final freeUsed = '${chests['last_free_day'] ?? ''}' == _todayKey;
    final completed = openedToday >= limit;
    final canOpen = !completed && (keys > 0 || !freeUsed);
    final detail = completed
        ? '$openedToday/$limit bugün • $_dailyResetText sonra yenilenir'
        : '$openedToday/$limit bugün • $keys anahtar${freeUsed && keys == 0 ? ' • $_dailyResetText sonra ücretsiz' : ''}';
    return _smallPanel(
      'Şans Sandığı',
      Icons.inventory_2_rounded,
      detail,
      canOpen
          ? OkxButton.purple(label: 'AÇ', height: 36, fontSize: 12, padding: const EdgeInsets.symmetric(horizontal: 10), onTap: _busy ? null : _openChest)
          : OkxButton.ghost(label: completed ? 'BİTTİ' : 'ANAHTAR YOK', height: 36, fontSize: 11, padding: const EdgeInsets.symmetric(horizontal: 8)),
    );
  }

  Widget _canakPanel() => _smallPanel(
        'Çanak',
        Icons.savings_rounded,
        '${_format(_integer(_canak['balance']))} altın',
        const Text('%2 KOMİSYON', style: TextStyle(fontSize: 10.0, color: Colors.white54, fontWeight: FontWeight.w900)),
      );

  Widget _smallPanel(String title, IconData icon, String value, Widget action) {
    // Royal Night: her ödül kartı kendi 3B görseliyle (çark, sandık, hediye, para).
    final art = switch (icon) {
      Icons.casino_rounded => OkxAssets.wheelArt,
      Icons.inventory_2_rounded => OkxAssets.chest,
      Icons.calendar_month_rounded => OkxAssets.giftArt,
      Icons.savings_rounded => OkxAssets.coinsPile,
      _ => null,
    };
    return SizedBox(
      width: 286,
      child: OkxPanel(
        radius: 18,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        child: Row(children: [
          SizedBox(
            width: 50,
            height: 50,
            child: art == null ? Icon(icon, color: OkeyXColors.gold, size: 26) : OkxArt(art, placeholder: Icon(icon, color: OkeyXColors.gold, size: 26)),
          ),
          const SizedBox(width: 8),
          Expanded(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: OkxText.title.copyWith(fontSize: 14)),
            const SizedBox(height: 2),
            Text(value, maxLines: 2, overflow: TextOverflow.ellipsis, style: OkxText.subtitle.copyWith(fontSize: 11)),
          ])),
          const SizedBox(width: 8),
          ConstrainedBox(constraints: const BoxConstraints(minWidth: 78, maxWidth: 96, minHeight: 34), child: action),
        ]),
      ),
    );
  }

  Widget _missionsPanel() => _panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('GÖREVLER', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13)),
            const SizedBox(height: 8),
            _missionGroup('Günlük', _list(_missions['daily']).map(_map).toList()),
            const SizedBox(height: 9),
            _missionGroup('Haftalık', _list(_missions['weekly']).map(_map).toList()),
          ],
        ),
      );

  Widget _missionGroup(String title, List<Map<String, dynamic>> rows) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontSize: 10.5, color: OkeyXColors.gold, fontWeight: FontWeight.w900)),
          for (final m in rows)
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${m['title']}', style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800)),
                        const SizedBox(height: 2),
                        LinearProgressIndicator(value: (_integer(m['progress']) / (_integer(m['target']).clamp(1, 999))).clamp(0.0, 1.0), minHeight: 3),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text('${_integer(m['progress'])}/${_integer(m['target'])}', style: const TextStyle(fontSize: 10.5, color: Colors.white54)),
                  const SizedBox(width: 8),
                  FilledButton.tonal(
                    onPressed: _busy || m['claimed'] == true
                        ? null
                        : (m['complete'] == true
                            ? () => _claimMission('${m['id']}')
                            : () => setState(() => _selected = 1)),
                    child: Text(m['claimed'] == true ? 'ALINDI' : m['complete'] == true ? 'AL' : 'OYNA', style: const TextStyle(fontSize: 10.5)),
                  ),
                ],
              ),
            ),
        ],
      );

  Widget _achievementsPanel() {
    final rows = _list(_account['achievements']).map(_map).toList();
    return _panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('BAŞARIMLAR', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13)),
        const SizedBox(height: 7),
        if (rows.isEmpty) const Text('İlk başarım için bir masa tamamla.', style: TextStyle(fontSize: 10.5, color: Colors.white54)),
        Wrap(spacing: 7, runSpacing: 7, children: [for (final a in rows) Chip(avatar: const Icon(Icons.emoji_events_rounded, size: 15, color: OkeyXColors.gold), label: Text('${a['title']}', style: const TextStyle(fontSize: 10.5)))]),
      ]),
    );
  }

  Widget _seasonPanel() {
    final milestones = _list(_season['milestones']).map(_map).toList();
    final claimed = _list(_season['claimed']).map((e) => '$e').toSet();
    final points = _integer(_season['points']);
    return _panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [const Text('SEZONLUK ETKİNLİK', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13)), const Spacer(), Text('${_season['id'] ?? ''} • $points puan', style: const TextStyle(fontSize: 10.5, color: Colors.white54))]),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final m in milestones)
              SizedBox(
                width: 190,
                child: Container(
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(color: Colors.white.withValues(alpha: .04), borderRadius: BorderRadius.circular(12), border: Border.all(color: points >= _integer(m['points']) ? OkeyXColors.mint.withValues(alpha: .5) : Colors.white12)),
                  child: Row(children: [Expanded(child: Text('${_integer(m['points'])} puan • ${_format(_integer(m['chips']))} 🟡', style: const TextStyle(fontSize: 10.5))), FilledButton.tonal(onPressed: points >= _integer(m['points']) && !claimed.contains('${m['id']}') ? () => _claimSeason('${m['id']}') : null, child: Text(claimed.contains('${m['id']}') ? '✓' : 'AL', style: const TextStyle(fontSize: 9.5)))]),
                ),
              ),
          ],
        ),
      ]),
    );
  }

  Widget _leaguePanel() {
    final rows = _list(_leaderboard['rows']).map(_map).toList();
    return _panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Text('HAFTALIK LİGLER', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13)),
          const Spacer(),
          TextButton.icon(onPressed: _changeCity, icon: const Icon(Icons.location_city_rounded, size: 16), label: Text('${_map(_account['league'])['city'] ?? 'Denizli'}', style: const TextStyle(fontSize: 10.5))),
        ]),
        Wrap(spacing: 6, children: [
          ChoiceChip(label: const Text('Global'), selected: _leagueScope == 'global', onSelected: (_) => _switchLeague('global')),
          ChoiceChip(label: const Text('Şehir'), selected: _leagueScope == 'city', onSelected: (_) => _switchLeague('city')),
          ChoiceChip(label: const Text('Aylık'), selected: _leagueScope == 'monthly', onSelected: (_) => _switchLeague('monthly')),
          ChoiceChip(label: const Text('Arkadaş'), selected: _leagueScope == 'friends', onSelected: (_) => _switchLeague('friends')),
        ]),
        const SizedBox(height: 7),
        for (final row in rows.take(12))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(children: [SizedBox(width: 28, child: Text('#${_integer(row['rank'])}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 10.5))), Expanded(child: Row(children: [Flexible(child: cosmeticName('${row['name']}', _map(row['loadout']), size: 10.5, fallback: OkeyXColors.cream)), Text(' • ${row['tier']}', style: const TextStyle(fontSize: 10.5))])), Text('${_integer(row['points'])} puan', style: const TextStyle(fontSize: 10.5, color: Colors.white54))]),
          ),
      ]),
    );
  }

  Widget _socialPage(bool compact) => RefreshIndicator(
        onRefresh: _refreshAccountBits,
        child: ListView(
          padding: EdgeInsets.all(compact ? 11 : 18),
          children: [
            // Royal Night sosyal başlık: arkadaşlar, mesajlar, sohbet, engellenenler.
            Row(children: [
              const OkxIconView(OkxIcon.friends, size: 34),
              const SizedBox(width: 6),
              const OkxRibbon('Arkadaşlar', height: 38),
              const Spacer(),
              OkxButton.purple(label: 'MESAJLAR', icon: Icons.mail_rounded, height: 38, fontSize: 11.5, padding: const EdgeInsets.symmetric(horizontal: 12), trailing: _dmUnread > 0 ? OkxBadge(count: _dmUnread) : null, onTap: _openDmInbox),
              const SizedBox(width: 6),
              OkxButton.green(label: 'SOHBET', icon: Icons.forum_rounded, height: 38, fontSize: 11.5, padding: const EdgeInsets.symmetric(horizontal: 12), onTap: _openChat),
              const SizedBox(width: 6),
              OkxButton.ghost(label: 'ENGELLENENLER', icon: Icons.block_rounded, height: 38, fontSize: 11.5, padding: const EdgeInsets.symmetric(horizontal: 12), onTap: () => Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => BlockedPlayersScreen(api: _api))).then((_) => _refreshAccountBits())),
            ]),
            const SizedBox(height: 10),
            if (_socialLocked) _accountLinkGate() else _friendsPanel(),
            const SizedBox(height: 10), _communityPanel(),
            if (!_socialLocked) ...[
              const SizedBox(height: 10), _referralPanel(),
              const SizedBox(height: 10), _clubPanel(),
            ],
          ],
        ),
      );

  Widget _accountLinkGate() => OkxPanel(
        radius: 22,
        padding: const EdgeInsets.all(18),
        child: Row(children: [
          Container(width: 58, height: 58, decoration: BoxDecoration(shape: BoxShape.circle, color: OkeyXColors.gold.withValues(alpha: .12)), child: const Icon(Icons.person_add_alt_1_rounded, color: OkeyXColors.gold, size: 30)),
          const SizedBox(width: 14),
          const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('SOSYAL PROFİLİNİ AÇ', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
            SizedBox(height: 4),
            Text('Arkadaşlarını Oyuncu ID ile bul, ekle ve aynı masaya davet et. Hesabını bağlamak yalnızca ilerlemeni kurtarmayı kolaylaştırır.', style: TextStyle(fontSize: 10.5, color: Colors.white60)),
          ])),
          OkxButton(label: 'HESABI BAĞLA', icon: Icons.link_rounded, height: 42, onTap: _openSettings),
        ]),
      );

  Widget _chancePage(bool compact) => RefreshIndicator(
        onRefresh: _refreshEconomy,
        child: ListView(
          padding: EdgeInsets.all(compact ? 9 : 14),
          children: [
            ChanceHall(api: _api, hub: _phase4Hub, onRefresh: _refreshEconomy, onMessage: _flash, onWalletChanged:_applyWalletImmediate, onOpenStore: () => setState(() {
      _phase4Tab = 0;
      _selected = 6;
    }), soundEnabled: _preferences.soundEnabled, vibrationEnabled: _preferences.vibrationEnabled),
          ],
        ),
      );

  Widget _operationsPage(bool compact) {
    if (!_isStaff) return const Center(child: Text('Bu alan yalnızca yetkili OkeyX ekibi içindir.', style: TextStyle(color: Colors.white54)));
    final staff = _map(_phase4Hub['staff']);
    return ListView(
      padding: EdgeInsets.all(compact ? 12 : 20),
      children: [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            gradient: const LinearGradient(colors: [Color(0xFF211641), Color(0xFF191032), Color(0xFF120C22)]),
            border: Border.all(color: OkeyXColors.gold.withValues(alpha: .42)),
            boxShadow: const [BoxShadow(color: Color(0x44000000), blurRadius: 24, offset: Offset(0, 10))],
          ),
          child: Row(children: [
            Container(width: 64, height: 64, decoration: BoxDecoration(shape: BoxShape.circle, color: OkeyXColors.gold.withValues(alpha: .12), border: Border.all(color: OkeyXColors.gold.withValues(alpha: .45))), child: const Icon(Icons.admin_panel_settings_rounded, color: OkeyXColors.gold, size: 34)),
            const SizedBox(width: 14),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('OKEYX OPERASYON MERKEZİ', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
              Text('${staff['role'] ?? 'staff'} • ${_list(staff['permissions']).length} aktif yetki', style: const TextStyle(fontSize: 10.5, color: OkeyXColors.gold, fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              const Text('Moderasyon, cüzdan düzeltmeleri, RTP, etkinlik ve denetim kayıtları tek merkezde.', style: TextStyle(fontSize: 10.5, color: Colors.white60)),
            ])),
            Column(mainAxisSize: MainAxisSize.min, children: [
              FilledButton.icon(onPressed: _openOwnerCenter, icon: const Icon(Icons.gavel_rounded), label: const Text('ŞİKÂYET & DESTEK')),
              const SizedBox(height: 6),
              FilledButton.tonalIcon(onPressed: _openStaffConsole, icon: const Icon(Icons.dashboard_customize_rounded), label: const Text('PANELİ AÇ')),
            ]),
          ]),
        ),
      ],
    );
  }

  Future<void> _openStaffConsole() async {
    await showDialog<void>(context: context, barrierDismissible: false, builder: (_) => StaffConsoleDialog(api: _api));
    await _refreshEconomy();
  }

  Widget _searchFriendAction(Map<String, dynamic> p) {
    final id = '${p['id']}';
    final name = '${p['name'] ?? 'Oyuncu'}';
    final rel = '${p['relationship'] ?? (_sentFriendRequests.contains(id) ? 'sent' : 'none')}';
    final blocked = p['blocked_by_me'] == true;
    // 20.11.24: arama sonucunda da özel mesaj, davet, şikâyet ve engelleme.
    final menu = PopupMenuButton<String>(
      icon: const Icon(Icons.more_vert_rounded, color: OkeyXColors.muted),
      onSelected: (v) => v == 'invite' ? _inviteFriend(id) : _socialSafety(id, v, name: name),
      itemBuilder: (_) => [
        if (!blocked) const PopupMenuItem(value: 'dm', child: Row(children: [Icon(Icons.mail_rounded, size: 18, color: OkeyXColors.gold), SizedBox(width: 8), Text('Özel mesaj')])),
        if (!blocked && _resumeSession != null) const PopupMenuItem(value: 'invite', child: Text('Masama davet et')),
        const PopupMenuItem(value: 'report', child: Text('Şikâyet et')),
        PopupMenuItem(value: blocked ? 'unblock' : 'block', child: Text(blocked ? 'Engeli kaldır' : 'Engelle')),
      ],
    );
    Widget main;
    if (blocked) {
      main = const Chip(label: Text('ENGELLİ', style: TextStyle(fontSize: 10)));
    } else if (rel == 'friend') {
      main = const Chip(label: Text('ARKADAŞ', style: TextStyle(fontSize: 10)));
    } else if (rel == 'sent') {
      main = TextButton(onPressed: () => _cancelFriendRequest(id), child: const Text('İSTEK GİTTİ', style: TextStyle(fontSize: 10)));
    } else if (rel == 'incoming') {
      main = Row(mainAxisSize: MainAxisSize.min, children: [IconButton.filledTonal(onPressed: () => _acceptFriend(id), icon: const Icon(Icons.check_rounded, size: 16)), IconButton(onPressed: () => _declineFriend(id), icon: const Icon(Icons.close_rounded, size: 16))]);
    } else {
      main = FilledButton.tonalIcon(onPressed: () => _friendRequest(id), icon: const Icon(Icons.person_add_alt_1_rounded, size: 14), label: const Text('EKLE', style: TextStyle(fontSize: 10)));
    }
    return Row(mainAxisSize: MainAxisSize.min, children: [main, menu]);
  }

  /// Arkadaşlar (onaylı A+C tasarımı): üstte başlık + sekmeler + arama;
  /// solda liste, sağda istekler, son oynadıkların ve "arkadaşlarla masa kur".
  Widget _friendsPanel() {
    final online = _friends.where((p) => p['online'] == true || p['in_game'] == true).toList();
    final rows = switch (_friendTab) {
      'requests' => const <Map<String, dynamic>>[],
      'all' => [..._friends]..sort((a, b) => _friendRank(a).compareTo(_friendRank(b))),
      _ => online..sort((a, b) => _friendRank(a).compareTo(_friendRank(b))),
    };
    Widget seg(String id, String label) {
      final on = _friendTab == id;
      return GestureDetector(
        onTap: () => setState(() => _friendTab = id),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: on ? OkeyXColors.neon.withValues(alpha: .14) : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: on ? OkeyXColors.neon.withValues(alpha: .6) : Colors.transparent),
          ),
          child: Text(label, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w900, color: on ? OkeyXColors.neon : OkeyXColors.muted)),
        ),
      );
    }

    final header = Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 10, runSpacing: 8, children: [
      const OkxTitle('Arkadaşlar', size: 20),
      Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(color: const Color(0x66000000), borderRadius: BorderRadius.circular(12), border: Border.all(color: OkeyXColors.line)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          seg('online', 'ÇEVRİMİÇİ ${online.length}'),
          seg('all', 'TÜMÜ ${_friends.length}'),
          seg('requests', 'İSTEKLER ${_requests.length}'),
        ]),
      ),
      SizedBox(
        width: 250,
        height: 40,
        child: TextField(
          controller: _playerSearchController,
          onSubmitted: _searchPlayers,
          textInputAction: TextInputAction.search,
          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
          decoration: InputDecoration(
            isDense: true,
            hintText: 'İsim ya da oyuncu kodu',
            prefixIcon: const Icon(Icons.search_rounded, size: 18),
            suffixIcon: IconButton(icon: const Icon(Icons.arrow_forward_rounded, size: 18), onPressed: () => _searchPlayers(_playerSearchController.text)),
            filled: true,
            fillColor: const Color(0x66000000),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: OkeyXColors.line)),
          ),
        ),
      ),
    ]);

    final list = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (_searchResults.isNotEmpty) ...[
        Row(children: [
          const OkxLabel('Arama sonuçları', color: OkeyXColors.gold),
          const Spacer(),
          TextButton(onPressed: () => setState(() => _searchResults = []), child: const Text('KAPAT')),
        ]),
        for (final p in _searchResults) _socialPersonRow(p, action: _searchFriendAction(p)),
        const SizedBox(height: 10),
      ],
      if (_friendTab == 'requests') ...[
        if (_requests.isEmpty) _friendEmpty(Icons.mark_email_read_rounded, 'Bekleyen arkadaşlık isteğin yok.'),
        for (final p in _requests) _socialPersonRow(p, request: true, action: _requestActions(p)),
      ] else ...[
        if (rows.isEmpty)
          _friendEmpty(
            Icons.group_off_rounded,
            _friends.isEmpty ? 'Henüz arkadaşın yok. İsimle ya da oyuncu koduyla ara, son oynadıklarından ekle.' : 'Şu an çevrimiçi arkadaşın yok. TÜMÜ sekmesinden hepsini görebilirsin.',
          ),
        for (final p in rows) _socialPersonRow(p, action: _friendAction(p)),
      ],
    ]);

    final side = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (_requests.isNotEmpty)
        Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.fromLTRB(12, 10, 10, 8),
          decoration: BoxDecoration(color: const Color(0x66000000), borderRadius: BorderRadius.circular(16), border: Border.all(color: OkeyXColors.gold.withValues(alpha: .7))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            OkxLabel('ARKADAŞLIK İSTEKLERİ • ${_requests.length}', color: OkeyXColors.gold),
            for (final p in _requests.take(4))
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(children: [
                  GestureDetector(onTap: () => _openProfile(p), child: OkxAvatar(name: '${p['name'] ?? 'Oyuncu'}', imageUrl: '${p['avatar_url'] ?? ''}', size: 28)),
                  const SizedBox(width: 8),
                  Expanded(child: Text('${p['name'] ?? 'Oyuncu'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w900))),
                  _requestActions(p, compact: true),
                ]),
              ),
          ]),
        ),
      Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 10, 8),
        decoration: BoxDecoration(color: const Color(0x66000000), borderRadius: BorderRadius.circular(16), border: Border.all(color: OkeyXColors.line)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const OkxLabel('Son oynadıkların', color: OkeyXColors.neon),
          if (_recent.isEmpty)
            const Padding(padding: EdgeInsets.only(top: 6), child: Text('Bir masa bitirdiğinde birlikte oynadıkların burada görünür.', style: TextStyle(fontSize: 11, color: OkeyXColors.muted))),
          for (final p in _recent.take(6))
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(children: [
                GestureDetector(onTap: () => _openProfile(p), child: OkxAvatar(name: '${p['name'] ?? 'Oyuncu'}', imageUrl: '${p['avatar_url'] ?? ''}', size: 26)),
                const SizedBox(width: 8),
                Expanded(child: Text('${p['name'] ?? 'Oyuncu'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800))),
                if (_friends.any((x) => '${x['id']}' == '${p['id']}'))
                  const Icon(Icons.check_rounded, size: 16, color: OkeyXColors.neon)
                else
                  OkxButton.ghost(label: '+ EKLE', height: 28, fontSize: 10.5, padding: const EdgeInsets.symmetric(horizontal: 10), onTap: () => _friendRequest('${p['id']}')),
              ]),
            ),
        ]),
      ),
      const SizedBox(height: 10),
      OkxButton.green(label: 'ARKADAŞLARLA MASA KUR', icon: Icons.add_circle_outline_rounded, height: 44, expand: true, onTap: _createRoomDialog),
    ]);

    return _panel(
      child: LayoutBuilder(builder: (context, c) {
        final wide = c.maxWidth > 640;
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          header,
          const SizedBox(height: 10),
          if (wide)
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: list),
              const SizedBox(width: 12),
              SizedBox(width: 250, child: side),
            ])
          else ...[list, const SizedBox(height: 10), side],
        ]);
      }),
    );
  }

  /// Masada/izlenebilir > çevrimiçi > çevrimdışı.
  int _friendRank(Map<String, dynamic> p) => p['in_game'] == true ? 0 : (p['online'] == true ? 1 : 2);

  Widget _friendEmpty(IconData icon, String text) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Row(children: [
          Icon(icon, color: OkeyXColors.dim),
          const SizedBox(width: 9),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 12, color: OkeyXColors.muted, fontWeight: FontWeight.w600))),
        ]),
      );

  /// Ortak profil kartı (arkadaşlar, istekler, son oynadıkların, sohbet).
  void _openProfile(Map<String, dynamic> p) {
    final id = '${p['id'] ?? p['player_id'] ?? ''}';
    if (id.isEmpty) return;
    unawaited(showPlayerProfileSheet(context, api: _api, playerId: id, seed: p));
  }

  Widget _requestActions(Map<String, dynamic> p, {bool compact = false}) => Row(mainAxisSize: MainAxisSize.min, children: [
        OkxButton.green(label: compact ? '' : 'KABUL', icon: compact ? Icons.check_rounded : null, height: compact ? 30 : 34, fontSize: 11, padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 14), onTap: () => _acceptFriend('${p['id']}')),
        const SizedBox(width: 6),
        OkxButton.ghost(label: '', icon: Icons.close_rounded, height: compact ? 30 : 34, padding: const EdgeInsets.symmetric(horizontal: 8), onTap: () => _declineFriend('${p['id']}')),
      ]);

  /// Arkadaş satırının ana düğmesi: masaya katıl / izle / davet et.
  Widget _friendAction(Map<String, dynamic> p) => Row(mainAxisSize: MainAxisSize.min, children: [
        if (p['joinable'] == true)
          OkxButton.green(label: 'MASAYA KATIL', icon: Icons.login_rounded, height: 36, fontSize: 11.5, padding: const EdgeInsets.symmetric(horizontal: 12), onTap: () => _joinFriendRoom(p))
        else if (p['in_game'] == true && p['can_spectate'] == true)
          OkxButton(label: 'İZLE', icon: Icons.visibility_rounded, height: 36, fontSize: 11.5, padding: const EdgeInsets.symmetric(horizontal: 14), onTap: () => _watchRoom('${p['room_id'] ?? ''}'))
        else if (p['in_game'] == true)
          const Tooltip(message: 'Masa sahibi izlemeyi kapattı', child: Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: Text('OYUNDA', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: OkeyXColors.muted))))
        else if (p['online'] == true)
          OkxButton(label: 'MASAMA DAVET ET', icon: Icons.send_rounded, height: 36, fontSize: 11.5, padding: const EdgeInsets.symmetric(horizontal: 12), onTap: () => _resumeSession == null ? _flash('Önce bir masa kur; sonra arkadaşını davet et.') : _inviteFriend('${p['id']}')),
        const SizedBox(width: 2),
        PopupMenuButton<String>(
          icon: const Icon(Icons.more_vert_rounded, color: OkeyXColors.muted),
          onSelected: (v) => v == 'coins'
              ? _showCoinTransfer(p)
              : v == 'dm'
                  ? _openDm(p)
                  : (v == 'remove' ? _removeFriend('${p['id']}') : _socialSafety('${p['id']}', v, name: '${p['name'] ?? 'Oyuncu'}')),
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'dm', child: Row(children: [Icon(Icons.mail_rounded, size: 18, color: OkeyXColors.gold), SizedBox(width: 8), Text('Özel mesaj')])),
            PopupMenuItem(value: 'coins', child: Row(children: [Icon(Icons.paid_rounded, size: 18, color: OkeyXColors.gold), SizedBox(width: 8), Text('Altın gönder')])),
            PopupMenuItem(value: 'remove', child: Text('Arkadaştan çıkar')),
            PopupMenuItem(value: 'mute', child: Text('Sessize al')),
            PopupMenuItem(value: 'block', child: Text('Engelle')),
            PopupMenuItem(value: 'report', child: Text('Şikâyet et')),
          ],
        ),
      ]);

  Widget _socialPersonRow(Map<String, dynamic> p, {required Widget action, bool request = false}) {
    final online = p['online'] == true, inGame = p['in_game'] == true;
    final status = request
        ? 'Sana arkadaşlık isteği gönderdi'
        : inGame
            ? (p['joinable'] == true ? 'Masada • ${p['room_name'] ?? 'OkeyX masası'} • ${_integer(p['occupied'])}/4 • yer var' : 'Oyunda • ${p['room_name'] ?? 'OkeyX masası'}${p['can_spectate'] == true ? ' • izlenebilir' : ''}')
            : '${p['status']}' == 'lobby'
                ? 'Lobide • Çevrimiçi'
                : (online ? 'Çevrimiçi' : 'Çevrimdışı');
    final color = request ? OkeyXColors.gold : inGame ? const Color(0xFFFFD98A) : (online ? OkeyXColors.mint : OkeyXColors.dim);
    final name = '${p['name'] ?? 'Oyuncu'}';
    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: inGame ? const Color(0x14FFD278) : const Color(0x0DFFEBC8),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: inGame ? const Color(0x59E8C478) : const Color(0x14E8C478)),
      ),
      child: Row(children: [
        GestureDetector(onTap: () => _openProfile(p), child: OkxAvatar(name: name, imageUrl: '${p['avatar_url'] ?? ''}', size: 40, online: online || inGame)),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            cosmeticName(name, _map(p['loadout']), size: 14, fallback: OkeyXColors.cream),
            const SizedBox(height: 2),
            Text('$status • LV ${_integer(p['level'])}${'${p['public_id'] ?? ''}'.isEmpty ? '' : ' • ${p['public_id']}'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: color)),
          ]),
        ),
        const SizedBox(width: 8),
        action,
      ]),
    );
  }

  // ------------------------------------------------------------ GELEN DAVET
  final Set<String> _shownInvites = <String>{};
  OverlayEntry? _inviteEntry;

  Future<void> _pollAlerts() async {
    if (_alertBusy) return;
    _alertBusy = true;
    try {
      final data = await _api.notifications();
      if (!mounted) return;
      setState(() => _notifications = data);
      _checkInvites();
      await _checkWalletEvents();
    } catch (_) {
    } finally {
      _alertBusy = false;
    }
  }

  /// Biri altın gönderdiğinde ya da çanak kırıldığında bakiyeyi hemen tazele.
  Future<void> _checkWalletEvents() async {
    var changed = false;
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    for (final n in _notificationRows) {
      final kind = '${n['kind']}';
      if (n['read'] == true || !const {'social_transfer', 'canak'}.contains(kind)) continue;
      // Gruplanan transferde satır aynı kalır, sayaç artar: her yeni transfer ayrı haber.
      final id = 'w-${n['id']}-${_map(n['data'])['count'] ?? 1}';
      if (_shownInvites.contains(id)) continue;
      _shownInvites.add(id);
      if (now - _integer(n['created_at']) > 300) continue;
      changed = true;
      if (mounted && !_tableOpen) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: const Color(0xFF1C1237),
          content: Row(children: [
            const Icon(Icons.paid_rounded, color: OkeyXColors.gold),
            const SizedBox(width: 8),
            Expanded(child: Text('${n['message'] ?? n['title'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w800))),
          ]),
        ));
      }
    }
    if (!changed) return;
    try {
      final account = await _api.account();
      if (mounted) setState(() => _account = {..._account, 'chips': _integer(account['chips'], fallback: _chips)});
      if (!_tableOpen) unawaited(GameAudio.sfx('reward'));
    } catch (_) {}
  }

  void _checkInvites() {
    // Masadayken açılır pencere/ses yok: oyunu bölmez. Bildirim zilde durur,
    // masadan çıkınca son 2 dakikanın daveti yine gösterilir.
    if (!mounted || _inviteEntry != null || _tableOpen) return;
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    for (final n in _notificationRows) {
      final kind = '${n['kind']}';
      if (n['read'] == true || !const {'invite', 'friend_request', 'friend', 'friend_table'}.contains(kind)) continue;
      final id = '${n['id']}';
      if (_shownInvites.contains(id)) continue;
      _shownInvites.add(id);
      if (now - _integer(n['created_at']) > 120) continue;
      final event = '${_map(n['data'])['event']}';
      if (kind == 'invite' || (kind == 'friend_table' && event != 'playing')) {
        _showInviteToast(n);
      } else {
        final fromId = '${_map(n['data'])['from_id'] ?? ''}';
        if (kind == 'friend_request' && fromId.isNotEmpty) _shownInvites.add('req-$fromId');
        _showSocialToast(n);
      }
      break;
    }
    _checkFriendRequestSplash();
  }

  /// Bildirim satırı kaçsa bile bekleyen arkadaşlık isteği splash olarak çıkar.
  void _checkFriendRequestSplash() {
    if (!mounted || _inviteEntry != null) return;
    for (final p in _requests) {
      final id = '${p['id'] ?? ''}'.trim();
      if (id.isEmpty) continue;
      final key = 'req-$id';
      if (_shownInvites.contains(key)) continue;
      _shownInvites.add(key);
      final name = '${p['name'] ?? 'Bir oyuncu'}';
      _showSocialToast({
        'kind': 'friend_request',
        'message': '$name seni arkadaş olarak eklemek istiyor.',
        'data': {'from_id': id},
      });
      break;
    }
  }

  /// Masa daveti: küçük köşe bildirimi (oyunu kapatmaz). Aynı gönderen +
  /// aynı masa için ikinci davet gösterilmez; 40 sn sonra kendiliğinden kapanır.
  final Map<String, int> _inviteKeys = <String, int>{};

  void _showInviteToast(Map<String, dynamic> n) {
    final data = _map(n['data']);
    final roomId = '${data['room_id'] ?? ''}';
    if (roomId.isEmpty) return;
    final key = '${data['from_id'] ?? ''}:$roomId';
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (nowMs - (_inviteKeys[key] ?? 0) < 60000) return;
    _inviteKeys[key] = nowMs;
    unawaited(GameAudio.sfx('chat', enabled: _preferences.soundEnabled, volume: .8));
    if (_preferences.vibrationEnabled) unawaited(HapticFeedback.mediumImpact());
    late OverlayEntry entry;
    void close() {
      if (_inviteEntry == entry) _inviteEntry = null;
      entry.remove();
      Future<void>.delayed(const Duration(milliseconds: 200), () { if (mounted) _checkInvites(); });
    }
    final variant = '${data['variant'] ?? ''}';
    final mode = data['room_name'] == null
        ? 'Özel masa'
        : '${okxRuleSummary(variant: variant.isEmpty ? 'non_fold' : variant, turbo: data['turbo'] == true, assisted: data['assisted'] != false)} • ${okxShort(_integer(data['entry_fee']))}';
    entry = OverlayEntry(
      builder: (_) => InviteToast(
        fromName: '${data['from_name'] ?? ''}'.trim().isEmpty ? 'Bir arkadaşın' : '${data['from_name']}',
        avatarUrl: data['from_avatar'] == null ? null : '${data['from_avatar']}',
        mode: mode,
        onAccept: () {
          close();
          if (_tableOpen) {
            _flash('Önce şu anki masadan çık, sonra davete katıl.');
            return;
          }
          unawaited(_runBusy(() async {
            final session = await _api.joinRoom(roomId);
            _resumeSession = session;
            await _openTable(session);
          }));
        },
        onDecline: close,
        onTimeout: close,
      ),
    );
    _inviteEntry = entry;
    Overlay.of(context, rootOverlay: true).insert(entry);
  }

  /// Arkadaşlık isteği / kabul: üstten kayan bildirim.
  void _showSocialToast(Map<String, dynamic> n) {
    final kind = '${n['kind']}';
    final data = _map(n['data']);
    final fromId = '${data['from_id'] ?? ''}';
    unawaited(GameAudio.sfx('chat', enabled: _preferences.soundEnabled, volume: .8));
    if (_preferences.vibrationEnabled) unawaited(HapticFeedback.mediumImpact());
    late OverlayEntry entry;
    void close() {
      if (_inviteEntry == entry) _inviteEntry = null;
      entry.remove();
    }
    entry = OverlayEntry(
      builder: (_) => _InviteToast(
        label: kind == 'friend_request' ? 'ARKADAŞLIK İSTEĞİ' : 'ARKADAŞ',
        icon: kind == 'friend_request' ? Icons.person_add_alt_1_rounded : Icons.handshake_rounded,
        title: '${n['message'] ?? n['title'] ?? ''}',
        acceptLabel: kind == 'friend_request' && fromId.isNotEmpty ? 'KABUL ET' : null,
        declineLabel: kind == 'friend_request' && fromId.isNotEmpty ? 'REDDET' : 'TAMAM',
        seconds: 12,
        onJoin: () {
          close();
          if (fromId.isNotEmpty) unawaited(_acceptFriend(fromId));
        },
        onDecline: () {
          close();
          if (kind == 'friend_request' && fromId.isNotEmpty) unawaited(_declineFriend(fromId));
        },
        onTimeout: close,
      ),
    );
    _inviteEntry = entry;
    Overlay.of(context, rootOverlay: true).insert(entry);
  }

  Widget _referralPanel() => _panel(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final narrow = constraints.maxWidth < 520;
            final info = Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.group_add_rounded, color: OkeyXColors.gold, size: 27),
              const SizedBox(width: 10),
              Flexible(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('DAVET / REFERRAL', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12)),
                Text('Kodun: ${_referral['code'] ?? '-'} • ${_integer(_referral['referrals'])} davet', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10.5, color: Colors.white54)),
              ])),
            ]);
            final button = OutlinedButton(onPressed: _redeemReferralDialog, child: const Text('KOD GİR'));
            if (narrow) {
              return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [info, const SizedBox(height: 8), button]);
            }
            return Row(children: [Expanded(child: info), const SizedBox(width: 10), button]);
          },
        ),
      );

  Widget _clubPanel() {
    final club = _map(_clubs['club']);
    final listing = _list(_clubs['clubs']).map(_map).toList();
    final tournament = _map(_clubs['tournament']);
    final tournamentRows = _list(tournament['rows']).map(_map).toList();
    if (club.isEmpty) {
      return _panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [const Expanded(child: Text('KULÜPLER', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13))), FilledButton.tonal(onPressed: _createClubDialog, child: const Text('KULÜP KUR'))]),
          const SizedBox(height: 7),
          if (listing.isEmpty) const Padding(padding: EdgeInsets.symmetric(vertical: 10), child: Row(children: [Icon(Icons.shield_outlined, color: Colors.white38), SizedBox(width: 8), Expanded(child: Text('Henüz listelenecek kulüp yok. İlk kulübü sen kurabilir veya topluluğunu davet koduyla büyütebilirsin.', style: TextStyle(fontSize: 10.5, color: Colors.white54)))])),
          for (final c in listing.take(12))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(children: [SizedBox(width: 28, child: Text('#${_integer(c['rank'])}', style: const TextStyle(fontSize: 10.5, color: OkeyXColors.gold, fontWeight: FontWeight.w900))), Expanded(child: Text('${c['name']} • ${_integer(c['members'])}/50', style: const TextStyle(fontSize: 10.5))), Text('${_integer(c['season_points'])} puan', style: const TextStyle(fontSize: 10.5, color: Colors.white54)), const SizedBox(width: 6), FilledButton.tonal(onPressed: () => _joinClub('${c['id']}'), child: const Text('KATIL', style: TextStyle(fontSize: 9.5)))]),
            ),
          if (tournamentRows.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('${tournament['title'] ?? 'Kulüpler Kupası'} • ${tournament['season_id'] ?? ''}', style: const TextStyle(fontSize: 10.5, color: Colors.white54, fontWeight: FontWeight.w800)),
          ],
        ]),
      );
    }
    final members = _list(club['member_profiles']).map(_map).toList();
    final chat = _list(club['chat']).map(_map).toList();
    return _panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [Expanded(child: Text('${club['name']}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14))), Text('${members.length}/50 üye', style: const TextStyle(fontSize: 10.5, color: Colors.white54)), const SizedBox(width: 6), if ('${club['owner_id']}' == _profile.userId) TextButton(onPressed: _closeClub, style: TextButton.styleFrom(foregroundColor: OkeyXColors.danger), child: const Text('KULÜBÜ KAPAT')) else TextButton(onPressed: _leaveClub, child: const Text('AYRIL'))]),
        const SizedBox(height: 4),
        ClubWeekPanel(api: _api, club: club, soundEnabled: _preferences.soundEnabled, onChanged: () { unawaited(_refreshAccountBits()); unawaited(_refreshEconomy()); }),
        const SizedBox(height: 8),
        Row(children: [
          const Expanded(child: Text('Kulüp sohbeti', style: TextStyle(fontSize: 11, color: OkeyXColors.gold, fontWeight: FontWeight.w900))),
          OkxButton.green(label: 'SOHBETİ AÇ', icon: Icons.forum_rounded, height: 30, fontSize: 10.5, padding: const EdgeInsets.symmetric(horizontal: 10), onTap: () => _openChat(channel: 'club')),
        ]),
        // Önizleme: son 3 mesaj (tam sohbet canlı ekranda, geçmiş sayfalı).
        for (final m in chat.reversed.take(3).toList().reversed)
          Text(m['deleted'] == true ? '${m['name']}: (kaldırıldı)' : '${m['name']}: ${m['text']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: Colors.white70)),
        const SizedBox(height: 9),
        Row(children: [
          Expanded(child: Text('${tournament['title'] ?? 'KULÜPLER KUPASI'}', style: const TextStyle(fontSize: 10.5, color: OkeyXColors.gold, fontWeight: FontWeight.w900))),
          if (tournament['my_rank'] != null) Text('Sıra #${_integer(tournament['my_rank'])}', style: const TextStyle(fontSize: 9.5, color: Colors.white54)),
        ]),
        const SizedBox(height: 4),
        for (final row in tournamentRows.take(5))
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Row(children: [
              SizedBox(width: 28, child: Text('#${_integer(row['rank'])}', style: const TextStyle(fontSize: 9.5, color: OkeyXColors.gold, fontWeight: FontWeight.w900))),
              Expanded(child: Text('${row['name']}', style: const TextStyle(fontSize: 10.5))),
              Text('${_integer(row['season_points'])} puan', style: const TextStyle(fontSize: 9.5, color: Colors.white54)),
            ]),
          ),
      ]),
    );
  }

  Widget _clubPage(bool compact) => RefreshIndicator(
        onRefresh: _refreshAccountBits,
        child: ListView(
          padding: EdgeInsets.all(compact ? 11 : 18),
          children: [
            OkxGameCard(
              tone: OkxCardTone.teal,
              radius: 20,
              rim: 2.4,
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  const OkxIconView(OkxIcon.club, size: 50),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        OkxRibbon('Kulüp Merkezi', height: 36),
                        Text('Kulüp sohbeti, görevler ve sezonluk kulüp rekabeti.', style: TextStyle(fontSize: 10.5, color: Colors.white60)),
                      ],
                    ),
                  ),
                  Text('${_integer(_season['points'])} sezon puanı', style: const TextStyle(fontSize: 10.5, color: OkeyXColors.gold, fontWeight: FontWeight.w900)),
                ],
              ),
            ),
            const SizedBox(height: 10),
            _clubPanel(),
            const SizedBox(height: 10),
            _panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('DAVET & TOPLULUK', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w900)),
                  const SizedBox(height: 7),
                  Text('Davet kodun: ${_referral['code'] ?? '-'}', style: const TextStyle(fontSize: 10.5, color: OkeyXColors.gold, fontWeight: FontWeight.w900)),
                  const SizedBox(height: 4),
                  Text('${_friends.length} arkadaş • ${_recent.length} son oynanan oyuncu', style: const TextStyle(fontSize: 10.5, color: Colors.white60)),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      FilledButton.tonal(onPressed: () => setState(() => _selected = 3), child: const Text('ARKADAŞLAR', style: TextStyle(fontSize: 10.5))),
                      const SizedBox(width: 7),
                      OutlinedButton(onPressed: _showReferral, child: const Text('DAVET KODU', style: TextStyle(fontSize: 10.5))),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      );

  Widget _actionCard(IconData icon, String title, String detail, Color color, Future<void> Function() onTap, bool compact) => SizedBox(
        width: compact ? 185 : 235,
        child: Material(
          color: const Color(0xD91D1339),
          borderRadius: BorderRadius.circular(17),
          child: InkWell(
            onTap: _busy ? null : onTap,
            borderRadius: BorderRadius.circular(17),
            child: Padding(
              padding: const EdgeInsets.all(13),
              child: Row(children: [Container(width: 38, height: 38, decoration: BoxDecoration(color: color.withValues(alpha: .14), borderRadius: BorderRadius.circular(12)), child: Icon(icon, color: color, size: 20)), const SizedBox(width: 9), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 10)), Text(detail, style: const TextStyle(fontSize: 10.5, color: Colors.white54))]))]),
            ),
          ),
        ),
      );

  Widget _panel({required Widget child}) => OkxLeather(radius: 18, padding: const EdgeInsets.all(14), child: child);

  Widget _sectionTitle(String text) => Padding(padding: const EdgeInsets.only(bottom: 8), child: OkxLabel(text));

  Widget _statCard(String label, int value) => OkxLeather(width: 140, radius: 14, padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [OkxLabel(label), const SizedBox(height: 5), Text(okxFormat(value), style: const TextStyle(fontFamily: OkeyXFonts.number, fontSize: 20, color: Color(0xFFFFE9B0)))]));

  /// Royal Night profil kartı: çerçeveli avatar, seviye + rütbe, VIP/Elite,
  /// deneyim, unvan ve rozet, galibiyet oranı; düzenle / envanter / VIP.
  Widget _profileCard(bool compact) {
    final d = _lobbyData();
    final games = _integer(_stats['games']);
    final wins = _integer(_stats['wins']);
    final rate = games <= 0 ? 0 : (wins * 100 / games).round();
    final title = _equippedCosmetic('title');
    final badge = _equippedCosmetic('badge');
    final elite = _map(_phase4Hub['elite_member'])['active'] == true;
    final avatar = compact ? 64.0 : 78.0;
    Widget stat(String label, String value, OkxIcon icon) => Padding(
          padding: const EdgeInsets.only(right: 8),
          child: OkxPill(
            padding: const EdgeInsets.fromLTRB(6, 4, 12, 4),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              OkxIconView(icon, size: 24),
              const SizedBox(width: 6),
              Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(label, style: OkxText.subtitle.copyWith(fontSize: 10)),
                Text(value, style: OkxText.number.copyWith(fontSize: 14, color: const Color(0xFFFFE9B0))),
              ]),
            ]),
          ),
        );
    return OkxGameCard(
      tone: OkxCardTone.violet,
      radius: 22,
      rim: 2.6,
      glow: elite,
      padding: EdgeInsets.all(compact ? 12 : 16),
      child: Row(children: [
        SizedBox(width: avatar + 14, height: avatar + 14, child: Center(child: OkxFramedAvatar(name: d.name, imageUrl: d.avatarUrl, frameId: d.frameId, size: avatar))),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              Flexible(child: Text(d.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: OkxText.display.copyWith(fontSize: compact ? 20 : 24))),
              const SizedBox(width: 6),
              OkxLevelBadge(level: d.level, size: 30),
              OkxRankBadge(tier: OkxRankBadge.tierForLevel(d.level), size: 28),
              if (d.vipLevel > 0) ...[
                const SizedBox(width: 4),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), gradient: elite ? okxGoldRim : purpleGradient, border: Border.all(color: const Color(0xFFFFD86B), width: 1.2)),
                  child: Text('${elite ? 'ELITE ' : ''}VIP ${d.vipLevel}', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: elite ? const Color(0xFF3A1E02) : Colors.white)),
                ),
              ],
            ]),
            if (title != null || badge != null)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text([if (title != null) '«$title»', if (badge != null) 'Rozet: $badge'].join('  •  '), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Color(0xFFFFE08A))),
              ),
            const SizedBox(height: 6),
            Row(children: [
              Text('Lv ${d.level}', style: OkxText.label),
              const SizedBox(width: 8),
              Expanded(child: OkxXpBar(value: d.xpProgress, height: 10)),
              const SizedBox(width: 8),
              Text(d.xpText, style: OkxText.subtitle.copyWith(fontSize: 11)),
            ]),
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                stat('Oyun', okxFormat(games), OkxIcon.league),
                stat('Galibiyet', okxFormat(wins), OkxIcon.trophy),
                stat('Kazanma oranı', '%$rate', OkxIcon.achievement),
                OkxButton.purple(label: 'DÜZENLE', icon: Icons.edit_rounded, height: 38, fontSize: 11.5, padding: const EdgeInsets.symmetric(horizontal: 12), onTap: _openSettings),
                const SizedBox(width: 6),
                OkxButton.green(label: 'ENVANTER', icon: Icons.inventory_2_rounded, height: 38, fontSize: 11.5, padding: const EdgeInsets.symmetric(horizontal: 12), onTap: () => _goPhase4(1)),
                const SizedBox(width: 6),
                OkxButton(label: 'VIP', icon: Icons.workspace_premium_rounded, height: 38, fontSize: 11.5, padding: const EdgeInsets.symmetric(horizontal: 12), onTap: () => _goPhase4(2)),
              ]),
            ),
          ]),
        ),
      ]),
    );
  }

  List<Widget> _historyPreview() {
    final rows = _list(_account['history']).map(_map).toList();
    if (rows.isEmpty) return [const Text('Henüz maç geçmişi yok. İlk maçını oyna!', style: TextStyle(fontSize: 12, color: OkeyXColors.muted, fontWeight: FontWeight.w600))];
    return rows.take(5).map((m) {
      final won = m['won'] == true;
      final delta = _integer(m['chips_delta'], fallback: _integer(m['payout']));
      return Padding(
        padding: const EdgeInsets.only(bottom: 7),
        child: OkxLeather(
          radius: 14,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          child: Row(children: [
            Icon(won ? Icons.emoji_events_rounded : Icons.sports_esports_rounded, size: 20, color: won ? OkeyXColors.gold : OkeyXColors.muted),
            const SizedBox(width: 10),
            Expanded(child: Text(won ? 'Galibiyet' : 'Maç tamamlandı', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: OkeyXColors.cream))),
            if (delta != 0) ...[
              Text('${delta > 0 ? '+' : ''}${okxShort(delta)}', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: delta > 0 ? OkeyXColors.mint : OkeyXColors.danger)),
              const SizedBox(width: 12),
            ],
            Text('${_integer(m['rounds'])} el', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: OkeyXColors.muted)),
          ]),
        ),
      );
    }).toList();
  }

  String get _modeSummary => '${_turbo ? '★ Turbo' : 'Standart'} • ${_variant == 'duz' ? 'Klasik Okey' : _variant == 'fold' ? 'Katlamalı' : 'Katlamasız'} • ${_teamMode == 'paired' ? 'Eşli' : 'Tek'} • ${_assisted ? 'Yardımlı' : 'Yardımsız'} • $_rounds El • ${_format(_entryFee)} altın';

  int _requiredBalance(int fee, bool turbo) => math.max(0, fee) * (turbo ? 10 : 1);

  Future<bool> _ensureBalance(int fee, bool turbo) async {
    final required = _requiredBalance(fee, turbo);
    if (_chips >= required) return true;
    await _showInsufficientFunds(required);
    return false;
  }

  Future<void> _showInsufficientFunds(int required) async {
    final missing = math.max(0, required - _chips);
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => OkxAlert(
        backgroundColor: const Color(0xFF130D26),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: BorderSide(color: OkeyXColors.gold.withValues(alpha: .32))),
        title: const Row(children: [Icon(Icons.account_balance_wallet_rounded, color: OkeyXColors.gold), SizedBox(width: 8), Text('ALTIN GEREKİYOR')]),
        content: SizedBox(width: 430, child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Bu oyun için en az ${_format(required)} altın gerekiyor.', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900)),
          const SizedBox(height: 6),
          Text('Bakiyen ${_format(_chips)} • ${_format(missing)} altın eksik.', style: const TextStyle(fontSize: 10.5, color: Colors.white60)),
          const SizedBox(height: 10),
          Container(padding: const EdgeInsets.all(10), decoration: BoxDecoration(color: OkeyXColors.gold.withValues(alpha: .07), borderRadius: BorderRadius.circular(13), border: Border.all(color: OkeyXColors.gold.withValues(alpha: .18))), child: const Row(children: [Icon(Icons.local_offer_rounded, color: OkeyXColors.gold, size: 18), SizedBox(width: 7), Expanded(child: Text('Günlük fırsatlar eksik bakiyeyi daha uygun paketlerle tamamlamana yardım eder.', style: TextStyle(fontSize: 10.5, color: Colors.white70)))])),
        ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('VAZGEÇ')),
          FilledButton.icon(onPressed: () { Navigator.pop(dialogContext); setState(() => _selected = 6); }, icon: const Icon(Icons.storefront_rounded), label: const Text('PAKETLERE BAK')),
        ],
      ),
    );
  }

  /// Öğretici Masa: 101 / Klasik elle oynanan öğretici ya da kural kartları.
  Future<void> _openTutorial() async {
    final pick = await showTutorialChooser(context);
    if (!mounted || pick == null) return;
    if (pick == 'cards') {
      await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => TutorialScreen(onPractice: () => unawaited(_practicePlay())),
      ));
      return;
    }
    await _runGuidedTutorial(pick);
  }

  /// Elle oynanan öğretici; "Antrenmana başla" o modun bahissiz masasını açar.
  Future<String?> _runGuidedTutorial(String mode) => Navigator.of(context).push<String>(MaterialPageRoute<String>(
        builder: (_) => GuidedTutorialScreen(
          mode: mode,
          userId: _profile.userId,
          sound: _preferences.soundEnabled,
          onPractice: () => unawaited(_practicePlay(variant: mode == 'klasik' ? 'duz' : 'non_fold')),
        ),
      ));

  Future<void> _practicePlay({String? variant}) async {
    await _runBusy(() async {
      final session = await _api.practice(variant: variant ?? _variant, assisted: _assisted);
      await _openTable(session);
    });
  }

  Future<void> _quickPlay() async {
    if (!await _ensureBalance(_entryFee, _turbo)) return;
    await _runBusy(() async {
        final session = await _api.quick(turbo: _turbo, variant: _variant, teamMode: _teamMode, entryFee: _entryFee, rounds: _rounds, assisted: _assisted);
        await _openTable(session);
      });
  }

  Future<void> _createRoomDialog() async {
    final name = TextEditingController(text: '${_profile.displayName} Masası');
    final password = TextEditingController();
    var turbo = _turbo;
    var variant = _variant;
    var teamMode = _teamMode;
    var assisted = _assisted;
    var rounds = _rounds;
    var entryFee = _entryFee;
    var turnSeconds = _turnSeconds;
    var usePassword = false;
    var advancedOpen = false;
    var setupStep = 0;
    var botFill = false;
    var autoStart = false;
    try {
      final result = await showDialog<bool>(
        context: context,
        barrierColor: const Color(0x99000000),
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, localSet) {
            Widget seg<T>(List<(T, String)> options, T selected, ValueChanged<T> changed) => Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(color: const Color(0x66000000), borderRadius: BorderRadius.circular(12), border: Border.all(color: OkeyXColors.line)),
                  child: Row(children: [
                    for (final o in options)
                      Expanded(
                        child: GestureDetector(
                          onTap: () => localSet(() => changed(o.$1)),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 150),
                            height: 34,
                            margin: const EdgeInsets.symmetric(horizontal: 2),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(9),
                              gradient: selected == o.$1 ? const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFFE36B), Color(0xFFFFA928)]) : null,
                              boxShadow: selected == o.$1 ? const [BoxShadow(color: Color(0xFF13573F), offset: Offset(0, 2))] : null,
                            ),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 6),
                                child: Text(o.$2, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: selected == o.$1 ? okxTextDark : OkeyXColors.muted)),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ]),
                );
            Widget toggle(String label, IconData icon, bool value, ValueChanged<bool> changed) => GestureDetector(
                  onTap: () => localSet(() => changed(!value)),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(color: const Color(0x40000000), borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0x1FE8C478))),
                    child: Row(children: [
                      Icon(icon, size: 15, color: OkeyXColors.muted),
                      const SizedBox(width: 7),
                      Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: OkeyXColors.cream))),
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        width: 40,
                        height: 22,
                        padding: const EdgeInsets.all(3),
                        alignment: value ? Alignment.centerRight : Alignment.centerLeft,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          gradient: value ? const LinearGradient(colors: [Color(0xFF17B77A), Color(0xFF4DFFC1)]) : null,
                          color: value ? null : const Color(0x1FFFFFFF),
                        ),
                        child: Container(width: 16, height: 16, decoration: BoxDecoration(shape: BoxShape.circle, color: value ? Colors.white : const Color(0xFFA9D9BC))),
                      ),
                    ]),
                  ),
                );
            Widget label(String t) => Padding(padding: const EdgeInsets.only(bottom: 7, top: 2), child: OkxLabel(t));

            final requiredBalance = _requiredBalance(entryFee, turbo);
            final canAfford = _chips >= requiredBalance;
            final pool = (turbo ? entryFee * 10 : entryFee) * 4;
            final tableName = name.text.trim().isEmpty ? '${_profile.displayName} Masası' : name.text.trim();
            final modeText = '${okxRuleSummary(variant: variant, turbo: turbo, assisted: assisted).toUpperCase()} • ${okxShort(entryFee)} • $rounds EL';
            Widget seat(String title, String sub, {bool me = false}) => SizedBox(
                  width: 96,
                  height: 74,
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    me
                        ? SizedBox(width: 48, height: 48, child: Center(child: OkxFramedAvatar(name: _profile.displayName, imageUrl: _profile.avatarUrl, frameId: _equippedFrameId(), size: 42)))
                        : Container(
                            width: 46,
                            height: 46,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: const Color(0x8C0B0717),
                              border: Border.all(color: botFill ? const Color(0xFFB98CFF) : const Color(0xB3E8C478), width: 2),
                              boxShadow: const [BoxShadow(color: Color(0x80000000), blurRadius: 8, offset: Offset(0, 3))],
                            ),
                            child: Icon(botFill ? Icons.smart_toy_rounded : Icons.add_rounded, color: const Color(0xFFFFD98A), size: 20),
                          ),
                    const SizedBox(height: 4),
                    Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: OkeyXColors.cream)),
                    Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, letterSpacing: .5, color: me ? OkeyXColors.mint : OkeyXColors.muted)),
                  ]),
                );
            return Dialog.fullscreen(
              backgroundColor: OkeyXColors.ink,
              child: OkxRoom(
                child: SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Expanded(
                        flex: 46,
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Row(children: [
                            OkxRoundIconButton(icon: OkxIcon.back, size: 40, tooltip: 'Geri', onTap: () => setupStep == 1 ? localSet(() => setupStep = 0) : Navigator.pop(dialogContext, false)),
                            const SizedBox(width: 10),
                            const OkxRibbon('Masa Kur', height: 38),
                            const SizedBox(width: 8),
                            const Expanded(child: Text('Koltuklara dokunup davet et ya da bot ekle', maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: OkeyXColors.muted, fontWeight: FontWeight.w700))),
                          ]),
                          const SizedBox(height: 10),
                          Expanded(
                            child: LayoutBuilder(builder: (context, c) {
                              // Koltuklar masanın DIŞINDA durur; masa adı ve kurallar hiçbir şeyle çakışmaz.
                              const seatW = 96.0, seatH = 74.0, gap = 6.0;
                              final w = math.max(120.0, math.min(math.min(c.maxWidth - 2 * (seatW + gap), 380.0), (c.maxHeight - 2 * (seatH + gap)) / .58));
                              final h = w * .58;
                              final cx = c.maxWidth / 2, cy = c.maxHeight / 2;
                              return Stack(children: [
                                Positioned(
                                  left: cx - w / 2,
                                  top: cy - h / 2,
                                  width: w,
                                  height: h,
                                  child: Container(
                                    padding: const EdgeInsets.all(3),
                                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(h / 2 + 3), gradient: okxGoldRim, boxShadow: const [BoxShadow(color: Color(0xAA000000), blurRadius: 24, offset: Offset(0, 12)), BoxShadow(color: Color(0x33FFC845), blurRadius: 26)]),
                                    child: Container(
                                    padding: const EdgeInsets.all(10),
                                    decoration: walnutDecoration(radius: BorderRadius.circular(h / 2)),
                                    child: OkxFelt(
                                      borderRadius: BorderRadius.circular(h / 2),
                                      child: Center(
                                        child: Padding(
                                          padding: EdgeInsets.symmetric(horizontal: w * .14),
                                          child: Column(mainAxisSize: MainAxisSize.min, children: [
                                            FittedBox(fit: BoxFit.scaleDown, child: OkxTitle(tableName, size: 18)),
                                            const SizedBox(height: 4),
                                            FittedBox(fit: BoxFit.scaleDown, child: Text(modeText, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: .6, color: Color(0xFFCFE8D8)))),
                                            if (turbo) const Padding(padding: EdgeInsets.only(top: 6), child: FittedBox(fit: BoxFit.scaleDown, child: OkxChip(label: 'TURBO • GİRİŞ ×10', icon: Icons.bolt_rounded, selected: true))),
                                          ]),
                                        ),
                                      ),
                                    ),
                                  ),
                                  ),
                                ),
                                Positioned(left: cx - seatW / 2, top: cy - h / 2 - seatH - gap, child: seat(botFill ? 'Bot' : 'Boş koltuk', botFill ? 'OTOMATİK' : 'DAVET / BOT')),
                                Positioned(left: cx - w / 2 - seatW - gap, top: cy - seatH / 2, child: seat(botFill ? 'Bot' : 'Boş koltuk', botFill ? 'OTOMATİK' : 'DAVET / BOT')),
                                Positioned(left: cx + w / 2 + gap, top: cy - seatH / 2, child: seat(botFill ? 'Bot' : 'Boş koltuk', botFill ? 'OTOMATİK' : 'DAVET / BOT')),
                                Positioned(left: cx - seatW / 2, top: cy + h / 2 + gap, child: seat(_profile.displayName, 'MASA SAHİBİ', me: true)),
                              ]);
                            }),
                          ),
                          const Text('Davet edilen arkadaşına bildirim gider. Boş koltuklar istersen botla dolar.', style: TextStyle(fontSize: 10.5, color: OkeyXColors.muted, fontWeight: FontWeight.w600)),
                        ]),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        flex: 54,
                        child: OkxPanel(
                          radius: 24,
                          padding: const EdgeInsets.fromLTRB(18, 14, 18, 12),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                            Expanded(
                              child: SingleChildScrollView(
                                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                                  if (setupStep == 0) ...[
                                  label('OYUN TÜRÜ'),
                                  Row(children: [
                                    for (final option in [('non_fold', '101 OKEY', 'Seri ve çift açmalı', OkxAssets.sq101, OkxCardTone.ruby), ('duz', 'KLASİK OKEY', '14 taşı diz, son taşla bitir', OkxAssets.sqKlasik, OkxCardTone.emerald)])
                                      Expanded(child: Padding(padding: const EdgeInsets.only(right: 6), child: Builder(builder: (_) {
                                        final sel = option.$1 == 'duz' ? variant == 'duz' : variant != 'duz';
                                        return AnimatedOpacity(
                                          duration: const Duration(milliseconds: 180),
                                          opacity: sel ? 1 : .62,
                                          child: OkxGameCard(
                                            tone: option.$5,
                                            glow: sel,
                                            radius: 16,
                                            rim: sel ? 3 : 1.6,
                                            padding: const EdgeInsets.all(8),
                                            onTap: () => localSet(() { if (option.$1 == 'duz') { variant = 'duz'; turbo = false; } else if (variant == 'duz') { variant = 'non_fold'; } }),
                                            child: Row(children: [
                                              OkxArt(option.$4, width: 56, height: 56, placeholder: const SizedBox(width: 56, height: 56)),
                                              const SizedBox(width: 8),
                                              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                                Text(option.$2, maxLines: 1, style: OkxText.display.copyWith(fontSize: 16)),
                                                const SizedBox(height: 3),
                                                Text(option.$3, maxLines: 2, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Color(0xDDFFFFFF))),
                                              ])),
                                              if (sel) const Icon(Icons.check_circle_rounded, color: Color(0xFFFFE08A), size: 20),
                                            ]),
                                          ),
                                        );
                                      }))),
                                  ]),
                                  const SizedBox(height: 10),
                                  const Text('Oyun türünü seçtikten sonra masa kurallarını ve giriş ayarlarını belirleyeceksin.', style: TextStyle(fontSize: 11, color: OkeyXColors.muted, fontWeight: FontWeight.w700)),
                                  const SizedBox(height: 10),
                                  toggle('Boş koltukları botla doldur', Icons.smart_toy_rounded, botFill, (v) => botFill = v),
                                  const SizedBox(height: 6),
                                  toggle('Herkes hazır olunca otomatik başlat', Icons.play_circle_fill_rounded, autoStart, (v) => autoStart = v),
                                  ] else ...[
                                  // İki sütun: solda kurallar, sağda giriş/el/hamle. Kaydırmadan sığar.
                                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                                      label(variant == 'duz' ? 'KLASİK OKEY KURALLARI' : '101 OKEY KURALLARI'),
                                      OkxRuleSwitches(
                                        height: 36,
                                        gap: 6,
                                        vertical: true,
                                        variant: variant,
                                        turbo: turbo,
                                        assisted: assisted,
                                        onVariant: (v) => localSet(() => variant = v),
                                        onTurbo: (v) => localSet(() => turbo = v),
                                        onAssisted: (v) => localSet(() => assisted = v),
                                      ),
                                      const SizedBox(height: 8),
                                      label('OYUNCULAR'),
                                      OkxPairSwitch(
                                        left: 'Tekli',
                                        right: 'Eşli',
                                        rightIcon: Icons.groups_2_rounded,
                                        height: 36,
                                        rightSelected: teamMode == 'paired',
                                        onChanged: (r) => localSet(() => teamMode = r ? 'paired' : 'solo'),
                                      ),
                                    ])),
                                    const SizedBox(width: 14),
                                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                                      label('GİRİŞ'),
                                      OkxFeePicker(value: entryFee, turbo: turbo && variant != 'duz', balance: _chips, onChanged: (v) => localSet(() => entryFee = v)),
                                      const SizedBox(height: 6),
                                      label('EL SAYISI'),
                                      seg<int>(const [(1, '1 El'), (2, '2 El'), (3, '3 El')], rounds, (v) => rounds = v),
                                      const SizedBox(height: 6),
                                      label('HAMLE SÜRESİ'),
                                      seg<int>(const [(20, '20 sn'), (35, '35 sn'), (45, '45 sn')], turnSeconds, (v) => turnSeconds = v),
                                    ])),
                                  ]),
                                  const SizedBox(height: 8),
                                  GestureDetector(onTap: () => localSet(() => advancedOpen = !advancedOpen), child: Row(children: [Icon(advancedOpen ? Icons.expand_less_rounded : Icons.tune_rounded, size: 16, color: OkeyXColors.gold), const SizedBox(width: 6), const Text('GELİŞMİŞ AYARLAR', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: .8, color: OkeyXColors.gold)), const Spacer(), Text(advancedOpen ? 'GİZLE' : 'MASA ADI • ŞİFRE', style: const TextStyle(fontSize: 10.5, color: OkeyXColors.muted))])),
                                  if (advancedOpen) ...[
                                    const SizedBox(height: 8),
                                    label('Masa adı'),
                                    TextField(controller: name, maxLength: 24, onChanged: (_) => localSet(() {}), decoration: const InputDecoration(counterText: '', isDense: true, prefixIcon: Icon(Icons.edit_rounded, size: 17))),
                                    const SizedBox(height: 8),
                                    toggle('Şifreli masa', Icons.lock_rounded, usePassword, (v) => usePassword = v),
                                    if (usePassword) ...[
                                      const SizedBox(height: 8),
                                      TextField(controller: password, obscureText: true, maxLength: 24, decoration: const InputDecoration(labelText: 'Masa şifresi', counterText: '', isDense: true, prefixIcon: Icon(Icons.key_rounded, size: 17))),
                                    ],
                                  ],
                                  ],
                                ]),
                              ),
                            ),
                            const SizedBox(height: 10),
                            Row(children: [
                              Expanded(
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                                  Text(canAfford ? 'ÖDÜL HAVUZU' : 'BAKİYE YETERSİZ', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 1.4, color: canAfford ? OkeyXColors.muted : OkeyXColors.danger)),
                                  const SizedBox(height: 3),
                                  Row(children: [
                                    const OkxCoin(size: 18),
                                    const SizedBox(width: 6),
                                    Flexible(child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(canAfford ? okxShort(pool) : '${okxShort(requiredBalance - _chips)} eksik', style: TextStyle(fontFamily: OkeyXFonts.number, fontSize: 17, color: canAfford ? const Color(0xFFFFD98A) : OkeyXColors.danger)))),
                                  ]),
                                ]),
                              ),
                              setupStep == 1
                                  ? OkxButton.ghost(label: 'GERİ', height: 46, onTap: () => localSet(() => setupStep = 0))
                                  : OkxButton.red(label: 'İPTAL', height: 46, onTap: () => Navigator.pop(dialogContext, false)),
                              const SizedBox(width: 10),
                              OkxButton(label: setupStep == 0 ? 'DEVAM ET' : 'MASAYI KUR', icon: Icons.play_arrow_rounded, height: 46, fontSize: 15, padding: const EdgeInsets.symmetric(horizontal: 22), onTap: () => setupStep == 0 ? localSet(() => setupStep = 1) : Navigator.pop(dialogContext, true)),
                            ]),
                          ]),
                        ),
                      ),
                    ]),
                  ),
                ),
              ),
            );
          },
        ),
      );
      if (result != true) return;
      if (!await _ensureBalance(entryFee, turbo)) return;
      setState(() {
        _turbo = turbo;
        _variant = variant;
        _teamMode = teamMode;
        _assisted = assisted;
        _rounds = rounds;
        _entryFee = entryFee;
        _turnSeconds = turnSeconds;
      });
      await _runBusy(() async {
        final session = await _api.createRoom(name: name.text, turbo: turbo, variant: variant, teamMode: teamMode, entryFee: entryFee, rounds: rounds, assisted: assisted, turnSeconds: turnSeconds, password: usePassword ? password.text : '');
        _resumeSession = session;
        await _showRoomLaunchSplash(name.text.trim().isEmpty ? '${_profile.displayName} Masası' : name.text.trim(), turbo: turbo);
        await _openTable(session, autoBotLevel: botFill ? 'medium' : null, autoStart: autoStart);
      });
    } finally {
      name.dispose();
      password.dispose();
    }
  }

  Future<void> _showRoomLaunchSplash(String roomName, {required bool turbo}) async {
    if (!mounted) return;
    final navigator = Navigator.of(context, rootNavigator: true);
    unawaited(showGeneralDialog<void>(
      context: context,
      barrierDismissible: false,
      barrierColor: const Color(0xCC000000),
      transitionDuration: const Duration(milliseconds: 160),
      pageBuilder: (_, __, ___) => Material(
        color: Colors.transparent,
        child: Center(
          child: Container(
            width: 360,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xF22A1462), Color(0xF20D0628)]), borderRadius: BorderRadius.circular(24), border: Border.all(color: const Color(0xFFE7B54C), width: 2), boxShadow: const [BoxShadow(color: Color(0x99000000), blurRadius: 30), BoxShadow(color: Color(0x44FFC845), blurRadius: 30)]),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TweenAnimationBuilder<double>(tween: Tween(begin: .78, end: 1), duration: const Duration(milliseconds: 420), curve: Curves.easeOutBack, builder: (_, v, child) => Transform.scale(scale: v, child: child), child: Container(width: 64, height: 64, decoration: BoxDecoration(shape: BoxShape.circle, color: (turbo ? OkeyXColors.gold : OkeyXColors.mint).withValues(alpha: .10), border: Border.all(color: (turbo ? OkeyXColors.gold : OkeyXColors.mint).withValues(alpha: .35))), child: Icon(turbo ? Icons.bolt_rounded : Icons.table_bar_rounded, size: 31, color: turbo ? OkeyXColors.gold : OkeyXColors.mint))),
              const SizedBox(height: 9),
              Text(roomName, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900)),
              const SizedBox(height: 3),
              Text(turbo ? 'Turbo masa hazırlanıyor…' : 'Masa hazırlanıyor…', style: const TextStyle(fontSize: 12, color: OkeyXColors.muted, fontWeight: FontWeight.w700)),
              const SizedBox(height: 10),
              ClipRRect(borderRadius: BorderRadius.circular(99), child: const LinearProgressIndicator(minHeight: 5)),
            ]),
          ),
        ),
      ),
    ));
    await Future<void>.delayed(const Duration(milliseconds: 720));
    if (mounted && navigator.canPop()) navigator.pop();
  }

  Future<void> _joinRoom(Map<String, dynamic> room) async {
    final fee = _integer(room['entry_fee']);
    final turbo = room['turbo'] == true;
    if (!await _ensureBalance(fee, turbo)) return;
    if (!mounted) return;
    String? password;
    if (room['locked'] == true) {
      final controller = TextEditingController();
      try {
        password = await showDialog<String>(
          context: context,
          builder: (dialogContext) => OkxAlert(title: const Text('Şifreli Masa'), content: TextField(controller: controller, obscureText: true, decoration: const InputDecoration(labelText: 'Masa şifresi')), actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('VAZGEÇ')), FilledButton(onPressed: () => Navigator.pop(dialogContext, controller.text), child: const Text('GİR'))]),
        );
      } finally {
        controller.dispose();
      }
      if (password == null) return;
    }
    await _runBusy(() async {
      final session = await _api.joinRoom('${room['room_id']}', password: password);
      _resumeSession = session;
      await _openTable(session);
    });
  }

  Future<void> _openTable(GameSession? session, {String? autoBotLevel, bool autoStart = false}) async {
    if (session == null) return;
    Telemetry.track('live_table_opened');
    await GameAudio.stopLobby();
    if (!mounted) return;
    _tableOpen = true;
    final tableResult = await Navigator.of(context).push<String>(MaterialPageRoute<String>(builder: (_) => TableScreen(profile: _profile, preferences: _preferences, initialSession: session, autoBotLevel: autoBotLevel, autoStart: autoStart, onClose: () async {}, onPreferencesChanged: (next) { if (mounted) setState(() => _preferences = next); unawaited(widget.repository.savePreferences(next)); widget.onBundleChanged(PlayerBundle(_profile, next)); })));
    _tableOpen = false;
    // Maç ödülü (mama/yem) ekranı hemen: aşağıdaki reklam/yenileme adımları
    // hata verse ya da uzun sürse de kaçmasın.
    Future<void>.delayed(const Duration(milliseconds: 600), () => unawaited(_showMatchFood()));
    if (mounted) {
      // Altın bitince masadan gelen oyuncu doğrudan altın paketlerini (MAĞAZA) görür.
      if (tableResult == 'store') setState(() { _phase4Tab = 0; _selected = 6; });
      // Lobiye dönüş: yalnız lobi müziği değil, oyuncunun ses ayarı neyse o
      // (radyo açıksa radyo) yeniden başlar. Eskiden radyo hiç geri gelmiyordu.
      unawaited(_applyAudio());
    }
    if (tableResult == 'left' || tableResult == 'lobby' || tableResult == 'store') {
      // Bilinçli ayrılış (MENÜ, ayrıl, atılma, maç bitti, altın bitti): aynı
      // masaya otomatik geri girme. Eskiden maç sonu MENÜ sonuç vermediği için
      // yeniden bağlanma denenip oyuncu aynı masaya geri gönderiliyordu.
      _resumeSession = null;
    } else {
      try {
        final adGate = await _api.matchTransitionAd();
        if (adGate['show_interstitial'] == true) {
          await _interstitialAds.showInterstitial();
        }
      } catch (_) {}
      try {
        _resumeSession = await _api.reconnect();
      } catch (_) {
        _resumeSession = null;
      }
    }
    await _refreshAccountBits();
    await _refreshRooms();
    if (mounted) setState(() {});
  }

  /// Maçlarda kazanılan mama/yem lobiye dönünce tek bir "kazandın" ekranıyla gösterilir.
  bool _matchFoodBusy = false;
  Future<void> _showMatchFood() async {
    if (_matchFoodBusy) return;
    _matchFoodBusy = true;
    try {
      final out = await _api.takeMatchFood();
      if (!mounted || _tableOpen) return;
      final got = _map(out['got']);
      if (got.isEmpty) return;
      unawaited(GameAudio.sfx('reward', enabled: _preferences.soundEnabled, volume: .8));
      await showFoodRewardSplash(context, got, title: 'MAÇ ÖDÜLÜ!', subtitle: 'Dostun ve çiftliğin için envantere eklendi.');
    } catch (_) {
    } finally {
      _matchFoodBusy = false;
    }
  }

  Future<void> _claimDaily() => _runBusy(() async {
        final out = await _api.daily();
        if (out['ok'] == true) {
          final accountState = _map(out['account']);
          final chips = _integer(accountState['chips'], fallback: _chips);
          final streak = _integer(out['streak'], fallback: 1);
          if (mounted) {
            setState(() => _account = {
              ..._account,
              ...accountState,
              'chips': chips,
              'daily': {..._map(accountState['daily']), 'last_claim_day': _todayKey, 'streak': streak},
            });
          }
          _flash('Günlük ödül alındı • +${_format(_integer(out['reward']))} altın');
          await _showRewardBurst('GÜNLÜK ÖDÜL', _integer(out['reward']), Icons.calendar_month_rounded);
        } else {
          _flash('${out['code']}' == 'already_claimed' ? 'Bugünkü ödül zaten alındı.' : 'Günlük ödül şu anda alınamıyor.');
          final accountState = _map(out['account']);
          if (mounted && accountState.isNotEmpty) setState(() => _account = {..._account, ...accountState});
        }
        unawaited(_refreshAccountBits());
      });

  Future<void> _spinWheel() => _runBusy(() async {
        final out = await _api.spinWheel();
        if (out['ok'] == true) {
          final reward = _integer(out['reward']);
          final chips = _integer(out['chips'], fallback: _chips);
          if (mounted) {
            setState(() => _account = {
              ..._account,
              'chips': chips,
              'wheel': {..._map(_account['wheel']), ..._map(out['wheel']), 'last_spin_day': _todayKey},
            });
          }
          await _showWheelSpin(reward, segments: _list(out['segments']).map((x) => _integer(_map(x)['reward'])).toList());
          await _showRewardBurst('ÇARK ÖDÜLÜ', reward, Icons.casino_rounded);
        } else {
          final code='${out['code'] ?? ''}';
          _flash(code=='already_spun' ? 'Bugünkü çark hakkını kullandın.' : 'Çark şu anda kullanılamıyor.');
        }
        unawaited(_refreshAccountBits());
      });

  Future<void> _openChest() => _runBusy(() async {
        final out = await _api.openChest();
        if (out['ok'] == true) {
          final reward = _integer(out['reward']);
          final chips = _integer(out['chips'], fallback: _chips);
          if (mounted) {
            setState(() => _account = {
              ..._account,
              'chips': chips,
              'chests': {..._map(_account['chests']), ..._map(out['chests']), if (out['free'] == true) 'last_free_day': _todayKey},
            });
          }
          await _showChestOpen(reward);
          await _showRewardBurst('ŞANS SANDIĞI', reward, Icons.inventory_2_rounded);
        } else {
          final code='${out['code'] ?? ''}';
          _flash(code=='no_chest_key' ? 'Bugünkü ücretsiz sandık kullanıldı ve anahtarın kalmadı.' : code=='daily_chest_limit' ? 'Bugünkü sandık hakkın doldu, yarın yenilenir.' : 'Sandık şu anda açılamıyor.');
        }
        unawaited(_refreshAccountBits());
      });

  Future<void> _claimMission(String id) => _runBusy(() async {
        final out = await _api.claimMission(id);
        if (out['ok'] == true) {
          await _showRewardBurst('GÖREV TAMAMLANDI', _integer(out['reward_chips']), Icons.task_alt_rounded);
        } else {
          _flash('Görev henüz hazır değil.');
        }
        await _refreshAccountBits();
      });

  Future<void> _claimSeason(String id) => _runBusy(() async {
        final out = await _api.claimSeason(id);
        if (out['ok'] == true) {
          await _showRewardBurst('SEZON ÖDÜLÜ', _integer(out['reward']), Icons.emoji_events_rounded);
        } else {
          _flash('Ödül alınamadı.');
        }
        await _refreshAccountBits();
      });

  Future<void> _showWheelSpin(int reward, {List<int> segments = const []}) async {
    if (!mounted) return;
    unawaited(GameAudio.sfx('wheel_spin', enabled: _preferences.soundEnabled, volume: .78));
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      barrierColor: const Color(0xE60E091B),
      builder: (_) => PrizeWheelDialog(reward: reward, segments: segments, sound: _preferences.soundEnabled, reducedMotion: _preferences.reducedMotionEnabled || _preferences.dataSaverEnabled),
    );
  }

  Future<void> _showChestOpen(int reward) async {
    if (!mounted) return;
    unawaited(GameAudio.sfx('chest_open', enabled: _preferences.soundEnabled, volume: .82));
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      barrierColor: const Color(0xE60E091B),
      builder: (_) => ChestOpenDialog(reward: reward, sound: _preferences.soundEnabled, reducedMotion: _preferences.reducedMotionEnabled || _preferences.dataSaverEnabled),
    );
  }

  StreamSubscription<Map<String, dynamic>>? _pushTapSub;
  StreamSubscription<Map<String, dynamic>>? _pushInSub;

  /// Push token'ını sunucuya kaydeder; bildirime dokunulunca ilgili sekmeyi açar.
  Future<void> _setupPush() async {
    if (!PushService.configured) return;
    final token = await PushService.token();
    if (token != null && token.isNotEmpty) {
      try {
        await _api.registerPush(token);
        // Arka plan yoklayıcısı, anlık bildirimle gelenleri ikinci kez göstermesin.
        try {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setBool('okx_push_ok', true);
        } catch (_) {}
      } catch (_) {}
    }
    _pushTapSub ??= PushService.taps.listen((data) {
      if (!mounted) return;
      unawaited(_handlePushTap(data));
    });
    unawaited(_consumeLocalTap());
    // Uygulama açıkken gelen anlık bildirim: daveti 3 sn yoklamayı beklemeden göster.
    _pushInSub ??= PushService.incoming.listen((_) {
      if (mounted) unawaited(_pollAlerts());
    });
  }

  Future<void> _consumeLocalTap() async {
    final tap = await PushService.takeLocalTap();
    if (tap != null && mounted) await _handlePushTap(tap);
  }

  /// Telefondaki bildirime dokunuldu: o satır okundu olur ve ilgili yere gidilir.
  Future<void> _handlePushTap(Map<String, dynamic> data) async {
    final nid = '${data['nid'] ?? ''}';
    if (nid.isNotEmpty) {
      _setNotiLocal(nid, (r) => {...r, 'read': true});
      unawaited(_api.markNotificationRead(nid).then((_) {}, onError: (_) {}));
    }
    await _refreshAccountBits();
    unawaited(_pollAlerts());
    if (!mounted) return;
    final kind = '${data['kind'] ?? ''}';
    final roomId = '${data['room_id'] ?? ''}';
    final from = '${data['from_id'] ?? ''}';
    switch (kind) {
      case 'invite' when roomId.isNotEmpty:
        await _runBusy(() async {
          final session = await _api.joinRoom(roomId);
          _resumeSession = session;
          await _openTable(session);
        });
      case 'support' when '${data['ticket_id'] ?? ''}'.isNotEmpty:
        _openSupport(ticketId: '${data['ticket_id']}');
      case 'friend_request' || 'friend' || 'friend_table' || 'gift_received' || 'social_transfer' when from.isNotEmpty:
        _openProfile({'id': from, 'name': data['from_name']});
      default:
        await _showNotifications();
    }
  }

  int _seenLevel = 0;

  /// Seviye atlama kutlaması (maç sonrası hesap yenilenince tetiklenir).
  Future<void> _showLevelUp(int level) async {
    if (!mounted) return;
    unawaited(GameAudio.sfx('reward', enabled: _preferences.soundEnabled, volume: .9));
    if (_preferences.vibrationEnabled) unawaited(HapticFeedback.heavyImpact());
    final calm = _preferences.reducedMotionEnabled || _preferences.dataSaverEnabled;
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Kapat',
      barrierColor: Colors.black54,
      transitionDuration: calm ? Duration.zero : const Duration(milliseconds: 380),
      transitionBuilder: (context, animation, _, child) => FadeTransition(
        opacity: animation,
        child: ScaleTransition(scale: CurvedAnimation(parent: animation, curve: Curves.elasticOut), child: child),
      ),
      pageBuilder: (dialogContext, _, __) => SafeArea(
        child: Center(
          child: GestureDetector(
            onTap: () => Navigator.pop(dialogContext),
            child: Container(
              width: 270,
              padding: const EdgeInsets.fromLTRB(22, 18, 22, 20),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(26),
                gradient: const LinearGradient(colors: [Color(0xFF322064), Color(0xFF180F30)]),
                border: Border.all(color: OkeyXColors.gold, width: 1.8),
                boxShadow: const [BoxShadow(color: Color(0x99F4C542), blurRadius: 34, spreadRadius: 1)],
              ),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.workspace_premium_rounded, size: 54, color: OkeyXColors.gold),
                const SizedBox(height: 6),
                const Text('SEVİYE ATLADIN!', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900, letterSpacing: 1, color: Colors.white, decoration: TextDecoration.none)),
                const SizedBox(height: 4),
                Text('LV $level', style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w900, color: OkeyXColors.gold, decoration: TextDecoration.none)),
                const SizedBox(height: 4),
                const Text('Devam etmek için dokun', style: TextStyle(fontSize: 10.5, color: Colors.white54, decoration: TextDecoration.none)),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showRewardBurst(String title, int reward, IconData icon) async {
    if (!mounted) return;
    unawaited(GameAudio.sfx('coin_shower', enabled: _preferences.soundEnabled, volume: .88));
    Future<void>.delayed(const Duration(milliseconds: 110), () => unawaited(GameAudio.sfx('reward', enabled: _preferences.soundEnabled, volume: .82)));
    if (_preferences.vibrationEnabled) unawaited(HapticFeedback.mediumImpact());
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Ödülü kapat',
      barrierColor: Colors.black54,
      transitionDuration: (_preferences.reducedMotionEnabled || _preferences.dataSaverEnabled) ? Duration.zero : const Duration(milliseconds: 320),
      transitionBuilder: (context, animation, _, child) => FadeTransition(
        opacity: animation,
        child: ScaleTransition(scale: CurvedAnimation(parent: animation, curve: Curves.elasticOut), child: child),
      ),
      pageBuilder: (dialogContext, _, __) => SafeArea(
        minimum: const EdgeInsets.all(8),
        child: Center(
          child: GestureDetector(
            onTap: () => Navigator.pop(dialogContext),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 285, maxHeight: 330),
              child: SingleChildScrollView(
                physics: const ClampingScrollPhysics(),
                child: Container(
            width: 285,
            padding: const EdgeInsets.fromLTRB(22, 18, 22, 20),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(26),
              gradient: const LinearGradient(colors: [Color(0xFF322064), Color(0xFF1A1133)]),
              border: Border.all(color: OkeyXColors.gold, width: 1.6),
              boxShadow: const [BoxShadow(color: Color(0x99F4C542), blurRadius: 34, spreadRadius: 1)],
            ),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Stack(clipBehavior:Clip.none,alignment: Alignment.center, children: [
                const SizedBox(width: 100, height: 82),
                if(!(_preferences.reducedMotionEnabled||_preferences.dataSaverEnabled))
                  for(var i=0;i<9;i++)
                    TweenAnimationBuilder<double>(
                      key:ValueKey('reward-coin-$i-$reward'),
                      tween:Tween(begin:0,end:1),
                      duration:Duration(milliseconds:700+(i%4)*120),
                      curve:Curves.easeIn,
                      builder:(context,v,child)=>Transform.translate(offset:Offset((i-4)*15.0,(-58+(116*v))+math.sin(v*math.pi*2+i)*7),child:Transform.rotate(angle:v*math.pi*3,child:Opacity(opacity:(1-v*.65).clamp(0,1),child:child))),
                      child:const Icon(Icons.monetization_on_rounded,size:15,color:OkeyXColors.gold),
                    ),
                Positioned.fill(child: Icon(Icons.auto_awesome_rounded, size: 82, color: OkeyXColors.gold.withValues(alpha: .20))),
                CircleAvatar(radius: 30, backgroundColor: OkeyXColors.gold.withValues(alpha: .16), child: Icon(icon, size: 36, color: OkeyXColors.gold)),
              ]),
              Text(title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w900, decoration: TextDecoration.none, color: Colors.white)),
              const SizedBox(height: 5),
              Text('+${_format(reward)} ALTIN', style: const TextStyle(fontSize: 23, fontWeight: FontWeight.w900, decoration: TextDecoration.none, color: OkeyXColors.gold)),
              const SizedBox(height: 7),
              const Text('ÖDÜL HESABINA EKLENDİ', style: TextStyle(fontSize: 10.0, fontWeight: FontWeight.w800, decoration: TextDecoration.none, color: Colors.white54)),
            ]),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _switchLeague(String scope) async {
    setState(() => _leagueScope = scope);
    try { final board = await _api.leaderboard(scope); if (mounted) setState(() => _leaderboard = board); } catch (_) {}
  }

  Future<void> _changeCity() async {
    final controller = TextEditingController(text: '${_map(_account['league'])['city'] ?? 'Denizli'}');
    try {
      final city = await showDialog<String>(context: context, builder: (dialogContext) => OkxAlert(title: const Text('Şehir Ligi'), content: TextField(controller: controller, maxLength: 40, decoration: const InputDecoration(labelText: 'Şehrin')), actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('VAZGEÇ')), FilledButton(onPressed: () => Navigator.pop(dialogContext, controller.text.trim()), child: const Text('KAYDET'))]));
      if (city == null || city.isEmpty) return;
      await _api.setCity(city); await _refreshAccountBits(); await _switchLeague('city');
    } finally { controller.dispose(); }
  }

  Future<void> _searchPlayers(String query) async {
    if (query.trim().isEmpty) return;
    try { final rows = await _api.searchPlayers(query.trim()); if (mounted) setState(() => _searchResults = rows); } catch (e) { _flash(_friendly(e)); }
  }

  int _parseCoinTransferAmount(String raw) {
    var text=raw.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '');
    if(text.isEmpty)return 0;
    var multiplier=1;
    final hasSuffix=text.endsWith('k')||text.endsWith('m')||text.endsWith('b');
    if(text.endsWith('k')){multiplier=1000;text=text.substring(0,text.length-1);}
    else if(text.endsWith('m')){multiplier=1000000;text=text.substring(0,text.length-1);}
    else if(text.endsWith('b')){multiplier=1000000000;text=text.substring(0,text.length-1);}
    if(!hasSuffix)text=text.replaceAll('.', '').replaceAll(',', '');
    final value=double.tryParse(text.replaceAll(',', '.'));
    if(value==null||value<=0)return 0;
    return (value*multiplier).round();
  }

  Future<void> _showCoinTransfer(Map<String,dynamic> friend) async {
    if(_busy)return;
    final targetId='${friend['id']??''}'.trim();
    if(targetId.isEmpty)return;
    final name='${friend['name']??'Arkadaş'}';
    final controller=TextEditingController(text:'100K');
    var selected=100000;
    final amount=await showDialog<int>(context:context,builder:(dialogContext)=>StatefulBuilder(builder:(dialogContext,setLocal){
      final parsed=_parseCoinTransferAmount(controller.text);
      // 20.11.24: tutar serbest, günlük sınır yok; sunucu bakiye ve kötüye kullanımı denetler.
      final enough=parsed>=1 && parsed<=_chips;
      return OkxAlert(
        title:Row(children:[const Icon(Icons.paid_rounded,color:OkeyXColors.gold),const SizedBox(width:7),Expanded(child:Text('$name • Altın Gönder',maxLines:1,overflow:TextOverflow.ellipsis))]),
        content:SizedBox(width:430,child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text('Bakiyen ${_format(_chips)} altın • Transferler kayıt altındadır; aynı cihazdaki hesaplar arasında yapılamaz.',style:const TextStyle(fontSize:11,color:Colors.white54)),
          const SizedBox(height:10),
          Wrap(spacing:6,runSpacing:6,children:[for(final q in const [10000,100000,500000,1000000,5000000,10000000]) ChoiceChip(label:Text(_format(q)),selected:selected==q,onSelected:(_){selected=q;controller.text=q>=1000000?'${q~/1000000}M':'${q~/1000}K';setLocal((){});})]),
          const SizedBox(height:10),
          TextField(controller:controller,keyboardType:const TextInputType.numberWithOptions(decimal:true),onChanged:(_)=>setLocal((){selected=0;}),decoration:const InputDecoration(labelText:'Miktar',hintText:'100K • 1M • 2000000',prefixIcon:Icon(Icons.monetization_on_rounded))),
          const SizedBox(height:7),
          Text(parsed<1?'Miktarı yaz.':parsed>_chips?'Bakiyen yetersiz.':'Gönderilecek: ${_format(parsed)} altın',style:TextStyle(fontSize:11.5,fontWeight:FontWeight.w800,color:enough?OkeyXColors.mint:OkeyXColors.danger)),
        ])),
        actions:[TextButton(onPressed:()=>Navigator.pop(dialogContext),child:const Text('VAZGEÇ')),FilledButton.icon(onPressed:enough?()=>Navigator.pop(dialogContext,parsed):null,icon:const Icon(Icons.send_rounded,size:16),label:const Text('GÖNDER'))],
      );
    }));
    controller.dispose();
    if(amount==null||amount<=0||!mounted)return;
    await _runBusy(() async {
      final out=await _api.transferCoins(targetId,amount);
      if(out['ok']==true){
        _applyWalletImmediate({'coins':_integer(out['sender_chips'],fallback:_chips),'diamonds':_integer(_account['diamonds'])});
        if(_preferences.vibrationEnabled)unawaited(HapticFeedback.mediumImpact());
        unawaited(GameAudio.sfx('reward',enabled:_preferences.soundEnabled,volume:.55));
        _flash('$name kullanıcısına ${_format(amount)} altın gönderildi.');
      }else{
        final code='${out['code']??'transfer_failed'}';
        final message=switch(code){
          'friends_only'=>'Altın yalnızca arkadaşlara gönderilebilir.',
          'insufficient_balance'=>'Bakiyen yetersiz.',
          'transfer_minimum'=>'Minimum 1.000 altın gönderebilirsin.',
          'transfer_too_large'=>'Tek seferde en fazla 2M gönderebilirsin.',
          'transfer_daily_limit'=>'Bugünkü arkadaş transfer hakkın doldu.',
          'transfer_same_device'=>'Aynı cihazdaki hesaplar arasında altın gönderilemez.',
          'chips_locked_in_match'=>'Maç sürerken masa ücreti kadar altının kilitli; maç bitince gönderebilirsin.',
          'receiver_balance_cap'=>'Alıcının bakiyesi üst sınıra ulaştı.',
          'transfer_too_frequent'=>'Kısa sürede çok fazla transfer yaptın; birkaç dakika sonra tekrar dene.',
          _=>'Altın gönderilemedi • $code',
        };
        _flash(message);
      }
      await _refreshAccountBits();
    });
  }

  Future<void> _friendRequest(String id) => _runBusy(() async {final out=await _api.friendRequest(id);final code='${out['code'] ?? ''}';_flash(out['ok']==true?(code=='accepted'?'Arkadaşlık karşılıklı kabul edildi.':code=='already_pending'?'İstek zaten bekliyor.':'Arkadaşlık isteği gönderildi.'):_friendly(code));await _refreshAccountBits();});
  Future<void> _acceptFriend(String id) => _runBusy(() async {await _api.acceptFriend(id); await _refreshAccountBits();});
  Future<void> _declineFriend(String id) => _runBusy(() async {await _api.declineFriend(id); await _refreshAccountBits();});
  Future<void> _cancelFriendRequest(String id) => _runBusy(() async {await _api.cancelFriendRequest(id); await _refreshAccountBits();});
  Future<void> _removeFriend(String id) => _runBusy(() async {await _api.removeFriend(id); await _refreshAccountBits();});
  Future<void> _joinFriendRoom(Map<String,dynamic> p) => _runBusy(() async {final room='${p['room_id']??''}';if(room.isEmpty){_flash('Masa bilgisi bulunamadı.');return;}final session=await _api.joinRoom(room);_resumeSession=session;await _openTable(session);});
  Future<void> _inviteFriend(String id) => _runBusy(() async {final room = _resumeSession?.roomId; if (room == null) { _flash('Önce bir masa oluştur veya masaya dön.'); return; } final out = await _api.inviteFriend(id, room); _flash(out['ok'] == true ? 'Masa daveti gönderildi.' : 'Davet gönderilemedi.');});

  Future<void> _socialSafety(String id, String action, {String name = 'Oyuncu'}) async {
    if (action == 'mute') { await _api.setMute(id, true); _flash('Oyuncu susturuldu.'); }
    if (action == 'block') { await _api.setBlock(id, true); _flash('Oyuncu engellendi.'); await _refreshAccountBits(); }
    if (action == 'unblock') { await _api.setBlock(id, false); _flash('Engel kaldırıldı.'); await _refreshAccountBits(); }
    if (action == 'dm') { _openDm({'id': id, 'name': name}); }
    if (action == 'report' && mounted) {
      // 20.11.24: kategori + kanıt açıklamalı şikâyet (şikâyet merkezine düşer).
      await showReportSheet(context, _api, targetId: id, targetName: name, roomId: _resumeSession?.roomId, source: 'profile');
    }
  }

  void _openDm(Map<String, dynamic> p) {
    final id = '${p['id'] ?? ''}';
    if (id.isEmpty) return;
    unawaited(Navigator.of(context)
        .push<void>(MaterialPageRoute(builder: (_) => DmThreadScreen(api: _api, otherId: id, otherName: '${p['name'] ?? 'Oyuncu'}', otherAvatar: p['avatar_url'] == null ? null : '${p['avatar_url']}')))
        .then((_) => unawaited(_refreshDmUnread())));
  }

  /// Aktif ceza varsa (ban, susturma, masa yasağı) oturumda bir kez gerekçe,
  /// bitiş ve itiraz yolu gösterilir. Kısıtlamayı sunucu uygular; bu yalnız bilgi.
  bool _restrictionShown = false;
  void _maybeShowRestriction() {
    final r = _map(_account['restriction']);
    if (r.isEmpty || _restrictionShown || !mounted) return;
    _restrictionShown = true;
    const labels = {'ban': 'Hesap banı', 'mute': 'Susturma', 'chat_lock': 'Sohbet yasağı', 'table_ban': 'Masa yasağı', 'gift_lock': 'Hediye yasağı', 'invite_lock': 'Davet yasağı'};
    String when(dynamic end) {
      final v = _integer(end);
      if (v <= 0) return 'kalıcı';
      final t = DateTime.fromMillisecondsSinceEpoch(v * 1000);
      String two(int x) => x.toString().padLeft(2, '0');
      return '${two(t.day)}.${two(t.month)} ${two(t.hour)}:${two(t.minute)}\'e kadar';
    }
    final rows = _list(r['sanctions']).map(_map).toList();
    unawaited(showDialog<void>(
      context: context,
      builder: (c) => OkxAlert(
        title: const Text('Hesabında kısıtlama var'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final x in rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text('• ${labels['${x['type']}'] ?? x['type']} (${when(x['ends_at'])})\n   Gerekçe: ${x['reason'] ?? '-'}', style: const TextStyle(fontSize: 13)),
            ),
          const SizedBox(height: 4),
          const Text('Haksız olduğunu düşünüyorsan itiraz edebilirsin; yetkililer inceler.', style: TextStyle(fontSize: 12, color: Colors.white60)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('TAMAM')),
          FilledButton.icon(
            onPressed: () {
              Navigator.pop(c);
              unawaited(showAppealSheet(context, _api));
            },
            icon: const Icon(Icons.gavel_rounded, size: 16),
            label: const Text('İTİRAZ ET'),
          ),
        ],
      ),
    ));
  }

  void _openDmInbox() {
    unawaited(Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => DmInboxScreen(api: _api))).then((_) => unawaited(_refreshDmUnread())));
  }

  int _dmUnread = 0;
  Future<void> _refreshDmUnread() async {
    final n = await dmUnreadCount(_api);
    if (mounted && n != _dmUnread) setState(() => _dmUnread = n);
  }


  Future<void> _redeemReferralDialog() async {
    final controller = TextEditingController();
    try {
      final code = await showDialog<String>(context: context, builder: (dialogContext) => OkxAlert(title: const Text('Davet kodu'), content: TextField(controller: controller, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: 'OKX...')), actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('VAZGEÇ')), FilledButton(onPressed: () => Navigator.pop(dialogContext, controller.text.trim()), child: const Text('KULLAN'))]));
      if (code == null || code.isEmpty) return;
      final out = await _api.redeemReferral(code);
      _flash(out['ok'] == true ? 'Davet ödülü +5.000 altın!' : 'Kod kullanılamadı: ${out['code']}');
      await _refreshAccountBits();
    } finally { controller.dispose(); }
  }

  Future<void> _showReferral() async {
    final code = '${_referral['code'] ?? '-'}';
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => OkxAlert(
        title: const Text('Davet Kodun'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Arkadaşın bu kodu kullandığında ikiniz de davet ödülü kazanırsınız.', style: TextStyle(fontSize: 10, color: Colors.white60)),
            const SizedBox(height: 12),
            SelectableText(code, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: OkeyXColors.gold)),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('KAPAT')),
          FilledButton(onPressed: () { Navigator.pop(dialogContext); unawaited(_redeemReferralDialog()); }, child: const Text('KOD GİR')),
        ],
      ),
    );
  }

  Future<void> _createClubDialog() async {
    final controller = TextEditingController();
    try {
      final name = await showDialog<String>(context: context, builder: (dialogContext) => OkxAlert(title: const Text('Kulüp Kur'), content: TextField(controller: controller, maxLength: 28, decoration: const InputDecoration(labelText: 'Kulüp adı')), actions: [TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('VAZGEÇ')), FilledButton(onPressed: () => Navigator.pop(dialogContext, controller.text.trim()), child: const Text('KUR'))]));
      if (name == null || name.length < 3) return;
      final out = await _api.createClub(name); _flash(out['ok'] == true ? 'Kulüp kuruldu.' : 'Kulüp kurulamadı: ${out['code']}'); await _refreshAccountBits();
    } finally { controller.dispose(); }
  }
  Future<void> _joinClub(String id) => _runBusy(() async {final out = await _api.joinClub(id); _flash(out['ok'] == true ? 'Kulübe katıldın.' : 'Katılamadın: ${out['code']}'); await _refreshAccountBits();});
  Future<void> _leaveClub() => _runBusy(() async {await _api.leaveClub(); await _refreshAccountBits();});

  Future<void> _closeClub() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => OkxAlert(
        backgroundColor: const Color(0xFF180F30),
        title: const Text('Kulübü kapat'),
        content: const Text('Kulüp herkes için kapanır, bütün üyeler çıkarılır ve bildirim alır. Bu geri alınamaz.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('VAZGEÇ')),
          FilledButton(style: FilledButton.styleFrom(backgroundColor: OkeyXColors.danger), onPressed: () => Navigator.pop(c, true), child: const Text('KAPAT')),
        ],
      ),
    );
    if (ok != true) return;
    await _runBusy(() async {
      final out = await _api.closeClub();
      if (out['ok'] != true && '${out['code']}' == 'club_owner_only') {
        await _api.leaveClub();
      }
      await _refreshAccountBits();
    });
  }

  final ValueNotifier<int> _notiTick = ValueNotifier<int>(0);

  /// Zildeki tek satırı yerelde günceller (null: siler) ve okunmamış sayacını yeniden hesaplar.
  void _setNotiLocal(String id, Map<String, dynamic>? Function(Map<String, dynamic> r)? change) {
    final rows = <Map<String, dynamic>>[];
    for (final r in _notificationRows) {
      if ('${r['id']}' != id) {
        rows.add(r);
        continue;
      }
      final next = change?.call(r);
      if (next != null) rows.add(next);
    }
    if (!mounted) return;
    setState(() => _notifications = {..._notifications, 'notifications': rows, 'unread': rows.where((r) => r['read'] != true).length});
  }

  Future<void> _showNotifications() async {
    await showNotificationsPanel(
      context,
      rows: () => _notificationRows,
      refresh: _notiTick,
      onMarkAllRead: () async {
        await _api.markNotificationsRead();
        await _refreshAccountBits();
        if (mounted) {
          setState(() => _notifications = {
                ..._notifications,
                'unread': 0,
                'notifications': _notificationRows.map((n) => {...n, 'read': true}).toList(),
              });
        }
        _notiTick.value++;
      },
      onOpen: (n) async {
        final id = '${n['id'] ?? ''}';
        _setNotiLocal(id, (r) => {...r, 'read': true});
        if (id.isNotEmpty) unawaited(_api.markNotificationRead(id).then((_) {}, onError: (_) {}));
        final data = _map(n['data']);
        final from = '${data['from_id'] ?? ''}';
        switch ('${n['kind']}') {
          case 'support':
            final t = '${data['ticket_id'] ?? ''}';
            if (t.isNotEmpty) {
              if (mounted) Navigator.of(context).pop();
              _openSupport(ticketId: t);
            }
          case 'friend' || 'friend_table' || 'gift_received' || 'social_transfer':
            if (from.isNotEmpty) _openProfile({'id': from, 'name': data['from_name']});
          default:
            break;
        }
        _notiTick.value++;
      },
      onDelete: (n) async {
        final id = '${n['id'] ?? ''}';
        if (id.isEmpty) return;
        _setNotiLocal(id, null);
        _notiTick.value++;
        try {
          await _api.deleteNotification(id);
        } catch (_) {}
      },
      onClearAll: () async {
        try {
          await _api.clearNotifications();
          final fresh = await _api.notifications();
          if (mounted) setState(() => _notifications = fresh);
        } catch (_) {
          if (mounted) setState(() => _notifications = {..._notifications, 'unread': 0, 'notifications': const []});
        }
        _notiTick.value++;
      },
      onAction: (n, action) async {
        final data = _map(n['data']);
        switch (action) {
          case 'join':
            final roomId = '${data['room_id'] ?? ''}';
            if (roomId.isEmpty) return;
            if (mounted) Navigator.of(context).pop();
            await _runBusy(() async {
              final session = await _api.joinRoom(roomId);
              _resumeSession = session;
              await _openTable(session);
            });
          case 'accept':
            await _acceptFriend('${data['from_id'] ?? ''}');
            _setNotiLocal('${n['id']}', (r) => {...r, 'read': true, 'data': {...data, 'settled': true}});
          case 'decline':
            await _declineFriend('${data['from_id'] ?? ''}');
            _setNotiLocal('${n['id']}', (r) => {...r, 'read': true, 'data': {...data, 'settled': true}});
          case 'ticket':
            if (mounted) Navigator.of(context).pop();
            _openSupport(ticketId: '${data['ticket_id'] ?? ''}');
        }
        _notiTick.value++;
      },
    );
  }

  void _openSupport({String ticketId = ''}) {
    unawaited(Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => SupportScreen(api: _api, openTicketId: ticketId.isEmpty ? null : ticketId))));
  }

  void _openChat({String channel = 'global'}) {
    final staff = _list(_map(_phase4Hub['staff'])['permissions']).map((e) => '$e').contains('chat.moderate');
    unawaited(Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => CommunityChatScreen(api: _api, initialChannel: channel, staff: staff))));
  }

  void _openOwnerCenter() {
    unawaited(Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => OwnerCenterScreen(api: _api))));
  }

  Widget _communityPanel() => _panel(
        child: Row(children: [
          const Icon(Icons.forum_rounded, color: OkeyXColors.gold, size: 20),
          const SizedBox(width: 8),
          const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('SOHBET VE DESTEK', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13)),
            Text('Herkesle sohbet et, sorun yaşarsan destek talebi aç.', style: TextStyle(fontSize: 10.5, color: OkeyXColors.muted)),
          ])),
          OkxButton.green(label: 'GLOBAL SOHBET', icon: Icons.public_rounded, height: 34, fontSize: 11, padding: const EdgeInsets.symmetric(horizontal: 12), onTap: _openChat),
          const SizedBox(width: 6),
          OkxButton.ghost(label: 'DESTEK', icon: Icons.support_agent_rounded, height: 34, fontSize: 11, padding: const EdgeInsets.symmetric(horizontal: 12), onTap: _openSupport),
        ]),
      );

  /// Canlı vitrin: yalnız şu an geçerli masalar ve hareketler.
  void _openLive() {
    unawaited(Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => LiveScreen(
        api: _api,
        onJoin: (roomId) async {
          Navigator.of(context).pop();
          await _runBusy(() async {
            final session = await _api.joinRoom(roomId);
            _resumeSession = session;
            await _openTable(session);
          });
        },
        onWatch: _watchRoom,
        onEvents: () {
          Navigator.of(context).pop();
          setState(() => _selected = 2);
        },
      ),
    )));
  }

  Future<void> _runBusy(Future<void> Function() task) async {
    if (_busy) return;
    _busy = true;
    var paintedBusy = false;
    final showBusy = Future<void>.delayed(const Duration(milliseconds: 140), () {
      if (!mounted || !_busy) return;
      paintedBusy = true;
      setState(() {});
    });
    try {
      await task();
    } catch (error) {
      _flash(_friendly(error));
    } finally {
      _busy = false;
      if (paintedBusy && mounted) setState(() {});
      unawaited(showBusy);
    }
  }

  void _flash(String text) {
    if (!mounted) return;
    setState(() => _message = text);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _openSettings() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SettingsScreen(
          onDeleteGameData: () async { await _api.deleteGameAccount(); },
          onNotificationPrefs: (prefs) async {
            await _api.setNotificationPrefs(prefs);
            _account = {..._account, 'notification_prefs': {..._map(_account['notification_prefs']), ...prefs}};
          },
          notificationPrefs: _map(_account['notification_prefs']),
          onSupportTicket: (topic, message, orderId) => _api.supportTicket(topic: topic, message: message, orderId: orderId),
          profile: _profile,
          preferences: _preferences,
          repository: widget.repository,
          auth: widget.auth,
          remoteConfig: widget.remoteConfig,
          publicId: '${_account['public_id'] ?? ''}',
          level: _level,
          xp: _xp,
          levelXpStart: _integer(_account['level_xp_start'], fallback: 0),
          nextLevelXp: _integer(_account['next_level_xp'], fallback: 0),
          gamesPlayed: _integer(_stats['games'], fallback: _profile.gamesPlayed),
          wins: _integer(_stats['wins'], fallback: _profile.wins),
          eliteLevel: _integer(_map(_phase4Hub['vip'])['level']),
          eliteTier: '${_map(_phase4Hub['vip'])['tier'] ?? ''}',
          league101: '${_map(_map(_account['mode_leagues'])['okey101'])['tier'] ?? 'Bronz'}',
          leagueDuz: '${_map(_map(_account['mode_leagues'])['duz'])['tier'] ?? 'Bronz'}',
          onProfileChanged: (profile) {
            setState(() => _profile = profile);
            _api.dispose();
            _api = LobbyApiClient(_profile);
            unawaited(_loadHub(first: true));
            widget.onBundleChanged(PlayerBundle(_profile, _preferences));
          },
          onPreferencesChanged: (preferences) {
            setState(() => _preferences = preferences);
            unawaited(_applyAudio());
            widget.onBundleChanged(PlayerBundle(_profile, _preferences));
          },
        ),
      ),
    );
  }

  Widget _avatar(double size) => Container(
        width: size,
        height: size,
        clipBehavior: Clip.antiAlias,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: _seedColor(_profile.avatarSeed), shape: BoxShape.circle, border: Border.all(color: const Color(0x88F4C542))),
        child: _profile.avatarUrl == null ? Text(_profile.displayName.isEmpty ? 'O' : _profile.displayName[0].toUpperCase(), style: const TextStyle(fontWeight: FontWeight.w900)) : Image.network(_profile.avatarUrl!, fit: BoxFit.cover, errorBuilder: (_, __, ___) => Text(_profile.displayName[0].toUpperCase())),
      );

  Widget _currencyChip(IconData icon, String value, Color color, bool compact) => Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: () => setState(() => _selected = 6),
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: EdgeInsets.symmetric(horizontal: compact ? 7 : 10, vertical: 7),
            decoration: BoxDecoration(
              color: color.withValues(alpha: .055),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: color.withValues(alpha: .20)),
            ),
            child: Row(children: [
              Icon(icon, size: 15, color: color),
              const SizedBox(width: 4),
              Text(value, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 10)),
              const SizedBox(width: 3),
              Icon(Icons.add_circle_outline_rounded, size: 11, color: color.withValues(alpha: .75)),
            ]),
          ),
        ),
      );

  Widget _miniPill(String text, Color color) => Container(padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6), decoration: BoxDecoration(color: color.withValues(alpha: .08), borderRadius: BorderRadius.circular(12), border: Border.all(color: Colors.white12)), child: Text(text, style: TextStyle(fontSize: 10.5, color: color, fontWeight: FontWeight.w900)));

  String _compactNumber(int value) => okxShort(value);

  Color _seedColor(String? seed) => switch (seed) {
        'gold' => const Color(0xFF9C7108),
        'violet' => const Color(0xFF4F9D78),
        'coral' => const Color(0xFFAD514E),
        'blue' => const Color(0xFF275E9C),
        'mint' => const Color(0xFF178265),
        _ => const Color(0xFF3B6D55),
      };

  String _friendly(Object error) {
    final raw = '$error'.replaceFirst('LobbyApiException: ', '');
    const messages = {
      'room_password_required': 'Masa şifresi yanlış.',
      'room_not_found': 'Masa artık mevcut değil. Lobiden başka bir masa seçebilirsin.',
      'already_claimed': 'Bu ödülü bugün zaten aldın. Yarın tekrar gel!',
      'insufficient_coins': 'Bu işlem için yeterli altının yok.',
      'account_banned': 'Hesabın yönetim tarafından askıya alındı.',
      'invite_locked': 'Davet gönderme yetkin yönetim tarafından kapatıldı.',
      'gift_locked': 'Hediye gönderme yetkin yönetim tarafından kapatıldı.',
      'daily_wheel_limit': 'Bugünkü çark hakkını kullandın.',
      'daily_chest_limit': 'Bugünkü sandık hakkını kullandın.',
      'no_chest_key': 'Sandığı açmak için anahtarın yok.',
      'club_full': 'Kulüp dolu.',
      'club_name_taken': 'Bu kulüp adı alınmış.',
      'club_name_too_short': 'Kulüp adı çok kısa.',
      'account_session_replaced': 'Hesabın başka bir cihazda açıldı. Bu cihazdaki oturum kapatıldı.',
      'transfer_minimum': 'Transfer tutarı minimumun altında.',
      'cannot_transfer_self': 'Kendine altın gönderemezsin.',
      'achievement_locked': 'Bu başarım henüz açılmadı.',
      'not_complete': 'Görev henüz tamamlanmadı.',
      'room_full': 'Masa dolu.',
      'kicked_recently': 'Bu masadan çıkarıldın; 15 dakika boyunca tekrar giremezsin.',
      'blocked_player_at_table': 'Bu masaya katılamazsın.',
      'same_device_at_table': 'Aynı cihazdaki iki hesap aynı masada oynayamaz.',
      'chips_locked_in_match': 'Maç sürerken masa ücreti kadar altının kilitli; maç bitince açılır.',
      'gifts_off': 'Bu oyuncu hediye almıyor.',
      'gift_too_fast': 'Biraz yavaş: aynı kişiye art arda hediye atılamaz.',
      'room_already_started': 'Bu masa başlamış.',
      'not_enough_chips': 'Bu masa için yeterli altının yok.',
      'insufficient_balance': 'Bu masa için bakiyen yetersiz.',
      'account_link_required': 'Sosyal oturum doğrulanamadı. Girişi yenileyip tekrar dene.',
      'invalid_account_token': 'Oturum yenilenmeli.',
      'supabase_session_missing': 'Giriş oturumu bulunamadı.',
      'authentication_required': 'Arkadaşlık için oturumunu yenileyip tekrar dene.',
      'network_error': 'Bağlantı kurulamadı. İnternetini kontrol edip tekrar dene.',
      'timeout': 'Sunucu yanıtı gecikti. Birkaç saniye sonra tekrar dene.',
      'social_service_unavailable':'Arkadaş servisine ulaşılamadı. Bağlantıyı yenileyip tekrar dene.',
      'user_not_found':'Oyuncu bulunamadı.',
      'cannot_friend_self':'Kendini arkadaş olarak ekleyemezsin.',
      'already_friends':'Bu oyuncu zaten arkadaşın.',
      'already_pending':'Arkadaşlık isteğin zaten bekliyor.',
      'request_not_found':'Bekleyen arkadaşlık isteği bulunamadı.',
      'relationship_blocked':'Bu oyuncuyla sosyal etkileşim engellenmiş.',
    };
    final key = raw.split(':').first;
    final lower = key.toLowerCase();
    if (lower.contains('supabase_session_missing') || key.contains('authentication_required')) return 'Oturum doğrulanamadı. Lütfen tekrar giriş yap.';
    if (lower.contains('auth_not_configured') || lower.contains('supabase_not_configured')) return 'Test sunucusunun Supabase bağlantısı eksik.';
    if (lower.contains('socketexception') || lower.contains('connection refused') || lower.contains('connection_refused')) return 'Oyun sunucusuna ulaşılamadı. USB/backend bağlantısını kontrol et.';
    if (lower.contains('timeoutexception') || lower.contains('timeout')) return 'Oyun sunucusu hazırlanıyor. Birkaç saniye sonra tekrar dene.';
    final shortKey = key.length > 32 ? key.substring(0, 32) : key;
    return messages[key] ?? 'İşlem şu an tamamlanamadı. Lütfen tekrar dene. (kod: $shortKey)';
  }

  static int _integer(dynamic value, {int fallback = 0}) => value is num ? value.toInt() : int.tryParse('$value') ?? fallback;
  static Map<String, dynamic> _map(dynamic value) => value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};
  static List<dynamic> _list(dynamic value) => value is List ? value : const [];
  static String _format(int value) => okxShort(value);
}


class _SpinRewardIcon extends StatefulWidget {
  const _SpinRewardIcon();

  @override
  State<_SpinRewardIcon> createState() => _SpinRewardIconState();
}

class _CooldownPill extends StatelessWidget {
  final String label;
  final IconData icon;
  const _CooldownPill({required this.label, required this.icon});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
    decoration: BoxDecoration(color: Colors.white.withValues(alpha: .06), borderRadius: BorderRadius.circular(12), border: Border.all(color: Colors.white12)),
    child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(icon, size: 13, color: Colors.white54), const SizedBox(width: 4), Text(label, style: const TextStyle(fontSize: 10.0, color: Colors.white54, fontWeight: FontWeight.w900))]),
  );
}

class _SpinRewardIconState extends State<_SpinRewardIcon> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 420))..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(child: _paintIsolated(context));

  // Sürekli oynayan animasyon kendi katmanında çizilir: her karede
  // bütün ekran değil yalnız bu parça boyanır (kasma/geç dokunma).
  Widget _paintIsolated(BuildContext context) => RotationTransition(
        turns: _controller,
        child: const Icon(Icons.casino_rounded, size: 58, color: OkeyXColors.gold),
      );
}


class _HubGameArtPainter extends CustomPainter {
  final String title;
  final bool featured;
  const _HubGameArtPainter(this.title, {this.featured = false});

  @override
  void paint(Canvas canvas, Size size) {
    final soft = Paint()..color = const Color(0x18FFFFFF);
    final glow = Paint()..color = const Color(0x20FFCA61);
    final mint = Paint()..color = const Color(0x242AE2B9);
    final line = Paint()
      ..color = const Color(0x28FFFFFF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;

    // Atmospheric arcs keep the cards lively without adding expensive blur
    // filters or continuous animation to the lobby frame.
    canvas.drawCircle(Offset(size.width * .82, size.height * .18), size.shortestSide * .30, mint);
    canvas.drawCircle(Offset(size.width * .68, size.height * .82), size.shortestSide * .22, glow);

    if (title.contains('101')) {
      final table = Rect.fromCenter(
        center: Offset(size.width * .70, size.height * .47),
        width: size.width * (featured ? .42 : .44),
        height: size.height * (featured ? .34 : .40),
      );
      canvas.drawOval(table, Paint()..color = const Color(0x4A1D1339));
      canvas.drawOval(table.deflate(2), line);
      final tileW = featured ? 18.0 : 12.0;
      final tileH = featured ? 25.0 : 17.0;
      for (var i = 0; i < 4; i++) {
        final x = size.width * .57 + i * (tileW + 3);
        final y = size.height * .35 + (i.isOdd ? 4 : 0);
        final r = RRect.fromRectAndRadius(Rect.fromLTWH(x, y, tileW, tileH), const Radius.circular(3));
        canvas.drawRRect(r, Paint()..color = const Color(0xDFF4E9CE));
        canvas.drawCircle(Offset(x + tileW / 2, y + tileH * .34), featured ? 2.5 : 1.8, Paint()..color = i == 3 ? const Color(0xFFD34F42) : const Color(0xFF574B78));
      }
      if (title.contains('TURBO')) {
        final bolt = Path()
          ..moveTo(size.width * .82, size.height * .19)
          ..lineTo(size.width * .73, size.height * .50)
          ..lineTo(size.width * .80, size.height * .48)
          ..lineTo(size.width * .72, size.height * .78)
          ..lineTo(size.width * .91, size.height * .39)
          ..lineTo(size.width * .82, size.height * .41)
          ..close();
        canvas.drawPath(bolt, Paint()..color = const Color(0xBFFFF06B));
      }
      return;
    }

    if (title.contains('GOLD') || title.contains('REELS')) {
      final cabinet = RRect.fromRectAndRadius(
        Rect.fromLTWH(size.width * .51, size.height * .22, size.width * .42, size.height * .52),
        const Radius.circular(10),
      );
      canvas.drawRRect(cabinet, Paint()..color = const Color(0x5A0E091C));
      canvas.drawRRect(cabinet, line);
      for (var i = 0; i < 3; i++) {
        final rr = RRect.fromRectAndRadius(
          Rect.fromLTWH(size.width * (.55 + .115 * i), size.height * .31, size.width * .095, size.height * .26),
          const Radius.circular(5),
        );
        canvas.drawRRect(rr, Paint()..color = const Color(0xDCF7E6C5));
        final c = Offset(rr.center.dx, rr.center.dy);
        canvas.drawCircle(c, size.shortestSide * .035, Paint()..color = i == 1 ? const Color(0xFFD23F37) : const Color(0xFFE6A62D));
      }
      canvas.drawCircle(Offset(size.width * .79, size.height * .67), size.shortestSide * .055, Paint()..color = const Color(0xDFFFBD3E));
      return;
    }

    if (title.contains('HİPODROM')) {
      final track = Rect.fromLTWH(size.width * .47, size.height * .23, size.width * .48, size.height * .55);
      canvas.drawArc(track, .15, 5.7, false, Paint()..color = const Color(0x48C78A54)..style = PaintingStyle.stroke..strokeWidth = featured ? 9 : 6);
      for (var i = 0; i < 3; i++) {
        final y = size.height * (.38 + i * .11);
        canvas.drawLine(Offset(size.width * .57, y), Offset(size.width * (.78 + i * .035), y), Paint()..color = const Color(0x9AF4E0BA)..strokeWidth = featured ? 3.5 : 2.4..strokeCap = StrokeCap.round);
        canvas.drawCircle(Offset(size.width * (.80 + i * .035), y), featured ? 5 : 3.7, Paint()..color = i == 0 ? const Color(0xFFFFC64A) : const Color(0xFF79E0C2));
      }
      return;
    }

    if (title.contains('MASA')) {
      final cx = size.width * .73;
      final cy = size.height * .47;
      canvas.drawCircle(Offset(cx, cy), size.shortestSide * .14, Paint()..color = const Color(0x4208A786));
      canvas.drawCircle(Offset(cx, cy), size.shortestSide * .14, line);
      for (final d in const [Offset(0, -1), Offset(1, 0), Offset(0, 1), Offset(-1, 0)]) {
        canvas.drawCircle(Offset(cx + d.dx * size.shortestSide * .20, cy + d.dy * size.shortestSide * .20), featured ? 6 : 4.5, soft);
      }
      canvas.drawLine(Offset(cx - 8, cy), Offset(cx + 8, cy), Paint()..color = const Color(0xCCFFE1A1)..strokeWidth = 2.4..strokeCap = StrokeCap.round);
      canvas.drawLine(Offset(cx, cy - 8), Offset(cx, cy + 8), Paint()..color = const Color(0xCCFFE1A1)..strokeWidth = 2.4..strokeCap = StrokeCap.round);
    }
  }

  @override
  bool shouldRepaint(covariant _HubGameArtPainter oldDelegate) => oldDelegate.title != title || oldDelegate.featured != featured;
}

class _LobbyGlow extends StatelessWidget {
  final double size;
  final Color color;

  const _LobbyGlow({required this.size, required this.color});

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              colors: [color, color.withValues(alpha: 0)],
            ),
          ),
        ),
      );
}

class _LobbyTileFace extends StatelessWidget {
  final String text;
  final Color color;
  const _LobbyTileFace(this.text, this.color);
  @override
  Widget build(BuildContext context) => Transform.rotate(
        angle: -.045,
        child: Container(
          width: 34,
          height: 46,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: const Color(0xFFF7F0DF),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: const Color(0xFFA6CCB5)),
            boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 6, offset: Offset(0, 4))],
          ),
          child: Text(text, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: color)),
        ),
      );
}


class _RoomCreatePreviewPainter extends CustomPainter {
  final bool turbo;
  final bool paired;
  const _RoomCreatePreviewPainter({required this.turbo, required this.paired});

  @override
  void paint(Canvas canvas, Size size) {
    final table = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(size.width * .5, size.height * .55), width: size.width * .66, height: size.height * .48),
      Radius.circular(size.height * .18),
    );
    final accent = turbo ? OkeyXColors.gold : OkeyXColors.mint;
    canvas.drawRRect(table, Paint()..color = const Color(0x8A2B1C56));
    canvas.drawRRect(table, Paint()..style = PaintingStyle.stroke..strokeWidth = 4..color = accent.withValues(alpha: .58));
    final glow = Paint()..shader = RadialGradient(colors: [accent.withValues(alpha: .16), Colors.transparent]).createShader(Rect.fromCircle(center: table.center, radius: size.width * .36));
    canvas.drawCircle(table.center, size.width * .36, glow);
    final seats = <Offset>[
      Offset(table.center.dx, table.top - 5),
      Offset(table.right + 2, table.center.dy),
      Offset(table.center.dx, table.bottom + 5),
      Offset(table.left - 2, table.center.dy),
    ];
    for (var i = 0; i < seats.length; i++) {
      final teamColor = paired && i.isOdd ? OkeyXColors.cyan : accent;
      canvas.drawCircle(seats[i], 10, Paint()..color = teamColor.withValues(alpha: .18));
      canvas.drawCircle(seats[i], 10, Paint()..style = PaintingStyle.stroke..strokeWidth = 1.4..color = teamColor.withValues(alpha: .55));
      canvas.drawCircle(seats[i], 3.2, Paint()..color = teamColor);
    }
    if (turbo) {
      final star = Path();
      for (var i = 0; i < 10; i++) {
        final a = -math.pi / 2 + i * math.pi / 5;
        final r = i.isEven ? 9.0 : 4.0;
        final p = Offset(table.center.dx + math.cos(a) * r, table.center.dy + math.sin(a) * r);
        if (i == 0) star.moveTo(p.dx, p.dy); else star.lineTo(p.dx, p.dy);
      }
      star.close();
      canvas.drawPath(star, Paint()..color = OkeyXColors.gold);
    }
  }

  @override
  bool shouldRepaint(covariant _RoomCreatePreviewPainter oldDelegate) => oldDelegate.turbo != turbo || oldDelegate.paired != paired;
}


class _LobbyShortcutEntry {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;

  const _LobbyShortcutEntry(this.icon, this.label, this.onTap, {this.active = false});
}


/// Üstten düşen "masaya davet" kartı: 60 sn süre çubuğu, KATIL / REDDET.
class _InviteToast extends StatefulWidget {
  final String title;
  final String label;
  final IconData icon;
  final String? acceptLabel;
  final String declineLabel;
  final int seconds;
  final VoidCallback onJoin;
  final VoidCallback onDecline;
  final VoidCallback onTimeout;
  const _InviteToast({required this.title, required this.onJoin, required this.onDecline, required this.onTimeout, this.label = 'MASA DAVETİ', this.icon = Icons.mail_rounded, this.acceptLabel = 'KATIL', this.declineLabel = 'REDDET', this.seconds = 60});

  @override
  State<_InviteToast> createState() => _InviteToastState();
}

class _InviteToastState extends State<_InviteToast> with TickerProviderStateMixin {
  late final AnimationController _life = AnimationController(vsync: this, duration: Duration(seconds: widget.seconds))..forward();
  late final AnimationController _drop = AnimationController(vsync: this, duration: const Duration(milliseconds: 420))..forward();

  @override
  void initState() {
    super.initState();
    _life.addStatusListener((s) {
      if (s == AnimationStatus.completed) widget.onTimeout();
    });
  }

  @override
  void dispose() {
    _life.dispose();
    _drop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final drop = CurvedAnimation(parent: _drop, curve: Curves.easeOutBack);
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: SafeArea(
        child: Center(
          child: AnimatedBuilder(
            animation: drop,
            builder: (context, child) => Transform.translate(offset: Offset(0, -90 * (1 - drop.value)), child: Opacity(opacity: drop.value.clamp(0, 1), child: child)),
            child: Material(
              color: Colors.transparent,
              child: Container(
                width: 520,
                margin: const EdgeInsets.only(top: 8),
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 14),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xF81A1133), Color(0xF8100B1F)]),
                  border: Border.all(color: const Color(0xA6FFD278), width: 1.5),
                  boxShadow: const [BoxShadow(color: Color(0xB3000000), blurRadius: 40, offset: Offset(0, 18))],
                ),
                child: Stack(clipBehavior: Clip.none, children: [
                  Row(children: [
                    OkxAvatar(name: 'D', size: 44, child: Icon(widget.icon, color: OkeyXColors.cream)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                        Text(widget.label, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: 1.4, color: OkeyXColors.gold)),
                        const SizedBox(height: 3),
                        Text(widget.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: OkeyXColors.cream)),
                      ]),
                    ),
                    const SizedBox(width: 8),
                    OkxButton.ghost(label: widget.declineLabel, height: 36, fontSize: 11, padding: const EdgeInsets.symmetric(horizontal: 12), onTap: widget.onDecline),
                    if (widget.acceptLabel != null) ...[
                      const SizedBox(width: 8),
                      OkxButton.green(label: widget.acceptLabel!, height: 40, fontSize: 13, padding: const EdgeInsets.symmetric(horizontal: 18), onTap: widget.onJoin),
                    ],
                  ]),
                  Positioned(
                    left: 2,
                    right: 2,
                    bottom: -9,
                    child: AnimatedBuilder(
                      animation: _life,
                      builder: (context, _) => ClipRRect(
                        borderRadius: BorderRadius.circular(3),
                        child: LinearProgressIndicator(minHeight: 3, value: 1 - _life.value, backgroundColor: const Color(0x1FFFFFFF), color: const Color(0xFFFFD56B)),
                      ),
                    ),
                  ),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}


class _RaysPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2;
    for (var i = 0; i < 16; i++) {
      final a0 = i * math.pi * 2 / 16;
      final path = Path()
        ..moveTo(c.dx, c.dy)
        ..lineTo(c.dx + r * math.cos(a0), c.dy + r * math.sin(a0))
        ..lineTo(c.dx + r * math.cos(a0 + .16), c.dy + r * math.sin(a0 + .16))
        ..close();
      canvas.drawPath(path, Paint()..shader = RadialGradient(colors: [i.isEven ? const Color(0x88FFD54A) : const Color(0x66FF7AC6), const Color(0x00000000)]).createShader(Rect.fromCircle(center: c, radius: r)));
    }
  }

  @override
  bool shouldRepaint(covariant _RaysPainter oldDelegate) => false;
}


/// Kartın üstünden belirli aralıklarla geçen ince ışık parıltısı.
class _ShineSweep extends StatefulWidget {
  const _ShineSweep();
  @override
  State<_ShineSweep> createState() => _ShineSweepState();
}

class _ShineSweepState extends State<_ShineSweep> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 4200))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Telefonda "animasyonları kaldır" açıksa süs animasyonlarını durdur.
    if (MediaQuery.of(context).disableAnimations) {
      _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat(reverse: _c.duration!.inMilliseconds == 2600);
    }
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(child: _paintIsolated(context));

  // Sürekli oynayan animasyon kendi katmanında çizilir: her karede
  // bütün ekran değil yalnız bu parça boyanır (kasma/geç dokunma).
  Widget _paintIsolated(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final t = (_c.value * 1.6 - .3);
          return DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment(-1 + t * 2.4, -1),
                end: Alignment(-.6 + t * 2.4, 1),
                colors: [Colors.white.withValues(alpha: 0), Colors.white.withValues(alpha: .16), Colors.white.withValues(alpha: 0)],
                stops: const [0, .5, 1],
              ),
            ),
          );
        },
      );
}

/// Ana sayfadaki Eğlence Köyü kısayolu: küçük animasyonlu kedi + sallanan ekin,
/// hazır ödül varsa kırmızı rozet. Kenarında ışık dolaşan yeşil çerçeve.
class _FunVillageShortcut extends StatelessWidget {
  const _FunVillageShortcut({required this.compact, required this.badge, required this.busy, required this.onTap});
  final bool compact;
  final int badge;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: busy ? null : onTap,
        child: AnimatedFrame(
          radius: 18,
          width: 1.8,
          colors: const [Color(0xFFB9F5C9), Color(0xFF4FC27A), Color(0xFF321A75)],
          pulse: badge > 0,
          background: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF2A1B52), Color(0xFF170F2E)]),
          padding: EdgeInsets.symmetric(horizontal: compact ? 10 : 14, vertical: compact ? 8 : 10),
          child: Row(children: [
            SizedBox(width: compact ? 42 : 50, height: compact ? 42 : 50, child: const _MiniVillageArt()),
            SizedBox(width: compact ? 8 : 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                Row(children: [
                  Flexible(child: Text('Eğlence Köyü', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: compact ? 13 : 14, fontWeight: FontWeight.w800, color: OkeyXColors.cream))),
                  if (badge > 0) ...[
                    const SizedBox(width: 5),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                      decoration: BoxDecoration(color: OkeyXColors.danger, borderRadius: BorderRadius.circular(99)),
                      child: Text('$badge', style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, color: Colors.white)),
                    ),
                  ],
                ]),
                const SizedBox(height: 2),
                Text(badge > 0 ? 'Toplanacak ödül var!' : 'Kedi • köpek • çiftlik', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: compact ? 10 : 11, fontWeight: FontWeight.w600, color: badge > 0 ? const Color(0xFF9BF0B5) : OkeyXColors.muted)),
              ]),
            ),
          ]),
        ),
      );
}

class _MiniVillageArt extends StatefulWidget {
  const _MiniVillageArt();
  @override
  State<_MiniVillageArt> createState() => _MiniVillageArtState();
}

class _MiniVillageArtState extends State<_MiniVillageArt> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 3))..repeat();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  // Gerçek köy görselleri: çiftlik sahnesi üstünde zıplayan kedi.
  Widget build(BuildContext context) => RepaintBoundary(
        child: LayoutBuilder(builder: (context, c) {
          final s = c.maxHeight;
          return Stack(clipBehavior: Clip.none, children: [
            Positioned.fill(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(s * .24),
                child: Image.asset('assets/fun/farm_scene.webp', fit: BoxFit.cover, alignment: const Alignment(-.2, 0), cacheWidth: 220),
              ),
            ),
            AnimatedBuilder(
              animation: _c,
              builder: (context, child) {
                final k = math.sin(_c.value * math.pi * 2).abs();
                return Positioned(left: s * .08, right: s * .08, bottom: -s * .06 + s * .1 * k, child: child!);
              },
              child: Image.asset('assets/fun/cat_happy.webp', height: s * .82, cacheHeight: 180),
            ),
          ]);
        }),
      );
}
