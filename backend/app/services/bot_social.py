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
from collections import OrderedDict
from app.services.bot_lines import LINES, ONLY_FOR
from app.services.bot_voices import VOICES, VOICE_REPLIES

# Her botun bir huyu var: şakacı laf atar, sakin gülüp geçer, hırslı rövanş ister.
# Üçü de takılır ama kırmaz: küfür, hakaret, "canım/aşkım" yok (test denetler).
MOODS=('joker','calm','keen')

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


# Oyuncunun duyduğu sözler, maç ve masa değişse de tutulur: aynı laf, o olay için
# duyulmamış söz varken yeniden söylenmez (sahip bildirimi 29.12.2026). Yalnız bellekte.
HEARD:OrderedDict=OrderedDict()
HEARD_PLAYERS=2000
HEARD_LINES=600


def _heard(player)->list:
    row=HEARD.setdefault(player,[]);HEARD.move_to_end(player)
    while len(HEARD)>HEARD_PLAYERS:HEARD.popitem(last=False)
    return row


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
    VOICE_GAP=40.0    # iki bot sesi arasında en az
    MAX_VOICES=6      # maç başına
    VOICE_SHARE=.4    # sesi olan durumda yazı yerine ses

    def __init__(self,rng:random.Random|None=None):
        self.rng=rng or random.Random()
        self.reset('')

    def reset(self,match:str)->None:
        self.match=match;self.last=0.0;self.by_bot={};self.gift_at=0.0;self.gifts=0;self.lines=0
        self.event_seq=None;self.seen=None;self.queue=[];self.next_idle=0.0;self.slow_turn=None;self.finish=None;self.moods={};self.listeners=();self.voice_at=-1e9;self.voices=0;self.payback_at=-1e9;self.paybacks=0

    def mood(self,seat:int)->str:
        """Masadaki botlara sırayla ayrı huy dağıtılır, maç boyunca değişmez."""
        if seat not in self.moods:
            taken=list(self.moods.values());self.moods[seat]=min(MOODS,key=taken.count)
        return self.moods[seat]

    def _rows(self)->list:
        return [_heard(p) for p in self.listeners or (f'masa:{id(self)}',)]

    def _choose(self,pool)->str:
        """Duyulmamışlardan biri; hepsi duyulduysa en eski yarıdan. Seçilen duyuldu sayılır."""
        rows=self._rows();fresh=[x for x in pool if not any(x in r for r in rows)]
        if not fresh:
            last=lambda x:max(r.index(x)/len(r) if x in r else -1.0 for r in rows)
            fresh=sorted(pool,key=last)[:max(1,len(pool)//2)]
        line=self.rng.choice(fresh)
        for r in rows:
            if line in r:r.remove(line)
            r.append(line);del r[:-HEARD_LINES]
        return line

    def _pick(self,seat:int,kind:str,gift=None)->str:
        if kind=='voice_reply':return self._choose(VOICE_REPLIES[gift])
        fits=lambda mood:[x for x in LINES[kind][mood] if x not in ONLY_FOR or gift in ONLY_FOR[x]]
        pool=fits(self.mood(seat))
        # Su balonu gibi az lafı olan hediyede sakin botun genel sözleri de kullanılır.
        if len(pool)<6 and kind!='honest':pool=[*pool,*(x for x in fits('calm') if x not in pool)]
        rows=self._rows()
        if all(any(x in r for r in rows) for x in pool):
            # Kendi lafları bittiyse önce diğer huyların duyulmamış sözleri.
            pool=[x for m in MOODS for x in fits(m) if not any(x in r for r in rows)] or pool
        return self._choose(pool)

    def _say(self,now:float,seat:int,kind:str,delay:float,forced:bool=False,gift=None)->None:
        """forced: oyuncunun yaptığı bir şeye karşılık. Aynı botun bekleyen
        karşılığının yerine geçer: çaydan hemen sonra yumruk atılınca çayın
        teşekkürü yumruğa söylenmiş gibi duruyordu (sahip bildirimi 29.12.2026)."""
        if forced:self.queue=[q for q in self.queue if not (q['seat']==seat and q['kind']=='text')]
        elif sum(q['kind']=='text' for q in self.queue)>=2:return
        self.queue.append({'at':now+delay,'until':now+delay+12,'seat':seat,'kind':'text','pool':kind,'forced':forced,'gift':gift})

    def tick(self,*,now:float,match:str,bots:list[int],humans:list[int],events:list[dict],talk:list[dict],
             playing:bool,turn_seat:int|None=None,turn_since:float=0.0,chat_on:bool=True,gifts_on:bool=True,finish:tuple|None=None,listeners:tuple=(),opening:bool=False)->list[dict]:
        """bots: konuşabilen bot koltukları. talk: insanların sohbet ve hediye olayları
        ({id, seat, kind, value, gift_id, to_seat}). finish: (el anahtarı, kazanan). Dönen: [{'seat','kind','value','to_seat'}]."""
        if match!=self.match:self.reset(match)
        self.listeners=tuple(listeners)
        for seat in sorted(bots):self.mood(seat)
        if not bots or not humans:
            self.queue=[];return []
        seqs=[int(e.get('seq',0)) for e in events]
        ids={str(t.get('id')) for t in talk}
        if self.event_seq is None:
            # Masaya ilk bakış: geçmişe cevap verilmez.
            self.event_seq=max(seqs,default=0);self.seen=ids;self.next_idle=now+self.rng.uniform(18,40)
            # Maçın ilk hamlelerinde biri arada sesli selam verir.
            if opening and playing and self.rng.random()<.6:self._say(now,self.rng.choice(bots),'start',self.rng.uniform(2,5))
        for t in talk:
            if str(t.get('id')) in self.seen or int(t.get('seat',-1)) not in humans:continue
            target=t.get('to_seat')
            if t.get('kind')=='gift':
                gid=t.get('gift_id');kind=gift_reply(gid)
                if not kind:continue
                if target==-1:
                    # Herkese atılan: biri mutlaka, ikincisi çoğu zaman, üçüncüsü arada konuşur.
                    hit=self.rng.sample(sorted(bots),len(bots));crowd=[x for x,p in zip(hit,(1,.6,.25)) if self.rng.random()<p]
                elif target in bots:hit=[int(target)];crowd=hit if gid in THROWN or self.rng.random()<.85 else []
                else:continue
                # Bekleyen eski karşılık her durumda düşer; atılana hep, ikrama çoğu zaman laf edilir.
                self.queue=[q for q in self.queue if not (q['seat'] in hit and q['kind']=='text')]
                for i,seat in enumerate(crowd):self._say(now,seat,kind,self.rng.uniform(1.4,2.6)+i*3.2,True,gid)
                # Bot ilk atan olmaz; yalnız kendisine atılana arada karşılık verir.
                if gid in THROWN and gifts_on and self.paybacks<self.MAX_PAYBACK and now-self.payback_at>=self.PAYBACK_GAP and self.rng.random()<.34:
                    self.payback_at=now;self.paybacks+=1
                    self.queue.append({'at':now+self.rng.uniform(3.2,5),'until':now+20,'seat':hit[0],'kind':'gift','to':int(t['seat']),'gift':self.rng.choice(PAYBACK),'forced':True})
            elif t.get('kind') in ('text','quick','voice'):
                text=str(t.get('value') or '')
                if t.get('kind')=='voice' and text in VOICE_REPLIES:
                    # Atılan sesin kendi karşılığı var; genel laf edilmez.
                    if self.rng.random()<.85:self._say(now,self.rng.choice(bots),'voice_reply',self.rng.uniform(2.4,4),True,text)
                    continue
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
            kind=q['pool'];voices=VOICES.get(kind,())
            speak=voices and self.voices<self.MAX_VOICES and now-self.voice_at>=self.VOICE_GAP and (kind=='start' or self.rng.random()<self.VOICE_SHARE)
            if kind=='start' and not speak:continue
            self.last=now;self.by_bot[q['seat']]=now;self.lines+=1
            if speak:
                self.voices+=1;self.voice_at=now
                out.append({'seat':q['seat'],'kind':'voice','value':self._choose(voices),'to_seat':None})
                continue
            out.append({'seat':q['seat'],'kind':'text','value':self._pick(q['seat'],q['pool'],q.get('gift')),'to_seat':None})
        self.queue=keep
        return out
