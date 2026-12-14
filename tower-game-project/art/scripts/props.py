"""Static jungle props for the tower floors (no rig). Each builder returns one joined object.
Exported by make_models.make_props() to assets/models/props/<id>.glb; main.gd scatters them
with random rotation and scale per floor theme.

Kept LOW so they never hide the hero from the high diagonal camera: no canopies, trees are
trunks with broken tops, lianas and a few bare branches (the canopy is "above the screen").

    kapok      giant trunk with buttress roots (sumaúma), lianas hanging
    dead_tree  twisted dead tree, bare branches
    stump      broken stump with shelf fungus
    log        fallen trunk with moss and shelf fungus
    rock       mossy boulder
    roots      gnarled surface roots crawling over the ground
    fern       ground fern, arching fronds with leaflets
    mushrooms  cluster of pale glowing mushrooms
    reeds      clump of reeds / sedge for the water
    skeleton   remains of a climber: skull, ribs, long bones
"""
import math
import random

from common import ellipsoid, join, mat, prism, tube
from mathutils import Vector


def _mats():
    return {
        "bark": mat("Bark", (0.05, 0.036, 0.024), 0.0, 0.9),
        "bark_dark": mat("BarkDark", (0.025, 0.018, 0.012), 0.0, 0.9),
        "wood": mat("DeadWood", (0.1, 0.085, 0.065), 0.0, 0.85),
        "moss": mat("Moss", (0.035, 0.06, 0.015), 0.0, 1.0),
        "liana": mat("Liana", (0.03, 0.04, 0.015), 0.0, 0.9),
        "fern": mat("Fern", (0.022, 0.06, 0.016), 0.0, 0.8),
        "fern_dark": mat("FernDark", (0.012, 0.035, 0.01), 0.0, 0.8),
        "fungus": mat("Fungus", (0.22, 0.13, 0.05), 0.0, 0.7),
        "rock": mat("Rock", (0.06, 0.058, 0.055), 0.0, 0.85),
        "glow": mat("ShroomGlow", (0.3, 0.9, 0.75), 0.0, 0.5, emit=(0.25, 0.9, 0.7), strength=3.0),
        "stem": mat("ShroomStem", (0.35, 0.33, 0.28), 0.0, 0.6),
        "reed": mat("Reed", (0.07, 0.085, 0.03), 0.0, 0.8),
        "bone": mat("OldBone", (0.32, 0.29, 0.22), 0.0, 0.7),
    }


def _bumpy_tube(name, points, radii, material, rnd, wobble=0.15, segs=9):
    ob = tube(name, points, radii, material, segs=segs)
    for v in ob.data.vertices:  # irregular bark
        v.co += Vector((rnd.uniform(-1, 1), rnd.uniform(-1, 1), rnd.uniform(-0.3, 0.3))) * wobble * 0.04
    return ob


def _branch(name, start, direction, length, r0, material, rnd, bend=0.3, n=4):
    pts = [Vector(start)]
    d = Vector(direction).normalized()
    for i in range(1, n + 1):
        d = (d + Vector((rnd.uniform(-bend, bend), rnd.uniform(-bend, bend), rnd.uniform(-bend * 0.5, bend * 0.6)))).normalized()
        pts.append(pts[-1] + d * length / n)
    radii = [r0 * (1 - i / (n + 0.6)) for i in range(n + 1)]
    radii[-1] = r0 * 0.12
    return tube(name, pts, radii, material, segs=6), pts


def _liana(name, top, length, material, rnd):
    pts = [Vector(top)]
    for i in range(1, 6):
        pts.append(Vector(top) + Vector((rnd.uniform(-0.12, 0.12), rnd.uniform(-0.12, 0.12), -length * i / 5)))
    return tube(name, pts, [0.025] * 6, material, segs=5)


def build_kapok(rnd):
    M = _mats()
    obs = []
    H = 4.2
    trunk = [Vector((rnd.uniform(-0.06, 0.06), rnd.uniform(-0.06, 0.06), z)) for z in (0.0, 0.8, 1.8, 2.8, H)]
    obs.append(_bumpy_tube("Trunk", trunk, [0.55, 0.42, 0.36, 0.32, 0.27], M["bark"], rnd, 0.6, 12))
    # buttress roots: tall thin fins radiating out (sumaúma)
    for k in range(6):
        a = k * math.tau / 6 + rnd.uniform(-0.25, 0.25)
        reach = rnd.uniform(1.0, 1.6)
        h = rnd.uniform(1.2, 1.9)
        fin = prism(f"Buttress{k}", [(0.2, 0.0), (reach, 0.0), (reach * 0.75, 0.1), (0.35, h * 0.6), (0.25, h)], 0.12, M["bark"])
        fin.rotation_euler = (0, 0, a)
        obs.append(fin)
    # broken top + a few thick branches leaving the screen
    obs.append(ellipsoid("TopBreak", (trunk[-1].x, trunk[-1].y, H), (0.27, 0.27, 0.12), M["bark_dark"], 8, 5))
    for k in range(3):
        a = rnd.uniform(0, math.tau)
        br, pts = _branch(f"Branch{k}", (trunk[3].x, trunk[3].y, rnd.uniform(2.6, 3.8)), (math.cos(a), math.sin(a), 0.6),
                          rnd.uniform(1.0, 1.6), 0.13, M["bark"], rnd)
        obs.append(br)
        if rnd.random() < 0.8:
            obs.append(_liana(f"BranchLiana{k}", pts[-2], rnd.uniform(1.4, 2.4), M["liana"], rnd))
    for k in range(4):  # lianas down the trunk
        a = rnd.uniform(0, math.tau)
        obs.append(_liana(f"Liana{k}", (0.3 * math.cos(a), 0.3 * math.sin(a), H - 0.2), rnd.uniform(2.0, 3.5), M["liana"], rnd))
    for k in range(5):  # moss patches
        a = rnd.uniform(0, math.tau)
        z = rnd.uniform(0.2, 2.5)
        obs.append(ellipsoid(f"Moss{k}", (0.42 * math.cos(a) * (1 - z / 6), 0.42 * math.sin(a) * (1 - z / 6), z), (0.2, 0.2, 0.25), M["moss"], 6, 4))
    return join(obs, "kapok")


def build_dead_tree(rnd):
    M = _mats()
    obs = []
    H = rnd.uniform(2.6, 3.2)
    lean = Vector((rnd.uniform(-0.3, 0.3), rnd.uniform(-0.3, 0.3), 0))
    trunk = [Vector((0, 0, 0)), lean * 0.2 + Vector((0, 0, H * 0.35)), lean * 0.6 + Vector((0, 0, H * 0.7)), lean + Vector((0, 0, H))]
    obs.append(_bumpy_tube("Trunk", trunk, [0.24, 0.17, 0.12, 0.05], M["wood"], rnd, 0.5, 8))
    for k in range(4):  # roots clawing the ground
        a = k * math.tau / 4 + rnd.uniform(-0.4, 0.4)
        obs.append(tube(f"Root{k}", [(0, 0, 0.25), (0.35 * math.cos(a), 0.35 * math.sin(a), 0.08), (0.7 * math.cos(a), 0.7 * math.sin(a), -0.05)],
                        [0.1, 0.06, 0.02], M["wood"], segs=6))
    for k in range(rnd.randint(3, 5)):
        t = rnd.uniform(0.4, 0.9)
        start = trunk[1].lerp(trunk[3], t)
        a = rnd.uniform(0, math.tau)
        br, pts = _branch(f"Branch{k}", start, (math.cos(a), math.sin(a), rnd.uniform(0.3, 0.9)), rnd.uniform(0.7, 1.4), 0.07, M["wood"], rnd, 0.45)
        obs.append(br)
        twig, _ = _branch(f"Twig{k}", pts[2], (math.cos(a + 0.8), math.sin(a + 0.8), 0.5), 0.45, 0.03, M["wood"], rnd, 0.5, 3)
        obs.append(twig)
    return join(obs, "dead_tree")


def build_stump(rnd):
    M = _mats()
    obs = [_bumpy_tube("Stump", [(0, 0, 0), (0, 0, 0.45), (0.03, 0, 0.75)], [0.42, 0.36, 0.33], M["bark"], rnd, 0.8, 11)]
    for k in range(7):  # jagged broken top
        a = k * math.tau / 7
        h = rnd.uniform(0.05, 0.3)
        obs.append(tube(f"Splinter{k}", [(0.27 * math.cos(a), 0.27 * math.sin(a), 0.72), (0.25 * math.cos(a), 0.25 * math.sin(a), 0.75 + h)],
                        [0.07, 0.01], M["wood"], segs=4))
    for k in range(4):
        a = rnd.uniform(0, math.tau)
        z = rnd.uniform(0.15, 0.6)
        obs.append(ellipsoid(f"Shelf{k}", (0.4 * math.cos(a), 0.4 * math.sin(a), z), (0.14, 0.14, 0.03), M["fungus"], 8, 4))
    for k in range(3):
        a = k * math.tau / 3 + 0.5
        obs.append(tube(f"Root{k}", [(0, 0, 0.3), (0.5 * math.cos(a), 0.5 * math.sin(a), 0.06), (0.9 * math.cos(a), 0.9 * math.sin(a), -0.05)],
                        [0.14, 0.08, 0.03], M["bark"], segs=6))
    return join(obs, "stump")


def build_log(rnd):
    M = _mats()
    L = rnd.uniform(2.4, 3.0)
    obs = [_bumpy_tube("Log", [(-L / 2, 0, 0.28), (-L / 6, 0.03, 0.3), (L / 6, -0.02, 0.29), (L / 2, 0, 0.26)], [0.3, 0.32, 0.3, 0.27], M["bark"], rnd, 0.7, 10)]
    for x in (-L / 2, L / 2):  # broken ends with pale wood
        obs.append(ellipsoid(f"End{x}", (x, 0, 0.27), (0.04, 0.26, 0.24), M["wood"], 8, 6))
    for k in range(6):
        x = rnd.uniform(-L / 2.5, L / 2.5)
        obs.append(ellipsoid(f"Moss{k}", (x, rnd.uniform(-0.1, 0.1), 0.52), (rnd.uniform(0.2, 0.4), 0.2, 0.08), M["moss"], 7, 4))
    for k in range(4):
        x = rnd.uniform(-L / 2.5, L / 2.5)
        side = rnd.choice((-1, 1))
        obs.append(ellipsoid(f"Shelf{k}", (x, 0.3 * side, rnd.uniform(0.2, 0.4)), (0.12, 0.1, 0.025), M["fungus"], 7, 4))
    return join(obs, "log")


def build_rock(rnd):
    M = _mats()
    rock = ellipsoid("Rock", (0, 0, 0.25), (0.6, 0.48, 0.38), M["rock"], 9, 6, smooth=False)
    for v in rock.data.vertices:
        v.co += Vector((rnd.uniform(-1, 1), rnd.uniform(-1, 1), rnd.uniform(-0.6, 0.6))) * 0.09
        v.co.z = max(v.co.z, -0.05)
    moss = ellipsoid("RockMoss", (0.05, 0, 0.5), (0.45, 0.36, 0.14), M["moss"], 8, 5, z_min=0.0)
    return join([rock, moss], "rock")


def build_roots(rnd):
    M = _mats()
    obs = []
    for k in range(5):
        a = rnd.uniform(0, math.tau)
        start = Vector((rnd.uniform(-0.3, 0.3), rnd.uniform(-0.3, 0.3), 0.0))
        pts = [start]
        d = Vector((math.cos(a), math.sin(a), 0))
        for i in range(5):
            d = (d + Vector((rnd.uniform(-0.5, 0.5), rnd.uniform(-0.5, 0.5), 0))).normalized()
            p = pts[-1] + d * 0.35
            p.z = 0.06 + 0.05 * math.sin(i * 1.7 + k)  # rising in and out of the soil
            pts.append(p)
        pts[-1].z = -0.04
        obs.append(tube(f"Root{k}", pts, [0.09, 0.08, 0.07, 0.06, 0.04, 0.02], M["bark"], segs=6))
    return join(obs, "roots")


def build_fern(rnd):
    M = _mats()
    obs = []
    n = 9
    for k in range(n):
        a = k * math.tau / n + rnd.uniform(-0.2, 0.2)
        L = rnd.uniform(0.7, 1.0)
        d = Vector((math.cos(a), math.sin(a), 0))
        pts = [Vector((0, 0, 0.05)), d * L * 0.35 + Vector((0, 0, 0.42)), d * L * 0.7 + Vector((0, 0, 0.45)), d * L + Vector((0, 0, 0.22))]
        obs.append(tube(f"Rachis{k}", pts, [0.015, 0.012, 0.008, 0.003], M["fern_dark"], segs=4))
        side = Vector((-d.y, d.x, 0))
        for j in range(1, 9):  # leaflets along the frond, shorter toward the tip
            t = j / 9
            seg = min(int(t * 3), 2)
            p = pts[seg].lerp(pts[seg + 1], t * 3 - seg)
            ll = 0.16 * (1 - t * 0.7)
            for sgn in (1, -1):
                tip = p + side * sgn * ll + d * ll * 0.4 + Vector((0, 0, -ll * 0.3))
                leaf = tube(f"Leaflet{k}_{j}_{sgn}", [p, p.lerp(tip, 0.5) + Vector((0, 0, 0.01)), tip], [0.022, 0.02, 0.002],
                            M["fern"] if (j + k) % 3 else M["fern_dark"], segs=3)
                for v in leaf.data.vertices:  # flatten into a leaf blade
                    v.co.z = p.z + (v.co.z - p.z) * 0.35 + (v.co - p).length * -0.15
                obs.append(leaf)
    return join(obs, "fern")


def build_mushrooms(rnd):
    M = _mats()
    obs = []
    for k in range(rnd.randint(5, 8)):
        x, y = rnd.uniform(-0.35, 0.35), rnd.uniform(-0.35, 0.35)
        h = rnd.uniform(0.08, 0.28)
        r = h * rnd.uniform(0.4, 0.7)
        lean = Vector((rnd.uniform(-0.04, 0.04), rnd.uniform(-0.04, 0.04), 0))
        obs.append(tube(f"Stem{k}", [(x, y, 0), Vector((x, y, h)) + lean], [r * 0.22, r * 0.18], M["stem"], segs=6))
        obs.append(ellipsoid(f"Cap{k}", tuple(Vector((x, y, h)) + lean), (r, r, r * 0.45), M["glow"], 9, 5, z_min=-0.15))
    return join(obs, "mushrooms")


def build_reeds(rnd):
    M = _mats()
    obs = []
    for k in range(rnd.randint(12, 18)):
        x, y = rnd.uniform(-0.4, 0.4), rnd.uniform(-0.4, 0.4)
        h = rnd.uniform(0.7, 1.4)
        bend = Vector((rnd.uniform(-0.25, 0.25), rnd.uniform(-0.25, 0.25), 0))
        obs.append(tube(f"Reed{k}", [(x, y, -0.1), Vector((x, y, h * 0.6)) + bend * 0.3, Vector((x, y, h)) + bend], [0.022, 0.014, 0.002], M["reed"], segs=4))
        if rnd.random() < 0.3:  # seed head
            obs.append(ellipsoid(f"Head{k}", tuple(Vector((x, y, h * 0.85)) + bend * 0.75), (0.025, 0.025, 0.08), M["bark"], 5, 4))
    return join(obs, "reeds")


def build_skeleton(rnd):
    M = _mats()
    obs = [ellipsoid("Skull", (0.0, -0.55, 0.1), (0.09, 0.11, 0.09), M["bone"], 9, 7),
           ellipsoid("Jaw", (0.0, -0.63, 0.04), (0.06, 0.05, 0.025), M["bone"], 7, 4)]
    for s in (1, -1):
        obs.append(ellipsoid(f"Eye{s}", (0.035 * s, -0.645, 0.11), (0.025, 0.012, 0.022), M["bark_dark"], 6, 4))
    obs.append(tube("Spine", [(0, -0.45, 0.06), (0.02, -0.2, 0.06), (0, 0.1, 0.05)], [0.022, 0.022, 0.02], M["bone"], segs=5))
    for k in range(6):  # caved-in ribs
        y = -0.38 + k * 0.06
        for s in (1, -1):
            obs.append(tube(f"Rib{k}{s}", [(0.0, y, 0.07), (0.12 * s, y + 0.02, 0.1), (0.17 * s, y + 0.04, 0.02)], [0.012, 0.011, 0.008], M["bone"], segs=4))
    obs.append(ellipsoid("Pelvis", (0, 0.13, 0.05), (0.12, 0.06, 0.05), M["bone"], 8, 5))
    for k, (a, b) in enumerate((((0.08, 0.17, 0.03), (0.2, 0.6, 0.03)), ((-0.08, 0.17, 0.03), (-0.3, 0.55, 0.03)),
                                ((0.2, -0.3, 0.03), (0.5, -0.2, 0.03)), ((-0.18, -0.3, 0.03), (-0.35, -0.05, 0.03)))):
        obs.append(tube(f"LongBone{k}", [a, b], [0.02, 0.018], M["bone"], segs=5))
        obs.append(ellipsoid(f"Knob{k}", b, (0.03,) * 3, M["bone"], 5, 4))
    return join(obs, "skeleton")


BUILDERS = {
    "kapok": build_kapok, "dead_tree": build_dead_tree, "stump": build_stump, "log": build_log,
    "rock": build_rock, "roots": build_roots, "fern": build_fern, "mushrooms": build_mushrooms,
    "reeds": build_reeds, "skeleton": build_skeleton,
}
