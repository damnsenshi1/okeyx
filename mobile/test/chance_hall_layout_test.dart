import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:okeyx_mobile/widgets/okx_ds.dart';
import 'package:okeyx_mobile/features/lobby/lobby_api.dart';
import 'package:okeyx_mobile/features/phase4/chance_hall.dart';

class _NoNetworkLobbyApi implements LobbyApiClient {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _viewportSizes = <Size>[
  Size(640, 360), // yatay telefon
  Size(1280, 800), // yatay tablet
];

const _gameCards = <(String, Type)>[
  ('ŞANSLI TAŞLAR', SlotDialog),
  ('OKEYX HİPODROM', HorseDialog),
  ('SİRK IŞIKLARI', CircusDialog),
  ('OKEY DROP', DropDialog),
  ('KASA KULESİ', TowerDialog),
  ('KAZI KAZAN', ScratchDialog),
  ('TAŞ TAHMİN', GuessDialog),
];

void main() {
  for (final size in _viewportSizes) {
    testWidgets(
      'Şans Salonu kartları ve oyun geçişleri ${size.width.toInt()}×${size.height.toInt()} ölçüsünde çalışır',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                padding: const EdgeInsets.all(8),
                child: ChanceHall(
                  api: _NoNetworkLobbyApi(),
                  hub: const {
                    'wallet': {'coins': 50000, 'diamonds': 5000},
                    'side_games': {
                      'slot': {},
                      'horse': {},
                      'circus': {},
                      'drop': {},
                      'tower': {},
                      'scratch': {},
                      'guess': {},
                    },
                  },
                  onRefresh: () async {},
                  onMessage: (_) {},
                  soundEnabled: false,
                  vibrationEnabled: false,
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        expect(find.text('Şans Salonu'), findsOneWidget);
        expect(
          tester.takeException(),
          isNull,
          reason: 'Kartlar ilk karede taşmamalı.',
        );

        for (final game in _gameCards) {
          final title = find.text(game.$1).first;
          await tester.ensureVisible(title);
          await tester.tap(title);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 350));
          expect(
            find.byType(game.$2),
            findsOneWidget,
            reason: '${game.$1} mevcut oyun penceresini açmalı.',
          );
          expect(
            tester.takeException(),
            isNull,
            reason: '${game.$1} penceresi ekrana sığmalı.',
          );

          final royalClose = find.byWidgetPredicate((w) => w is OkxRoundIconButton && w.tooltip == 'Kapat');
          await tester.tap(royalClose.evaluate().isNotEmpty ? royalClose.last : find.byIcon(Icons.close_rounded).last);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 350));
          expect(
            tester.takeException(),
            isNull,
            reason: '${game.$1} penceresi kapandıktan sonra taşma olmamalı.',
          );
        }
      },
    );
  }
}
