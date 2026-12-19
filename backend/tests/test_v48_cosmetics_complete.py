"""v48: Mağazada satılan HER ürünün önizlemesi ve oyunda bir karşılığı var.

Yeni bir ürün kataloğa eklenip istemcide karşılığı unutulursa bu test düşer;
böylece çalışmayan bir ürün satışa çıkmaz."""
import pathlib
import re

import pytest

from app.services.account_store import AccountStore
from app.services.phase4_service import Phase4Service

MOBILE = pathlib.Path(__file__).resolve().parents[2] / 'mobile'
LIB = MOBILE / 'lib'


def _catalog(tmp_path):
    return Phase4Service(AccountStore(tmp_path / 'c.json'))._global()['config']['cosmetics']


def _sold(items):
    return [x for x in items if not x.get('store_hidden') and not x.get('default')]


def _dart_map(name):
    src = (LIB / 'core' / 'cosmetic_catalog.dart').read_text(encoding='utf-8')
    block = re.search(rf'{name} = \{{(.*?)\n\}};', src, re.S).group(1)
    return dict(re.findall(r"'([^']+)': '([^']+)'", block))


@pytest.fixture(scope='module')
def lib_text():
    return '\n'.join(p.read_text(encoding='utf-8') for p in LIB.rglob('*.dart'))


def test_every_sold_item_has_client_support(tmp_path, lib_text):
    items = _sold(_catalog(tmp_path))
    colors, badges, titles = _dart_map('kNameColors'), _dart_map('kBadgeEmojis'), _dart_map('kTitleNames')
    missing = []
    for x in items:
        cid, cat = x['id'], x['category']
        if cat == 'name_color':
            ok = colors.get(cid) == x.get('color')
        elif cat == 'badge':
            ok = badges.get(cid) == x.get('emoji')
        elif cat == 'title':
            ok = cid in titles
        elif cat == 'music_kit':
            ok = (MOBILE / 'assets' / 'sfx' / f'{cid}.ogg').exists() and (MOBILE / 'assets' / 'music' / 'kits' / f'{cid}.ogg').exists()
        elif cat == 'sound_pack':
            suffix = '' if cid == 'sound_classic' else '_' + cid.removeprefix('sound_')
            ok = all((MOBILE / 'assets' / 'sfx' / f'{n}{suffix}.ogg').exists() for n in ('tile_pick', 'tile_drop', 'discard', 'take_left', 'rack_slide', 'turn')) and f"'{cid}'" in lib_text
        else:
            # ıstaka, taş, çuha, çerçeve, zafer/giriş/sohbet efekti: istemci bu kimliği tanımalı
            ok = f"'{cid}'" in lib_text
        if not ok:
            missing.append(f'{cat}:{cid}')
    assert not missing, f'İstemcide karşılığı olmayan satılık ürünler: {missing}'


def test_every_category_has_a_store_preview():
    src = (LIB / 'features' / 'phase4' / 'cosmetic_showcase.dart').read_text(encoding='utf-8')
    for cat in ('rack', 'tiles', 'cloth', 'frame', 'name_color', 'title', 'badge', 'chat_fx', 'sound_pack', 'music_kit'):
        assert f"case '{cat}':" in src, cat
    for cat in ('victory_fx', 'spawn_fx', 'music_kit', 'sound_pack'):
        assert f"cat == '{cat}'" in src, cat
