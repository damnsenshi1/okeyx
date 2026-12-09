import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:okeyx_mobile/core/live_features.dart';
import 'package:okeyx_mobile/widgets/premium_radio_panel.dart';

void main() {
  testWidgets('radio panel fits portrait and short landscape layouts', (tester) async {
    SharedPreferences.setMockInitialValues({});
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final stations = [
      for (var i = 0; i < 8; i++)
        OkeyXRadioStation('station-$i', 'Radyo İstasyonu $i', 'https://example.invalid/$i', category: i.isEven ? 'Pop' : 'Klasik'),
    ];
    for (final size in [const Size(320, 568), const Size(360, 640), const Size(640, 360)]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Center(
            child: PremiumRadioPanel(
              stations: stations,
              activeStationId: stations.first.id,
              playing: false,
              nowPlaying: const OkeyXNowPlaying('', ''),
            ),
          ),
        ),
      ));
      await tester.pump();
      expect(tester.takeException(), isNull, reason: 'initial layout at $size');
      await tester.tap(find.text('KATEGORILER'));
      await tester.pump();
      expect(tester.takeException(), isNull, reason: 'category layout at $size');
    }
  });
}
