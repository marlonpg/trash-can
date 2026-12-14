"""Curupira, guardian of the jungle (floor 5 boss), after the user's concept art:
an emaciated, hunched forest spirit with cracked bark-brown skin and visible ribs, burning red
hair, glowing ember eyes, long pointed ears, tattered burlap rags, a belt of hanging bones and a
gnarled staff hung with bone charms. Folklore: his FEET POINT BACKWARDS (toes behind him).

About 1.9 m tall hunched (hair included) at size 1; the game spawns him at ~1.4.
Faces -Y, stands on Z = 0. Rigid skinning (creatures.Creature); the knobby joints are on purpose.
Actions: Idle, Walk, Attack (claw swipe), Dash (Rastro Invertido lunge), Whistle (Assobio da Mata),
Summon (Chamado da Floresta: staff raised), Die. The game adds the fire (light + embers) on the
"hair" bone.
"""
import math
import random

from common import ellipsoid, mat, prism, tube
from creatures import Creature, merge
from mathutils import Vector


def _mats():
    return {
        "skin": mat("CuruSkin", (0.085, 0.05, 0.033), 0.05, 0.5),
        "skin_dark": mat("CuruSkinDark", (0.035, 0.02, 0.014), 0.0, 0.6),
        "burlap": mat("CuruBurlap", (0.1, 0.08, 0.045), 0.0, 0.95),
        "burlap_dark": mat("CuruBurlapDark", (0.05, 0.04, 0.025), 0.0, 0.95),
        "bone": mat("CuruBone", (0.36, 0.3, 0.2), 0.0, 0.6),
        "wood": mat("CuruWood", (0.06, 0.04, 0.022), 0.0, 0.85),
        "cord": mat("CuruCord", (0.08, 0.06, 0.035), 0.0, 0.9),
        "nail": mat("CuruNail", (0.02, 0.015, 0.012), 0.2, 0.4),
        "hair": mat("CuruHair", (0.35, 0.03, 0.01), 0.0, 0.6, emit=(0.7, 0.06, 0.01), strength=1.5),
        "hair_hot": mat("CuruHairHot", (0.6, 0.1, 0.02), 0.0, 0.5, emit=(1.0, 0.2, 0.02), strength=2.5),
        "flame": mat("CuruFlame", (0.9, 0.22, 0.03), 0.0, 0.5, emit=(1.0, 0.28, 0.03), strength=3.5),
        "flame_core": mat("CuruFlameCore", (1.0, 0.5, 0.08), 0.0, 0.5, emit=(1.0, 0.5, 0.08), strength=4.5),
        "eye": mat("CuruEye", (1.0, 0.45, 0.05), 0.0, 0.3, emit=(1.0, 0.5, 0.08), strength=10.0),
        "mouth": mat("CuruMouth", (0.02, 0.005, 0.004), 0.0, 0.6),
        "bead": mat("CuruBead", (0.25, 0.08, 0.02), 0.2, 0.4),
        "amber": mat("CuruAmber", (0.8, 0.35, 0.05), 0.0, 0.3, emit=(1.0, 0.45, 0.08), strength=4.0),
    }


def ring_points(center, radii, z, a0, a1, n, out=1.0):
    """Points around a vertical ellipsoid at height z, angle 0 = front (-Y), positive = left (+X)."""
    cx, cy, cz = center
    rx, ry, rz = radii
    s = math.sqrt(max(0.0, 1.0 - ((z - cz) / rz) ** 2)) * out
    return [Vector((cx + rx * s * math.sin(a), cy - ry * s * math.cos(a), z))
            for a in (a0 + (a1 - a0) * i / (n - 1) for i in range(n))]


def rag(name, top, width, length, angle, tilt, material, rnd):
    """A torn strip of cloth hanging from `top`, facing outwards at `angle` (0 = front)."""
    w = width / 2
    j = [rnd.uniform(0.0, 0.18) * length for _ in range(4)]
    outline = [(-w, 0.0), (w, 0.0), (w * 0.95, -length + j[0]), (w * 0.4, -length - 0.05 * length),
               (w * 0.05, -length + j[1]), (-w * 0.35, -length + j[2] - 0.08 * length), (-w * 0.9, -length + j[3])]
    ob = prism(name, outline, 0.012, material)
    # prism lies in XZ (faces Y); turn it to face outwards around the body and tilt it out
    ob.rotation_euler = (tilt, 0, -angle)
    ob.location = top
    return ob


def build_curupira():
    M = _mats()
    rnd = random.Random(7)
    parts = []
    # ------------------------------------------------------------------ torso (hunched forward)
    HIP = Vector((0, 0.02, 0.82))
    belly_c, belly_r = (0, -0.04, 0.96), (0.115, 0.095, 0.13)
    ribs_c, ribs_r = (0, -0.13, 1.17), (0.155, 0.125, 0.17)
    parts.append((ellipsoid("Pelvis", (0, 0.02, 0.84), (0.13, 0.1, 0.09), M["skin"], 10, 7), "hips"))
    parts.append((ellipsoid("Belly", belly_c, belly_r, M["skin"], 10, 7), "chest"))
    parts.append((ellipsoid("Ribcage", ribs_c, ribs_r, M["skin"], 12, 9), "chest"))
    for k in range(5):  # ribs standing out of the starved chest
        z = 1.06 + k * 0.05
        pts = ring_points(ribs_c, ribs_r, z, -1.9, 1.9, 9, 1.03)
        parts.append((tube(f"Rib{k}", pts, [0.011] * len(pts), M["skin"], segs=5), "chest"))
    for k in range(7):  # spine knobs along the bent back
        p = Vector((0, 0.07 - k * 0.035, 0.9 + k * 0.065))
        parts.append((ellipsoid(f"Vertebra{k}", tuple(p + Vector((0, 0.06, 0))), (0.025, 0.022, 0.02), M["skin"], 6, 4), "chest"))
    for s, x in (("L", 1), ("R", -1)):  # bony shoulders and collarbones
        parts.append((ellipsoid(f"Shoulder.{s}", (0.19 * x, -0.2, 1.3), (0.06, 0.06, 0.055), M["skin"], 8, 6), "chest"))
        parts.append((tube(f"Clavicle.{s}", [(0.02 * x, -0.27, 1.3), (0.18 * x, -0.23, 1.32)], [0.014, 0.012], M["skin"], segs=5), "chest"))
    # ------------------------------------------------------------------ neck + head
    H = Vector((0, -0.42, 1.47))
    parts.append((tube("Neck", [(0, -0.22, 1.3), (0, -0.33, 1.4), (0, -0.38, 1.44)], [0.045, 0.04, 0.042], M["skin"], segs=7), "neck"))
    parts.append((tube("NeckTendon", [(0.025, -0.25, 1.31), (0.02, -0.38, 1.41)], [0.012, 0.01], M["skin"], segs=4), "neck"))
    parts.append((ellipsoid("Skull", tuple(H + Vector((0, 0.01, 0.03))), (0.085, 0.1, 0.11), M["skin"], 12, 8), "head"))
    parts.append((ellipsoid("Brow", tuple(H + Vector((0, -0.075, 0.055))), (0.075, 0.03, 0.025), M["skin"], 8, 5), "head"))
    parts.append((ellipsoid("Jaw", tuple(H + Vector((0, -0.05, -0.065))), (0.055, 0.06, 0.04), M["skin"], 8, 6), "head"))
    parts.append((ellipsoid("Mouth", tuple(H + Vector((0, -0.095, -0.05))), (0.032, 0.008, 0.008), M["mouth"], 6, 3), "head"))
    parts.append((tube("Nose", [H + Vector((0, -0.095, 0.035)), H + Vector((0, -0.125, -0.005)), H + Vector((0, -0.115, -0.02))],
                       [0.014, 0.016, 0.01], M["skin"], segs=5), "head"))
    for s, x in (("L", 1), ("R", -1)):
        parts.append((ellipsoid(f"Socket.{s}", tuple(H + Vector((0.035 * x, -0.085, 0.025))), (0.024, 0.012, 0.016), M["skin_dark"], 6, 4), "head"))
        parts.append((ellipsoid(f"Eye.{s}", tuple(H + Vector((0.035 * x, -0.092, 0.025))), (0.013, 0.008, 0.01), M["eye"], 6, 4), "head"))
        parts.append((ellipsoid(f"Cheek.{s}", tuple(H + Vector((0.055 * x, -0.06, -0.01))), (0.022, 0.03, 0.02), M["skin"], 6, 4), "head"))
        # long pointed ears sweeping back
        parts.append((tube(f"Ear.{s}", [H + Vector((0.08 * x, -0.01, 0.02)), H + Vector((0.13 * x, 0.04, 0.06)),
                                        H + Vector((0.19 * x, 0.08, 0.1))], [0.028, 0.016, 0.003], M["skin"], segs=5), "head"))
    # necklace of seeds with an amber pendant
    beads = ring_points((0, -0.24, 1.28), (0.1, 0.085, 0.3), 1.27, -1.6, 1.6, 9, 1.0)
    for k, b in enumerate(beads):
        parts.append((ellipsoid(f"Bead{k}", tuple(b + Vector((0, 0, -0.03 * math.cos((k - 4) / 4 * 1.5)))), (0.014,) * 3, M["bead"], 5, 4), "chest"))
    parts.append((ellipsoid("Pendant", (0.0, -0.35, 1.18), (0.022, 0.016, 0.028), M["amber"], 6, 5), "chest"))
    # ------------------------------------------------------------------ burning hair
    for k in range(40):  # wild strands flowing back and up from the scalp
        a = rnd.uniform(-2.4, 2.4)
        root = H + Vector((0.075 * math.sin(a), 0.03 + 0.05 * math.cos(a) * 0.3 + 0.03, 0.09 + 0.02 * math.cos(a)))
        length = rnd.uniform(0.3, 0.55)
        side = math.sin(a)
        pts = [root]
        for j in range(1, 4):
            t = j / 3
            pts.append(root + Vector((side * 0.12 * t + rnd.uniform(-0.03, 0.03), length * t * 0.8,
                                      length * (0.55 * t - 0.25 * t * t) + rnd.uniform(-0.02, 0.03))))
        parts.append((tube(f"Hair{k}", pts, [0.024, 0.02, 0.012, 0.002], M["hair"] if k % 4 else M["hair_hot"], segs=5), "hair"))
    for k in range(9):  # flames licking up from the crown
        a = (k - 4) * 0.32
        root = H + Vector((0.06 * math.sin(a), 0.04 + abs(a) * 0.02, 0.1))
        h = rnd.uniform(0.18, 0.34)
        pts = [root, root + Vector((math.sin(a) * 0.05, 0.05, h * 0.5)), root + Vector((math.sin(a) * 0.04 + 0.02, 0.1, h))]
        parts.append((tube(f"Flame{k}", pts, [0.035, 0.025, 0.002], M["flame"] if k % 3 else M["flame_core"], segs=5), "hair"))
    # ------------------------------------------------------------------ rags: shoulder wrap, cloak, loincloth
    parts.append((ellipsoid("Wrap", (0, -0.12, 1.3), (0.22, 0.17, 0.07), M["burlap"], 10, 6, z_min=-0.3), "chest"))
    for k in range(11):  # tattered cloak hanging off the back and shoulders
        ang = math.pi * (0.45 + 1.1 * k / 10)  # from the left shoulder around the back to the right
        top = Vector((0.2 * math.sin(ang), -0.13 - 0.15 * math.cos(ang), 1.3))
        L = rnd.uniform(0.45, 0.75) * (1.15 if abs(math.cos(ang)) > 0.6 else 1.0)
        parts.append((rag(f"Cloak{k}", top, rnd.uniform(0.09, 0.14), L, ang, -0.25, M["burlap"] if k % 2 else M["burlap_dark"], rnd), "cape"))
    parts.append((tube("Cord", ring_points((0, 0.0, 0.85), (0.135, 0.11, 0.3), 0.86, -3.14, 3.14, 13, 1.02),
                       [0.012] * 13, M["cord"], segs=5), "hips"))
    for k in range(9):  # loincloth strips
        ang = 2 * math.pi * k / 9
        top = Vector((0.13 * math.sin(ang), 0.0 - 0.11 * math.cos(ang), 0.86))
        parts.append((rag(f"Loin{k}", top, 0.1, rnd.uniform(0.22, 0.34), ang, -0.15, M["burlap_dark"] if k % 2 else M["burlap"], rnd), "loin"))
    for k in range(6):  # bones dangling from the belt
        ang = -1.2 + k * 0.5
        top = Vector((0.15 * math.sin(ang), -0.12 * math.cos(ang), 0.84))
        bot = top + Vector((0.01 * math.sin(ang), -0.01, -rnd.uniform(0.14, 0.22)))
        parts.append((tube(f"BeltBone{k}", [top, bot], [0.012, 0.012], M["bone"], segs=5), "loin"))
        parts.append((ellipsoid(f"BeltKnob{k}", tuple(bot), (0.02, 0.016, 0.018), M["bone"], 5, 4), "loin"))
    # ------------------------------------------------------------------ arms (long, knobby, clawed)
    bones = {
        "hips": (tuple(HIP), (0, 0.02, 0.95), None),
        "chest": ((0, 0.02, 0.9), (0, -0.22, 1.3), "hips"),
        "neck": ((0, -0.22, 1.3), (0, -0.38, 1.44), "chest"),
        "head": ((0, -0.38, 1.44), (0, -0.55, 1.47), "neck"),
        "hair": (tuple(H + Vector((0, 0.03, 0.1))), tuple(H + Vector((0, 0.25, 0.35))), "head"),
        "cape": ((0, -0.13, 1.3), (0, 0.1, 0.7), "chest"),
        "loin": ((0, 0.0, 0.86), (0, -0.02, 0.6), "hips"),
    }
    ARMS = {
        # the left (free) arm hangs low, claws almost on the ground; the right one grips the staff
        "L": ((0.21, -0.21, 1.3), (0.3, -0.3, 0.92), (0.31, -0.41, 0.52), (0.32, -0.5, 0.33)),
        "R": ((-0.21, -0.21, 1.3), (-0.33, -0.26, 1.02), (-0.36, -0.46, 1.17), (-0.37, -0.55, 1.18)),
    }
    for s, (sh, el, wr, tip) in ARMS.items():
        sh, el, wr, tip = Vector(sh), Vector(el), Vector(wr), Vector(tip)
        parts.append((tube(f"UpperArm.{s}", [sh, sh.lerp(el, 0.5), el], [0.042, 0.034, 0.03], M["skin"], segs=7), f"upperarm.{s}"))
        parts.append((ellipsoid(f"Elbow.{s}", tuple(el), (0.038,) * 3, M["skin"], 6, 5), f"upperarm.{s}"))
        parts.append((tube(f"Forearm.{s}", [el, el.lerp(wr, 0.5), wr], [0.032, 0.03, 0.024], M["skin"], segs=7), f"forearm.{s}"))
        parts.append((ellipsoid(f"Wrist.{s}", tuple(wr), (0.03, 0.03, 0.028), M["skin"], 6, 4), f"forearm.{s}"))
        d = (tip - wr).normalized()
        palm = wr + d * 0.05
        parts.append((ellipsoid(f"Palm.{s}", tuple(palm), (0.04, 0.045, 0.03), M["skin"], 7, 5), f"hand.{s}"))
        side = Vector((1, 0, 0))
        for f in range(4):
            off = side * (f - 1.5) * 0.022
            if s == "R":  # fingers curled around the staff
                a = palm + off + d * 0.03
                pts = [a, a + d * 0.04 + Vector((0.03, 0, 0)), a + Vector((0.05, 0.02, -0.01)), a + Vector((0.035, 0.05, -0.01))]
            else:  # long spread fingers reaching for the ground
                spread = Vector(((f - 1.5) * 0.025, -0.01, 0))
                a = palm + off + d * 0.03
                pts = [a, a + d * 0.07 + spread, a + d * 0.13 + spread * 1.8 + Vector((0, 0, -0.03)), a + d * 0.17 + spread * 2.2 + Vector((0, 0, -0.06))]
            parts.append((tube(f"Finger{f}.{s}", pts, [0.012, 0.011, 0.009, 0.006], M["skin"], segs=5), f"hand.{s}"))
            parts.append((tube(f"Claw{f}.{s}", [pts[-1], pts[-1] + (pts[-1] - pts[-2]).normalized() * 0.035], [0.006, 0.001], M["nail"], segs=4), f"hand.{s}"))
        bones[f"upperarm.{s}"] = (tuple(sh), tuple(el), "chest")
        bones[f"forearm.{s}"] = (tuple(el), tuple(wr), f"upperarm.{s}")
        bones[f"hand.{s}"] = (tuple(wr), tuple(tip), f"forearm.{s}")
    # ------------------------------------------------------------------ gnarled staff in the right hand
    grip = Vector((-0.37, -0.55, 1.18))
    pts = []
    for k in range(9):
        z = -0.02 + k * 0.24
        pts.append(Vector((grip.x + rnd.uniform(-0.025, 0.025) + 0.02 * math.sin(k * 1.3), grip.y + rnd.uniform(-0.02, 0.02), z)))
    radii = [0.03 - 0.0015 * k for k in range(9)]
    parts.append((tube("Staff", pts, radii, M["wood"], segs=7), "staff"))
    for k in (2, 4, 6, 7):
        parts.append((ellipsoid(f"Knot{k}", tuple(pts[k]), (0.04, 0.038, 0.05), M["wood"], 7, 5), "staff"))
    top = pts[-1]
    for k, (dx, dy, h) in enumerate(((0.08, 0.02, 0.22), (-0.06, 0.05, 0.18), (0.02, -0.07, 0.26))):  # twisted fork
        parts.append((tube(f"Twig{k}", [top, top + Vector((dx * 0.5, dy * 0.5, h * 0.6)), top + Vector((dx, dy, h))], [0.02, 0.013, 0.004], M["wood"], segs=5), "staff"))
    for k in range(5):  # bone charms tied with cord under the fork
        a = k * 2 * math.pi / 5
        knot = top + Vector((0.035 * math.cos(a), 0.035 * math.sin(a), -0.12 - 0.03 * (k % 2)))
        hang = knot + Vector((0.05 * math.cos(a), 0.05 * math.sin(a), -0.12))
        parts.append((tube(f"Charm{k}Cord", [knot, hang], [0.004, 0.004], M["cord"], segs=4), "staff"))
        parts.append((tube(f"Charm{k}", [hang, hang + Vector((0, 0, -0.09))], [0.011, 0.009], M["bone"], segs=5), "staff"))
        parts.append((ellipsoid(f"Charm{k}Knob", tuple(hang + Vector((0, 0, -0.095))), (0.016,) * 3, M["bone"], 5, 4), "staff"))
    bones["staff"] = (tuple(grip), tuple(grip + Vector((0, 0, 0.6))), "hand.R")
    # ------------------------------------------------------------------ legs with BACKWARDS feet
    for s, x in (("L", 1), ("R", -1)):
        hip = Vector((0.095 * x, 0.02, 0.8))
        knee = Vector((0.13 * x, -0.14, 0.46))
        ankle = Vector((0.12 * x, 0.0, 0.085))
        toes = Vector((0.13 * x, 0.24, 0.02))  # PÉS VIRADOS PARA TRÁS: toes BEHIND him (+Y)
        parts.append((tube(f"Thigh.{s}", [hip, hip.lerp(knee, 0.5), knee], [0.065, 0.052, 0.042], M["skin"], segs=7), f"thigh.{s}"))
        parts.append((ellipsoid(f"Knee.{s}", tuple(knee), (0.045, 0.045, 0.045), M["skin"], 7, 5), f"thigh.{s}"))
        parts.append((tube(f"Shin.{s}", [knee, knee.lerp(ankle, 0.5), ankle], [0.042, 0.034, 0.03], M["skin"], segs=7), f"shin.{s}"))
        # the heel sticks out IN FRONT, the long foot and toes run backwards
        parts.append((ellipsoid(f"Heel.{s}", tuple(ankle + Vector((0, -0.06, -0.045))), (0.042, 0.06, 0.04), M["skin"], 7, 5), f"foot.{s}"))
        parts.append((ellipsoid(f"Foot.{s}", tuple(ankle.lerp(toes, 0.5) + Vector((0, 0, -0.035))), (0.058, 0.14, 0.036), M["skin"], 8, 5), f"foot.{s}"))
        for t in range(4):
            tx = (t - 1.5) * 0.022
            base = toes + Vector((tx * x, -0.02, 0.0))
            tip = base + Vector((tx * 0.4 * x, 0.1, -0.01))
            parts.append((tube(f"Toe{t}.{s}", [base, tip], [0.017, 0.011], M["skin"], segs=5), f"foot.{s}"))
            parts.append((tube(f"ToeNail{t}.{s}", [tip, tip + Vector((tx * 0.1 * x, 0.035, -0.012))], [0.009, 0.001], M["nail"], segs=4), f"foot.{s}"))
        bones[f"thigh.{s}"] = (tuple(hip), tuple(knee), "hips")
        bones[f"shin.{s}"] = (tuple(knee), tuple(ankle), f"thigh.{s}")
        bones[f"foot.{s}"] = (tuple(ankle), tuple(toes), f"shin.{s}")
    c = Creature("Curupira", bones, parts)
    _actions(c)
    return c.finish()


def _actions(c):
    def flicker(f):
        """The burning hair never stops moving."""
        return {"hair": (6 * math.sin(f * 1.7), 4 * math.sin(f * 2.3), 8 * math.sin(f * 1.1))}

    # Idle: heavy breathing in a crouch, head twitching, rags stirring, claws flexing
    keys = []
    for f in range(0, 49, 4):
        ph = f / 48 * 2 * math.pi
        keys.append((f, merge(flicker(f), {
            "chest": (3 * math.sin(ph), 0, 0), "neck": (-2 * math.sin(ph), 0, 0),
            "head": (0, 4 * math.sin(ph * 2), 8 * math.sin(ph) if f < 24 else -6 * math.sin(ph)),
            "cape": (4 * math.sin(ph + 1), 0, 2 * math.sin(ph * 2)), "loin": (3 * math.sin(ph + 2), 0, 0),
            "upperarm.L": (4 * math.sin(ph), 0, 0), "hand.L": (6 * math.sin(ph * 2), 0, 0),
            "hips": ((0, 0, 0), (0, 0, 0.01 * math.sin(ph))),
        })))
    c.action("Idle", keys)

    # Walk: a creeping, loping gait, the staff planted ahead, the free arm swinging low
    keys = []
    for f in range(0, 17, 2):
        ph = f / 16 * 2 * math.pi
        sw = 28 * math.sin(ph)
        keys.append((f, merge(flicker(f), {
            "thigh.L": (-sw, 0, 0), "thigh.R": (sw, 0, 0),
            "shin.L": (max(0.0, 40 * math.cos(ph)), 0, 0), "shin.R": (max(0.0, -40 * math.cos(ph)), 0, 0),
            "foot.L": (-10 * math.sin(ph), 0, 0), "foot.R": (10 * math.sin(ph), 0, 0),
            "hips": ((0, 0, 4 * math.sin(ph)), (0, 0, 0.025 * abs(math.cos(ph)))),
            "chest": (6, 0, -5 * math.sin(ph)), "head": (-6, 0, 4 * math.sin(ph)),
            "upperarm.L": (sw * 0.8, 0, 0), "forearm.L": (-10, 0, 0),
            "upperarm.R": (-sw * 0.4 - 8, 0, 0), "cape": (10 + 5 * math.sin(ph * 2), 0, 0), "loin": (8, 0, 0),
        })))
    c.action("Walk", keys)

    # Attack: the free claw winds back, then rakes across in front of him
    wind = {"chest": (-8, 0, 25), "upperarm.L": (40, -30, 0), "forearm.L": (-30, 0, 0), "hand.L": (-20, 0, 0),
            "head": (0, 0, -15), "hips": ((0, 0, 10), (0, 0.04, 0))}
    rake = {"chest": (12, 0, -30), "upperarm.L": (-75, 10, -35), "forearm.L": (-5, 0, 0), "hand.L": (15, 0, 0),
            "head": (8, 0, 10), "hips": ((0, 0, -10), (0, -0.12, -0.02)), "thigh.L": (-25, 0, 0), "shin.L": (25, 0, 0)}
    c.action("Attack", [(0, flicker(0)), (7, merge(flicker(7), wind)), (10, merge(flicker(10), rake)),
                        (13, merge(flicker(13), rake)), (18, flicker(18))])

    # Dash (Rastro Invertido): drops low like a beast, both arms back, ready to bolt
    crouch = {"hips": ((0, 0, 0), (0, 0.05, -0.18)), "chest": (25, 0, 0), "neck": (-20, 0, 0), "head": (-10, 0, 0),
              "thigh.L": (-45, 0, 0), "thigh.R": (-45, 0, 0), "shin.L": (70, 0, 0), "shin.R": (70, 0, 0),
              "foot.L": (-25, 0, 0), "foot.R": (-25, 0, 0),
              "upperarm.L": (50, 0, 0), "upperarm.R": (35, 0, 0), "cape": (25, 0, 0)}
    c.action("Dash", [(0, flicker(0)), (6, merge(flicker(6), crouch)), (12, merge(flicker(12), crouch))])

    # Whistle (Assobio da Mata): straightens up, two fingers to the mouth, head thrown back
    whistle = {"hips": ((0, 0, 0), (0, 0, 0.06)), "chest": (-25, 0, 0), "neck": (-15, 0, 0), "head": (-25, 0, 0),
               "upperarm.L": (-100, -20, 20), "forearm.L": (-95, 0, 0), "hand.L": (-20, 0, 0),
               "thigh.L": (12, 0, 0), "thigh.R": (12, 0, 0), "cape": (-10, 0, 0)}
    c.action("Whistle", [(0, flicker(0)), (8, merge(flicker(8), whistle)), (12, merge(flicker(12), dict(whistle, head=(-30, 0, 0)))),
                         (20, merge(flicker(20), whistle)), (26, flicker(26))])

    # Summon (Chamado da Floresta): staff thrust to the sky, the free arm spread wide
    raise_ = {"hips": ((0, 0, 0), (0, 0, 0.08)), "chest": (-30, 0, 0), "neck": (-10, 0, 0), "head": (-30, 0, 0),
              "upperarm.R": (-130, 0, -20), "forearm.R": (-20, 0, 0),
              "upperarm.L": (-40, 60, 0), "forearm.L": (-20, 0, 0), "hand.L": (0, 0, 20), "cape": (-25, 0, 0),
              "thigh.L": (15, 0, 8), "thigh.R": (15, 0, -8)}
    c.action("Summon", [(0, flicker(0)), (8, merge(flicker(8), raise_)), (16, merge(flicker(16), dict(raise_, hair=(0, 0, 25)))),
                        (24, merge(flicker(24), raise_)), (32, flicker(32))])

    # Die: knees buckle, he drops on all fours, then falls on his face; the staff slips away
    kneel = {"hips": ((0, 0, 0), (0, -0.05, -0.38)), "thigh.L": (-80, 0, 0), "thigh.R": (-80, 0, 0),
             "shin.L": (130, 0, 0), "shin.R": (130, 0, 0), "chest": (25, 0, 0), "head": (20, 0, 0),
             "upperarm.L": (-30, 0, 0), "upperarm.R": (20, 0, 0), "hand.R": (0, 40, 0)}
    fall = {"hips": ((40, 0, 0), (0, -0.25, -0.55)), "thigh.L": (-60, 0, 0), "thigh.R": (-40, 0, 0),
            "shin.L": (90, 0, 0), "shin.R": (110, 0, 0), "chest": (40, 0, 15), "neck": (10, 0, 0), "head": (10, 0, 30),
            "upperarm.L": (-120, 30, 0), "upperarm.R": (-60, -30, 0), "hand.R": (0, 80, 0), "cape": (20, 0, 0)}
    c.action("Die", [(0, flicker(0)), (8, kneel), (16, fall), (30, fall)])


BUILDERS = {"curupira": build_curupira}
