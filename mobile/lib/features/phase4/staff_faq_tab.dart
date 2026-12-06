import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_theme.dart';
import '../lobby/lobby_api.dart';

/// Yetkili paneli → Asistan SSS: hazır soru-cevapları düzenle, onayla, hazır soru
/// düğmesi yap. Kaydedince sunucuda geçerli olur; uygulama güncellemesi gerekmez.
/// TASLAK (onaysız) cevaplar oyunculara gösterilmez.
class StaffFaqTab extends StatefulWidget {
  const StaffFaqTab({super.key, required this.api});
  final LobbyApiClient api;
  @override
  State<StaffFaqTab> createState() => _StaffFaqTabState();
}

class _StaffFaqTabState extends State<StaffFaqTab> {
  List<Map<String, dynamic>> rows = [];
  bool loading = true, saving = false, dirty = false;
  String filter = 'hepsi';
  String note = '';

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() => loading = true);
    try {
      final out = await widget.api.staffAssistantFaq();
      if (!mounted) return;
      setState(() {
        rows = (out['rows'] is List ? out['rows'] as List : const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
        loading = false;
        dirty = false;
      });
    } catch (_) {
      if (mounted) setState(() { loading = false; note = 'Liste alınamadı (yetki ya da bağlantı).'; });
    }
  }

  Future<void> _save() async {
    setState(() => saving = true);
    try {
      final out = await widget.api.staffAssistantFaqSave(rows);
      if (!mounted) return;
      setState(() {
        rows = (out['rows'] is List ? out['rows'] as List : const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
        dirty = false;
        note = 'Kaydedildi. Asistan artık bu cevapları kullanıyor.';
      });
    } catch (_) {
      if (mounted) setState(() => note = 'Kaydedilemedi.');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> _edit(int? index) async {
    final r = index == null ? <String, dynamic>{'id': 'faq${DateTime.now().millisecondsSinceEpoch}', 'cat': 'genel', 'approved': false, 'chip': false, 'tags': <String>[]} : Map<String, dynamic>.from(rows[index]);
    final q = TextEditingController(text: '${r['q'] ?? ''}');
    final a = TextEditingController(text: '${r['a'] ?? ''}');
    final t = TextEditingController(text: ((r['tags'] as List?) ?? const []).join(', '));
    var approved = r['approved'] == true, chip = r['chip'] == true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          backgroundColor: const Color(0xFF1C0F42),
          title: Text(index == null ? 'Yeni soru' : 'Soruyu düzenle'),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                TextField(controller: q, decoration: const InputDecoration(labelText: 'Soru (oyuncunun yazacağı gibi)')),
                const SizedBox(height: 6),
                TextField(controller: a, maxLines: 5, decoration: const InputDecoration(labelText: 'Cevap')),
                const SizedBox(height: 6),
                TextField(controller: t, decoration: const InputDecoration(labelText: 'Anahtar kelimeler (virgülle)', hintText: 'elden, 99, eksik puan')),
                SwitchListTile(value: approved, onChanged: (v) => set(() => approved = v), title: const Text('Onaylı (oyunculara gösterilir)')),
                SwitchListTile(value: chip, onChanged: (v) => set(() => chip = v), title: const Text('Hazır soru düğmesi olarak göster')),
              ]),
            ),
          ),
          actions: [
            if (index != null) TextButton(onPressed: () { setState(() { rows.removeAt(index); dirty = true; }); Navigator.pop(c, false); }, child: const Text('SİL', style: TextStyle(color: Color(0xFFFF6B6B)))),
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('VAZGEÇ')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('TAMAM')),
          ],
        ),
      ),
    );
    if (ok == true && q.text.trim().isNotEmpty && a.text.trim().isNotEmpty) {
      r
        ..['q'] = q.text.trim()
        ..['a'] = a.text.trim()
        ..['tags'] = t.text.split(',').map((x) => x.trim()).where((x) => x.isNotEmpty).toList()
        ..['approved'] = approved
        ..['chip'] = chip;
      setState(() {
        index == null ? rows.add(r) : rows[index] = r;
        dirty = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (loading) return const Center(child: CircularProgressIndicator());
    final drafts = rows.where((r) => r['approved'] != true).length;
    final view = [for (var i = 0; i < rows.length; i++) if (filter == 'hepsi' || (filter == 'taslak') == (rows[i]['approved'] != true)) i];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        for (final f in const ['hepsi', 'taslak', 'onaylı'])
          Padding(padding: const EdgeInsets.only(right: 6), child: ChoiceChip(label: Text(f == 'taslak' ? 'Taslak ($drafts)' : f == 'onaylı' ? 'Onaylı' : 'Hepsi (${rows.length})'), selected: filter == f, onSelected: (_) => setState(() => filter = f))),
        const Spacer(),
        TextButton.icon(onPressed: () => _edit(null), icon: const Icon(Icons.add_rounded), label: const Text('YENİ SORU')),
        const SizedBox(width: 6),
        FilledButton.icon(onPressed: dirty && !saving ? _save : null, icon: const Icon(Icons.save_rounded), label: Text(saving ? 'KAYDEDİLİYOR' : 'KAYDET')),
      ]),
      if (note.isNotEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Text(note, style: const TextStyle(fontSize: 11, color: OkeyXColors.mint))),
      const Text('Taslak cevaplar oyunculara gösterilmez. Kural cevaplarını okuyup doğruysa onaylayın.', style: TextStyle(fontSize: 10, color: Colors.white54)),
      const SizedBox(height: 6),
      Expanded(
        child: ListView(children: [
          for (final i in view)
            Card(
              color: rows[i]['approved'] == true ? const Color(0xFF14321F) : const Color(0xFF3A2410),
              child: ListTile(
                dense: true,
                onTap: () => _edit(i),
                title: Text('${rows[i]['q']}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 12.5)),
                subtitle: Text('${rows[i]['a']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11)),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (rows[i]['chip'] == true) const Icon(Icons.smart_button_rounded, size: 16, color: OkeyXColors.gold),
                  Switch(value: rows[i]['approved'] == true, onChanged: (v) => setState(() { rows[i]['approved'] = v; dirty = true; })),
                ]),
              ),
            ),
        ]),
      ),
    ]);
  }
}
