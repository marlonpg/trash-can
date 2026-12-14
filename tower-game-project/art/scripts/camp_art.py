"""Camp art: the survivors' cave people and their things (static, posed, no rig).

Exported by make_models.make_camp() to assets/models/camp/<id>.glb; camp.gd places them.
Blender: +Z up, characters face -Y (Godot +Z), 1 unit = 1 m, adults ~1.7 m.

    blacksmith   Raimundo, old prospector: stocky, leather apron, grey beard, hammer raised
    trader       Zé do Barco, river trader: straw hat, rolled trousers, paddle on the shoulder
    healer       Vó Benedita, benzedeira: hunched, headscarf, shawl, long skirt, herb bundle
    survivor_a   sitting on a log wrapped in a blanket, hugging himself
    survivor_b   sitting on a log, elbows on knees, battered hat
    vault_chest  big iron-bound chest with a padlock
    tent         lean-to: tarp over two poles, a bedroll under it
    forge        anvil on a stump, coal basin, bellows, tongs
    cave_rock    huge jagged rock chunk (the cave wall is a ring of these)
"""
import math
import random

import bmesh
import bpy

from common import box, col, ellipsoid, join, lathe, mat, new_obj, solidify, tube
from mathutils import Vector


def _mats():
    return {
        "skin": mat("CampSkin", (0.32, 0.19, 0.11), 0.0, 0.7),
        "skin_old": mat("CampSkinOld", (0.28, 0.17, 0.11), 0.0, 0.75),
        "hair_grey": mat("HairGrey", (0.35, 0.34, 0.32), 0.0, 0.9),
        "shirt": mat("Shirt", (0.2, 0.18, 0.13), 0.0, 0.95),
        "shirt_blue": mat("ShirtBlue", (0.07, 0.11, 0.14), 0.0, 0.95),
        "trousers": mat("Trousers", (0.09, 0.08, 0.06), 0.0, 0.95),
        "leather": mat("CampLeather", (0.13, 0.07, 0.035), 0.0, 0.7),
        "straw": mat("Straw", (0.42, 0.33, 0.15), 0.0, 0.9),
        "shawl": mat("Shawl", (0.18, 0.06, 0.05), 0.0, 0.95),
        "skirt": mat("SkirtDark", (0.08, 0.06, 0.08), 0.0, 0.95),
        "scarf": mat("Scarf", (0.45, 0.4, 0.3), 0.0, 0.95),
        "blanket": mat("Blanket", (0.22, 0.12, 0.06), 0.0, 1.0),
        "iron": mat("CampIron", (0.06, 0.06, 0.065), 0.85, 0.45),
        "wood": mat("CampWood", (0.12, 0.08, 0.045), 0.0, 0.8),
        "wood_dark": mat("CampWoodDark", (0.06, 0.04, 0.025), 0.0, 0.85),
        "brass": mat("CampBrass", (0.5, 0.36, 0.12), 0.9, 0.35),
        "tarp": mat("Tarp", (0.2, 0.17, 0.1), 0.0, 1.0),
        "coal": mat("Coal", (0.6, 0.12, 0.02), 0.0, 0.6, emit=(1.0, 0.25, 0.03), strength=4.0),
        "rock": mat("CaveRock", (0.09, 0.08, 0.07), 0.0, 0.9),
        "herb": mat("Herb", (0.05, 0.12, 0.03), 0.0, 0.8),
        "eye": mat("CampEye", (0.02, 0.015, 0.01), 0.0, 0.3),
    }


# ----------------------------------------------------------------------------- humanoid

def _joints(scale=1.0, wide=1.0):
    """Standing adult, same layout as the hero (build_hero.py). wide: stockier torso/limbs."""
    J = {
        "pelvis": ((0, 0, 0.98), (0.13 * wide, 0.095 * wide)),
        "spine": ((0, 0, 1.14), (0.125 * wide, 0.09 * wide)),
        "chest": ((0, 0, 1.32), (0.16 * wide, 0.105 * wide)),
        "neck": ((0, 0.005, 1.5), (0.05, 0.05)),
        "head": ((0, 0.005, 1.56), (0.05, 0.05)),
    }
    for s, x in (("R", -1), ("L", 1)):
        J[f"shoulder{s}"] = ((0.2 * x * wide, 0.0, 1.44), (0.068 * wide, 0.068 * wide))
        J[f"elbow{s}"] = ((0.29 * x * wide, 0.02, 1.18), (0.054 * wide, 0.054 * wide))
        J[f"wrist{s}"] = ((0.345 * x * wide, -0.01, 0.95), (0.038, 0.032))
        J[f"hand{s}"] = ((0.365 * x * wide, -0.02, 0.86), (0.046, 0.026))
        J[f"hip{s}"] = ((0.095 * x, 0.0, 0.94), (0.095 * wide, 0.095 * wide))
        J[f"knee{s}"] = ((0.115 * x, -0.01, 0.52), (0.064 * wide, 0.064 * wide))
        J[f"ankle{s}"] = ((0.125 * x, 0.01, 0.1), (0.044, 0.044))
        J[f"toe{s}"] = ((0.13 * x, -0.12, 0.035), (0.042, 0.03))
    if scale != 1.0:
        J = {k: ((p[0] * scale, p[1] * scale, p[2] * scale), (r[0] * scale, r[1] * scale)) for k, (p, r) in J.items()}
    return J


def _set(J, name, pos):
    J[name] = (pos, J[name][1])


def _body(name, J, material):
    E = [("pelvis", "spine"), ("spine", "chest"), ("chest", "neck"), ("neck", "head")]
    for s in "RL":
        E += [("chest", f"shoulder{s}"), (f"shoulder{s}", f"elbow{s}"), (f"elbow{s}", f"wrist{s}"),
              (f"wrist{s}", f"hand{s}"), ("pelvis", f"hip{s}"), (f"hip{s}", f"knee{s}"),
              (f"knee{s}", f"ankle{s}"), (f"ankle{s}", f"toe{s}")]
    names = list(J)
    me = bpy.data.meshes.new(name)
    me.from_pydata([J[n][0] for n in names], [(names.index(a), names.index(b)) for a, b in E], [])
    ob = bpy.data.objects.new(name, me)
    col().objects.link(ob)
    ob.modifiers.new("skin", "SKIN")
    for i, n in enumerate(names):
        sv = me.skin_vertices[0].data[i]
        sv.radius = J[n][1]
        sv.use_root = n == "pelvis"
    sub = ob.modifiers.new("sub", "SUBSURF")
    sub.levels = sub.render_levels = 1
    me.materials.append(material)
    return ob


def _head(obs, M, J, prefix, skin, tilt=(0.0, 0.0)):
    """Head on top of the neck joint; tilt (forward, down) in metres."""
    hx, hy, hz = J["head"][0]
    c = Vector((hx, hy - tilt[0], hz + 0.08 - tilt[1]))
    obs.append(ellipsoid(f"{prefix}Head", c, (0.085, 0.098, 0.108), skin, 12, 8))
    for s in (-1, 1):
        obs.append(ellipsoid(f"{prefix}Eye{s}", c + Vector((0.032 * s, -0.088, 0.015)), (0.012, 0.006, 0.007), M["eye"], 6, 4))
    obs.append(ellipsoid(f"{prefix}Nose", c + Vector((0, -0.1, -0.01)), (0.016, 0.02, 0.025), skin, 6, 4))
    return c


def _leg_sleeves(obs, J, material, prefix, top="hip", bottom="ankle", r=(0.1, 0.07)):
    for s in "RL":
        a, k, b = J[f"{top}{s}"][0], J[f"knee{s}"][0], J[f"{bottom}{s}"][0]
        obs.append(tube(f"{prefix}Leg{s}", [a, k, b], [r[0], r[1] * 1.05, r[1]], material, segs=8))


def _arm_sleeves(obs, J, material, prefix, to="wrist", r=(0.075, 0.06)):
    for s in "RL":
        obs.append(tube(f"{prefix}Arm{s}", [J[f"shoulder{s}"][0], J[f"elbow{s}"][0], J[f"{to}{s}"][0]],
                        [r[0], r[1] * 1.05, r[1]], material, segs=8))


def _torso(obs, name, rings, material, t=0.012):
    ob = lathe(name, rings, material, segs=16, cap_top=False, cap_bottom=False, smooth=True)
    solidify(ob, t)
    obs.append(ob)
    return ob


def build_blacksmith(rnd):
    M = _mats()
    J = _joints(1.0, wide=1.2)
    # hammer arm raised, the other hand on the hip
    _set(J, "elbowR", (-0.34, -0.12, 1.42))
    _set(J, "wristR", (-0.3, -0.25, 1.62))
    _set(J, "handR", (-0.29, -0.28, 1.7))
    _set(J, "elbowL", (0.36, 0.06, 1.15))
    _set(J, "wristL", (0.2, -0.02, 1.0))
    _set(J, "handL", (0.15, -0.05, 0.98))
    obs = [_body("SmithBody", J, M["skin"])]
    _torso(obs, "SmithShirt", [(0.98, 0.18, 0.13), (1.2, 0.2, 0.14), (1.36, 0.22, 0.15), (1.48, 0.16, 0.11)], M["shirt"])
    _leg_sleeves(obs, J, M["trousers"], "Smith", r=(0.12, 0.085))
    obs.append(box("Apron", (0, -0.14, 0.95), (0.36, 0.03, 0.75), M["leather"], bevel=0.01))
    obs.append(box("ApronTop", (0, -0.155, 1.35), (0.26, 0.025, 0.2), M["leather"], bevel=0.01))
    for s in (-1, 1):
        obs.append(box(f"Boot{s}", (0.125 * s, -0.04, 0.07), (0.12, 0.24, 0.14), M["leather"], bevel=0.02))
    c = _head(obs, M, J, "Smith", M["skin"])
    obs.append(ellipsoid("Beard", c + Vector((0, -0.07, -0.08)), (0.08, 0.06, 0.1), M["hair_grey"], 10, 6))
    obs.append(ellipsoid("Moustache", c + Vector((0, -0.095, -0.035)), (0.06, 0.02, 0.018), M["hair_grey"], 8, 4))
    band = lathe("Headband", [(c.z + 0.03, 0.09, 0.103), (c.z + 0.06, 0.088, 0.1)], M["shawl"], segs=12, cap_top=False, cap_bottom=False)
    solidify(band, 0.01)
    obs.append(band)
    # hammer: handle down from the raised hand, iron head on top
    h = Vector(J["handR"][0])
    obs.append(tube("HammerHandle", [h + Vector((0, 0.02, -0.15)), h + Vector((0, -0.02, 0.28))], [0.025, 0.022], M["wood"], segs=6))
    obs.append(box("HammerHead", tuple(h + Vector((0, -0.02, 0.3))), (0.12, 0.28, 0.12), M["iron"], bevel=0.015))
    return join(obs, "blacksmith")


def build_trader(rnd):
    M = _mats()
    J = _joints(1.02, wide=0.95)
    # right hand up on the paddle over the shoulder, left hand hanging with a small sack
    _set(J, "elbowR", (-0.33, -0.08, 1.26))
    _set(J, "wristR", (-0.24, -0.14, 1.45))
    _set(J, "handR", (-0.21, -0.13, 1.52))
    obs = [_body("TraderBody", J, M["skin"])]
    _torso(obs, "TraderShirt", [(0.98, 0.16, 0.12), (1.2, 0.17, 0.125), (1.36, 0.19, 0.13), (1.5, 0.14, 0.1)], M["shirt_blue"])
    _arm_sleeves(obs, J, M["shirt_blue"], "Trader", to="elbow")
    # trousers rolled up to the shin, barefoot
    for s in "RL":
        a, k = J[f"hip{s}"][0], J[f"knee{s}"][0]
        an = J[f"ankle{s}"][0]
        mid = (Vector(k) + Vector(an)) * 0.5
        obs.append(tube(f"TraderLeg{s}", [a, k, mid], [0.1, 0.075, 0.072], M["trousers"], segs=8))
        obs.append(tube(f"TraderCuff{s}", [mid + Vector((0, 0, 0.03)), mid - Vector((0, 0, 0.02))], [0.08, 0.08], M["trousers"], segs=8))
    obs.append(lathe("Rope", [(0.99, 0.165, 0.125), (1.02, 0.165, 0.125)], M["straw"], segs=12, cap_top=False, cap_bottom=False))
    c = _head(obs, M, J, "Trader", M["skin"])
    # wide straw hat
    obs.append(lathe("HatBrim", [(c.z + 0.07, 0.24, 0.24), (c.z + 0.08, 0.1, 0.1)], M["straw"], segs=14, cap_top=False, cap_bottom=False))
    solidify(obs[-1], 0.012)
    obs.append(lathe("HatCrown", [(c.z + 0.07, 0.1, 0.11), (c.z + 0.16, 0.09, 0.1), (c.z + 0.18, 0.06, 0.07)], M["straw"], segs=12, cap_bottom=False))
    # paddle on the right shoulder, blade behind him
    a = Vector((-0.22, -0.16, 1.6))
    b = Vector((-0.12, 0.55, 0.95))
    obs.append(tube("PaddleShaft", [a, b], [0.022, 0.022], M["wood"], segs=6))
    blade = box("PaddleBlade", (0, 0, 0), (0.04, 0.32, 0.14), M["wood"], bevel=0.01)
    blade.location = b + (b - a).normalized() * 0.15
    blade.rotation_euler = (math.atan2(b.z - a.z, b.y - a.y), 0, 0)
    obs.append(blade)
    obs.append(ellipsoid("Sack", tuple(Vector(J["handL"][0]) + Vector((0.03, -0.02, -0.12))), (0.09, 0.08, 0.13), M["tarp"], 8, 6))
    return join(obs, "trader")


def build_healer(rnd):
    M = _mats()
    J = _joints(0.92, wide=0.95)
    # hunched: chest and head forward and down
    _set(J, "chest", (0, -0.06, 1.2))
    _set(J, "neck", (0, -0.12, 1.33))
    _set(J, "head", (0, -0.14, 1.38))
    for s, x in (("R", -1), ("L", 1)):
        _set(J, f"shoulder{s}", (0.17 * x, -0.07, 1.3))
    # both hands in front holding the herb bundle
    _set(J, "elbowR", (-0.22, -0.12, 1.06))
    _set(J, "wristR", (-0.08, -0.3, 1.05))
    _set(J, "handR", (-0.03, -0.33, 1.07))
    _set(J, "elbowL", (0.22, -0.12, 1.06))
    _set(J, "wristL", (0.08, -0.3, 1.04))
    _set(J, "handL", (0.03, -0.33, 1.06))
    obs = [_body("HealerBody", J, M["skin_old"])]
    # long skirt to the ground, blouse, shawl over the shoulders
    sk = lathe("HealerSkirt", [(0.95, 0.15, 0.12), (0.6, 0.24, 0.21), (0.05, 0.32, 0.29)], M["skirt"], segs=16, cap_top=False, cap_bottom=False)
    solidify(sk, 0.012)
    obs.append(sk)
    _torso(obs, "Blouse", [(0.92, 0.15, 0.12, -0.02), (1.1, 0.16, 0.13, -0.04), (1.26, 0.15, 0.12, -0.07)], M["scarf"])
    _arm_sleeves(obs, J, M["scarf"], "Healer", to="wrist", r=(0.07, 0.055))
    shawl = lathe("ShawlCape", [(1.02, 0.25, 0.2, -0.03), (1.18, 0.22, 0.18, -0.05), (1.3, 0.14, 0.12, -0.08)],
                  M["shawl"], segs=16, cap_top=False, cap_bottom=False, smooth=True)
    solidify(shawl, 0.012)
    obs.append(shawl)
    c = _head(obs, M, J, "Healer", M["skin_old"], tilt=(0.02, 0.03))
    scarf = ellipsoid("Headscarf", c + Vector((0, 0.02, 0.02)), (0.1, 0.115, 0.12), M["scarf"], 12, 8)
    bm = bmesh.new()
    bm.from_mesh(scarf.data)
    face = [f for f in bm.faces if f.calc_center_median().y < c.y - 0.05 and f.calc_center_median().z < c.z + 0.05]
    bmesh.ops.delete(bm, geom=face, context="FACES")
    bm.to_mesh(scarf.data)
    bm.free()
    solidify(scarf, 0.01)
    obs.append(scarf)
    obs.append(ellipsoid("Bun", c + Vector((0, 0.1, 0.03)), (0.05, 0.04, 0.045), M["scarf"], 8, 6))
    # the herb bundle (arruda, alecrim) she blesses with
    h = Vector((0, -0.35, 1.08))
    for k in range(7):
        d = Vector((rnd.uniform(-0.06, 0.06), rnd.uniform(-0.1, -0.02), rnd.uniform(0.15, 0.25)))
        obs.append(tube(f"Herb{k}", [h, h + d], [0.008, 0.004], M["herb"], segs=4))
        obs.append(ellipsoid(f"HerbLeaf{k}", tuple(h + d), (0.03, 0.02, 0.04), M["herb"], 6, 4))
    obs.append(tube("HerbTie", [h + Vector((0, 0, -0.03)), h + Vector((0, 0, 0.03))], [0.02, 0.02], M["straw"], segs=6))
    return join(obs, "healer")


def _sitting_joints():
    J = _joints(1.0)
    _set(J, "pelvis", (0, 0.04, 0.5))
    _set(J, "spine", (0, 0.02, 0.66))
    _set(J, "chest", (0, -0.03, 0.84))
    _set(J, "neck", (0, -0.08, 0.99))
    _set(J, "head", (0, -0.1, 1.04))
    for s, x in (("R", -1), ("L", 1)):
        _set(J, f"shoulder{s}", (0.19 * x, -0.04, 0.94))
        _set(J, f"hip{s}", (0.1 * x, 0.0, 0.48))
        _set(J, f"knee{s}", (0.13 * x, -0.42, 0.5))
        _set(J, f"ankle{s}", (0.14 * x, -0.46, 0.08))
        _set(J, f"toe{s}", (0.14 * x, -0.58, 0.035))
    return J


def _log_seat(obs, M):
    obs.append(tube("SeatLog", [(-0.55, 0.05, 0.22), (0.55, 0.0, 0.24)], [0.22, 0.2], M["wood_dark"], segs=8))


def build_survivor_a(rnd):
    """Wrapped in a blanket, arms around himself, head low."""
    M = _mats()
    J = _sitting_joints()
    for s, x in (("R", -1), ("L", 1)):
        _set(J, f"elbow{s}", (0.2 * x, -0.2, 0.78))
        _set(J, f"wrist{s}", (0.05 * x, -0.22, 0.86))
        _set(J, f"hand{s}", (-0.06 * x, -0.2, 0.88))
    obs = [_body("SurvABody", J, M["skin"])]
    _leg_sleeves(obs, J, M["trousers"], "SurvA")
    c = _head(obs, M, J, "SurvA", M["skin"], tilt=(0.02, 0.05))
    obs.append(ellipsoid("SurvAHair", c + Vector((0, 0.02, 0.04)), (0.09, 0.1, 0.09), M["trousers"], 10, 6, z_min=-0.1))
    bl = lathe("Blanket", [(0.45, 0.3, 0.26, 0.02), (0.7, 0.27, 0.23, -0.02), (0.92, 0.22, 0.17, -0.05), (1.0, 0.12, 0.1, -0.08)],
               M["blanket"], segs=14, cap_top=False, cap_bottom=False, smooth=True, start=math.radians(25), sweep=math.radians(310))
    solidify(bl, 0.015)
    obs.append(bl)
    _log_seat(obs, M)
    return join(obs, "survivor_a")


def build_survivor_b(rnd):
    """Elbows on the knees, hands hanging, an old felt hat."""
    M = _mats()
    J = _sitting_joints()
    for s, x in (("R", -1), ("L", 1)):
        _set(J, f"elbow{s}", (0.16 * x, -0.36, 0.56))
        _set(J, f"wrist{s}", (0.08 * x, -0.5, 0.42))
        _set(J, f"hand{s}", (0.06 * x, -0.52, 0.36))
    obs = [_body("SurvBBody", J, M["skin"])]
    _torso(obs, "SurvBShirt", [(0.5, 0.16, 0.12, 0.03), (0.7, 0.16, 0.12, 0.0), (0.88, 0.18, 0.12, -0.04), (0.98, 0.13, 0.09, -0.07)], M["shirt"])
    _arm_sleeves(obs, J, M["shirt"], "SurvB", to="elbow")
    _leg_sleeves(obs, J, M["trousers"], "SurvB")
    c = _head(obs, M, J, "SurvB", M["skin"], tilt=(0.01, 0.03))
    obs.append(lathe("FeltBrim", [(c.z + 0.06, 0.15, 0.16), (c.z + 0.065, 0.09, 0.1)], M["leather"], segs=12, cap_top=False, cap_bottom=False))
    solidify(obs[-1], 0.01)
    obs.append(lathe("FeltCrown", [(c.z + 0.06, 0.09, 0.1), (c.z + 0.15, 0.08, 0.085), (c.z + 0.16, 0.05, 0.05)], M["leather"], segs=10, cap_bottom=False))
    _log_seat(obs, M)
    return join(obs, "survivor_b")


# ----------------------------------------------------------------------------- camp things

def build_vault_chest(rnd):
    M = _mats()
    obs = [box("ChestBody", (0, 0, 0.4), (1.6, 0.95, 0.8), M["wood"], bevel=0.03)]
    lid = lathe("ChestLid", [(0.8, 0.82, 0.49), (0.98, 0.78, 0.4), (1.06, 0.6, 0.22), (1.08, 0.2, 0.06)], M["wood"], segs=4, start=math.radians(45))
    obs.append(lid)
    for x in (-0.6, 0.0, 0.6):
        band = box(f"Band{x}", (x, 0, 0.55), (0.09, 1.0, 1.08), M["iron"], bevel=0.01)
        obs.append(band)
    for x in (-0.79, 0.79):
        for z in (0.06, 0.74):
            obs.append(box(f"Corner{x}{z}", (x, -0.46, z), (0.1, 0.1, 0.12), M["iron"]))
    obs.append(box("Hasp", (0, -0.49, 0.78), (0.18, 0.04, 0.24), M["iron"], bevel=0.01))
    obs.append(box("Padlock", (0, -0.53, 0.6), (0.16, 0.06, 0.16), M["brass"], bevel=0.02))
    obs.append(tube("Shackle", [(-0.05, -0.53, 0.67), (-0.05, -0.53, 0.74), (0.05, -0.53, 0.74), (0.05, -0.53, 0.67)], [0.012] * 4, M["brass"], segs=5))
    for s in (-1, 1):
        obs.append(tube(f"Handle{s}", [(0.81 * s, -0.12, 0.55), (0.86 * s, 0, 0.5), (0.81 * s, 0.12, 0.55)], [0.015] * 3, M["iron"], segs=5))
    return join(obs, "vault_chest")


def build_tent(rnd):
    M = _mats()
    obs = []
    for x in (-1.0, 1.0):
        obs.append(tube(f"Pole{x}", [(x, -0.9, 0), (x, -0.85, 1.5)], [0.04, 0.035], M["wood"], segs=6))
    obs.append(tube("Ridge", [(-1.15, -0.85, 1.48), (1.15, -0.85, 1.48)], [0.035, 0.035], M["wood"], segs=6))
    bm = bmesh.new()
    rows = []
    for i in range(6):
        t = i / 5
        y = -0.85 + t * 1.8
        z = 1.48 * (1 - t) + 0.05 * t - 0.12 * math.sin(math.pi * t)  # sags in the middle
        rows.append([bm.verts.new((x * 1.2 + rnd.uniform(-0.03, 0.03), y, z + rnd.uniform(-0.02, 0.02))) for x in (-1, -0.33, 0.33, 1)])
    for i in range(5):
        for j in range(3):
            bm.faces.new((rows[i][j], rows[i][j + 1], rows[i + 1][j + 1], rows[i + 1][j]))
    tarp = new_obj("Tarp", bm, M["tarp"])
    solidify(tarp, 0.02)
    obs.append(tarp)
    obs.append(tube("Bedroll", [(-0.6, 0.35, 0.1), (0.5, 0.35, 0.1)], [0.13, 0.13], M["blanket"], segs=8))
    obs.append(box("Pack", (0.75, 0.55, 0.2), (0.35, 0.25, 0.4), M["leather"], bevel=0.04))
    for k, x in enumerate((-1.25, 1.25)):
        obs.append(tube(f"Guy{k}", [(x * 0.92, -0.85, 1.45), (x * 1.25, -1.6, 0.0)], [0.006, 0.006], M["straw"], segs=4))
    return join(obs, "tent")


def build_forge(rnd):
    M = _mats()
    obs = [tube("Stump", [(0, 0, 0), (0, 0, 0.55)], [0.32, 0.28], M["wood_dark"], segs=10)]
    # anvil: base, waist, face, horn
    obs.append(box("AnvilBase", (0, 0, 0.62), (0.4, 0.26, 0.12), M["iron"], bevel=0.02))
    obs.append(box("AnvilWaist", (0, 0, 0.72), (0.22, 0.16, 0.12), M["iron"]))
    obs.append(box("AnvilFace", (0, 0, 0.83), (0.55, 0.2, 0.12), M["iron"], bevel=0.015))
    obs.append(tube("AnvilHorn", [(0.27, 0, 0.84), (0.48, 0, 0.82)], [0.07, 0.01], M["iron"], segs=8))
    # coal basin glowing on stones
    for k in range(6):
        a = math.tau * k / 6
        obs.append(ellipsoid(f"BasinStone{k}", (-0.95 + 0.3 * math.cos(a), 0.15 + 0.3 * math.sin(a), 0.12), (0.13, 0.11, 0.12), M["rock"], 6, 4, smooth=False))
    obs.append(lathe("Basin", [(0.15, 0.2, 0.2), (0.32, 0.32, 0.32)], M["iron"], segs=12, cap_top=False))
    obs[-1].location = (-0.95, 0.15, 0)
    for k in range(9):
        obs.append(ellipsoid(f"Coal{k}", (-0.95 + rnd.uniform(-0.2, 0.2), 0.15 + rnd.uniform(-0.2, 0.2), 0.3), (0.06, 0.05, 0.04), M["coal"], 5, 4, smooth=False))
    # bellows leaning on the basin
    obs.append(ellipsoid("Bellows", (-1.35, 0.35, 0.35), (0.12, 0.28, 0.06), M["leather"], 8, 5))
    obs.append(tube("BellowsNozzle", [(-1.3, 0.08, 0.33), (-1.15, -0.05, 0.3)], [0.025, 0.015], M["brass"], segs=6))
    # tongs and a bucket
    obs.append(tube("Tongs", [(0.15, -0.05, 0.9), (-0.2, -0.18, 0.89)], [0.01, 0.01], M["iron"], segs=4))
    obs.append(lathe("Quench", [(0, 0.18, 0.18), (0.4, 0.22, 0.22)], M["wood"], segs=10, cap_top=False))
    obs[-1].location = (0.7, 0.45, 0)
    return join(obs, "forge")


def build_cave_rock(rnd):
    M = _mats()
    obs = []
    for k in range(3):
        c = (rnd.uniform(-0.6, 0.6), rnd.uniform(-0.3, 0.4), 0.9 + k * 0.6)
        r = (rnd.uniform(1.3, 1.7) - k * 0.3, rnd.uniform(1.1, 1.4) - k * 0.25, rnd.uniform(1.0, 1.3) - k * 0.2)
        rock = ellipsoid(f"Chunk{k}", c, r, M["rock"], 9, 7, smooth=False)
        for v in rock.data.vertices:
            v.co += Vector((rnd.uniform(-1, 1), rnd.uniform(-1, 1), rnd.uniform(-1, 1))) * 0.22
            v.co.z = max(v.co.z, -0.1)
        obs.append(rock)
    for k in range(3):  # stalactite-like spikes on top and rubble at the foot
        x = rnd.uniform(-1.0, 1.0)
        obs.append(tube(f"Spike{k}", [(x, 0.2, 2.2), (x + rnd.uniform(-0.2, 0.2), 0.1, 3.2 + rnd.uniform(0, 0.6))], [0.3, 0.02], M["rock"], segs=5, smooth=False))
        obs.append(ellipsoid(f"Rubble{k}", (rnd.uniform(-1.4, 1.4), rnd.uniform(-1.3, -1.0), 0.1), (0.25, 0.2, 0.15), M["rock"], 6, 4, smooth=False))
    return join(obs, "cave_rock")


BUILDERS = {
    "blacksmith": build_blacksmith, "trader": build_trader, "healer": build_healer,
    "survivor_a": build_survivor_a, "survivor_b": build_survivor_b,
    "vault_chest": build_vault_chest, "tent": build_tent, "forge": build_forge, "cave_rock": build_cave_rock,
}
