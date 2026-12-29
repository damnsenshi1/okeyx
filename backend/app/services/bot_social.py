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

OPENED=('Güzel açtın 👏','Eline sağlık.','Vay be!','Hızlısın 😄','Hadi bakalım, oyun şimdi başlıyor.')
SELF_OPENED=('Açtım, gidiyorum 😄','Sonunda açtım.','Hadi hayırlısı 🍀','Benden bu kadar bekleme olmaz 😅')
FINISHED=('Tebrikler!','Eline sağlık, güzel eldi.','Bu el senindi 👏','İyi oyundu 🤝')
SELF_FINISHED=('Şans bugün benden yana 🍀','Bitti! İyi oyundu 🤝','Sıradaki elde görüşürüz 😄')
IDLE=('Taş bir türlü gelmiyor 😅','Çayımı aldım, devam ☕','Bu el uzun sürecek gibi.','Kim gösterge peşinde?','İyi oyun herkese 🤝','Sıra bekleyelim bakalım 🙂')
SLOW=('Acele yok, düşün 🙂','Biraz hızlı 😅','Bekliyoruz 🍵')
THANKS=('Eyvallah, sağ ol 🙏','Teşekkürler 😄','Ne incelik, sağ ol.','Afiyetle ☕')
OUCH=('Bunu hak etmedim 😅','Ayıp oluyor ama 😄','Sıra bana da gelir!')
HELLO=('Selam, hoş geldin 🙂','Merhaba, bol şans!','Selamlar, iyi oyun 🤝')
NICE=('Sağ ol, sana da 🙂','Eyvallah 🤝','Aynen öyle 😄')
HOW=('İyiyim, taşlar da iyi olsa 😄','Fena değil, sen nasılsın?','Keyfim yerinde, oyuna devam 🙂')
HONEST=('Evet, ben botum 🤖 Boş koltuğu dolduruyorum.','Botum ama iyi oynarım 😄')
OTHER=('😄','Olabilir 🙂','Haklısın.','Oyuna bakalım 😄')
GIFTS=('tea','coffee','simit','rose','nazar','lokum','heart')
RUDE_GIFTS={'tomato','egg','punch','slipper','fish','rubber_chicken','plunger','censored_banana'}

_BOT=re.compile(r'\bbot\b|botsun|botmu|bot mu|robot|gerçek mi|insan m[ıi]',re.I)
_HELLO=re.compile(r'\b(selam|slm|merhaba|mrb|sa|selamün|hey|günaydın|iyi akşamlar)\b',re.I)
_HOW=re.compile(r'nas[ıi]ls[ıi]n|naber|nbr|ne haber|ne yap',re.I)
_NICE=re.compile(r'iyi oyun|bol şans|eline sağlık|güzel|tebrik|bravo|helal|sağ ?ol|teşekkür',re.I)


def reply_to(text:str)->tuple[str,...]:
    if _BOT.search(text):return HONEST
    if _HOW.search(text):return HOW
    if _HELLO.search(text):return HELLO
    if _NICE.search(text):return NICE
    return OTHER


class BotSocial:
    """Bir masanın bot sohbeti. [tick] masada ne söyleneceğini döndürür;
    yayınlamak çağırana aittir. Saat ve rastgelelik dışarıdan verilir."""
    MIN_GAP=22.0      # iki bot sözü arasında en az
    BOT_GAP=55.0      # aynı bot
    GIFT_GAP=150.0    # iki bot hediyesi arasında en az
    MAX_GIFTS=3       # maç başına
    MAX_LINES=14      # maç başına

    def __init__(self,rng:random.Random|None=None):
        self.rng=rng or random.Random()
        self.reset('')

    def reset(self,match:str)->None:
        self.match=match;self.last=0.0;self.by_bot={};self.gift_at=0.0;self.gifts=0;self.lines=0
        self.event_seq=None;self.seen=None;self.queue=[];self.next_idle=0.0;self.slow_turn=None;self.finish=None;self.recent=[]

    def _pick(self,pool)->str:
        fresh=[x for x in pool if x not in self.recent] or list(pool)
        line=self.rng.choice(fresh);self.recent=(self.recent+[line])[-8:]
        return line

    def _say(self,now:float,seat:int,pool,delay:float,forced:bool=False)->None:
        if len(self.queue)<2:self.queue.append({'at':now+delay,'seat':seat,'kind':'text','pool':pool,'forced':forced})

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
                if target in bots and self.rng.random()<.8:
                    self._say(now,int(target),OUCH if t.get('gift_id') in RUDE_GIFTS else THANKS,self.rng.uniform(1.6,3.4),True)
            elif t.get('kind') in ('text','quick','voice'):
                text=str(t.get('value') or '')
                asked=bool(_BOT.search(text) or _HELLO.search(text) or _HOW.search(text))
                if asked or self.rng.random()<.45:
                    self._say(now,self.rng.choice(bots),reply_to(text),self.rng.uniform(1.8,4.2),asked)
        self.seen=ids
        for e in events:
            if int(e.get('seq',0))<=self.event_seq:continue
            seat=int(e.get('seat',-1));kind=e.get('type')
            if kind=='opened':
                if seat in bots and self.rng.random()<.35:self._say(now,seat,SELF_OPENED,self.rng.uniform(1,2.5))
                elif seat in humans and self.rng.random()<.45:self._say(now,self.rng.choice(bots),OPENED,self.rng.uniform(1.2,3))
        self.event_seq=max([self.event_seq,*seqs])
        if finish and finish!=self.finish:
            self.finish=finish;seat=finish[1]
            if seat in bots and self.rng.random()<.5:self._say(now,seat,SELF_FINISHED,self.rng.uniform(1,2.5))
            elif seat in humans and self.rng.random()<.6:self._say(now,self.rng.choice(bots),FINISHED,self.rng.uniform(1,3))
        if playing and turn_seat in humans and turn_since and now-turn_since>17 and self.slow_turn!=(turn_seat,turn_since):
            self.slow_turn=(turn_seat,turn_since)
            if self.rng.random()<.22:self._say(now,self.rng.choice(bots),SLOW,.5)
        if playing and now>=self.next_idle:
            self.next_idle=now+self.rng.uniform(55,120)
            if gifts_on and self.gifts<self.MAX_GIFTS and now-self.gift_at>=self.GIFT_GAP and self.rng.random()<.4:
                self.queue.append({'at':now,'seat':self.rng.choice(bots),'kind':'gift','to':self.rng.choice(humans),'forced':False})
            else:self._say(now,self.rng.choice(bots),IDLE,0)
        out=[];keep=[]
        for q in self.queue:
            if q['at']>now:keep.append(q);continue
            if q['seat'] not in bots:continue
            if q['kind']=='gift':
                if q['to'] not in humans or not gifts_on:continue
                self.gifts+=1;self.gift_at=now
                out.append({'seat':q['seat'],'kind':'gift','value':self.rng.choice(GIFTS),'to_seat':q['to']})
                continue
            if not chat_on:continue
            # Sorulan soruya cevap kısa aralıkla verilir, kendiliğinden söz seyrektir.
            gap=4.0 if q['forced'] else self.MIN_GAP;own=8.0 if q['forced'] else self.BOT_GAP
            if now-self.last<gap or now-self.by_bot.get(q['seat'],-1e9)<own:continue
            if self.lines>=self.MAX_LINES and not q['forced']:continue
            self.last=now;self.by_bot[q['seat']]=now;self.lines+=1
            out.append({'seat':q['seat'],'kind':'text','value':self._pick(q['pool']),'to_seat':None})
        self.queue=keep
        return out
