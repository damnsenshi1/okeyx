import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/app_theme.dart';
import '../../core/game_audio.dart';
import '../../core/okx_perf.dart';
import '../../design/okx_assets.dart';
import '../../design/okx_placeholders.dart';
import '../../widgets/okx_ds.dart';
import '../../widgets/okx_kit.dart';
import '../../widgets/vip_plate.dart';

/// Lobi ve üst bar için gerçek hesap verisi (sunucudan gelir; burada sabit
/// değer yoktur).
class OkxLobbyData {
  final String name;
  final String? avatarUrl;
  final int level;
  final double xpProgress;
  final String xpText;
  final String coins;
  final String diamonds;
  final int vipLevel;
  /// Bu sezonun Okey Pass'ı açık mı (VIP seviyesinden ayrıdır).
  final bool passOpen;
  final int notifications;
  final int friendRequests;
  final int villageBadge;
  final int eventBadge;
  final bool radioOn;
  final bool staff;
  final String? chatPreview;
  final int dmUnread;
  /// Takılı avatar çerçevesi (kozmetik kimliği) ve günlük çark hazır mı.
  final String? frameId;
  /// Takılı avatar kozmetiği (masadakiyle aynı görünsün).
  final String? avatarId;
  final bool wheelReady;
  /// Bugünkü bedava kupa bileti alınmadı.
  final bool cupReady;
  const OkxLobbyData({
    required this.name,
    this.avatarUrl,
    required this.level,
    required this.xpProgress,
    required this.xpText,
    required this.coins,
    required this.diamonds,
    this.vipLevel = 0,
    this.passOpen = false,
    this.notifications = 0,
    this.friendRequests = 0,
    this.villageBadge = 0,
    this.eventBadge = 0,
    this.radioOn = false,
    this.staff = false,
    this.chatPreview,
    this.dmUnread = 0,
    this.frameId,
    this.avatarId,
    this.wheelReady = false,
    this.cupReady = false,
  });
}

/// Lobi eylemleri: her düğme mevcut bir akışa bağlanır.
class OkxLobbyActions {
  final VoidCallback onProfile;
  final VoidCallback onStore;
  final VoidCallback onGift;
  final VoidCallback onNotifications;
  final VoidCallback onRadio;
  final VoidCallback onSettings;
  final VoidCallback? onOperations;
  final VoidCallback onRanking;
  final VoidCallback onVip;
  final VoidCallback? onPass;
  final VoidCallback onTasks;
  final VoidCallback onEvents;
  final VoidCallback onClub;
  final VoidCallback onPlay101;
  final VoidCallback onPlayKlasik;
  final VoidCallback onSlot;
  final VoidCallback onScratch;
  final VoidCallback onVillage;
  final VoidCallback onPrivateTables;
  final VoidCallback onCreateRoom;
  final VoidCallback onFindRoom;
  final VoidCallback onHome;
  final VoidCallback onFriends;
  final VoidCallback onMessages;
  final VoidCallback onChat;
  final VoidCallback? onSearch;
  final VoidCallback? onInvite;
  final VoidCallback? onWheel;
  /// Oyun Merkezi (Hipodrom, Okey Drop, Kasa Kulesi, Sirk, Taş Tahmin...).
  final VoidCallback? onGameCenter;

  /// Boğaz Kupası (biletli turnuva).
  final VoidCallback? onCup;
  const OkxLobbyActions({
    required this.onProfile,
    required this.onStore,
    required this.onGift,
    required this.onNotifications,
    required this.onRadio,
    required this.onSettings,
    this.onOperations,
    required this.onRanking,
    required this.onVip,
    this.onPass,
    required this.onTasks,
    required this.onEvents,
    required this.onClub,
    required this.onPlay101,
    required this.onPlayKlasik,
    required this.onSlot,
    required this.onScratch,
    required this.onVillage,
    required this.onPrivateTables,
    required this.onCreateRoom,
    required this.onFindRoom,
    required this.onHome,
    required this.onFriends,
    required this.onMessages,
    required this.onChat,
    this.onSearch,
    this.onInvite,
    this.onWheel,
    this.onGameCenter,
    this.onCup,
  });
}

/// Ortak üst bar: logo, avatar + seviye + XP, altın, elmas, ikonlar.
class OkxTopBar extends StatelessWidget {
  final OkxLobbyData data;
  final OkxLobbyActions actions;
  final bool compact;
  final GlobalKey? coinKey;
  const OkxTopBar({super.key, required this.data, required this.actions, this.compact = false, this.coinKey});

  @override
  Widget build(BuildContext context) {
    final h = compact ? 52.0 : 60.0;
    final iconSize = compact ? 38.0 : 44.0;
    return SizedBox(
      height: h,
      child: LayoutBuilder(builder: (context, c) {
        final narrow = c.maxWidth < 820;
        return Row(
          children: [
            OkxArt(OkxAssetIndex.has(OkxAssets.logoRoyal) ? OkxAssets.logoRoyal : OkxAssets.logo, height: h * .86, placeholder: const Text('OKEYX', style: OkxText.display)),
            SizedBox(width: narrow ? 6 : 12),
            Flexible(
              flex: 5,
              child: OkxPressable(
                onTap: actions.onProfile,
                semanticLabel: 'Profilim',
                pressedScale: .97,
                child: _ProfileBlock(data: data, height: h, narrow: narrow, onVip: actions.onVip, onPass: actions.onPass),
              ),
            ),
            const Spacer(),
            OkxBalance(icon: OkxIcon.coin, value: data.coins, onPlus: actions.onStore, iconKey: coinKey),
            SizedBox(width: narrow ? 5 : 8),
            OkxBalance(icon: OkxIcon.gem, value: data.diamonds, onPlus: actions.onStore),
            SizedBox(width: narrow ? 6 : 12),
            OkxRoundIconButton(icon: OkxIcon.gift, size: iconSize, onTap: actions.onGift, dot: data.eventBadge > 0, tooltip: 'Hediye'),
            const SizedBox(width: 6),
            OkxRoundIconButton(icon: OkxIcon.bell, size: iconSize, onTap: actions.onNotifications, badge: data.notifications, tooltip: 'Bildirimler'),
            if (!narrow) ...[
              const SizedBox(width: 6),
              OkxRoundIconButton(
                icon: OkxIcon.radio,
                size: iconSize,
                onTap: actions.onRadio,
                tooltip: 'Radyo',
                child: Icon(data.radioOn ? Icons.graphic_eq_rounded : Icons.radio_rounded, size: iconSize * .5, color: data.radioOn ? OkeyXColors.mint : const Color(0xFFFFD45A)),
              ),
            ],
            if (actions.onOperations != null) ...[
              const SizedBox(width: 6),
              OkxRoundIconButton(icon: OkxIcon.settings, size: iconSize, onTap: actions.onOperations, tooltip: 'Operasyon', child: Icon(Icons.admin_panel_settings_rounded, size: iconSize * .5, color: const Color(0xFFFFD45A))),
            ],
            const SizedBox(width: 6),
            OkxRoundIconButton(icon: OkxIcon.settings, size: iconSize, onTap: actions.onSettings, tooltip: 'Ayarlar'),
          ],
        );
      }),
    );
  }
}

class _ProfileBlock extends StatelessWidget {
  final OkxLobbyData data;
  final double height;
  final bool narrow;
  final VoidCallback onVip;
  final VoidCallback? onPass;
  const _ProfileBlock({required this.data, required this.height, required this.narrow, required this.onVip, this.onPass});

  @override
  Widget build(BuildContext context) {
    final avatar = height * .78;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: avatar + 6,
          height: height,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              if (data.vipLevel > 0)
                Positioned(
                  left: -(avatar + 6) * .17,
                  top: (height - (avatar + 6) * 1.34) / 2,
                  child: VipAura(level: data.vipLevel, size: (avatar + 6) * 1.34),
                ),
              Container(
                width: avatar + 6,
                height: avatar + 6,
                decoration: const BoxDecoration(shape: BoxShape.circle, gradient: okxGoldRim, boxShadow: OkxShadows.soft),
                padding: const EdgeInsets.all(3),
                child: ClipOval(child: OkxAvatar(name: data.name, imageUrl: data.avatarUrl, avatarId: data.avatarId, size: okxFrameStyle(data.frameId) == null ? avatar : math.min(avatar, (avatar + 6) * 1.6 / okxFrameStyle(data.frameId)!.scale - 6))),
              ),
              // Takılı kozmetik çerçeve (ortası şeffaf görsel)
              if (okxFrameStyle(data.frameId) != null)
                Positioned(
                  // Çerçeve avatarın merkezine oturur; boşluğu avatarı kapatmaz.
                  left: -(avatar + 6) * .3,
                  top: (height - (avatar + 6) * 1.6) / 2,
                  width: (avatar + 6) * 1.6,
                  height: (avatar + 6) * 1.6,
                  child: IgnorePointer(child: okxFrameOverlay(data.frameId)),
                ),
              if (data.vipLevel > 0)
                Positioned(
                  bottom: -5,
                  child: Semantics(
                    button: true,
                    label: 'VIP ekranını aç',
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: onVip,
                      child: Padding(padding: const EdgeInsets.only(top: 8), child: VipPlate(level: data.vipLevel, height: narrow ? 15 : 17, shine: true)),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(mainAxisSize: MainAxisSize.min, children: [
                Flexible(child: Text(data.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: OkxText.title.copyWith(fontSize: narrow ? 14 : 16, fontStyle: FontStyle.italic))),
                const SizedBox(width: 6),
                OkxLevelBadge(level: data.level, size: height * .5),
                const SizedBox(width: 2),
                OkxRankBadge(tier: OkxRankBadge.tierForLevel(data.level), size: height * .46),
              ]),
              const SizedBox(height: 3),
              Row(mainAxisSize: MainAxisSize.min, children: [
                if (data.passOpen)
                  Semantics(
                    button: true,
                    label: 'Okey Pass ekranını aç',
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: onPass,
                      child: Padding(padding: const EdgeInsets.fromLTRB(0, 2, 6, 2), child: VipPlate.pass(height: narrow ? 14 : 15, shine: true)),
                    ),
                  ),
                Text('Lv ${data.level}', style: OkxText.label.copyWith(fontSize: 11)),
                const SizedBox(width: 6),
                Flexible(child: SizedBox(width: narrow ? 64 : 112, child: OkxXpBar(value: data.xpProgress, height: 9))),
                // Plaka varken puan yazısı sığmayıp '247…' diye kesiliyordu.
                if (!narrow && !data.passOpen) ...[
                  const SizedBox(width: 6),
                  Flexible(child: Text(data.xpText, maxLines: 1, overflow: TextOverflow.ellipsis, style: OkxText.subtitle.copyWith(fontSize: 9.5))),
                ],
              ]),
            ],
          ),
        ),
      ],
    );
  }
}

/// Mor seviye rozeti; sayı her zaman gerçek seviyeden yazılır.
class OkxLevelBadge extends StatelessWidget {
  final int level;
  final double size;
  const OkxLevelBadge({super.key, required this.level, this.size = 30});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size * 1.08,
      height: size,
      child: Stack(alignment: Alignment.center, children: [
        Positioned.fill(child: OkxArt(OkxAssets.levelBadge, placeholder: const SizedBox.shrink())),
        // Resimdeki sayının üstünü örten mor disk + gerçek seviye.
        Container(
          width: size * .62,
          height: size * .62,
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(center: Alignment(-.2, -.4), colors: [Color(0xFFB07BFF), Color(0xFF6A2BD8), Color(0xFF3B1180)]),
          ),
          alignment: Alignment.center,
          child: FittedBox(
            child: Padding(
              padding: const EdgeInsets.all(2),
              child: Text('$level', style: const TextStyle(fontFamily: OkeyXFonts.number, color: Colors.white, fontSize: 16, shadows: [Shadow(color: Color(0x99000000), offset: Offset(0, 1))])),
            ),
          ),
        ),
      ]),
    );
  }
}

/// OKEYX ana lobi. Tam ekran: Boğaz manzarası, karakter, yan menü, iki oyun
/// kartı, dört özellik kartı ve alt gezinme.
class OkxLobbyHome extends StatefulWidget {
  final OkxLobbyData data;
  final OkxLobbyActions actions;
  final GlobalKey? coinKey;
  final int openRooms;
  const OkxLobbyHome({super.key, required this.data, required this.actions, this.coinKey, this.openRooms = 0});

  @override
  State<OkxLobbyHome> createState() => _OkxLobbyHomeState();
}

class _OkxLobbyHomeState extends State<OkxLobbyHome> with TickerProviderStateMixin {
  // Uygulama açılışında bir kez sinematik giriş (1,9 sn); lobiye geri dönüşlerde kısa.
  static bool _cinematicShown = false;
  late final bool _cinematic = !_cinematicShown;
  late final AnimationController _intro = AnimationController(vsync: this, duration: Duration(milliseconds: _cinematic ? 1900 : 520));
  // Ortam hareketi: arka plan nefesi, karakterin nefesi, uçuşan yapraklar, su ışıltısı.
  late final AnimationController _amb = AnimationController(vsync: this, duration: const Duration(seconds: 9));

  @override
  void initState() {
    super.initState();
    _cinematicShown = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (okxReduceMotion(context)) {
        _intro.value = 1;
      } else {
        if (_cinematic) GameAudio.sfx('lobby_whoosh', volume: .5);
        _intro.forward();
        if (!OkxPerf.low) {
          _amb.repeat();
          OkxPerf.onLow(_stopAmbient);
          OkxPerf.watch();
        }
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    for (final p in [OkxAssets.lobbyBackground, OkxAssets.lobbyCharacter, OkxAssets.card101, OkxAssets.cardKlasik]) {
      if (OkxAssetIndex.has(p)) precacheImage(AssetImage(p), context).catchError((_) {});
    }
  }

  void _stopAmbient() {
    if (mounted) _amb.stop();
  }

  @override
  void dispose() {
    OkxPerf.removeListener(_stopAmbient);
    _intro.dispose();
    _amb.dispose();
    super.dispose();
  }

  Widget _enter(Widget child, double from, {Offset offset = const Offset(0, .04), bool bounce = false}) => AnimatedBuilder(
        animation: _intro,
        child: child,
        builder: (context, child) {
          final raw = ((_intro.value - from) / (1 - from) * (_cinematic ? 1.6 : 1)).clamp(0.0, 1.0);
          final t = (bounce ? Curves.easeOutBack : Curves.easeOutCubic).transform(raw);
          return Opacity(opacity: raw, child: FractionalTranslation(translation: offset * (1 - t), child: child));
        },
      );

  @override
  Widget build(BuildContext context) {
    final d = widget.data;
    final a = widget.actions;
    final pad = MediaQuery.paddingOf(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        // Arka plan sahnesi: girişte yavaşça yaklaşır (Ken Burns), sonra hafifçe nefes alır.
        AnimatedBuilder(
          animation: _intro,
          builder: (context, child) {
            // Yalnız girişte yaklaşır; sürekli ölçekleme tüm ekranı her karede yeniden
            // çizdirdiği için zayıf cihazları yoruyordu.
            final zoom = _cinematic ? 1.12 - .12 * Curves.easeOutCubic.transform(_intro.value) : 1.0;
            return Transform.scale(scale: zoom, alignment: const Alignment(.2, .1), child: child);
          },
          child: OkxArt(OkxAssets.lobbyBackground, fit: BoxFit.cover, quality: FilterQuality.low, placeholder: const DecoratedBox(decoration: okeyXBackdrop)),
        ),
        // Su ışıltısı ve uçuşan çiçek yaprakları
        IgnorePointer(child: RepaintBoundary(child: CustomPaint(painter: _AmbientPainter(_amb)))),
        const IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xA60B051D), Color(0x100B051D), Color(0x000B051D), Color(0xCC0B051D)],
                stops: [0, .22, .6, 1],
              ),
            ),
          ),
        ),
        LayoutBuilder(builder: (context, c) {
          final w = c.maxWidth, h = c.maxHeight;
          final compact = h < 430 || w < 820;
          final left = math.max(pad.left, 10.0);
          final right = math.max(pad.right, 10.0);
          final topH = compact ? 52.0 : 60.0;
          final navH = compact ? 54.0 : 62.0;
          final top = math.max(pad.top, 6.0);
          final bottom = math.max(pad.bottom, 6.0);
          final sideW = compact ? 66.0 : 78.0;
          final bodyTop = top + topH + 8;
          final bodyBottom = h - bottom - navH - 18;
          final bodyH = math.max(120.0, bodyBottom - bodyTop);
          final rightW = (w * .24).clamp(170.0, 300.0);
          // Ortadaki iki kart: kalan alana ve yüksekliğe sığacak boyda.
          // 4:3 gibi dar oranlarda karakter payı küçülür, kartlar büyür.
          final aspect = w / math.max(1.0, h);
          final centerLeft = left + sideW + w * (aspect < 1.65 ? .05 : aspect < 1.95 ? .11 : .17);
          final centerRight = w - right - rightW - 14;
          final centerW = math.max(220.0, centerRight - centerLeft);
          final cardH = math.min(bodyH, (centerW - 14) / 2 / .94);
          final cardW = cardH * .94;
          final cardsW = cardW * 2 + 14;
          final cardsX = centerRight - cardsW;
          final charH = h * .9;
          return Stack(
            children: [
              // Karakter (yan menünün arkasında, sol altta)
              Positioned(
                left: left + sideW * .35,
                bottom: 0,
                height: charH,
                width: charH * .58,
                child: IgnorePointer(
                  child: _enter(
                    RepaintBoundary(child: AnimatedBuilder(
                      animation: _amb,
                      builder: (context, child) {
                        final b = math.sin(_amb.value * math.pi * 2 * 3); // ~3 sn'de bir nefes
                        return Transform(
                          alignment: Alignment.bottomCenter,
                          transform: Matrix4.identity()..scale(1 + .004 * b, 1 + .008 * b)..rotateZ(.004 * math.sin(_amb.value * math.pi * 2)),
                          child: child,
                        );
                      },
                      child: OkxArt(OkxAssets.lobbyCharacter, fit: BoxFit.contain, alignment: Alignment.bottomLeft, placeholder: OkxPlaceholders.character()),
                    )),
                    0,
                    offset: const Offset(-.25, 0),
                  ),
                ),
              ),
              Positioned(left: left, right: right, top: top, height: topH, child: _enter(OkxTopBar(data: d, actions: a, compact: compact, coinKey: widget.coinKey), 0, offset: const Offset(0, -.3))),
              Positioned(
                left: left,
                top: bodyTop,
                width: sideW,
                height: math.min(bodyH, compact ? 300.0 : 380.0),
                child: _enter(
                  OkxSideMenu(width: sideW, items: [
                    OkxNavItem(icon: OkxIcon.ranking, label: 'Sıralama', onTap: a.onRanking),
                    OkxNavItem(icon: OkxIcon.vip, label: 'VIP', onTap: a.onVip),
                    OkxNavItem(icon: OkxIcon.tasks, label: 'Görevler', onTap: a.onTasks, badge: d.eventBadge),
                    OkxNavItem(icon: OkxIcon.events, label: 'Etkinlik', onTap: a.onEvents),
                    OkxNavItem(icon: OkxIcon.club, label: 'Kulüp', onTap: a.onClub),
                  ]),
                  .1,
                  offset: const Offset(-.3, 0),
                ),
              ),
              // Oyun kartları
              Positioned(
                left: cardsX,
                top: bodyTop + (bodyH - cardH) / 2,
                width: cardsW,
                height: cardH,
                child: _enter(
                  Row(children: [
                    SizedBox(width: cardW, child: _ModeCard(art: OkxAssets.card101, title: '101 Okey', tone: OkxCardTone.ruby, tiles: const [(1, 0), (0, 2), (1, 0)], onTap: a.onPlay101, rooms: widget.openRooms)),
                    const SizedBox(width: 14),
                    SizedBox(width: cardW, child: _ModeCard(art: OkxAssets.cardKlasik, title: 'Klasik Okey', tone: OkxCardTone.emerald, tiles: const [(7, 3), (11, 0), (12, 3)], onTap: a.onPlayKlasik, button: (.152, .769, .830, .933))),
                  ]),
                  .2,
                  offset: const Offset(0, .25),
                  bounce: true,
                ),
              ),
              // Özellik kartları
              Positioned(
                right: right,
                top: bodyTop,
                width: rightW,
                height: bodyH,
                child: _enter(
                  Column(children: [
                    for (final (i, card) in [
                      OkxFeatureCard(title: 'Slot', art: OkxAssets.cardSlot, artPlaceholder: OkxPlaceholders.slot(), tone: OkxCardTone.violet, onTap: a.onSlot),
                      OkxFeatureCard(title: 'Kazı\nKazan', art: OkxAssets.cardScratch, artPlaceholder: OkxPlaceholders.scratch(), tone: OkxCardTone.violet, onTap: a.onScratch),
                      OkxFeatureCard(title: 'Eğlence\nKöyü', art: OkxAssets.cardVillage, artPlaceholder: OkxPlaceholders.village(), tone: OkxCardTone.teal, onTap: a.onVillage, badge: d.villageBadge),
                      // Diğer şans oyunlarının hepsi tek yerde (kayan liste yerine).
                      OkxFeatureCard(
                        title: 'Oyun\nMerkezi',
                        art: OkxAssets.tileGuess,
                        artPlaceholder: const Icon(Icons.casino_rounded, color: Color(0xFFFFD45A), size: 44),
                        tone: OkxCardTone.violet,
                        onTap: a.onGameCenter ?? a.onPrivateTables,
                      ),
                    ].indexed) ...[
                      if (i > 0) const SizedBox(height: 8),
                      Expanded(child: card),
                    ],
                  ]),
                  .3,
                  offset: const Offset(.6, 0),
                  bounce: true,
                ),
              ),
              // Boğaz Kupası: hızlı erişim sırasının hemen üstünde.
              if (a.onCup != null)
                Positioned(
                  left: left + sideW + 10,
                  bottom: bottom + navH + 14 + (compact ? 62 : 70),
                  child: _enter(
                    Column(mainAxisSize: MainAxisSize.min, children: [
                      OkxRoundIconButton(
                        icon: OkxIcon.trophy,
                        size: compact ? 50 : 60,
                        onTap: a.onCup,
                        dot: d.cupReady,
                        tooltip: 'Boğaz Kupası',
                        child: Image.asset('assets/okx/road/cup.webp', height: compact ? 37 : 45, cacheHeight: 150),
                      ),
                      const SizedBox(height: 1),
                      const Text('Kupa', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w900, color: Color(0xFFFFE3A0), shadows: [Shadow(color: Color(0xCC000000), blurRadius: 3, offset: Offset(0, 1))])),
                    ]),
                    .4,
                  ),
                ),
              // Hızlı erişim: oyuncu ara, davet, günlük çark (alt gezinmenin üstünde)
              if (a.onSearch != null || a.onInvite != null || a.onWheel != null)
                Positioned(
                  left: left + sideW + 10,
                  bottom: bottom + navH + 14,
                  child: _enter(
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      if (a.onSearch != null) _QuickAction(icon: OkxIcon.search, label: 'Ara', onTap: a.onSearch!, size: compact ? 38 : 44),
                      if (a.onInvite != null) _QuickAction(icon: OkxIcon.invite, label: 'Davet', onTap: a.onInvite!, size: compact ? 38 : 44),
                      if (a.onWheel != null) _QuickAction(icon: OkxIcon.wheel, label: 'Çark', onTap: a.onWheel!, size: compact ? 38 : 44, dot: d.wheelReady),
                    ]),
                    .4,
                  ),
                ),
              // Sohbet balonu (sol alt)
              if (d.chatPreview != null && w >= 760)
                Positioned(
                  left: left,
                  bottom: bottom + 6,
                  width: math.min(w * .26, 320),
                  child: _enter(_ChatBubble(text: d.chatPreview!, onTap: a.onChat), .4),
                ),
              // Alt gezinme
              Positioned(
                left: d.chatPreview != null && w >= 760 ? left + math.min(w * .26, 320) + 10 : left + sideW + 10,
                right: right,
                bottom: bottom,
                child: _enter(
                  OkxBottomNav(height: navH, items: [
                    OkxNavItem(icon: OkxIcon.createRoom, label: 'Oda Kur', onTap: a.onCreateRoom),
                    OkxNavItem(icon: OkxIcon.findRoom, label: 'Oda Bul', onTap: a.onFindRoom),
                    OkxNavItem(icon: OkxIcon.home, label: 'Ana Sayfa', onTap: a.onHome, selected: true, highlight: true),
                    OkxNavItem(icon: OkxIcon.friends, label: 'Arkadaşlar', onTap: a.onFriends, badge: d.friendRequests),
                    OkxNavItem(icon: OkxIcon.messages, label: 'Mesaj', onTap: a.onMessages, badge: d.dmUnread),
                    OkxNavItem(icon: OkxIcon.market, label: 'Market', onTap: a.onStore),
                  ]),
                  .35,
                  offset: const Offset(0, .4),
                ),
              ),
            ],
          );
        }),
      ],
    );
  }
}

class _ModeCard extends StatelessWidget {
  final String art;
  final String title;
  final List<Color> tone;
  final List<(int, int)> tiles;
  final VoidCallback onTap;
  final int rooms;
  /// Resimdeki OYNA düğmesinin yeri (sol, üst, sağ, alt; 0..1). Gerçek düğme tam üstüne oturur.
  final (double, double, double, double) button;
  const _ModeCard({required this.art, required this.title, required this.tone, required this.tiles, required this.onTap, this.rooms = 0, this.button = (.14, .76, .84, .92)});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final w = c.maxWidth, h = c.maxHeight;
      final hasArt = OkxAssetIndex.has(art);
      return OkxPressable(
        onTap: onTap,
        pressedScale: .97,
        semanticLabel: '$title oyna',
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: hasArt
                  ? DecoratedBox(
                      decoration: BoxDecoration(borderRadius: BorderRadius.circular(w * .08), boxShadow: [...OkxShadows.card, BoxShadow(color: tone.first.withValues(alpha: .45), blurRadius: 30, spreadRadius: -6)]),
                      child: OkxArt(art, fit: BoxFit.fill, placeholder: const SizedBox.shrink()),
                    )
                  : OkxGameCard(
                      tone: tone,
                      glow: true,
                      child: Column(children: [
                        const Spacer(),
                        Text(title.replaceFirst(' ', '\n'), textAlign: TextAlign.center, style: OkxText.display.copyWith(fontSize: h * .13)),
                        const Spacer(),
                        _TileFan(tiles: tiles, height: h * .26),
                        SizedBox(height: h * .22),
                      ]),
                    ),
            ),
            // Gerçek OYNA düğmesi (resimdeki düğmenin tam üstünde)
            Positioned(
              left: w * (hasArt ? button.$1 - .005 : .13),
              right: w * (1 - (hasArt ? button.$3 + .005 : .87)),
              top: h * (hasArt ? button.$2 - .005 : .755),
              height: h * ((hasArt ? button.$4 - button.$2 : .16) + .01),
              child: OkxPlayButton(label: 'Oyna', height: h * ((hasArt ? button.$4 - button.$2 : .16) + .01), onTap: onTap),
            ),
            if (rooms > 0)
              Positioned(
                top: h * .03,
                right: w * .05,
                child: OkxPill(
                  padding: const EdgeInsets.fromLTRB(7, 2, 8, 2),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Container(width: 7, height: 7, decoration: const BoxDecoration(shape: BoxShape.circle, color: OkeyXColors.mint)),
                    const SizedBox(width: 4),
                    Text('$rooms masa', style: OkxText.label.copyWith(fontSize: 10)),
                  ]),
                ),
              ),
          ],
        ),
      );
    });
  }
}

/// Yer tutucu kartlarda yelpaze taşlar (gerçek taş görünümüyle).
class _TileFan extends StatelessWidget {
  final List<(int, int)> tiles;
  final double height;
  const _TileFan({required this.tiles, required this.height});

  static const _colors = [OkeyXColors.tileRed, OkeyXColors.tileYellow, OkeyXColors.tileBlack, OkeyXColors.tileBlue];

  @override
  Widget build(BuildContext context) {
    final tw = height * .72;
    return SizedBox(
      height: height,
      width: tw * 3.1,
      child: Stack(alignment: Alignment.center, children: [
        for (final (i, t) in tiles.indexed)
          Positioned(
            left: i * tw * 1.02,
            child: Transform.rotate(
              angle: (i - 1) * .14,
              child: Container(
                width: tw,
                height: height,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(tw * .14),
                  gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFFFBF0), Color(0xFFF1E3C6)]),
                  boxShadow: OkxShadows.soft,
                ),
                alignment: Alignment.center,
                child: Text('${t.$1}', style: TextStyle(fontFamily: OkeyXFonts.number, fontSize: height * .5, color: _colors[t.$2 % 4])),
              ),
            ),
          ),
      ]),
    );
  }
}

class _ChatBubble extends StatelessWidget {
  final String text;
  final VoidCallback onTap;
  const _ChatBubble({required this.text, required this.onTap});

  @override
  Widget build(BuildContext context) => OkxPressable(
        onTap: onTap,
        pressedScale: .98,
        semanticLabel: 'Sohbet',
        child: OkxPill(
          padding: const EdgeInsets.fromLTRB(6, 6, 12, 6),
          child: Row(children: [
            const OkxIconView(OkxIcon.chat, size: 30),
            const SizedBox(width: 8),
            Expanded(child: Text(text, maxLines: 2, overflow: TextOverflow.ellipsis, style: OkxText.body.copyWith(fontSize: 12, color: OkeyXColors.cream))),
          ]),
        ),
      );
}

/// Lobideki küçük yuvarlak hızlı erişim düğmesi (ikon + alt yazı).
class _QuickAction extends StatelessWidget {
  final OkxIcon icon;
  final String label;
  final VoidCallback onTap;
  final double size;
  final bool dot;
  const _QuickAction({required this.icon, required this.label, required this.onTap, this.size = 44, this.dot = false});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(right: 6),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          OkxRoundIconButton(icon: icon, size: size, onTap: onTap, dot: dot, tooltip: label),
          const SizedBox(height: 1),
          Text(label, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, color: OkeyXColors.cream, shadows: [Shadow(color: Color(0xCC000000), blurRadius: 3, offset: Offset(0, 1))])),
        ]),
      );
}

/// Lobi ortamı: Boğaz suyunda kayan ışık çizgileri ve yavaşça süzülen erguvan yaprakları.
class _AmbientPainter extends CustomPainter {
  _AmbientPainter(this.anim) : super(repaint: anim);
  final Animation<double> anim;
  static final _petals = List.generate(16, (i) {
    final r = math.Random(i * 7 + 3);
    return (r.nextDouble(), r.nextDouble(), .4 + r.nextDouble() * .8, r.nextDouble() * math.pi * 2, 3.0 + r.nextDouble() * 4);
  });
  @override
  void paint(Canvas canvas, Size size) {
    final t = anim.value;
    // Su ışıltısı (alt üçte birlik bölgede yatay parlak çizgiler)
    final glint = Paint()..strokeCap = StrokeCap.round;
    for (var i = 0; i < 18; i++) {
      final r = math.Random(i * 13);
      final y = size.height * (.62 + r.nextDouble() * .22);
      final x = (r.nextDouble() * size.width + t * size.width * (.08 + r.nextDouble() * .1)) % size.width;
      final a = (math.sin((t * 4 + r.nextDouble()) * math.pi * 2) + 1) / 2;
      glint
        ..strokeWidth = 1.2 + r.nextDouble() * 1.4
        ..color = Color.fromRGBO(255, 214, 150, .10 + .22 * a);
      canvas.drawLine(Offset(x, y), Offset(x + 14 + r.nextDouble() * 26, y), glint);
    }
    // Erguvan yaprakları
    for (final p in _petals) {
      final fall = (p.$2 + t * p.$3) % 1.0;
      final x = (p.$1 * size.width + math.sin(t * math.pi * 2 * 2 + p.$4) * 30) % size.width;
      final y = -20 + fall * (size.height + 40);
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(t * math.pi * 4 + p.$4);
      canvas.drawOval(Rect.fromCenter(center: Offset.zero, width: p.$5 * 2.2, height: p.$5), Paint()..color = const Color(0xCCFF7FC0));
      canvas.restore();
    }
  }
  @override
  bool shouldRepaint(_AmbientPainter old) => false;
}
