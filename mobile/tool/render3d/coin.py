"""Dönen 3D altın para: 12 kare, 160px."""
import math, os, sys, bpy
sys.path.insert(0, os.path.dirname(__file__))
from common import *

sc = reset((160, 160), 32)
studio()
bpy.ops.mesh.primitive_cylinder_add(vertices=64, radius=1, depth=0.16)
c = bpy.context.object
bevel(c, 0.04, 3)
smooth(c)
c.data.materials.append(gold('G', 0.18))
# kabartma: iç halka + yıldız
bpy.ops.mesh.primitive_torus_add(major_radius=0.82, minor_radius=0.045, location=(0, 0, 0.08))
r1 = bpy.context.object; r1.data.materials.append(gold('G2', 0.25)); smooth(r1)
bpy.ops.mesh.primitive_torus_add(major_radius=0.82, minor_radius=0.045, location=(0, 0, -0.08))
r2 = bpy.context.object; r2.data.materials.append(gold('G3', 0.25)); smooth(r2)
star = star_mesh('star', 0.55, 0.24, 0.05)
star.location = (0, 0, 0.06)
star2 = star_mesh('star2', 0.55, 0.24, 0.05)
star2.location = (0, 0, -0.06)
star2.rotation_euler = (math.radians(180), 0, 0)
star2.data.materials.append(gold('G5', 0.15))
star.data.materials.append(gold('G4', 0.15))
bpy.ops.object.empty_add()
piv = bpy.context.object
for o in (c, r1, r2, star, star2):
    o.parent = piv
camera((0, -6, 0), (0, 0, 0), 50, ortho=2.5)
piv.rotation_euler = (math.radians(90), 0, 0)
os.makedirs(os.path.join(OUT, 'coin'), exist_ok=True)
for i in range(12):
    piv.rotation_euler = (math.radians(90), 0, math.radians(i * 15))  # yarım tur (yüz iki tarafta aynı)
    render(os.path.join(OUT, 'coin', f'coin_{i:02d}.png'))
