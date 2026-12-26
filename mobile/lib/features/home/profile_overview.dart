// Profilim ekranının üst bölümü (onaylanan tasarım): solda kimlik kartı,
// sağda istatistikler, masadaki görünüm ve rozetler.
import 'package:flutter/material.dart';

import '../../core/app_theme.dart';
import '../../design/store_art.dart';
import '../../widgets/night_ui.dart';
import '../../widgets/okx_ds.dart';
import '../../widgets/okx_kit.dart';
import '../../widgets/real_rack.dart';
import '../../widgets/tile_widget.dart';

class ProfileOverviewData {
  const ProfileOverviewData({
    required this.name,
    this.avatarUrl,
    this.avatarId,
    this.frameId,
    this.subtitle = '',
    this.level = 1,
    this.levelProgress = 0,
    this.levelText = '',
    this.membership = '',
    this.games = 0,
    this.wins = 0,
    this.bestStreak = 0,
    this.league = 'Bronz',
    this.rackId,
    this.tilesId,
    this.clothId,
    this.rackName,
    this.clothName,
    this.frameName,
    this.badges = const [],
  });

  final String name;
  final String? avatarUrl;
  final String? avatarId;
  final String? frameId;
  final String subtitle;
  final int level;
  final double levelProgress;
  final String levelText;

  /// "VIP 3", "Elite" gibi üyelik yazısı; yoksa boş.
  final String membership;
  final int games;
  final int wins;
  final int bestStreak;
  final String league;
  final String? rackId;
  final String? tilesId;
  final String? clothId;
  final String? rackName;
  final String? clothName;
  final String? frameName;

  /// Sahip olunan rozetler (id, ad).
  final List<(String, String)> badges;
}

class ProfileOverview extends StatelessWidget {
  const ProfileOverview({super.key, required this.data, required this.onChangeLook, required this.onBadges});
  final ProfileOverviewData data;
  final VoidCallback onChangeLook;
  final VoidCallback onBadges;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, c) => Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(width: (c.maxWidth * .3).clamp(180.0, 290.0).toDouble(), child: NightPanel(child: _identity())),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SizedBox(height: 68, child: NightPanel(child: _stats())),
              const SizedBox(height: 10),
              Expanded(
                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Expanded(flex: 3, child: NightPanel(child: _look())),
                  const SizedBox(width: 10),
                  Expanded(flex: 2, child: NightPanel(child: _badges())),
                ]),
              ),
            ]),
          ),
        ]),
      );

  Widget _identity() => Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
        child: Column(children: [
          Expanded(
            child: LayoutBuilder(
              // Çerçeve avatarın 1,6 katı yer kaplar.
              builder: (context, c) => Center(child: OkxFramedAvatar(name: data.name, imageUrl: data.avatarUrl, frameId: data.frameId, avatarId: data.avatarId, size: (c.biggest.shortestSide / 1.6).clamp(30.0, 130.0).toDouble())),
            ),
          ),
          FittedBox(fit: BoxFit.scaleDown, child: Text(data.name, maxLines: 1, style: const TextStyle(fontFamily: OkeyXFonts.classicSerif, fontWeight: FontWeight.w700, fontSize: 22, height: 1.25, color: Night.text))),
          if (data.subtitle.isNotEmpty || data.membership.isNotEmpty)
            Text([data.membership, data.subtitle].where((x) => x.isNotEmpty).join(' • '), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, height: 1.3, fontWeight: FontWeight.w700, color: Night.muted)),
          const SizedBox(height: 8),
          ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(value: data.levelProgress.clamp(0.0, 1.0).toDouble(), minHeight: 7, backgroundColor: Night.off, valueColor: const AlwaysStoppedAnimation(Night.gold))),
          const SizedBox(height: 4),
          FittedBox(fit: BoxFit.scaleDown, child: Text(data.levelText, maxLines: 1, style: const TextStyle(fontSize: 12.5, height: 1.3, fontWeight: FontWeight.w600, color: Night.muted))),
          const SizedBox(height: 8),
          SizedBox(width: double.infinity, child: NightButton(label: 'Görünümü değiştir', height: 40, onTap: onChangeLook)),
        ]),
      );

  Widget _stats() {
    final rate = data.games <= 0 ? 0 : (data.wins * 100 / data.games).round();
    Widget one(String value, String label) => Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
            FittedBox(fit: BoxFit.scaleDown, child: Text(value, maxLines: 1, style: const TextStyle(fontFamily: OkeyXFonts.classicSerif, fontWeight: FontWeight.w700, fontSize: 22, height: 1.2, color: Night.goldText))),
            FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1, style: const TextStyle(fontSize: 12.5, height: 1.25, fontWeight: FontWeight.w600, color: Night.muted))),
          ]),
        );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18),
      child: Row(children: [
        one(okxFormat(data.games), 'Maç'),
        const SizedBox(width: 8),
        one('%$rate', 'Galibiyet'),
        const SizedBox(width: 8),
        one(okxFormat(data.bestStreak), 'En uzun seri'),
        const SizedBox(width: 8),
        one(data.league, 'Lig'),
      ]),
    );
  }

  static const _heading = TextStyle(fontSize: 13.5, height: 1.25, fontWeight: FontWeight.w800, color: Night.gold);

  Widget _look() {
    final tiles = data.tilesId ?? 'tiles_ivory';
    Widget row(List<(int, int)> list) => Row(children: [
          for (final (i, t) in list.indexed)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 1),
              child: AspectRatio(aspectRatio: .7, child: TileWidget(tile: GameTile(id: 'p$i${t.$1}', number: t.$1, colorIndex: t.$2), skinId: tiles)),
            ),
        ]);
    Widget name(String text) => Flexible(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, height: 1.3, fontWeight: FontWeight.w700, color: Night.text)));
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('Masadaki görünümün', maxLines: 1, overflow: TextOverflow.ellipsis, style: _heading),
        const SizedBox(height: 7),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Stack(children: [
              Positioned.fill(child: OkxFelt(theme: data.clothId ?? 'green', photo: true)),
              Positioned.fill(
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.contain,
                      child: SizedBox(
                        width: 420,
                        height: 420 / 6.05,
                        child: RealRack(
                          style: realRackStyle(equipped: data.rackId ?? 'rack_classic'),
                          row0: row(const [(9, 0), (10, 0), (11, 0), (12, 0), (4, 1), (4, 2), (4, 3)]),
                          row1: row(const [(1, 1), (2, 1), (3, 1), (7, 2), (8, 2), (9, 2), (13, 0), (13, 3)]),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ]),
          ),
        ),
        const SizedBox(height: 7),
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          name(data.rackName ?? 'Klasik ıstaka'),
          const SizedBox(width: 8),
          name(data.clothName ?? 'Yeşil çuha'),
          const SizedBox(width: 8),
          name(data.frameName ?? 'Çerçevesiz'),
        ]),
      ]),
    );
  }

  Widget _badges() => Semantics(
        button: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onBadges,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Text('Rozetler', maxLines: 1, style: _heading),
              const SizedBox(height: 7),
              Expanded(
                child: data.badges.isEmpty
                    ? const Center(child: Text('Henüz rozetin yok.\nKazandıkların burada durur.', textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, height: 1.35, fontWeight: FontWeight.w600, color: Night.muted)))
                    : Column(children: [
                        for (var r = 0; r < (data.badges.length > 2 ? 2 : 1); r++)
                          Expanded(
                            child: Row(children: [
                              for (final b in data.badges.skip(r * 2).take(2)) Expanded(child: Padding(padding: const EdgeInsets.all(3), child: _badge(b))),
                            ]),
                          ),
                      ]),
              ),
            ]),
          ),
        ),
      );

  Widget _badge((String, String) b) {
    final art = storeArt(b.$1);
    return Tooltip(
      message: b.$2,
      child: art == null
          ? Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              const Icon(Icons.military_tech_rounded, color: Night.gold, size: 30),
              Text(b.$2, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Night.text)),
            ])
          : Image.asset(art, fit: BoxFit.contain, cacheHeight: 240, errorBuilder: (_, __, ___) => const Icon(Icons.military_tech_rounded, color: Night.gold, size: 30)),
    );
  }
}
