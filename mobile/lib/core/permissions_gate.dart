import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_theme.dart';
import '../widgets/okx_ds.dart';

/// İlk açılışta izinleri BİR KEZ, sebebiyle birlikte ister:
/// bildirim (davet, destek yanıtı), mikrofon (sesli sohbet) ve güncelleme
/// yükleme izni (uygulama içi güncelleme). Verilmeyen izin oyunu engellemez;
/// sonradan Ayarlar'dan tekrar açılabilir.
class PermissionsGate {
  static const _ch = MethodChannel('com.senshilabs.okeyx_mobile/share');
  static const _seenKey = 'okx_permissions_asked_v1';

  static Future<Map<String, bool>> state() async {
    try {
      final r = await _ch.invokeMapMethod<String, bool>('permState');
      return r ?? const {};
    } catch (_) {
      return const {};
    }
  }

  static Future<void> maybeShow(BuildContext context) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(_seenKey) == true) return;
      final st = await state();
      if (st.isEmpty) return; // Android dışı / eski sürüm
      await prefs.setBool(_seenKey, true);
      if (st.values.every((v) => v)) return;
      if (!context.mounted) return;
      await show(context);
    } catch (_) {}
  }

  static Future<void> show(BuildContext context) => showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => const _PermissionsDialog(),
      );
}

class _PermissionsDialog extends StatefulWidget {
  const _PermissionsDialog();

  @override
  State<_PermissionsDialog> createState() => _PermissionsDialogState();
}

class _PermissionsDialogState extends State<_PermissionsDialog> with WidgetsBindingObserver {
  Map<String, bool> _st = const {};
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_refresh());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Sistem ayarından dönünce durumu tazele (kurulum izni için).
    if (state == AppLifecycleState.resumed) unawaited(_refresh());
  }

  Future<void> _refresh() async {
    final s = await PermissionsGate.state();
    if (mounted) setState(() => _st = s);
  }

  Future<void> _requestRuntime() async {
    setState(() => _busy = true);
    try {
      final r = await PermissionsGate._ch.invokeMapMethod<String, bool>('requestRuntimePerms');
      if (mounted && r != null) setState(() => _st = r);
    } catch (_) {
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _install() async {
    try {
      await PermissionsGate._ch.invokeMethod('openInstallSettings');
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final rows = <(String, IconData, String, String)>[
      ('notifications', Icons.notifications_active_rounded, 'Bildirimler', 'Masa davetleri, arkadaşlık istekleri ve destek yanıtları anında gelsin.'),
      ('microphone', Icons.mic_rounded, 'Mikrofon', 'Masada sesli sohbet için. Yalnız sen mikrofonu açınca kullanılır.'),
      ('install', Icons.system_update_rounded, 'Güncelleme yükleme', 'Yeni sürüm çıkınca uygulama içinden tek dokunuşla kurulsun.'),
    ];
    final allOk = rows.every((r) => _st[r.$1] == true);
    return OkxAlert(
      backgroundColor: const Color(0xFF150D2A),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: BorderSide(color: OkeyXColors.gold.withValues(alpha: .4))),
      title: const Row(children: [
        Icon(Icons.verified_user_rounded, color: OkeyXColors.gold),
        SizedBox(width: 8),
        Text('OkeyX izinleri', style: TextStyle(fontFamily: OkeyXFonts.serif, fontWeight: FontWeight.w800)),
      ]),
      content: SizedBox(
        width: 460,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Oyunun sorunsuz çalışması için bir kez izin ver. Hiçbiri zorunlu değil; sonradan Ayarlar’dan değiştirebilirsin.', style: TextStyle(fontSize: 12, color: OkeyXColors.muted)),
          const SizedBox(height: 10),
          for (final r in rows)
            Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), color: Colors.white.withValues(alpha: .04)),
              child: Row(children: [
                Icon(r.$2, color: _st[r.$1] == true ? OkeyXColors.neon : OkeyXColors.gold, size: 22),
                const SizedBox(width: 10),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(r.$3, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13)),
                  Text(r.$4, style: const TextStyle(fontSize: 11, color: OkeyXColors.muted)),
                ])),
                const SizedBox(width: 6),
                _st[r.$1] == true
                    ? const Icon(Icons.check_circle_rounded, color: OkeyXColors.neon)
                    : TextButton(
                        onPressed: _busy ? null : () => r.$1 == 'install' ? unawaited(_install()) : unawaited(_requestRuntime()),
                        child: const Text('İZİN VER', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 11)),
                      ),
              ]),
            ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(allOk ? 'TAMAM' : 'SONRA')),
        if (!allOk)
          FilledButton(
            onPressed: _busy
                ? null
                : () async {
                    await _requestRuntime();
                    if (_st['install'] != true) await _install();
                  },
            child: const Text('HEPSİNE İZİN VER'),
          ),
      ],
    );
  }
}
