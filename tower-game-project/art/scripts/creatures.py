"""Monsters: rigid-skinned low-poly creatures with their own armature and actions.

Every creature is built from simple parts (ellipsoids, tubes). Each part follows exactly one
bone (rigid skinning, like an action figure), which is perfect for chitin and armour.
All of them face -Y (Godot +Z) and stand on Z = 0, 1 unit = 1 m at Godot "size" 1.0.

    BUILDERS["ant"]()       Paraponera clavata (tocandira, bullet ant): actions Idle, Walk, Attack, Die
    BUILDERS["scorpion"]()  Tityus obscurus (black Amazon scorpion): Idle, Walk, Pinch, Sting, Die

Animation poses use the same convention as rig_hero.py: rotations in degrees around the
ARMATURE axes, applied in the bone's rest frame. For legs use the helpers fwd/lift/fold,
which already flip the sign for the right side.
"""
import math

import bpy
from common import ellipsoid, mat, tube
from mathutils import Euler, Quaternion, Vector

FPS = 24


# ----------------------------------------------------------------------------- rig helpers

class Creature:
    def __init__(self, name, bones, parts):
        """bones: {name: (head, tail, parent)}; parts: [(object, bone)]."""
        scene = bpy.context.scene
        scene.render.fps = FPS
        coll = scene.collection
        arm = bpy.data.armatures.new(name + "Rig")
        self.rig = bpy.data.objects.new(name + "Rig", arm)
        coll.objects.link(self.rig)
        bpy.context.view_layer.objects.active = self.rig
        bpy.ops.object.mode_set(mode="EDIT")
        for bname, (head, tail, _p) in bones.items():
            eb = arm.edit_bones.new(bname)
            eb.head, eb.tail, eb.roll = head, tail, 0.0
        for bname, (_h, _t, parent) in bones.items():
            if parent:
                arm.edit_bones[bname].parent = arm.edit_bones[parent]
        bpy.ops.object.mode_set(mode="OBJECT")

        # rigid skinning: every vertex of a part belongs 100% to its bone
        for ob, bone in parts:
            assert bone in bones, f"{ob.name}: unknown bone {bone}"
            vg = ob.vertex_groups.new(name=bone)
            vg.add(range(len(ob.data.vertices)), 1.0, "REPLACE")
        bpy.ops.object.select_all(action="DESELECT")
        for ob, _b in parts:
            ob.select_set(True)
        bpy.context.view_layer.objects.active = parts[0][0]
        bpy.ops.object.join()
        self.mesh = bpy.context.object
        self.mesh.name = name
        self.mesh.data.name = name
        self.mesh.parent = self.rig
        self.mesh.modifiers.new("Armature", "ARMATURE").object = self.rig
        self.pbones = self.rig.pose.bones
        self.rest = {pb.name: pb.bone.matrix_local.to_quaternion() for pb in self.pbones}

    def set_pose(self, pose):
        for pb in self.pbones:
            pb.rotation_mode = "QUATERNION"
            pb.rotation_quaternion = Quaternion()
            pb.location = Vector()
        for bone, value in pose.items():
            rot, loc = value if isinstance(value[0], (tuple, list)) else (value, (0, 0, 0))
            q = self.rest[bone]
            e = Euler([math.radians(a) for a in rot], "XYZ").to_quaternion()
            self.pbones[bone].rotation_quaternion = q.inverted() @ e @ q
            self.pbones[bone].location = q.inverted() @ Vector(loc)

    def action(self, name, keys):
        """keys: [(frame, pose)]."""
        act = bpy.data.actions.new(name)
        act.use_fake_user = True
        self.rig.animation_data_create()
        self.rig.animation_data.action = act
        for frame, pose in keys:
            self.set_pose(pose)
            for pb in self.pbones:
                pb.keyframe_insert("rotation_quaternion", frame=frame, group=pb.name)
                pb.keyframe_insert("location", frame=frame, group=pb.name)
        act.frame_range = (keys[0][0], keys[-1][0])
        return act

    def finish(self, idle="Idle"):
        self.rig.animation_data.action = bpy.data.actions[idle]
        bpy.context.scene.frame_set(0)
        return {"rig": self.rig, "mesh": self.mesh, "objects": [self.rig, self.mesh],
                "bones": len(self.pbones), "verts": len(self.mesh.data.vertices),
                "actions": [a.name for a in bpy.data.actions]}


def sgn(side):
    """+1 for .L (the creature's left = +X, it faces -Y), -1 for .R."""
    return 1 if side == "L" else -1


def fwd(side, deg):
    """Swing a leg forward (towards -Y) around the vertical axis."""
    return (0, 0, -sgn(side) * deg)


def lift(side, deg):
    """Raise a leg's knee (or a pincer) away from the ground."""
    return (0, -sgn(side) * deg, 0)


def fold(side, deg):
    """Fold a leg segment down and under the body."""
    return (0, sgn(side) * deg, 0)


def add(*rots):
    return tuple(sum(r[i] for r in rots) for i in range(3))


def merge(*poses):
    out = {}
    for p in poses:
        for bone, value in p.items():
            if bone in out:
                a, b = out[bone], value
                ra, la = a if isinstance(a[0], (tuple, list)) else (a, (0, 0, 0))
                rb, lb = b if isinstance(b[0], (tuple, list)) else (b, (0, 0, 0))
                out[bone] = (add(ra, rb), add(la, lb))
            else:
                out[bone] = value
    return out


def leg_parts(prefix, side, hip, knee, foot, r_hip, r_knee, r_foot, material):
    """Two-segment leg: femur (hip->knee) and tibia (knee->foot) as tapered tubes."""
    mid1 = (Vector(hip) + Vector(knee)) / 2 + Vector((0, 0, 0.02))
    mid2 = (Vector(knee) + Vector(foot)) / 2
    femur = tube(f"{prefix}Femur.{side}", [hip, mid1, knee], [r_hip, r_hip * 1.1, r_knee], material, segs=6)
    tibia = tube(f"{prefix}Tibia.{side}", [knee, mid2, foot], [r_knee, r_knee * 0.9, r_foot], material, segs=6)
    return femur, tibia


def mirror_x(p):
    return (-p[0], p[1], p[2])


def creature_mats():
    return {
        "ANT": mat("AntChitin", (0.06, 0.018, 0.01), 0.25, 0.32),
        "ANT_LEG": mat("AntLeg", (0.1, 0.035, 0.018), 0.15, 0.45),
        "ANT_GASTER": mat("AntGaster", (0.035, 0.014, 0.01), 0.3, 0.25),
        "SCORP": mat("ScorpChitin", (0.014, 0.014, 0.016), 0.35, 0.28),
        "SCORP_LEG": mat("ScorpLeg", (0.035, 0.027, 0.02), 0.2, 0.4),
        "SCORP_STING": mat("ScorpSting", (0.16, 0.035, 0.012), 0.3, 0.3),
        "MANDIBLE": mat("Mandible", (0.12, 0.05, 0.02), 0.3, 0.35),
        "EVIL_EYES": mat("EvilEyes", (0.6, 0.05, 0.02), 0.0, 0.3, emit=(1.0, 0.12, 0.03), strength=6.0),
    }


# ----------------------------------------------------------------------------- bullet ant

def build_ant():
    """Paraponera clavata: big square head, long mandibles, a clubbed gaster with a sting.
    About 1.2 m long at size 1 (the game spawns it at ~0.7)."""
    M = creature_mats()
    parts = []
    Z = 0.34  # body height
    # mesosoma (thorax): pronotum hump + propodeum
    parts.append((ellipsoid("Thorax", (0, -0.1, Z + 0.01), (0.085, 0.16, 0.085), M["ANT"], 10, 7), "body"))
    parts.append((ellipsoid("Pronotum", (0, -0.17, Z + 0.06), (0.095, 0.08, 0.06), M["ANT"], 10, 6), "body"))
    parts.append((ellipsoid("Propodeum", (0, 0.02, Z + 0.03), (0.07, 0.07, 0.07), M["ANT"], 8, 6), "body"))
    # petiole (the node between thorax and gaster)
    parts.append((ellipsoid("Petiole", (0, 0.12, Z + 0.02), (0.05, 0.045, 0.075), M["ANT"], 8, 6), "gaster"))
    # gaster: big glossy club, tilted down at the back, with the famous sting
    parts.append((ellipsoid("Gaster", (0, 0.34, Z - 0.01), (0.135, 0.2, 0.125), M["ANT_GASTER"], 12, 8), "gaster"))
    parts.append((ellipsoid("GasterBand", (0, 0.24, Z + 0.01), (0.14, 0.06, 0.13), M["ANT"], 12, 6), "gaster"))
    parts.append((tube("Sting", [(0, 0.52, Z - 0.05), (0, 0.58, Z - 0.09), (0, 0.6, Z - 0.13)],
                       [0.025, 0.014, 0.003], M["MANDIBLE"], segs=5), "gaster"))
    # head: wide and squarish, eyes glowing red, antennae
    parts.append((ellipsoid("Head", (0, -0.36, Z + 0.04), (0.12, 0.1, 0.095), M["ANT"], 12, 8), "head"))
    for s, x in (("L", 1), ("R", -1)):
        parts.append((ellipsoid(f"Eye.{s}", (0.1 * x, -0.4, Z + 0.08), (0.025, 0.03, 0.022), M["EVIL_EYES"], 6, 4), "head"))
        parts.append((tube(f"Antenna.{s}", [(0.04 * x, -0.44, Z + 0.09), (0.1 * x, -0.5, Z + 0.2),
                                             (0.17 * x, -0.62, Z + 0.22), (0.21 * x, -0.72, Z + 0.15)],
                           [0.014, 0.012, 0.01, 0.006], M["ANT_LEG"], segs=5), "head"))
        parts.append((tube(f"Mandible.{s}", [(0.06 * x, -0.43, Z - 0.02), (0.07 * x, -0.52, Z - 0.03),
                                              (0.02 * x, -0.6, Z - 0.03)],
                           [0.026, 0.02, 0.006], M["MANDIBLE"], segs=6), f"mandible.{s}"))
    # six legs: front ones reach forward, back ones backward
    LEGS = [  # (index, y at hip, knee dy, foot dy)
        (1, -0.18, -0.12, -0.3),
        (2, -0.09, 0.0, 0.02),
        (3, 0.0, 0.12, 0.34),
    ]
    bones = {
        "body": ((0, 0.05, Z), (0, -0.2, Z), None),
        "head": ((0, -0.26, Z + 0.03), (0, -0.46, Z + 0.04), "body"),
        "gaster": ((0, 0.08, Z + 0.02), (0, 0.55, Z - 0.04), "body"),
    }
    for s, x in (("L", 1), ("R", -1)):
        bones[f"mandible.{s}"] = ((0.06 * x, -0.43, Z - 0.02), (0.02 * x, -0.6, Z - 0.03), "head")
        for i, y, dk, df in LEGS:
            hip = (0.06 * x, y, Z - 0.05)
            knee = (0.3 * x, y + dk, Z + 0.1)
            foot = (0.46 * x, y + df, 0.0)
            femur, tibia = leg_parts(f"Leg{i}", s, hip, knee, foot, 0.022, 0.018, 0.008, M["ANT_LEG"])
            parts += [(femur, f"femur{i}.{s}"), (tibia, f"tibia{i}.{s}")]
            bones[f"femur{i}.{s}"] = (hip, knee, "body")
            bones[f"tibia{i}.{s}"] = (knee, foot, f"femur{i}.{s}")
    c = Creature("Ant", bones, parts)

    # --- Idle: breathing gaster, mandibles working, antennae head bob
    idle_a = {"head": (0, 0, 4), "mandible.L": (0, 0, -6), "mandible.R": (0, 0, 6), "gaster": (3, 0, 0)}
    idle_b = {"head": (-4, 0, -3), "mandible.L": (0, 0, 10), "mandible.R": (0, 0, -10), "gaster": (-3, 0, 0),
              "body": ((0, 0, 0), (0, 0, -0.008))}
    c.action("Idle", [(0, idle_a), (12, idle_b), (24, idle_a)])

    # --- Walk: alternating tripod gait (L1 R2 L3 / R1 L2 R3), 12 frames
    A = [("1", "L"), ("2", "R"), ("3", "L")]
    B = [("1", "R"), ("2", "L"), ("3", "R")]

    def tripod(swing_a, lift_a, swing_b, lift_b, bob):
        p = {"body": ((0, 0, bob * 2), (0, 0, bob * 0.01)), "head": (0, 0, -bob * 3)}
        for (i, s), sw, lf in [(l, swing_a, lift_a) for l in A] + [(l, swing_b, lift_b) for l in B]:
            p[f"femur{i}.{s}"] = add(fwd(s, sw), lift(s, lf))
            p[f"tibia{i}.{s}"] = fold(s, lf * 0.6)
        return p

    c.action("Walk", [(0, tripod(22, 0, -22, 0, 1)), (3, tripod(0, 0, 0, 22, 0)),
                      (6, tripod(-22, 0, 22, 0, -1)), (9, tripod(0, 22, 0, 0, 0)),
                      (12, tripod(22, 0, -22, 0, 1))])

    # --- Attack: rears up, mandibles wide, then bites and stabs with the gaster (14 frames)
    rest = {}
    rear = {"body": ((-16, 0, 0), (0, 0.05, 0.04)), "head": (-12, 0, 0), "gaster": (-28, 0, 0),
            "mandible.L": (0, 0, -32), "mandible.R": (0, 0, 32),
            "femur1.L": lift("L", 30), "femur1.R": lift("R", 30)}
    bite = {"body": ((10, 0, 0), (0, -0.14, -0.02)), "head": (14, 0, 0), "gaster": (-55, 0, 0),
            "mandible.L": (0, 0, 10), "mandible.R": (0, 0, -10),
            "femur1.L": fwd("L", 25), "femur1.R": fwd("R", 25)}
    c.action("Attack", [(0, rest), (6, rear), (9, bite), (11, bite), (16, rest)])

    # --- Die: rolls onto its back, legs curl up
    curl = {}
    for i in "123":
        for s in "LR":
            curl[f"femur{i}.{s}"] = fold(s, 55)
            curl[f"tibia{i}.{s}"] = fold(s, 70)
    twitch = merge({"body": ((0, 25, 0), (0, 0, 0.05)), "head": (15, 0, 0),
                    "mandible.L": (0, 0, -30), "mandible.R": (0, 0, 30)},
                   {k: v for k, v in curl.items() if k.endswith(".L")})
    dead = merge({"body": ((0, 170, 0), (0, 0, -0.13)), "head": (20, 0, 10), "gaster": (15, 0, 0)}, curl)
    c.action("Die", [(0, rest), (5, twitch), (12, dead), (24, dead)])
    return c.finish()


# ----------------------------------------------------------------------------- black scorpion

def build_scorpion():
    """Tityus obscurus: slender, glossy black, thin pincers and a long tail curled over the back.
    About 2 m from pincers to sting at size 1 (the floor 1 elite spawns it at ~1.3)."""
    M = creature_mats()
    parts = []
    Z = 0.3
    # prosoma (head plate) + mesosoma (5 back plates)
    parts.append((ellipsoid("Prosoma", (0, -0.3, Z), (0.2, 0.22, 0.085), M["SCORP"], 12, 7), "body"))
    for k in range(5):
        y = -0.08 + k * 0.13
        w = 0.21 - k * 0.012
        parts.append((ellipsoid(f"Tergite{k}", (0, y, Z + 0.01), (w, 0.09, 0.09), M["SCORP"], 12, 6), "body"))
    for x in (1, -1):
        s = "L" if x > 0 else "R"
        parts.append((ellipsoid(f"MedianEye.{s}", (0.035 * x, -0.4, Z + 0.075), (0.022, 0.022, 0.018), M["EVIL_EYES"], 6, 4), "body"))
        parts.append((ellipsoid(f"SideEye.{s}", (0.15 * x, -0.47, Z + 0.035), (0.014, 0.014, 0.012), M["EVIL_EYES"], 5, 4), "body"))
    # metasoma: 5 tail segments curling up and forward, then the telson (venom bulb + sting)
    TAIL = [(0, 0.55, Z + 0.03), (0, 0.77, Z + 0.14), (0, 0.9, Z + 0.34), (0, 0.92, Z + 0.58),
            (0, 0.84, Z + 0.8), (0, 0.67, Z + 0.93)]
    bones = {"body": ((0, 0.1, Z), (0, -0.2, Z), None)}
    for k in range(5):
        a, b = Vector(TAIL[k]), Vector(TAIL[k + 1])
        r = 0.075 - k * 0.006
        parts.append((tube(f"Tail{k}", [a, (a + b) / 2, b], [r * 0.85, r, r * 0.85], M["SCORP"], segs=8), f"tail{k + 1}"))
        bones[f"tail{k + 1}"] = (TAIL[k], TAIL[k + 1], "body" if k == 0 else f"tail{k}")
    t0 = Vector(TAIL[5])
    parts.append((ellipsoid("Telson", t0 + Vector((0, -0.09, -0.01)), (0.07, 0.11, 0.07), M["SCORP_STING"], 10, 6), "sting"))
    parts.append((tube("Aculeus", [t0 + Vector((0, -0.17, -0.01)), t0 + Vector((0, -0.25, -0.06)),
                                   t0 + Vector((0, -0.27, -0.14))], [0.03, 0.018, 0.003], M["SCORP_STING"], segs=6), "sting"))
    bones["sting"] = (TAIL[5], tuple(t0 + Vector((0, -0.27, -0.14))), "tail5")
    # pedipalps: humerus, patella, then the hand (chela) with a fixed and a movable finger
    for s, x in (("L", 1), ("R", -1)):
        sh = (0.13 * x, -0.47, Z)
        el = (0.36 * x, -0.58, Z + 0.06)
        wr = (0.34 * x, -0.86, Z + 0.04)
        tip = (0.27 * x, -1.16, Z + 0.02)
        hinge = (0.3 * x, -0.99, Z + 0.04)
        parts.append((tube(f"Humerus.{s}", [sh, el], [0.035, 0.03], M["SCORP"], segs=6), f"palp1.{s}"))
        parts.append((tube(f"Patella.{s}", [el, wr], [0.032, 0.036], M["SCORP"], segs=6), f"palp2.{s}"))
        parts.append((ellipsoid(f"Chela.{s}", (0.33 * x, -0.93, Z + 0.04), (0.06, 0.1, 0.05), M["SCORP"], 8, 6), f"hand.{s}"))
        parts.append((tube(f"FixedFinger.{s}", [hinge, (0.31 * x, -1.08, Z + 0.03), tip],
                           [0.025, 0.018, 0.005], M["SCORP"], segs=5), f"hand.{s}"))
        parts.append((tube(f"MovableFinger.{s}", [(0.27 * x, -0.99, Z + 0.04), (0.23 * x, -1.08, Z + 0.03),
                                                  (0.24 * x, -1.15, Z + 0.02)],
                           [0.022, 0.016, 0.004], M["SCORP"], segs=5), f"claw.{s}"))
        bones[f"palp1.{s}"] = (sh, el, "body")
        bones[f"palp2.{s}"] = (el, wr, f"palp1.{s}")
        bones[f"hand.{s}"] = (wr, tip, f"palp2.{s}")
        bones[f"claw.{s}"] = ((0.27 * x, -0.99, Z + 0.04), (0.24 * x, -1.15, Z + 0.02), f"hand.{s}")
        # 4 pairs of walking legs
        for i, y, dk, df in ((1, -0.34, -0.1, -0.22), (2, -0.24, -0.03, -0.06), (3, -0.13, 0.05, 0.12), (4, -0.02, 0.13, 0.3)):
            hip = (0.15 * x, y, Z - 0.04)
            knee = (0.42 * x, y + dk, Z + 0.12)
            foot = (0.6 * x, y + df, 0.0)
            femur, tibia = leg_parts(f"Leg{i}", s, hip, knee, foot, 0.024, 0.02, 0.008, M["SCORP_LEG"])
            parts += [(femur, f"femur{i}.{s}"), (tibia, f"tibia{i}.{s}")]
            bones[f"femur{i}.{s}"] = (hip, knee, "body")
            bones[f"tibia{i}.{s}"] = (knee, foot, f"femur{i}.{s}")
    c = Creature("Scorpion", bones, parts)

    def claws(open_deg):
        return {"claw.L": (0, 0, -open_deg), "claw.R": (0, 0, open_deg)}

    # --- Idle: the tail sways, pincers open and close
    idle_a = merge({"tail1": (-3, 0, 4), "tail3": (3, 0, 0), "sting": (-5, 0, 0),
                    "palp1.L": (0, 0, 4), "palp1.R": (0, 0, -4)}, claws(5))
    idle_b = merge({"tail1": (3, 0, -4), "tail3": (-2, 0, 0), "sting": (5, 0, 0),
                    "palp1.L": (0, 0, -3), "palp1.R": (0, 0, 3), "body": ((0, 0, 0), (0, 0, -0.01))}, claws(25))
    c.action("Idle", [(0, idle_a), (18, idle_b), (36, idle_a)])

    # --- Walk: alternating tetrapod gait (L1 R2 L3 R4 / R1 L2 R3 L4), 16 frames
    A = [("1", "L"), ("2", "R"), ("3", "L"), ("4", "R")]
    B = [("1", "R"), ("2", "L"), ("3", "R"), ("4", "L")]

    def gait(swing_a, lift_a, swing_b, lift_b, sway):
        p = {"body": (0, 0, sway * 2), "tail1": (0, 0, -sway * 4), "tail2": (0, 0, -sway * 2)}
        for (i, s), sw, lf in [(l, swing_a, lift_a) for l in A] + [(l, swing_b, lift_b) for l in B]:
            p[f"femur{i}.{s}"] = add(fwd(s, sw), lift(s, lf))
            p[f"tibia{i}.{s}"] = fold(s, lf * 0.5)
        return p

    c.action("Walk", [(0, gait(16, 0, -16, 0, 1)), (4, gait(0, 0, 0, 20, 0)),
                      (8, gait(-16, 0, 16, 0, -1)), (12, gait(0, 20, 0, 0, 0)),
                      (16, gait(16, 0, -16, 0, 1))])

    # --- Pinch: pincers spread wide, then snap shut in front of it (14 frames)
    spread = merge({"palp1.L": (0, -10, -25), "palp1.R": (0, 10, 25), "palp2.L": (0, 0, 15), "palp2.R": (0, 0, -15),
                    "body": ((-6, 0, 0), (0, 0.06, 0.02))}, claws(40))
    snap = merge({"palp1.L": (0, 0, 22), "palp1.R": (0, 0, -22), "palp2.L": (0, 0, -12), "palp2.R": (0, 0, 12),
                  "body": ((4, 0, 0), (0, -0.16, 0))}, claws(-4))
    c.action("Pinch", [(0, {}), (6, spread), (9, snap), (11, snap), (16, {})])

    # --- Sting: tail cocks back, then whips over the head and stabs the ground in front
    cock = merge({"tail1": (-18, 0, 0), "tail2": (-10, 0, 0), "tail3": (-6, 0, 0), "sting": (-20, 0, 0),
                  "body": ((-5, 0, 0), (0, 0.04, 0.02))}, claws(20))
    stab = {"tail1": (58, 0, 0), "tail2": (22, 0, 0), "tail3": (-12, 0, 0), "tail4": (-20, 0, 0), "sting": (10, 0, 0),
            "body": ((8, 0, 0), (0, -0.22, -0.03))}
    c.action("Sting", [(0, {}), (8, cock), (11, stab), (14, stab), (20, {})])

    # --- Die: legs buckle, belly hits the ground, the tail falls back flat
    buckle = {}
    for i in "1234":
        for s in "LR":
            buckle[f"femur{i}.{s}"] = lift(s, -25)
            buckle[f"tibia{i}.{s}"] = fold(s, -20)
    slump = merge({"body": ((0, 8, 0), (0, 0, -0.1)), "tail1": (-25, 0, 0), "tail2": (-10, 0, 0)}, buckle)
    dead = merge({"body": ((3, 6, 0), (0, 0, -0.2)), "tail1": (-62, 0, 0), "tail2": (-15, 0, 0), "tail3": (-8, 0, 0),
                  "tail4": (-5, 0, 0), "palp1.L": (0, 25, 0), "palp1.R": (0, -25, 0)}, buckle)
    c.action("Die", [(0, {}), (6, slump), (14, dead), (24, dead)])
    return c.finish()


BUILDERS = {"ant": build_ant, "scorpion": build_scorpion}
