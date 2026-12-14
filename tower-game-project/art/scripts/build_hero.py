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

J = {  # joints: name -> (pos, (radius_x, radius_y))
    "pelvis": ((0, 0, 0.98), (0.13, 0.095)),
    "spine": ((0, 0, 1.14), (0.12, 0.085)),
    "chest": ((0, 0, 1.32), (0.155, 0.10)),
    "neck": ((0, 0.005, 1.5), (0.048, 0.048)),
    "head": ((0, 0.005, 1.56), (0.05, 0.05)),
}
for s, x in (("R", -1), ("L", 1)):
    J[f"shoulder{s}"] = ((0.2 * x, 0.0, 1.44), (0.068, 0.068))
    J[f"elbow{s}"] = ((0.29 * x, 0.02, 1.18), (0.052, 0.052))
    J[f"wrist{s}"] = ((0.345 * x, -0.01, 0.95), (0.036, 0.03))
    J[f"hand{s}"] = ((0.365 * x, -0.02, 0.86), (0.045, 0.025))
    J[f"hip{s}"] = ((0.095 * x, 0.0, 0.94), (0.095, 0.095))
    J[f"knee{s}"] = ((0.115 * x, -0.01, 0.52), (0.064, 0.064))
    J[f"ankle{s}"] = ((0.125 * x, 0.01, 0.1), (0.042, 0.042))
    J[f"toe{s}"] = ((0.13 * x, -0.12, 0.035), (0.04, 0.03))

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

# ----------------------------------------------------------------------------- armor

cuirass = lathe("Cuirass", [
    (0.99, 0.162, 0.118), (1.1, 0.165, 0.12, -0.005), (1.22, 0.182, 0.13, -0.012),
    (1.33, 0.2, 0.138, -0.016), (1.42, 0.196, 0.128, -0.01), (1.48, 0.15, 0.1)],
    IRON, segs=16, cap_top=False, cap_bottom=False, smooth=True)
solidify(cuirass, 0.012)
# center ridge and bronze chest trim
ridge = box("Ridge", (0, -0.152, 1.23), (0.018, 0.02, 0.4), IRON_EDGE, bevel=0.006)
ridge.rotation_euler.x = math.radians(-5)
trim = lathe("ChestTrim", [(1.415, 0.2, 0.133, -0.011), (1.445, 0.188, 0.122, -0.009)],
             BRONZE, segs=14, cap_top=False, cap_bottom=False)
solidify(trim, 0.01)
gorget = lathe("Gorget", [(1.45, 0.12, 0.1), (1.53, 0.085, 0.08)], IRON, segs=12,
               cap_top=False, cap_bottom=False)
solidify(gorget, 0.01)

belt = lathe("Belt", [(0.97, 0.172, 0.13), (1.03, 0.17, 0.128)], LEATHER, segs=14,
             cap_top=False, cap_bottom=False)
solidify(belt, 0.012)
box("Buckle", (0, -0.142, 1.0), (0.06, 0.015, 0.05), BRONZE, bevel=0.005)
box("Pouch", (0.14, -0.1, 0.95), (0.06, 0.04, 0.07), LEATHER_DARK, bevel=0.01)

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
# leather tassets over the skirt
for s in (-1, 1):
    t = lathe(f"Tasset{s}", [(0.99, 0.175, 0.135), (0.88, 0.2, 0.16), (0.76, 0.215, 0.17)], IRON, segs=6,
              start=math.radians(50 if s > 0 else -130), sweep=math.radians(80),
              cap_top=False, cap_bottom=False)
    solidify(t, 0.012)

# pauldrons: two layered plates + spike
for s, x in (("R", -1), ("L", 1)):
    p1 = ellipsoid(f"Pauldron{s}", (0, 0, 0), (0.15, 0.15, 0.11), IRON, segs=14, rings=8, z_min=-0.15)
    p1.location = (0.24 * x, 0.0, 1.46)
    p1.rotation_euler = (0, math.radians(-28 * x), 0)
    solidify(p1, 0.012)
    p2 = ellipsoid(f"PauldronLow{s}", (0, 0, 0), (0.13, 0.14, 0.08), IRON, segs=14, rings=6,
                   z_min=-0.1)
    p2.location = (0.295 * x, 0.0, 1.36)
    p2.rotation_euler = (0, math.radians(-40 * x), 0)
    solidify(p2, 0.01)
    rim = lathe(f"PauldronRim{s}", [(-0.012, 0.153, 0.153), (0.008, 0.153, 0.153)], BRONZE, segs=14,
                cap_top=False, cap_bottom=False)
    rim.location = p1.location
    rim.rotation_euler = p1.rotation_euler
    rim.location.z -= 0.012
    spike = lathe(f"Spike{s}", [(0, 0.028, 0.028), (0.11, 0.003, 0.003)], IRON_EDGE, segs=6)
    place_along(spike, (0.27 * x, 0.0, 1.54), (0.36 * x, 0.0, 1.65))

# arms: leather bracers with bronze bands, gloves
for s in "RL":
    w, e, h = Vector(J[f"wrist{s}"][0]), Vector(J[f"elbow{s}"][0]), Vector(J[f"hand{s}"][0])
    L = (e - w).length
    br = lathe(f"Bracer{s}", [(0.0, 0.042, 0.038), (L * 0.55, 0.05, 0.046), (L * 0.75, 0.05, 0.046)],
               LEATHER, segs=10, cap_top=False, cap_bottom=False)
    place_along(br, w - (e - w).normalized() * 0.02, e)
    solidify(br, 0.008)
    band = lathe(f"BracerBand{s}", [(0.0, 0.046, 0.042), (0.025, 0.047, 0.043)], BRONZE, segs=10,
                 cap_top=False, cap_bottom=False)
    place_along(band, w + (e - w).normalized() * 0.03, e)
    solidify(band, 0.006)
    sh = Vector(J[f"shoulder{s}"][0])
    sleeve = lathe(f"Sleeve{s}", [(0.0, 0.075, 0.075), ((e - sh).length * 0.8, 0.066, 0.066),
                                  ((e - sh).length + 0.02, 0.06, 0.06)], MAIL, segs=10,
                   cap_top=False, cap_bottom=False, smooth=True)
    place_along(sleeve, sh, e)
    solidify(sleeve, 0.008)
    glove = ellipsoid(f"Glove{s}", (0, 0, 0), (0.042, 0.03, 0.06), LEATHER_DARK, segs=8, rings=6)
    place_along(glove, h + Vector((0, 0, 0.03)), h - Vector((0, 0, 0.1)))

    # boots and knee cops
    k, a, t = Vector(J[f"knee{s}"][0]), Vector(J[f"ankle{s}"][0]), Vector(J[f"toe{s}"][0])
    boot = lathe(f"Boot{s}", [(0.0, 0.058, 0.062), (0.2, 0.06, 0.064), (0.33, 0.07, 0.072),
                              (0.36, 0.075, 0.078)], LEATHER, segs=10, cap_top=False)
    boot.location = (a.x, a.y + 0.005, 0.03)
    foot = box(f"Foot{s}", (a.x, a.y - 0.06, 0.045), (0.1, 0.24, 0.09), LEATHER_DARK, bevel=0.02)
    cuff = lathe(f"BootCuff{s}", [(0.33, 0.078, 0.082), (0.39, 0.086, 0.09)], LEATHER_DARK, segs=10,
                 cap_top=False, cap_bottom=False)
    cuff.location = boot.location
    solidify(cuff, 0.008)
    knee = ellipsoid(f"KneeCop{s}", (0, 0, 0), (0.055, 0.04, 0.065), IRON, segs=10, rings=6, z_min=-0.2,
                     smooth=False)
    knee.location = (k.x, k.y - 0.04, k.z)
    knee.rotation_euler = (math.radians(90), 0, 0)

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
