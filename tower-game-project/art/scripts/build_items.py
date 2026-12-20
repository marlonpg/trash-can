"""Equipment models. Each entry of ITEMS builds one item around the world origin.

Item conventions (the hero's sockets expect them):
  * weapons ("hand" sockets): origin = where the hand grips, blade/head along +Z,
    flat side facing Y. An axe's edge faces -Y.
  * helmets ("head" socket): origin = center of the head, face towards -Y.
    The hero's head is an ellipsoid of radii (0.085, 0.1, 0.11): helmets must enclose it.

To add an item: write a function here, add it to ITEMS, run make_models.py, then add the
base to ITEM_BASES in scripts/game_data.gd with "model": "<id>".
"""
import math

from common import (box, bezier, ellipsoid, lathe, place_along, prism, solidify, tube)


# ----------------------------------------------------------------------------- weapons

def facao(P):
    """Machete: the first weapon everyone in the cave has."""
    return [
        lathe("grip", [(-0.09, 0.017, 0.015), (0.0, 0.019, 0.016), (0.08, 0.017, 0.015)], P["WOOD"], segs=8),
        box("bolster", (0, 0, 0.088), (0.05, 0.022, 0.016), P["IRON"]),
        prism("blade", [(-0.02, 0.095), (0.022, 0.095), (0.032, 0.34), (0.042, 0.5), (0.026, 0.57),
                        (-0.006, 0.59), (-0.02, 0.5)], 0.006, P["RUST"]),
    ]


def adaga(P):
    """Dagger / hunting knife."""
    return [
        lathe("grip", [(-0.06, 0.014, 0.013), (0.06, 0.015, 0.014)], P["LEATHER_DARK"], segs=8),
        ellipsoid("pommel", (0, 0, -0.07), (0.02, 0.02, 0.018), P["BRONZE"], segs=8, rings=6),
        box("guard", (0, 0, 0.066), (0.08, 0.016, 0.012), P["BRONZE"], bevel=0.003),
        prism("blade", [(-0.017, 0.072), (0.017, 0.072), (0.013, 0.22), (0.0, 0.3), (-0.013, 0.22)],
              0.007, P["STEEL"]),
    ]


def espada(P):
    """Longsword."""
    return [
        lathe("grip", [(-0.1, 0.016, 0.016), (0.08, 0.018, 0.018)], P["LEATHER_DARK"], segs=8),
        ellipsoid("pommel", (0, 0, -0.12), (0.028, 0.028, 0.03), P["BRONZE"], segs=8, rings=6),
        box("guard", (0, 0, 0.095), (0.2, 0.03, 0.025), P["IRON_EDGE"], bevel=0.006),
        lathe("blade", [(0.105, 0.022, 0.005), (0.82, 0.019, 0.005), (0.91, 0.001, 0.001)], P["STEEL"], segs=4),
    ]


def lanca(P):
    """Spear: long wooden shaft, leaf-shaped iron head."""
    return [
        lathe("shaft", [(-0.75, 0.014, 0.014), (0.86, 0.016, 0.016)], P["WOOD"], segs=8),
        lathe("binding", [(0.8, 0.021, 0.021), (0.88, 0.019, 0.019)], P["LEATHER"], segs=8),
        prism("head", [(0.0, 0.86), (0.036, 0.96), (0.022, 1.08), (0.0, 1.16), (-0.022, 1.08), (-0.036, 0.96)],
              0.012, P["STEEL"]),
        lathe("butt", [(-0.8, 0.012, 0.012), (-0.74, 0.017, 0.017)], P["IRON"], segs=8),
    ]


def machado(P):
    """Bearded war axe; the edge faces -Y."""
    head = prism("head", [(0.0, 0.4), (0.05, 0.43), (0.12, 0.34), (0.15, 0.47), (0.13, 0.61), (0.05, 0.53),
                          (0.0, 0.55)], 0.014, P["IRON_EDGE"])
    head.rotation_euler.z = math.radians(-90)  # blade sticks out towards -Y
    spike = prism("spike", [(0.0, 0.45), (0.0, 0.52), (0.07, 0.485)], 0.012, P["IRON"])
    spike.rotation_euler.z = math.radians(90)  # back spike towards +Y
    return [
        lathe("haft", [(-0.13, 0.018, 0.016), (0.58, 0.017, 0.015)], P["WOOD"], segs=8),
        box("socket", (0, 0, 0.48), (0.045, 0.05, 0.12), P["IRON"], bevel=0.005),
        head, spike,
    ]


def clava(P):
    """Hardwood club with iron studs."""
    parts = [lathe("club", [(-0.13, 0.02, 0.02), (0.05, 0.022, 0.022), (0.3, 0.04, 0.04), (0.48, 0.055, 0.055),
                            (0.55, 0.045, 0.045), (0.58, 0.0, 0.0)], P["WOOD"], segs=10, smooth=True),
             lathe("wrap", [(-0.1, 0.024, 0.024), (0.04, 0.025, 0.025)], P["LEATHER"], segs=8)]
    for ring, z, r in ((0, 0.36, 0.045), (1, 0.47, 0.055)):
        for k in range(6):
            a = 2 * math.pi * (k + 0.5 * ring) / 6
            d = (math.cos(a), math.sin(a), 0.0)
            stud = lathe(f"stud{ring}{k}", [(0.0, 0.012, 0.012), (0.035, 0.001, 0.001)], P["IRON_EDGE"], segs=5)
            place_along(stud, (d[0] * r * 0.85, d[1] * r * 0.85, z), (d[0], d[1], z))
            parts.append(stud)
    return parts


def arco_curto(P):
    """Arco Curto: short recurve hunting bow of dark wood, palm-fiber bindings, bone tips.
    The bow lies in the XZ plane so its curve reads from the high camera: the grip is at the
    origin, the limbs sweep back towards -X (the string side, away from the hero's body when in
    the right hand) and the recurved tips flick forward again. ~1.1 m tip to tip."""
    def limb_pts(s):
        # s = +1 upper limb, -1 lower limb
        return [(-d, 0.0, z * s) for d, z in ((0.0, 0.065), (0.018, 0.17), (0.05, 0.28), (0.085, 0.38),
                                               (0.1, 0.44), (0.095, 0.49), (0.075, 0.525))]

    radii = [0.016, 0.015, 0.013, 0.011, 0.009, 0.0075, 0.006]
    parts = [lathe("grip", [(-0.085, 0.02, 0.017), (-0.06, 0.023, 0.02), (0.06, 0.023, 0.02),
                            (0.085, 0.02, 0.017)], P["WOOD"], segs=8)]
    for s in (1, -1):
        limb = tube(f"limb{s}", limb_pts(s), radii, P["WOOD"], segs=6)
        for v in limb.data.vertices:  # limbs are flat: wide across Y, thin in the bow plane
            v.co.y *= 1.5
        parts.append(limb)
        tip_base = limb_pts(s)[-1]
        tip = lathe(f"tip{s}", [(0.0, 0.009, 0.009), (0.03, 0.0035, 0.0035), (0.045, 0.0, 0.0)],
                    P["BONE"], segs=6)
        place_along(tip, (tip_base[0] - 0.003, 0.0, tip_base[2] - 0.006 * s),
                    (tip_base[0] + 0.035, 0.0, tip_base[2] + 0.03 * s))
        parts.append(tip)
        # palm-fiber lashing where the limb leaves the grip and below the tip
        parts.append(tube(f"lash{s}", [(-0.004, 0.0, 0.085 * s), (-0.012, 0.0, 0.13 * s)],
                          [0.019, 0.017], P["LEATHER"], segs=6, smooth=False))
        parts.append(tube(f"knot{s}", [(-0.098, 0.0, 0.425 * s), (-0.1, 0.0, 0.45 * s)],
                          [0.012, 0.011], P["LEATHER"], segs=6, smooth=False))
    # palm-fiber wrap on the grip and a short dangling tassel
    parts.append(lathe("wrap", [(-0.065, 0.026, 0.023), (-0.02, 0.027, 0.024), (0.02, 0.027, 0.024),
                                (0.065, 0.026, 0.023)], P["LEATHER"], segs=8))
    parts.append(tube("tassel", [(0.0, -0.024, -0.03), (0.0, -0.034, -0.08), (0.0, -0.03, -0.13)],
                      [0.006, 0.005, 0.002], P["LEATHER"], segs=4, smooth=False))
    # sinew string between the tips (on the -X side)
    top, bottom = limb_pts(1)[-1], limb_pts(-1)[-1]
    parts.append(tube("string", [(top[0] - 0.006, 0.0, top[2] - 0.004), (-0.08, 0.0, 0.0),
                                 (bottom[0] - 0.006, 0.0, bottom[2] + 0.004)],
                      [0.0035, 0.0035, 0.0035], P["BONE"], segs=4, smooth=False))
    return parts


def foice(P):
    """Foice: a grass sickle-scythe turned weapon. Gnarled wooden haft with a forked root end,
    wrapped in leather and blood-red rags, a bone knob at the top and a long curved blade that
    sticks out forward (-Y, like the axe's edge) and hooks down; the cutting edge is the inner
    (lower) curve. ~1.15 m haft, blade reaches ~0.5 m out from it."""
    top = 0.76
    # gnarled haft: a slightly crooked tube, thicker at the root end
    haft_pts = [(0.0, 0.0, -0.36), (0.008, 0.004, -0.22), (-0.004, -0.003, -0.05), (0.004, 0.006, 0.15),
                (-0.006, 0.0, 0.35), (0.004, -0.006, 0.55), (0.0, 0.0, top)]
    parts = [tube("haft", haft_pts, [0.026, 0.021, 0.019, 0.019, 0.018, 0.019, 0.022], P["WOOD"], segs=7,
                  smooth=False)]
    # forked root at the butt (like the concept's twisted branch end)
    for k, d in enumerate(((0.05, 0.02), (-0.045, -0.02))):
        parts.append(tube(f"root{k}", [(0.0, 0.0, -0.33), (d[0] * 0.6, d[1], -0.39), (d[0], d[1] * 1.5, -0.43)],
                          [0.016, 0.011, 0.005], P["WOOD"], segs=5, smooth=False))
    # blade: outline in XZ (x = distance out from the haft), rotated so it sticks out towards -Y
    spine = bezier((0.0, top + 0.02), (0.34, top + 0.08), (0.53, top - 0.36), 8)
    edge = bezier((0.53, top - 0.36), (0.27, top - 0.06), (0.0, top - 0.11), 8)
    outline = [(p.x, p.y) for p in spine] + [(p.x, p.y) for p in edge[1:-1]]
    blade = prism("blade", outline, 0.008, P["STEEL"])
    blade.rotation_euler.z = math.radians(-90)
    # dried blood smeared over the blade root, both faces
    # (on the cutting edge: it follows the edge curve between ~0.03 and ~0.33 m out)
    blood_out = bezier((0.03, top - 0.05), (0.2, top - 0.02), (0.34, top - 0.15), 5)
    blood_in = [p for p in bezier((0.53, top - 0.36), (0.27, top - 0.06), (0.0, top - 0.11), 11)
                if 0.03 < p.x < 0.33]
    blood = prism("blood", [(p.x, p.y) for p in blood_out] + [(p.x, p.y + 0.003) for p in blood_in],
                  0.0105, P["CLOAK"])
    blood.rotation_euler.z = math.radians(-90)
    parts += [blade, blood,
              # iron collar holding the blade to the haft
              lathe("collar", [(top - 0.13, 0.027, 0.027), (top + 0.03, 0.026, 0.026)], P["IRON"], segs=7),
              # bone knob (an animal skull) on top, leaning back
              ellipsoid("skull", (0.0, 0.03, top + 0.06), (0.042, 0.055, 0.045), P["BONE"], segs=8, rings=6,
                        smooth=False)]
    for k, s in enumerate((-1, 1)):  # two short antler spikes off the skull
        parts.append(tube(f"spike{k}", bezier((0.02 * s, 0.05, top + 0.08), (0.05 * s, 0.07, top + 0.13),
                                              (0.06 * s, 0.11, top + 0.15), 4),
                          [0.012, 0.009, 0.005, 0.001], P["BONE"], segs=5, smooth=False))
    # leather wraps along the haft (dark) and red rag bands
    for k, (z, m) in enumerate(((0.0, "LEATHER_DARK"), (0.07, "LEATHER_DARK"), (0.26, "CLOAK"),
                                (0.42, "LEATHER_DARK"), (top - 0.08, "CLOAK"), (-0.27, "CLOAK"))):
        parts.append(lathe(f"wrap{k}", [(z - 0.025, 0.025, 0.024), (z + 0.025, 0.025, 0.024)], P[m], segs=7))
    # torn red rags hanging from under the blade and from the lower band
    for k, (x, y, z, ln) in enumerate(((0.024, 0.01, top - 0.06, 0.24), (-0.02, 0.018, top - 0.07, 0.17),
                                      (0.022, -0.01, -0.25, 0.16))):
        rag = prism(f"rag{k}", [(-0.016, 0.0), (0.016, 0.0), (0.012, -ln * 0.7), (0.02, -ln),
                                (0.002, -ln * 0.8), (-0.012, -ln * 0.95)], 0.004, P["CLOAK"])
        rag.location = (x, y, z)
        rag.rotation_euler.z = math.atan2(y, x) + math.pi / 2
        parts.append(rag)
    # bone teeth hanging on cords from the skull
    for k, (x, ln) in enumerate(((0.035, 0.12), (-0.03, 0.08))):
        parts.append(tube(f"cord{k}", [(x, 0.035, top + 0.03), (x * 1.3, 0.045, top + 0.03 - ln)],
                          [0.003, 0.003], P["LEATHER"], segs=4, smooth=False))
        tooth = lathe(f"tooth{k}", [(0.0, 0.009, 0.009), (0.04, 0.0, 0.0)], P["BONE"], segs=5)
        place_along(tooth, (x * 1.3, 0.045, top + 0.03 - ln), (x * 1.3, 0.05, top - 0.02 - ln))
        parts.append(tooth)
    return parts


# ----------------------------------------------------------------------------- helmets

def helm_leather(P):
    """Capuz de Couro: leather coif with a riveted skullcap."""
    coif = ellipsoid("coif", (0, 0.01, 0.0), (0.118, 0.132, 0.142), P["LEATHER"], segs=16, rings=12, z_min=-0.8)
    import bmesh
    bm = bmesh.new()
    bm.from_mesh(coif.data)
    hole = [f for f in bm.faces if f.calc_center_median().y < -0.05
            and -0.075 < f.calc_center_median().z < 0.07 and abs(f.calc_center_median().x) < 0.072]
    bmesh.ops.delete(bm, geom=hole, context="FACES")
    bm.to_mesh(coif.data)
    bm.free()
    solidify(coif, 0.012)
    cap = ellipsoid("cap", (0, 0.01, 0.005), (0.124, 0.138, 0.148), P["LEATHER_DARK"], segs=16, rings=12, z_min=0.15)
    band = lathe("band", [(0.02, 0.123, 0.137, 0.01), (0.04, 0.12, 0.134, 0.01)], P["BRONZE"], segs=16,
                 cap_top=False, cap_bottom=False)
    solidify(band, 0.006)
    neck = lathe("neck", [(-0.1, 0.105, 0.12, 0.01), (-0.17, 0.15, 0.16, 0.015)], P["LEATHER"], segs=16,
                 cap_top=False, cap_bottom=False, smooth=True)
    solidify(neck, 0.01)
    return [coif, cap, band, neck]


def helm_iron(P):
    """Elmo de Ferro: conical nasal helm with a mail aventail."""
    dome = lathe("dome", [(-0.025, 0.12, 0.135), (0.04, 0.122, 0.137), (0.1, 0.1, 0.112), (0.15, 0.055, 0.062),
                          (0.19, 0.004, 0.004)], P["IRON"], segs=16, cap_bottom=False, smooth=True)
    solidify(dome, 0.008)
    rim = lathe("rim", [(-0.035, 0.125, 0.14), (-0.005, 0.126, 0.141)], P["BRONZE"], segs=16,
                cap_top=False, cap_bottom=False)
    solidify(rim, 0.008)
    ribs = []
    for k, a in enumerate((0, math.pi / 2, math.pi, 3 * math.pi / 2)):
        x, y = math.sin(a), -math.cos(a)
        rib = box(f"rib{k}", (0, 0, 0), (0.014, 0.008, 0.15), P["IRON_EDGE"])
        place_along(rib, (x * 0.125, y * 0.139, 0.01), (x * 0.01, y * 0.01, 0.19))
        rib.location = (x * 0.09, y * 0.1, 0.1)
        ribs.append(rib)
    nasal = box("nasal", (0, -0.147, -0.05), (0.022, 0.012, 0.1), P["IRON_EDGE"], bevel=0.003)
    mail = lathe("aventail", [(-0.02, 0.123, 0.137), (-0.15, 0.145, 0.155)], P["MAIL"], segs=14,
                 cap_top=False, cap_bottom=False, start=math.radians(40), sweep=math.radians(280), smooth=True)
    solidify(mail, 0.008)
    return [dome, rim, nasal, mail] + ribs


def helm_horned(P):
    """Elmo Cornudo: a great helm with bull horns and embers behind the eye slit."""
    shell = lathe("shell", [(-0.15, 0.13, 0.145), (0.04, 0.132, 0.147), (0.1, 0.122, 0.135), (0.145, 0.08, 0.09),
                            (0.16, 0.0, 0.0)], P["IRON"], segs=12, cap_bottom=False)
    solidify(shell, 0.01)
    parts = [shell,
             box("brow", (0, -0.152, 0.05), (0.2, 0.022, 0.022), P["IRON_EDGE"], bevel=0.004),
             box("cheek", (0, -0.152, 0.005), (0.2, 0.02, 0.02), P["IRON_EDGE"], bevel=0.004),
             box("cross", (0, -0.158, -0.03), (0.022, 0.018, 0.22), P["IRON_EDGE"], bevel=0.004),
             box("embers", (0, -0.14, 0.028), (0.13, 0.006, 0.012), P["EYES"]),
             lathe("trim", [(-0.155, 0.134, 0.149), (-0.13, 0.134, 0.149)], P["BRONZE"], segs=12,
                   cap_top=False, cap_bottom=False)]
    for s in (-1, 1):
        pts = bezier((0.11 * s, 0.0, 0.07), (0.27 * s, 0.0, 0.06), (0.25 * s, -0.08, 0.27), 8)
        parts.append(tube(f"horn{s}", pts, [0.032 - 0.0042 * i for i in range(8)], P["BONE"], segs=8))
    return parts


ITEMS = {
    # id: (builder, slot)   slot is informational; the game decides the socket from the item base
    "facao": (facao, "weapon"),
    "adaga": (adaga, "weapon"),
    "espada": (espada, "weapon"),
    "lanca": (lanca, "weapon"),
    "machado": (machado, "weapon"),
    "clava": (clava, "weapon"),
    "arco_curto": (arco_curto, "weapon"),
    "foice": (foice, "weapon"),
    "helm_leather": (helm_leather, "helmet"),
    "helm_iron": (helm_iron, "helmet"),
    "helm_horned": (helm_horned, "helmet"),
}

# body equipment (armor, gloves, pants, boots, amulets, rings): pieces tagged with bones,
# see body_gear.py
import body_gear  # noqa: E402

for _id, (_builder, _slot) in body_gear.GEAR.items():
    ITEMS[_id] = (body_gear.with_extra(_builder), _slot)


def helm_bronze(P):
    """Elmo de Bronze: the nasal helm cast in bronze, with a bronze mail aventail."""
    return helm_iron(body_gear.bronze(P))


def helm_scale(P):
    """Elmo de Escamas: a green scaled helm with a ridge of jacaré spikes over the crown."""
    S = body_gear.scales(P)
    parts = helm_iron(S)
    for k in range(5):  # osteoderms from the brow back over the top
        a = math.radians(-60 + k * 30)
        base = (0.0, math.sin(a) * 0.118, 0.04 + math.cos(a) * 0.115)
        tip = (0.0, math.sin(a) * 0.15, 0.04 + math.cos(a) * 0.16)
        sp = lathe(f"spike{k}", [(0, 0.018, 0.012), (0.05, 0.002, 0.002)], S["SCALE_EDGE"], segs=6)
        place_along(sp, base, tip)
        parts.append(sp)
    return parts


ITEMS["helm_bronze"] = (body_gear.with_extra(helm_bronze), "helmet")
ITEMS["helm_scale"] = (body_gear.with_extra(helm_scale), "helmet")
