"""Royal Night şans sandığı: kapalı -> açılan kapak, içerden altın ışık. 24 kare, 420px."""
import math, os, sys, bpy, bmesh
from mathutils import Matrix, Vector
sys.path.insert(0, os.path.dirname(__file__))
from common import *

FR = int(os.environ.get('FRAMES', '24'))
sc = reset((420, 420), int(os.environ.get('SAMPLES', '36')))
studio()
W, D, H = 2.0, 1.25, 0.95   # gövde genişlik (x), derinlik (y), yükseklik (z)
wood = mat('Wood', (0.12, 0.025, 0.22), rough=0.5, coat=0.15)
# Lake boyalı ahşap: dalgalı damar + kabartma
_nt = wood.node_tree; _p = _nt.nodes['Principled BSDF']
_wv = _nt.nodes.new('ShaderNodeTexWave'); _wv.inputs['Scale'].default_value = 1.2; _wv.inputs['Distortion'].default_value = 2.5; _wv.inputs['Detail'].default_value = 4
_rp = _nt.nodes.new('ShaderNodeValToRGB'); _rp.color_ramp.elements[0].color = (0.10, 0.02, 0.18, 1); _rp.color_ramp.elements[1].color = (0.17, 0.04, 0.28, 1)
_nt.links.new(_wv.outputs['Fac'], _rp.inputs['Fac']); _nt.links.new(_rp.outputs['Color'], _p.inputs['Base Color'])
_bp = _nt.nodes.new('ShaderNodeBump'); _bp.inputs['Strength'].default_value = 0.08
_nt.links.new(_wv.outputs['Fac'], _bp.inputs['Height']); _nt.links.new(_bp.outputs['Normal'], _p.inputs['Normal'])
woodIn = mat('WoodIn', (0.10, 0.02, 0.16), rough=0.6)
g = gold('Gold', 0.2)
gem = mat('Gem', (0.9, 0.05, 0.15), rough=0.05, emission=(1, 0.1, 0.2), estr=1.5)
glow = mat('Glow', (1, 0.8, 0.3), emission=(1, 0.75, 0.3), estr=0.0)

def box(name, size, loc, m, bv=0.03):
    bpy.ops.mesh.primitive_cube_add(size=1, location=loc)
    o = bpy.context.object
    o.name = name
    o.scale = size
    bpy.ops.object.transform_apply(scale=True)
    if bv: bevel(o, bv, 3)
    o.data.materials.append(m)
    return o

# Gövde: dış kabuk + koyu iç (açıkken görünsün)
body = box('body', (W, D, H), (0, 0, H / 2), wood, 0.04)
inner = box('inner', (W - 0.16, D - 0.16, 0.02), (0, 0, H - 0.02), glow, 0)
# Altın bantlar ve köşeler
for x in (-W * 0.33, W * 0.33):
    box('band', (0.16, D + 0.04, H + 0.02), (x, 0, H / 2), g, 0.02)
box('base', (W + 0.06, D + 0.06, 0.12), (0, 0, 0.06), g, 0.03)
box('rimTop', (W + 0.04, D + 0.04, 0.08), (0, 0, H - 0.04), g, 0.02)
for sx in (-1, 1):
    for sy in (-1, 1):
        box('corner', (0.14, 0.14, H + 0.04), (sx * (W / 2 - 0.02), sy * (D / 2 - 0.02), H / 2), g, 0.03)
# Perçinler
for x in (-W * 0.33, W * 0.33):
    for z in (0.25, 0.5, 0.75):
        bpy.ops.mesh.primitive_uv_sphere_add(radius=0.035, location=(x, -D / 2 - 0.03, z))
        rv = bpy.context.object; rv.data.materials.append(g); smooth(rv)
# Kilit
box('lockPlate', (0.42, 0.06, 0.5), (0, -D / 2 - 0.03, H - 0.22), g, 0.04)
bpy.ops.mesh.primitive_uv_sphere_add(radius=0.1, location=(0, -D / 2 - 0.08, H - 0.2))
gm = bpy.context.object; gm.scale = (1, 0.55, 1.2); gm.data.materials.append(gem); smooth(gm)
# İçerideki altın yığını
bpy.ops.mesh.primitive_uv_sphere_add(radius=1, location=(0, 0, H - 0.25))
pile = bpy.context.object; pile.scale = (W * 0.42, D * 0.38, 0.38); smooth(pile)
pile.data.materials.append(gold('Pile', 0.35))
import random
random.seed(4)
for i in range(26):
    bpy.ops.mesh.primitive_cylinder_add(vertices=24, radius=0.13, depth=0.035,
        location=(random.uniform(-0.75, 0.75), random.uniform(-0.38, 0.38), H + random.uniform(-0.02, 0.1)),
        rotation=(random.uniform(-0.6, 0.6), random.uniform(-0.6, 0.6), 0))
    c = bpy.context.object; c.data.materials.append(g)

# Kapak: yarım silindir, menteşe arka üst kenarda
def half_cyl(name, r, length, m):
    me = bpy.data.meshes.new(name)
    o = bpy.data.objects.new(name, me)
    bpy.context.collection.objects.link(o)
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, segments=48, radius1=r, radius2=r, depth=length)
    bmesh.ops.rotate(bm, verts=bm.verts, cent=(0, 0, 0), matrix=Matrix.Rotation(math.radians(90), 3, 'Y'))
    geom = bm.verts[:] + bm.edges[:] + bm.faces[:]
    bmesh.ops.bisect_plane(bm, geom=geom, plane_co=(0, 0, 0), plane_no=(0, 0, 1), clear_inner=True)
    edges = [e for e in bm.edges if e.is_boundary]
    bmesh.ops.holes_fill(bm, edges=edges)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(me); bm.free()
    o.data.materials.append(m)
    for p in o.data.polygons:
        p.use_smooth = len(p.vertices) == 4 and abs(p.normal.x) < 0.5
    return o

bpy.ops.object.empty_add(location=(0, D / 2, H))
hinge = bpy.context.object
lid = half_cyl('lid', D / 2, W, wood)
lid.location = (0, -D / 2, 0)
lid.parent = hinge
for x in (-W * 0.33, W * 0.33):
    b = half_cyl('lband', D / 2 + 0.025, 0.17, g); b.location = (x, -D / 2, 0); b.parent = hinge
for x in (-W / 2 + 0.02, W / 2 - 0.02):
    b = half_cyl('lend', D / 2 + 0.03, 0.1, g); b.location = (x, -D / 2, 0); b.parent = hinge
lk = box('lidLock', (0.3, 0.06, 0.2), (0, -D - 0.03, 0.06), g, 0.03); lk.parent = hinge
# Kapak altındaki iç ışık (kapak açıldıkça parlar) – nokta ışık
bpy.ops.object.light_add(type='POINT', location=(0, 0, H + 0.3))
lamp = bpy.context.object; lamp.data.color = (1, 0.78, 0.4); lamp.data.shadow_soft_size = 0.6

camera((0.9, -4.3, 3.0), (0, 0, 0.85), 50)
sc.camera.data.lens = 44
os.makedirs(os.path.join(OUT, 'chest'), exist_ok=True)
def ease(t): return 1 - (1 - t) ** 3
for i in range(FR):
    t = i / (FR - 1)
    a = ease(t) * 108
    hinge.rotation_euler = (math.radians(-a), 0, 0)
    k = ease(t)
    glow.node_tree.nodes['Principled BSDF'].inputs['Emission Strength'].default_value = 6 * k
    lamp.data.energy = 250 * k
    render(os.path.join(OUT, 'chest', f'chest_{i:02d}.png'))
