"""VIP, Okey Pass ve Boğaz Kupası'nın 3D parçaları: kürsüler, altın yığınları,
elmas, kupa bileti, kupa ve dönen Okey Pass taşı. Çıktı: assets/okx/road/*.webp
Çalıştırma: python road.py [parça ...]  (pip install bpy pillow)"""
import math, os, random, sys, bpy
from PIL import Image
sys.path.insert(0, os.path.dirname(__file__))
import common
from common import *

DEST = os.path.join(ROOT, 'assets', 'okx', 'road')
S = int(os.environ.get('SAMPLES', '48'))


def studio():
    """Sıcak, nötr stüdyo: ortak stüdyonun mor dolgusu fildişini pembeleştiriyordu."""
    nt = bpy.context.scene.world.node_tree
    ramp = next(n for n in nt.nodes if n.type == 'VALTORGB').color_ramp.elements
    for e, c in zip(ramp, ((.03, .02, .015, 1), (.16, .11, .07, 1), (.62, .46, .30, 1), (.95, .90, .80, 1))):
        e.color = c
    nt.nodes['Background'].inputs[1].default_value = .75
    softbox('key', (-3, -4, 5), (math.radians(50), 0, math.radians(-35)), 3, 3.4, (1, .96, .90))
    softbox('fill', (4, -3, 2), (math.radians(70), 0, math.radians(50)), 4, 1.1, (1, .90, .78))
    softbox('rim', (0, 5, 4), (math.radians(-55), 0, 0), 5, 4, (1, .85, .6))


def save(name, size=None, quality=88):
    tmp = '/tmp/road_part.png'
    render(tmp)
    im = Image.open(tmp).convert('RGBA')
    if size:
        im = im.resize(size, Image.LANCZOS)
    im.save(os.path.join(DEST, name + '.webp'), quality=quality, method=6)


def cyl(r, h, z, m, bv=.03, r2=None, seg=96):
    if r2 is None:
        bpy.ops.mesh.primitive_cylinder_add(vertices=seg, radius=r, depth=h, location=(0, 0, z))
    else:
        bpy.ops.mesh.primitive_cone_add(vertices=seg, radius1=r, radius2=r2, depth=h, location=(0, 0, z))
    o = bpy.context.object
    if bv:
        bevel(o, bv, 3)
    smooth(o)
    o.data.materials.append(m)
    return o


def ring(r, t, z, m):
    bpy.ops.mesh.primitive_torus_add(major_radius=r, minor_radius=t, location=(0, 0, z), major_segments=96)
    o = bpy.context.object
    smooth(o)
    o.data.materials.append(m)
    return o


def plinth(kind):
    reset((320, 220), S)
    studio()
    metal = {'pass': gold('G', .16), 'free': mat('Brass', (.80, .62, .40), 1, .28), 'off': mat('Iron', (.30, .31, .34), 1, .42)}[kind]
    body = {'pass': mat('Ruby', (.36, .008, .03), 0, .18, coat=1), 'free': mat('Walnut', (.13, .05, .02), 0, .35, coat=.6), 'off': mat('Slate', (.035, .035, .04), 0, .5, coat=.2)}[kind]
    top = {'pass': mat('Top', (.42, .008, .025), 0, .62, emission=(1, .05, .05), estr=.10), 'free': mat('TopF', (.012, .16, .085), 0, .62), 'off': mat('TopO', (.03, .03, .038), 0, .7)}[kind]
    cyl(1.0, .10, .05, metal)
    cyl(.90, .30, .25, body, .02)
    ring(.93, .035, .14, metal)
    cyl(.98, .12, .44, metal, .035)
    cyl(.86, .03, .505, top, .01)
    ring(.87, .022, .515, metal)
    if kind != 'off':
        for i in range(24):
            a = i * math.tau / 24
            bpy.ops.mesh.primitive_uv_sphere_add(radius=.035, location=(math.cos(a) * .905, math.sin(a) * .905, .26))
            o = bpy.context.object; smooth(o); o.data.materials.append(metal)
    camera((0, -6, 2.9), (0, 0, .27), 50, ortho=2.16)
    save('plinth_' + kind)


def coin(loc, rot, m, r=.34):
    bpy.ops.mesh.primitive_cylinder_add(vertices=48, radius=r, depth=.085, location=loc, rotation=rot)
    o = bpy.context.object; bevel(o, .02, 2); smooth(o); o.data.materials.append(m)
    bpy.ops.mesh.primitive_torus_add(major_radius=r * .78, minor_radius=.018, location=(0, 0, .043), major_segments=48)
    t = bpy.context.object; smooth(t); t.data.materials.append(m); t.parent = o
    st = star_mesh('s', r * .5, r * .22, .02); st.location = (0, 0, .035); st.data.materials.append(m); st.parent = o


def coins(name, stacks):
    reset((256, 256), S)
    studio()
    m = gold('C', .2)
    random.seed(5)
    for x, y, n in stacks:
        for i in range(n):
            coin((x + random.uniform(-.025, .025), y + random.uniform(-.025, .025), .045 + i * .09), (0, 0, random.uniform(0, 6)), m)
    coin((.42, -.62, .16), (math.radians(62), 0, math.radians(18)), m)
    camera((0, -6, 3.0), (0, -.05, .42), 50, ortho=1.9)
    save(name)


def gem_mesh(m, r=.62, loc=(0, 0, 0), rot=(0, 0, 0), k=1.0):
    n = 8
    vs, fs = [], []
    def rg(rad, z, off=0):
        a = len(vs)
        for i in range(n):
            t = (i + off) * math.tau / n
            vs.append((math.cos(t) * rad, math.sin(t) * rad, z))
        return list(range(a, a + n))
    table, mid, gird = rg(r * .56, r * .42), rg(r * .86, r * .24, .5), rg(r, r * .04)
    low = rg(r * .55, -r * .48, .5)
    vs.append((0, 0, -r * .98)); tip = len(vs) - 1
    fs.append(table)
    for i in range(n):
        j = (i + 1) % n
        fs += [[table[i], mid[i], table[j]], [mid[i], gird[j], table[j]], [mid[i], gird[i], gird[j]], [table[i], gird[i], mid[i]] if False else [table[j], gird[j], mid[j]]]
        fs += [[gird[i], low[i], gird[j]], [gird[j], low[i], low[j]], [low[i], tip, low[j]]]
    me = bpy.data.meshes.new('gem'); me.from_pydata(vs, [], fs); me.update()
    o = bpy.data.objects.new('gem', me); bpy.context.collection.objects.link(o)
    o.location, o.rotation_euler, o.scale = loc, rot, (k, k, k)
    bpy.context.view_layer.objects.active = o
    bpy.ops.object.select_all(action='DESELECT'); o.select_set(True)
    bpy.ops.object.mode_set(mode='EDIT'); bpy.ops.mesh.select_all(action='SELECT'); bpy.ops.mesh.normals_make_consistent(inside=False); bpy.ops.object.mode_set(mode='OBJECT')
    o.data.materials.append(m)
    return o


def gem_mat():
    return mat('Sapphire', (.01, .20, .85), .75, .08, emission=(.0, .18, .9), estr=.28, coat=1)


def gems(name, many):
    reset((256, 256), S)
    studio()
    m = gem_mat()
    if many:
        gem_mesh(m, loc=(-.40, -.1, .34), rot=(math.radians(24), math.radians(-14), .3), k=.72)
        gem_mesh(m, loc=(.42, -.1, .32), rot=(math.radians(28), math.radians(16), .9), k=.70)
        gem_mesh(m, loc=(0, .15, .86), rot=(math.radians(22), 0, .2), k=.92)
    else:
        gem_mesh(m, loc=(0, 0, .55), rot=(math.radians(24), math.radians(5), .2), k=1.12)
    camera((0, -6, 1.5), (0, 0, .55), 50, ortho=1.75)
    save(name)


def ticket():
    reset((256, 256), S)
    studio()
    red, g = mat('T', (.62, .03, .05), 0, .3, coat=.8), gold('TG', .2)
    for k, (dx, rz, y) in enumerate(((-.10, 14, .12), (.08, -8, -.06))):
        bpy.ops.object.empty_add(location=(dx, y, .55)); e = bpy.context.object
        for sx, sz, d, m in ((1.36, .78, .05, g), (1.26, .68, .07, red)):
            bpy.ops.mesh.primitive_cube_add(size=1); o = bpy.context.object
            o.scale = (sx, d, sz); bpy.ops.object.transform_apply(scale=True); bevel(o, .02, 2); o.data.materials.append(m); o.parent = e
        st = star_mesh('ts', .24, .1, .05); st.rotation_euler = (math.radians(90), 0, 0); st.location = (0, -.03, 0); st.data.materials.append(g); st.parent = e
        for sx in (-.47, .47):
            for i in range(5):
                bpy.ops.mesh.primitive_uv_sphere_add(radius=.028, location=(sx, -.04, -.26 + i * .13)); o = bpy.context.object; o.data.materials.append(g); smooth(o); o.parent = e
        e.rotation_euler = (math.radians(-10), math.radians(rz), math.radians(-10))
    camera((0, -6, 1.2), (0, 0, .55), 50, ortho=1.75)
    save('ticket')


def cup():
    """Boğaz Kupası: altın kadeh, iki kulp, yakut kaide, önde okey taşı."""
    reset((560, 640), S * 2)
    studio()
    g, ruby = gold('CG', .15), mat('CR', (.36, .008, .03), 0, .16, coat=1)
    ivory, red = mat('CI', (.95, .87, .70), 0, .3, coat=.5), mat('CS', (.55, .004, .02), .2, .15, coat=1)
    softbox('front', (.8, -6, 2.4), (math.radians(74), 0, math.radians(8)), 3, 1.5, (1, .97, .92))
    # Kadeh: dıştan içe tek kesit, eksen etrafında döndürülür.
    prof = [(.0, .62), (.20, .62), (.24, .66), (.12, .74), (.10, .90), (.17, .97), (.17, 1.02), (.12, 1.08), (.26, 1.16), (.50, 1.36), (.63, 1.66),
            (.68, 2.02), (.70, 2.30), (.76, 2.38), (.76, 2.44), (.70, 2.45), (.63, 2.36), (.60, 2.02), (.54, 1.70), (.40, 1.42), (.0, 1.30)]
    me = bpy.data.meshes.new('cup'); n = 96
    vs = [(r * math.cos(i * math.tau / n), r * math.sin(i * math.tau / n), z) for r, z in prof for i in range(n)]
    fs = [(j * n + i, j * n + (i + 1) % n, (j + 1) * n + (i + 1) % n, (j + 1) * n + i) for j in range(len(prof) - 1) for i in range(n)]
    me.from_pydata(vs, [], fs); me.update()
    o = bpy.data.objects.new('cup', me); bpy.context.collection.objects.link(o); o.data.materials.append(g)
    bpy.context.view_layer.objects.active = o
    sub = o.modifiers.new('s', 'SUBSURF'); sub.levels = sub.render_levels = 1
    smooth(o)
    for s in (-1, 1):   # kulplar
        cu = bpy.data.curves.new('h', 'CURVE'); cu.dimensions = '3D'; cu.bevel_depth = .055; cu.bevel_resolution = 8; cu.resolution_u = 24
        sp = cu.splines.new('NURBS'); pts = [(.66, 2.18), (.92, 2.34), (1.16, 2.16), (1.14, 1.80), (.86, 1.62), (.66, 1.44), (.46, 1.36)]
        sp.points.add(len(pts) - 1); sp.use_endpoint_u = True; sp.order_u = 4
        for p, (x, z) in zip(sp.points, pts): p.co = (s * x, 0, z, 1)
        h = bpy.data.objects.new('h', cu); bpy.context.collection.objects.link(h); cu.materials.append(g)
    cyl(.62, .12, .06, g, .03); cyl(.54, .34, .28, ruby, .03); ring(.55, .03, .14, g); cyl(.46, .08, .48, g, .025); cyl(.32, .10, .57, g, .03)
    ring(.735, .035, 2.42, g); ring(.665, .02, 1.92, g)
    # Kadehin önünde okey taşı
    bpy.ops.object.empty_add(location=(0, -.70, 1.88)); e = bpy.context.object
    for sx, sz, d, m in ((.46, .62, .06, g), (.40, .56, .10, ivory)):
        bpy.ops.mesh.primitive_cube_add(size=1); t = bpy.context.object
        t.scale = (sx, d, sz); bpy.ops.object.transform_apply(scale=True); bevel(t, .035, 4); smooth(t); t.data.materials.append(m); t.parent = e
    st = star_mesh('cs', .16, .07, .04); st.rotation_euler = (math.radians(90), 0, 0); st.location = (0, -.06, .06); st.data.materials.append(red); st.parent = e
    e.rotation_euler = (math.radians(-9), 0, 0)
    camera((0, -7, 2.6), (0, 0, 1.24), 50, ortho=2.95)
    save('cup', quality=90)


def pass_tile():
    """Fildişi okey taşı, altın çerçeve, önde yakut yıldız: 24 karede tam tur."""
    reset((500, 580), S)
    studio()
    ivory, g, ruby = mat('Ivory', (.95, .87, .70), 0, .3, coat=.5), gold('PG', .15), mat('Rb', (.55, .004, .02), .35, .1, emission=(1, .02, .03), estr=.10, coat=1)
    softbox('front', (.8, -6, 2.2), (math.radians(74), 0, math.radians(8)), 3.2, 1.7, (1, .97, .92))
    bpy.ops.object.empty_add(); piv = bpy.context.object
    def cube(sx, sy, sz, m, bv, loc=(0, 0, 0)):
        bpy.ops.mesh.primitive_cube_add(size=1, location=loc); o = bpy.context.object
        o.scale = (sx, sy, sz); bpy.ops.object.transform_apply(scale=True); bevel(o, bv, 5); smooth(o); o.data.materials.append(m); o.parent = piv; return o
    cube(1.52, .40, 2.10, g, .12)
    cube(1.36, .50, 1.94, ivory, .10)
    for s in (-1, 1):
        st = star_mesh('p', .46, .21, .09); st.rotation_euler = (math.radians(90), 0, 0 if s < 0 else math.radians(180)); st.location = (0, s * .245, .20); st.data.materials.append(ruby); st.parent = piv
        fr = star_mesh('pf', .56, .27, .05); fr.rotation_euler = st.rotation_euler; fr.location = (0, s * .24, .20); fr.data.materials.append(g); fr.parent = piv
        t = text3d('PASS', .40, .035, .012); t.location = (0, s * .27, -.62); t.rotation_euler = (math.radians(90), 0, 0 if s < 0 else math.radians(180)); t.data.materials.append(ruby); t.parent = piv
    # taç
    for i in (-1, 0, 1):
        bpy.ops.mesh.primitive_cone_add(vertices=4, radius1=.20, radius2=0, depth=.42 if i == 0 else .32, location=(i * .30, 0, 1.24 if i == 0 else 1.19)); o = bpy.context.object; bevel(o, .015, 2); o.data.materials.append(g); o.parent = piv
        bpy.ops.mesh.primitive_uv_sphere_add(radius=.065, location=(i * .30, 0, 1.47 if i == 0 else 1.37)); o = bpy.context.object; smooth(o); o.data.materials.append(ruby); o.parent = piv
    cube(1.0, .34, .12, g, .03, (0, 0, 1.08))
    camera((0, -7, .9), (0, 0, .20), 50, ortho=2.95)
    frames = int(os.environ.get('FRAMES', '24'))
    for i in range(frames):
        piv.rotation_euler = (0, 0, i * math.tau / frames / 2)  # iki yüz aynı: yarım tur yeter
        save(f'pass_{i:02d}', quality=86)


PARTS = {
    'plinth': lambda: [plinth(k) for k in ('pass', 'free', 'off')],
    'coins': lambda: [coins('coins_1', [(-.12, 0, 3)]), coins('coins_2', [(-.36, .05, 5), (.32, .12, 3)]), coins('coins_3', [(-.42, .02, 5), (.05, .30, 9), (.50, .08, 6)])],
    'gems': lambda: [gems('gem_1', False), gems('gem_2', True)],
    'ticket': lambda: ticket(),
    'cup': lambda: cup(),
    'pass': lambda: pass_tile(),
}
for part in sys.argv[1:] or PARTS:
    PARTS[part]()
