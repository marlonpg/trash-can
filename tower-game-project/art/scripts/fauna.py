"""Amazon fauna of floors 2-4 (see the fauna design doc): rigid-skinned low-poly animals.

Same conventions as creatures.py: face -Y (Godot +Z), stand on Z = 0, 1 unit = 1 m at Godot
"size" 1.0 (the game scales each model by the monster's size). Every model has the actions
Idle, Walk, Attack and Die (Walk/Idle loop in the game); the jacaré also has Tail.

    armadeira  Phoneutria (wandering spider): front legs raised, red chelicerae
    coral      Micrurus (true coral snake): red / black / yellow rings
    jararaca   Bothrops atrox: brown with dark triangles, lance head
    sucuri     Eunectes murinus (green anaconda): olive with black ovals, huge
    poraque    Electrophorus (electric eel): long, dark, orange throat, belly fin
    piranha    Pygocentrus nattereri: silver body, red belly, underbite with teeth
    abelha     Africanized honey bee (giant, the tower's swarm)
    jacare     Melanosuchus niger (black caiman): armoured back, yellow eyeshine
    onca       Panthera onca (jaguar): golden coat with rosettes, eyeshine

Pose rotations are degrees around the ARMATURE axes (X pitch, Y roll, Z yaw), applied at
the bone's head, like rig_hero.py and creatures.py.
"""
import math

from common import ellipsoid, mat, prism, tube
from creatures import Creature, add, fold, fwd, lift, merge
from mathutils import Vector

EYE_RED = ((0.6, 0.05, 0.02), (1.0, 0.12, 0.03), 6.0)


def eyes(name, color, glow, strength=6.0):
    return mat(name, color, 0.0, 0.3, emit=glow, strength=strength)


def glassy(name, color, alpha):
    """Semi-transparent material (insect wings); exported to glTF as alpha blend."""
    m = mat(name, color, 0.1, 0.2)
    b = m.node_tree.nodes.get("Principled BSDF")
    b.inputs["Alpha"].default_value = alpha
    for attr, val in (("blend_method", "BLEND"), ("surface_render_method", "BLENDED")):
        try:
            setattr(m, attr, val)
        except Exception:
            pass
    return m


def on_body(center, radii, t, a, lift_out=0.0):
    """Point on an ellipsoid whose long axis is Y: t in [-1, 1] along it, a = angle from the top."""
    s = math.sqrt(max(0.0, 1.0 - t * t))
    return Vector((center[0] + (radii[0] + lift_out) * s * math.sin(a),
                   center[1] + radii[1] * t,
                   center[2] + (radii[2] + lift_out) * s * math.cos(a)))


# ============================================================================ serpents

def serpent(name, length, radius, segs, skin, head, extras=None):
    """A snake (or eel) lying in a gentle S, head at -Y.

    skin(k, frac) -> list of (material, fraction) bands for body segment k (frac = position 0..1).
    head(parts, P0, dirv, r) adds the head parts (bound to "head" / "jaw") and returns the tip.
    extras(parts, pts, radii, bone_of) adds markings, fins...
    Bones: root (middle), f0..f(m-1) towards the head, b(m)..b(n-1) towards the tail,
    head, jaw. Rotating a bone moves everything farther from the middle."""
    n = segs
    pts = []
    for i in range(n + 1):
        f = i / n
        y = -0.25 + f * length
        x = 0.3 * length / 2.6 * math.sin(f * 2.4 * math.pi) * min(1.0, f * 2.5)  # straight neck, S-curved body
        pts.append(Vector((x, y, 0.0)))
    radii = []
    for i in range(n + 1):
        f = i / n
        # thin neck, thickest at a third of the length, long tapering tail
        if f < 0.3:
            r = radius * (0.72 + 0.28 * f / 0.3)
        else:
            r = radius * (1.0 - 0.88 * ((f - 0.3) / 0.7) ** 1.4)
        radii.append(max(r, radius * 0.1))
    for i, p in enumerate(pts):
        p.z = radii[i] * 0.85  # lying on the ground
    m = n // 2
    bones = {"root": (tuple(pts[m]), tuple(pts[m] + Vector((0, -0.05, 0))), None)}
    bone_of = {}
    for i in range(n):
        if i < m:
            bname = f"f{i}"
            parent = "root" if i == m - 1 else f"f{i + 1}"
            bones[bname] = (tuple(pts[i + 1]), tuple(pts[i]), parent)
        else:
            bname = f"b{i}"
            parent = "root" if i == m else f"b{i - 1}"
            bones[bname] = (tuple(pts[i]), tuple(pts[i + 1]), parent)
        bone_of[i] = bname
    parts = []
    for i in range(n):
        a, b = pts[i], pts[i + 1]
        bands = skin(i, i / n)
        start = 0.0
        for k, (material, frac) in enumerate(bands):
            p0 = a.lerp(b, start)
            p1 = a.lerp(b, min(1.0, start + frac))
            r0 = radii[i] + (radii[i + 1] - radii[i]) * start
            r1 = radii[i] + (radii[i + 1] - radii[i]) * min(1.0, start + frac)
            # overlap a little so rigid segments don't open gaps when they bend
            d = (p1 - p0).normalized() * 0.02
            parts.append((tube(f"{name}Seg{i}_{k}", [p0 - d, p1 + d], [r0, r1], material, segs=10), bone_of[i]))
            start += frac
        # joint ball: covers the bend at the far end of the segment
        jm = bands[-1][0]
        if i < n - 1:
            parts.append((ellipsoid(f"{name}Joint{i}", tuple(b), (radii[i + 1] * 0.97,) * 3, jm, 10, 8),
                          bone_of[i] if i >= m else bone_of[i + 1] if i + 1 < m else bone_of[i]))
    dirv = (pts[0] - pts[1]).normalized()
    tip = head(parts, pts[0], dirv, radii[0])
    bones["head"] = (tuple(pts[0]), tuple(tip), "f0")
    bones["jaw"] = (tuple(pts[0] + Vector((0, 0, -radii[0] * 0.3))), tuple(tip + Vector((0, 0.02, -radii[0] * 0.45))), "head")
    if extras:
        extras(parts, pts, radii, bone_of)
    c = Creature(name, bones, parts)
    order = [f"f{i}" for i in range(m)] + [f"b{i}" for i in range(m, n)]  # head -> tail
    return c, order


def serpent_actions(c, order, strike=1.0, eel=False):
    n = len(order)

    def wave(phase, amp, lift_head=0.0, jaw=0.0):
        p = {}
        for k, bname in enumerate(order):
            fall = 0.5 + 0.5 * k / n
            p[bname] = (0, 0, amp * fall * math.sin(phase - k * 0.9))
        p["head"] = (lift_head, 0, -amp * 0.5 * math.sin(phase + 0.9))
        p["jaw"] = (jaw, 0, 0)
        return p

    # Idle: slow breathing sway, head slightly raised and tasting the air
    c.action("Idle", [(0, wave(0.0, 6, -8)), (12, wave(1.6, 7, -12)), (24, wave(3.2, 6, -8)),
                      (36, wave(4.8, 7, -12)), (48, wave(6.283, 6, -8))])
    # Walk: lateral undulation, a travelling wave from head to tail
    keys = []
    for f in range(0, 17, 2):
        keys.append((f, wave(f / 16 * 2 * math.pi, 22 if not eel else 18, -4)))
    c.action("Walk", keys)
    # Attack: neck pulls back into an S, then strikes forward with the mouth wide open
    a = order
    # (the whole snake slides forward from the root, so the neck never tears from the body)
    coil = {"root": ((0, 0, 0), (0, 0.12 * strike, 0)), a[0]: (-25 * strike, 0, 40), a[1]: (-12 * strike, 0, -55),
            a[2]: (6, 0, 35), "head": (18, 0, -25), "jaw": (0, 0, 0)}
    strike_p = {"root": ((0, 0, 0), (0, -0.35 * strike, 0)), a[0]: (-10 * strike, 0, 0), a[1]: (-4, 0, 0),
                a[2]: (0, 0, 0), "head": (6, 0, 0), "jaw": (40, 0, 0)}
    bite = dict(strike_p, jaw=(5, 0, 0))
    if eel:  # the poraquê arches and shudders instead of striking
        coil = {bn: (-6 if k % 2 else 6, 0, 12 * math.sin(k)) for k, bn in enumerate(a)}
        coil["head"] = (-15, 0, 0)
        strike_p = {bn: (0, 0, -12 * math.sin(k)) for k, bn in enumerate(a)}
        strike_p["jaw"] = (30, 0, 0)
        bite = coil
    c.action("Attack", [(0, wave(0, 6, -8)), (7, coil), (10, strike_p), (13, bite), (20, wave(0, 6, -8))])
    # Die: twists onto its back, the body goes limp in a loose curve
    limp = {bn: ((0, 90 if k < n // 2 else 140, 8 * math.sin(k * 0.7))) for k, bn in enumerate(a)}
    limp["head"] = (20, 0, 25)
    limp["jaw"] = (25, 0, 0)
    writhe = {bn: (0, 40, 30 * math.sin(k * 1.3)) for k, bn in enumerate(a)}
    c.action("Die", [(0, wave(0, 6, -8)), (6, writhe), (14, limp), (24, limp)])
    return c.finish()


def snake_head(name, M, width=1.5, length=2.4, lance=False):
    """Returns a head builder: wide flat skull, glowing eyes, lower jaw, fangs, forked tongue."""
    def build(parts, P0, dirv, r):
        hl = r * length
        c = P0 + dirv * hl * 0.45 + Vector((0, 0, r * 0.05))
        hw = r * width
        skull = ellipsoid(f"{name}Skull", tuple(c), (hw * (1.15 if lance else 1.0), hl * 0.55, r * 0.62), M["head"], 10, 7)
        parts.append((skull, "head"))
        if lance:  # Bothrops: triangular, wide at the back, pointed snout
            parts.append((ellipsoid(f"{name}Cheeks", tuple(P0 + dirv * hl * 0.15 + Vector((0, 0, 0))),
                                    (hw * 1.3, hl * 0.32, r * 0.6), M["head"], 10, 6), "head"))
        snout = P0 + dirv * hl * 0.95
        parts.append((ellipsoid(f"{name}Snout", tuple(snout + Vector((0, 0, r * 0.02))), (hw * 0.5, hl * 0.25, r * 0.4), M["head"], 8, 6), "head"))
        for s, x in (("L", 1), ("R", -1)):
            e = c + Vector((hw * 0.72 * x, -hl * 0.15, r * 0.3))
            parts.append((ellipsoid(f"{name}Eye.{s}", tuple(e), (r * 0.17, r * 0.2, r * 0.15), M["eye"], 6, 4), "head"))
            if "stripe" in M:  # dark stripe behind the eye
                parts.append((tube(f"{name}Stripe.{s}", [e + Vector((0, 0.02, -0.01)), e + Vector((0.02 * x, hl * 0.45, -r * 0.2))],
                                   [r * 0.09, r * 0.07], M["stripe"], segs=5), "head"))
        jaw_c = P0 + dirv * hl * 0.5 + Vector((0, 0, -r * 0.3))
        parts.append((ellipsoid(f"{name}Jaw", tuple(jaw_c), (hw * 0.8, hl * 0.5, r * 0.28), M["belly"], 8, 6), "jaw"))
        mouth = P0 + dirv * hl * 0.85
        for s, x in (("L", 1), ("R", -1)):
            fb = mouth + Vector((hw * 0.35 * x, 0.02, -r * 0.1))
            parts.append((tube(f"{name}Fang.{s}", [fb, fb + Vector((0, -r * 0.1, -r * 0.35))], [r * 0.06, r * 0.01], M["fang"], segs=4), "head"))
        # forked tongue flicking out from under the snout
        t0 = snout + dirv * hl * 0.1 + Vector((0, 0, -r * 0.12))
        t1 = t0 + dirv * hl * 0.35
        parts.append((tube(f"{name}Tongue", [t0, t1], [r * 0.05, r * 0.035], M["tongue"], segs=4), "jaw"))
        for x in (1, -1):
            parts.append((tube(f"{name}Fork{x}", [t1, t1 + dirv * hl * 0.15 + Vector((r * 0.15 * x, 0, 0))],
                               [r * 0.035, r * 0.01], M["tongue"], segs=4), "jaw"))
        return snout + dirv * hl * 0.3
    return build


def build_coral():
    """Micrurus: slender, glossy, rings of red, black and yellow; small rounded head."""
    M = {"red": mat("CoralRed", (0.38, 0.03, 0.015), 0.1, 0.32), "black": mat("CoralBlack", (0.012, 0.01, 0.01), 0.15, 0.3),
         "yellow": mat("CoralYellow", (0.5, 0.36, 0.08), 0.1, 0.35)}
    H = {"head": M["black"], "belly": M["black"], "fang": mat("Fang", (0.5, 0.45, 0.35), 0.0, 0.4),
         "tongue": mat("Tongue", (0.25, 0.02, 0.04), 0.0, 0.4), "eye": eyes("CoralEye", *EYE_RED)}
    # Micrurus: wide red rings between black-yellow-black-yellow-black triads
    triad = [(M["black"], 0.22), (M["yellow"], 0.12), (M["black"], 0.32), (M["yellow"], 0.12), (M["black"], 0.22)]

    def skin(k, f):
        return [(M["red"], 1.0)] if k % 2 == 0 else triad

    def head(parts, P0, dirv, r):
        tip = snake_head("Coral", H, 1.2, 2.6)(parts, P0, dirv, r)
        # the yellow collar behind the black head
        parts.append((tube("CoralCollar", [P0 - dirv * r * 0.3, P0 + dirv * r * 0.2], [r * 1.02, r * 1.02], M["yellow"], segs=8), "head"))
        return tip
    c, order = serpent("Coral", 2.3, 0.11, 10, skin, head)
    return serpent_actions(c, order, 0.8)


def build_jararaca():
    """Bothrops atrox: olive-brown with dark trapezoid blotches, lance-shaped head, eye stripe."""
    base = mat("JarBrown", (0.075, 0.058, 0.032), 0.05, 0.55)
    dark = mat("JarBlotch", (0.018, 0.013, 0.008), 0.05, 0.6)
    pale = mat("JarBelly", (0.17, 0.14, 0.08), 0.0, 0.5)
    H = {"head": base, "belly": pale, "fang": mat("Fang", (0.5, 0.45, 0.35), 0.0, 0.4), "stripe": dark,
         "tongue": mat("Tongue", (0.25, 0.02, 0.04), 0.0, 0.4), "eye": eyes("JarEye", (0.5, 0.35, 0.05), (1.0, 0.55, 0.05), 5.0)}

    def skin(k, f):
        return [(base, 1.0)]

    def extras(parts, pts, radii, bone_of):
        # dark triangles on both flanks, alternating, pointing up the back
        for i in range(1, len(pts) - 2):
            a, b = pts[i], pts[i + 1]
            mid = (a + b) / 2
            r = radii[i]
            for x in (1, -1):
                off = 0.25 if x > 0 else -0.25
                p = a.lerp(b, 0.5 + off * 0.5)
                parts.append((ellipsoid(f"JarTri{i}{x}", tuple(p + Vector((r * 0.62 * x, 0, r * 0.3))),
                                        (r * 0.45, r * 1.0, r * 0.75), dark, 6, 4), bone_of[i]))
            if i < len(pts) * 0.6:
                parts.append((ellipsoid(f"JarBelly{i}", tuple(mid + Vector((0, 0, -r * 0.6))), (r * 0.8, (b - a).length * 0.55, r * 0.4), pale, 6, 4), bone_of[i]))
    c, order = serpent("Jararaca", 2.5, 0.12, 12, skin, snake_head("Jararaca", H, 1.55, 2.6, lance=True), extras)
    return serpent_actions(c, order, 1.2)


def build_sucuri():
    """Eunectes murinus: very thick, olive green, two rows of black ovals, ocelli on the flanks."""
    base = mat("SucuriGreen", (0.07, 0.085, 0.03), 0.05, 0.45)
    spot = mat("SucuriSpot", (0.01, 0.012, 0.008), 0.05, 0.5)
    ocel = mat("SucuriOcellus", (0.28, 0.2, 0.05), 0.0, 0.5)
    belly = mat("SucuriBelly", (0.28, 0.26, 0.12), 0.0, 0.5)
    H = {"head": base, "belly": belly, "fang": mat("Fang", (0.5, 0.45, 0.35), 0.0, 0.4), "stripe": mat("SucuriStripe", (0.18, 0.08, 0.02), 0.0, 0.5),
         "tongue": mat("Tongue", (0.25, 0.02, 0.04), 0.0, 0.4), "eye": eyes("SucuriEye", (0.45, 0.4, 0.05), (0.9, 0.75, 0.1), 4.0)}

    def skin(k, f):
        return [(base, 1.0)]

    def extras(parts, pts, radii, bone_of):
        for i in range(0, len(pts) - 2):
            a, b = pts[i], pts[i + 1]
            r = radii[i]
            for j, x in enumerate((1, -1)):
                p = a.lerp(b, 0.25 + 0.5 * j)
                parts.append((ellipsoid(f"SucSpot{i}{j}", tuple(p + Vector((r * 0.38 * x, 0, r * 0.78))), (r * 0.42, r * 0.62, r * 0.28), spot, 6, 4), bone_of[i]))
                q = a.lerp(b, 0.75 - 0.5 * j)
                parts.append((ellipsoid(f"SucRing{i}{j}", tuple(q + Vector((r * 0.86 * x, 0, r * 0.05))), (r * 0.18, r * 0.3, r * 0.28), spot, 6, 4), bone_of[i]))
                parts.append((ellipsoid(f"SucOcel{i}{j}", tuple(q + Vector((r * 0.93 * x, 0, r * 0.05))), (r * 0.1, r * 0.17, r * 0.15), ocel, 5, 4), bone_of[i]))
    c, order = serpent("Sucuri", 2.6, 0.17, 12, skin, snake_head("Sucuri", H, 1.3, 2.2), extras)
    return serpent_actions(c, order, 1.0)


def build_poraque():
    """Electrophorus: long, cylindrical, dark grey-brown, flat head, orange throat, belly fin."""
    base = mat("PoraqueSkin", (0.03, 0.03, 0.022), 0.15, 0.35)
    throat = mat("PoraqueThroat", (0.35, 0.12, 0.03), 0.0, 0.45)
    fin = mat("PoraqueFin", (0.05, 0.04, 0.03), 0.0, 0.5)
    H = {"head": base, "belly": throat, "fang": base, "tongue": base, "eye": eyes("PoraqueEye", (0.2, 0.3, 0.4), (0.4, 0.75, 1.0), 4.0)}

    def skin(k, f):
        return [(base, 1.0)]

    def extras(parts, pts, radii, bone_of):
        # the long anal fin rippling along the underside of the tail half
        for i in range(len(pts) // 3, len(pts) - 1):
            a, b = pts[i], pts[i + 1]
            r = radii[i]
            h = r * 0.9
            outline = [(-0.0, 0.0), (0.0, -h), ((b - a).length, -h * 0.9), ((b - a).length, 0.0)]
            fp = prism(f"PorFin{i}", [(y, z) for y, z in outline], 0.012, fin)
            # prism is in XZ: rotate so its X runs along the segment
            d = (b - a).normalized()
            ang = math.atan2(d.y, d.x)
            fp.rotation_euler = (0, 0, ang)
            fp.location = a + Vector((0, 0, -r * 0.4))
            parts.append((fp, bone_of[i]))
        # orange throat patch under the neck
        parts.append((ellipsoid("PorThroat", tuple(pts[1] + Vector((0, 0, -radii[1] * 0.45))), (radii[1] * 0.8, radii[1] * 2.2, radii[1] * 0.5), throat, 8, 5), bone_of[0]))

    def head(parts, P0, dirv, r):
        return snake_head("Poraque", H, 1.25, 1.6)(parts, P0, dirv, r)
    c, order = serpent("Poraque", 2.0, 0.14, 11, skin, head, extras)
    return serpent_actions(c, order, 0.5, eel=True)


# ============================================================================ spider

def build_armadeira():
    """Phoneutria: big wandering spider, grey-brown with banded legs and red-haired chelicerae.
    The famous defence pose: front legs raised high. About 0.9 m across at size 1."""
    body = mat("SpiderBody", (0.07, 0.05, 0.035), 0.0, 0.85)
    dark = mat("SpiderDark", (0.025, 0.018, 0.012), 0.0, 0.85)
    band = mat("SpiderBand", (0.1, 0.072, 0.045), 0.0, 0.85)
    red = mat("SpiderChelicera", (0.3, 0.05, 0.02), 0.0, 0.7)
    fangm = mat("SpiderFang", (0.02, 0.015, 0.01), 0.3, 0.3)
    eye = eyes("SpiderEye", *EYE_RED)
    Z = 0.3
    parts = []
    parts.append((ellipsoid("Cephalothorax", (0, -0.08, Z + 0.02), (0.14, 0.17, 0.08), body, 12, 7), "body"))
    parts.append((ellipsoid("Carapace", (0, -0.09, Z + 0.06), (0.1, 0.13, 0.05), dark, 10, 6), "body"))
    parts.append((ellipsoid("Pedicel", (0, 0.1, Z + 0.02), (0.05, 0.05, 0.04), dark, 6, 4), "abdomen"))
    parts.append((ellipsoid("Abdomen", (0, 0.3, Z + 0.06), (0.15, 0.21, 0.13), body, 12, 8), "abdomen"))
    for k in range(4):  # chevrons on the abdomen
        parts.append((ellipsoid(f"Chevron{k}", (0, 0.2 + k * 0.07, Z + 0.17 - k * 0.012), (0.08 - k * 0.012, 0.022, 0.02), dark, 6, 3), "abdomen"))
    for s, x in (("L", 1), ("R", -1)):
        parts.append((ellipsoid(f"Chelicera.{s}", (0.04 * x, -0.25, Z - 0.02), (0.04, 0.05, 0.06), red, 8, 5), f"fang.{s}"))
        parts.append((tube(f"Fang.{s}", [(0.04 * x, -0.28, Z - 0.06), (0.03 * x, -0.29, Z - 0.1), (0.015 * x, -0.27, Z - 0.12)],
                           [0.014, 0.01, 0.002], fangm, segs=5), f"fang.{s}"))
        for k, (ex, ey, ez, rr) in enumerate(((0.035, -0.235, 0.095, 0.02), (0.075, -0.215, 0.085, 0.016), (0.05, -0.19, 0.105, 0.014))):
            parts.append((ellipsoid(f"Eye{k}.{s}", (ex * x, ey, Z + ez - 0.02), (rr, rr, rr), eye, 6, 4), "body"))
        parts.append((tube(f"Palp.{s}", [(0.06 * x, -0.22, Z), (0.11 * x, -0.32, Z + 0.04), (0.1 * x, -0.4, Z - 0.02)], [0.018, 0.016, 0.012], body, segs=5), "body"))
    bones = {"body": ((0, 0.05, Z), (0, -0.2, Z), None),
             "abdomen": ((0, 0.08, Z + 0.02), (0, 0.5, Z + 0.06), "body")}
    for s, x in (("L", 1), ("R", -1)):
        bones[f"fang.{s}"] = ((0.04 * x, -0.22, Z), (0.02 * x, -0.28, Z - 0.12), "body")
    LEGS = [(1, -0.18, -0.3, -0.42), (2, -0.12, -0.08, -0.14), (3, -0.04, 0.08, 0.16), (4, 0.03, 0.22, 0.42)]
    for s, x in (("L", 1), ("R", -1)):
        for i, y, dk, df in LEGS:
            hip = (0.1 * x, y, Z)
            knee = (0.36 * x, y + dk * 0.6, Z + 0.22)
            foot = (0.55 * x, y + df, 0.0)
            mid1 = (Vector(hip) + Vector(knee)) / 2 + Vector((0, 0, 0.02))
            mid2 = (Vector(knee) + Vector(foot)) / 2
            parts.append((tube(f"Femur{i}.{s}", [hip, mid1, knee], [0.03, 0.032, 0.026], band, segs=6), f"femur{i}.{s}"))
            parts.append((ellipsoid(f"Knee{i}.{s}", knee, (0.03, 0.03, 0.03), dark, 6, 4), f"femur{i}.{s}"))
            parts.append((tube(f"Tibia{i}.{s}", [knee, mid2, foot], [0.024, 0.02, 0.008], dark, segs=6), f"tibia{i}.{s}"))
            parts.append((tube(f"TibiaBand{i}.{s}", [Vector(knee).lerp(Vector(foot), 0.45), Vector(knee).lerp(Vector(foot), 0.58)], [0.023, 0.021], band, segs=6), f"tibia{i}.{s}"))
            bones[f"femur{i}.{s}"] = (hip, knee, "body")
            bones[f"tibia{i}.{s}"] = (knee, foot, f"femur{i}.{s}")
    c = Creature("Armadeira", bones, parts)

    def raised(deg):  # the defence pose: first pair (and a bit of the second) up high
        p = {}
        for s in "LR":
            p[f"femur1.{s}"] = lift(s, deg)
            p[f"tibia1.{s}"] = fold(s, -deg * 0.4)
            p[f"femur2.{s}"] = lift(s, deg * 0.35)
        return p

    A = [("1", "L"), ("2", "R"), ("3", "L"), ("4", "R")]
    B = [("1", "R"), ("2", "L"), ("3", "R"), ("4", "L")]

    def gait(sa, la, sb, lb, bob):
        p = {"body": ((0, 0, 0), (0, 0, bob * 0.012)), "abdomen": (bob * 3, 0, 0)}
        for (i, s), sw, lf in [(l, sa, la) for l in A] + [(l, sb, lb) for l in B]:
            p[f"femur{i}.{s}"] = add(fwd(s, sw), lift(s, lf))
            p[f"tibia{i}.{s}"] = fold(s, lf * 0.5)
        return p

    c.action("Idle", [(0, merge(raised(18), {"fang.L": (0, 0, 0), "abdomen": (2, 0, 0)})),
                      (14, merge(raised(26), {"fang.L": (-10, 0, 0), "fang.R": (-10, 0, 0), "abdomen": (-3, 0, 0),
                                              "body": ((0, 0, 0), (0, 0, 0.01))})),
                      (28, merge(raised(18), {"abdomen": (2, 0, 0)}))])
    c.action("Walk", [(0, gait(20, 0, -20, 0, 1)), (3, gait(0, 0, 0, 24, 0)), (6, gait(-20, 0, 20, 0, -1)),
                      (9, gait(0, 24, 0, 0, 0)), (12, gait(20, 0, -20, 0, 1))])
    rear = merge(raised(55), {"body": ((-22, 0, 0), (0, 0.06, 0.06)), "abdomen": (18, 0, 0),
                              "fang.L": (-35, 0, 0), "fang.R": (-35, 0, 0)})
    for s in "LR":
        rear[f"femur3.{s}"] = fold(s, 10)
        rear[f"femur4.{s}"] = fold(s, 12)
    lunge = merge(raised(10), {"body": ((14, 0, 0), (0, -0.2, -0.02)), "abdomen": (-10, 0, 0),
                               "fang.L": (25, 0, 0), "fang.R": (25, 0, 0)})
    c.action("Attack", [(0, raised(18)), (7, rear), (10, lunge), (13, lunge), (19, raised(18))])
    curl = {}
    for i in "1234":
        for s in "LR":
            curl[f"femur{i}.{s}"] = fold(s, 60)
            curl[f"tibia{i}.{s}"] = fold(s, 80)
    c.action("Die", [(0, raised(18)), (6, merge({"body": ((0, 30, 0), (0, 0, 0.06))}, raised(40))),
                     (13, merge({"body": ((0, 175, 0), (0, 0, -0.16)), "abdomen": (10, 0, 0)}, curl)),
                     (24, merge({"body": ((0, 175, 0), (0, 0, -0.16)), "abdomen": (10, 0, 0)}, curl))])
    return c.finish()


# ============================================================================ fish

def build_piranha():
    """Pygocentrus nattereri: deep silver-grey body, blood-red belly, underbite full of teeth.
    About 0.75 m at size 1 (a tower piranha); its back breaks the water surface."""
    silver = mat("PiranhaSilver", (0.12, 0.12, 0.13), 0.55, 0.35)
    belly = mat("PiranhaBelly", (0.4, 0.05, 0.02), 0.2, 0.4)
    fin = mat("PiranhaFin", (0.04, 0.035, 0.035), 0.0, 0.5)
    tooth = mat("PiranhaTooth", (0.6, 0.58, 0.5), 0.1, 0.3)
    eye = eyes("PiranhaEye", *EYE_RED)
    Z = 0.3
    parts = []
    parts.append((ellipsoid("Body", (0, 0.0, Z), (0.11, 0.3, 0.21), silver, 12, 9), "body"))
    parts.append((ellipsoid("Belly", (0, -0.03, Z - 0.08), (0.1, 0.24, 0.13), belly, 10, 7), "body"))
    for k in range(5):  # speckles on the flanks
        for x in (1, -1):
            parts.append((ellipsoid(f"Speck{k}{x}", (0.1 * x, -0.05 + k * 0.06, Z + 0.07 - (k % 2) * 0.05), (0.006, 0.016, 0.016), fin, 5, 3), "body"))
    parts.append((ellipsoid("Head", (0, -0.2, Z + 0.0), (0.105, 0.15, 0.18), silver, 10, 7), "head"))
    parts.append((ellipsoid("Lip", (0, -0.34, Z - 0.03), (0.07, 0.05, 0.06), silver, 8, 5), "head"))
    for s, x in (("L", 1), ("R", -1)):
        parts.append((ellipsoid(f"Eye.{s}", (0.08 * x, -0.29, Z + 0.06), (0.025, 0.03, 0.03), eye, 6, 4), "head"))
        parts.append((ellipsoid(f"Pectoral.{s}", (0.1 * x, -0.12, Z - 0.06), (0.012, 0.07, 0.03), fin, 5, 3), "body"))
    # big underbite jaw with triangular teeth
    parts.append((ellipsoid("Jaw", (0, -0.31, Z - 0.1), (0.085, 0.09, 0.05), belly, 8, 5), "jaw"))
    for k in range(5):
        x = (k - 2) * 0.03
        parts.append((tube(f"Tooth{k}", [(x, -0.37 + abs(k - 2) * 0.012, Z - 0.08), (x, -0.375 + abs(k - 2) * 0.012, Z - 0.03)],
                           [0.012, 0.001], tooth, segs=4), "jaw"))
    for k in range(4):
        x = (k - 1.5) * 0.03
        parts.append((tube(f"UpTooth{k}", [(x, -0.37 + abs(k - 1.5) * 0.01, Z - 0.02), (x, -0.375 + abs(k - 1.5) * 0.01, Z - 0.06)],
                           [0.01, 0.001], tooth, segs=4), "head"))
    # fins: dorsal, anal, adipose, tail
    parts.append((prism("Dorsal", [(0.0, Z + 0.18), (0.06, Z + 0.32), (0.16, Z + 0.17)], 0.015, fin), "body"))
    parts.append((prism("Anal", [(0.05, Z - 0.16), (0.12, Z - 0.28), (0.2, Z - 0.12)], 0.015, fin), "body"))
    for p in parts[-2:]:
        p[0].rotation_euler = (0, 0, math.pi / 2)
    parts.append((tube("Peduncle", [(0, 0.22, Z), (0, 0.3, Z), (0, 0.38, Z)], [0.07, 0.045, 0.03], silver, segs=8), "tail"))
    tail = prism("TailFin", [(0.0, Z), (0.18, Z + 0.17), (0.14, Z), (0.18, Z - 0.17)], 0.015, fin)
    tail.rotation_euler = (0, 0, math.pi / 2)
    tail.location = (0, 0.36, 0)
    parts.append((tail, "tail"))
    bones = {"body": ((0, 0.1, Z), (0, -0.15, Z), None),
             "head": ((0, -0.15, Z), (0, -0.36, Z), "body"),
             "jaw": ((0, -0.24, Z - 0.08), (0, -0.37, Z - 0.08), "head"),
             "tail": ((0, 0.26, Z), (0, 0.52, Z), "body")}
    c = Creature("Piranha", bones, parts)

    def swim(ph, amp, bob=0.0):
        return {"body": ((0, 0, amp * 0.25 * math.sin(ph)), (0, 0, bob)), "tail": (0, 0, amp * math.sin(ph + 1.2)),
                "head": (0, 0, -amp * 0.15 * math.sin(ph))}
    c.action("Idle", [(f, merge(swim(f / 20 * 2 * math.pi, 14, 0.01 * math.sin(f / 20 * 2 * math.pi)), {"jaw": (6 + 4 * math.sin(f / 5), 0, 0)})) for f in range(0, 21, 4)])
    c.action("Walk", [(f, swim(f / 8 * 2 * math.pi, 30)) for f in range(0, 9, 2)])
    gape = {"body": ((-12, 0, 0), (0, 0.06, 0.03)), "jaw": (45, 0, 0), "tail": (0, 0, 30)}
    snap = {"body": ((6, 0, 0), (0, -0.22, -0.02)), "jaw": (0, 0, 0), "tail": (0, 0, -30), "head": (8, 0, 0)}
    c.action("Attack", [(0, {}), (4, gape), (6, snap), (8, dict(snap, jaw=(30, 0, 0))), (10, snap), (14, {})])
    belly_up = {"body": ((0, 180, 0), (0, 0, 0.0)), "jaw": (25, 0, 0), "tail": (0, 0, 10)}
    c.action("Die", [(0, {}), (4, {"body": ((0, 60, 20), (0, 0, 0.04)), "tail": (0, 0, 40)}),
                     (8, {"body": ((0, 120, -15), (0, 0, 0.02)), "tail": (0, 0, -40)}), (16, belly_up), (24, belly_up)])
    return c.finish()


# ============================================================================ bee

def build_abelha():
    """Apis mellifera (africanized), a tower-giant: fuzzy amber thorax, striped abdomen, sting.
    Body centred at Z ~ 0.1 (the game lifts flying monsters ~0.9 m)."""
    # a faint amber glow: a swarm must read as glinting specks in the dark from the high camera
    fuzz = mat("BeeFuzz", (0.3, 0.17, 0.04), 0.0, 0.95, emit=(0.45, 0.26, 0.04), strength=0.8)
    black = mat("BeeBlack", (0.015, 0.012, 0.01), 0.2, 0.4)
    amber = mat("BeeAmber", (0.45, 0.27, 0.04), 0.15, 0.45, emit=(0.7, 0.42, 0.06), strength=1.2)
    wing = glassy("BeeWing", (0.4, 0.38, 0.34), 0.5)
    eye = eyes("BeeEye", (0.15, 0.03, 0.02), (0.75, 0.1, 0.03), 2.5)
    Z = 0.12
    parts = []
    parts.append((ellipsoid("Thorax", (0, -0.04, Z), (0.09, 0.1, 0.09), fuzz, 10, 7), "body"))
    parts.append((ellipsoid("Head", (0, -0.17, Z), (0.075, 0.05, 0.07), black, 10, 6), "body"))
    for s, x in (("L", 1), ("R", -1)):
        parts.append((ellipsoid(f"Eye.{s}", (0.055 * x, -0.175, Z + 0.01), (0.03, 0.035, 0.05), eye, 6, 5), "body"))
        parts.append((tube(f"Antenna.{s}", [(0.02 * x, -0.21, Z + 0.04), (0.04 * x, -0.25, Z + 0.1), (0.07 * x, -0.32, Z + 0.1)],
                           [0.007, 0.006, 0.004], black, segs=4), "body"))
        for k, (y, fy) in enumerate(((-0.07, -0.16), (-0.03, -0.01), (0.01, 0.12))):
            parts.append((tube(f"Leg{k}.{s}", [(0.06 * x, y, Z - 0.05), (0.13 * x, y, Z - 0.08), (0.12 * x, fy, Z - 0.2)],
                               [0.01, 0.008, 0.004], black, segs=4), "body"))
    # abdomen: amber and black stripes, sting at the end
    for k in range(5):
        y = 0.08 + k * 0.05
        r = 0.095 - abs(k - 1.5) * 0.012
        parts.append((ellipsoid(f"Seg{k}", (0, y, Z - 0.02 - k * 0.012), (r, 0.04, r * 0.92), amber if k % 2 == 0 else black, 10, 6), "abdomen"))
    parts.append((tube("Sting", [(0, 0.32, Z - 0.08), (0, 0.38, Z - 0.1), (0, 0.41, Z - 0.12)], [0.012, 0.006, 0.001], black, segs=4), "abdomen"))
    # wings: fore + hind on each side, thin and pale
    for s, x in (("L", 1), ("R", -1)):
        fw = ellipsoid(f"ForeWing.{s}", (0.16 * x, 0.02, Z + 0.1), (0.15, 0.06, 0.005), wing, 8, 4)
        hw = ellipsoid(f"HindWing.{s}", (0.12 * x, 0.08, Z + 0.09), (0.1, 0.04, 0.004), wing, 8, 4)
        parts += [(fw, f"wing.{s}"), (hw, f"wing.{s}")]
    bones = {"body": ((0, 0.05, Z), (0, -0.15, Z), None),
             "abdomen": ((0, 0.04, Z), (0, 0.4, Z - 0.1), "body"),
             "wing.L": ((0.03, -0.02, Z + 0.08), (0.3, 0.02, Z + 0.1), "body"),
             "wing.R": ((-0.03, -0.02, Z + 0.08), (-0.3, 0.02, Z + 0.1), "body")}
    c = Creature("Abelha", bones, parts)

    def flap(up, extra=None):
        a = 40 if up else -25
        p = {"wing.L": (0, -a, 0), "wing.R": (0, a, 0)}
        if extra:
            p = merge(p, extra)
        return p
    c.action("Idle", [(0, flap(True, {"body": ((0, 0, 0), (0, 0, 0.0))})), (1, flap(False, {"body": ((0, 0, 0), (0, 0, -0.01))})),
                      (2, flap(True, {"abdomen": (4, 0, 0)})), (3, flap(False, {"body": ((0, 0, 0), (0, 0, 0.01))})), (4, flap(True))])
    tilt = {"body": (12, 0, 0), "abdomen": (-6, 0, 0)}
    c.action("Walk", [(0, flap(True, tilt)), (1, flap(False, tilt)), (2, flap(True, tilt)), (3, flap(False, tilt)), (4, flap(True, tilt))])
    curl = {"body": ((-15, 0, 0), (0, 0.05, 0.05)), "abdomen": (70, 0, 0)}
    jab = {"body": ((20, 0, 0), (0, -0.12, -0.05)), "abdomen": (95, 0, 0)}
    c.action("Attack", [(0, flap(True)), (2, flap(False, curl)), (4, flap(True, curl)), (6, flap(False, jab)), (8, flap(True, jab)), (10, flap(False))])
    folded = {"wing.L": (0, 20, -40), "wing.R": (0, -20, 40)}
    c.action("Die", [(0, flap(True)), (4, merge(folded, {"body": ((0, 90, 0), (0, 0, -0.05))})),
                     (10, merge(folded, {"body": ((0, 180, 0), (0, 0, -0.08)), "abdomen": (30, 0, 0)})),
                     (24, merge(folded, {"body": ((0, 180, 0), (0, 0, -0.08)), "abdomen": (30, 0, 0)}))])
    return c.finish()


# ============================================================================ quadruped helpers

def quad_leg(parts, bones, name, side, top, knee, ankle, foot, radii, material, paw_mat, parent, back=False):
    """Three-segment leg (upper, lower, foot) with a paw; bones name1/2/3.side."""
    up, lo, ft = f"{name}1.{side}", f"{name}2.{side}", f"{name}3.{side}"
    parts.append((tube(f"{name}Upper.{side}", [top, (Vector(top) + Vector(knee)) / 2, knee], [radii[0], radii[0] * 0.9, radii[1]], material, segs=8), up))
    parts.append((ellipsoid(f"{name}Knee.{side}", knee, (radii[1],) * 3, material, 6, 4), up))
    parts.append((tube(f"{name}Lower.{side}", [knee, ankle], [radii[1], radii[2]], material, segs=7), lo))
    parts.append((tube(f"{name}Foot.{side}", [ankle, foot], [radii[2], radii[2] * 0.9], material, segs=6), ft))
    paw = Vector(foot) + Vector((0, -radii[2] * 0.6, 0))
    parts.append((ellipsoid(f"{name}Paw.{side}", tuple(paw + Vector((0, 0, radii[2] * 0.3))), (radii[2] * 1.3, radii[2] * 1.6, radii[2] * 0.7), paw_mat, 8, 5), ft))
    bones[up] = (top, knee, parent)
    bones[lo] = (knee, ankle, up)
    bones[ft] = (ankle, tuple(paw), lo)


def swing(deg):
    """Leg forward (towards -Y): rotation around X."""
    return (-deg, 0, 0)


# ============================================================================ black caiman

def build_jacare():
    """Melanosuchus niger: black, armoured back with rows of scutes, pale belly, long tail,
    yellow eyeshine. About 3.6 m at size 1. Actions: Idle, Walk, Attack (bite), Tail, Die."""
    hide = mat("CaimanHide", (0.022, 0.024, 0.018), 0.1, 0.55)
    scute = mat("CaimanScute", (0.04, 0.042, 0.03), 0.1, 0.5)
    belly = mat("CaimanBelly", (0.11, 0.1, 0.065), 0.0, 0.55)
    tooth = mat("CaimanTooth", (0.55, 0.5, 0.38), 0.0, 0.35)
    mouth = mat("CaimanMouth", (0.3, 0.12, 0.08), 0.0, 0.5)
    eye = eyes("CaimanEye", (0.6, 0.5, 0.05), (1.0, 0.85, 0.15), 7.0)
    Z = 0.32
    parts = []
    parts.append((ellipsoid("Chest", (0, -0.35, Z), (0.32, 0.5, 0.17), hide, 12, 8), "chest"))
    parts.append((ellipsoid("Hips", (0, 0.35, Z - 0.01), (0.3, 0.45, 0.16), hide, 12, 8), "hips"))
    parts.append((ellipsoid("BellyF", (0, -0.35, Z - 0.08), (0.28, 0.45, 0.1), belly, 10, 6), "chest"))
    parts.append((ellipsoid("BellyB", (0, 0.35, Z - 0.08), (0.26, 0.4, 0.1), belly, 10, 6), "hips"))
    # neck + head: long flat snout
    parts.append((ellipsoid("Neck", (0, -0.85, Z + 0.01), (0.2, 0.2, 0.13), hide, 10, 6), "neck"))
    parts.append((ellipsoid("Skull", (0, -1.08, Z + 0.04), (0.2, 0.2, 0.11), hide, 10, 7), "head"))
    parts.append((ellipsoid("Snout", (0, -1.45, Z + 0.01), (0.12, 0.34, 0.07), hide, 10, 6), "head"))
    parts.append((ellipsoid("Palate", (0, -1.35, Z - 0.04), (0.11, 0.38, 0.03), mouth, 8, 4), "head"))
    parts.append((ellipsoid("Jaw", (0, -1.32, Z - 0.08), (0.13, 0.44, 0.05), belly, 10, 6), "jaw"))
    parts.append((ellipsoid("JawTop", (0, -1.32, Z - 0.05), (0.11, 0.42, 0.025), mouth, 8, 4), "jaw"))
    for s, x in (("L", 1), ("R", -1)):
        parts.append((ellipsoid(f"Brow.{s}", (0.11 * x, -1.05, Z + 0.12), (0.06, 0.07, 0.05), hide, 8, 5), "head"))
        parts.append((ellipsoid(f"Eye.{s}", (0.11 * x, -1.08, Z + 0.15), (0.035, 0.04, 0.03), eye, 6, 4), "head"))
        parts.append((ellipsoid(f"Nostril.{s}", (0.03 * x, -1.76, Z + 0.06), (0.025, 0.025, 0.02), hide, 5, 3), "head"))
        for k in range(7):  # upper and lower teeth along the jaw line
            y = -1.7 + k * 0.09
            w = 0.1 + k * 0.012
            parts.append((tube(f"UpTooth{k}.{s}", [(w * x, y, Z - 0.03), (w * x, y, Z - 0.085)], [0.013, 0.001], tooth, segs=4), "head"))
            parts.append((tube(f"LoTooth{k}.{s}", [(w * 0.95 * x, y + 0.045, Z - 0.07), (w * 0.95 * x, y + 0.045, Z - 0.02)], [0.012, 0.001], tooth, segs=4), "jaw"))
    # scutes along the back (two rows) and the tail ridge
    for k in range(10):
        y = -0.75 + k * 0.15
        bn = "chest" if y < 0 else "hips"
        for x in (1, -1):
            parts.append((ellipsoid(f"Scute{k}{x}", (0.1 * x, y, Z + 0.15), (0.045, 0.06, 0.035), scute, 5, 3), bn))
    TAIL = [(0, 0.75, Z - 0.02), (0, 1.15, Z - 0.05), (0, 1.55, Z - 0.09), (0, 1.95, Z - 0.13), (0, 2.35, Z - 0.17)]
    TR = [0.22, 0.17, 0.12, 0.08, 0.035]
    bones = {"hips": ((0, 0.1, Z), (0, 0.6, Z), None),
             "chest": ((0, 0.1, Z), (0, -0.7, Z), "hips"),
             "neck": ((0, -0.7, Z), (0, -0.95, Z + 0.02), "chest"),
             "head": ((0, -0.95, Z + 0.02), (0, -1.8, Z), "neck"),
             "jaw": ((0, -1.0, Z - 0.05), (0, -1.75, Z - 0.08), "head")}
    for k in range(4):
        a, b = Vector(TAIL[k]), Vector(TAIL[k + 1])
        parts.append((tube(f"Tail{k}", [a - Vector((0, 0.04, 0)), b + Vector((0, 0.04, 0))], [TR[k], TR[k + 1]], hide, segs=8), f"tail{k + 1}"))
        parts.append((ellipsoid(f"TailBelly{k}", tuple((a + b) / 2 + Vector((0, 0, -TR[k] * 0.45))), (TR[k] * 0.85, 0.22, TR[k] * 0.4), belly, 8, 4), f"tail{k + 1}"))
        for j in range(3):  # the double then single crest on the tail
            p = a.lerp(b, 0.15 + j * 0.33)
            parts.append((prism(f"Crest{k}{j}", [(-0.05, 0), (0.0, 0.07 * (1 - k * 0.15)), (0.05, 0)], 0.025, scute), f"tail{k + 1}"))
            ob = parts[-1][0]
            ob.rotation_euler = (0, 0, math.pi / 2)
            ob.location = p + Vector((0, 0, TR[k] * 0.85))
        bones[f"tail{k + 1}"] = (TAIL[k], TAIL[k + 1], "hips" if k == 0 else f"tail{k}")
    # sprawled legs
    for s, x in (("L", 1), ("R", -1)):
        quad_leg(parts, bones, "front", s, (0.26 * x, -0.55, Z - 0.03), (0.42 * x, -0.6, Z - 0.05),
                 (0.44 * x, -0.62, 0.06), (0.47 * x, -0.72, 0.03), (0.095, 0.075, 0.055), hide, hide, "chest")
        quad_leg(parts, bones, "back", s, (0.26 * x, 0.45, Z - 0.03), (0.44 * x, 0.5, Z - 0.02),
                 (0.47 * x, 0.58, 0.06), (0.5 * x, 0.48, 0.03), (0.12, 0.085, 0.06), hide, hide, "hips")
    c = Creature("Jacare", bones, parts)

    def legs(phase, amp, lift_amt):
        p = {}
        for name, s, ph in (("front", "L", 0), ("back", "R", 0), ("front", "R", math.pi), ("back", "L", math.pi)):
            sw = amp * math.sin(phase + ph)
            up = max(0.0, math.cos(phase + ph)) * lift_amt
            p[f"{name}1.{s}"] = add(fwd(s, sw), lift(s, up))
            p[f"{name}2.{s}"] = fold(s, -up * 0.5)
        return p

    def bend(phase, amp):
        return {"chest": (0, 0, amp * math.sin(phase)), "neck": (0, 0, -amp * 0.6 * math.sin(phase)),
                "tail1": (0, 0, -amp * math.sin(phase + 0.8)), "tail2": (0, 0, -amp * math.sin(phase + 1.6)),
                "tail3": (0, 0, -amp * 1.2 * math.sin(phase + 2.4)), "tail4": (0, 0, -amp * 1.4 * math.sin(phase + 3.2))}
    c.action("Idle", [(f, merge(bend(f / 48 * 2 * math.pi, 3), {"jaw": (6 + 4 * math.sin(f / 48 * 2 * math.pi), 0, 0),
                                                              "hips": ((0, 0, 0), (0, 0, 0.006 * math.sin(f / 24 * 2 * math.pi)))}))
                      for f in range(0, 49, 8)])
    c.action("Walk", [(f, merge(legs(f / 24 * 2 * math.pi, 28, 25), bend(f / 24 * 2 * math.pi, 9)))
                      for f in range(0, 25, 3)])
    gape = {"hips": ((0, 0, 0), (0, 0.06, 0.02)), "chest": (-6, 0, 0), "neck": (-10, 0, 0), "head": (-14, 0, 0), "jaw": (48, 0, 0)}
    snap = {"hips": ((0, 0, 0), (0, -0.28, 0)), "chest": (4, 0, 0), "neck": (4, 0, 0), "head": (4, 0, 0), "jaw": (0, 0, 0),
            "front1.L": fwd("L", 25), "front1.R": fwd("R", 25)}
    c.action("Attack", [(0, {}), (8, gape), (11, snap), (14, dict(snap, head=(0, 0, 18))), (18, {})])
    # Tail: the whole body curls one way, then the tail whips through the back arc
    load = {"chest": (0, 0, 25), "neck": (0, 0, 12), "tail1": (0, 0, 25), "tail2": (0, 0, 20), "tail3": (0, 0, 15), "tail4": (0, 0, 10)}
    whip = {"chest": (0, 0, -15), "neck": (0, 0, -10), "tail1": (0, 0, -40), "tail2": (0, 0, -40), "tail3": (0, 0, -35), "tail4": (0, 0, -30)}
    c.action("Tail", [(0, {}), (7, load), (11, whip), (14, whip), (20, {})])
    over = {"hips": ((0, 160, 0), (0, 0, 0.12)), "jaw": (30, 0, 0), "tail2": (0, 0, 20), "neck": (0, 0, 15)}
    for name in ("front", "back"):
        for s in "LR":
            over[f"{name}1.{s}"] = lift(s, 40)
    c.action("Die", [(0, {}), (6, {"hips": ((0, 50, 0), (0, 0, 0.1)), "jaw": (40, 0, 0), "tail1": (0, 0, 30)}), (14, over), (24, over)])
    return c.finish()


# ============================================================================ jaguar

def build_onca():
    """Panthera onca: heavy, muscular, golden coat with black rosettes, pale belly, short
    powerful legs, yellow-green eyeshine. About 2.4 m with the tail at size 1."""
    coat = mat("JaguarCoat", (0.21, 0.11, 0.03), 0.0, 0.8)
    belly = mat("JaguarBelly", (0.26, 0.21, 0.14), 0.0, 0.85)
    spot = mat("JaguarRosette", (0.012, 0.009, 0.006), 0.0, 0.8)
    inner = mat("JaguarRosetteIn", (0.13, 0.06, 0.015), 0.0, 0.8)
    nose = mat("JaguarNose", (0.12, 0.05, 0.04), 0.0, 0.5)
    fang = mat("JaguarFang", (0.62, 0.58, 0.48), 0.0, 0.3)
    mouth = mat("JaguarMouth", (0.25, 0.06, 0.05), 0.0, 0.5)
    eye = eyes("JaguarEye", (0.5, 0.6, 0.1), (0.8, 1.0, 0.25), 7.0)
    Z = 0.68
    parts = []
    chest_c, chest_r = (0, -0.28, Z + 0.03), (0.25, 0.4, 0.28)
    hips_c, hips_r = (0, 0.32, Z), (0.23, 0.38, 0.25)
    parts.append((ellipsoid("Chest", chest_c, chest_r, coat, 12, 9), "chest"))
    parts.append((ellipsoid("Hips", hips_c, hips_r, coat, 12, 9), "hips"))
    parts.append((ellipsoid("Waist", (0, 0.03, Z + 0.01), (0.215, 0.34, 0.245), coat, 12, 8), "hips"))  # one body, not two balls
    parts.append((ellipsoid("BellyF", (0, -0.25, Z - 0.12), (0.18, 0.32, 0.15), belly, 10, 6), "chest"))
    parts.append((ellipsoid("BellyB", (0, 0.28, Z - 0.1), (0.16, 0.3, 0.13), belly, 10, 6), "hips"))
    # rosettes: a ring of dark spots around a darker-gold centre, all over the back and flanks
    k = 0
    for (cc, rr, bn, ts) in ((chest_c, chest_r, "chest", (-0.6, -0.25, 0.1, 0.45)), (hips_c, hips_r, "hips", (-0.6, -0.25, 0.1, 0.45)),
                             ((0, 0.03, Z + 0.01), (0.215, 0.34, 0.245), "hips", (-0.15, 0.2))):
        for t in ts:
            for a in (-1.6, -1.0, -0.35, 0.35, 1.0, 1.6):
                a2 = a + (0.25 if (t * 4) % 2 else 0.0)
                cpos = on_body(cc, rr, t, a2, -0.034)
                parts.append((ellipsoid(f"RosIn{k}", tuple(cpos), (0.04, 0.04, 0.04), inner, 6, 4), bn))
                for j in range(5):
                    ang = j * 2 * math.pi / 5 + 0.4
                    q = on_body(cc, rr, t + 0.075 * math.sin(ang), a2 + 0.2 * math.cos(ang), -0.032)
                    parts.append((ellipsoid(f"Ros{k}_{j}", tuple(q), (0.034, 0.034, 0.034), spot, 6, 4), bn))
                k += 1
    # neck and head: broad skull, short muzzle, round ears
    parts.append((ellipsoid("Neck", (0, -0.64, Z + 0.1), (0.19, 0.2, 0.2), coat, 10, 7), "neck"))
    # big-cat head: wide flat skull, heavy cheeks, short square muzzle, broad nose (the jaguar's
    # head is the biggest of the cats; from the high camera the skull and ears carry the read)
    parts.append((ellipsoid("Skull", (0, -0.86, Z + 0.17), (0.2, 0.185, 0.13), coat, 14, 9), "head"))
    parts.append((ellipsoid("Forehead", (0, -0.94, Z + 0.21), (0.12, 0.1, 0.07), coat, 10, 6), "head"))
    parts.append((ellipsoid("NoseBridge", (0, -1.0, Z + 0.17), (0.065, 0.1, 0.045), coat, 8, 5), "head"))
    parts.append((ellipsoid("Muzzle", (0, -1.03, Z + 0.105), (0.115, 0.075, 0.07), belly, 10, 6), "head"))
    parts.append((ellipsoid("Chin", (0, -0.99, Z + 0.05), (0.08, 0.07, 0.04), belly, 8, 5), "head"))
    parts.append((ellipsoid("Nose", (0, -1.09, Z + 0.15), (0.05, 0.03, 0.028), nose, 8, 5), "head"))
    parts.append((ellipsoid("Jaw", (0, -0.94, Z + 0.025), (0.09, 0.1, 0.035), belly, 8, 5), "jaw"))
    parts.append((ellipsoid("Mouth", (0, -0.95, Z + 0.06), (0.075, 0.09, 0.015), mouth, 8, 4), "jaw"))
    for j, (fx, fy) in enumerate(((0.0, -0.9), (0.06, -0.86), (-0.06, -0.86), (0.03, -0.8), (-0.03, -0.8))):
        parts.append((ellipsoid(f"HeadSpot{j}", (fx, fy, Z + 0.295), (0.018, 0.018, 0.012), spot, 5, 3), "head"))
    for s, x in (("L", 1), ("R", -1)):
        parts.append((ellipsoid(f"CheekRuff.{s}", (0.15 * x, -0.9, Z + 0.1), (0.09, 0.1, 0.085), coat, 8, 6), "head"))
        parts.append((ellipsoid(f"Eye.{s}", (0.075 * x, -1.0, Z + 0.2), (0.034, 0.022, 0.024), eye, 6, 4), "head"))
        parts.append((ellipsoid(f"Brow.{s}", (0.075 * x, -0.985, Z + 0.235), (0.055, 0.035, 0.022), coat, 6, 4), "head"))
        parts.append((ellipsoid(f"Ear.{s}", (0.145 * x, -0.79, Z + 0.28), (0.065, 0.028, 0.065), coat, 8, 5), "head"))
        parts.append((ellipsoid(f"EarSpot.{s}", (0.145 * x, -0.772, Z + 0.29), (0.05, 0.008, 0.048), spot, 6, 4), "head"))
        parts.append((tube(f"Fang.{s}", [(0.035 * x, -0.99, Z + 0.08), (0.035 * x, -1.0, Z + 0.02)], [0.012, 0.002], fang, segs=4), "head"))
        parts.append((tube(f"LowFang.{s}", [(0.03 * x, -0.97, Z + 0.04), (0.03 * x, -0.98, Z + 0.09)], [0.01, 0.002], fang, segs=4), "jaw"))
        for j in range(3):  # spots on the cheeks
            parts.append((ellipsoid(f"Cheek{j}.{s}", (0.13 * x, -0.82 + j * 0.04, Z + 0.1 + j * 0.03), (0.012, 0.015, 0.015), spot, 4, 3), "head"))
    bones = {"hips": ((0, 0.05, Z), (0, 0.6, Z), None),
             "chest": ((0, 0.05, Z), (0, -0.55, Z + 0.04), "hips"),
             "neck": ((0, -0.55, Z + 0.04), (0, -0.72, Z + 0.12), "chest"),
             "head": ((0, -0.72, Z + 0.12), (0, -1.04, Z + 0.12), "neck"),
             "jaw": ((0, -0.84, Z + 0.06), (0, -1.0, Z + 0.03), "head")}
    TAIL = [(0, 0.64, Z + 0.05), (0, 0.9, Z - 0.05), (0, 1.15, Z - 0.2), (0, 1.35, Z - 0.3), (0, 1.52, Z - 0.28)]
    for kk in range(4):
        a, b = Vector(TAIL[kk]), Vector(TAIL[kk + 1])
        r0, r1 = 0.055 - kk * 0.008, 0.05 - kk * 0.008
        parts.append((tube(f"Tail{kk}", [a - (b - a) * 0.08, b + (b - a) * 0.08], [r0, r1], coat if kk < 3 else spot, segs=7), f"tail{kk + 1}"))
        if kk < 3:
            parts.append((tube(f"TailRing{kk}", [a.lerp(b, 0.55), a.lerp(b, 0.7)], [r0 * 1.04, r1 * 1.04], spot, segs=7), f"tail{kk + 1}"))
        bones[f"tail{kk + 1}"] = (TAIL[kk], TAIL[kk + 1], "hips" if kk == 0 else f"tail{kk}")
    for s, x in (("L", 1), ("R", -1)):
        quad_leg(parts, bones, "front", s, (0.15 * x, -0.42, Z - 0.02), (0.17 * x, -0.38, Z - 0.36),
                 (0.16 * x, -0.43, 0.1), (0.15 * x, -0.48, 0.04), (0.11, 0.08, 0.062), coat, coat, "chest")
        quad_leg(parts, bones, "back", s, (0.15 * x, 0.42, Z - 0.02), (0.17 * x, 0.32, Z - 0.3),
                 (0.16 * x, 0.5, 0.12), (0.15 * x, 0.45, 0.04), (0.13, 0.08, 0.055), coat, coat, "hips")
    c = Creature("Onca", bones, parts)

    def gait(ph, amp, lift_deg, bob):
        p = {"hips": ((0, 0, 0), (0, 0, bob * math.sin(2 * ph))), "chest": (2 * math.sin(2 * ph), 0, 3 * math.sin(ph)),
             "neck": (-2 * math.sin(2 * ph), 0, 0), "tail1": (6 * math.sin(ph), 0, 10 * math.sin(ph)), "tail2": (0, 0, 12 * math.sin(ph - 0.8)),
             "tail3": (0, 0, 14 * math.sin(ph - 1.6))}
        for name, s, off in (("front", "L", 0), ("back", "R", 0.4), ("front", "R", math.pi), ("back", "L", math.pi + 0.4)):
            sw = amp * math.sin(ph + off)
            up = max(0.0, math.cos(ph + off)) * lift_deg
            p[f"{name}1.{s}"] = swing(sw)
            p[f"{name}2.{s}"] = (up if name == "front" else -up, 0, 0)
            p[f"{name}3.{s}"] = (-up * 0.5 if name == "front" else up * 0.6, 0, 0)
        return p
    idle = []
    for f in range(0, 49, 8):
        ph = f / 48 * 2 * math.pi
        idle.append((f, {"chest": ((0, 0, 0), (0, 0, 0.008 * math.sin(ph))), "head": (0, 0, 12 * math.sin(ph * 0.5)),
                         "tail2": (0, 0, 15 * math.sin(ph)), "tail3": (0, 0, 20 * math.sin(ph - 0.8)), "tail4": (0, 0, 25 * math.sin(ph - 1.6)),
                         "jaw": (3 + 3 * math.sin(ph), 0, 0)}))
    c.action("Idle", idle)
    c.action("Walk", [(f, gait(f / 16 * 2 * math.pi, 30, 40, 0.02)) for f in range(0, 17, 2)])
    # Attack: crouch, rise on the hind legs, a swipe with the right paw, then the crushing bite
    crouch = {"hips": ((0, 0, 0), (0, 0.05, -0.12)), "chest": (6, 0, 0), "head": (-8, 0, 0),
              "back1.L": swing(-20), "back1.R": swing(-20), "back2.L": (-30, 0, 0), "back2.R": (-30, 0, 0)}
    rear = {"hips": ((-28, 0, 0), (0, -0.05, 0.05)), "chest": (-10, 0, 0), "neck": (15, 0, 0), "head": (10, 0, 0), "jaw": (35, 0, 0),
            "front1.R": swing(70), "front2.R": (-50, 0, 0), "front1.L": swing(40), "front2.L": (-30, 0, 0),
            "back1.L": swing(25), "back1.R": swing(25)}
    swipe = {"hips": ((-10, 0, 0), (0, -0.25, 0.0)), "chest": (12, 0, -10), "neck": (5, 0, 0), "head": (5, 0, 8), "jaw": (40, 0, 0),
             "front1.R": swing(-10), "front2.R": (10, 0, 0), "front1.L": swing(35), "front2.L": (-25, 0, 0)}
    bite = {"hips": ((0, 0, 0), (0, -0.3, -0.02)), "chest": (10, 0, 0), "neck": (10, 0, 0), "head": (10, 0, 0), "jaw": (0, 0, 0),
            "front1.L": swing(20), "front1.R": swing(20)}
    c.action("Attack", [(0, {}), (6, crouch), (10, rear), (13, swipe), (16, bite), (24, {})])
    side = {"hips": ((0, 85, 0), (0, 0, -0.42)), "neck": (0, 0, 20), "head": (10, 0, 20), "jaw": (20, 0, 0),
            "front1.L": swing(30), "front1.R": swing(10), "back1.L": swing(-20), "back1.R": swing(-35), "tail2": (0, 0, 20), "tail3": (0, 0, 15)}
    c.action("Die", [(0, {}), (6, {"hips": ((0, 30, 0), (0, 0, -0.15)), "chest": (8, 0, 0), "jaw": (30, 0, 0)}), (14, side), (24, side)])
    return c.finish()


BUILDERS = {
    "armadeira": build_armadeira, "coral": build_coral, "jararaca": build_jararaca,
    "piranha": build_piranha, "poraque": build_poraque, "sucuri": build_sucuri,
    "abelha": build_abelha, "jacare": build_jacare, "onca": build_onca,
}
