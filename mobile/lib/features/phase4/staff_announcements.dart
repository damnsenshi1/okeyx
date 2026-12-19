import 'package:flutter/material.dart';

typedef _Row = Map<String, dynamic>;
const _groups = {
  'all': 'Herkes',
  'guest': 'Misafirler',
  'registered': 'Kayıtlılar',
  'vip': 'VIP',
};
const _states = {
  'draft': 'Taslak',
  'scheduled': 'Planlandı',
  'cancelled': 'İptal edildi',
  'done': 'Tamamlandı',
  'expired': 'Süresi doldu',
};
String _time(int epoch) => DateTime.fromMillisecondsSinceEpoch(
  epoch * 1000,
  isUtc: true,
).add(const Duration(hours: 3)).toString().substring(0, 16);
int? noticeEpoch(String value) {
  final time = DateTime.tryParse('$value:00+03:00');
  if (time == null) return null;
  final epoch = time.millisecondsSinceEpoch ~/ 1000;
  return _time(epoch) == value && time.hour >= 6 && time.hour < 18
      ? epoch
      : null;
}

class StaffAnnouncements extends StatefulWidget {
  final List<_Row> rows;
  final Future<_Row> Function(_Row) save;
  final Future<void> Function() reload;
  const StaffAnnouncements({
    super.key,
    required this.rows,
    required this.save,
    required this.reload,
  });
  @override
  State<StaffAnnouncements> createState() => _StaffAnnouncementsState();
}

class _StaffAnnouncementsState extends State<StaffAnnouncements> {
  bool busy = false;
  String status = '';
  Future<void> submit(_Row data) async {
    if (busy) return;
    setState(() {
      busy = true;
      status = '';
    });
    try {
      final r = await widget.save(data);
      if (!mounted) return;
      setState(
        () => status = r['ok'] == true
            ? 'Kaydedildi.'
            : switch (r['code']) {
                'changed' => 'Kayıt değişmiş. Güncel taslağı kontrol edin.',
                'notice_limit' => 'Taslak sınırı doldu.',
                _ => 'Kaydedilemedi. Tarihi ve yetkinizi kontrol edin.',
              },
      );
      await widget.reload();
    } catch (_) {
      if (mounted)
        setState(
          () => status = 'Bağlantı hatası. Yenilemeden tekrar göndermeyin.',
        );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> edit([_Row? row]) async {
    final draft = await showDialog<_Row>(
      context: context,
      builder: (_) => _Editor(row),
    );
    if (mounted && draft != null) await submit(draft);
  }

  Future<void> confirm(_Row row, String action) async {
    final label = action == 'schedule' ? 'Planla' : 'İptal et';
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        scrollable: true,
        title: Text('$label • ${row['title']}'),
        content: Text(
          '${row['message']}\n\n${_groups[row['target']]} • ${_time(row['at'])} TSİ\nOyun içi gelen kutusu',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(label),
          ),
        ],
      ),
    );
    if (mounted && ok == true)
      await submit({
        'action': action,
        'id': row['id'],
        'revision': row['revision'],
      });
  }

  @override
  Widget build(BuildContext context) => ExpansionTile(
    title: const Text('Oyun içi duyurular'),
    children: [
      const Text(
        'TSİ 09.00–20.59 • Oyuncu başına 24 saatte en fazla bir duyuru',
      ),
      TextButton(
        onPressed: busy ? null : () => edit(),
        child: const Text('Yeni taslak'),
      ),
      if (status.isNotEmpty) Text(status),
      for (final row in widget.rows)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${_states[row['state']]} • ${row['title']}'),
                Text(row['message']),
                Text('${_groups[row['target']]} • ${_time(row['at'])} TSİ'),
                Text(
                  'Gelen kutusuna eklendi ${row['delivered']} • Açıldı ${row['opened']}',
                ),
                Wrap(
                  children: [
                    if (row['state'] == 'draft') ...[
                      TextButton(
                        onPressed: busy ? null : () => edit(row),
                        child: const Text('Düzenle'),
                      ),
                      TextButton(
                        onPressed: busy ? null : () => confirm(row, 'schedule'),
                        child: const Text('Planla'),
                      ),
                    ],
                    if ({'draft', 'scheduled'}.contains(row['state']))
                      TextButton(
                        onPressed: busy ? null : () => confirm(row, 'cancel'),
                        child: const Text('İptal et'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
    ],
  );
}

class _Editor extends StatefulWidget {
  final _Row? row;
  const _Editor(this.row);
  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  late final _Row data = {...?widget.row, 'action': 'draft'};
  late String group = data['target'] ?? 'all';
  late String when = data['at'] == null
      ? '${DateTime.now().toUtc().add(const Duration(hours: 27)).toString().substring(0, 10)} 10:00'
      : _time(data['at']);
  final form = GlobalKey<FormState>();
  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text('Duyuru taslağı'),
    content: Form(
      key: form,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final key in ['title', 'message'])
            TextFormField(
              initialValue: data[key],
              maxLength: key == 'title' ? 52 : 180,
              maxLines: key == 'title' ? 1 : 3,
              decoration: InputDecoration(
                labelText: key == 'title' ? 'Başlık' : 'Mesaj',
              ),
              validator: (v) =>
                  v == null || v.trim().isEmpty ? 'Boş bırakılamaz' : null,
              onSaved: (v) => data[key] = v!.trim(),
            ),
          DropdownButtonFormField<String>(
            initialValue: group,
            items: [
              for (final e in _groups.entries)
                DropdownMenuItem(value: e.key, child: Text(e.value)),
            ],
            onChanged: (v) => group = v!,
          ),
          TextFormField(
            initialValue: when,
            decoration: const InputDecoration(
              labelText: 'TSİ • YYYY-AA-GG SS:DD',
            ),
            validator: (v) {
              final epoch = noticeEpoch(v ?? '');
              final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
              if (epoch == null || epoch <= now || epoch > now + 90 * 86400)
                return '90 gün içinde 09.00–20.59 seçin';
              return null;
            },
            onSaved: (v) => data['at'] = noticeEpoch(v!),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Vazgeç'),
      ),
      FilledButton(
        onPressed: () {
          if (!form.currentState!.validate()) return;
          form.currentState!.save();
          Navigator.pop(context, {
            for (final k in [
              'action',
              'id',
              'revision',
              'title',
              'message',
              'at',
            ])
              if (data.containsKey(k)) k: data[k],
            'target': group,
          });
        },
        child: const Text('Taslağı kaydet'),
      ),
    ],
  );
}
