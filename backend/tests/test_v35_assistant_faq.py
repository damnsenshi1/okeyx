"""Asistan SSS: onaylı hazır cevap öncelikli; taslak (kural) cevaplar oyuncuya gösterilmez;
yönetici listesi varsayılanın yerine geçer."""
from pathlib import Path

from app.services.account_store import AccountStore
from app.services.assistant import Assistant
from app.services.assistant_faq import DEFAULT_FAQ


def _store(tmp_path: Path):
    s = AccountStore(tmp_path / 'a.json')
    s.ensure('pa', 'Ali', None, None, is_guest=False)
    return s


def test_rule_answers_start_as_drafts():
    # Kural cevapları sahibin onayıyla açılır; şimdilik yalnız 99/100 sorusu onaylı.
    assert all(not r['approved'] for r in DEFAULT_FAQ if r['cat'] == 'kural' and r['id'] != 'r101_99')
    assert len(DEFAULT_FAQ) >= 40


def test_approved_faq_wins_and_drafts_hidden(tmp_path):
    a = Assistant(_store(tmp_path))
    out = a.reply('pa', 'Masadan birini nasıl atarım?')
    assert out['source'] == 'faq' and '15 dakika' in out['reply']
    # taslak kural cevabı dönmez
    out2 = a.reply('pa', "99'da elden bitebilir miyim")
    assert out2['source'] != 'faq'


def test_staff_list_overrides_and_chips(tmp_path):
    a = Assistant(_store(tmp_path))
    a.set_faq([{'id': 'x', 'cat': 'kural', 'q': '99 ile açabilir miyim?', 'a': 'Hayır, en az 101 gerekir.', 'tags': ['99'], 'approved': True, 'chip': True}])
    out = a.reply('pa', '99 ile açabilir miyim?')
    assert out['source'] == 'faq' and '101' in out['reply']
    assert a.history('pa')['suggest'] == ['99 ile açabilir miyim?']
