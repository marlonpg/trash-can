"""Builds the hero, "O Andarilho" (the Wanderer), in Blender.

Run through the Blender MCP with make_models.py (or exec it with __file__ set).
Blender: +Z up, the hero faces -Y, 1 unit = 1 m. His right hand is on -X.
"""
import importlib
import math
import os
import sys

import bmesh
import bpy
from mathutils import Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import common  # noqa: E402

importlib.reload(common)
from common import box, col, ellipsoid, lathe, new_obj, place_along, solidify  # noqa: E402

common.new_scene()
scene = bpy.context.scene
COL = col()
globals().update(common.palette())  # IRON, BRONZE, LEATHER, CLOAK, ...

# ----------------------------------------------------------------------------- body (skin modifier)

from hero_shape import J  # noqa: E402  (joints shared with body_gear.py)

E = [("pelvis", "spine"), ("spine", "chest"), ("chest", "neck"), ("neck", "head")]
for s in "RL":
    E += [("chest", f"shoulder{s}"), (f"shoulder{s}", f"elbow{s}"), (f"elbow{s}", f"wrist{s}"),
          (f"wrist{s}", f"hand{s}"), ("pelvis", f"hip{s}"), (f"hip{s}", f"knee{s}"),
          (f"knee{s}", f"ankle{s}"), (f"ankle{s}", f"toe{s}")]
names = list(J)
me = bpy.data.meshes.new("Body")
me.from_pydata([J[n][0] for n in names], [(names.index(a), names.index(b)) for a, b in E], [])
body = bpy.data.objects.new("Body", me)
COL.objects.link(body)
body.modifiers.new("skin", "SKIN")
for i, n in enumerate(names):
    sv = me.skin_vertices[0].data[i]
    sv.radius = J[n][1]
    sv.use_root = n == "pelvis"
sub = body.modifiers.new("sub", "SUBSURF")
sub.levels = sub.render_levels = 1
me.materials.append(CLOTH)
bpy.context.view_layer.objects.active = body
for m in list(body.modifiers):
    bpy.ops.object.modifier_apply(modifier=m.name)
for p in body.data.polygons:
    p.use_smooth = True

# ----------------------------------------------------------------------------- head, hood, mask

head = ellipsoid("Head", (0, 0.0, 1.64), (0.085, 0.1, 0.11), SKIN, segs=12, rings=8)
for s in (-1, 1):
    ellipsoid(f"Eye{s}", (0.032 * s, -0.088, 1.66), (0.011, 0.006, 0.006), EYES, segs=6, rings=4)
mask = lathe("Mask", [(1.53, 0.075, 0.085, 0.0), (1.6, 0.09, 0.1, -0.005), (1.645, 0.085, 0.098, -0.008)],
             CLOTH, segs=12, cap_top=False, cap_bottom=False, smooth=True)
solidify(mask, 0.012)

hood = ellipsoid("Hood", (0, 0.025, 1.665), (0.14, 0.155, 0.17), CLOAK, segs=16, rings=12)
bm = bmesh.new()
bm.from_mesh(hood.data)
face_hole = [f for f in bm.faces
             if f.calc_center_median().y < -0.06 and 1.56 < f.calc_center_median().z < 1.71
             and abs(f.calc_center_median().x) < 0.075]
bmesh.ops.delete(bm, geom=face_hole, context="FACES")
bottom = [f for f in bm.faces if f.calc_center_median().z < 1.53]
bmesh.ops.delete(bm, geom=bottom, context="FACES")
for v in bm.verts:  # pull the back of the hood into a point
    if v.co.y > 0.08 and v.co.z > 1.66:
        v.co.y += 0.07 * (v.co.z - 1.66) / 0.17 + 0.02
        v.co.z += 0.05 * (v.co.z - 1.66) / 0.17
    if v.co.y < -0.1 and v.co.z > 1.7:  # brim hangs over the eyes
        v.co.y -= 0.02
        v.co.z -= 0.015
bm.to_mesh(hood.data)
bm.free()
solidify(hood, 0.018)

# mantle: short shoulder cape that joins hood and cloak
mantle = lathe("Mantle", [(1.3, 0.29, 0.22, 0.03), (1.42, 0.24, 0.18, 0.02), (1.53, 0.13, 0.12, 0.02)],
               CLOAK, segs=16, cap_top=False, cap_bottom=False, smooth=True,
               start=math.radians(50), sweep=math.radians(260))
solidify(mantle, 0.015)

# ----------------------------------------------------------------------------- survivor clothes
# He starts as a plain survivor: tunic, cloth sleeves, wrapped hands and feet. Armor, gloves,
# boots and pants are items (body_gear.py) that replace these parts when worn (rig_hero PARTS).

belt = lathe("Belt", [(0.97, 0.172, 0.13), (1.03, 0.17, 0.128)], LEATHER, segs=14,
             cap_top=False, cap_bottom=False)
solidify(belt, 0.012)
box("Buckle", (0, -0.142, 1.0), (0.06, 0.015, 0.05), BRONZE, bevel=0.005)
box("Pouch", (0.14, -0.1, 0.95), (0.06, 0.04, 0.07), LEATHER_DARK, bevel=0.01)
# rope tied across the chest: the only "armor" of a lost man
rope = lathe("ChestTrim", [(1.36, 0.168, 0.112, -0.008), (1.375, 0.168, 0.112, -0.008)], LEATHER, segs=12,
             cap_top=False, cap_bottom=False)
solidify(rope, 0.01)

# tunic skirt with tattered hem, split so legs can move
skirt = lathe("Skirt", [(1.0, 0.168, 0.125), (0.85, 0.2, 0.15), (0.66, 0.225, 0.17)],
              CLOTH, segs=16, cap_top=False, cap_bottom=False)
bm = bmesh.new()
bm.from_mesh(skirt.data)
for v in bm.verts:
    if v.co.z < 0.7:
        a = math.atan2(v.co.x, -v.co.y)
        v.co.z += 0.05 * math.sin(a * 7) + 0.03 * math.sin(a * 13)
        if abs(a) < 0.25:  # front slit
            v.co.z += 0.12
bm.to_mesh(skirt.data)
bm.free()
solidify(skirt, 0.01)

for s in "RL":
    w, e, h = Vector(J[f"wrist{s}"][0]), Vector(J[f"elbow{s}"][0]), Vector(J[f"hand{s}"][0])
    sh = Vector(J[f"shoulder{s}"][0])
    sleeve = lathe(f"Sleeve{s}", [(0.0, 0.072, 0.072), ((e - sh).length * 0.8, 0.063, 0.063),
                                  ((e - sh).length + 0.02, 0.058, 0.058)], CLOTH, segs=10,
                   cap_top=False, cap_bottom=False, smooth=True)
    place_along(sleeve, sh, e)
    solidify(sleeve, 0.008)
    # cloth-wrapped hands and forearms
    hand = ellipsoid(f"Hand{s}", (0, 0, 0), (0.036, 0.026, 0.055), SKIN, segs=8, rings=6)
    place_along(hand, h + Vector((0, 0, 0.02)), h - Vector((0, 0, 0.1)))
    wrap = lathe(f"HandWrap{s}", [(0.0, 0.04, 0.036), (0.07, 0.042, 0.038)], CLOTH, segs=8,
                 cap_top=False, cap_bottom=False)
    place_along(wrap, w - (e - w).normalized() * 0.01, e)
    solidify(wrap, 0.006)
    # bare feet in rag wraps, rags around the shins
    a = Vector(J[f"ankle{s}"][0])
    box(f"Foot{s}", (a.x, a.y - 0.055, 0.04), (0.085, 0.22, 0.075), LEATHER_DARK, bevel=0.025)
    shin_wrap = lathe(f"Wrap{s}", [(0.05, 0.05, 0.05), (0.2, 0.054, 0.054)], CLOTH, segs=8,
                      cap_top=False, cap_bottom=False)
    shin_wrap.location = (a.x, a.y, 0.0)
    solidify(shin_wrap, 0.008)

# ----------------------------------------------------------------------------- cloak

COLS, ROWS = 22, 12
bm = bmesh.new()
grid = []
for r in range(ROWS + 1):
    f = r / ROWS
    z = 1.47 - f * 1.12
    radius = 0.2 + 0.2 * f ** 0.8
    span = math.radians(95 + 25 * f)
    row = []
    for c in range(COLS + 1):
        a = -span + 2 * span * c / COLS
        x = math.sin(a) * radius
        y = math.cos(a) * radius * 0.75 + 0.03 + 0.1 * f
        zz = z
        if r == ROWS:  # tattered hem
            zz += 0.06 * abs(math.sin(c * 2.3)) + 0.04 * (c % 3 == 0)
        y += 0.012 * math.sin(c * 1.7 + r)  # folds
        row.append(bm.verts.new((x, y, zz)))
    grid.append(row)
for r in range(ROWS):
    for c in range(COLS):
        bm.faces.new((grid[r][c], grid[r][c + 1], grid[r + 1][c + 1], grid[r + 1][c]))
bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
cloak = new_obj("Cloak", bm, CLOAK, smooth=True)
solidify(cloak, 0.014)

common.preview_lights()

result = {"objects": len(bpy.data.objects),
          "tris": sum(sum(len(p.vertices) - 2 for p in o.data.polygons)
                      for o in bpy.data.objects if o.type == "MESH")}
