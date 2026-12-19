import 'dart:async';
import 'package:audioplayers/audioplayers.dart';
import 'package:just_audio/just_audio.dart' as ja;
import 'package:flutter/foundation.dart';

class GameAudio {
  GameAudio._();
  static final AudioContext _ctx = AudioContext(android: AudioContextAndroid(contentType: AndroidContentType.sonification, usageType: AndroidUsageType.game, audioFocus: AndroidAudioFocus.none));
  static final AudioContext _musicCtx = AudioContext(android: AudioContextAndroid(contentType: AndroidContentType.music, usageType: AndroidUsageType.game, audioFocus: AndroidAudioFocus.none));
  static final Map<String, AudioPool> _pools = {};
  static final AudioPlayer _music = AudioPlayer(playerId:'okeyx_music');
  // handleInterruptions:false — sesli sohbet (WebRTC) ses odağını alınca radyo
  // kendini kalıcı olarak durdurmasın (13.12: "oyun bitince radyo susuyor").
  // Sohbet sırasında radyo zaten setVoiceDucked ile kısılıyor.
  static final ja.AudioPlayer _radio = ja.AudioPlayer(handleInterruptions: false);
  /// Radyoyu en son kim açtı ('lobby' / 'table'). Masa kapanırken yalnız kendi
  /// açtığı radyoyu durdurur; lobi yeniden açtıysa ona dokunmaz.
  static String _radioOwner = '';
  static final AudioPlayer _ambience = AudioPlayer(playerId:'okeyx_ambience');
  static final AudioPlayer _victory = AudioPlayer(playerId:'okeyx_victory');
  static final AudioPlayer _voicePrompt = AudioPlayer(playerId:'okeyx_voice_prompt');
  static bool _musicPrepared=false,_musicPlaying=false,_radioPlaying=false,_ambiencePlaying=false;
  static String _radioKey='',_ambienceKey='',_soundPack='sound_classic';
  static String _tileMaterial='tiles_ivory',_rackMaterial='rack_classic';
  static double _musicVolume=.30,_sfxVolume=.78,_radioVolume=.34,_ambienceVolume=.10;
  static bool _voiceDucked=false;
  static bool _voicePromptDucked=false;
  static bool _voiceDuckApplied=false;
  static bool get _voiceDuckActive => _voiceDucked || _voicePromptDucked;
  static const double _voiceMusicDuck = .45;
  static const double _voiceAmbienceDuck = .55;

  static String _assetFor(String name) {
    const swappable={'tile_pick','tile_drop','discard','take_left','rack_slide','turn'};
    // Klasik pakette her zaman gerçek melamin taş sesleri çalar (kaplamadan bağımsız).
    if(!swappable.contains(name)||_soundPack=='sound_classic')return '$name.ogg';
    final suffix=soundPackSuffix(_soundPack);
    return suffix.isEmpty?'$name.ogg':'${name}_$suffix.ogg';
  }
  /// Ses paketi → dosya soneki (boş: klasik). Aralık 2026 paketleri dahil.
  static String soundPackSuffix(String id)=>switch(id){'sound_wood'=>'wood','sound_retro'=>'retro','sound_soft'=>'soft','sound_zil'=>'zil','sound_davul'=>'davul','sound_hoparlor'=>'hoparlor','sound_gramofon'=>'gramofon','sound_8bit'=>'8bit',_=>''};
  static void setSoundPack(String id){
    final next=soundPackSuffix(id).isNotEmpty?id:'sound_classic';
    _soundPack=next;
  }
  static void setMaterialProfile({required String tiles,required String rack}){
    _tileMaterial=tiles.isEmpty?'tiles_ivory':tiles;
    _rackMaterial=rack.isEmpty?'rack_classic':rack;
  }
  /// Masadaki sesli hazır replikler: metin → ses dosyası. Sunucudaki izinli
  /// listeyle (backend/app/api/game.py VOICE_LINES) aynı olmalı.
  static const voiceLines = <String, String>{
    'Hadi kardeşim, ağaç olduk!': 'voice_hadi',
    'Okey bende!': 'voice_okey',
    'Taşını at da oynayalım!': 'voice_fast',
    'Bol şans!': 'voice_luck',
    'Son taş!': 'voice_son',
    'Vay be!': 'voice_wow',
    'Çift gidiyorum!': 'voice_cift',
    'Eline sağlık!': 'voice_eline',
    'Ağaç olduk be!': 'voice_tree',
    'Tek taş kaldı!': 'voice_single',
    'Selamün aleyküm masa!': 'voice_selam',
    'Çaylar benden, taşlar sizden!': 'voice_cay',
    'Hoş geldin, otur bakalım.': 'voice_hosgeldin',
    'Gösterge bende, alkışlarınızı alayım!': 'voice_gosterge',
    'Dur bir dakika, hesap yapıyorum…': 'voice_dusun',
    'Okeyi kim sakladı?': 'voice_saklama',
    'Tamam tamam, bu elde ben yokum…': 'voice_tamam',
    'Bu ne şans be! Taşlara para mı verdin?': 'voice_hile',
    'Bu taşı atana kahve benden!': 'voice_kahve',
    'Sakin ol şampiyon!': 'voice_sakin',
    'Şu taşlarla fal bakılır!': 'voice_fal',
    'Bugün taşlar beni sevmedi…': 'voice_kaybettim',
    'Afiyet olsun, masa benim!': 'voice_kazandim',
    'Rövanş istiyorum, hemen!': 'voice_rovans',
    'İyi oyundu, eline sağlık kral!': 'voice_gg',
  };
  static Future<void> voiceLine(String value,{bool enabled=true})=>voice(voiceLines[value]??'chat',enabled:enabled,volume:.98);

  /// Android aynı anda sınırlı sayıda MediaPlayer açabilir. 1.1.14'te her hediye
  /// sesi için havuz açılıyordu (60+ oynatıcı) → MEDIA_ERROR_UNKNOWN (-19) ve düşük
  /// bellek kapanmaları. Artık en çok [_maxPools] havuz tutulur; en eski kullanılan kapanır.
  // Açılışta önceden yüklenen 20 havuzdan fazla olmalı: açılış sırasında havuz kapatmak
  // (hazırlanan oynatıcıyı serbest bırakmak) emülatörde sistemi kilitliyordu.
  static const int _maxPools = 26;
  static const Set<String> _corePools = {'ui_tap','tile_pick','tile_drop','discard','take_left','turn','warning'};
  static Future<AudioPool?> _pool(String name) async {
    final asset=_assetFor(name);final key='$_soundPack:$name:$asset';
    final hit=_pools.remove(key);
    if (hit!=null) { _pools[key]=hit; return hit; } // en son kullanılan sona
    try {
      final p=await AudioPool.create(source:AssetSource('sfx/$asset'),maxPlayers: name.contains('tile')||name=='discard'?3:2,minPlayers:1,audioContext:_ctx);
      _pools[key]=p;
      while (_pools.length>_maxPools) {
        final victim=_pools.keys.firstWhere((k)=>!_corePools.contains(k.split(':')[1]),orElse:()=>_pools.keys.first);
        final old=_pools.remove(victim);
        // Hemen değil: o an çalan/hazırlanan oynatıcı bitsin.
        if (old!=null) unawaited(Future<void>.delayed(const Duration(seconds: 4), () => old.dispose().catchError((Object _){})));
      }
      return p;
    } catch(e){ debugPrint('OKEYX_AUDIO_POOL[$name/$asset] $e'); return null; }
  }
  static Future<void> prewarm({bool all=false}) async {
    for(final n in const ['ui_tap','tile_pick','tile_drop','discard','take_left','turn','countdown','warning','game_start','pair_open','series_open','reward','win','lose','win_match','lose_match','gift_whoosh','gift_tomato','gift_slipper','glass_break','shockwave','coin_shower']) { await _pool(n); }
  }
  /// Hediye sesleri artık önceden yüklenmez (60+ oynatıcı açıp telefonun ses
  /// sınırını dolduruyordu). İlk atışta havuz kurulur; sınır [_maxPools].
  static Future<void> prewarmGifts() async {}
  static Future<void> setVolumes({double? music,double? sfx,double? radio,double? ambience}) async {
    if(music!=null)_musicVolume=music.clamp(0,1).toDouble(); if(sfx!=null)_sfxVolume=sfx.clamp(0,1).toDouble();
    if(radio!=null)_radioVolume=radio.clamp(0,1).toDouble(); if(ambience!=null)_ambienceVolume=ambience.clamp(0,1).toDouble();
    final factor=_voiceDuckActive ? _voiceMusicDuck : 1.0; if(_musicPlaying) await _music.setVolume(_musicVolume*factor); if(_radioPlaying) await _radio.setVolume(_radioVolume*factor); if(_ambiencePlaying) await _ambience.setVolume(_ambienceVolume*(_voiceDuckActive ? _voiceAmbienceDuck : 1));
  }

  static Future<void> setVoiceDucked(bool active) async {
    _voiceDucked = active;
    await _applyVoiceDucking();
  }

  static Future<void> _setVoicePromptDucked(bool active) async {
    _voicePromptDucked = active;
    await _applyVoiceDucking();
  }

  static Future<void> _applyVoiceDucking() async {
    final active = _voiceDuckActive;
    if (_voiceDuckApplied == active) return;
    _voiceDuckApplied = active;
    final factor = active ? _voiceMusicDuck : 1.0;
    try {
      if (_radioPlaying) await _radio.setVolume((_radioVolume * factor).clamp(0, 1).toDouble());
      if (_musicPlaying) await _music.setVolume((_musicVolume * factor).clamp(0, 1).toDouble());
      if (_ambiencePlaying) await _ambience.setVolume((_ambienceVolume * (active ? _voiceAmbienceDuck : 1)).clamp(0, 1).toDouble());
    } catch (e) {
      debugPrint('OKEYX_VOICE_DUCK $e');
    }
  }

  // Madde 34: sesler üst üste binmesin. Aynı ses 70 ms içinde ikinci kez çalmaz;
  // 300 ms'lik pencerede en fazla 4 efekt başlar (bot hamleleri + hediye + uyarı aynı anda).
  static final Map<String,int> _lastSfxAt = {};
  static final List<int> _recentSfx = <int>[];
  static bool _sfxAllowed(String name){
    final now=DateTime.now().millisecondsSinceEpoch;
    if(now-(_lastSfxAt[name]??0)<70)return false;
    _recentSfx.removeWhere((t)=>now-t>300);
    final important=name=='turn'||name=='warning'||name=='countdown'||name.startsWith('win')||name.startsWith('lose');
    if(_recentSfx.length>=4&&!important)return false;
    _lastSfxAt[name]=now;_recentSfx.add(now);
    if(_lastSfxAt.length>200)_lastSfxAt.clear();
    return true;
  }
  static Future<void> sfx(String name,{bool enabled=true,double volume=1}) async {
    if(!enabled||!_sfxAllowed(name))return; try { final p=await _pool(name); if(p!=null) await p.start(volume:(volume*_sfxVolume).clamp(.08,1).toDouble()); } catch(e){ debugPrint('OKEYX_AUDIO_SFX[$name] $e'); }
  }
  static Future<void> voice(String name,{bool enabled=true,double volume=1}) async {
    if(!enabled||name.trim().isEmpty)return;
    try{
      await _setVoicePromptDucked(true);
      await _voicePrompt.stop();
      await _voicePrompt.setAudioContext(_musicCtx);
      await _voicePrompt.setReleaseMode(ReleaseMode.stop);
      await _voicePrompt.setVolume((volume*_sfxVolume).clamp(.16,1).toDouble());
      await _voicePrompt.play(AssetSource('sfx/${name.trim()}.ogg'));
      await Future.any([_voicePrompt.onPlayerComplete.first,Future.delayed(const Duration(seconds:5))]);
    }catch(e){debugPrint('OKEYX_AUDIO_VOICE[$name] $e');}
    finally{await _setVoicePromptDucked(false);}
  }

  // Oyuncunun kuşandığı müzik kitinin uzun parçası (varsa). Boşsa OkeyX
  // varsayılan ana müziği çalar. Seçim yalnız bu cihazdaki oyuncuyu etkiler.
  static String _lobbyTrack='';
  static String get lobbyTrack=>_lobbyTrack;
  static Future<void> setLobbyTrack(String? url,{bool enabled=true}) async {
    final next=(url??'').trim();
    if(next==_lobbyTrack)return;
    _lobbyTrack=next;
    final wasPlaying=_musicPlaying;
    _musicPrepared=false;
    if(wasPlaying){
      try{await _music.stop();}catch(_){}
      _musicPlaying=false;
      await startLobby(enabled:enabled);
    }
  }
  static Future<void> startLobby({bool enabled=true}) async {
    if(!enabled||_musicPlaying||_radioPlaying)return; try { if(!_musicPrepared){await _music.setAudioContext(_musicCtx);await _music.setReleaseMode(ReleaseMode.loop);var ok=false;if(_lobbyTrack.startsWith('https://')){try{await _music.setSource(UrlSource(_lobbyTrack));ok=true;}catch(e){debugPrint('OKEYX_MUSIC_KIT_TRACK $e');}}else if(_lobbyTrack.startsWith('asset:')){try{await _music.setSource(AssetSource(_lobbyTrack.substring(6)));ok=true;}catch(e){debugPrint('OKEYX_MUSIC_KIT_ASSET $e');}}if(!ok){try{await _music.setSource(AssetSource('music/lobby_theme.mp3'));}catch(_){await _music.setSource(AssetSource('sfx/lobby_loop_v2.ogg'));}}_musicPrepared=true;} await _music.setVolume(_musicVolume);await _music.resume();_musicPlaying=true;}catch(e){debugPrint('OKEYX_MUSIC $e');}
  }
  static Future<void> stopLobby() async { if(_musicPlaying){try{await _music.pause();}catch(_){}} _musicPlaying=false; }
  static Future<void> startRadio({required String source,bool remote=false,bool enabled=true,String owner='app'}) async {
    if(!enabled||source.trim().isEmpty)return;
    final clean=source.trim();
    final key='${remote?'u':'a'}:$clean';
    _radioOwner=owner;
    if(_radioPlaying&&key==_radioKey&&_radio.playing)return;
    await stopLobby();
    try{
      await _radio.stop();
      await _radio.setLoopMode(remote?ja.LoopMode.off:ja.LoopMode.one);
      if(remote){
        await _radio.setUrl(clean).timeout(const Duration(seconds:15));
      }else{
        await _radio.setAsset('assets/sfx/$clean').timeout(const Duration(seconds:8));
      }
      await _radio.setVolume(_radioVolume * (_voiceDuckActive ? _voiceMusicDuck : 1.0));
      unawaited(_radio.play());
      await _radio.playingStream.firstWhere((v)=>v).timeout(const Duration(seconds:5));
      _radioPlaying=true;_radioKey=key;
      _radioRetries=0;
      if(remote)_watchRadio(clean,key);
      debugPrint('OKEYX_RADIO_PLAYING $clean');
    }catch(e){
      _radioPlaying=false;_radioKey='';
      try{await _radio.stop();}catch(_){}
      debugPrint('OKEYX_RADIO_ERROR $e');
      rethrow;
    }
  }
  // Yayın ortasında kopan radyo sessizce yeniden bağlanır (en fazla 3 kez).
  static StreamSubscription<ja.PlaybackEvent>? _radioWatch;
  static int _radioRetries=0;
  static void _watchRadio(String url,String key){
    _radioWatch?.cancel();
    _radioWatch=_radio.playbackEventStream.listen((event){
      if(event.processingState==ja.ProcessingState.completed&&_radioPlaying&&_radioKey==key)unawaited(_reconnectRadio(url,key));
    },onError:(Object e,StackTrace _){
      if(_radioPlaying&&_radioKey==key)unawaited(_reconnectRadio(url,key));
    });
  }
  static Future<void> _reconnectRadio(String url,String key) async {
    if(_radioRetries>=3||_inBackground)return;
    _radioRetries++;
    await Future<void>.delayed(Duration(milliseconds:800*_radioRetries));
    if(!_radioPlaying||_radioKey!=key)return;
    try{
      await _radio.setUrl(url).timeout(const Duration(seconds:15));
      unawaited(_radio.play());
      debugPrint('OKEYX_RADIO_RECONNECTED $url');
    }catch(e){debugPrint('OKEYX_RADIO_RECONNECT_FAIL $e');}
  }

  /// [owner] verilirse radyo yalnız onu o açtıysa durur (masa kapanırken lobi
  /// radyosunu kesmesin). Verilmezse her durumda durur.
  static Future<void> stopRadio({bool resumeLobby=false,String? owner}) async { if(owner!=null&&owner!=_radioOwner)return; try{await _radio.pause();}catch(_){} _radioPlaying=false;_radioOwner='';if(resumeLobby)await startLobby(); }
  static Future<void> startAmbience({String asset='table_ambience.ogg',bool enabled=true}) async { if(!enabled)return;if(_ambiencePlaying&&_ambienceKey==asset)return;try{await _ambience.stop();await _ambience.setAudioContext(_musicCtx);await _ambience.setReleaseMode(ReleaseMode.loop);await _ambience.setSource(AssetSource('sfx/$asset'));await _ambience.setVolume(_ambienceVolume);await _ambience.resume();_ambiencePlaying=true;_ambienceKey=asset;}catch(e){debugPrint('OKEYX_AMBIENCE $e');}}
  static Future<void> stopAmbience() async {if(_ambiencePlaying){try{await _ambience.pause();}catch(_){}}_ambiencePlaying=false;}
  // Uygulama arka plana atılınca müzik/radyo/ortam sesi durur, dönünce kaldığı yerden devam eder.
  static bool _bgMusic=false,_bgRadio=false,_bgAmbience=false,_inBackground=false;
  static Future<void> pauseForBackground() async {
    if(_inBackground)return; _inBackground=true;
    _bgMusic=_musicPlaying;_bgRadio=_radioPlaying;_bgAmbience=_ambiencePlaying;
    try{if(_musicPlaying)await _music.pause();}catch(_){}
    try{if(_radioPlaying)await _radio.pause();}catch(_){}
    try{if(_ambiencePlaying)await _ambience.pause();}catch(_){}
    try{await _victory.stop();await _voicePrompt.stop();}catch(_){}
  }
  static Future<void> resumeFromBackground() async {
    if(!_inBackground)return; _inBackground=false;
    try{if(_bgMusic&&_musicPlaying)await _music.resume();}catch(_){}
    try{if(_bgRadio&&_radioPlaying)unawaited(_radio.play());}catch(_){}
    try{if(_bgAmbience&&_ambiencePlaying)await _ambience.resume();}catch(_){}
  }
  /// Mağaza önizlemesi: ses paketinin taş seslerini sırayla çalar (taş al, koy, at).
  static Future<void> previewSoundPack(String id,{bool enabled=true}) async {
    if(!enabled)return;
    final raw=soundPackSuffix(id);final suffix=raw.isEmpty?'':'_$raw';
    for(final n in const ['tile_pick','tile_drop','discard']){
      try{final p=AudioPlayer();await p.setAudioContext(_ctx);await p.setVolume(_sfxVolume.clamp(.4,1).toDouble());await p.play(AssetSource('sfx/$n$suffix.ogg'));unawaited(Future<void>.delayed(const Duration(seconds:2),p.dispose));}catch(e){debugPrint('OKEYX_SOUNDPACK $e');}
      await Future<void>.delayed(const Duration(milliseconds:420));
    }
  }

  /// Müzik kiti dosyası (klasik kitin ayrı dosyası yok: yumuşak zafer melodisi).
  static String musicKitAsset(String id)=>id.startsWith('music_kit_')&&id!='music_kit_classic'?'$id.ogg':'victory_soft.ogg';

  static Future<void> playMusicKit(String asset,{bool enabled=true,Duration maxDuration=const Duration(seconds:8)}) async {
    if(!enabled||asset.isEmpty)return;final r=_radioPlaying,m=_musicPlaying;try{if(r)await _radio.setVolume(_radioVolume*.12);if(m)await _music.setVolume(_musicVolume*.10);await _victory.stop();await _victory.setAudioContext(_musicCtx);await _victory.setReleaseMode(ReleaseMode.stop);await _victory.setVolume((_musicVolume*1.5).clamp(.25,.9).toDouble());await _victory.play(AssetSource('sfx/$asset'));await Future.any([_victory.onPlayerComplete.first,Future.delayed(maxDuration)]);}catch(e){debugPrint('OKEYX_KIT $e');}finally{final f=_voiceDucked ? .24 : 1.0;if(r&&_radioPlaying)await _radio.setVolume(_radioVolume*f);if(m&&_musicPlaying)await _music.setVolume(_musicVolume*f);}}
}
