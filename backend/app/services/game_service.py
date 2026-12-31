from __future__ import annotations
from uuid import uuid4
from dataclasses import dataclass
from app.domain.models import TableState, Meld, MeldType
from app.domain.rules import Rules101, RuleError
from app.services.penalties import add_penalty

@dataclass(slots=True)
class ActionResult:
    ok: bool
    code: str='ok'
    payload: dict|None=None

class GameService:
    def __init__(self,state:TableState):
        self.state=state; self.rules=Rules101(state.joker)

    def _assert_turn(self,seat:int):
        if seat!=self.state.current_seat: raise RuleError('not_your_turn')

    @staticmethod
    def _flat_unique(groups:list[list[str]])->bool:
        ids=[x for g in groups for x in g]
        return len(ids)==len(set(ids))

    def _must_keep_finish_tile(self, hand_count:int, used_count:int)->bool:
        # 101'de bitiş son taşı atarak yapılır; açma/işleme ile 0 taş bırakılamaz.
        return hand_count-used_count >= 1

    def _clear_left_if_used(self,p, used:set[str]):
        if p.pending_left_tile_id and p.pending_left_tile_id in used:
            # İşlemeyle kullanıldıysa hatırla: işleme geri alınırsa zorunluluk geri gelir.
            p.last_layoff_left=(p.pending_left_tile_id,p.pending_left_from_seat)
            p.pending_left_tile_id=None; p.pending_left_from_seat=None


    def _best_ordered_melds(self,tiles:list)->list[list]:
        """Sırası korunan taş dizisini ardışık geçerli perlere böler (en yüksek
        toplam). İstemcideki series_score.dart bestOrderedMeldScore ile aynıdır."""
        n=len(tiles);memo:dict[int,tuple[int,list]]={}
        def solve(i:int)->tuple[int,list]:
            if i>=n:return 0,[]
            if i in memo:return memo[i]
            best=solve(i+1)
            for end in range(i+2,n):
                cand=tiles[i:end+1]
                r=self.rules.validate_meld(cand)
                if not r.valid:continue
                rest=solve(end+1)
                if r.score+rest[0]>best[0]:best=(r.score+rest[0],[list(cand)]+rest[1])
            memo[i]=best
            return best
        return solve(0)[1]

    def _fit_manual_series_finish_tile(self,p,resolved:list[list],threshold:int|None)->list[list]|None:
        """Keep manual rack intent while guaranteeing one final discard tile.

        The client may visually place a loose finish tile directly beside a
        3/4+ tile meld. Older parsing swallowed that loose tile into the open
        payload, so the server rejected the whole action as must_keep_finish_tile.
        Try only order-preserving trims/subsets; never run the auto solver or
        move a joker into another meld.
        """
        hand_ids={t.id for t in p.hand}
        def acceptable(groups:list[list])->bool:
            if not groups:return False
            used={t.id for g in groups for t in g}
            if len(used)>=len(hand_ids):return False
            if p.pending_left_tile_id and p.pending_left_tile_id not in used and not self.left_tile_usable_after(p,used,groups):return False
            if not p.opened:
                r=self.rules.validate_series_opening(groups,self.state.min_opening_score if threshold is None else threshold)
                return bool(r.valid)
            return all(self.rules.validate_meld(g).valid for g in groups)
        if acceptable(resolved):return resolved
        # X/101 göstergesiyle aynı: her ıstaka grubu soldan sağa sırası bozulmadan
        # en yüksek puanlı geçerli perlere bölünür, per olmayan dağınık taşlar elde
        # kalır (ör. "9 6 6 9 5" ya da serinin yanına konmuş tek taş).
        partitioned=[m for g in resolved for m in self._best_ordered_melds(g)]
        if partitioned and acceptable(partitioned):return partitioned
        # First remove exactly one visually-adjacent loose tile. Prefer the end
        # of the last group because that most closely matches physical rack use.
        for gi in range(len(resolved)-1,-1,-1):
            g=resolved[gi]
            if len(g)<=3:continue
            for ti in range(len(g)-1,-1,-1):
                cand=[list(x) for x in resolved]
                cand[gi]=[t for j,t in enumerate(g) if j!=ti]
                if acceptable(cand):return cand
        # If the final contiguous segment was actually the loose remainder,
        # leave that whole group in hand rather than inventing a new layout.
        for gi in range(len(resolved)-1,-1,-1):
            cand=[list(x) for j,x in enumerate(resolved) if j!=gi]
            if acceptable(cand):return cand
        return None

    def _new_meld_id(self,seat:int,kind:str)->str:
        """Kimlik her elde ve her açılışta yenidir: telefon perin yerini kimliğiyle
        hatırlar, aynı ad tekrar gelirse yeni perler önceki elin yerine gidiyordu."""
        return f'{seat}-{kind}-{len(self.state.melds)}-{uuid4().hex[:8]}'

    def _begin_table_transaction(self,p):
        """Masaya yapılan ilk hamleden önce tam tur fotoğrafını bir kez al."""
        if p.turn_table_snapshot is not None:return
        p.turn_table_snapshot={
            'hand':list(p.hand),
            'melds':[Meld(m.id,m.owner_seat,m.meld_type,list(m.tiles)) for m in self.state.melds],
            'opened':p.opened,
            'opening_mode':p.opening_mode,
            'opening_score':p.opening_score,
            'opening_pairs':p.opening_pairs,
            'min_score':self.state.min_opening_score,
            'min_pairs':self.state.min_opening_pairs,
            'pending_left_tile_id':p.pending_left_tile_id,
            'pending_left_from_seat':p.pending_left_from_seat,
            # Okey alma +101'i bu turda yazılır. Geri topla taşı masaya iade
            # edince ceza da silinir; aynı okeyi tekrar almak 101'i katlamaz.
            'penalties':{
                seat:{
                    'penalty':int(pl.penalty),
                    'penalty_log':[dict(row) for row in (pl.penalty_log or [])],
                }
                for seat,pl in self.state.players.items()
            },
            'turn_okey_taken_ids':list(getattr(p,'turn_okey_taken_ids',None) or []),
        }

    def _remember_open_batch(self,p:PlayerState,meld_ids:list[str],tiles:list[Tile],prev:dict):
        p.last_open_batch={
            'meld_ids':list(meld_ids),
            'tile_ids':[t.id for t in tiles],
            'prev_opened':prev['opened'],
            'prev_mode':prev['opening_mode'],
            'prev_score':prev['opening_score'],
            'prev_pairs':prev['opening_pairs'],
            'prev_min_score':prev['min_score'],
            'prev_min_pairs':prev['min_pairs'],
        }

    def undo_last_opening(self,seat:int)->ActionResult:
        self._assert_turn(seat)
        p=self.state.player(seat)
        full=p.turn_table_snapshot
        if full is not None:
            before=len(p.hand)
            p.hand=list(full['hand'])
            self.state.melds=[Meld(m.id,m.owner_seat,m.meld_type,list(m.tiles)) for m in full['melds']]
            p.opened=bool(full['opened'])
            p.opening_mode=full['opening_mode']
            p.opening_score=int(full['opening_score'])
            p.opening_pairs=int(full['opening_pairs'])
            self.state.min_opening_score=int(full['min_score'])
            self.state.min_opening_pairs=int(full['min_pairs'])
            p.pending_left_tile_id=full['pending_left_tile_id']
            p.pending_left_from_seat=full['pending_left_from_seat']
            for taken_seat,row in (full.get('penalties') or {}).items():
                other=self.state.player(int(taken_seat))
                other.penalty=int(row.get('penalty') or 0)
                other.penalty_log=[dict(item) for item in (row.get('penalty_log') or [])]
            p.turn_okey_taken_ids=list(full.get('turn_okey_taken_ids') or [])
            p.turn_table_snapshot=None
            p.last_open_batch=None
            p.last_layoff=None
            return ActionResult(True,'opening_undone',{'returned':max(0,len(p.hand)-before),'all':True})
        self._revert_turn_okey_takes(p)
        snap=p.last_open_batch
        if not snap:return ActionResult(False,'no_opening_to_undo')
        ids=set(snap['meld_ids'])
        owned=[m for m in self.state.melds if m.id in ids and m.owner_seat==seat]
        if len(owned)!=len(ids):return ActionResult(False,'opening_changed_cannot_undo')
        returned=[t for m in owned for t in m.tiles]
        self.state.melds=[m for m in self.state.melds if m.id not in ids]
        p.hand.extend(returned)
        p.opened=bool(snap['prev_opened'])
        p.opening_mode=snap['prev_mode']
        p.opening_score=int(snap['prev_score'])
        p.opening_pairs=int(snap['prev_pairs'])
        self.state.min_opening_score=int(snap['prev_min_score'])
        self.state.min_opening_pairs=int(snap['prev_min_pairs'])
        p.last_open_batch=None
        p.last_layoff=None
        return ActionResult(True,'opening_undone',{'returned':len(returned)})

    def _charge_okey_taken(self, seat:int, owner_seat:int, tile_id:str)->None:
        """Aynı fiziksel okey aynı turda bir kez +101 yazar.

        Geri topla cezayı ve bu listeyi siler; taş yeniden alınırsa yine tam 101 olur, katlanmaz.
        """
        actor=self.state.player(seat)
        taken=[str(x) for x in (getattr(actor,'turn_okey_taken_ids',None) or [])]
        if str(tile_id) in taken:
            return
        add_penalty(self.state, owner_seat, 'okey_taken', 101, by=seat, emit=True, tile_id=str(tile_id))
        taken.append(str(tile_id))
        actor.turn_okey_taken_ids=taken

    def _revert_turn_okey_takes(self, actor)->None:
        """Fotoğraf yoksa: bu tur yazılan okey cezalarını taş kimliğinden geri al."""
        ids={str(x) for x in (getattr(actor,'turn_okey_taken_ids',None) or [])}
        if not ids:
            return
        seat=int(actor.seat)
        for other in self.state.players.values():
            kept=[]
            dropped=0
            for row in list(other.penalty_log or []):
                if row.get('reason')=='okey_taken' and str(row.get('tile_id') or '') in ids and int(row.get('by') if row.get('by') is not None else -1)==seat:
                    dropped+=int(row.get('amount') or 0)
                    continue
                kept.append(row)
            if dropped:
                other.penalty_log=kept
                other.penalty=max(0, int(other.penalty)-dropped)
        actor.turn_okey_taken_ids=[]

    def open_series(self,seat:int, groups:list[list[str]], min_score:int|None=None)->ActionResult:
        self._assert_turn(seat)
        p=self.state.player(seat)
        if not groups or not self._flat_unique(groups):return ActionResult(False,'duplicate_or_empty_groups')
        byid={t.id:t for t in p.hand}
        try: resolved=[[byid[x] for x in g] for g in groups]
        except KeyError:return ActionResult(False,'tile_not_in_hand')
        threshold=self.state.min_opening_score if min_score is None else min_score
        fitted=self._fit_manual_series_finish_tile(p,resolved,threshold)
        if fitted is not None:resolved=fitted
        used={t.id for g in resolved for t in g}
        if not self._must_keep_finish_tile(len(p.hand),len(used)):return ActionResult(False,'must_keep_finish_tile')

        prev={'opened':p.opened,'opening_mode':p.opening_mode,'opening_score':p.opening_score,
              'opening_pairs':p.opening_pairs,'min_score':self.state.min_opening_score,'min_pairs':self.state.min_opening_pairs}

        if not p.opened:
            r=self.rules.validate_series_opening(resolved,threshold)
            # Eşik 140, eldeki perler 120 ve perlerin dışında yalnız bitiş taşı kaldıysa
            # açılış engellenmez. Katlamalı masada bu alt-eşik açılış sonraki barajı yükseltmez.
            finish_below=(not r.valid and r.reason=='below_opening_threshold' and int(r.score)>0 and len(p.hand)-len(used)==1)
            if not r.valid and not finish_below:return ActionResult(False,r.reason,{'score':r.score,'required':threshold})
            if p.pending_left_tile_id and p.pending_left_tile_id not in used and not self.left_tile_usable_after(p,used,resolved):
                return ActionResult(False,'left_tile_must_be_in_opening')
            self._begin_table_transaction(p)
            p.opened=True;p.opening_mode='series';p.opening_score=r.score
            if self.state.variant=='fold' and not finish_below: self.state.min_opening_score=max(self.state.min_opening_score,r.score+1)
            payload={'score':r.score,'opening':True,'next_min_score':self.state.min_opening_score,'finish_open_below_threshold':finish_below}
        else:
            if p.opening_mode!='series':return ActionResult(False,'wrong_opening_mode')
            score=0
            for g in resolved:
                vr=self.rules.validate_meld(g)
                if not vr.valid:return ActionResult(False,'invalid_meld')
                score+=vr.score
            if p.pending_left_tile_id and p.pending_left_tile_id not in used:
                return ActionResult(False,'left_tile_must_be_used')
            self._begin_table_transaction(p)
            payload={'score':score,'opening':False,'added_melds':len(resolved)}

        p.hand=[t for t in p.hand if t.id not in used]
        created=[]
        for g in resolved:
            vr=self.rules.validate_meld(g)
            kind=vr.meld_type or MeldType.RUN
            # Masa üstü daima mantıklı okunur: 9-7-8 gibi dağınık açılmaz.
            # Gerçek okey de temsil ettiği eksik pozisyona yerleşir.
            ordered=self.rules.canonical_meld_order(g,kind)
            mid=self._new_meld_id(seat,'series')
            self.state.melds.append(Meld(mid,seat,kind,ordered));created.append(mid)
        self._clear_left_if_used(p,used)
        self._remember_open_batch(p,created,[t for g in resolved for t in g],prev)
        return ActionResult(True,payload=payload)


    def open_pairs(self,seat:int,pairs:list[list[str]])->ActionResult:
        self._assert_turn(seat)
        p=self.state.player(seat)
        if not pairs or not self._flat_unique(pairs):return ActionResult(False,'duplicate_or_empty_groups')
        byid={t.id:t for t in p.hand}
        try: resolved=[[byid[x] for x in g] for g in pairs]
        except KeyError:return ActionResult(False,'tile_not_in_hand')
        if any(len(pair)!=2 for pair in resolved):return ActionResult(False,'pair_size')
        used={x for g in pairs for x in g}
        if not self._must_keep_finish_tile(len(p.hand),len(used)):return ActionResult(False,'must_keep_finish_tile')

        prev={'opened':p.opened,'opening_mode':p.opening_mode,'opening_score':p.opening_score,
              'opening_pairs':p.opening_pairs,'min_score':self.state.min_opening_score,'min_pairs':self.state.min_opening_pairs}

        if not p.opened:
            minimum=self.state.min_opening_pairs
            r=self.rules.validate_pair_opening(resolved,minimum)
            if not r.valid:return ActionResult(False,r.reason,{'required':minimum})
            if p.pending_left_tile_id and p.pending_left_tile_id not in used:
                return ActionResult(False,'left_tile_must_be_in_opening')
            self._begin_table_transaction(p)
            p.opened=True;p.opening_mode='pairs';p.opening_score=r.score;p.opening_pairs=len(resolved)
            if self.state.variant=='fold': self.state.min_opening_pairs=max(self.state.min_opening_pairs,len(resolved)+1)
            payload={'pairs':len(resolved),'score':r.score,'opening':True,'next_min_pairs':self.state.min_opening_pairs}
        else:
            if p.opening_mode!='pairs':return ActionResult(False,'wrong_opening_mode')
            for pair in resolved:
                if not self.rules.validate_pair(pair).valid:return ActionResult(False,'pair_mismatch')
            if p.pending_left_tile_id and p.pending_left_tile_id not in used:
                return ActionResult(False,'left_tile_must_be_used')
            self._begin_table_transaction(p)
            payload={'pairs':len(resolved),'opening':False,'added_pairs':len(resolved)}

        p.hand=[t for t in p.hand if t.id not in used]
        created=[]
        for g in resolved:
            mid=self._new_meld_id(seat,'pair')
            self.state.melds.append(Meld(mid,seat,MeldType.PAIR,list(g)));created.append(mid)
        self._clear_left_if_used(p,used)
        self._remember_open_batch(p,created,[t for g in resolved for t in g],prev)
        return ActionResult(True,payload=payload)


    def _same_team(self,a:int,b:int)->bool:
        mode=getattr(self.state,'team_mode','solo')
        return mode=='paired' and (a%2)==(b%2)

    def replace_table_okey(self,seat:int,tile_id:str,meld_id:str)->ActionResult:
        """Masadaki gerçek okeyi, temsil ettiği gerçek taşla değiştirip okeyi ele alma."""
        self._assert_turn(seat)
        p=self.state.player(seat)
        if not p.opened:return ActionResult(False,'must_open_first')
        tile=next((t for t in p.hand if t.id==tile_id),None)
        meld=next((m for m in self.state.melds if m.id==meld_id),None)
        if not tile or not meld:return ActionResult(False,'missing_tile_or_meld')
        # A tile taken from the left discard is a turn obligation: the first
        # table move must consume that exact physical tile. Do not let a client
        # process another rack tile first and keep the left tile pending.
        if p.pending_left_tile_id and p.pending_left_tile_id!=tile_id:
            return ActionResult(False,'must_use_left_tile')
        if self.rules._is_joker(tile):return ActionResult(False,'cannot_replace_okey_with_okey')
        joker_positions=[i for i,t in enumerate(meld.tiles) if self.rules._is_joker(t)]
        if not joker_positions:return ActionResult(False,'no_okey_on_meld')
        for i in joker_positions:
            candidate=list(meld.tiles);reclaimed=candidate[i];candidate[i]=tile
            if meld.meld_type==MeldType.PAIR:
                if not self._pair_okey_replaceable(meld,tile):continue
                self._begin_table_transaction(p)
                meld.tiles=candidate
                p.hand=[t for t in p.hand if t.id!=tile_id]
                p.hand.append(reclaimed)
                self._clear_left_if_used(p,{tile_id})
                p.last_layoff=None
                p.last_open_batch=None
                owner=getattr(meld,'owner_seat',None)
                penalized=None
                if owner is not None and owner!=seat and not self._same_team(owner,seat):
                    self._charge_okey_taken(seat,owner,reclaimed.id);penalized=owner
                return ActionResult(True,'okey_reclaimed',{'reclaimed_okey_id':reclaimed.id,'meld_id':meld_id,'replacement_tile_id':tile_id,'position':i,'penalized_seat':penalized})
            vr=self.rules.validate_meld(candidate)
            # Gruplarda okey ancak dört renk tamamlanınca alınır (ör. 12'lerde okey varsa grup 4'lü olmalı).
            if meld.meld_type==MeldType.SET and len(candidate)<4:continue
            if vr.valid and (vr.meld_type==meld.meld_type or meld.meld_type in (MeldType.RUN,MeldType.SET)):
                # Sıra korunur: taş tam okeyin bulunduğu yuvaya girer.
                self._begin_table_transaction(p)
                meld.tiles=self.rules.canonical_meld_order(candidate,meld.meld_type)
                p.hand=[t for t in p.hand if t.id!=tile_id]
                p.hand.append(reclaimed)
                self._clear_left_if_used(p,{tile_id})
                p.last_layoff=None
                p.last_open_batch=None
                # Okeyi yere koyan rakip 101 ceza yer (kendi ya da eşinin okeyi cezasız).
                owner=getattr(meld,'owner_seat',None)
                penalized=None
                if owner is not None and owner!=seat and not self._same_team(owner,seat):
                    self._charge_okey_taken(seat,owner,reclaimed.id);penalized=owner
                return ActionResult(True,'okey_reclaimed',{'reclaimed_okey_id':reclaimed.id,'meld_id':meld_id,'replacement_tile_id':tile_id,'position':i,'penalized_seat':penalized})
        return ActionResult(False,'tile_does_not_replace_okey')

    def left_tile_usable_after(self,p,used:set,new_groups:list)->bool:
        """Soldan alınan taş açılış perlerinde değilse, aynı tur içinde hâlâ
        kullanılabiliyor mu? (Yeni/eski bir pere işlenebilir ya da elindeki
        eşiyle çift olarak eklenebilir.) Kullanılmadan taş atılamaz; bu yüzden
        açılışa ancak taş gerçekten kullanılabiliyorsa izin verilir."""
        tid=p.pending_left_tile_id
        if not tid or tid in used:return True
        tile=next((t for t in p.hand if t.id==tid),None)
        if tile is None:return True
        remaining=[t for t in p.hand if t.id not in used and t.id!=tid]
        if not remaining:return False  # bitiş için atılacak bir taş kalmalı
        if self._matching_open_pair(tile) is not None:return True
        if self._pair_area_open() and len(remaining)>=2:
            if any(self.rules.validate_pair([tile,o]).valid for o in remaining):return True
        for m in self.state.melds:
            if m.meld_type!=MeldType.PAIR and self.rules.can_layoff(m,tile)[0]:return True
        if self._find_left_chain(p,tile,remaining) is not None:return True
        for g in new_groups:
            vr=self.rules.validate_meld(g)
            if not vr.valid:continue
            fake=Meld('tmp',-1,vr.meld_type or MeldType.RUN,self.rules.canonical_meld_order(g,vr.meld_type or MeldType.RUN))
            if self.rules.can_layoff(fake,tile)[0]:return True
        return False

    def _pair_area_open(self)->bool:
        return any(m.meld_type==MeldType.PAIR for m in self.state.melds)

    def _find_exact_pair_mate(self,p:PlayerState,tile:Tile,okey_ok:bool=False)->Tile|None:
        """Taşın elindeki eşi. Okeyin eşini oyuncu seçer: burada okey ne aranan
        taş ne de eş olur. Eskiden okey çift alanına bırakılınca ıstakadaki İLK
        taşla, 8 bırakılınca gerçek 8 dururken okeyle eşleşiyordu (sahip
        bildirimi 29.12.2026). [okey_ok]: süre dolunca zorunlu taşı kurtarırken."""
        joker=self.rules._is_joker
        for other in p.hand:
            if other.id!=tile.id and not joker(other) and not joker(tile) and self.rules.validate_pair([tile,other]).valid:return other
        if okey_ok:
            for other in p.hand:
                if other.id!=tile.id and self.rules.validate_pair([tile,other]).valid:return other
        return None

    # ------------------------------------------- Soldan alınan taşa yol açma
    def _run_span(self,tiles:list)->tuple|None:
        """Yerdeki serinin (renk, ilk sayı, son sayı) değeri."""
        if not self.rules.ordered_run(tiles):return None
        k,t=next((k,t) for k,t in enumerate(tiles) if not self.rules._is_joker(t))
        n=self.rules._norm(t);start=int(n.number or 0)-k
        return n.color,start,start+len(tiles)-1

    def _left_chain(self,p:PlayerState,meld:Meld,tile:Tile,hand:list|None=None,okey_ok:bool=False)->list|None:
        """[tile] bu seriye ancak aradaki taşlar konunca giriyorsa o taşlar,
        serinin ucundan başlayarak. Ör. yerde sarı 10-11-12, elde sarı 9, soldan
        sarı 8 → [9]. Yol yoksa None."""
        if meld.meld_type!=MeldType.RUN or self.rules._is_joker(tile):return None
        span=self._run_span(meld.tiles);t=self.rules._norm(tile);n=int(t.number or 0)
        if span is None or t.color!=span[0]:return None
        if n>span[2]:need=list(range(span[2]+1,n))
        elif n<span[1]:need=list(range(span[1]-1,n,-1))
        else:return None
        pool=[x for x in (p.hand if hand is None else hand) if x.id!=tile.id];out=[]
        for want in need:
            pick=next((x for x in pool if not self.rules._is_joker(x) and self.rules._norm(x).color==span[0] and int(self.rules._norm(x).number or 0)==want),None)
            if pick is None and okey_ok:pick=next((x for x in pool if self.rules._is_joker(x)),None)
            if pick is None:return None
            pool.remove(pick);out.append(pick)
        # Bitiş için atılacak en az bir taş elde kalmalı.
        return out if pool else None

    def _find_left_chain(self,p:PlayerState,tile:Tile,hand:list|None=None)->tuple[Meld,list]|None:
        found=[(m,c) for m in self.state.melds if (c:=self._left_chain(p,m,tile,hand)) is not None]
        return min(found,key=lambda x:len(x[1])) if found else None

    def _opens_way_for_left(self,p:PlayerState,tile:Tile,meld:Meld,side:str|None)->bool:
        """Soldan alınan taş bekliyorken başka taş ancak ona yol açıyorsa işlenir."""
        pending=next((t for t in p.hand if t.id==p.pending_left_tile_id),None)
        if pending is None:return False
        before=self._left_chain(p,meld,pending,okey_ok=True)
        ok,tiles=self.rules.can_layoff(meld,tile,side if side in ('start','end') else None)
        if not before or not ok:return False
        after=self._left_chain(p,Meld(meld.id,meld.owner_seat,meld.meld_type,tiles),pending,[t for t in p.hand if t.id!=tile.id],okey_ok=True)
        return after is not None and len(after)<len(before)

    def _lay_chain(self,p:PlayerState,meld:Meld,tiles:list)->None:
        """Yolu denetlenmiş taşları sırayla seriye koyar."""
        self._begin_table_transaction(p)
        for tile in tiles:
            ok,new=self.rules.can_layoff(meld,tile)
            if not ok:raise RuleError('illegal_layoff')
            meld.tiles=self.rules.canonical_meld_order(new,meld.meld_type)
            p.hand=[t for t in p.hand if t.id!=tile.id];p.last_layoff=(tile.id,meld.id)
            self._clear_left_if_used(p,{tile.id});self._apply_turbo(tile)

    def _pair_okey_replaceable(self,meld:Meld,tile:Tile)->bool:
        """Yerdeki okeyli çifte (ör. 8 + okey) okeyin yerini tutan gerçek taş
        (diğer 8) konabilir mi?"""
        if meld.meld_type!=MeldType.PAIR or len(meld.tiles)!=2 or self.rules._is_joker(tile):return False
        naturals=[t for t in meld.tiles if not self.rules._is_joker(t)]
        if len(naturals)!=1:return False
        return self.rules.validate_pair([naturals[0],tile]).valid

    def _matching_open_pair(self,tile:Tile)->Meld|None:
        """Return an already-open pair that accepts this exact tile.

        OkeyX treats a tile matching an exposed pair as an işler taşı. This is
        intentionally separate from opening a brand-new pair from two rack
        tiles.
        """
        # Gerçek okey açık çift şeridini büyütemez (jokerli çift yalnız iki
        # taştır). Sonuç şeridin kurallara uygun kalacağı da önceden doğrulanır;
        # aksi hâlde masa geçersiz duruma düşüp sonraki her hamle reddediliyordu.
        if self.rules._is_joker(tile):return None
        nt=self.rules._norm(tile)
        if nt.color is None or nt.number is None:return None
        for meld in self.state.melds:
            if meld.meld_type!=MeldType.PAIR or not meld.tiles:continue
            if any(self.rules._is_joker(t) for t in meld.tiles):continue
            base=self.rules._norm(meld.tiles[0])
            if base.color==nt.color and base.number==nt.number:
                if self.rules.validate_pair(list(meld.tiles)+[tile]).valid:return meld
        return None

    def is_useful_table_tile(self,p:PlayerState,tile:Tile)->bool:
        """Return True only when *this exact rack tile* can be used on the table.

        The red dot is a table-layoff hint/penalty marker, not a generic
        "this tile participates in something in your hand" helper.  In the
        previous build, merely owning the mate of a pair caused both tiles to
        be marked whenever any pair lane existed; on pair-heavy tables that
        could make almost the whole rack look like an işler taşı.
        """
        if self.rules._is_joker(tile):
            return True
        # A third matching tile can be processed onto an already exposed pair.
        if self._matching_open_pair(tile) is not None:
            return True
        for meld in self.state.melds:
            if meld.meld_type==MeldType.PAIR:
                # Okeyli çift (ör. 8 + okey): okeyin yerini tutan gerçek taş
                # (diğer 8) okeyin yerine geçer, yani işler taştır.
                if self._pair_okey_replaceable(meld,tile):
                    return True
                continue
            # Normal legal layoff.
            if self.rules.can_layoff(meld,tile)[0]:
                return True
            # Replacing a real okey already sitting inside an exposed meld is
            # also a real table-processing move.  Check it without mutating.
            if not self.rules._is_joker(tile) and any(self.rules._is_joker(x) for x in meld.tiles):
                for i,current in enumerate(meld.tiles):
                    if not self.rules._is_joker(current):
                        continue
                    candidate=list(meld.tiles);candidate[i]=tile
                    vr=self.rules.validate_meld(candidate)
                    if vr.valid and (vr.meld_type==meld.meld_type or meld.meld_type in (MeldType.RUN,MeldType.SET)):
                        return True
        return False

    def can_auto_layoff(self,seat:int)->bool:
        """Return exactly whether TAŞLARI İŞLE can make at least one move.

        This mirrors auto_layoff without mutating the table, including the
        special case where a real okey on a meld can be reclaimed.
        """
        p=self.state.player(seat)
        if not p.opened or len(p.hand)<=1:return False
        # Soldan alınan taş bekliyorken yalnız o (ve ona yol açan taşlar) işlenir.
        pending=next((t for t in p.hand if t.id==p.pending_left_tile_id),None) if p.pending_left_tile_id else None
        if pending is not None and self._find_left_chain(p,pending) is not None:return True
        for tile in ([pending] if pending is not None else p.hand):
            # Elindeki okeyi İŞLE asla yere koymaz; okeyi oyuncu kendisi sürükler.
            if self.rules._is_joker(tile):continue
            if self._matching_open_pair(tile) is not None:return True
            if self._pair_area_open() and self._find_exact_pair_mate(p,tile) is not None:return True
            for meld in self.state.melds:
                if meld.meld_type==MeldType.PAIR:
                    if self._pair_okey_replaceable(meld,tile):return True
                    continue
                if any(self.rules._is_joker(x) for x in meld.tiles) and not self.rules._is_joker(tile):
                    for i,current in enumerate(meld.tiles):
                        if not self.rules._is_joker(current):continue
                        candidate=list(meld.tiles);candidate[i]=tile
                        vr=self.rules.validate_meld(candidate)
                        if vr.valid and (vr.meld_type==meld.meld_type or meld.meld_type in (MeldType.RUN,MeldType.SET)):
                            return True
                if self.rules.can_layoff(meld,tile)[0]:return True
        return False

    def layoff_pair(self,seat:int,tile_id:str,mate_id:str|None=None,okey_ok:bool=False)->ActionResult:
        """Masada çift alanı açıksa eldeki TAM çifti çift alanına işler."""
        self._assert_turn(seat)
        p=self.state.player(seat)
        if not p.opened:return ActionResult(False,'must_open_first')
        if not self._pair_area_open():return ActionResult(False,'pair_area_not_open')
        tile=next((t for t in p.hand if t.id==tile_id),None)
        if not tile:return ActionResult(False,'tile_not_in_hand')
        existing=self._matching_open_pair(tile) if not mate_id else None
        if existing is not None:
            if len(p.hand)<=1:return ActionResult(False,'must_keep_finish_tile')
            if p.pending_left_tile_id and p.pending_left_tile_id!=tile.id:
                return ActionResult(False,'must_use_left_tile')
            self._begin_table_transaction(p)
            existing.tiles.append(tile);p.hand.remove(tile);p.last_layoff=(tile.id,existing.id)
            self._clear_left_if_used(p,{tile.id});self._apply_turbo(tile)
            return ActionResult(True,'pair_tile_processed',{'tile_ids':[tile.id],'meld_id':existing.id})
        if mate_id:
            # Oyuncunun ıstakada eşlediği taş (ör. okeyi bir 8'in yanına koydu).
            mate=next((t for t in p.hand if t.id==mate_id and t.id!=tile.id),None)
            if not mate or not self.rules.validate_pair([tile,mate]).valid:return ActionResult(False,'no_matching_pair')
        else:
            mate=self._find_exact_pair_mate(p,tile,okey_ok)
        if not mate and self.rules._is_joker(tile):return ActionResult(False,'okey_needs_partner')
        if not mate and not mate_id:
            # Eşi elde yok ama yerde okeyli bir çiftin okeyinin yerini tutuyor:
            # taş çifte girer, okey ele gelir.
            okey_pair=next((m for m in self.state.melds if self._pair_okey_replaceable(m,tile)),None)
            if okey_pair is not None:return self.replace_table_okey(seat,tile_id,okey_pair.id)
        if not mate:return ActionResult(False,'no_matching_pair')
        if len(p.hand)<=2:return ActionResult(False,'must_keep_finish_tile')
        if p.pending_left_tile_id and p.pending_left_tile_id not in {tile.id,mate.id}:
            return ActionResult(False,'must_use_left_tile')
        self._begin_table_transaction(p)
        p.hand=[t for t in p.hand if t.id not in {tile.id,mate.id}]
        self.state.melds.append(Meld(
            self._new_meld_id(seat,'pair-layoff'),
            seat,MeldType.PAIR,[tile,mate]
        ))
        self._clear_left_if_used(p,{tile.id,mate.id})
        p.last_layoff=None
        return ActionResult(True,'pair_processed',{'tile_ids':[tile.id,mate.id]})

    def layoff(self,seat:int,tile_id:str,meld_id:str,side:str|None=None,swap:bool|None=None,mate_id:str|None=None)->ActionResult:
        self._assert_turn(seat)
        p=self.state.player(seat)
        if not p.opened:return ActionResult(False,'must_open_first')
        if len(p.hand)<=1:return ActionResult(False,'must_keep_finish_tile')
        tile=next((t for t in p.hand if t.id==tile_id),None); meld=next((m for m in self.state.melds if m.id==meld_id),None)
        if not tile or not meld:return ActionResult(False,'missing_tile_or_meld')
        if p.pending_left_tile_id and p.pending_left_tile_id!=tile_id and not (
                (mate_id==p.pending_left_tile_id and meld.meld_type==MeldType.PAIR) or self._opens_way_for_left(p,tile,meld,side)):
            return ActionResult(False,'must_use_left_tile')
        if meld.meld_type==MeldType.PAIR:
            if self._pair_okey_replaceable(meld,tile):return self.replace_table_okey(seat,tile_id,meld_id)
            return self.layoff_pair(seat,tile_id,mate_id)
        has_okey=any(self.rules._is_joker(x) for x in meld.tiles)
        # Taş okeyin TAM üstüne bırakıldıysa (swap=True) okey alınır.
        if swap and has_okey:
            return self.replace_table_okey(seat,tile_id,meld_id)
        ok,newtiles=self.rules.can_layoff(meld,tile,side if side in ('start','end') else None)
        if not ok:
            # Taş pere başka türlü giremiyorsa tek yol okeyle değiştirmektir.
            if has_okey and swap is not False:
                r=self.replace_table_okey(seat,tile_id,meld_id)
                if r.ok:return r
            # Soldan alınan taş bu seriye ancak eldeki ara taşla giriyorsa ikisi
            # birlikte işlenir (yerde 10-11-12, elde 9, soldan 8).
            chain=self._left_chain(p,meld,tile) if p.pending_left_tile_id==tile_id else None
            if chain:
                self._lay_chain(p,meld,[*chain,tile])
                return ActionResult(True,'left_chain_processed',{'tile_ids':[t.id for t in chain]+[tile_id]})
            return ActionResult(False,'illegal_layoff')
        # Normal işleme için de kullanıcının mevcut masa sırasını mümkün olduğunca koru.
        # can_layoff sonucu valid sırayı verir.
        self._begin_table_transaction(p)
        meld.tiles=self.rules.canonical_meld_order(newtiles,meld.meld_type);p.hand=[t for t in p.hand if t.id!=tile_id]
        p.last_layoff=(tile_id,meld_id)
        self._clear_left_if_used(p,{tile_id})
        self._apply_turbo(tile)
        return ActionResult(True)

    def auto_layoff(self,seat:int,max_moves:int|None=None)->ActionResult:
        self._assert_turn(seat)
        p=self.state.player(seat)
        if not p.opened:return ActionResult(False,'must_open_first')
        count=0
        # A left-discard pickup is not just a hint: it is a hard obligation.
        # While it is pending, auto-process may try ONLY that exact tile. Once
        # it has legally reached the table, the remaining rack may be processed.
        progress=True
        while progress and len(p.hand)>1 and (max_moves is None or count<max_moves):
            progress=False
            pending=p.pending_left_tile_id
            current=list(p.hand)
            if pending:
                current=[t for t in current if t.id==pending]
                if not current:
                    return ActionResult(False,'left_tile_missing_from_hand')
            for tile in current:
                # Okeyi (yerden geri alınan dahil) otomatik işleme; elde kalsın.
                if self.rules._is_joker(tile) and tile.id!=pending:continue
                pair_move=self.layoff_pair(seat,tile.id) if self._matching_open_pair(tile) is not None else None
                if pair_move is not None and pair_move.ok:
                    count+=1;progress=True;break
                for meld in self.state.melds:
                    if meld.meld_type==MeldType.PAIR:
                        # Okeyli çiftteki okeyi de eşi olan taşla geri al.
                        if self._pair_okey_replaceable(meld,tile):
                            swap=self.replace_table_okey(seat,tile.id,meld.id)
                            if swap.ok:
                                count+=1;progress=True;break
                        continue
                    # HEPSİNİ İŞLE masadaki okeyi alabileceği taşla değiştirip
                    # okeyi ele alır (kullanıcı kararı). Alınan okey kendiliğinden
                    # bir yere işlenmez; elde kalır.
                    if any(self.rules._is_joker(x) for x in meld.tiles):
                        swap=self.replace_table_okey(seat,tile.id,meld.id)
                        if swap.ok:
                            count+=1;progress=True;break
                    ok,newtiles=self.rules.can_layoff(meld,tile)
                    if ok:
                        self._begin_table_transaction(p)
                        meld.tiles=self.rules.canonical_meld_order(newtiles,meld.meld_type);p.hand.remove(tile);p.last_layoff=(tile.id,meld.id);self._clear_left_if_used(p,{tile.id});self._apply_turbo(tile);count+=1;progress=True;break
                if progress:break
            if pending and not progress:
                left=next((t for t in p.hand if t.id==pending),None)
                way=self._find_left_chain(p,left) if left is not None else None
                if way and (max_moves is None or count+len(way[1])+1<=max_moves):
                    self._lay_chain(p,way[0],[*way[1],left]);count+=len(way[1])+1;progress=True
            # If the mandatory left tile cannot be used, do not touch any other
            # tile. The player can still use GERI BIRAK to return it.
            if pending and not progress:
                break
        return ActionResult(True,payload={'processed':count,'left_obligation_cleared':p.pending_left_tile_id is None})

    def undo_last_layoff(self,seat:int)->ActionResult:
        self._assert_turn(seat)
        p=self.state.player(seat)
        if not p.last_layoff:return ActionResult(False,'no_layoff_to_undo')
        tile_id,meld_id=p.last_layoff
        meld=next((m for m in self.state.melds if m.id==meld_id),None)
        if not meld:return ActionResult(False,'meld_not_found')
        tile=next((t for t in meld.tiles if t.id==tile_id),None)
        if not tile:return ActionResult(False,'layoff_tile_not_found')
        candidate=[t for t in meld.tiles if t.id!=tile_id]
        vr=self.rules.validate_meld(candidate)
        if not vr.valid:return ActionResult(False,'cannot_undo_breaks_meld')
        meld.tiles=self.rules.canonical_meld_order(candidate,meld.meld_type)
        p.hand.append(tile);p.last_layoff=None
        # Kural (sahip, 14.12): soldan alınan taş ya pere/çifte işlenir ya da geri
        # bırakılıp desteden çekilir. "İşle + geri al" ile zorunluluk kalkmasın.
        left=getattr(p,'last_layoff_left',None)
        if left and left[0]==tile_id:
            p.pending_left_tile_id=left[0];p.pending_left_from_seat=left[1]
        p.last_layoff_left=None
        return ActionResult(True,payload={'tile_id':tile_id,'meld_id':meld_id})

    def discard(self,seat:int,tile_id:str)->ActionResult:
        self._assert_turn(seat);p=self.state.player(seat);tile=next((t for t in p.hand if t.id==tile_id),None)
        if not tile:return ActionResult(False,'tile_not_in_hand')
        if p.pending_left_tile_id:return ActionResult(False,'must_use_left_tile_first')
        penalty=0
        is_finish_discard=(len(p.hand)==1)
        # Gerçek okey tek bir +101 okey cezasıdır; aynı taş bir pere uyuyor diye
        # ikinci kez "işler taş" cezası yazılmaz.
        useful_discard=(not is_finish_discard and not self.rules._is_joker(tile) and self.is_useful_table_tile(p,tile))
        okey_discard=(not is_finish_discard and self.rules._is_joker(tile))
        if useful_discard:
            penalty+=101;add_penalty(self.state,seat,'useful_discard')
        if okey_discard:
            penalty+=101;add_penalty(self.state,seat,'okey_discard')
        p.hand.remove(tile);p.last_layoff=None;p.last_open_batch=None;p.turn_table_snapshot=None;p.turn_okey_taken_ids=[];self.state.discard_piles[seat].append(tile);self.state.current_seat=(seat+1)%4
        return ActionResult(True,payload={'penalty':penalty,'useful_discard':useful_discard,'okey_discard':okey_discard})

    def _apply_turbo(self,tile):
        """Count a physical turbo-star tile once when it is committed to a meld.

        Turbo is additive: x1 base + one multiplier step per unique star tile.
        A star is any colour of the indicator+1 number, the real okey, or the
        fake okey. The authoritative full-table recalculation in Room uses the
        same rule after each accepted action.
        """
        if not self.state.turbo:
            return
        is_star = (
            self.rules._is_joker(tile)
            or self.rules.is_fake_okey(tile)
            or int(self.rules._norm(tile).number or 0) == int(self.state.multiplier_tile_number or 0)
        )
        if not is_star:
            return
        committed=set(self.state.turbo_committed_star_ids or [])
        if tile.id in committed:
            return
        committed.add(tile.id)
        self.state.turbo_committed_star_ids=sorted(committed)
        self.state.turbo_stars_on_table=len(committed)
        self.state.multiplier=1 + len(committed)
