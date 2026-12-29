"""Botların sesli sözleri (sahip isteği 29.12.2026). Yalnız oyunda kaydı olan
hazır replikler çalınır; telefonda yeni sürüm gerekmez.

Botun eli hakkında bilgi veren sesler (okey bende, tek taş kaldı, son taş, çift
gidiyorum, gösterge bende, bu elde ben yokum) botlara kapalıdır."""

# Botun durumu -> çalabileceği sesler.
VOICES = {
    'start': ('Bol şans!', 'Selamün aleyküm masa!', 'Çaylar benden, taşlar sizden!'),
    'slow': ('Taşını at da oynayalım!', 'Ağaç olduk be!'),
    'opened': ('Vay be!', 'Eline sağlık!'),
    'finished': ('Eline sağlık!', 'Rövanş istiyorum, hemen!', 'Bu ne şans be! Taşlara para mı verdin?', 'Vay be!'),
    'self_finished': ('Afiyet olsun, masa benim!',),
    'okey_lost': ('Bugün taşlar beni sevmedi…', 'Bu ne şans be! Taşlara para mı verdin?', 'Vay be!'),
    'okey_stole': ('Afiyet olsun, masa benim!', 'Vay be!'),
    'okey_gossip': ('Vay be!', 'Okeyi kim sakladı?'),
    'slip': ('Bugün taşlar beni sevmedi…',),
    'hit': ('Sakin ol şampiyon!', 'Vay be!'),
    'taunt': ('Sakin ol şampiyon!',),
    'hello': ('Hoş geldin, otur bakalım.', 'Selamün aleyküm masa!'),
    'nice': ('Eline sağlık!',),
    'idle': ('Şu taşlarla fal bakılır!', 'Çaylar benden, taşlar sizden!'),
}

# Oyuncunun attığı ses -> botların yazılı karşılığı.
VOICE_REPLIES = {
    'Hadi kardeşim, ağaç olduk!': ('Tamam tamam, atıyorum 😄', 'Kök salmadan yetiştim 😂', 'Geliyorum, sabır!', 'Acele işe şeytan karışır.'),
    'Ağaç olduk be!': ('Meyve verirsen haber et 😂', 'Tamam, hızlanıyoruz.', 'Sulayalım mı seni 😄', 'Az kaldı, bekle.'),
    'Taşını at da oynayalım!': ('Düşünüyorum, acele ettirme 😅', 'Tamam, duyduk seni 😄', 'Sırası gelen atar 🙂', 'Hızlı atan hata yapar 😏'),
    'Okey bende!': ('Bunu herkes duydu 😂', 'Sesli söylenir mi o 😄', 'Blöf kokusu aldım 😏', 'Peki, ona göre oynarız.'),
    'Gösterge bende, alkışlarınızı alayım!': ('Alkış geliyor 👏', 'Şov başladı 😄', 'Güzel başlangıç, bakalım devamı.', 'Erken sevinme 😏'),
    'Bol şans!': ('Sana da bol şans 🍀', 'Sağ ol, lazım olacak 😄', 'Şans değil, ustalık 😏', 'Eyvallah, sana da.'),
    'Son taş!': ('Eyvah, yetişemedik 😅', 'Dur dur, bitirme daha!', 'Heyecan yaptım şimdi 😄', 'O taş gelmez 😏'),
    'Tek taş kaldı!': ('Eyvah, alarm verildi 😂', 'Tek taş da olsa zor 😏', 'Bekle, biz de geliyoruz.', 'Kalbim dayanmaz buna 😅'),
    'Çift gidiyorum!': ('Cesur karar 😄', 'Çift zor iştir, bilirsin.', 'Planı açık etti 😂', 'Görelim bakalım 😏'),
    'Vay be!': ('Ben de şaşırdım 😄', 'Öyle oldu valla.', 'Daha dur, neler olur 😏', 'Masada her şey var 😂'),
    'Eline sağlık!': ('Sağ ol, senin de.', 'Eyvallah 🤝', 'Alışırım bak böyle 😄', 'Teşekkürler, daha bitmedi 😏'),
    'İyi oyundu, eline sağlık kral!': ('Eyvallah, sen de iyiydin 🤝', 'Tacımı takayım o zaman 😂', 'Güzel oyundu, sağ ol.', 'Rövanşta görüşürüz 😏'),
    'Selamün aleyküm masa!': ('Aleyküm selam, hoş geldin 🙂', 'Aleyküm selam, buyur otur.', 'Aleyküm selam, çayı söyledik 😄', 'Aleyküm selam, bol şans 😏'),
    'Hoş geldin, otur bakalım.': ('Hoş bulduk 🙂', 'Oturduk, sandalye rahatmış 😄', 'Hoş bulduk, başlayalım 😏', 'Eyvallah, hoş bulduk.'),
    'Çaylar benden, taşlar sizden!': ('Benimki demli olsun ☕', 'Bu masayı sevdim 😄', 'Şekersiz alayım, sağ ol.', 'Çayı içer, eli de alırım 😏'),
    'Bu taşı atana kahve benden!': ('Orta şekerli olsun ☕', 'Rüşvete girer bu 😂', 'Kahveye taş vermem 😏', 'Teklif güzel, düşüneyim 🙂'),
    'Dur bir dakika, hesap yapıyorum…': ('Hesap makinesi vereyim mi 😂', 'Rahat ol, bekleriz 🙂', 'Karekök mü alıyorsun 😄', 'Hesap tutmaz bizde 😏'),
    'Okeyi kim sakladı?': ('Bana bakma, ben söylemem 😂', 'Sır o, oyun sonunda belli olur.', 'Aramaya devam 😏', 'Masanın altına bak 😄'),
    'Tamam tamam, bu elde ben yokum…': ('Hemen pes etme, el uzun 🙂', 'Dur daha, dönersin.', 'Bir eksiğiz o zaman 😄', 'Numara yapıyorsun, yemem 😏'),
    'Bu ne şans be! Taşlara para mı verdin?': ('Şans değil, emek 😏', 'Fişini gösteririm 😂', 'Bana da garip geldi 😄', 'Kısmet işte 🙂'),
    'Sakin ol şampiyon!': ('Ben sakinim, taşlar gergin 😂', 'Tamam, derin nefes aldım 😄', 'Şampiyon lafını sevdim 😏', 'Sakinim, merak etme 🙂'),
    'Şu taşlarla fal bakılır!': ('Bana üç vakte kadar okey çıkmış 😂', 'Falında yol var mı 😄', 'Benimki de pek açık değil.', 'Fala inanma, taşa inan 😏'),
    'Bugün taşlar beni sevmedi…': ('Yarın barışırsınız 🙂', 'Gönlünü almak lazım 😄', 'Olur öyle, döner şans.', 'Beni de pek sevmezler 😂'),
    'Afiyet olsun, masa benim!': ('Masanın tapusu bizde 😂', 'Rövanşı görelim 😏', 'Bu seferlik senin olsun 🙂', 'Kirasını ödersin artık 😄'),
    'Rövanş istiyorum, hemen!': ('Hazırım, gel bakalım 😏', 'Olur, bir el daha 🙂', 'Çayı tazele, başlayalım 😄', 'Kaçan yok, buradayız.'),
}
