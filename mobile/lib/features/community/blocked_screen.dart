import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_theme.dart';
import '../../design/okx_assets.dart';
import '../../widgets/okx_ds.dart';
import '../../widgets/okx_kit.dart';
import '../lobby/lobby_api.dart';
import 'social_sheets.dart';

/// Engellediğim oyuncular (Royal Night). Liste sunucudan gelir; engeli
/// kaldırmak sunucudaki gerçek işlemi çağırır.
class BlockedPlayersScreen extends StatefulWidget {
  const BlockedPlayersScreen({super.key, required this.api});
  final LobbyApiClient api;

  @override
  State<BlockedPlayersScreen> createState() => _BlockedPlayersScreenState();
}

class _BlockedPlayersScreenState extends State<BlockedPlayersScreen> {
  List<Map<String, dynamic>>? _rows;
  String? _error;
  final Set<String> _busy = {};

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final rows = await widget.api.blockedPlayers();
      if (mounted) setState(() => _rows = rows);
    } catch (e) {
      if (mounted) setState(() => _error = socialError(e));
    }
  }

  Future<void> _unblock(Map<String, dynamic> p) async {
    final id = '${p['id']}';
    final ok = await okxConfirm(context, title: 'Engeli kaldır', message: '${p['name']} artık sana mesaj atabilir ve masana gelebilir.', confirm: 'ENGELİ KALDIR', icon: OkxIcon.block);
    if (!ok || !mounted) return;
    setState(() => _busy.add(id));
    try {
      await widget.api.setBlock(id, false);
      if (!mounted) return;
      setState(() => _rows?.removeWhere((r) => '${r['id']}' == id));
      socialToast(context, 'Engel kaldırıldı.');
    } catch (e) {
      if (mounted) socialToast(context, socialError(e));
    } finally {
      if (mounted) setState(() => _busy.remove(id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    return Scaffold(
      backgroundColor: OkeyXColors.ink,
      body: OkxRoom(
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
            child: Column(children: [
              OkxScreenHeader(title: 'Engellenenler', subtitle: 'Engellediğin oyuncular sana yazamaz, davet gönderemez', icon: OkxIcon.block, onBack: () => Navigator.of(context).maybePop()),
              Expanded(
                child: rows == null
                    ? (_error == null
                        ? const OkxStatusView(kind: OkxStatusKind.loading, message: 'Liste yükleniyor…')
                        : OkxStatusView(kind: OkxStatusKind.error, message: _error!, actionLabel: 'TEKRAR DENE', onAction: () => unawaited(_load())))
                    : rows.isEmpty
                        ? const OkxStatusView(kind: OkxStatusKind.empty, message: 'Engellediğin kimse yok.')
                        : ListView.separated(
                            itemCount: rows.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 6),
                            itemBuilder: (_, i) {
                              final p = rows[i];
                              final id = '${p['id']}';
                              return OkxPanel(
                                radius: 16,
                                padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                                child: Row(children: [
                                  OkxAvatar(name: '${p['name']}', imageUrl: p['avatar_url'] as String?, size: 40),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                      Text('${p['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: OkxText.title.copyWith(fontSize: 15)),
                                      Text([if (p['public_id'] != null) '${p['public_id']}', if (p['level'] != null) 'Seviye ${p['level']}'].join(' • '), style: OkxText.subtitle),
                                    ]),
                                  ),
                                  OkxButton.red(label: 'ENGELİ KALDIR', icon: Icons.lock_open_rounded, height: 36, fontSize: 11, onTap: _busy.contains(id) ? null : () => unawaited(_unblock(p))),
                                ]),
                              );
                            },
                          ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
