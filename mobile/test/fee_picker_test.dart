import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:okeyx_mobile/widgets/fee_picker.dart';

void main() {
  testWidgets('five-million turbo fee stays readable in a narrow room column', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 140,
              child: OkxFeePicker(
                value: 5000000,
                turbo: true,
                balance: 50000000,
                onChanged: (_) {},
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.text('5 Mn'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
