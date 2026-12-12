import 'package:flutter_test/flutter_test.dart';
import 'package:okeyx_mobile/core/network_poll_policy.dart';

void main() {
  test('live WebSocket makes notification polling a low-frequency fallback', () {
    expect(alertRefreshInterval(liveHubConnected: true), const Duration(seconds: 60));
  });

  test('disconnected live channel retains a twelve-second alert fallback', () {
    expect(alertRefreshInterval(liveHubConnected: false), const Duration(seconds: 12));
  });
}
