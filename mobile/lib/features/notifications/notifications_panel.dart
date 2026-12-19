import 'package:flutter/material.dart';

import '../../core/app_theme.dart';

/// Bildirim kategorisi: filtre çipleri ve ikon/renk seçimi buradan.
class NotiKind {
  const NotiKind(this.category, this.icon, this.color);
  final String category;
  final IconData icon;
  final Color color;

  static NotiKind of(String kind) => switch (kind) {
        'invite' => const NotiKind('social', Icons.table_restaurant_rounded, OkeyXColors.neon),
        'friend_request' => const NotiKind('social', Icons.person_add_alt_1_rounded, OkeyXColors.neon),
        'friend' => const NotiKind('social', Icons.handshake_rounded, OkeyXColors.mint),
        'gift_received' || 'social_transfer' => const NotiKind('social', Icons.redeem_rounded, OkeyXColors.ruby),
        'achievement' || 'level' || 'season' || 'referral' || 'club_reward' || 'canak' || 'vip' => const NotiKind('rewards', Icons.workspace_premium_rounded, OkeyXColors.gold),
        'event' || 'announcement' || 'tournament' => const NotiKind('rewards', Icons.celebration_rounded, OkeyXColors.amber),
        'support' => const NotiKind('support', Icons.support_agent_rounded, OkeyXColors.cyan),
        'moderation' || 'admin' => const NotiKind('support', Icons.shield_rounded, OkeyXColors.amber),
        _ => const NotiKind('system', Icons.notifications_rounded, OkeyXColors.muted),
      };
}

typedef NotiAction = Future<void> Function(Map<String, dynamic> n, String action);

/// Sağdan açılan premium bildirim paneli (yatay ekran için tasarlandı).
Future<void> showNotificationsPanel(
  BuildContext context, {
  required List<Map<String, dynamic>> Function() rows,
  required Future<void> Function() onMarkAllRead,
  required NotiAction onAction,
  ValueNotifier<int>? refresh,
  Future<void> Function(Map<String, dynamic> n)? onOpen,
  Future<void> Function(Map<String, dynamic> n)? onDelete,
  Future<void> Function()? onClearAll,
}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Bildirimler',
    barrierColor: const Color(0x88000000),
    transitionDuration: const Duration(milliseconds: 240),
    transitionBuilder: (c, a, _, child) => SlideTransition(
      position: Tween(begin: const Offset(1, 0), end: Offset.zero).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)),
      child: child,
    ),
    pageBuilder: (ctx, _, __) => Align(
      alignment: Alignment.centerRight,
      child: SizedBox(
        width: MediaQuery.sizeOf(ctx).width < 700 ? MediaQuery.sizeOf(ctx).width : 520,
        child: _NotificationsPanel(rows: rows, onMarkAllRead: onMarkAllRead, onAction: onAction, refresh: refresh, onOpen: onOpen, onDelete: onDelete, onClearAll: onClearAll),
      ),
    ),
  );
}

class _NotificationsPanel extends StatefulWidget {
  const _NotificationsPanel({required this.rows, required this.onMarkAllRead, required this.onAction, this.refresh, this.onOpen, this.onDelete, this.onClearAll});
  final List<Map<String, dynamic>> Function() rows;
  final Future<void> Function() onMarkAllRead;
  final NotiAction onAction;
  final ValueNotifier<int>? refresh;
  final Future<void> Function(Map<String, dynamic> n)? onOpen;
  final Future<void> Function(Map<String, dynamic> n)? onDelete;
  final Future<void> Function()? onClearAll;

  @override
  State<_NotificationsPanel> createState() => _NotificationsPanelState();
}

class _NotificationsPanelState extends State<_NotificationsPanel> {
  String _filter = 'all';
  final Set<String> _busy = <String>{};

  @override
  void initState() {
    super.initState();
    widget.refresh?.addListener(_tick);
  }

  @override
  void dispose() {
    widget.refresh?.removeListener(_tick);
    super.dispose();
  }

  void _tick() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final all = widget.rows();
    final rows = _filter == 'all' ? all : all.where((n) => NotiKind.of('${n['kind']}').category == _filter).toList();
    final unread = all.where((n) => n['read'] != true).length;
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final n in rows) {
      final at = DateTime.fromMillisecondsSinceEpoch(_int(n['created_at']) * 1000);
      final today = DateTime.now();
      final d = DateTime(at.year, at.month, at.day);
      final t = DateTime(today.year, today.month, today.day);
      final label = d == t ? 'BUGÜN' : d == t.subtract(const Duration(days: 1)) ? 'DÜN' : 'DAHA ÖNCE';
      groups.putIfAbsent(label, () => []).add(n);
    }
    return Material(
      color: Colors.transparent,
      child: SafeArea(
        child: Container(
          margin: const EdgeInsets.fromLTRB(0, 8, 8, 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF103C32), Color(0xFF051F1B)]),
            border: Border.all(color: OkeyXColors.gold.withValues(alpha: .35)),
            boxShadow: const [BoxShadow(color: Color(0xCC000000), blurRadius: 30, offset: Offset(-6, 0))],
          ),
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 6),
              child: Row(children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: OkeyXColors.gold.withValues(alpha: .12), border: Border.all(color: OkeyXColors.gold.withValues(alpha: .5))),
                  child: Image.asset('assets/brand/okeyx_logo.webp', fit: BoxFit.contain, semanticLabel: 'OkeyX'),
                ),
                const SizedBox(width: 10),
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Bildirimler', style: TextStyle(fontFamily: OkeyXFonts.serif, fontSize: 19, fontWeight: FontWeight.w800, color: OkeyXColors.cream)),
                  Text(unread == 0 ? 'Hepsi okundu' : '$unread okunmamış', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: unread == 0 ? OkeyXColors.muted : OkeyXColors.neon)),
                ]),
                const Spacer(),
                if (unread > 0)
                  TextButton.icon(
                    onPressed: () async {
                      await widget.onMarkAllRead();
                      if (mounted) setState(() {});
                    },
                    icon: const Icon(Icons.done_all_rounded, size: 16, color: OkeyXColors.gold),
                    label: const Text('TÜMÜ OKUNDU', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: OkeyXColors.gold)),
                  ),
                if (all.isNotEmpty && widget.onClearAll != null)
                  IconButton(
                    tooltip: 'Tümünü temizle',
                    onPressed: _confirmClear,
                    icon: const Icon(Icons.delete_sweep_rounded, color: OkeyXColors.muted),
                  ),
                IconButton(onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.close_rounded, color: OkeyXColors.muted)),
              ]),
            ),
            SizedBox(
              height: 34,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                children: [
                  for (final f in const [('all', 'Tümü', Icons.all_inbox_rounded), ('social', 'Sosyal', Icons.people_alt_rounded), ('rewards', 'Ödül & Etkinlik', Icons.workspace_premium_rounded), ('support', 'Destek & Yönetim', Icons.support_agent_rounded), ('system', 'Sistem', Icons.info_rounded)])
                    _chip(f.$1, f.$2, f.$3, f.$1 == 'all' ? unread : all.where((n) => n['read'] != true && NotiKind.of('${n['kind']}').category == f.$1).length),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Expanded(
              child: rows.isEmpty
                  ? _empty()
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(12, 2, 12, 14),
                      children: [
                        for (final g in groups.entries) ...[
                          Padding(
                            padding: const EdgeInsets.fromLTRB(4, 8, 4, 6),
                            child: Text(g.key, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: 1.6, color: OkeyXColors.dim)),
                          ),
                          for (final n in g.value) _card(n, now),
                        ],
                      ],
                    ),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _chip(String id, String label, IconData icon, int count) {
    final on = _filter == id;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: GestureDetector(
        onTap: () => setState(() => _filter = id),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(17),
            color: on ? OkeyXColors.gold.withValues(alpha: .16) : const Color(0x14FFFFFF),
            border: Border.all(color: on ? OkeyXColors.gold : Colors.transparent),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 13, color: on ? OkeyXColors.gold : OkeyXColors.muted),
            const SizedBox(width: 5),
            Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: on ? OkeyXColors.gold : OkeyXColors.muted)),
            if (count > 0) ...[
              const SizedBox(width: 5),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(color: OkeyXColors.neon.withValues(alpha: .2), borderRadius: BorderRadius.circular(8)),
                child: Text('$count', style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, color: OkeyXColors.neon)),
              ),
            ],
          ]),
        ),
      ),
    );
  }

  Widget _card(Map<String, dynamic> n, int now) {
    final kind = '${n['kind']}';
    final k = NotiKind.of(kind);
    final unread = n['read'] != true;
    final id = '${n['id']}';
    final ago = (now - _int(n['created_at'])).clamp(0, 1 << 31).toInt();
    final when = ago < 60 ? 'şimdi' : ago < 3600 ? '${ago ~/ 60} dk' : ago < 86400 ? '${ago ~/ 3600} sa' : '${ago ~/ 86400} gün';
    final actions = <(String, String, bool)>[
      if (kind == 'invite') ('join', 'KATIL', true),
      if (kind == 'friend_request' && _map(n['data'])['settled'] != true) ...[('decline', 'REDDET', false), ('accept', 'KABUL ET', true)],
      if (kind == 'support' && '${_map(n['data'])['ticket_id'] ?? ''}'.isNotEmpty) ('ticket', 'TALEBİ AÇ', false),
    ];
    final count = _int(_map(n['data'])['count']);
    final card = AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      margin: const EdgeInsets.only(bottom: 7),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        color: unread ? const Color(0xFF15483A) : const Color(0x0DFFFFFF),
        border: Border.all(color: unread ? k.color.withValues(alpha: .35) : Colors.white.withValues(alpha: .05)),
      ),
      child: IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          // Okunmamış: solda renkli şerit.
          Container(width: 3, decoration: BoxDecoration(color: unread ? k.color : Colors.transparent, borderRadius: const BorderRadius.horizontal(left: Radius.circular(14)))),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 10, 12, 10),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: k.color.withValues(alpha: .13), border: Border.all(color: k.color.withValues(alpha: .4))),
                  child: Icon(k.icon, size: 18, color: k.color),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(child: Text('${n['title'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w900, color: unread ? OkeyXColors.cream : OkeyXColors.muted))),
                      const SizedBox(width: 6),
                      if (count > 1) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                          decoration: BoxDecoration(color: k.color.withValues(alpha: .18), borderRadius: BorderRadius.circular(8)),
                          child: Text('×$count', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: k.color)),
                        ),
                        const SizedBox(width: 6),
                      ],
                      Text(when, style: const TextStyle(fontSize: 10, color: OkeyXColors.dim, fontWeight: FontWeight.w700)),
                      if (unread) ...[const SizedBox(width: 5), Container(width: 7, height: 7, decoration: BoxDecoration(shape: BoxShape.circle, color: k.color))],
                    ]),
                    const SizedBox(height: 3),
                    Text('${n['message'] ?? ''}', style: TextStyle(fontSize: 11.5, height: 1.35, color: unread ? Colors.white.withValues(alpha: .82) : Colors.white54)),
                    if (actions.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                        for (final a in actions)
                          Padding(
                            padding: const EdgeInsets.only(left: 6),
                            child: _actionBtn(a.$2, a.$3 ? k.color : OkeyXColors.muted, a.$3, _busy.contains(id) ? null : () async {
                              setState(() => _busy.add(id));
                              try {
                                await widget.onAction(n, a.$1);
                              } finally {
                                if (mounted) setState(() => _busy.remove(id));
                              }
                            }),
                          ),
                      ]),
                    ],
                  ]),
                ),
              ]),
            ),
          ),
        ]),
      ),
    );
    final tappable = Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: widget.onOpen == null
            ? null
            : () async {
                // Okundu anında işlenir; sunucu yanıtı beklenmez.
                n['read'] = true;
                setState(() {});
                await widget.onOpen!(n);
                if (mounted) setState(() {});
              },
        child: card,
      ),
    );
    if (widget.onDelete == null) return tappable;
    return Dismissible(
      key: ValueKey('noti-$id'),
      direction: DismissDirection.horizontal,
      background: _swipeBg(Alignment.centerLeft),
      secondaryBackground: _swipeBg(Alignment.centerRight),
      onDismissed: (_) async {
        await widget.onDelete!(n);
        if (mounted) setState(() {});
      },
      child: tappable,
    );
  }

  Widget _swipeBg(Alignment a) => Container(
        margin: const EdgeInsets.only(bottom: 7),
        padding: const EdgeInsets.symmetric(horizontal: 18),
        alignment: a,
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), color: OkeyXColors.ruby.withValues(alpha: .25)),
        child: const Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.delete_rounded, color: OkeyXColors.ruby, size: 18),
          SizedBox(width: 6),
          Text('SİL', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: OkeyXColors.ruby)),
        ]),
      );

  Future<void> _confirmClear() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: const Color(0xFF1C1236),
        title: const Text('Bildirimler temizlensin mi?', style: TextStyle(color: OkeyXColors.cream, fontWeight: FontWeight.w900, fontSize: 16)),
        content: const Text('Tüm bildirimler silinir. Cevaplamadığın arkadaşlık istekleri kalır.', style: TextStyle(color: OkeyXColors.muted, fontSize: 12.5)),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('VAZGEÇ', style: TextStyle(color: OkeyXColors.muted, fontWeight: FontWeight.w800))),
          TextButton(onPressed: () => Navigator.of(c).pop(true), child: const Text('TEMİZLE', style: TextStyle(color: OkeyXColors.ruby, fontWeight: FontWeight.w900))),
        ],
      ),
    );
    if (ok != true || widget.onClearAll == null) return;
    await widget.onClearAll!();
    if (mounted) setState(() {});
  }

  Widget _actionBtn(String label, Color color, bool primary, VoidCallback? onTap) => GestureDetector(
        onTap: onTap,
        child: Opacity(
          opacity: onTap == null ? .5 : 1,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              color: primary ? color.withValues(alpha: .18) : Colors.transparent,
              border: Border.all(color: color.withValues(alpha: primary ? .8 : .4)),
            ),
            child: Text(label, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, color: color)),
          ),
        ),
      );

  Widget _empty() => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(shape: BoxShape.circle, color: OkeyXColors.gold.withValues(alpha: .08), border: Border.all(color: OkeyXColors.gold.withValues(alpha: .25))),
            child: const Icon(Icons.notifications_none_rounded, size: 30, color: OkeyXColors.gold),
          ),
          const SizedBox(height: 10),
          const Text('Yeni bildirimin yok', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w900, color: OkeyXColors.cream)),
          const SizedBox(height: 3),
          const Text('Davetler, arkadaşlık istekleri, hediyeler ve destek yanıtları burada görünür.\nDokun: aç • Kaydır: sil', textAlign: TextAlign.center, style: TextStyle(fontSize: 11, color: OkeyXColors.muted)),
        ]),
      );
}

Map<String, dynamic> _map(dynamic v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
int _int(dynamic v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;
