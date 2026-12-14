"""Shared helpers for every model script (hero, items, monsters).

Conventions (see art/README.md):
  * Blender +Z up, models face -Y, 1 unit = 1 m (Godot: +Y up, faces +Z).
  * Items have their origin at the attachment point: the grip for weapons (blade along +Z),
    the head center for helmets.
"""
import math
import os

import bmesh
import bpy
from mathutils import Matrix, Vector

ART_DIR = os.path.dirname(os.path.abspath(__file__))
PROJECT_DIR = os.path.dirname(os.path.dirname(ART_DIR))  # tower-game-project/
MODELS_DIR = os.path.join(PROJECT_DIR, "assets", "models")


def new_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.render.fps = 24


def col():
    return bpy.context.scene.collection


# ----------------------------------------------------------------------------- materials

def mat(name, color, metal=0.0, rough=0.6, emit=None, strength=2.0):
    existing = bpy.data.materials.get(name)
    if existing:
        return existing
    m = bpy.data.materials.new(name)
    try:
        m.use_nodes = True
    except Exception:
        pass
    b = m.node_tree.nodes.get("Principled BSDF")
    b.inputs["Base Color"].default_value = (*color, 1)
    b.inputs["Metallic"].default_value = metal
    b.inputs["Roughness"].default_value = rough
    if emit:
        b.inputs["Emission Color"].default_value = (*emit, 1)
        b.inputs["Emission Strength"].default_value = strength
    m.diffuse_color = (*color, 1)
    m.metallic = metal
    m.roughness = rough
    return m


def palette():
    """The game's shared dark-medieval palette. Call after new_scene()."""
    return {
        "IRON": mat("Iron", (0.055, 0.055, 0.06), 0.9, 0.42),
        "IRON_EDGE": mat("IronWorn", (0.16, 0.16, 0.17), 0.95, 0.3),
        "RUST": mat("Rust", (0.075, 0.04, 0.025), 0.75, 0.7),
        "BRONZE": mat("Bronze", (0.32, 0.18, 0.06), 1.0, 0.35),
        "GOLD": mat("Gold", (0.55, 0.38, 0.1), 1.0, 0.25),
        "LEATHER": mat("Leather", (0.075, 0.042, 0.022), 0.0, 0.72),
        "LEATHER_DARK": mat("LeatherDark", (0.03, 0.02, 0.014), 0.0, 0.8),
        "WOOD": mat("Wood", (0.07, 0.04, 0.02), 0.0, 0.8),
        "BONE": mat("Bone", (0.42, 0.36, 0.26), 0.0, 0.55),
        "CLOAK": mat("Cloak", (0.075, 0.007, 0.006), 0.0, 0.92),
        "CLOTH": mat("Cloth", (0.02, 0.02, 0.024), 0.0, 0.9),
        "MAIL": mat("Mail", (0.07, 0.07, 0.075), 0.85, 0.6),
        "SKIN": mat("Skin", (0.1, 0.05, 0.035), 0.0, 0.6),
        "EYES": mat("Eyes", (0.5, 0.45, 0.35), 0.0, 0.3, emit=(0.9, 0.7, 0.4), strength=1.2),
        "STEEL": mat("Steel", (0.2, 0.2, 0.21), 1.0, 0.33),
    }


# ----------------------------------------------------------------------------- mesh builders

def new_obj(name, bm, material, smooth=False):
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new(name, me)
    col().objects.link(ob)
    me.materials.append(material)
    for p in me.polygons:
        p.use_smooth = smooth
    return ob


def lathe(name, rings, material, segs=12, cap_top=True, cap_bottom=True, smooth=False,
          start=0.0, sweep=2 * math.pi):
    """Loft rings (z, rx, ry[, dy]) around Z. sweep < 2pi makes an open shell."""
    bm = bmesh.new()
    closed = sweep >= 2 * math.pi - 1e-4
    n = segs if closed else segs + 1
    loops = []
    for ring in rings:
        z, rx, ry = ring[:3]
        dy = ring[3] if len(ring) > 3 else 0.0
        loop = []
        for i in range(n):
            a = start + sweep * i / segs
            loop.append(bm.verts.new((math.sin(a) * rx, -math.cos(a) * ry + dy, z)))
        loops.append(loop)
    for r in range(len(loops) - 1):
        for i in range(segs):
            j = (i + 1) % n
            bm.faces.new((loops[r][i], loops[r][j], loops[r + 1][j], loops[r + 1][i]))
    if closed:
        if cap_bottom:
            bm.faces.new(list(reversed(loops[0])))
        if cap_top:
            bm.faces.new(loops[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return new_obj(name, bm, material, smooth)


def place_along(ob, p1, p2):
    """Point the object's local +Z from p1 towards p2."""
    p1, p2 = Vector(p1), Vector(p2)
    q = (p2 - p1).normalized().to_track_quat("Z", "Y")
    ob.matrix_world = Matrix.Translation(p1) @ q.to_matrix().to_4x4()
    return ob


def ellipsoid(name, center, radii, material, segs=12, rings=8, z_min=-1.0, smooth=True):
    """UV ellipsoid; z_min > -1 cuts the bottom (0 = dome)."""
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=segs, v_segments=rings, radius=1.0)
    cut = [v for v in bm.verts if v.co.z < z_min - 1e-4]
    if cut:
        bmesh.ops.delete(bm, geom=cut, context="VERTS")
    for v in bm.verts:
        v.co = Vector((v.co.x * radii[0], v.co.y * radii[1], v.co.z * radii[2])) + Vector(center)
    return new_obj(name, bm, material, smooth)


def box(name, center, size, material, bevel=0.0):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    for v in bm.verts:
        v.co = Vector((v.co.x * size[0], v.co.y * size[1], v.co.z * size[2])) + Vector(center)
    if bevel:
        bmesh.ops.bevel(bm, geom=bm.edges[:], offset=bevel, segments=1, affect="EDGES")
    return new_obj(name, bm, material)


def prism(name, outline, depth, material, y=0.0):
    """Flat shape from a 2D outline [(x, z), ...] in the XZ plane, extruded `depth` along Y."""
    bm = bmesh.new()
    front = [bm.verts.new((x, y - depth / 2, z)) for x, z in outline]
    back = [bm.verts.new((x, y + depth / 2, z)) for x, z in outline]
    bm.faces.new(front)
    bm.faces.new(list(reversed(back)))
    n = len(outline)
    for i in range(n):
        j = (i + 1) % n
        bm.faces.new((front[j], front[i], back[i], back[j]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return new_obj(name, bm, material)


def tube(name, points, radii, material, segs=8, smooth=True):
    """A tube through `points` with one radius per point (horns, tusks, tails, vines)."""
    bm = bmesh.new()
    pts = [Vector(p) for p in points]
    loops = []
    for i, p in enumerate(pts):
        t = (pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)]).normalized()
        ref = Vector((0, 0, 1)) if abs(t.z) < 0.9 else Vector((1, 0, 0))
        u = t.cross(ref).normalized()
        v = t.cross(u).normalized()
        r = radii[i]
        loops.append([bm.verts.new(p + (u * math.cos(a) + v * math.sin(a)) * r)
                      for a in (2 * math.pi * k / segs for k in range(segs))])
    for a, b in zip(loops, loops[1:]):
        for k in range(segs):
            bm.faces.new((a[k], a[(k + 1) % segs], b[(k + 1) % segs], b[k]))
    bm.faces.new(list(reversed(loops[0])))
    bm.faces.new(loops[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return new_obj(name, bm, material, smooth)


def bezier(p0, p1, p2, n):
    """n points on a quadratic Bezier curve."""
    p0, p1, p2 = Vector(p0), Vector(p1), Vector(p2)
    return [(1 - t) ** 2 * p0 + 2 * (1 - t) * t * p1 + t ** 2 * p2 for t in (i / (n - 1) for i in range(n))]


def solidify(ob, t):
    m = ob.modifiers.new("solid", "SOLIDIFY")
    m.thickness = t
    m.offset = 1.0


def apply_modifiers(ob):
    bpy.context.view_layer.objects.active = ob
    for m in list(ob.modifiers):
        bpy.ops.object.modifier_apply(modifier=m.name)


def join(objects, name):
    """Apply modifiers and join meshes into one object (origin stays at the world origin)."""
    for ob in objects:
        apply_modifiers(ob)
    bpy.ops.object.select_all(action="DESELECT")
    for ob in objects:
        ob.select_set(True)
    bpy.context.view_layer.objects.active = objects[0]
    bpy.ops.object.join()
    ob = bpy.context.object
    ob.name = name
    ob.data.name = name
    return ob


def export_glb(path, objects=None):
    """Export the given objects (or the whole scene) to a .glb, without lights or cameras."""
    os.makedirs(os.path.dirname(path), exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    if objects:
        for ob in objects:
            ob.select_set(True)
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=bool(objects),
                              export_apply=True, export_animations=True)
    return path


def preview_lights():
    """Torch-warm key + cold rim, like the game. Lights are not exported."""
    scene = bpy.context.scene
    for name, loc, energy, color, size in (
            ("Key", (-1.6, -2.2, 2.6), 260, (1.0, 0.72, 0.45), 1.5),
            ("Rim", (1.4, 2.0, 2.4), 220, (0.45, 0.55, 1.0), 1.2),
            ("Fill", (2.2, -1.5, 0.8), 40, (0.8, 0.8, 0.9), 2.0)):
        ld = bpy.data.lights.new(name, "AREA")
        ld.energy, ld.color, ld.size = energy, color, size
        lo = bpy.data.objects.new(name, ld)
        col().objects.link(lo)
        lo.location = loc
        lo.rotation_euler = (Vector((0, 0, 1.1)) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
    world = bpy.data.worlds.new("World")
    scene.world = world
    try:
        world.use_nodes = True
    except Exception:
        pass
    world.node_tree.nodes["Background"].inputs[0].default_value = (0.012, 0.012, 0.016, 1)
