import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class PlayGamesStatus extends StatefulWidget {
  const PlayGamesStatus({super.key});
  @override
  State<PlayGamesStatus> createState() => _PlayGamesStatusState();
}

class _PlayGamesStatusState extends State<PlayGamesStatus>
    with WidgetsBindingObserver {
  static const channel = MethodChannel('okeyx/play_games');
  String status = 'disabled';
  bool busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(check(false));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(check(false));
  }

  Future<void> check(bool interactive) async {
    if (busy) return;
    setState(() => busy = true);
    var next = 'unavailable';
    try {
      next =
          await channel
              .invokeMethod<String>(interactive ? 'signIn' : 'status')
              .timeout(const Duration(seconds: 30)) ??
          'unavailable';
    } on MissingPluginException {
      next = 'disabled';
    } on PlatformException {
      next = 'unavailable';
    } on TimeoutException {
      next = 'unavailable';
    }
    if (mounted)
      setState(() {
        status = next;
        busy = false;
      });
  }

  @override
  Widget build(BuildContext context) {
    if (status == 'disabled') return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: OutlinedButton.icon(
        icon: const Icon(Icons.sports_esports_rounded),
        onPressed: busy ? null : () => check(status != 'connected'),
        label: Text(
          busy
              ? 'Kontrol ediliyor…'
              : switch (status) {
                  'connected' => 'Play Games bağlı • Yenile',
                  'cancelled' => 'Giriş iptal edildi • Yeniden dene',
                  'disconnected' => 'Play Games ile oturum aç',
                  _ => 'Play Games kullanılamıyor • Tekrar dene',
                },
        ),
      ),
    );
  }
}
