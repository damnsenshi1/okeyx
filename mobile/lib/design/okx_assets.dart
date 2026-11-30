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
  history('history', Icons.history_rounded);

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
  const OkxArt(this.path, {super.key, required this.placeholder, this.fit = BoxFit.contain, this.alignment = Alignment.center, this.width, this.height, this.quality = FilterQuality.medium});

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
      gaplessPlayback: true,
      errorBuilder: (_, __, ___) => SizedBox(width: width, height: height, child: placeholder),
    );
  }
}
