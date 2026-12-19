import 'dart:async';
import 'dart:convert';

import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';

import 'package:flutter/material.dart';

import '../../core/app_theme.dart';
import '../../widgets/okx_ds.dart';
import '../lobby/lobby_api.dart';
import 'cosmetic_showcase.dart';

/// Yönetim • ÜRÜNLER: mağazadaki her kozmetiği bul, canlı önizlemeyle düzenle,
/// yeni ürün ekle, oyuncuya hediye et. Her işlem denetim kaydına yazılır.
class StaffCosmeticsTab extends StatefulWidget {
  const StaffCosmeticsTab({super.key, required this.api});
  final LobbyApiClient api;
  @override
  State<StaffCosmeticsTab> createState() => _StaffCosmeticsTabState();
}

const _catNames = <String, String>{
  'frame': 'Çerçeve', 'tiles': 'Taş', 'rack': 'Istaka', 'cloth': 'Örtü', 'name_color': 'İsim rengi', 'title': 'Unvan',
  'badge': 'Rozet', 'avatar': 'Avatar', 'victory_fx': 'Bitiş efekti', 'spawn_fx': 'Giriş efekti', 'music_kit': 'Müzik',
  'sound_pack': 'Ses paketi', 'emoji_pack': 'Emoji', 'chat_fx': 'Sohbet efekti',
};
const _rarities = <String, String>{'common': 'Sıradan', 'rare': 'Nadir', 'epic': 'Destansı', 'legendary': 'Efsanevi'};

class _StaffCosmeticsTabState extends State<StaffCosmeticsTab> {
  List<Map<String, dynamic>> items = [];
  List<String> cats = [];
  String cat = '';
  String q = '';
  bool loading = true;

  static Map<String, dynamic> _m(dynamic v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
  static int _i(dynamic v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() => loading = true);
    try {
      final out = await widget.api.staffCosmetics();
      if (!mounted) return;
      setState(() {
        items = (out['items'] is List ? out['items'] as List : const []).map(_m).toList();
        cats = (out['categories'] is List ? out['categories'] as List : const []).map((e) => '$e').toList();
        loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => loading = false);
      _toast('Ürünler yüklenemedi (yetki: ekonomi).');
    }
  }

  void _toast(String t) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(t), duration: const Duration(seconds: 2)));
  }

  // ───────── Ürün medyası (madde 23) ─────────
  final AudioPlayer _preview = AudioPlayer();
  String _uploading = '';

  @override
  void dispose() {
    _preview.dispose();
    super.dispose();
  }

  Future<void> _upload(String kind, String key, List<String> exts, Map<String, dynamic> draft, StateSetter set) async {
    try {
      final picked = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: exts, withData: true);
      final f = picked?.files.single;
      if (f == null || f.bytes == null) return;
      set(() => _uploading = kind);
      final out = await widget.api.staffUploadMedia(kind, f.name, base64Encode(f.bytes!));
      if (out['ok'] == true) {
        set(() => draft[key] = '${out['url']}');
        _toast('Yüklendi (${((out['bytes'] as num? ?? 0) / 1024).round()} KB).');
      } else {
        _toast(switch ('${out['code']}') {
          'media_too_large' => 'Dosya çok büyük (görsel/ses en fazla 1 MB, animasyon 600 KB).',
          'media_type_invalid' => 'Bu dosya türü desteklenmiyor.',
          'media_not_lottie' => 'Animasyon geçerli bir Lottie (.json) dosyası değil.',
          'media_storage_not_configured' || 'media_bucket_missing' => 'Medya deposu henüz kurulmadı.',
          _ => 'Yüklenemedi: ${out['code']}',
        });
      }
    } catch (e) {
      _toast('Yüklenemedi: $e');
    } finally {
      set(() => _uploading = '');
    }
  }

  Widget _mediaSection(Map<String, dynamic> draft, StateSetter set) {
    final img = '${draft['image_url'] ?? ''}';
    final snd = '${draft['sound_url'] ?? ''}';
    final anim = '${draft['anim_url'] ?? ''}';
    Widget row(String label, IconData icon, String kind, String key, List<String> exts, String url, Widget? preview) => Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(children: [
            Icon(icon, size: 18, color: url.isEmpty ? Colors.white38 : OkeyXColors.mint),
            const SizedBox(width: 8),
            Expanded(child: Text(url.isEmpty ? '$label yok' : '$label yüklendi', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: url.isEmpty ? const Color(0xFFFFB86B) : Colors.white))),
            if (preview != null) preview,
            if (url.isNotEmpty) IconButton(tooltip: 'Kaldır', onPressed: () => set(() => draft[key] = ''), icon: const Icon(Icons.delete_outline_rounded, size: 18)),
            OutlinedButton(
              onPressed: _uploading.isNotEmpty ? null : () => unawaited(_upload(kind, key, exts, draft, set)),
              child: Text(_uploading == kind ? '…' : (url.isEmpty ? 'YÜKLE' : 'DEĞİŞTİR'), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900)),
            ),
          ]),
        );
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), color: const Color(0x33000000), border: Border.all(color: OkeyXColors.gold.withValues(alpha: .3))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('MEDYA', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: OkeyXColors.gold, letterSpacing: .6)),
        const SizedBox(height: 6),
        row('Görsel', Icons.image_rounded, 'image', 'image_url', const ['png', 'webp', 'jpg', 'jpeg'], img,
            img.isEmpty ? null : ClipRRect(borderRadius: BorderRadius.circular(6), child: Image.network(img, width: 34, height: 34, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const Icon(Icons.broken_image_rounded, size: 20)))),
        row('Ses', Icons.music_note_rounded, 'sound', 'sound_url', const ['ogg', 'mp3', 'wav'], snd,
            snd.isEmpty ? null : IconButton(tooltip: 'Dinle', onPressed: () => unawaited(_preview.play(UrlSource(snd))), icon: const Icon(Icons.play_circle_rounded, size: 22, color: OkeyXColors.mint))),
        row('Animasyon', Icons.animation_rounded, 'animation', 'anim_url', const ['json', 'webp', 'gif'], anim,
            anim.isEmpty || anim.endsWith('.json') ? null : ClipRRect(borderRadius: BorderRadius.circular(6), child: Image.network(anim, width: 34, height: 34, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const Icon(Icons.broken_image_rounded, size: 20)))),
        if (img.isEmpty)
          const Padding(padding: EdgeInsets.only(bottom: 4), child: Text('Uyarı: görseli olmayan ürün mağazada simgeyle görünür.', style: TextStyle(fontSize: 10.5, color: Color(0xFFFFB86B), fontWeight: FontWeight.w700))),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final shown = items.where((x) {
      if (cat.isNotEmpty && '${x['category']}' != cat) return false;
      if (q.isEmpty) return true;
      final t = '${x['name']} ${x['id']}'.toLowerCase();
      return t.contains(q.toLowerCase());
    }).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(
          child: TextField(
            onChanged: (v) => setState(() => q = v.trim()),
            style: const TextStyle(fontSize: 12),
            decoration: const InputDecoration(isDense: true, hintText: 'Ürün ara (ad ya da kimlik)', prefixIcon: Icon(Icons.search_rounded, size: 18)),
          ),
        ),
        const SizedBox(width: 8),
        FilledButton.icon(onPressed: () => unawaited(_edit(null)), icon: const Icon(Icons.add_rounded, size: 16), label: const Text('YENİ ÜRÜN', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900))),
        IconButton(onPressed: () => unawaited(_load()), icon: const Icon(Icons.refresh_rounded)),
      ]),
      const SizedBox(height: 6),
      SizedBox(
        height: 30,
        child: ListView(scrollDirection: Axis.horizontal, children: [
          _chip('Hepsi (${items.length})', cat.isEmpty, () => setState(() => cat = '')),
          for (final c in cats)
            if (items.any((x) => '${x['category']}' == c))
              _chip('${_catNames[c] ?? c} (${items.where((x) => '${x['category']}' == c).length})', cat == c, () => setState(() => cat = c)),
        ]),
      ),
      const SizedBox(height: 8),
      Expanded(
        child: loading
            ? const Center(child: CircularProgressIndicator())
            : GridView.builder(
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 190, mainAxisExtent: 168, crossAxisSpacing: 8, mainAxisSpacing: 8),
                itemCount: shown.length,
                itemBuilder: (_, i) => _tile(shown[i]),
              ),
      ),
    ]);
  }

  Widget _chip(String t, bool on, VoidCallback tap) => Padding(
        padding: const EdgeInsets.only(right: 5),
        child: GestureDetector(
          onTap: tap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(99),
              color: on ? OkeyXColors.mint.withValues(alpha: .18) : Colors.white.withValues(alpha: .05),
              border: Border.all(color: on ? OkeyXColors.mint : Colors.white24),
            ),
            child: Text(t, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, color: on ? Colors.white : Colors.white60)),
          ),
        ),
      );

  Widget _tile(Map<String, dynamic> x) {
    final hidden = x['store_hidden'] == true;
    final disc = _i(x['discount_percent']);
    return GestureDetector(
      onTap: () => unawaited(_edit(x)),
      child: Container(
        padding: const EdgeInsets.all(7),
        decoration: BoxDecoration(
          color: const Color(0x9915271E),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: rarityColor('${x['rarity'] ?? 'common'}').withValues(alpha: .5)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(child: Opacity(opacity: hidden ? .45 : 1, child: CosmeticPreview(item: x, height: 90))),
          const SizedBox(height: 4),
          Text('${x['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w900)),
          Row(children: [
            Icon(x['currency'] == 'diamonds' ? Icons.diamond_rounded : Icons.monetization_on_rounded, size: 12, color: x['currency'] == 'diamonds' ? const Color(0xFF7FDCF5) : OkeyXColors.gold),
            const SizedBox(width: 3),
            Text('${_i(x['price'])}', style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800)),
            if (disc > 0) Text('  -%$disc', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: Color(0xFFFF8FA2))),
            const Spacer(),
            if (x['featured'] == true) const Icon(Icons.star_rounded, size: 13, color: OkeyXColors.gold),
            if (hidden) const Icon(Icons.visibility_off_rounded, size: 13, color: Colors.white38),
          ]),
        ]),
      ),
    );
  }

  Future<void> _edit(Map<String, dynamic>? item) async {
    final creating = item == null;
    final draft = <String, dynamic>{
      'id': '', 'category': cat.isEmpty ? 'title' : cat, 'name': '', 'price': 25000, 'currency': 'coins', 'rarity': 'rare',
      'discount_percent': 0, 'featured': false, 'store_hidden': false, 'sort_order': 500, 'color': '#FFD45A', 'emoji': '⭐',
      ...?item,
    };
    final idCtl = TextEditingController(text: '${draft['id']}');
    final nameCtl = TextEditingController(text: '${draft['name']}');
    final priceCtl = TextEditingController(text: '${_i(draft['price'])}');
    final colorCtl = TextEditingController(text: '${draft['color'] ?? ''}');
    final emojiCtl = TextEditingController(text: '${draft['emoji'] ?? ''}');
    final saved = await showDialog<bool>(
      context: context,
      builder: (dc) => StatefulBuilder(builder: (dc, set) {
        final c = '${draft['category']}';
        return Dialog(
          backgroundColor: const Color(0xFF14241C),
          insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: BorderSide(color: OkeyXColors.mint.withValues(alpha: .25))),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760, maxHeight: 560),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                // Canlı önizleme
                SizedBox(
                  width: 220,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Text(creating ? 'YENİ ÜRÜN' : 'ÜRÜNÜ DÜZENLE', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: OkeyXColors.gold)),
                    const SizedBox(height: 8),
                    CosmeticPreview(item: {...draft, 'name': nameCtl.text, 'color': colorCtl.text, 'emoji': emojiCtl.text}, height: 150),
                    const SizedBox(height: 8),
                    Text(nameCtl.text.isEmpty ? '(ad)' : nameCtl.text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900)),
                    Text('${_catNames[c] ?? c} • ${_rarities['${draft['rarity']}'] ?? ''}', textAlign: TextAlign.center, style: TextStyle(fontSize: 11, color: rarityColor('${draft['rarity']}'))),
                    const Spacer(),
                    if (!creating)
                      OutlinedButton.icon(
                        onPressed: () => unawaited(_grant(Map<String, dynamic>.from(draft))),
                        icon: const Icon(Icons.card_giftcard_rounded, size: 16),
                        label: const Text('OYUNCUYA VER', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900)),
                      ),
                  ]),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: SingleChildScrollView(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      if (creating) ...[
                        DropdownButtonFormField<String>(
                          initialValue: c,
                          decoration: const InputDecoration(labelText: 'Kategori', isDense: true),
                          items: [for (final k in (cats.isEmpty ? _catNames.keys.toList() : cats)) DropdownMenuItem(value: k, child: Text(_catNames[k] ?? k))],
                          onChanged: (v) => set(() => draft['category'] = v ?? c),
                        ),
                        if (const {'frame', 'tiles', 'rack', 'cloth', 'avatar', 'victory_fx', 'spawn_fx', 'music_kit', 'sound_pack'}.contains(c))
                          const Padding(
                            padding: EdgeInsets.only(top: 4),
                            child: Text('Bu kategori görsel/ses ister: yeni kimlik için uygulamada görsel yoksa varsayılan görünüm kullanılır. Unvan, isim rengi ve rozet tamamen buradan eklenir.', style: TextStyle(fontSize: 10, color: Color(0xFFFFD45A))),
                          ),
                        const SizedBox(height: 6),
                        TextField(controller: idCtl, decoration: const InputDecoration(labelText: 'Kimlik (ör. title_masa_bilgesi)', isDense: true), onChanged: (_) => set(() {})),
                      ],
                      const SizedBox(height: 6),
                      TextField(controller: nameCtl, maxLength: 40, decoration: const InputDecoration(labelText: 'Ad', isDense: true, counterText: ''), onChanged: (_) => set(() {})),
                      const SizedBox(height: 6),
                      Row(children: [
                        Expanded(child: TextField(controller: priceCtl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Fiyat', isDense: true))),
                        const SizedBox(width: 8),
                        SegmentedButton<String>(
                          segments: const [ButtonSegment(value: 'coins', label: Text('Altın')), ButtonSegment(value: 'diamonds', label: Text('Elmas'))],
                          selected: {'${draft['currency']}'},
                          onSelectionChanged: (v) => set(() => draft['currency'] = v.first),
                        ),
                      ]),
                      const SizedBox(height: 8),
                      Wrap(spacing: 6, children: [
                        for (final r in _rarities.entries)
                          ChoiceChip(label: Text(r.value, style: const TextStyle(fontSize: 11)), selected: draft['rarity'] == r.key, selectedColor: rarityColor(r.key).withValues(alpha: .35), onSelected: (_) => set(() => draft['rarity'] = r.key)),
                      ]),
                      const SizedBox(height: 6),
                      Row(children: [
                        const Text('İndirim', style: TextStyle(fontSize: 12)),
                        Expanded(child: Slider(value: _i(draft['discount_percent']).toDouble(), min: 0, max: 90, divisions: 18, label: '%${_i(draft['discount_percent'])}', onChanged: (v) => set(() => draft['discount_percent'] = v.round()))),
                        Text('%${_i(draft['discount_percent'])}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900)),
                      ]),
                      SwitchListTile(dense: true, contentPadding: EdgeInsets.zero, title: const Text('Öne çıkar (vitrinde başta)', style: TextStyle(fontSize: 12)), value: draft['featured'] == true, onChanged: (v) => set(() => draft['featured'] = v)),
                      SwitchListTile(dense: true, contentPadding: EdgeInsets.zero, title: const Text('Mağazada gizle', style: TextStyle(fontSize: 12)), value: draft['store_hidden'] == true, onChanged: (v) => set(() => draft['store_hidden'] = v)),
                      if (c == 'name_color') ...[
                        TextField(controller: colorCtl, decoration: const InputDecoration(labelText: 'Renk (#RRGGBB ya da rainbow)', isDense: true), onChanged: (_) => set(() {})),
                        const SizedBox(height: 6),
                        Wrap(spacing: 6, children: [
                          for (final h in const ['#FFD45A', '#34E7A0', '#6EC6FF', '#FF7AB6', '#B48CFF', '#FF5A5A', '#2EE6D6', '#FF9A3C', 'rainbow'])
                            GestureDetector(
                              onTap: () => set(() => colorCtl.text = h),
                              child: Container(
                                width: 26,
                                height: 26,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: h == 'rainbow' ? const SweepGradient(colors: [Colors.red, Colors.orange, Colors.yellow, Colors.green, Colors.blue, Colors.purple, Colors.red]) : null,
                                  color: h == 'rainbow' ? null : Color(int.parse('FF${h.substring(1)}', radix: 16)),
                                  border: Border.all(color: colorCtl.text == h ? Colors.white : Colors.white24, width: 2),
                                ),
                              ),
                            ),
                        ]),
                      ],
                      if (c == 'badge') TextField(controller: emojiCtl, maxLength: 4, decoration: const InputDecoration(labelText: 'Rozet emojisi', isDense: true, counterText: ''), onChanged: (_) => set(() {})),
                      const SizedBox(height: 10),
                      _mediaSection(draft, set),
                      const SizedBox(height: 14),
                      Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                        TextButton(onPressed: () => Navigator.pop(dc, false), child: const Text('VAZGEÇ')),
                        const SizedBox(width: 8),
                        FilledButton.icon(
                          icon: const Icon(Icons.save_rounded, size: 16),
                          label: Text(creating ? 'EKLE' : 'KAYDET'),
                          onPressed: () async {
                            final id = creating ? idCtl.text.trim() : '${draft['id']}';
                            final patch = <String, dynamic>{
                              if (creating) 'create': true,
                              if (creating) 'category': '${draft['category']}',
                              'name': nameCtl.text.trim(),
                              'price': int.tryParse(priceCtl.text.trim()) ?? 0,
                              'currency': draft['currency'],
                              'rarity': draft['rarity'],
                              'discount_percent': _i(draft['discount_percent']),
                              'featured': draft['featured'] == true,
                              'store_hidden': draft['store_hidden'] == true,
                              if ('${draft['category']}' == 'name_color') 'color': colorCtl.text.trim(),
                              if ('${draft['category']}' == 'badge') 'emoji': emojiCtl.text.trim(),
                              for (final k in const ['image_url', 'sound_url', 'anim_url']) k: '${draft[k] ?? ''}',
                            };
                            try {
                              final out = await widget.api.staffPatch('cosmetic', id, patch);
                              if (out['ok'] == true) {
                                if (dc.mounted) Navigator.pop(dc, true);
                              } else {
                                _toast(switch ('${out['code']}') {
                                  'invalid_item_id' => 'Kimlik yalnız küçük harf, rakam ve _ olmalı (3-40).',
                                  'invalid_category' => 'Kategori geçersiz.',
                                  'name_required' => 'Ad gerekli.',
                                  _ => 'Kaydedilemedi: ${out['code']}',
                                });
                              }
                            } catch (e) {
                              _toast('Kaydedilemedi: $e');
                            }
                          },
                        ),
                      ]),
                    ]),
                  ),
                ),
              ]),
            ),
          ),
        );
      }),
    );
    if (saved == true) {
      _toast(creating ? 'Ürün eklendi.' : 'Ürün güncellendi.');
      await _load();
    }
  }

  Future<void> _grant(Map<String, dynamic> item) async {
    final search = TextEditingController();
    final reason = TextEditingController(text: 'Yönetim hediyesi');
    List<Map<String, dynamic>> found = [];
    await showDialog<void>(
      context: context,
      builder: (dc) => StatefulBuilder(builder: (dc, set) {
        Future<void> find() async {
          try {
            final x = await widget.api.staffPlayers(search.text.trim());
            set(() => found = x);
          } catch (_) {}
        }

        return OkxAlert(
          title: Text('${item['name']} • oyuncuya ver'),
          content: SizedBox(
            width: 420,
            height: 320,
            child: Column(children: [
              Row(children: [
                Expanded(child: TextField(controller: search, decoration: const InputDecoration(isDense: true, hintText: 'Oyuncu adı ya da ID'), onSubmitted: (_) => unawaited(find()))),
                const SizedBox(width: 6),
                FilledButton(onPressed: () => unawaited(find()), child: const Text('ARA')),
              ]),
              TextField(controller: reason, decoration: const InputDecoration(isDense: true, labelText: 'Sebep (kayda yazılır)')),
              const SizedBox(height: 6),
              Expanded(
                child: ListView(children: [
                  for (final p in found)
                    ListTile(
                      dense: true,
                      title: Text('${p['name']}', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800)),
                      subtitle: Text('${p['public_id'] ?? ''} • LV ${_i(p['level'])}', style: const TextStyle(fontSize: 10.5)),
                      trailing: FilledButton(
                        onPressed: () async {
                          final out = await widget.api.staffGrantCosmetic('${p['id']}', '${item['id']}', reason: reason.text.trim());
                          _toast(out['ok'] == true
                              ? '${p['name']} oyuncusuna verildi.'
                              : '${out['code']}' == 'already_owned'
                                  ? 'Oyuncuda zaten var.'
                                  : 'Verilemedi: ${out['code']}');
                          if (out['ok'] == true && dc.mounted) Navigator.pop(dc);
                        },
                        child: const Text('VER'),
                      ),
                    ),
                ]),
              ),
            ]),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(dc), child: const Text('KAPAT'))],
        );
      }),
    );
  }
}
