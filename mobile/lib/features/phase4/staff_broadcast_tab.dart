import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_theme.dart';
import '../lobby/lobby_api.dart';

/// Yetkili paneli → Bildirimler (madde 20): başlık ve metni yaz, kime gideceğini
/// ve ne zaman gideceğini seç. Zamanı gelince oyun içi bildirim kutusuna ve izin
/// veren oyuncuların telefonuna gider. Gönderilen / telefona ulaşan / açılan
/// sayıları listede görünür. Günlük sınır sunucuda uygulanır.
class StaffBroadcastTab extends StatefulWidget {
  const StaffBroadcastTab({super.key, required this.api});
  final LobbyApiClient api;
  @override
  State<StaffBroadcastTab> createState() => _StaffBroadcastTabState();
}

class _StaffBroadcastTabState extends State<StaffBroadcastTab> {
  final _title = TextEditingController();
  final _body = TextEditingController();
  String _audience = 'all';
  DateTime? _at;
  bool _loading = true, _busy = false;
  String _note = '';
  List<Map<String, dynamic>> _rows = [];
  Map<String, String> _audiences = const {'all': 'Herkes'};
  int _limit = 3;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final out = await widget.api.staffBroadcasts();
      if (!mounted) return;
      setState(() {
        _rows = [for (final r in (out['broadcasts'] as List? ?? const [])) if (r is Map) Map<String, dynamic>.from(r)];
        final a = out['audiences'];
        if (a is Map) _audiences = {for (final e in a.entries) '${e.key}': '${e.value}'};
        _limit = (out['daily_limit'] as num?)?.toInt() ?? 3;
        _loading = false;
      });
    } catch (e) {
      if (mounted) setState(() { _loading = false; _note = 'Liste alınamadı (yetki gerekebilir).'; });
    }
  }

  Future<void> _pickTime() async {
    final now = DateTime.now();
    final d = await showDatePicker(context: context, initialDate: now, firstDate: now, lastDate: now.add(const Duration(days: 30)));
    if (d == null || !mounted) return;
    final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(now.add(const Duration(minutes: 10))));
    if (t == null) return;
    setState(() => _at = DateTime(d.year, d.month, d.day, t.hour, t.minute));
  }

  Future<void> _send() async {
    setState(() { _busy = true; _note = ''; });
    final scheduled = _at != null;
    try {
      final out = await widget.api.staffCreateBroadcast(title: _title.text.trim(), body: _body.text.trim(), audience: _audience, sendAt: _at);
      if (!mounted) return;
      if (out['ok'] == true) {
        _title.clear();
        _body.clear();
        setState(() { _at = null; _note = scheduled ? 'Bildirim zamanlandı.' : 'Bildirim sıraya alındı; en geç 1 dakika içinde gider.'; });
        await _load();
      } else {
        setState(() => _note = switch ('${out['code']}') {
              'broadcast_text_required' => 'Başlık ve metin yaz.',
              'broadcast_daily_limit' => 'Bugün için $_limit bildirim sınırı doldu.',
              'broadcast_time_past' => 'Geçmiş bir saat seçilemez.',
              _ => 'Gönderilemedi (${out['code']}).',
            });
      }
    } catch (e) {
      if (mounted) setState(() => _note = 'Gönderilemedi: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _fmt(num? epoch) {
    if (epoch == null) return '-';
    final d = DateTime.fromMillisecondsSinceEpoch((epoch * 1000).round());
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(d.day)}.${two(d.month)} ${two(d.hour)}:${two(d.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    const gold = Color(0xFFE6B450);
    final form = Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), color: const Color(0x6616281F), border: Border.all(color: gold.withValues(alpha: .35))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('YENİ BİLDİRİM', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: gold, letterSpacing: .6)),
        const SizedBox(height: 8),
        TextField(controller: _title, maxLength: 60, decoration: const InputDecoration(labelText: 'Başlık', isDense: true, counterText: '')),
        const SizedBox(height: 6),
        TextField(controller: _body, maxLength: 240, maxLines: 2, decoration: const InputDecoration(labelText: 'Metin', isDense: true)),
        Row(children: [
          Expanded(
            child: DropdownButtonFormField<String>(
              initialValue: _audiences.containsKey(_audience) ? _audience : _audiences.keys.first,
              isDense: true,
              decoration: const InputDecoration(labelText: 'Kime', isDense: true),
              items: [for (final e in _audiences.entries) DropdownMenuItem(value: e.key, child: Text(e.value, style: const TextStyle(fontSize: 13)))],
              onChanged: (v) => setState(() => _audience = v ?? 'all'),
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton.icon(
            onPressed: _pickTime,
            icon: const Icon(Icons.schedule_rounded, size: 16),
            label: Text(_at == null ? 'HEMEN' : _fmt(_at!.millisecondsSinceEpoch / 1000), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 12)),
          ),
          if (_at != null) IconButton(onPressed: () => setState(() => _at = null), icon: const Icon(Icons.close_rounded, size: 16)),
        ]),
        const SizedBox(height: 8),
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: gold, foregroundColor: const Color(0xFF2A1A05)),
          onPressed: _busy ? null : _send,
          icon: const Icon(Icons.send_rounded, size: 18),
          label: Text(_at == null ? 'GÖNDER' : 'ZAMANLA', style: const TextStyle(fontWeight: FontWeight.w900)),
        ),
        if (_note.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(_note, style: const TextStyle(fontSize: 12, color: OkeyXColors.mint, fontWeight: FontWeight.w700))),
        Padding(padding: const EdgeInsets.only(top: 4), child: Text('Günde en fazla $_limit bildirim. Gece 23:00–09:00 arası telefona gitmez, oyun içinde görünür.', style: const TextStyle(fontSize: 10.5, color: Colors.white54))),
      ]),
    );
    final list = _loading
        ? const Center(child: CircularProgressIndicator())
        : _rows.isEmpty
            ? const Center(child: Text('Henüz bildirim yok.', style: TextStyle(color: Colors.white54)))
            : ListView.separated(
                itemCount: _rows.length,
                separatorBuilder: (_, __) => const SizedBox(height: 6),
                itemBuilder: (_, i) {
                  final r = _rows[i];
                  final st = Map<String, dynamic>.from(r['stats'] as Map? ?? const {});
                  final status = '${r['status']}';
                  final (label, color) = switch (status) {
                    'sent' => ('GÖNDERİLDİ', OkeyXColors.mint),
                    'scheduled' => ('ZAMANLANDI', gold),
                    'cancelled' => ('İPTAL', Colors.white38),
                    _ => ('GÖNDERİLİYOR', const Color(0xFF6FA8FF)),
                  };
                  return Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), color: const Color(0x4416281F), border: Border.all(color: Colors.white10)),
                    child: Row(children: [
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${r['title']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13)),
                        Text('${r['body']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, color: Colors.white70)),
                        const SizedBox(height: 3),
                        Text('${_audiences['${r['audience']}'] ?? r['audience']} • ${_fmt(r['send_at'] as num?)}${status == 'sent' ? ' • ${st['targets'] ?? 0} kişi • ${st['push'] ?? 0} telefona • ${st['opened'] ?? 0} açıldı' : ''}',
                            style: const TextStyle(fontSize: 10.5, color: Colors.white54, fontWeight: FontWeight.w700)),
                      ])),
                      const SizedBox(width: 8),
                      Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3), decoration: BoxDecoration(borderRadius: BorderRadius.circular(99), color: color.withValues(alpha: .15), border: Border.all(color: color.withValues(alpha: .5))), child: Text(label, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: color))),
                      if (status == 'scheduled')
                        IconButton(
                          tooltip: 'İptal et',
                          onPressed: () async {
                            await widget.api.staffCancelBroadcast('${r['id']}');
                            await _load();
                          },
                          icon: const Icon(Icons.cancel_rounded, size: 18, color: Colors.white54),
                        ),
                    ]),
                  );
                },
              );
    return LayoutBuilder(builder: (context, c) {
      if (c.maxWidth > 760) {
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 340, child: SingleChildScrollView(child: form)),
          const SizedBox(width: 10),
          Expanded(child: list),
        ]);
      }
      return Column(children: [form, const SizedBox(height: 8), Expanded(child: list)]);
    });
  }
}
