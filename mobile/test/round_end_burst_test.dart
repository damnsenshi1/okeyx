import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:okeyx_mobile/features/table/table_extras.dart';

void main() {
  test('winner banner names the winner, including the viewer', () {
    expect(roundWinnerBannerTitle(winnerSeat: 1, viewerSeat: 1, winnerName: 'Ali'), 'KAZANDIN!');
    expect(roundWinnerBannerTitle(winnerSeat: 2, viewerSeat: 1, winnerName: 'Zeynep'), 'Zeynep KAZANDI!');
    expect(roundWinnerBannerTitle(winnerSeat: 2, viewerSeat: 1, winnerName: '  '), 'RAKİBİN KAZANDI!');
  });

  testWidgets('winner burst fits on a narrow phone and shows the winner first', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: RoundEndBurst(
          avatar: Icon(Icons.emoji_events),
          title: 'Zeynep KAZANDI!',
          subtitle: 'Turun kazananı',
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 16));

    expect(find.text('Zeynep KAZANDI!'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
