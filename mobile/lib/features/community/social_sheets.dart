import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_theme.dart';
import '../../widgets/okx_ds.dart';
import '../../widgets/okx_kit.dart';
import '../lobby/lobby_api.dart';

/// 20.11.24 ortak sosyal sayfalar: şikâyet (kategori + kanıt), çıkartma /
/// hazır mesaj seçici, ceza ve itiraz. Bütün işlemler sunucuda doğrulanır.

const complaintCategories = <(String, String, IconData)>[
  ('insult', 'Küfür ve hakaret', Icons.record_voice_over_rounded),
  ('cheat', 'Hile şüphesi', Icons.gpp_maybe_rounded),
  ('spam', 'Spam ve reklam', Icons.campaign_rounded),
  ('scam', 'Dolandırıcılık', Icons.money_off_rounded),
  ('harassment', 'Rahatsız etme / taciz', Icons.do_not_disturb_on_rounded),
  ('rule_abuse', 'Oyun kurallarını kötüye kullanma', Icons.rule_rounded),
  ('profile', 'Uygunsuz profil / isim', Icons.badge_rounded),
  ('other', 'Diğer', Icons.more_horiz_rounded),
];

String socialError(Object e) {
  final s = '$e';
  if (s.contains('already_reported')) return 'Bu oyuncuyu bu konuda zaten şikâyet ettin; incelemesi sürüyor.';
  if (s.contains('complaint_limit')) return 'Bugün çok fazla şikâyet gönderdin. Yarın tekrar deneyebilirsin.';
  if (s.contains('cannot_report_self')) return 'Kendini şikâyet edemezsin.';
  if (s.contains('account_muted')) return 'Susturulduğun için şu an mesaj gönderemezsin.';
  if (s.contains('account_banned')) return 'Hesabın kısıtlı.';
  if (s.contains('relationship_blocked')) return 'Bu oyuncu seni engellemiş.';
  if (s.contains('you_blocked_user')) return 'Bu oyuncuyu engelledin. Mesaj atmak için önce engeli kaldır.';
  if (s.contains('dm_closed')) return 'Bu oyuncu özel mesajlarını kapatmış.';
  if (s.contains('dm_wait_reply')) return 'Arkadaşın olmayan oyuncuya yanıt gelmeden en fazla 3 mesaj atabilirsin.';
  if (s.contains('slow_down')) return 'Biraz yavaş: art arda çok mesaj gönderdin.';
  if (s.contains('duplicate')) return 'Aynı mesajı tekrar gönderemezsin.';
  if (s.contains('message_rejected')) return 'Mesaj reklam/spam gibi göründüğü için gönderilmedi.';
  if (s.contains('message_too_long')) return 'Mesaj çok uzun.';
  if (s.contains('appeal_exists')) return 'Bu ceza için zaten itiraz ettin.';
  if (s.contains('appeal_too_short')) return 'İtiraz gerekçen en az 10 karakter olmalı.';
  if (s.contains('sanction_not_active')) return 'Bu ceza artık aktif değil.';
  if (s.contains('table_banned')) return 'Masa yasağın sürüyor; şu an masalara katılamazsın.';
  return 'Bağlantı sorunu • tekrar dene';
}

void socialToast(BuildContext context, String m) =>
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(m), behavior: SnackBarBehavior.floating));

/// Oyuncu / mesaj şikâyeti. [channel] + [messageId] verilirse mesaj şikâyeti olur
/// (sohbet bağlamı kanıt olarak sunucuda eklenir).
Future<void> showReportSheet(
  BuildContext context,
  LobbyApiClient api, {
  required String targetId,
  required String targetName,
  String? roomId,
  String source = 'player',
  String? channel,
  String? messageId,
}) async {
  var category = channel != null ? 'insult' : 'other';
  final note = TextEditingController();
  var sending = false;
  final done = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (c) => StatefulBuilder(builder: (c, set) {
      Future<void> submit() async {
        if (sending) return;
        set(() => sending = true);
        try {
          final out = channel != null && messageId != null
              ? await api.chatReport(channel, messageId, category: category, text: note.text.trim())
              : await api.fileComplaint(targetId, category, text: note.text.trim(), roomId: roomId, evidenceNote: note.text.trim(), source: source);
          if (c.mounted) Navigator.pop(c, out['ok'] == true);
        } catch (e) {
          if (c.mounted) {
            set(() => sending = false);
            socialToast(c, socialError(e));
          }
        }
      }

      return Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(c).bottom),
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(messageId != null ? 'Mesajı şikâyet et' : '$targetName adlı oyuncuyu şikâyet et', style: OkxText.display.copyWith(fontSize: 19)),
              const SizedBox(height: 4),
              const Text('Şikâyetler yetkililer tarafından incelenir; otomatik ceza verilmez. Masa ve sohbet kayıtları kanıt olarak eklenir.',
                  style: OkxText.subtitle),
              const SizedBox(height: 10),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final cat in complaintCategories)
                  OkxChip(label: cat.$2, selected: category == cat.$1, leading: Icon(cat.$3, size: 14, color: category == cat.$1 ? Colors.black87 : OkeyXColors.muted), onTap: () => set(() => category = cat.$1)),
              ]),
              const SizedBox(height: 10),
              TextField(
                controller: note,
                maxLength: 600,
                maxLines: 3,
                decoration: const InputDecoration(hintText: 'Ne oldu? Kanıt olarak ne gördüğünü yaz (ör. hangi mesaj, hangi el)…', isDense: true),
              ),
              Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                OkxButton.ghost(label: 'VAZGEÇ', height: 40, fontSize: 11.5, onTap: () => Navigator.pop(c, false)),
                const SizedBox(width: 8),
                OkxButton(label: sending ? 'GÖNDERİLİYOR…' : 'ŞİKÂYET ET', icon: Icons.flag_rounded, height: 40, fontSize: 11.5, onTap: sending ? null : () => unawaited(submit())),
              ]),
            ]),
          ),
        ),
      );
    }),
  );
  note.dispose();
  if (done == true && context.mounted) socialToast(context, 'Şikâyetin alındı. Yetkililer inceleyecek.');
}

/// Çıkartma ya da hazır mesaj seçici. Dönen değer: {'sticker': id} ya da {'text': mesaj}.
Future<Map<String, String>?> showStickerSheet(BuildContext context, LobbyApiClient api) async {
  Map<String, dynamic> meta;
  try {
    meta = await api.chatMeta();
  } catch (_) {
    meta = const {};
  }
  if (!context.mounted) return null;
  final stickers = (meta['stickers'] is List ? meta['stickers'] as List : const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  final quick = (meta['quick_messages'] is List ? meta['quick_messages'] as List : const []).map((e) => '$e').toList();
  return showModalBottomSheet<Map<String, String>>(
    context: context,
    builder: (c) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          const OkxSectionTitle('Çıkartmalar'),
          if (stickers.isEmpty) const Text('Çıkartmalar yüklenemedi.', style: OkxText.subtitle),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final s in stickers)
              OkxPressable(
                onTap: () => Navigator.pop(c, {'sticker': '${s['id']}'}),
                semanticLabel: '${s['label']}',
                child: Container(
                  width: 74,
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), color: Colors.white.withValues(alpha: .05), border: Border.all(color: const Color(0x55C99A3E))),
                  child: Column(children: [
                    Text('${s['emoji']}', style: const TextStyle(fontSize: 28)),
                    Text('${s['label']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: OkeyXColors.cream)),
                  ]),
                ),
              ),
          ]),
          const SizedBox(height: 12),
          const OkxSectionTitle('Hazır mesajlar'),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final q in quick) OkxChip(label: q, onTap: () => Navigator.pop(c, {'text': q})),
          ]),
        ]),
      ),
    ),
  );
}

/// Aktif cezalar, itiraz geçmişi ve yeni itiraz formu.
Future<void> showAppealSheet(BuildContext context, LobbyApiClient api) async {
  await showModalBottomSheet<void>(context: context, isScrollControlled: true, builder: (c) => _AppealSheet(api: api));
}

class _AppealSheet extends StatefulWidget {
  const _AppealSheet({required this.api});
  final LobbyApiClient api;

  @override
  State<_AppealSheet> createState() => _AppealSheetState();
}

class _AppealSheetState extends State<_AppealSheet> {
  Map<String, dynamic>? _data;
  String? _error;
  final _text = TextEditingController();
  String? _target;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final out = await widget.api.myAppeals();
      if (mounted) setState(() => _data = out);
    } catch (e) {
      if (mounted) setState(() => _error = socialError(e));
    }
  }

  Future<void> _send() async {
    final id = _target;
    if (id == null || _sending) return;
    setState(() => _sending = true);
    try {
      await widget.api.fileAppeal(id, _text.text.trim());
      _text.clear();
      _target = null;
      if (mounted) socialToast(context, 'İtirazın alındı. Sonuç bildirim olarak gelecek.');
      await _load();
    } catch (e) {
      if (mounted) socialToast(context, socialError(e));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  String _when(dynamic end) {
    final v = (end as num?)?.toInt();
    if (v == null || v == 0) return 'Kalıcı';
    final t = DateTime.fromMillisecondsSinceEpoch(v * 1000);
    return '${t.day.toString().padLeft(2, '0')}.${t.month.toString().padLeft(2, '0')} ${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}\'e kadar';
  }

  @override
  Widget build(BuildContext context) {
    final d = _data;
    final labels = d?['labels'] is Map ? Map<String, dynamic>.from(d!['labels'] as Map) : const <String, dynamic>{};
    final statuses = d?['statuses'] is Map ? Map<String, dynamic>.from(d!['statuses'] as Map) : const <String, dynamic>{};
    final active = d?['active'] is Map ? Map<String, dynamic>.from(d!['active'] as Map) : const <String, dynamic>{};
    final rows = (active['rows'] is List ? active['rows'] as List : const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    final appeals = (d?['appeals'] is List ? d!['appeals'] as List : const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    final appealed = appeals.map((a) => '${a['sanction_id']}').toSet();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text('Cezalarım ve itiraz', style: OkxText.display.copyWith(fontSize: 19)),
            const SizedBox(height: 8),
            if (d == null && _error == null) const Padding(padding: EdgeInsets.all(18), child: Center(child: CircularProgressIndicator(color: OkeyXColors.gold))),
            if (_error != null) Text(_error!, style: OkxText.subtitle),
            if (d != null && rows.isEmpty) const Text('Hesabında aktif bir ceza yok. 👍', style: OkxText.body),
            for (final r in rows)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), color: const Color(0x22FF5A5A), border: Border.all(color: const Color(0x66FF5A5A))),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${labels['${r['type']}'] ?? r['type']} • ${_when(r['ends_at'])}', style: OkxText.title.copyWith(fontSize: 14)),
                  const SizedBox(height: 2),
                  Text('Gerekçe: ${r['reason'] ?? '-'}', style: OkxText.subtitle),
                  const SizedBox(height: 6),
                  if (appealed.contains('${r['id']}'))
                    const Text('İtirazın inceleniyor.', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: OkeyXColors.amber))
                  else if (_target == '${r['id']}') ...[
                    TextField(controller: _text, maxLength: 800, maxLines: 3, decoration: const InputDecoration(hintText: 'Neden haksız olduğunu düşünüyorsun? (en az 10 karakter)', isDense: true)),
                    Align(
                      alignment: Alignment.centerRight,
                      child: OkxButton(label: _sending ? 'GÖNDERİLİYOR…' : 'İTİRAZI GÖNDER', height: 38, fontSize: 11, onTap: _sending ? null : () => unawaited(_send())),
                    ),
                  ] else
                    OkxButton.ghost(label: 'İTİRAZ ET', icon: Icons.gavel_rounded, height: 36, fontSize: 11, onTap: () => setState(() => _target = '${r['id']}')),
                ]),
              ),
            if (appeals.isNotEmpty) ...[
              const SizedBox(height: 6),
              const OkxSectionTitle('İtiraz geçmişi'),
              for (final a in appeals)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(a['status'] == 'accepted' ? Icons.check_circle_rounded : a['status'] == 'rejected' ? Icons.cancel_rounded : Icons.hourglass_top_rounded,
                      color: a['status'] == 'accepted' ? OkeyXColors.neon : a['status'] == 'rejected' ? OkeyXColors.danger : OkeyXColors.amber),
                  title: Text('${labels['${(a['sanction'] as Map?)?['type']}'] ?? 'Ceza'} • ${statuses['${a['status']}'] ?? a['status']}', style: OkxText.body),
                  subtitle: Text('${a['decision_note'] ?? ''}'.isEmpty ? '${a['text']}' : 'Yetkili notu: ${a['decision_note']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: OkxText.subtitle),
                ),
            ],
          ]),
        ),
      ),
    );
  }
}
