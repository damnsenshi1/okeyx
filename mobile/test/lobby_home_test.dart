import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:okeyx_mobile/core/app_theme.dart';
import 'package:okeyx_mobile/design/okx_assets.dart';
import 'package:okeyx_mobile/features/home/lobby_home.dart';

/// 20.11.23 ana lobi: telefon/tablet oranlarında taşma yok, her düğme kendi
/// eylemini çağırır, veriler dışarıdan (hesaptan) gelir.
void main() {
  final calls = <String>[];
  OkxLobbyActions actions() {
    VoidCallback c(String n) => () => calls.add(n);
    return OkxLobbyActions(
      onProfile: c('profile'), onStore: c('store'), onGift: c('gift'), onNotifications: c('bell'), onRadio: c('radio'), onSettings: c('settings'),
      onRanking: c('ranking'), onVip: c('vip'), onPass: c('pass'), onTasks: c('tasks'), onEvents: c('events'), onClub: c('club'),
      onPlay101: c('101'), onPlayKlasik: c('klasik'), onSlot: c('slot'), onScratch: c('scratch'), onVillage: c('village'), onPrivateTables: c('private'), onGameCenter: c('games'),
      onCreateRoom: c('create'), onFindRoom: c('find'), onHome: c('home'), onFriends: c('friends'), onMessages: c('messages'), onChat: c('chat'),
      onCup: c('cup'), onSearch: c('search'), onInvite: c('invite'), onWheel: c('wheel'),
    );
  }

  const data = OkxLobbyData(
    name: 'FurkanKaya1907', level: 25, xpProgress: .42, xpText: '12.450 / 25.000', coins: '236.37M', diamonds: '99.500',
    vipLevel: 3, passOpen: true, notifications: 4, friendRequests: 2, villageBadge: 1, eventBadge: 1, chatPreview: 'Sohbet: 101 odası açıldı, katılmak ister misin?',
  );

  Future<void> pump(WidgetTester tester, Size size, {Set<String>? assets}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    OkxAssetIndex.debugSet(assets);
    await tester.pumpWidget(MaterialApp(theme: buildOkeyXTheme(), home: Scaffold(body: OkxLobbyHome(data: data, actions: actions(), openRooms: 7))));
    await tester.pump(const Duration(milliseconds: 700));
  }

  testWidgets('lobi: VIP etiketi VIP, PASS etiketi Pass ekranını açar', (tester) async {
    await pump(tester, const Size(800, 360));
    await tester.tap(find.text('VIP 3'));
    await tester.tap(find.text('PASS'));
    expect(calls, ['vip', 'pass']);
  });

  tearDown(() {
    calls.clear();
    OkxAssetIndex.debugSet(null);
  });

  for (final s in const {'telefon 19.5:9': Size(915, 412), 'telefon 20:9': Size(800, 360), 'tablet 4:3': Size(1180, 820), 'tablet 16:10': Size(1280, 800)}.entries) {
    testWidgets('lobi ${s.key}: taşma yok, bütün bölümler görünür', (tester) async {
      await pump(tester, s.value, assets: <String>{});
      expect(tester.takeException(), isNull);
      for (final t in ['Ana Sayfa', 'Oda Kur', 'Oda Bul', 'Arkadaşlar', 'Mesaj', 'Market', 'Sıralama', 'VIP', 'Görevler', 'Etkinlik', 'Kulüp', 'Slot', 'Oyna']) {
        expect(find.textContaining(t), findsWidgets, reason: t);
      }
      expect(find.text('236.37M'), findsOneWidget);
      expect(find.text('99.500'), findsOneWidget);
      expect(find.text('25'), findsOneWidget); // seviye rozeti gerçek seviyeyi yazar
    });
  }

  testWidgets('her düğme kendi eylemine bağlı', (tester) async {
    await pump(tester, const Size(1180, 820), assets: <String>{});
    // Lobi girişi animasyonlu (kartlar kayarak yerine oturur); bitmesini bekle.
    await tester.pump(const Duration(seconds: 2));
    Future<void> tapLabel(String label) async {
      Finder f = find.text(label);
      if (f.evaluate().isEmpty) f = find.textContaining(label);
      if (f.evaluate().isEmpty) f = find.byTooltip(label);
      expect(f, findsWidgets, reason: label);
      await tester.tap(f.first, warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 120));
    }

    // İki oyun kartının gerçek OYNA düğmeleri (soldaki 101, sağdaki Klasik).
    expect(find.text('Oyna'), findsNWidgets(2));
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.text('Oyna').at(i), warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 120));
    }
    for (final l in ['Slot', 'Kazı', 'Eğlence', 'Oyun', 'Oda Kur', 'Oda Bul', 'Arkadaşlar', 'Mesaj', 'Market', 'Sıralama', 'VIP', 'Görevler', 'Etkinlik', 'Kulüp', 'FurkanKaya', 'Bildirimler', 'Ayarlar', 'Hediye', '101 odası açıldı']) {
      await tapLabel(l);
    }
    for (final t in ['Boğaz Kupası', 'Çark']) {
      await tester.tap(find.byTooltip(t));
    }
    for (final c in ['101', 'klasik', 'slot', 'scratch', 'village', 'games', 'create', 'find', 'friends', 'messages', 'store', 'ranking', 'vip', 'tasks', 'events', 'club', 'profile', 'bell', 'settings', 'gift', 'chat', 'cup', 'wheel']) {
      expect(calls, contains(c), reason: c);
    }
  });

  testWidgets('gerçek görseller paketteyken de taşma yok', (tester) async {
    await pump(tester, const Size(915, 412));
    expect(tester.takeException(), isNull);
  });
}
