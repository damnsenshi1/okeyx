from __future__ import annotations
import random, uuid, time, copy
from itertools import combinations
from app.domain.models import Color, Tile, JokerContext, TableState, PlayerState, Meld, MeldType
from app.domain.rules import NormalOkeyScoring, Rules101
from app.services.game_service import GameService, ActionResult
from app.services.penalties import add_penalty, penalty_log, penalty_reasons

COLORS=list(Color)

def build_tiles()->list[Tile]:
    out=[]
    for copy in range(2):
        for c in COLORS:
            for n in range(1,14): out.append(Tile(f'{c.value}-{n}-{copy}',c,n,False))
    out.extend([Tile('fake-0',None,None,True),Tile('fake-1',None,None,True)])
    return out

def _serialize_tile(t:Tile, joker:JokerContext, show_star:bool=True):
    nt=joker.normalized(t)
    # Turbo yıldızı: gösterge+1 olan OKEY SAYISINDAKİ tüm fiziksel taşlar,
    # renk fark etmeksizin; sahte okeyler de normalize edilince aynı sayıyı temsil eder.
    star=bool(show_star and nt.number==joker.joker_number)
    return {'id':t.id,'n':nt.number,'c':nt.color.value if nt.color else 'black',
            'joker':joker.is_real_joker(t),'fake':t.fake_joker,'star':star}

def _sort_key(t:Tile,joker:JokerContext):
    if joker.is_real_joker(t): return (9,99,99)
    nt=joker.normalized(t);order={Color.RED:0,Color.YELLOW:1,Color.BLACK:2,Color.BLUE:3}
    return (order.get(nt.color,9),int(nt.number or 99),t.id)

def legal_meld_candidates(rules:Rules101,hand:list[Tile],ace_high:bool=False)->list[tuple[int,list[Tile]]]:
    # ace_high: Klasik Okey'de 1, 13'ün arkasına konabilir (…12-13-1).
    jokers=[t for t in hand if rules._is_joker(t)]
    natural=[t for t in hand if not rules._is_joker(t)]
    raw:list[list[Tile]]=[]
    by_num={}
    for t in natural:
        nt=rules._norm(t);by_num.setdefault(nt.number,[]).append(t)
    for arr in by_num.values():
        pool=arr+jokers
        for size in (3,4):
            if len(pool)>=size:
                for g in combinations(pool,size):raw.append(list(g))
    for color in COLORS:
        arr=[t for t in natural if rules._norm(t).color==color]+jokers
        for size in range(3,min(13,len(arr))+1):
            for g in combinations(arr,size):raw.append(list(g))
    out=[];seen=set()
    for g in raw:
        ids=tuple(sorted(t.id for t in g))
        if ids in seen:continue
        r=rules.validate_meld_duz(g) if ace_high else rules.validate_meld(g)
        if r.valid:seen.add(ids);out.append((r.score,g))
    out.sort(key=lambda x:(x[0],len(x[1])),reverse=True)
    return out

# Çözücü güvenlik sınırı: patolojik ellerde (çok okey + uzun seriler) arama
# ağacı patlayıp tek bir hamleyi ~1 sn sürdürebiliyordu; bu süre boyunca tüm
# masalar donuyordu. Sınır, normal ellerin tamamında tam arama yapmaya yeter.
SOLVER_NODE_BUDGET=5000
# Maç başlarken oyuncuların kısa "BAŞLA" girişi için bekleme (sn).
MATCH_INTRO_SECONDS=2

def find_series_groups(rules:Rules101,hand:list[Tile],minimum:int=0,required_tile_id:str|None=None,max_used:int|None=None)->list[list[Tile]]|None:
    """Find the most useful legal series plan for assisted play.

    UX rule: natural tiles beat jokers. Once the opening threshold is met the
    solver first tries to place as many physical tiles as possible, then avoids
    wasting an okey in a meld where an unused natural tile could replace it.
    Only after those two goals does raw point score break ties. This prevents
    cases such as 4-5-Okey-7 + a natural 6 in the rack: the 6 is restored to
    the run and the freed okey can complete another group (e.g. 2-3-Okey).
    """
    candidates=legal_meld_candidates(rules,hand)
    best:list[list[Tile]]|None=None;best_key=(-1,-10**9,-10**9,-1)
    natural_by_id={t.id:t for t in hand if not rules._is_joker(t)}

    def replacement_waste(groups:list[list[Tile]],used:set[str])->int:
        unused=[t for tid,t in natural_by_id.items() if tid not in used]
        if not unused:return 0
        waste=0
        for group in groups:
            joker_indexes=[i for i,t in enumerate(group) if rules._is_joker(t)]
            if not joker_indexes:continue
            for ji in joker_indexes:
                for tile in unused:
                    trial=list(group);trial[ji]=tile
                    if rules.validate_meld(trial).valid:
                        waste+=1;break
        return waste

    budget=[SOLVER_NODE_BUDGET]
    def dfs(idx:int,used:set[str],groups:list[list[Tile]],score:int):
        nonlocal best,best_key
        budget[0]-=1
        if budget[0]<0:return
        requirement_ok=required_tile_id is None or required_tile_id in used
        # Ucuz ön eleme: daha az taş kullanan plan en iyiyi asla geçemez; pahalı
        # okey-israf hesabını yalnız aday planlarda yap.
        if score>=minimum and requirement_ok and (max_used is None or len(used)<=max_used) and len(used)>=best_key[0]:
            wasted=replacement_waste(groups,used)
            joker_count=sum(1 for g in groups for t in g if rules._is_joker(t))
            key=(len(used),-wasted,-joker_count,score)
            if key>best_key:best=[g[:] for g in groups];best_key=key
        for j in range(idx,len(candidates)):
            sc,g=candidates[j];ids={t.id for t in g}
            if ids&used:continue
            if max_used is not None and len(used|ids)>max_used:continue
            dfs(j+1,used|ids,groups+[g],score+sc)
    dfs(0,set(),[],0)
    return best if best else None

def best_series_preview(rules:Rules101, hand:list[Tile], max_used:int|None=None)->tuple[int,int]:
    """Maximum legal 101 opening score and number of tiles usable right now."""
    candidates=legal_meld_candidates(rules,hand)
    best_score=0;best_used=0
    seen={}
    budget=[SOLVER_NODE_BUDGET*2]
    def dfs(idx:int,used:frozenset[str],score:int):
        nonlocal best_score,best_used
        budget[0]-=1
        if budget[0]<0:return
        key=(idx,used)
        if seen.get(key,-1)>=score:return
        seen[key]=score
        if score>best_score or (score==best_score and len(used)>best_used):
            best_score=score;best_used=len(used)
        for j in range(idx,len(candidates)):
            sc,g=candidates[j];ids=frozenset(t.id for t in g)
            if ids & used:continue
            nu=used|ids
            if max_used is not None and len(nu)>max_used:continue
            dfs(j+1,nu,score+sc)
    dfs(0,frozenset(),0)
    return best_score,best_used

def find_pairs(rules:Rules101,hand:list[Tile])->list[list[Tile]]:
    # Önce doğal eşleri koru; sonra gerçek okeyleri artan tek taşların eksik eşi
    # olarak kullan. Böylece joker, zaten mevcut olan doğal bir çifti bozmaz.
    groups=[];leftovers=[];jokers=[t for t in hand if rules._is_joker(t)]
    buckets={}
    for tile in hand:
        if rules._is_joker(tile):continue
        nt=rules._norm(tile);buckets.setdefault((nt.color,nt.number),[]).append(tile)
    for bucket in buckets.values():
        while len(bucket)>=2:groups.append([bucket.pop(0),bucket.pop(0)])
        leftovers.extend(bucket)
    while jokers and leftovers:groups.append([leftovers.pop(0),jokers.pop(0)])
    while len(jokers)>=2:groups.append([jokers.pop(0),jokers.pop(0)])
    return groups

def pair_plan_including(rules:Rules101, hand:list[Tile], minimum:int, required_id:str|None=None)->list[list[Tile]]|None:
    pairs=find_pairs(rules,hand)
    if len(pairs)<minimum:return None
    # Auto-pair opens/adds every available exact pair that still leaves at least
    # one physical tile for the mandatory final discard.
    max_pairs=max(0,(len(hand)-1)//2)
    if required_id is None:return pairs[:max_pairs] if len(pairs[:max_pairs])>=minimum else None
    hit=next((p for p in pairs if any(t.id==required_id for t in p)),None)
    if not hit:return None
    pairs=[hit]+[p for p in pairs if p is not hit]
    pairs=pairs[:max_pairs]
    return pairs if len(pairs)>=minimum else None

def duz_hand_complete(rules:Rules101,hand:list[Tile])->str|None:
    """Düz Okey: 14 taşın TAMAMI geçerli per (3+) ya da 7 çift olmalı.
    Dönüş: 'series' | 'pairs' | None."""
    if len(hand)!=14:return None
    pairs=find_pairs(rules,hand)
    if len(pairs)==7 and sum(len(g) for g in pairs)==14:return 'pairs'
    candidates=legal_meld_candidates(rules,hand,ace_high=True)
    by_tile:dict[str,list[frozenset[str]]]={}
    for _,g in candidates:
        ids=frozenset(t.id for t in g)
        for tid in ids:by_tile.setdefault(tid,[]).append(ids)
    order=[t.id for t in hand]
    seen:set[frozenset[str]]=set()
    def cover(used:frozenset[str])->bool:
        if len(used)==len(order):return True
        if used in seen:return False
        seen.add(used)
        first=next(tid for tid in order if tid not in used)
        for ids in by_tile.get(first,[]):
            if ids & used:continue
            if cover(used|ids):return True
        return False
    return 'series' if cover(frozenset()) else None

def duz_finish_options(rules:Rules101,hand:list[Tile])->dict[str,str]:
    """15 taşlık elde hangi taş atılırsa el biter: {tile_id: 'series'|'pairs'}."""
    out={}
    if len(hand)!=15:return out
    for t in hand:
        rest=[x for x in hand if x.id!=t.id]
        kind=duz_hand_complete(rules,rest)
        if kind:out[t.id]=kind
    return out

class Room:
    def __init__(self, seed:int|None=None, variant:str='non_fold', *, entry_fee:int=5000, assisted:bool=True, room_name:str='OkeyX Masası', turbo:bool=False, max_rounds:int=3, waiting:bool=False, turn_seconds:int=35, team_mode:str='solo', random_starter:bool=False, intro_seconds:int=0):
        # Production deals use SystemRandom so no player/account state can bias the hand.
        # Seeded Random remains only for deterministic tests/replays.
        rng=random.Random(seed) if seed is not None else random.SystemRandom();tiles=build_tiles();rng.shuffle(tiles)
        ind_idx=next(i for i,t in enumerate(tiles) if not t.fake_joker);indicator=tiles.pop(ind_idx)
        joker=JokerContext(indicator.color,int(indicator.number))
        players={0:PlayerState('local-human',0,[],name='Sen'),1:PlayerState('bot-deniz',1,[],name='Deniz',bot=True,bot_level='easy'),2:PlayerState('bot-mert',2,[],name='Mert',bot=True,bot_level='medium'),3:PlayerState('bot-eylul',3,[],name='Eylül',bot=True,bot_level='hard')}
        deal=14 if variant=='duz' else 21
        for _ in range(deal):
            for s in range(4):players[s].hand.append(tiles.pop())
        starter_seat=rng.randrange(4) if random_starter else 0
        players[starter_seat].hand.append(tiles.pop())
        variant=variant if variant in ('fold','duz') else 'non_fold'
        initial_phase='waiting' if waiting else 'discard'
        self.state=TableState(
            str(uuid.uuid4())[:8].upper(),joker,players,indicator=indicator,stock=tiles,current_seat=starter_seat,starter_seat=starter_seat,phase=initial_phase,
            variant=variant,turbo=bool(turbo),multiplier_tile_number=joker.joker_number,
            entry_fee=max(0,int(entry_fee)),assisted=bool(assisted),room_name=room_name or 'OkeyX Masası',team_mode=('paired' if team_mode=='paired' else 'solo'),
            max_rounds=max(1,min(3,int(max_rounds))),pot=max(0,int(entry_fee))*4,started=not waiting,
            turn_seconds=max(10,min(120,int(turn_seconds)))
        )
        self.service=GameService(self.state)
        self.opponent_interest:dict[tuple[str,int],int]={}
        self.bot_next_action_at_ms=0
        # Her görünür taş (çek, masaya bırak, at) ayrı yayınlansın; 0,5 sn ara
        # uçuş bitsin, sonraki taş yapışmadan gelsin.
        self.bot_pace_ms=520
        self._bot_table_done=set()
        self._bot_hold_tile_id=None
        self._bot_skip_left=False
        self._assist_cache_key=None
        self._assist_cache_value=(0,0,[],[])
        self._duz_cache_key=None
        self._duz_cache_value={}
        self.intro_until_ms=int((time.time()+max(0,int(intro_seconds)))*1000) if intro_seconds>0 and not waiting else 0
        self.start_intro_seconds=max(0,int(intro_seconds))
        self.recalculate_turbo()
        if self.state.started and not self.intro_until_ms:self._set_turn_deadline()
        self.state.log.append((f'Oyun başlıyor. İlk oyuncu: {self.state.player(self.state.current_seat).name}.') if self.state.started else 'Masa kuruldu. Oyuncular bekleniyor.')

    def _emit_table_event(self,event_type:str,seat:int,message:str,data:dict|None=None):
        self.state.event_seq+=1
        ev={'seq':self.state.event_seq,'type':event_type,'seat':seat,'message':message,'data':data or {}}
        self.state.last_event=ev
        self.state.event_history.append(ev)
        self.state.event_history=self.state.event_history[-24:]

    def _set_turn_deadline(self):
        if self.state.phase in ('draw','discard') and self.state.started:
            self.state.turn_deadline_ms=int((time.time()+self.state.turn_seconds)*1000)
        else:
            self.state.turn_deadline_ms=0

    def start_match(self,seat:int=0)->ActionResult:
        if self.state.started:return ActionResult(False,'already_started')
        if seat!=0 and not self.state.player(0).bot:return ActionResult(False,'only_host_can_start')
        self.state.started=True
        self.state.phase='discard'
        if self.start_intro_seconds>0:
            self.intro_until_ms=int((time.time()+self.start_intro_seconds)*1000)
            # Keep a valid public deadline for compatibility/UI; watchdog will
            # ignore it until intro lock expires and then refresh it.
            self._set_turn_deadline()
            self.state.log.append(f'Masa başlıyor. İlk oyuncu: {self.state.player(self.state.current_seat).name}.')
        else:
            self.intro_until_ms=0
            self._set_turn_deadline()
            self.state.log.append(f'Masa başladı. İlk oyuncu: {self.state.player(self.state.current_seat).name}.')
        return ActionResult(True,'match_started')

    def set_player_identity(self,seat:int,user_id:str,name:str,*,bot:bool=False,bot_level:str|None=None):
        p=self.state.player(seat)
        p.user_id=user_id;p.name=(name or f'Oyuncu {seat+1}')[:24];p.bot=bot
        if bot_level:p.bot_level=bot_level

    def takeover_by_bot(self,seat:int,level:str='medium'):
        p=self.state.player(seat)
        p.bot=True;p.bot_level=level
        self.state.log.append(f'{p.name} için bot devraldı.')
        if self.state.started and self.state.current_seat==seat:
            self.bot_turn(seat)
            self.run_bots_until_human()
        self._set_turn_deadline()

    def restore_human(self,seat:int):
        p=self.state.player(seat);p.bot=False
        self.state.log.append(f'{p.name} yeniden bağlandı.')
        self._set_turn_deadline()

    def advance_intro_if_ready(self)->bool:
        if not self.intro_until_ms:return False
        if int(time.time()*1000)<self.intro_until_ms:return False
        self.intro_until_ms=0
        self._set_turn_deadline()
        self.state.log.append(f'Oyun başladı. İlk oyuncu: {self.state.player(self.state.current_seat).name}.')
        return True

    def timeout_turn(self,seat:int)->ActionResult:
        """Guaranteed AFK draw/discard without silently freezing the table.

        If the player took the left discard but never used it, first put that
        tile back, draw from stock, then discard a legal tile. This mirrors the
        UI's GERI BIRAK flow and prevents pending_left_tile_id from deadlocking
        timeout automation.
        """
        if not self.state.started or self.state.phase not in ('draw','discard'):return ActionResult(False,'bad_phase')
        if self.state.current_seat!=seat:return ActionResult(False,'not_your_turn')
        p=self.state.player(seat)
        if self.state.phase=='discard' and p.pending_left_tile_id:
            pending=p.pending_left_tile_id
            # If the pending id is no longer in hand it was already consumed by
            # a legal open/layoff; repair stale metadata instead of freezing.
            if not any(t.id==pending for t in p.hand):
                p.pending_left_tile_id=None;p.pending_left_from_seat=None
            elif p.opened:
                # Açtı ama soldan aldığı taşı henüz kullanmadı: süre bitince taş
                # kendiliğinden çifte/pere işlenir (kural gereği kullanılmalı).
                # Eskiden çiftle açan oyuncuda hiç denenmeden geri bırakılıp
                # desteden çektiriliyordu (sahip bildirimi 23.12.2026).
                for attempt in (lambda:self.service.layoff_pair(seat,pending),lambda:self.service.auto_layoff(seat),lambda:self.service.layoff_pair(seat,pending,okey_ok=True),lambda:self.auto_add_pairs(seat,okey_ok=True),lambda:self.service.auto_layoff(seat)):
                    try:attempt()
                    except Exception:pass
                    if not any(t.id==pending for t in p.hand):break
                if any(t.id==pending for t in p.hand):
                    rr=self.return_left(seat,force=True)
                    if not rr.ok:return ActionResult(False,f'afk_return_left:{rr.code}')
            else:
                rr=self.return_left(seat)
                if not rr.ok:return ActionResult(False,f'afk_return_left:{rr.code}')
        if self.state.phase=='draw':
            r=self.draw(seat,'stock')
            if not r.ok:
                # draw() may finish an empty stock itself.
                return ActionResult(bool(self.state.phase=='finished'),'afk_stock_finished' if self.state.phase=='finished' else r.code,r.payload)
        p=self.state.player(seat)
        if self.state.phase=='discard' and p.hand:
            r=self._bot_discard(seat)
            if not r.ok:
                # Last-resort deterministic legal discard. Never leave a live
                # table stuck because the heuristic bot rejected a candidate.
                if p.pending_left_tile_id and not any(t.id==p.pending_left_tile_id for t in p.hand):
                    p.pending_left_tile_id=None;p.pending_left_from_seat=None
                candidates=[t for t in p.hand if not self.service.rules._is_joker(t)] or list(p.hand)
                for tile in candidates:
                    r=self.discard(seat,tile.id)
                    if r.ok:break
            self._set_turn_deadline()
            return ActionResult(r.ok,'afk_auto_play' if r.ok else r.code,r.payload)
        return ActionResult(False,'afk_failed')

    def _check_one_tile_notice(self,seat:int):
        p=self.state.player(seat)
        # Bir oyuncu tek taşa düştükten sonra zorunlu çekişte eli geçici olarak
        # iki taşa çıkar. Bu, "tek" durumunun bozulduğu anlamına gelmez; aynı
        # elde her çek-at döngüsünde bildirimi yeniden üretme. Ancak geri
        # toplama gibi bir işlem eli gerçekten büyütürse yeni bir tek-taş
        # geçişine izin ver.
        if len(p.hand)>2:
            p.one_tile_announced=False
            return
        if len(p.hand)==1 and not p.one_tile_announced and self.state.phase!='finished':
            p.one_tile_announced=True
            self._emit_table_event('one_tile',seat,f'{p.name}: TEK TAŞ KALDI! 🔥')
            self.state.log.append(f'{p.name} tek taşa düştü.')

    def _is_turbo_star(self,tile:Tile)->bool:
        if not self.state.turbo:return False
        # Turbo yıldız havuzu = gerçek okey + sahte okey + gösterge+1 sayısının
        # dört rengi. Örn. gösterge 4 ise tüm 5'ler ile gerçek/sahte okey yıldızdır.
        if self.service.rules._is_joker(tile) or self.service.rules.is_fake_okey(tile):return True
        return int(self.service.rules._norm(tile).number or 0)==int(self.state.joker.joker_number)

    def recalculate_turbo(self):
        """Turbo yıldızı masaya bir kez işlendi mi çarpan kalıcıdır.

        Okey/yıldız daha sonra geri alınsa veya per düzenlense bile kazanılmış x
        geri düşmez. Aynı fiziksel taş ikinci kez x kazandıramaz.
        """
        if not self.state.turbo:
            self.state.turbo_stars_on_table=0
            self.state.multiplier=1
            self.state.turbo_committed_star_ids=[]
            return
        committed=set(self.state.turbo_committed_star_ids or [])
        for meld in self.state.melds:
            for tile in meld.tiles:
                if self._is_turbo_star(tile): committed.add(tile.id)
        self.state.turbo_committed_star_ids=sorted(committed)
        self.state.turbo_stars_on_table=len(committed)
        # Additive multiplier: x1 base plus one step for each unique star tile.
        # This avoids the exponential x2/x4/x8/... growth that produced x64.
        self.state.multiplier=1 + len(committed)

    def turbo_star_distribution(self)->dict[int,int]:
        """Debug/UI: şu an her oyuncunun elinde kaç yıldız var. Rakip eli gizli kalır,
        sadece adet bilgisi yayınlanabilir."""
        return {seat:sum(1 for t in p.hand if self._is_turbo_star(t)) for seat,p in self.state.players.items()}

    def audit_state(self)->list[str]:
        """Her action sonrası 106 fiziksel taşın kaybolmadığını/çoğalmadığını doğrular."""
        ids=[]
        if self.state.indicator: ids.append(self.state.indicator.id)
        ids.extend(t.id for t in self.state.stock)
        for p in self.state.players.values(): ids.extend(t.id for t in p.hand)
        for pile in self.state.discard_piles.values(): ids.extend(t.id for t in pile)
        for m in self.state.melds: ids.extend(t.id for t in m.tiles)
        issues=[]
        if len(ids)!=106: issues.append(f'tile_count:{len(ids)}')
        if len(set(ids))!=len(ids): issues.append('duplicate_tile_id')
        for m in self.state.melds:
            if m.meld_type==MeldType.PAIR:
                if not self.service.rules.validate_pair(m.tiles).valid: issues.append(f'invalid_pair:{m.id}')
            elif not self.service.rules.validate_meld(m.tiles).valid:
                issues.append(f'invalid_meld:{m.id}')
        return issues

    def _commit_round(self,cancelled:bool=False):
        history_item={
            'round_index':self.state.round_index,
            'reason':self.state.round_end_reason,
            'winner_seat':self.state.winner_seat,
            'scores':{str(k):int(v) for k,v in self.state.round_scores.items()},
            'breakdown':{str(k):dict(v) for k,v in self.state.round_breakdown.items()},
            'finish_flags':dict(self.state.round_finish_flags),
            'multiplier':int(self.state.multiplier or 1),
            'cancelled':bool(cancelled),
        }
        self.state.round_history.append(history_item)
        if cancelled:return
        for seat,score in self.state.round_scores.items():
            self.state.total_scores[seat]=self.state.total_scores.get(seat,0)+score
        if self.state.round_index>=self.state.max_rounds:
            self.state.match_finished=True

    def new_hand(self)->ActionResult:
        if self.state.phase!='finished':return ActionResult(False,'round_not_finished')
        if self.state.match_finished:return ActionResult(False,'match_finished')
        old=self.state
        cancelled=old.round_end_reason=='four_pairs_cancelled'
        next_round=old.round_index if cancelled else old.round_index+1
        participant_meta={seat:(p.user_id,p.name,p.bot,p.bot_level) for seat,p in old.players.items()}
        fresh=Room(
            seed=None,variant=old.variant,
            entry_fee=old.entry_fee,assisted=old.assisted,room_name=old.room_name,
            turbo=old.turbo,max_rounds=old.max_rounds,waiting=False,turn_seconds=old.turn_seconds,team_mode=old.team_mode,
            random_starter=True,intro_seconds=MATCH_INTRO_SECONDS
        )
        fresh.state.room_id=old.room_id
        fresh.state.total_scores=dict(old.total_scores)
        fresh.state.round_history=list(old.round_history)
        fresh.state.round_index=next_round
        fresh.state.match_finished=False
        fresh.state.pot=old.pot
        for seat,(uid,name,bot,level) in participant_meta.items():
            np=fresh.state.player(seat);np.user_id=uid;np.name=name;np.bot=bot;np.bot_level=level
        self.state=fresh.state
        self.service=GameService(self.state)
        self.opponent_interest={}
        self.gosterge_shown=set()
        self._set_turn_deadline()
        self.state.log.append(f'{self.state.round_index}/{self.state.max_rounds}. el başladı.')
        return ActionResult(True,payload={'round_index':self.state.round_index})


    def rematch(self,to_waiting:bool=False)->ActionResult:
        """Start a fresh match in the same room with the same seats/config.

        Match totals are reset, identities are preserved and the normal 5-second
        intro lock is used again so the client can show countdown + deal FX.
        """
        if self.state.phase!='finished' or not self.state.match_finished:
            return ActionResult(False,'match_not_finished')
        old=self.state
        participant_meta={seat:(p.user_id,p.name,p.bot,p.bot_level) for seat,p in old.players.items()}
        fresh=Room(
            seed=None,variant=old.variant,
            entry_fee=old.entry_fee,assisted=old.assisted,room_name=old.room_name,
            turbo=old.turbo,max_rounds=old.max_rounds,waiting=to_waiting,
            turn_seconds=old.turn_seconds,team_mode=old.team_mode,
            random_starter=True,intro_seconds=MATCH_INTRO_SECONDS
        )
        fresh.state.room_id=old.room_id
        fresh.state.round_index=1
        fresh.state.total_scores={seat:0 for seat in old.players}
        fresh.state.round_history=[]
        fresh.state.match_finished=False
        fresh.state.pot=old.pot
        for seat,(uid,name,bot,level) in participant_meta.items():
            np=fresh.state.player(seat);np.user_id=uid;np.name=name;np.bot=bot;np.bot_level=level
        self.state=fresh.state
        self.service=GameService(self.state)
        self.opponent_interest={}
        self.gosterge_shown=set()
        self._assist_cache_key=None
        self._assist_cache_value=(0,0,[],[])
        self.intro_until_ms=fresh.intro_until_ms
        self.start_intro_seconds=MATCH_INTRO_SECONDS
        self.bot_next_action_at_ms=0
        self.recalculate_turbo()
        if to_waiting:
            # Özel masa: aynı oyuncularla bekleme odasına dönülür; herkes
            # HAZIRIM deyince masa sahibi yeni maçı başlatır.
            self.state.log.append('Yeni maç için bekleme odası.')
            return ActionResult(True,'back_to_waiting',{'round_index':1})
        self.state.log.append('Rövanş başlıyor.')
        return ActionResult(True,'rematch_started',{'round_index':1})

    @property
    def is_duz(self)->bool:
        return self.state.variant=='duz'

    def duz_options(self,seat:int)->dict[str,str]:
        p=self.state.player(seat)
        key=(seat,tuple(sorted(t.id for t in p.hand)),self.state.joker.joker_color.value,self.state.joker.joker_number)
        if self._duz_cache_key!=key:
            self._duz_cache_key=key
            self._duz_cache_value=duz_finish_options(self.service.rules,p.hand)
        return self._duz_cache_value

    def _duz_thrown_okey(self,tile:Tile)->bool:
        """Klasikte ceza yiyen taş: gerçek okey. Sahte okey bitiş taşı olabilir, atınca +2 yazılmaz."""
        return bool(self.service.rules._is_joker(tile))

    def _duz_points(self,seat:int,base:int,note:str,*,finisher:bool=False,mult:int=1,stock:bool=False):
        """Klasik puanı: rakip bitince +2 (okey/çiftte katlanır). Okey atmak ayrıca +2 yazar ve katlanmaz."""
        p=self.state.player(seat)
        pen=int(getattr(p,'penalty',0) or 0)
        total=int(base)+pen
        if pen:note=f'{note} • Okey attı +{pen}'
        return total,{
            'rack':0,'remaining_points':0,'remaining_tile_count':len(p.hand),
            'penalty':pen,'base':int(base),'raw_total':total,
            'finish_multiplier':int(mult),'multiplier':1,'total':total,
            'note':note,'penalty_reasons':penalty_reasons(p),
            'finisher':bool(finisher),'duz':True,'stock_empty':bool(stock),
        }

    def _duz_discard(self,seat:int,tile_id:str)->ActionResult:
        if seat!=self.state.current_seat:return ActionResult(False,'not_your_turn')
        if self.state.phase!='discard':return ActionResult(False,'must_draw_first')
        p=self.state.player(seat);tile=next((t for t in p.hand if t.id==tile_id),None)
        if tile is None:return ActionResult(False,'tile_not_in_hand')
        p.hand.remove(tile);self.state.discard_piles[seat].append(tile)
        p.pending_left_tile_id=None;p.pending_left_from_seat=None
        okey=self._duz_thrown_okey(tile)
        # Bitiş taşı olarak atmak ceza değildir (duz_finish). Normal atış +2.
        penalty=abs(int(NormalOkeyScoring.discarded_okey_penalty())) if okey else 0
        if penalty:
            add_penalty(self.state,seat,'okey_discard',amount=penalty)
        self.state.discard_meta[seat]={'useful':False,'okey':okey,'penalty':penalty}
        self.state.current_seat=(seat+1)%4
        self.state.log.append(f'{p.name} okey attı (+{penalty}).' if penalty else f'{p.name} taş attı.')
        if penalty:
            self._emit_table_event('duz_okey',seat,f'{p.name}: OKEY ATTI • +{penalty}',{'penalty':penalty,'total_penalty':int(p.penalty)})
        else:
            self._emit_table_event('discard',seat,f'{p.name} taş attı')
        if not self.state.stock:self._finish_stock()
        else:self.state.phase='draw';self.state.turn_no+=1
        return ActionResult(True,payload={'tile':tile.id,'penalty':penalty,'okey_discard':okey})

    def duz_finish(self,seat:int,tile_id:str)->ActionResult:
        """BİTİR: 15. taşı ortaya kapatıp kalan 14 taşın tamamının per/çift olduğunu göster."""
        if seat!=self.state.current_seat:return ActionResult(False,'not_your_turn')
        if self.state.phase!='discard':return ActionResult(False,'must_draw_first')
        p=self.state.player(seat);tile=next((t for t in p.hand if t.id==tile_id),None)
        if tile is None:return ActionResult(False,'tile_not_in_hand')
        kind=self.duz_options(seat).get(tile_id)
        if not kind:return ActionResult(False,'hand_not_complete')
        rules=self.service.rules
        joker_finish=rules._is_joker(tile);pair_finish=kind=='pairs'
        mult=(2 if joker_finish else 1)*(2 if pair_finish else 1)
        p.hand.remove(tile);self.state.discard_piles[seat].append(tile)
        scores={};breakdown={}
        for s2,pl in self.state.players.items():
            base=0 if s2==seat else 2*mult
            note='Eli bitirdi' if s2==seat else f'Rakip bitirdi: {base}'
            total,row=self._duz_points(s2,base,note,finisher=(s2==seat),mult=mult)
            scores[s2]=total;breakdown[s2]=row
        self.state.phase='finished';self.state.current_seat=seat;self.state.winner_seat=seat
        self.state.round_scores=scores;self.state.round_breakdown=breakdown;self.state.round_end_reason='finish'
        self.state.round_finish_flags={'stock_empty':False,'cancelled':False,'joker_finish':joker_finish,'pair_finish':pair_finish,'single_turn_finish':False,'finish_multiplier':mult,'duz':True}
        self._emit_table_event('duz_finish',seat,f'{p.name} ELİ BİTİRDİ' + (' • OKEY İLE' if joker_finish else '') + (' • ÇİFTE' if pair_finish else ''),{'kind':kind,'tile_id':tile_id})
        self.state.log.append(f'{p.name} Klasik Okey elini bitirdi.')
        self._commit_round()
        return ActionResult(True,'duz_finished',{'kind':kind,'multiplier':mult})

    def _duz_bot_turn(self,seat:int):
        """Tek görünür vuruş: ya çek, ya at/bitir. İkisi birden değil."""
        p=self.state.player(seat);rules=self.service.rules
        if self.state.phase=='draw':
            left=(seat-1)%4;took=False
            # Botlar hep soldan alıp atarsa deste hiç azalmaz ve el sonsuza kadar
            # sürer; art arda 8 soldan alıştan sonra desteden çekmek zorunlu.
            streak=int(getattr(self,'_duz_left_streak',0) or 0)
            taken_id=None
            if self.state.discard_piles[left] and p.bot_level!='afk' and streak<8:
                lt=self.state.discard_piles[left][-1]
                worst=min((self._tile_synergy(p.hand,t) for t in p.hand if not rules._is_joker(t)),default=0)
                gain=rules._is_joker(lt) or (self._tile_synergy(p.hand,lt)>=(8 if p.bot_level=='hard' else 12) and self._tile_synergy(p.hand,lt)>worst+3)
                if p.bot_level=='easy' and random.random()<0.5:gain=False
                if gain:
                    took=bool(self.draw(seat,'left').ok)
                    if took:taken_id=lt.id
            if not took and not self.draw(seat,'stock').ok:return
            self._duz_left_streak=streak+1 if took else 0
            self._bot_hold_tile_id=taken_id
            return
        taken_id=self._bot_hold_tile_id
        self._bot_hold_tile_id=None
        if self.state.phase!='discard':return
        p=self.state.player(seat)
        if p.bot_level!='afk':
            opts=self.duz_options(seat)
            if opts:
                pick=next((tid for tid in opts if rules._is_joker(next(t for t in p.hand if t.id==tid))),None) or next(iter(opts))
                self.duz_finish(seat,pick);return
        pool=[t for t in p.hand if not rules._is_joker(t) and t.id!=taken_id] or [t for t in p.hand if not rules._is_joker(t)] or list(p.hand)
        ordered=sorted(pool,key=lambda t:(self._tile_synergy(p.hand,t),-int(rules._norm(t).number or 0)))
        pick=random.choice(ordered[:3]) if p.bot_level=='easy' else ordered[0]
        self._duz_discard(seat,pick.id)

    def sort_hand(self,seat:int,mode:str):
        p=self.state.player(seat)
        if mode=='pairs':
            pairs=find_pairs(self.service.rules,p.hand);used={t.id for g in pairs for t in g};p.hand=[t for g in pairs for t in g]+sorted([t for t in p.hand if t.id not in used],key=lambda t:_sort_key(t,self.state.joker))
        else:p.hand=sorted(p.hand,key=lambda t:_sort_key(t,self.state.joker))
        return ActionResult(True)

    def _can_use_left_tile(self,seat:int,tile:Tile)->bool:
        p=self.state.player(seat);hand=p.hand+[tile];rules=self.service.rules
        if not p.opened:
            if find_series_groups(rules,hand,self.state.min_opening_score,tile.id,len(hand)-1):return True
            if pair_plan_including(rules,hand,self.state.min_opening_pairs,tile.id):return True
            return False
        # Açık oyuncu: taşı mevcut pere işleyebilmeli, çift alanı açıksa TAM çift olarak
        # işleyebilmeli veya kendi açma tipinde yeni grup kurabilmeli.
        if len(hand)>=2 and any(m.meld_type!=MeldType.PAIR and rules.can_layoff(m,tile)[0] for m in self.state.melds):return True
        if self.service._matching_open_pair(tile) is not None:return True
        if any(m.meld_type==MeldType.PAIR for m in self.state.melds):
            for other in hand:
                if other.id!=tile.id and rules.validate_pair([tile,other]).valid:return True
        if p.opening_mode=='series':return bool(find_series_groups(rules,hand,0,tile.id,len(hand)-1))
        if p.opening_mode=='pairs':return len(hand)>=3 and bool(pair_plan_including(rules,hand,1,tile.id))
        return False

    def draw(self,seat:int,source:str='stock')->ActionResult:
        if seat!=self.state.current_seat:return ActionResult(False,'not_your_turn')
        if self.state.phase!='draw':return ActionResult(False,'must_discard_first' if self.state.phase=='discard' else 'bad_phase')
        p=self.state.player(seat)
        if source=='left':
            left=(seat-1)%4
            if not self.state.discard_piles[left]:return ActionResult(False,'no_left_discard')
            # Soldaki açık taş her zaman alınabilir. Oyuncu kullanır ya da geri bırakır.
            tile=self.state.discard_piles[left].pop()
            if self.state.variant=='duz':p.pending_left_tile_id=None;p.pending_left_from_seat=None
            else:p.pending_left_tile_id=tile.id;p.pending_left_from_seat=left;p.pending_left_taken_closed=not p.opened
            nt=self.service.rules._norm(tile)
            self.opponent_interest[(nt.color.value if nt.color else 'x',int(nt.number or 0))]=self.opponent_interest.get((nt.color.value if nt.color else 'x',int(nt.number or 0)),0)+1
            self.state.log.append(f'{p.name}, soldaki taşı aldı; bu tur kullanmak zorunda.')
            self._emit_table_event('take_left',seat,f'{p.name} soldan taş aldı')
        else:
            if not self.state.stock:
                self._finish_stock();return ActionResult(False,'stock_empty')
            tile=self.state.stock.pop();p.pending_left_tile_id=None;p.pending_left_from_seat=None;self.state.log.append(f'{p.name}, desteden taş çekti.')
            self._emit_table_event('draw_stock',seat,f'{p.name} taş çekti')
        p.hand.append(tile);self.state.phase='discard';return ActionResult(True,payload={'tile':tile.id,'must_use':source=='left'})

    def left_tile_locked_after_open(self,seat:int)->bool:
        """Soldan taşı kapalıyken alıp AYNI TURDA açan oyuncu taşı geri
        bırakamaz; işlemesi gerekir (açılışa bu yüzden izin verildi). Sahip
        bildirimi 23.12.2026: "aldığım taşı geri bırakıp yerden taş aldırdı,
        zaten açmışken nasıl bırakabilirim". Daha önceki turlarda açmış oyuncu
        için 14.12 kuralı aynen geçerli: ya işler ya geri bırakıp desteden çeker."""
        p=self.state.player(seat)
        if not p.opened or not p.pending_left_tile_id:return False
        # Bu turda taşa yol açmak için yere taş kondu: önce GERİ TOPLA gerekir.
        shot=p.turn_table_snapshot
        if shot and shot.get('pending_left_tile_id')==p.pending_left_tile_id and {t.id for t in shot['hand']}!={t.id for t in p.hand}:return True
        if not getattr(p,'pending_left_taken_closed',False):return False
        try:return bool(self.service.left_tile_usable_after(p,set(),[]))
        except Exception:return False

    def return_left(self,seat:int,penalize:bool=False,force:bool=False)->ActionResult:
        """GERİ BIRAK: soldan alınan taş kullanılmadan önce eski ıskartaya döner.
        101 kuralı: yandan alıp kullanamayan oyuncuya 101 ceza yazılır."""
        if seat!=self.state.current_seat:return ActionResult(False,'not_your_turn')
        if self.state.phase!='discard':return ActionResult(False,'bad_phase')
        p=self.state.player(seat);tile_id=p.pending_left_tile_id;from_seat=p.pending_left_from_seat
        if not tile_id or from_seat is None:return ActionResult(False,'no_pending_left_tile')
        tile=next((t for t in p.hand if t.id==tile_id),None)
        if tile is None:return ActionResult(False,'left_tile_already_used')
        if not force and self.left_tile_locked_after_open(seat):return ActionResult(False,'left_tile_must_be_used_after_open')
        p.hand.remove(tile);self.state.discard_piles[from_seat].append(tile)
        p.pending_left_tile_id=None;p.pending_left_from_seat=None
        self.state.phase='draw';self.state.log.append(f'{p.name}, soldan aldığı taşı geri bıraktı.')
        if penalize:
            add_penalty(self.state,seat,'return_left')
            self._emit_table_event('penalty',seat,f'{p.name} yandan aldığı taşı kullanamadı • +101 ceza',{'penalty':101,'reason':'return_left'})
        else:
            self._emit_table_event('return_left',seat,f'{p.name} soldan aldığı taşı geri bıraktı')
        return ActionResult(True,payload={'tile':tile.id,'penalty':101 if penalize else 0})

    def _indicator_tile_in_hand(self,seat:int):
        ind=self.state.indicator
        if ind is None:return None
        return next((t for t in self.state.player(seat).hand if not t.fake_joker and t.color==ind.color and t.number==ind.number),None)

    def can_show_indicator(self,seat:int)->bool:
        """Klasik Okey: göstergenin aynısını elinde tutan oyuncu ilk turunda gösterebilir."""
        s=self.state
        if s.variant!='duz' or not s.started or s.phase not in ('draw','discard'):return False
        # turn_no 1'den başlar: ilk tur 1..4 hamledir.
        if seat in getattr(self,'gosterge_shown',set()) or s.turn_no>4 or s.current_seat!=seat:return False
        p=s.player(seat)
        if s.phase=='discard' and not (seat==s.starter_seat and s.turn_no<=1):return False
        return self._indicator_tile_in_hand(seat) is not None

    def show_indicator(self,seat:int)->ActionResult:
        if not self.can_show_indicator(seat):return ActionResult(False,'cannot_show_indicator')
        if not hasattr(self,'gosterge_shown'):self.gosterge_shown=set()
        self.gosterge_shown.add(seat)
        p=self.state.player(seat);t=self._indicator_tile_in_hand(seat)
        self._emit_table_event('gosterge',seat,f'{p.name} GÖSTERGEYİ GÖSTERDİ!',{'tile_id':t.id if t else None})
        return ActionResult(True,'indicator_shown',{'tile_id':t.id if t else None})

    def team_of(self,seat:int)->int:
        return seat%2

    def team_members(self,team:int)->list[int]:
        return [team,team+2]

    def team_score_map(self,scores:dict[int,int])->dict[int,int]:
        if self.state.team_mode!='paired':return {}
        return {0:int(scores.get(0,0))+int(scores.get(2,0)),1:int(scores.get(1,0))+int(scores.get(3,0))}

    def _rack_parts(self,seat:int)->tuple[int,int]:
        """(doğal taşların toplamı, eldeki okey sayısı). Kural: elde kalan her
        okey 101 yazar ve bu 101 hiçbir katsayıyla katlanmaz."""
        p=self.state.player(seat);rules=self.service.rules
        jokers=sum(1 for t in p.hand if rules._is_joker(t))
        natural=sum(int(rules._norm(t).number or 0) for t in p.hand if not rules._is_joker(t))
        return natural,jokers

    def _rack_value(self,seat:int)->int:
        p=self.state.player(seat);rules=self.service.rules
        # 101 kuralı: açmış oyuncunun elinde kalan okey 101 puan yazar.
        return sum(101 if rules._is_joker(t) else int(rules._norm(t).number or 0) for t in p.hand)

    def _finish_stock(self):
        if self.state.variant=='duz':
            scores={};breakdown={}
            for seat,p in self.state.players.items():
                total,row=self._duz_points(seat,0,'Deste bitti',stock=True)
                scores[seat]=total;breakdown[seat]=row
            self.state.phase='finished';self.state.winner_seat=None
            self.state.round_scores=scores
            self.state.round_breakdown=breakdown
            self.state.round_end_reason='stock_empty'
            self.state.round_finish_flags={'stock_empty':True,'cancelled':False,'duz':True}
            self.state.log.append('Deste bitti. Klasik Okey eli kapandı.')
            self._commit_round();return
        scores={};breakdown={}
        # Altınstar 101 kuralı: deste biterse herkes elindekini yazar, açmayan 202.
        for seat,p in self.state.players.items():
            rack=self._rack_value(seat)
            natural,jokers=self._rack_parts(seat)
            if not p.opened:
                base=202;note='El açmadı: sabit 202'
            elif p.opening_mode=='pairs':
                base=natural*2+jokers*101;note='Çift açtı: elde kalan x2 (okey 101, katlanmaz)'
            else:
                base=rack;note='Elde kalan taş toplamı'
            raw_total=base+p.penalty
            # Turbo çarpanı puanı katlamaz, yalnız parayı (kullanıcı kararı): ekranda 404 yazar.
            total=raw_total
            scores[seat]=total
            breakdown[seat]={'rack':rack,'remaining_points':rack,'remaining_tile_count':len(p.hand),'penalty':p.penalty,'base':base,'raw_total':raw_total,'multiplier':self.state.multiplier,'total':total,'opened':bool(p.opened),'opening_mode':p.opening_mode,'okey_points':(jokers*101 if p.opened and p.opening_mode=='pairs' else 0),'note':note,'penalty_reasons':penalty_reasons(p),'opened_turn':int(getattr(p,'opened_turn',0) or 0),'opening_value':(p.opening_pairs if p.opening_mode=='pairs' else p.opening_score) if p.opened else 0}
        self.state.phase='finished'
        self.state.winner_seat=None
        self.state.round_scores=scores
        self.state.round_breakdown=breakdown
        self.state.round_end_reason='stock_empty'
        self.state.round_finish_flags={'stock_empty':True,'cancelled':False}
        self.state.log.append('Deste bitti. Tur puanları elde kalan taşlara göre hesaplandı.')
        self._commit_round()

    def _finish_by_player(self,finisher:int,finishing_tile:Tile,*,elden_finish:bool=False):
        joker_finish=self.service.rules._is_joker(finishing_tile)
        fp=self.state.player(finisher)
        pair_finish=fp.opening_mode=='pairs'
        # Direkt bitişte rakipler 404 (okeyle 808) yazar; çift katsayısı ayrıca eklenmez.
        # Oyun kuralı (kullanıcı kararı): bitiren −202, okeyle −404; açmamış
        # rakip +202, okeyle bitişte +404. Tek elde bitiş ayrıca ×2.
        finish_multiplier=(2 if joker_finish else 1)*(2 if elden_finish else 1)
        scores={};breakdown={}
        partner=(finisher+2)%4 if self.state.team_mode=='paired' else None
        for seat,p in self.state.players.items():
            rack=self._rack_value(seat)
            natural,jokers=self._rack_parts(seat)
            note=[]
            okey_points=0
            if seat==finisher:
                base=-202
                note.append('Okey ile bitiş' if joker_finish else 'Normal bitiş')
                if elden_finish:note.append('elden bitiş x2')
            elif seat==partner:
                # Eşli kural: eli bitirenin eşi o elde puan almaz (ne ceza ne ödül).
                base=0
                note.append('Eşi bitirdi: el puanı yok')
            else:
                # Oyun kuralı (kullanıcı kararı): açmayan 202 yazar (elden bitişte
                # 404, okeyle ayrıca x2); açmış oyuncu her bitişte elinde kalanı
                # yazar, çift açtıysa x2.
                if not p.opened:
                    base=202
                    if elden_finish:note.append('Tek elde bitiş: 808' if joker_finish else 'Tek elde bitiş: 404')
                    else:note.append('El açmadı: 202')
                else:
                    # Açmış oyuncu: seri açtıysa elinde ne kaldıysa o, çift
                    # açtıysa ikiye katı yazılır. Bitiş biçimi bunu katlamaz.
                    base=natural;okey_points=jokers*101
                    note.append('Çift açtı: elde kalan x2' if p.opening_mode=='pairs' else 'Seri açtı: elde kalan')
                    if jokers:note.append(f'elde {jokers} okey: {okey_points}')
                if p.opened and p.opening_mode=='pairs':
                    base*=2
                if not p.opened and joker_finish and not elden_finish:note.append('okey bitişi: 404')
            # Bitiş çarpanı yalnız elde kalan tabana değil, o elde daha önce
            # yazılan +101 kural cezalarına da uygulanır. Elde kalan okeyin
            # 101'i katlanmaz.
            if seat==partner:scored_base=0
            elif seat==finisher or not p.opened:scored_base=base*finish_multiplier+okey_points
            else:scored_base=base+okey_points
            # +101 kural cezaları yazıldıkları gibi kalır; bitiş katsayısıyla katlanmaz.
            scored_penalty=p.penalty
            raw_total=scored_base+scored_penalty
            # Turbo çarpanı puanı katlamaz, yalnız parayı (kullanıcı kararı): ekranda 404 yazar.
            total=raw_total
            scores[seat]=total
            unopened_penalty=0 if (seat==finisher or seat==partner or p.opened) else 202
            breakdown[seat]={'rack':rack,'remaining_points':rack,'remaining_tile_count':len(p.hand),'penalty':scored_penalty,'original_penalty':p.penalty,'base':scored_base,'raw_total':raw_total,'finish_multiplier':finish_multiplier,'multiplier':self.state.multiplier,'total':total,
                'opened':bool(p.opened),'opening_mode':p.opening_mode,'okey_points':okey_points,'finisher':seat==finisher,'partner':seat==partner,'elden_finish':bool(elden_finish),'unopened_penalty':unopened_penalty,'note':' • '.join(note+[f'Bitiş x{finish_multiplier}']),'penalty_reasons':penalty_reasons(p),'opened_turn':int(getattr(p,'opened_turn',0) or 0),'opening_value':(p.opening_pairs if p.opening_mode=='pairs' else p.opening_score) if p.opened else 0}
        self.state.phase='finished'
        self.state.current_seat=finisher
        self.state.winner_seat=finisher
        self.state.round_scores=scores
        self.state.round_breakdown=breakdown
        self.state.round_end_reason='finish'
        self.state.round_finish_flags={
            'stock_empty':False,'cancelled':False,'joker_finish':joker_finish,
            'pair_finish':pair_finish,'single_turn_finish':elden_finish,
            'finish_multiplier':finish_multiplier,
        }
        self.state.log.append(f'{fp.name} ' + ('okey ile ' if joker_finish else '') + 'eli bitirdi.')
        self._commit_round()

    def _cancel_four_pair_openers(self):
        if all(p.opened and p.opening_mode=='pairs' for p in self.state.players.values()):
            self.state.phase='finished'
            self.state.winner_seat=None
            self.state.round_scores={seat:0 for seat in self.state.players}
            self.state.round_breakdown={seat:{'rack':self._rack_value(seat),'remaining_points':self._rack_value(seat),'remaining_tile_count':len(self.state.player(seat).hand),'penalty':0,'base':0,'total':0,'note':'Tur iptal'} for seat in self.state.players}
            self.state.round_end_reason='four_pairs_cancelled'
            self.state.round_finish_flags={'cancelled':True,'four_pair_openers':True}
            self.state.log.append('Dört oyuncu da çift açtı. Tur iptal edildi.')
            self._commit_round(cancelled=True)


    def discard(self,seat:int,tile_id:str)->ActionResult:
        if self.state.variant=='duz':return self._duz_discard(seat,tile_id)
        if self.state.phase!='discard':return ActionResult(False,'must_draw_first')
        p=self.state.player(seat)
        finishing_tile=next((t for t in p.hand if t.id==tile_id),None)
        # Elden (direkt) bitiş: oyuncu tek turda açıp bitirdi VE o ana kadar
        # masada başka kimse açmamıştı (kural).
        elden_finish=bool(p.last_open_batch and not p.last_open_batch.get('prev_opened',False)
                          and not any(q.opened for s2,q in self.state.players.items() if s2!=seat))
        r=self.service.discard(seat,tile_id)
        if r.ok:
            payload=r.payload or {}
            self.state.discard_meta[seat]={
                'useful':bool(payload.get('useful_discard',False)),
                'okey':bool(payload.get('okey_discard',False)),
                'penalty':int(payload.get('penalty',0) or 0),
            }
            self.state.log.append(f'{p.name} taş attı.')
            if payload.get('useful_discard'):
                self._emit_table_event('useful_discard',seat,f'{p.name}: İŞLER TAŞ ATTI • +101')
            elif payload.get('okey_discard'):
                self._emit_table_event('okey_discard',seat,f'{p.name}: OKEY ATTI • +101')
            else:
                self._emit_table_event('discard',seat,f'{p.name} taş attı')
            if len(p.hand)==0 and finishing_tile is not None:
                self._finish_by_player(seat,finishing_tile,elden_finish=elden_finish)
            elif not self.state.stock:
                # Son fiziksel deste taşı çekilip bu oyuncu hamlesini tamamladı.
                # Bir sonraki oyuncuya tıklanabilir "DESTE 0" bırakma.
                self._finish_stock()
            else:
                self.state.phase='draw';self.state.turn_no+=1
        return r

    def auto_open_series(self,seat:int)->ActionResult:
        p=self.state.player(seat);required=p.pending_left_tile_id
        if not p.opened:
            groups=find_series_groups(self.service.rules,p.hand,self.state.min_opening_score,required,len(p.hand)-1)
            if not groups and required:
                # Soldan alınan taş seride olmasa da aynı tur çifte/pere işlenebiliyorsa aç.
                alt=find_series_groups(self.service.rules,p.hand,self.state.min_opening_score,None,len(p.hand)-1)
                if alt and self.service.left_tile_usable_after(p,{t.id for g in alt for t in g},alt):groups=alt
            if not groups:
                # Eşik altı bitiş açılışı: perler eşiği tutmasa da elde yalnız bitiş taşı kalıyorsa aç.
                loose=find_series_groups(self.service.rules,p.hand,1,required,len(p.hand)-1)
                if loose and required:
                    used_ids={t.id for g in loose for t in g}
                    if required not in used_ids and self.service.left_tile_usable_after(p,used_ids,loose):
                        pass
                    elif required not in used_ids:
                        loose=None
                if loose:
                    used_n=sum(len(g) for g in loose)
                    score=sum(self.service.rules.validate_meld(g).score for g in loose)
                    if len(p.hand)-used_n==1 and score>0 and score<self.state.min_opening_score:
                        groups=loose
            if not groups:return ActionResult(False,'no_101_opening_with_left' if required else 'no_101_opening')
        else:
            if p.opening_mode!='series':return ActionResult(False,'wrong_opening_mode')
            groups=find_series_groups(self.service.rules,p.hand,0,required,len(p.hand)-1)
            if not groups:return ActionResult(False,'no_new_series')
        return self.service.open_series(seat,[[t.id for t in g] for g in groups])

    def auto_open_pairs(self,seat:int)->ActionResult:
        """ÇİFT AÇ is an opening action only; it never degrades into İŞLE."""
        p=self.state.player(seat);required=p.pending_left_tile_id
        if p.opened:return ActionResult(False,'already_opened_use_add_pairs')
        pairs=pair_plan_including(self.service.rules,p.hand,self.state.min_opening_pairs,required)
        if not pairs:return ActionResult(False,'no_pair_opening_with_left' if required else 'not_enough_pairs')
        r=self.service.open_pairs(seat,[[t.id for t in g] for g in pairs])
        if r.ok:self._cancel_four_pair_openers()
        return r

    def manual_add_pairs(self,seat:int,pairs)->ActionResult:
        """Istakada oyuncunun dizdiği çiftleri olduğu gibi işler (okeyin eşi dahil)."""
        processed=0
        # Soldan alınan (KULLAN) taş bir çiftteyse o çift ÖNCE işlenir. Eskiden
        # ıstaka sırasındaki ilk çift (ör. 10-10) önce denenip "önce KULLAN'ı
        # işle" hatasıyla bütün istek reddediliyordu; 5-5 çifti hiç denenmiyordu
        # (sahip bildirimi 14.12: "seri açtım, soldan çift geldi, aldım, hata verdi").
        pending=self.state.player(seat).pending_left_tile_id
        pairs=list(pairs or [])
        if pending:
            pairs.sort(key=lambda pr:0 if isinstance(pr,(list,tuple)) and pending in {str(x) for x in pr} else 1)
        for pair in pairs[:12]:
            if not isinstance(pair,(list,tuple)) or len(pair)!=2:continue
            a,b=str(pair[0]),str(pair[1])
            p=self.state.player(seat)
            if not any(t.id==a for t in p.hand) or not any(t.id==b for t in p.hand):continue
            r=self.service.layoff_pair(seat,a,b)
            if not r.ok:
                if processed:break
                return r
            processed+=2
        if not processed:return ActionResult(False,'no_new_pair')
        return ActionResult(True,'pair_processed',{'processed':processed})

    def auto_add_pairs(self,seat:int,okey_ok:bool=False)->ActionResult:
        p=self.state.player(seat)
        if not p.opened:return ActionResult(False,'must_open_first')
        # Seriyle açan oyuncu da çift alanı açıksa tam çift ekleyebilir.
        if not any(m.meld_type==MeldType.PAIR for m in self.state.melds):return ActionResult(False,'pair_area_not_open')
        processed=0;guard=0;okey_skipped=False;joker=self.service.rules._is_joker
        while len(p.hand)>2 and guard<12:
            guard+=1;pending=p.pending_left_tile_id;pairs=find_pairs(self.service.rules,p.hand)
            if pending:pairs=[g for g in pairs if any(t.id==pending for t in g)]
            if not okey_ok:
                # Okeyin hangi taşla çift olacağına oyuncu karar verir.
                natural=[g for g in pairs if not any(joker(t) for t in g)]
                okey_skipped=okey_skipped or len(natural)<len(pairs);pairs=natural
            if not pairs:break
            r=self.service.layoff_pair(seat,pairs[0][0].id,pairs[0][1].id)
            if not r.ok:break
            processed+=2
        if not processed:return ActionResult(False,'okey_needs_partner' if okey_skipped else 'no_new_pair')
        return ActionResult(True,'pair_processed',{'processed':processed})

    def _bot_try_take_left(self,seat:int)->bool:
        if self.state.phase!='draw':return False
        p=self.state.player(seat);left=(seat-1)%4
        if not self.state.discard_piles[left]:return False
        tile=self.state.discard_piles[left][-1]
        if not self._can_use_left_tile(seat,tile):return False
        # Easy bot sometimes misses an available left tile; medium/hard use legal information.
        if p.bot_level=='easy' and random.random()<0.45:return False
        if p.bot_level=='hard':
            # Hard bot still refuses a marginal new-per pickup if it would only create a tiny low-value group.
            hand=p.hand+[tile]
            if not p.opened:
                series=find_series_groups(self.service.rules,hand,self.state.min_opening_score,tile.id,len(hand)-1)
                pairs=pair_plan_including(self.service.rules,hand,self.state.min_opening_pairs,tile.id)
                if not series and not pairs:return False
        return bool(self.draw(seat,'left').ok)


    def okey_risk_meld_ids(self,viewer:int)->list[str]:
        """İzleyicinin masadaki okeyi gerçekten alınabilir mi? Yalnız oyuncunun
        GÖREBİLDİĞİ bilgiyle: okeyin yerine geçebilecek taşın iki kopyası da
        masada/ıskartada/kendi elinde görünüyorsa okey güvendedir (ünlem yok).
        Rakiplerin eli kullanılmaz; açmış ve eş olmayan bir rakip yoksa da risk yok."""
        st=self.state;rules=self.service.rules
        if viewer not in st.players:return []
        rivals=[s for s,p in st.players.items() if s!=viewer and p.opened and not self.service._same_team(s,viewer)]
        if not rivals:return []
        seen={}
        def mark(t):
            if rules._is_joker(t):return
            n=rules._norm(t);key=(n.color,n.number);seen[key]=seen.get(key,0)+1
        for m in st.melds:
            for t in m.tiles:mark(t)
        for pile in st.discard_piles.values():
            for t in pile:mark(t)
        for t in st.player(viewer).hand:mark(t)
        out=[]
        for m in st.melds:
            if getattr(m,'owner_seat',None)!=viewer:continue
            idxs=[i for i,t in enumerate(m.tiles) if rules._is_joker(t)]
            if not idxs:continue
            if m.meld_type==MeldType.SET and len(m.tiles)<4:continue
            risky=False
            for color in Color:
                for number in range(1,14):
                    if seen.get((color,number),0)>=2:continue
                    probe=Tile(f'probe-{color.value}-{number}',color,number)
                    if rules._is_joker(probe):continue
                    if m.meld_type==MeldType.PAIR:
                        ok=self.service._pair_okey_replaceable(m,probe)
                    else:
                        ok=False
                        for i in idxs:
                            cand=list(m.tiles);cand[i]=probe
                            vr=rules.validate_meld(cand)
                            if vr.valid and (vr.meld_type==m.meld_type or m.meld_type in (MeldType.RUN,MeldType.SET)):
                                ok=True;break
                    if ok:risky=True;break
                if risky:break
            if risky:out.append(m.id)
        return out

    def _bot_try_reclaim_okey(self,seat:int)->bool:
        p=self.state.player(seat)
        if not p.opened or len(p.hand)<=1:return False
        for tile in list(p.hand):
            if self.service.rules._is_joker(tile):continue
            for meld in self.state.melds:
                if meld.meld_type==MeldType.PAIR:continue
                if not any(self.service.rules._is_joker(x) for x in meld.tiles):continue
                r=self.service.replace_table_okey(seat,tile.id,meld.id)
                if r.ok:
                    self.state.log.append(f'{p.name} masadaki okeyi aldı.')
                    return True
        return False

    def _bot_open_best(self,seat:int):
        p=self.state.player(seat)
        if p.opened:
            # Açmış bot elindeki her şeyi tek turda masaya boşaltmasın. Yeni per
            # varsa en değerli TEK peri açar; çift alanında da tur başına tek çift
            # işler. Böylece bot akıllı oynar ama el birkaç saniyede bitmez.
            required=p.pending_left_tile_id
            if p.opening_mode=='series':
                groups=find_series_groups(self.service.rules,p.hand,0,required,len(p.hand)-1) or []
                if groups:
                    candidates=[g for g in groups if not required or any(t.id==required for t in g)]
                    if candidates:
                        best=max(candidates,key=lambda g:(self.service.rules.validate_meld(g).score,len(g)))
                        self.service.open_series(seat,[[t.id for t in best]])
            elif p.opening_mode=='pairs' and any(m.meld_type==MeldType.PAIR for m in self.state.melds):
                pairs=find_pairs(self.service.rules,p.hand)
                if required:pairs=[g for g in pairs if any(t.id==required for t in g)]
                if pairs and len(p.hand)>2:self.service.layoff_pair(seat,pairs[0][0].id,pairs[0][1].id)
            return

        required=p.pending_left_tile_id
        max_used=max(0,len(p.hand)-1)
        series=find_series_groups(self.service.rules,p.hand,self.state.min_opening_score,required,max_used)
        pairs=pair_plan_including(self.service.rules,p.hand,self.state.min_opening_pairs,required)
        if not series and not pairs:return
        # Botlar ilk 101'i bulduğu milisaniyede masayı boşaltmasın. Güç seviyesine
        # göre biraz daha kaliteli açılış bekler; böylece oyun hem daha doğal hem
        # de daha uzun soluklu olur. Soldan taş zorunluluğu varsa bekleme yapılmaz.
        series_score=sum(self.service.rules.validate_meld(g).score for g in (series or []))
        pair_count=len(pairs or [])
        if not required:
            if p.bot_level=='easy' and series and series_score<120 and pair_count<6:return
            if p.bot_level=='medium' and series and series_score<112 and pair_count<5:return
            if p.bot_level=='hard' and series and series_score<105 and pair_count<5:return

        if pairs and not series:
            result=self.auto_open_pairs(seat)
        elif series and not pairs:
            result=self.auto_open_series(seat)
        elif p.bot_level=='hard' and pairs and len(pairs)>=6:
            result=self.auto_open_pairs(seat)
        elif p.bot_level=='medium' and pairs and len(pairs)>=7:
            result=self.auto_open_pairs(seat)
        else:
            result=self.auto_open_series(seat)

        if result.ok and p.opened:
            value=p.opening_pairs if p.opening_mode=='pairs' else p.opening_score
            p.opened_turn=int(self.state.turn_no or 0)
            self._emit_table_event('opened',seat,f'{p.name} açtı',{'mode':p.opening_mode,'value':value})


    def _tile_synergy(self,hand:list[Tile],tile:Tile)->int:
        rules=self.service.rules
        if rules._is_joker(tile):return 100
        nt=rules._norm(tile);score=0
        for other in hand:
            if other.id==tile.id:continue
            no=rules._norm(other)
            if no.number==nt.number and no.color!=nt.color:score+=7
            if no.color==nt.color:
                d=abs(int(no.number or 0)-int(nt.number or 0))
                if d==1:score+=8
                elif d==2:score+=4
        if self._is_turbo_star(tile):score+=10
        return score

    def _bot_discard(self,seat:int)->ActionResult:
        p=self.state.player(seat);rules=self.service.rules
        def protected(t:Tile)->bool:
            # Okey ve gerçekten masaya işlenebilen taş, elde atılabilir normal
            # alternatif varken ASLA atılmaz.
            return rules._is_joker(t) or self.service.is_useful_table_tile(p,t)
        safe=[t for t in p.hand if not protected(t)]
        # Bazen botun elindeki her taş gerçekten masaya işleyebilir. Böyle bir
        # durumda +101'lik taşı körlemesine atmak yerine önce TEK bir işleme
        # hamlesi dene. Bu, botu akıllandırır ama eli bir anda boşaltmaz.
        if not safe and p.opened and len(p.hand)>1:
            moved=self.service.auto_layoff(seat,max_moves=1)
            if moved.ok and int((moved.payload or {}).get('processed',0) or 0)>0:
                p=self.state.player(seat)
                safe=[t for t in p.hand if not protected(t)]
        pool=safe if safe else [t for t in p.hand if not rules._is_joker(t)] or list(p.hand)
        if not pool:return ActionResult(False,'no_tile')

        def danger(t:Tile)->int:
            nt=rules._norm(t)
            interest=self.opponent_interest.get((nt.color.value if nt.color else 'x',int(nt.number or 0)),0)
            return interest*12

        # Orta/zor bot elindeki TAMAMLANMIŞ perleri ve çiftleri bozmaz: önce
        # hiçbir kombinasyona girmeyen "boş" taşları atar.
        in_meld:set[str]=set();in_pair:set[str]=set()
        if p.bot_level!='easy':
            try:
                for g in (find_series_groups(rules,p.hand,0,None,max(0,len(p.hand)-1)) or []):
                    in_meld.update(t.id for t in g)
            except Exception:
                pass
            try:
                for g in find_pairs(rules,p.hand) or []:
                    in_pair.update(t.id for t in g)
            except Exception:
                pass
        pair_plan=(not p.opened and len(in_pair)>=8) or p.opening_mode=='pairs'
        def structure(t:Tile)->int:
            if t.id in in_meld:return 60
            if t.id in in_pair:return 45 if pair_plan else 18
            return 0
        def feeds_next(t:Tile)->int:
            # Zor bot, sağındaki oyuncunun açtığı perlere işlenecek taşı vermez.
            if p.bot_level!='hard':return 0
            nxt=self.state.player((seat+1)%4)
            if not nxt.opened:return 0
            return 25 if any(m.meld_type!=MeldType.PAIR and rules.can_layoff(m,t)[0] for m in self.state.melds) else 0
        def cost(t:Tile):
            # Düşük skor = daha rahat atılabilir. Perler/çiftler, per/çift
            # potansiyeli, Turbo yıldızı, rakibe yarama ve rakip ilgisi.
            # Eşitlikte: açtıysa büyük sayıyı (ceza azalsın), açmadıysa
            # açılış puanına az katkı veren küçük sayıyı önce atar.
            n=int(rules._norm(t).number or 0)
            return (
                1 if self._is_turbo_star(t) else 0,
                structure(t)+self._tile_synergy(p.hand,t)+danger(t)+feeds_next(t),
                -n if p.opened else n,
            )

        if p.bot_level=='easy':
            # Kolay bot hâlâ hata yapabilir ama güvenli havuz dışına çıkmaz.
            ordered=sorted(pool,key=cost)
            pick=random.choice(ordered[:max(1,min(4,len(ordered)))])
        else:
            pick=sorted(pool,key=cost)[0]
        self.state.log.append(
            f'BOT_DISCARD_SCORE seat={seat} level={p.bot_level} tile={pick.id} safe={len(safe)}/{len(p.hand)} synergy={self._tile_synergy(p.hand,pick)}'
        )
        return self.discard(seat,pick.id)

    def bot_turn(self,seat:int):
        """Botun turunu bitirir. Canlı masada adımlar tek tek yayınlanır;
        testler ve devralma ise turu burada tamamlar."""
        if self.state.current_seat!=seat or not self.state.player(seat).bot:return
        for _ in range(8):
            if self.state.current_seat!=seat or self.state.phase not in ('draw','discard'):
                break
            p=self.state.player(seat)
            before=(self.state.phase,self.state.current_seat,len(p.hand),len(self.state.melds),len(self.state.stock))
            self._bot_step(seat)
            if self.state.current_seat!=seat or self.state.phase not in ('draw','discard'):
                break
            p=self.state.player(seat)
            after=(self.state.phase,self.state.current_seat,len(p.hand),len(self.state.melds),len(self.state.stock))
            if after==before:
                break

    def _bot_step(self,seat:int):
        """Tek görünür hamle. Çekmek, masaya bırakmak ve atmak ayrı karelerdir."""
        if not hasattr(self,'_bot_table_done'):
            self._bot_table_done=set();self._bot_hold_tile_id=None;self._bot_skip_left=False
        if self.state.current_seat!=seat or not self.state.player(seat).bot:return
        snapshot=copy.deepcopy(self.state)
        try:
            self._bot_turn_impl(seat)
            issues=self.audit_state()
        except Exception as e:  # pragma: no cover - savunma
            issues=[f'bot_exception:{e}']
        if not issues:
            if self.state.phase!='finished':self._set_turn_deadline()
            self.recalculate_turbo()
            return
        self._bot_table_done.discard(seat)
        self.state=snapshot
        self.service=GameService(self.state)
        self._assist_cache_key=None
        self.state.log.append(f'Bot hamlesi güvenli moda alındı: {issues[0]}')
        p=self.state.player(seat)
        if self.state.phase=='draw' and not self.draw(seat,'stock').ok:return
        if self.state.phase=='discard' and p.hand:self._bot_discard(seat)
        self._set_turn_deadline()

    def _bot_turn_impl(self,seat:int):
        if self.state.current_seat!=seat or not self.state.player(seat).bot:return
        if self.state.variant=='duz':
            self._duz_bot_turn(seat);self._check_one_tile_notice(seat);return
        p=self.state.player(seat)
        # AFK botu gerçek oyuncunun yerine yalnızca güvenli çek-at yapar.
        # Oyuncunun açma/işleme kararını hiçbir koşulda ele geçirmez.
        if p.bot_level=='afk':
            if self.state.phase=='draw':
                self.draw(seat,'stock');return
            if self.state.phase=='discard' and p.hand:self._bot_discard(seat)
            self._check_one_tile_notice(seat)
            return
        if self.state.phase=='draw':
            self._bot_table_done.discard(seat)
            took_left=False
            if not self._bot_skip_left:
                took_left=bool(self._bot_try_take_left(seat))
            self._bot_skip_left=False
            if not took_left and not self.draw(seat,'stock').ok:return
            return
        if seat not in self._bot_table_done:
            self._bot_table_done.add(seat)
            before_hand,before_melds,before_phase=len(p.hand),len(self.state.melds),self.state.phase
            self._bot_open_best(seat)
            if p.opened:
                guard=0
                while self._bot_try_reclaim_okey(seat) and guard<4:guard+=1
                self.service.auto_layoff(seat,max_moves={'easy':1,'medium':1,'hard':2}.get(p.bot_level,1))
            if p.pending_left_tile_id:
                self.return_left(seat,force=True)
                self._bot_table_done.discard(seat)
                # Aynı taşı tekrar soldan alma; sonraki vuruş desteden çeksin.
                self._bot_skip_left=True
                return
            if len(p.hand)!=before_hand or len(self.state.melds)!=before_melds or self.state.phase!=before_phase:
                return
        if self.state.phase=='discard' and p.hand:
            self._bot_discard(seat)
            self._bot_table_done.discard(seat)
        self._check_one_tile_notice(seat)

    def run_bots_until_human(self)->bool:
        if self.state.phase=='finished' or not self.state.started:
            return False
        seat=self.state.current_seat
        if not self.state.player(seat).bot:
            self.bot_next_action_at_ms=0
            return False
        now=int(time.time()*1000)
        if self.bot_next_action_at_ms and now<self.bot_next_action_at_ms:
            return False
        self._bot_step(seat)
        self.bot_next_action_at_ms=int(time.time()*1000)+self.bot_pace_ms
        return True

    def action(self,seat:int,kind:str,payload:dict)->ActionResult:
        if self.intro_until_ms and int(time.time()*1000)<self.intro_until_ms:return ActionResult(False,'round_intro')
        was_opened=self.state.player(seat).opened if seat in self.state.players else False
        # Tur süresi yalnız sıra ya da aşama değişince yenilenir (denetim 14.12):
        # eskiden her başarılı istek (ör. "Seri diz", hatta sırası olmayanınki)
        # süreyi sıfırlıyor, süre hiç dolmuyor, AFK botu devralamıyordu.
        turn_key_before=(self.state.current_seat,self.state.phase,self.state.turn_no)
        if kind=='start_match':return self.start_match(seat)
        if kind=='new_hand':return self.new_hand()
        if kind=='rematch':return self.rematch(bool(payload.get('to_waiting')))
        if kind=='return_to_game':return ActionResult(True,'human_restored')
        if self.state.phase=='waiting':return ActionResult(False,'match_not_started')
        if self.state.phase=='finished':return ActionResult(False,'game_finished')
        # Every authoritative action is atomic. A rule implementation must
        # never be able to lose/duplicate a tile and then merely return an
        # error to the client. Keep a tiny in-memory snapshot (106 tiles) and
        # roll back every rejected/exceptional/corrupt mutation.
        action_snapshot=copy.deepcopy(self.state)
        finish_guard_kinds={'open_series','open_pairs','add_pairs','auto_layoff','layoff','layoff_pair'}
        guard_snapshot=action_snapshot if kind in finish_guard_kinds else None
        duz_blocked={'open_series','open_pairs','add_pairs','auto_layoff','layoff','layoff_pair','undo_layoff','undo_opening','return_left'}
        if self.state.variant=='duz' and kind in duz_blocked:return ActionResult(False,'not_in_duz')
        try:
            if kind=='finish':
                r=self.duz_finish(seat,payload.get('tile_id','')) if self.state.variant=='duz' else ActionResult(False,'finish_only_duz')
            elif kind=='show_indicator':r=self.show_indicator(seat)
            elif kind=='draw_stock':r=self.draw(seat,'stock')
            elif kind=='take_left':r=self.draw(seat,'left')
            # Kural: alıp ıstakada deneyip yere bir şey koymadan geri bırakmak cezasızdır.
            elif kind=='return_left':r=self.return_left(seat)
            elif kind=='discard':r=self.discard(seat,payload.get('tile_id',''))
            elif kind=='open_series':
                manual=payload.get('groups')
                r=self.service.open_series(seat,manual) if manual else self.auto_open_series(seat)
            elif kind=='open_pairs':
                manual=payload.get('pairs')
                r=self.service.open_pairs(seat,manual) if manual else self.auto_open_pairs(seat)
            elif kind=='add_pairs':
                manual=payload.get('pairs')
                if manual:r=self.manual_add_pairs(seat,manual)
                elif not self.state.assisted:r=ActionResult(False,'manual_play_required')
                else:r=self.auto_add_pairs(seat)
            elif kind=='auto_layoff':r=self.service.auto_layoff(seat) if self.state.assisted else ActionResult(False,'manual_play_required')
            elif kind=='layoff':
                sw=payload.get('swap')
                r=self.service.layoff(seat,payload.get('tile_id',''),payload.get('meld_id',''),payload.get('side'),None if sw is None else bool(sw),payload.get('mate_id') or None)
            elif kind=='layoff_pair':r=self.service.layoff_pair(seat,payload.get('tile_id',''),payload.get('mate_id') or None)
            elif kind=='undo_layoff':r=self.service.undo_last_layoff(seat)
            elif kind=='undo_opening':r=self.service.undo_last_opening(seat)
            elif kind=='sort_series':r=self.sort_hand(seat,'series')
            elif kind=='sort_pairs':r=self.sort_hand(seat,'pairs')
            else:r=ActionResult(False,'unknown_action')
        except Exception as e:
            self.state=action_snapshot
            self.service=GameService(self.state)
            self._assist_cache_key=None
            code=str(e) if str(e) else 'rule_error';r=ActionResult(False,code)
        if not r.ok:
            # Services are expected to be transactional, but this hard guard
            # makes the room resilient to future regressions as well.
            self.state=action_snapshot
            self.service=GameService(self.state)
            self._assist_cache_key=None
        penalty_codes={
            'below_opening_threshold','invalid_meld','run_not_consecutive','run_color_mismatch',
            'run_duplicate_number','set_number_mismatch','set_duplicate_color','not_enough_pairs',
            'pair_mismatch','illegal_layoff','tile_does_not_replace_okey',
        }
        if r.ok and kind in finish_guard_kinds and len(self.state.player(seat).hand)<1:
            self.state=guard_snapshot
            self.service=GameService(self.state)
            self._assist_cache_key=None
            return ActionResult(False,'must_keep_finish_tile')
        # Reddedilen açma masayı değiştirmez; işlem zaten geri alındı.
        # Deneme cezası yazılmaz. Aynı geçersiz istek tekrarlanınca +101 birikmesin.
        # Okey alma, işler taş, okey atma ve yandan alıp kullanamama cezaları ayrıdır.
        if not r.ok and kind in ('open_series','open_pairs','add_pairs') and r.code in penalty_codes:
            payload_out=dict(r.payload or {})
            payload_out['rejected']=True
            r=ActionResult(False,r.code,payload_out)
        if r.ok and kind in ('open_series','open_pairs') and not was_opened and self.state.player(seat).opened:
            p=self.state.player(seat)
            value=p.opening_pairs if p.opening_mode=='pairs' else p.opening_score
            p.opened_turn=int(self.state.turn_no or 0)
            self._emit_table_event('opened',seat,f'{p.name} açtı',{'mode':p.opening_mode,'value':value})
        if r.ok and kind=='discard':
            self._check_one_tile_notice(seat)
            if self.state.phase!='finished' and self.state.player(self.state.current_seat).bot:
                self.bot_next_action_at_ms=int(time.time()*1000)+self.bot_pace_ms
        elif r.ok:
            self._check_one_tile_notice(seat)
        if r.ok:
            self.recalculate_turbo()
            if (self.state.current_seat,self.state.phase,self.state.turn_no)!=turn_key_before:self._set_turn_deadline()
            issues=self.audit_state()
            if issues:
                self.state=action_snapshot
                self.service=GameService(self.state)
                self._assist_cache_key=None
                return ActionResult(False,'state_invariant_error',{'issues':issues})
        return r

    def left_opening_opportunity(self,viewer:int)->dict|None:
        """Highlight left discard only if it creates an opening the current hand
        cannot already make. Available in every mode; never auto-takes the tile.
        """
        s=self.state
        if not s.started or s.phase!='draw' or s.current_seat!=viewer:
            return None
        p=s.player(viewer)
        if p.opened:
            return None
        left=(viewer-1)%4
        if not s.discard_piles[left]:
            return None

        # If the player can ALREADY open, do not mislabel the left tile as the
        # thing that "enables" opening.
        current_score,_,_,_,_=self._assisted_preview_cached(viewer)
        current_pair_count=len(find_pairs(self.service.rules,p.hand))
        current_pairs=pair_plan_including(self.service.rules,p.hand,minimum=s.min_opening_pairs)
        already=bool(current_score>=s.min_opening_score or current_pairs)

        tile=s.discard_piles[left][-1]
        hand=list(p.hand)+[tile]
        max_used=max(0,len(hand)-1)
        series=find_series_groups(
            self.service.rules,hand,
            minimum=s.min_opening_score,
            required_tile_id=tile.id,
            max_used=max_used
        )
        series_score=0
        if series:
            series_score=sum(self.service.rules.validate_meld(g).score for g in series)

        pairs=pair_plan_including(
            self.service.rules,hand,
            minimum=s.min_opening_pairs,
            required_id=tile.id
        )
        pair_count=len(pairs) if pairs else 0
        if already:
            # Zaten açabiliyor: soldaki taş ancak açılışı BÜYÜTÜYORSA (daha çok
            # seri puanı ya da bir çift daha) "işine yarar" diye parlar.
            if series and series_score<=current_score:series=None
            if pairs and pair_count<=current_pair_count:pairs=None
        if not series and not pairs:
            return None

        kind='both' if series and pairs else ('pairs' if pairs else 'series')
        return {
            'can_open':True,'tile_id':tile.id,'kind':kind,'improves':already,
            'current_series_score':current_score,'series_score':series_score,'series_gain':max(0,series_score-current_score),
            'current_pair_count':current_pair_count,'pair_count':pair_count,'pair_gain':max(0,pair_count-current_pair_count),
            'series_threshold':s.min_opening_score,'pair_threshold':s.min_opening_pairs,
        }

    def pending_left_opening_preview(self,viewer:int)->dict|None:
        """After the player takes the left discard, explain exactly what it
        changed.  This drives the bright `98 → 120` rack hint and also makes the
        mandatory-use tile explicit instead of showing a vague `101 açar`.
        """
        s=self.state
        if not s.started or s.phase!='discard' or s.current_seat!=viewer:return None
        p=s.player(viewer);required=p.pending_left_tile_id
        if p.opened or not required:return None
        tile=next((t for t in p.hand if t.id==required),None)
        if tile is None:return None
        without=[t for t in p.hand if t.id!=required]
        before_score,_=best_series_preview(self.service.rules,without,max(0,len(without)-1))
        before_pairs=len(find_pairs(self.service.rules,without))
        series=find_series_groups(self.service.rules,p.hand,minimum=s.min_opening_score,required_tile_id=required,max_used=max(0,len(p.hand)-1))
        with_score=sum(self.service.rules.validate_meld(g).score for g in series) if series else 0
        pairs=pair_plan_including(self.service.rules,p.hand,minimum=s.min_opening_pairs,required_id=required)
        pair_count=len(pairs) if pairs else 0
        can_series=bool(series and with_score>=s.min_opening_score)
        can_pairs=bool(pairs and pair_count>=s.min_opening_pairs)
        return {
            'tile_id':required,'must_use':True,'can_open':can_series or can_pairs,
            'kind':'both' if can_series and can_pairs else ('pairs' if can_pairs else ('series' if can_series else 'none')),
            'before_series_score':int(before_score),'with_left_series_score':int(with_score),
            'before_pair_count':int(before_pairs),'with_left_pair_count':int(pair_count),
            'series_threshold':s.min_opening_score,'pair_threshold':s.min_opening_pairs,
        }

    def _assisted_preview_cached(self,viewer:int):
        """Memoize the expensive max-score solver by exact hand/threshold state.
        Repeated state polls no longer recompute the whole search tree.
        """
        s=self.state
        p=s.player(viewer)
        key=(
            viewer,tuple(sorted(t.id for t in p.hand)),
            s.joker.joker_color.value,s.joker.joker_number,
            s.min_opening_score,s.min_opening_pairs,
        )
        # Görüntüleyen başına önbellek: 4 oyuncu sırayla sorgulayınca tek
        # girişli önbellek sürekli boşa düşüyordu (yük testinde CPU'nun ana yükü).
        cache=self.__dict__.setdefault('_assist_cache',{})
        hit=cache.get(key)
        if hit is not None:
            return hit
        max_used=max(0,len(p.hand)-1)
        assist_groups=find_series_groups(self.service.rules,p.hand,minimum=0,max_used=max_used) or []
        assist_groups=[self.service.rules.canonical_meld_order(g,self.service.rules.validate_meld(g).meld_type or MeldType.RUN) for g in assist_groups]
        assist_used={t.id for g in assist_groups for t in g}
        assist_score=sum(self.service.rules.validate_meld(g).score for g in assist_groups)
        # Sayaç en yüksek açılış puanını, dizme planı ise en çok kullanılan taşı
        # gösterir. İki amaç birbirini yanlışlıkla ezmez.
        preview_score,preview_used=best_series_preview(self.service.rules,p.hand,max_used)
        value=(preview_score,preview_used,assist_groups,list(assist_used),assist_score)
        if len(cache)>=16:cache.clear()
        cache[key]=value
        self._assist_cache_key=key
        self._assist_cache_value=value
        return value

    def available_actions(self,viewer:int)->dict[str,bool]:
        """Viewer-specific contextual controls backed by the real rule engine."""
        result={'open_series':False,'open_pairs':False,'add_pairs':False,'return_left':False,'undo_opening':False,'undo_layoff':False,'auto_layoff':False,'show_indicator':self.can_show_indicator(viewer)}
        s=self.state
        if s.variant=='duz':
            result['finish']=bool(s.started and s.phase=='discard' and s.current_seat==viewer and self.duz_options(viewer))
            return result
        if not s.started or s.phase!='discard' or s.current_seat!=viewer:return result
        p=s.player(viewer);required=p.pending_left_tile_id;max_used=max(0,len(p.hand)-1)
        # Most public-state updates have no forced left tile. Reuse the exact-hand
        # memoized solver instead of traversing the meld tree again for every
        # WebSocket revision; required-left states still run the constrained solver.
        cached_preview = self._assisted_preview_cached(viewer) if required is None else None
        if not p.opened:
            if required is None:
                score=int(cached_preview[0] or 0) if cached_preview else 0
                used=int(cached_preview[1] or 0) if cached_preview else 0
                assist_n=len(cached_preview[3]) if cached_preview else 0
                assist_score=int(cached_preview[4] or 0) if cached_preview else 0
                finish_open=bool(assist_score>0 and max_used>0 and assist_n==max_used and assist_score<s.min_opening_score)
                result['open_series']=bool((cached_preview and score>=s.min_opening_score and used<=max_used) or finish_open)
            else:
                ok_series=bool(find_series_groups(self.service.rules,p.hand,s.min_opening_score,required,max_used))
                if not ok_series:
                    alt=find_series_groups(self.service.rules,p.hand,s.min_opening_score,None,max_used)
                    ok_series=bool(alt and self.service.left_tile_usable_after(p,{t.id for g in alt for t in g},alt))
                result['open_series']=ok_series
            result['open_pairs']=bool(pair_plan_including(self.service.rules,p.hand,s.min_opening_pairs,required))
        else:
            if p.opening_mode=='series':
                if required is None:
                    result['open_series']=bool(cached_preview and cached_preview[2])
                else:
                    result['open_series']=bool(find_series_groups(self.service.rules,p.hand,0,required,max_used))
            # Masada çift alanı açıksa seriyle açan oyuncu da çift ekleyebilir.
            if p.opening_mode=='pairs':
                result['add_pairs']=bool(pair_plan_including(self.service.rules,p.hand,1,required))
            elif any(m.meld_type==MeldType.PAIR for m in s.melds):
                result['add_pairs']=bool(len(p.hand)>2 and pair_plan_including(self.service.rules,p.hand,1,required))
            # Yardımsız masada işleme elle yapılır: otomatik İŞLE yok.
            result['auto_layoff']=bool(s.assisted) and self.service.can_auto_layoff(viewer)
        result['return_left']=bool(required and any(t.id==required for t in p.hand) and not self.left_tile_locked_after_open(viewer))
        result['undo_opening']=p.turn_table_snapshot is not None or p.last_open_batch is not None
        result['undo_layoff']=p.last_layoff is not None
        return result

    def public_state(self,viewer:int=0):
        s=self.state
        def player(p:PlayerState):
            return {'seat':p.seat,'name':p.name,'hand_count':len(p.hand),'opened':p.opened,'opening_mode':p.opening_mode,'opening_score':p.opening_score,'opening_pairs':p.opening_pairs,'penalty':p.penalty,'penalty_log':penalty_reasons(p),'bot':p.bot,'bot_level':p.bot_level,'pending_left_tile_id':p.pending_left_tile_id,'can_undo_layoff':p.last_layoff is not None,'can_undo_opening':p.turn_table_snapshot is not None or p.last_open_batch is not None,
                    'turbo_star_count':sum(1 for t in p.hand if self._is_turbo_star(t)) if p.seat==viewer else None,'rack_value':self._rack_value(p.seat) if p.seat==viewer else None,
                    'hand':[_serialize_tile(t,s.joker,s.turbo) for t in p.hand] if p.seat==viewer else []}
        viewer_p=s.player(viewer)
        # +101 risk marker is a RULE warning, not an assisted solver hint.
        # Therefore it is visible in both Yardımlı and Yardımsız modes: a real
        # okey or a tile that can legally be processed on the exposed table is
        # penalised if discarded (unless it is the actual finishing discard).
        active_turn=bool(s.started and s.current_seat==viewer)
        active_assist=bool(s.assisted and active_turn)
        # İşlenebilir taşlar (masadaki perlere eklenebilen + okey) sıra kimde
        # olursa olsun gösterilir; istemci taşın oyuğunu kırmızı yakar.
        penalty_tiles=[t.id for t in viewer_p.hand if (self.service.rules._is_joker(t) or self.service.is_useful_table_tile(viewer_p,t))] if (s.started and s.phase not in ('waiting','finished')) else []
        # Son taşla bitiş +101 değildir. "Bu taş işler" uyarısı bu taşta çıkmaz.
        if len(viewer_p.hand)<=1:
            penalty_tiles=[]
        useful=list(penalty_tiles) if active_assist else []
        # Sayaçlar (AÇILIŞ x/101, ÇİFT x/5) sıra kimde olursa olsun yardımlı
        # modda her zaman hesaplanır; yalnız ipucu/parlama sıra sendeyken verilir.
        counters_live=bool(s.assisted and s.started and s.phase not in ('waiting','finished') and s.variant!='duz')
        if counters_live:
            preview_score,preview_used,assist_groups,assist_used,assist_score=self._assisted_preview_cached(viewer)
            preview_pairs=len(find_pairs(self.service.rules,viewer_p.hand))
        else:
            preview_score,preview_used,assist_groups,assist_used,assist_score=0,0,[],[],0
            preview_pairs=0
        left_opportunity=self.left_opening_opportunity(viewer) if active_assist and s.variant!='duz' else None
        duz_finish_ids=list(self.duz_options(viewer).keys()) if (s.variant=='duz' and active_turn and s.phase=='discard') else []
        left_useful_tile_id=None
        left_useful_reason=None
        if s.assisted and s.started and s.phase=='draw' and s.current_seat==viewer and s.variant=='duz':
            # Klasik Okey: soldan almak serbest; taş elindeki iki taşla geçerli bir
            # üçlü (seri ya da aynı sayı) kuruyorsa ya da eli bitiriyorsa parlar.
            left=(viewer-1)%4
            if s.discard_piles[left]:
                lt=s.discard_piles[left][-1]
                rules=self.service.rules
                if rules._is_joker(lt):
                    left_useful_tile_id=lt.id;left_useful_reason='OKEY!'
                else:
                    hand=[t for t in viewer_p.hand if not rules._is_joker(t)]
                    found=False
                    for i in range(len(hand)):
                        for j in range(i+1,len(hand)):
                            try:
                                if rules.validate_meld([lt,hand[i],hand[j]]).valid:found=True;break
                            except Exception:
                                continue
                        if found:break
                    if found:left_useful_tile_id=lt.id;left_useful_reason='İŞİNE YARAR'
                    # Bu taşla el bitiyorsa en güçlü uyarı.
                    try:
                        if duz_finish_options(rules,list(viewer_p.hand)+[lt]):left_useful_tile_id=lt.id;left_useful_reason='AL VE BİTİR!'
                    except Exception:
                        pass
        if s.assisted and s.started and s.phase=='draw' and s.current_seat==viewer and s.variant!='duz':
            left=(viewer-1)%4
            if s.discard_piles[left]:
                lt=s.discard_piles[left][-1]
                # Strict hint engine: do NOT glow just because the tile can form
                # some tiny 3-run/pair in the rack. Before opening it must create
                # a LEGAL opening (101 or required pair count) with that left tile.
                # After opening it must be processable on the exposed table now.
                if viewer_p.opened and self._can_use_left_tile(viewer,lt):
                    left_useful_tile_id=lt.id
                    left_useful_reason='İŞLENİR'
                elif not viewer_p.opened and left_opportunity and left_opportunity.get('tile_id')==lt.id:
                    left_useful_tile_id=lt.id
                    kind=str(left_opportunity.get('kind') or '')
                    tail='İŞİNE YARAR' if left_opportunity.get('improves') else None
                    if tail and kind in ('series','both'):
                        left_useful_reason=f"{int(left_opportunity.get('current_series_score',0) or 0)} → {int(left_opportunity.get('series_score',0) or 0)} • {tail}"
                    elif tail:
                        left_useful_reason=f"{int(left_opportunity.get('current_pair_count',0) or 0)}/5 → {int(left_opportunity.get('pair_count',0) or 0)}/5 • {tail}"
                    elif kind in ('series','both') and int(left_opportunity.get('series_score',0) or 0)>0:
                        left_useful_reason=f"{int(left_opportunity.get('current_series_score',0) or 0)} → {int(left_opportunity.get('series_score',0) or 0)} • AÇAR"
                    elif kind in ('pairs','both'):
                        left_useful_reason=f"{int(left_opportunity.get('current_pair_count',0) or 0)}/5 → {int(left_opportunity.get('pair_count',0) or 0)}/5 • ÇİFT AÇAR"
                    else:
                        left_useful_reason='AÇILIŞ YAPAR'
        pending_left_preview=self.pending_left_opening_preview(viewer) if s.assisted and s.variant!='duz' else None
        if s.variant=='duz':penalty_tiles=[];useful=[]
        # Yardımsız masa: işler taş / işe yarar taş ipucu verilmez (101 ve Klasik).
        if not s.assisted:penalty_tiles=[];useful=[]
        return {'room_id':s.room_id,'game_type':('duz' if s.variant=='duz' else 'okey101'),'duz_finish_tile_ids':duz_finish_ids if s.assisted else [],'duz_can_finish':bool(duz_finish_ids),'available_actions':self.available_actions(viewer),'left_opening_opportunity':left_opportunity,'pending_left_opening':pending_left_preview,'left_useful_tile_id':left_useful_tile_id,'left_useful_reason':left_useful_reason,'penalty_tile_ids':penalty_tiles,'okey_risk_meld_ids':self.okey_risk_meld_ids(viewer) if viewer in s.players else [],'opening_preview_score':preview_score,'opening_preview_used':preview_used,'opening_preview_pairs':preview_pairs,
                'assisted_series_score':assist_score,'assisted_series_groups':[[t.id for t in g] for g in assist_groups],
                'assisted_series_used_ids':list(assist_used),'current_seat':s.current_seat,'starter_seat':s.starter_seat,'phase':s.phase,'winner_seat':s.winner_seat,'turn_no':s.turn_no,'stock_count':s.stock_count,'useful_tile_ids':useful,'round_scores':{str(k):v for k,v in s.round_scores.items()},'round_team_scores':{str(k):v for k,v in self.team_score_map(s.round_scores).items()},'round_breakdown':{str(k):v for k,v in s.round_breakdown.items()},'round_end_reason':s.round_end_reason,
                'indicator':_serialize_tile(s.indicator,s.joker,s.turbo) if s.indicator else {'id':'indicator','n':s.joker.indicator_number,'c':s.joker.indicator_color.value,'joker':False,'fake':False},'joker':{'c':s.joker.joker_color.value,'n':s.joker.joker_number},
                'multiplier':s.multiplier,'turbo_stars_on_table':s.turbo_stars_on_table,'turbo_star_number':s.joker.joker_number,
                'entry_fee':s.entry_fee,'pot':s.pot,'assisted':s.assisted,'room_name':s.room_name,'turbo':s.turbo,'game_mode':('turbo' if s.turbo else 'standard'),'team_mode':s.team_mode,
                'started':s.started,'turn_seconds':s.turn_seconds,'turn_deadline_ms':s.turn_deadline_ms,'intro_until_ms':self.intro_until_ms,
                'variant':s.variant,'min_opening_score':s.min_opening_score,'min_opening_pairs':s.min_opening_pairs,'round_index':s.round_index,'max_rounds':s.max_rounds,'total_scores':{str(k):v for k,v in s.total_scores.items()},'team_total_scores':{str(k):v for k,v in self.team_score_map(s.total_scores).items()},'match_finished':s.match_finished,'round_finish_flags':dict(s.round_finish_flags),'round_history':list(s.round_history),
                'players':[player(s.players[i]) for i in range(4)],'melds':[{'id':m.id,'owner_seat':m.owner_seat,'kind':m.meld_type.value,'tiles':[_serialize_tile(t,s.joker,s.turbo) for t in m.tiles]} for m in s.melds],
                # UI receives a compact discard trail for every player. The last
                # item is always the live/takeable discard; older items are only
                # visual history and are never accepted as a draw source.
                'discards':{str(i):_serialize_tile(v[-1],s.joker,s.turbo) if v else None for i,v in s.discard_piles.items()},
                'discard_trails':{str(i):[_serialize_tile(t,s.joker,s.turbo) for t in v[-4:]] for i,v in s.discard_piles.items()},
                'discard_meta':{str(i):s.discard_meta.get(i,{}) for i in range(4)},'last_event':s.last_event,'events':s.event_history[-24:],'log':s.log[-8:]}

ROOMS:dict[str,Room]={}
def new_room(seed:int|None=None,variant:str='non_fold',**kwargs)->Room:
    r=Room(seed,variant,**kwargs);ROOMS[r.state.room_id]=r;return r
