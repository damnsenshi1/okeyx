import 'dart:async';
import 'dart:math' as math;

import 'package:url_launcher/url_launcher.dart';
import 'package:flutter/material.dart';
import '../phase4/vip_lounge.dart' show vipTierNames, vipTierIndex;
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/player_name_text.dart';
import '../../core/app_theme.dart';
import '../../core/permissions_gate.dart';
import '../../core/config.dart';
import '../../core/play_games.dart';
import '../lobby/lobby_api.dart';
import '../../core/app_updater.dart';
import '../../core/game_audio.dart';
import '../../core/live_features.dart';
import '../../core/remote_config.dart';
import '../../widgets/night_ui.dart';
import '../../widgets/okx_kit.dart';
import '../../widgets/okx_ds.dart';
import '../../widgets/tile_widget.dart';
import '../auth/auth_service.dart';
import '../auth/avatar_service.dart';
import '../auth/profile_repository.dart';
import '../../design/okx_system_screen.dart';

class SettingsScreen extends StatefulWidget {
  final PlayerProfile profile;
  final UserPreferences preferences;
  final ProfileRepository repository;
  final AuthService auth;
  final MobileRemoteConfig remoteConfig;
  final String? publicId;
  final ValueChanged<PlayerProfile> onProfileChanged;
  final Future<void> Function()? onDeleteGameData;
  final Future<void> Function(Map<String, bool> prefs)? onNotificationPrefs;
  /// Sunucudaki kayıtlı bildirim tercihleri: ayarlar her açılışta gerçek durumu göstersin.
  final Map<String, dynamic> notificationPrefs;
  final Future<Map<String, dynamic>> Function(String topic, String message, String orderId)? onSupportTicket;
  final ValueChanged<UserPreferences> onPreferencesChanged;
  // Sunucu hesabındaki gerçek ilerleme (verilmezse yerel profil kullanılır).
  final int? level;
  final int? xp;
  final int? levelXpStart;
  final int? nextLevelXp;
  final int? gamesPlayed;
  final int? wins;
  // Profilde ayrı gösterilir: VIP ve iki ayrı lig.
  final int vipLevel;
  final String league101;
  final String leagueDuz;

  /// Adı sunucuda sorar / alır. Verilmezse yalnız profil kaydedilir (testler).
  final Future<Map<String, dynamic>> Function(String name)? onCheckName;
  final Future<Map<String, dynamic>> Function(String name)? onClaimName;

  const SettingsScreen({
    this.onCheckName,
    this.onClaimName,
    this.vipLevel = 0,
    this.league101 = 'Bronz',
    this.leagueDuz = 'Bronz',
    this.level,
    this.xp,
    this.levelXpStart,
    this.nextLevelXp,
    this.gamesPlayed,
    this.wins,
    super.key,
    this.onDeleteGameData,
    this.onNotificationPrefs,
    this.notificationPrefs = const {},
    this.onSupportTicket,
    required this.profile,
    required this.preferences,
    required this.repository,
    required this.auth,
    required this.remoteConfig,
    this.publicId,
    required this.onProfileChanged,
    required this.onPreferencesChanged,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late PlayerProfile _profile = widget.profile;
  late UserPreferences _preferences = widget.preferences;
  late final TextEditingController _nameController;
  late String _selectedSeed;
  int _section = 0;
  bool _busy = false;
  Timer? _nameTimer;
  String _nameNote = '';
  bool _nameOk = false;
  List<String> _nameIdeas = const [];
  OkeyXLiveFeatures _liveFeatures = const OkeyXLiveFeatures();
  final ScrollController _sectionScrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: _profile.displayName);
    _selectedSeed = _profile.avatarSeed ?? 'teal';
    widget.notificationPrefs.forEach((k, v) {
      if (v is bool) _pushPref[k] = v;
    });
    unawaited(_loadLiveFeatures());
    unawaited(_loadPlayGames());
  }

  @override
  void dispose() {
    _nameTimer?.cancel();
    _nameController.dispose();
    _sectionScrollController.dispose();
    super.dispose();
  }

  void _nameTyped(String raw) {
    _nameTimer?.cancel();
    final name = raw.trim();
    if (_nameNote.isNotEmpty || _nameIdeas.isNotEmpty) setState(() { _nameNote = ''; _nameIdeas = const []; });
    if (widget.onCheckName == null || name.length < 2 || name == _profile.displayName) return;
    _nameTimer = Timer(const Duration(milliseconds: 600), () async {
      final reply = await widget.onCheckName!(name);
      if (!mounted || _nameController.text.trim() != name || reply['ok'] == null) return;
      _showNameReply(reply);
    });
  }

  void _showNameReply(Map<String, dynamic> reply) => setState(() {
        _nameOk = reply['ok'] == true;
        _nameNote = _nameOk ? 'Bu ad boşta.' : playerNameProblem('${reply['code']}');
        _nameIdeas = _nameOk ? const [] : playerNameSuggestions(reply);
      });

  Future<void> _loadLiveFeatures() async { final f=await LiveFeatureService().load(); if(mounted)setState(()=>_liveFeatures=f); }

  Future<void> _pickAvatar() async {
    if (_busy) return;
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
          child: OkxLeather(
            stitch: true,
            radius: 22,
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Row(children: [
                Icon(Icons.account_circle_rounded, color: OkeyXColors.gold),
                SizedBox(width: 9),
                OkxTitle('Profil fotoğrafı', size: 18),
              ]),
              const SizedBox(height: 4),
              const Text('JPEG, PNG veya WEBP seç; ardından kare kırpma ekranı açılır.', style: TextStyle(fontSize: 12, color: OkeyXColors.muted, fontWeight: FontWeight.w600)),
              const SizedBox(height: 14),
              Row(children: [
                Expanded(child: OkxButton(label: 'GALERİ', icon: Icons.photo_library_rounded, expand: true, onTap: () => Navigator.pop(sheetContext, ImageSource.gallery))),
                const SizedBox(width: 10),
                Expanded(child: OkxButton.ghost(label: 'KAMERA', icon: Icons.photo_camera_rounded, expand: true, onTap: () => Navigator.pop(sheetContext, ImageSource.camera))),
              ]),
            ]),
          ),
        ),
      ),
    );
    if (source == null || !mounted) return;
    setState(() => _busy = true);
    final old = _profile.avatarUrl;
    try {
      final url = await AvatarService(Supabase.instance.client).pickAndUpload(source: source);
      if (url == null) return;
      final updated = await widget.repository.updateProfile(displayName: _profile.displayName, avatarUrl: url, avatarSeed: _selectedSeed);
      if (old != null && old != url) unawaited(AvatarService(Supabase.instance.client).deleteOwned(old));
      if (!mounted) return;
      setState(() => _profile = updated.copyWith(vipLevel: _profile.vipLevel));
      widget.onProfileChanged(_profile);
      _snack('Profil fotoğrafın uygulandı.');
    } catch (e) {
      final t = '$e';
      _snack(
        t.contains('too_large')
            ? 'Fotoğraf en fazla 3 MB olabilir.'
            : t.contains('auth_session_missing')
                ? 'Profil fotoğrafı için Google ile giriş yapmalısın (misafir hesapta yüklenemez).'
                : 'Fotoğraf yüklenemedi: ${t.length > 90 ? t.substring(0, 90) : t}',
        error: true,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
  Future<void> _removeAvatar() async {if(_busy||_profile.avatarUrl==null)return;setState(()=>_busy=true);final old=_profile.avatarUrl;try{final u=await widget.repository.updateProfile(displayName:_profile.displayName,avatarUrl:null,avatarSeed:_selectedSeed);await AvatarService(Supabase.instance.client).deleteOwned(old);if(!mounted)return;setState(()=>_profile=u.copyWith(clearAvatar:true,vipLevel:_profile.vipLevel));widget.onProfileChanged(_profile);_snack('Profil fotoğrafın kaldırıldı.');}catch(_){_snack('Fotoğraf kaldırılamadı.',error:true);}finally{if(mounted)setState(()=>_busy=false);}}
  Future<void> _applyAudio(UserPreferences v) async {
    await GameAudio.setVolumes(
      music: v.musicVolume,
      radio: v.radioVolume,
      ambience: v.ambienceVolume,
      sfx: v.sfxVolume,
    );
    if (v.radioEnabled && _liveFeatures.radioEnabled) {
      final st = _liveFeatures.station(v.radioStation);
      try {
        await GameAudio.startRadio(source: st.source, remote: st.remote);
      } catch (_) {
        await GameAudio.startLobby(enabled: v.musicEnabled);
      }
    } else {
      await GameAudio.stopRadio();
      if (v.musicEnabled) {
        await GameAudio.startLobby();
      } else {
        await GameAudio.stopLobby();
      }
    }
  }

  Future<void> _saveProfile(String name, String seed) async {
    _nameTimer?.cancel();
    setState(() => _busy = true);
    try {
      if (widget.onClaimName != null && name != _profile.displayName) {
        // Ad önce oyun sunucusunda alınır: aynı ad iki oyuncuda olamaz.
        final reply = await widget.onClaimName!(name);
        if (!mounted) return;
        if (reply['ok'] != true) {
          _showNameReply(reply);
          return;
        }
        name = '${reply['name'] ?? name}';
      }
      final updated = await widget.repository.updateProfile(
        displayName: name,
        avatarUrl: _profile.avatarUrl,
        avatarSeed: seed,
      );
      if (!mounted) return;
      setState(() => _profile = updated.copyWith(vipLevel: _profile.vipLevel));
      widget.onProfileChanged(_profile);
      setState(() { _nameNote = ''; _nameIdeas = const []; _nameController.text = _profile.displayName; });
      _snack('Profilin kaydedildi.');
    } catch (_) {
      _snack('Profil kaydedilemedi.', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _savePreferences(UserPreferences value) async {
    final before = _preferences;
    setState(() => _preferences = value);
    try {
      await widget.repository.savePreferences(value);
      widget.onPreferencesChanged(value);
      unawaited(_applyAudio(value));
    } catch (_) {
      if (mounted) setState(() => _preferences = before);
      _snack('Ayar kaydedilemedi.', error: true);
    }
  }

  static const _tabs = <(IconData, String)>[
    (Icons.person_outline_rounded, 'Profil'),
    (Icons.view_agenda_outlined, 'Oyun ve görünüm'),
    (Icons.volume_up_outlined, 'Ses ve titreşim'),
    (Icons.notifications_none_rounded, 'Bildirimler'),
    (Icons.verified_user_outlined, 'Hesap ve güvenlik'),
    (Icons.help_outline_rounded, 'Destek ve yasal'),
  ];

  // Sunucudaki gerçek değerler (ana ekran üst barıyla aynı kaynak).
  int get _level => widget.level ?? _profile.level;
  int get _xp => widget.xp ?? _profile.xp;
  int get _games => widget.gamesPlayed ?? _profile.gamesPlayed;
  int get _wins => widget.wins ?? _profile.wins;
  double get _levelProgress {
    final start = widget.levelXpStart ?? 0;
    final next = widget.nextLevelXp ?? 0;
    if (next > start) return ((_xp - start) / (next - start)).clamp(0.0, 1.0).toDouble();
    return ((_xp % 1000) / 1000).clamp(0.0, 1.0).toDouble();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Night.base,
        body: NightScene(
          child: SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                // Çok dar ekranda menü yalnız ikon olur, ayarlara yer kalır.
                final narrow = constraints.maxWidth < 620;
                final tall = constraints.maxHeight >= 480;
                final sections = [_profileSection, _gameSection, _soundSection, _notificationSection, _accountSection, _legalSection];
                return Padding(
                  padding: EdgeInsets.fromLTRB(narrow ? 10 : 18, tall ? 18 : 10, narrow ? 10 : 18, tall ? 18 : 10),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    SizedBox(
                      width: narrow ? 52 : (constraints.maxWidth * .25).clamp(184.0, 240.0).toDouble(),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        NightHeader(title: narrow ? '' : 'Ayarlar', onBack: () => Navigator.pop(context)),
                        SizedBox(height: tall ? 16 : 6),
                        Expanded(
                          child: LayoutBuilder(builder: (context, c) {
                            // Altı bölüm ekrana kaydırmadan sığar.
                            final h = (c.maxHeight / _tabs.length).clamp(40.0, 56.0).toDouble();
                            return ListView(padding: EdgeInsets.zero, children: [for (var i = 0; i < _tabs.length; i++) _sectionButton(i, _tabs[i].$1, _tabs[i].$2, narrow, h)]);
                          }),
                        ),
                      ]),
                    ),
                    SizedBox(width: narrow ? 8 : 16),
                    Expanded(
                      child: NightPanel(
                        child: LayoutBuilder(
                          builder: (context, c) => SingleChildScrollView(
                            controller: _sectionScrollController,
                            padding: EdgeInsets.fromLTRB(narrow ? 14 : 22, 8, narrow ? 14 : 22, 12),
                            child: Align(alignment: Alignment.topCenter, child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 860), child: sections[_section]())),
                          ),
                        ),
                      ),
                    ),
                  ]),
                );
              },
            ),
          ),
        ),
      );

  Widget _sectionButton(int index, IconData icon, String label, bool narrow, double height) {
    final selected = _section == index;
    final color = selected ? Night.ink : const Color(0xFFE9E2CF);
    return SizedBox(
      height: height,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Semantics(
          button: true,
          selected: selected,
          label: label,
          excludeSemantics: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              if (_section == index) return;
              setState(() => _section = index);
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (_sectionScrollController.hasClients) _sectionScrollController.jumpTo(0);
              });
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              padding: EdgeInsets.symmetric(horizontal: narrow ? 0 : 12),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: selected ? const [Color(0xFFFBE2A6), Color(0xFFDBA751)] : const [Color(0x00091934), Color(0x00091934)])),
              child: Row(mainAxisAlignment: narrow ? MainAxisAlignment.center : MainAxisAlignment.start, children: [
                Icon(icon, size: 22, color: selected ? Night.ink : Night.gold),
                if (!narrow) ...[
                  const SizedBox(width: 11),
                  Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: color, shadows: selected ? null : const [Shadow(color: Colors.black, blurRadius: 5)]))),
                ],
              ]),
            ),
          ),
        ),
      ),
    );
  }

  // ───────────────────────── PROFİL ─────────────────────────

  Widget _profileSection() {
    final winRate = _games <= 0 ? 0 : ((_wins * 100) / _games).round();
    final id = Column(mainAxisSize: MainAxisSize.min, children: [
      const SizedBox(height: 6),
      Container(
        padding: const EdgeInsets.all(3),
        decoration: const BoxDecoration(shape: BoxShape.circle, gradient: Night.goldFill, boxShadow: [BoxShadow(color: Color(0x80000000), blurRadius: 14, offset: Offset(0, 5))]),
        child: OkxAvatar(name: _profile.displayName, imageUrl: _profile.avatarUrl, size: 92),
      ),
      const SizedBox(height: 6),
      GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () async {
          await Clipboard.setData(ClipboardData(text: _publicIdValue));
          _snack('Oyuncu ID kopyalandı.');
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Flexible(child: Text(_publicIdValue, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Night.muted))),
            const SizedBox(width: 6),
            const Icon(Icons.copy_rounded, size: 15, color: Night.muted),
          ]),
        ),
      ),
      SizedBox(width: double.infinity, child: NightButton(label: _profile.avatarUrl == null ? 'Fotoğraf ekle' : 'Fotoğrafı değiştir', height: 44, onTap: _busy ? null : _pickAvatar)),
      if (_profile.avatarUrl != null)
        TextButton(onPressed: _busy ? null : _removeAvatar, child: const Text('Fotoğrafı kaldır', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Color(0xFFFFAAA1)))),
      if (_profile.isGuest)
        const Padding(padding: EdgeInsets.only(top: 8), child: Text('Misafir hesaptasın. Google ya da e-posta bağlarsan ilerlemen korunur.', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, height: 1.3, fontWeight: FontWeight.w600, color: Night.goldText))),
    ]);
    Widget badge(String art, String value, String label, {double? progress}) => Expanded(
          child: Container(
            height: 108,
            padding: const EdgeInsets.fromLTRB(6, 8, 6, 6),
            decoration: BoxDecoration(color: Night.card, borderRadius: BorderRadius.circular(14)),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Expanded(child: Image.asset('assets/okx/ui/$art.webp', fit: BoxFit.contain, errorBuilder: (_, __, ___) => const Icon(Icons.star_rounded, color: Night.gold))),
              const SizedBox(height: 4),
              FittedBox(fit: BoxFit.scaleDown, child: Text(value, maxLines: 1, style: const TextStyle(fontSize: 15, height: 1.2, fontWeight: FontWeight.w800, color: Night.text))),
              if (progress != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 4, 8, 3),
                  child: ClipRRect(borderRadius: BorderRadius.circular(3), child: LinearProgressIndicator(value: progress, minHeight: 5, backgroundColor: Night.off, color: Night.gold)),
                )
              else
                FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Night.muted))),
            ]),
          ),
        );
    Widget stat(String value, String label) => Expanded(
          child: Padding(padding: const EdgeInsets.only(right: 9), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            FittedBox(fit: BoxFit.scaleDown, child: Text(value, style: const TextStyle(fontFamily: OkeyXFonts.classicSerif, fontWeight: FontWeight.w700, fontSize: 20, height: 1.2, color: Night.goldText))),
            FittedBox(fit: BoxFit.scaleDown, child: Text(label, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Night.muted))),
          ])),
        );
    final right = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 4),
      const Text('Oyuncu adı', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Night.text)),
      const SizedBox(height: 6),
      Row(children: [
        Expanded(
          child: TextField(
            controller: _nameController,
            maxLength: 24,
            onChanged: _nameTyped,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Night.text),
            decoration: InputDecoration(
              hintText: 'Masada görünecek adın',
              counterText: '',
              isDense: true,
              filled: true,
              fillColor: Night.card,
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Color(0x66E7BE70))),
              focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Night.gold, width: 1.6)),
            ),
          ),
        ),
        const SizedBox(width: 10),
        NightButton(
          label: 'Kaydet',
          style: NightButtonStyle.gold,
          onTap: _busy
              ? null
              : () {
                  final value = _nameController.text.trim();
                  if (value.length < 2) {
                    _snack('Oyuncu adı en az 2 karakter olmalı.', error: true);
                    return;
                  }
                  _saveProfile(value, _selectedSeed);
                },
        ),
      ]),
      if (_nameNote.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(_nameOk ? Icons.check_circle_rounded : Icons.error_rounded, size: 18, color: _nameOk ? OkeyXColors.neon : OkeyXColors.amber),
              const SizedBox(width: 5),
              Text(_nameNote, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: _nameOk ? OkeyXColors.neon : OkeyXColors.amber)),
            ]),
            for (final idea in _nameIdeas)
              Semantics(
                button: true,
                child: Material(
                  color: Night.card,
                  shape: const StadiumBorder(side: BorderSide(color: Color(0x99E7BE70))),
                  child: InkWell(
                    customBorder: const StadiumBorder(),
                    onTap: _busy ? null : () { _nameController.text = idea; _saveProfile(idea, _selectedSeed); },
                    child: Padding(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9), child: Text(idea, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: Night.goldText))),
                  ),
                ),
              ),
          ]),
        ),
      const SizedBox(height: 12),
      Row(children: [
        badge('level_badge', 'Seviye $_level', '', progress: _levelProgress),
        const SizedBox(width: 9),
        badge(_leagueArt(widget.league101), widget.league101.isEmpty ? 'Lig yok' : widget.league101, '101 ligi'),
        const SizedBox(width: 9),
        badge(_leagueArt(widget.leagueDuz), widget.leagueDuz.isEmpty ? 'Lig yok' : widget.leagueDuz, 'Klasik ligi'),
      ]),
      const SizedBox(height: 12),
      Row(children: [
        stat(okxFormat(_games), 'Maç'),
        stat(okxFormat(_wins), 'Galibiyet'),
        stat(okxFormat(math.max(0, _games - _wins)), 'Mağlubiyet'),
        stat('%$winRate', 'Kazanma'),
        stat(okxFormat(_xp), 'XP'),
      ]),
      const SizedBox(height: 6),
      NightRow(
        title: 'VIP',
        detail: widget.vipLevel > 0 ? 'VIP ${widget.vipLevel}, ${vipTierNames[vipTierIndex(widget.vipLevel)]} kademe' : 'İlk alışverişinle açılır',
        line: false,
        trailing: Image.asset('assets/okx/ui/vip_badge.webp', height: 40, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
      ),
    ]);
    return LayoutBuilder(
      builder: (context, c) => c.maxWidth >= 460
          ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [SizedBox(width: (c.maxWidth * .31).clamp(150.0, 210.0).toDouble(), child: id), const SizedBox(width: 22), Expanded(child: right)])
          : Column(children: [id, const SizedBox(height: 14), right]),
    );
  }

  static String _leagueArt(String tier) {
    final t = tier.toLowerCase();
    if (t.contains('elmas')) return 'rank_diamond';
    if (t.contains('usta') || t.contains('efsane') || t.contains('platin')) return 'rank_purple';
    if (t.contains('altın')) return 'rank_gold';
    if (t.contains('gümüş')) return 'rank_silver';
    return 'rank_bronze';
  }

  // ───────────────────────── OYUN VE GÖRÜNÜM ─────────────────────────

  static const _heading = TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Night.text);

  Widget _gameSection() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        // Çuha, ıstaka ve taş tasarımı Mağaza › Envanter'den seçilir; burada
        // yalnız boyut ve okunabilirlik ayarları var.
        const SizedBox(height: 4),
        const Text('Istaka ve taş boyutu', style: _heading),
        const SizedBox(height: 7),
        Row(children: [
          for (final (i, r) in const [('small', 'Küçük', .62), ('medium', 'Orta', .8), ('normal', 'Büyük', 1.0)].indexed) ...[
            if (i > 0) const SizedBox(width: 9),
            Expanded(
              child: NightChoice(
                selected: _preferences.rackSize == r.$1,
                onTap: () => _savePreferences(_preferences.copyWith(rackSize: r.$1)),
                child: Column(children: [
                  Expanded(child: Center(child: FractionallySizedBox(widthFactor: r.$3, child: Image.asset('assets/store/rack/rack_ceviz.webp', fit: BoxFit.contain, errorBuilder: (_, __, ___) => const SizedBox.shrink())))),
                  _choiceLabel(r.$2, _preferences.rackSize == r.$1),
                ]),
              ),
            ),
          ],
        ]),
        const SizedBox(height: 12),
        const Text('Taş rakamları', style: _heading),
        const SizedBox(height: 7),
        Row(children: [
          for (final (i, b) in const [(false, 'Normal'), (true, 'Büyük')].indexed) ...[
            if (i > 0) const SizedBox(width: 9),
            Expanded(
              child: NightChoice(
                height: 62,
                selected: _preferences.bigTileNumbers == b.$1,
                onTap: () => _savePreferences(_preferences.copyWith(bigTileNumbers: b.$1)),
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  _tilePreview(b.$1),
                  const SizedBox(width: 12),
                  Flexible(child: _choiceLabel(b.$2, _preferences.bigTileNumbers == b.$1)),
                ]),
              ),
            ),
          ],
        ]),
        const SizedBox(height: 4),
        NightColumns(children: [
          _switch('Animasyonlar', 'Taş uçuşu ve efektler', !_preferences.reducedMotionEnabled, (v) => _savePreferences(_preferences.copyWith(reducedMotionEnabled: !v))),
          _switch('Hediye animasyonları', 'Terlik, çay ve gül hareketli', _preferences.giftAnimations, (v) => _savePreferences(_preferences.copyWith(giftAnimations: v))),
          _switch('Düşük cihaz modu', 'Ağır ışık ve geçiş efektlerini kapatır', _preferences.dataSaverEnabled, (v) => _savePreferences(_preferences.copyWith(dataSaverEnabled: v))),
          const NightRow(title: 'Dil', detail: 'OkeyX şu an yalnız Türkçe', trailing: Text('Türkçe', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: Night.goldText))),
        ]),
        const SizedBox(height: 10),
        const Text('Örtü, ıstaka ve taş tasarımını Mağaza’daki envanterinden değiştirebilirsin.', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Night.muted)),
      ]);

  Widget _choiceLabel(String text, bool selected) => Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, height: 1.2, fontWeight: FontWeight.w800, color: selected ? Night.goldText : Night.text));

  Widget _tilePreview(bool big) => Row(mainAxisSize: MainAxisSize.min, children: [
        for (final t in const [
          GameTile(id: 'p7', number: 7, colorIndex: 0),
          GameTile(id: 'p8', number: 8, colorIndex: 0),
          GameTile(id: 'p9', number: 9, colorIndex: 0),
        ])
          Padding(padding: const EdgeInsets.symmetric(horizontal: 1.5), child: SizedBox(width: 28, height: 40, child: TileWidget(tile: t, bigNumber: big))),
      ]);

  Widget _switch(String title, String detail, bool value, ValueChanged<bool> onChanged, {bool line = true}) =>
      NightRow(title: title, detail: detail, line: line, onTap: () => onChanged(!value), trailing: NightSwitch(value: value, onChanged: onChanged));

  // ───────────────────────── SES VE TİTREŞİM ─────────────────────────

  /// Seviye çubuğu ile aç/kapa aynı satırda.
  Widget _soundRow(String title, String detail, {required bool on, required double volume, required ValueChanged<bool> onToggle, required ValueChanged<double> onVolume, required ValueChanged<double> onVolumeEnd, Widget? extra}) => LayoutBuilder(
        builder: (context, c) => Container(
          constraints: const BoxConstraints(minHeight: 60),
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Night.hairline))),
          child: Row(children: [
            Expanded(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: _heading),
                extra ?? Text(detail, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Night.muted)),
              ]),
            ),
            SizedBox(width: (c.maxWidth * .38).clamp(110.0, 230.0).toDouble(), child: NightSlider(value: volume, enabled: on, onChanged: onVolume, onChangeEnd: onVolumeEnd)),
            const SizedBox(width: 6),
            NightSwitch(value: on, onChanged: onToggle),
          ]),
        ),
      );

  Widget _soundSection() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _soundRow('Ana ekran müziği', 'Yalnız lobide çalar',
            on: _preferences.musicEnabled,
            volume: _preferences.musicVolume,
            onToggle: (v) => _savePreferences(_preferences.copyWith(musicEnabled: v)),
            onVolume: (v) {
              setState(() => _preferences = _preferences.copyWith(musicVolume: v));
              unawaited(GameAudio.setVolumes(music: v));
            },
            onVolumeEnd: (v) => _savePreferences(_preferences.copyWith(musicVolume: v))),
        _soundRow('Oyun sesleri', 'Taş, açılış, hediye ve sonuç',
            on: _preferences.soundEnabled,
            volume: _preferences.sfxVolume,
            onToggle: (v) => _savePreferences(_preferences.copyWith(soundEnabled: v)),
            onVolume: (v) {
              setState(() => _preferences = _preferences.copyWith(sfxVolume: v));
              unawaited(GameAudio.setVolumes(sfx: v));
            },
            onVolumeEnd: (v) => _savePreferences(_preferences.copyWith(sfxVolume: v))),
        _soundRow('Masa ambiyansı', 'Hafif kahvehane uğultusu',
            on: _preferences.tableAmbienceEnabled,
            volume: _preferences.ambienceVolume,
            onToggle: (v) => _savePreferences(_preferences.copyWith(tableAmbienceEnabled: v)),
            onVolume: (v) {
              setState(() => _preferences = _preferences.copyWith(ambienceVolume: v));
              unawaited(GameAudio.setVolumes(ambience: v));
            },
            onVolumeEnd: (v) => _savePreferences(_preferences.copyWith(ambienceVolume: v))),
        if (_liveFeatures.radioEnabled)
          _soundRow('OkeyX Radyo', 'Açıkken lobi müziği yerine çalar',
              on: _preferences.radioEnabled,
              volume: _preferences.radioVolume,
              onToggle: (v) => _savePreferences(_preferences.copyWith(radioEnabled: v)),
              onVolume: (v) {
                setState(() => _preferences = _preferences.copyWith(radioVolume: v));
                unawaited(GameAudio.setVolumes(radio: v));
              },
              onVolumeEnd: (v) => _savePreferences(_preferences.copyWith(radioVolume: v)),
              extra: _preferences.radioEnabled && _liveFeatures.radioStations.isNotEmpty ? _stationPicker() : null),
        NightColumns(children: [
          _switch('Kazanan müziği', 'Kısa zafer teması', _preferences.opponentMusicKits, (v) => _savePreferences(_preferences.copyWith(opponentMusicKits: v))),
          _switch('Titreşim', 'Sıra sende, okey ve bitiş', _preferences.vibrationEnabled, (v) => _savePreferences(_preferences.copyWith(vibrationEnabled: v))),
        ]),
        const SizedBox(height: 10),
        const Text('Lobi müziği masada çalmaz; masada yalnız taş ve oyun sesleri duyulur.', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Night.muted)),
      ]);

  Widget _stationPicker() => DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          isExpanded: true,
          isDense: true,
          iconEnabledColor: Night.gold,
          dropdownColor: Night.card,
          borderRadius: BorderRadius.circular(14),
          value: _liveFeatures.radioStations.any((x) => x.id == _preferences.radioStation) ? _preferences.radioStation : _liveFeatures.radioStations.first.id,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Night.goldText, fontFamily: OkeyXFonts.sans),
          items: [for (final x in _liveFeatures.radioStations) DropdownMenuItem(value: x.id, child: Text(x.title, overflow: TextOverflow.ellipsis))],
          onChanged: (v) {
            if (v != null) _savePreferences(_preferences.copyWith(radioStation: v));
          },
        ),
      );

  // ───────────────────────── BİLDİRİMLER ─────────────────────────

  Widget _notificationSection() {
    void all(bool v) {
      _savePreferences(_preferences.copyWith(notificationsEnabled: v));
      _pushPrefs({'push': v});
    }

    Widget push(String title, String detail, String key, {bool fallback = true}) => _switch(title, detail, _pushPref[key] ?? fallback, (v) => _pushPrefs({key: v}));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      NightRow(
        title: 'Tüm bildirimler',
        detail: 'Kapalıyken hiçbir bildirim gelmez',
        onTap: () => all(!_preferences.notificationsEnabled),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          NightButton(label: 'Telefon izinleri', height: 42, fontSize: 13.5, onTap: () => unawaited(PermissionsGate.show(context))),
          const SizedBox(width: 12),
          NightSwitch(value: _preferences.notificationsEnabled, onChanged: all),
        ]),
      ),
      if (_preferences.notificationsEnabled)
        NightColumns(children: [
          push('Masa davetleri', 'Arkadaşın seni çağırınca', 'invite'),
          push('Arkadaş masası', 'Arkadaşın masa kurunca', 'friend_table'),
          push('Arkadaşlık', 'Yeni istek ve kabul', 'friend'),
          push('Etkinlik ve turnuva', 'Yeni etkinlik, çanak ve turnuva', 'event'),
          push('Günlük ödül', 'Ödülün hazır olunca', 'daily'),
          push('Hediye ve altın', 'Biri sana gönderince', 'gift'),
          push('Diğer ödüller', 'Sezon, kulüp ve davet', 'reward'),
          push('Gece sessiz', 'Hatırlatmalar 23:00–09:00 çalmaz', 'quiet'),
          push('Rahatsız etme', '00:00–09:00 yalnız destek yanıtı', 'dnd', fallback: false),
          push('Masada hediye al', 'Kapalıysa kimse atamaz', 'gifts_on'),
          push('Yalnız arkadaştan hediye', 'Tanımadıkların gönderemez', 'gift_friends_only', fallback: false),
        ]),
    ]);
  }

  // ───────────────────────── HESAP ─────────────────────────

  Widget _accountSection() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(children: [
            Container(
              width: 50,
              height: 50,
              decoration: BoxDecoration(color: _profile.isGuest ? const Color(0xFF4A3413) : const Color(0xFF14452F), borderRadius: BorderRadius.circular(16)),
              child: Icon(_profile.isGuest ? Icons.gpp_maybe_outlined : Icons.verified_user_outlined, size: 27, color: _profile.isGuest ? Night.goldText : const Color(0xFF8FE3B0)),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_profile.isGuest ? 'Misafir hesaptasın' : 'Hesabın korunuyor', style: const TextStyle(fontSize: 17, height: 1.25, fontWeight: FontWeight.w800, color: Night.text)),
                Text(_profile.isGuest ? 'Google ya da e-posta bağla; altınların ve eşyaların kaybolmasın.' : 'Altınların ve eşyaların telefon değişse de kaybolmaz.', style: const TextStyle(fontSize: 12.5, height: 1.3, fontWeight: FontWeight.w600, color: Night.muted)),
              ]),
            ),
          ]),
        ),
        if (_profile.isGuest && widget.remoteConfig.googleEnabled)
          NightRow(title: 'Google', detail: 'Tek dokunuşla giriş', trailing: NightButton(label: 'Bağla', height: 42, leading: const GoogleMark(size: 17), onTap: _busy ? null : _linkGoogle)),
        if (_profile.isGuest) NightRow(title: 'E-posta', detail: 'E-posta ve parolayla giriş', trailing: NightButton(label: 'Bağla', height: 42, onTap: _busy ? null : _linkEmail)),
        if (_pgsAvailable && !_profile.isGuest)
          NightRow(
            title: 'Play Games',
            detail: _pgsLinked ? 'Hesabın bağlı' : 'Başarımların Google Play’de görünsün',
            trailing: _pgsLinked ? const _OnLabel('Bağlı') : NightButton(label: 'Bağla', height: 42, onTap: _busy ? null : _linkPlayGames),
          ),
        const NightRow(title: 'Tek telefon koruması', detail: 'Hesabın başka telefonda açılırsa burası kapanır', trailing: _OnLabel('Açık')),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: NightButton(label: _profile.isGuest ? 'Misafir oturumundan çık' : 'Oturumu kapat', onTap: _busy ? null : _signOut)),
          const SizedBox(width: 12),
          Expanded(child: NightButton(label: 'Hesabı kalıcı olarak sil', style: NightButtonStyle.danger, onTap: _busy ? null : _deleteAccount)),
        ]),
        const SizedBox(height: 8),
        const Text('Silme geri alınamaz. Oyun geçmişi anonim istatistik olarak kalabilir.', textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Night.muted)),
      ]);

  // ───────────────────────── DESTEK VE YASAL ─────────────────────────

  Widget _legalSection() => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.onSupportTicket != null)
            NightRow(title: 'Destek ve iade', detail: 'Satın alma, hesap ya da hata için bize yaz', minHeight: 66, trailing: NightButton(label: 'Destek yaz', style: NightButtonStyle.gold, height: 44, onTap: _openSupport)),
          NightRow(
            title: 'Uygulama sürümü',
            detail: 'Yüklü: ${AppConfig.versionName} (${AppUpdater.currentBuild}). ${AppUpdater.playStore ? 'Güncellemeler Google Play’den gelir.' : 'Yeni sürüm açılışta sorulur.'}',
            minHeight: 66,
            trailing: AppUpdater.playStore ? null : NightButton(label: 'Denetle', height: 44, onTap: () => AppUpdater.checkAndPrompt(context, force: true)),
          ),
          // Tam metinler web sitesinde (Google Play de bu adresleri ister).
          NightColumns(children: [
            for (final (label, page) in const [
              ('Gizlilik politikası', 'policy'),
              ('Kullanım koşulları', 'kosullar'),
              ('Topluluk kuralları', 'topluluk'),
              ('Hesap silme', 'hesap-silme'),
            ])
              NightRow(
                title: label,
                minHeight: 50,
                onTap: () => unawaited(launchUrl(Uri.parse('${AppConfig.legalBaseUrl}$page'), mode: LaunchMode.externalApplication)),
                trailing: const Icon(Icons.chevron_right_rounded, color: Night.gold),
              ),
          ]),
          const SizedBox(height: 12),
          const Text(
            'OkeyX eğlence amaçlı bir oyundur. Altın ve elmasın gerçek para değeri yoktur, nakde çevrilemez. Hile, taciz ve hesap satışı yasaktır. Oturum, profil ve oyun bilgilerin yalnız hizmeti çalıştırmak için işlenir; parolan bizde tutulmaz.',
            style: TextStyle(fontSize: 12.5, height: 1.45, fontWeight: FontWeight.w600, color: Night.muted),
          ),
          // Yalnız önizleme derlemesinde: kendiliğinden çıkmayan sistem
          // ekranlarını görüp test etmek için. Yayın derlemesinde görünmez.
          if (AppConfig.preview) ...[
            const SizedBox(height: 18),
            _panel(
              title: 'Önizleme: sistem ekranları',
              subtitle: 'Bu bölüm yalnız test derlemesinde görünür.',
              child: Wrap(spacing: 8, runSpacing: 8, children: [
                for (final k in OkxSystemKind.values)
                  OkxButton.ghost(
                    label: OkxSystemScreen.defaultTitle(k),
                    height: 40,
                    fontSize: 11,
                    onTap: () => Navigator.of(context).push<void>(MaterialPageRoute(builder: (c) => OkxSystemScreen(kind: k, actionLabel: 'KAPAT', onAction: () => Navigator.of(c).pop()))),
                  ),
              ]),
            ),
          ],
        ],
      );

  Widget _panel({required String title, String? subtitle, required Widget child}) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: _heading),
          if (subtitle != null) Text(subtitle, style: const TextStyle(color: Night.muted, fontSize: 12.5, height: 1.35, fontWeight: FontWeight.w600)),
          const SizedBox(height: 10),
          child,
        ],
      );

  Future<void> _linkGoogle() async {
    setState(() => _busy = true);
    try {
      await widget.auth.signInWithGoogle(linkCurrentUser: true);
    } catch (error) {
      _snack(
        '$error'.contains('manual')
            ? 'Supabase panelinde manuel hesap bağlama açılmalı.'
            : 'Google hesabı bağlanamadı.',
        error: true,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _linkEmail() async {
    final controller = TextEditingController();
    final email = await showDialog<String>(
      context: context,
      builder: (context) => OkxAlert(
        title: const Text('E-posta bağla'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'E-postana doğrulama bağlantısı göndereceğiz. Doğrulama tamamlanınca parola oluşturabilirsin.',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: 'E-posta'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('Gönder'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (email == null || !email.contains('@')) return;
    setState(() => _busy = true);
    try {
      await widget.auth.attachEmail(email);
      _snack('Doğrulama bağlantısı gönderildi.');
    } catch (_) {
      _snack(
        'E-posta bağlanamadı. Adres başka hesaba ait olabilir.',
        error: true,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _signOut() async {
    final accepted = await _confirm(
      'Oturumu kapat?',
      _profile.isGuest
          ? 'Misafir hesaptan çıkarsan bu ilerlemeye tekrar ulaşamayabilirsin.'
          : 'Bu cihazdaki oturum kapanacak.',
    );
    if (!accepted) return;
    setState(() => _busy = true);
    await widget.auth.signOut();
    if (mounted) Navigator.pop(context);
  }

  bool _pgsAvailable = false;
  bool _pgsLinked = false;

  Future<void> _loadPlayGames() async {
    final ok = await PlayGames.available();
    if (mounted && ok != _pgsAvailable) setState(() => _pgsAvailable = ok);
  }

  Future<void> _linkPlayGames() async {
    setState(() => _busy = true);
    try {
      final r = await PlayGames.signIn();
      if (r['signed_in'] != true) {
        _snack('Play Games girişi yapılmadı.', error: true);
        return;
      }
      final code = '${r['server_auth_code'] ?? ''}';
      if (code.isEmpty) {
        _snack('Play Games girişi yapıldı ama hesap bağlama şu an kullanılamıyor.', error: true);
        return;
      }
      final out = await LobbyApiClient(_profile).linkPlayGames(code);
      if (out['ok'] == true) {
        if (mounted) setState(() => _pgsLinked = true);
        _snack('Play Games hesabın bağlandı.');
      } else {
        _snack(switch ('${out['code']}') {
          'play_games_linked_elsewhere' => 'Bu Play Games hesabı başka bir OkeyX hesabına bağlı.',
          'play_games_not_configured' => 'Play Games bağlama henüz açılmadı.',
          _ => 'Play Games hesabı bağlanamadı.',
        }, error: true);
      }
    } catch (_) {
      _snack('Play Games hesabı bağlanamadı.', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deleteAccount() async {
    final controller = TextEditingController();
    final accepted =
        await showDialog<bool>(
          context: context,
          builder: (context) => OkxAlert(
            title: const Text('Hesabı kalıcı sil'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Bu işlem geri alınamaz. Onaylamak için SİL yaz.'),
                const SizedBox(height: 12),
                TextField(
                  controller: controller,
                  decoration: const InputDecoration(labelText: 'SİL'),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Vazgeç'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: OkeyXColors.danger,
                ),
                onPressed: () => Navigator.pop(
                  context,
                  controller.text.trim().toUpperCase() == 'SİL',
                ),
                child: const Text('HESABI SİL'),
              ),
            ],
          ),
        ) ??
        false;
    controller.dispose();
    if (!accepted) return;
    setState(() => _busy = true);
    try {
      try {
        await widget.onDeleteGameData?.call();
      } catch (_) {}
      await widget.auth.deleteAccount();
      if (mounted) Navigator.pop(context);
    } catch (_) {
      _snack('Hesap silinemedi. Oturumu yenileyip tekrar dene.', error: true);
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _confirm(String title, String body) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => OkxAlert(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Vazgeç'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Onayla'),
            ),
          ],
        ),
      ) ??
      false;

  String get _publicIdValue {
    final supplied = (widget.publicId ?? '').trim();
    if (supplied.isNotEmpty) return supplied;
    final digits = _profile.userId.codeUnits.fold<int>(17, (a, b) => ((a * 31) + b) & 0x7fffffff) % 900000 + 100000;
    return 'OX-${digits.toString().padLeft(6, '0')}';
  }


  final Map<String, bool> _pushPref = <String, bool>{};

  void _pushPrefs(Map<String, bool> prefs) {
    setState(() => _pushPref.addAll(prefs));
    final fn = widget.onNotificationPrefs;
    if (fn != null) {
      fn(prefs).catchError((Object _) {});
    }
  }

  Future<void> _openSupport() async {
    final message = TextEditingController();
    final order = TextEditingController();
    var topic = 'purchase';
    final sent = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) => OkxAlert(
          title: const Text('Destek / İade talebi'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              DropdownButton<String>(
                value: topic,
                isExpanded: true,
                items: const [
                  DropdownMenuItem(value: 'purchase', child: Text('Yanlışlıkla satın alma / iade')),
                  DropdownMenuItem(value: 'missing', child: Text('Satın aldım, ürün gelmedi')),
                  DropdownMenuItem(value: 'account', child: Text('Hesap sorunu')),
                  DropdownMenuItem(value: 'bug', child: Text('Hata bildirimi')),
                ],
                onChanged: (v) => setLocal(() => topic = v ?? 'purchase'),
              ),
              TextField(controller: order, maxLength: 64, decoration: const InputDecoration(labelText: 'Sipariş no (GPA.... varsa)')),
              TextField(controller: message, maxLength: 800, maxLines: 4, decoration: const InputDecoration(labelText: 'Ne oldu?')),
              const Text('Google Play iadeleri için play.google.com > Siparişler bölümünü de kullanabilirsin. İade edilen satın alımların ürünleri hesaptan otomatik geri alınır.', style: TextStyle(fontSize: 10, color: Colors.white54)),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Vazgeç')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('GÖNDER')),
          ],
        ),
      ),
    );
    final text = message.text.trim();
    final orderId = order.text.trim();
    message.dispose();
    order.dispose();
    if (sent != true) return;
    if (text.length < 5) {
      _snack('Lütfen sorunu birkaç kelimeyle yaz.', error: true);
      return;
    }
    final fn = widget.onSupportTicket;
    if (fn == null) return;
    try {
      final out = await fn(topic, text, orderId);
      if (out['ok'] == true) {
        _snack('Talebin alındı. Talep no: ${out['ticket_id']}');
      } else {
        _snack(out['code'] == 'ticket_limit' ? 'Bugün çok fazla talep gönderdin.' : 'Talep gönderilemedi.', error: true);
      }
    } catch (_) {
      _snack('Talep gönderilemedi. İnternetini kontrol et.', error: true);
    }
  }

  void _snack(String text, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text),
        backgroundColor: error ? const Color(0xFF8A2733) : null,
      ),
    );
  }
}

class _OnLabel extends StatelessWidget {
  const _OnLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Text(text, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: Color(0xFF8FE3B0)));
}
