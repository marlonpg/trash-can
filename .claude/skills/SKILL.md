"""Isometric pixel-art engine shared by every monster.

A monster is a set of tubes (chains of spheres) in creature space:
  f = forward, s = side, u = up, r = radius, all in sprite pixels.
The origin (0, 0, 0) is the point on the ground that lands on the frame's origin pixel.
"""
import math

TAU = 2 * math.pi
DIRECTIONS = ('SE', 'SW', 'NW', 'NE')                      # sheet rows, top to bottom
YAW = {'SE': 0, 'SW': 90, 'NW': 180, 'NE': 270}
SIZES = {'small': (64, (32, 54)), 'medium': (96, (48, 72)), 'large': (128, (64, 100))}
ACTIONS = {                                                # sheet columns, timing, loop
    'idle':   dict(frames=8, ms=110, loop=True),
    'walk':   dict(frames=8, ms=90, loop=True),
    'attack': dict(frames=8, ms=80, loop=False),
    'hurt':   dict(frames=4, ms=80, loop=False),
    'death':  dict(frames=8, ms=100, loop=False),
}
LIGHT = (-.48, -.68, .55)                                  # from the upper left, towards the viewer
INK = '#170d1c'
R2 = math.sqrt(.5)


class Mat:
    """ramp: 6 colours, [0] outline, [1] darkest .. [5] lightest.
    inner: dark lines where another part overlaps this one.
    rim: outer outline colour, None for none. fire: emissive, soft rim, never inks neighbours."""
    def __init__(self, ramp, inner=True, rim='ink', fire=False):
        assert len(ramp) == 6, 'a ramp has exactly 6 colours'
        self.ramp, self.inner, self.fire = list(ramp), inner, fire
        self.rim = ramp[0] if rim == 'ink' else rim


def flat(color, rim=INK):
    """One colour, no shading: eyes, mouth, teeth, particles."""
    return Mat([INK] + [color] * 5, inner=False, rim=rim)


def fire(color, rim='#8c1f22'):
    return Mat([INK] + [color] * 5, inner=False, rim=rim, fire=True)


def _rgb(c):
    c = c.lstrip('#')
    return [int(c[i:i + 2], 16) for i in range(0, len(c), 2)]


def mix(a, b, t):
    """Blend two materials' ramps (charring, poison, freezing). t in 0..1."""
    ramp = ['#%02x%02x%02x' % tuple(round(x + (y - x) * t) for x, y in zip(_rgb(p), _rgb(q)))
            for p, q in zip(a.ramp, b.ramp)]
    m = Mat(ramp, a.inner, a.rim, a.fire)
    return m


def lerp(a, b, t):
    return a + (b - a) * t


def key(values, i):
    """Value for frame i from a per-frame list; clamps past the end."""
    return values[min(i, len(values) - 1)]


class Scene:
    """What pose() draws into. Parts depth-sort themselves, so order rarely matters."""
    def __init__(self):
        self.parts, self.decals, self.ground = [], [], []

    def tube(self, layer, mat, group, pts):
        """pts: [(f, s, u, r), ...]. One point is a ball. Parts in the same group merge."""
        self.parts.append((layer, mat, group, pts))

    def flame(self, layer, mats, group, base, h, lean=(-.35, 0), sway=0, width=1):
        """Tongue of fire. mats: 4 materials, hottest first. lean: drift per unit of height."""
        f, s, u = base

        def pt(t, r):
            return (f + lean[0] * h * t + sway * t * t * .5, s + lean[1] * h * t + sway * t * t, u + h * t, r * width)
        for m, (a, b) in zip(mats, (((0, 2.5), (.2, 2.1)), ((.2, 2.1), (.48, 1.5)),
                                    ((.48, 1.5), (.76, .9)), ((.76, .9), (1, .35)))):
            self.tube(layer, m, group, [pt(*a), pt(*b)])

    def decal(self, layer, group, pattern, colors, pos, normal):
        """Hand-drawn pixels stuck on `group`; shown only when normal (f, s) faces the camera."""
        self.decals.append((layer, group, pattern, colors, pos, normal))

    def ellipse(self, layer, color, radius, pos=(0, 0)):
        """Flat disc on the ground (shadow, glow). color may be #RRGGBBAA."""
        self.ground.append((layer, color, [(pos[0], pos[1], radius)]))

    def blobs(self, layer, color, discs):
        """Merged ground discs [(f, s, radius), ...] for long bodies."""
        self.ground.append((layer, color, discs))


def _project(yaw, origin):
    a = math.radians(yaw)
    ca, sa = math.cos(a), math.sin(a)

    def proj(f, s, u):
        x, y = f * ca - s * sa, f * sa + s * ca
        return origin[0] + (x - y) * R2, origin[1] + (x + y) * R2 * .5 - u * .866, (x + y) * R2 * .866 + u * .5
    return proj, ca, sa


def _tone(l):
    return 1 if l < .05 else 2 if l < .36 else 3 if l < .68 else 4 if l < .91 else 5


def render(scene, layers, size, direction):
    """Return {layer: {(x, y): '#rrggbb'}} with every pixel owned by the part you can see."""
    W, origin = SIZES[size]
    proj, ca, sa = _project(YAW[direction], origin)
    Z = {}
    for layer, mat, group, pts in scene.parts:
        info = (layer, mat, group)
        for A, B in (list(zip(pts, pts[1:])) or [(pts[0], pts[0])]):
            n = max(1, int(math.dist(A[:3], B[:3]) * 2.5))
            for i in range(n + 1):
                f, s, u, r = (A[j] + (B[j] - A[j]) * i / n for j in range(4))
                sx, sy, d = proj(f, s, u)
                r = max(r, .5)
                for py in range(int(sy - r) - 1, int(sy + r) + 2):
                    for px in range(int(sx - r) - 1, int(sx + r) + 2):
                        nx, ny = (px + .5 - sx) / r, (py + .5 - sy) / r
                        q = nx * nx + ny * ny
                        if q <= 1 and 0 <= px < W and 0 <= py < W:
                            nz = math.sqrt(1 - q)
                            z = d + nz * r
                            if (px, py) not in Z or z > Z[px, py][0]:
                                Z[px, py] = (z, nx * LIGHT[0] + ny * LIGHT[1] + nz * LIGHT[2], info)
    for layer, group, pattern, colors, pos, n in scene.decals:
        if (n[0] * ca - n[1] * sa) + (n[0] * sa + n[1] * ca) < .75:
            continue
        sx, sy, d = proj(*pos)
        for j, row in enumerate(pattern):
            for i, ch in enumerate(row):
                q = (int(sx) - len(row) // 2 + i, int(sy) - len(pattern) // 2 + j)
                if ch != '.' and q in Z and Z[q][2][2] == group and Z[q][0] < d + 3:
                    Z[q] = (d + 2, 1, (layer, flat(colors[ch]), group))
    out = {n: {} for n in layers}
    for layer, color, discs in scene.ground:
        ds = [(proj(f, s, 0), r) for f, s, r in discs]
        for y in range(W):
            for x in range(W):
                if any(((x + .5 - c[0]) ** 2 + ((y + .5 - c[1]) * 2) ** 2) <= r * r for c, r in ds):
                    out[layer][x, y] = color
    near = ((1, 0), (-1, 0), (0, 1), (0, -1))
    rim = {}
    for (x, y), (z, l, (layer, mat, group)) in Z.items():
        c = mat.ramp[_tone(l)]
        if mat.inner:
            for dx, dy in near:
                o = Z.get((x + dx, y + dy))
                if o and not o[2][1].fire and ((o[2][2] != group and o[0] > z + 1.2) or o[0] > z + 4.5):
                    c = mat.ramp[0]
        out[layer][x, y] = c
        if mat.rim:
            for dx, dy in near:
                q = (x + dx, y + dy)
                if q not in Z and 0 <= q[0] < W and 0 <= q[1] < W:
                    if mat.fire:
                        rim.setdefault(q, (layer, mat.rim))
                    else:
                        rim[q] = (layer, mat.rim)
    for q, (layer, c) in rim.items():
        out[layer][q] = c
    return out
