import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart';
import 'config.dart';
import 'api_endpoint.dart';

class OkeyXRadioStation {
  final String id, title, source;
  final bool remote;
  final String metadataUrl;
  /// Pop, Türkü & Fasıl, Klasik, Lo-fi & Caz, Yabancı (boşsa eski eşleme).
  final String category;
  const OkeyXRadioStation(this.id, this.title, this.source, {this.remote = true, this.metadataUrl = '', this.category = ''});
  factory OkeyXRadioStation.from(Map<String, dynamic> json) {
    final url = '${json['url'] ?? ''}'.trim();
    final asset = '${json['asset'] ?? ''}'.trim();
    return OkeyXRadioStation(
      '${json['id'] ?? ''}',
      '${json['title'] ?? 'Radyo'}',
      url.isNotEmpty ? url : asset,
      remote: url.isNotEmpty,
      metadataUrl: '${json['metadata_url'] ?? ''}'.trim(),
      category: '${json['category'] ?? ''}'.trim(),
    );
  }
}

const _officialTurkishRadioFallback = <OkeyXRadioStation>[
  OkeyXRadioStation('kral_pop', 'Kral Pop', 'https://dygedge.radyotvonline.net/kralpop/playlist.m3u8', metadataUrl: 'https://www.kralmuzik.com.tr/radyo/kral-pop'),
  OkeyXRadioStation('kral_fm', 'Kral FM', 'https://dygedge2.radyotvonline.net/kralfm/playlist.m3u8', metadataUrl: 'https://www.kralmuzik.com.tr/radyo/kral-fm'),
  OkeyXRadioStation('power_fm', 'Power FM', 'https://listen.powerapp.com.tr/powerfm/mpeg/icecast.audio', metadataUrl: 'https://www.powerapp.com.tr/radios/powerfm/'),
  OkeyXRadioStation('power_turk', 'PowerTürk', 'https://listen.powerapp.com.tr/powerturk/abr/powerturk/128/playlist.m3u8', metadataUrl: 'https://www.powerapp.com.tr/radios/powerturk/'),
  OkeyXRadioStation('metro_fm', 'Metro FM', 'https://17773.live.streamtheworld.com/METRO_FM128AAC.aac', metadataUrl: 'https://metrofm.com.tr/frekanslar'),
  OkeyXRadioStation('fenomen', 'Radyo Fenomen', 'https://live.radyofenomen.com/fenomen/abr/playlist.m3u8', metadataUrl: 'https://www.radyofenomen.com/'),
  // 1.0.9: daha fazla resmi açık yayın ve telifsiz/ticari olmayan kanallar.
  // Açılamayan yayın kullanıcıya "şu an yayında değil" der; sunucudaki
  // 'disabled_ids' ile güncelleme beklemeden gizlenebilir.
  OkeyXRadioStation('joy_turk', 'Joy Türk', 'https://playerservices.streamtheworld.com/api/livestream-redirect/JOY_TURK.mp3', category: 'Pop'),
  OkeyXRadioStation('super_fm', 'Süper FM', 'https://playerservices.streamtheworld.com/api/livestream-redirect/SUPER_FM.mp3', category: 'Pop'),
  OkeyXRadioStation('slow_turk', 'Slow Türk', 'https://radyo.dogannet.tv/slowturk', category: 'Pop'),
  OkeyXRadioStation('radyo_d', 'Radyo D', 'https://radyo.dogannet.tv/radyod', category: 'Pop'),
  OkeyXRadioStation('virgin_tr', 'Virgin Radio', 'https://playerservices.streamtheworld.com/api/livestream-redirect/VIRGIN_RADIO.mp3', category: 'Yabancı'),
  OkeyXRadioStation('number1', 'Number1 FM', 'https://n10101m.mediatriple.net/numberone', category: 'Yabancı'),
  OkeyXRadioStation('trt_fm', 'TRT FM', 'https://radio-trtfm.live.trt.com.tr/master.m3u8', category: 'Pop'),
  OkeyXRadioStation('trt_turku', 'TRT Türkü', 'https://radio-trtturku.live.trt.com.tr/master.m3u8', category: 'Türkü & Fasıl'),
  OkeyXRadioStation('trt_nagme', 'TRT Nağme', 'https://radio-trtnagme.live.trt.com.tr/master.m3u8', category: 'Türkü & Fasıl'),
  OkeyXRadioStation('trt_radyo1', 'TRT Radyo 1', 'https://radio-trtradyo1.live.trt.com.tr/master.m3u8', category: 'Türkü & Fasıl'),
  OkeyXRadioStation('trt_radyo3', 'TRT Radyo 3', 'https://radio-trtradyo3.live.trt.com.tr/master.m3u8', category: 'Klasik'),
  OkeyXRadioStation('swiss_classic', 'Radio Swiss Classic', 'https://stream.srg-ssr.ch/m/rsc_de/mp3_128', category: 'Klasik'),
  OkeyXRadioStation('soma_drone', 'SomaFM Drone Zone', 'https://ice2.somafm.com/dronezone-128-mp3', category: 'Klasik'),
  OkeyXRadioStation('swiss_jazz', 'Radio Swiss Jazz', 'https://stream.srg-ssr.ch/m/rsj/mp3_128', category: 'Lo-fi & Caz'),
  OkeyXRadioStation('soma_groove', 'SomaFM Groove Salad', 'https://ice2.somafm.com/groovesalad-128-mp3', category: 'Lo-fi & Caz'),
  OkeyXRadioStation('soma_lush', 'SomaFM Lush', 'https://ice2.somafm.com/lush-128-mp3', category: 'Lo-fi & Caz'),
  OkeyXRadioStation('soma_secret', 'SomaFM Secret Agent', 'https://ice2.somafm.com/secretagent-128-mp3', category: 'Lo-fi & Caz'),
  OkeyXRadioStation('jazz24', 'Jazz24', 'https://live.wostreaming.net/direct/ppm-jazz24mp3-ibc1', category: 'Lo-fi & Caz'),
  // 1.1.16 yedekler: sunucu denetimi (/api/radio/health) geçerse görünür.
  OkeyXRadioStation('best_fm', 'Best FM', 'https://bestfm.turkhosted.com/;stream.mp3', category: 'Pop'),
  OkeyXRadioStation('alem_fm', 'Alem FM', 'https://turkmedya.radyotvonline.net/alemfmaac', category: 'Pop'),
  OkeyXRadioStation('radyo_7', 'Radyo 7', 'https://moondigitaledge.radyotvonline.net/radyo7/playlist.m3u8', category: 'Türkü & Fasıl'),
  OkeyXRadioStation('soma_bossa', 'SomaFM Bossa Beyond', 'https://ice2.somafm.com/bossa-128-mp3', category: 'Lo-fi & Caz'),
  OkeyXRadioStation('soma_folkfwd', 'SomaFM Folk Forward', 'https://ice2.somafm.com/folkfwd-128-mp3', category: 'Yabancı'),
];

/// Sunucunun kanal denetimi: çalışmayan kanalların kimlikleri. Alınamazsa boş
/// (o zaman hiçbir kanal gizlenmez; çalmayan kanal "yayında değil" der).
Future<Set<String>> fetchDeadRadioIds() async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 4);
  try {
    final req = await client.getUrl(Uri.parse('${ApiEndpoint.baseUrl}/api/radio/health')).timeout(const Duration(seconds: 5));
    final res = await req.close().timeout(const Duration(seconds: 12));
    if (res.statusCode != 200) return <String>{};
    final body = jsonDecode(await res.transform(utf8.decoder).join()) as Map<String, dynamic>;
    final dead = body['dead_ids'];
    return dead is List ? dead.map((e) => '$e').toSet() : <String>{};
  } catch (_) {
    return <String>{};
  } finally {
    client.close(force: true);
  }
}

/// Sunucudaki liste yerleşik listeyle birleşir: aynı kimlik sunucudakini kullanır,
/// yerleşik ek kanallar eklenir; 'disabled_ids' ile bozuk yayın gizlenir.
List<OkeyXRadioStation> mergeRadioStations(List<OkeyXRadioStation> remote, {Set<String> disabled = const {}, bool onlyListed = false}) {
  final out = <OkeyXRadioStation>[];
  final seen = <String>{};
  for (final s in remote) {
    if (disabled.contains(s.id) || !seen.add(s.id)) continue;
    final builtIn = _officialTurkishRadioFallback.where((b) => b.id == s.id).toList();
    out.add(s.category.isEmpty && builtIn.isNotEmpty && builtIn.first.category.isNotEmpty
        ? OkeyXRadioStation(s.id, s.title, s.source, remote: s.remote, metadataUrl: s.metadataUrl, category: builtIn.first.category)
        : s);
  }
  if (!onlyListed) {
    for (final b in _officialTurkishRadioFallback) {
      if (disabled.contains(b.id) || !seen.add(b.id)) continue;
      out.add(b);
    }
  }
  return out.isEmpty ? _officialTurkishRadioFallback : out;
}

class OkeyXLiveFeatures {
  final bool chanceHallEnabled, radioEnabled, musicKitsEnabled, animatedGiftsEnabled;
  final List<OkeyXRadioStation> radioStations;
  const OkeyXLiveFeatures({
    this.chanceHallEnabled = true,
    this.radioEnabled = true,
    this.musicKitsEnabled = true,
    this.animatedGiftsEnabled = true,
    this.radioStations = _officialTurkishRadioFallback,
  });

  OkeyXRadioStation station(String id) => radioStations.firstWhere(
        (e) => e.id == id,
        orElse: () => radioStations.first,
      );
}

class LiveFeatureService {
  Future<OkeyXLiveFeatures> load() async {
    if (!AppConfig.hasSupabase) return const OkeyXLiveFeatures();
    try {
      final client = Supabase.instance.client;
      Future<Map<String, dynamic>?> flag(String key) async {
        final row = await client
            .from('okeyx_feature_flags')
            .select('enabled,store_build_enabled,config')
            .eq('key', key)
            .maybeSingle();
        return row == null ? null : Map<String, dynamic>.from(row);
      }

      final deadFuture = fetchDeadRadioIds();
      final rows = await Future.wait([
        flag('chance_hall'),
        flag('radio'),
        flag('music_kits'),
        flag('animated_gifts'),
      ]);
      final dead = await deadFuture;
      bool on(Map<String, dynamic>? row) =>
          row == null ? true : row['enabled'] == true && row['store_build_enabled'] != false;
      final rawConfig = rows[1]?['config'];
      final config = rawConfig is Map ? Map<String, dynamic>.from(rawConfig) : <String, dynamic>{};
      final rawStations = config['stations'];
      final stations = rawStations is List
          ? rawStations
              .whereType<Map>()
              .map((x) => OkeyXRadioStation.from(Map<String, dynamic>.from(x)))
              .where((x) => x.id.isNotEmpty && x.source.isNotEmpty)
              .toList()
          : <OkeyXRadioStation>[];
      return OkeyXLiveFeatures(
        chanceHallEnabled: on(rows[0]),
        radioEnabled: on(rows[1]),
        musicKitsEnabled: on(rows[2]),
        animatedGiftsEnabled: on(rows[3]),
        radioStations: mergeRadioStations(
          stations,
          disabled: {
            ...(config['disabled_ids'] is List ? (config['disabled_ids'] as List).map((e) => '$e') : const <String>[]),
            ...dead,
          },
          onlyListed: config['only_listed'] == true,
        ),
      );
    } catch (_) {
      return const OkeyXLiveFeatures();
    }
  }
}


class OkeyXNowPlaying {
  final String artist, title;
  const OkeyXNowPlaying(this.artist, this.title);
  bool get available => artist.isNotEmpty || title.isNotEmpty;
  String get label => [artist, title].where((x) => x.trim().isNotEmpty).join(' • ');
}

class RadioNowPlayingService {
  static final Map<String, OkeyXNowPlaying> _cache = {};
  static final Map<String, DateTime> _cacheAt = {};

  static Future<OkeyXNowPlaying> fetch(OkeyXRadioStation station) async {
    final cached = _cache[station.id];
    final at = _cacheAt[station.id];
    if (cached != null && at != null && DateTime.now().difference(at) < const Duration(seconds: 12)) return cached;

    // Prefer our API proxy. Kral pages are server-rendered but Android-side direct
    // requests can get a different/partial response; the proxy normalizes it.
    final proxy = Uri.parse(ApiEndpoint.baseUrl).replace(
      path: '/api/radio/now-playing',
      queryParameters: {'station': station.id},
    );
    final apiClient = HttpClient()..connectionTimeout = const Duration(seconds: 2);
    try {
      final req = await apiClient.getUrl(proxy).timeout(const Duration(seconds: 3));
      final res = await req.close().timeout(const Duration(seconds: 5));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final body = await utf8.decoder.bind(res).join().timeout(const Duration(seconds: 5));
        final json = jsonDecode(body);
        if (json is Map) {
          final value = OkeyXNowPlaying('${json['artist'] ?? ''}'.trim(), '${json['title'] ?? ''}'.trim());
          if (value.available) {
            _cache[station.id] = value;
            _cacheAt[station.id] = DateTime.now();
            return value;
          }
        }
      }
    } catch (_) {
      // Fall through to direct page parsing; radio audio must never be blocked.
    } finally {
      apiClient.close(force: true);
    }

    final url = station.metadataUrl.trim();
    if (url.isEmpty) return cached ?? const OkeyXNowPlaying('', '');
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 2);
    try {
      final req = await client.getUrl(Uri.parse(url)).timeout(const Duration(seconds: 3));
      req.headers.set(HttpHeaders.userAgentHeader, 'Mozilla/5.0 (Linux; Android 11) OkeyX/15.0.0');
      req.headers.set(HttpHeaders.acceptHeader, 'text/html,application/xhtml+xml');
      final res = await req.close().timeout(const Duration(seconds: 5));
      if (res.statusCode < 200 || res.statusCode >= 300) return cached ?? const OkeyXNowPlaying('', '');
      final html = await utf8.decoder.bind(res).join().timeout(const Duration(seconds: 5));
      String clean(String x) => x
          .replaceAll(RegExp(r'<[^>]*>'), ' ')
          .replaceAll('&amp;', '&').replaceAll('&#39;', "'").replaceAll('&quot;', '"')
          .replaceAll(RegExp(r'\s+'), ' ').trim();
      final pair = RegExp(r'<h2[^>]*>(.*?)</h2>\s*<h3[^>]*>(.*?)</h3>', caseSensitive: false, dotAll: true).firstMatch(html);
      final value = OkeyXNowPlaying(clean(pair?.group(1) ?? ''), clean(pair?.group(2) ?? ''));
      if (value.available) {
        _cache[station.id] = value;
        _cacheAt[station.id] = DateTime.now();
      }
      return value.available ? value : (cached ?? value);
    } catch (_) {
      return cached ?? const OkeyXNowPlaying('', '');
    } finally {
      client.close(force: true);
    }
  }
}
