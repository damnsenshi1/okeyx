import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_theme.dart';
import '../../widgets/okx_ds.dart';
import '../../widgets/okx_kit.dart';
import '../lobby/lobby_api.dart';
import 'social_sheets.dart';

/// Oyuncunun bakiye hareketleri, satın alma geçmişi ve altın transferleri
/// (20.11.24). Kayıtlar sunucuda tutulur; burada yalnız gösterilir.
class WalletHistoryScreen extends StatefulWidget {
  const WalletHistoryScreen({super.key, required this.api});
  final LobbyApiClient api;

  @override
  State<WalletHistoryScreen> createState() => _WalletHistoryScreenState();
}

class _WalletHistoryScreenState extends State<WalletHistoryScreen> {
  Map<String, dynamic>? _data;
  String? _error;
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final out = await widget.api.walletHistory();
      if (mounted) setState(() => _data = out);
    } catch (e) {
      if (mounted) setState(() => _error = socialError(e));
    }
  }

  List<Map<String, dynamic>> _rows(String key) =>
      (_data?[key] is List ? _data![key] as List : const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();

  String _num(int v) {
    final s = v.abs().toString();
    final b = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) b.write('.');
      b.write(s[i]);
    }
    return b.toString();
  }

  String _date(dynamic at) {
    final v = (at as num?)?.toInt() ?? 0;
    if (v <= 0) return '';
    final t = DateTime.fromMillisecondsSinceEpoch(v * 1000);
    String two(int x) => x.toString().padLeft(2, '0');
    return '${two(t.day)}.${two(t.month)}.${t.year} ${two(t.hour)}:${two(t.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final bal = _data?['balance'] is Map ? Map<String, dynamic>.from(_data!['balance'] as Map) : const <String, dynamic>{};
    return Scaffold(
      backgroundColor: OkeyXColors.ink,
      body: OkxRoom(
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
            child: Column(children: [
              OkxScreenHeader(
                title: 'Hesap hareketleri',
                subtitle: _data == null ? null : 'Bakiye: ${_num((bal['coins'] as num?)?.toInt() ?? 0)} altın • ${_num((bal['diamonds'] as num?)?.toInt() ?? 0)} elmas',
                onBack: () => Navigator.of(context).maybePop(),
              ),
              Align(alignment: Alignment.centerLeft, child: OkxTabs(labels: const ['Bakiye hareketleri', 'Satın almalar', 'Transferler'], index: _tab, onChanged: (i) => setState(() => _tab = i))),
              const SizedBox(height: 8),
              Expanded(
                child: _data == null
                    ? (_error == null
                        ? const OkxStatusView(kind: OkxStatusKind.loading, message: 'Kayıtlar yükleniyor…')
                        : OkxStatusView(kind: OkxStatusKind.error, message: _error!, actionLabel: 'TEKRAR DENE', onAction: () => unawaited(_load())))
                    : switch (_tab) {
                        0 => _list(_rows('ledger'), _ledgerRow, 'Henüz bakiye hareketi yok.'),
                        1 => _list(_rows('purchases'), _purchaseRow, 'Henüz satın alma yok.'),
                        _ => _list(_rows('transfers'), _transferRow, 'Henüz altın transferi yok.'),
                      },
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _list(List<Map<String, dynamic>> rows, Widget Function(Map<String, dynamic>) item, String empty) {
    if (rows.isEmpty) return OkxStatusView(kind: OkxStatusKind.empty, message: empty);
    return ListView.separated(itemCount: rows.length, separatorBuilder: (_, __) => const SizedBox(height: 5), itemBuilder: (_, i) => item(rows[i]));
  }

  Widget _amount(int coins, int diamonds) {
    Widget part(int v, String unit) => Text('${v > 0 ? '+' : '−'}${_num(v)} $unit',
        style: TextStyle(fontWeight: FontWeight.w900, fontSize: 13.5, color: v > 0 ? OkeyXColors.neon : const Color(0xFFFF7A7A)));
    return Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
      if (coins != 0) part(coins, 'altın'),
      if (diamonds != 0) part(diamonds, 'elmas'),
    ]);
  }

  Widget _card({required IconData icon, required String title, required String sub, required Widget trailing}) => OkxPill(
        padding: const EdgeInsets.fromLTRB(10, 8, 12, 8),
        child: Row(children: [
          Icon(icon, size: 20, color: const Color(0xFFFFD45A)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: OkxText.body.copyWith(fontWeight: FontWeight.w900, color: OkeyXColors.cream)),
              Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: OkxText.subtitle.copyWith(fontSize: 11)),
            ]),
          ),
          trailing,
        ]),
      );

  Widget _ledgerRow(Map<String, dynamic> r) => _card(
        icon: Icons.swap_vert_rounded,
        title: '${r['label'] ?? 'Hareket'}',
        sub: '${_date(r['at'])} • Sonra: ${_num((r['coins_after'] as num?)?.toInt() ?? 0)} altın',
        trailing: _amount((r['coins'] as num?)?.toInt() ?? 0, (r['diamonds'] as num?)?.toInt() ?? 0),
      );

  Widget _purchaseRow(Map<String, dynamic> r) {
    final price = (r['price'] as num?)?.toInt() ?? 0;
    final diamonds = '${r['currency']}' == 'diamonds';
    return _card(
      icon: Icons.shopping_bag_rounded,
      title: '${r['name'] ?? r['item_id']}',
      sub: _date(r['at']),
      trailing: _amount(diamonds ? 0 : -price, diamonds ? -price : 0),
    );
  }

  Widget _transferRow(Map<String, dynamic> r) {
    final sent = '${r['direction']}' == 'sent';
    final amount = (r['amount'] as num?)?.toInt() ?? 0;
    return _card(
      icon: sent ? Icons.call_made_rounded : Icons.call_received_rounded,
      title: '${sent ? 'Gönderilen' : 'Gelen'} • ${r['other_name'] ?? 'Oyuncu'}',
      sub: _date(r['created_at']),
      trailing: _amount(sent ? -amount : amount, 0),
    );
  }
}
