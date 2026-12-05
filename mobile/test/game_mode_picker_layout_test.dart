import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:okeyx_mobile/widgets/game_mode_picker.dart';

const _viewports = <Size>[
  Size(640, 360),
  Size(1280, 800),
];

void main() {
  for (final size in _viewports) {
    testWidgets(
      'Oyun türü ve masa kuralı seçimleri ${size.width.toInt()}×${size.height.toInt()} ölçüsünde taşmaz ve seçimleri iletir',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        bool? classic;
        String? variant;
        bool? turbo;
        bool? assisted;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: size.width - 32,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      OkxModeTabs(
                        classic: false,
                        onChanged: (value) => classic = value,
                      ),
                      const SizedBox(height: 12),
                      OkxRuleSwitches(
                        variant: 'non_fold',
                        turbo: false,
                        assisted: true,
                        vertical: true,
                        onVariant: (value) => variant = value,
                        onTurbo: (value) => turbo = value,
                        onAssisted: (value) => assisted = value,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        await tester.tap(find.text('KLASİK OKEY').first);
        await tester.tap(find.text('Katlamalı'));
        await tester.tap(find.text('Turbo'));
        await tester.tap(find.text('Yardımsız'));
        await tester.pumpAndSettle();

        expect(classic, isTrue);
        expect(variant, 'fold');
        expect(turbo, isTrue);
        expect(assisted, isFalse);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
