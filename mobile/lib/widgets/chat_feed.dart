import '../design/store_art.dart';
import 'animated_sticker.dart';
import 'dart:async';

import 'package:flutter/material.dart';

import '../core/app_theme.dart';
import 'okx_kit.dart';
import 'vip_plate.dart';

/// Tek bir sohbet mesajının ekran modeli (masa, global, kulüp, izleyici, özel mesaj).
class ChatLine {
  const ChatLine({
    required this.id,
    required this.name,
    required this.text,
    required this.at,
    this.playerId = '',
    this.avatarUrl,
    this.badge,
    this.deleted = false,
    this.online = false,
    this.mine = false,
    this.replyName,
    this.replyText,
    this.stickerEmoji,
    this.stickerLabel,
    this.nameColor,
    this.title,
    this.badgeEmoji,
    this.badgeId,
    this.frameId,
    this.chatFx,
    this.elite = false,
    this.seen = false,
  });

  final String id;
  final String playerId;
  final String name;
  final String text;
  final int at; // saniye
  final String? avatarUrl;
  final String? badge;
  final bool deleted;
  final bool online;
  final bool mine;
  // 20.11.24: yanıt, çıkartma ve sohbette görünen kozmetikler.
  final String? replyName;
  final String? replyText;
  final String? stickerEmoji;
  final String? stickerLabel;
  final String? nameColor; // "#RRGGBB" ya da "rainbow"
  final String? title;
  final String? badgeEmoji;
  final String? badgeId;
  final String? frameId;
  final String? chatFx;
  final bool elite;
  final bool seen; // özel mesajda karşı taraf gördü

  /// Sunucu mesajından (global/kulüp/özel) ekran modeli.
  factory ChatLine.fromMessage(Map<String, dynamic> m, {required String myId, String? badge, bool seen = false}) {
    Map<String, dynamic> map(dynamic v) => v is Map ? Map<String, dynamic>.from(v) : const {};
    final cos = map(m['cosmetics']);
    String? str(dynamic v) => v == null || '$v'.isEmpty || '$v' == 'null' ? null : '$v';
    final reply = map(m['reply']);
    final sticker = map(m['sticker']);
    final pid = '${m['player_id'] ?? m['from'] ?? ''}';
    return ChatLine(
      id: '${m['id']}',
      playerId: pid,
      name: '${m['name'] ?? 'Oyuncu'}',
      text: '${m['text'] ?? ''}',
      at: (m['at'] as num?)?.toInt() ?? (m['created_at'] as num?)?.toInt() ?? 0,
      avatarUrl: str(m['avatar_url']),
      badge: badge,
      deleted: m['deleted'] == true,
      online: m['online'] == true,
      mine: m['mine'] == true || (pid.isNotEmpty && pid == myId),
      replyName: reply.isEmpty ? null : '${reply['name'] ?? ''}',
      replyText: reply.isEmpty ? null : '${reply['text'] ?? ''}',
      stickerEmoji: str(sticker['emoji']),
      stickerLabel: str(sticker['label']),
      nameColor: str(map(cos['name_color'])['color']),
      title: str(map(cos['title'])['name']),
      badgeEmoji: str(map(cos['badge'])['emoji']),
      badgeId: str(map(cos['badge'])['id']),
      frameId: str(map(cos['frame'])['id']),
      chatFx: str(map(cos['chat_fx'])['id']),
      elite: cos['elite'] == true,
      seen: seen,
    );
  }
}

/// Çerçeve kimliğinden halka rengi (avatar çevresi).
Color? chatFrameColor(String? id) => switch (id) {
      'frame_mint' => const Color(0xFF34E7A0),
      'frame_gold' || 'frame_veteran' || 'frame_founder' => const Color(0xFFFFD45A),
      'frame_bosphorus' || 'frame_ice' => const Color(0xFF6EC6FF),
      'frame_sakura' => const Color(0xFFFF8CC6),
      'frame_neon' => const Color(0xFF7CFFCB),
      'frame_royal' || 'frame_dragon' => const Color(0xFFB48CFF),
      'frame_ember' => const Color(0xFFFF7A3D),
      null => null,
      _ => const Color(0xFFE7B54C),
    };

/// İsim rengi: "#RRGGBB" ya da "rainbow" (gökkuşağı geçişi).
Widget chatName(String name, String? color, {double size = 12, Color fallback = OkeyXColors.gold}) {
  final style = TextStyle(fontSize: size, fontWeight: FontWeight.w900, color: fallback);
  if (color == 'rainbow') {
    return ShaderMask(
      blendMode: BlendMode.srcIn,
      shaderCallback: (r) => const LinearGradient(colors: [Color(0xFFFF5A5A), Color(0xFFFFD45A), Color(0xFF34E7A0), Color(0xFF6EC6FF), Color(0xFFB48CFF)]).createShader(r),
      child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
    );
  }
  Color? c;
  if (color != null && color.startsWith('#') && color.length == 7) {
    final v = int.tryParse(color.substring(1), radix: 16);
    if (v != null) c = Color(0xFF000000 | v);
  }
  return Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: style.copyWith(color: c ?? fallback));
}

/// Sohbet efekti: balonun zemini/kenarı (sabit; sürekli animasyon yok).
BoxDecoration chatFxDecoration(String? fx, bool mine) {
  final base = mine ? OkeyXColors.mint.withValues(alpha: .09) : Colors.white.withValues(alpha: .035);
  return switch (fx) {
    'chat_fx_hearts' => BoxDecoration(borderRadius: BorderRadius.circular(10), color: const Color(0x1FFF7AB6), border: Border.all(color: const Color(0x66FF7AB6))),
    'chat_fx_sparkle' => BoxDecoration(borderRadius: BorderRadius.circular(10), gradient: const LinearGradient(colors: [Color(0x1A6EC6FF), Color(0x14B48CFF), Color(0x1A6EC6FF)]), border: Border.all(color: const Color(0x666EC6FF))),
    'chat_fx_glow' => BoxDecoration(borderRadius: BorderRadius.circular(10), color: const Color(0x1AFFD45A), border: Border.all(color: const Color(0x99FFD45A)), boxShadow: const [BoxShadow(color: Color(0x33FFD45A), blurRadius: 8)]),
    'chat_fx_fire' => BoxDecoration(borderRadius: BorderRadius.circular(10), gradient: const LinearGradient(colors: [Color(0x26FF7A3D), Color(0x14FF5A5A)]), border: Border.all(color: const Color(0x99FF7A3D))),
    'chat_fx_kalp' => BoxDecoration(borderRadius: BorderRadius.circular(10), gradient: const LinearGradient(colors: [Color(0x26FF6FA8), Color(0x14FFD45A)]), border: Border.all(color: const Color(0xAAFF8FB5))),
    'chat_fx_parti' => BoxDecoration(borderRadius: BorderRadius.circular(10), gradient: const LinearGradient(colors: [Color(0x26B06CFF), Color(0x1AFFD45A), Color(0x1A34E7A0)]), border: Border.all(color: const Color(0xAAFFD45A))),
    'chat_fx_kahkaha' => BoxDecoration(borderRadius: BorderRadius.circular(10), color: const Color(0x1FFFE08A), border: Border.all(color: const Color(0xCCFFD45A), width: 1.2)),
    'chat_fx_simsek' => BoxDecoration(borderRadius: BorderRadius.circular(10), gradient: const LinearGradient(colors: [Color(0x337B3FE4), Color(0x1A66E8FF)]), border: Border.all(color: const Color(0xCCFFD45A), width: 1.2), boxShadow: const [BoxShadow(color: Color(0x447B3FE4), blurRadius: 10)]),
    'chat_fx_okey101' => BoxDecoration(borderRadius: BorderRadius.circular(10), gradient: const LinearGradient(colors: [Color(0x330F5E3D), Color(0x26E6B450)]), border: Border.all(color: const Color(0xDDE6B450), width: 1.3), boxShadow: const [BoxShadow(color: Color(0x44E6B450), blurRadius: 10)]),
    'chat_fx_royal' => BoxDecoration(borderRadius: BorderRadius.circular(10), gradient: const LinearGradient(colors: [Color(0x267B3FE4), Color(0x1AFFD45A)]), border: Border.all(color: const Color(0xCCFFD45A), width: 1.2), boxShadow: const [BoxShadow(color: Color(0x337B3FE4), blurRadius: 10)]),
    'chat_fx_yaziyor' => BoxDecoration(borderRadius: BorderRadius.circular(10), gradient: const LinearGradient(colors: [Color(0x2633C7FF), Color(0x1AC04CFF)]), border: Border.all(color: const Color(0xCCFFD45A), width: 1.2), boxShadow: const [BoxShadow(color: Color(0x3333C7FF), blurRadius: 10)]),
    'chat_fx_kral_parti' => BoxDecoration(borderRadius: BorderRadius.circular(10), gradient: const LinearGradient(colors: [Color(0x33FFD45A), Color(0x1AFF5AA8), Color(0x1A4CB8FF)]), border: Border.all(color: const Color(0xEEFFD45A), width: 1.4), boxShadow: const [BoxShadow(color: Color(0x55FFD45A), blurRadius: 12)]),
    'chat_fx_ofkeli' => BoxDecoration(borderRadius: BorderRadius.circular(10), gradient: const LinearGradient(colors: [Color(0x33FF3B30), Color(0x1AFFB020)]), border: Border.all(color: const Color(0xDDFF5A3D), width: 1.3), boxShadow: const [BoxShadow(color: Color(0x44FF3B30), blurRadius: 10)]),
    'chat_fx_begeni' => BoxDecoration(borderRadius: BorderRadius.circular(10), gradient: const LinearGradient(colors: [Color(0x26FF4D6D), Color(0x1A3D7BFF)]), border: Border.all(color: const Color(0xCCFFD45A), width: 1.2)),
    'chat_fx_soru' => BoxDecoration(borderRadius: BorderRadius.circular(10), color: const Color(0x1FFF3B30), border: Border.all(color: const Color(0xCCFFD45A), width: 1.2)),
    'chat_fx_uzgun' => BoxDecoration(borderRadius: BorderRadius.circular(10), gradient: const LinearGradient(colors: [Color(0x268A5CFF), Color(0x1A3DA9FF)]), border: Border.all(color: const Color(0xCC9A7BFF), width: 1.2), boxShadow: const [BoxShadow(color: Color(0x338A5CFF), blurRadius: 10)]),
    _ => BoxDecoration(color: base, borderRadius: BorderRadius.circular(10)),
  };
}

String chatFxEmoji(String? fx) => switch (fx) {
      'chat_fx_hearts' => '💕',
      'chat_fx_sparkle' => '✨',
      'chat_fx_glow' => '🌟',
      'chat_fx_fire' => '🔥',
      'chat_fx_royal' => '👑',
      'chat_fx_kalp' => '💖',
      'chat_fx_parti' => '🎉',
      'chat_fx_kahkaha' => '😂',
      'chat_fx_simsek' => '⚡',
      'chat_fx_okey101' => '🏆',
      'chat_fx_yaziyor' => '💬',
      'chat_fx_kral_parti' => '👑',
      'chat_fx_ofkeli' => '😡',
      'chat_fx_begeni' => '❤️',
      'chat_fx_soru' => '⁉️',
      'chat_fx_uzgun' => '😢',
      _ => '',
    };

typedef ChatPageLoader = Future<(List<ChatLine>, bool)> Function(String beforeId);

/// Düzenli sohbet görünümü (§24-25):
/// - Ekranda yalnız son [window] mesaj tutulur; yeni geldikçe eskiler
///   görünümden çıkar (kayıtlar sunucuda silinmez).
/// - "Eski mesajlar" düğmesi geçmişi sayfa sayfa yükler.
/// - Oyuncu yukarıdayken asla zorla aşağı kaydırılmaz; bunun yerine nazik
///   bir "N yeni mesaj" göstergesi çıkar.
class ChatFeed extends StatefulWidget {
  const ChatFeed({
    super.key,
    required this.live,
    this.loadOlder,
    this.window = 40,
    this.onLongPress,
    this.onTap,
    this.selectedIds = const <String>{},
    this.onAvatarTap,
    this.compact = false,
    this.bubbles = false,
    this.emptyText = 'Henüz mesaj yok.',
  });

  final List<ChatLine> live;
  final ChatPageLoader? loadOlder;
  final int window;
  final void Function(ChatLine line)? onLongPress;
  final void Function(ChatLine line)? onTap;
  final Set<String> selectedIds;
  /// Avatara/isme dokununca (ortak profil kartını açmak için).
  final void Function(ChatLine line)? onAvatarTap;
  final bool compact;
  /// Mesajlaşma uygulaması düzeni: kendi mesajın sağda altın balonda, diğerleri solda.
  final bool bubbles;
  final String emptyText;

  @override
  State<ChatFeed> createState() => _ChatFeedState();
}

class _ChatFeedState extends State<ChatFeed> {
  final ScrollController _sc = ScrollController();
  final List<ChatLine> _history = <ChatLine>[];
  bool _historyMode = false;
  bool _loading = false;
  bool _hasMore = true;
  int _unseen = 0;
  String _lastLiveId = '';

  @override
  void initState() {
    super.initState();
    _lastLiveId = widget.live.isEmpty ? '' : widget.live.last.id;
    _sc.addListener(() {
      if (_atBottom && _unseen > 0) setState(() => _unseen = 0);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _jumpBottom());
  }

  @override
  void dispose() {
    _sc.dispose();
    super.dispose();
  }

  bool get _atBottom => !_sc.hasClients || _sc.position.maxScrollExtent - _sc.offset < 40;

  void _jumpBottom({bool animate = false}) {
    if (!mounted || !_sc.hasClients) return;
    final target = _sc.position.maxScrollExtent;
    if (animate) {
      unawaited(_sc.animateTo(target, duration: const Duration(milliseconds: 220), curve: Curves.easeOut));
    } else {
      _sc.jumpTo(target);
    }
  }

  @override
  void didUpdateWidget(covariant ChatFeed old) {
    super.didUpdateWidget(old);
    final newest = widget.live.isEmpty ? '' : widget.live.last.id;
    if (newest == _lastLiveId) return;
    final idx = widget.live.indexWhere((l) => l.id == _lastLiveId);
    final added = idx < 0 ? 1 : widget.live.length - idx - 1;
    _lastLiveId = newest;
    final wasBottom = _atBottom;
    final mineNew = widget.live.isNotEmpty && widget.live.last.mine;
    if (wasBottom || mineNew) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _jumpBottom(animate: true));
    } else {
      setState(() => _unseen += added.clamp(1, 99).toInt());
    }
  }

  List<ChatLine> get _visible {
    final live = widget.live.length > widget.window ? widget.live.sublist(widget.live.length - widget.window) : widget.live;
    if (!_historyMode) return live;
    final ids = live.map((e) => e.id).toSet();
    return [..._history.where((h) => !ids.contains(h.id)), ...live];
  }

  Future<void> _older() async {
    final loader = widget.loadOlder;
    if (loader == null || _loading) return;
    final first = _visible.isEmpty ? '' : _visible.first.id;
    setState(() => _loading = true);
    try {
      final before = _sc.hasClients ? _sc.position.maxScrollExtent : 0.0;
      final (rows, more) = await loader(first);
      if (!mounted) return;
      setState(() {
        _historyMode = true;
        _history.insertAll(0, rows.where((r) => !_history.any((h) => h.id == r.id)));
        _hasMore = more;
      });
      // Okunan yer korunur: eklenen içerik kadar aşağı kaydır, zıplama yok.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_sc.hasClients) return;
        final grow = _sc.position.maxScrollExtent - before;
        if (grow > 0) _sc.jumpTo(_sc.offset + grow);
      });
    } catch (_) {
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _backToLive() {
    setState(() {
      _historyMode = false;
      _history.clear();
      _hasMore = true;
      _unseen = 0;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _jumpBottom(animate: true));
  }

  @override
  Widget build(BuildContext context) {
    final rows = _visible;
    final fs = widget.compact ? 10.5 : 12.0;
    return Stack(children: [
      if (rows.isEmpty)
        Center(child: Text(widget.emptyText, style: const TextStyle(color: Colors.white38, fontSize: 11)))
      else
        ListView.builder(
          controller: _sc,
          padding: const EdgeInsets.only(top: 4, bottom: 8),
          itemCount: rows.length + (widget.loadOlder != null && _hasMore ? 1 : 0),
          itemBuilder: (context, i) {
            if (widget.loadOlder != null && _hasMore) {
              if (i == 0) {
                return Center(
                  child: TextButton.icon(
                    onPressed: _loading ? null : () => unawaited(_older()),
                    icon: _loading ? const SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.history_rounded, size: 14),
                    label: Text('Eski mesajlar', style: TextStyle(fontSize: fs - 1)),
                  ),
                );
              }
              i -= 1;
            }
            return _bubble(rows[i], fs);
          },
        ),
      if (_unseen > 0 || _historyMode)
        Positioned(
          bottom: 6,
          left: 0,
          right: 0,
          child: Center(
            child: GestureDetector(
              onTap: _backToLive,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(color: const Color(0xF220153F), borderRadius: BorderRadius.circular(14), border: Border.all(color: OkeyXColors.neon.withValues(alpha: .5))),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.arrow_downward_rounded, size: 13, color: OkeyXColors.neon),
                  const SizedBox(width: 4),
                  Text(_unseen > 0 ? '$_unseen yeni mesaj' : 'Son mesajlara dön', style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, color: OkeyXColors.neon)),
                ]),
              ),
            ),
          ),
        ),
    ]);
  }

  Widget _bubble(ChatLine l, double fs) {
    final selected = widget.selectedIds.contains(l.id);
    if (widget.bubbles) return _chatBubble(l, fs, selected);
    final t = DateTime.fromMillisecondsSinceEpoch(l.at * 1000);
    final time = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    final ring = chatFrameColor(l.frameId);
    final avatar = widget.compact ? 20.0 : 26.0;
    final fxMark = chatFxEmoji(l.chatFx);
    return GestureDetector(
      onTap: widget.onTap == null ? null : () => widget.onTap!(l),
      onLongPress: widget.onLongPress == null || l.deleted ? null : () => widget.onLongPress!(l),
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 2),
        padding: EdgeInsets.symmetric(horizontal: 8, vertical: widget.compact ? 4 : 6),
        decoration: selected
            ? BoxDecoration(color: OkeyXColors.mint.withValues(alpha: .10), borderRadius: BorderRadius.circular(10), border: Border.all(color: OkeyXColors.mint.withValues(alpha: .8)))
            : l.deleted
                ? BoxDecoration(color: Colors.white.withValues(alpha: .02), borderRadius: BorderRadius.circular(10))
                : chatFxDecoration(l.chatFx, l.mine),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          GestureDetector(onTap: widget.onAvatarTap == null || l.playerId.isEmpty ? null : () => widget.onAvatarTap!(l), child: Stack(clipBehavior: Clip.none, children: [
            Container(
              padding: EdgeInsets.all(ring == null ? 0 : 1.6),
              decoration: ring == null ? null : BoxDecoration(shape: BoxShape.circle, border: Border.all(color: ring, width: 1.6)),
              child: OkxAvatar(name: l.name, imageUrl: l.avatarUrl, size: avatar),
            ),
            if (l.online)
              Positioned(right: -1, bottom: -1, child: Container(width: 7, height: 7, decoration: BoxDecoration(shape: BoxShape.circle, color: OkeyXColors.neon, border: Border.all(color: Colors.black, width: 1)))),
          ])),
          const SizedBox(width: 7),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                if (storeArt(l.badgeId) != null)
                  Padding(padding: const EdgeInsets.only(right: 3), child: Image.asset(storeArt(l.badgeId)!, width: fs + 5, height: fs + 5, filterQuality: FilterQuality.medium))
                else if (l.badgeEmoji != null) Padding(padding: const EdgeInsets.only(right: 3), child: Text(l.badgeEmoji!, style: TextStyle(fontSize: fs - 1))),
                Flexible(child: chatName(l.name, l.nameColor, size: fs - 1.5, fallback: l.mine ? OkeyXColors.mint : OkeyXColors.gold)),
                if (l.elite) ...[
                  const SizedBox(width: 4),
                  VipPlate.pass(height: fs + 2),
                ],
                if (l.badge != null) ...[
                  const SizedBox(width: 4),
                  if (RegExp(r'^VIP \d+$').hasMatch(l.badge!)) VipPlate(level: int.parse(l.badge!.substring(4)), height: fs + 2) else _tag(l.badge!, OkeyXColors.gold, fs),
                ],
                if (l.title != null) ...[
                  const SizedBox(width: 4),
                  Flexible(child: Text('«${l.title}»', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: fs - 3, fontStyle: FontStyle.italic, fontWeight: FontWeight.w800, color: const Color(0xFFE9C46A)))),
                ],
                const Spacer(),
                // Mağaza sohbet efekti: görselli olanlar mesajın yanında zıplayarak belirir.
                if (!l.deleted && storeArt(l.chatFx) != null)
                  AnimatedSticker(key: ValueKey('fx-${l.id}'), asset: storeArt(l.chatFx)!, size: fs + 12, liveFor: const Duration(seconds: 3), sparkles: false, reduced: MediaQuery.maybeDisableAnimationsOf(context) ?? false)
                else if (fxMark.isNotEmpty && !l.deleted) Text(fxMark, style: TextStyle(fontSize: fs - 3)),
                Text(time, style: TextStyle(fontSize: fs - 3, color: Colors.white30)),
                if (l.mine && l.seen) ...[
                  const SizedBox(width: 3),
                  Icon(Icons.done_all_rounded, size: fs, color: OkeyXColors.neon),
                ],
              ]),
              if (l.replyName != null && !l.deleted)
                Container(
                  margin: const EdgeInsets.only(top: 3, bottom: 2),
                  padding: const EdgeInsets.fromLTRB(7, 3, 7, 3),
                  decoration: BoxDecoration(color: Colors.black.withValues(alpha: .22), borderRadius: BorderRadius.circular(7), border: const Border(left: BorderSide(color: OkeyXColors.gold, width: 2.5))),
                  child: Text('${l.replyName}: ${(l.replyText ?? '').isEmpty ? 'silinmiş mesaj' : l.replyText}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: fs - 2, color: Colors.white60)),
                ),
              const SizedBox(height: 1),
              if (l.deleted)
                Text('Bu mesaj silindi.', style: TextStyle(fontSize: fs, color: Colors.white30, fontStyle: FontStyle.italic))
              else ...[
                if (l.stickerEmoji != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2, bottom: 2),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Text(l.stickerEmoji!, style: TextStyle(fontSize: widget.compact ? 26 : 34)),
                      if (l.stickerLabel != null) ...[
                        const SizedBox(width: 6),
                        Flexible(child: Text(l.stickerLabel!, style: TextStyle(fontSize: fs, fontWeight: FontWeight.w900, color: OkeyXColors.cream))),
                      ],
                    ]),
                  ),
                if (l.text.isNotEmpty) (okxSticker(l.text) != null ? AnimatedSticker(key: ValueKey('st-${l.id}'), asset: okxSticker(l.text)!, size: 56, reduced: MediaQuery.maybeDisableAnimationsOf(context) ?? false) : Text(l.text, style: TextStyle(fontSize: fs, color: Colors.white.withValues(alpha: .85)))),
              ],
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _chatBubble(ChatLine l, double fs, bool selected) {
    final t = DateTime.fromMillisecondsSinceEpoch(l.at * 1000);
    final time = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    final mine = l.mine;
    final body = l.deleted
        ? Text('Bu mesaj silindi.', style: TextStyle(fontSize: fs, color: Colors.white38, fontStyle: FontStyle.italic))
        : Column(crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            if (l.stickerEmoji != null) Text(l.stickerEmoji!, style: const TextStyle(fontSize: 26)),
            if (l.stickerLabel != null) Text(l.stickerLabel!, style: TextStyle(fontSize: fs, fontWeight: FontWeight.w900, color: mine ? const Color(0xFF2A1A05) : OkeyXColors.cream)),
            if (l.text.isNotEmpty) (okxSticker(l.text) != null ? AnimatedSticker(key: ValueKey('st-${l.id}'), asset: okxSticker(l.text)!, size: 64, reduced: MediaQuery.maybeDisableAnimationsOf(context) ?? false) : Text(l.text, style: TextStyle(fontSize: fs + .5, height: 1.25, fontWeight: FontWeight.w700, color: mine ? const Color(0xFF2A1A05) : Colors.white.withValues(alpha: .92)))),
          ]);
    final bubble = Container(
      constraints: const BoxConstraints(maxWidth: 260),
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
      decoration: BoxDecoration(
        gradient: mine ? const LinearGradient(colors: [Color(0xFFFFE08A), Color(0xFFF2B33D)]) : const LinearGradient(colors: [Color(0xFF3A2470), Color(0xFF2A1A55)]),
        borderRadius: BorderRadius.only(topLeft: const Radius.circular(14), topRight: const Radius.circular(14), bottomLeft: Radius.circular(mine ? 14 : 4), bottomRight: Radius.circular(mine ? 4 : 14)),
        border: Border.all(color: mine ? const Color(0xFFFFF1C2) : const Color(0x33FFFFFF)),
        boxShadow: const [BoxShadow(color: Color(0x44000000), blurRadius: 6, offset: Offset(0, 2))],
      ),
      child: Column(crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        if (!mine) chatName(l.name, l.nameColor, size: fs - 1, fallback: OkeyXColors.gold),
        body,
        Text(time, style: TextStyle(fontSize: fs - 3.5, color: mine ? const Color(0x99402A05) : Colors.white30)),
      ]),
    );
    return GestureDetector(
      onTap: widget.onTap == null ? null : () => widget.onTap!(l),
      onLongPress: widget.onLongPress == null || l.deleted ? null : () => widget.onLongPress!(l),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: DecoratedBox(
          decoration: selected ? BoxDecoration(color: OkeyXColors.mint.withValues(alpha: .10), borderRadius: BorderRadius.circular(16), border: Border.all(color: OkeyXColors.mint.withValues(alpha: .8))) : const BoxDecoration(),
          child: Padding(
            padding: selected ? const EdgeInsets.all(3) : EdgeInsets.zero,
            child: Row(mainAxisAlignment: mine ? MainAxisAlignment.end : MainAxisAlignment.start, crossAxisAlignment: CrossAxisAlignment.end, children: [
              if (!mine) ...[GestureDetector(onTap: widget.onAvatarTap == null || l.playerId.isEmpty ? null : () => widget.onAvatarTap!(l), child: OkxAvatar(name: l.name, imageUrl: l.avatarUrl, size: 24)), const SizedBox(width: 6)],
              Flexible(child: bubble),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _tag(String text, Color color, double fs) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(5), color: color.withValues(alpha: .15)),
        child: Text(text, style: TextStyle(fontSize: fs - 4, fontWeight: FontWeight.w900, color: color)),
      );
}
