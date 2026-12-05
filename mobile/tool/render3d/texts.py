"""Slot kazanç yazıları: altın 3D harf, renkli kalın arka kalıp."""
import math, os, sys, bpy
sys.path.insert(0, os.path.dirname(__file__))
from common import *

ITEMS = [('big', 'BÜYÜK KAZANÇ', (0.35, 0.08, 0.55)),
         ('mega', 'MEGA KAZANÇ', (0.65, 0.03, 0.10)),
         ('super', 'SÜPER MEGA', (0.02, 0.35, 0.22)),
         ('jackpot', 'JACKPOT', (0.55, 0.05, 0.45))]
d = os.path.join(OUT, 'win'); os.makedirs(d, exist_ok=True)
for key, body, back in ITEMS:
    sc = reset((960, 260), int(os.environ.get('SAMPLES', '40')))
    studio()
    softbox('front', (0, -9, -0.5), (math.radians(90), 0, 0), 9, 2.4, (1.0, 0.93, 0.8))
    t = text3d(body, 1.0, 0.16, 0.035)
    t.data.space_character = 1.02
    t.data.materials.append(gold('G', 0.16))
    # arka kalıp: aynı yazı, kalın ve renkli, biraz geride ve büyük kenarlı
    b = text3d(body, 1.0, 0.1, 0.03)
    b.data.offset = 0.07
    b.data.space_character = 1.02
    b.location = (0, 0.22, -0.03)
    b.data.materials.append(mat('B', back, rough=0.25, coat=0.8))
    cam = camera((0, -12, -1.2), (0, 0, 0.0), 50, ortho=len(body) * 0.62 + 0.8)
    render(os.path.join(d, key + '.png'))
