"""senshilabs.com.tr üretici: python3 yap.py ESKI_SITE CIKIS. Yasal metinlerin içeriği eski sayfalardan aynen alınır."""
import html, json, pathlib, re, shutil, sys
ESKI, CIK = map(pathlib.Path, sys.argv[1:3])
BURA = pathlib.Path(__file__).parent
if CIK.exists(): shutil.rmtree(CIK)
shutil.copytree(BURA / "assets", CIK / "assets")
shutil.copy(ESKI / "assets/senshilabs-logo.png", CIK / "assets/")
shutil.copy(ESKI / "app-ads.txt", CIK)
MAIL = "support@senshilabs.com.tr"

BELGE = [
    ("OkeyX", [("/policy", "Gizlilik"), ("/kosullar", "Koşullar"), ("/topluluk", "Topluluk kuralları"), ("/hesap-silme", "Hesap silme"), ("/cerez", "Çerezler")]),
    ("TeoriX", [("/teorix/gizlilik/", "Gizlilik"), ("/teorix/kosullar/", "Koşullar"), ("/teorix/hesap-silme/", "Hesap silme")]),
    ("ChatSweep", [("/chatsweep/", "Tanıtım"), ("/chatsweep/gizlilik/", "Gizlilik")]),
    ("BASEBALL", [("/baseball/", "Tanıtım"), ("/baseball/gizlilik/", "Gizlilik"), ("/baseball/hesap-silme/", "Hesap silme")]),
]

def kabuk(baslik, aciklama, yol, govde, sinif=""):
    ust = "".join(f'<a href="/#{a}">{b}</a>' for a, b in (("okeyx", "OkeyX"), ("teorix", "TeoriX"), ("chatsweep", "ChatSweep"), ("baseball", "BASEBALL")))
    alt = "".join(f'<div><h3>{a}</h3><ul>{"".join(f"<li><a href={chr(34)}{u}{chr(34)}>{t}</a></li>" for u, t in l)}</ul></div>' for a, l in BELGE)
    s = f'''<!doctype html>
<html lang="tr"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>{baslik}</title><meta name="description" content="{html.escape(aciklama, quote=True)}"><meta name="theme-color" content="#0d1230">
<link rel="canonical" href="https://senshilabs.com.tr{yol}"><meta property="og:title" content="{baslik}"><meta property="og:description" content="{html.escape(aciklama, quote=True)}"><meta property="og:image" content="https://senshilabs.com.tr/assets/paylas.png"><meta property="og:type" content="website"><meta property="og:url" content="https://senshilabs.com.tr{yol}"><meta name="twitter:card" content="summary_large_image">
<link rel="icon" href="/assets/simge.png"><link rel="preload" href="/assets/unbounded.woff2" as="font" type="font/woff2" crossorigin><link rel="stylesheet" href="/assets/site.css"></head>
<body class="{sinif}"><a class="gec" href="#icerik">İçeriğe geç</a>
<header class="ust"><div class="en"><a class="marka" href="/" aria-label="SenshiLabs ana sayfa"><img src="/assets/logo.webp" width="903" height="160" alt="SenshiLabs"></a><nav aria-label="Uygulamalar">{ust}</nav><a class="yaz" href="mailto:info@senshilabs.com.tr">Bize yaz</a></div></header>
<main id="icerik">{govde}</main>
<footer class="alt"><div class="en"><div class="belgeler">{alt}</div><div class="son"><p>SenshiLabs, bağımsız uygulama stüdyosu.<br>Destek: <a href="mailto:{MAIL}">{MAIL}</a><br>İş birliği: <a href="mailto:info@senshilabs.com.tr">info@senshilabs.com.tr</a></p><p>© 2026 SenshiLabs. Bu site çerez ve izleme aracı kullanmaz.</p></div></div></footer>
</body></html>'''
    s = s.replace("https://senshilabs.com.tr/ ", "https://senshilabs.com.tr/ ")
    p = CIK / yol.strip("/") / "index.html"
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_text(s)

def img(ad, alt, w, h, ek=""): return f'<img src="/assets/{ad}" alt="{alt}" width="{w}" height="{h}" {ek or "loading=lazy"}>'
def tel(ad, alt, sinif=""): return f'<figure class="tel {sinif}">{img(ad, alt, 540, 1200 if ad.startswith("bb") else 1135 if ad.startswith("tx") else 1169)}</figure>'
def haber(ad): return f'<a class="dugme" href="mailto:info@senshilabs.com.tr?subject={ad}%20%C3%A7%C4%B1k%C4%B1nca%20haber%20verin">Çıkınca haber ver</a>'
def bag(l): return '<p class="baglar">' + "".join(f'<a href="{u}">{t}</a>' for u, t in l) + "</p>"

# ───────── Ana sayfa ─────────
gezegen = "".join(f'<li style="--i:{i}"><a href="#{a}" aria-label="{t}">{img(f"ikon-{a}.webp", "", 256, 256, "decoding=async")}<span>{t}</span></a></li>'
                  for i, (a, t) in enumerate((("okeyx", "OkeyX"), ("chatsweep", "ChatSweep"), ("teorix", "TeoriX"), ("baseball", "BASEBALL"))))
ana = f'''
<section class="giris"><div class="en">
  <div class="soz"><h1>Dört uygulama, tek yörünge.</h1>
  <p>SenshiLabs mobil uygulama yapan bağımsız bir stüdyo. Masada okey, direksiyonda ehliyet, telefonda yer, tribünde sohbet.</p></div>
  <div class="yorunge"><div class="halka"></div><img class="cekirdek" src="/assets/gezegen.webp" width="536" height="308" alt=""><ul>{gezegen}</ul></div>
</div></section>

<section class="uyg okeyx" id="okeyx"><div class="en">
  <div class="metin"><h2>OkeyX</h2><p class="buyuk">101 ve klasik okey, gerçek oyuncularla.</p>
  <p>Hızlı eşleş ya da kendi masanı kur, arkadaşlarını çağır. Seri ve çift açan yardım, sesli sohbet, kulüpler ve haftalık Boğaz Kupası var. Altınlar oyun içidir, gerçek parayla oynanmaz.</p>
  {bag([("/policy", "Gizlilik"), ("/kosullar", "Koşullar"), ("/hesap-silme", "Hesap silme")])}</div>
  <figure class="masa">{img("okeyx.webp", "OkeyX oyun masası: ıstakada dizili taşlar ve açılan seriler", 1600, 720)}</figure>
</div></section>

<section class="uyg teorix" id="teorix"><div class="en">
  <div class="metin"><h2>TeoriX</h2><p class="buyuk">Ehliyet teorisini ezberlemeden, görerek öğren.</p>
  <p>Kavşakta kim önce geçer, levha ne diyor, nerede hata yaptın. Dersler, deneme sınavları ve levha oyunuyla sınava günlük küçük parçalarla hazırlanırsın. Türkiye, Almanya, Hollanda, Birleşik Krallık ve Kaliforniya içerikleri var.</p>
  <p class="not">Bağımsız bir çalışma aracıdır; resmî kurum uygulaması değildir ve sınavı geçme garantisi vermez.</p>
  {bag([("/teorix/", "Uygulama"), ("/teorix/gizlilik/", "Gizlilik"), ("/teorix/hesap-silme/", "Hesap silme")])}</div>
  <div class="teller">{tel("tx-kavsak.webp", "TeoriX kavşak sorusu", "arka")}{tel("tx-ana.webp", "TeoriX ana ekranı")}</div>
</div></section>

<section class="uyg chatsweep" id="chatsweep"><div class="en">
  <div class="metin"><h2>ChatSweep <span class="yakinda">Yakında</span></h2><p class="buyuk">WhatsApp dolmuş. Süpürelim.</p>
  <p>Eski videoları, kopya fotoğrafları ve yıllardır açmadığın sohbetleri bulur. Ne sileceğini tek tek görürsün, onaylamadığın hiçbir şeye dokunmaz. Mesajların ve dosyaların telefonundan çıkmaz.</p>
  <p class="not">WhatsApp ile bağlantılı ya da onun tarafından onaylanmış değildir.</p>
  {haber("ChatSweep")}{bag([("/chatsweep/", "Nasıl çalışır"), ("/chatsweep/gizlilik/", "Gizlilik")])}</div>
  <div class="teller">{tel("cs-medya.webp", "ChatSweep medya ekranı: yer kaplayan dosyalar", "arka")}{tel("cs-ozet.webp", "ChatSweep özet ekranı: açılan yer")}</div>
</div></section>

<section class="uyg baseball" id="baseball"><div class="en">
  <div class="metin"><h2><img class="kelime" src="/assets/bb-kelime.webp" width="600" height="272" alt="BASEBALL"> <span class="yakinda">Yakında</span></h2><p class="buyuk">Sporseverlerin buluştuğu yer.</p>
  <p>Takımını takip et, maçı aynı anda izleyenlerle konuş, halı saha ekibini topla, hikâyeni paylaş. Futbol, basketbol, voleybol, F1 ve dahası aynı akışta.</p>
  {haber("BASEBALL")}{bag([("/baseball/", "Neler var"), ("/baseball/gizlilik/", "Gizlilik"), ("/baseball/hesap-silme/", "Hesap silme")])}</div>
  <div class="teller">{tel("bb-topluluk.webp", "BASEBALL topluluk ekranı", "arka")}{tel("bb-profil.webp", "BASEBALL profil ekranı")}</div>
</div></section>

<section class="iletisim"><div class="en"><h2>Sorun, fikrin, ortaklık teklifin.</h2><p>Hepsini okuyoruz.</p><div><a class="dugme" href="mailto:{MAIL}">Destek iste</a><a class="dugme bos" href="mailto:info@senshilabs.com.tr">İş birliği için yaz</a></div></div></section>'''
kabuk("SenshiLabs | OkeyX, TeoriX, ChatSweep ve BASEBALL", "SenshiLabs mobil uygulama yapan bağımsız bir stüdyo: OkeyX, TeoriX, yakında ChatSweep ve BASEBALL.", "/", ana, "ana")

# ───────── Belge sayfaları ─────────
def belge(yol, renk, uyg, baslik, tarih, ic, aciklama, sayfa_basligi=None):
    ust = f'<p class="uyg-ad">{uyg}</p>' if uyg not in baslik else ""
    kabuk(f"{sayfa_basligi or baslik} | SenshiLabs", aciklama, yol, f'<article class="belge {renk}"><div class="en dar">{ust}<h1>{baslik}</h1><p class="tarih">{tarih}</p>{ic}</div></article>', "ic")

ESKILER = {"policy": ("okeyx", "OkeyX"), "kosullar": ("okeyx", "OkeyX"), "topluluk": ("okeyx", "OkeyX"), "hesap-silme": ("okeyx", "OkeyX"), "cerez": ("okeyx", "OkeyX"),
           "teorix": ("teorix", "TeoriX"), "teorix/gizlilik": ("teorix", "TeoriX"), "teorix/kosullar": ("teorix", "TeoriX"), "teorix/hesap-silme": ("teorix", "TeoriX")}
for yol, (renk, uyg) in ESKILER.items():
    s = (ESKI / yol / "index.html").read_text()
    a = re.search(r'<article class="policy-card">(.*)</article>', s, re.S)[1]
    a = re.sub(r'<div class="kicker">.*?</div>', "", a, count=1, flags=re.S)
    baslik = re.search(r"<h1>(.*?)</h1>", a, re.S)[1]; a = a.replace(f"<h1>{baslik}</h1>", "", 1)
    tarih = re.search(r'<div class="updated">(.*?)</div>', a, re.S)[1]; a = re.sub(r'<div class="updated">.*?</div>', "", a, count=1, flags=re.S)
    if yol == "teorix/gizlilik":  # RevenueCat 1.5.1'de kalktı; doğrulama Google Play ve kendi sunucumuzla.
        eski = "Satın alma durumunu doğrulamak için RevenueCat hizmetini kullanırız. RevenueCat'e hesap kimliğin ve satın alma kayıtların iletilir."
        assert eski in a
        a = a.replace(eski, "Satın alma durumunu Google Play'den, kendi sunucumuz (Supabase) üzerinden doğrularız. Bunun için satın alma belirteci, ürün kimliği ve hesap kimliğin işlenir.")
        a = re.sub(r"<strong>Google Play Faturalandırma</strong> ve <strong>RevenueCat</strong>", "<strong>Google Play Faturalandırma</strong>", a)
        a = a.replace("handled by Google Play and verified via RevenueCat;", "handled by Google Play and verified with Google Play through our own server;")
        assert "RevenueCat" not in a, re.findall(r".{60}RevenueCat.{40}", a)
        tarih = "Son güncelleme: 30 Aralık 2026"
    ac = re.search(r'<meta name="description" content="([^"]*)"', s)
    belge(f"/{yol}/", renk, uyg, baslik, tarih, a, html.unescape(ac[1]) if ac else baslik, None if uyg in baslik else f"{uyg} {baslik.lower() if yol=='cerez' else baslik}")

def ps(l): return "".join(f"<h2>{a}</h2>{b if b.startswith('<') else f'<p>{b}</p>'}" for a, b in l)
def ul(*x): return "<ul>" + "".join(f"<li>{i}</li>" for i in x) + "</ul>"

belge("/chatsweep/", "chatsweep", "ChatSweep", "ChatSweep", "Yakında Google Play'de", '<p>WhatsApp ve WhatsApp Business\'ta biriken eski medyayı ve sohbetleri toplu temizlemene yardım eden Android uygulaması.</p>' + ps([
    ("Medyayı görerek silersin", "WhatsApp medya klasörünü sen bağlarsın. Uygulama dosyaları türüne, boyutuna ve yaşına göre listeler, birebir kopyaları bulur. Silinecek her dosyayı önceden görürsün. WhatsApp yedeklerine dokunmaz."),
    ("Eski sohbetleri toplarsın", "Tarihe göre bulduğu sohbetlerden seçtiklerini arşivler, siler, sessize alır ya da okundu yapar. Sabitlenmiş, okunmamış ve grup sohbetlerini korur. Hangi sohbet olduğundan emin olamazsa dokunmaz. Ekrandaki DURDUR düğmesi işlemi o anda keser."),
    ("Neden erişilebilirlik izni ister?", "WhatsApp sohbetleri toplu silmek için bir kapı açmıyor. ChatSweep bu yüzden Android\'in erişilebilirlik hizmetiyle sohbet listesini senin yerine kaydırır ve yalnız seçtiğin sohbetlere dokunur. İzin, uygulama içinde açıklanıp onayın alındıktan sonra istenir. Medya temizliği bu izin olmadan da çalışır."),
    ("Ücret", "Bütün temizlik özellikleri ücretsizdir ve reklamlıdır. Reklamları tek ödemeyle kaldırabilirsin, abonelik yoktur."),
    ("Belgeler ve destek", f'<p><a href="/chatsweep/gizlilik/">Gizlilik metni</a>. Soruların için: <a href="mailto:{MAIL}">{MAIL}</a></p>'),
]) + '<div class="notice">ChatSweep, WhatsApp ya da Meta ile bağlantılı değildir ve onlar tarafından onaylanmamıştır.</div>', "ChatSweep, WhatsApp'ta biriken eski medyayı ve sohbetleri toplu temizleyen Android uygulaması. Yakında.")

cs = json.loads((BURA / "chatsweep_gizlilik.json").read_text())  # uygulamadaki metnin aynısı: chatsweep/lib/ui/privacy.dart
assert len(cs) == 8
belge("/chatsweep/gizlilik/", "chatsweep", "ChatSweep", "ChatSweep gizlilik metni", "Son güncelleme: 30 Aralık 2026",
      ps([(a, b.replace("policies.google.com/technologies/partner-sites", '<a href="https://policies.google.com/technologies/partner-sites">policies.google.com/technologies/partner-sites</a>') if a != "İletişim" else f'<p>Veri sorumlusu SenshiLabs. Paket adı: com.senshilabs.chatsweep. Sorular ve talepler: <a href="mailto:{MAIL}">{MAIL}</a></p>') for a, b in cs])
      + '<h2>Haklarınız ve verilerin silinmesi</h2><p>ChatSweep\'te hesap yoktur ve bizde saklanan bir veriniz bulunmaz. Telefondaki kayıtları Ayarlar bölümündeki "Temizlik geçmişini sil" ile ya da uygulamayı kaldırarak silebilirsin. KVKK ve GDPR kapsamındaki sorularına en geç 30 gün içinde yanıt veririz.</p>'
      + f'<h2 lang="en">English summary</h2><p lang="en">ChatSweep helps you bulk-clean WhatsApp media and chats on your own device. Chat names, message previews and files never leave your phone. The Accessibility Service is used only after your consent and only while a scan or cleanup you started is running, to read the WhatsApp chat list and tap the chats you selected. That data stays in memory and is never stored or shared, including with ad partners. Ads are served by Google AdMob, which may process your advertising ID, IP address and device data. Purchases are handled by Google Play. There are no accounts. Contact: {MAIL}</p>',
      "ChatSweep gizlilik metni: sohbet adları, mesajlar ve dosyalar telefondan çıkmaz.")

belge("/baseball/", "baseball", "BASEBALL", "BASEBALL", "Yakında", '<p>Sporseverleri bir araya getiren sosyal uygulama. Sporcu olman gerekmez, sporu sevmen yeter.</p>' + ps([
    ("Maçı birlikte izle", "Canlı skorlar, maç olayları, istatistikler ve puan durumu tek ekranda. Maç sohbetinde o an izleyenlerle konuşursun."),
    ("Akış ve hikâye", "Fotoğraf, video ve anket paylaş, hikâyene şarkı ekle. Akışını yalnız ilgilendiğin sporlara göre daraltabilirsin."),
    ("Topluluk kur", "Halı saha ekibin, koşu grubun ya da taraftar arkadaşların için topluluk aç, etkinlik planla, eksik oyuncu bul."),
    ("Oyunlar", "Uygulama içinde spor oyunları ve günlük sorular var. Puanlar oyun içidir, para değeri taşımaz."),
    ("Kontrol sende", "Hesabını gizli yapabilir, kimin mesaj atabileceğini seçebilir, birini engelleyebilir ya da şikâyet edebilirsin."),
    ("Belgeler ve destek", f'<p><a href="/baseball/gizlilik/">Gizlilik politikası</a>, <a href="/baseball/hesap-silme/">Hesap silme</a>. Soruların için: <a href="mailto:{MAIL}">{MAIL}</a></p>'),
]), "BASEBALL, sporseverleri bir araya getiren sosyal uygulama. Yakında.")

belge("/baseball/gizlilik/", "baseball", "BASEBALL", "BASEBALL gizlilik politikası", "Son güncelleme: 30 Aralık 2026",
 '<p>Bu metin, SenshiLabs\'ın geliştirdiği BASEBALL uygulamasının (paket adı com.baseball.app) hangi verileri neden işlediğini ve haklarını anlatır. Veri sorumlusu SenshiLabs\'tir.</p>'
 '<div class="notice"><p>Verilerini satmayız. Uygulamada reklam ağı ve reklam kimliği kullanılmaz. Gördüğün reklamları doğrudan biz ekleriz, üzerinde "Reklam" yazar ve kişisel bilgilerin reklamverenle paylaşılmaz.</p></div>' + ps([
    ("Senin verdiklerin", ul("<strong>Hesap:</strong> e-posta adresin, şifrenin geri çevrilemeyen özeti, kullanıcı adın ve görünen adın.", "<strong>Profil:</strong> fotoğrafın, hakkında yazın, şehrin, sevdiğin spor ve takımlar. Hepsi isteğe bağlıdır.", "<strong>Paylaşımların:</strong> gönderi, fotoğraf, video, hikâye, yorum, anket, beğeni ve topluluk içerikleri.", "<strong>Mesajların:</strong> özel mesajlar, sesli mesajlar ve topluluk sohbetleri; alıcıya ulaştırmak için sunucuda saklanır, uçtan uca şifreli değildir.", "<strong>Destek ve şikâyet:</strong> bize yazdıkların ve bildirdiğin içerikler.")),
    ("Kullanırken oluşanlar", ul("Takip, engelleme, tercih ve gizlilik ayarların", "Oyun puanların, görevlerin ve rozetlerin", "Çevrim içi durumun (ayarlardan gizleyebilirsin)", "Güvenlik için giriş denemesi kayıtları", "Bildirimleri açarsan cihazının bildirim belirteci")),
    ("İzinler", ul("<strong>Kamera, mikrofon, fotoğraflar:</strong> yalnız çekim yapar, ses kaydeder ya da dosya seçerken.", "<strong>Konum:</strong> yalnız gönderine yer eklemek ya da bulunduğun yerin bilgisini görmek istediğinde, o anda bir kez okunur. Arka planda konum alınmaz.", "<strong>Bildirimler:</strong> mesaj, etkileşim ve maç bildirimleri için.", "İzinleri istediğin zaman Android ayarlarından kapatabilirsin.")),
    ("Kimlerle paylaşılır", ul("<strong>Diğer kullanıcılar:</strong> paylaşımların, hesabının gizlilik ayarına göre görünür.", "<strong>Supabase:</strong> hesap, veritabanı ve dosya barındırma.", "<strong>Google Firebase Cloud Messaging:</strong> bildirimlerin iletilmesi.", "<strong>OpenStreetMap Nominatim ve Open-Meteo:</strong> yer adı ve hava durumu için konumun ya da aradığın yer adı; hesap bilgin gönderilmez.", "<strong>Skor ve haber kaynakları</strong> (ESPN, TheSportsDB, haber siteleri gibi): telefonun bu içerikleri doğrudan aldığında IP adresini görebilirler; hesap bilgin gönderilmez.", "Yasal bir zorunluluk doğarsa yetkili makamlar.") + "<p>Bu sağlayıcıların bir kısmı verileri Türkiye dışındaki sunucularda işler.</p>"),
    ("Neden işliyoruz", "Uygulamayı çalıştırmak ve paylaşımlarını doğru kişilere ulaştırmak, hesabını korumak, taciz ve kötüye kullanımı önlemek, hataları gidermek ve yasal yükümlülükleri karşılamak için."),
    ("Ne kadar saklanır", "Hesabın durduğu sürece. Hesabını sildiğinde profilin, gönderilerin, mesajların ve takip listelerin kalıcı olarak silinir. Şikâyet ve güvenlik kayıtları, inceleme ve yasal yükümlülükler için sınırlı bir süre daha tutulabilir."),
    ("Haklarınız", f'<p>KVKK ve GDPR kapsamında verilerine erişme, düzeltme, silme, işlemeyi kısıtlama ve itiraz etme hakkın var. <a href="mailto:{MAIL}">{MAIL}</a> adresine yaz, en geç 30 gün içinde yanıt veririz. Hesabını <a href="/baseball/hesap-silme/">kendin de silebilirsin</a>.</p>'),
    ("Çocuklar", "BASEBALL 13 yaşından küçükler için değildir. 13 yaşından küçük birine ait hesap fark edersen bize yaz, sileriz."),
    ("Değişiklikler", "Bu metni güncellediğimizde yukarıdaki tarihi değiştiririz. Önemli değişiklikleri uygulama içinde de duyururuz."),
 ]) + f'<h2 lang="en">English summary</h2><p lang="en">BASEBALL (com.baseball.app) is a social app for sports fans by SenshiLabs. We process your account details, profile, posts, messages and activity to run the service. Data is hosted with Supabase; notifications use Firebase Cloud Messaging. Location is read once, only when you add a place or ask for local information. There is no ad network and we do not sell personal data. Direct messages are not end-to-end encrypted. You can delete your account in the app or by emailing {MAIL}. Not for children under 13.</p>',
 "BASEBALL gizlilik politikası: hangi veriler neden işlenir, kimlerle paylaşılır ve nasıl silinir.")

belge("/baseball/hesap-silme/", "baseball", "BASEBALL", "BASEBALL hesabını silme", "Son güncelleme: 30 Aralık 2026", ps([
    ("Uygulamadan silme", "<ol><li>BASEBALL\'u aç ve giriş yap.</li><li>Ayarlar, Hesap bölümüne git.</li><li>\"Hesabımı sil\"e dokun ve onayla.</li></ol><p>Silme hemen gerçekleşir ve geri alınamaz. Ara vermek istiyorsan aynı ekrandan hesabını dondurabilirsin.</p>"),
    ("Uygulamaya giremiyorsan", f'<p>Hesabına bağlı e-posta adresinden <a href="mailto:{MAIL}?subject=BASEBALL%20hesap%20silme%20talebi">{MAIL}</a> adresine "BASEBALL hesap silme talebi" konulu bir e-posta gönder ve kullanıcı adını yaz. Kimliğini doğruladıktan sonra en geç 30 gün içinde sileriz.</p>'),
    ("Silinenler", ul("Profilin, fotoğrafın ve giriş bilgilerin", "Gönderilerin, hikâyelerin, videoların ve yorumların", "Mesajların, takipçilerin ve takip ettiklerin", "Oyun puanların ve rozetlerin")),
    ("Bir süre saklanabilenler", "Şikâyet ve güvenlik kayıtları, inceleme ve yasal yükümlülükler için sınırlı süre."),
]), "BASEBALL hesabını uygulamadan ya da e-postayla kalıcı olarak silme.")

(CIK / "404.html").write_text("")
kabuk("Sayfa bulunamadı | SenshiLabs", "Sayfa bulunamadı.", "/404/", '<article class="belge"><div class="en dar"><h1>Bu sayfa yörüngeden çıkmış.</h1><p>Adres yanlış yazılmış ya da sayfa taşınmış olabilir. <a href="/">Ana sayfaya dön</a>.</p></div></article>', "ic")
shutil.move(CIK / "404/index.html", CIK / "404.html"); (CIK / "404").rmdir()
shutil.copy(CIK / "404.html", CIK / "404.shtml")  # cPanel bu adı kendiliğinden kullanır
adres = sorted("/" + str(p.parent.relative_to(CIK)).strip(".") for p in CIK.rglob("index.html"))
(CIK / "sitemap.xml").write_text('<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">' + "".join(f"<url><loc>https://senshilabs.com.tr{a if a == '/' else a + '/'}</loc></url>" for a in adres) + "</urlset>\n")
(CIK / "robots.txt").write_text("User-agent: *\nAllow: /\nSitemap: https://senshilabs.com.tr/sitemap.xml\n")
print(len(adres), "sayfa")
