#!/usr/bin/env bash
# OKEYX gerçek ekran turu + YAYIN KAPISI.
# Emülatörde uygulamayı açar, misafir girer, ana sayfa → Masalar → Masa kur →
# Hızlı oyna → oyun masası yolunu gezer; her adımda gerçek ekran görüntüsü alır.
# Sonunda kapı denetimi yapar ve geçmezse 1 ile çıkar (yayın yapılmaz):
#   • emülatör açıldı • uygulama çalışıyor ve çökmedi (FATAL/ANR yok)
#   • en az 6 gerçek (boş olmayan) ekran görüntüsü
#   • misafir girişten ana sayfaya ulaşıldı • oyun masasına girildi
set -u
APP=com.senshilabs.okeyx_mobile
OUT=${OUT:-tour_out}
HERE=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$OUT/ekran" "$OUT/ui"
: > "$OUT/adb_hata.txt"
N=0; GOOD=0; HOME_OK=0; TABLE_OK=0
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
  log "BULUNAMADI: $*"; return 1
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

alive(){ [ -n "$(a 10 shell pidof $APP | tr -d '\r')" ]; }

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

rec(){ adb shell screenrecord --bit-rate 6000000 --time-limit 175 "/sdcard/tur_$1.mp4" 2>>"$OUT/adb_hata.txt" & echo $! > "$OUT/.rec.pid"; }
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
log "uygulama başlatılıyor"
# Emülatörün yazılım GPU'sunda Impeller çok yavaş: test için Skia ile aç
# (yalnız bu turda; telefondaki uygulama varsayılan çiziciyi kullanır).
a 40 shell am start -W -n $APP/.MainActivity --ez enable-impeller false >/dev/null || a 20 shell monkey -p $APP -c android.intent.category.LAUNCHER 1 >/dev/null
sleep 15; shot acilis
alive && log "uygulama çalışıyor" || log "UYARI: uygulama süreci yok"
sleep 8; dismiss; shot giris

# Oturum açıksa lobi doğrudan gelir; yedek koordinata dokunmak lobideki bir karta basardı.
if seen "Ana Sayfa" "Oda Bul"; then log "oturum açık: lobi görünüyor, misafir girişi atlandı"
elif ! tap "MİSAFİR OYNA" "MISAFIR" "Misafir"; then
  # Arama sürerken lobi açılmış olabilir (oturum kendiliğinden geri geldi):
  # o zaman yedek dokunuş lobideki bir karta basardı, yapılmaz.
  if seen "Ana Sayfa" "Oda Bul"; then
    log "lobi açıldı, misafir girişi gerekmedi"
  else
    # Ekran dökümü alınamazsa giriş düğmesinin bilinen yeri (yatay 2400x1080).
    log "dokun (yer): MİSAFİR OYNA → 1830 605"; a 10 shell input tap 1830 605
  fi
fi
sleep 25
dismiss; sleep 3; dismiss; shot ana_sayfa
seen "Ana Sayfa" "Oda Bul" && HOME_OK=1
sleep 4; dismiss; shot ana_sayfa_2
# Günlük Şans Çarkı'nı gerçekten çevir (çökme olursa kapı FATAL/ANR ile yakalar).
# Ödül penceresi boş bir yere (üst çubuğun ortası) dokunarak kapatılır; geri tuşu ve
# genel "pencere kapat" taraması kullanılmaz (arkadaki OYNA düğmesine basabiliyordu).
if tap "ÇEVİR"; then sleep 2; shot cark_donuyor; sleep 7; shot cark_odul; alive && log "çark sonrası uygulama çalışıyor" || log "UYARI: çark sonrası uygulama süreci yok"; a 10 shell input tap 900 60; sleep 3; shot cark_sonrasi; fi
dismiss >/dev/null; sleep 2; shot lobi
# 20.11.23: tablet oranı (4:3) — aynı cihazda ekran boyutu geçici değiştirilir.
a 10 shell wm size 1080x1440; sleep 6; shot lobi_tablet; a 10 shell wm size reset; sleep 6; shot lobi_telefon
# Oyun kartları → mod seçim penceresi
if tap "101 Okey oyna"; then sleep 2; shot mod_101; tap "Kapat" >/dev/null || a 10 shell input keyevent 4; sleep 2; fi
if tap "Klasik Okey oyna"; then sleep 2; shot mod_klasik; tap "Kapat" >/dev/null || a 10 shell input keyevent 4; sleep 2; fi
# Profilim (eski ana sayfa içeriği)
if tap "Profilim"; then sleep 3; shot profilim; tap "Ana Sayfa" >/dev/null; sleep 3; fi
# Yeni ekranlar (kapıyı etkilemez, yalnız görüntü): Eğlence Köyü
# Köy: kedi sahiplen → oda → besle (mama animasyonu) → çiftlik sahnesi.
if tap "Eğlence" "KÖY"; then
  sleep 5; shot eglence_koyu
  if tap "KEDİ SAHİPLEN"; then sleep 2; tap "SAHİPLEN" >/dev/null; sleep 4; fi
  shot dost_odasi
  tap "BESLE" >/dev/null && { sleep 1; shot dost_besleme; sleep 3; }
  tap "ÇİFTLİK" >/dev/null && { sleep 4; shot ciftlik; }
  alive && log "köy sonrası uygulama çalışıyor" || log "UYARI: köy sonrası uygulama süreci yok"
  a 10 shell input keyevent 4; sleep 3
fi

# Lobi kartından doğrudan slot: aç, bir kez çevir (kapıyı etkilemez, yalnız görüntü)
if tap "Slot"; then
  sleep 5; shot slot
  tap "ÇEVİR" >/dev/null && { sleep 1; shot slot_donuyor; sleep 4; shot slot_sonuc; }
  alive && log "slot sonrası uygulama çalışıyor" || log "UYARI: slot sonrası uygulama süreci yok"
  a 10 shell input keyevent 4; sleep 3
fi
if tap "Kazı"; then
  sleep 4; shot kazi_kazan
  alive && log "kazı kazan sonrası uygulama çalışıyor" || log "UYARI: kazı kazan sonrası uygulama süreci yok"
  a 10 shell input keyevent 4; sleep 3
fi
if tap "Özel"; then sleep 5; shot ozel_masalar; fi
tap "Oda Bul" && { HOME_OK=1; sleep 6; }; shot masalar
if tap "MASA KUR"; then
  sleep 4; shot masa_kur_1
  tap "DEVAM ET" && sleep 3; shot masa_kur_2
  tap "GELİŞMİŞ AYARLAR" && sleep 2; shot masa_kur_gelismis
  tap "VAZGEÇ" "GERİ" >/dev/null; sleep 2
  tap "VAZGEÇ" >/dev/null; sleep 2
fi
tap "Arkadaşlar" >/dev/null && { sleep 4; shot arkadaslar; }
tap "Market" >/dev/null && { sleep 5; shot market; }
tap "Oda Bul" >/dev/null && sleep 4

# İlk kayıt 175 sn ile sınırlı; oyun kısmı için yenisini başlat.
kill "$(cat "$OUT/.rec.pid")" 2>/dev/null; sleep 3
rec 2
tap "HIZLI OYNA" "OYNA" && { TABLE_OK=1; sleep 6; }; dismiss; shot bekleme_odasi
for i in 1 2 3 4; do sleep 5; dismiss >/dev/null; shot "masa_$i"; done
for i in 5 6 7 8 9 10; do sleep 8; shot "masa_$i"; done
sleep 60
kill "$(cat "$OUT/.rec.pid")" 2>/dev/null; sleep 3
shot son
ALIVE_END=0; alive && ALIVE_END=1
for k in 1 2; do a 60 pull "/sdcard/tur_$k.mp4" "$OUT/tur_$k.mp4" >/dev/null && log "kayıt alındı: tur_$k.mp4"; done
kill "$(cat "$OUT/.logcat.pid")" 2>/dev/null; sleep 1
grep -E "OKEYX_|FlutterError|Exception|I/flutter|E/flutter|AndroidRuntime|ANR in" "$OUT/logcat.txt" | head -400 > "$OUT/hatalar.txt" || true

# ───────── Yayın kapısı ─────────
CRASH=0
grep -A4 "FATAL EXCEPTION" "$OUT/logcat.txt" | grep -q "$APP" && CRASH=1
grep -q "ANR in $APP" "$OUT/logcat.txt" && CRASH=1
FLUTTER_ERR=$(grep -cE "E/flutter.*Unhandled Exception" "$OUT/logcat.txt" || true)
{
  echo "boot: OK"
  echo "ekran_goruntusu: $GOOD/$N (en az 6)"
  echo "ana_sayfa: $HOME_OK"
  echo "oyun_masasi: $TABLE_OK"
  echo "uygulama_sonda_acik: $ALIVE_END"
  echo "cokme_anr: $CRASH"
  echo "flutter_yakalanmamis_hata: $FLUTTER_ERR (bilgi)"
} > "$OUT/kapi.txt"
cat "$OUT/kapi.txt" | tee -a "$OUT/tur_kaydi.txt"
# Çökme varsa nedenini iş kaydına yaz (yapıt indirilemese de görülsün).
grep -A25 "FATAL EXCEPTION" "$OUT/logcat.txt" | grep -B2 -A22 "$APP" | head -40
grep -E "E/flutter|F/libc|ANR in" "$OUT/logcat.txt" | head -20
tail -15 "$OUT/adb_hata.txt" 2>/dev/null
if [ "$GOOD" -ge 6 ] && [ "$HOME_OK" = 1 ] && [ "$TABLE_OK" = 1 ] && [ "$ALIVE_END" = 1 ] && [ "$CRASH" = 0 ]; then
  echo "SONUC: GECTI" | tee -a "$OUT/kapi.txt"; log "tur bitti: kapı geçti"; exit 0
fi
echo "SONUC: KALDI" | tee -a "$OUT/kapi.txt"; log "tur bitti: KAPI KALDI"; exit 1
