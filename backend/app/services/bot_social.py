"""Botların masa sohbeti: arada yazar, kendisine yazılınca cevap verir, küçük
hediyeler gönderir (sahip isteği 29.12.2026).

Yalnız sohbet ve görsel hediye olayıdır: altın, elmas, puan, oyun hamlesi ve
hesap kaydı değişmez. Bot olduğu gizlenmez; "bot musun" diyene doğruyu söyler.
Oyuncunun yerine geçici oynayan bot (afk) asla konuşmaz, çünkü o koltuk
gerçek bir kişinin adını taşır.
"""
from __future__ import annotations
import random
import re

# Her botun bir huyu var: şakacı laf atar, sakin gülüp geçer, hırslı rövanş ister.
# Üçü de takılır ama kırmaz: küfür, hakaret, "canım/aşkım" yok (test denetler).
MOODS=('joker','calm','keen')
LINES={
    'opened':{'joker':('Vay be, açtı gitti 😄','Dur daha ısınmadım!','Hızlı girdin, hayırdır 😅'),
              'calm':('Güzel açtın 👏','Eline sağlık.'),
              'keen':('Açtın ama bitirmek başka 😏','Tamam, şimdi başlıyoruz.')},
    'self_opened':{'joker':('Açtım, kaçın 😄','Benden de bir ses çıktı sonunda 😅'),
                   'calm':('Açtım, devam.','Hadi hayırlısı 🍀'),
                   'keen':('Açtım. Sıra sizde 😏','Bekleyin geliyorum 💪')},
    'finished':{'joker':('Tam bitirecektim ya 😂','Taşları sen mi dizdin, itiraf et 😄'),
                'calm':('Tebrikler, güzel eldi.','Eline sağlık 👏'),
                'keen':('Bu el senin, rövanşı alırım 😏','Tamam, bir sonrakinde görüşürüz.')},
    'self_finished':{'joker':('Şans işte, büyütmeyelim 😄','Ben de şaşırdım 😂'),
                     'calm':('Bitti, iyi oyundu 🤝','Güzel eldi, sağ olun.'),
                     'keen':('İşte bu! 💪','Sonunda benim elim 😏')},
    'idle':{'joker':('Taş bir türlü gelmiyor, küstü bana 😅','Bu ıstaka bana ağır geldi 😂','Okey bende mi? Keşke 😄','Taşlarla aramız limoni.'),
            'calm':('Çayımı aldım, devam ☕','Bu el uzun sürecek gibi.','İyi oyun herkese 🤝'),
            'keen':('Az kaldı, geliyorum 😏','Bu eli bırakmam.','Bir taş bekliyorum, bir taş!')},
    'slow':{'joker':('Çayın soğudu, hadi 😄','Taş kendi kendine atılmıyor 😅'),
            'calm':('Acele yok, düşün 🙂',),
            'keen':('Hadi bakalım, bekliyoruz 🙂',)},
    'hit':{'joker':('Ah be, burnum 😅','Vur vur, taş gelmiyor zaten 😂','Dur bi, gözlüğüm düştü 😄'),
           'calm':('Ah be, ne yaptım ki 😅','Tüh, onu hak etmedim 😄'),
           'keen':('Bunu yazdım kenara 😄','Sıra bana da gelir 😏')},
    'mess':{'joker':('Gömlek yeniydi ya 😂','Tuz da getirseydin 😄','Akşam yemeği çıktı 😂'),
            'calm':('Ah be, üstüm başım 😅','Neyse, yıkanınca çıkar 😄'),
            'keen':('İsabet, ama unutmam 😏','Tüh be! Bekle sen 😄')},
    'scare':{'joker':('Ödüm koptu ya 😂','Taşlar elimden uçtu 😅'),
             'calm':('Ah be, bir an korktum 😄',),
             'keen':('Korkmadım ki 😏','Bununla mı durduracaksın 😄')},
    'okey_lost':{'joker':('Tüh be, gitti okey! 😂','Ah be, gözüm gibi bakıyordum.','101 mi? Bugün benim günüm değil 😅'),
                 'calm':('Tüh be, açıkta bırakmışım 😅','Ah be, iyi gördün.'),
                 'keen':('Ah be! Onu geri alırım 😏','Tüh, 101 de yedik. Bekle sen 😄')},
    'okey_stole':{'joker':('Kusura bakma, açıkta duruyordu 😄','Okey yerde kalmasın dedim 😂'),
                  'calm':('Okeyi aldım, kusura bakma 🙂',),
                  'keen':('Okey bende artık 😏',)},
    'okey_gossip':{'joker':('Uuu, okey el değiştirdi 😂',),'calm':('İyi gördü okeyi 👏',),'keen':('Okeyi açıkta bırakmayacaksın 😏',)},
    'slip':{'joker':('Elim kaydı be 😅','Onu atan ben değildim 😂'),
            'calm':('Tüh, işler taşmış 😅',),
            'keen':('Ah be, dikkat etmedim!',)},
    'tease_slip':{'joker':('Tüh be, işler taştı o 😄',),'calm':('Olur öyle, herkesin başına gelir 🙂',),'keen':('Ceza kesildi, devam 😄',)},
    'thanks':{'joker':('Eyvallah, bunu saymam ama 😄','Sağ ol, rüşvet mi bu 😂'),
              'calm':('Teşekkürler 🙂','Eyvallah, sağ ol.'),
              'keen':('Sağ ol, ama yine de yenerim 😏',)},
    'treat':{'joker':('Eyvallah, taşlar da böyle gelse 😂','Oh be, tam acıkmıştım 😄'),
             'calm':('Eyvallah, iyi geldi ☕','Sağ ol, afiyetle.'),
             'keen':('Eyvallah, şimdi güç geldi 💪',)},
    'music':{'joker':('Halaya kalksam ıstaka kalır 😂',),'calm':('Masa şenlendi 😄',),'keen':('Bu bitiş müziği olsun 😏',)},
    'hello':{'joker':('Selam, taşları hazırla 😄',),'calm':('Selam, hoş geldin 🙂','Merhaba, iyi oyun 🤝'),'keen':('Selam, bol şans, lazım olacak 😏',)},
    'nice':{'joker':('Sağ ol, sen de fena değilsin 😄',),'calm':('Eyvallah 🤝','Sağ ol, sana da 🙂'),'keen':('Sağ ol, daha bitmedi 😏',)},
    'how':{'joker':('Ben iyiyim, taşlar kötü 😂',),'calm':('İyiyim, sağ ol. Sen nasılsın?',),'keen':('İyiyim, kazanınca daha iyi olurum 😏',)},
    'taunt':{'joker':('Büyük konuştun, kayda aldım 😂',),'calm':('Bakalım, el daha uzun 🙂',),'keen':('Görürüz 😏',)},
    'honest':{m:('Evet, ben botum 🤖 Boş koltuğu dolduruyorum.','Botum ama iyi oynarım 😄') for m in MOODS},
    'other':{'joker':('Olabilir, taşlara sormak lazım 😄',),'calm':('Haklısın 🙂','Olabilir.'),'keen':('Oyuna bakalım 😄',)},
}

GIFTS=('tea','coffee','simit','rose','nazar','lokum','ayran')
# Karşılık olarak yalnız en yumuşakları atılır.
PAYBACK=('snowball','pillow','water','rubber_duck')
GIFT_KIND={
    'hit':{'punch','slipper','fish','rubber_chicken','plunger','censored_banana','rolling_pin','pan','pillow','rubber_duck','snowball'},
    'mess':{'tomato','egg','water','pie','watermelon','cabbage','onion','mud','smelly_sock'},
    'scare':{'bomb','lightning','ghost','dragon','clown'},
    'treat':{'tea','coffee','simit','cake','lokum','doner','ayran'},
    'music':{'disco_ball','davul','duduk','zurna','halay','kemence','maytap','party_popper'},
    'thanks':{'nazar','rose','trophy','fireworks','heart','fire','applause','money_rain','crown','rocket','sports_car','balloon','kiss',
              'gold_rain','confetti','unicorn','diamond_ring','fener','tesbih'},
}
THROWN=GIFT_KIND['hit']|GIFT_KIND['mess']|GIFT_KIND['scare']


def gift_reply(gift_id)->str|None:
    """Hediyenin karşılığı; tanınmayan hediyeye yanlış laf etmek yerine susulur."""
    return next((k for k,ids in GIFT_KIND.items() if gift_id in ids),None)

_BOT=re.compile(r'\bbot\b|botsun|botmu|bot mu|robot|gerçek mi|insan m[ıi]',re.I)
_HELLO=re.compile(r'\b(selam|slm|merhaba|mrb|sa|selamün|hey|günaydın|iyi akşamlar)\b',re.I)
_HOW=re.compile(r'nas[ıi]ls[ıi]n|naber|nbr|ne haber|ne yap',re.I)
_NICE=re.compile(r'iyi oyun|bol şans|eline sağlık|güzel|tebrik|bravo|helal|sağ ?ol|teşekkür',re.I)


_TAUNT=re.compile(r'yener|yenil|bitir|kazan[ıi]r|kork|kolay|acemi|şansl|sanslı',re.I)


def reply_to(text:str)->str:
    if _BOT.search(text):return 'honest'
    if _HOW.search(text):return 'how'
    if _HELLO.search(text):return 'hello'
    if _NICE.search(text):return 'nice'
    if _TAUNT.search(text):return 'taunt'
    return 'other'


class BotSocial:
    """Bir masanın bot sohbeti. [tick] masada ne söyleneceğini döndürür;
    yayınlamak çağırana aittir. Saat ve rastgelelik dışarıdan verilir."""
    MIN_GAP=22.0      # iki bot sözü arasında en az
    BOT_GAP=55.0      # aynı bot
    GIFT_GAP=150.0    # iki bot hediyesi arasında en az
    MAX_GIFTS=3       # maç başına
    MAX_LINES=18      # maç başına
    PAYBACK_GAP=80.0  # iki karşılık arasında en az
    MAX_PAYBACK=3     # maç başına

    def __init__(self,rng:random.Random|None=None):
        self.rng=rng or random.Random()
        self.reset('')

    def reset(self,match:str)->None:
        self.match=match;self.last=0.0;self.by_bot={};self.gift_at=0.0;self.gifts=0;self.lines=0
        self.event_seq=None;self.seen=None;self.queue=[];self.next_idle=0.0;self.slow_turn=None;self.finish=None;self.recent=[];self.payback_at=-1e9;self.paybacks=0

    @staticmethod
    def mood(seat:int)->str:
        return MOODS[int(seat)%len(MOODS)]

    def _pick(self,seat:int,kind:str)->str:
        pool=LINES[kind][self.mood(seat)]
        fresh=[x for x in pool if x not in self.recent]
        if not fresh:
            # Kendi lafları yeni söylendiyse sakin olanlardan seçilir; art arda tekrar olmaz.
            fresh=[x for x in LINES[kind]['calm'] if x not in self.recent] or list(pool)
        line=self.rng.choice(fresh);self.recent=(self.recent+[line])[-10:]
        return line

    def _say(self,now:float,seat:int,kind:str,delay:float,forced:bool=False)->None:
        """forced: oyuncunun yaptığı bir şeye karşılık. Aynı botun bekleyen
        karşılığının yerine geçer: çaydan hemen sonra yumruk atılınca çayın
        teşekkürü yumruğa söylenmiş gibi duruyordu (sahip bildirimi 29.12.2026)."""
        if forced:self.queue=[q for q in self.queue if not (q['seat']==seat and q['kind']=='text')]
        elif sum(q['kind']=='text' for q in self.queue)>=2:return
        self.queue.append({'at':now+delay,'until':now+delay+12,'seat':seat,'kind':'text','pool':kind,'forced':forced})

    def tick(self,*,now:float,match:str,bots:list[int],humans:list[int],events:list[dict],talk:list[dict],
             playing:bool,turn_seat:int|None=None,turn_since:float=0.0,chat_on:bool=True,gifts_on:bool=True,finish:tuple|None=None)->list[dict]:
        """bots: konuşabilen bot koltukları. talk: insanların sohbet ve hediye olayları
        ({id, seat, kind, value, gift_id, to_seat}). finish: (el anahtarı, kazanan). Dönen: [{'seat','kind','value','to_seat'}]."""
        if match!=self.match:self.reset(match)
        if not bots or not humans:
            self.queue=[];return []
        seqs=[int(e.get('seq',0)) for e in events]
        ids={str(t.get('id')) for t in talk}
        if self.event_seq is None:
            # Masaya ilk bakış: geçmişe cevap verilmez.
            self.event_seq=max(seqs,default=0);self.seen=ids;self.next_idle=now+self.rng.uniform(18,40)
        for t in talk:
            if str(t.get('id')) in self.seen or int(t.get('seat',-1)) not in humans:continue
            target=t.get('to_seat')
            if t.get('kind')=='gift':
                gid=t.get('gift_id');kind=gift_reply(gid)
                if target not in bots or not kind:continue
                # Bekleyen eski karşılık her durumda düşer; atılana hep, ikrama çoğu zaman laf edilir.
                self.queue=[q for q in self.queue if not (q['seat']==target and q['kind']=='text')]
                if gid in THROWN or self.rng.random()<.85:self._say(now,int(target),kind,self.rng.uniform(1.4,2.6),True)
                # Bot ilk atan olmaz; yalnız kendisine atılana arada karşılık verir.
                if gid in THROWN and gifts_on and self.paybacks<self.MAX_PAYBACK and now-self.payback_at>=self.PAYBACK_GAP and self.rng.random()<.34:
                    self.payback_at=now;self.paybacks+=1
                    self.queue.append({'at':now+self.rng.uniform(3.2,5),'until':now+20,'seat':int(target),'kind':'gift','to':int(t['seat']),'gift':self.rng.choice(PAYBACK),'forced':True})
            elif t.get('kind') in ('text','quick','voice'):
                text=str(t.get('value') or '')
                asked=bool(_BOT.search(text) or _HELLO.search(text) or _HOW.search(text))
                if asked or self.rng.random()<.5:
                    self._say(now,self.rng.choice(bots),reply_to(text),self.rng.uniform(1.8,4.2),asked)
        self.seen=ids
        for e in events:
            if int(e.get('seq',0))<=self.event_seq:continue
            seat=int(e.get('seat',-1));kind=e.get('type')
            if kind=='opened':
                if seat in bots and self.rng.random()<.35:self._say(now,seat,'self_opened',self.rng.uniform(1,2.5))
                elif seat in humans and self.rng.random()<.45:self._say(now,self.rng.choice(bots),'opened',self.rng.uniform(1.2,3))
            elif kind=='okey_taken':
                # Olayın koltuğu okeyi alınan, "by" alan oyuncudur.
                taker=int((e.get('data') or {}).get('by',-1))
                if seat in bots:self._say(now,seat,'okey_lost',self.rng.uniform(1,2.2),True)
                elif taker in bots:self._say(now,taker,'okey_stole',self.rng.uniform(1,2.2),True)
                elif self.rng.random()<.5:self._say(now,self.rng.choice(bots),'okey_gossip',self.rng.uniform(1,2.5))
            elif kind in ('useful_discard','okey_discard','duz_okey'):
                if seat in bots and self.rng.random()<.8:self._say(now,seat,'slip',self.rng.uniform(.8,2),True)
                elif seat in humans and self.rng.random()<.35:self._say(now,self.rng.choice(bots),'tease_slip',self.rng.uniform(1,2.5))
        self.event_seq=max([self.event_seq,*seqs])
        if finish and finish!=self.finish:
            self.finish=finish;seat=finish[1]
            if seat in bots and self.rng.random()<.5:self._say(now,seat,'self_finished',self.rng.uniform(1,2.5))
            elif seat in humans and self.rng.random()<.6:self._say(now,self.rng.choice(bots),'finished',self.rng.uniform(1,3))
        if playing and turn_seat in humans and turn_since and now-turn_since>17 and self.slow_turn!=(turn_seat,turn_since):
            self.slow_turn=(turn_seat,turn_since)
            if self.rng.random()<.22:self._say(now,self.rng.choice(bots),'slow',.5)
        if playing and now>=self.next_idle:
            self.next_idle=now+self.rng.uniform(55,120)
            if gifts_on and self.gifts<self.MAX_GIFTS and now-self.gift_at>=self.GIFT_GAP and self.rng.random()<.4:
                self.queue.append({'at':now,'until':now+5,'seat':self.rng.choice(bots),'kind':'gift','to':self.rng.choice(humans),'gift':self.rng.choice(GIFTS),'forced':False})
            else:self._say(now,self.rng.choice(bots),'idle',0)
        out=[];keep=[]
        for q in self.queue:
            if q['at']>now:keep.append(q);continue
            if q['seat'] not in bots:continue
            if q['kind']=='gift':
                if q['to'] not in humans or not gifts_on:continue
                if not q['forced']:self.gifts+=1;self.gift_at=now
                out.append({'seat':q['seat'],'kind':'gift','value':q['gift'],'to_seat':q['to']})
                continue
            if not chat_on:continue
            # Sorulan soruya cevap kısa aralıkla verilir, kendiliğinden söz seyrektir.
            gap=2.5 if q['forced'] else self.MIN_GAP;own=5.0 if q['forced'] else self.BOT_GAP
            if now-self.last<gap or now-self.by_bot.get(q['seat'],-1e9)<own:
                # Karşılık atlanmaz, sırası gelince söylenir; bayatlarsa düşer.
                if q['forced'] and now<q['until']:keep.append(q)
                continue
            if self.lines>=self.MAX_LINES and not q['forced']:continue
            self.last=now;self.by_bot[q['seat']]=now;self.lines+=1
            out.append({'seat':q['seat'],'kind':'text','value':self._pick(q['seat'],q['pool']),'to_seat':None})
        self.queue=keep
        return out
