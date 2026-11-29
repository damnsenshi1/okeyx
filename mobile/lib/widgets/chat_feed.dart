import 'dart:async';

import 'package:flutter/material.dart';

import '../core/app_theme.dart';
import 'okx_kit.dart';

/// Tek bir sohbet mesajının ekran modeli (masa, global, kulüp, izleyici).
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
}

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
    this.compact = false,
    this.emptyText = 'Henüz mesaj yok.',
  });

  final List<ChatLine> live;
  final ChatPageLoader? loadOlder;
  final int window;
  final void Function(ChatLine line)? onLongPress;
  final bool compact;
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
                decoration: BoxDecoration(color: const Color(0xF2163A2A), borderRadius: BorderRadius.circular(14), border: Border.all(color: OkeyXColors.neon.withValues(alpha: .5))),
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
    final t = DateTime.fromMillisecondsSinceEpoch(l.at * 1000);
    final time = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    return GestureDetector(
      onLongPress: widget.onLongPress == null || l.deleted ? null : () => widget.onLongPress!(l),
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 2),
        padding: EdgeInsets.symmetric(horizontal: 8, vertical: widget.compact ? 4 : 6),
        decoration: BoxDecoration(
          color: l.mine ? OkeyXColors.mint.withValues(alpha: .09) : Colors.white.withValues(alpha: .035),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Stack(clipBehavior: Clip.none, children: [
            OkxAvatar(name: l.name, imageUrl: l.avatarUrl, size: widget.compact ? 20 : 26),
            if (l.online)
              Positioned(right: -1, bottom: -1, child: Container(width: 7, height: 7, decoration: BoxDecoration(shape: BoxShape.circle, color: OkeyXColors.neon, border: Border.all(color: Colors.black, width: 1)))),
          ]),
          const SizedBox(width: 7),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Flexible(child: Text(l.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: fs - 1.5, fontWeight: FontWeight.w900, color: l.mine ? OkeyXColors.mint : OkeyXColors.gold))),
                if (l.badge != null) ...[
                  const SizedBox(width: 4),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(5), color: OkeyXColors.gold.withValues(alpha: .15)),
                    child: Text(l.badge!, style: TextStyle(fontSize: fs - 4, fontWeight: FontWeight.w900, color: OkeyXColors.gold)),
                  ),
                ],
                const Spacer(),
                Text(time, style: TextStyle(fontSize: fs - 3, color: Colors.white30)),
              ]),
              const SizedBox(height: 1),
              Text(l.deleted ? 'Bu mesaj yönetim tarafından kaldırıldı.' : l.text,
                  style: TextStyle(fontSize: fs, color: l.deleted ? Colors.white30 : Colors.white.withValues(alpha: .85), fontStyle: l.deleted ? FontStyle.italic : FontStyle.normal)),
            ]),
          ),
        ]),
      ),
    );
  }
}
