"""OkeyX topluluk ve yönetim merkezi (sunucu tarafı, tek yetki kaynağı).

İçerik:
- Roller ve ayrıntılı yetkiler (owner, admin, baş moderatör, moderatör,
  destek, etkinlik yöneticisi, özel roller). Kendini yükseltme yok; herkes
  yalnız kendinden düşük rütbeye rol verebilir. Her işlem denetim kaydına.
- Ceza sistemi: uyarı, süreli/kalıcı susturma, ban; geçmiş, gerekçe, yapan.
  Süre bitince kendiliğinden düşer. Susturma global/kulüp/masa sohbetini,
  ban girişi ve sosyal işlemleri kapatır.
- Şikâyet merkezi: kategoriler, durumlar, atama, not, sonuçlandırma, ret,
  yeniden açma, kanıt (ilgili masa sohbeti) ve oyuncu geçmişi. Şikâyet
  hiçbir zaman otomatik ceza vermez.
- Destek/ticket merkezi: ayrı kayıt ve durum yapısı, oyuncuyla yazışma,
  dahili not, atama, çözüm, kapatma, yeniden açma. Bakiye işlemi yalnız
  işlem geçmişi incelendikten sonra yapılabilir.
- Global ve kulüp sohbeti: sayfalı geçmiş, anti-spam, küfür filtresi,
  engelleme, mesaj silme (kayıt silinmez, gizlenir), mesaj şikâyeti.
"""
from __future__ import annotations

import hashlib
import time
import uuid
from copy import deepcopy
from typing import Any

from app.services import live_hub

# ───────────────────────────── Yetkiler ve roller ─────────────────────────────

PERMISSIONS: dict[str, str] = {
    'complaints.view': 'Şikâyetleri görme',
    'complaints.manage': 'Şikâyet inceleme / sonuçlandırma',
    'complaints.assign': 'Şikâyet atama',
    'tickets.view': 'Ticketları görme',
    'tickets.manage': 'Ticket yanıtlama / durum',
    'tickets.assign': 'Ticket atama',
    'tickets.internal': 'Dahili notlar',
    'chat.moderate': 'Sohbet mesajı silme',
    'sanction.warn': 'Uyarı verme',
    'sanction.mute': 'Susturma',
    'sanction.ban': 'Ban',
    'players.view': 'Oyuncu inceleme',
    'wallet.adjust': 'Bakiye düzeltme',
    'accounts.delete': 'Hesap silme',
    'store.manage': 'Mağaza yönetimi',
    'events.manage': 'Etkinlik yönetimi',
    'rtp.manage': 'Şans oyunları oranı',
    'economy.manage': 'Ekonomi ayarları',
    'roles.manage': 'Rol atama',
    'audit.view': 'Denetim kaydı',
    'appeals.manage': 'Ceza itirazlarını inceleme',
}

_ALL = set(PERMISSIONS)
BUILTIN_ROLES: dict[str, dict[str, Any]] = {
    'owner': {'name': 'Kurucu', 'rank': 100, 'perms': set(_ALL)},
    'admin': {'name': 'Yönetici', 'rank': 80, 'perms': _ALL - {'accounts.delete'}},
    'head_moderator': {'name': 'Baş Moderatör', 'rank': 60, 'perms': {
        'appeals.manage', 'complaints.view', 'complaints.manage', 'complaints.assign', 'tickets.view', 'tickets.manage', 'tickets.assign',
        'tickets.internal', 'chat.moderate', 'sanction.warn', 'sanction.mute', 'sanction.ban', 'players.view', 'audit.view'}},
    'moderator': {'name': 'Moderatör', 'rank': 40, 'perms': {
        'appeals.manage', 'complaints.view', 'complaints.manage', 'tickets.view', 'chat.moderate', 'sanction.warn', 'sanction.mute', 'players.view'}},
    'support': {'name': 'Destek', 'rank': 30, 'perms': {
        'tickets.view', 'tickets.manage', 'tickets.internal', 'complaints.view', 'players.view'}},
    'event_manager': {'name': 'Etkinlik Yöneticisi', 'rank': 30, 'perms': {'events.manage', 'rtp.manage', 'store.manage'}},
}

# Eski (phase4) kaba yetkiler → yeni ayrıntılı yetkiler eşlemesi.
LEGACY_FROM: dict[str, set[str]] = {
    'moderate': {'players.view', 'chat.moderate', 'sanction.warn', 'sanction.mute', 'sanction.ban'},
    'wallet': {'wallet.adjust'},
    'events': {'events.manage'},
    'rtp': {'rtp.manage'},
    'economy': {'economy.manage', 'store.manage'},
    'staff': {'roles.manage', 'accounts.delete'},
}

COMPLAINT_CATEGORIES = {
    'behavior': 'Oyuncu davranışı', 'insult': 'Hakaret ve küfür', 'cheat': 'Hile şüphesi',
    'rule_abuse': 'Oyun kurallarını kötüye kullanma', 'harassment': 'Taciz ve rahatsız etme',
    'spam': 'Spam ve reklam', 'scam': 'Dolandırıcılık', 'profile': 'Uygunsuz profil veya kullanıcı adı', 'chat': 'Sohbet ihlalleri',
    'other': 'Diğer',
}
COMPLAINT_STATUSES = {
    'new': 'Yeni', 'reviewing': 'İnceleniyor', 'assigned': 'Yetkiliye atandı',
    'pending_action': 'İşlem bekliyor', 'resolved': 'Sonuçlandı', 'rejected': 'Reddedildi',
}
TICKET_CATEGORIES = {
    'payment': 'Ödeme ve satın alma', 'balance': 'Eksik altın veya bakiye', 'account': 'Hesap sorunları',
    'login': 'Giriş ve bağlantı sorunları', 'bug': 'Oyun hataları', 'social': 'Arkadaş ve sosyal sistem sorunları',
    'appeal': 'Ban ve susturma itirazları', 'complaint': 'Şikâyetler', 'other': 'Diğer',
}
TICKET_STATUSES = {
    'new': 'Yeni', 'waiting': 'Beklemede', 'reviewing': 'İnceleniyor',
    'awaiting_reply': 'Yanıt bekleniyor', 'solved': 'Çözüldü', 'closed': 'Kapatıldı',
}
SANCTION_TYPES = {'warn', 'mute', 'ban', 'chat_lock', 'gift_lock', 'invite_lock', 'table_ban'}
_SANCTION_PERM = {'warn': 'sanction.warn', 'mute': 'sanction.mute', 'chat_lock': 'sanction.mute',
                  'gift_lock': 'sanction.mute', 'invite_lock': 'sanction.mute', 'ban': 'sanction.ban',
                  'table_ban': 'sanction.ban'}
SANCTION_LABELS = {'warn': 'Uyarı', 'mute': 'Susturma', 'ban': 'Hesap banı', 'chat_lock': 'Sohbet yasağı',
                   'gift_lock': 'Hediye yasağı', 'invite_lock': 'Davet yasağı', 'table_ban': 'Masa yasağı'}
# Yönetim ekranındaki hazır süreler (dakika; 0 = kalıcı).
SANCTION_PRESETS = [{'id': '5m', 'label': '5 dakika', 'minutes': 5}, {'id': '1h', 'label': '1 saat', 'minutes': 60},
                    {'id': '24h', 'label': '24 saat', 'minutes': 1440}, {'id': '7d', 'label': '7 gün', 'minutes': 10080},
                    {'id': '30d', 'label': '30 gün', 'minutes': 43200}, {'id': 'perm', 'label': 'Kalıcı', 'minutes': 0}]
APPEAL_STATUSES = {'pending': 'İnceleniyor', 'accepted': 'Kabul edildi', 'rejected': 'Reddedildi'}

# Sohbet çıkartmaları ve hazır mesajlar (istemci büyük emoji + yazı olarak çizer).
STICKERS = [
    {'id': 'okey_win', 'emoji': '🏆', 'label': 'Kazandım!'}, {'id': 'tea', 'emoji': '🍵', 'label': 'Çaylar benden'},
    {'id': 'bravo', 'emoji': '👏', 'label': 'Bravo!'}, {'id': 'lucky', 'emoji': '🍀', 'label': 'Şans seninle'},
    {'id': 'fire', 'emoji': '🔥', 'label': 'Masa yanıyor'}, {'id': 'think', 'emoji': '🤔', 'label': 'Hmm…'},
    {'id': 'laugh', 'emoji': '😂', 'label': 'Çok iyi'}, {'id': 'cool', 'emoji': '😎', 'label': 'Rahat'},
    {'id': 'wave', 'emoji': '👋', 'label': 'Selam!'}, {'id': 'gg', 'emoji': '🤝', 'label': 'İyi oyundu'},
    {'id': 'crown', 'emoji': '👑', 'label': 'Kral benim'}, {'id': 'heart', 'emoji': '❤️', 'label': 'Sevgiler'},
]
STICKER_IDS = {x['id'] for x in STICKERS}
QUICK_MESSAGES = ['Selam herkese! 👋', 'Masa açan var mı?', 'Bir kişi eksik, gel!', 'İyi oyunlar 🍀', 'Tebrikler! 👏',
                  'Hemen geliyorum', 'Teşekkürler 🙏', 'Rövanş? 😎', 'Kolay gelsin', 'Görüşürüz 👋']
DM_KEEP = 400
DM_PREFS = {'everyone', 'friends', 'nobody'}
DM_FIRST_CONTACT = 3   # karşı taraf yanıtlamadan arkadaş olmayana en fazla 3 mesaj

GLOBAL_CHAT_WINDOW_S = 24 * 3600
GLOBAL_CHAT_KEEP = 3000
CLUB_CHAT_KEEP = 600
PAGE_MAX = 50


def _now() -> int:
    return int(time.time())


class CommunityError(Exception):
    def __init__(self, code: str, status: int = 400):
        super().__init__(code)
        self.code = code
        self.status = status


class Community:
    # Süreç içi anti-spam sayaçları (kalıcı olması gerekmez).
    _rate: dict[str, list[float]] = {}
    _last_text: dict[str, tuple[str, float]] = {}

    def __init__(self, store):
        self.store = store

    # ───────────── kök veri ─────────────
    def _root(self) -> dict:
        root = self.store._data.setdefault('community', {})
        root.setdefault('complaints', [])
        root.setdefault('tickets', [])
        root.setdefault('global_chat', [])
        root.setdefault('custom_roles', {})
        root.setdefault('audit', [])
        root.setdefault('dms', {})
        root.setdefault('appeals', [])
        if not root.get('migrated_v1'):
            self._migrate(root)
        return root

    def _phase4(self) -> dict:
        return self.store._data.setdefault('phase4', {})

    def _staff_roles(self) -> dict:
        return self._phase4().setdefault('staff_roles', {})

    def _migrate(self, root: dict) -> None:
        """Eski şikâyet ve destek kayıtlarını yeni merkezlere bir kez taşır
        (eski kayıtlar silinmez)."""
        for r in self.store._data.get('reports', []) or []:
            root['complaints'].append(self._new_complaint_row(
                reporter=r.get('player_id') or '', target=r.get('target_id') or '', category='other',
                text=str(r.get('reason') or ''), room_id=r.get('room_id'), source='legacy', created=int(r.get('created_at') or _now())))
        for r in (self._phase4().get('moderation_events') or []):
            root['complaints'].append(self._new_complaint_row(
                reporter=r.get('player_id') or '', target=r.get('target_id') or '', category='other',
                text=str(r.get('reason') or ''), room_id=r.get('room_id'), source=str(r.get('source') or 'legacy'),
                created=int(r.get('created_at') or _now())))
        for t in self.store._data.get('support_tickets', []) or []:
            msg = t.get('message')
            if isinstance(msg, (list, tuple)):
                msg = msg[0] if msg else ''
            status = {'open': 'new', 'resolved': 'solved', 'refunded': 'solved', 'rejected': 'closed'}.get(str(t.get('status')), 'new')
            cat = {'purchase': 'payment'}.get(str(t.get('topic')), 'other')
            row = self._new_ticket_row(t.get('player_id') or '', cat, f"Talep {t.get('id')}", str(msg or ''), t.get('order_id') or '')
            row['id'] = str(t.get('id') or row['id'])
            row['status'] = status
            row['created_at'] = int(t.get('at') or _now())
            if t.get('note'):
                row['messages'].append({'id': uuid.uuid4().hex[:10], 'from': 'staff', 'actor': 'legacy', 'text': str(t['note']), 'at': int(t.get('updated_at') or _now())})
            root['tickets'].append(row)
        root['migrated_v1'] = True

    # ───────────── roller ve yetkiler ─────────────
    def role_of(self, pid: str) -> str | None:
        role = self._staff_roles().get(pid)
        if role:
            return str(role)
        try:
            from app.core.config import settings
            if pid in settings.owner_ids:
                return 'owner'
        except Exception:
            pass
        return None

    def _role_def(self, role: str | None) -> dict | None:
        if not role:
            return None
        if role in BUILTIN_ROLES:
            return BUILTIN_ROLES[role]
        if role.startswith('custom:'):
            c = self._root()['custom_roles'].get(role[7:])
            if c:
                return {'name': c['name'], 'rank': int(c['rank']), 'perms': set(c['perms'])}
        return None

    def perms_of(self, pid: str) -> set[str]:
        d = self._role_def(self.role_of(pid))
        return set(d['perms']) if d else set()

    def rank_of(self, pid: str) -> int:
        d = self._role_def(self.role_of(pid))
        return int(d['rank']) if d else 0

    def legacy_perms(self, pid: str) -> set[str]:
        mine = self.perms_of(pid)
        out = {legacy for legacy, needs in LEGACY_FROM.items() if mine & needs}
        if 'staff' in out and not ({'roles.manage', 'accounts.delete'} <= mine):
            out.discard('staff')
        return out

    def require(self, pid: str, perm: str) -> None:
        if perm not in self.perms_of(pid):
            raise CommunityError('staff_permission_denied', 403)

    def me(self, pid: str) -> dict:
        role = self.role_of(pid)
        d = self._role_def(role)
        return {'enabled': bool(d), 'role': role, 'role_name': d['name'] if d else None, 'rank': int(d['rank']) if d else 0,
                'permissions': sorted(d['perms']) if d else [], 'legacy': sorted(self.legacy_perms(pid))}

    def audit(self, actor: str, action: str, **data) -> None:
        row = {'id': uuid.uuid4().hex[:12], 'actor': actor, 'action': action, 'created_at': _now(), **data}
        root = self._root()
        root['audit'].append(row)
        root['audit'] = root['audit'][-5000:]
        g = self._phase4()
        g.setdefault('admin_audit', []).append(row)
        g['admin_audit'] = g['admin_audit'][-2000:]

    def role_catalog(self, actor: str) -> dict:
        self.require(actor, 'roles.manage')
        my_rank = self.rank_of(actor)
        roles = [{'id': k, 'name': v['name'], 'rank': v['rank'], 'perms': sorted(v['perms']), 'builtin': True,
                  'assignable': v['rank'] < my_rank} for k, v in BUILTIN_ROLES.items()]
        for cid, c in self._root()['custom_roles'].items():
            roles.append({'id': f'custom:{cid}', 'name': c['name'], 'rank': int(c['rank']), 'perms': sorted(c['perms']),
                          'builtin': False, 'assignable': int(c['rank']) < my_rank})
        return {'roles': sorted(roles, key=lambda r: -r['rank']), 'permissions': PERMISSIONS}

    def staff_list(self, actor: str) -> list[dict]:
        if not ({'roles.manage', 'audit.view'} & self.perms_of(actor)):
            raise CommunityError('staff_permission_denied', 403)
        rows = []
        ids = set(self._staff_roles())
        try:
            from app.core.config import settings
            ids |= set(settings.owner_ids)
        except Exception:
            pass
        for pid in ids:
            d = self._role_def(self.role_of(pid))
            if not d:
                continue
            a = self.store._data.get('accounts', {}).get(pid) or {}
            actions = [x for x in self._root()['audit'] if x.get('actor') == pid]
            rows.append({'id': pid, 'name': a.get('name', 'Yetkili'), 'public_id': a.get('public_id'), 'role': self.role_of(pid),
                         'role_name': d['name'], 'rank': d['rank'], 'online': live_hub.is_online(pid), 'actions': len(actions),
                         'last_action_at': actions[-1]['created_at'] if actions else None})
        return sorted(rows, key=lambda r: (-r['rank'], r['name']))

    def staff_history(self, actor: str, pid: str, limit: int = 100) -> list[dict]:
        if not ({'roles.manage', 'audit.view'} & self.perms_of(actor)):
            raise CommunityError('staff_permission_denied', 403)
        rows = [x for x in self._all_audit() if x.get('actor') == pid]
        return self._decorate(rows[-max(1, min(500, limit)):])

    def audit_log(self, actor: str, limit: int = 200, action: str = '') -> list[dict]:
        self.require(actor, 'audit.view')
        rows = [x for x in self._all_audit() if not action or x.get('action') == action]
        return self._decorate(rows[-max(1, min(1000, limit)):])

    def _all_audit(self) -> list[dict]:
        """Topluluk denetimi + yönetim paneli (mağaza, ekonomi, cüzdan, hesap silme)
        denetimi tek zaman çizelgesinde: bir yetkilinin TÜM işlemleri görünsün."""
        own = [dict(x, source='community') for x in self._root().get('audit', [])]
        ids = {x.get('id') for x in own if x.get('id')}
        # Topluluk kayıtları yönetim kaydına da kopyalanır (aynı id): ikinci kez sayma.
        p4 = [dict(x, source='admin') for x in ((self.store._data.get('phase4') or {}).get('admin_audit') or [])
              if isinstance(x, dict) and not (x.get('id') and x.get('id') in ids)]
        return sorted(own + p4, key=lambda x: int(x.get('created_at', 0) or 0))

    def _decorate(self, rows: list[dict]) -> list[dict]:
        """İstemci okunur göstersin diye yetkili ve hedef adlarını ekler (en yeni üstte)."""
        accounts = self.store._data.get('accounts', {})
        def name(pid):
            return (accounts.get(pid) or {}).get('name') if pid else None
        out = []
        for x in reversed(rows):
            r = deepcopy(x)
            r['actor_name'] = name(r.get('actor')) or ('Sistem' if r.get('actor') == 'system' else None)
            tgt = r.get('target') or r.get('player_id') or r.get('target_id') or r.get('pid')
            if tgt and name(tgt):
                r['target_name'] = name(tgt)
            out.append(r)
        return out

    def resolve_player(self, q: str) -> str:
        """Yetkili ekranında yazılan kimliği hesaba çevirir: iç kimlik, oyuncunun
        gördüğü 6 haneli ID (# ile ya da #'siz) veya tam isim (tek eşleşmeyse)."""
        q = (q or '').strip()
        accounts = self.store._data.get('accounts', {})
        if q in accounts:
            return q
        def norm(v: str) -> str:
            v = str(v or '').strip().upper().lstrip('#')
            return v[3:] if v.startswith('OX-') else v
        bare = norm(q)
        for pid, a in accounts.items():
            if bare and norm(a.get('public_id')) == bare:
                return pid
        low = q.casefold()
        named = [pid for pid, a in accounts.items() if str(a.get('name') or '').strip().casefold() == low]
        if len(named) == 1:
            return named[0]
        if len(named) > 1:
            raise CommunityError('name_ambiguous_use_id', 409)
        return q

    def set_role(self, actor: str, pid: str, role: str | None) -> dict:
        self.require(actor, 'roles.manage')
        pid = self.resolve_player(pid)
        if pid == actor:
            raise CommunityError('cannot_change_own_role', 403)
        if pid not in self.store._data.get('accounts', {}):
            raise CommunityError('user_not_found', 404)
        my_rank = self.rank_of(actor)
        if self.rank_of(pid) >= my_rank:
            raise CommunityError('target_rank_too_high', 403)
        before = self.role_of(pid)
        if role in (None, '', 'none'):
            self._staff_roles().pop(pid, None)
            after = None
        else:
            d = self._role_def(role)
            if not d:
                raise CommunityError('role_not_found', 404)
            if role == 'owner' or int(d['rank']) >= my_rank:
                raise CommunityError('role_rank_too_high', 403)
            self._staff_roles()[pid] = role
            after = role
        self.audit(actor, 'role_change', player_id=pid, before=before, after=after)
        self.store.add_notification(pid, 'Yetkin güncellendi', f"Yeni rolün: {self._role_def(after)['name'] if after else 'yok'}", 'admin')
        self.store._save()
        return {'ok': True, 'role': after}

    def save_custom_role(self, actor: str, role_id: str | None, name: str, rank: int, perms: list[str]) -> dict:
        self.require(actor, 'roles.manage')
        name = ' '.join((name or '').split())[:32]
        if len(name) < 3:
            raise CommunityError('role_name_too_short')
        rank = int(rank)
        my_rank = self.rank_of(actor)
        if rank >= my_rank or rank < 1:
            raise CommunityError('role_rank_too_high', 403)
        wanted = set(perms or [])
        if not wanted <= set(PERMISSIONS):
            raise CommunityError('unknown_permission')
        if not wanted <= self.perms_of(actor):
            raise CommunityError('cannot_grant_missing_permission', 403)
        roles = self._root()['custom_roles']
        cid = (role_id or '').replace('custom:', '') or uuid.uuid4().hex[:8]
        existing = roles.get(cid)
        if existing and int(existing['rank']) >= my_rank:
            raise CommunityError('role_rank_too_high', 403)
        roles[cid] = {'name': name, 'rank': rank, 'perms': sorted(wanted), 'updated_at': _now()}
        self.audit(actor, 'role_define', role=f'custom:{cid}', name=name, rank=rank, perms=sorted(wanted))
        self.store._save()
        return {'ok': True, 'role': f'custom:{cid}'}

    def delete_custom_role(self, actor: str, role_id: str) -> dict:
        self.require(actor, 'roles.manage')
        cid = role_id.replace('custom:', '')
        c = self._root()['custom_roles'].get(cid)
        if not c:
            raise CommunityError('role_not_found', 404)
        if int(c['rank']) >= self.rank_of(actor):
            raise CommunityError('role_rank_too_high', 403)
        holders = [pid for pid, r in self._staff_roles().items() if r == f'custom:{cid}']
        for pid in holders:
            self._staff_roles().pop(pid, None)
        self._root()['custom_roles'].pop(cid, None)
        self.audit(actor, 'role_delete', role=f'custom:{cid}', removed_from=holders)
        self.store._save()
        return {'ok': True, 'removed_from': holders}

    # ───────────── cezalar ─────────────
    def _sanctions(self) -> list:
        return self._phase4().setdefault('sanctions', [])

    def active_sanctions(self, pid: str) -> dict:
        now = _now()
        active = []
        changed = False
        for x in self._sanctions():
            if x.get('player_id') != pid or not x.get('active', True):
                continue
            if x.get('type') == 'warn':
                continue
            if x.get('ends_at') and int(x['ends_at']) <= now:
                x['active'] = False
                x['expired_at'] = now
                changed = True
                continue
            active.append(deepcopy(x))
        if changed:
            self.store._save()

        def first(t):
            rows = [r for r in active if r.get('type') == t]
            if not rows:
                return None
            if any(not r.get('ends_at') for r in rows):
                return {'permanent': True, 'ends_at': None, 'reason': rows[0].get('reason')}
            r = max(rows, key=lambda r: int(r['ends_at']))
            return {'permanent': False, 'ends_at': int(r['ends_at']), 'reason': r.get('reason')}
        return {'banned': any(x.get('type') == 'ban' for x in active), 'muted': any(x.get('type') == 'mute' for x in active),
                'chat_locked': any(x.get('type') == 'chat_lock' for x in active), 'gift_locked': any(x.get('type') == 'gift_lock' for x in active),
                'invite_locked': any(x.get('type') == 'invite_lock' for x in active),
                'table_banned': any(x.get('type') == 'table_ban' for x in active), 'table_ban': first('table_ban'),
                'ban': first('ban'), 'mute': first('mute'), 'rows': active}

    def can_chat(self, pid: str) -> None:
        s = self.active_sanctions(pid)
        if s['banned']:
            raise CommunityError('account_banned', 403)
        if s['muted'] or s['chat_locked']:
            raise CommunityError('account_muted', 403)

    def sanction(self, actor: str, pid: str, typ: str, minutes: int = 0, reason: str = '', complaint_id: str = '') -> dict:
        undo = typ.startswith('un') and typ[2:] in SANCTION_TYPES
        base = typ[2:] if undo else typ
        if base not in SANCTION_TYPES:
            raise CommunityError('invalid_sanction')
        self.require(actor, _SANCTION_PERM[base])
        pid = self.resolve_player(pid)
        if pid == actor:
            raise CommunityError('cannot_sanction_self', 403)
        if pid not in self.store._data.get('accounts', {}):
            raise CommunityError('user_not_found', 404)
        if self.rank_of(pid) >= max(1, self.rank_of(actor)):
            raise CommunityError('target_rank_too_high', 403)
        reason = ' '.join((reason or '').split())[:200]
        now = _now()
        if undo:
            n = 0
            for x in self._sanctions():
                if x.get('player_id') == pid and x.get('type') == base and x.get('active', True):
                    x['active'] = False
                    x['revoked_at'] = now
                    x['revoked_by'] = actor
                    x['revoke_reason'] = reason
                    n += 1
            self.audit(actor, typ, player_id=pid, reason=reason, revoked=n)
            self.store.add_notification(pid, 'Yönetim bildirimi', {'unmute': 'Susturman kaldırıldı.', 'unban': 'Hesap kısıtlaman kaldırıldı.'}.get(typ, 'Kısıtlaman kaldırıldı.'), 'moderation')
            self.store._save()
            return {'ok': True, 'revoked': n}
        if not reason:
            raise CommunityError('reason_required')
        minutes = max(0, min(int(minutes or 0), 525600))
        row = {'id': uuid.uuid4().hex[:14], 'player_id': pid, 'type': base, 'active': True, 'reason': reason,
               'starts_at': now, 'ends_at': None if (minutes <= 0 or base == 'warn') else now + minutes * 60,
               'actor': actor, 'complaint_id': complaint_id or None}
        self._sanctions().append(row)
        self.audit(actor, base, player_id=pid, reason=reason, minutes=minutes, complaint_id=complaint_id or None, sanction_id=row['id'])
        label = {'warn': 'Uyarı aldın', 'mute': 'Sohbetin kapatıldı', 'ban': 'Hesabın kısıtlandı',
                 'table_ban': 'Masalara katılman kısıtlandı', 'chat_lock': 'Sohbet yasağı aldın'}.get(base, 'Kısıtlama uygulandı')
        dur = 'kalıcı' if row['ends_at'] is None and base != 'warn' else (f'{minutes} dk' if base != 'warn' else '')
        self.store.add_notification(pid, 'Yönetim bildirimi', f'{label}{" • " + dur if dur else ""}. Gerekçe: {reason[:90]}'
                                    + ('' if base == 'warn' else ' • Haksız olduğunu düşünüyorsan itiraz edebilirsin.'), 'moderation',
                                    {'sanction_id': row['id'], 'type': base})
        live_hub.publish(pid, {'type': 'sanction', 'sanction': deepcopy(row)})
        self.store._save()
        return {'ok': True, 'sanction': deepcopy(row)}

    def sanction_history(self, actor: str, pid: str) -> list[dict]:
        self.require(actor, 'players.view')
        now = _now()
        out = []
        for x in self._sanctions():
            if x.get('player_id') != pid:
                continue
            r = deepcopy(x)
            r['state'] = 'revoked' if x.get('revoked_at') else ('warning' if x.get('type') == 'warn' else (
                'expired' if (not x.get('active', True) or (x.get('ends_at') and int(x['ends_at']) <= now)) else 'active'))
            out.append(r)
        return list(reversed(out))

    # ───────────── şikâyetler ─────────────
    def _new_complaint_row(self, reporter: str, target: str, category: str, text: str, room_id: str | None,
                           source: str, created: int | None = None, evidence: dict | None = None, message_id: str = '') -> dict:
        return {'id': 'S' + uuid.uuid4().hex[:9].upper(), 'category': category if category in COMPLAINT_CATEGORIES else 'other',
                'status': 'new', 'reporter_id': reporter, 'target_id': target, 'room_id': room_id, 'source': source[:24],
                'message_id': message_id or None, 'text': text[:600], 'evidence': evidence or {}, 'assignee': None,
                'notes': [], 'history': [], 'resolution': None, 'reject_reason': None, 'linked_ticket_ids': [],
                'created_at': created or _now(), 'updated_at': created or _now()}

    def _room_evidence(self, room_id: str | None, target: str) -> dict:
        if not room_id:
            return {}
        try:
            from app.api import game as G
            m = G.ROOM_META.get(room_id) or {}
            r = G.ROOMS.get(room_id)
            chat = [deepcopy(x) for x in (m.get('chat') or [])[-30:]]
            archive = [deepcopy(x) for x in (m.get('chat_archive') or [])[-60:]]
            players = []
            if r is not None:
                for seat, p in r.state.players.items():
                    players.append({'seat': seat, 'name': p.name, 'player_id': (m.get('player_ids') or {}).get(seat), 'bot': bool(p.bot)})
                match = {'room_id': room_id, 'variant': r.state.variant, 'round': int(getattr(r.state, 'round_index', 0) or 0),
                         'phase': r.state.phase, 'entry_fee': int(getattr(r.state, 'entry_fee', 0) or 0), 'players': players}
            else:
                match = {'room_id': room_id, 'closed': True}
            return {'match': match, 'chat': archive or chat, 'captured_at': _now()}
        except Exception:
            return {'match': {'room_id': room_id}}

    def file_complaint(self, reporter: str, target: str, category: str, text: str = '', room_id: str | None = None,
                       source: str = 'player', message_id: str = '', evidence: dict | None = None) -> dict:
        if reporter == target:
            raise CommunityError('cannot_report_self')
        if target not in self.store._data.get('accounts', {}):
            raise CommunityError('user_not_found', 404)
        root = self._root()
        now = _now()
        recent = [c for c in root['complaints'] if c['reporter_id'] == reporter and now - int(c['created_at']) < 86400]
        if len(recent) >= 15:
            raise CommunityError('complaint_limit', 429)
        open_states = ('new', 'reviewing', 'assigned', 'pending_action')
        if any(c['target_id'] == target and c['status'] in open_states
               and (message_id and c.get('message_id') == message_id) for c in recent):
            raise CommunityError('already_reported')
        # Aynı oyuncuyu aynı kategoriden tekrar tekrar şikâyet etmek (spam) engellenir:
        # açık şikâyet varken 24 saatte aynı kategoride ikinci, toplamda üçüncü kayıt açılmaz.
        same_target = [c for c in recent if c['target_id'] == target and c['status'] in open_states]
        if not message_id and any(c['category'] == category for c in same_target):
            raise CommunityError('already_reported')
        if len(same_target) >= 3:
            raise CommunityError('already_reported')
        ev = self._room_evidence(room_id, target)
        if evidence:
            ev.update({k: v for k, v in evidence.items() if k != 'note'})
            note = ' '.join(str(evidence.get('note') or '').split())[:600]
            if note:
                ev['note'] = note
        row = self._new_complaint_row(reporter, target, category, ' '.join((text or '').split()), room_id, source, evidence=ev, message_id=message_id)
        root['complaints'].append(row)
        root['complaints'] = root['complaints'][-5000:]
        a = self.store._data['accounts'].get(reporter)
        if a:
            a['reports_made'] = int(a.get('reports_made', 0)) + 1
        self._notify_staff('complaints.view', {'type': 'complaint_new', 'id': row['id'], 'category': row['category']})
        self.store._save()
        return {'ok': True, 'complaint_id': row['id']}

    def _find_complaint(self, cid: str) -> dict:
        c = next((x for x in self._root()['complaints'] if x['id'] == cid), None)
        if not c:
            raise CommunityError('complaint_not_found', 404)
        return c

    def _brief(self, pid: str | None) -> dict | None:
        if not pid:
            return None
        a = self.store._data.get('accounts', {}).get(pid)
        if not a:
            return {'id': pid, 'name': 'Silinmiş hesap'}
        return {'id': pid, 'name': a.get('name'), 'public_id': a.get('public_id'), 'avatar_url': a.get('avatar_url'),
                'level': int(a.get('level', 1) or 1), 'online': live_hub.is_online(pid)}

    def list_complaints(self, actor: str, status: str = '', category: str = '', assignee: str = '', q: str = '',
                        target: str = '', limit: int = 100) -> dict:
        self.require(actor, 'complaints.view')
        rows = []
        q = (q or '').strip().lower()
        for c in reversed(self._root()['complaints']):
            if status and c['status'] != status:
                continue
            if category and c['category'] != category:
                continue
            if assignee == 'me' and c.get('assignee') != actor:
                continue
            if assignee == 'none' and c.get('assignee'):
                continue
            if target and c['target_id'] != target:
                continue
            if q:
                names = ' '.join(str((self._brief(x) or {}).get('name') or '') for x in (c['reporter_id'], c['target_id'])).lower()
                if q not in names and q not in c['id'].lower() and q not in c['text'].lower():
                    continue
            rows.append({k: c[k] for k in ('id', 'category', 'status', 'created_at', 'updated_at', 'assignee', 'room_id', 'source', 'text')}
                        | {'reporter': self._brief(c['reporter_id']), 'target': self._brief(c['target_id'])})
            if len(rows) >= max(1, min(300, limit)):
                break
        counts = {}
        for c in self._root()['complaints']:
            counts[c['status']] = counts.get(c['status'], 0) + 1
        return {'rows': rows, 'counts': counts, 'statuses': COMPLAINT_STATUSES, 'categories': COMPLAINT_CATEGORIES}

    def complaint_detail(self, actor: str, cid: str) -> dict:
        self.require(actor, 'complaints.view')
        c = deepcopy(self._find_complaint(cid))
        tgt = c['target_id']
        others = [x for x in self._root()['complaints'] if x['target_id'] == tgt and x['id'] != cid]
        c['reporter'] = self._brief(c['reporter_id'])
        c['target'] = self._brief(tgt)
        c['assignee_info'] = self._brief(c.get('assignee'))
        c['target_history'] = {
            'complaints': [{'id': x['id'], 'category': x['category'], 'status': x['status'], 'created_at': x['created_at']} for x in others[-20:]][::-1],
            'complaint_count': len(others),
            'sanctions': [deepcopy(x) for x in self._sanctions() if x.get('player_id') == tgt][-20:][::-1],
        }
        c['linked_tickets'] = [{'id': t['id'], 'status': t['status'], 'category': t['category']} for t in self._root()['tickets'] if t['id'] in c.get('linked_ticket_ids', [])]
        return c

    def _c_hist(self, c: dict, actor: str, action: str, **data) -> None:
        c['history'].append({'actor': actor, 'action': action, 'at': _now(), **data})
        c['updated_at'] = _now()
        self.audit(actor, f'complaint_{action}', complaint_id=c['id'], target_id=c['target_id'], **data)

    def complaint_assign(self, actor: str, cid: str, assignee: str | None) -> dict:
        c = self._find_complaint(cid)
        if assignee and assignee != actor:
            self.require(actor, 'complaints.assign')
            if not ({'complaints.manage'} & self.perms_of(assignee)):
                raise CommunityError('assignee_lacks_permission')
        else:
            self.require(actor, 'complaints.manage')
            assignee = actor
        before = c.get('assignee')
        c['assignee'] = assignee
        if c['status'] in ('new', 'reviewing'):
            c['status'] = 'assigned'
        self._c_hist(c, actor, 'assign', before=before, after=assignee)
        if assignee != actor:
            self.store.add_notification(assignee, 'Şikâyet atandı', f'{cid} numaralı şikâyet sana atandı.', 'admin', {'complaint_id': cid})
        self.store._save()
        return {'ok': True}

    def complaint_note(self, actor: str, cid: str, text: str) -> dict:
        self.require(actor, 'complaints.manage')
        text = ' '.join((text or '').split())[:600]
        if not text:
            raise CommunityError('empty_note')
        c = self._find_complaint(cid)
        c['notes'].append({'id': uuid.uuid4().hex[:10], 'actor': actor, 'text': text, 'at': _now()})
        if c['status'] == 'new':
            c['status'] = 'reviewing'
        self._c_hist(c, actor, 'note')
        self.store._save()
        return {'ok': True}

    def complaint_status(self, actor: str, cid: str, status: str, reason: str = '') -> dict:
        self.require(actor, 'complaints.manage')
        if status not in COMPLAINT_STATUSES:
            raise CommunityError('invalid_status')
        c = self._find_complaint(cid)
        reason = ' '.join((reason or '').split())[:400]
        if status == 'rejected' and not reason:
            raise CommunityError('reason_required')
        if status == 'resolved' and not reason:
            raise CommunityError('resolution_required')
        before = c['status']
        if before in ('resolved', 'rejected') and status not in ('reviewing', 'assigned'):
            raise CommunityError('reopen_first')
        c['status'] = status
        if status == 'resolved':
            c['resolution'] = reason
        if status == 'rejected':
            c['reject_reason'] = reason
        action = 'reopen' if before in ('resolved', 'rejected') else 'status'
        self._c_hist(c, actor, action, before=before, after=status, reason=reason or None)
        if status in ('resolved', 'rejected') and c['reporter_id'] in self.store._data.get('accounts', {}):
            self.store.add_notification(c['reporter_id'], 'Şikâyetin sonuçlandı',
                                        f"{cid}: {COMPLAINT_STATUSES[status]}. Bildirdiğin için teşekkürler.", 'moderation', {'complaint_id': cid})
        self.store._save()
        return {'ok': True, 'status': status}

    # ───────────── ticketlar ─────────────
    def _new_ticket_row(self, pid: str, category: str, subject: str, text: str, order_id: str = '') -> dict:
        now = _now()
        return {'id': 'T' + uuid.uuid4().hex[:9].upper(), 'player_id': pid, 'category': category if category in TICKET_CATEGORIES else 'other',
                'subject': subject[:80], 'order_id': order_id[:64], 'status': 'new', 'assignee': None,
                'messages': [{'id': uuid.uuid4().hex[:10], 'from': 'player', 'actor': pid, 'text': text[:1200], 'at': now}],
                'internal_notes': [], 'history': [], 'resolution': None, 'linked_complaint_id': None, 'tx_review': None,
                'created_at': now, 'updated_at': now}

    def open_ticket(self, pid: str, category: str, subject: str, text: str, order_id: str = '', complaint_id: str = '') -> dict:
        from app.core.textfilter import mask, is_spam
        text = ' '.join((text or '').split())
        subject = ' '.join((subject or '').split()) or TICKET_CATEGORIES.get(category, 'Destek talebi')
        if len(text) < 5:
            raise CommunityError('message_too_short')
        if is_spam(text):
            raise CommunityError('message_rejected')
        text, _ = mask(text)
        root = self._root()
        now = _now()
        if len([t for t in root['tickets'] if t['player_id'] == pid and now - int(t['created_at']) < 86400]) >= 5:
            raise CommunityError('ticket_limit', 429)
        row = self._new_ticket_row(pid, category, subject, text, order_id)
        if complaint_id:
            c = next((x for x in root['complaints'] if x['id'] == complaint_id and x['reporter_id'] == pid), None)
            if c:
                row['linked_complaint_id'] = c['id']
                c.setdefault('linked_ticket_ids', []).append(row['id'])
        root['tickets'].append(row)
        root['tickets'] = root['tickets'][-5000:]
        self.store.add_notification(pid, 'Destek talebin alındı', f'Talep no: {row["id"]}. Durumunu Destek bölümünden takip edebilirsin.', 'support', {'ticket_id': row['id']})
        self._notify_staff('tickets.view', {'type': 'ticket_new', 'id': row['id'], 'category': row['category']})
        self.store._save()
        return {'ok': True, 'ticket_id': row['id']}

    def _find_ticket(self, tid: str) -> dict:
        t = next((x for x in self._root()['tickets'] if x['id'] == tid), None)
        if not t:
            raise CommunityError('ticket_not_found', 404)
        return t

    def _player_ticket_view(self, t: dict) -> dict:
        out = {k: deepcopy(t[k]) for k in ('id', 'category', 'subject', 'status', 'created_at', 'updated_at', 'resolution', 'order_id')}
        out['messages'] = [{'id': m['id'], 'from': m['from'], 'text': m['text'], 'at': m['at']} for m in t['messages']]
        out['status_label'] = TICKET_STATUSES[t['status']]
        return out

    def my_tickets(self, pid: str) -> dict:
        rows = [self._player_ticket_view(t) for t in reversed(self._root()['tickets']) if t['player_id'] == pid]
        return {'rows': rows[:50], 'statuses': TICKET_STATUSES, 'categories': TICKET_CATEGORIES}

    def player_reply(self, pid: str, tid: str, text: str) -> dict:
        from app.core.textfilter import mask
        t = self._find_ticket(tid)
        if t['player_id'] != pid:
            raise CommunityError('ticket_not_found', 404)
        text = ' '.join((text or '').split())
        if not text:
            raise CommunityError('empty_message')
        if t['status'] == 'closed' and _now() - int(t['updated_at']) > 7 * 86400:
            raise CommunityError('ticket_closed')
        text, _ = mask(text)
        t['messages'].append({'id': uuid.uuid4().hex[:10], 'from': 'player', 'actor': pid, 'text': text[:1200], 'at': _now()})
        before = t['status']
        t['status'] = 'reviewing' if before in ('awaiting_reply', 'solved', 'closed') else (before if before != 'waiting' else 'reviewing')
        t['history'].append({'actor': pid, 'action': 'player_reply', 'before': before, 'after': t['status'], 'at': _now()})
        t['updated_at'] = _now()
        if t.get('assignee'):
            live_hub.publish(t['assignee'], {'type': 'ticket_reply', 'id': tid})
        self.store._save()
        return {'ok': True, 'ticket': self._player_ticket_view(t)}

    def list_tickets(self, actor: str, status: str = '', category: str = '', assignee: str = '', q: str = '', player: str = '', limit: int = 100) -> dict:
        self.require(actor, 'tickets.view')
        q = (q or '').strip().lower()
        rows = []
        for t in reversed(self._root()['tickets']):
            if status and t['status'] != status:
                continue
            if category and t['category'] != category:
                continue
            if assignee == 'me' and t.get('assignee') != actor:
                continue
            if assignee == 'none' and t.get('assignee'):
                continue
            if player and t['player_id'] != player:
                continue
            if q and q not in t['id'].lower() and q not in t['subject'].lower() and q not in str((self._brief(t['player_id']) or {}).get('name', '')).lower():
                continue
            rows.append({k: t[k] for k in ('id', 'category', 'subject', 'status', 'assignee', 'created_at', 'updated_at')}
                        | {'player': self._brief(t['player_id']), 'last': t['messages'][-1]['text'][:120] if t['messages'] else ''})
            if len(rows) >= max(1, min(300, limit)):
                break
        counts = {}
        for t in self._root()['tickets']:
            counts[t['status']] = counts.get(t['status'], 0) + 1
        return {'rows': rows, 'counts': counts, 'statuses': TICKET_STATUSES, 'categories': TICKET_CATEGORIES}

    def ticket_detail(self, actor: str, tid: str) -> dict:
        self.require(actor, 'tickets.view')
        t = deepcopy(self._find_ticket(tid))
        if 'tickets.internal' not in self.perms_of(actor):
            t['internal_notes'] = []
        t['player'] = self._brief(t['player_id'])
        a = self.store._data.get('accounts', {}).get(t['player_id']) or {}
        t['account'] = {'chips': int(a.get('chips', 0) or 0), 'diamonds': int(a.get('diamonds', 0) or 0), 'level': int(a.get('level', 1) or 1),
                        'created_at': a.get('created_at'), 'is_guest': bool(a.get('is_guest')), 'vip_level': int((a.get('vip') or {}).get('level', 0) or 0)}
        t['previous'] = [{'id': x['id'], 'category': x['category'], 'status': x['status'], 'created_at': x['created_at']}
                         for x in self._root()['tickets'] if x['player_id'] == t['player_id'] and x['id'] != tid][-20:][::-1]
        t['sanctions'] = self.active_sanctions(t['player_id'])
        return t

    def _t_hist(self, t: dict, actor: str, action: str, **data) -> None:
        t['history'].append({'actor': actor, 'action': action, 'at': _now(), **data})
        t['updated_at'] = _now()
        self.audit(actor, f'ticket_{action}', ticket_id=t['id'], player_id=t['player_id'], **data)

    def staff_reply(self, actor: str, tid: str, text: str, status: str = 'awaiting_reply') -> dict:
        self.require(actor, 'tickets.manage')
        t = self._find_ticket(tid)
        text = ' '.join((text or '').split())[:1200]
        if not text:
            raise CommunityError('empty_message')
        t['messages'].append({'id': uuid.uuid4().hex[:10], 'from': 'staff', 'actor': actor, 'text': text, 'at': _now()})
        before = t['status']
        if status in TICKET_STATUSES:
            t['status'] = status
        if not t.get('assignee'):
            t['assignee'] = actor
        self._t_hist(t, actor, 'reply', before=before, after=t['status'])
        self.store.add_notification(t['player_id'], 'Destek yanıtı', f'{tid}: {text[:90]}', 'support', {'ticket_id': tid})
        live_hub.publish(t['player_id'], {'type': 'ticket_update', 'ticket': self._player_ticket_view(t)})
        self.store._save()
        return {'ok': True}

    def ticket_note(self, actor: str, tid: str, text: str) -> dict:
        self.require(actor, 'tickets.internal')
        t = self._find_ticket(tid)
        text = ' '.join((text or '').split())[:800]
        if not text:
            raise CommunityError('empty_note')
        t['internal_notes'].append({'id': uuid.uuid4().hex[:10], 'actor': actor, 'text': text, 'at': _now()})
        self._t_hist(t, actor, 'note')
        self.store._save()
        return {'ok': True}

    def ticket_assign(self, actor: str, tid: str, assignee: str | None) -> dict:
        t = self._find_ticket(tid)
        if assignee and assignee != actor:
            self.require(actor, 'tickets.assign')
            if 'tickets.manage' not in self.perms_of(assignee):
                raise CommunityError('assignee_lacks_permission')
        else:
            self.require(actor, 'tickets.manage')
            assignee = actor
        before = t.get('assignee')
        t['assignee'] = assignee
        if t['status'] == 'new':
            t['status'] = 'reviewing'
        self._t_hist(t, actor, 'assign', before=before, after=assignee)
        if assignee != actor:
            self.store.add_notification(assignee, 'Ticket atandı', f'{tid} numaralı destek talebi sana atandı.', 'admin', {'ticket_id': tid})
        self.store._save()
        return {'ok': True}

    def ticket_status(self, actor: str, tid: str, status: str, resolution: str = '') -> dict:
        self.require(actor, 'tickets.manage')
        if status not in TICKET_STATUSES:
            raise CommunityError('invalid_status')
        t = self._find_ticket(tid)
        resolution = ' '.join((resolution or '').split())[:600]
        if status == 'solved' and not resolution:
            raise CommunityError('resolution_required')
        before = t['status']
        t['status'] = status
        if resolution:
            t['resolution'] = resolution
        self._t_hist(t, actor, 'reopen' if before in ('solved', 'closed') and status not in ('solved', 'closed') else 'status',
                     before=before, after=status, resolution=resolution or None)
        self.store.add_notification(t['player_id'], 'Destek talebin güncellendi', f'{tid}: {TICKET_STATUSES[status]}{" • " + resolution[:80] if resolution else ""}', 'support', {'ticket_id': tid})
        live_hub.publish(t['player_id'], {'type': 'ticket_update', 'ticket': self._player_ticket_view(t)})
        self.store._save()
        return {'ok': True}

    def ticket_transactions(self, actor: str, tid: str) -> dict:
        """Bakiye/ödeme sorunlarında önce işlem geçmişi incelenir; inceleme
        kaydı ticketa yazılır ve ancak bundan sonra bakiye düzeltilebilir."""
        self.require(actor, 'tickets.manage')
        t = self._find_ticket(tid)
        pid = t['player_id']
        g = self._phase4()
        receipts = [deepcopy(r) for r in (g.get('receipts') or {}).values() if r.get('player_id') == pid][-40:]
        adjustments = [deepcopy(r) for r in (g.get('wallet_adjustments') or []) if r.get('player_id') == pid][-40:]
        rng = [{k: e.get(k) for k in ('game', 'wager_coins', 'payout_coins', 'created_at')} for e in (g.get('rng_events') or []) if e.get('player_id') == pid][-40:]
        a = self.store._data.get('accounts', {}).get(pid) or {}
        t['tx_review'] = {'actor': actor, 'at': _now()}
        self._t_hist(t, actor, 'tx_review')
        self.store._save()
        return {'ok': True, 'receipts': receipts[::-1], 'adjustments': adjustments[::-1], 'chance_games': rng[::-1],
                'stats': deepcopy(a.get('stats', {})), 'wallet': {'coins': int(a.get('chips', 0) or 0), 'diamonds': int(a.get('diamonds', 0) or 0)}}

    def ticket_wallet_adjust(self, actor: str, tid: str, currency: str, amount: int, reason: str) -> dict:
        self.require(actor, 'wallet.adjust')
        t = self._find_ticket(tid)
        rv = t.get('tx_review') or {}
        if not rv or _now() - int(rv.get('at', 0)) > 1800:
            raise CommunityError('review_transactions_first', 409)
        reason = ' '.join((reason or '').split())
        if len(reason) < 5:
            raise CommunityError('reason_required')
        from app.services.phase4_service import Phase4Service
        out = Phase4Service(self.store).staff_adjust_wallet(actor, t['player_id'], currency, int(amount), f'{tid}: {reason}'[:120])
        if out.get('ok'):
            self._t_hist(t, actor, 'wallet_adjust', currency=currency, amount=int(out.get('actual', 0)), reason=reason[:120])
            self.store._save()
        return out

    # ───────────── sohbetler ─────────────
    def _anti_spam(self, pid: str, text: str, channel: str) -> None:
        now = time.time()
        key = f'{channel}:{pid}'
        hits = [t for t in self._rate.get(key, []) if now - t < 30]
        if hits and now - hits[-1] < 1.5:
            raise CommunityError('slow_down', 429)
        if len(hits) >= 8:
            raise CommunityError('slow_down', 429)
        last = self._last_text.get(key)
        norm = text.lower().strip()
        if last and last[0] == norm and now - last[1] < 60:
            raise CommunityError('duplicate_message', 429)
        hits.append(now)
        self._rate[key] = hits
        self._last_text[key] = (norm, now)

    def _clean(self, text: str, limit: int) -> str:
        from app.core.textfilter import mask, is_spam
        text = ' '.join((text or '').split())
        if not text:
            raise CommunityError('empty_message')
        if len(text) > limit:
            raise CommunityError('message_too_long')
        if is_spam(text):
            raise CommunityError('message_rejected')
        text, _ = mask(text)
        return text

    def _cosmetic_names(self) -> dict:
        cfg = (self._phase4().get('config') or {}).get('cosmetics') or []
        return {str(x.get('id')): x for x in cfg if isinstance(x, dict)}

    def cosmetics_of(self, pid: str) -> dict:
        """Sohbette ve profilde görünen kozmetikler (takılı olanlar; varsayılanlar boş döner)."""
        a = self.store._data['accounts'].get(pid) or {}
        eq = a.get('equipped') or {}
        names = self._cosmetic_names()

        def pick(cat):
            iid = eq.get(cat)
            item = names.get(str(iid)) if iid else None
            if not item or item.get('default'):
                return None
            return {'id': iid, 'name': item.get('name'), 'rarity': item.get('rarity'), **({'color': item['color']} if item.get('color') else {}),
                    **({'emoji': item['emoji']} if item.get('emoji') else {})}
        elite_active = int((a.get('elite_member') or {}).get('until', 0) or 0) > _now()
        vip = a.get('vip') or {}
        return {'frame': pick('frame'), 'title': pick('title'), 'badge': pick('badge'), 'name_color': pick('name_color'),
                'chat_fx': pick('chat_fx'), 'elite': elite_active, 'vip_level': int(vip.get('level', 0) or 0)}

    def _author(self, pid: str) -> dict:
        a = self.store._data['accounts'].get(pid) or {}
        return {'player_id': pid, 'name': a.get('name', 'Oyuncu'), 'avatar_url': a.get('avatar_url'),
                'level': int(a.get('level', 1) or 1), 'vip_level': int((a.get('vip') or {}).get('level', 0) or 0),
                'role': self.role_of(pid), 'cosmetics': self.cosmetics_of(pid)}

    def _compose(self, pid: str, text: str, rows: list, reply_to: str = '', sticker: str = '', limit: int = 200) -> dict:
        """Yeni mesaj: metin ya da çıkartma (ikisi birden olabilir), isteğe bağlı yanıt."""
        sticker = (sticker or '').strip()
        if sticker and sticker not in STICKER_IDS:
            raise CommunityError('invalid_sticker')
        text = self._clean(text, limit) if (text or '').strip() else ''
        if not text and not sticker:
            raise CommunityError('empty_message')
        msg = {'id': uuid.uuid4().hex[:12], **self._author(pid), 'text': text, 'at': _now(), 'deleted': False}
        if sticker:
            st = next(x for x in STICKERS if x['id'] == sticker)
            msg['sticker'] = deepcopy(st)
        if reply_to:
            ref = next((x for x in reversed(rows) if x.get('id') == reply_to), None)
            if ref is None:
                raise CommunityError('reply_not_found', 404)
            msg['reply'] = {'id': ref['id'], 'player_id': ref.get('player_id') or ref.get('from'), 'name': ref.get('name'),
                            'text': '' if ref.get('deleted') else (ref.get('text') or (ref.get('sticker') or {}).get('label') or '')[:90]}
        return msg

    def chat_meta(self) -> dict:
        return {'stickers': deepcopy(STICKERS), 'quick_messages': list(QUICK_MESSAGES)}

    def _view_msg(self, m: dict, viewer: str, can_mod: bool) -> dict | None:
        blocked = set((self.store._data['accounts'].get(viewer) or {}).get('blocked', []))
        if m.get('player_id') in blocked:
            return None
        if m.get('deleted') and not can_mod:
            return {'id': m.get('id', ''), 'at': m.get('at') or m.get('created_at') or 0, 'deleted': True, 'text': '', 'player_id': m.get('player_id'), 'name': m.get('name')}
        out = deepcopy(m)
        # Eski kulüp mesajlarında yalnız 'created_at' vardı.
        out.setdefault('at', m.get('created_at') or 0)
        out['online'] = live_hub.is_online(m.get('player_id', ''))
        return out

    def _page(self, rows: list, viewer: str, before: str = '', limit: int = 30, can_mod: bool = False, min_at: float = 0, after_id: str = '') -> dict:
        limit = max(1, min(PAGE_MAX, int(limit or 30)))
        start = 0
        if after_id:
            marker = next((i for i, m in enumerate(rows) if m.get('id') == after_id), None)
            if marker is not None:
                start = marker + 1
        end = len(rows)
        if before:
            idx = next((i for i, m in enumerate(rows) if m['id'] == before), None)
            if idx is not None:
                end = idx
        out = []
        i = end - 1
        while i >= start and len(out) < limit:
            if min_at and float(rows[i].get('at') or 0) < min_at:
                # Pencereden eski mesajlar gösterilmez (kayıt silinmez; moderasyon için durur).
                i = start - 1
                break
            v = self._view_msg(rows[i], viewer, can_mod)
            if v is not None:
                out.append(v)
            i -= 1
        out.reverse()
        return {'messages': out, 'has_more': i >= start, 'online': live_hub.online_count()}

    def global_history(self, viewer: str, before: str = '', limit: int = 30) -> dict:
        # Global sohbet canlı kalsın: yalnız son 24 saatin mesajları görünür.
        clears = (self.store._data['accounts'].get(viewer) or {}).get('chat_clear_through') or {}
        return self._page(self._root()['global_chat'], viewer, before, limit, 'chat.moderate' in self.perms_of(viewer),
                          min_at=_now() - GLOBAL_CHAT_WINDOW_S, after_id=str(clears.get('global') or ''))

    def clear_chat(self, pid: str, channel: str) -> dict:
        if channel == 'global':
            rows = self._root()['global_chat']
            key = 'global'
        elif channel == 'club':
            club = self._club_of(pid)
            rows = club.setdefault('chat', [])
            key = f"club:{club.get('id', '')}"
        else:
            raise CommunityError('invalid_channel')
        marker = str(rows[-1].get('id') or '') if rows else ''
        if marker:
            account = self.store._data['accounts'].get(pid)
            if account is None:
                raise CommunityError('account_not_found', 404)
            account.setdefault('chat_clear_through', {})[key] = marker
            self.store._save()
        return {'ok': True, 'cleared_through': marker}

    def global_post(self, pid: str, text: str, reply_to: str = '', sticker: str = '') -> dict:
        self.can_chat(pid)
        root = self._root()
        msg = self._compose(pid, text, root['global_chat'], reply_to, sticker)
        self._anti_spam(pid, msg['text'] or f"sticker:{sticker}", 'global')
        root['global_chat'].append(msg)
        root['global_chat'] = root['global_chat'][-GLOBAL_CHAT_KEEP:]
        self.store._save()
        live_hub.broadcast({'type': 'chat', 'channel': 'global', 'message': msg})
        return {'ok': True, 'message': msg}

    def _club_of(self, pid: str) -> dict:
        a = self.store._data['accounts'].get(pid) or {}
        cid = a.get('club_id')
        club = self.store._data.setdefault('clubs', {}).get(cid) if cid else None
        if not club or pid not in club.get('members', []):
            raise CommunityError('not_in_club', 403)
        return club

    def club_role(self, club: dict, pid: str) -> str:
        if club.get('owner_id') == pid:
            return 'owner'
        if pid in (club.get('officers') or []):
            return 'officer'
        return 'member'

    def club_history(self, pid: str, before: str = '', limit: int = 30) -> dict:
        club = self._club_of(pid)
        can_mod = self.club_role(club, pid) in ('owner', 'officer') or 'chat.moderate' in self.perms_of(pid)
        clears = (self.store._data['accounts'].get(pid) or {}).get('chat_clear_through') or {}
        out = self._page(club.setdefault('chat', []), pid, before, limit, can_mod, after_id=str(clears.get(f"club:{club.get('id', '')}") or ''))
        for m in out['messages']:
            m['club_role'] = self.club_role(club, m.get('player_id', ''))
        out['my_role'] = self.club_role(club, pid)
        out['online_members'] = sum(1 for x in club.get('members', []) if live_hub.is_online(x))
        return out

    def club_post(self, pid: str, text: str, reply_to: str = '', sticker: str = '') -> dict:
        self.can_chat(pid)
        club = self._club_of(pid)
        msg = self._compose(pid, text, club.setdefault('chat', []), reply_to, sticker)
        self._anti_spam(pid, msg['text'] or f"sticker:{sticker}", 'club')
        msg['created_at'] = msg['at']
        msg['club_role'] = self.club_role(club, pid)
        club.setdefault('chat', []).append(msg)
        club['chat'] = club['chat'][-CLUB_CHAT_KEEP:]
        self.store._save()
        live_hub.publish(club.get('members', []), {'type': 'chat', 'channel': 'club', 'club_id': club.get('id'), 'message': msg})
        return {'ok': True, 'message': msg}

    def club_set_officer(self, pid: str, target: str, officer: bool) -> dict:
        club = self._club_of(pid)
        if club.get('owner_id') != pid:
            raise CommunityError('club_owner_only', 403)
        if target not in club.get('members', []) or target == pid:
            raise CommunityError('not_a_member')
        officers = set(club.get('officers') or [])
        officers.add(target) if officer else officers.discard(target)
        club['officers'] = sorted(officers)
        self.store._save()
        return {'ok': True, 'officers': club['officers']}

    def delete_message(self, actor: str, channel: str, message_id: str, reason: str = '') -> dict:
        # Oyuncu kendi mesajını her zaman silebilir (kayıt yine gizlenir, silinmez).
        own_rows = self._root()['global_chat'] if channel == 'global' else None
        if channel == 'club':
            try:
                own_rows = self._club_of(actor).get('chat', [])
            except CommunityError:
                own_rows = None
        own = next((x for x in (own_rows or []) if x['id'] == message_id and x.get('player_id') == actor), None)
        if own is not None:
            own['deleted'] = True
            own['deleted_by'] = actor
            own['deleted_at'] = _now()
            own['delete_reason'] = 'author'
            self.store._save()
            ev = {'type': 'chat_delete', 'channel': channel, 'message_id': message_id}
            if channel == 'global':
                live_hub.broadcast(ev)
            else:
                live_hub.publish(self._club_of(actor).get('members', []), ev)
            return {'ok': True, 'own': True}
        if channel == 'global':
            self.require(actor, 'chat.moderate')
            rows = self._root()['global_chat']
            targets = None
        elif channel == 'club':
            club = self._club_of(actor) if 'chat.moderate' not in self.perms_of(actor) else None
            if club is None:
                club = next((c for c in self.store._data.get('clubs', {}).values() if any(m['id'] == message_id for m in c.get('chat', []))), None)
                if club is None:
                    raise CommunityError('message_not_found', 404)
            elif self.club_role(club, actor) not in ('owner', 'officer'):
                raise CommunityError('club_moderator_only', 403)
            rows = club.get('chat', [])
            targets = club.get('members', [])
        else:
            raise CommunityError('invalid_channel')
        m = next((x for x in rows if x['id'] == message_id), None)
        if not m:
            raise CommunityError('message_not_found', 404)
        # Kayıt silinmez: gizlenir ve kim/neden sakla (moderasyon geçmişi).
        m['deleted'] = True
        m['deleted_by'] = actor
        m['deleted_at'] = _now()
        m['delete_reason'] = ' '.join((reason or '').split())[:160]
        self.audit(actor, 'chat_delete', channel=channel, message_id=message_id, player_id=m.get('player_id'), text=m.get('text', '')[:200])
        self.store._save()
        ev = {'type': 'chat_delete', 'channel': channel, 'message_id': message_id}
        live_hub.broadcast(ev) if targets is None else live_hub.publish(targets, ev)
        return {'ok': True}

    def delete_messages(self, actor: str, channel: str, message_ids: list[str]) -> dict:
        ids = list(dict.fromkeys(str(x) for x in message_ids if str(x)))
        if not ids or len(ids) > 50:
            raise CommunityError('invalid_message_selection')
        if channel == 'global':
            rows = self._root()['global_chat']
            targets = None
        elif channel == 'club':
            club = self._club_of(actor)
            rows = club.setdefault('chat', [])
            targets = club.get('members', [])
        else:
            raise CommunityError('invalid_channel')
        selected = [next((m for m in rows if m.get('id') == mid), None) for mid in ids]
        if any(m is None for m in selected):
            raise CommunityError('message_not_found', 404)
        if any(m.get('player_id') != actor for m in selected):
            raise CommunityError('not_your_message', 403)
        now = _now()
        for message in selected:
            message.update({'deleted': True, 'deleted_by': actor, 'deleted_at': now, 'delete_reason': 'author'})
        self.store._save()
        for mid in ids:
            event = {'type': 'chat_delete', 'channel': channel, 'message_id': mid}
            live_hub.broadcast(event) if targets is None else live_hub.publish(targets, event)
        return {'ok': True, 'deleted': len(ids)}

    def report_message(self, reporter: str, channel: str, message_id: str, category: str = 'chat', text: str = '') -> dict:
        if channel == 'global':
            rows = self._root()['global_chat']
        elif channel == 'club':
            rows = self._club_of(reporter).get('chat', [])
        elif channel == 'dm':
            conv = next((c for c in self._root()['dms'].values() if reporter in c.get('members', [])
                         and any(m['id'] == message_id for m in c.get('messages', []))), None)
            if conv is None:
                raise CommunityError('message_not_found', 404)
            rows = [{**m, 'player_id': m.get('from')} for m in conv['messages']]
        else:
            raise CommunityError('invalid_channel')
        idx = next((i for i, x in enumerate(rows) if x['id'] == message_id), None)
        if idx is None:
            raise CommunityError('message_not_found', 404)
        m = rows[idx]
        context = [deepcopy(x) for x in rows[max(0, idx - 10): idx + 5]]
        return self.file_complaint(reporter, m['player_id'], category or 'chat', text or f'{channel} sohbet mesajı', None,
                                   source=f'{channel}_chat', message_id=message_id, evidence={'channel': channel, 'message': deepcopy(m), 'chat': context})

    # ───────────── özel mesajlar ─────────────
    @staticmethod
    def _conv_id(a: str, b: str) -> str:
        x, y = sorted([a, b])
        return 'd' + hashlib.sha1(f'{x}|{y}'.encode()).hexdigest()[:18]

    def dm_pref(self, pid: str) -> str:
        a = self.store._data['accounts'].get(pid) or {}
        p = a.get('dm_pref') or 'everyone'
        return p if p in DM_PREFS else 'everyone'

    def dm_set_pref(self, pid: str, pref: str) -> dict:
        if pref not in DM_PREFS:
            raise CommunityError('invalid_pref')
        self.store._data['accounts'][pid]['dm_pref'] = pref
        self.store._save()
        return {'ok': True, 'dm_pref': pref}

    def _dm_view(self, m: dict, viewer: str) -> dict:
        out = deepcopy(m)
        if out.get('deleted'):
            out['text'] = ''
            out.pop('sticker', None)
        out['mine'] = out.get('from') == viewer
        return out

    def dm_send(self, pid: str, to: str, text: str = '', reply_to: str = '', sticker: str = '') -> dict:
        if pid == to:
            raise CommunityError('cannot_message_self')
        accounts = self.store._data['accounts']
        me, other = accounts.get(pid), accounts.get(to)
        if not me or not other or other.get('deleted'):
            raise CommunityError('user_not_found', 404)
        self.can_chat(pid)
        if to in (me.get('blocked') or []):
            raise CommunityError('you_blocked_user', 403)
        if pid in (other.get('blocked') or []):
            raise CommunityError('relationship_blocked', 403)
        friends = to in (me.get('friends') or []) and pid in (other.get('friends') or [])
        pref = self.dm_pref(to)
        if pref == 'nobody' or (pref == 'friends' and not friends):
            raise CommunityError('dm_closed', 403)
        root = self._root()
        cid = self._conv_id(pid, to)
        conv = root['dms'].setdefault(cid, {'id': cid, 'members': sorted([pid, to]), 'messages': [], 'read': {}, 'created_at': _now()})
        if not friends:
            # Taciz koruması: karşı taraf yanıtlamadan en fazla 3 mesaj.
            theirs = any(m.get('from') == to for m in conv['messages'])
            mine = sum(1 for m in conv['messages'] if m.get('from') == pid)
            if not theirs and mine >= DM_FIRST_CONTACT:
                raise CommunityError('dm_wait_reply', 429)
        msg = self._compose(pid, text, conv['messages'], reply_to, sticker, limit=500)
        self._anti_spam(pid, msg['text'] or f"sticker:{sticker}", f'dm:{to}')
        m = {'id': msg['id'], 'from': pid, 'name': msg['name'], 'text': msg['text'], 'at': msg['at'], 'deleted': False,
             **({'sticker': msg['sticker']} if msg.get('sticker') else {}), **({'reply': msg['reply']} if msg.get('reply') else {})}
        conv['messages'].append(m)
        conv['messages'] = conv['messages'][-DM_KEEP:]
        conv['updated_at'] = m['at']
        conv['read'][pid] = m['at']
        conv.setdefault('hidden', {}).pop(to, None)
        if not live_hub.is_online(to):
            # Çevrimdışıysa bildirim (aynı sohbetten 10 dakikada bir).
            last = int((conv.get('notified') or {}).get(to, 0) or 0)
            if m['at'] - last >= 600:
                conv.setdefault('notified', {})[to] = m['at']
                preview = m['text'][:60] or (m.get('sticker') or {}).get('label', 'Çıkartma')
                self.store.add_notification(to, f"{me.get('name', 'Bir oyuncu')} mesaj gönderdi", preview, 'dm', {'from_id': pid})
        self.store._save()
        live_hub.publish([to, pid], {'type': 'dm', 'conversation_id': cid, 'from': pid, 'to': to, 'message': m,
                                    'author': self._author(pid)})
        return {'ok': True, 'conversation_id': cid, 'message': self._dm_view(m, pid)}

    def dm_conversations(self, pid: str) -> dict:
        me = self.store._data['accounts'].get(pid) or {}
        blocked = set(me.get('blocked') or [])
        rows = []
        unread_total = 0
        for conv in self._root()['dms'].values():
            if pid not in conv.get('members', []):
                continue
            other = next((x for x in conv['members'] if x != pid), pid)
            if other in blocked:
                continue
            if int((conv.get('hidden') or {}).get(pid, 0) or 0) >= int(conv.get('updated_at', 0) or 0):
                continue
            visible = self._dm_visible_messages(conv, pid)
            seen = int((conv.get('read') or {}).get(pid, 0) or 0)
            unread = sum(1 for m in visible if m.get('from') != pid and int(m.get('at', 0)) > seen and not m.get('deleted'))
            unread_total += unread
            last = visible[-1] if visible else None
            rows.append({'conversation_id': conv['id'], 'player': {**(self._brief(other) or {'id': other}), 'cosmetics': self.cosmetics_of(other)},
                         'last': self._dm_view(last, pid) if last else None, 'unread': unread, 'updated_at': int(conv.get('updated_at', 0) or 0)})
        rows.sort(key=lambda r: -r['updated_at'])
        return {'conversations': rows[:100], 'unread_total': unread_total, 'dm_pref': self.dm_pref(pid)}

    @staticmethod
    def _dm_visible_messages(conv: dict, viewer: str) -> list:
        messages = conv.get('messages', [])
        marker_id = (conv.get('cleared_through') or {}).get(viewer)
        if not marker_id:
            return messages
        marker = next((i for i, message in enumerate(messages) if message.get('id') == marker_id), None)
        return messages[marker + 1:] if marker is not None else messages

    def dm_history(self, pid: str, other: str, before: str = '', limit: int = 40) -> dict:
        cid = self._conv_id(pid, other)
        conv = self._root()['dms'].get(cid)
        if not conv:
            return {'conversation_id': cid, 'messages': [], 'has_more': False, 'player': self._brief(other),
                    'can_send': other in self.store._data['accounts']}
        limit = max(1, min(PAGE_MAX, int(limit or 40)))
        msgs = self._dm_visible_messages(conv, pid)
        end = len(msgs)
        if before:
            idx = next((i for i, m in enumerate(msgs) if m['id'] == before), None)
            if idx is not None:
                end = idx
        start = max(0, end - limit)
        page = msgs[start:end]
        if not before and msgs:
            conv.setdefault('read', {})[pid] = int(msgs[-1]['at'])
            self.store._save()
            live_hub.publish(other, {'type': 'dm_read', 'conversation_id': cid, 'by': pid, 'at': int(msgs[-1]['at'])})
        return {'conversation_id': cid, 'messages': [self._dm_view(m, pid) for m in page], 'has_more': start > 0,
                'player': {**(self._brief(other) or {'id': other}), 'cosmetics': self.cosmetics_of(other)},
                'their_read_at': int((conv.get('read') or {}).get(other, 0) or 0)}

    def dm_clear(self, pid: str, other: str) -> dict:
        conv = self._root()['dms'].get(self._conv_id(pid, other))
        if not conv:
            return {'ok': True, 'cleared_through': ''}
        marker = str((conv.get('messages') or [{}])[-1].get('id') or '')
        if marker:
            conv.setdefault('cleared_through', {})[pid] = marker
            self.store._save()
        return {'ok': True, 'cleared_through': marker}

    def dm_delete(self, pid: str, other: str, message_id: str) -> dict:
        conv = self._root()['dms'].get(self._conv_id(pid, other))
        m = next((x for x in (conv or {}).get('messages', []) if x['id'] == message_id), None)
        if not m:
            raise CommunityError('message_not_found', 404)
        if m.get('from') != pid:
            raise CommunityError('not_your_message', 403)
        m['deleted'] = True
        m['deleted_at'] = _now()
        self.store._save()
        live_hub.publish(conv['members'], {'type': 'dm_delete', 'conversation_id': conv['id'], 'message_id': message_id})
        return {'ok': True}

    def dm_delete_many(self, pid: str, other: str, message_ids: list[str]) -> dict:
        conv = self._root()['dms'].get(self._conv_id(pid, other))
        ids = list(dict.fromkeys(str(x) for x in message_ids if str(x)))
        if not ids or len(ids) > 50:
            raise CommunityError('invalid_message_selection')
        if not conv:
            raise CommunityError('message_not_found', 404)
        selected = [next((m for m in conv.get('messages', []) if m.get('id') == mid), None) for mid in ids]
        if any(m is None for m in selected):
            raise CommunityError('message_not_found', 404)
        if any(m.get('from') != pid for m in selected):
            raise CommunityError('not_your_message', 403)
        now = _now()
        for message in selected:
            message.update({'deleted': True, 'deleted_at': now})
        self.store._save()
        for mid in ids:
            live_hub.publish(conv['members'], {'type': 'dm_delete', 'conversation_id': conv['id'], 'message_id': mid})
        return {'ok': True, 'deleted': len(ids)}

    def dm_hide(self, pid: str, other: str) -> dict:
        """Sohbeti listeden kaldırır (yalnız kendisi için; yeni mesaj gelince geri döner)."""
        conv = self._root()['dms'].get(self._conv_id(pid, other))
        if conv:
            conv.setdefault('hidden', {})[pid] = _now()
            self.store._save()
        return {'ok': True}

    # ───────────── ceza itirazları ─────────────
    def appeal_file(self, pid: str, sanction_id: str, text: str) -> dict:
        text = ' '.join((text or '').split())
        if len(text) < 10:
            raise CommunityError('appeal_too_short')
        sanction = next((x for x in self._sanctions() if x.get('id') == sanction_id and x.get('player_id') == pid), None)
        if not sanction:
            raise CommunityError('sanction_not_found', 404)
        if sanction.get('type') == 'warn':
            raise CommunityError('appeal_not_allowed')
        root = self._root()
        if any(x['sanction_id'] == sanction_id for x in root['appeals']):
            raise CommunityError('appeal_exists')
        state = self.active_sanctions(pid)
        if not any(r.get('id') == sanction_id for r in state['rows']):
            raise CommunityError('sanction_not_active')
        row = {'id': 'I' + uuid.uuid4().hex[:9].upper(), 'player_id': pid, 'sanction_id': sanction_id, 'sanction': deepcopy(sanction),
               'text': text[:800], 'status': 'pending', 'created_at': _now(), 'decided_by': None, 'decision_note': '', 'decided_at': None}
        root['appeals'].append(row)
        root['appeals'] = root['appeals'][-3000:]
        self._notify_staff('appeals.manage', {'type': 'appeal_new', 'id': row['id']})
        self.store._save()
        return {'ok': True, 'appeal': deepcopy(row)}

    def appeals_mine(self, pid: str) -> list[dict]:
        return [deepcopy(x) for x in reversed(self._root()['appeals']) if x['player_id'] == pid][:30]

    def appeals_list(self, actor: str, status: str = '') -> list[dict]:
        self.require(actor, 'appeals.manage')
        rows = [x for x in self._root()['appeals'] if not status or x['status'] == status]
        out = []
        for x in reversed(rows[-500:]):
            r = deepcopy(x)
            r['player'] = self._brief(x['player_id'])
            out.append(r)
        return out

    def appeal_decide(self, actor: str, appeal_id: str, accept: bool, note: str = '') -> dict:
        self.require(actor, 'appeals.manage')
        note = ' '.join((note or '').split())[:300]
        if not note:
            raise CommunityError('reason_required')
        row = next((x for x in self._root()['appeals'] if x['id'] == appeal_id), None)
        if not row:
            raise CommunityError('appeal_not_found', 404)
        if row['status'] != 'pending':
            raise CommunityError('appeal_already_decided')
        typ = (row.get('sanction') or {}).get('type', '')
        if accept:
            # Cezayı kaldırma yetkisi de gerekir (ör. ban itirazını yalnız ban yetkilisi kabul eder).
            self.require(actor, _SANCTION_PERM.get(typ, 'sanction.ban'))
            for x in self._sanctions():
                if x.get('id') == row['sanction_id'] and x.get('active', True):
                    x['active'] = False
                    x['revoked_at'] = _now()
                    x['revoked_by'] = actor
                    x['revoke_reason'] = f'itiraz kabul: {note}'
        row.update({'status': 'accepted' if accept else 'rejected', 'decided_by': actor, 'decision_note': note, 'decided_at': _now()})
        self.audit(actor, 'appeal_accept' if accept else 'appeal_reject', player_id=row['player_id'], appeal_id=appeal_id,
                   sanction_id=row['sanction_id'], reason=note)
        self.store.add_notification(row['player_id'], 'İtirazın sonuçlandı',
                                    ('İtirazın kabul edildi, cezan kaldırıldı. ' if accept else 'İtirazın reddedildi. ') + f'Not: {note[:120]}',
                                    'moderation', {'appeal_id': appeal_id})
        live_hub.publish(row['player_id'], {'type': 'appeal_decided', 'appeal_id': appeal_id, 'accepted': accept})
        self.store._save()
        return {'ok': True, 'appeal': deepcopy(row)}

    # ───────────── yönetici: oyuncu dosyası ─────────────
    def player_dossier(self, actor: str, pid: str) -> dict:
        """Tek ekranda oyuncu: hesap, bakiye hareketleri, satın almalar, transferler,
        oyun geçmişi, şikâyetler (hakkında / yaptığı), cezalar, itirazlar, destek, denetim."""
        self.require(actor, 'players.view')
        a = self.store._data['accounts'].get(pid)
        if not a:
            raise CommunityError('user_not_found', 404)
        root = self._root()
        perms = self.perms_of(actor)
        sec = a.get('security') or {}
        email = str(a.get('email') or '')
        masked = (email[:2] + '***' + email[email.find('@'):]) if '@' in email else ''
        account = {'id': pid, 'public_id': a.get('public_id'), 'name': a.get('name'), 'avatar_url': a.get('avatar_url'),
                   'is_guest': bool(a.get('is_guest')), 'email': masked, 'created_at': a.get('created_at'), 'last_seen': a.get('last_seen'),
                   'online': live_hub.is_online(pid), 'level': int(a.get('level', 1) or 1), 'xp': int(a.get('xp', 0) or 0),
                   'coins': int(a.get('chips', 0) or 0), 'diamonds': int(a.get('diamonds', 0) or 0), 'tickets': int(a.get('tickets', 0) or 0),
                   'vip': deepcopy(a.get('vip') or {}), 'elite': deepcopy(a.get('elite') or {}), 'club_id': a.get('club_id'),
                   'stats': deepcopy(a.get('stats') or {}), 'device_accounts': int(sec.get('device_account_count', 1) or 1),
                   'risk_flags': list(sec.get('risk_flags') or []), 'role': self.role_of(pid), 'cosmetics': self.cosmetics_of(pid),
                   'friends': len(a.get('friends') or []), 'blocked_count': len(a.get('blocked') or [])}
        against = [self._complaint_row_brief(c) for c in reversed(root['complaints']) if c['target_id'] == pid][:50]
        made = [self._complaint_row_brief(c) for c in reversed(root['complaints']) if c['reporter_id'] == pid][:50]
        tickets = [{'id': t['id'], 'category': t.get('category'), 'subject': t.get('subject'), 'status': t.get('status'),
                    'created_at': t.get('created_at')} for t in reversed(root['tickets']) if t.get('player_id') == pid][:30]
        audit = [deepcopy(x) for x in reversed(root['audit']) if x.get('player_id') == pid or x.get('to_id') == pid][:60]
        transfers = deepcopy(((a.get('coin_transfers') or {}).get('history') or [])[:40])
        out = {'account': account, 'sanctions': self.sanction_history(actor, pid), 'active_sanctions': self.active_sanctions(pid),
               'appeals': [deepcopy(x) for x in reversed(root['appeals']) if x['player_id'] == pid][:20],
               'complaints_against': against, 'complaints_made': made, 'tickets': tickets, 'audit': audit,
               'matches': deepcopy((a.get('match_history') or [])[:30]), 'transfers': transfers,
               'purchases': deepcopy(list(reversed(a.get('purchase_history') or []))[:50]),
               'sanction_types': [{'id': k, 'label': v} for k, v in SANCTION_LABELS.items()], 'sanction_presets': deepcopy(SANCTION_PRESETS)}
        # Bakiye hareketleri yalnız bakiye/oyuncu yetkisi olanlara.
        out['ledger'] = deepcopy((a.get('ledger') or [])[:150]) if ('wallet.adjust' in perms or 'players.view' in perms) else []
        return out

    def _complaint_row_brief(self, c: dict) -> dict:
        return {'id': c['id'], 'category': c.get('category'), 'category_label': COMPLAINT_CATEGORIES.get(c.get('category'), ''),
                'status': c.get('status'), 'reporter': self._brief(c.get('reporter_id')), 'target': self._brief(c.get('target_id')),
                'text': (c.get('text') or '')[:160], 'created_at': c.get('created_at')}

    # ───────────── yardımcılar ─────────────
    def _notify_staff(self, perm: str, event: dict) -> None:
        if getattr(self.store, 'local_only', False):
            return  # sistem testi deposu gerçek yetkilileri rahatsız etmez
        ids = [pid for pid in list(self._staff_roles()) if perm in self.perms_of(pid)]
        try:
            from app.core.config import settings
            ids += [pid for pid in settings.owner_ids if pid not in ids]
        except Exception:
            pass
        live_hub.publish(ids, {**event, 'channel': 'staff'})

    def staff_summary(self, actor: str) -> dict:
        perms = self.perms_of(actor)
        out: dict[str, Any] = {'me': self.me(actor)}
        if 'complaints.view' in perms:
            c = self._root()['complaints']
            out['complaints_open'] = sum(1 for x in c if x['status'] in ('new', 'reviewing', 'assigned', 'pending_action'))
            out['complaints_new'] = sum(1 for x in c if x['status'] == 'new')
            out['complaints_mine'] = sum(1 for x in c if x.get('assignee') == actor and x['status'] not in ('resolved', 'rejected'))
        if 'tickets.view' in perms:
            t = self._root()['tickets']
            out['tickets_open'] = sum(1 for x in t if x['status'] not in ('solved', 'closed'))
            out['tickets_new'] = sum(1 for x in t if x['status'] == 'new')
            out['tickets_mine'] = sum(1 for x in t if x.get('assignee') == actor and x['status'] not in ('solved', 'closed'))
        if 'appeals.manage' in perms:
            out['appeals_pending'] = sum(1 for x in self._root()['appeals'] if x['status'] == 'pending')
        if 'players.view' in perms:
            log = self.store._data.get('transfer_log') or []
            day = _now() - 86400
            out['transfers_review_24h'] = sum(1 for x in log if x.get('review') and int(x.get('at', 0)) >= day)
        out['online'] = live_hub.online_count()
        return out
