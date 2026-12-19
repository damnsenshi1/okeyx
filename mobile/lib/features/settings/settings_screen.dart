import 'dart:async';
import 'dart:math' as math;

import 'package:url_launcher/url_launcher.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/app_theme.dart';
import '../../core/permissions_gate.dart';
import '../../core/config.dart';
import '../../core/play_games.dart';
import '../lobby/lobby_api.dart';
import '../../core/app_updater.dart';
import '../../core/game_audio.dart';
import '../../core/live_features.dart';
import '../../core/remote_config.dart';
import '../../widgets/okx_kit.dart';
import '../../widgets/tile_widget.dart';
import '../auth/auth_service.dart';
import '../auth/avatar_service.dart';
import '../auth/profile_repository.dart';
import '../../widgets/okx_ds.dart';
import '../../design/okx_assets.dart';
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
  // Profilde ayrı gösterilir: OkeyX Elite VIP ve iki ayrı lig.
  final int eliteLevel;
  final String eliteTier;
  final String league101;
  final String leagueDuz;

  const SettingsScreen({
    this.eliteLevel = 0,
    this.eliteTier = '',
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
    _nameController.dispose();
    _sectionScrollController.dispose();
    super.dispose();
  }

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
      final updated = await widget.repository.updateProfile(displayName: _nameController.text.trim(), avatarUrl: url, avatarSeed: _selectedSeed);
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
  Future<void> _removeAvatar() async {if(_busy||_profile.avatarUrl==null)return;setState(()=>_busy=true);final old=_profile.avatarUrl;try{final u=await widget.repository.updateProfile(displayName:_nameController.text.trim(),avatarUrl:null,avatarSeed:_selectedSeed);await AvatarService(Supabase.instance.client).deleteOwned(old);if(!mounted)return;setState(()=>_profile=u.copyWith(clearAvatar:true,vipLevel:_profile.vipLevel));widget.onProfileChanged(_profile);_snack('Profil fotoğrafın kaldırıldı.');}catch(_){_snack('Fotoğraf kaldırılamadı.',error:true);}finally{if(mounted)setState(()=>_busy=false);}}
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
    setState(() => _busy = true);
    try {
      final updated = await widget.repository.updateProfile(
        displayName: name,
        avatarUrl: _profile.avatarUrl,
        avatarSeed: seed,
      );
      if (!mounted) return;
      setState(() => _profile = updated.copyWith(vipLevel: _profile.vipLevel));
      widget.onProfileChanged(_profile);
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
    (Icons.person_rounded, 'Profil'),
    (Icons.sports_esports_rounded, 'Oyun ve görünüm'),
    (Icons.volume_up_rounded, 'Ses ve titreşim'),
    (Icons.notifications_rounded, 'Bildirimler'),
    (Icons.verified_user_rounded, 'Hesap ve güvenlik'),
    (Icons.support_agent_rounded, 'Destek ve yasal'),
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
        backgroundColor: OkeyXColors.ink,
        body: OkxRoom(
          child: SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final compact = constraints.maxWidth < 780 || constraints.maxHeight < 380;
                final sections = [
                  _profileSection,
                  _gameSection,
                  _soundSection,
                  _notificationSection,
                  _accountSection,
                  _legalSection,
                ];
                return Padding(
                  padding: EdgeInsets.fromLTRB(compact ? 8 : 16, compact ? 8 : 12, compact ? 10 : 16, compact ? 8 : 14),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        width: compact ? 60 : 236,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(children: [
                              OkxRoundIconButton(icon: OkxIcon.back, size: 44, tooltip: 'Geri', onTap: () => Navigator.pop(context)),
                              if (!compact) ...[
                                const SizedBox(width: 8),
                                const Expanded(child: OkxRibbon('Ayarlar', height: 38)),
                              ],
                            ]),
                            SizedBox(height: compact ? 10 : 16),
                            Expanded(
                              child: ListView(
                                padding: EdgeInsets.zero,
                                children: [
                                  for (var i = 0; i < _tabs.length; i++) _sectionButton(i, _tabs[i].$1, _tabs[i].$2, compact),
                                ],
                              ),
                            ),
                            if (!compact) _meCard(),
                          ],
                        ),
                      ),
                      SizedBox(width: compact ? 8 : 16),
                      Expanded(
                        child: OkxLeather(
                          radius: compact ? 18 : 24,
                          padding: EdgeInsets.zero,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(compact ? 18 : 24),
                            child: SingleChildScrollView(
                              controller: _sectionScrollController,
                              padding: EdgeInsets.fromLTRB(compact ? 14 : 24, compact ? 12 : 18, compact ? 14 : 24, compact ? 16 : 24),
                              child: Align(
                                alignment: Alignment.topCenter,
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(maxWidth: 860),
                                  child: sections[_section](),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      );

  Widget _meCard() => OkxLeather(
        radius: 16,
        padding: const EdgeInsets.fromLTRB(10, 10, 12, 10),
        child: Row(children: [
          OkxAvatar(name: _profile.displayName, imageUrl: _profile.avatarUrl, size: 40),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_profile.displayName, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: OkeyXColors.cream)),
              const SizedBox(height: 2),
              Text('$_publicIdValue • LV $_level', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: OkeyXColors.muted, fontWeight: FontWeight.w700)),
            ]),
          ),
        ]),
      );

  Widget _sectionButton(int index, IconData icon, String label, bool compact) {
    final selected = _section == index;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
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
          duration: const Duration(milliseconds: 160),
          height: compact ? 50 : 48,
          padding: EdgeInsets.symmetric(horizontal: compact ? 0 : 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            gradient: selected ? okxGoldRim : const LinearGradient(colors: [Color(0xCC241052), Color(0xCC140734)]),
            border: selected ? null : Border.all(color: const Color(0x66C99A3E)),
            boxShadow: selected ? OkxShadows.goldGlow : null,
          ),
          child: Row(
            mainAxisAlignment: compact ? MainAxisAlignment.center : MainAxisAlignment.start,
            children: [
              OkxIconView(_tabArt[index], size: 28),
              if (!compact) ...[
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: selected ? const Color(0xFF3A1E02) : OkeyXColors.cream),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// Sekmelerin 3B ikonları (Royal Night).
  static const _tabArt = [OkxIcon.profile, OkxIcon.play, OkxIcon.sound, OkxIcon.bell, OkxIcon.privacy, OkxIcon.help];

  // ───────────────────────── PROFİL ─────────────────────────

  Widget _profileSection() {
    final winRate = _games <= 0 ? 0 : ((_wins * 100) / _games).round();
    return _panel(
      title: 'Oyuncu vitrini',
      subtitle: 'Masada görünen kimliğin, seviyen ve oyuncu numaran.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Onaylı A+C profil düzeni: solda kimlik kartı, sağda seviye/Elite/ligler
          // ve istatistikler.
          LayoutBuilder(builder: (context, c) {
            final wide = c.maxWidth >= 600;
            final idCard = _acCard(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: OkeyXColors.gold, width: 3), boxShadow: const [BoxShadow(color: Color(0xFF25105F), spreadRadius: 3)]),
                  child: OkxAvatar(name: _profile.displayName, imageUrl: _profile.avatarUrl, size: 80),
                ),
                const SizedBox(height: 8),
                Text(_profile.displayName, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontFamily: OkeyXFonts.serif, fontSize: 22, fontWeight: FontWeight.w800, color: OkeyXColors.cream)),
                const SizedBox(height: 3),
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Container(width: 8, height: 8, decoration: const BoxDecoration(shape: BoxShape.circle, color: OkeyXColors.neon)),
                  const SizedBox(width: 5),
                  const Text('Çevrimiçi', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: OkeyXColors.neon)),
                  if (_profile.vipLevel > 0) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(gradient: brassGradient, borderRadius: BorderRadius.circular(7)),
                      child: Text('VIP ${_profile.vipLevel}', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: okxTextDark)),
                    ),
                  ],
                ]),
                const SizedBox(height: 6),
                Row(mainAxisSize: MainAxisSize.min, children: [
                  SelectableText(_publicIdValue, style: const TextStyle(fontSize: 12.5, color: OkeyXColors.cyan, fontWeight: FontWeight.w800, letterSpacing: .8)),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Oyuncu kodunu kopyala',
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: _publicIdValue));
                      _snack('Oyuncu ID kopyalandı.');
                    },
                    icon: const Icon(Icons.copy_rounded, size: 16, color: OkeyXColors.muted),
                  ),
                ]),
                const SizedBox(height: 6),
                OkxButton.ghost(
                  label: _profile.avatarUrl == null ? 'FOTOĞRAF EKLE' : 'FOTOĞRAFI DEĞİŞTİR',
                  icon: Icons.photo_camera_rounded,
                  height: 36,
                  fontSize: 11.5,
                  expand: true,
                  onTap: _busy ? null : _pickAvatar,
                ),
                if (_profile.avatarUrl != null)
                  TextButton.icon(onPressed: _busy ? null : _removeAvatar, icon: const Icon(Icons.delete_outline_rounded, size: 16, color: OkeyXColors.danger), label: const Text('Fotoğrafı kaldır', style: TextStyle(fontSize: 11, color: OkeyXColors.danger))),
                if (_profile.isGuest) ...[
                  const SizedBox(height: 6),
                  const Text('Misafir hesaptasın. Google veya e-posta bağlarsan ilerlemen korunur.', textAlign: TextAlign.center, style: TextStyle(fontSize: 11, color: OkeyXColors.gold, fontWeight: FontWeight.w700, height: 1.3)),
                ],
              ]),
            );
            final levelCard = _acCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Row(children: [OkxLabel('OYUNCU SEVİYESİ', color: OkeyXColors.neon), Spacer(), Text('oynayarak XP', style: TextStyle(fontSize: 10, color: OkeyXColors.muted, fontWeight: FontWeight.w800))]),
                const SizedBox(height: 6),
                Row(children: [
                  _acBadge('$_level', const Color(0xFF25105F), OkeyXColors.neon, OkeyXColors.cream),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      _acBar(_levelProgress, const [Color(0xFF3CCF8E), Color(0xFF9FF0C6)]),
                      const SizedBox(height: 4),
                      Text('${okxFormat(_xp)} XP', style: const TextStyle(fontSize: 10.5, color: OkeyXColors.muted, fontWeight: FontWeight.w800)),
                    ]),
                  ),
                ]),
              ]),
            );
            final eliteCard = _acCard(
              gold: true,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Row(children: [OkxLabel('OKEYX ELITE', color: OkeyXColors.gold), Spacer(), Text('alışverişle puan', style: TextStyle(fontSize: 10, color: OkeyXColors.muted, fontWeight: FontWeight.w800))]),
                const SizedBox(height: 6),
                Row(children: [
                  _acBadge(widget.eliteLevel > 0 ? 'VIP${widget.eliteLevel}' : '—', OkeyXColors.gold, OkeyXColors.gold, okxTextDark),
                  const SizedBox(width: 10),
                  Expanded(child: Text(widget.eliteLevel > 0 ? widget.eliteTier : 'Henüz Elite değilsin', maxLines: 2, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w900, color: Color(0xFFF3D27F)))),
                ]),
              ]),
            );
            Widget league(String title, String value, Color accent, {bool gold = false}) => _acCard(
                  gold: gold,
                  border: gold ? null : OkeyXColors.neon.withValues(alpha: .4),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    OkxLabel(title, color: gold ? OkeyXColors.gold : OkeyXColors.neon),
                    const SizedBox(height: 4),
                    Text(value.isEmpty ? '—' : value, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontFamily: OkeyXFonts.serif, fontSize: 19, fontWeight: FontWeight.w800, color: accent)),
                  ]),
                );
            Widget stat(String value, String label) => Expanded(
                  child: Column(children: [
                    Text(value, style: const TextStyle(fontFamily: OkeyXFonts.serif, fontSize: 19, fontWeight: FontWeight.w800, color: OkeyXColors.cream)),
                    const SizedBox(height: 2),
                    Text(label, style: const TextStyle(fontSize: 10.5, color: OkeyXColors.muted, fontWeight: FontWeight.w900, letterSpacing: .5)),
                  ]),
                );
            final right = Column(children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: levelCard), const SizedBox(width: 9), Expanded(child: eliteCard)]),
              const SizedBox(height: 9),
              Row(children: [
                Expanded(child: league('101 OKEY LİGİ', widget.league101, const Color(0xFFF3D27F), gold: true)),
                const SizedBox(width: 9),
                Expanded(child: league('KLASİK OKEY LİGİ', widget.leagueDuz, const Color(0xFFC8D3CE))),
              ]),
              const SizedBox(height: 9),
              _acCard(
                child: Row(children: [
                  stat(okxFormat(_games), 'TOPLAM MAÇ'),
                  stat(okxFormat(_wins), 'GALİBİYET'),
                  stat(okxFormat(math.max(0, _games - _wins)), 'MAĞLUBİYET'),
                  stat('%$winRate', 'KAZANMA ORANI'),
                ]),
              ),
            ]);
            return wide
                ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [SizedBox(width: 220, child: idCard), const SizedBox(width: 12), Expanded(child: right)])
                : Column(children: [idCard, const SizedBox(height: 10), right]);
          }),
          const SizedBox(height: 16),
          const OkxLabel('OYUNCU ADI'),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: TextField(
                controller: _nameController,
                maxLength: 32,
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                decoration: const InputDecoration(hintText: 'Masada görünecek adın', counterText: '', prefixIcon: Icon(Icons.edit_rounded)),
              ),
            ),
            const SizedBox(width: 10),
            OkxButton(
              label: 'KAYDET',
              icon: Icons.save_rounded,
              height: 48,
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
        ],
      ),
    );
  }

  Widget _acCard({required Widget child, bool gold = false, Color? border}) => Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
        decoration: BoxDecoration(
          color: const Color(0x66000000),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: border ?? (gold ? OkeyXColors.gold.withValues(alpha: .55) : OkeyXColors.line)),
        ),
        child: child,
      );

  Widget _acBadge(String text, Color bg, Color edge, Color fg) => Container(
        width: 42,
        height: 42,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: bg.withValues(alpha: bg == OkeyXColors.gold ? 1 : .9), borderRadius: BorderRadius.circular(12), border: Border.all(color: edge, width: 2)),
        child: FittedBox(child: Padding(padding: const EdgeInsets.all(3), child: Text(text, style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16, color: fg)))),
      );

  Widget _acBar(double value, List<Color> colors) => ClipRRect(
        borderRadius: BorderRadius.circular(99),
        child: SizedBox(
          height: 7,
          child: Stack(fit: StackFit.expand, children: [
            const ColoredBox(color: Color(0x80000000)),
            FractionallySizedBox(alignment: Alignment.centerLeft, widthFactor: value.clamp(0.0, 1.0), child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: colors)))),
          ]),
        ),
      );



  // ───────────────────────── OYUN VE GÖRÜNÜM ─────────────────────────

  bool get _isVip => _profile.vipLevel > 0;

  Widget _gameSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Kaplamalar (çuha, ıstaka, taş tasarımı) artık Mağaza › Envanter'den
        // seçilir. Burada yalnız boyut ve okunabilirlik ayarları var.
        _row(icon: Icons.language_rounded, title: 'Dil', detail: 'Türkçe • OkeyX şu an yalnız Türkçe sunuluyor', trailing: const OkxIconView(OkxIcon.language, size: 30)),
        const SizedBox(height: 14),
        _panel(
          title: 'Istaka ve taş boyutu',
          subtitle: 'Istaka büyüdükçe taşlar da büyür. Hemen uygulanır.',
          child: _grid(
            minItemWidth: 150,
            children: [
              for (final r in const [('small', 'Küçük', .70), ('medium', 'Orta', .85), ('normal', 'Büyük', 1.0)])
                _themeCard(
                  label: r.$2,
                  selected: _preferences.rackSize == r.$1,
                  preview: Center(
                    child: FractionallySizedBox(
                      widthFactor: r.$3,
                      child: DecoratedBox(
                        decoration: walnutDecoration(radius: BorderRadius.circular(8), deep: false, rack: _preferences.rackStyle),
                        child: Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: _tilePreview(scale: r.$3)),
                      ),
                    ),
                  ),
                  onTap: () => _savePreferences(_preferences.copyWith(rackSize: r.$1)),
                ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        _panel(
          title: 'Taş rakamları',
          subtitle: 'Rakamların boyu. Görmesi zor olanlar için büyük rakam.',
          child: _grid(
            minItemWidth: 150,
            children: [
              for (final b in const [(false, 'Normal rakam'), (true, 'Büyük rakam')])
                _themeCard(
                  label: b.$2,
                  selected: _preferences.bigTileNumbers == b.$1,
                  preview: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(10),
                      gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF3A3F46), Color(0xFF1C1F24)]),
                    ),
                    child: _tilePreview(big: b.$1, forceBig: true),
                  ),
                  onTap: () => _savePreferences(_preferences.copyWith(bigTileNumbers: b.$1)),
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Text('Çuha, ıstaka ve taş tasarımlarını Mağaza › Envanter bölümünden seçebilirsin.', style: TextStyle(fontSize: 12, color: Colors.white.withValues(alpha: .55))),
        const SizedBox(height: 18),
        _panel(
          title: 'Oynanış ve performans',
          child: _grid(
            minItemWidth: 300,
            children: [
              _segmentRow(
                'Animasyonlar',
                'Taş uçuşu, açılış duyurusu ve hediye efektleri',
                Icons.motion_photos_on_rounded,
                const ['TAM', 'SADE'],
                _preferences.reducedMotionEnabled ? 1 : 0,
                (i) => _savePreferences(_preferences.copyWith(reducedMotionEnabled: i == 1)),
              ),
              _switch('Hediye animasyonları', 'Terlik, çay, gül ve büyük hediyeler hareketli', Icons.auto_awesome_rounded, _preferences.giftAnimations, (v) => _savePreferences(_preferences.copyWith(giftAnimations: v))),
              _switch('Düşük cihaz modu', 'Kart dağıtma, sayfa geçişi ve ışık efektlerini kapatır; hediyeler görünür', Icons.data_saver_on_rounded, _preferences.dataSaverEnabled, (v) => _savePreferences(_preferences.copyWith(dataSaverEnabled: v))),
            ],
          ),
        ),
      ],
    );
  }

  Widget _tilePreview({bool big = false, bool forceBig = false, double scale = 1}) => Center(
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (final t in const [
            GameTile(id: 'p7', number: 7, colorIndex: 0),
            GameTile(id: 'p8', number: 8, colorIndex: 1),
            GameTile(id: 'p9', number: 9, colorIndex: 2),
          ])
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 1.5),
              child: SizedBox(width: 24 * scale, height: 34 * scale, child: TileWidget(tile: t, bigNumber: forceBig ? big : (big || _preferences.bigTileNumbers))),
            ),
        ]),
      );


  Widget _themeCard({
    required String label,
    required bool selected,
    required Widget preview,
    required VoidCallback onTap,
    bool vip = false,
  }) {
    final locked = vip && !_isVip;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.all(7),
        decoration: BoxDecoration(
          color: const Color(0x40000000),
          borderRadius: BorderRadius.circular(15),
          border: Border.all(color: selected ? OkeyXColors.gold : OkeyXColors.line, width: selected ? 2 : 1.4),
          boxShadow: selected ? const [BoxShadow(color: Color(0x33FFC864), blurRadius: 16)] : const [],
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(
            height: 60,
            width: double.infinity,
            child: Stack(fit: StackFit.expand, children: [
              preview,
              if (locked)
                const DecoratedBox(
                  decoration: BoxDecoration(color: Color(0x73000000), borderRadius: BorderRadius.all(Radius.circular(10))),
                  child: Center(child: Icon(Icons.lock_rounded, color: OkeyXColors.gold, size: 22)),
                ),
              if (selected)
                const Positioned(
                  top: 5,
                  right: 5,
                  child: CircleAvatar(radius: 10, backgroundColor: OkeyXColors.gold, child: Icon(Icons.check_rounded, size: 14, color: okxTextDark)),
                ),
            ]),
          ),
          const SizedBox(height: 7),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: selected ? const Color(0xFFFFE3A0) : OkeyXColors.muted),
              ),
            ),
            if (vip) ...[
              const SizedBox(width: 5),
              const Text('VIP', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: OkeyXColors.gold)),
            ],
          ]),
        ]),
      ),
    );
  }

  // ───────────────────────── SES VE TİTREŞİM ─────────────────────────

  Widget _soundSection() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _panel(
            title: 'Ses',
            subtitle: 'Müzik yalnızca ana ekranda çalar; masada sadece taş ve oyun sesleri olur.',
            child: _grid(
              minItemWidth: 320,
              children: [
                _switch('Ana ekran müziği', 'Lobide canlı OkeyX müziği', Icons.music_note_rounded, _preferences.musicEnabled, (v) => _savePreferences(_preferences.copyWith(musicEnabled: v))),
                _volumeControl('Müzik seviyesi', Icons.music_note_rounded, _preferences.musicVolume, (v) {
                  setState(() => _preferences = _preferences.copyWith(musicVolume: v));
                  unawaited(GameAudio.setVolumes(music: v));
                }, (v) => _savePreferences(_preferences.copyWith(musicVolume: v))),
                _switch('Oyun sesleri', 'Taş çekme, atma, açılış, hediye ve sonuç', Icons.volume_up_rounded, _preferences.soundEnabled, (v) => _savePreferences(_preferences.copyWith(soundEnabled: v))),
                _volumeControl('Efekt seviyesi', Icons.graphic_eq_rounded, _preferences.sfxVolume, (v) {
                  setState(() => _preferences = _preferences.copyWith(sfxVolume: v));
                  unawaited(GameAudio.setVolumes(sfx: v));
                }, (v) => _savePreferences(_preferences.copyWith(sfxVolume: v))),
                _switch('Masa ambiyansı', 'Hafif kahvehane uğultusu (müzik değil)', Icons.nights_stay_rounded, _preferences.tableAmbienceEnabled, (v) => _savePreferences(_preferences.copyWith(tableAmbienceEnabled: v))),
                _volumeControl('Ambiyans seviyesi', Icons.surround_sound_rounded, _preferences.ambienceVolume, (v) {
                  setState(() => _preferences = _preferences.copyWith(ambienceVolume: v));
                  unawaited(GameAudio.setVolumes(ambience: v));
                }, (v) => _savePreferences(_preferences.copyWith(ambienceVolume: v))),
                _switch('Kazanan müziği', 'Kazananın kısa zafer teması', Icons.library_music_rounded, _preferences.opponentMusicKits, (v) => _savePreferences(_preferences.copyWith(opponentMusicKits: v))),
                _switch('Titreşim', 'Sıra sende, okey ve bitişte hafif titreşim', Icons.vibration_rounded, _preferences.vibrationEnabled, (v) => _savePreferences(_preferences.copyWith(vibrationEnabled: v))),
              ],
            ),
          ),
          if (_liveFeatures.radioEnabled) ...[
            const SizedBox(height: 18),
            _panel(
              title: 'OkeyX Radyo',
              subtitle: 'Masada müzik isteyenler için. Ana ekrandaki radyo düğmesinden de açılır.',
              child: _grid(
                minItemWidth: 320,
                children: [
                  _switch('Radyo', 'Açıkken lobi müziği yerine radyo çalar', Icons.radio_rounded, _preferences.radioEnabled, (v) => _savePreferences(_preferences.copyWith(radioEnabled: v))),
                  _volumeControl('Radyo seviyesi', Icons.radio_rounded, _preferences.radioVolume, (v) {
                    setState(() => _preferences = _preferences.copyWith(radioVolume: v));
                    unawaited(GameAudio.setVolumes(radio: v));
                  }, (v) => _savePreferences(_preferences.copyWith(radioVolume: v))),
                  if (_preferences.radioEnabled && _liveFeatures.radioStations.isNotEmpty)
                    _row(
                      icon: Icons.queue_music_rounded,
                      title: 'Kanal',
                      trailing: SizedBox(
                        width: 190,
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<String>(
                            isExpanded: true,
                            dropdownColor: const Color(0xFA160E2D),
                            borderRadius: BorderRadius.circular(14),
                            value: _liveFeatures.radioStations.any((x) => x.id == _preferences.radioStation) ? _preferences.radioStation : _liveFeatures.radioStations.first.id,
                            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: OkeyXColors.cream, fontFamily: OkeyXFonts.sans),
                            items: [for (final x in _liveFeatures.radioStations) DropdownMenuItem(value: x.id, child: Text(x.title, overflow: TextOverflow.ellipsis))],
                            onChanged: (v) {
                              if (v != null) _savePreferences(_preferences.copyWith(radioStation: v));
                            },
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      );

  // ───────────────────────── BİLDİRİMLER ─────────────────────────

  Widget _notificationSection() => _panel(
        title: 'Bildirimler',
        subtitle: 'Telefonuna gelecek hatırlatmalar. İstediğin zaman kapatabilirsin.',
        child: _grid(
          minItemWidth: 320,
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.verified_user_rounded, color: OkeyXColors.gold),
              title: const Text('Telefon izinleri', style: TextStyle(fontWeight: FontWeight.w800)),
              subtitle: const Text('Bildirim, mikrofon ve güncelleme yükleme izinlerini gör / ver'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => unawaited(PermissionsGate.show(context)),
            ),
            _switch('Tüm bildirimler', 'Kapalıyken hiçbir bildirim gelmez', Icons.notifications_active_rounded, _preferences.notificationsEnabled, (v) {
              _savePreferences(_preferences.copyWith(notificationsEnabled: v));
              _pushPrefs({'push': v});
            }),
            if (_preferences.notificationsEnabled) ...[
              _switch('Arkadaşlık', 'Yeni istek ve kabul', Icons.person_add_alt_1_rounded, _pushPref['friend'] ?? true, (v) => _pushPrefs({'friend': v})),
              _switch('Arkadaş masası', 'Arkadaşın masa kurunca, oturunca veya başlatınca', Icons.groups_rounded, _pushPref['friend_table'] ?? true, (v) => _pushPrefs({'friend_table': v})),
              _switch('Masa davetleri', 'Arkadaşın seni masaya çağırınca', Icons.table_bar_rounded, _pushPref['invite'] ?? true, (v) => _pushPrefs({'invite': v})),
              _switch('Etkinlik ve turnuva', 'Yeni etkinlik, çanak ve turnuvalar', Icons.emoji_events_rounded, _pushPref['event'] ?? true, (v) => _pushPrefs({'event': v})),
              _switch('Günlük ödül', 'Ödülün hazır olunca hatırlat', Icons.card_giftcard_rounded, _pushPref['daily'] ?? true, (v) => _pushPrefs({'daily': v})),
              _switch('Hediye ve altın', 'Biri hediye ya da altın gönderince (art arda gelenler tek bildirimde toplanır)', Icons.volunteer_activism_rounded, _pushPref['gift'] ?? true, (v) => _pushPrefs({'gift': v})),
              _switch('Sezon, kulüp ve davet ödülleri', 'Kazandığın ödüller hazır olunca', Icons.military_tech_rounded, _pushPref['reward'] ?? true, (v) => _pushPrefs({'reward': v})),
              _switch('Gece sessiz', 'Etkinlik ve ödül hatırlatmaları 23:00–09:00 arası çalmaz', Icons.nights_stay_rounded, _pushPref['quiet'] ?? true, (v) => _pushPrefs({'quiet': v})),
              _switch('Rahatsız etme', '00:00–09:00 arası destek yanıtı dışında hiçbir bildirim çalmaz', Icons.do_not_disturb_on_rounded, _pushPref['dnd'] ?? false, (v) => _pushPrefs({'dnd': v})),
              _switch('Masada hediye al', 'Kapalıyken kimse sana hediye atamaz', Icons.redeem_rounded, _pushPref['gifts_on'] ?? true, (v) => _pushPrefs({'gifts_on': v})),
              _switch('Hediyeyi yalnız arkadaşlardan al', 'Tanımadıkların hediye yağdıramaz', Icons.shield_rounded, _pushPref['gift_friends_only'] ?? false, (v) => _pushPrefs({'gift_friends_only': v})),
            ],
          ],
        ),
      );

  // ───────────────────────── HESAP ─────────────────────────

  Widget _accountSection() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _panel(
            title: _profile.isGuest ? 'Misafir hesabını güvenceye al' : 'Bağlı hesap',
            subtitle: _profile.isGuest ? 'Google veya e-posta bağladığında bu profil ve ilerleme kaybolmaz.' : 'Oturumun güvenli biçimde saklanıyor.',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_profile.isGuest && widget.remoteConfig.googleEnabled) ...[
                  OkxButton(label: 'GOOGLE HESABINI BAĞLA', icon: Icons.account_circle_rounded, height: 50, expand: true, onTap: _busy ? null : _linkGoogle),
                  const SizedBox(height: 10),
                ],
                if (_profile.isGuest) ...[
                  OkxButton.ghost(label: 'E-POSTA BAĞLA', icon: Icons.mail_rounded, height: 50, expand: true, onTap: _busy ? null : _linkEmail),
                  const SizedBox(height: 10),
                ],
                if (!_profile.isGuest) ...[
                  _row(icon: Icons.verified_user_rounded, iconColor: OkeyXColors.cyan, title: 'Hesap doğrulandı', detail: 'Profilin bu cihazdan bağımsız olarak korunuyor.'),
                  const SizedBox(height: 10),
                ],
                if (_pgsAvailable && !_profile.isGuest) ...[
                  OkxButton.ghost(label: _pgsLinked ? 'PLAY GAMES BAĞLI ✓' : 'PLAY GAMES İLE BAĞLA', icon: Icons.sports_esports_rounded, height: 48, expand: true, onTap: _busy || _pgsLinked ? null : _linkPlayGames),
                  const SizedBox(height: 10),
                ],
                OkxButton.ghost(label: _profile.isGuest ? 'MİSAFİR OTURUMUNDAN ÇIK' : 'OTURUMU KAPAT', icon: Icons.logout_rounded, height: 48, expand: true, onTap: _busy ? null : _signOut),
              ],
            ),
          ),
          const SizedBox(height: 18),
          _panel(
            title: 'Hesap yönetimi',
            subtitle: 'Silme işlemi geri alınamaz. Oyun geçmişi anonim istatistik olarak kalabilir.',
            child: Align(
              alignment: Alignment.centerLeft,
              child: OkxButton(label: 'HESABI KALICI OLARAK SİL', icon: Icons.delete_forever_rounded, style: OkxButtonStyle.red, height: 46, onTap: _busy ? null : _deleteAccount),
            ),
          ),
        ],
      );

  // ───────────────────────── DESTEK VE YASAL ─────────────────────────

  Widget _legalSection() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.onSupportTicket != null) ...[
            _panel(
              title: 'Destek',
              subtitle: 'Satın alma, iade, hesap ya da hata bildirimi için bize yaz.',
              child: Align(
                alignment: Alignment.centerLeft,
                child: OkxButton(label: 'DESTEK / İADE TALEBİ', icon: Icons.support_agent_rounded, height: 46, onTap: _openSupport),
              ),
            ),
            const SizedBox(height: 18),
          ],
          _panel(
            title: 'Uygulama güncellemesi',
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Yüklü sürüm: v${AppConfig.versionName} (derleme ${AppUpdater.currentBuild})', style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 4),
                  Text(AppUpdater.playStore ? 'Güncellemeler Google Play Store üzerinden gelir.' : 'Yeni sürüm çıktığında oyun açılışta sorar. İstersen buradan hemen denetleyebilirsin.', style: const TextStyle(fontSize: 12, color: OkeyXColors.muted)),
                ]),
              ),
              if (!AppUpdater.playStore) ...[
                const SizedBox(width: 12),
                OkxButton(label: 'GÜNCELLEMELERİ DENETLE', icon: Icons.system_update_rounded, height: 44, onTap: () => AppUpdater.checkAndPrompt(context, force: true)),
              ],
            ]),
          ),
          const SizedBox(height: 18),
          _panel(
            title: 'Yasal ve gizlilik',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _legalBlock('KULLANIM KOŞULLARI', 'OkeyX eğlence amaçlı bir 101 Okey oyunudur. Hile, taciz, hesap satışı ve oyun ekonomisini kötüye kullanmak yasaktır. Sanal varlıkların gerçek para değeri yoktur ve nakde çevrilemez.'),
                _legalBlock('GİZLİLİK', 'Oturum, profil, oyun istatistiği ve cihaz tercihleri hizmeti çalıştırmak için işlenir. Parola uygulama veritabanında tutulmaz; kimlik doğrulama Supabase Auth tarafından yönetilir. Hesabını Ayarlar > Hesap ve güvenlik bölümünden silebilirsin.'),
                _legalBlock('SÜRÜM', 'OkeyX v${AppConfig.versionName}'),
                const SizedBox(height: 6),
                // Tam metinler web sitesinde (Google Play de bu adresleri ister).
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final (label, page) in const [
                    ('Gizlilik politikası', 'gizlilik.html'),
                    ('Kullanım koşulları', 'kullanim-kosullari.html'),
                    ('Topluluk kuralları', 'topluluk-kurallari.html'),
                    ('Hesap silme', 'hesap-silme.html'),
                  ])
                    OutlinedButton.icon(
                      onPressed: () => unawaited(launchUrl(Uri.parse('${AppConfig.legalBaseUrl}$page'), mode: LaunchMode.externalApplication)),
                      icon: const Icon(Icons.open_in_new_rounded, size: 16),
                      label: Text(label),
                    ),
                ]),
              ],
            ),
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

  Widget _legalBlock(String title, String body) => Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          OkxLabel(title, color: OkeyXColors.gold),
          const SizedBox(height: 6),
          Text(body, style: const TextStyle(fontSize: 13, color: Color(0xFFD9CBAE), height: 1.5, fontWeight: FontWeight.w500)),
        ]),
      );

  // ───────────────────────── ORTAK PARÇALAR ─────────────────────────

  Widget _panel({required String title, String? subtitle, required Widget child}) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          OkxTitle(title, size: 19, color: const Color(0xFFFFE9B0)),
          if (subtitle != null) ...[
            const SizedBox(height: 4),
            Text(subtitle, style: const TextStyle(color: OkeyXColors.muted, fontSize: 12.5, height: 1.35, fontWeight: FontWeight.w600)),
          ],
          const SizedBox(height: 12),
          child,
        ],
      );

  /// Genişliğe göre 1–4 sütunlu düzen.
  Widget _grid({required double minItemWidth, required List<Widget> children}) => LayoutBuilder(
        builder: (context, c) {
          const gap = 10.0;
          final cols = (c.maxWidth / minItemWidth).floor().clamp(1, 4);
          final w = (c.maxWidth - gap * (cols - 1)) / cols;
          return Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [for (final child in children) SizedBox(width: w, child: child)],
          );
        },
      );

  Widget _row({required IconData icon, required String title, String? detail, Widget? trailing, Color? iconColor, VoidCallback? onTap}) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 62),
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          decoration: BoxDecoration(
            color: const Color(0x40000000),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0x1FE8C478)),
          ),
          child: Row(children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: const Color(0x1AFFD278),
                borderRadius: BorderRadius.circular(11),
                border: Border.all(color: const Color(0x4DE8C478)),
              ),
              child: Icon(icon, size: 19, color: iconColor ?? const Color(0xFFFFD98A)),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: OkeyXColors.cream)),
                if (detail != null) ...[
                  const SizedBox(height: 2),
                  Text(detail, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, color: OkeyXColors.muted, fontWeight: FontWeight.w600, height: 1.25)),
                ],
              ]),
            ),
            if (trailing != null) ...[const SizedBox(width: 10), trailing],
          ]),
        ),
      );

  Widget _switch(String title, String detail, IconData icon, bool value, ValueChanged<bool> onChanged) => _row(
        icon: icon,
        title: title,
        detail: detail,
        onTap: () => onChanged(!value),
        trailing: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          width: 46,
          height: 26,
          padding: const EdgeInsets.all(3),
          alignment: value ? Alignment.centerRight : Alignment.centerLeft,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            gradient: value ? const LinearGradient(colors: [Color(0xFF1F8F5D), Color(0xFF3CCF8E)]) : null,
            color: value ? null : const Color(0x1FFFFFFF),
          ),
          child: Container(
            width: 20,
            height: 20,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: value ? Colors.white : const Color(0xFFA9D9BC),
              boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 3, offset: Offset(0, 1))],
            ),
          ),
        ),
      );

  Widget _segmentRow(String title, String detail, IconData icon, List<String> options, int selected, ValueChanged<int> onChanged) => _row(
        icon: icon,
        title: title,
        detail: detail,
        trailing: Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(color: const Color(0x66000000), borderRadius: BorderRadius.circular(11)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            for (var i = 0; i < options.length; i++)
              GestureDetector(
                onTap: () => onChanged(i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 140),
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    gradient: i == selected ? brassGradient : null,
                  ),
                  child: Text(options[i], style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: i == selected ? okxTextDark : OkeyXColors.muted)),
                ),
              ),
          ]),
        ),
      );

  Widget _volumeControl(String title, IconData icon, double value, ValueChanged<double> onChanged, ValueChanged<double> onChangeEnd) => _row(
        icon: icon,
        title: title,
        trailing: SizedBox(
          width: 170,
          child: Row(children: [
            Expanded(
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(trackHeight: 6, overlayShape: const RoundSliderOverlayShape(overlayRadius: 14)),
                child: Slider(value: value.clamp(0.0, 1.0).toDouble(), min: 0, max: 1, onChanged: onChanged, onChangeEnd: onChangeEnd),
              ),
            ),
            SizedBox(
              width: 34,
              child: Text('${(value * 100).round()}', textAlign: TextAlign.right, style: const TextStyle(fontFamily: OkeyXFonts.number, fontSize: 12.5, color: OkeyXColors.gold)),
            ),
          ]),
        ),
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
