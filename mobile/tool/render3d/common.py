"""OKEYX 3D varlık üretimi için ortak Blender yardımcıları (bpy modülüyle, arayüzsüz).
Çalıştırma: python3 <script>.py  (pip install bpy). Çıktılar assets/okx/3d altına yazılır."""
import math, os, bpy

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..'))
OUT = os.path.join(ROOT, 'assets', 'okx', '3d')
FONT = os.path.join(ROOT, 'assets', 'fonts', 'NunitoBlack.ttf')
os.makedirs(OUT, exist_ok=True)


def reset(res=(512, 512), samples=40):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    sc.render.engine = 'CYCLES'
    sc.cycles.device = 'CPU'
    sc.cycles.samples = samples
    sc.cycles.use_denoising = True
    try:
        sc.cycles.denoiser = 'OPENIMAGEDENOISE'
    except Exception:
        pass
    sc.cycles.max_bounces = 6
    sc.render.resolution_x, sc.render.resolution_y = res
    sc.render.resolution_percentage = 100
    sc.render.film_transparent = True
    sc.render.image_settings.file_format = 'PNG'
    sc.render.image_settings.color_mode = 'RGBA'
    sc.view_settings.view_transform = 'Standard'
    sc.view_settings.look = 'None'
    w = bpy.data.worlds.new('W')
    sc.world = w
    w.use_nodes = True
    nt = w.node_tree
    bg = nt.nodes['Background']
    # Stüdyo gökyüzü: üst sıcak-parlak, ufuk yumuşak, alt mor-koyu (metaller güzel yansısın).
    tc = nt.nodes.new('ShaderNodeTexCoord')
    sep = nt.nodes.new('ShaderNodeSeparateXYZ')
    ramp = nt.nodes.new('ShaderNodeValToRGB')
    mp = nt.nodes.new('ShaderNodeMapRange')
    mp.inputs['From Min'].default_value = -1
    mp.inputs['From Max'].default_value = 1
    nt.links.new(tc.outputs['Generated'], sep.inputs[0])
    nt.links.new(tc.outputs['Normal'], sep.inputs[0])
    nt.links.new(sep.outputs['Z'], mp.inputs['Value'])
    nt.links.new(mp.outputs['Result'], ramp.inputs['Fac'])
    els = ramp.color_ramp.elements
    els[0].position = 0.0; els[0].color = (0.05, 0.02, 0.10, 1)
    els[1].position = 1.0; els[1].color = (1.0, 0.93, 0.82, 1)
    e = els.new(0.48); e.color = (0.18, 0.10, 0.28, 1)
    e = els.new(0.56); e.color = (0.85, 0.62, 0.42, 1)
    nt.links.new(ramp.outputs['Color'], bg.inputs[0])
    bg.inputs[1].default_value = 1.2
    return sc


def softbox(name, loc, rot, size, power, color=(1, 0.95, 0.88)):
    """Kameraya görünmeyen ama metallere yansıyan yumuşak ışık kutusu."""
    bpy.ops.mesh.primitive_plane_add(size=size, location=loc, rotation=rot)
    o = bpy.context.object
    o.name = name
    m = bpy.data.materials.new(name + 'M')
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    e = nt.nodes.new('ShaderNodeEmission')
    e.inputs[0].default_value = (*color, 1)
    e.inputs[1].default_value = power
    out = nt.nodes.new('ShaderNodeOutputMaterial')
    nt.links.new(e.outputs[0], out.inputs[0])
    o.data.materials.append(m)
    o.visible_camera = False
    o.visible_shadow = False
    return o


def studio():
    softbox('key', (-3, -4, 5), (math.radians(50), 0, math.radians(-35)), 3, 4)
    softbox('fill', (4, -3, 2), (math.radians(70), 0, math.radians(50)), 5, 2.2, (0.8, 0.7, 1.0))
    softbox('rim', (0, 5, 4), (math.radians(-55), 0, 0), 5, 5, (1.0, 0.85, 0.6))
    softbox('floor', (0, 0, -4), (0, 0, 0), 10, 0.7, (0.6, 0.4, 0.9))


def mat(name, color, metal=0.0, rough=0.4, emission=None, estr=0.0, coat=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    p = m.node_tree.nodes['Principled BSDF']
    p.inputs['Base Color'].default_value = (*color, 1)
    p.inputs['Metallic'].default_value = metal
    p.inputs['Roughness'].default_value = rough
    if coat:
        p.inputs['Coat Weight'].default_value = coat
    if emission:
        p.inputs['Emission Color'].default_value = (*emission, 1)
        p.inputs['Emission Strength'].default_value = estr
    return m


def gold(name='Gold', rough=0.2):
    return mat(name, (1.0, 0.70, 0.18), metal=1.0, rough=rough)


def camera(loc, target=(0, 0, 0), lens=50, ortho=None):
    bpy.ops.object.camera_add(location=loc)
    cam = bpy.context.object
    if ortho:
        cam.data.type = 'ORTHO'
        cam.data.ortho_scale = ortho
    cam.data.lens = lens
    bpy.ops.object.empty_add(location=target)
    t = bpy.context.object
    c = cam.constraints.new('TRACK_TO')
    c.target = t
    c.track_axis = 'TRACK_NEGATIVE_Z'
    c.up_axis = 'UP_Y'
    bpy.context.scene.camera = cam
    return cam


def bevel(o, width=0.02, seg=3):
    md = o.modifiers.new('bev', 'BEVEL')
    md.width = width
    md.segments = seg
    md.limit_method = 'ANGLE'
    return md


def smooth(o):
    for p in o.data.polygons:
        p.use_smooth = True


def text3d(body, size=1.0, extrude=0.12, bev=0.03, align='CENTER'):
    bpy.ops.object.text_add()
    o = bpy.context.object
    o.data.body = body
    o.data.font = bpy.data.fonts.load(FONT)
    o.data.size = size
    o.data.extrude = extrude
    o.data.bevel_depth = bev
    o.data.bevel_resolution = 3
    o.data.align_x = align
    o.data.align_y = 'CENTER'
    o.rotation_euler = (math.radians(90), 0, 0)
    return o


def star_mesh(name, r_out=1.0, r_in=0.45, depth=0.12, points=5):
    import bmesh
    me = bpy.data.meshes.new(name)
    o = bpy.data.objects.new(name, me)
    bpy.context.collection.objects.link(o)
    bm = bmesh.new()
    vs = []
    for i in range(points * 2):
        a = math.pi / 2 + i * math.pi / points
        r = r_out if i % 2 == 0 else r_in
        vs.append(bm.verts.new((math.cos(a) * r, math.sin(a) * r, 0)))
    f = bm.faces.new(vs)
    ext = bmesh.ops.extrude_face_region(bm, geom=[f])
    for v in ext['geom']:
        if isinstance(v, bmesh.types.BMVert):
            v.co.z += depth
    bm.to_mesh(me)
    bm.free()
    bevel(o, depth * 0.35, 2)
    return o


def render(path):
    bpy.context.scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
