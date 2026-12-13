import 'package:flutter/material.dart';

import '../../core/app_theme.dart';
import '../lobby/lobby_api.dart';
import 'fun_art.dart';

/// Komşuya yardım: kompakt, premium kart. Her komşunun çiftlik durumu sunucudan
/// gelir (sulanacak tarla / bakılacak hayvan / bugün yardım edildi / şu an iş yok),
/// böylece oyuncu boşuna dokunmaz. Seçilen komşunun id'si döner.

const _gold = Color(0xFFFFD86A);
const _ink = Color(0xFF160832);

int _n(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;

Future<String?> showNeighborHelp(BuildContext context, LobbyApiClient api, {List<Map<String, dynamic>> fallbackFriends = const []}) {
  return showGeneralDialog<String>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'kapat',
    barrierColor: Colors.black.withValues(alpha: .6),
    transitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (c, a1, a2) => _NeighborDialog(api: api, fallback: fallbackFriends),
    transitionBuilder: (c, a, b, child) => FadeTransition(
      opacity: a,
      child: ScaleTransition(scale: Tween(begin: .94, end: 1.0).animate(CurvedAnimation(parent: a, curve: Curves.easeOutBack)), child: child),
    ),
  );
}

class _NeighborDialog extends StatefulWidget {
  const _NeighborDialog({required this.api, required this.fallback});
  final LobbyApiClient api;
  final List<Map<String, dynamic>> fallback;

  @override
  State<_NeighborDialog> createState() => _NeighborDialogState();
}

class _NeighborDialogState extends State<_NeighborDialog> {
  List<Map<String, dynamic>>? _rows;
  int _helped = 0, _limit = 10, _reward = 150;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final out = await widget.api.neighbors();
      if (!mounted) return;
      if (out['ok'] == true) {
        setState(() {
          _rows = [for (final r in (out['neighbors'] as List? ?? const [])) if (r is Map) Map<String, dynamic>.from(r)];
          _helped = _n(out['helped_today']);
          _limit = _n(out['limit']) > 0 ? _n(out['limit']) : 10;
          _reward = _n(out['reward']) > 0 ? _n(out['reward']) : 150;
        });
        return;
      }
    } catch (_) {}
    if (!mounted) return;
    // Eski sunucu: durum bilinmiyor, herkes denenebilir.
    setState(() => _rows = [
          for (final f in widget.fallback) {'id': '${f['id'] ?? f['player_id'] ?? ''}', 'name': '${f['name'] ?? 'Arkadaş'}', 'state': 'water', 'can_help': true, 'level': 0},
        ]);
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context).size;
    final rows = _rows;
    final full = _helped >= _limit;
    return Center(
      child: Material(
        type: MaterialType.transparency,
        child: Container(
          width: mq.width.clamp(280.0, 430.0),
          constraints: BoxConstraints(maxHeight: mq.height * .84),
          decoration: BoxDecoration(
            gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF2A1258), _ink]),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: _gold.withValues(alpha: .8), width: 1.3),
            boxShadow: const [BoxShadow(color: Color(0x99000000), blurRadius: 30, offset: Offset(0, 10))],
          ),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 6, 6),
              child: Row(children: [
                const FunArt('crop:sunflower', size: 26),
                const SizedBox(width: 8),
                const Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    Text('KOMŞULAR', style: TextStyle(fontFamily: OkeyXFonts.serif, fontSize: 16, color: _gold, letterSpacing: 1)),
                    Text('Tarlasını sula ya da hayvanlarına bak', style: TextStyle(fontSize: 10.5, color: Colors.white60)),
                  ]),
                ),
                _pill('$_helped/$_limit', Icons.volunteer_activism_rounded),
                const SizedBox(width: 4),
                _pill('+$_reward', null, art: 'chip'),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(Icons.close_rounded, color: Colors.white70, size: 20),
                ),
              ]),
            ),
            Container(height: 1, margin: const EdgeInsets.symmetric(horizontal: 12), color: _gold.withValues(alpha: .18)),
            Flexible(
              child: rows == null
                  ? const Padding(padding: EdgeInsets.all(28), child: Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: _gold))))
                  : rows.isEmpty
                      ? const Padding(
                          padding: EdgeInsets.all(22),
                          child: Text('Henüz komşun yok. Arkadaş ekleyince çiftlikleri burada görünür.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white70, fontSize: 12.5)),
                        )
                      : ListView.separated(
                          shrinkWrap: true,
                          padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                          itemCount: rows.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 6),
                          itemBuilder: (c, i) => _row(rows[i], full),
                        ),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _pill(String text, IconData? icon, {String? art}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(color: Colors.black.withValues(alpha: .3), borderRadius: BorderRadius.circular(99), border: Border.all(color: _gold.withValues(alpha: .45))),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) Icon(icon, size: 12, color: _gold),
          if (art != null) FunArt(art, size: 12),
          const SizedBox(width: 3),
          Text(text, style: const TextStyle(fontFamily: OkeyXFonts.number, fontSize: 11, color: Colors.white)),
        ]),
      );

  Widget _row(Map<String, dynamic> r, bool limitFull) {
    final state = '${r['state']}';
    final can = r['can_help'] == true && !limitFull;
    final name = '${r['name'] ?? 'Komşu'}';
    final (String status, Color tone, IconData icon) = switch (state) {
      'water' => ('${_n(r['thirsty']) > 0 ? _n(r['thirsty']) : ''} tarla su bekliyor'.trim(), const Color(0xFF7FD3FF), Icons.water_drop_rounded),
      'animals' => ('${_n(r['fed_animals'])} hayvan bakım bekliyor', const Color(0xFFFFB36B), Icons.pets_rounded),
      'helped' => ('Bugün yardım ettin', const Color(0xFF7BE0A0), Icons.check_circle_rounded),
      _ => (_n(r['ready']) > 0 ? 'Ürünleri hasada hazır' : 'Çiftliği şu an dinleniyor', Colors.white38, Icons.nights_stay_rounded),
    };
    final level = _n(r['level']);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: can ? () => Navigator.of(context).pop('${r['id']}') : null,
        child: Ink(
          padding: const EdgeInsets.fromLTRB(8, 7, 8, 7),
          decoration: BoxDecoration(
            color: can ? const Color(0x22FFFFFF) : const Color(0x10FFFFFF),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: can ? tone.withValues(alpha: .55) : Colors.white12),
          ),
          child: Row(children: [
            Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const LinearGradient(colors: [Color(0xFFFFF1A8), Color(0xFFA8650E)]),
                boxShadow: [BoxShadow(color: _gold.withValues(alpha: .25), blurRadius: 6)],
              ),
              child: Container(
                width: 30,
                height: 30,
                alignment: Alignment.center,
                decoration: const BoxDecoration(shape: BoxShape.circle, color: Color(0xFF2B5C3A)),
                child: Text(name.isEmpty ? '?' : name.characters.first.toUpperCase(), style: const TextStyle(fontFamily: OkeyXFonts.number, fontSize: 15, color: Colors.white)),
              ),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Row(children: [
                  Flexible(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13, color: Colors.white))),
                  if (level > 0) ...[
                    const SizedBox(width: 5),
                    Text('Sv $level', style: const TextStyle(fontFamily: OkeyXFonts.number, fontSize: 10, color: _gold)),
                  ],
                ]),
                const SizedBox(height: 1),
                Row(children: [
                  Icon(icon, size: 11, color: tone),
                  const SizedBox(width: 3),
                  Flexible(child: Text(status, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10.5, color: tone, fontWeight: FontWeight.w700))),
                ]),
              ]),
            ),
            if (can)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(colors: [Color(0xFFFFE58A), Color(0xFFE0A22E)]),
                  borderRadius: BorderRadius.circular(99),
                  boxShadow: [BoxShadow(color: _gold.withValues(alpha: .35), blurRadius: 8)],
                ),
                child: Text(state == 'animals' ? 'BAK' : 'SULA', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 11, color: Color(0xFF3A2205), letterSpacing: .6)),
              ),
          ]),
        ),
      ),
    );
  }
}
