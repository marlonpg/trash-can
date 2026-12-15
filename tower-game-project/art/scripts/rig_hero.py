"""Rigs and animates the hero built by build_hero.py (run that first, in the same Blender).

Creates the armature, skins the body into one mesh "Hero" plus separate PARTS that equipment
can hide (e.g. the hood under a helmet), adds equipment SOCKETS and makes the actions
Idle, Run, Attack, Hit and Die (24 fps).

Sockets are empties parented to bones; in Godot they become BoneAttachment3D/socket_* nodes.
Equipped item models (assets/models/items/*.glb) are added as children of a socket with an
identity transform, so every item only has to follow the item conventions in common.py.
"""
import math

import bpy
from common import apply_modifiers
from mathutils import Euler, Matrix, Quaternion, Vector

FPS = 24
scene = bpy.context.scene
scene.render.fps = FPS
COL = scene.collection

# J (joints) comes from build_hero.py
BONES = {  # name: (head, tail, parent)
    "hips": ((0, 0, 0.94), (0, 0, 1.1), None),
    "spine": ((0, 0, 1.1), (0, 0, 1.3), "hips"),
    "chest": ((0, 0, 1.3), (0, 0, 1.5), "spine"),
    "head": ((0, 0.005, 1.5), (0, 0.005, 1.8), "chest"),
}
for s in "RL":
    BONES[f"upper_arm.{s}"] = (J[f"shoulder{s}"][0], J[f"elbow{s}"][0], "chest")
    BONES[f"forearm.{s}"] = (J[f"elbow{s}"][0], J[f"wrist{s}"][0], f"upper_arm.{s}")
    hand = Vector(J[f"hand{s}"][0])
    BONES[f"hand.{s}"] = (J[f"wrist{s}"][0], tuple(hand - Vector((0, 0, 0.06))), f"forearm.{s}")
    BONES[f"thigh.{s}"] = (J[f"hip{s}"][0], J[f"knee{s}"][0], "hips")
    BONES[f"shin.{s}"] = (J[f"knee{s}"][0], J[f"ankle{s}"][0], f"thigh.{s}")
    BONES[f"foot.{s}"] = (J[f"ankle{s}"][0], J[f"toe{s}"][0], f"shin.{s}")

arm_data = bpy.data.armatures.new("HeroRig")
rig = bpy.data.objects.new("HeroRig", arm_data)
COL.objects.link(rig)
bpy.context.view_layer.objects.active = rig
bpy.ops.object.mode_set(mode="EDIT")
for name, (head, tail, parent) in BONES.items():
    eb = arm_data.edit_bones.new(name)
    eb.head, eb.tail = head, tail
    eb.roll = 0.0
for name, (_h, _t, parent) in BONES.items():
    if parent:
        eb = arm_data.edit_bones[name]
        eb.parent = arm_data.edit_bones[parent]
        eb.use_connect = (Vector(eb.head) - Vector(eb.parent.tail)).length < 1e-4
bpy.ops.object.mode_set(mode="OBJECT")

# ----------------------------------------------------------------------------- skinning


def rigid(ob, bone):
    vg = ob.vertex_groups.new(name=bone)
    vg.add(range(len(ob.data.vertices)), 1.0, "REPLACE")


def by_height(ob, bands):
    """bands: [(z, bone), ...] from top to bottom; weights blend linearly between bands."""
    groups = {b: ob.vertex_groups.get(b) or ob.vertex_groups.new(name=b) for _, b in bands}
    mw = ob.matrix_world
    for v in ob.data.vertices:
        z = (mw @ v.co).z
        if z >= bands[0][0]:
            groups[bands[0][1]].add([v.index], 1.0, "REPLACE")
            continue
        if z <= bands[-1][0]:
            groups[bands[-1][1]].add([v.index], 1.0, "REPLACE")
            continue
        for (z1, b1), (z2, b2) in zip(bands, bands[1:]):
            if z2 <= z <= z1:
                t = (z1 - z) / (z1 - z2)
                groups[b1].add([v.index], 1.0 - t, "ADD")
                groups[b2].add([v.index], t, "ADD")
                break


def side(name):
    if name.endswith("R") or name.endswith("-1"):
        return "R"
    return "L"


RIGID = [  # (name prefix, bone; "{s}" = side)
    ("Head", "head"), ("Eye", "head"), ("Mask", "head"), ("Hood", "head"),
    ("Mantle", "chest"), ("Gorget", "chest"), ("ChestTrim", "chest"),
    ("PauldronLow", "upper_arm.{s}"), ("PauldronRim", "chest"), ("Pauldron", "chest"), ("Spike", "chest"),
    ("Belt", "hips"), ("Buckle", "hips"), ("Pouch", "hips"), ("Skirt", "hips"), ("Tasset", "hips"),
    ("Sleeve", "upper_arm.{s}"), ("BracerBand", "forearm.{s}"), ("Bracer", "forearm.{s}"),
    ("Glove", "hand.{s}"), ("BootCuff", "shin.{s}"), ("Boot", "shin.{s}"), ("KneeCop", "shin.{s}"),
    ("Foot", "foot.{s}"), ("HandWrap", "forearm.{s}"), ("Hand", "hand.{s}"), ("Wrap", "shin.{s}"),
]
TORSO = [(1.42, "chest"), (1.22, "spine"), (1.02, "hips")]

# Parts that stay separate meshes so equipment can hide them (Godot node name = part name):
# part -> object name prefixes joined into it. Slots hide them (game_data.gd SLOTS "hides").
PART_GROUPS = {"Hood": ("Hood",), "Sleeves": ("Sleeve",), "Hands": ("Hand",), "Feet": ("Foot", "Wrap")}

meshes = [o for o in COL.objects if o.type == "MESH"]
for ob in meshes:
    apply_modifiers(ob)
    if ob.name == "Body":
        continue
    if ob.name in ("Cuirass", "Ridge"):
        by_height(ob, TORSO)
    elif ob.name == "Cloak":
        by_height(ob, [(1.42, "chest"), (1.2, "spine"), (0.95, "hips")])
    else:
        for prefix, bone in RIGID:
            if ob.name.startswith(prefix):
                rigid(ob, bone.replace("{s}", side(ob.name)))
                break
        else:
            raise RuntimeError(f"no bone for {ob.name}")

body = bpy.data.objects["Body"]
bpy.ops.object.select_all(action="DESELECT")
body.select_set(True)
rig.select_set(True)
bpy.context.view_layer.objects.active = rig
bpy.ops.object.parent_set(type="ARMATURE_AUTO")
assert len(body.vertex_groups) > 5, "automatic weights failed"

PARTS = []
for name, prefixes in PART_GROUPS.items():
    members = [o for o in COL.objects if o.type == "MESH" and o not in PARTS and o.name.startswith(prefixes)]
    if len(members) > 1:
        bpy.ops.object.select_all(action="DESELECT")
        for o in members:
            o.select_set(True)
        bpy.context.view_layer.objects.active = members[0]
        bpy.ops.object.join()
    part = bpy.context.view_layer.objects.active if len(members) > 1 else members[0]
    part.name = name
    part.data.name = name
    part.parent = rig
    part.modifiers.new("Armature", "ARMATURE").object = rig
    PARTS.append(part)
meshes = [o for o in COL.objects if o.type == "MESH" and o not in PARTS]

bpy.ops.object.select_all(action="DESELECT")
for ob in meshes:
    if ob not in PARTS:
        ob.select_set(True)
bpy.context.view_layer.objects.active = body
bpy.ops.object.join()
hero = bpy.context.object
hero.name = "Hero"
hero.data.name = "Hero"
# merge duplicate materials left by the per-object material slots
hero.data.materials.update()

# ----------------------------------------------------------------------------- sockets
# (name, bone, world position, world rotation in degrees). The item's +Z axis points along the
# socket's +Z: for hands that is the blade direction (down and a bit forward at rest).
hand_r, hand_l = Vector(J["handR"][0]), Vector(J["handL"][0])
SOCKETS = [
    ("socket_hand_R", "hand.R", hand_r + Vector((0, -0.01, 0.0)), (160, 0, 8)),
    ("socket_hand_L", "hand.L", hand_l + Vector((0, -0.01, 0.0)), (160, 0, -8)),
    ("socket_head", "head", Vector((0, 0.0, 1.64)), (0, 0, 0)),
    ("socket_back", "chest", Vector((0, 0.2, 1.25)), (0, 0, 0)),
]
bpy.context.view_layer.update()
for name, bone, pos, rot in SOCKETS:
    empty = bpy.data.objects.new(name, None)
    empty.empty_display_type = "ARROWS"
    empty.empty_display_size = 0.08
    COL.objects.link(empty)
    empty.parent = rig
    empty.parent_type = "BONE"
    empty.parent_bone = bone
    bpy.context.view_layer.update()
    empty.matrix_world = Matrix.Translation(pos) @ Euler([math.radians(a) for a in rot]).to_matrix().to_4x4()

# ----------------------------------------------------------------------------- animation helpers

pbones = rig.pose.bones
REST_Q = {pb.name: pb.bone.matrix_local.to_quaternion() for pb in pbones}


def deg(x, y=0.0, z=0.0):
    return Euler((math.radians(x), math.radians(y), math.radians(z)), "XYZ").to_quaternion()


def set_pose(pose):
    """pose: {bone: (rx, ry, rz) degrees around ARMATURE axes, or (rot, loc)}.
    -X rotation swings a limb forward (the hero faces -Y)."""
    for pb in pbones:
        pb.rotation_mode = "QUATERNION"
        pb.rotation_quaternion = Quaternion()
        pb.location = Vector()
    for bone, value in pose.items():
        if isinstance(value[0], (tuple, list)):
            rot, loc = value
        else:
            rot, loc = value, (0, 0, 0)
        q_rest = REST_Q[bone]
        pbones[bone].rotation_quaternion = q_rest.inverted() @ deg(*rot) @ q_rest
        pbones[bone].location = q_rest.inverted() @ Vector(loc)


def make_action(name, keys, loop=True):
    """keys: [(frame, pose)]."""
    act = bpy.data.actions.new(name)
    act.use_fake_user = True
    rig.animation_data_create()
    rig.animation_data.action = act
    for frame, pose in keys:
        set_pose(pose)
        for pb in pbones:
            pb.keyframe_insert("rotation_quaternion", frame=frame, group=pb.name)
            pb.keyframe_insert("location", frame=frame, group=pb.name)
    act.frame_range = (keys[0][0], keys[-1][0])
    return act


def mirror(pose):
    """Swap .L/.R and mirror the rotations across the YZ plane."""
    out = {}
    for bone, value in pose.items():
        rot, loc = (value if isinstance(value[0], (tuple, list)) else (value, (0, 0, 0)))
        other = bone.replace(".L", ".tmp").replace(".R", ".L").replace(".tmp", ".R")
        out[other] = ((rot[0], -rot[1], -rot[2]), (-loc[0], loc[1], loc[2]))
    return out


ARMS_DOWN = {"upper_arm.L": (0, 0, 0), "upper_arm.R": (0, 0, 0)}

# Idle: breathing, guard stance, sword lowered
idle_a = {"chest": (2, 0, 0), "head": (-3, 0, 0), "forearm.R": (-25, 0, 0), "upper_arm.R": (-8, 0, 0),
          "forearm.L": (-10, 0, 0), "spine": (0, 0, 0)}
idle_b = {"chest": (-1.5, 0, 0), "head": (-1, 0, 2), "forearm.R": (-28, 0, 0), "upper_arm.R": (-10, 0, 0),
          "forearm.L": (-13, 0, 0), "hips": ((0, 0, 0), (0, 0, -0.008))}
make_action("Idle", [(0, idle_a), (24, idle_b), (48, idle_a)])

# Run: 16-frame cycle (two steps), leaning forward
contact = {
    "hips": ((6, 0, 6), (0, 0, -0.03)), "spine": (8, 0, -4), "chest": (4, 0, -6), "head": (-10, 0, 4),
    "thigh.L": (-32, 0, 0), "shin.L": (12, 0, 0), "foot.L": (14, 0, 0),
    "thigh.R": (26, 0, 0), "shin.R": (38, 0, 0), "foot.R": (-12, 0, 0),
    "upper_arm.L": (30, 0, 0), "forearm.L": (-35, 0, 0),
    "upper_arm.R": (-28, 0, 0), "forearm.R": (-22, 0, 0), "hand.R": (40, 0, 0),
}
passing = {
    "hips": ((6, 0, 0), (0, 0, 0.025)), "spine": (8, 0, 0), "chest": (4, 0, 0), "head": (-10, 0, 0),
    "thigh.L": (5, 0, 0), "shin.L": (20, 0, 0),
    "thigh.R": (-38, 0, 0), "shin.R": (85, 0, 0), "foot.R": (-10, 0, 0),
    "upper_arm.L": (0, 0, 0), "forearm.L": (-35, 0, 0),
    "upper_arm.R": (-5, 0, 0), "forearm.R": (-18, 0, 0), "hand.R": (40, 0, 0),
}
make_action("Run", [(0, contact), (4, passing), (8, mirror(contact)), (12, mirror(passing)), (16, contact)])

# Attack: overhead diagonal slash with the right hand (~0.45 s)
guard = {"chest": (0, 0, 0), "forearm.R": (-25, 0, 0), "upper_arm.R": (-8, 0, 0)}
windup = {"spine": (-4, 0, 18), "chest": (-6, 0, 18), "upper_arm.R": (-150, 0, -25), "forearm.R": (-55, 0, 0),
          "upper_arm.L": (-25, 0, 20), "forearm.L": (-40, 0, 0), "thigh.R": (12, 0, 0), "thigh.L": (-12, 0, 0),
          "shin.R": (12, 0, 0)}
slash = {"spine": (10, 0, -14), "chest": (10, 0, -16), "upper_arm.R": (-55, 0, 55), "forearm.R": (-15, 0, 0),
         "hand.R": (20, 0, 0), "upper_arm.L": (15, 0, -10), "forearm.L": (-30, 0, 0),
         "thigh.R": (14, 0, 0), "thigh.L": (-16, 0, 0), "shin.R": (14, 0, 0), "hips": ((0, 0, 0), (0, -0.04, -0.03))}
make_action("Attack", [(0, guard), (4, windup), (7, slash), (11, slash), (14, guard)], loop=False)

# Hit: flinch backwards
flinch = {"spine": (-10, 0, 4), "chest": (-12, 0, 0), "head": (-15, 0, 0), "upper_arm.L": (-20, 0, 15),
          "upper_arm.R": (-12, 0, 0), "forearm.R": (-30, 0, 0)}
make_action("Hit", [(0, idle_a), (2, flinch), (8, idle_a)], loop=False)

# Die: knees buckle, falls on his face
kneel = {"hips": ((0, 0, 0), (0, 0.05, -0.32)), "thigh.L": (-60, 0, 0), "shin.L": (110, 0, 0), "foot.L": (-40, 0, 0),
         "thigh.R": (-45, 0, 0), "shin.R": (95, 0, 0), "foot.R": (-40, 0, 0),
         "spine": (12, 0, 0), "chest": (10, 0, 0), "head": (20, 0, 0),
         "upper_arm.L": (0, 0, 12), "upper_arm.R": (-10, 0, -10), "forearm.R": (-20, 0, 0)}
fallen = {"hips": ((80, 0, 0), (0, -0.45, -0.54)), "thigh.L": (-20, 0, 6), "shin.L": (25, 0, 0),
          "thigh.R": (-35, 0, -6), "shin.R": (50, 0, 0), "spine": (6, 0, 0), "chest": (4, 0, 0),
          "head": (-15, 0, 20), "upper_arm.L": (-10, 0, 60), "upper_arm.R": (-20, 0, -70),
          "forearm.L": (-20, 0, 0), "forearm.R": (-10, 0, 0)}
make_action("Die", [(0, guard), (8, kneel), (18, fallen), (24, fallen)], loop=False)

rig.animation_data.action = bpy.data.actions["Idle"]
scene.frame_set(0)
result = {"bones": len(pbones), "hero_verts": len(hero.data.vertices),
          "groups": len(hero.vertex_groups), "actions": [a.name for a in bpy.data.actions]}
