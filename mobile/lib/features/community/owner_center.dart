import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_theme.dart';
import '../../core/live_hub.dart';
import '../../widgets/okx_kit.dart';
import '../lobby/lobby_api.dart';
import 'support_screen.dart' show ticketCategories, ticketStatuses, ticketStatusColor;

const complaintCategories = <String, String>{
  'behavior': 'Oyuncu davranışı',
  'insult': 'Hakaret ve küfür',
  'cheat': 'Hile şüphesi',
  'rule_abuse': 'Kural istismarı',
  'harassment': 'Taciz',
  'spam': 'Spam ve reklam',
  'profile': 'Uygunsuz profil/ad',
  'chat': 'Sohbet ihlali',
  'other': 'Diğer',
};

const complaintStatuses = <String, String>{
  'new': 'Yeni',
  'reviewing': 'İnceleniyor',
  'assigned': 'Yetkiliye atandı',
  'pending_action': 'İşlem bekliyor',
  'resolved': 'Sonuçlandı',
  'rejected': 'Reddedildi',
};

Color complaintStatusColor(String s) => switch (s) {
      'new' => OkeyXColors.cyan,
      'reviewing' || 'assigned' => OkeyXColors.amber,
      'pending_action' => OkeyXColors.ruby,
      'resolved' => OkeyXColors.neon,
      _ => OkeyXColors.dim,
    };

/// Yönetim Merkezi: şikâyetler, destek talepleri, yetkililer ve denetim.
/// Her düğme sunucuda yetki + rütbe kontrolünden geçer; yetkisi olmayan
/// sekme/eylem "yetkin yok" der. Şikâyet asla otomatik ceza vermez.
class OwnerCenterScreen extends StatefulWidget {
  const OwnerCenterScreen({super.key, required this.api});
  final LobbyApiClient api;

  @override
  State<OwnerCenterScreen> createState() => _OwnerCenterScreenState();
}

class _OwnerCenterScreenState extends State<OwnerCenterScreen> {
  String _tab = 'complaints';
  Map<String, dynamic> _summary = const {};
  Map<String, dynamic> _list = const {};
  Map<String, dynamic>? _detail;
  String _status = '';
  String _assignee = '';
  bool _loading = true;
  String _error = '';
  StreamSubscription<Map<String, dynamic>>? _sub;
  final _note = TextEditingController();

  Set<String> get _perms => {...(_summary['me'] is Map ? ((_summary['me'] as Map)['permissions'] as List? ?? const []) : const []).map((e) => '$e')};

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
    _sub = LiveHub.instance.events.listen((ev) {
      if ('${ev['channel']}' == 'staff') unawaited(_refresh(keepDetail: true));
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _note.dispose();
    super.dispose();
  }

  Future<void> _refresh({bool keepDetail = false}) async {
    try {
      final summary = await widget.api.staff2Get('summary');
      Map<String, dynamic> list = const {};
      final q = <String, String>{if (_status.isNotEmpty) 'status': _status, if (_assignee.isNotEmpty) 'assignee': _assignee};
      if (_tab == 'complaints') list = await widget.api.staff2Get('complaints', q);
      if (_tab == 'tickets') list = await widget.api.staff2Get('tickets', q);
      if (_tab == 'roles') list = await widget.api.staff2Get('roles');
      if (_tab == 'audit') list = await widget.api.staff2Get('audit', {'limit': '200'});
      if (_tab == 'store') list = await widget.api.staffStore();
      if (!mounted) return;
      setState(() {
        _summary = summary;
        _list = list;
        _loading = false;
        _error = '';
      });
      if (keepDetail && _detail != null) await _open('${_detail!['id']}');
    } catch (e) {
      if (mounted) setState(() { _loading = false; _error = '$e'.contains('permission') ? 'Bu bölüm için yetkin yok.' : 'Veriler alınamadı.'; });
    }
  }

  Future<void> _open(String id) async {
    try {
      final d = await widget.api.staff2Get('${_tab == 'tickets' ? 'tickets' : 'complaints'}/$id');
      if (mounted) setState(() => _detail = d);
    } catch (_) {}
  }

  void _toast(String m) => ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(m), behavior: SnackBarBehavior.floating));

  Future<void> _op(String op, {String target = '', String value = '', String status = '', String reason = '', int minutes = 0, int amount = 0, String currency = '', String ok = 'Kaydedildi'}) async {
    try {
      final out = await widget.api.staff2Op(op, target: target, value: value, status: status, reason: reason, minutes: minutes, amount: amount, currency: currency);
      if (out['ok'] == true || out['receipts'] != null) _toast(ok);
      await _refresh(keepDetail: true);
      return;
    } catch (e) {
      final code = '$e';
      _toast(code.contains('permission') || code.contains('rank')
          ? 'Bu işlem için yetkin yok.'
          : code.contains('reason_required') || code.contains('resolution_required')
              ? 'Gerekçe / çözüm yazmalısın.'
              : code.contains('review_transactions_first')
                  ? 'Önce işlem geçmişini incele.'
                  : code.contains('reopen_first')
                      ? 'Önce tekrar aç.'
                      : 'İşlem yapılamadı: $code');
    }
  }

  Future<String?> _ask(String title, {String hint = 'Gerekçe', bool required = true}) async {
    final c = TextEditingController();
    final out = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        backgroundColor: const Color(0xFF14241C),
        title: Text(title),
        content: TextField(controller: c, autofocus: true, maxLines: 3, maxLength: 400, decoration: InputDecoration(hintText: hint)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('VAZGEÇ')),
          FilledButton(onPressed: () => Navigator.pop(d, c.text.trim()), child: const Text('TAMAM')),
        ],
      ),
    );
    if (out == null || (required && out.isEmpty)) return null;
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final me = _summary['me'] is Map ? Map<String, dynamic>.from(_summary['me'] as Map) : const <String, dynamic>{};
    return Scaffold(
      backgroundColor: OkeyXColors.ink,
      body: OkxRoom(
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
            child: Column(children: [
              Row(children: [
                IconButton(onPressed: () => Navigator.of(context).maybePop(), icon: const Icon(Icons.arrow_back_rounded, color: OkeyXColors.cream)),
                const Icon(Icons.admin_panel_settings_rounded, color: OkeyXColors.gold),
                const SizedBox(width: 6),
                const Text('Yönetim Merkezi', style: TextStyle(fontFamily: OkeyXFonts.serif, fontSize: 20, fontWeight: FontWeight.w800, color: OkeyXColors.cream)),
                const SizedBox(width: 8),
                if (me.isNotEmpty) Text('${me['role_name'] ?? me['role']}', style: const TextStyle(fontSize: 11, color: OkeyXColors.gold, fontWeight: FontWeight.w800)),
                const Spacer(),
                _tabBtn('complaints', 'ŞİKÂYETLER', _int(_summary['complaints_new'])),
                _tabBtn('tickets', 'DESTEK', _int(_summary['tickets_new'])),
                _tabBtn('roles', 'YETKİLİLER', 0),
                _tabBtn('store', 'MAĞAZA', 0),
                _tabBtn('audit', 'DENETİM', 0),
              ]),
              const SizedBox(height: 6),
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator(color: OkeyXColors.gold))
                    : _error.isNotEmpty
                        ? Center(child: Text(_error, style: const TextStyle(color: OkeyXColors.muted)))
                        : switch (_tab) {
                            'roles' => _rolesView(),
                            'store' => _storeView(),
                            'audit' => _auditView(),
                            _ => Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                                SizedBox(width: 330, child: _queue()),
                                const SizedBox(width: 8),
                                Expanded(child: _detail == null ? _box(const Center(child: Text('Soldan bir kayıt seç.', style: TextStyle(color: OkeyXColors.muted)))) : (_tab == 'tickets' ? _ticketDetail(_detail!) : _complaintDetail(_detail!))),
                              ]),
                          },
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _tabBtn(String id, String label, int badge) {
    final on = _tab == id;
    return Padding(
      padding: const EdgeInsets.only(left: 6),
      child: GestureDetector(
        onTap: () {
          setState(() { _tab = id; _detail = null; _status = ''; _assignee = ''; _loading = true; });
          unawaited(_refresh());
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), color: on ? OkeyXColors.gold.withValues(alpha: .16) : Colors.transparent, border: Border.all(color: on ? OkeyXColors.gold : Colors.white12)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Text(label, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, color: on ? OkeyXColors.gold : OkeyXColors.muted)),
            if (badge > 0) ...[
              const SizedBox(width: 5),
              Container(padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1), decoration: BoxDecoration(color: OkeyXColors.ruby, borderRadius: BorderRadius.circular(8)), child: Text('$badge', style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w900, color: Colors.white))),
            ],
          ]),
        ),
      ),
    );
  }

  Widget _box(Widget child) => Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: const Color(0xCC0F1B15), borderRadius: BorderRadius.circular(14), border: Border.all(color: OkeyXColors.gold.withValues(alpha: .22))),
        child: child,
      );

  // ───────── sıra listesi (şikâyet / ticket) ─────────
  Widget _queue() {
    final tickets = _tab == 'tickets';
    final statuses = tickets ? ticketStatuses : complaintStatuses;
    final counts = _list['counts'] is Map ? Map<String, dynamic>.from(_list['counts'] as Map) : const <String, dynamic>{};
    final rows = (_list['rows'] is List ? _list['rows'] as List : const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    return _box(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SizedBox(
        height: 28,
        child: ListView(scrollDirection: Axis.horizontal, children: [
          _filter('', 'Tümü', null),
          for (final s in statuses.entries) _filter(s.key, '${s.value} ${_int(counts[s.key])}', tickets ? ticketStatusColor(s.key) : complaintStatusColor(s.key)),
        ]),
      ),
      const SizedBox(height: 4),
      SizedBox(
        height: 26,
        child: ListView(scrollDirection: Axis.horizontal, children: [
          _assign('', 'Herkes'),
          _assign('me', 'Bana atanan'),
          _assign('none', 'Atanmamış'),
        ]),
      ),
      const SizedBox(height: 6),
      Expanded(
        child: rows.isEmpty
            ? const Center(child: Text('Kayıt yok.', style: TextStyle(color: OkeyXColors.muted)))
            : ListView(children: [
                for (final r in rows)
                  GestureDetector(
                    onTap: () => unawaited(_open('${r['id']}')),
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 5),
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                        color: '${r['id']}' == '${_detail?['id']}' ? const Color(0xFF1A3B2B) : Colors.white.withValues(alpha: .03),
                      ),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          Text('${r['id']}', style: const TextStyle(fontSize: 10, color: OkeyXColors.dim, fontWeight: FontWeight.w800)),
                          const SizedBox(width: 6),
                          Expanded(child: Text(tickets ? (ticketCategories['${r['category']}'] ?? '') : (complaintCategories['${r['category']}'] ?? ''), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10.5, color: OkeyXColors.gold, fontWeight: FontWeight.w800))),
                          _pill(statuses['${r['status']}'] ?? '${r['status']}', tickets ? ticketStatusColor('${r['status']}') : complaintStatusColor('${r['status']}')),
                        ]),
                        const SizedBox(height: 3),
                        Text(
                          tickets
                              ? '${_name(r['player'])} • ${r['last'] ?? ''}'
                              : '${_name(r['reporter'])} → ${_name(r['target'])}${'${r['text'] ?? ''}'.isEmpty ? '' : ' • ${r['text']}'}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11.5, color: OkeyXColors.cream),
                        ),
                        Text('${_ago(_int(r['created_at']))}${r['assignee'] == null ? ' • atanmamış' : ''}', style: const TextStyle(fontSize: 9.5, color: OkeyXColors.dim)),
                      ]),
                    ),
                  ),
              ]),
      ),
    ]));
  }

  Widget _filter(String id, String label, Color? color) {
    final on = _status == id;
    return Padding(
      padding: const EdgeInsets.only(right: 5),
      child: GestureDetector(
        onTap: () {
          setState(() => _status = id);
          unawaited(_refresh());
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), color: on ? (color ?? OkeyXColors.gold).withValues(alpha: .18) : Colors.transparent, border: Border.all(color: on ? (color ?? OkeyXColors.gold) : Colors.white12)),
          child: Text(label, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: on ? (color ?? OkeyXColors.gold) : OkeyXColors.muted)),
        ),
      ),
    );
  }

  Widget _assign(String id, String label) {
    final on = _assignee == id;
    return Padding(
      padding: const EdgeInsets.only(right: 5),
      child: ChoiceChip(
        visualDensity: VisualDensity.compact,
        label: Text(label, style: const TextStyle(fontSize: 10)),
        selected: on,
        onSelected: (_) {
          setState(() => _assignee = id);
          unawaited(_refresh());
        },
      ),
    );
  }

  // ───────── şikâyet detayı ─────────
  Widget _complaintDetail(Map<String, dynamic> c) {
    final id = '${c['id']}';
    final ev = c['evidence'] is Map ? Map<String, dynamic>.from(c['evidence'] as Map) : const <String, dynamic>{};
    final chat = (ev['chat'] is List ? ev['chat'] as List : const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    final match = ev['match'] is Map ? Map<String, dynamic>.from(ev['match'] as Map) : const <String, dynamic>{};
    final hist = c['target_history'] is Map ? Map<String, dynamic>.from(c['target_history'] as Map) : const <String, dynamic>{};
    final status = '${c['status']}';
    final closed = status == 'resolved' || status == 'rejected';
    final target = c['target'] is Map ? Map<String, dynamic>.from(c['target'] as Map) : const <String, dynamic>{};
    return _box(ListView(children: [
      Row(children: [
        Text(id, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: OkeyXColors.cream)),
        const SizedBox(width: 8),
        _pill(complaintStatuses[status] ?? status, complaintStatusColor(status)),
        const SizedBox(width: 6),
        _pill(complaintCategories['${c['category']}'] ?? '', OkeyXColors.gold),
        const Spacer(),
        Text(_ago(_int(c['created_at'])), style: const TextStyle(fontSize: 10.5, color: OkeyXColors.dim)),
      ]),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(child: _personCard('ŞİKÂYET EDEN', c['reporter'])),
        const SizedBox(width: 8),
        Expanded(child: _personCard('HAKKINDA ŞİKÂYET', c['target'], sub: '${_int(hist['complaint_count'])} başka şikâyet • ${(hist['sanctions'] as List? ?? const []).length} ceza kaydı')),
      ]),
      if ('${c['text'] ?? ''}'.isNotEmpty) ...[const SizedBox(height: 8), _section('AÇIKLAMA', Text('${c['text']}', style: const TextStyle(fontSize: 12, color: OkeyXColors.cream)))],
      if (match.isNotEmpty) ...[
        const SizedBox(height: 8),
        _section('MASA / MAÇ', Text('Masa ${match['room_id']}${match['variant'] != null ? ' • ${match['variant']} • el ${match['round']} • giriş ${match['entry_fee']}' : ' • kapandı'}\n${(match['players'] as List? ?? const []).map((p) => (p as Map)['name']).join(', ')}', style: const TextStyle(fontSize: 11.5, color: OkeyXColors.muted))),
      ],
      if (chat.isNotEmpty) ...[
        const SizedBox(height: 8),
        _section('KANIT • SOHBET KAYDI', Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final m in chat)
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Text('${m['name'] ?? ''}: ${m['text'] ?? m['value'] ?? ''}',
                  style: TextStyle(fontSize: 11.5, color: '${m['player_id']}' == '${target['id']}' ? OkeyXColors.amber : OkeyXColors.muted, fontWeight: '${m['player_id']}' == '${target['id']}' ? FontWeight.w800 : FontWeight.w500)),
            ),
        ])),
      ],
      const SizedBox(height: 8),
      _section('NOTLAR VE GEÇMİŞ', Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final n in (c['notes'] as List? ?? const []))
          Text('📝 ${(n as Map)['text']}  • ${_ago(_int(n['at']))}', style: const TextStyle(fontSize: 11.5, color: OkeyXColors.cream)),
        for (final h in (c['history'] as List? ?? const []))
          Text('• ${(h as Map)['action']} ${h['after'] ?? ''} ${h['reason'] ?? ''} — ${_ago(_int(h['at']))}', style: const TextStyle(fontSize: 10.5, color: OkeyXColors.dim)),
        if (c['resolution'] != null) Text('Sonuç: ${c['resolution']}', style: const TextStyle(fontSize: 11.5, color: OkeyXColors.neon)),
        if (c['reject_reason'] != null) Text('Ret gerekçesi: ${c['reject_reason']}', style: const TextStyle(fontSize: 11.5, color: OkeyXColors.danger)),
      ])),
      const SizedBox(height: 10),
      Wrap(spacing: 6, runSpacing: 6, children: [
        _act('KENDİME AL', Icons.person_pin_rounded, () => _op('complaint_assign', target: id, ok: 'Sana atandı')),
        if (_perms.contains('complaints.assign')) _act('ATA', Icons.assignment_ind_rounded, () => unawaited(_assignTo(id, 'complaint_assign', 'complaints.manage'))),
        _act('NOT EKLE', Icons.note_add_rounded, () async { final t = await _ask('İnceleme notu', hint: 'Not'); if (t != null) await _op('complaint_note', target: id, value: t, ok: 'Not eklendi'); }),
        if (!closed) _act('İŞLEM BEKLİYOR', Icons.pending_actions_rounded, () => _op('complaint_status', target: id, status: 'pending_action')),
        if (!closed) _act('SONUÇLANDIR', Icons.gavel_rounded, () async { final t = await _ask('Sonuç / alınan karar'); if (t != null) await _op('complaint_status', target: id, status: 'resolved', reason: t, ok: 'Sonuçlandı'); }, color: OkeyXColors.neon),
        if (!closed) _act('REDDET', Icons.block_rounded, () async { final t = await _ask('Ret gerekçesi'); if (t != null) await _op('complaint_status', target: id, status: 'rejected', reason: t, ok: 'Reddedildi'); }, color: OkeyXColors.danger),
        if (closed) _act('TEKRAR AÇ', Icons.restart_alt_rounded, () async { final t = await _ask('Neden tekrar açılıyor?'); if (t != null) await _op('complaint_status', target: id, status: 'reviewing', reason: t, ok: 'Tekrar açıldı'); }),
        if (target.isNotEmpty) _act('CEZA / UYARI', Icons.shield_rounded, () => unawaited(_sanctionDialog('${target['id']}', '${target['name']}', complaintId: id)), color: OkeyXColors.amber),
      ]),
      const SizedBox(height: 4),
      const Text('Şikâyet tek başına ceza vermez: kanıt ve geçmiş incelenip karar elle verilir. Her işlem denetim kaydına yazılır.', style: TextStyle(fontSize: 10, color: OkeyXColors.dim)),
    ]));
  }

  // ───────── ticket detayı ─────────
  Widget _ticketDetail(Map<String, dynamic> t) {
    final id = '${t['id']}';
    final status = '${t['status']}';
    final msgs = (t['messages'] as List? ?? const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    final notes = (t['internal_notes'] as List? ?? const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    final acc = t['account'] is Map ? Map<String, dynamic>.from(t['account'] as Map) : const <String, dynamic>{};
    final money = status != 'closed' && (t['category'] == 'payment' || t['category'] == 'balance');
    return _box(ListView(children: [
      Row(children: [
        Text(id, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: OkeyXColors.cream)),
        const SizedBox(width: 8),
        _pill(ticketStatuses[status] ?? status, ticketStatusColor(status)),
        const SizedBox(width: 6),
        _pill(ticketCategories['${t['category']}'] ?? '', OkeyXColors.gold),
        if ('${t['order_id'] ?? ''}'.isNotEmpty) ...[const SizedBox(width: 6), _pill('Sipariş ${t['order_id']}', OkeyXColors.cyan)],
      ]),
      const SizedBox(height: 8),
      _personCard('OYUNCU', t['player'], sub: 'Lv ${_int(acc['level'])} • ${okxShort(_int(acc['chips']))} altın • ${_int(acc['diamonds'])} elmas • VIP ${_int(acc['vip_level'])}${acc['is_guest'] == true ? ' • misafir' : ''}'),
      const SizedBox(height: 8),
      _section('YAZIŞMA', Column(children: [
        for (final m in msgs)
          Align(
            alignment: m['from'] == 'player' ? Alignment.centerLeft : Alignment.centerRight,
            child: Container(
              constraints: const BoxConstraints(maxWidth: 420),
              margin: const EdgeInsets.symmetric(vertical: 2),
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), color: m['from'] == 'player' ? Colors.white.withValues(alpha: .05) : OkeyXColors.gold.withValues(alpha: .1)),
              child: Text('${m['text']}', style: const TextStyle(fontSize: 12, color: OkeyXColors.cream)),
            ),
          ),
      ])),
      if (_perms.contains('tickets.internal')) ...[
        const SizedBox(height: 8),
        _section('DAHİLİ NOTLAR (oyuncu görmez)', Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (notes.isEmpty) const Text('Not yok.', style: TextStyle(fontSize: 11, color: OkeyXColors.dim)),
          for (final n in notes) Text('📝 ${n['text']} • ${_ago(_int(n['at']))}', style: const TextStyle(fontSize: 11.5, color: OkeyXColors.amber)),
        ])),
      ],
      if ((t['previous'] as List? ?? const []).isNotEmpty) ...[
        const SizedBox(height: 8),
        _section('ÖNCEKİ TALEPLER', Text((t['previous'] as List).map((p) => '${(p as Map)['id']} (${ticketStatuses['${p['status']}'] ?? p['status']})').join('  •  '), style: const TextStyle(fontSize: 11, color: OkeyXColors.muted))),
      ],
      const SizedBox(height: 8),
      Row(children: [
        Expanded(child: TextField(controller: _note, maxLines: 2, maxLength: 1200, decoration: const InputDecoration(hintText: 'Oyuncuya yanıt…', counterText: '', isDense: true))),
        const SizedBox(width: 6),
        OkxButton.green(label: 'YANITLA', height: 36, fontSize: 11, padding: const EdgeInsets.symmetric(horizontal: 12), onTap: () async {
          final text = _note.text.trim();
          if (text.isEmpty) return;
          _note.clear();
          await _op('ticket_reply', target: id, value: text, ok: 'Yanıt gönderildi');
        }),
      ]),
      const SizedBox(height: 8),
      Wrap(spacing: 6, runSpacing: 6, children: [
        _act('KENDİME AL', Icons.person_pin_rounded, () => _op('ticket_assign', target: id, ok: 'Sana atandı')),
        if (_perms.contains('tickets.assign')) _act('ATA', Icons.assignment_ind_rounded, () => unawaited(_assignTo(id, 'ticket_assign', 'tickets.manage'))),
        if (_perms.contains('tickets.internal')) _act('DAHİLİ NOT', Icons.sticky_note_2_rounded, () async { final t = await _ask('Dahili not', hint: 'Yalnız yetkililer görür'); if (t != null) await _op('ticket_note', target: id, value: t, ok: 'Not eklendi'); }),
        for (final s in const ['waiting', 'reviewing'])
          if (status != s) _act((ticketStatuses[s] ?? s).toUpperCase(), Icons.swap_horiz_rounded, () => _op('ticket_status', target: id, status: s)),
        if (status != 'solved' && status != 'closed') _act('ÇÖZÜLDÜ', Icons.check_circle_rounded, () async { final r = await _ask('Çözüm özeti'); if (r != null) await _op('ticket_status', target: id, status: 'solved', reason: r, ok: 'Çözüldü'); }, color: OkeyXColors.neon),
        if (status != 'closed') _act('KAPAT', Icons.lock_rounded, () => _op('ticket_status', target: id, status: 'closed', ok: 'Kapatıldı'), color: OkeyXColors.dim),
        if (status == 'solved' || status == 'closed') _act('TEKRAR AÇ', Icons.restart_alt_rounded, () => _op('ticket_status', target: id, status: 'reviewing', ok: 'Tekrar açıldı')),
        if (money) _act('İŞLEM GEÇMİŞİ', Icons.receipt_long_rounded, () => unawaited(_transactions(id)), color: OkeyXColors.cyan),
        if (money && _perms.contains('wallet.adjust')) _act('BAKİYE DÜZELT', Icons.account_balance_wallet_rounded, () => unawaited(_walletFix(id)), color: OkeyXColors.amber),
      ]),
    ]));
  }

  Future<void> _transactions(String id) async {
    try {
      final out = await widget.api.staff2Op('ticket_transactions', target: id);
      if (!mounted) return;
      final receipts = (out['receipts'] as List? ?? const []);
      final adj = (out['adjustments'] as List? ?? const []);
      final games = (out['chance_games'] as List? ?? const []);
      final w = out['wallet'] is Map ? out['wallet'] as Map : const {};
      await showDialog<void>(
        context: context,
        builder: (d) => AlertDialog(
          backgroundColor: const Color(0xFF14241C),
          title: const Text('İşlem geçmişi'),
          content: SizedBox(
            width: 520,
            height: 360,
            child: ListView(children: [
              Text('Şu an: ${okxShort(_int(w['coins']))} altın • ${_int(w['diamonds'])} elmas', style: const TextStyle(fontWeight: FontWeight.w900, color: OkeyXColors.gold)),
              const SizedBox(height: 8),
              const Text('SATIN ALMALAR', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: OkeyXColors.muted)),
              if (receipts.isEmpty) const Text('Kayıt yok', style: TextStyle(fontSize: 11)),
              for (final r in receipts) Text('${(r as Map)['sku'] ?? r['product_id'] ?? ''} • ${r['status'] ?? ''} • ${r['order_id'] ?? ''}', style: const TextStyle(fontSize: 11)),
              const SizedBox(height: 8),
              const Text('YÖNETİM DÜZELTMELERİ', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: OkeyXColors.muted)),
              if (adj.isEmpty) const Text('Kayıt yok', style: TextStyle(fontSize: 11)),
              for (final a in adj) Text('${(a as Map)['currency']} ${a['actual']} • ${a['reason']}', style: const TextStyle(fontSize: 11)),
              const SizedBox(height: 8),
              const Text('ŞANS OYUNLARI (son 40)', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: OkeyXColors.muted)),
              for (final g in games) Text('${(g as Map)['game']} • bahis ${g['wager_coins']} • ödeme ${g['payout_coins']}', style: const TextStyle(fontSize: 11)),
            ]),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('KAPAT'))],
        ),
      );
      await _refresh(keepDetail: true);
    } catch (e) {
      _toast('$e'.contains('permission') ? 'Bu işlem için yetkin yok.' : 'Geçmiş alınamadı.');
    }
  }

  Future<void> _walletFix(String id) async {
    final amount = TextEditingController();
    final reason = TextEditingController();
    var currency = 'coins';
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(builder: (d, set) => AlertDialog(
        backgroundColor: const Color(0xFF14241C),
        title: const Text('Bakiye düzelt'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Önce işlem geçmişini incelemiş olmalısın (son 30 dk). Tutar eksi olabilir.', style: TextStyle(fontSize: 11, color: OkeyXColors.muted)),
          SegmentedButton<String>(segments: const [ButtonSegment(value: 'coins', label: Text('Altın')), ButtonSegment(value: 'diamonds', label: Text('Elmas'))], selected: {currency}, onSelectionChanged: (v) => set(() => currency = v.first)),
          TextField(controller: amount, keyboardType: const TextInputType.numberWithOptions(signed: true), decoration: const InputDecoration(labelText: 'Tutar')),
          TextField(controller: reason, decoration: const InputDecoration(labelText: 'Gerekçe')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('VAZGEÇ')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('UYGULA')),
        ],
      )),
    );
    if (ok != true) return;
    await _op('ticket_wallet', target: id, currency: currency, amount: int.tryParse(amount.text.trim()) ?? 0, reason: reason.text.trim(), ok: 'Bakiye güncellendi');
  }

  Future<void> _assignTo(String id, String op, String needPerm) async {
    try {
      final roles = await widget.api.staff2Get('roles');
      if (!mounted) return;
      final staff = (roles['staff'] as List? ?? const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
      final pick = await showDialog<String>(
        context: context,
        builder: (d) => SimpleDialog(
          backgroundColor: const Color(0xFF14241C),
          title: const Text('Kime atansın?'),
          children: [for (final s in staff) SimpleDialogOption(onPressed: () => Navigator.pop(d, '${s['id']}'), child: Text('${s['name']} • ${s['role_name']}${s['online'] == true ? ' • çevrimiçi' : ''}'))],
        ),
      );
      if (pick != null) await _op(op, target: id, value: pick, ok: 'Atandı');
    } catch (_) {
      _toast('Yetkili listesi için rol yönetimi yetkisi gerekir; kendine alabilirsin.');
    }
  }

  Future<void> _sanctionDialog(String pid, String name, {String complaintId = ''}) async {
    var type = 'warn';
    var minutes = 60;
    final reason = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(builder: (d, set) => AlertDialog(
        backgroundColor: const Color(0xFF14241C),
        title: Text('$name • yaptırım'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(spacing: 6, children: [
            for (final o in const [('warn', 'Uyarı'), ('mute', 'Susturma'), ('ban', 'Ban'), ('unmute', 'Susturmayı kaldır'), ('unban', 'Banı kaldır')])
              ChoiceChip(label: Text(o.$2), selected: type == o.$1, onSelected: (_) => set(() => type = o.$1)),
          ]),
          if (type == 'mute' || type == 'ban') ...[
            const SizedBox(height: 8),
            Wrap(spacing: 6, children: [
              for (final o in const [(60, '1 saat'), (1440, '1 gün'), (10080, '7 gün'), (43200, '30 gün'), (0, 'Kalıcı')])
                ChoiceChip(label: Text(o.$2), selected: minutes == o.$1, onSelected: (_) => set(() => minutes = o.$1)),
            ]),
          ],
          TextField(controller: reason, maxLength: 200, decoration: const InputDecoration(labelText: 'Gerekçe (zorunlu)')),
          const Text('Susturma global, kulüp ve masa sohbetini kapatır; ban girişi ve oyunu kapatır. Süre bitince kendiliğinden kalkar.', style: TextStyle(fontSize: 10.5, color: OkeyXColors.muted)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('VAZGEÇ')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('UYGULA')),
        ],
      )),
    );
    if (ok != true) return;
    await _op('sanction', target: pid, status: type, minutes: minutes, reason: reason.text.trim(), value: complaintId, ok: 'Uygulandı');
  }

  // ───────── yetkililer ─────────
  Widget _rolesView() {
    final staff = (_list['staff'] as List? ?? const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    final roles = (_list['roles'] as List? ?? const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    final perms = _list['permissions'] is Map ? Map<String, dynamic>.from(_list['permissions'] as Map) : const <String, dynamic>{};
    return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(
        flex: 3,
        child: _box(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const Text('YETKİLİLER', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: OkeyXColors.gold, letterSpacing: 1.2)),
            const Spacer(),
            OkxButton.green(label: 'ROL VER', icon: Icons.person_add_rounded, height: 30, fontSize: 10.5, padding: const EdgeInsets.symmetric(horizontal: 10), onTap: () => unawaited(_grantRole(roles))),
          ]),
          const SizedBox(height: 6),
          Expanded(
            child: ListView(children: [
              for (final s in staff)
                ListTile(
                  dense: true,
                  leading: OkxAvatar(name: '${s['name']}', size: 30, online: s['online'] == true),
                  title: Text('${s['name']}', style: const TextStyle(fontWeight: FontWeight.w900)),
                  subtitle: Text('${s['role_name']} • ${_int(s['actions'])} işlem${s['last_action_at'] != null ? ' • son ${_ago(_int(s['last_action_at']))}' : ''}', style: const TextStyle(fontSize: 11)),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    IconButton(tooltip: 'İşlem geçmişi', onPressed: () => unawaited(_staffHistory('${s['id']}', '${s['name']}')), icon: const Icon(Icons.history_rounded, size: 18)),
                    IconButton(tooltip: 'Rolü değiştir', onPressed: () => unawaited(_changeRole('${s['id']}', '${s['name']}', roles)), icon: const Icon(Icons.edit_rounded, size: 18)),
                  ]),
                ),
            ]),
          ),
        ])),
      ),
      const SizedBox(width: 8),
      Expanded(
        flex: 2,
        child: _box(ListView(children: [
          const Text('ROLLER VE YETKİLER', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: OkeyXColors.gold, letterSpacing: 1.2)),
          const SizedBox(height: 6),
          for (final r in roles)
            ExpansionTile(
              dense: true,
              tilePadding: EdgeInsets.zero,
              title: Text('${r['name']}  (rütbe ${r['rank']})', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800)),
              subtitle: Text(r['assignable'] == true ? 'Atayabilirsin' : 'Senin rütbende ya da üstünde', style: const TextStyle(fontSize: 10)),
              children: [
                Wrap(spacing: 4, runSpacing: 4, children: [for (final p in (r['perms'] as List? ?? const [])) _pill('${perms[p] ?? p}', OkeyXColors.mint)]),
                if (r['builtin'] != true && r['assignable'] == true)
                  TextButton(onPressed: () => _op('delete_role', target: '${r['id']}', ok: 'Rol silindi'), child: const Text('ROLÜ SİL', style: TextStyle(color: OkeyXColors.danger))),
                const SizedBox(height: 6),
              ],
            ),
          TextButton.icon(onPressed: () => unawaited(_customRole(perms)), icon: const Icon(Icons.add_rounded), label: const Text('ÖZEL ROL OLUŞTUR')),
          const Text('Kimse kendi rolünü değiştiremez ve kendi rütbesine eşit ya da üst bir rol veremez. Her değişiklik denetim kaydına yazılır.', style: TextStyle(fontSize: 10, color: OkeyXColors.dim)),
        ])),
      ),
    ]);
  }

  Future<void> _grantRole(List<Map<String, dynamic>> roles) async {
    final id = await _ask('Oyuncu ID (hesap kimliği)', hint: 'player id');
    if (id == null || !mounted) return;
    await _changeRole(id, id, roles);
  }

  Future<void> _changeRole(String pid, String name, List<Map<String, dynamic>> roles) async {
    final pick = await showDialog<String>(
      context: context,
      builder: (d) => SimpleDialog(
        backgroundColor: const Color(0xFF14241C),
        title: Text('$name • rol'),
        children: [
          for (final r in roles.where((r) => r['assignable'] == true)) SimpleDialogOption(onPressed: () => Navigator.pop(d, '${r['id']}'), child: Text('${r['name']}')),
          SimpleDialogOption(onPressed: () => Navigator.pop(d, 'none'), child: const Text('Rolü kaldır', style: TextStyle(color: OkeyXColors.danger))),
        ],
      ),
    );
    if (pick == null) return;
    await _op('set_role', target: pid, value: pick == 'none' ? '' : pick, ok: 'Rol güncellendi');
  }

  Future<void> _customRole(Map<String, dynamic> perms) async {
    final name = TextEditingController();
    var rank = 20;
    final chosen = <String>{};
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(builder: (d, set) => AlertDialog(
        backgroundColor: const Color(0xFF14241C),
        title: const Text('Özel rol'),
        content: SizedBox(
          width: 480,
          child: ListView(shrinkWrap: true, children: [
            TextField(controller: name, decoration: const InputDecoration(labelText: 'Rol adı')),
            Row(children: [const Text('Rütbe'), Expanded(child: Slider(min: 1, max: 79, divisions: 78, value: rank.toDouble(), label: '$rank', onChanged: (v) => set(() => rank = v.round())))]),
            for (final p in perms.entries)
              CheckboxListTile(dense: true, value: chosen.contains(p.key), onChanged: (v) => set(() => v == true ? chosen.add(p.key) : chosen.remove(p.key)), title: Text('${p.value}', style: const TextStyle(fontSize: 12))),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('VAZGEÇ')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('KAYDET')),
        ],
      )),
    );
    if (ok != true) return;
    try {
      await widget.api.staff2Op('save_role', value: name.text.trim(), rank: rank, perms: chosen.toList());
      _toast('Rol kaydedildi');
      await _refresh();
    } catch (e) {
      _toast('$e'.contains('missing_permission') ? 'Kendinde olmayan bir yetkiyi veremezsin.' : '$e'.contains('rank') ? 'Rütbe seninkinden düşük olmalı.' : 'Rol kaydedilemedi.');
    }
  }

  Future<void> _staffHistory(String pid, String name) async {
    try {
      final out = await widget.api.staff2Get('audit', {'actor': pid, 'limit': '100'});
      if (!mounted) return;
      final rows = (out['rows'] as List? ?? const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
      await showDialog<void>(
        context: context,
        builder: (d) => AlertDialog(
          backgroundColor: const Color(0xFF14241C),
          title: Text('$name • işlem geçmişi'),
          content: SizedBox(width: 520, height: 360, child: ListView(children: [for (final r in rows) _auditRow(r)])),
          actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('KAPAT'))],
        ),
      );
    } catch (_) {
      _toast('Geçmiş alınamadı.');
    }
  }

  Widget _auditView() {
    final rows = (_list['rows'] as List? ?? const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    return _box(rows.isEmpty ? const Center(child: Text('Kayıt yok.', style: TextStyle(color: OkeyXColors.muted))) : ListView(children: [for (final r in rows) _auditRow(r)]));
  }

  Widget _auditRow(Map<String, dynamic> r) {
    final extra = Map<String, dynamic>.from(r)..removeWhere((k, _) => const {'id', 'actor', 'action', 'created_at'}.contains(k));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(width: 70, child: Text(_ago(_int(r['created_at'])), style: const TextStyle(fontSize: 10.5, color: OkeyXColors.dim))),
        SizedBox(width: 150, child: Text('${r['action']}', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: OkeyXColors.gold))),
        Expanded(child: Text('${r['actor']} • ${extra.entries.where((e) => e.value != null).map((e) => '${e.key}: ${e.value}').join(' • ')}', style: const TextStyle(fontSize: 11, color: OkeyXColors.muted))),
      ]),
    );
  }

  // ───────── mağaza yönetimi ─────────
  static const _catNames = <String, String>{
    'rack': 'Istaka', 'tiles': 'Taş', 'cloth': 'Masa', 'music_kit': 'Müzik', 'frame': 'Çerçeve', 'avatar': 'Avatar',
    'title': 'Unvan', 'sound_pack': 'Ses', 'victory_fx': 'Bitiş', 'spawn_fx': 'Giriş', 'emoji_pack': 'Emoji',
  };
  String _storeCat = 'rack';

  Widget _storeView() {
    final items = (_list['items'] as List? ?? const []).map((e) => Map<String, dynamic>.from(e as Map)).where((i) => '${i['category']}' == _storeCat).toList();
    return _box(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(
          child: SizedBox(
            height: 30,
            child: ListView(scrollDirection: Axis.horizontal, children: [
              for (final c in _catNames.entries)
                Padding(padding: const EdgeInsets.only(right: 5), child: ChoiceChip(visualDensity: VisualDensity.compact, label: Text(c.value, style: const TextStyle(fontSize: 10.5)), selected: _storeCat == c.key, onSelected: (_) => setState(() => _storeCat = c.key))),
            ]),
          ),
        ),
        OkxButton.green(label: 'YENİ ÜRÜN', icon: Icons.add_rounded, height: 30, fontSize: 10.5, padding: const EdgeInsets.symmetric(horizontal: 10), onTap: () => unawaited(_editItem({'category': _storeCat}))),
      ]),
      const SizedBox(height: 6),
      Expanded(
        child: ListView(children: [
          for (final i in items)
            Container(
              margin: const EdgeInsets.only(bottom: 5),
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), color: Colors.white.withValues(alpha: i['archived'] == true ? .015 : .04)),
              child: Row(children: [
                if ('${i['image_url'] ?? ''}'.isNotEmpty)
                  ClipRRect(borderRadius: BorderRadius.circular(6), child: Image.network('${i['image_url']}', width: 36, height: 36, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox(width: 36)))
                else
                  const Icon(Icons.inventory_2_rounded, color: OkeyXColors.dim),
                const SizedBox(width: 8),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Flexible(child: Text('${i['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w900, color: i['archived'] == true ? OkeyXColors.dim : OkeyXColors.cream))),
                    if (i['featured'] == true) ...[const SizedBox(width: 4), _pill('ÖNE ÇIKAN', OkeyXColors.gold)],
                    if (i['archived'] == true) ...[const SizedBox(width: 4), _pill('ARŞİV', OkeyXColors.dim)] else if (i['on_sale'] != true) ...[const SizedBox(width: 4), _pill('SATIŞ DIŞI', OkeyXColors.amber)],
                    if (i['default'] == true) ...[const SizedBox(width: 4), _pill('VARSAYILAN', OkeyXColors.mint)],
                  ]),
                  Text('${_int(i['price'])} ${i['currency'] == 'diamonds' ? 'elmas' : 'altın'}${_int(i['discount_percent']) > 0 ? ' • %${_int(i['discount_percent'])} indirim' : ''} • ${_int((i['sales'] as Map?)?['count'])} satış • ${_int(i['owners'])} sahip • sıra ${i['sort_order'] ?? '-'}',
                      style: const TextStyle(fontSize: 10.5, color: OkeyXColors.muted)),
                ])),
                IconButton(tooltip: 'Düzenle', onPressed: () => unawaited(_editItem(i)), icon: const Icon(Icons.edit_rounded, size: 18)),
                if (i['default'] != true)
                  IconButton(
                    tooltip: i['archived'] == true ? 'Arşivden çıkar' : 'Arşivle (sahipler korur)',
                    onPressed: () async {
                      try {
                        await widget.api.staffStoreArchive('${i['id']}', i['archived'] != true);
                        _toast(i['archived'] == true ? 'Tekrar satışta' : 'Arşivlendi • sahipleri kullanmaya devam eder');
                        await _refresh();
                      } catch (_) {
                        _toast('İşlem yapılamadı');
                      }
                    },
                    icon: Icon(i['archived'] == true ? Icons.unarchive_rounded : Icons.archive_rounded, size: 18),
                  ),
              ]),
            ),
        ]),
      ),
    ]));
  }

  Future<void> _editItem(Map<String, dynamic> item) async {
    final creating = '${item['id'] ?? ''}'.isEmpty;
    final c = <String, TextEditingController>{
      for (final k in const ['name', 'description', 'image_url', 'track_url', 'campaign_url', 'price', 'discount_percent', 'sort_order'])
        k: TextEditingController(text: item[k] == null ? '' : '${item[k]}'),
    };
    var currency = '${item['currency'] ?? 'coins'}';
    var rarity = '${item['rarity'] ?? 'common'}';
    var active = item['active'] != false;
    var featured = item['featured'] == true;
    DateTime? start = item['sale_starts_at'] == null ? null : DateTime.fromMillisecondsSinceEpoch(_int(item['sale_starts_at']) * 1000);
    DateTime? end = item['sale_ends_at'] == null ? null : DateTime.fromMillisecondsSinceEpoch(_int(item['sale_ends_at']) * 1000);
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(builder: (d, set) => AlertDialog(
        backgroundColor: const Color(0xFF14241C),
        title: Text(creating ? 'Yeni ürün • ${_catNames[item['category']] ?? ''}' : 'Ürünü düzenle'),
        content: SizedBox(
          width: 520,
          child: ListView(shrinkWrap: true, children: [
            TextField(controller: c['name'], decoration: const InputDecoration(labelText: 'Ad')),
            TextField(controller: c['description'], decoration: const InputDecoration(labelText: 'Açıklama')),
            Row(children: [
              Expanded(child: TextField(controller: c['price'], keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Fiyat'))),
              const SizedBox(width: 8),
              DropdownButton<String>(value: currency, items: const [DropdownMenuItem(value: 'coins', child: Text('Altın')), DropdownMenuItem(value: 'diamonds', child: Text('Elmas'))], onChanged: (v) => set(() => currency = v ?? currency)),
              const SizedBox(width: 8),
              Expanded(child: TextField(controller: c['discount_percent'], keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'İndirim %'))),
            ]),
            Row(children: [
              DropdownButton<String>(value: rarity, items: const [DropdownMenuItem(value: 'common', child: Text('Sıradan')), DropdownMenuItem(value: 'rare', child: Text('Nadir')), DropdownMenuItem(value: 'epic', child: Text('Destansı')), DropdownMenuItem(value: 'legendary', child: Text('Efsanevi'))], onChanged: (v) => set(() => rarity = v ?? rarity)),
              const SizedBox(width: 8),
              Expanded(child: TextField(controller: c['sort_order'], keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Sıralama'))),
            ]),
            TextField(controller: c['image_url'], decoration: const InputDecoration(labelText: 'Görsel adresi (https://)')),
            if ('${item['category']}' == 'music_kit') TextField(controller: c['track_url'], decoration: const InputDecoration(labelText: 'Uzun müzik parçası (https://, ana müziğin yerine çalar)')),
            TextField(controller: c['campaign_url'], decoration: const InputDecoration(labelText: 'Kampanya bağlantısı (https://)')),
            SwitchListTile(dense: true, contentPadding: EdgeInsets.zero, value: active, onChanged: (v) => set(() => active = v), title: const Text('Satışta (aktif)')),
            SwitchListTile(dense: true, contentPadding: EdgeInsets.zero, value: featured, onChanged: (v) => set(() => featured = v), title: const Text('Öne çıkan')),
            Row(children: [
              Expanded(child: OutlinedButton(onPressed: () async { final p = await showDatePicker(context: d, firstDate: DateTime(2025), lastDate: DateTime(2030), initialDate: start ?? DateTime.now()); set(() => start = p); }, child: Text(start == null ? 'Satış başlangıcı: yok' : 'Başlangıç: ${start!.toString().substring(0, 10)}'))),
              const SizedBox(width: 6),
              Expanded(child: OutlinedButton(onPressed: () async { final p = await showDatePicker(context: d, firstDate: DateTime(2025), lastDate: DateTime(2030), initialDate: end ?? DateTime.now().add(const Duration(days: 7))); set(() => end = p); }, child: Text(end == null ? 'Satış bitişi: yok' : 'Bitiş: ${end!.toString().substring(0, 10)}'))),
            ]),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('VAZGEÇ')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('KAYDET')),
        ],
      )),
    );
    if (ok != true) return;
    final payload = <String, dynamic>{
      if (!creating) 'id': item['id'],
      'category': item['category'],
      'name': c['name']!.text.trim(),
      'description': c['description']!.text.trim(),
      'image_url': c['image_url']!.text.trim(),
      'campaign_url': c['campaign_url']!.text.trim(),
      if ('${item['category']}' == 'music_kit') 'track_url': c['track_url']!.text.trim(),
      'price': int.tryParse(c['price']!.text.trim()) ?? 0,
      'discount_percent': int.tryParse(c['discount_percent']!.text.trim()) ?? 0,
      'sort_order': int.tryParse(c['sort_order']!.text.trim()) ?? 500,
      'currency': currency,
      'rarity': rarity,
      'active': active,
      'featured': featured,
      'sale_starts_at': start == null ? null : start!.millisecondsSinceEpoch ~/ 1000,
      'sale_ends_at': end == null ? null : end!.millisecondsSinceEpoch ~/ 1000,
    };
    try {
      final out = await widget.api.staffStoreSave(payload);
      _toast(out['ok'] == true ? 'Ürün kaydedildi' : 'Kaydedilemedi: ${out['code']}');
      await _refresh();
    } catch (e) {
      _toast('$e'.contains('permission') ? 'Mağaza yönetim yetkin yok.' : 'Kaydedilemedi.');
    }
  }

  // ───────── küçük parçalar ─────────
  Widget _personCard(String label, dynamic person, {String? sub}) {
    final p = person is Map ? Map<String, dynamic>.from(person) : const <String, dynamic>{};
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), color: Colors.white.withValues(alpha: .04)),
      child: Row(children: [
        OkxAvatar(name: '${p['name'] ?? '?'}', imageUrl: p['avatar_url'] == null ? null : '${p['avatar_url']}', size: 32, online: p['online'] == true),
        const SizedBox(width: 8),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w900, color: OkeyXColors.dim, letterSpacing: 1)),
          Text('${p['name'] ?? '—'}${p['public_id'] != null ? ' • #${p['public_id']}' : ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w900, color: OkeyXColors.cream)),
          if (sub != null) Text(sub, maxLines: 2, style: const TextStyle(fontSize: 10.5, color: OkeyXColors.muted)),
        ])),
      ]),
    );
  }

  Widget _section(String title, Widget child) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), color: Colors.white.withValues(alpha: .03)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w900, letterSpacing: 1.2, color: OkeyXColors.dim)),
          const SizedBox(height: 4),
          child,
        ]),
      );

  Widget _pill(String text, Color c) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(7), color: c.withValues(alpha: .14)),
        child: Text(text, style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w900, color: c)),
      );

  Widget _act(String label, IconData icon, VoidCallback onTap, {Color color = OkeyXColors.gold}) => OutlinedButton.icon(
        style: OutlinedButton.styleFrom(side: BorderSide(color: color.withValues(alpha: .6)), padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6), visualDensity: VisualDensity.compact),
        onPressed: onTap,
        icon: Icon(icon, size: 15, color: color),
        label: Text(label, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, color: color)),
      );

  String _name(dynamic p) => p is Map ? '${p['name'] ?? '—'}' : '—';

  String _ago(int at) {
    if (at <= 0) return '';
    final d = DateTime.now().millisecondsSinceEpoch ~/ 1000 - at;
    if (d < 60) return 'şimdi';
    if (d < 3600) return '${d ~/ 60} dk önce';
    if (d < 86400) return '${d ~/ 3600} sa önce';
    return '${d ~/ 86400} gün önce';
  }
}

int _int(dynamic v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;
