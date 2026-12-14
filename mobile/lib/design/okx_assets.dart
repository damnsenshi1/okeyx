import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// OKEYX merkezi görsel kayıt defteri.
///
/// Ekranlar görsel yolunu ASLA kendileri yazmaz; buradaki sabitleri kullanır.
/// Gerçek görsel geldiğinde aynı adla `assets/okx/...` klasörüne koymak
/// yeterlidir, kod değişmez. Dosya henüz yoksa [OkxArt] çizimli yer tutucuyu
/// gösterir (hata vermez, log kirletmez).
///
/// Dosya listesi ve üretim komutları: `mobile/assets/okx/GORSELLER.md`.
abstract final class OkxAssets {
  // Lobi
  static const lobbyBackground = 'assets/okx/lobby/background.webp';
  static const lobbyCharacter = 'assets/okx/lobby/character.webp';

  // Oyun modu kartları (arka plan resmi; yazı ve taşlar Flutter ile çizilir)
  static const card101 = 'assets/okx/cards/mode_101.webp';
  static const cardKlasik = 'assets/okx/cards/mode_klasik.webp';
  static const cardSlot = 'assets/okx/cards/slot.webp';
  static const cardScratch = 'assets/okx/cards/scratch.webp';
  static const cardVillage = 'assets/okx/cards/village.webp';
  static const cardPrivate = 'assets/okx/cards/private_tables.webp';

  // Ekran arka planları (genel)
  static const screenBackground = 'assets/okx/backgrounds/screen.webp';
  static const authBackground = 'assets/okx/backgrounds/auth.webp';

  // Mevcut (eski klasörlerdeki) görseller de buradan anılır.
  static const logo = 'assets/brand/okeyx_logo.webp';
  static const studioLogo = 'assets/brand/senshilabs_logo.webp';
  static const crown = 'assets/slot/sym_crown.webp';
  static const seven = 'assets/slot/sym_seven.webp';
  static const star = 'assets/slot/sym_star.webp';
  static const diamond = 'assets/slot/sym_diamond.webp';
  static const bezel = 'assets/ui/bezel.webp';

  // Arayüz süsleri
  static const levelBadge = 'assets/okx/ui/level_badge.webp';
  static const vipBadge = 'assets/okx/ui/vip_badge.webp';

  // Royal Night (20.12) — referans ve varlık sayfasından kesilenler
  static const logoRoyal = 'assets/okx/ui/logo_royal.webp';
  static const sq101 = 'assets/okx/cards/sq_101.webp';
  static const sqKlasik = 'assets/okx/cards/sq_klasik.webp';
  static const sqVip = 'assets/okx/cards/sq_vip.webp';
  static const sqSlot = 'assets/okx/cards/sq_slot.webp';
  static const sqScratch = 'assets/okx/cards/sq_scratch.webp';
  static const sqVillage = 'assets/okx/cards/sq_village.webp';
  static const sqPrivate = 'assets/okx/cards/sq_private.webp';
  static const tileGuess = 'assets/okx/cards/tile_guess.webp';
  static const slotTile = 'assets/okx/cards/slot_tile.webp';
  static const villageTile = 'assets/okx/cards/village_tile.webp';
  static const slotMachine = 'assets/okx/slot/machine_empty.webp';
  static const scratchTicket = 'assets/okx/scratch/ticket.webp';
  static const tablePreview = 'assets/okx/table/preview.webp';
  static const tableIcon = 'assets/okx/table/table_icon.webp';
  static const rack = 'assets/okx/table/rack.webp';
  static const ribbon = 'assets/okx/ui/ribbon.webp';
  static const starArt = 'assets/okx/ui/star.webp';
  static const laurel = 'assets/okx/ui/laurel.webp';
  static const trophyArt = 'assets/okx/ui/trophy.webp';
  static const chest = 'assets/okx/ui/chest.webp';
  static const chestOpen = 'assets/okx/ui/chest_open.webp';
  static const coinsPile = 'assets/okx/ui/coins_pile.webp';
  static const gemsPile = 'assets/okx/ui/gems_pile.webp';
  static const giftArt = 'assets/okx/ui/gift.webp';
  static const wheelArt = 'assets/okx/ui/wheel.webp';

  /// Rütbe rozetleri: 0 bronz … 4 elmas.
  static const ranks = [
    'assets/okx/ui/rank_bronze.webp',
    'assets/okx/ui/rank_silver.webp',
    'assets/okx/ui/rank_gold.webp',
    'assets/okx/ui/rank_purple.webp',
    'assets/okx/ui/rank_diamond.webp',
  ];

  /// Avatar çerçeveleri (ortası şeffaf).
  static const frameGold = 'assets/okx/frames/gold.webp';
  static const frameSilver = 'assets/okx/frames/silver.webp';
  static const framePurple = 'assets/okx/frames/purple.webp';
  static const frameFire = 'assets/okx/frames/fire.webp';

  static String icon(OkxIcon i) => 'assets/okx/icons/${i.file}.webp';
}

/// Ortak 3D ikon ailesi. Her ikonun bir dosya adı ve görsel gelene kadar
/// kullanılacak yedek simgesi vardır.
enum OkxIcon {
  ranking('ranking', Icons.emoji_events_rounded),
  vip('vip', Icons.workspace_premium_rounded),
  tasks('tasks', Icons.event_available_rounded),
  events('events', Icons.card_giftcard_rounded),
  club('club', Icons.shield_rounded),
  createRoom('create_room', Icons.group_add_rounded),
  findRoom('find_room', Icons.search_rounded),
  home('home', Icons.home_rounded),
  friends('friends', Icons.people_alt_rounded),
  messages('messages', Icons.mail_rounded),
  market('market', Icons.shopping_cart_rounded),
  gift('gift', Icons.redeem_rounded),
  wheel('wheel', Icons.casino_rounded),
  bell('bell', Icons.notifications_rounded),
  settings('settings', Icons.settings_rounded),
  coin('coin', Icons.monetization_on_rounded),
  gem('gem', Icons.diamond_rounded),
  chat('chat', Icons.chat_bubble_rounded),
  profile('profile', Icons.person_rounded),
  live('live', Icons.live_tv_rounded),
  support('support', Icons.support_agent_rounded),
  radio('radio', Icons.radio_rounded),
  spectate('spectate', Icons.visibility_rounded),
  back('back', Icons.arrow_back_rounded),
  close('close', Icons.close_rounded),
  play('play', Icons.play_arrow_rounded),
  lock('lock', Icons.lock_rounded),
  trophy('trophy', Icons.military_tech_rounded),
  league('league', Icons.leaderboard_rounded),
  history('history', Icons.history_rounded),
  achievement('achievement', Icons.workspace_premium_rounded),
  block('block', Icons.block_rounded),
  bot('bot', Icons.smart_toy_rounded),
  edit('edit', Icons.edit_rounded),
  emoji('emoji', Icons.emoji_emotions_rounded),
  gear('gear', Icons.settings_rounded),
  help('help', Icons.help_rounded),
  info('info', Icons.info_rounded),
  invite('invite', Icons.mark_email_unread_rounded),
  language('language', Icons.language_rounded),
  logout('logout', Icons.logout_rounded),
  music('music', Icons.music_note_rounded),
  privacy('privacy', Icons.privacy_tip_rounded),
  report('report', Icons.flag_rounded),
  search('search', Icons.search_rounded),
  sound('sound', Icons.volume_up_rounded),
  sticker('sticker', Icons.sticky_note_2_rounded),
  tournament('tournament', Icons.emoji_events_rounded);

  final String file;
  final IconData fallback;
  const OkxIcon(this.file, this.fallback);
}

/// Paketteki görsellerin listesi. `main()` içinde bir kez yüklenir; böylece
/// eksik dosya için Image.asset hata fırlatmadan yer tutucu seçilir.
abstract final class OkxAssetIndex {
  static Set<String>? _assets;

  static Future<void> init() async {
    try {
      final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
      _assets = manifest.listAssets().toSet();
    } catch (_) {
      _assets = null; // bilinmiyorsa Image.asset denenir, hata olursa yedek çizilir
    }
  }

  /// Testler için.
  static void debugSet(Set<String>? assets) => _assets = assets;

  static bool has(String path) => _assets?.contains(path) ?? true;

  /// Listedeki ilk mevcut görsel (ör. özel giriş arka planı yoksa lobi sahnesi).
  static String firstAvailable(List<String> paths) => paths.firstWhere(has, orElse: () => paths.last);
}

/// Kayıt defterindeki bir görseli gösterir; yoksa [placeholder] çizer.
class OkxArt extends StatelessWidget {
  final String path;
  final Widget placeholder;
  final BoxFit fit;
  final Alignment alignment;
  final double? width;
  final double? height;
  final FilterQuality quality;
  /// Görselin saydamlığı. Opacity widget'ı yerine doğrudan boyada uygulanır:
  /// ekstra ekran dışı katman açılmaz (tam ekran arka planlarda kasmayı önler).
  final double opacity;
  const OkxArt(this.path, {super.key, required this.placeholder, this.fit = BoxFit.contain, this.alignment = Alignment.center, this.width, this.height, this.quality = FilterQuality.medium, this.opacity = 1});

  @override
  Widget build(BuildContext context) {
    if (!OkxAssetIndex.has(path)) return SizedBox(width: width, height: height, child: placeholder);
    return Image.asset(
      path,
      fit: fit,
      alignment: alignment,
      width: width,
      height: height,
      filterQuality: quality,
      opacity: opacity >= 1 ? null : AlwaysStoppedAnimation<double>(opacity.clamp(0.0, 1.0)),
      gaplessPlayback: true,
      errorBuilder: (_, __, ___) => SizedBox(width: width, height: height, child: placeholder),
    );
  }
}
