"""Mağaza zorunlu sayfaları: gizlilik politikası ve hesap silme talimatı (herkese açık)."""
from fastapi import APIRouter
from fastapi.responses import HTMLResponse

router = APIRouter()

_STYLE = ("body{font-family:system-ui,sans-serif;max-width:720px;margin:32px auto;padding:0 16px;}"
          "nav{display:flex;gap:12px;flex-wrap:wrap;padding:16px;background:#083c32;border-radius:14px}"
          "nav a{color:#ffe2a0}a{color:#066352;overflow-wrap:anywhere}h2{margin-top:28px;font-size:1.2rem}"
          "@media(max-width:480px){body{margin:12px auto}h1{font-size:1.55rem}}"
          "body{line-height:1.6;color:#10211e}h1{color:#0a6f66}code{background:#eef5f3;padding:2px 5px;border-radius:4px}")


_NAV = """<nav aria-label="OkeyX">
<a href="/terms">Koşullar</a><a href="/privacy">Gizlilik</a>
<a href="/community-rules">Topluluk</a><a href="/cookies">Çerezler</a>
<a href="/delete-account">Hesap silme</a></nav>"""
_CONTACT = '<a href="mailto:support@senshilabs.com.tr">support@senshilabs.com.tr</a>'


def _page(title: str, body: str) -> HTMLResponse:
    return HTMLResponse(f"<!doctype html><html lang='tr'><meta charset='utf-8'>"
                        f"<meta name='viewport' content='width=device-width,initial-scale=1'>"
                        f"<title>{title}</title><style>{_STYLE}</style><body>{_NAV}<main>{body}</main><footer><hr>SenshiLabs · OkeyX · {_CONTACT}</footer></body></html>")


@router.get('/privacy', response_class=HTMLResponse)
def privacy():
    return _page('OkeyX Gizlilik Politikası', """
<h1>OkeyX Gizlilik Politikası</h1>
<p>OkeyX, 101 ve Klasik Okey oynayabileceğin çevrim içi bir oyundur. Oyun içi altın, elmas ve jetonların nakit değeri yoktur; para çekilemez, gerçek para ödülü verilmez.</p>
<h2>Topladığımız veriler</h2>
<ul><li>Hesap: takma ad, oturum açma kimliği (Google/e-posta), avatar tercihi.</li>
<li>Oyun verisi: bakiye, istatistik, arkadaşlar, kulüp, sıralama, mesajlar.</li>
<li>Teknik: hata kayıtları ve IP (hız sınırı ve kötüye kullanım önleme için, kısa süre).</li>
<li>Bildirimler açıksa Firebase Cloud Messaging cihaz belirtecini, teslim ve etkileşim olaylarını işleyebilir. Bildirimleri cihaz ayarlarında kapatabilirsin.</li>
<li>Sesli sohbete katıldığında mikrofon izniyle sesin diğer katılımcılara iletilir. Profil fotoğrafı için seçtiğin görsel yüklenir.</li>
<li>Reklam gösterildiğinde Google AdMob cihaz ve reklam tanımlayıcılarını işleyebilir. Ödüllü reklamda işlem kimliği ve doğrulama sonucu kontrol edilir.</li>
<li>Satın alımlarda ürün, işlem kimliği ve mağazadan alınan doğrulama bilgisi ürün teslimi ve iade işlemlerinde kullanılır.</li></ul>
<h2>Kullanım amacı</h2><p>Oyunu çalıştırmak, hesabını korumak, hile ve kötüye kullanımı önlemek.</p>
<h2>Hizmet sağlayıcıları ve saklama</h2>
<p>Hesap ve oyun kayıtları için Supabase ve oyun sunucusunu, etkinleştirilen Google hizmetleri için Google altyapısını kullanıyoruz. Veriler yurt dışında işlenebilir. Uygulama hata bildirimleri ve kullanım olayları arızaları incelemeye yardımcı olur.</p>
<p>Profil ve oyun ilerlemesi hesap kullanımın boyunca tutulur. Silme talebi sonrası işlem uyuşmazlıkları, güvenlik incelemeleri ve yasal saklama yükümlülükleri için gerekli kayıtlar ilgili süre boyunca kalabilir. Erişim ve düzeltme taleplerini aşağıdaki destek adresine gönderebilirsin.</p>
<h2>Haklarınız</h2><p>Verilerinizin silinmesini <a href='/delete-account'>buradan</a> talep edebilirsiniz.</p>
""")


@router.get('/delete-account', response_class=HTMLResponse)
def delete_account_page():
    return _page('OkeyX Hesap Silme', """
<h1>Hesap ve veri silme</h1>
<p>Uygulama içinden: <b>Ayarlar → Hesabı sil</b>. Hesabın, bakiyen, arkadaş bağlantıların ve profilin kalıcı olarak silinir; geri alınamaz.</p>
<p>Uygulamaya erişemiyorsan <a href="mailto:support@senshilabs.com.tr?subject=OkeyX%20hesap%20silme">OkeyX hesap silme talebi gönder</a>. Oyuncu adını, biliyorsan profil numaranı ve talebini belirt. Parola veya doğrulama kodu gönderme. Hesabın sana ait olduğunu doğruladıktan sonra talebini işleme alırız.</p>
<p>Profil, arkadaş bağlantıları ve oyun ilerlemesi silme kapsamındadır. Anonim istatistikler kalabilir. Ödeme ve güvenlik kayıtları için <a href="/privacy">saklama açıklamasını</a> incele. Aktif aboneliklerini ayrıca Google Play abonelikler bölümünden kontrol et.</p>
""")


@router.get('/terms', response_class=HTMLResponse)
def terms():
    return _page('OkeyX Kullanım Şartları', """
<h1>OkeyX Kullanım Şartları</h1>
<ul>
<li>OkeyX bir eğlence oyunudur. Oyun içi altın, elmas ve jetonların nakit değeri yoktur; para çekilemez, nakit ödül yoktur.</li>
<li>Hile, bot kullanımı, hesap/altın satışı, başkasının hesabını kullanma ve istismar yasaktır; hesap kapatılabilir.</li>
<li>Sohbette hakaret, spam ve bağlantı paylaşımı yasaktır. Şikâyet edilen hesaplar incelenir.</li>
<li>Satın almadan önce Google Play ekranındaki tutarı, süreyi ve varsa yenileme koşullarını kontrol et. İade için sipariş kaydından veya destek bölümünden başvurabilirsin.</li>
<li>VIP üyelikleri, sezonluk Pass ve kozmetik ürünlerde teklif ekranında belirtilen içerik ve süre geçerlidir. Reklam ödülü, izleme işlemi doğrulanınca ve kullanım sınırları içinde teslim edilir.</li>
<li>Şans Salonu yalnız oyunla kazanılan jetonla oynanır, satın alınamaz.</li>
<li>Hizmet "olduğu gibi" sunulur; bakım ve güncellemeler için kesinti olabilir.</li>
<li>Gizlilik için <a href='/privacy'>Gizlilik Politikası</a>, silme için <a href='/delete-account'>Hesap Silme</a> sayfalarına bakın.</li>
</ul>
""")


@router.get('/community-rules', response_class=HTMLResponse)
def community_rules():
    return _page('OkeyX Topluluk Kuralları', """
<h1>Topluluk kuralları</h1>
<h2>Masada ve sohbette</h2>
<p>Takma ad, profil, sesli sohbet, mesaj ve hediyelerde taciz, tehdit, nefret söylemi, uygunsuz içerik ve spam yasaktır. Başkalarının iletişim bilgilerini veya özel mesajlarını izin almadan paylaşma.</p>
<h2>Adil oyun</h2>
<p>İş birliğiyle sonuç belirleme, otomatik hamle araçları, ödül istismarı, hesap ticareti ve gerçek para karşılığında oyun içi varlık aktarımı yasaktır.</p>
<h2>Bildirim ve itiraz</h2>
<p>Oyuncuyu susturabilir veya engelleyebilirsin. Destek bölümüne olayın saatini, oyuncu adını ve varsa masa numarasını ilet. İnceleme sonucunda sohbet veya hesap erişimi sınırlanabilir. Karara destek üzerinden itiraz edebilirsin.</p>""")


@router.get('/cookies', response_class=HTMLResponse)
def cookies():
    return _page('OkeyX Çerez Politikası', """
<h1>Çerezler ve yerel depolama</h1>
<p>Bu bilgilendirme sayfaları tarayıcıya reklam veya analiz çerezi yerleştirmez. Bağlantı sırasında web sunucusu teknik istek bilgilerini alır.</p>
<h2>Mobil uygulama</h2>
<p>Oturum bilgileri ve ses, görüntü gibi tercihler cihazda saklanabilir. Uygulama verilerini temizlemek oturumu kapatabilir. Misafir hesabını güvenceye almadan verileri silersen erişimini kaybedebilirsin.</p>
<p>Tarayıcı çerezlerini tarayıcı ayarlarından, uygulama izinlerini ve reklam tercihlerini Android ayarlarından yönetebilirsin. Mobil reklam ve bildirim hizmetleri hakkında <a href="/privacy">gizlilik politikasını</a> incele.</p>""")
