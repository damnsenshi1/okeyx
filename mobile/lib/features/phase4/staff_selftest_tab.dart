import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/app_theme.dart';
import '../../widgets/live_face.dart';
import '../../core/live_hub.dart';
import '../../core/net_probe.dart';
import '../lobby/lobby_api.dart';

/// Yönetici paneli • Sistem testi: sunucuda botlarla yüzlerce maç oynatır,
/// her hamlede kuralları denetler; veritabanı, masa kaydı ve anlık bildirimi
/// dener. Hata çıkarsa "KOPYALA" ile rapor alınıp geliştiriciye iletilir.
class StaffSelfTestTab extends StatefulWidget {
  const StaffSelfTestTab({super.key, required this.api});
  final LobbyApiClient api;

  @override
  State<StaffSelfTestTab> createState() => _StaffSelfTestTabState();
}

class _StaffSelfTestTabState extends State<StaffSelfTestTab> {
  int _games = 200;
  Expression _expression = Expression.idle;
  int _previewId = 0;
  bool _push = true;
  bool _running = false;
  int _progress = 0;
  int _total = 0;
  Map<String, dynamic>? _result;
  String _error = '';
  Timer? _poll;
  List<Map<String, dynamic>> _device = const [];
  bool _showAll = false;
  // 4 kişi testi (ayrı, hızlı: birkaç saniye)
  bool _simBusy = false;
  Map<String, dynamic>? _sim;

  Future<void> _runSim() async {
    setState(() {
      _simBusy = true;
      _sim = null;
    });
    try {
      final out = await widget.api.staffSim4();
      if (mounted) setState(() => _sim = out);
    } catch (e) {
      if (mounted) setState(() => _sim = {'ok': false, 'code': '$e'});
    } finally {
      if (mounted) setState(() => _simBusy = false);
    }
  }

  Widget _simCard() {
    final s = _sim;
    final rows = s == null ? const <Map<String, dynamic>>[] : _l(s['results']).map(_m).toList();
    final counts = s == null ? const <String, dynamic>{} : _m(s['counts']);
    Color tone(String st) => st == 'GEÇTİ' ? OkeyXColors.mint : st == 'EKSİK' ? OkeyXColors.gold : OkeyXColors.danger;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [Color(0x2234D399), Color(0x10FFFFFF)]),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: OkeyXColors.mint.withValues(alpha: .45)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Row(children: [
          Icon(Icons.groups_rounded, color: OkeyXColors.mint, size: 20),
          SizedBox(width: 6),
          Text('4 KİŞİ TESTİ', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13, letterSpacing: 1)),
        ]),
        const SizedBox(height: 4),
        const Text('4 sanal oyuncu gerçek uçlarla masa kurar, katılır, maç oynar; gizli el, sıra, çift hamle, seyirci, sohbet/hediye bekleme süresi, yeniden bağlanma, ayrılma, maç ödülü, arkadaşlık, bildirim, altın gönderme, dostum, çiftlik/komşu, slot sandığı, radyo ve sıkıştırmayı dener. Geçici veriyle, ayrı süreçte: gerçek oyunculara dokunmaz. Birkaç saniye sürer.', style: TextStyle(fontSize: 10, color: Colors.white70, height: 1.35)),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: OkeyXColors.mint, foregroundColor: const Color(0xFF06241A)),
            onPressed: _simBusy ? null : () => unawaited(_runSim()),
            icon: Icon(_simBusy ? Icons.hourglass_top_rounded : Icons.play_arrow_rounded),
            label: Text(_simBusy ? '4 OYUNCU OYNUYOR…' : '4 KİŞİ TESTİNİ BAŞLAT', style: const TextStyle(fontWeight: FontWeight.w900)),
          ),
        ),
        if (s != null) ...[
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: Text(rows.isEmpty ? 'Çalışmadı: ${s['code'] ?? s['stderr'] ?? 'bilinmeyen hata'}' : 'GEÇTİ ${counts['GEÇTİ'] ?? 0} • KALDI ${counts['KALDI'] ?? 0} • EKSİK ${counts['EKSİK'] ?? 0} • ${s['seconds'] ?? '?'} sn', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12, color: s['ok'] == true ? OkeyXColors.mint : OkeyXColors.danger))),
            TextButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: '${s['report'] ?? ''}'));
                ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('4 kişi testi raporu kopyalandı.')));
              },
              icon: const Icon(Icons.copy_rounded, size: 16),
              label: const Text('KOPYALA'),
            ),
          ]),
          for (final r in rows)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Container(
                  width: 54,
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: tone('${r['status']}').withValues(alpha: .16), borderRadius: BorderRadius.circular(6), border: Border.all(color: tone('${r['status']}').withValues(alpha: .6))),
                  child: Text('${r['status']}', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w900, color: tone('${r['status']}'))),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text.rich(TextSpan(children: [
                    TextSpan(text: '${r['group']} • ${r['name']}\n', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 11.5)),
                    TextSpan(text: '${r['detail']}', style: const TextStyle(fontSize: 10.5, color: Colors.white60)),
                  ])),
                ),
              ]),
            ),
        ],
      ]),
    );
  }

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Map<String, dynamic> _m(Object? v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
  List<dynamic> _l(Object? v) => v is List ? v : const [];

  Future<void> _refresh() async {
    try {
      final d = await widget.api.staffSelfTestStatus();
      if (!mounted) return;
      setState(() {
        _running = d['running'] == true;
        _progress = (d['progress'] as num?)?.toInt() ?? 0;
        _total = (d['total'] as num?)?.toInt() ?? 0;
        final r = d['result'];
        _result = r is Map ? Map<String, dynamic>.from(r) : _result;
        _error = '';
      });
      if (_running) {
        _poll ??= Timer.periodic(const Duration(seconds: 2), (_) => unawaited(_refresh()));
      } else {
        _poll?.cancel();
        _poll = null;
      }
    } catch (e) {
      if (mounted) setState(() => _error = 'Durum alınamadı: $e');
    }
  }

  /// Bu cihazdan yapılan kontroller: canlı hat, sunucu/internet erişimi, gecikme.
  Future<void> _deviceChecks() async {
    final rows = <Map<String, dynamic>>[];
    rows.add({'group': 'Bu cihaz', 'name': 'Canlı hat bağlantısı', 'ok': LiveHub.instance.connected, 'detail': LiveHub.instance.connected ? 'bağlı • davet ve sohbet anında gelir' : 'bağlı değil • yedek yoklama çalışıyor'});
    final cause = await NetProbe.diagnose();
    final ms = NetProbe.lastServerMs;
    // Android 13+: bildirim izni verilmemişse sunucu gönderse de telefon göstermez.
    try {
      final perm = await const MethodChannel('com.senshilabs.okeyx_mobile/share').invokeMethod<Map<dynamic, dynamic>>('permState');
      final on = perm?['notifications'] == true;
      rows.add({'group': 'Bu cihaz', 'name': 'Bildirim izni', 'ok': on, 'detail': on ? 'verilmiş • test bildirimi telefonda görünür' : 'KAPALI • Ayarlar > Uygulamalar > OKEYX > Bildirimler\'den aç'});
    } catch (_) {}
    rows.add({'group': 'Bu cihaz', 'name': 'Sunucu erişimi ve gecikme', 'ok': cause == NetCause.ok, 'detail': cause == NetCause.ok ? 'sunucu yanıt veriyor • $ms ms${ms > 800 ? ' (yavaş)' : ''}' : NetProbe.explain(cause)});
    if (mounted) setState(() => _device = rows);
  }

  Future<void> _start() async {
    unawaited(_deviceChecks());
    setState(() {
      _running = true;
      _result = null;
      _progress = 0;
      _total = _games;
      _error = '';
    });
    try {
      await widget.api.staffSelfTestStart(games: _games, push: _push);
      _poll?.cancel();
      _poll = null;
      await _refresh();
    } catch (e) {
      if (mounted) setState(() {
        _running = false;
        _error = 'Test başlatılamadı: $e';
      });
    }
  }

  String _report() {
    final r = _result;
    if (r == null) return '';
    final b = StringBuffer('OKEYX SİSTEM TESTİ • ${r['ok'] == true ? 'HEPSİ GEÇTİ' : 'HATA VAR'} • ${r['seconds']} sn\n');
    for (final c in [..._device, ..._l(r['checks']).map(_m)]) {
      b.writeln('${c['ok'] == true ? '✓' : '✗'} [${c['group'] ?? 'Sistem'}] ${c['name']}: ${c['detail']}');
      for (final f in _l(c['failures']).map(_m)) {
        b.writeln('   - ${f['mode']} • tohum ${f['seed']} • ${f['error']}');
      }
    }
    return b.toString();
  }

  /// Grup başına geçen/kalan özeti: neyin çalışıp neyin çalışmadığı tek bakışta.
  List<Widget> _groupSummary(List<Map<String, dynamic>> checks) {
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final c in checks) {
      groups.putIfAbsent('${c['group'] ?? 'Sistem'}', () => []).add(c);
    }
    return [
      const SizedBox(height: 8),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final g in groups.entries)
          Builder(builder: (_) {
            final ok = g.value.where((c) => c['ok'] == true).length;
            final all = g.value.length;
            final good = ok == all;
            final color = good ? OkeyXColors.mint : OkeyXColors.danger;
            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), color: color.withValues(alpha: .08), border: Border.all(color: color.withValues(alpha: .4))),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(good ? Icons.check_circle_rounded : Icons.error_rounded, size: 14, color: color),
                const SizedBox(width: 5),
                Text('${g.key}  $ok/$all', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: color)),
              ]),
            );
          }),
      ]),
      Align(
        alignment: Alignment.centerRight,
        child: TextButton(onPressed: () => setState(() => _showAll = !_showAll), child: Text(_showAll ? 'YALNIZ HATALARI GÖSTER' : 'TÜM KONTROLLERİ GÖSTER', style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900))),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final r = _result;
    return ListView(padding: const EdgeInsets.all(4), children: [
      ExpansionTile(
        title: const Text('Karakter tepkilerini önizle'),
        children: [
          Wrap(spacing: 12, runSpacing: 8, children: [
            for (final persona in Persona.values)
              Column(mainAxisSize: MainAxisSize.min, children: [
                LiveFace(persona: persona, expression: _expression, size: 60, eventKey: '$_previewId'),
                Text(const ['Komik','Ciddi','Heyecanlı','Utangaç','Kendine güvenen'][persona.index]),
              ]),
          ]),
          Wrap(spacing: 6, children: [
            for (final mood in Expression.values)
              ChoiceChip(selected:_expression == mood,
                label:Text(const ['Bekle','Düşün','Heyecan','Şaşır','Sevin','Üzül','Kız','Zafer','Sevgi','Pasta'][mood.index]),
                onSelected:(_) => setState(() { _expression = mood; _previewId++; })),
          ]),
        ],
      ),
      _simCard(),
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: const Color(0x14FFFFFF), borderRadius: BorderRadius.circular(14), border: Border.all(color: OkeyXColors.gold.withValues(alpha: .25))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('SİSTEM TESTİ', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13, letterSpacing: 1)),
          const SizedBox(height: 4),
          const Text('4 KİŞİ TESTİ: 4 sanal oyuncu gerçek uçlarla masa kurar, maç oynar, sohbet/hediye/arkadaşlık/bildirim/altın gönderme, seyirci, yeniden bağlanma, ayrılma, dostum/çiftlik/komşu, slot sandığı ve radyo denetimini dener (ayrı süreçte, geçici veriyle). Ardından özellik testleri çalışır: oyun kuralları (soldan per, seri/çift), izleyici gizliliği, roller ve cezalar, şikâyet ve destek merkezi, sohbetler, mağaza, müzik, canlı hat ve bildirimler. Sonra botlarla maçlar oynatılıp her hamlede kural bütünlüğü denetlenir. Gerçek veriye ve canlı masalara dokunmaz. Bu cihazın bağlantısı da ölçülür.', style: TextStyle(fontSize: 10, color: Colors.white70, height: 1.35)),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
            const Text('Maç sayısı:', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
            for (final n in const [50, 100, 200, 300, 500])
              ChoiceChip(label: Text('$n'), selected: _games == n, onSelected: _running ? null : (_) => setState(() => _games = n)),
            FilterChip(label: const Text('Test bildirimi gönder'), selected: _push, onSelected: _running ? null : (v) => setState(() => _push = v)),
          ]),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _running ? null : _start,
              icon: Icon(_running ? Icons.hourglass_top_rounded : Icons.play_arrow_rounded),
              label: Text(_running ? 'TEST SÜRÜYOR… $_progress / $_total MAÇ' : 'TESTİ BAŞLAT'),
            ),
          ),
          if (_running) ...[
            const SizedBox(height: 8),
            LinearProgressIndicator(value: _total > 0 ? (_progress / _total).clamp(0.0, 1.0) : null, minHeight: 6, borderRadius: BorderRadius.circular(6)),
          ],
          if (_error.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error, style: const TextStyle(color: OkeyXColors.danger, fontSize: 11))),
        ]),
      ),
      if (r != null) ...[
        const SizedBox(height: 10),
        Row(children: [
          Icon(r['ok'] == true ? Icons.verified_rounded : Icons.error_rounded, color: r['ok'] == true ? OkeyXColors.mint : OkeyXColors.danger),
          const SizedBox(width: 6),
          Expanded(child: Text(r['ok'] == true ? 'Hepsi geçti • ${r['seconds']} sn' : 'Hata bulundu • ${r['seconds']} sn', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 12))),
          TextButton.icon(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: _report()));
              ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('Rapor kopyalandı; geliştiriciye yapıştırabilirsin.')));
            },
            icon: const Icon(Icons.copy_rounded, size: 16),
            label: const Text('KOPYALA'),
          ),
        ]),
        ..._groupSummary([..._device, ..._l(r['checks']).map(_m)]),
        for (final c in [..._device, ..._l(r['checks']).map(_m)].where((c) => c['ok'] != true || _showAll))
          Container(
            margin: const EdgeInsets.only(top: 6),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: (c['ok'] == true ? OkeyXColors.mint : OkeyXColors.danger).withValues(alpha: .08), borderRadius: BorderRadius.circular(12), border: Border.all(color: (c['ok'] == true ? OkeyXColors.mint : OkeyXColors.danger).withValues(alpha: .35))),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(c['ok'] == true ? Icons.check_circle_rounded : Icons.cancel_rounded, size: 16, color: c['ok'] == true ? OkeyXColors.mint : OkeyXColors.danger),
                const SizedBox(width: 6),
                Expanded(child: Text('${c['group'] != null ? '${c['group']} • ' : ''}${c['name']}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12))),
                if (c['ms'] != null) Text('${c['ms']} ms', style: const TextStyle(fontSize: 10, color: Colors.white38)),
              ]),
              const SizedBox(height: 3),
              Text('${c['detail']}', style: const TextStyle(fontSize: 11, color: Colors.white70)),
              if (_m(c['end_reasons']).isNotEmpty)
                Text('Bitişler: ${_m(c['end_reasons']).entries.map((e) => '${e.key == 'finish' ? 'elini bitiren' : e.key == 'stock_empty' ? 'deste bitti' : e.key} ${e.value}').join(' • ')}', style: const TextStyle(fontSize: 10, color: Colors.white54)),
              for (final f in _l(c['failures']).map(_m))
                Padding(padding: const EdgeInsets.only(top: 3), child: Text('• ${f['mode']} • tohum ${f['seed']} • ${f['error']}', style: const TextStyle(fontSize: 10, color: OkeyXColors.danger))),
            ]),
          ),
      ],
    ]);
  }
}
