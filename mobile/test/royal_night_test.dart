import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:okeyx_mobile/core/app_theme.dart';
import 'package:okeyx_mobile/design/okx_assets.dart';
import 'package:okeyx_mobile/design/okx_system_screen.dart';
import 'package:okeyx_mobile/widgets/okx_ds.dart';
import 'package:okeyx_mobile/widgets/okx_kit.dart';

/// Royal Night (20.12) tasarım sistemi: ortak pencere, panel, kurdele,
/// renkli düğmeler, rütbe rozeti ve sistem ekranları telefon ve tablet
/// boyutunda taşmadan çizilir.
const phone = Size(915, 412);
const tablet = Size(1180, 820);

Future<void> pumpAt(WidgetTester tester, Size size, Widget child) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(theme: buildOkeyXTheme(), home: Scaffold(body: child)));
  await tester.pump(const Duration(milliseconds: 50));
}

void main() {
  setUp(() => OkxAssetIndex.debugSet(<String>{}));
  tearDown(() => OkxAssetIndex.debugSet(null));

  test('rütbe seviyeden doğru hesaplanır, çerçeve kimliği görsele eşlenir', () {
    expect(OkxRankBadge.tierForLevel(1), 0);
    expect(OkxRankBadge.tierForLevel(10), 1);
    expect(OkxRankBadge.tierForLevel(25), 2);
    expect(OkxRankBadge.tierForLevel(45), 3);
    expect(OkxRankBadge.tierForLevel(80), 4);
    expect(okxFrameArt(null), isNull);
    expect(okxFrameArt(''), isNull);
    expect(okxFrameArt('frame_fire'), OkxAssets.frameFire);
    expect(okxFrameArt('frame_vip'), OkxAssets.framePurple);
    expect(okxFrameArt('frame_silver'), OkxAssets.frameSilver);
    // Mağaza çerçeveleri kendi 3D görselini kullanır; bilinmeyen kimlik altın çerçeveye düşer.
    expect(okxFrameArt('frame_gold'), 'assets/okx/3d/frames/frame_gold.webp');
    expect(okxFrameArt('frame_bilinmeyen'), OkxAssets.frameGold);
    expect(okxFrameArt('frame_none'), isNull);
  });

  for (final size in [phone, tablet]) {
    testWidgets('panel, kurdele ve düğmeler ${size.width.toInt()}x${size.height.toInt()} taşmaz', (tester) async {
      var taps = 0;
      await pumpAt(
        tester,
        size,
        Padding(
          padding: const EdgeInsets.all(12),
          child: OkxPanel(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const OkxRibbon('Görevler ve Etkinlikler'),
              const SizedBox(height: 8),
              Wrap(spacing: 6, runSpacing: 6, children: [
                OkxButton.green(label: 'KATIL', onTap: () => taps++),
                OkxButton.purple(label: 'KUR', onTap: () => taps++),
                OkxButton.red(label: 'İPTAL', onTap: () => taps++),
                OkxButton(label: 'OYNA', onTap: () => taps++),
                const OkxButton.ghost(label: 'KAPALI'),
              ]),
              const SizedBox(height: 8),
              const Row(mainAxisSize: MainAxisSize.min, children: [
                OkxRankBadge(tier: 0),
                OkxRankBadge(tier: 4),
                OkxFramedAvatar(name: 'Zeynep', frameId: 'frame_gold', size: 40),
              ]),
            ]),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('KATIL'));
      await tester.tap(find.text('KUR'));
      await tester.tap(find.text('İPTAL'));
      await tester.tap(find.text('KAPALI'));
      expect(taps, 3);
      expect(find.text('Görevler ve Etkinlikler'), findsOneWidget);
    });
  }

  testWidgets('OkxAlert ve okxConfirm: onay true, vazgeç false döner', (tester) async {
    tester.view.physicalSize = phone;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    bool? result;
    await tester.pumpWidget(MaterialApp(
      theme: buildOkeyXTheme(),
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: TextButton(onPressed: () async => result = await okxConfirm(context, title: 'Engeli kaldır', message: 'Emin misin?', confirm: 'EVET'), child: const Text('aç')),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('aç'));
    await tester.pumpAndSettle();
    expect(find.text('Engeli kaldır'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('EVET'));
    await tester.pumpAndSettle();
    expect(result, isTrue);
    await tester.tap(find.text('aç'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('VAZGEÇ'));
    await tester.pumpAndSettle();
    expect(result, isFalse);
  });

  for (final kind in OkxSystemKind.values) {
    testWidgets('sistem ekranı: ${kind.name} telefonda taşmaz', (tester) async {
      tester.view.physicalSize = phone;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var tapped = false;
      await tester.pumpWidget(MaterialApp(theme: buildOkeyXTheme(), home: OkxSystemScreen(kind: kind, actionLabel: 'TAMAM', onAction: () => tapped = true)));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.takeException(), isNull);
      expect(find.text(OkxSystemScreen.defaultTitle(kind)), findsOneWidget);
      await tester.tap(find.text('TAMAM'));
      expect(tapped, isTrue);
    });
  }
}
