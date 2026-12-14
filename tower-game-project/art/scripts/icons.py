"""Inventory icons: renders an item model to a small transparent PNG (Mu Online style slots).

    render_icon(ob, path, slot)   weapons are shown diagonally, helmets in 3/4 view
"""
import math

import bpy
from mathutils import Euler, Vector

SIZE = 128


def _setup(scene):
    scene.render.engine = "BLENDER_EEVEE" if "BLENDER_EEVEE" in [e.identifier for e in
        bpy.types.RenderSettings.bl_rna.properties["engine"].enum_items] else "BLENDER_EEVEE_NEXT"
    scene.render.resolution_x = scene.render.resolution_y = SIZE
    scene.render.resolution_percentage = 100
    scene.render.film_transparent = True
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.view_settings.view_transform = "Standard"
    scene.view_settings.exposure = 2.2


def render_icon(ob, path, slot):
    scene = bpy.context.scene
    _setup(scene)
    # pose the item: weapons lie diagonally (grip bottom-left), helmets turned 3/4
    if slot == "weapon":
        # show the widest side (an axe's edge faces -Y, so turn it to see the head's profile)
        dims = ob.dimensions
        turn = math.radians(90) if dims.y > dims.x else 0.0
        ob.rotation_euler = Euler((0, math.radians(-45), turn), "ZYX")
    else:
        ob.rotation_euler = Euler((math.radians(-12), 0, math.radians(-30)))
    bpy.context.view_layer.update()
    pts = [ob.matrix_world @ Vector(c) for c in ob.bound_box]
    lo = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    hi = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    center = (lo + hi) / 2
    cam_data = bpy.data.cameras.new("IconCam")
    cam_data.type = "ORTHO"
    cam_data.ortho_scale = max(hi.x - lo.x, hi.z - lo.z) * 1.12
    cam = bpy.data.objects.new("IconCam", cam_data)
    scene.collection.objects.link(cam)
    cam.location = center + Vector((0, -5, 0))
    cam.rotation_euler = Euler((math.radians(90), 0, 0))
    scene.camera = cam
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
    bpy.data.objects.remove(cam)
    return path
