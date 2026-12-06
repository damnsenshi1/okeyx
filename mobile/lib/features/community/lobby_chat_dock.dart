import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_theme.dart';
import '../../core/live_hub.dart';
import '../../widgets/chat_feed.dart';
import '../../widgets/okx_kit.dart';
import '../lobby/lobby_api.dart';
import 'player_profile_sheet.dart';

/// Lobideki global sohbet şeridi. Kapalıyken sağ altta küçük bir hap:
/// son mesaj + okunmamış sayısı. Açılınca sağdan ince bir panel; oyunu ve
/// menüleri kapatmaz. Mesajlar canlı hattan anında gelir.
class LobbyChatDock extends StatefulWidget {
  const LobbyChatDock({super.key, required this.api, this.onOpenFull});
  final LobbyApiClient api;
  final VoidCallback? onOpenFull;

  @override
  State<LobbyChatDock> createState() => _LobbyChatDockState();
}

class _LobbyChatDockState extends State<LobbyChatDock> {
  final List<Map<String, dynamic>> _rows = [];
  bool _open = false;
  bool _loaded = false;
  int _unread = 0;
  int _online = 0;
  bool _sending = false;
  String _error = '';
  final _input = TextEditingController();
  StreamSubscription<Map<String, dynamic>>? _sub;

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
    final type = '${ev['type']}';
    if (type == 'chat' && '${ev['channel']}' == 'global') {
      final m = Map<String, dynamic>.from(ev['message'] as Map);
      if (_rows.any((x) => '${x['id']}' == '${m['id']}')) return;
      setState(() {
        _rows.add(m);
        if (_rows.length > 80) _rows.removeRange(0, _rows.length - 80);
        if (!_open && '${m['player_id']}' != widget.api.playerId) _unread++;
      });
    } else if (type == 'chat_delete' && '${ev['channel']}' == 'global') {
      setState(() {
        for (var i = 0; i < _rows.length; i++) {
          if ('${_rows[i]['id']}' == '${ev['message_id']}') _rows[i] = {..._rows[i], 'deleted': true, 'text': ''};
        }
      });
    } else if (type == 'live_connected') {
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    try {
      final out = await widget.api.chatHistory('global', limit: 30);
      if (!mounted) return;
      setState(() {
        _rows
          ..clear()
          ..addAll((out['messages'] is List ? out['messages'] as List : const []).map((e) => Map<String, dynamic>.from(e as Map)));
        _online = (out['online'] as num?)?.toInt() ?? _online;
        _loaded = true;
        _error = '';
      });
    } catch (e) {
      if (mounted) setState(() { _loaded = true; _error = '$e'.contains('account_banned') ? 'Hesabın kısıtlı.' : ''; });
    }
  }

  ChatLine _line(Map<String, dynamic> m) => ChatLine(
        id: '${m['id']}',
        playerId: '${m['player_id'] ?? ''}',
        name: '${m['name'] ?? 'Oyuncu'}',
        text: '${m['text'] ?? ''}',
        at: (m['at'] as num?)?.toInt() ?? 0,
        avatarUrl: m['avatar_url'] == null ? null : '${m['avatar_url']}',
        badge: '${m['role'] ?? ''}'.isNotEmpty && '${m['role']}' != 'null' ? 'YETKİLİ' : null,
        deleted: m['deleted'] == true,
        online: m['online'] == true,
        mine: '${m['player_id']}' == widget.api.playerId,
      );

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      final out = await widget.api.chatPost('global', text);
      if (out['ok'] == true) {
        _input.clear();
        final m = Map<String, dynamic>.from(out['message'] as Map);
        if (!_rows.any((x) => '${x['id']}' == '${m['id']}')) setState(() => _rows.add(m));
      }
    } catch (e) {
      final c = '$e';
      _toast(c.contains('account_muted')
          ? 'Susturulduğun için mesaj gönderemezsin.'
          : c.contains('slow_down') || c.contains('duplicate')
              ? 'Biraz yavaş • aynı mesajı tekrar gönderemezsin.'
              : c.contains('message_rejected')
                  ? 'Mesaj reklam/spam gibi göründü.'
                  : 'Mesaj gönderilemedi.');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _toast(String m) => ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(m), behavior: SnackBarBehavior.floating));

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 220),
      transitionBuilder: (child, a) => FadeTransition(opacity: a, child: SlideTransition(position: Tween(begin: const Offset(.15, 0), end: Offset.zero).animate(a), child: child)),
      child: _open ? _panel() : _pill(),
    );
  }

  Widget _pill() {
    // Kutuda yalnız taze mesaj: son 10 dakikada yazılan yoksa "Global sohbet" yazar
    // (eskiden saatler önceki mesaj hep orada duruyordu).
    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final candidate = _rows.isEmpty ? null : _rows.last;
    final at = (candidate?['at'] as num?)?.toInt() ?? 0;
    final last = candidate != null && at > 0 && nowSec - at <= 600 ? candidate : null;
    return Align(
      key: const ValueKey('pill'),
      alignment: Alignment.bottomRight,
      child: GestureDetector(
        onTap: () => setState(() { _open = true; _unread = 0; }),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 300),
          margin: const EdgeInsets.only(right: 10, bottom: 10),
          padding: const EdgeInsets.fromLTRB(10, 7, 12, 7),
          decoration: BoxDecoration(
            color: const Color(0xF0120C24),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: (_unread > 0 ? OkeyXColors.neon : OkeyXColors.gold).withValues(alpha: .5)),
            boxShadow: const [BoxShadow(color: Color(0x88000000), blurRadius: 14, offset: Offset(0, 6))],
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.forum_rounded, size: 17, color: OkeyXColors.gold),
            const SizedBox(width: 7),
            Flexible(
              child: Text(
                last == null ? 'Global sohbet' : '${last['name']}: ${last['deleted'] == true ? '(kaldırıldı)' : last['text']}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: OkeyXColors.cream),
              ),
            ),
            if (_unread > 0) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(color: OkeyXColors.neon, borderRadius: BorderRadius.circular(9)),
                child: Text('$_unread', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: Colors.black)),
              ),
            ],
          ]),
        ),
      ),
    );
  }

  Widget _panel() => Align(
        key: const ValueKey('panel'),
        alignment: Alignment.centerRight,
        child: Container(
          width: 330,
          margin: const EdgeInsets.fromLTRB(0, 8, 8, 8),
          padding: const EdgeInsets.fromLTRB(10, 6, 8, 8),
          decoration: BoxDecoration(
            color: const Color(0xF5100B1F),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: OkeyXColors.gold.withValues(alpha: .35)),
            boxShadow: const [BoxShadow(color: Color(0xAA000000), blurRadius: 22, offset: Offset(-4, 6))],
          ),
          child: Column(children: [
            Row(children: [
              const Icon(Icons.public_rounded, size: 16, color: OkeyXColors.gold),
              const SizedBox(width: 6),
              const Text('GLOBAL SOHBET', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w900, letterSpacing: 1, color: OkeyXColors.gold)),
              const SizedBox(width: 8),
              Container(width: 7, height: 7, decoration: const BoxDecoration(shape: BoxShape.circle, color: OkeyXColors.neon)),
              const SizedBox(width: 4),
              Text('$_online', style: const TextStyle(fontSize: 10.5, color: OkeyXColors.muted, fontWeight: FontWeight.w800)),
              const Spacer(),
              if (widget.onOpenFull != null)
                IconButton(visualDensity: VisualDensity.compact, tooltip: 'Tam ekran (kulüp sohbeti de)', onPressed: widget.onOpenFull, icon: const Icon(Icons.open_in_full_rounded, size: 16, color: OkeyXColors.muted)),
              IconButton(visualDensity: VisualDensity.compact, onPressed: () => setState(() => _open = false), icon: const Icon(Icons.close_rounded, size: 18, color: OkeyXColors.muted)),
            ]),
            Expanded(
              child: !_loaded
                  ? const Center(child: CircularProgressIndicator(strokeWidth: 2, color: OkeyXColors.gold))
                  : _error.isNotEmpty
                      ? Center(child: Text(_error, style: const TextStyle(color: OkeyXColors.muted)))
                      : ChatFeed(
                            onAvatarTap: (l) => showPlayerProfileSheet(context, api: widget.api, playerId: l.playerId, seed: {'name': l.name, 'avatar_url': l.avatarUrl}),
                          compact: true,
                          window: 40,
                          live: _rows.map(_line).toList(),
                          emptyText: 'İlk mesajı sen yaz!',
                          loadOlder: (before) async {
                            final out = await widget.api.chatHistory('global', before: before, limit: 30);
                            final rows = (out['messages'] is List ? out['messages'] as List : const []).map((e) => _line(Map<String, dynamic>.from(e as Map))).toList();
                            return (rows, out['has_more'] == true);
                          },
                          onLongPress: (l) async {
                            if (l.mine) return;
                            try {
                              final out = await widget.api.chatReport('global', l.id);
                              _toast(out['ok'] == true ? 'Mesaj şikâyet edildi.' : 'Şikâyet gönderilemedi.');
                            } catch (e) {
                              _toast('$e'.contains('already_reported') ? 'Bunu zaten şikâyet ettin.' : 'Şikâyet gönderilemedi.');
                            }
                          },
                        ),
            ),
            Row(children: [
              Expanded(
                child: TextField(
                  controller: _input,
                  maxLength: 200,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => unawaited(_send()),
                  style: const TextStyle(fontSize: 12.5),
                  decoration: InputDecoration(
                    counterText: '',
                    isDense: true,
                    filled: true,
                    fillColor: const Color(0xCC140D27),
                    hintText: 'Herkese yaz…',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              OkxButton.green(label: '', icon: Icons.send_rounded, height: 36, padding: const EdgeInsets.symmetric(horizontal: 10), onTap: _sending ? null : () => unawaited(_send())),
            ]),
          ]),
        ),
      );
}
