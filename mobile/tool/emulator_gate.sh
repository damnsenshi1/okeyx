#!/usr/bin/env bash
set -euo pipefail

WORKSPACE=${GITHUB_WORKSPACE:-$(pwd)}
cd "$WORKSPACE"

if [[ "${1:-}" == "--archive-first-attempt" ]]; then
  mkdir -p tour_out/deneme1
  for path in ekran ui tur_kaydi.txt kapi.txt adb_hata.txt cpu.txt .isaret \
    .logcat.pid logcat.txt .rec.pid tur_1.mp4 tur_2.mp4 hatalar.txt ekran_listesi.txt olcum.txt gfxinfo_masa.txt acilis_suresi.txt; do
    if [[ -e "tour_out/$path" ]]; then
      mv "tour_out/$path" tour_out/deneme1/
    fi
  done
fi

adb wait-for-device

READY=0
for _ in $(seq 1 60); do
  adb shell uiautomator dump /sdcard/boot-ui.xml >/dev/null 2>&1 || true
  BOOT_UI="$(adb shell cat /sdcard/boot-ui.xml 2>/dev/null || true)"
  if [[ -n "$BOOT_UI" ]] && ! printf '%s' "$BOOT_UI" | grep -qi "Pixel is starting"; then
    READY=1
    echo "Android arayüzü hazır"
    break
  fi
  sleep 5
done

if [[ "$READY" != "1" ]]; then
  echo "Android ilk açılış ekranı 5 dakika içinde kapanmadı"
  exit 1
fi

adb shell input keyevent 82 || true
sleep 10

if [[ -s mobile/build/upgrade-test/okeyx.apk ]]; then
  adb install -r mobile/build/upgrade-test/okeyx.apk
fi
adb install -r mobile/build/app/outputs/flutter-apk/app-release.apk

OKEYX_NETWORK_ONLY=1 OUT="$WORKSPACE/tour_out" bash mobile/tool/screen_tour.sh
RC=$?
# Teşhis: ekran görüntülerini ve uygulama kayıtlarını iş kaydına yaz (yapıt indirilemeyen ortam için).
O="$WORKSPACE/tour_out"
grep -E "flutter|OKEYX|okeyx|FATAL|AndroidRuntime" "$O/logcat.txt" 2>/dev/null | tail -60 | sed 's/^/TESHIS_LOG /'
n=0
for f in $(ls "$O"/ekran/*.png 2>/dev/null | head -8); do
  ffmpeg -nostdin -loglevel error -y -i "$f" -vf scale=520:-1 -q:v 8 "/tmp/k$n.jpg" && base64 -w 3000 "/tmp/k$n.jpg" | sed "s/^/OKXSHOT $n_$(basename "$f" .png) /"
  n=$((n+1))
done
exit $RC
