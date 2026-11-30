import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_theme.dart';
import '../../core/live_hub.dart';
import '../../widgets/chat_feed.dart';
import '../../widgets/okx_kit.dart';
import '../lobby/lobby_api.dart';

/// Global ve kulüp sohbeti (§12-13, §25). Yeni mesajlar canlı hattan gelir;
/// ekranda son mesajlar tutulur, eskiler sayfalı yüklenir. Susturma, ban,
/// küfür filtresi ve anti-spam sunucuda uygulanır.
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
    if (e.contains('account_banned')) return 'Hesabın kısıtlı olduğu için sohbete katılamazsın.';
    if (e.contains('account_muted')) return 'Susturulduğun için şu an mesaj gönderemezsin.';
    if (e.contains('slow_down')) return 'Biraz yavaş: art arda çok mesaj gönderdin.';
    if (e.contains('duplicate')) return 'Aynı mesajı tekrar gönderemezsin.';
    if (e.contains('message_rejected')) return 'Mesaj reklam/spam gibi göründüğü için gönderilmedi.';
    if (e.contains('message_too_long')) return 'Mesaj çok uzun (en fazla 200 karakter).';
    return 'Bağlantı sorunu • tekrar dene';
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
                    ? 'VIP'
                    : null;
    return ChatLine(
      id: '${m['id']}',
      playerId: '${m['player_id'] ?? ''}',
      name: '${m['name'] ?? 'Oyuncu'}',
      text: '${m['text'] ?? ''}',
      at: (m['at'] as num?)?.toInt() ?? (m['created_at'] as num?)?.toInt() ?? 0,
      avatarUrl: m['avatar_url'] == null ? null : '${m['avatar_url']}',
      badge: badge,
      deleted: m['deleted'] == true,
      online: m['online'] == true,
      mine: '${m['player_id']}' == widget.api.playerId,
    );
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      final out = await widget.api.chatPost(_channel, text);
      if (out['ok'] == true) {
        _input.clear();
        final m = Map<String, dynamic>.from(out['message'] as Map);
        final rows = _live[_channel]!;
        if (!rows.any((x) => '${x['id']}' == '${m['id']}')) setState(() => rows.add(m));
      } else {
        _toast(_friendly('${out['code']}'));
      }
    } catch (e) {
      _toast(_friendly('$e'));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _toast(String m) => ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(m), behavior: SnackBarBehavior.floating));

  bool get _canModerate => widget.staff || (_channel == 'club' && (_clubRole == 'owner' || _clubRole == 'officer'));

  Future<void> _actions(ChatLine l) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: const Color(0xFF14241C),
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(title: Text(l.name, style: const TextStyle(fontWeight: FontWeight.w900)), subtitle: Text(l.text, maxLines: 2)),
          if (!l.mine) ListTile(leading: const Icon(Icons.flag_rounded, color: OkeyXColors.amber), title: const Text('Mesajı şikâyet et'), onTap: () => Navigator.pop(c, 'report')),
          if (!l.mine) ListTile(leading: const Icon(Icons.block_rounded, color: OkeyXColors.danger), title: const Text('Oyuncuyu engelle'), onTap: () => Navigator.pop(c, 'block')),
          if (_canModerate) ListTile(leading: const Icon(Icons.delete_rounded, color: OkeyXColors.danger), title: const Text('Mesajı kaldır (kayıt saklanır)'), onTap: () => Navigator.pop(c, 'delete')),
        ]),
      ),
    );
    if (choice == null || !mounted) return;
    try {
      if (choice == 'report') {
        final out = await widget.api.chatReport(_channel, l.id);
        _toast(out['ok'] == true ? 'Şikâyetin alındı. Yetkililer inceleyecek.' : 'Şikâyet gönderilemedi.');
      } else if (choice == 'block') {
        await widget.api.setBlock(l.playerId, true);
        setState(() => _live[_channel]!.removeWhere((m) => '${m['player_id']}' == l.playerId));
        _toast('${l.name} engellendi; mesajlarını görmeyeceksin.');
      } else if (choice == 'delete') {
        await widget.api.chatDelete(_channel, l.id);
      }
    } catch (e) {
      _toast('$e'.contains('already_reported') ? 'Bu mesajı zaten şikâyet ettin.' : 'İşlem yapılamadı.');
    }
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
                IconButton(onPressed: () => Navigator.of(context).maybePop(), icon: const Icon(Icons.arrow_back_rounded, color: OkeyXColors.cream)),
                const Text('Sohbet', style: TextStyle(fontFamily: OkeyXFonts.serif, fontSize: 21, fontWeight: FontWeight.w800, color: OkeyXColors.cream)),
                const SizedBox(width: 14),
                _tab('global', 'GLOBAL', Icons.public_rounded),
                _tab('club', 'KULÜP', Icons.shield_rounded),
                const Spacer(),
                Container(width: 8, height: 8, decoration: const BoxDecoration(shape: BoxShape.circle, color: OkeyXColors.neon)),
                const SizedBox(width: 5),
                Text('$_online çevrimiçi', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: OkeyXColors.muted)),
              ]),
              const SizedBox(height: 8),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
                  decoration: BoxDecoration(color: const Color(0xCC0F1B15), borderRadius: BorderRadius.circular(16), border: Border.all(color: OkeyXColors.gold.withValues(alpha: .22))),
                  child: _loaded[_channel] != true
                      ? const Center(child: CircularProgressIndicator(color: OkeyXColors.gold))
                      : err != null && rows.isEmpty
                          ? Center(child: Text(err, textAlign: TextAlign.center, style: const TextStyle(color: OkeyXColors.muted)))
                          : ChatFeed(
                              key: ValueKey(_channel),
                              window: 60,
                              live: rows.map(_line).toList(),
                              emptyText: _channel == 'global' ? 'İlk mesajı sen yaz!' : 'Kulüp sohbeti henüz sessiz.',
                              loadOlder: (before) async {
                                final out = await widget.api.chatHistory(_channel, before: before, limit: 30);
                                return (_rows(out['messages']).map(_line).toList(), out['has_more'] == true);
                              },
                              onLongPress: (l) => unawaited(_actions(l)),
                            ),
                ),
              ),
              const SizedBox(height: 8),
              Row(children: [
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
                      fillColor: const Color(0xCC12201A),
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

  Widget _tab(String id, String label, IconData icon) {
    final on = _channel == id;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Semantics(
        button: true,
        selected: on,
        label: '$label sohbet kanalı',
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () {
              if (_channel == id) return;
              setState(() => _channel = id);
              if (_loaded[id] != true) unawaited(_load(id));
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                color: on ? OkeyXColors.gold.withValues(alpha: .18) : const Color(0x22121F18),
                border: Border.all(color: on ? OkeyXColors.gold : OkeyXColors.line2, width: on ? 1.4 : 1),
                boxShadow: on ? const [BoxShadow(color: Color(0x1FE2B24A), blurRadius: 8, offset: Offset(0, 2))] : null,
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(icon, size: 15, color: on ? OkeyXColors.gold : OkeyXColors.muted),
                const SizedBox(width: 6),
                Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: on ? OkeyXColors.gold : OkeyXColors.muted)),
                if (on) ...[
                  const SizedBox(width: 4),
                  const Icon(Icons.check_rounded, size: 12, color: OkeyXColors.gold),
                ],
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
