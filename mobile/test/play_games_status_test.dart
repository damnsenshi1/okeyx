import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:okeyx_mobile/features/settings/play_games_status.dart';

void main() {
  const channel = MethodChannel('okeyx/play_games');
  testWidgets('unconfigured build hides Play Games', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => 'disabled');
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: PlayGamesStatus())),
    );
    await tester.pumpAndSettle();
    expect(find.byType(OutlinedButton), findsNothing);
  });
  testWidgets('cancel, retry and connection refresh do not alter game auth', (
    tester,
  ) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    final responses = ['disconnected', 'cancelled', 'connected', 'unavailable'];
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return responses.removeAt(0);
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: PlayGamesStatus())),
    );
    await tester.pumpAndSettle();
    for (final text in ['oturum aç', 'iptal edildi', 'bağlı']) {
      await tester.tap(find.textContaining(text));
      await tester.pumpAndSettle();
    }
    expect(find.textContaining('kullanılamıyor'), findsOneWidget);
    expect(calls, ['status', 'signIn', 'signIn', 'status']);
  });
}
