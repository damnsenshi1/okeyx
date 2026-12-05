import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_theme.dart';
import '../../core/live_hub.dart';
import '../../widgets/okx_kit.dart';
import '../lobby/lobby_api.dart';
import 'assistant_screen.dart';
import 'social_sheets.dart';

const ticketCategories = <String, String>{
  'payment': 'Ödeme ve satın alma',
  'balance': 'Eksik altın veya bakiye',
  'account': 'Hesap sorunları',
  'login': 'Giriş ve bağlantı',
  'bug': 'Oyun hataları',
  'social': 'Arkadaş ve sosyal',
  'appeal': 'Ban / susturma itirazı',
  'complaint': 'Şikâyetler',
  'other': 'Diğer',
};

const ticketStatuses = <String, String>{
  'new': 'Yeni',
  'waiting': 'Beklemede',
  'reviewing': 'İnceleniyor',
  'awaiting_reply': 'Yanıt bekleniyor',
  'solved': 'Çözüldü',
  'closed': 'Kapatıldı',
};

Color ticketStatusColor(String s) => switch (s) {
      'new' => OkeyXColors.cyan,
      'reviewing' || 'waiting' => OkeyXColors.amber,
      'awaiting_reply' => OkeyXColors.ruby,
      'solved' => OkeyXColors.neon,
      _ => OkeyXColors.dim,
    };

/// Oyuncunun destek talepleri: yeni talep, durum takibi ve yazışma.
/// Destek yanıtları canlı hattan anında düşer.
class SupportScreen extends StatefulWidget {
  const SupportScreen({super.key, required this.api, this.openTicketId, this.composeCategory, this.composeText});
  final LobbyApiClient api;
  final String? openTicketId;
  /// Asistandan gelen "Destek talebi aç": form bu kategoriyle açılır.
  final String? composeCategory;
  final String? composeText;

  @override
  State<SupportScreen> createState() => _SupportScreenState();
}

class _SupportScreenState extends State<SupportScreen> {
  List<Map<String, dynamic>> _rows = const [];
  String? _selected;
  bool _loading = true;
  bool _sending = false;
  bool _composing = false;
  String _category = 'other';
  final _text = TextEditingController();
  final _order = TextEditingController();
  final _reply = TextEditingController();
  StreamSubscription<Map<String, dynamic>>? _sub;

  @override
  void initState() {
    super.initState();
    _selected = (widget.openTicketId ?? '').isEmpty ? null : widget.openTicketId;
    final cat = widget.composeCategory;
    if (cat != null && ticketCategories.containsKey(cat)) {
      _composing = true;
      _category = cat;
      if ((widget.composeText ?? '').isNotEmpty) _text.text = widget.composeText!;
    }
    unawaited(_load());
    _sub = LiveHub.instance.events.listen((ev) {
      if ('${ev['type']}' == 'ticket_update') unawaited(_load());
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _text.dispose();
    _order.dispose();
    _reply.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final out = await widget.api.myTickets();
      if (!mounted) return;
      setState(() {
        _rows = (out['rows'] is List ? out['rows'] as List : const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
        _loading = false;
        _selected ??= _rows.isNotEmpty ? '${_rows.first['id']}' : null;
        if (_rows.isEmpty) _composing = true;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _toast(String m) => ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(m), behavior: SnackBarBehavior.floating));

  Future<void> _create() async {
    final text = _text.text.trim();
    if (text.length < 5) return _toast('Sorununu biraz daha açıklar mısın? (en az 5 karakter)');
    setState(() => _sending = true);
    try {
      final out = await widget.api.openTicket(category: _category, text: text, orderId: _order.text.trim());
      if (out['ok'] == true) {
        _text.clear();
        _order.clear();
        _selected = '${out['ticket_id']}';
        _composing = false;
        _toast('Talebin alındı: ${out['ticket_id']}');
        await _load();
      }
    } catch (e) {
      _toast('$e'.contains('ticket_limit') ? 'Bugün en fazla 5 talep açabilirsin.' : 'Talep gönderilemedi.');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _sendReply(String id) async {
    final text = _reply.text.trim();
    if (text.isEmpty) return;
    setState(() => _sending = true);
    try {
      await widget.api.replyTicket(id, text);
      _reply.clear();
      await _load();
    } catch (e) {
      _toast('$e'.contains('ticket_closed') ? 'Bu talep kapandı; yeni talep açabilirsin.' : 'Yanıt gönderilemedi.');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final current = _rows.where((r) => '${r['id']}' == _selected).firstOrNull;
    return Scaffold(
      backgroundColor: OkeyXColors.ink,
      body: OkxRoom(
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
            child: Column(children: [
              Row(children: [
                IconButton(onPressed: () => Navigator.of(context).maybePop(), icon: const Icon(Icons.arrow_back_rounded, color: OkeyXColors.cream)),
                const Icon(Icons.support_agent_rounded, color: OkeyXColors.gold),
                const SizedBox(width: 8),
                const Text('Destek', style: TextStyle(fontFamily: OkeyXFonts.serif, fontSize: 21, fontWeight: FontWeight.w800, color: OkeyXColors.cream)),
                const Spacer(),
                OkxButton.ghost(
                  label: 'ASİSTAN',
                  icon: Icons.smart_toy_rounded,
                  height: 34,
                  fontSize: 11,
                  onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => AssistantScreen(api: widget.api))),
                ),
                const SizedBox(width: 6),
                OkxButton.ghost(label: 'CEZALARIM', icon: Icons.gavel_rounded, height: 34, fontSize: 11, onTap: () => unawaited(showAppealSheet(context, widget.api))),
                const SizedBox(width: 6),
                OkxButton.green(label: 'YENİ TALEP', icon: Icons.add_rounded, height: 34, fontSize: 11, padding: const EdgeInsets.symmetric(horizontal: 12), onTap: () => setState(() => _composing = true)),
              ]),
              const SizedBox(height: 8),
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator(color: OkeyXColors.gold))
                    : Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        SizedBox(width: 280, child: _list()),
                        const SizedBox(width: 10),
                        Expanded(child: _composing || current == null ? _composer() : _thread(current)),
                      ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  BoxDecoration get _box => BoxDecoration(color: const Color(0xCC110B21), borderRadius: BorderRadius.circular(16), border: Border.all(color: OkeyXColors.gold.withValues(alpha: .22)));

  Widget _list() => Container(
        decoration: _box,
        child: _rows.isEmpty
            ? const Center(child: Padding(padding: EdgeInsets.all(16), child: Text('Henüz destek talebin yok.', textAlign: TextAlign.center, style: TextStyle(color: OkeyXColors.muted))))
            : ListView(
                padding: const EdgeInsets.all(8),
                children: [
                  for (final r in _rows)
                    GestureDetector(
                      onTap: () => setState(() {
                        _selected = '${r['id']}';
                        _composing = false;
                      }),
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 6),
                        padding: const EdgeInsets.all(9),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          color: '${r['id']}' == _selected && !_composing ? const Color(0xFF231743) : Colors.white.withValues(alpha: .03),
                          border: Border.all(color: '${r['id']}' == _selected && !_composing ? OkeyXColors.gold.withValues(alpha: .5) : Colors.transparent),
                        ),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Row(children: [
                            Text('${r['id']}', style: const TextStyle(fontSize: 10, color: OkeyXColors.dim, fontWeight: FontWeight.w800)),
                            const Spacer(),
                            _status('${r['status']}'),
                          ]),
                          const SizedBox(height: 3),
                          Text(ticketCategories['${r['category']}'] ?? '${r['subject']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: OkeyXColors.cream)),
                        ]),
                      ),
                    ),
                ],
              ),
      );

  Widget _status(String s) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(7), color: ticketStatusColor(s).withValues(alpha: .15)),
        child: Text(ticketStatuses[s] ?? s, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, color: ticketStatusColor(s))),
      );

  Widget _composer() => Container(
        decoration: _box,
        padding: const EdgeInsets.all(14),
        child: ListView(children: [
          const Text('Yeni destek talebi', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: OkeyXColors.cream)),
          const SizedBox(height: 10),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final c in ticketCategories.entries)
              ChoiceChip(
                label: Text(c.value, style: const TextStyle(fontSize: 11)),
                selected: _category == c.key,
                onSelected: (_) => setState(() => _category = c.key),
              ),
          ]),
          const SizedBox(height: 10),
          if (_category == 'payment' || _category == 'balance')
            TextField(controller: _order, maxLength: 64, decoration: const InputDecoration(labelText: 'Sipariş numarası (varsa)', counterText: '')),
          TextField(controller: _text, maxLines: 5, maxLength: 1200, decoration: const InputDecoration(labelText: 'Ne oldu? Ne zaman? Mümkünse ayrıntı ver.')),
          const SizedBox(height: 8),
          const Text('Ödeme ve bakiye sorunlarında yetkili önce işlem geçmişini inceler; bakiye ancak bundan sonra düzeltilir.', style: TextStyle(fontSize: 10.5, color: OkeyXColors.muted)),
          const SizedBox(height: 12),
          Align(alignment: Alignment.centerRight, child: OkxButton.green(label: _sending ? 'GÖNDERİLİYOR…' : 'GÖNDER', icon: Icons.send_rounded, height: 38, onTap: _sending ? null : () => unawaited(_create()))),
        ]),
      );

  Widget _thread(Map<String, dynamic> t) {
    final msgs = (t['messages'] is List ? t['messages'] as List : const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    final closed = '${t['status']}' == 'closed';
    return Container(
      decoration: _box,
      padding: const EdgeInsets.all(12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(ticketCategories['${t['category']}'] ?? 'Destek', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: OkeyXColors.cream))),
          _status('${t['status']}'),
        ]),
        if ('${t['resolution'] ?? ''}'.isNotEmpty)
          Container(
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), color: OkeyXColors.neon.withValues(alpha: .08), border: Border.all(color: OkeyXColors.neon.withValues(alpha: .3))),
            child: Text('Çözüm: ${t['resolution']}', style: const TextStyle(fontSize: 11.5, color: OkeyXColors.cream)),
          ),
        const SizedBox(height: 8),
        Expanded(
          child: ListView(children: [
            for (final m in msgs)
              Align(
                alignment: m['from'] == 'player' ? Alignment.centerRight : Alignment.centerLeft,
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 420),
                  margin: const EdgeInsets.symmetric(vertical: 3),
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    color: m['from'] == 'player' ? OkeyXColors.mint.withValues(alpha: .1) : OkeyXColors.gold.withValues(alpha: .1),
                  ),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(m['from'] == 'player' ? 'Sen' : 'OkeyX Destek', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: m['from'] == 'player' ? OkeyXColors.mint : OkeyXColors.gold)),
                    const SizedBox(height: 2),
                    Text('${m['text']}', style: const TextStyle(fontSize: 12, color: OkeyXColors.cream)),
                  ]),
                ),
              ),
          ]),
        ),
        if (!closed)
          Row(children: [
            Expanded(child: TextField(controller: _reply, maxLength: 1200, decoration: const InputDecoration(hintText: 'Yanıt yaz…', counterText: '', isDense: true))),
            IconButton(onPressed: _sending ? null : () => unawaited(_sendReply('${t['id']}')), icon: const Icon(Icons.send_rounded, color: OkeyXColors.gold)),
          ])
        else
          const Text('Bu talep kapatıldı. Sorun sürüyorsa yeni talep açabilirsin.', style: TextStyle(fontSize: 11, color: OkeyXColors.muted)),
      ]),
    );
  }
}
