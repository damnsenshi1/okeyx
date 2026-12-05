import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/app_theme.dart';
import '../widgets/okx_ds.dart';
import '../widgets/okx_kit.dart';
import 'okx_assets.dart';

/// Sistem ekranları (Royal Night): bakım, güncelleme, bağlantı hatası,
/// oturum süresi doldu, yeniden bağlanma. Hepsi aynı gövdeyi kullanır:
/// Boğaz gecesi arka planı, OkeyX amblemi, kurdele başlıklı altın panel.
enum OkxSystemKind { maintenance, update, offline, sessionExpired, reconnecting }

class OkxSystemScreen extends StatelessWidget {
  final OkxSystemKind kind;
  final String? title;
  final String? detail;
  final String? actionLabel;
  final VoidCallback? onAction;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;
  const OkxSystemScreen({super.key, required this.kind, this.title, this.detail, this.actionLabel, this.onAction, this.secondaryLabel, this.onSecondary});

  static String defaultTitle(OkxSystemKind k) => switch (k) {
        OkxSystemKind.maintenance => 'Kısa bir bakımdayız',
        OkxSystemKind.update => 'Yeni sürüm hazır',
        OkxSystemKind.offline => 'Bağlantı kurulamadı',
        OkxSystemKind.sessionExpired => 'Oturum süresi doldu',
        OkxSystemKind.reconnecting => 'Yeniden bağlanıyor',
      };

  static String defaultDetail(OkxSystemKind k) => switch (k) {
        OkxSystemKind.maintenance => 'Masaları daha sağlam hale getiriyoruz. Birazdan tekrar dene; bakiyen ve eşyaların güvende.',
        OkxSystemKind.update => 'Bu sürüm artık desteklenmiyor. Oynamaya devam etmek için güncel OkeyX sürümünü kur.',
        OkxSystemKind.offline => 'Sunucuya ulaşılamadı. İnternet bağlantını kontrol edip tekrar dene.',
        OkxSystemKind.sessionExpired => 'Güvenliğin için oturumun kapandı. Tekrar giriş yaptığında kaldığın yerden devam edersin.',
        OkxSystemKind.reconnecting => 'Masayla bağlantı koptu. Yerin korunuyor; birkaç saniye içinde geri dönüyoruz.',
      };

  static const _art = {
    OkxSystemKind.maintenance: OkxIcon.gear,
    OkxSystemKind.update: OkxIcon.info,
    OkxSystemKind.offline: OkxIcon.live,
    OkxSystemKind.sessionExpired: OkxIcon.lock,
    OkxSystemKind.reconnecting: OkxIcon.history,
  };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: OkeyXColors.ink,
      body: Stack(fit: StackFit.expand, children: [
        OkxArt(OkxAssetIndex.firstAvailable(const [OkxAssets.authBackground, OkxAssets.lobbyBackground]), fit: BoxFit.cover, quality: FilterQuality.low, placeholder: const DecoratedBox(decoration: okeyXBackdrop)),
        const IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(color: Color(0xA60B051D)))),
        SafeArea(
          child: LayoutBuilder(builder: (context, c) {
            final logoH = math.min(c.maxHeight * .24, 120.0);
            return SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: c.maxHeight - 24),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 520),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Image.asset(OkxAssets.logo, height: logoH, fit: BoxFit.contain, filterQuality: FilterQuality.medium),
                      const SizedBox(height: 10),
                      OkxPanel(
                        radius: 24,
                        glow: true,
                        padding: const EdgeInsets.fromLTRB(20, 10, 20, 18),
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          OkxRibbon(title ?? defaultTitle(kind), height: 42),
                          const SizedBox(height: 12),
                          if (kind == OkxSystemKind.reconnecting)
                            const SizedBox(width: 54, height: 54, child: CircularProgressIndicator(strokeWidth: 4, color: Color(0xFFFFD45A)))
                          else
                            OkxIconView(_art[kind]!, size: 62),
                          const SizedBox(height: 12),
                          Text(detail ?? defaultDetail(kind), textAlign: TextAlign.center, style: OkxText.body.copyWith(fontSize: 14, color: OkeyXColors.cream, height: 1.4)),
                          const SizedBox(height: 16),
                          Wrap(alignment: WrapAlignment.center, spacing: 10, runSpacing: 8, children: [
                            if (onSecondary != null && secondaryLabel != null) OkxButton.ghost(label: secondaryLabel!, height: 44, onTap: onSecondary),
                            if (onAction != null && actionLabel != null)
                              OkxButton(label: actionLabel!, height: 44, style: kind == OkxSystemKind.update ? OkxButtonStyle.brass : OkxButtonStyle.green, onTap: onAction),
                          ]),
                        ]),
                      ),
                    ]),
                  ),
                ),
              ),
            );
          }),
        ),
      ]),
    );
  }
}
