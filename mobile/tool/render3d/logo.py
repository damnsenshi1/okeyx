"""SenshiLabs 3D amblemi (S + altın yörünge halkası) açılış kareleri ve 3D yazı."""
import math, os, sys, bpy
sys.path.insert(0, os.path.dirname(__file__))
from common import *

FR = int(os.environ.get('FRAMES', '30'))
d = os.path.join(OUT, 'logo'); os.makedirs(d, exist_ok=True)

def blue():
    m = bpy.data.materials.new('Blue'); m.use_nodes = True
    nt = m.node_tree; p = nt.nodes['Principled BSDF']
    p.inputs['Metallic'].default_value = 0.35
    p.inputs['Roughness'].default_value = 0.18
    p.inputs['Coat Weight'].default_value = 1.0
    tc = nt.nodes.new('ShaderNodeTexCoord'); sep = nt.nodes.new('ShaderNodeSeparateXYZ')
    rp = nt.nodes.new('ShaderNodeValToRGB')
    rp.color_ramp.elements[0].color = (0.02, 0.06, 0.45, 1)
    rp.color_ramp.elements[1].color = (0.10, 0.75, 1.0, 1)
    nt.links.new(tc.outputs['Generated'], sep.inputs[0]); nt.links.new(sep.outputs['X'], rp.inputs['Fac'])
    nt.links.new(rp.outputs['Color'], p.inputs['Base Color'])
    return m

if os.environ.get('PART', 'emblem') == 'emblem':
    sc = reset((440, 440), int(os.environ.get('SAMPLES', '36')))
    studio()
    s = text3d('S', 2.4, 0.28, 0.05)
    s.data.shear = 0.18
    s.data.materials.append(blue())
    bpy.ops.object.empty_add(); piv = bpy.context.object; s.parent = piv
    # yörünge halkası (eğik), üzerinde yıldız
    bpy.ops.object.empty_add(); rp = bpy.context.object
    rp.rotation_euler = (math.radians(14), math.radians(-22), 0)
    bpy.ops.mesh.primitive_torus_add(major_radius=1.35, minor_radius=0.05, major_segments=160, minor_segments=16)
    ring = bpy.context.object; ring.data.materials.append(gold('G', 0.15)); smooth(ring); ring.parent = rp
    st = star_mesh('st', 0.26, 0.07, 0.05, 4); st.data.materials.append(mat('Star', (1, 0.85, 0.4), emission=(1, 0.8, 0.35), estr=6))
    st.parent = ring; st.location = (1.35, 0, 0); st.rotation_euler = (math.radians(90), 0, 0)
    camera((0, -9, 0.2), (0, 0, 0), 50, ortho=3.6)
    def eo(t): return 1 - (1 - t) ** 3
    for i in range(FR):
        t = i / (FR - 1)
        k = eo(min(1, t * 1.25))
        piv.rotation_euler = (0, 0, math.radians(-120 * (1 - k)))
        piv.scale = [0.55 + 0.45 * k] * 3
        ring.rotation_euler = (0, 0, math.radians(-40 + 420 * eo(t)))
        ring.scale = [max(0.001, eo(min(1, t * 1.6)))] * 3
        st.scale = [max(0.001, eo(max(0, (t - 0.35) / 0.65)))] * 3
        render(os.path.join(d, f'emblem_{i:02d}.png'))
else:
    sc = reset((1000, 220), int(os.environ.get('SAMPLES', '40')))
    studio()
    a = text3d('Senshi', 1.0, 0.12, 0.03, 'RIGHT'); a.location = (0.02, 0, 0)
    a.data.shear = 0.15
    a.data.materials.append(mat('White', (0.92, 0.93, 1.0), metal=0.6, rough=0.2, coat=1))
    b = text3d('Labs', 1.0, 0.12, 0.03, 'LEFT'); b.location = (0.06, 0, 0)
    b.data.shear = 0.15
    b.data.materials.append(blue())
    camera((0, -10, 0), (0, 0, 0), 50, ortho=5.6)
    sc.camera.location.x = 0.0
    render(os.path.join(d, 'wordmark.png'))
