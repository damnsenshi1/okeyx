import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_theme.dart';
import '../../design/okx_assets.dart';
import '../../widgets/okx_ds.dart';
import '../../widgets/okx_kit.dart';
import '../lobby/lobby_api.dart';
import 'social_sheets.dart';
import 'support_screen.dart';

/// OkeyX Asistan (20.11.24): oyun, masa, hesap, VIP, mağaza ve destek
/// sorularına sunucudaki asistan cevap verir; konuşma geçmişi sunucuda tutulur.
/// Çözemediği durumda destek talebini doğru kategoriyle açtırır.
class AssistantScreen extends StatefulWidget {
  const AssistantScreen({super.key, required this.api});
  final LobbyApiClient api;

  /// Lobi ekranlarına geçiş (Oda Bul, Market...). Ana kabuk ayarlar.
  static void Function(String target)? navigate;

  @override
  State<AssistantScreen> createState() => _AssistantScreenState();
}

class _AssistantScreenState extends State<AssistantScreen> {
  final List<Map<String, dynamic>> _turns = [];
  List<String> _suggest = const ['101 nasıl açılır?', 'Masa nasıl kurarım?', 'Altın nasıl kazanırım?', 'Destek talebi aç'];
  final _input = TextEditingController();
  final _scroll = ScrollController();
  bool _thinking = false;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final out = await widget.api.assistantHistory();
      if (!mounted) return;
      setState(() {
        _turns
          ..clear()
          ..addAll((out['turns'] is List ? out['turns'] as List : const []).map((e) => Map<String, dynamic>.from(e as Map)));
        if (out['suggest'] is List) _suggest = (out['suggest'] as List).map((e) => '$e').toList();
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
    _toBottom();
  }

  void _toBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) unawaited(_scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 220), curve: Curves.easeOut));
    });
  }

  Future<void> _send([String? preset]) async {
    final text = (preset ?? _input.text).trim();
    if (text.isEmpty || _thinking) return;
    if (text == 'Destek talebi aç') {
      _openTicket('other');
      return;
    }
    setState(() {
      _thinking = true;
      _turns.add({'role': 'user', 'text': text});
      if (preset == null) _input.clear();
    });
    _toBottom();
    try {
      final out = await widget.api.assistantSend(text);
      if (!mounted) return;
      setState(() {
        _turns.add({'role': 'assistant', 'text': '${out['reply'] ?? ''}', 'actions': out['actions'], 'source': out['source'], 'topic': out['topic']});
        final s = out['suggest'];
        if (s is List && s.isNotEmpty) _suggest = s.map((e) => '$e').toList();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _turns.add({
            'role': 'assistant',
            'text': '$e'.contains('slow_down') ? 'Biraz hızlı gittik 🙂 Birkaç saniye sonra tekrar yazar mısın?' : 'Şu an bağlanamadım. İnternetini kontrol edip tekrar dener misin?',
          }));
    } finally {
      if (mounted) setState(() => _thinking = false);
      _toBottom();
    }
  }

  void _openTicket(String category) {
    final lastUser = _turns.lastWhere((t) => t['role'] == 'user', orElse: () => const {})['text'];
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => SupportScreen(api: widget.api, composeCategory: category, composeText: lastUser == null ? null : '$lastUser'),
    ));
  }

  void _action(Map<String, dynamic> a) {
    switch ('${a['type']}') {
      case 'open_ticket':
        _openTicket('${a['category'] ?? 'other'}');
      case 'appeal':
        unawaited(showAppealSheet(context, widget.api));
      case 'open':
        final nav = AssistantScreen.navigate;
        if (nav == null) {
          socialToast(context, 'Lobiden açabilirsin.');
          return;
        }
        Navigator.of(context).popUntil((r) => r.isFirst);
        nav('${a['target']}');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: OkeyXColors.ink,
      body: OkxRoom(
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
            child: Column(children: [
              OkxScreenHeader(
                title: 'OkeyX Asistan',
                subtitle: 'Kurallar, masa, hesap, VIP, mağaza ve sorunlar için sor',
                icon: OkxIcon.support,
                onBack: () => Navigator.of(context).maybePop(),
                actions: [
                  OkxButton.ghost(
                    label: 'YENİ SOHBET',
                    icon: Icons.refresh_rounded,
                    height: 36,
                    fontSize: 11,
                    onTap: () async {
                      await widget.api.assistantReset().catchError((_) => <String, dynamic>{});
                      if (mounted) setState(_turns.clear);
                    },
                  ),
                ],
              ),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(color: const Color(0xCC0A1130), borderRadius: BorderRadius.circular(16), border: Border.all(color: OkeyXColors.gold.withValues(alpha: .22))),
                  child: _loading
                      ? const Center(child: CircularProgressIndicator(color: OkeyXColors.gold))
                      : ListView(
                          controller: _scroll,
                          children: [
                            if (_turns.isEmpty)
                              _bubble({'role': 'assistant', 'text': 'Selam! Ben OkeyX Asistan 👋 Oyun kuralları, masa kurma, hesap, VIP, mağaza ya da yaşadığın bir sorun hakkında yazabilirsin.'}),
                            for (final t in _turns) _bubble(t),
                            if (_thinking)
                              const Padding(
                                padding: EdgeInsets.all(8),
                                child: Row(children: [
                                  SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: OkeyXColors.gold)),
                                  SizedBox(width: 8),
                                  Text('Asistan yazıyor…', style: OkxText.subtitle),
                                ]),
                              ),
                          ],
                        ),
                ),
              ),
              const SizedBox(height: 6),
              SizedBox(
                height: 34,
                child: ListView(scrollDirection: Axis.horizontal, children: [
                  for (final s in _suggest) Padding(padding: const EdgeInsets.only(right: 6), child: OkxChip(label: s, onTap: _thinking ? null : () => unawaited(_send(s)))),
                ]),
              ),
              const SizedBox(height: 6),
              Row(children: [
                Expanded(
                  child: TextField(
                    controller: _input,
                    maxLength: 500,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => unawaited(_send()),
                    decoration: InputDecoration(
                      counterText: '',
                      isDense: true,
                      filled: true,
                      fillColor: const Color(0xCC0E1840),
                      hintText: 'Sorunu ya da merak ettiğini yaz…',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                OkxButton.green(label: 'SOR', icon: Icons.send_rounded, height: 40, fontSize: 11.5, onTap: _thinking ? null : () => unawaited(_send())),
              ]),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _bubble(Map<String, dynamic> t) {
    final mine = t['role'] == 'user';
    final actions = (t['actions'] is List ? t['actions'] as List : const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 4),
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            color: mine ? const Color(0x3334E7A0) : const Color(0xE6172452),
            border: Border.all(color: mine ? const Color(0x5534E7A0) : const Color(0x66C99A3E)),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (!mine)
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Text('🤖 OkeyX Asistan', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w900, color: Color(0xFFFFE08A))),
                  if (t['topic'] != null) Text('  •  ${t['topic']}', style: const TextStyle(fontSize: 10, color: Colors.white38)),
                ]),
              ),
            _richText('${t['text'] ?? ''}'),
            if (actions.isNotEmpty) ...[
              const SizedBox(height: 6),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final a in actions) OkxButton(label: '${a['label'] ?? 'Aç'}'.toUpperCase(), height: 32, fontSize: 10.5, onTap: () => _action(a)),
              ]),
            ],
          ]),
        ),
      ),
    );
  }

  /// **kalın** işaretli bölümleri kalın yazar.
  Widget _richText(String text) {
    final parts = text.split('**');
    return Text.rich(
      TextSpan(children: [
        for (var i = 0; i < parts.length; i++)
          TextSpan(text: parts[i], style: TextStyle(fontWeight: i.isOdd ? FontWeight.w900 : FontWeight.w500, color: i.isOdd ? const Color(0xFFFFE08A) : Colors.white.withValues(alpha: .9))),
      ]),
      style: const TextStyle(fontSize: 13, height: 1.35),
    );
  }
}
