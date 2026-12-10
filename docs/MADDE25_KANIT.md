# OkeyX 25 madde kanıtı (1.1.9+363)

Backend: `cd backend && python -m pytest -q` → **479 passed**, ardından `tests/test_madde25_kanit.py` → **11 passed**. Toplam yeni kanıtla birlikte kırmızı test kalmadı.

Flutter SDK bu ortamda yok (`flutter` bulunamadı). Aşağıdaki widget testleri gerçek Flutter kurulumunda çalıştırılır; ekran görüntüsü burada üretilemedi.

```bash
cd mobile
flutter test
flutter test test/reward_fx_test.dart test/fee_picker_test.dart test/premium_radio_panel_test.dart test/tile_widget_test.dart test/fun_village_layout_test.dart test/round_end_burst_test.dart
```

| # | Madde | Sonuç | Kanıt |
|---|---|---|---|
| 1 | Ses: hoparlör, oyun sesi kısılır | Kod hazır / cihazda test edilemedi | `voice_chat.dart` medya hattı + `setSpeakerphoneOn` + `GameAudio.setVoiceDucked`. Gerçek Android kulaklık/hoparlör ölçülmedi. |
| 2 | Sabah bildirimi, akşam kesme | Tamamlandı (sunucu) | `test_item2_quiet_hours_block_evening_and_morning_window_is_narrow`, `test_morning_window_blocks_evening`. Telefon push teslimi (FCM cihazı) test edilemedi. |
| 3 | Büyük çark | Kod hazır / ekran görüntüsü yok | `reward_fx.dart` çark tavanı 680, hale genişletildi. `test/reward_fx_test.dart` Flutter'da çalıştırılmalı. |
| 4 | Dostum beklemesiz, seviye ödülü, tavan | Tamamlandı | `test_item4_feed_has_no_wait_and_daily_cap_stays`, `test_item4_cat_level_bonus_once_and_daily_cap_holds`, `test_dog_level_reward_is_paid_once_inside_daily_cap`. |
| 5 | Çiftlik besleme | Kod hazır / ekran görüntüsü yok | Beslemede kırıntı + ikinci `gift_pop`. `test/fun_village_layout_test.dart` Flutter'da. |
| 6 | Sohbet silme | Tamamlandı | `test_item6_chat_delete_routes_are_registered` (`/chat/delete`, `/chat/delete-many`, `/chat/clear`, `/dm/delete`, `/dm/delete-many`). |
| 7 | 5.000.000 masa | Tamamlandı | `test_item7_five_million_entry_is_stored_exactly`, `test_settings_keep_five_million_entry_fee`. |
| 8 | Radyo taşması | Kod hazır / ekran görüntüsü yok | Panel yüksekliği güvenli alana kırpılır. `test/premium_radio_panel_test.dart`. |
| 9 | Yüksek giriş yazısı | Kod hazır / ekran görüntüsü yok | Oda kurma özeti `FittedBox`. `test/fee_picker_test.dart`. |
| 10 | Gösteri sekmesi yok, Eğlence hediyeleri | Tamamlandı (katalog) | `test_item10_fun_gifts_exist_and_gosteri_is_not_a_style`. Zurna, Halay, Tesbih, Kemençe `fun` ve ücretsiz. Animasyon ekran görüntüsü yok. |
| 11 | Kazanma/kaybetme ekranı | Kod hazır / ekran görüntüsü yok | Kazanan adı belirgin, kayıp ayrı renk, bekleme 980/420 ms. `test/round_end_burst_test.dart`. |
| 12 | Eşik altı son taşla açılış | Tamamlandı | `test_last_tile_finish.py`, `test_finish_open_below_threshold_keeps_one_tile_and_does_not_raise_fold`, `test_below_threshold_with_two_tiles_left_is_still_rejected`. |
| 13 | Bitişte "bu taş işler" yok | Tamamlandı | `test_finishing_discard_has_no_useful_warning`. İstemci: `_hand.length <= 1`. |
| 14 | Adil dağıtım | Tamamlandı | `test_item14_deals_are_complete_and_not_stuck_on_one_color` (300), `test_item14_unseeded_deals_cover_colors_without_a_fixed_first_tile`, `test_deal_is_not_seat_biased_across_two_thousand_hands`, `test_deal_gives_no_seat_an_advantage` (3000). SystemRandom, tohum yalnız testte. |
| 15 | Sunucu hızı | Ölçüldü, hız iddiası yok | Yerel 40 oda `< 3 sn` (`test_item15_room_create_and_discard_stay_inside_a_local_budget`). Canlı API/WS/CPU öncesi-sonrası bu ortamda ölçülemedi. `observability.py` rota p50/p95 tutar. |
| 16 | Taş uçuşu | Kod hazır / FPS ölçülmedi | Uçuş 280 ms ve 260 ms. Ağ beklerken UI dondurulmaz (uçuş `onLand` ile ayrı). Cihaz FPS ölçülmedi. |
| 17 | Lobi performansı | Hız iddiası yok | Ek API/sızıntı temizliği ölçülmeden "hızlandı" denmedi. Düşük/orta Android ölçülmedi. |
| 18 | Profil arkadaş düğmesi | Tamamlandı (API) | `test_item18_public_profile_relationship`: none / sent / incoming / friend. Kabul ve ret düğmeleri. Ekran görüntüsü yok. |
| 19 | İstek bildirimi | Tamamlandı (sunucu kuralı) | `test_item19_online_player_gets_in_app_request_but_phone_push_is_skipped`. Gerçek FCM teslimi test edilemedi. |
| 20 | Arkadaş masası | Tamamlandı (sunucu) | `test_item20_friend_table_notifies_once_and_respects_pref`. 20 dk tekilleştirme + `friend_table` tercihi. |
| 21 | Altın 1k/500k/2m/1.5m | Tamamlandı | `test_item21_compact_gold_amounts`, `test_item21_transfer_parses_compact_amounts_and_checks_balance`. Yetersiz bakiyede para gitmez. |
| 22 | İzleyici | Kural tamam, görsel ekran görüntüsü yok | `test_item22_opponent_hands_stay_hidden`, `test_spectator_never_receives_hidden_hands`. |
| 23 | Maskot 16+16 | Kod hazır, fotoğraf değil | `assets/fun/mascots/{cat,dog}_*.webp` 32 dosya. Kullanıcının kedi/köpek fotoğrafı bu işte yoktu; desen tariften çizildi. Gerçek fotoğrafla değiştirilmeli. |
| 24 | Turbo yıldızı | Kod hazır / ekran görüntüsü yok | Yıldız sembolü, taşın üstünde, rakamı örtmez. `test/tile_widget_test.dart`, `test/real_rack_test.dart`. |
| 25 | Tek açan ödülü ve 202 | Tamamlandı | `test_single_opener_turbo_does_not_pay_unopened_second`, `test_unopened_gets_202_when_finish_is_not_single_turn`, `test_last_tile_finish.py` (elden −404 / açmayan 404, `unopened_penalty` 202). |

Canlı yük testi (`backend/tools/load_test.py`) üretim trafik olmadan önceki/sonraki hız farkı iddiası için kullanılmadı.
