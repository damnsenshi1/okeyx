import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:okeyx_mobile/features/fun/fun_village_screen.dart';
import 'package:okeyx_mobile/features/lobby/lobby_api.dart';

class _VillageApi implements LobbyApiClient {
  @override
  Future<Map<String, dynamic>> pets() async => {'pets': <dynamic>[]};

  @override
  Future<Map<String, dynamic>> farm({String ownerId = ''}) async => {
        'plots': <dynamic>[],
        'animals': <dynamic>[],
        'food': {
          'inventory': <String, dynamic>{},
          'free_claimed': true,
        },
        'level': 1,
        'daily_cap': 1,
      };

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _viewports = <Size>[
  Size(320, 568),
  Size(640, 360),
  Size(1280, 800),
];

void main() {
  for (final size in _viewports) {
    testWidgets(
      'Eğlence Köyü dost ve çiftlik sekmeleri ${size.width.toInt()}×${size.height.toInt()} ölçüsünde taşmaz',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(disableAnimations: true),
              child: FunVillageScreen(
                api: _VillageApi(),
                soundEnabled: false,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('BİR DOST SAHİPLEN'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.tap(find.text('ÇİFTLİK'));
        await tester.pumpAndSettle();

        expect(find.text('Çiftlik Sv 1'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
