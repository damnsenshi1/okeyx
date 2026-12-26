import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/app_theme.dart';
import '../../core/game_audio.dart';
import '../../design/store_art.dart';
import '../../widgets/live_character.dart';
import '../../widgets/cosmetic_fx.dart' show CosmeticFx;
import '../../widgets/chat_feed.dart' show chatName, chatFxDecoration, chatFxEmoji;
import '../../widgets/okx_ds.dart' show OkxFramedAvatar, okxFrameStyle;
import '../../widgets/okx_kit.dart';
import '../../widgets/real_rack.dart';
import '../../widgets/tile_widget.dart';

/// Mağaza vitrini: 3D görünümlü kozmetik kartları ve "masada dene" önizlemesi.
///
/// Kart parmakla sürüklenince eğilir (perspektif), bırakınca yaylanarak
/// yerine döner; boşta hafifçe salınır. Üstünde eğimle kayan bir parlama
/// vardır. Efsanevi/epik ürünlerin arkasında nefes alan bir ışık halkası olur.
/// Önizlemeler gerçek oyun görselleriyle çizilir (ıstaka, taş, çuha).


Color rarityColor(String rarity) => switch (rarity) {
      'legendary' => const Color(0xFFFFC75A),
      'epic' => const Color(0xFFBC86FF),
      'rare' => const Color(0xFF68CBFF),
      _ => const Color(0xFF9FB3C8),
    };

String rarityLabel(String rarity) => switch (rarity) {
      'legendary' => 'EFSANEVİ',
      'epic' => 'EPİK',
      'rare' => 'NADİR',
      _ => 'SIRADAN',
    };

Color cosmeticAccent(String id) {
  if (id.contains('gold') || id.contains('royal') || id.contains('crown')) return const Color(0xFFFFC845);
  if (id.contains('sakura') || id.contains('rose')) return const Color(0xFFFF9AB8);
  if (id.contains('ice')) return const Color(0xFF9DEBFF);
  if (id.contains('ember') || id.contains('phoenix') || id.contains('sunset')) return const Color(0xFFFF8D58);
  if (id.contains('neon')) return const Color(0xFFB46BFF);
  if (id.contains('bosphorus')) return const Color(0xFF3FD8E0);
  if (id.contains('obsidian')) return const Color(0xFFE3B65C); // altın kenarlı volkan camı
  if (id.contains('carbon')) return const Color(0xFF9DA8B4);
  if (id.contains('midnight')) return const Color(0xFF8B8DFF);
  if (id.contains('marble')) return const Color(0xFFE8E2D6);
  return const Color(0xFF54E2BE);
}

/// Parmakla çevrilebilen 3D eğim sarmalayıcı.
class Tilt3D extends StatefulWidget {
  const Tilt3D({super.key, required this.child, this.maxAngle = .38, this.idleSway = true});
  final Widget child;
  final double maxAngle;
  final bool idleSway;

  @override
  State<Tilt3D> createState() => _Tilt3DState();
}

class _Tilt3DState extends State<Tilt3D> with TickerProviderStateMixin {
  double _rx = 0, _ry = 0;
  late final AnimationController _spring = AnimationController(vsync: this, duration: const Duration(milliseconds: 520));
  // Mağaza ızgarasında onlarca kart aynı anda sallanınca mağaza kasıyordu
  // (sahip bildirimi 21.12.2026); salınım yalnız idleSway açıkken döner.
  late final AnimationController _sway = AnimationController(vsync: this, duration: const Duration(seconds: 6));
  double _fromX = 0, _fromY = 0;
  bool _dragging = false;

  @override
  void initState() {
    super.initState();
    if (widget.idleSway) _sway.repeat();
    _spring.addListener(() {
      final t = Curves.elasticOut.transform(_spring.value);
      setState(() {
        _rx = _fromX * (1 - t);
        _ry = _fromY * (1 - t);
      });
    });
  }

  @override
  void dispose() {
    _spring.dispose();
    _sway.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return GestureDetector(
      onPanStart: (_) {
        _spring.stop();
        _dragging = true;
      },
      onPanUpdate: (d) => setState(() {
        _ry = (_ry + d.delta.dx * .012).clamp(-widget.maxAngle, widget.maxAngle);
        _rx = (_rx - d.delta.dy * .012).clamp(-widget.maxAngle, widget.maxAngle);
      }),
      onPanEnd: (_) {
        _dragging = false;
        _fromX = _rx;
        _fromY = _ry;
        _spring.forward(from: 0);
      },
      child: AnimatedBuilder(
        animation: _sway,
        builder: (context, child) {
          final idle = (widget.idleSway && !_dragging && !reduce) ? math.sin(_sway.value * 2 * math.pi) * .07 : 0.0;
          final ry = _ry + idle;
          final rx = _rx + (widget.idleSway && !reduce ? math.cos(_sway.value * 2 * math.pi) * .03 : 0.0);
          final m = Matrix4.identity()
            ..setEntry(3, 2, .0013)
            ..rotateX(rx)
            ..rotateY(ry);
          return Transform(
            alignment: Alignment.center,
            transform: m,
            child: Stack(children: [
              child!,
              // Eğimle kayan cam parlaması.
              Positioned.fill(
                child: IgnorePointer(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment(-1.4 + ry * 3, -1),
                          end: Alignment(1.4 + ry * 3, 1),
                          colors: const [Color(0x00FFFFFF), Color(0x26FFFFFF), Color(0x00FFFFFF)],
                          stops: const [.38, .5, .62],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ]),
          );
        },
        child: widget.child,
      ),
    );
  }
}

/// Nadir ürünlerin arkasındaki nefes alan ışık halkası.
class RarityHalo extends StatefulWidget {
  const RarityHalo({super.key, required this.color, required this.child, this.strong = false, this.animate = true});
  final Color color;
  final Widget child;
  final bool strong;
  /// false: sabit ışık (ızgaradaki kartlar için; her kart ayrı animasyon çalıştırmaz).
  final bool animate;

  @override
  State<RarityHalo> createState() => _RarityHaloState();
}

class _RarityHaloState extends State<RarityHalo> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2200), value: .5);

  @override
  void initState() {
    super.initState();
    if (widget.animate) _c.repeat(reverse: true);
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
  Widget _paintIsolated(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (context, child) => DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(color: widget.color.withValues(alpha: (widget.strong ? .30 : .16) + .18 * _c.value), blurRadius: 18 + 14 * _c.value, spreadRadius: -2),
            ],
          ),
          child: child,
        ),
        child: widget.child,
      );
}

/// Ürünün gerçek oyun görselleriyle önizlemesi.
class CosmeticPreview extends StatelessWidget {
  const CosmeticPreview({super.key, required this.item, this.height = 92});
  final Map<String, dynamic> item;
  final double height;

  @override
  Widget build(BuildContext context) {
    final id = '${item['id']}';
    final category = '${item['category']}';
    final accent = cosmeticAccent(id);
    // Madde 23: panelden görseli yüklenmiş ürün kendi görseliyle görünür.
    final imageUrl = '${item['image_url'] ?? ''}';
    if (imageUrl.startsWith('https://')) {
      return SizedBox(
        height: height,
        child: Center(child: Image.network(imageUrl, height: height * .9, fit: BoxFit.contain, filterQuality: FilterQuality.medium, errorBuilder: (_, __, ___) => Icon(Icons.image_not_supported_rounded, color: accent))),
      );
    }
    final art = storeArt(id);
    Widget artImg(double h) => Image.asset(art!, height: h, cacheHeight: (h * 3).round(), fit: BoxFit.contain, filterQuality: FilterQuality.medium, errorBuilder: (_, __, ___) => Icon(_iconFor(category, id), size: 46, color: accent));
    Widget content;
    switch (category) {
      case 'rack': {
        content = Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          child: RealRack(
            style: realRackStyle(equipped: id),
            row0: const SizedBox(),
            row1: Row(children: [
              for (final t in const [(5, 0), (6, 0), (7, 0)])
                Expanded(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 1), child: TileWidget(tile: GameTile(id: 'pr${t.$1}', number: t.$1, colorIndex: t.$2)))),
              const Spacer(flex: 4),
            ]),
          ),
        );
      }
      case 'tiles':
        content = Center(
          child: SizedBox(
            width: 128,
            height: height - 10,
            child: Stack(alignment: Alignment.bottomCenter, children: [
              for (var i = 0; i < 3; i++)
                Transform(
                  alignment: Alignment.bottomCenter,
                  transform: Matrix4.identity()
                    ..setEntry(3, 2, .0018)
                    ..translate((i - 1) * 32.0, i == 1 ? -6.0 : 0.0)
                    ..rotateZ((i - 1) * .16)
                    ..rotateY((i - 1) * -.35),
                  child: SizedBox(
                    width: 42,
                    height: 60,
                    child: TileWidget(
                      tile: GameTile(id: 'p$i', number: const [7, 13, 1][i], colorIndex: const [0, 3, 1][i]),
                      skinId: id,
                    ),
                  ),
                ),
            ]),
          ),
        );
      case 'cloth':
        content = Center(
          child: Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..setEntry(3, 2, .002)
              ..rotateX(.62),
            child: Container(
              width: 150,
              height: 74,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(60),
                border: Border.all(color: const Color(0xFF5A3418), width: 6),
                boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: .5), blurRadius: 14, offset: const Offset(0, 10))],
              ),
              child: OkxFelt(theme: id, borderRadius: BorderRadius.circular(54), child: const SizedBox.expand()),
            ),
          ),
        );
      case 'frame':
        // Gerçek çerçeve görseli (masada ve lobide görünenle aynı).
        content = Center(child: okxFrameStyle(id) == null
            ? FrameRing(color: accent, legendary: '${item['rarity']}' == 'legendary', size: 64, child: const Icon(Icons.person_rounded, color: Colors.white70, size: 32))
            : OkxFramedAvatar(name: 'Sen', frameId: id, size: (height * .5).clamp(30.0, 64.0)));
      case 'name_color':
        content = Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
          chatName('OkeyX Oyuncu', '${item['color'] ?? ''}'.isEmpty ? null : '${item['color']}', size: 17, fallback: Colors.white),
          const SizedBox(height: 4),
          const Text('masada, lobide ve sohbette', style: TextStyle(fontSize: 9.5, color: Colors.white38, fontWeight: FontWeight.w700)),
        ]));
      case 'title' when art != null:
        // Levhalı unvan: görsel levha + üstünde unvan adı.
        content = Center(child: Stack(alignment: Alignment.center, children: [
          artImg(height * .78),
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text('${item['name']}'.toUpperCase(), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: Color(0xFFFFF1C4), letterSpacing: .6, shadows: [Shadow(color: Colors.black, blurRadius: 4)])),
          ),
        ]));
      case 'title':
        // Profil kartındaki gibi: isim + altında unvan.
        content = Center(child: Row(mainAxisSize: MainAxisSize.min, children: [
          const CircleAvatar(radius: 16, backgroundColor: Color(0x33FFFFFF), child: Icon(Icons.person_rounded, color: Colors.white70, size: 20)),
          const SizedBox(width: 8),
          Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('OkeyX Oyuncu', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w900, color: Colors.white)),
            Text('«${item['name']}»', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w900, color: accent, shadows: const [Shadow(color: Colors.black54, blurRadius: 6)])),
          ]),
        ]));
      case 'badge' when art != null:
        content = Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
          artImg(height * .52),
          const SizedBox(height: 2),
          Row(mainAxisSize: MainAxisSize.min, children: [
            const Text('OkeyX Oyuncu', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: Colors.white)),
            const SizedBox(width: 3),
            artImg(15),
          ]),
        ]));
      case 'badge':
        // İsmin yanında, masada ve sohbette göründüğü gibi.
        content = Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('${item['emoji'] ?? '🏅'}', style: const TextStyle(fontSize: 34)),
          const SizedBox(height: 2),
          Row(mainAxisSize: MainAxisSize.min, children: [
            const Text('OkeyX Oyuncu', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: Colors.white)),
            const SizedBox(width: 3),
            Text('${item['emoji'] ?? ''}', style: const TextStyle(fontSize: 12)),
          ]),
        ]));
      case 'chat_fx':
        // Örnek sohbet balonu, efektiyle.
        content = Center(child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: chatFxDecoration(id, false),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            const Text('OkeyX Oyuncu: ', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: OkeyXColors.gold)),
            const Text('İyi oyunlar!', style: TextStyle(fontSize: 12, color: Colors.white)),
            if (chatFxEmoji(id).isNotEmpty) ...[const SizedBox(width: 4), Text(chatFxEmoji(id), style: const TextStyle(fontSize: 13))],
          ]),
        ));
      case 'sound_pack':
        content = Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (art != null) artImg(height * .55) else Icon(Icons.graphic_eq_rounded, size: 34, color: accent),
          const SizedBox(height: 2),
          const Text('DİNLE ile taş seslerini duy', style: TextStyle(fontSize: 9.5, color: Colors.white54, fontWeight: FontWeight.w700)),
        ]));
      case 'music_kit':
        content = Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (art != null) ClipRRect(borderRadius: BorderRadius.circular(8), child: artImg(height * .55)) else Icon(Icons.album_rounded, size: 34, color: accent),
          const SizedBox(height: 2),
          const Text('Lobi müziği + zafer müziği • DİNLE', style: TextStyle(fontSize: 9.5, color: Colors.white54, fontWeight: FontWeight.w700)),
        ]));
      case 'avatar' when isLiveCharacter(id):
        // Canlı karakter önizlemesi: tüm tepkileri sırayla oynar.
        content = Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: accent, width: 2), boxShadow: [BoxShadow(color: accent.withValues(alpha: .35), blurRadius: 14)]),
            child: LiveCharacter(id: id, size: height * .72, showcase: true),
          ),
          const SizedBox(height: 3),
          const Text('CANLI • tepkileri izle', style: TextStyle(fontSize: 9, fontWeight: FontWeight.w900, color: Colors.white70, letterSpacing: .5)),
        ]));
      default:
        content = Center(child: art != null
            ? (category == 'avatar' ? ClipOval(child: artImg(height * .78)) : artImg(height * .82))
            : Icon(_iconFor(category, id), size: 46, color: accent));
    }
    return Container(
      height: height,
      width: double.infinity,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        gradient: RadialGradient(center: const Alignment(0, -.2), radius: 1.0, colors: [accent.withValues(alpha: .22), const Color(0x00000000)]),
        color: Colors.black.withValues(alpha: .22),
        border: Border.all(color: Colors.white10),
      ),
      child: ClipRRect(borderRadius: BorderRadius.circular(14), child: content),
    );
  }

  static Widget _fallbackBar(Color accent) => Container(height: 22, decoration: BoxDecoration(color: accent.withValues(alpha: .6), borderRadius: BorderRadius.circular(6)));

  static IconData _iconFor(String category, String id) => switch (category) {
        'avatar' => id.contains('fox') || id.contains('cat') ? Icons.pets_rounded : id.contains('phoenix') ? Icons.local_fire_department_rounded : Icons.shield_rounded,
        'music_kit' => Icons.album_rounded,
        'sound_pack' => Icons.graphic_eq_rounded,
        'victory_fx' => Icons.celebration_rounded,
        'spawn_fx' => id.contains('fire') ? Icons.local_fire_department_rounded : id.contains('lightning') ? Icons.bolt_rounded : Icons.login_rounded,
        'emoji_pack' => Icons.emoji_emotions_rounded,
        'title' => Icons.workspace_premium_rounded,
        _ => Icons.auto_awesome_rounded,
      };
}

/// Profil çerçevesi: metalik halka, efsanevide dönen ışık.
class FrameRing extends StatefulWidget {
  const FrameRing({super.key, required this.color, required this.child, this.size = 60, this.legendary = false});
  final Color color;
  final Widget child;
  final double size;
  final bool legendary;

  @override
  State<FrameRing> createState() => _FrameRingState();
}

class _FrameRingState extends State<FrameRing> with SingleTickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(vsync: this, duration: const Duration(seconds: 4))..repeat();

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(child: _paintIsolated(context));

  // Sürekli oynayan animasyon kendi katmanında çizilir: her karede
  // bütün ekran değil yalnız bu parça boyanır (kasma/geç dokunma).
  Widget _paintIsolated(BuildContext context) {
    final c = widget.color;
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: _spin,
        builder: (context, child) => Container(
          padding: EdgeInsets.all(widget.size * .07),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: SweepGradient(
              transform: GradientRotation(widget.legendary ? _spin.value * 2 * math.pi : 0),
              colors: [c, Colors.white, c.withValues(alpha: .55), c, Colors.white70, c],
            ),
            boxShadow: [BoxShadow(color: c.withValues(alpha: .55), blurRadius: 14)],
          ),
          child: child,
        ),
        child: Container(
          decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFF1F0F4D)),
          alignment: Alignment.center,
          child: widget.child,
        ),
      ),
    );
  }
}

/// 3D mağaza kartı.
class CosmeticCard3D extends StatelessWidget {
  const CosmeticCard3D({
    super.key,
    required this.item,
    required this.width,
    required this.busy,
    required this.onBuy,
    required this.onEquip,
    required this.onTry,
  });

  final Map<String, dynamic> item;
  final double width;
  final bool busy;
  final VoidCallback onBuy;
  final VoidCallback onEquip;
  final VoidCallback onTry;

  @override
  Widget build(BuildContext context) {
    final rarity = '${item['rarity'] ?? 'common'}';
    final rc = rarityColor(rarity);
    final owned = item['owned'] == true;
    final equipped = item['equipped'] == true;
    final diamonds = item['currency'] == 'diamonds';
    final price = (item['price'] as num?)?.toInt() ?? 0;
    final original = (item['original_price'] as num?)?.toInt() ?? price;
    final discount = (item['discount_percent'] as num?)?.toInt() ?? 0;
    final cat = '${item['category']}';
    final tryable = const {'rack', 'tiles', 'cloth', 'frame'}.contains(cat);
    // Satın almadan önce dinle / izle: müzik, ses paketi, zafer ve giriş efekti.
    final listenable = cat == 'music_kit' || cat == 'sound_pack';
    final watchable = cat == 'victory_fx' || cat == 'spawn_fx';
    final card = Container(
      width: width,
      padding: const EdgeInsets.fromLTRB(9, 9, 9, 9),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color.alphaBlend(rc.withValues(alpha: .20), const Color(0xFF14305A)), const Color(0xF00D2145), const Color(0xF7071630)],
        ),
        border: Border.all(color: rc.withValues(alpha: equipped ? .95 : .5), width: equipped ? 2 : 1.2),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Stack(children: [
          CosmeticPreview(item: item),
          Positioned(
            left: 6,
            top: 6,
            child: _chip(rarityLabel(rarity), rc, dark: true),
          ),
          if (discount > 0 && !owned) Positioned(right: 6, top: 6, child: _chip('%$discount İNDİRİM', const Color(0xFFFF5A7A))),
          if (owned) Positioned(right: 6, top: 6, child: _chip(equipped ? 'KULLANILIYOR' : 'SENDE', equipped ? const Color(0xFF54E2BE) : Colors.white70, dark: true)),
        ]),
        const SizedBox(height: 7),
        Text('${item['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: Colors.white)),
        const SizedBox(height: 7),
        Row(children: [
          if (tryable)
            SizedBox(
              width: 34,
              height: 32,
              child: IconButton.filledTonal(
                tooltip: 'Masada dene',
                padding: EdgeInsets.zero,
                onPressed: () {
                  HapticFeedback.selectionClick();
                  onTry();
                },
                icon: const Icon(Icons.visibility_rounded, size: 16),
              ),
            ),
          if (tryable) const SizedBox(width: 6),
          if (listenable || watchable) ...[
            SizedBox(
              width: 34,
              height: 32,
              child: IconButton.filledTonal(
                tooltip: listenable ? 'Dinle' : 'Önizle',
                padding: EdgeInsets.zero,
                onPressed: () {
                  HapticFeedback.selectionClick();
                  final id = '${item['id']}';
                  if (cat == 'music_kit') {
                    unawaited(GameAudio.playMusicKit(GameAudio.musicKitAsset(id)));
                  } else if (cat == 'sound_pack') {
                    unawaited(GameAudio.previewSoundPack(id));
                  } else {
                    var run = 0;
                    unawaited(showDialog<void>(
                      context: context,
                      builder: (d) => StatefulBuilder(builder: (d, set) => AlertDialog(
                        backgroundColor: const Color(0xFF130D25),
                        title: Text('${item['name']}', style: const TextStyle(color: Colors.white)),
                        content: SizedBox(
                          width: 420,
                          height: 220,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(16),
                            child: Container(
                              decoration: const BoxDecoration(gradient: RadialGradient(colors: [Color(0xFF341C75), Color(0xFF140B2E)])),
                              child: CosmeticFx(key: ValueKey(run), kind: cat == 'spawn_fx' ? 'spawn' : 'victory', id: id),
                            ),
                          ),
                        ),
                        actions: [
                          TextButton(onPressed: () => set(() => run++), child: const Text('TEKRAR')),
                          TextButton(onPressed: () => Navigator.pop(d), child: const Text('KAPAT')),
                        ],
                      )),
                    ));
                  }
                },
                icon: Icon(listenable ? Icons.play_arrow_rounded : Icons.visibility_rounded, size: 16),
              ),
            ),
            const SizedBox(width: 6),
          ],
          Expanded(
            child: SizedBox(
              height: 32,
              child: owned
                  ? FilledButton.icon(
                      onPressed: equipped || busy ? null : onEquip,
                      style: FilledButton.styleFrom(backgroundColor: const Color(0xFF1F9E7C), padding: const EdgeInsets.symmetric(horizontal: 6)),
                      icon: Icon(equipped ? Icons.check_circle_rounded : Icons.checkroom_rounded, size: 15),
                      label: FittedBox(child: Text(equipped ? 'Takılı' : 'Kullan', style: const TextStyle(fontWeight: FontWeight.w900))),
                    )
                  : FilledButton(
                      onPressed: busy ? null : onBuy,
                      style: FilledButton.styleFrom(backgroundColor: const Color(0xFFE7BE70), foregroundColor: const Color(0xFF231602), padding: const EdgeInsets.symmetric(horizontal: 6)),
                      child: FittedBox(
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Icon(diamonds ? Icons.diamond_rounded : Icons.monetization_on_rounded, size: 14),
                          const SizedBox(width: 4),
                          if (discount > 0 && original > price) ...[
                            Text(_fmt(original), style: const TextStyle(fontSize: 10, decoration: TextDecoration.lineThrough, fontWeight: FontWeight.w700)),
                            const SizedBox(width: 4),
                          ],
                          Text(_fmt(price), style: const TextStyle(fontWeight: FontWeight.w900)),
                        ]),
                      ),
                    ),
            ),
          ),
        ]),
      ]),
    );
    final glowing = rarity == 'legendary' || rarity == 'epic' || equipped;
    return RepaintBoundary(child: Tilt3D(idleSway: false, child: glowing ? RarityHalo(color: equipped ? const Color(0xFF54E2BE) : rc, strong: rarity == 'legendary', animate: false, child: card) : card));
  }

  static Widget _chip(String text, Color c, {bool dark = false}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: dark ? const Color(0xCC0D0622) : c,
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: c.withValues(alpha: .8)),
        ),
        child: Text(text, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, letterSpacing: .4, color: dark ? c : const Color(0xFF1A0F3A))),
      );

  static String _fmt(int v) => v.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.');
}

/// "Masada dene": seçili ürünü, takılı diğer kozmetiklerle birlikte mini
/// bir masada gösterir. Satın almadan nasıl duracağını görürsün.
Future<void> showTryOnTable(
  BuildContext context, {
  required Map<String, dynamic> item,
  required Map<String, String> loadout,
  VoidCallback? onBuy,
  VoidCallback? onEquip,
}) {
  final category = '${item['category']}';
  final look = {...loadout, category: '${item['id']}'};
  final cloth = look['cloth'] ?? 'cloth_green';
  final rack = (look['rack'] ?? 'rack_classic');
  final tiles = look['tiles'] ?? 'tiles_classic';
  final frame = look['frame'] ?? 'frame_none';
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Kapat',
    barrierColor: const Color(0xCC05030F),
    transitionDuration: const Duration(milliseconds: 320),
    transitionBuilder: (context, a, _, child) => Opacity(opacity: a.value, child: Transform.scale(scale: .9 + .1 * Curves.easeOutBack.transform(a.value), child: child)),
    pageBuilder: (context, _, __) {
      final size = MediaQuery.sizeOf(context);
      final w = math.min(size.width * .92, 760.0);
      final h = math.min(size.height * .86, 380.0);
      final owned = item['owned'] == true;
      return Center(
        child: Material(
          color: Colors.transparent,
          child: Container(
            width: w,
            height: h,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: rarityColor('${item['rarity']}').withValues(alpha: .7), width: 1.5),
              boxShadow: const [BoxShadow(color: Color(0xAA000000), blurRadius: 30)],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(23),
              child: Stack(children: [
                Positioned.fill(child: OkxFelt(theme: cloth, photo: true)),
                // Rakip koltukları (çerçeve önizlemesi üstte).
                Positioned(
                  top: 14,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      frame == 'frame_none'
                          ? const CircleAvatar(radius: 26, backgroundColor: Color(0xFF1F0F4D), child: Icon(Icons.person_rounded, color: Colors.white70))
                          : FrameRing(color: cosmeticAccent(frame), legendary: frame.contains('royal') || frame.contains('dragon'), size: 58, child: const Icon(Icons.person_rounded, color: Colors.white70)),
                      const SizedBox(height: 4),
                      const Text('SEN', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: Colors.white70)),
                    ]),
                  ),
                ),
                // Ortadaki taşlar (seçili taş kaplaması).
                Align(
                  alignment: const Alignment(0, -.05),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    for (final t in const [(9, 0), (10, 0), (11, 0), (12, 0)])
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 1.5),
                        child: SizedBox(width: 34, height: 49, child: TileWidget(tile: GameTile(id: 'm${t.$1}', number: t.$1, colorIndex: t.$2), skinId: tiles)),
                      ),
                  ]),
                ),
                // Istaka + elindeki taşlar.
                Positioned(
                  left: w * .08,
                  right: w * .08,
                  bottom: 8,
                  height: h * .34,
                  child: RealRack(
                    style: realRackStyle(equipped: rack),
                    row0: Row(children: [
                      for (var i = 0; i < 6; i++)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 1),
                          child: AspectRatio(aspectRatio: .7, child: TileWidget(tile: GameTile(id: 'u$i', number: const [9, 10, 11, 12, 4, 4][i], colorIndex: const [1, 1, 1, 1, 0, 2][i]), skinId: tiles)),
                        ),
                    ]),
                    row1: Row(children: [
                      for (var i = 0; i < 9; i++)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 1),
                          child: AspectRatio(aspectRatio: .7, child: TileWidget(tile: GameTile(id: 'r$i', number: const [1, 2, 3, 5, 5, 5, 8, 12, 13][i], colorIndex: const [1, 1, 1, 0, 2, 3, 3, 0, 0][i]), skinId: tiles)),
                        ),
                    ]),
                  ),
                ),
                Positioned(
                  top: 8,
                  right: 8,
                  child: IconButton.filledTonal(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.close_rounded)),
                ),
                Positioned(
                  top: 12,
                  left: 12,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(color: const Color(0xCC0D0622), borderRadius: BorderRadius.circular(12)),
                    child: Text('MASADA DENE • ${item['name']}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 11, color: OkeyXColors.gold)),
                  ),
                ),
                if (onBuy != null || onEquip != null)
                  Positioned(
                    right: 12,
                    top: h * .42,
                    child: FilledButton.icon(
                      onPressed: () {
                        Navigator.of(context).pop();
                        (owned ? onEquip : onBuy)?.call();
                      },
                      icon: Icon(owned ? Icons.checkroom_rounded : Icons.shopping_bag_rounded),
                      label: Text(owned ? 'KULLAN' : 'SATIN AL'),
                    ),
                  ),
              ]),
            ),
          ),
        ),
      );
    },
  );
}
