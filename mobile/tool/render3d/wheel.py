"""Royal Night şans çarkı katmanları (aynı tuval, üst üste konur):
base (ayak + arka plaka), rim_a / rim_b (ampuller sırayla yanar), hub (göbek), pointer (ibre).
Çark yüzü (ödül dilimleri) Flutter'da çizilir; ölçüler wheel.json'a yazılır."""
import json, math, os, sys, bpy
sys.path.insert(0, os.path.dirname(__file__))
from common import *

RX, RY = 600, 750
PPU = 0  # px / birim, aşağıda hesaplanır
sc = reset((RX, RY), int(os.environ.get('SAMPLES', '48')))
studio()
g = gold('Gold', 0.18)
gDark = mat('GoldDark', (0.55, 0.32, 0.08), metal=1.0, rough=0.3)
plum = mat('Plum', (0.10, 0.02, 0.18), rough=0.35, coat=0.6)
ruby = mat('Ruby', (0.8, 0.02, 0.1), rough=0.05, emission=(1, 0.08, 0.15), estr=1.2)
on = mat('BulbOn', (1, 0.9, 0.55), emission=(1, 0.78, 0.35), estr=5)
off = mat('BulbOff', (0.5, 0.33, 0.12), rough=0.15, emission=(1, 0.6, 0.2), estr=0.15)

R_IN, R_OUT = 1.16, 1.42
groups = {'base': [], 'rim': [], 'hub': [], 'pointer': []}

def add(group, o, m=None):
    if m: o.data.materials.append(m)
    groups[group].append(o)
    return o

# Çark düzlemi XZ (kamera -Y'den bakar). Kalın altın halka: dönen profil yerine iki torus + silindir.
bpy.ops.mesh.primitive_cylinder_add(vertices=128, radius=R_OUT, depth=0.26, rotation=(math.radians(90), 0, 0))
ring = add('rim', bpy.context.object, g); bevel(ring, 0.06, 4); smooth(ring)
bpy.ops.mesh.primitive_cylinder_add(vertices=128, radius=R_IN, depth=0.6, rotation=(math.radians(90), 0, 0))
cut = bpy.context.object
bo = ring.modifiers.new('cut', 'BOOLEAN'); bo.object = cut; bo.operation = 'DIFFERENCE'
cut.hide_render = True
# İç ve dış kenar boncukları
for r, mm in ((R_OUT + 0.01, g), (R_IN + 0.02, gDark)):
    bpy.ops.mesh.primitive_torus_add(major_radius=r, minor_radius=0.05, major_segments=128, minor_segments=16, location=(0, -0.13, 0), rotation=(math.radians(90), 0, 0))
    add('rim', bpy.context.object, mm); smooth(bpy.context.object)
# Ampuller
N = 20
bulbs = []
for i in range(N):
    a = math.pi / 2 - i * 2 * math.pi / N
    x, z = math.cos(a) * (R_IN + R_OUT) / 2, math.sin(a) * (R_IN + R_OUT) / 2
    bpy.ops.mesh.primitive_uv_sphere_add(radius=0.065, location=(x, -0.16, z))
    b = add('rim', bpy.context.object); smooth(b)
    b.data.materials.append(off)
    bulbs.append(b)
    bpy.ops.mesh.primitive_cylinder_add(vertices=24, radius=0.085, depth=0.04, location=(x, -0.135, z), rotation=(math.radians(90), 0, 0))
    add('rim', bpy.context.object, gDark)
# Arka plaka (yüzün arkasında koyu disk) ve ayak
bpy.ops.mesh.primitive_cylinder_add(vertices=96, radius=R_IN + 0.05, depth=0.1, location=(0, 0.12, 0), rotation=(math.radians(90), 0, 0))
add('base', bpy.context.object, plum)
bpy.ops.mesh.primitive_cone_add(vertices=64, radius1=0.62, radius2=0.18, depth=1.1, location=(0, 0.35, -1.55))
st = add('base', bpy.context.object, g); bevel(st, 0.03, 3); smooth(st)
bpy.ops.mesh.primitive_cylinder_add(vertices=96, radius=1.05, depth=0.22, location=(0, 0.35, -2.1))
bs = add('base', bpy.context.object, plum); bevel(bs, 0.06, 4); smooth(bs)
bpy.ops.mesh.primitive_torus_add(major_radius=1.05, minor_radius=0.06, location=(0, 0.35, -2.0))
add('base', bpy.context.object, g); smooth(bpy.context.object)
bpy.ops.mesh.primitive_torus_add(major_radius=1.05, minor_radius=0.05, location=(0, 0.35, -2.2))
add('base', bpy.context.object, g); smooth(bpy.context.object)
# Göbek: altın kubbe + yakut yıldız
bpy.ops.mesh.primitive_uv_sphere_add(radius=0.26, location=(0, -0.08, 0))
hb = add('hub', bpy.context.object, g); hb.scale = (1, 0.55, 1); smooth(hb)
bpy.ops.mesh.primitive_torus_add(major_radius=0.27, minor_radius=0.035, location=(0, -0.06, 0), rotation=(math.radians(90), 0, 0))
add('hub', bpy.context.object, gDark); smooth(bpy.context.object)
s = star_mesh('hs', 0.14, 0.06, 0.05); s.rotation_euler = (math.radians(90), 0, 0); s.location = (0, -0.2, 0)
add('hub', s, ruby)
# İbre: altın damla, ucu aşağıda; yakut taş
bpy.ops.mesh.primitive_cone_add(vertices=48, radius1=0.2, radius2=0.0, depth=0.42, location=(0, -0.25, R_OUT - 0.02), rotation=(math.radians(180), 0, 0))
pc = add('pointer', bpy.context.object, g); pc.scale = (1, 0.45, 1); smooth(pc)
bpy.ops.mesh.primitive_uv_sphere_add(radius=0.2, location=(0, -0.25, R_OUT + 0.2))
ps = add('pointer', bpy.context.object, g); ps.scale = (1, 0.45, 1); smooth(ps)
bpy.ops.mesh.primitive_uv_sphere_add(radius=0.08, location=(0, -0.35, R_OUT + 0.2))
add('pointer', bpy.context.object, ruby); smooth(bpy.context.object)

# Kamera: ortografik, çark merkezi tuvalin üst-ortasında.
ORTHO = 4.4
cam = camera((0, -10, 0), (0, 0, 0), 50, ortho=ORTHO)
PPU = RY / ORTHO
cy_px = 338  # çark merkezinin üstten pikseli
shift = (RY / 2 - cy_px) / PPU
cam.location.z = -shift
cam.constraints.clear()
cam.rotation_euler = (math.radians(90), 0, 0)
d = os.path.join(OUT, 'wheel'); os.makedirs(d, exist_ok=True)

def only(names):
    for k, objs in groups.items():
        for o in objs:
            o.hide_render = k not in names
            # gizli katmanlar gölge/yansıma da vermesin
    cut.hide_render = True

only({'base'}); render(os.path.join(d, 'base.png'))
for tag, phase in (('rim_a', 0), ('rim_b', 1)):
    for i, b in enumerate(bulbs):
        b.data.materials[0] = on if i % 2 == phase else off
    only({'rim'}); render(os.path.join(d, tag + '.png'))
only({'hub'}); render(os.path.join(d, 'hub.png'))
only({'pointer'}); render(os.path.join(d, 'pointer.png'))
json.dump({'w': RX, 'h': RY, 'cx': RX / 2, 'cy': cy_px, 'faceR': R_IN * PPU + 2}, open(os.path.join(d, 'wheel.json'), 'w'))
