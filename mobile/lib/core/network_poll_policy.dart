/// WebSocket canlıyken daha seyrek yedek bildirim yoklaması kullan.
/// Hat koptuğunda 12 saniyelik yedek gecikme ile bildirimler yine güncel kalır.
Duration alertRefreshInterval({required bool liveHubConnected}) =>
    Duration(seconds: liveHubConnected ? 60 : 12);
