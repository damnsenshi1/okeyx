"""Profil çerçeveleri (3D, her biri kendine özgü). python3 frames.py [id ...]
Ortak ölçü: dış kenar 1.0, iç boşluk yarıçapı 0.62 (görsel genişliğinin %62'si).
İstemci çerçeveyi avatarın 1,6 katı çizer; boşluk avatarla birebir örtüşür.
Çıktı: assets/okx/3d/frames/<id>.png (sonra webp'ye çevrilir)."""
import math, os, sys, bpy
sys.path.insert(0, os.path.dirname(__file__))
from common import *

HOLE = 0.62
RING_R = 0.71      # halka orta çizgisi
RING_T = 0.085     # halka kalınlığı (yarıçap)
OUTDIR = os.path.join(OUT, 'frames')
os.makedirs(OUTDIR, exist_ok=True)


def em(name, color, strength):
    # Standart görünümde yüksek ışıma beyaza patlar: renk kalsın diye düşük tutulur.
    return mat(name, color, rough=0.4, emission=color, estr=min(1.6, strength * 0.22))


def glass(name, color, rough=0.05):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    p = m.node_tree.nodes['Principled BSDF']
    p.inputs['Base Color'].default_value = (*color, 1)
    p.inputs['Roughness'].default_value = rough
    p.inputs['Transmission Weight'].default_value = 0.9
    p.inputs['IOR'].default_value = 1.6
    p.inputs['Coat Weight'].default_value = 0.6
    return m


def ring(m, major=RING_R, minor=RING_T, z=0.0, seg=96):
    bpy.ops.mesh.primitive_torus_add(major_radius=major, minor_radius=minor, major_segments=seg, minor_segments=24, location=(0, 0, z))
    o = bpy.context.object
    smooth(o)
    o.data.materials.append(m)
    return o


def at(angle_deg, radius=RING_R):
    a = math.radians(angle_deg)
    return (math.cos(a) * radius, math.sin(a) * radius)


def sphere(m, loc, r, scale=(1, 1, 1), rot=(0, 0, 0), ico=False):
    if ico:
        bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=1, radius=r, location=loc)
    else:
        bpy.ops.mesh.primitive_uv_sphere_add(radius=r, location=loc, segments=24, ring_count=12)
        smooth(bpy.context.object)
    o = bpy.context.object
    o.scale = scale
    o.rotation_euler = rot
    o.data.materials.append(m)
    return o


def cone(m, loc, r, depth, rot):
    bpy.ops.mesh.primitive_cone_add(radius1=r, depth=depth, location=loc, rotation=rot, vertices=16)
    o = bpy.context.object
    o.data.materials.append(m)
    return o


def around(n, fn, start=90, radius=RING_R, skip_top=False):
    for i in range(n):
        ang = start + i * 360 / n
        if skip_top and abs(((ang - 90 + 180) % 360) - 180) < 360 / n * 0.6:
            continue
        x, y = at(ang, radius)
        fn(ang, x, y, i)


def outward(ang):
    """Halkadan dışa bakan dönme (koni/yaprak ucu dışa)."""
    return (0, math.radians(90), math.radians(ang))


def flower(m_petal, m_mid, x, y, r=0.06, petals=5, z=0.09, rot=0):
    for k in range(petals):
        a = math.radians(rot + k * 360 / petals)
        sphere(m_petal, (x + math.cos(a) * r, y + math.sin(a) * r, z), r * 0.85, scale=(1.25, 0.8, 0.45), rot=(0, 0, a))
    sphere(m_mid, (x, y, z + 0.02), r * 0.5)


def star_at(m, x, y, size, z=0.1, rot=0):
    s = star_mesh('st', size, size * 0.45, size * 0.25)
    s.location = (x, y, z)
    s.rotation_euler = (0, 0, math.radians(rot))
    s.data.materials.append(m)
    return s


def wing(m, side, z=0.05):
    """Yan kanat: dışa doğru uzayan, boyu kısalan tüy dizisi."""
    for k in range(6):
        y = 0.32 - k * 0.12
        length = 0.42 - k * 0.045
        x = side * (RING_R + 0.05 + length / 2)
        sphere(m, (x, y, z), 0.06, scale=(length / 0.06 / 2, 0.75, 0.4), rot=(0, 0, math.radians(-side * (12 + k * 6))))


# ───────────────────────── temalar ─────────────────────────
def t_mint():
    ring(mat('m', (0.30, 0.95, 0.72), metal=0.7, rough=0.25))
    ring(mat('w', (0.95, 0.98, 0.96), metal=1, rough=0.15), major=RING_R, minor=0.03, z=0.07)
    pearl = mat('p', (0.92, 1.0, 0.96), rough=0.15, coat=1)
    around(12, lambda a, x, y, i: sphere(pearl, (x, y, 0.09), 0.045))


def t_gold():
    g = gold('g', 0.18)
    ring(g)
    leaf = mat('l', (1.0, 0.76, 0.22), metal=1, rough=0.22)
    around(22, lambda a, x, y, i: sphere(leaf, (*at(a, RING_R + 0.13), 0.02), 0.07, scale=(1.6, 0.6, 0.35), rot=(0, 0, math.radians(a + (40 if i % 2 else -40)))), skip_top=False)
    ruby = mat('r', (0.9, 0.05, 0.12), rough=0.08, coat=1)
    sphere(ruby, (0, RING_R, 0.12), 0.08, ico=True)


def t_bosphorus():
    ring(mat('b', (0.10, 0.35, 0.75), metal=0.8, rough=0.2))
    ring(gold('g', 0.2), minor=0.025, major=RING_R + 0.08)
    ring(gold('g2', 0.2), minor=0.025, major=RING_R - 0.08)
    wave = glass('w', (0.4, 0.85, 1.0))
    around(16, lambda a, x, y, i: sphere(wave, (*at(a, RING_R + 0.14), 0.0), 0.06, scale=(1.4, 0.7, 0.6), rot=(0, 0, math.radians(a + 60))))


def t_sakura():
    ring(mat('s', (1.0, 0.62, 0.75), rough=0.35, coat=0.5))
    petal = mat('p', (1.0, 0.78, 0.86), rough=0.3)
    mid = mat('c', (1.0, 0.85, 0.3), metal=0.5, rough=0.3)
    around(7, lambda a, x, y, i: flower(petal, mid, x, y, 0.075, rot=i * 13))
    branch = mat('br', (0.30, 0.16, 0.10), rough=0.7)
    ring(branch, minor=0.022, major=RING_R + 0.12)


def t_neon():
    ring(mat('d', (0.05, 0.05, 0.10), rough=0.5), minor=0.06)
    ring(em('c', (0.2, 1.0, 0.95), 6), major=RING_R + 0.04, minor=0.018, z=0.06)
    ring(em('m', (1.0, 0.25, 0.85), 6), major=RING_R - 0.05, minor=0.018, z=0.06)
    around(8, lambda a, x, y, i: sphere(em('dot%d' % i, (0.2, 1.0, 0.95) if i % 2 else (1.0, 0.25, 0.85), 8), (*at(a, RING_R + 0.16), 0.0), 0.028))


def t_royal():
    ring(mat('v', (0.35, 0.08, 0.55), rough=0.6), minor=0.1)
    g = gold('g', 0.15)
    ring(g, minor=0.025, major=RING_R + 0.1)
    ring(g, minor=0.025, major=RING_R - 0.1)
    gem = mat('e', (0.15, 0.85, 0.45), rough=0.05, coat=1)
    around(8, lambda a, x, y, i: sphere(gem, (x, y, 0.11), 0.045, ico=True), skip_top=True)
    # taç
    for k, dx in enumerate((-0.16, 0, 0.16)):
        cone(g, (dx, RING_R + 0.2 + (0.05 if k == 1 else 0), 0.05), 0.07, 0.2 + (0.08 if k == 1 else 0), (math.radians(-90), 0, 0))
        sphere(mat('rb%d' % k, (0.9, 0.05, 0.15), rough=0.05, coat=1), (dx, RING_R + 0.33 + (0.08 if k == 1 else 0), 0.05), 0.035)
    sphere(g, (0, RING_R + 0.1, 0.05), 0.08, scale=(2.6, 0.8, 0.8))


def t_ice():
    ring(glass('i', (0.75, 0.95, 1.0)), minor=0.1)
    spike = glass('s', (0.85, 0.97, 1.0), 0.02)
    around(14, lambda a, x, y, i: cone(spike, (*at(a, RING_R + 0.12 + (0.04 if i % 2 else 0)), 0), 0.045, 0.16 + (0.1 if i % 2 else 0), outward(a)))
    snow = mat('w', (1, 1, 1), rough=0.6)
    around(14, lambda a, x, y, i: sphere(snow, (x, y, 0.1), 0.02), start=103)


def t_ember():
    ring(mat('k', (0.08, 0.05, 0.05), metal=0.6, rough=0.45), minor=0.1)
    ring(em('o', (1.0, 0.38, 0.05), 9), minor=0.02, z=0.09)
    spark = em('s', (1.0, 0.6, 0.1), 12)
    around(18, lambda a, x, y, i: sphere(spark, (*at(a, RING_R + 0.12 + 0.06 * ((i * 7) % 3)), 0), 0.018 + 0.01 * (i % 2)))


def t_dragon():
    red = mat('r', (0.6, 0.04, 0.03), metal=0.4, rough=0.3, coat=0.7)
    ring(red, minor=0.1)
    scale_m = mat('sc', (0.85, 0.12, 0.05), metal=0.6, rough=0.25)
    around(30, lambda a, x, y, i: sphere(scale_m, (*at(a, RING_R + 0.02), 0.07), 0.05, scale=(1.3, 1, 0.5), rot=(0, 0, math.radians(a))))
    g = gold('g', 0.2)
    for side in (-1, 1):
        cone(g, (side * 0.22, RING_R + 0.16, 0.05), 0.05, 0.32, (math.radians(-90), math.radians(side * 25), 0))
    eye = em('e', (1.0, 0.75, 0.1), 5)
    sphere(eye, (0, RING_R, 0.13), 0.05)
    flame = em('f', (1.0, 0.35, 0.05), 7)
    around(10, lambda a, x, y, i: cone(flame, (*at(a, RING_R + 0.17), 0), 0.04, 0.16, outward(a)), skip_top=True)


def t_veteran():
    g = gold('g', 0.16)
    ring(g, minor=0.1)
    ring(mat('d', (0.12, 0.08, 0.25), rough=0.5), minor=0.05, z=0.06)
    st = mat('s', (1.0, 0.82, 0.3), metal=1, rough=0.15)
    around(9, lambda a, x, y, i: star_at(st, x, y, 0.06, z=0.1, rot=a), skip_top=True)
    plate = mat('p', (0.55, 0.05, 0.1), rough=0.3, coat=1)
    bpy.ops.mesh.primitive_cube_add(size=1, location=(0, RING_R + 0.08, 0.08))
    pl = bpy.context.object
    pl.scale = (0.42, 0.17, 0.05)
    bevel(pl, 0.03, 3)
    pl.data.materials.append(plate)
    t = text3d('101', 0.2, 0.03, 0.008)
    t.rotation_euler = (0, 0, 0)
    t.location = (0, RING_R + 0.075, 0.12)
    t.data.materials.append(g)


def t_founder():
    plat = mat('p', (0.9, 0.92, 0.98), metal=1, rough=0.12)
    ring(plat, minor=0.1)
    dia = glass('d', (0.92, 0.97, 1.0), 0.0)
    around(16, lambda a, x, y, i: sphere(dia, (x, y, 0.11), 0.045, ico=True))
    wing(plat, -1)
    wing(plat, 1)


def t_tulip():
    ring(mat('g', (0.15, 0.55, 0.25), rough=0.45), minor=0.05)
    red = mat('r', (0.9, 0.08, 0.15), rough=0.3, coat=0.6)
    stem = mat('s', (0.2, 0.6, 0.25), rough=0.5)

    def tulip(a, x, y, i):
        ox, oy = at(a, RING_R + 0.1)
        sphere(stem, (ox, oy, 0.0), 0.03, scale=(1, 1, 1))
        for k in (-1, 0, 1):
            sphere(red, (ox + math.cos(math.radians(a + 90)) * k * 0.045, oy + math.sin(math.radians(a + 90)) * k * 0.045, 0.06), 0.07, scale=(0.75, 1.15, 0.9), rot=(0, 0, math.radians(a + 90 + k * 20)))
    around(8, tulip)


def t_nazar():
    ring(mat('w', (0.95, 0.96, 1.0), rough=0.3), minor=0.06)

    def eye(a, x, y, i):
        sphere(glass('b%d' % i, (0.05, 0.25, 0.85)), (x, y, 0.08), 0.075, scale=(1, 1, 0.5))
        sphere(mat('wh%d' % i, (1, 1, 1), rough=0.2), (x, y, 0.11), 0.05, scale=(1, 1, 0.4))
        sphere(mat('lb%d' % i, (0.35, 0.7, 1.0), rough=0.2), (x, y, 0.125), 0.032, scale=(1, 1, 0.4))
        sphere(mat('k%d' % i, (0.02, 0.02, 0.05), rough=0.2), (x, y, 0.135), 0.016, scale=(1, 1, 0.4))
    around(8, eye)


def t_emerald():
    ring(gold('g', 0.2))
    em_m = mat('e', (0.02, 0.6, 0.3), rough=0.03, coat=1)
    around(10, lambda a, x, y, i: sphere(em_m, (x, y, 0.1), 0.065, scale=(1.3, 0.9, 0.7), rot=(0, 0, math.radians(a)), ico=True))


def t_ocean():
    ring(mat('t', (0.05, 0.55, 0.6), metal=0.5, rough=0.25), minor=0.09)
    foam = mat('f', (0.85, 0.98, 1.0), rough=0.4)
    around(12, lambda a, x, y, i: sphere(foam, (*at(a, RING_R + 0.1), 0.02), 0.06, scale=(1.5, 0.6, 0.5), rot=(0, 0, math.radians(a + 50))))
    pearl = mat('p', (1, 0.97, 0.94), rough=0.12, coat=1)
    around(6, lambda a, x, y, i: sphere(pearl, (x, y, 0.11), 0.04), start=120)


def t_night():
    ring(mat('n', (0.04, 0.05, 0.2), rough=0.4, coat=0.6), minor=0.1)
    st = em('s', (1.0, 0.92, 0.6), 6)
    around(10, lambda a, x, y, i: star_at(st, *at(a, RING_R + (0.0 if i % 2 else 0.04)), 0.04 + 0.02 * (i % 2), z=0.11, rot=i * 17))
    ring(em('l', (0.5, 0.6, 1.0), 2), minor=0.012, major=RING_R + 0.12)


def t_crystal():
    ring(glass('c', (0.95, 0.9, 1.0)), minor=0.07)
    hues = [(1.0, 0.6, 0.9), (0.6, 0.8, 1.0), (0.7, 1.0, 0.85), (1.0, 0.9, 0.6)]
    around(12, lambda a, x, y, i: cone(glass('g%d' % i, hues[i % 4], 0.0), (*at(a, RING_R + 0.1), 0), 0.06, 0.22 + 0.06 * (i % 2), outward(a)))


def t_laurel():
    ring(gold('g', 0.25), minor=0.04)
    leaf = mat('l', (0.2, 0.5, 0.15), rough=0.4, coat=0.4)
    around(26, lambda a, x, y, i: sphere(leaf, (*at(a, RING_R + (0.07 if i % 2 else -0.0)), 0.04), 0.06, scale=(1.7, 0.6, 0.3), rot=(0, 0, math.radians(a + (45 if i % 2 else -45)))))
    berry = mat('b', (0.85, 0.65, 0.1), metal=1, rough=0.2)
    around(6, lambda a, x, y, i: sphere(berry, (x, y, 0.1), 0.028), start=60)


def t_lightning():
    ring(mat('d', (0.12, 0.12, 0.2), metal=0.7, rough=0.3), minor=0.08)
    bolt = em('y', (1.0, 0.9, 0.2), 8)

    def zig(a, x, y, i):
        ox, oy = at(a, RING_R + 0.12)
        for k in range(3):
            sphere(bolt, (ox + math.cos(math.radians(a)) * k * 0.04, oy + math.sin(math.radians(a)) * k * 0.04, 0.02), 0.025, scale=(2.2, 0.5, 0.5), rot=(0, 0, math.radians(a + (50 if k % 2 else -50))))
    around(8, zig)
    ring(em('c', (0.6, 0.8, 1.0), 4), minor=0.012, z=0.08)


def t_crescent():
    red = mat('r', (0.82, 0.04, 0.08), rough=0.3, coat=0.7)
    ring(red, minor=0.1)
    white = mat('w', (1, 1, 1), rough=0.25)
    ring(white, minor=0.015, major=RING_R + 0.08, z=0.04)
    ring(white, minor=0.015, major=RING_R - 0.08, z=0.04)
    # hilal + yıldız (üstte)
    bpy.ops.mesh.primitive_cylinder_add(radius=0.13, depth=0.05, location=(-0.04, RING_R + 0.13, 0.1))
    a = bpy.context.object
    bpy.ops.mesh.primitive_cylinder_add(radius=0.105, depth=0.2, location=(0.0, RING_R + 0.14, 0.1))
    b = bpy.context.object
    md = a.modifiers.new('cut', 'BOOLEAN')
    md.operation = 'DIFFERENCE'
    md.object = b
    bpy.context.view_layer.objects.active = a
    bpy.ops.object.modifier_apply(modifier='cut')
    bpy.data.objects.remove(b)
    a.data.materials.append(white)
    star_at(white, 0.11, RING_R + 0.13, 0.055, z=0.1, rot=-18)


def t_cini():
    blues = [mat('b', (0.05, 0.25, 0.7), rough=0.15, coat=1), mat('w', (0.96, 0.97, 1.0), rough=0.15, coat=1), mat('t', (0.1, 0.6, 0.6), rough=0.15, coat=1)]
    for k in range(24):
        bpy.ops.mesh.primitive_torus_add(major_radius=RING_R, minor_radius=0.095, major_segments=96, minor_segments=20)
        o = bpy.context.object
        smooth(o)
        o.data.materials.append(blues[k % 3])
        # 15 derecelik dilim bırak
        md = o.modifiers.new('cut', 'BOOLEAN')
        md.operation = 'INTERSECT'
        bpy.ops.mesh.primitive_cylinder_add(vertices=3, radius=1.4, depth=0.6)
        w = bpy.context.object
        w.scale = (1, 0.26, 1)
        w.location = (0.7 * math.cos(math.radians(k * 15)), 0.7 * math.sin(math.radians(k * 15)), 0)
        w.rotation_euler = (0, 0, math.radians(k * 15))
        md.object = w
        bpy.context.view_layer.objects.active = o
        bpy.ops.object.modifier_apply(modifier='cut')
        bpy.data.objects.remove(w)
    red = mat('r', (0.8, 0.1, 0.1), rough=0.2, coat=1)
    around(8, lambda a, x, y, i: flower(red, mat('y%d' % i, (1, 0.85, 0.3), rough=0.3), x, y, 0.045, petals=6, z=0.11))


def t_galaxy():
    ring(mat('d', (0.06, 0.02, 0.12), rough=0.3, coat=0.8), minor=0.1)
    cols = [(0.7, 0.3, 1.0), (0.3, 0.6, 1.0), (1.0, 0.4, 0.8)]
    for k in range(3):
        ring(em('g%d' % k, cols[k], 3), major=RING_R + (k - 1) * 0.05, minor=0.01, z=0.08)
    around(14, lambda a, x, y, i: sphere(em('s%d' % i, cols[i % 3], 7), (*at(a + i * 7, RING_R + 0.16 * ((i * 5) % 3) / 2), 0.0), 0.02 + 0.01 * (i % 2)))
    sphere(mat('pl', (0.9, 0.55, 0.3), rough=0.4), (*at(35, RING_R + 0.18), 0), 0.06)
    ring(mat('pr', (0.9, 0.85, 0.7), rough=0.3), major=0.09, minor=0.008).location = (*at(35, RING_R + 0.18), 0)


def t_wings():
    g = gold('g', 0.15)
    ring(g, minor=0.09)
    wing(g, -1)
    wing(g, 1)
    sphere(mat('r', (0.85, 0.05, 0.15), rough=0.05, coat=1), (0, RING_R, 0.12), 0.06, ico=True)


THEMES = {
    'frame_mint': t_mint, 'frame_gold': t_gold, 'frame_bosphorus': t_bosphorus, 'frame_sakura': t_sakura,
    'frame_neon': t_neon, 'frame_royal': t_royal, 'frame_ice': t_ice, 'frame_ember': t_ember,
    'frame_dragon': t_dragon, 'frame_veteran': t_veteran, 'frame_founder': t_founder,
    'frame_tulip': t_tulip, 'frame_nazar': t_nazar, 'frame_emerald': t_emerald, 'frame_ocean': t_ocean,
    'frame_night': t_night, 'frame_crystal': t_crystal, 'frame_laurel': t_laurel, 'frame_lightning': t_lightning,
    'frame_crescent': t_crescent, 'frame_cini': t_cini, 'frame_galaxy': t_galaxy, 'frame_wings': t_wings,
}

if __name__ == '__main__':
    only = sys.argv[1:] or list(THEMES)
    for fid in only:
        reset((256, 256), 48)
        studio()
        THEMES[fid]()
        camera((0, 0, 6), (0, 0, 0), 50, ortho=2.0)
        render(os.path.join(OUTDIR, fid + '.png'))
        print('ok', fid, flush=True)
