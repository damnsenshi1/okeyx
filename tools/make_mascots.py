"""16 kedi + 16 köpek pozu. Yüz deseni her pozda aynı kalır.
ESKİ çizim aracı — artık kullanılmıyor; maskotlar sahibin gönderdiği kedi/köpek setlerinden kesildi. Tarif: tekir kedi (beyaz yüz/göğüs/pati, sarı-yeşil göz, pembe burun,
kırmızı tasma, altın çan) ve krem köpek (koyu kulak ve maske, kahverengi göz,
koyu tasma, altın pati madalyası).
"""
from pathlib import Path
import math
from PIL import Image, ImageDraw

OUT = Path('/workspace/okeyx/mobile/assets/fun/mascots')
OUT.mkdir(parents=True, exist_ok=True)
POSES = ['happy','love','play','surprised','wink','sad','eating','sleep','yawn','celebrate','curious','attention','clean','angry','content','request']


def _ellipse(d, box, fill, outline=None, width=2):
    d.ellipse(box, fill=fill, outline=outline, width=width)


def _eye(d, cx, cy, pose, side, cat=True):
    if pose in ('sleep',):
        d.arc((cx - 16, cy - 8, cx + 16, cy + 10), 200, 340, fill=(40, 28, 22), width=4)
        return
    if pose == 'wink' and side == 'left':
        d.arc((cx - 16, cy - 6, cx + 16, cy + 12), 200, 340, fill=(40, 28, 22), width=4)
        return
    iris = (196, 214, 64) if cat else (122, 74, 36)
    wide = pose in ('surprised', 'attention', 'curious')
    h = 34 if wide else 26
    _ellipse(d, (cx - 16, cy - h // 2, cx + 16, cy + h // 2), (255, 250, 240), (40, 28, 22), 3)
    _ellipse(d, (cx - 8, cy - 10, cx + 8, cy + 10), iris)
    pupil_h = 14 if cat else 8
    _ellipse(d, (cx - 4, cy - pupil_h // 2, cx + 4, cy + pupil_h // 2), (30, 22, 18))
    d.ellipse((cx - 6, cy - 8, cx - 1, cy - 3), fill=(255, 255, 255))
    if pose == 'sad':
        d.arc((cx - 18, cy - 22, cx + 18, cy - 4), 20, 160, fill=(40, 28, 22), width=3)


def _mouth(d, pose, cat=True):
    y = 292
    if pose == 'sad':
        d.arc((220, y - 8, 292, y + 28), 200, 340, fill=(180, 70, 80), width=4)
    elif pose in ('surprised', 'yawn'):
        _ellipse(d, (236, y - 6, 276, y + (36 if pose == 'yawn' else 22)), (80, 30, 40))
    elif pose == 'eating':
        d.pieslice((228, y - 10, 284, y + 24), 20, 160, fill=(196, 90, 90))
    elif pose == 'angry':
        d.line((230, y + 8, 282, y + 8), fill=(160, 50, 50), width=4)
    else:
        d.arc((226, y - 16, 286, y + 18), 20, 160, fill=(180, 70, 80), width=4)
        if pose in ('happy', 'love', 'play', 'celebrate', 'content'):
            if cat:
                d.polygon([(256, y - 2), (248, y + 10), (264, y + 10)], fill=(236, 150, 160))
            else:
                d.ellipse((246, y + 2, 266, y + 16), fill=(214, 120, 130))


def _extras(d, pose):
    if pose == 'love':
        for cx, cy in ((120, 150), (390, 130)):
            d.polygon([(cx, cy + 8), (cx - 14, cy - 4), (cx, cy - 14), (cx + 14, cy - 4)], fill=(230, 70, 90))
            d.ellipse((cx - 16, cy - 16, cx, cy), fill=(230, 70, 90))
            d.ellipse((cx, cy - 16, cx + 16, cy), fill=(230, 70, 90))
    elif pose == 'play':
        d.ellipse((360, 300, 430, 370), fill=(214, 70, 60), outline=(255, 220, 180), width=3)
    elif pose == 'sleep':
        d.text((340, 120), 'z z Z', fill=(90, 80, 140))
    elif pose == 'celebrate':
        for i, col in enumerate([(255, 196, 60), (80, 200, 160), (230, 80, 90)]):
            d.regular_polygon((140 + i * 90, 110, 16), 5, rotation=20, fill=col)
    elif pose == 'curious':
        d.ellipse((350, 150, 400, 210), outline=(255, 210, 90), width=4)
        d.text((362, 162), '?', fill=(255, 210, 90))
    elif pose == 'request':
        d.ellipse((330, 250, 400, 310), fill=(232, 170, 80), outline=(120, 70, 30), width=3)
    elif pose == 'clean':
        d.arc((300, 250, 390, 340), 200, 20, fill=(180, 200, 230), width=6)
    elif pose == 'eating':
        d.ellipse((330, 330, 420, 390), fill=(230, 180, 90), outline=(120, 70, 30), width=3)
    elif pose == 'attention':
        d.polygon([(390, 140), (404, 176), (376, 176)], fill=(255, 196, 60))


def draw_cat(pose):
    im = Image.new('RGBA', (512, 512), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    # kuyruk
    d.arc((70, 250, 220, 460), 80, 260, fill=(176, 104, 42), width=22)
    # gövde tekir
    _ellipse(d, (150, 250, 370, 470), (196, 122, 48), (120, 70, 28), 3)
    for y in (300, 340, 380):
        d.arc((180, y, 340, y + 40), 200, 340, fill=(120, 70, 30), width=4)
    # beyaz göğüs
    _ellipse(d, (210, 330, 310, 460), (248, 244, 236))
    # beyaz patiler
    _ellipse(d, (175, 420, 235, 475), (248, 244, 236), (180, 160, 140), 2)
    _ellipse(d, (285, 420, 345, 475), (248, 244, 236), (180, 160, 140), 2)
    # kafa
    _ellipse(d, (150, 120, 362, 340), (196, 122, 48), (120, 70, 28), 3)
    # kulaklar
    d.polygon([(160, 180), (130, 70), (220, 150)], fill=(196, 122, 48), outline=(120, 70, 28))
    d.polygon([(352, 180), (382, 70), (292, 150)], fill=(196, 122, 48), outline=(120, 70, 28))
    d.polygon([(168, 170), (148, 96), (210, 152)], fill=(236, 160, 170))
    d.polygon([(344, 170), (364, 96), (302, 152)], fill=(236, 160, 170))
    # beyaz yüz
    _ellipse(d, (188, 190, 324, 330), (248, 244, 236))
    # çizgiler alın
    d.arc((210, 140, 250, 190), 200, 340, fill=(120, 70, 30), width=3)
    d.arc((262, 140, 302, 190), 200, 340, fill=(120, 70, 30), width=3)
    ear_drop = 18 if pose == 'sad' else 0
    if ear_drop:
        pass
    _eye(d, 220, 230, pose, 'left', True)
    _eye(d, 292, 230, pose, 'right', True)
    # pembe burun
    d.polygon([(256, 262), (244, 250), (268, 250)], fill=(236, 140, 160))
    d.line((256, 262, 256, 278), fill=(160, 90, 100), width=2)
    _mouth(d, pose, True)
    # kırmızı tasma + altın çan
    d.arc((175, 300, 337, 390), 10, 170, fill=(176, 28, 36), width=14)
    _ellipse(d, (240, 352, 272, 388), (232, 184, 48), (120, 80, 20), 2)
    d.ellipse((250, 366, 262, 378), fill=(120, 80, 20))
    _extras(d, pose)
    return im


def draw_dog(pose):
    im = Image.new('RGBA', (512, 512), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    d.arc((80, 280, 210, 450), 90, 250, fill=(232, 214, 184), width=20)
    _ellipse(d, (145, 260, 375, 475), (236, 214, 176), (90, 64, 40), 3)
    _ellipse(d, (200, 340, 320, 470), (248, 236, 214))
    _ellipse(d, (170, 425, 235, 480), (236, 214, 176), (90, 64, 40), 2)
    _ellipse(d, (285, 425, 350, 480), (236, 214, 176), (90, 64, 40), 2)
    # kulaklar koyu
    d.polygon([(150, 200), (90, 80), (210, 170)], fill=(48, 34, 28))
    d.polygon([(362, 200), (422, 80), (302, 170)], fill=(48, 34, 28))
    if pose == 'attention':
        d.polygon([(150, 160), (110, 40), (220, 140)], fill=(48, 34, 28))
        d.polygon([(362, 160), (402, 40), (292, 140)], fill=(48, 34, 28))
    # kafa krem
    _ellipse(d, (145, 130, 367, 350), (236, 214, 176), (90, 64, 40), 3)
    # koyu maske
    d.pieslice((175, 175, 337, 340), 200, 340, fill=(58, 40, 32))
    _ellipse(d, (190, 210, 250, 280), (248, 236, 214))
    _ellipse(d, (262, 210, 322, 280), (248, 236, 214))
    _eye(d, 220, 236, pose, 'left', False)
    _eye(d, 292, 236, pose, 'right', False)
    _ellipse(d, (236, 268, 276, 300), (32, 24, 22))
    d.ellipse((246, 276, 258, 286), fill=(180, 160, 150))
    _mouth(d, pose, False)
    # koyu tasma + altın pati madalyası
    d.arc((170, 310, 342, 400), 15, 165, fill=(36, 28, 26), width=14)
    _ellipse(d, (232, 352, 280, 404), (214, 168, 48), (90, 60, 20), 2)
    d.ellipse((246, 368, 266, 388), fill=(90, 60, 20))
    _extras(d, pose)
    return im


def main():
    for pose in POSES:
        cat = draw_cat(pose)
        dog = draw_dog(pose)
        cat.save(OUT / f'cat_{pose}.webp', 'WEBP', lossless=True, quality=90)
        dog.save(OUT / f'dog_{pose}.webp', 'WEBP', lossless=True, quality=90)
    print('wrote', len(list(OUT.glob('*.webp'))), 'to', OUT)


if __name__ == '__main__':
    main()
