"""Body equipment: armor, gloves, pants, boots, amulets and rings (Mu Online style: what you wear
shows on the hero).

Every piece is modeled around the hero's body IN ITS REST POSE (hero_shape.J, world coordinates)
and tagged with the bone it follows: tag(ob, "shin.L"). make_models.make_items() joins the pieces
of each bone into one object named "gear_<bone>" (dots -> underscores, e.g. gear_shin_L); in Godot
scripts/character_rig.gd hangs each one on that bone. Rigid pieces, like the monsters: cheap and
they never stretch. Split long shells at joints (the cuirass is a spine half and a chest half).

Pieces must sit slightly OUTSIDE the plain survivor body (build_hero.py), or they z-fight;
the parts a slot covers (Sleeves, Hands, Feet) are hidden while it is worn (game_data.gd).
"""
import math

from common import box, ellipsoid, lathe, mat, place_along, solidify, tube
from hero_shape import J
from mathutils import Vector


def tag(ob, bone):
    ob["bone"] = bone
    return ob


def v(name):
    return Vector(J[name][0])


def _extra():
    return {
        "PELT": mat("Pelt", (0.32, 0.16, 0.04), 0.0, 0.85),
        "SPOTS": mat("PeltSpots", (0.012, 0.01, 0.008), 0.0, 0.9),
        "JADE": mat("Jade", (0.05, 0.3, 0.16), 0.2, 0.3, emit=(0.1, 0.6, 0.3), strength=0.6),
        "AMBER": mat("AmberGem", (0.6, 0.25, 0.02), 0.1, 0.2, emit=(1.0, 0.45, 0.05), strength=1.5),
        "RUBY": mat("RubyGem", (0.5, 0.02, 0.03), 0.1, 0.2, emit=(1.0, 0.05, 0.05), strength=1.5),
        "CORD": mat("Cord", (0.09, 0.06, 0.035), 0.0, 0.9),
    }


# ----------------------------------------------------------------------------- torso armor

TORSO = [(0.99, 0.162, 0.118), (1.1, 0.165, 0.12, -0.005), (1.22, 0.182, 0.13, -0.012),
         (1.33, 0.2, 0.138, -0.016), (1.42, 0.196, 0.128, -0.01), (1.48, 0.15, 0.1)]


def _torso_shell(name, material, grow=0.0, segs=16, thick=0.012):
    """The chest shell in two rigid halves: below 1.22 m follows the spine, above it the chest."""
    rings = [(r[0], r[1] + grow, r[2] + grow) + tuple(r[3:]) for r in TORSO]
    low = lathe(name + "Low", rings[:3], material, segs=segs, cap_top=False, cap_bottom=False, smooth=True)
    high = lathe(name + "High", rings[2:], material, segs=segs, cap_top=False, cap_bottom=False, smooth=True)
    solidify(low, thick)
    solidify(high, thick)
    return [tag(low, "spine"), tag(high, "chest")]


def _pauldrons(material, rim, spikes=True, scale=1.0):
    out = []
    for s, x in (("R", -1), ("L", 1)):
        p1 = ellipsoid(f"Pauldron{s}", (0, 0, 0), (0.15 * scale, 0.15 * scale, 0.11 * scale), material,
                       segs=14, rings=8, z_min=-0.15)
        p1.location = (0.24 * x, 0.0, 1.46)
        p1.rotation_euler = (0, math.radians(-28 * x), 0)
        solidify(p1, 0.012)
        p2 = ellipsoid(f"PauldronLow{s}", (0, 0, 0), (0.13 * scale, 0.14 * scale, 0.08 * scale), material,
                       segs=14, rings=6, z_min=-0.1)
        p2.location = (0.295 * x, 0.0, 1.36)
        p2.rotation_euler = (0, math.radians(-40 * x), 0)
        solidify(p2, 0.01)
        out += [tag(p1, "chest"), tag(p2, f"upper_arm.{s}")]
        if rim:
            r = lathe(f"PauldronRim{s}", [(-0.012, 0.153 * scale, 0.153 * scale), (0.008, 0.153 * scale, 0.153 * scale)],
                      rim, segs=14, cap_top=False, cap_bottom=False)
            r.location = p1.location
            r.rotation_euler = p1.rotation_euler
            r.location.z -= 0.012
            out.append(tag(r, "chest"))
        if spikes:
            sp = lathe(f"Spike{s}", [(0, 0.028, 0.028), (0.11, 0.003, 0.003)], rim or material, segs=6)
            place_along(sp, (0.27 * x, 0.0, 1.54), (0.36 * x, 0.0, 1.65))
            out.append(tag(sp, "chest"))
    return out


def _sleeves(material, grow=0.0):
    out = []
    for s in "RL":
        sh, e = v(f"shoulder{s}"), v(f"elbow{s}")
        sl = lathe(f"GearSleeve{s}", [(0.0, 0.078 + grow, 0.078 + grow), ((e - sh).length * 0.8, 0.069 + grow, 0.069 + grow),
                                      ((e - sh).length + 0.02, 0.064 + grow, 0.064 + grow)], material, segs=10,
                   cap_top=False, cap_bottom=False, smooth=True)
        place_along(sl, sh, e)
        solidify(sl, 0.008)
        out.append(tag(sl, f"upper_arm.{s}"))
    return out


def gibao(P):
    """Gibão de Couro: a padded leather jerkin with stitched rows and leather shoulder pads."""
    out = _torso_shell("Jerkin", P["LEATHER"], grow=0.004, segs=14)
    for z in (1.08, 1.18, 1.28, 1.38):
        r = next(rr for rr in TORSO if rr[0] >= z)
        st = lathe(f"Stitch{z}", [(z, r[1] + 0.017, r[2] + 0.015, -0.01), (z + 0.008, r[1] + 0.017, r[2] + 0.015, -0.01)],
                   P["LEATHER_DARK"], segs=14, cap_top=False, cap_bottom=False)
        out.append(tag(st, "spine" if z < 1.22 else "chest"))
    for s, x in (("R", -1), ("L", 1)):
        pad = ellipsoid(f"Pad{s}", (0, 0, 0), (0.12, 0.12, 0.07), P["LEATHER_DARK"], segs=10, rings=6, z_min=-0.1)
        pad.location = (0.23 * x, 0.0, 1.45)
        pad.rotation_euler = (0, math.radians(-30 * x), 0)
        solidify(pad, 0.01)
        out.append(tag(pad, "chest"))
    out.append(tag(box("Lacing", (0, -0.152, 1.3), (0.03, 0.012, 0.24), P["CORD"] if "CORD" in P else P["LEATHER"]), "chest"))
    return out


def couraca(P):
    """Couraça de Ferro: the iron cuirass, bronze trim, gorget, spiked pauldrons and mail sleeves."""
    out = _torso_shell("Cuirass", P["IRON"])
    ridge = box("Ridge", (0, -0.152, 1.23), (0.018, 0.02, 0.4), P["IRON_EDGE"], bevel=0.006)
    ridge.rotation_euler.x = math.radians(-5)
    trim = lathe("ChestTrim", [(1.415, 0.2, 0.133, -0.011), (1.445, 0.188, 0.122, -0.009)], P["BRONZE"], segs=14,
                 cap_top=False, cap_bottom=False)
    solidify(trim, 0.01)
    gorget = lathe("Gorget", [(1.45, 0.12, 0.1), (1.53, 0.085, 0.08)], P["IRON"], segs=12, cap_top=False, cap_bottom=False)
    solidify(gorget, 0.01)
    out += [tag(ridge, "chest"), tag(trim, "chest"), tag(gorget, "chest")]
    return out + _pauldrons(P["IRON"], P["BRONZE"]) + _sleeves(P["MAIL"])


def peitoral_onca(P):
    """Peitoral da Onça: dark leather under bone plates, a jaguar pelt over the shoulders."""
    out = _torso_shell("BoneVest", P["LEATHER_DARK"], grow=0.002)
    for i, z in enumerate((1.12, 1.2, 1.28, 1.36)):  # bone plates across the front, like ribs
        r = next(rr for rr in TORSO if rr[0] >= z)
        plate = lathe(f"Rib{i}", [(z, r[1] + 0.02, r[2] + 0.02, -0.012), (z + 0.035, r[1] + 0.02, r[2] + 0.02, -0.012)],
                      P["BONE"], segs=12, cap_top=False, cap_bottom=False, start=math.radians(-70), sweep=math.radians(140))
        solidify(plate, 0.012)
        out.append(tag(plate, "spine" if z < 1.22 else "chest"))
    pelt = lathe("Pelt", [(1.3, 0.3, 0.23, 0.03), (1.42, 0.25, 0.19, 0.02), (1.52, 0.14, 0.13, 0.02)],
                 P["PELT"], segs=16, cap_top=False, cap_bottom=False, smooth=True,
                 start=math.radians(40), sweep=math.radians(280))
    solidify(pelt, 0.016)
    out.append(tag(pelt, "chest"))
    for i in range(14):  # rosettes on the pelt
        a = math.radians(55 + i * 19)
        z = 1.33 + 0.08 * (i % 3) / 2
        rr = 0.29 - (z - 1.3) * 0.45
        spot = ellipsoid(f"Spot{i}", (math.sin(a) * (rr + 0.016), -math.cos(a) * (rr * 0.77 + 0.016) + 0.03, z),
                         (0.018, 0.018, 0.013), P["SPOTS"], segs=6, rings=4)
        out.append(tag(spot, "chest"))
    for s, x in (("R", -1), ("L", 1)):  # bone shoulder guards with a fang each
        g = ellipsoid(f"BoneGuard{s}", (0, 0, 0), (0.11, 0.12, 0.07), P["BONE"], segs=10, rings=6, z_min=-0.1)
        g.location = (0.29 * x, 0.0, 1.38)
        g.rotation_euler = (0, math.radians(-42 * x), 0)
        solidify(g, 0.01)
        fang = lathe(f"Fang{s}", [(0, 0.016, 0.016), (0.09, 0.002, 0.002)], P["BONE"], segs=6)
        place_along(fang, (0.33 * x, -0.02, 1.4), (0.4 * x, -0.03, 1.31))
        out += [tag(g, f"upper_arm.{s}"), tag(fang, f"upper_arm.{s}")]
    return out


# ----------------------------------------------------------------------------- gloves

def _bracer(s, material, r0=0.044, r1=0.052, thick=0.008):
    w, e = v(f"wrist{s}"), v(f"elbow{s}")
    L = (e - w).length
    br = lathe(f"Bracer{s}", [(0.0, r0, r0 * 0.9), (L * 0.55, r1, r1 * 0.92), (L * 0.75, r1, r1 * 0.92)],
               material, segs=10, cap_top=False, cap_bottom=False)
    place_along(br, w - (e - w).normalized() * 0.02, e)
    solidify(br, thick)
    return tag(br, f"forearm.{s}")


def luvas_couro(P):
    """Luvas de Couro: leather gloves and bracers with bronze bands."""
    out = []
    for s in "RL":
        w, e, h = v(f"wrist{s}"), v(f"elbow{s}"), v(f"hand{s}")
        out.append(_bracer(s, P["LEATHER"]))
        band = lathe(f"Band{s}", [(0.0, 0.048, 0.044), (0.025, 0.049, 0.045)], P["BRONZE"], segs=10,
                     cap_top=False, cap_bottom=False)
        place_along(band, w + (e - w).normalized() * 0.03, e)
        solidify(band, 0.006)
        glove = ellipsoid(f"Glove{s}", (0, 0, 0), (0.044, 0.032, 0.062), P["LEATHER_DARK"], segs=8, rings=6)
        place_along(glove, h + Vector((0, 0, 0.03)), h - Vector((0, 0, 0.1)))
        out += [tag(band, f"forearm.{s}"), tag(glove, f"hand.{s}")]
    return out


def manoplas(P):
    """Manoplas de Ferro: iron gauntlets, flared cuffs and riveted knuckles."""
    out = []
    for s, x in (("R", -1), ("L", 1)):
        h = v(f"hand{s}")
        out.append(_bracer(s, P["IRON"], r0=0.046, r1=0.06, thick=0.01))
        glove = ellipsoid(f"Gauntlet{s}", (0, 0, 0), (0.047, 0.035, 0.064), P["IRON"], segs=8, rings=6)
        place_along(glove, h + Vector((0, 0, 0.03)), h - Vector((0, 0, 0.1)))
        knuckle = box(f"Knuckle{s}", (h.x + 0.03 * x, h.y - 0.01, h.z - 0.05), (0.022, 0.05, 0.03), P["IRON_EDGE"], bevel=0.006)
        out += [tag(glove, f"hand.{s}"), tag(knuckle, f"hand.{s}")]
    return out


# ----------------------------------------------------------------------------- pants

def _leg_tubes(prefix, material, thigh=(0.108, 0.08), shin=(0.075, 0.058), shin_to=0.2, smooth=True):
    out = []
    for s in "RL":
        hp, k, a = v(f"hip{s}"), v(f"knee{s}"), v(f"ankle{s}")
        top = hp + Vector((0, 0, 0.05))
        t = lathe(f"{prefix}Thigh{s}", [(0.0, thigh[0], thigh[0]), ((k - top).length + 0.02, thigh[1], thigh[1])],
                  material, segs=10, cap_top=False, cap_bottom=False, smooth=smooth)
        place_along(t, top, k)
        solidify(t, 0.008)
        bottom = a + (k - a) * shin_to
        sh = lathe(f"{prefix}Shin{s}", [(0.0, shin[0], shin[0]), ((bottom - k).length, shin[1], shin[1])],
                   material, segs=10, cap_top=False, cap_bottom=False, smooth=smooth)
        place_along(sh, k, bottom)
        solidify(sh, 0.008)
        out += [tag(t, f"thigh.{s}"), tag(sh, f"shin.{s}")]
    return out


def _knee_cops(material):
    out = []
    for s in "RL":
        k = v(f"knee{s}")
        knee = ellipsoid(f"KneeCop{s}", (0, 0, 0), (0.06, 0.045, 0.07), material, segs=10, rings=6, z_min=-0.2,
                         smooth=False)
        knee.location = (k.x, k.y - 0.05, k.z)
        knee.rotation_euler = (math.radians(90), 0, 0)
        out.append(tag(knee, f"shin.{s}"))
    return out


def calca_couro(P):
    """Calça de Couro: leather trousers with knee pads."""
    return _leg_tubes("Pants", P["LEATHER"]) + _knee_cops(P["LEATHER_DARK"])


def perneiras(P):
    """Perneiras de Malha: mail leggings, iron tassets over the hips and iron knee cops."""
    out = _leg_tubes("Mail", P["MAIL"], thigh=(0.112, 0.082), shin=(0.077, 0.06))
    for s in (-1, 1):
        t = lathe(f"Tasset{s}", [(0.99, 0.177, 0.137), (0.88, 0.202, 0.162), (0.76, 0.217, 0.172)], P["IRON"], segs=6,
                  start=math.radians(50 if s > 0 else -130), sweep=math.radians(80), cap_top=False, cap_bottom=False)
        solidify(t, 0.012)
        out.append(tag(t, "hips"))
    return out + _knee_cops(P["IRON"])


# ----------------------------------------------------------------------------- boots

def _boot(s, material, cuff=None, height=0.36, r=(0.06, 0.064, 0.072, 0.078)):
    a = v(f"ankle{s}")
    b = lathe(f"Boot{s}", [(0.0, r[0], r[1]), (0.2, r[0] + 0.002, r[1] + 0.002), (height - 0.03, r[2], r[2]),
                           (height, r[3], r[3])], material, segs=10, cap_top=False)
    b.location = (a.x, a.y + 0.005, 0.03)
    foot = box(f"BootFoot{s}", (a.x, a.y - 0.06, 0.047), (0.104, 0.245, 0.094), material, bevel=0.02)
    out = [tag(b, f"shin.{s}"), tag(foot, f"foot.{s}")]
    if cuff:
        c = lathe(f"BootCuff{s}", [(height - 0.03, r[3] + 0.003, r[3] + 0.007), (height + 0.03, r[3] + 0.011, r[3] + 0.015)],
                  cuff, segs=10, cap_top=False, cap_bottom=False)
        c.location = b.location
        solidify(c, 0.008)
        out.append(tag(c, f"shin.{s}"))
    return out


def botas_couro(P):
    """Botas de Couro: tall leather boots with folded cuffs."""
    out = []
    for s in "RL":
        out += _boot(s, P["LEATHER"], cuff=P["LEATHER_DARK"])
    return out


def grevas(P):
    """Grevas de Ferro: dark boots under iron shin plates and iron toe caps."""
    out = []
    for s in "RL":
        a = v(f"ankle{s}")
        out += _boot(s, P["LEATHER_DARK"], height=0.4)
        plate = lathe(f"Greave{s}", [(0.08, 0.072, 0.078, 0.0), (0.42, 0.08, 0.086, 0.0), (0.46, 0.074, 0.08, 0.0)],
                      P["IRON"], segs=10, cap_top=False, cap_bottom=False, start=math.radians(-80), sweep=math.radians(160))
        plate.location = (a.x, a.y + 0.004, 0.0)
        solidify(plate, 0.01)
        toe = ellipsoid(f"Toe{s}", (a.x, a.y - 0.14, 0.06), (0.058, 0.07, 0.045), P["IRON_EDGE"], segs=8, rings=6, z_min=-0.2)
        out += [tag(plate, f"shin.{s}"), tag(toe, f"foot.{s}")]
    return out


# ----------------------------------------------------------------------------- amulets and rings

def _cord(P):
    pts = [(-0.085, 0.02, 1.5), (-0.1, -0.08, 1.43), (-0.055, -0.17, 1.36), (0.0, -0.19, 1.33),
           (0.055, -0.17, 1.36), (0.1, -0.08, 1.43), (0.085, 0.02, 1.5)]
    return tag(tube("Cord", pts, [0.005] * len(pts), P["CORD"], segs=5), "chest")


def dente_onca(P):
    """Dente de Onça: a jaguar fang on a cord, with an amber bead."""
    fang = lathe("Fang", [(0.0, 0.014, 0.011), (0.05, 0.009, 0.007), (0.075, 0.001, 0.001)], P["BONE"], segs=8)
    place_along(fang, (0.0, -0.195, 1.33), (0.006, -0.205, 1.255))
    bead = ellipsoid("Bead", (0.0, -0.193, 1.34), (0.012, 0.012, 0.012), P["AMBER"], segs=8, rings=6)
    return [_cord(P), tag(fang, "chest"), tag(bead, "chest")]


def muiraquita(P):
    """Muiraquitã: the green stone frog of the Amazon peoples, a charm of luck."""
    body = ellipsoid("Frog", (0.0, -0.2, 1.3), (0.026, 0.012, 0.03), P["JADE"], segs=10, rings=6)
    out = [_cord(P), tag(body, "chest")]
    for s in (-1, 1):
        eye = ellipsoid(f"FrogEye{s}", (0.012 * s, -0.21, 1.322), (0.007, 0.006, 0.007), P["JADE"], segs=6, rings=4)
        leg = ellipsoid(f"FrogLeg{s}", (0.024 * s, -0.204, 1.28), (0.01, 0.007, 0.014), P["JADE"], segs=6, rings=4)
        out += [tag(eye, "chest"), tag(leg, "chest")]
    return out


def _ring(P, metal, gem):
    h = v("handL")
    band = lathe("RingBand", [(-0.006, 0.047, 0.034), (0.006, 0.047, 0.034)], metal, segs=12,
                 cap_top=False, cap_bottom=False)
    band.location = (h.x, h.y, h.z - 0.035)
    solidify(band, 0.006)
    stone = ellipsoid("RingStone", (h.x + 0.052, h.y, h.z - 0.035), (0.01, 0.014, 0.012), gem, segs=8, rings=6)
    return [tag(band, "hand.L"), tag(stone, "hand.L")]


def anel_osso(P):
    """Anel de Osso: a carved bone ring set with amber."""
    return _ring(P, P["BONE"], P["AMBER"])


def anel_ouro(P):
    """Anel de Ouro: river gold with a blood-red stone."""
    return _ring(P, P["GOLD"], P["RUBY"])


# ----------------------------------------------------------------------------- Bronze and Escamas sets
# Bronze: the iron shapes cast in bronze, dark iron trim. Escamas: green scales (a jacaré's hide).

def bronze(P):
    """The palette with bronze in place of iron (the iron pieces' builders then make bronze ones)."""
    return {**P, "IRON": mat("BronzePlate", (0.34, 0.19, 0.065), 1.0, 0.38),
            "IRON_EDGE": mat("BronzeEdge", (0.52, 0.32, 0.12), 1.0, 0.28),
            "MAIL": mat("BronzeMail", (0.17, 0.095, 0.035), 0.9, 0.55),
            "BRONZE": P["IRON"]}


def scales(P):
    """The palette with green scale for metal and leather."""
    sc = mat("Scale", (0.045, 0.12, 0.05), 0.35, 0.5)
    edge = mat("ScaleEdge", (0.11, 0.24, 0.09), 0.4, 0.4)
    dark = mat("ScaleDark", (0.022, 0.055, 0.026), 0.2, 0.65)
    return {**P, "IRON": sc, "IRON_EDGE": edge, "MAIL": dark, "BRONZE": edge,
            "LEATHER": sc, "LEATHER_DARK": dark, "SCALE": sc, "SCALE_EDGE": edge, "SCALE_DARK": dark}


def _torso_at(z):
    """The torso ring (rx, ry, y offset) at height z, between TORSO's rings."""
    for a, b in zip(TORSO, TORSO[1:]):
        if a[0] <= z <= b[0]:
            t = (z - a[0]) / (b[0] - a[0])
            ya, yb = (a[3] if len(a) > 3 else 0.0), (b[3] if len(b) > 3 else 0.0)
            return a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, ya + (yb - ya) * t
    r = TORSO[-1]
    return r[1], r[2], 0.0


def couraca_bronze(P):
    """Couraça de Bronze: the cuirass cast in bronze, spiked pauldrons and bronze mail sleeves."""
    return couraca(bronze(P))


def manoplas_bronze(P):
    """Manoplas de Bronze: bronze gauntlets with riveted knuckles."""
    return manoplas(bronze(P))


def perneiras_bronze(P):
    """Perneiras de Bronze: bronze mail leggings, tassets and knee cops."""
    return perneiras(bronze(P))


def grevas_bronze(P):
    """Grevas de Bronze: bronze shin plates and toe caps over dark boots."""
    return grevas(bronze(P))


def armadura_escamas(P):
    """Armadura de Escamas: rows of green scales overlapping down the chest, scaled pauldrons."""
    S = scales(P)
    out = _torso_shell("ScaleShell", S["SCALE_DARK"], grow=0.002)
    z, k = 1.42, 0
    while z > 1.0:  # each row flares out over the one below, like a hide's scutes
        rx, ry, yo = _torso_at(z)
        rx2, ry2, yo2 = _torso_at(z - 0.06)
        band = lathe(f"Scales{k}", [(z, rx + 0.012, ry + 0.01, yo), (z - 0.06, rx2 + 0.026, ry2 + 0.024, yo2)],
                     S["SCALE"] if k % 2 == 0 else S["SCALE_EDGE"], segs=16, cap_top=False, cap_bottom=False)
        solidify(band, 0.006)
        out.append(tag(band, "spine" if z - 0.03 < 1.22 else "chest"))
        z -= 0.055
        k += 1
    return out + _pauldrons(S["SCALE"], S["SCALE_EDGE"], spikes=False) + _sleeves(S["SCALE_DARK"])


def luvas_escamas(P):
    """Luvas de Escamas: scaled bracers and gloves."""
    return luvas_couro(scales(P))


def perneiras_escamas(P):
    """Perneiras de Escamas: dark scaled leggings with scale tassets and knee cops."""
    return perneiras(scales(P))


def botas_escamas(P):
    """Botas de Escamas: dark scaled boots with green shin plates."""
    return grevas(scales(P))


# id -> (builder, slot)
GEAR = {
    "gibao": (gibao, "armor"),
    "couraca": (couraca, "armor"),
    "peitoral_onca": (peitoral_onca, "armor"),
    "luvas_couro": (luvas_couro, "gloves"),
    "manoplas": (manoplas, "gloves"),
    "calca_couro": (calca_couro, "pants"),
    "perneiras": (perneiras, "pants"),
    "botas_couro": (botas_couro, "boots"),
    "grevas": (grevas, "boots"),
    "dente_onca": (dente_onca, "amulet"),
    "muiraquita": (muiraquita, "amulet"),
    "couraca_bronze": (couraca_bronze, "armor"),
    "manoplas_bronze": (manoplas_bronze, "gloves"),
    "perneiras_bronze": (perneiras_bronze, "pants"),
    "grevas_bronze": (grevas_bronze, "boots"),
    "armadura_escamas": (armadura_escamas, "armor"),
    "luvas_escamas": (luvas_escamas, "gloves"),
    "perneiras_escamas": (perneiras_escamas, "pants"),
    "botas_escamas": (botas_escamas, "boots"),
    "anel_osso": (anel_osso, "ring"),
    "anel_ouro": (anel_ouro, "ring"),
}


def with_extra(builder):
    """Gear builders also get the extra materials (pelt, jade, gems, cord)."""
    def run(P):
        return builder({**P, **_extra()})
    return run
