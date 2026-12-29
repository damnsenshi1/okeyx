# OKEYX görsel listesi (20.11.23 tasarım sistemi)

Bu klasördeki dosyaları AYNI ADLA değiştirmek yeterlidir; kod değişmez.
Yollar `lib/design/okx_assets.dart` içinde tek yerde tanımlıdır. Eksik dosya
için uygulama çizimli yer tutucu gösterir.

Biçim: WebP, şeffaf arka plan (arka planlar hariç), yazısız.

| Dosya | Ne | Önerilen boyut |
|---|---|---|
| lobby/background.webp | İstanbul Boğaz gün batımı, karakter ve arayüz YOK | 2400×1080 |
| lobby/character.webp | OkeyX karakteri, elinde okey taşı, yanında çay, şeffaf | 900×1500 |
| backgrounds/screen.webp | Alt ekranlar için koyu lacivert, sade arka plan | 1600×720 |
| backgrounds/auth.webp | Giriş ekranı arka planı | 2400×1080 |
| cards/mode_101.webp | 101 Okey kartı (yazı ve OYNA düğmesi resimde) | 600×640 |
| cards/mode_klasik.webp | Klasik Okey kartı | 600×640 |
| cards/slot.webp | 777 slot makinesi, şeffaf | 512×400 |
| cards/scratch.webp | Yoncalı altın kazı kazan kartı, şeffaf | 512×512 |
| cards/village.webp | Köşklü küçük ada/köy, şeffaf | 512×440 |
| cards/private_tables.webp | Altın taç, şeffaf | 512×440 |
| ui/level_badge.webp | Mor seviye rozeti (sayı kod ile yazılır; resimde sayı olmamalı) | 256×256 |
| ui/vip_badge.webp | VIP kanatlı rozet | 256×200 |
| icons/<ad>.webp | 3D altın ikon, şeffaf, 192×192 | 192×192 |

İkon adları: ranking, vip, tasks, events, club, create_room, find_room, home,
friends, messages, market, gift, wheel, bell, settings, coin, gem, chat,
profile, live, support, radio, spectate, back, close, play, lock, trophy,
league, history.

Şu an eksik olanlar yer tutucuyla çalışır: chat, profile, live, support, radio,
spectate, back, close, play, lock, trophy, league, history, backgrounds/auth.

Not: Gönderilen setler 1672×941 boyutundaydı; parçalar oradan kesildi.
Daha net sonuç için tek tek ve yüksek çözünürlükte üretilmiş dosyalar
gönderilirse aynı adla değiştirilir. Seviye rozetinde sayı resme gömülü
olduğundan üzerine gerçek seviye yazılır; sayısız sürümü daha iyi olur.

## Royal Night (20.12) eklemeleri

Kaynak: kullanıcının ChatGPT ile ürettiği 8×8 varlık sayfası ve Royal Night
referans görseli. Parçalar renk anahtarıyla (arka plan #150222) ayrıldı,
kenar renkleri arındırıldı. Hepsi ~120–165 px; daha net sürümler aynı adla
konabilir (önerilen 384×384, şeffaf).

| Klasör | Dosyalar |
|---|---|
| cards/ | sq_101, sq_klasik, sq_vip, sq_slot, sq_scratch, sq_village, sq_private, tile_guess, slot_tile, village_tile |
| slot/ | machine_empty (makara penceresi boş makine) |
| scratch/ | ticket (3×3 kazıma alanlı bilet) |
| table/ | preview (masa önizleme), table_icon, rack (boş ıstaka) |
| frames/ | gold, silver, purple, fire (ortası şeffaf avatar çerçeveleri) |
| ui/ | logo_royal, ribbon, level_badge (sayısız), vip_badge (yazısız), star, laurel, trophy, chest, chest_open, coins_pile, gems_pile, gift, wheel, rank_bronze/silver/gold/purple/diamond |
| icons/ | chat, profile, live, support, radio, spectate, back, close, play, lock, trophy, league, history, invite, sound, music, language, privacy, help, info, report, block, edit, emoji, sticker, tournament, achievement, logout, bot, search, gear |

Hâlâ tek başına yüksek çözünürlükte üretilmesi iyi olanlar: lobi manzarası
(2400×1080), karakter (dikey, şeffaf), giriş arka planı, slot salonu arka
planı, Eğlence Köyü ana sahnesi.

## VIP ekranı (29.12.2026, sahibin görselleri)

`vip/` altında: `bronze, silver, gold, platinum, diamond, legend` (rakamsız arma, 520×602; seviye numarasını uygulama yazar) ve `salon.webp` (arka plan).

`road/`: VIP, Pass ve Boğaz Kupası'nın 3D parçaları, `tool/render3d/road.py` ile üretilir (kürsü, altın, elmas, kupa bileti, kupa, 24 karelik dönen Pass taşı).
