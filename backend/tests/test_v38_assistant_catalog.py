"""Asistan menüsü: oyuncu yalnız bildiği soruları seçer; her menü sorusu kendi
konusunun hazır cevabını alır ("biraz daha açar mısın" dönmez)."""
from pathlib import Path

from app.services.account_store import AccountStore
from app.services.assistant import Assistant, CATALOG_QUESTIONS, INTENT_BY_ID


def _a(tmp_path: Path) -> Assistant:
    s = AccountStore(tmp_path / 'a.json', local_only=True)
    s.ensure('pc', 'Can', None, None, is_guest=False)
    return Assistant(s)


def test_catalog_shape_and_no_drafts(tmp_path):
    a = _a(tmp_path)
    cat = a.history('pc')['catalog']
    assert [c['id'] for c in cat][0] == 'kural'
    all_q = [q for c in cat for q in c['questions']]
    assert len(all_q) == len({q.lower() for q in all_q})
    menu = {q for _, q, _ in CATALOG_QUESTIONS}
    drafts = [r['q'] for r in a.faq() if not r.get('approved') and r['q'] not in menu]
    assert drafts and not any(d in all_q for d in drafts)
    assert '99 ya da 100 puanla açabilir miyim?' in all_q  # sahip onayladı


def test_every_menu_question_gets_its_answer(tmp_path):
    a = _a(tmp_path)
    for i, c in enumerate(a.history('pc')['catalog']):
        for j, q in enumerate(c['questions']):
            pid = f'pc{i}_{j}'  # dakika sınırına takılmasın diye her soru ayrı oyuncudan
            a.store.ensure(pid, 'Can', None, None, is_guest=False)
            out = a.reply(pid, q)
            assert 'biraz daha açar' not in out['reply'] and 'Tam anlayamadım' not in out['reply'], q
    for _, q, intent in CATALOG_QUESTIONS:
        assert intent in INTENT_BY_ID


def test_99_answer(tmp_path):
    out = _a(tmp_path).reply('pc', '99 ya da 100 puanla açabilir miyim?')
    assert out['source'] == 'faq' and 'elden bitebilirsin' in out['reply']
