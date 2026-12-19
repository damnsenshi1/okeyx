import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_theme.dart';
import '../../core/live_hub.dart';
import '../../design/okx_assets.dart';
import '../../design/store_art.dart';
import '../../widgets/chat_feed.dart';
import '../../widgets/okx_ds.dart';
import '../../widgets/okx_kit.dart';
import '../lobby/lobby_api.dart';
import 'assistant_screen.dart';
import 'chat_screen.dart';
import 'social_sheets.dart';

/// Özel mesajlar (20.11.24): sohbet listesi + gizlilik tercihi.
class DmInboxScreen extends StatefulWidget {
  const DmInboxScreen({super.key, required this.api});
  final LobbyApiClient api;

  @override
  State<DmInboxScreen> createState() => _DmInboxScreenState();
}

class _DmInboxScreenState extends State<DmInboxScreen> {
  List<Map<String, dynamic>> _rows = const [];
  String _pref = 'everyone';
  bool _loading = true;
  String? _error;
  StreamSubscription<Map<String, dynamic>>? _sub;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    _sub = LiveHub.instance.events.listen((ev) {
      final t = '${ev['type']}';
      if (t == 'dm' || t == 'dm_delete' || t == 'live_connected') unawaited(_load());
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final out = await widget.api.dmConversations();
      if (!mounted) return;
      setState(() {
        _rows = (out['conversations'] is List ? out['conversations'] as List : const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
        _pref = '${out['dm_pref'] ?? 'everyone'}';
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = socialError(e);
        });
      }
    }
  }

  Future<void> _setPref(String p) async {
    try {
      await widget.api.dmSetPref(p);
      if (mounted) setState(() => _pref = p);
    } catch (e) {
      if (mounted) socialToast(context, socialError(e));
    }
  }

  String _ago(int at) {
    if (at <= 0) return '';
    final d = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(at * 1000));
    if (d.inMinutes < 1) return 'şimdi';
    if (d.inHours < 1) return '${d.inMinutes} dk';
    if (d.inDays < 1) return '${d.inHours} sa';
    return '${d.inDays} g';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: OkeyXColors.ink,
      body: OkxRoom(
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
            child: Column(children: [
              OkxScreenHeader(
                title: 'Mesajlar',
                subtitle: 'Arkadaşlarınla ve oyuncularla özel yazış',
                onBack: () => Navigator.of(context).maybePop(),
                actions: [
                  OkxButton.ghost(
                    label: 'GENEL SOHBET',
                    icon: Icons.public_rounded,
                    height: 38,
                    fontSize: 11,
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => CommunityChatScreen(api: widget.api))),
                  ),
                  const SizedBox(width: 6),
                  OkxButton(
                    label: 'ASİSTAN',
                    icon: Icons.support_agent_rounded,
                    height: 38,
                    fontSize: 11,
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => AssistantScreen(api: widget.api))),
                  ),
                ],
              ),
              Row(children: [
                const Text('Kimler yazabilir:', style: OkxText.subtitle),
                const SizedBox(width: 8),
                OkxTabs(
                  labels: const ['Herkes', 'Arkadaşlar', 'Kimse'],
                  index: const ['everyone', 'friends', 'nobody'].indexOf(_pref).clamp(0, 2),
                  onChanged: (i) => unawaited(_setPref(const ['everyone', 'friends', 'nobody'][i])),
                ),
              ]),
              const SizedBox(height: 8),
              Expanded(
                child: _loading
                    ? const OkxStatusView(kind: OkxStatusKind.loading, message: 'Mesajlar yükleniyor…')
                    : _error != null
                        ? OkxStatusView(kind: OkxStatusKind.error, message: _error!, actionLabel: 'TEKRAR DENE', onAction: () => unawaited(_load()))
                        : _rows.isEmpty
                            ? const OkxStatusView(kind: OkxStatusKind.empty, message: 'Henüz özel mesajın yok.\nArkadaşlar ekranından ya da sohbette bir oyuncuya dokunarak yazabilirsin.')
                            : RefreshIndicator(
                                onRefresh: _load,
                                color: OkeyXColors.gold,
                                child: ListView.separated(
                                  itemCount: _rows.length,
                                  separatorBuilder: (_, __) => const SizedBox(height: 6),
                                  itemBuilder: (_, i) => _row(_rows[i]),
                                ),
                              ),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _row(Map<String, dynamic> r) {
    final p = r['player'] is Map ? Map<String, dynamic>.from(r['player'] as Map) : const <String, dynamic>{};
    final cos = p['cosmetics'] is Map ? Map<String, dynamic>.from(p['cosmetics'] as Map) : const <String, dynamic>{};
    final last = r['last'] is Map ? Map<String, dynamic>.from(r['last'] as Map) : null;
    final unread = (r['unread'] as num?)?.toInt() ?? 0;
    final name = '${p['name'] ?? 'Oyuncu'}';
    final sticker = last?['sticker'] is Map ? Map<String, dynamic>.from(last!['sticker'] as Map) : null;
    final preview = last == null
        ? ''
        : last['deleted'] == true
            ? 'Mesaj silindi'
            : '${last['mine'] == true ? 'Sen: ' : ''}${'${last['text'] ?? ''}'.isNotEmpty ? last['text'] : '${sticker?['emoji'] ?? ''} ${sticker?['label'] ?? ''}'}';
    final nameColor = cos['name_color'] is Map ? '${(cos['name_color'] as Map)['color']}' : null;
    return OkxPressable(
      pressedScale: .98,
      onTap: () async {
        await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => DmThreadScreen(api: widget.api, otherId: '${p['id']}', otherName: name, otherAvatar: p['avatar_url'] == null ? null : '${p['avatar_url']}')));
        unawaited(_load());
      },
      onLongPress: () async {
        final hide = await showDialog<bool>(
          context: context,
          builder: (c) => OkxAlert(
            title: const Text('Sohbeti listeden kaldır'),
            content: Text('$name ile sohbet listenden kaldırılsın mı? Yeni mesaj gelirse tekrar görünür.'),
            actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Vazgeç')), TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Kaldır'))],
          ),
        );
        if (hide == true) {
          await widget.api.dmHide('${p['id']}');
          unawaited(_load());
        }
      },
      child: OkxPill(
        padding: const EdgeInsets.fromLTRB(8, 8, 12, 8),
        child: Row(children: [
          Stack(clipBehavior: Clip.none, children: [
            Container(
              padding: const EdgeInsets.all(1.8),
              decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: chatFrameColor(cos['frame'] is Map ? '${(cos['frame'] as Map)['id']}' : null) ?? Colors.transparent, width: 1.8)),
              child: OkxAvatar(name: name, imageUrl: p['avatar_url'] == null ? null : '${p['avatar_url']}', size: 40),
            ),
            if (p['online'] == true)
              Positioned(right: 0, bottom: 0, child: Container(width: 10, height: 10, decoration: BoxDecoration(shape: BoxShape.circle, color: OkeyXColors.neon, border: Border.all(color: Colors.black, width: 1.4)))),
          ]),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                if (cos['badge'] is Map && storeArt('${(cos['badge'] as Map)['id'] ?? ''}') != null)
                  Padding(padding: const EdgeInsets.only(right: 4), child: Image.asset(storeArt('${(cos['badge'] as Map)['id']}')!, width: 18, height: 18))
                else if (cos['badge'] is Map) Text('${(cos['badge'] as Map)['emoji'] ?? ''} ', style: const TextStyle(fontSize: 13)),
                Flexible(child: chatName(name, nameColor == 'null' ? null : nameColor, size: 14)),
                const Spacer(),
                Text(_ago((r['updated_at'] as num?)?.toInt() ?? 0), style: const TextStyle(fontSize: 10.5, color: Colors.white38)),
              ]),
              const SizedBox(height: 2),
              Text(preview, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: unread > 0 ? Colors.white : Colors.white60, fontWeight: unread > 0 ? FontWeight.w800 : FontWeight.w500)),
            ]),
          ),
          if (unread > 0) ...[const SizedBox(width: 8), OkxBadge(count: unread)],
        ]),
      ),
    );
  }
}

/// İki oyuncu arasındaki yazışma.
class DmThreadScreen extends StatefulWidget {
  const DmThreadScreen({super.key, required this.api, required this.otherId, required this.otherName, this.otherAvatar});
  final LobbyApiClient api;
  final String otherId;
  final String otherName;
  final String? otherAvatar;

  @override
  State<DmThreadScreen> createState() => _DmThreadScreenState();
}

class _DmThreadScreenState extends State<DmThreadScreen> {
  final List<Map<String, dynamic>> _msgs = [];
  Map<String, dynamic> _player = const {};
  String _cid = '';
  int _theirRead = 0;
  bool _loading = true;
  bool _hasMore = false;
  bool _sending = false;
  String? _error;
  ChatLine? _replyTo;
  final Set<String> _selectedIds = <String>{};
  int _feedGeneration = 0;
  final _input = TextEditingController();
  StreamSubscription<Map<String, dynamic>>? _sub;

  String get _me => widget.api.playerId;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    _sub = LiveHub.instance.events.listen(_onEvent);
  }

  @override
  void dispose() {
    _sub?.cancel();
    _input.dispose();
    super.dispose();
  }

  void _onEvent(Map<String, dynamic> ev) {
    if (!mounted) return;
    final t = '${ev['type']}';
    if (t == 'dm' && ('${ev['from']}' == widget.otherId || '${ev['to']}' == widget.otherId)) {
      final m = Map<String, dynamic>.from(ev['message'] as Map);
      if (_msgs.any((x) => '${x['id']}' == '${m['id']}')) return;
      setState(() => _msgs.add({...m, 'mine': '${m['from']}' == _me}));
      // Açık yazışmada gelen mesaj okunmuş sayılır.
      if ('${m['from']}' == widget.otherId) unawaited(widget.api.dmHistory(widget.otherId, limit: 1).catchError((_) => <String, dynamic>{}));
    } else if (t == 'dm_delete' && '${ev['conversation_id']}' == _cid) {
      setState(() {
        for (var i = 0; i < _msgs.length; i++) {
          if ('${_msgs[i]['id']}' == '${ev['message_id']}') _msgs[i] = {..._msgs[i], 'deleted': true, 'text': ''};
        }
      });
    } else if (t == 'dm_read' && '${ev['conversation_id']}' == _cid) {
      setState(() => _theirRead = (ev['at'] as num?)?.toInt() ?? _theirRead);
    } else if (t == 'live_connected') {
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    try {
      final out = await widget.api.dmHistory(widget.otherId);
      if (!mounted) return;
      setState(() {
        _msgs
          ..clear()
          ..addAll((out['messages'] is List ? out['messages'] as List : const []).map((e) => Map<String, dynamic>.from(e as Map)));
        _player = out['player'] is Map ? Map<String, dynamic>.from(out['player'] as Map) : const {};
        _cid = '${out['conversation_id'] ?? ''}';
        _theirRead = (out['their_read_at'] as num?)?.toInt() ?? 0;
        _hasMore = out['has_more'] == true;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = socialError(e);
        });
      }
    }
  }

  ChatLine _line(Map<String, dynamic> m) {
    final mine = m['mine'] == true || '${m['from']}' == _me;
    final at = (m['at'] as num?)?.toInt() ?? 0;
    return ChatLine.fromMessage(
      {
        ...m,
        'player_id': m['from'],
        'avatar_url': mine ? null : (_player['avatar_url'] ?? widget.otherAvatar),
        if (!mine && _player['cosmetics'] != null) 'cosmetics': _player['cosmetics'],
      },
      myId: _me,
      seen: mine && _theirRead >= at,
    );
  }

  void _toggleSelection(ChatLine line) {
    if (!line.mine) return;
    if (!_selectedIds.contains(line.id) && _selectedIds.length >= 50) {
      socialToast(context, 'Bir seferde en fazla 50 mesaj seçebilirsin.');
      return;
    }
    setState(() {
      if (!_selectedIds.remove(line.id)) _selectedIds.add(line.id);
    });
  }

  Future<void> _send({String? sticker, String? quick}) async {
    final text = quick ?? _input.text.trim();
    if ((text.isEmpty && sticker == null) || _sending) return;
    setState(() => _sending = true);
    try {
      final out = await widget.api.dmSend(widget.otherId, sticker != null ? '' : text, replyTo: _replyTo?.id ?? '', sticker: sticker ?? '');
      if (out['ok'] == true) {
        if (quick == null && sticker == null) _input.clear();
        final m = Map<String, dynamic>.from(out['message'] as Map);
        setState(() {
          _replyTo = null;
          _cid = '${out['conversation_id'] ?? _cid}';
          if (!_msgs.any((x) => '${x['id']}' == '${m['id']}')) _msgs.add(m);
        });
      }
    } catch (e) {
      if (mounted) socialToast(context, socialError(e));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _actions(ChatLine l) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.reply_rounded, color: OkeyXColors.gold), title: const Text('Yanıtla'), onTap: () => Navigator.pop(c, 'reply')),
          if (l.mine && !l.deleted) ListTile(leading: const Icon(Icons.checklist_rounded, color: OkeyXColors.neon), title: const Text('Mesajı seç'), onTap: () => Navigator.pop(c, 'select')),
          if (l.mine) ListTile(leading: const Icon(Icons.delete_rounded, color: OkeyXColors.danger), title: const Text('Mesajımı sil'), onTap: () => Navigator.pop(c, 'delete')),
          if (!l.mine) ListTile(leading: const Icon(Icons.flag_rounded, color: OkeyXColors.amber), title: const Text('Mesajı şikâyet et'), onTap: () => Navigator.pop(c, 'report')),
        ]),
      ),
    );
    if (choice == null || !mounted) return;
    try {
      if (choice == 'reply') {
        setState(() => _replyTo = l);
      } else if (choice == 'select') {
        _toggleSelection(l);
      } else if (choice == 'delete') {
        await widget.api.dmDelete(widget.otherId, l.id);
        setState(() {
          for (var i = 0; i < _msgs.length; i++) {
            if ('${_msgs[i]['id']}' == l.id) _msgs[i] = {..._msgs[i], 'deleted': true, 'text': ''};
          }
          _feedGeneration++;
        });
        await _load();
      } else if (choice == 'report') {
        await showReportSheet(context, widget.api, targetId: widget.otherId, targetName: widget.otherName, channel: 'dm', messageId: l.id, source: 'dm');
      }
    } catch (e) {
      if (mounted) socialToast(context, socialError(e));
    }
  }

  Future<void> _deleteSelected() async {
    final ids = _selectedIds.toList(growable: false);
    if (ids.isEmpty) return;
    try {
      await widget.api.dmDeleteMany(widget.otherId, ids);
      if (!mounted) return;
      setState(() {
        for (var i = 0; i < _msgs.length; i++) {
          if (ids.contains('${_msgs[i]['id']}')) _msgs[i] = {..._msgs[i], 'deleted': true, 'text': ''};
        }
        _selectedIds.clear();
        _feedGeneration++;
      });
      await _load();
    } catch (e) {
      if (mounted) socialToast(context, socialError(e));
    }
  }

  Future<void> _clearThread() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Yazışmayı temizle?'),
        content: const Text('Bu işlem yalnızca senin yazışma geçmişini gizler; karşı tarafın mesajları silinmez.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Vazgeç')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Temizle')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await widget.api.dmClear(widget.otherId);
      if (!mounted) return;
      setState(() {
        _msgs.clear();
        _selectedIds.clear();
        _feedGeneration++;
      });
    } catch (e) {
      if (mounted) socialToast(context, socialError(e));
    }
  }

  Future<void> _menu() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.cleaning_services_rounded, color: OkeyXColors.amber), title: const Text('Yazışmayı temizle'), onTap: () => Navigator.pop(c, 'clear')),
          ListTile(leading: const Icon(Icons.flag_rounded, color: OkeyXColors.amber), title: Text('${widget.otherName} adlı oyuncuyu şikâyet et'), onTap: () => Navigator.pop(c, 'report')),
          ListTile(leading: const Icon(Icons.block_rounded, color: OkeyXColors.danger), title: const Text('Engelle'), onTap: () => Navigator.pop(c, 'block')),
        ]),
      ),
    );
    if (choice == null || !mounted) return;
    if (choice == 'clear') {
      await _clearThread();
    } else if (choice == 'report') {
      await showReportSheet(context, widget.api, targetId: widget.otherId, targetName: widget.otherName, source: 'dm');
    } else if (choice == 'block') {
      try {
        await widget.api.setBlock(widget.otherId, true);
        if (mounted) {
          socialToast(context, '${widget.otherName} engellendi.');
          Navigator.of(context).maybePop();
        }
      } catch (e) {
        if (mounted) socialToast(context, socialError(e));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final online = _player['online'] == true;
    return Scaffold(
      backgroundColor: OkeyXColors.ink,
      body: OkxRoom(
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
            child: Column(children: [
              Row(children: [
                OkxRoundIconButton(icon: OkxIcon.back, size: 38, onTap: () => Navigator.of(context).maybePop(), tooltip: 'Geri'),
                const SizedBox(width: 10),
                OkxAvatar(name: widget.otherName, imageUrl: '${_player['avatar_url'] ?? widget.otherAvatar ?? ''}'.isEmpty ? null : '${_player['avatar_url'] ?? widget.otherAvatar}', size: 36),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(widget.otherName, maxLines: 1, overflow: TextOverflow.ellipsis, style: OkxText.title),
                    Text(online ? 'Çevrimiçi' : 'Çevrimdışı', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: online ? OkeyXColors.neon : Colors.white38)),
                  ]),
                ),
                if (_selectedIds.isNotEmpty) ...[
                  Text('${_selectedIds.length}', style: const TextStyle(color: OkeyXColors.neon, fontWeight: FontWeight.w900)),
                  IconButton(onPressed: () => setState(_selectedIds.clear), icon: const Icon(Icons.close_rounded, color: Colors.white70), tooltip: 'Seçimi temizle'),
                  IconButton(onPressed: () => unawaited(_deleteSelected()), icon: const Icon(Icons.delete_sweep_rounded, color: OkeyXColors.danger), tooltip: 'Seçilenleri sil'),
                ] else
                  OkxRoundIconButton(icon: OkxIcon.settings, size: 38, tooltip: 'Seçenekler', onTap: () => unawaited(_menu()), child: const Icon(Icons.more_vert_rounded, color: Color(0xFFFFD45A))),
              ]),
              const SizedBox(height: 8),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
                  decoration: BoxDecoration(color: const Color(0xCC130832), borderRadius: BorderRadius.circular(16), border: Border.all(color: OkeyXColors.gold.withValues(alpha: .22))),
                  child: _loading
                      ? const Center(child: CircularProgressIndicator(color: OkeyXColors.gold))
                      : _error != null
                          ? Center(child: Text(_error!, style: const TextStyle(color: OkeyXColors.muted)))
                          : ChatFeed(
                              key: ValueKey('$_cid:$_feedGeneration'),
                              window: 80,
                              live: _msgs.map(_line).toList(),
                              emptyText: '${widget.otherName} ile ilk mesajı sen yaz 👋',
                              loadOlder: _hasMore
                                  ? (before) async {
                                      final out = await widget.api.dmHistory(widget.otherId, before: before, limit: 30);
                                      final rows = (out['messages'] is List ? out['messages'] as List : const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
                                      return (rows.map(_line).toList(), out['has_more'] == true);
                                    }
                                  : null,
                              onLongPress: (l) => unawaited(_actions(l)),
                              onTap: _selectedIds.isEmpty ? null : _toggleSelection,
                              selectedIds: _selectedIds,
                            ),
                ),
              ),
              if (_replyTo != null)
                Container(
                  margin: const EdgeInsets.only(top: 6),
                  padding: const EdgeInsets.fromLTRB(10, 5, 4, 5),
                  decoration: BoxDecoration(color: const Color(0xCC221151), borderRadius: BorderRadius.circular(10), border: const Border(left: BorderSide(color: OkeyXColors.gold, width: 3))),
                  child: Row(children: [
                    Expanded(child: Text('${_replyTo!.name}: ${_replyTo!.text.isEmpty ? (_replyTo!.stickerLabel ?? '') : _replyTo!.text}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, color: Colors.white70))),
                    IconButton(visualDensity: VisualDensity.compact, onPressed: () => setState(() => _replyTo = null), icon: const Icon(Icons.close_rounded, size: 16, color: Colors.white54)),
                  ]),
                ),
              const SizedBox(height: 8),
              Row(children: [
                OkxRoundIconButton(
                  icon: OkxIcon.chat,
                  size: 40,
                  tooltip: 'Çıkartma ve hazır mesaj',
                  onTap: _sending
                      ? null
                      : () async {
                          final pick = await showStickerSheet(context, widget.api);
                          if (pick != null) await _send(sticker: pick['sticker'], quick: pick['text']);
                        },
                  child: const Text('😊', style: TextStyle(fontSize: 18)),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _input,
                    maxLength: 500,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => unawaited(_send()),
                    decoration: InputDecoration(
                      counterText: '',
                      isDense: true,
                      filled: true,
                      fillColor: const Color(0xCC1A0B43),
                      hintText: '${widget.otherName} adlı oyuncuya yaz…',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                OkxButton.green(label: 'GÖNDER', icon: Icons.send_rounded, height: 40, fontSize: 11.5, onTap: _sending ? null : () => unawaited(_send())),
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Lobi alt barındaki "Mesaj" rozeti için okunmamış özel mesaj sayısı.
Future<int> dmUnreadCount(LobbyApiClient api) async {
  try {
    final out = await api.dmConversations();
    return (out['unread_total'] as num?)?.toInt() ?? 0;
  } catch (_) {
    return 0;
  }
}
