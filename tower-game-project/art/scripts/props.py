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

Barrier props (main.gd / forest.gd line the edges of the paths with them instead of walls):
    bush       dense undergrowth clump with big drooping tropical leaves (~1.4 m)
    thicket    tangle of saplings, lianas and undergrowth: the "wall" of the forest (~2.8 m)
    boulders   cluster of mossy boulders

Floor exit:
    stairs_gate  rock outcrop at the forest edge with a carved stone arch and steps climbing into
                 a pitch-black passage (the stairs to the next floor). Faces -Y (Godot +Z, toward
                 the clearing); the doorway is at x=0, y=0. ~6 m wide, ~4 m tall. main.gd adds the
                 rune glow (locked red / open blue) and the braziers.

Landmark clearings (main.gd places one set piece in a few glades of floors 2-4):
    tapper_hut   collapsed rubber tapper's shelter (tapiri): posts, sagging thatch, hammock, latex bucket
    spider_web   two sticks with a big orb web and egg sacs (armadeira nest)
    stilt_ruin   broken stilt house (palafita) standing in the water
    canoe_wreck  half-sunk dugout canoe with a paddle
    hive_tree    dead giant trunk with glowing honeycombs hanging under a branch
    urns         Marajoara funeral urns with painted bands, one broken

Boss floor:
    totem        carved stone totem (~1.8 m): jaguar face below, owl face above, a sun crown; ember eyes
"""
import math
import random

import bmesh

from common import box, ellipsoid, join, lathe, mat, new_obj, prism, solidify, tube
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
        "leaf": mat("Leaf", (0.022, 0.055, 0.014), 0.0, 0.55),
        "leaf_dark": mat("LeafDark", (0.01, 0.03, 0.008), 0.0, 0.6),
        "leaf_old": mat("LeafOld", (0.06, 0.05, 0.012), 0.0, 0.7),
        "foliage": mat("Foliage", (0.006, 0.02, 0.005), 0.0, 1.0),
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


def _leaf(name, base, direction, length, width, material, rnd, droop=0.5, n=6):
    """Broad tropical leaf (heliconia / sororoca style): a curved blade that droops at the tip."""
    d = Vector(direction).normalized()
    flat = Vector((d.x, d.y, 0))
    flat = flat.normalized() if flat.length > 1e-4 else Vector((1, 0, 0))
    side = Vector((-flat.y, flat.x, 0))
    bm = bmesh.new()
    rows = []
    for i in range(n + 1):
        t = i / n
        c = Vector(base) + d * length * t + Vector((0, 0, -droop * length * t * t))
        w = width * math.sin(math.pi * min(t * 1.15, 1.0)) * (1 - 0.2 * t)
        fold = Vector((0, 0, -0.25 * w))  # blade folds down from the midrib
        rows.append((bm.verts.new(c + side * w + fold), bm.verts.new(c), bm.verts.new(c - side * w + fold)))
    for i in range(n):
        a, b = rows[i], rows[i + 1]
        bm.faces.new((a[0], b[0], b[1], a[1]))
        bm.faces.new((a[1], b[1], b[2], a[2]))
    ob = new_obj(name, bm, material, smooth=True)
    for v in ob.data.vertices:
        v.co.z += rnd.uniform(-0.01, 0.01)
    return ob


def _clumps(obs, M, rnd, count, spread, height, size, prefix="Clump"):
    """Faceted foliage masses (low-poly, catches the torch on its facets)."""
    for k in range(count):
        a = rnd.uniform(0, math.tau)
        r = rnd.uniform(0, spread)
        sz = size * rnd.uniform(0.7, 1.2)
        ob = ellipsoid(f"{prefix}{k}", (r * math.cos(a), r * math.sin(a), rnd.uniform(height * 0.35, height * 0.7)),
                       (sz, sz * rnd.uniform(0.8, 1.1), sz * rnd.uniform(0.6, 0.85)), M["foliage"] if k % 3 else M["leaf_dark"], 8, 6, smooth=False)
        for v in ob.data.vertices:
            v.co += Vector((rnd.uniform(-1, 1), rnd.uniform(-1, 1), rnd.uniform(-1, 1))) * sz * 0.18
            v.co.z = max(v.co.z, 0.0)
        obs.append(ob)


def build_bush(rnd):
    M = _mats()
    obs = []
    _clumps(obs, M, rnd, 5, 0.35, 1.0, 0.38)
    for k in range(30):  # big leaves bursting out of the mass, mostly outward and down
        a = k * math.tau / 30 * 3 + rnd.uniform(-0.3, 0.3)
        h = rnd.uniform(0.25, 1.3)
        r0 = rnd.uniform(0.1, 0.4)
        base = (r0 * math.cos(a), r0 * math.sin(a), h)
        mat_ = (M["leaf"], M["leaf_dark"], M["leaf"], M["leaf_old"])[k % 4]
        obs.append(_leaf(f"Leaf{k}", base, (math.cos(a), math.sin(a), rnd.uniform(0.2, 0.7)), rnd.uniform(0.5, 0.85),
                         rnd.uniform(0.12, 0.2), mat_, rnd, droop=rnd.uniform(0.3, 0.8)))
    return join(obs, "bush")


def build_thicket(rnd):
    M = _mats()
    obs = []
    trunks = []
    for k in range(rnd.randint(4, 6)):  # slender saplings, leaning, broken tops
        a = rnd.uniform(0, math.tau)
        r = rnd.uniform(0.1, 0.8)
        base = Vector((r * math.cos(a), r * math.sin(a), 0))
        H = rnd.uniform(2.0, 3.1)
        lean = Vector((rnd.uniform(-0.35, 0.35), rnd.uniform(-0.35, 0.35), 0))
        pts = [base, base + lean * 0.3 + Vector((0, 0, H * 0.4)), base + lean * 0.7 + Vector((0, 0, H * 0.75)), base + lean + Vector((0, 0, H))]
        rad = rnd.uniform(0.07, 0.13)
        obs.append(_bumpy_tube(f"Sapling{k}", pts, [rad * 1.3, rad, rad * 0.8, rad * 0.35], M["bark"] if k % 2 else M["wood"], rnd, 0.4, 7))
        trunks.append(pts)
        for j in range(rnd.randint(2, 4)):  # leaf sprays high up
            p = pts[2].lerp(pts[3], rnd.uniform(0.0, 1.0))
            la = rnd.uniform(0, math.tau)
            obs.append(_leaf(f"TopLeaf{k}_{j}", p, (math.cos(la), math.sin(la), 0.4), rnd.uniform(0.5, 0.9), rnd.uniform(0.12, 0.22),
                             M["leaf"] if j % 2 else M["leaf_dark"], rnd, droop=0.7))
    for k in range(4):  # lianas sagging between the saplings
        a, b = rnd.sample(trunks, 2)
        p0 = a[rnd.randint(1, 3)]
        p1 = b[rnd.randint(1, 3)]
        mid = p0.lerp(p1, 0.5) + Vector((0, 0, -rnd.uniform(0.4, 0.9)))
        pts = [p0.lerp(mid, t) if t < 1 else mid for t in (0.0, 0.5, 1.0)] + [mid.lerp(p1, 0.5), p1]
        obs.append(tube(f"Liana{k}", pts, [0.03] * len(pts), M["liana"], segs=5))
    _clumps(obs, M, rnd, 8, 0.8, 1.2, 0.4, "Under")
    for k in range(40):  # undergrowth leaves covering the foot
        a = rnd.uniform(0, math.tau)
        r0 = rnd.uniform(0.2, 1.0)
        obs.append(_leaf(f"Leaf{k}", (r0 * math.cos(a), r0 * math.sin(a), rnd.uniform(0.2, 1.3)), (math.cos(a), math.sin(a), 0.4),
                         rnd.uniform(0.5, 0.9), rnd.uniform(0.13, 0.2), (M["leaf"], M["leaf_dark"], M["leaf_old"])[k % 3], rnd,
                         droop=rnd.uniform(0.4, 0.9)))
    return join(obs, "thicket")


def build_boulders(rnd):
    M = _mats()
    obs = []
    for k in range(rnd.randint(3, 4)):
        a = rnd.uniform(0, math.tau)
        r = 0.0 if k == 0 else rnd.uniform(0.5, 0.9)
        sz = 0.75 if k == 0 else rnd.uniform(0.3, 0.5)
        c = (r * math.cos(a), r * math.sin(a), sz * 0.45)
        rock = ellipsoid(f"Boulder{k}", c, (sz, sz * rnd.uniform(0.7, 0.95), sz * rnd.uniform(0.7, 0.95)), M["rock"], 9, 7, smooth=False)
        for v in rock.data.vertices:
            v.co += Vector((rnd.uniform(-1, 1), rnd.uniform(-1, 1), rnd.uniform(-0.6, 0.6))) * sz * 0.14
            v.co.z = max(v.co.z, -0.05)
        obs.append(rock)
        obs.append(ellipsoid(f"BoulderMoss{k}", (c[0], c[1], c[2] + sz * 0.55), (sz * 0.75, sz * 0.65, sz * 0.25), M["moss"], 8, 5, z_min=0.0))
    for k in range(5):
        a = rnd.uniform(0, math.tau)
        obs.append(_leaf(f"Leaf{k}", (0.8 * math.cos(a), 0.8 * math.sin(a), 0.1), (math.cos(a), math.sin(a), 0.6),
                         0.5, 0.12, M["leaf"], rnd, droop=0.6))
    return join(obs, "boulders")


def _rock(name, center, radii, material, rnd, jag=0.16, segs=9, rings=7):
    r = ellipsoid(name, center, radii, material, segs, rings, smooth=False)
    for v in r.data.vertices:
        v.co += Vector((rnd.uniform(-1, 1), rnd.uniform(-1, 1), rnd.uniform(-0.7, 0.7))) * min(radii) * jag
        v.co.z = max(v.co.z, -0.1)
    return r


def build_stairs_gate(rnd):
    M = _mats()
    stone = mat("CarvedStone", (0.075, 0.068, 0.058), 0.0, 0.9)
    void = mat("Void", (0.0, 0.0, 0.0), 0.0, 1.0)
    obs = []
    # the outcrop: big jagged masses around a tunnel
    for side in (-1, 1):
        obs.append(_rock(f"Mass{side}", (side * 2.25, 1.0, 1.5), (1.45, 1.6, 1.75), M["rock"], rnd))
        obs.append(_rock(f"Shoulder{side}", (side * 3.2, 0.5, 0.6), (0.9, 1.0, 0.8), M["rock"], rnd))
        obs.append(_rock(f"Rubble{side}", (side * 1.55, -0.75, 0.2), (0.35, 0.3, 0.25), M["rock"], rnd))
    obs.append(_rock("Crown", (0.0, 1.1, 3.35), (2.7, 1.7, 1.0), M["rock"], rnd))
    obs.append(_rock("Back", (0.0, 2.9, 1.8), (2.8, 1.3, 2.0), M["rock"], rnd))
    # the tunnel: walls, ceiling, and blackness at the end
    for side in (-1, 1):
        obs.append(box(f"TunnelWall{side}", (side * 0.95, 0.65, 1.3), (0.35, 1.3, 2.6), M["rock"]))
    obs.append(box("TunnelRoof", (0.0, 0.65, 2.55), (2.2, 1.3, 0.3), M["rock"]))
    obs.append(box("Void", (0.0, 1.25, 1.3), (1.7, 0.1, 2.7), void))
    # three worn steps, then the stairs vanish into the dark
    for k in range(3):
        h = 0.14 + k * 0.2
        obs.append(box(f"Step{k}", (0.0, -0.5 + k * 0.32, h * 0.5), (1.5, 0.34, h), stone, bevel=0.02))
    obs.append(box("StepsInDark", (0.0, 0.85, 0.55), (1.5, 0.7, 1.1), void))
    # carved frame
    for side in (-1, 1):
        obs.append(box(f"Pillar{side}", (side * 0.98, -0.12, 1.3), (0.42, 0.5, 2.6), stone, bevel=0.05))
        obs.append(box(f"PillarBase{side}", (side * 0.98, -0.12, 0.12), (0.56, 0.62, 0.24), stone, bevel=0.04))
    obs.append(box("Lintel", (0.0, -0.14, 2.78), (2.6, 0.62, 0.42), stone, bevel=0.05))
    obs.append(box("Keystone", (0.0, -0.2, 3.08), (0.6, 0.5, 0.36), stone, bevel=0.04))
    # the jungle taking it back: moss, lianas, roots, leaves
    obs.append(ellipsoid("MossCrown", (0.2, 0.9, 4.1), (2.2, 1.4, 0.35), M["moss"], 10, 6, z_min=0.0))
    for side in (-1, 1):
        obs.append(ellipsoid(f"MossMass{side}", (side * 2.2, 0.8, 3.05), (1.0, 1.1, 0.3), M["moss"], 8, 5, z_min=0.0))
    for k in range(9):
        x = rnd.uniform(-2.2, 2.2)
        top = (x, -0.35 if abs(x) < 1.3 else rnd.uniform(-0.6, 0.0), rnd.uniform(3.0, 3.9))
        obs.append(_liana(f"Liana{k}", top, rnd.uniform(0.7, 2.2) if abs(x) > 0.7 else rnd.uniform(0.4, 0.9), M["liana"], rnd))
    for k in range(4):
        side = -1 if k % 2 == 0 else 1
        a = (side * rnd.uniform(1.6, 2.6), rnd.uniform(-0.2, 0.3), rnd.uniform(1.8, 3.0))
        obs.append(tube(f"Root{k}", [a, (a[0] * 0.9, a[1] - 0.5, a[2] * 0.5), (a[0] * 0.85, a[1] - 0.9, 0.0)], [0.12, 0.08, 0.05], M["bark_dark"], segs=6))
    for k in range(8):
        side = -1 if k % 2 == 0 else 1
        base = (side * rnd.uniform(1.4, 3.2), rnd.uniform(-0.9, -0.3), 0.05)
        obs.append(_leaf(f"Leaf{k}", base, (side * 0.4, -1.0, 0.8), rnd.uniform(0.5, 0.8), 0.14, M["leaf"], rnd, droop=0.6))
    return join(obs, "stairs_gate")


def _at(ob, loc=(0, 0, 0), rot=(0, 0, 0)):
    """Move/turn a part built around the origin."""
    ob.location = loc
    ob.rotation_euler = rot
    return ob


def _thatch():
    return mat("Thatch", (0.11, 0.08, 0.035), 0.0, 1.0)


def build_tapper_hut(rnd):
    M = _mats()
    thatch = _thatch()
    obs = []
    posts = [(-1.3, -1.1, 2.1), (1.3, -1.1, 1.3), (-1.3, 1.1, 2.3), (1.3, 1.1, 2.2)]  # front-right one is broken
    for k, (x, y, h) in enumerate(posts):
        obs.append(_bumpy_tube(f"Post{k}", [(x, y, 0), (x + rnd.uniform(-0.05, 0.05), y, h)], [0.08, 0.06], M["wood"], rnd, segs=6))
    obs.append(_at(box("Ridge", (0, 0, 0), (0.1, 2.6, 0.1), M["wood"]), (-0.2, 0, 2.35), (0, 0.15, 0)))
    # roof: one half still up, the other slid down to the ground
    obs.append(_at(box("RoofUp", (0, 0, 0), (1.7, 2.8, 0.12), thatch), (-0.75, 0.0, 1.95), (0, -0.55, 0)))
    obs.append(_at(box("RoofDown", (0, 0, 0), (1.8, 2.4, 0.12), thatch), (1.15, -0.15, 0.7), (0.1, 0.75, 0.1)))
    for k in range(10):
        obs.append(_at(box(f"Fringe{k}", (0, 0, 0), (0.05, 0.25, 0.45), thatch), (-1.5, -1.3 + k * 0.29, 1.45), (0, -0.2, 0)))
    # hammock remnant between the back posts, torn
    obs.append(tube("Hammock", [(-1.25, 1.05, 1.4), (-0.4, 1.05, 0.75), (0.3, 1.05, 0.7), (0.7, 1.08, 0.35)],
                    [0.05, 0.16, 0.14, 0.04], mat("Cloth", (0.18, 0.1, 0.05), 0.0, 1.0), segs=6))
    # tapper's things: a latex bucket, rubber balls, a crate, a cold fire
    obs.append(lathe("Bucket", [(0, 0.16, 0.16), (0.32, 0.2, 0.2)], M["wood"], segs=8, cap_top=False))
    obs[-1].location = (0.4, -0.6, 0)
    for k in range(3):
        obs.append(ellipsoid(f"Rubber{k}", (-0.5 + k * 0.28, -0.9, 0.13), (0.14, 0.14, 0.13), mat("Rubber", (0.04, 0.03, 0.02), 0.0, 0.5), 8, 6))
    obs.append(_at(box("Crate", (0, 0, 0), (0.6, 0.5, 0.45), M["wood"], bevel=0.02), (-0.7, 0.3, 0.22), (0, 0, 0.3)))
    for k in range(7):
        a = math.tau * k / 7
        obs.append(ellipsoid(f"FireStone{k}", (0.9 + 0.38 * math.cos(a), -1.9 + 0.38 * math.sin(a), 0.06), (0.12, 0.1, 0.08), M["rock"], 6, 4, smooth=False))
    for k in range(3):
        obs.append(_at(box(f"Charcoal{k}", (0, 0, 0), (0.06, 0.5, 0.06), mat("Charcoal", (0.01, 0.01, 0.01), 0.0, 1.0)), (0.9, -1.9, 0.05), (0, 0, k * 1.1)))
    return join(obs, "tapper_hut")


def build_spider_web(rnd):
    M = _mats()
    silk = mat("Silk", (0.55, 0.55, 0.5), 0.0, 0.4, emit=(0.35, 0.36, 0.33), strength=0.6)
    sac = mat("EggSac", (0.7, 0.68, 0.6), 0.0, 0.5, emit=(0.25, 0.24, 0.2), strength=0.4)
    obs = []
    a, b = Vector((-1.0, 0, 0)), Vector((1.0, 0.1, 0))
    obs.append(_bumpy_tube("StickA", [a, a + Vector((-0.15, 0, 2.0))], [0.05, 0.03], M["wood"], rnd, segs=5))
    obs.append(_bumpy_tube("StickB", [b, b + Vector((0.2, 0, 1.8))], [0.05, 0.03], M["wood"], rnd, segs=5))
    c = Vector((0.0, 0.05, 1.05))
    spokes = 10
    ends = []
    for k in range(spokes):
        ang = math.tau * k / spokes
        r = 0.85 * rnd.uniform(0.85, 1.05)
        e = c + Vector((math.cos(ang) * r, 0, math.sin(ang) * r))
        ends.append(e)
        obs.append(tube(f"Spoke{k}", [c, e], [0.008, 0.008], silk, segs=3, smooth=False))
    for ring in (0.25, 0.45, 0.65, 0.82):
        for k in range(spokes):
            p1 = c + (ends[k] - c) * ring
            p2 = c + (ends[(k + 1) % spokes] - c) * ring
            obs.append(tube(f"Ring{ring}_{k}", [p1, p2], [0.006, 0.006], silk, segs=3, smooth=False))
    for k, e in enumerate((Vector((-1.1, 0, 1.9)), Vector((1.15, 0.1, 1.7)), Vector((-1.0, 0, 0.3)), Vector((1.0, 0.1, 0.25)))):
        obs.append(tube(f"Anchor{k}", [c + (e - c) * 0.6, e], [0.008, 0.008], silk, segs=3, smooth=False))
    for k in range(5):
        p = (rnd.uniform(-0.9, 0.9), rnd.uniform(-0.5, 0.5), 0.08)
        obs.append(ellipsoid(f"Sac{k}", p, (0.12, 0.1, 0.09), sac, 7, 5))
    obs.append(ellipsoid("SacHigh", (0.6, 0.06, 1.5), (0.1, 0.08, 0.13), sac, 7, 5))
    return join(obs, "spider_web")


def build_stilt_ruin(rnd):
    M = _mats()
    thatch = _thatch()
    obs = []
    for ix in (-1.4, 0.0, 1.4):
        for iy in (-1.1, 1.1):
            h = 1.9 if not (ix > 1 and iy < 0) else 0.9
            obs.append(_bumpy_tube(f"Stilt{ix}{iy}", [(ix, iy, -0.4), (ix + rnd.uniform(-0.08, 0.08), iy, h)], [0.09, 0.07], M["wood"], rnd, segs=6))
    # platform at 1.0 m, broken at the front-right corner
    for k in range(9):
        x = -1.5 + k * 0.33
        if x > 0.7 and k % 2 == 0:
            continue
        tilt = 0.35 if x > 0.7 else rnd.uniform(-0.03, 0.03)
        obs.append(_at(box(f"Plank{k}", (0, 0, 0), (0.3, 2.5, 0.06), M["wood"]), (x, 0, 1.0 - (0.3 if x > 0.7 else 0)), (tilt, 0, rnd.uniform(-0.04, 0.04))))
    obs.append(_at(box("Beam0", (0, 0, 0), (3.2, 0.12, 0.12), M["bark"]), (0, -1.1, 0.92), (0, 0, 0)))
    obs.append(_at(box("Beam1", (0, 0, 0), (3.2, 0.12, 0.12), M["bark"]), (0, 1.1, 0.92), (0, 0.08, 0)))
    # back wall of lashed poles and a scrap of roof
    for k in range(8):
        obs.append(_at(box(f"Wall{k}", (0, 0, 0), (0.07, 0.07, 1.2), M["wood"]), (-1.4 + k * 0.3, 1.15, 1.6), (rnd.uniform(-0.1, 0.1), 0, 0)))
    obs.append(_at(box("Roof", (0, 0, 0), (2.4, 1.6, 0.12), thatch), (-0.5, 0.6, 2.25), (0.45, 0.1, 0)))
    obs.append(_at(box("Ladder", (0, 0, 0), (0.45, 0.06, 1.3), M["wood"]), (-0.6, -1.5, 0.5), (0.45, 0, 0)))
    return join(obs, "stilt_ruin")


def build_canoe_wreck(rnd):
    M = _mats()
    hull_mat = mat("CanoeWood", (0.08, 0.05, 0.025), 0.0, 0.8)
    obs = []
    hull = ellipsoid("Hull", (0, 0, 0), (0.45, 2.3, 0.4), hull_mat, 12, 8, z_min=0.0, smooth=False)
    for v in hull.data.vertices:
        v.co.z = -v.co.z  # the dome becomes a bowl
    hull.data.flip_normals()
    solidify(hull, 0.06)
    obs.append(_at(hull, (0, 0, 0.18), (0.08, 0.12, 0.2)))
    obs.append(_at(box("Seat", (0, 0, 0), (0.75, 0.12, 0.05), hull_mat), (0, 0.5, 0.12), (0.12, 0.08, 0.2)))
    obs.append(_at(box("Paddle", (0, 0, 0), (0.05, 1.3, 0.03), M["wood"]), (0.9, -0.6, 0.05), (0, 0, 0.6)))
    obs.append(_at(box("Blade", (0, 0, 0), (0.18, 0.35, 0.03), M["wood"]), (1.25, -1.15, 0.05), (0, 0, 0.6)))
    for k in range(4):
        obs.append(_leaf(f"Weed{k}", (rnd.uniform(-0.4, 0.4), rnd.uniform(-1.6, 1.6), 0.25), (rnd.uniform(-1, 1), rnd.uniform(-1, 1), 0.2), 0.4, 0.06, M["moss"], rnd, droop=0.8))
    return join(obs, "canoe_wreck")


def build_hive_tree(rnd):
    M = _mats()
    comb = mat("Honeycomb", (0.45, 0.22, 0.03), 0.0, 0.4, emit=(0.9, 0.5, 0.08), strength=1.6)
    wax = mat("Wax", (0.3, 0.2, 0.06), 0.0, 0.6)
    obs = []
    obs.append(_bumpy_tube("Trunk", [(0, 0, 0), (0.1, 0.05, 1.5), (0.05, 0.1, 3.0), (0.2, 0.0, 4.0)], [0.75, 0.6, 0.5, 0.38], M["bark"], rnd, wobble=0.5, segs=10))
    for k in range(5):
        a = math.tau * k / 5 + rnd.uniform(-0.2, 0.2)
        obs.append(_bumpy_tube(f"Buttress{k}", [(math.cos(a) * 0.4, math.sin(a) * 0.4, 0.9), (math.cos(a) * 1.3, math.sin(a) * 1.3, 0.0)], [0.22, 0.08], M["bark_dark"], rnd, segs=5))
    obs.append(_bumpy_tube("Arm", [(0.1, 0.0, 3.0), (-0.9, -0.3, 3.1), (-1.9, -0.6, 2.95)], [0.22, 0.15, 0.08], M["bark"], rnd, segs=6))
    obs.append(_bumpy_tube("Arm2", [(0.15, 0.05, 3.6), (0.8, 0.5, 4.1), (1.2, 0.8, 4.3)], [0.16, 0.1, 0.05], M["bark"], rnd, segs=6))
    # combs hanging under the arm and from the hollow in the trunk
    for k in range(4):
        x = -0.5 - k * 0.42
        obs.append(ellipsoid(f"Comb{k}", (x, -0.15 - k * 0.12, 2.6 - k * 0.1 - 0.35), (0.07, 0.38 - k * 0.04, 0.5 - k * 0.06), comb, 8, 6, smooth=False))
    obs.append(ellipsoid("Hollow", (0.0, -0.62, 1.4), (0.3, 0.12, 0.45), mat("HollowDark", (0.0, 0.0, 0.0), 0.0, 1.0), 8, 6))
    obs.append(ellipsoid("HollowComb", (0.0, -0.6, 1.25), (0.2, 0.1, 0.25), comb, 8, 6, smooth=False))
    for k in range(6):
        obs.append(ellipsoid(f"Drip{k}", (rnd.uniform(-1.6, 0.3), rnd.uniform(-0.8, 0.2), 0.03), (0.15, 0.12, 0.03), wax, 6, 4))
    return join(obs, "hive_tree")


def build_urns(rnd):
    clay = mat("Clay", (0.32, 0.17, 0.08), 0.0, 0.8)
    paint = mat("ClayPaint", (0.12, 0.03, 0.02), 0.0, 0.8)
    cream = mat("ClayCream", (0.45, 0.38, 0.26), 0.0, 0.8)
    obs = []
    shapes = [  # (x, y, scale, broken)
        (0.0, 0.0, 1.0, False), (0.85, 0.35, 0.75, False), (-0.75, 0.45, 0.85, True), (0.3, -0.8, 0.55, False)]
    for k, (x, y, sc, broken) in enumerate(shapes):
        rings = [(0.0, 0.18, 0.18), (0.25, 0.38, 0.38), (0.55, 0.45, 0.45), (0.85, 0.32, 0.32), (1.0, 0.2, 0.2), (1.08, 0.24, 0.24)]
        rings = [(z * sc, rx * sc, ry * sc) for z, rx, ry in rings]
        sweep = math.tau * (0.62 if broken else 1.0)
        u = lathe(f"Urn{k}", rings, clay, segs=12, cap_top=False, sweep=sweep, start=0.4 if broken else 0.0)
        if broken:
            solidify(u, 0.03)
        obs.append(_at(u, (x, y, 0), (0, 0, rnd.uniform(0, 6.28))))
        for j, (z, r) in enumerate(((0.42, 0.43), (0.68, 0.41))):
            band = lathe(f"Band{k}_{j}", [(z * sc - 0.04 * sc, r * sc + 0.012, r * sc + 0.012), (z * sc + 0.04 * sc, r * sc + 0.006, r * sc + 0.006)],
                         paint if j == 0 else cream, segs=12, cap_top=False, cap_bottom=False, sweep=sweep, start=0.4 if broken else 0.0)
            obs.append(_at(band, (x, y, 0), obs[-1 - j].rotation_euler.copy() if j == 0 else obs[-2].rotation_euler.copy()))
    for k in range(6):  # shards
        obs.append(_at(box(f"Shard{k}", (0, 0, 0), (rnd.uniform(0.1, 0.2), rnd.uniform(0.08, 0.16), 0.03), clay), (-0.9 + rnd.uniform(-0.5, 0.5), 0.2 + rnd.uniform(-0.6, 0.3), 0.02), (rnd.uniform(-0.3, 0.3), rnd.uniform(-0.3, 0.3), rnd.uniform(0, 6))))
    return join(obs, "urns")


def build_totem(rnd):
    M = _mats()
    stone = mat("TotemStone", (0.085, 0.078, 0.066), 0.0, 0.9)
    dark = mat("TotemDark", (0.015, 0.012, 0.01), 0.0, 1.0)
    ember = mat("TotemEmber", (0.9, 0.3, 0.05), 0.0, 0.5, emit=(1.0, 0.35, 0.05), strength=5.0)
    obs = [box("Base", (0, 0, 0.12), (1.25, 1.25, 0.24), stone, bevel=0.04)]
    # carved on all four sides: each block is a face looking out
    for side in range(4):
        rot = side * math.pi / 2
        def at(x, y, z):  # parts are built on the front face; part() turns them to this side
            return (x, y, z)

        def rat(x, y, z):  # for parts built at the origin and moved into place
            return (x * math.cos(rot) - y * math.sin(rot), x * math.sin(rot) + y * math.cos(rot), z)
        def part(ob):
            ob.rotation_euler = (0, 0, rot)
            obs.append(ob)
        # jaguar block: heavy brow, ember eyes, a fanged grin
        part(box(f"JBrow{side}", at(0, -0.52, 0.86), (0.8, 0.1, 0.12), stone, bevel=0.02))
        for x in (-0.2, 0.2):
            part(box(f"JEye{side}{x}", at(x, -0.5, 0.72), (0.16, 0.06, 0.09), ember))
        part(box(f"JNose{side}", at(0, -0.53, 0.6), (0.16, 0.08, 0.14), stone, bevel=0.02))
        part(box(f"JMouth{side}", at(0, -0.5, 0.4), (0.5, 0.05, 0.1), dark))
        for x in (-0.16, 0.16):
            part(box(f"JFang{side}{x}", at(x, -0.52, 0.37), (0.05, 0.05, 0.12), M["bone"]))
        # owl block: big round ember eyes in rings, a beak
        for x in (-0.18, 0.18):
            ring = lathe(f"ORing{side}{x}", [(0.0, 0.13, 0.13), (0.06, 0.1, 0.1)], stone, segs=10, cap_top=False, cap_bottom=False)
            ring.rotation_euler = (math.pi / 2, 0, rot)
            ring.location = rat(x, -0.44, 1.32)
            solidify(ring, 0.03)
            obs.append(ring)
            part(box(f"OEye{side}{x}", at(x, -0.44, 1.32), (0.1, 0.05, 0.1), ember))
        part(box(f"OBeak{side}", at(0, -0.46, 1.16), (0.08, 0.1, 0.16), stone, bevel=0.02))
    obs.append(box("JaguarBlock", (0, 0, 0.62), (1.0, 1.0, 0.76), stone, bevel=0.05))
    obs.append(box("OwlBlock", (0, 0, 1.28), (0.86, 0.86, 0.56), stone, bevel=0.05))
    # sun crown: a disc with rays
    obs.append(lathe("Crown", [(1.56, 0.36, 0.36), (1.7, 0.3, 0.3), (1.74, 0.12, 0.12)], stone, segs=10))
    for k in range(8):
        a = k * math.tau / 8
        ray = box(f"Ray{k}", (0, 0, 0), (0.1, 0.26, 0.08), stone, bevel=0.01)
        ray.location = (0.42 * math.cos(a), 0.42 * math.sin(a), 1.64)
        ray.rotation_euler = (0, 0, a + math.pi / 2)
        obs.append(ray)
    # moss and cracks: it has stood here a long time
    obs.append(ellipsoid("MossTop", (0.1, 0.05, 1.56), (0.4, 0.38, 0.06), M["moss"], 8, 5, z_min=0.0))
    obs.append(ellipsoid("MossBase", (-0.3, -0.35, 0.24), (0.5, 0.35, 0.08), M["moss"], 8, 5, z_min=0.0))
    for k in range(3):
        crack = box(f"Crack{k}", (0, 0, 0), (0.02, 0.02, rnd.uniform(0.2, 0.4)), dark)
        crack.location = (rnd.uniform(-0.3, 0.3), -0.505, rnd.uniform(0.35, 0.85))
        crack.rotation_euler = (0, rnd.uniform(-0.6, 0.6), 0)
        obs.append(crack)
    for k in range(3):
        obs.append(_liana(f"TotemLiana{k}", (rnd.uniform(-0.4, 0.4), rnd.uniform(-0.4, 0.4), 1.7), rnd.uniform(0.6, 1.2), M["liana"], rnd))
    return join(obs, "totem")


BUILDERS = {
    "kapok": build_kapok, "dead_tree": build_dead_tree, "stump": build_stump, "log": build_log,
    "rock": build_rock, "roots": build_roots, "fern": build_fern, "mushrooms": build_mushrooms,
    "reeds": build_reeds, "skeleton": build_skeleton,
    "bush": build_bush, "thicket": build_thicket, "boulders": build_boulders,
    "stairs_gate": build_stairs_gate,
    "tapper_hut": build_tapper_hut, "spider_web": build_spider_web, "stilt_ruin": build_stilt_ruin,
    "canoe_wreck": build_canoe_wreck, "hive_tree": build_hive_tree, "urns": build_urns,
    "totem": build_totem,
}
