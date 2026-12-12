import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:okeyx_mobile/core/api_endpoint.dart';
import 'package:okeyx_mobile/features/auth/profile_repository.dart';
import 'package:okeyx_mobile/features/lobby/lobby_api.dart';

const _candidate = <Map<String, dynamic>>[
  {'type': 'candidate', 'candidate': 'candidate:test', 'sdpMid': '0', 'sdpMLineIndex': 0},
];

void main() {
  late HttpServer server;
  late LobbyApiClient api;
  var requests = 0;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    requests = 0;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    await ApiEndpoint.set('http://127.0.0.1:${server.port}');
    const profile = PlayerProfile(
      userId: 'voice-player',
      displayName: 'Ses oyuncusu',
      avatarUrl: null,
      avatarSeed: null,
      isGuest: true,
      level: 1,
      xp: 0,
      rating: 1000,
      coins: 1000,
      diamonds: 0,
      gamesPlayed: 0,
      wins: 0,
    );
    api = LobbyApiClient(profile)..accountToken = 'test-account-token';
  });

  tearDown(() async {
    api.dispose();
    await server.close(force: true);
    await ApiEndpoint.reset();
  });

  test('a 429 batch waits for Retry-After and retries once', () async {
    final firstRequest = Completer<void>();
    server.listen((request) async {
      requests++;
      await request.drain<void>();
      if (requests == 1) {
        firstRequest.complete();
        request.response
          ..statusCode = HttpStatus.tooManyRequests
          ..headers.set('retry-after', '1')
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({'detail': 'too_many_requests'}));
      } else {
        request.response
          ..statusCode = HttpStatus.ok
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({'ok': true}));
      }
      await request.response.close();
    });

    final watch = Stopwatch()..start();
    final sending = HttpOverrides.runZoned(
      () => api.voiceSignalBatch('room-1', to: 'peer-1', data: _candidate),
      createHttpClient: (_) => HttpClient(),
    );
    await firstRequest.future;
    expect(await sending, isTrue);
    watch.stop();

    expect(requests, 2);
    expect(watch.elapsed, greaterThanOrEqualTo(const Duration(milliseconds: 900)));
  });

  test('an old backend 404 falls back and is not retried', () async {
    server.listen((request) async {
      requests++;
      await request.drain<void>();
      request.response
        ..statusCode = HttpStatus.notFound
        ..headers.contentType = ContentType.json
        ..write(jsonEncode({'detail': 'Not Found'}));
      await request.response.close();
    });

    expect(
      await HttpOverrides.runZoned(
        () => api.voiceSignalBatch('room-1', to: 'peer-1', data: _candidate),
        createHttpClient: (_) => HttpClient(),
      ),
      isFalse,
    );
    expect(await api.voiceSignalBatch('room-1', to: 'peer-1', data: _candidate), isFalse);
    expect(requests, 1);
  });
}
