import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_theme.dart';
import '../../core/live_hub.dart';
import '../../design/okx_assets.dart';
import '../../widgets/chat_feed.dart';
import '../../widgets/okx_ds.dart';
import '../../widgets/okx_kit.dart';
import '../lobby/lobby_api.dart';
import 'player_profile_sheet.dart';
import 'assistant_screen.dart';
import 'dm_screen.dart';
import 'social_sheets.dart';

/// Global ve kulüp sohbeti. Yeni mesajlar canlı hattan gelir; ekranda son
/// mesajlar tutulur, eskiler sayfalı yüklenir. Susturma, ban, küfür filtresi
/// ve anti-spam sunucuda uygulanır. 20.11.24: yanıt, çıkartma, hazır mesaj,
/// kendi mesajını silme, kategorili şikâyet, özel mesaja geçiş, kozmetikler.
class CommunityChatScreen extends StatefulWidget {
  const CommunityChatScreen({super.key, required this.api, this.initialChannel = 'global', this.staff = false});
  final LobbyApiClient api;
  final String initialChannel;
  final bool staff;

  @override
  State<CommunityChatScreen> createState() => _CommunityChatScreenState();
}

class _CommunityChatScreenState extends State<CommunityChatScreen> {
  late String _channel = widget.initialChannel;
  final Map<String, List<Map<String, dynamic>>> _live = {'global': [], 'club': []};
  final Map<String, bool> _loaded = {};
  final Map<String, String> _errors = {};
  String _clubRole = 'member';
  int _online = 0;
  final _input = TextEditingController();
  bool _sending = false;
  ChatLine? _replyTo;
  final Set<String> _selectedIds = <String>{};
  int _feedGeneration = 0;
  StreamSubscription<Map<String, dynamic>>? _sub;

  @override
  void initState() {
    super.initState();
    unawaited(_load(_channel));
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
    final type = '${ev['type']}';
    if (type == 'chat') {
      final ch = '${ev['channel']}';
      final m = Map<String, dynamic>.from(ev['message'] as Map);
      final rows = _live[ch];
      if (rows == null || rows.any((x) => '${x['id']}' == '${m['id']}')) return;
      setState(() {
        rows.add(m);
        if (rows.length > 120) rows.removeRange(0, rows.length - 120);
      });
    } else if (type == 'chat_delete') {
      final rows = _live['${ev['channel']}'];
      if (rows == null) return;
      setState(() {
        for (var i = 0; i < rows.length; i++) {
          if ('${rows[i]['id']}' == '${ev['message_id']}') rows[i] = {...rows[i], 'deleted': true, 'text': ''};
        }
      });
    } else if (type == 'cosmetics_changed') {
      // Kozmetik değişikliği eski mesajlara da anında yansır.
      final pid = '${ev['player_id']}';
      final cos = ev['cosmetics'];
      if (cos is! Map) return;
      setState(() {
        for (final rows in _live.values) {
          for (var i = 0; i < rows.length; i++) {
            if ('${rows[i]['player_id']}' == pid) rows[i] = {...rows[i], 'cosmetics': Map<String, dynamic>.from(cos)};
          }
        }
      });
    } else if (type == 'live_connected') {
      unawaited(_load(_channel));
    }
  }

  Future<void> _load(String ch) async {
    try {
      final out = await widget.api.chatHistory(ch, limit: 40);
      if (!mounted) return;
      setState(() {
        _live[ch] = _rows(out['messages']);
        _loaded[ch] = true;
        _errors.remove(ch);
        _online = (out['online'] as num?)?.toInt() ?? _online;
        if (ch == 'club') _clubRole = '${out['my_role'] ?? 'member'}';
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _loaded[ch] = true;
          _errors[ch] = _friendly('$e');
        });
      }
    }
  }

  List<Map<String, dynamic>> _rows(dynamic v) => (v is List ? v : const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();

  String _friendly(String e) {
    if (e.contains('not_in_club')) return 'Kulüp sohbeti için önce bir kulübe katıl.';
    return socialError(e);
  }

  ChatLine _line(Map<String, dynamic> m) {
    final role = '${m['role'] ?? ''}';
    final clubRole = '${m['club_role'] ?? ''}';
    final badge = role.isNotEmpty && role != 'null'
        ? 'YETKİLİ'
        : clubRole == 'owner'
            ? 'KURUCU'
            : clubRole == 'officer'
                ? 'YÖNETİCİ'
                : ((m['vip_level'] as num?)?.toInt() ?? 0) > 0
                    ? 'VIP ${(m['vip_level'] as num).toInt()}'
                    : null;
    return ChatLine.fromMessage(m, myId: widget.api.playerId, badge: badge);
  }

  Future<void> _send({String? sticker, String? quick}) async {
    final text = quick ?? _input.text.trim();
    if ((text.isEmpty && sticker == null) || _sending) return;
    setState(() => _sending = true);
    try {
      final out = await widget.api.chatPost(_channel, sticker != null ? '' : text, replyTo: _replyTo?.id ?? '', sticker: sticker ?? '');
      if (out['ok'] == true) {
        if (quick == null && sticker == null) _input.clear();
        final m = Map<String, dynamic>.from(out['message'] as Map);
        final rows = _live[_channel]!;
        setState(() {
          _replyTo = null;
          if (!rows.any((x) => '${x['id']}' == '${m['id']}')) rows.add(m);
        });
      } else {
        _toast(_friendly('${out['code']}'));
      }
    } catch (e) {
      _toast(_friendly('$e'));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _pickSticker() async {
    final pick = await showStickerSheet(context, widget.api);
    if (pick == null || !mounted) return;
    await _send(sticker: pick['sticker'], quick: pick['text']);
  }

  void _toast(String m) => socialToast(context, m);

  bool get _canModerate => widget.staff || (_channel == 'club' && (_clubRole == 'owner' || _clubRole == 'officer'));

  void _toggleSelection(ChatLine line) {
    if (!line.mine) return;
    if (!_selectedIds.contains(line.id) && _selectedIds.length >= 50) {
      _toast('Bir seferde en fazla 50 mesaj seçebilirsin.');
      return;
    }
    setState(() {
      if (!_selectedIds.remove(line.id)) _selectedIds.add(line.id);
    });
  }

  Future<void> _actions(ChatLine l) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ListTile(title: Text(l.name, style: const TextStyle(fontWeight: FontWeight.w900)), subtitle: Text(l.text.isEmpty ? (l.stickerLabel ?? '') : l.text, maxLines: 2)),
            if (l.mine && !l.deleted) ListTile(leading: const Icon(Icons.checklist_rounded, color: OkeyXColors.neon), title: const Text('Mesajı seç'), onTap: () => Navigator.pop(c, 'select')),
            ListTile(leading: const Icon(Icons.reply_rounded, color: OkeyXColors.gold), title: const Text('Yanıtla'), onTap: () => Navigator.pop(c, 'reply')),
            if (!l.mine) ListTile(leading: const Icon(Icons.mail_rounded, color: OkeyXColors.gold), title: const Text('Özel mesaj gönder'), onTap: () => Navigator.pop(c, 'dm')),
            if (!l.mine) ListTile(leading: const Icon(Icons.flag_rounded, color: OkeyXColors.amber), title: const Text('Mesajı şikâyet et'), onTap: () => Navigator.pop(c, 'report')),
            if (!l.mine) ListTile(leading: const Icon(Icons.block_rounded, color: OkeyXColors.danger), title: const Text('Oyuncuyu engelle'), onTap: () => Navigator.pop(c, 'block')),
            if (l.mine) ListTile(leading: const Icon(Icons.delete_rounded, color: OkeyXColors.danger), title: const Text('Mesajımı sil'), onTap: () => Navigator.pop(c, 'delete')),
            if (!l.mine && _canModerate) ListTile(leading: const Icon(Icons.delete_sweep_rounded, color: OkeyXColors.danger), title: const Text('Mesajı kaldır (kayıt saklanır)'), onTap: () => Navigator.pop(c, 'delete')),
          ]),
        ),
      ),
    );
    if (choice == null || !mounted) return;
    try {
      if (choice == 'reply') {
        setState(() => _replyTo = l);
      } else if (choice == 'select') {
        _toggleSelection(l);
      } else if (choice == 'dm') {
        await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => DmThreadScreen(api: widget.api, otherId: l.playerId, otherName: l.name)));
      } else if (choice == 'report') {
        await showReportSheet(context, widget.api, targetId: l.playerId, targetName: l.name, channel: _channel, messageId: l.id, source: 'chat');
      } else if (choice == 'block') {
        await widget.api.setBlock(l.playerId, true);
        setState(() => _live[_channel]!.removeWhere((m) => '${m['player_id']}' == l.playerId));
        _toast('${l.name} engellendi; mesajlarını görmeyeceksin.');
      } else if (choice == 'delete') {
        await widget.api.chatDelete(_channel, l.id);
        setState(() {
          final rows = _live[_channel]!;
          for (var i = 0; i < rows.length; i++) {
            if ('${rows[i]['id']}' == l.id) rows[i] = {...rows[i], 'deleted': true, 'text': ''};
          }
          _feedGeneration++;
        });
        await _load(_channel);
      }
    } catch (e) {
      _toast(_friendly('$e'));
    }
  }

  Future<void> _deleteSelected() async {
    final ids = _selectedIds.toList(growable: false);
    if (ids.isEmpty) return;
    try {
      await widget.api.chatDeleteMany(_channel, ids);
      if (!mounted) return;
      setState(() {
        final rows = _live[_channel]!;
        for (var i = 0; i < rows.length; i++) {
          if (ids.contains('${rows[i]['id']}')) rows[i] = {...rows[i], 'deleted': true, 'text': ''};
        }
        _selectedIds.clear();
        _feedGeneration++;
      });
      await _load(_channel);
    } catch (e) {
      _toast(_friendly('$e'));
    }
  }

  Future<void> _clearChat() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Sohbeti temizle?'),
        content: const Text('Bu işlem yalnızca senin sohbet geçmişini gizler; diğer oyuncuların mesajları silinmez.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Vazgeç')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Temizle')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await widget.api.chatClear(_channel);
      if (!mounted) return;
      setState(() {
        _live[_channel]!.clear();
        _selectedIds.clear();
        _feedGeneration++;
      });
    } catch (e) {
      _toast(_friendly('$e'));
    }
  }

  Future<void> _chatMenu() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.cleaning_services_rounded, color: OkeyXColors.amber), title: const Text('Sohbeti temizle'), onTap: () => Navigator.pop(c, 'clear')),
        ]),
      ),
    );
    if (choice == 'clear' && mounted) await _clearChat();
  }

  @override
  Widget build(BuildContext context) {
    final rows = _live[_channel] ?? const [];
    final err = _errors[_channel];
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
                const OkxTitle('Sohbet', size: 21),
                const SizedBox(width: 14),
                _tab('global', 'GLOBAL', Icons.public_rounded),
                _tab('club', 'KULÜP', Icons.shield_rounded),
                const Spacer(),
                if (_selectedIds.isNotEmpty) ...[
                  Text('${_selectedIds.length}', style: const TextStyle(color: OkeyXColors.neon, fontWeight: FontWeight.w900)),
                  IconButton(onPressed: () => setState(_selectedIds.clear), icon: const Icon(Icons.close_rounded, color: Colors.white70), tooltip: 'Seçimi temizle'),
                  IconButton(onPressed: () => unawaited(_deleteSelected()), icon: const Icon(Icons.delete_sweep_rounded, color: OkeyXColors.danger), tooltip: 'Seçilenleri sil'),
                ] else
                  IconButton(onPressed: () => unawaited(_chatMenu()), icon: const Icon(Icons.more_vert_rounded, color: OkeyXColors.gold), tooltip: 'Sohbet seçenekleri'),
                Container(width: 8, height: 8, decoration: const BoxDecoration(shape: BoxShape.circle, color: OkeyXColors.neon)),
                const SizedBox(width: 5),
                Text('$_online çevrimiçi', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: OkeyXColors.muted)),
                const SizedBox(width: 10),
                OkxRoundIconButton(
                  icon: OkxIcon.messages,
                  size: 38,
                  tooltip: 'Özel mesajlar',
                  onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => DmInboxScreen(api: widget.api))),
                ),
                const SizedBox(width: 6),
                OkxRoundIconButton(
                  icon: OkxIcon.support,
                  size: 38,
                  tooltip: 'OkeyX Asistan',
                  onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => AssistantScreen(api: widget.api))),
                ),
              ]),
              const SizedBox(height: 8),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
                  decoration: BoxDecoration(color: const Color(0xCC130832), borderRadius: BorderRadius.circular(16), border: Border.all(color: OkeyXColors.gold.withValues(alpha: .22))),
                  child: _loaded[_channel] != true
                      ? const Center(child: CircularProgressIndicator(color: OkeyXColors.gold))
                      : err != null && rows.isEmpty
                          ? Center(child: Text(err, textAlign: TextAlign.center, style: const TextStyle(color: OkeyXColors.muted)))
                          : ChatFeed(
                            onAvatarTap: (l) => showPlayerProfileSheet(context, api: widget.api, playerId: l.playerId, seed: {'name': l.name, 'avatar_url': l.avatarUrl}),
                              key: ValueKey('$_channel:$_feedGeneration'),
                              window: 60,
                              live: rows.map(_line).toList(),
                              emptyText: _channel == 'global' ? 'İlk mesajı sen yaz!' : 'Kulüp sohbeti henüz sessiz.',
                              loadOlder: (before) async {
                                final out = await widget.api.chatHistory(_channel, before: before, limit: 30);
                                return (_rows(out['messages']).map(_line).toList(), out['has_more'] == true);
                              },
                              onLongPress: (l) => unawaited(_actions(l)),
                              onTap: _selectedIds.isEmpty ? null : _toggleSelection,
                              selectedIds: _selectedIds,
                            ),
                ),
              ),
              if (_replyTo != null) _replyBar(),
              const SizedBox(height: 8),
              Row(children: [
                OkxRoundIconButton(icon: OkxIcon.chat, size: 40, tooltip: 'Çıkartma ve hazır mesaj', onTap: _sending ? null : () => unawaited(_pickSticker()),
                    child: const Text('😊', style: TextStyle(fontSize: 18))),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _input,
                    maxLength: 200,
                    enabled: err == null || rows.isNotEmpty,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => unawaited(_send()),
                    decoration: InputDecoration(
                      counterText: '',
                      isDense: true,
                      filled: true,
                      fillColor: const Color(0xCC1A0B43),
                      hintText: _channel == 'global' ? 'Herkese yaz… (saygılı ol)' : 'Kulübüne yaz…',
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

  Widget _replyBar() {
    final r = _replyTo!;
    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.fromLTRB(10, 5, 4, 5),
      decoration: BoxDecoration(color: const Color(0xCC221151), borderRadius: BorderRadius.circular(10), border: const Border(left: BorderSide(color: OkeyXColors.gold, width: 3))),
      child: Row(children: [
        const Icon(Icons.reply_rounded, size: 16, color: OkeyXColors.gold),
        const SizedBox(width: 6),
        Expanded(child: Text('${r.name}: ${r.text.isEmpty ? (r.stickerLabel ?? '') : r.text}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, color: Colors.white70))),
        IconButton(visualDensity: VisualDensity.compact, onPressed: () => setState(() => _replyTo = null), icon: const Icon(Icons.close_rounded, size: 16, color: Colors.white54)),
      ]),
    );
  }

  Widget _tab(String id, String label, IconData icon) {
    final on = _channel == id;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: GestureDetector(
        onTap: () {
          setState(() {
            _channel = id;
            _replyTo = null;
            _selectedIds.clear();
          });
          if (_loaded[id] != true) unawaited(_load(id));
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            gradient: on ? okxGoldRim : null,
            border: on ? null : Border.all(color: const Color(0x66C99A3E)),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 14, color: on ? const Color(0xFF3A1E02) : OkeyXColors.muted),
            const SizedBox(width: 5),
            Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: on ? const Color(0xFF3A1E02) : OkeyXColors.muted)),
          ]),
        ),
      ),
    );
  }
}
