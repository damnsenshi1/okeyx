"""Staff-scheduled inbox notices. Delivery counts refer to the in-game inbox."""
import uuid
from copy import deepcopy
from app.services.account_store import _now, _istanbul_hour


def public_rows(store):
    with store._lock:
        rows = store._data.get('phase4', {}).get('announcements', {})
        return [deepcopy(r) for r in reversed(list(rows.values()))]


def manage(service, actor, request):
    service.require_staff(actor, 'events')
    store = service.store
    action = request.get('action')
    now = _now()
    with store._lock:
        rows = service._global().setdefault('announcements', {})
        key = request.get('id') or ''
        if not isinstance(key, str):
            return {'ok': False, 'code': 'invalid_id'}
        prior = rows.get(key)
        if key and not prior:
            return {'ok': False, 'code': 'not_found'}
        if prior and request.get('revision') != prior['revision']:
            return {'ok': False, 'code': 'changed'}
        if action == 'draft' and (not prior or prior['state'] == 'draft'):
            title, message = (str(request.get(k) or '').strip() for k in ('title','message'))
            target = request.get('target')
            when = request.get('at')
            if not (1 <= len(title) <= 52 and 1 <= len(message) <= 180 and
                    target in ('all','vip','guest','registered') and type(when) is int and
                    now <= when <= now + 90 * 86400 and 9 <= _istanbul_hour(when) < 21):
                return {'ok': False, 'code': 'invalid_notice'}
            if not key:
                if len(rows) >= 100:
                    finished = next((k for k,v in rows.items() if v['state'] in ('done','cancelled','expired')), None)
                    if not finished:
                        return {'ok':False,'code':'notice_limit'}
                    del rows[finished]
                key = uuid.uuid4().hex
            row = dict(id=key, title=title, message=message, target=target, at=when,
                       state='draft', delivered=0, opened=0)
        elif prior and action == 'schedule' and prior['state'] == 'draft' and prior['at'] >= now:
            row = dict(prior, state='scheduled')
        elif prior and action == 'cancel' and prior['state'] in ('draft','scheduled'):
            row = dict(prior, state='cancelled')
        else:
            return {'ok':False,'code':'invalid_transition'}
        row['revision'] = (prior or {}).get('revision', 0) + 1
        rows[key] = row
        service._audit(actor, 'notice_'+action, notice_id=key, revision=row['revision'], target=row['target'], at=row['at'])
        store._save()
        return {'ok':True,'notice':deepcopy(row)}


def deliver(store, now=None):
    now = int(now or _now())
    if not store.ready or not 9 <= _istanbul_hour(now) < 21:
        return 0
    total = 0
    with store._lock:
        rows = store._data.get('phase4', {}).get('announcements', {})
        for key, row in rows.items():
            if row['state'] != 'scheduled' or now < row['at']:
                continue
            if now - row['at'] >= 3600:
                row['state'] = 'expired'
                store._save()
                continue
            for pid, a in store._data.get('accounts', {}).items():
                if (a.get('notification_prefs') or {}).get('event') is False:
                    continue
                target = row['target']
                if target == 'vip' and not int((a.get('vip') or {}).get('level') or 0):
                    continue
                if target in ('guest','registered') and bool(a.get('is_guest')) != (target=='guest'):
                    continue
                # Persist the cooldown and count in the same snapshot as the inbox row.
                if now - int(a.get('last_notice_at') or 0) < 86400:
                    continue
                a['last_notice_at'] = now
                row['delivered'] += 1
                store.add_notification(pid, row['title'], row['message'], 'announcement',
                                       {'notice_id': key, 'dedupe': key})
                total += 1
                if total >= 30:
                    return total
            row['state'] = 'done'
            store._save()
    return total
