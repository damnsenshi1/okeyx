#!/usr/bin/env bash
# OKEYX gerçek ekran turu + YAYIN KAPISI (Royal Night: 27 ekran).
# Emülatörde uygulamayı açar; açılış, giriş, lobi, masa kur, oda bul, profil,
# şans salonu (slot/kazı kazan/taş tahmin gerçekten oynanır), köy, VIP, market,
# envanter, arkadaşlar, mesajlar, kulüp, görevler, etkinlikler, bildirimler,
# ayarlar, destek, sistem ekranları, Klasik masa, bekleme odası, hazır durumu
# ve 101 masasını gezer; her adımda gerçek ekran görüntüsü alır.
# Hangi ekranın görüldüğü ekran_listesi.txt'ye yazılır (VAR/YOK).
# Sonunda kapı denetimi yapar ve geçmezse 1 ile çıkar (yayın yapılmaz):
#   • emülatör açıldı • uygulama çalışıyor ve çökmedi (FATAL/ANR yok)
#   • en az 6 gerçek (boş olmayan) ekran görüntüsü
#   • misafir girişten ana sayfaya ulaşıldı • oyun masasına girildi
# OKEYX_NETWORK_ONLY=1 ile ödül/alışveriş ekranları atlanır; gerçek oda ve
# oyun WebSocket ping yanıtı doğrulanır.
set -u
APP=com.senshilabs.okeyx_mobile
OUT=${OUT:-tour_out}
HERE=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$OUT/ekran" "$OUT/ui"
: > "$OUT/adb_hata.txt"
N=0; GOOD=0; HOME_OK=0; ROOM_OK=0; TABLE_OK=0; WS_OK=0
log(){ echo "[$(date +%T)] $*" | tee -a "$OUT/tur_kaydi.txt"; }
a(){ local t=$1; shift; timeout "$t" adb "$@" 2>>"$OUT/adb_hata.txt"; }

wait_boot(){
  a 120 wait-for-device || return 1
  for _ in $(seq 1 150); do
    [ "$(a 10 shell getprop sys.boot_completed | tr -d '\r')" = 1 ] && return 0
    sleep 2
  done
  return 1
}

shot(){ N=$((N+1)); local f; f="$OUT/ekran/$(printf '%02d_%s.png' "$N" "$1")"
  a 45 exec-out screencap -p > "$f"
  if [ "$(stat -c %s "$f" 2>/dev/null || echo 0)" -lt 2000 ]; then
    a 30 shell screencap -p /sdcard/_s.png && a 30 pull /sdcard/_s.png "$f" >/dev/null
  fi
  local sz; sz=$(stat -c %s "$f" 2>/dev/null || echo 0)
  [ "$sz" -ge 2000 ] && GOOD=$((GOOD+1))
  log "ekran: $(basename "$f") ($sz bayt)"
  { echo "== $(basename "$f")"; a 10 shell top -b -n 1 -m 8 | tail -9; } >> "$OUT/cpu.txt"; }

dump(){ rm -f "$OUT/ui/son.xml"; a 10 shell rm -f /sdcard/ui.xml
  a 30 shell uiautomator dump --compressed /sdcard/ui.xml >/dev/null || a 30 shell uiautomator dump /sdcard/ui.xml >/dev/null
  a 15 pull /sdcard/ui.xml "$OUT/ui/son.xml" >/dev/null
  [ -s "$OUT/ui/son.xml" ] || { log "UYARI: ekran dökümü alınamadı"; echo '<hierarchy/>' > "$OUT/ui/son.xml"; }; }

seen(){ dump; python3 "$HERE/ui_find.py" "$OUT/ui/son.xml" "$@" >/dev/null; }

tap(){ # tap "METİN" ["ALTERNATİF" ...] → bulursa dokunur
  for k in 1 2 3 4; do
    dump
    if xy=$(python3 "$HERE/ui_find.py" "$OUT/ui/son.xml" "$@"); then
      log "dokun: $1 → $xy"; a 10 shell input tap $xy; return 0
    fi
    # Aranan yoksa araya geç gelen tanıtım/ödül penceresi olabilir: yalnız güvenli
    # kapatma düğmelerine bak (TAMAM gibi akışı değiştirebilecekler hariç).
    if [ "$k" -ge 2 ] && xy=$(python3 "$HERE/ui_find.py" "$OUT/ui/son.xml" "ATLA" "SONRA" "ŞİMDİ DEĞİL" "BONUSU AL"); then
      log "araya giren pencere kapatıldı → $xy"; a 10 shell input tap $xy; sleep 2
    fi
    sleep 3
  done
  cp "$OUT/ui/son.xml" "$OUT/ui/bulunamadi_$(echo "$1" | tr ' /' '__').xml" 2>/dev/null
  log "BULUNAMADI: $* (önde: $(onde))"; return 1
}

dismiss(){ # açılış pencerelerini kapat (ödül, öğretici, izinler)
  for _ in 1 2 3 4; do
    dump
    if xy=$(python3 "$HERE/ui_find.py" "$OUT/ui/son.xml" "BONUSU AL" "SONRA" "Wait" "Got it" "Anladım" "KAPAT" "ŞİMDİ DEĞİL" "ATLA" "TAMAM" "Allow" "İzin ver" "Don't allow" "İzin verme"); then
      log "pencere kapatıldı → $xy"; a 10 shell input tap $xy; sleep 2
    else
      return 0
    fi
  done
}

# Önde hangi pencere var? (oyun arkaya düştüyse kaydı kalsın)
onde(){ a 15 shell dumpsys window | grep -m1 mCurrentFocus | tr -d '\r' | sed 's/^ *//'; }
one_getir(){ # oyun arkadaysa nedenini yazar, öne getirir; önde ise 1 döner
  local f; f=$(onde)
  case "$f" in *"$APP"*) return 1;; esac
  log "UYARI: oyun önde değil → ${f:-bilinmiyor}"
  a 10 shell dumpsys activity exit-info $APP 2>/dev/null | grep -m3 -E "reason=|description=" | tee -a "$OUT/tur_kaydi.txt"
  a 20 shell am start -n $APP/.MainActivity >/dev/null; sleep 12; return 0
}

alive(){ [ -n "$(a 10 shell pidof $APP | tr -d '\r')" ]; }
# Ekran listesine işaret: ilgili ekran gerçekten açıldı ve görüntüsü alındı.
mark(){ echo "$1" >> "$OUT/.isaret"; }
: > "$OUT/.isaret"

log "emülatör açılışı bekleniyor"
if ! wait_boot; then log "KAPI: emülatör açılmadı"; echo "FAIL boot" > "$OUT/kapi.txt"; exit 1; fi
a 10 shell wm dismiss-keyguard
a 10 shell input keyevent 82
a 10 shell settings put system accelerometer_rotation 0
a 10 shell settings put system user_rotation 1
a 10 shell svc power stayon true
a 10 shell settings put secure immersive_mode_confirmations confirmed
# Flutter bu ayarı "animasyonları kapat" olarak okur; uiautomator boşta kalabilsin.
a 10 shell settings put global window_animation_scale 0
a 10 shell settings put global transition_animation_scale 0
a 10 shell settings put global animator_duration_scale 0
a 10 logcat -c
( adb logcat -v time > "$OUT/logcat.txt" 2>&1 & echo $! > "$OUT/.logcat.pid" )

rec(){ adb shell screenrecord --bit-rate 1500000 --time-limit 120 "/sdcard/tur_$1.mp4" 2>>"$OUT/adb_hata.txt" & echo $! > "$OUT/.rec.pid"; }
rec 1
# Yavaş yazılım GPU'sunda Android'in kendi başlatıcısı (Pixel Launcher) "yanıt
# vermiyor" penceresi açıp turu kilitliyor: test süresince kapat, hata pencerelerini gizle.
a 10 shell settings put global hide_error_dialogs 1
a 10 shell settings put global anr_show_background 0
a 15 shell pm disable-user --user 0 com.google.android.apps.nexuslauncher >/dev/null
a 15 shell am force-stop com.google.android.apps.nexuslauncher
# Android'in sistem izin pencereleri (bildirim vb.) turu kilitlemesin: önceden ver.
a 10 shell pm grant $APP android.permission.POST_NOTIFICATIONS
a 10 shell pm grant $APP android.permission.RECORD_AUDIO
# Teşhis: emülatör kapanırsa son sistem kayıtları elde kalsın (uyarı/hata ve üstü).
adb logcat -c >/dev/null 2>&1 || true
( adb logcat -v time '*:W' > "$OUT/logcat.txt" 2>&1 & )
log "uygulama başlatılıyor"
# Emülatörün yazılım GPU'sunda Impeller çok yavaş: test için Skia ile aç
# (yalnız bu turda; telefondaki uygulama varsayılan çiziciyi kullanır).
# Soğuk açılış süresi (madde 15/17 ölçümü; yazılım GPU'lu emülatör = kötümser değer).
a 40 shell am start -W -n $APP/.MainActivity --ez enable-impeller false > "$OUT/acilis_suresi.txt" 2>&1 || a 20 shell monkey -p $APP -c android.intent.category.LAUNCHER 1 >/dev/null
grep -E "TotalTime|WaitTime" "$OUT/acilis_suresi.txt" | tee -a "$OUT/olcum.txt" || true
# 1) Açılış (splash) — yükleme sürerken
sleep 1; shot acilis_splash_1
shot acilis_splash_2
shot acilis_splash_3
seen "GÜVENLİ BAĞLANTI" "başlatılıyor" "eşitleniyor" && { shot acilis_splash; mark acilis_splash; }
alive && log "uygulama çalışıyor" || log "UYARI: uygulama süreci yok"
sleep 10
# 2) Giriş ekranı (temiz kurulumda gelir) — pencere kapatmadan önce
if seen "Misafir olarak oyna" "Masan hazır"; then shot giris; mark giris; fi

# Oturum açıksa lobi doğrudan gelir; yedek koordinata dokunmak lobideki bir karta basardı.
if seen "Ana Sayfa" "Oda Bul"; then log "oturum açık: lobi görünüyor, misafir girişi atlandı"
elif ! tap "Misafir olarak oyna" "MİSAFİR OYNA" "Misafir"; then
  if seen "Ana Sayfa" "Oda Bul"; then
    log "lobi açıldı, misafir girişi gerekmedi"
  else
    log "dokun (yer): Misafir olarak oyna → 1870 760"; a 10 shell input tap 1870 760
  fi
fi
sleep 25
# Emülatörde oyunun önüne sistem penceresi geçerse dokunuş boşa gider: öne al, bir kez daha dene.
if one_getir && seen "Misafir olarak oyna"; then tap "Misafir olarak oyna"; sleep 25; fi
dismiss; sleep 3; dismiss
# 3) Ana lobi
shot ana_lobi; seen "Ana Sayfa" "Oda Bul" && { HOME_OK=1; mark ana_lobi; }
if [ "${OKEYX_NETWORK_ONLY:-0}" != "1" ]; then
a 10 shell wm size 1080x1440; sleep 6; shot lobi_tablet_4x3; a 10 shell wm size reset; sleep 6
dismiss >/dev/null

# 4) Masa kurma (bot doldurma + otomatik başlat seçenekleri)
if tap "Oda Kur"; then
  sleep 4; shot masa_kur_tur; mark masa_kur
  tap "Botla doldur" >/dev/null && sleep 1
  shot masa_kur_botlu
  a 10 shell input keyevent 4; sleep 2
fi
# 5) Oda bulma
tap "Oda Bul" && { sleep 6; shot oda_bul; mark oda_bul; }
tap "Ana Sayfa" >/dev/null; sleep 3

# 16) Profil + Şans Salonu yolu
if tap "Profilim"; then sleep 4; shot profil; mark profil; fi
# Şans Salonu (Profilim kısayolu) → günlük jeton → slot, kazı kazan, taş tahmin
if tap "ŞANS SALONU" "Şanslı Taşlar"; then
  sleep 4; shot sans_salonu
  tap "GÜNLÜK HAK" >/dev/null && sleep 3
  # 10-12) Slot: ana ekran, oynanış, kazanç (kazanç gelene kadar en çok 12 çevirme)
  if tap "ŞANSLI TAŞLAR"; then
    sleep 5; shot slot_ana; mark slot_ana
    WIN=0
    for i in $(seq 1 12); do
      tap "ÇEVİR" >/dev/null || break
      sleep 1; [ "$i" = 1 ] && { shot slot_oynanis; mark slot_oynanis; }
      sleep 5
      if seen "• ×" "HAVUZ!"; then WIN=1; shot slot_kazanc; mark slot_kazanc; break; fi
    done
    [ "$WIN" = 0 ] && { shot slot_sonuc_kazancsiz; log "UYARI: 12 çevirmede kazanç çıkmadı"; }
    alive && log "slot sonrası uygulama çalışıyor" || log "UYARI: slot sonrası uygulama süreci yok"
    a 10 shell input keyevent 4; sleep 3
  fi
  # 13) Kazı Kazan: kart al, hepsini aç
  if tap "KAZI KAZAN"; then
    sleep 4; shot kazi_kazan; mark kazi_kazan
    tap "KART AL" >/dev/null && { sleep 4; shot kazi_kart; tap "HEPSİNİ AÇ" >/dev/null && { sleep 2; shot kazi_sonuc; }; }
    tap "Geçmiş" >/dev/null && { sleep 2; shot kazi_gecmis; a 10 shell input keyevent 4; sleep 2; }
    a 10 shell input keyevent 4; sleep 3
  fi
  # 14) Taş Tahmin: kırmızı tahmini
  if tap "TAŞ TAHMİN"; then
    sleep 4; shot tas_tahmin; mark tas_tahmin
    tap "KIRMIZI" >/dev/null && { sleep 4; shot tas_tahmin_sonuc; }
    tap "Kurallar" >/dev/null && { sleep 2; shot tas_tahmin_kurallar; a 10 shell input keyevent 4; sleep 2; }
    a 10 shell input keyevent 4; sleep 3
  fi
fi
tap "Ana Sayfa" >/dev/null; sleep 4; dismiss >/dev/null

# 15) Eğlence Köyü
if tap "Eğlence" "KÖY"; then
  sleep 5; shot eglence_koyu; mark eglence_koyu
  if tap "KEDİ SAHİPLEN"; then sleep 2; tap "SAHİPLEN" >/dev/null; sleep 4; fi
  tap "BESLE" >/dev/null && { sleep 2; shot koy_dost; }
  tap "ÇİFTLİK" >/dev/null && { sleep 4; shot koy_ciftlik; }
  a 10 shell input keyevent 4; sleep 3
fi
# 17) VIP / Elite
tap "VIP" && { sleep 5; shot vip_elite; mark vip_elite; }
tap "Okey Pass" && { sleep 5; shot okey_pass; mark okey_pass; }
# 18-19) Market ve Envanter
tap "Market" && { sleep 5; shot market; mark market; }
tap "ENVANTER" && { sleep 4; shot envanter; mark envanter; }
# 20) Arkadaşlar
tap "Arkadaşlar" && { sleep 5; shot arkadaslar; mark arkadaslar; }
tap "ENGELLENENLER" >/dev/null && { sleep 4; shot engellenenler; a 10 shell input keyevent 4; sleep 2; }
# 21) Mesajlar
tap "MESAJLAR" "Mesaj" && { sleep 4; shot mesajlar; mark mesajlar; a 10 shell input keyevent 4; sleep 3; }
tap "Ana Sayfa" >/dev/null; sleep 3
# 22) Kulüp
tap "Kulüp" && { sleep 5; shot kulup; mark kulup; }
tap "Ana Sayfa" >/dev/null; sleep 3
# 23-24) Görevler ve Etkinlikler (lobideki yan menüden)
tap "Görevler" && { sleep 5; shot gorevler; seen "Görevler ve Etkinlikler" && mark gorevler; }
tap "Ana Sayfa" >/dev/null; sleep 3
if tap "Etkinlik"; then sleep 4; a 10 shell input swipe 1200 900 1200 300 600; sleep 3; shot etkinlikler; mark etkinlikler; fi
tap "Ana Sayfa" >/dev/null; sleep 3
# 26) Bildirimler
tap "Bildirimler" && { sleep 3; shot bildirimler; mark bildirimler; a 10 shell input keyevent 4; sleep 2; }
# 25) Ayarlar + 27) Şikâyet ve destek + sistem ekranları (önizleme menüsü)
if tap "Ayarlar"; then
  sleep 4; shot ayarlar; mark ayarlar
  a 10 shell input swipe 480 900 480 300 500; sleep 2
  if tap "Destek ve yasal"; then
    sleep 3; shot ayarlar_destek
    if tap "DESTEK / İADE TALEBİ"; then sleep 4; shot sikayet_destek; mark sikayet_destek; a 10 shell input keyevent 4; sleep 3; fi
    a 10 shell input swipe 1400 900 1400 200 600; sleep 2
    for k in "bakımdayız:bakim" "Yeni sürüm hazır:guncelleme" "Bağlantı kurulamadı:baglanti_hatasi" "Oturum süresi doldu:oturum_suresi" "Yeniden bağlanıyor:yeniden_baglanma"; do
      if tap "${k%%:*}"; then sleep 3; shot "sistem_${k##*:}"; tap "KAPAT" >/dev/null || a 10 shell input keyevent 4; sleep 2; fi
    done
  fi
  a 10 shell input keyevent 4; sleep 3
fi
dismiss >/dev/null

# 9) Klasik Okey masası (antrenman: botlarla hemen başlar)
if tap "Klasik Okey oyna"; then
  sleep 3; shot mod_klasik
  if tap "ANTRENMAN"; then sleep 14; dismiss >/dev/null; shot klasik_masa; mark klasik_masa; sleep 6; shot klasik_masa_2
    a 10 shell input keyevent 4; sleep 2; tap "AYRIL" >/dev/null; sleep 6; dismiss >/dev/null
  else tap "Kapat" >/dev/null || a 10 shell input keyevent 4; sleep 2; fi
fi
tap "Ana Sayfa" >/dev/null; sleep 3

fi

# İlk kayıt 175 sn ile sınırlı; oyun kısmı için yenisini başlat.
kill "$(cat "$OUT/.rec.pid")" 2>/dev/null; sleep 3
rec 2
# 6-8) Oda bekleme → hazır durumu → 101 masası (masa kur, botla doldur, başlat)
if tap "Oda Kur"; then
  sleep 3
  shot masa_kur; mark masa_kur
  tap "101 Okey" >/dev/null && sleep 1
  tap "Botla doldur" >/dev/null && sleep 1
  if tap "Masayı kur"; then
    TABLE_OK=1; sleep 7; dismiss >/dev/null; shot oda_bekleme; mark oda_bekleme
    sleep 8; shot hazir_durumu
    if seen "OYUNU BAŞLAT"; then ROOM_OK=1; mark hazir_durumu; fi
    tap "OYUNU BAŞLAT" >/dev/null && sleep 8
    for _ in $(seq 1 10); do
      if seen "Sunucuya gidiş-dönüş:"; then
        WS_OK=1; mark websocket_ping
        log "oyun WebSocket ping yanıtı alındı"
        break
      fi
      sleep 2
    done
  fi
fi
if [ "$TABLE_OK" = 0 ]; then tap "Oda Bul" >/dev/null; sleep 3; tap "HIZLI OYNA" "OYNA" && { TABLE_OK=1; sleep 8; shot oda_bekleme_hizli; }; fi
dismiss >/dev/null; shot masa_101; mark masa_101
# Masada kare ölçümü (madde 16/17): 18 sn oyun akışı boyunca çizilen kareler.
a 10 shell dumpsys gfxinfo $APP reset >/dev/null
for i in 1 2 3; do sleep 6; dismiss >/dev/null; shot "masa_101_$i"; done
a 15 shell dumpsys gfxinfo $APP > "$OUT/gfxinfo_masa.txt" 2>/dev/null || true
{ echo "masa_kare_olcumu:"; grep -E "Total frames rendered|Janky frames|50th percentile|90th percentile|95th percentile|99th percentile" "$OUT/gfxinfo_masa.txt" | head -6; } | tee -a "$OUT/olcum.txt" || true
# Farklı ekran boyutlarında masa düzeni (madde 35): küçük telefon, geniş telefon, tablet.
for sz in "720x1520:280:kucuk_telefon" "1080x2400:420:genis_telefon" "1600x2560:320:tablet"; do
  IFS=: read -r wh dpi ad <<< "$sz"
  a 10 shell wm size "$wh"; a 10 shell wm density "$dpi"; sleep 6; dismiss >/dev/null; shot "masa_ekran_$ad"
done
a 10 shell wm size reset; a 10 shell wm density reset; sleep 6
# Arka plandan dönüş (madde 36/42): ana ekrana çık, bekle, uygulamaya dön; masa canlı mı?
for bekle in 10 60; do
  a 10 shell input keyevent 3; sleep "$bekle"
  a 20 shell am start -n $APP/.MainActivity >/dev/null; sleep 8
  shot "masa_donus_${bekle}sn"
  CANLI=0
  for _ in 1 2 3 4 5; do if seen "Sunucuya gidiş-dönüş:" "CANLI"; then CANLI=1; break; fi; sleep 2; done
  echo "arka_plan_donus_${bekle}sn: masa_canli=$CANLI" | tee -a "$OUT/olcum.txt"
  # Teşhis: dönüşte ekranda görünen ilk yazılar (masada mıyız, lobide mi, uyarı mı?)
  python3 -c "
import sys,xml.etree.ElementTree as ET
try:
  r=ET.parse(sys.argv[1]).getroot()
except Exception:
  print('  ekran_dokumu_yok'); sys.exit(0)
seen=[]
for n in r.iter('node'):
  t=((n.get('content-desc') or '')+' '+(n.get('text') or '')).strip().replace(chr(10),' ')
  if t and t not in seen: seen.append(t[:70])
print('  ekranda: '+' | '.join(seen[:14]))
" "$OUT/ui/son.xml" | tee -a "$OUT/olcum.txt"
done
tap "Oyun menüsü" "Menü" >/dev/null && { sleep 2; shot oyun_menusu; a 10 shell input keyevent 4; sleep 2; }
for i in 4 5 6; do sleep 8; shot "masa_101_$i"; done
sleep 40
kill "$(cat "$OUT/.rec.pid")" 2>/dev/null; sleep 3
shot son
ALIVE_END=0; alive && ALIVE_END=1
for k in 1 2; do a 60 pull "/sdcard/tur_$k.mp4" "$OUT/tur_$k.mp4" >/dev/null && log "kayıt alındı: tur_$k.mp4"; done
kill "$(cat "$OUT/.logcat.pid")" 2>/dev/null; sleep 1
grep -E "OKEYX_|FlutterError|Exception|I/flutter|E/flutter|AndroidRuntime|ANR in" "$OUT/logcat.txt" | head -400 > "$OUT/hatalar.txt" || true

# 27 ekranlık liste: hangisi gerçekten görüldü
{
  for k in acilis_splash giris ana_lobi masa_kur oda_bul oda_bekleme hazir_durumu masa_101 klasik_masa slot_ana slot_oynanis slot_kazanc kazi_kazan tas_tahmin eglence_koyu profil vip_elite okey_pass market envanter arkadaslar mesajlar kulup gorevler etkinlikler ayarlar bildirimler sikayet_destek; do
    if grep -qx "$k" "$OUT/.isaret" 2>/dev/null; then echo "VAR  $k"; else echo "YOK  $k"; fi
  done
} > "$OUT/ekran_listesi.txt"
cat "$OUT/ekran_listesi.txt" | tee -a "$OUT/tur_kaydi.txt"

# ───────── Yayın kapısı ─────────
CRASH=0
grep -A4 "FATAL EXCEPTION" "$OUT/logcat.txt" | grep -q "$APP" && CRASH=1
grep -q "ANR in $APP" "$OUT/logcat.txt" && CRASH=1
FLUTTER_ERR=$(grep -cE "E/flutter.*Unhandled Exception" "$OUT/logcat.txt" || true)
{
  echo "boot: OK"
  echo "ekran_goruntusu: $GOOD/$N (en az 6)"
  echo "ana_sayfa: $HOME_OK"
  echo "oda_kuruldu: $ROOM_OK"
  echo "oyun_masasi: $TABLE_OK"
  echo "websocket_ping: $WS_OK"
  echo "uygulama_sonda_acik: $ALIVE_END"
  echo "cokme_anr: $CRASH"
  echo "flutter_yakalanmamis_hata: $FLUTTER_ERR (bilgi)"
} > "$OUT/kapi.txt"
cat "$OUT/kapi.txt" | tee -a "$OUT/tur_kaydi.txt"
# Çökme varsa nedenini iş kaydına yaz (yapıt indirilemese de görülsün).
grep -A25 "FATAL EXCEPTION" "$OUT/logcat.txt" | grep -B2 -A22 "$APP" | head -40
grep -E "E/flutter|F/libc|ANR in" "$OUT/logcat.txt" | head -20
tail -15 "$OUT/adb_hata.txt" 2>/dev/null
if [ "$GOOD" -ge 6 ] && [ "$HOME_OK" = 1 ] && [ "$ROOM_OK" = 1 ] && [ "$TABLE_OK" = 1 ] && [ "$WS_OK" = 1 ] && [ "$ALIVE_END" = 1 ] && [ "$CRASH" = 0 ]; then
  echo "SONUC: GECTI" | tee -a "$OUT/kapi.txt"; log "tur bitti: kapı geçti"; exit 0
fi
echo "SONUC: KALDI" | tee -a "$OUT/kapi.txt"; log "tur bitti: KAPI KALDI"; exit 1
