"""Builds and exports every model of the game. Run inside Blender (through the MCP):

    exec(open(r"<...>/art/scripts/make_models.py").read(), {"__file__": r"<...>/art/scripts/make_models.py"})

then call one of:
    make_all()                         hero + every item
    make_hero()                        assets/models/hero.glb (+ art/hero.blend)
    make_items(["espada", ...])        assets/models/items/<id>.glb + assets/icons/items/<id>.png
    make_monsters(["ant", ...])        assets/models/monsters/<id>.glb (+ art/<id>.blend)
    make_props(["kapok", ...])         assets/models/props/<id>.glb (static jungle props)
    props_lineup()                     every prop side by side, for render_preview
    make_camp(["blacksmith", ...])    assets/models/camp/<id>.glb (camp people and things)
    camp_lineup()                      every camp model side by side
    build_monster("ant")               build one monster in a fresh scene (for render_preview)
    preview(weapon="espada", helmet="helm_horned")   hero wearing items, for render_preview
"""
import importlib
import os
import sys

import bpy

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)
import common  # noqa: E402
import hero_shape  # noqa: E402
import body_gear  # noqa: E402
import build_items  # noqa: E402
import creatures  # noqa: E402
import fauna  # noqa: E402
import curupira  # noqa: E402
import props  # noqa: E402
import camp_art  # noqa: E402
import icons  # noqa: E402

importlib.reload(common)
importlib.reload(hero_shape)
importlib.reload(body_gear)
importlib.reload(build_items)
importlib.reload(creatures)
importlib.reload(fauna)
importlib.reload(curupira)
importlib.reload(props)
importlib.reload(camp_art)

# every monster: floor 1 (creatures.py), the Amazon fauna of floors 2-4 (fauna.py), the floor 5 boss (curupira.py)
MONSTERS = {**creatures.BUILDERS, **fauna.BUILDERS, **curupira.BUILDERS}
importlib.reload(icons)


def _run(name, ns):
    path = os.path.join(HERE, name)
    ns["__file__"] = path
    exec(compile(open(path, encoding="utf-8").read(), path, "exec"), ns)
    return ns


def build_hero():
    """Builds the rigged, animated hero in a fresh scene. Returns the script namespace."""
    ns = _run("build_hero.py", {"__name__": "build_hero"})
    return _run("rig_hero.py", ns)


def make_hero():
    build_hero()
    path = common.export_glb(os.path.join(common.MODELS_DIR, "hero.glb"))
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(common.PROJECT_DIR, "art", "hero.blend"))
    return path


def build_item(item_id):
    """Builds one item at the origin and returns the joined object."""
    builder, _slot = build_items.ITEMS[item_id]
    parts = builder(common.palette())
    return common.join(parts, item_id)


def build_item_parts(item_id):
    """Like build_item, but body gear (pieces tagged with a bone) becomes one object per bone,
    named gear_<bone> with dots as underscores (gear_shin_L): character_rig.gd hangs each on its bone."""
    builder, _slot = build_items.ITEMS[item_id]
    parts = builder(common.palette())
    if not any("bone" in p for p in parts):
        return [common.join(parts, item_id)]
    groups = {}
    for p in parts:
        groups.setdefault(p["bone"], []).append(p)
    return [common.join(obs, "gear_" + bone.replace(".", "_")) for bone, obs in groups.items()]


def make_items(ids=None):
    """Exports assets/models/items/<id>.glb and its inventory icon assets/icons/items/<id>.png."""
    out = []
    for item_id in ids or list(build_items.ITEMS):
        common.new_scene()
        obs = build_item_parts(item_id)
        out.append(common.export_glb(os.path.join(common.MODELS_DIR, "items", item_id + ".glb"), obs))
        make_icon(item_id)
    return out


def make_icon(item_id):
    common.new_scene()
    common.preview_lights()
    ob = build_item(item_id)
    path = os.path.join(common.PROJECT_DIR, "assets", "icons", "items", item_id + ".png")
    os.makedirs(os.path.dirname(path), exist_ok=True)
    return icons.render_icon(ob, path, build_items.ITEMS[item_id][1])


def build_monster(monster_id, action="Idle", frame=0):
    """Builds one rigged monster in a fresh scene, posed at action/frame."""
    common.new_scene()
    info = MONSTERS[monster_id]()
    common.preview_lights()
    info["rig"].animation_data.action = bpy.data.actions[action]
    bpy.context.scene.frame_set(frame)
    return info


def make_monsters(ids=None):
    out = []
    for monster_id in ids or list(MONSTERS):
        info = build_monster(monster_id)
        out.append(common.export_glb(os.path.join(common.MODELS_DIR, "monsters", monster_id + ".glb"), info["objects"]))
        bpy.ops.wm.save_as_mainfile(filepath=os.path.join(common.PROJECT_DIR, "art", monster_id + ".blend"))
    return out


def build_prop(prop_id, seed=1):
    import random
    return props.BUILDERS[prop_id](random.Random(seed))


## Props repeated hundreds of times per floor (the forest edge): exported at a fraction of
## their triangles. Phones pay for every leaf, in the shadow pass too.
PROP_DECIMATE = {"thicket": 0.5, "fern": 0.4, "bush": 0.55}


def make_props(ids=None):
    out = []
    for prop_id in ids or list(props.BUILDERS):
        common.new_scene()
        ob = build_prop(prop_id)
        if prop_id in PROP_DECIMATE:
            m = ob.modifiers.new("lod", "DECIMATE")
            m.ratio = PROP_DECIMATE[prop_id]
            common.apply_modifiers(ob)
        out.append(common.export_glb(os.path.join(common.MODELS_DIR, "props", prop_id + ".glb"), [ob]))
    return out


def props_lineup(ids=None, spacing=2.6):
    common.new_scene()
    common.preview_lights()
    for i, prop_id in enumerate(ids or list(props.BUILDERS)):
        ob = build_prop(prop_id)
        ob.location.x = (i % 5) * spacing
        ob.location.y = (i // 5) * spacing


def build_camp(camp_id, seed=3):
    import random
    return camp_art.BUILDERS[camp_id](random.Random(seed))


def make_camp(ids=None):
    out = []
    for camp_id in ids or list(camp_art.BUILDERS):
        common.new_scene()
        ob = build_camp(camp_id)
        out.append(common.export_glb(os.path.join(common.MODELS_DIR, "camp", camp_id + ".glb"), [ob]))
    return out


def camp_lineup(ids=None, spacing=2.4):
    common.new_scene()
    common.preview_lights()
    for i, camp_id in enumerate(ids or list(camp_art.BUILDERS)):
        ob = build_camp(camp_id)
        ob.location.x = (i % 5) * spacing
        ob.location.y = (i // 5) * spacing * 1.6


def make_all():
    return {"hero": make_hero(), "items": make_items(), "monsters": make_monsters(), "props": make_props(), "camp": make_camp()}


# body parts each gear slot hides (keep in sync with SLOTS in scripts/game_data.gd)
GEAR_HIDES = {"armor": ["Sleeves"], "gloves": ["Hands"], "boots": ["Feet"], "pants": [], "amulet": [], "ring": []}


def preview(weapon=None, helmet=None, offhand=None, gear=(), action="Idle", frame=0):
    """Hero wearing items on his sockets and bones (like the game does), posed at action/frame.
    gear: body gear ids, e.g. ("couraca", "grevas")."""
    ns = build_hero()
    rig = ns["rig"]
    for gear_id in gear:
        for ob in build_item_parts(gear_id):
            bone = ob.name[len("gear_"):]
            bone = bone[:-2] + "." + bone[-1] if bone.endswith(("_L", "_R")) else bone
            world = ob.matrix_world.copy()
            ob.parent = rig
            ob.parent_type = "BONE"
            ob.parent_bone = bone
            bpy.context.view_layer.update()
            ob.matrix_world = world
        for part in GEAR_HIDES[build_items.ITEMS[gear_id][1]]:
            if gear_id != "gibao" or part != "Sleeves":
                bpy.data.objects[part].hide_render = True
                bpy.data.objects[part].hide_set(True)
    for item_id, socket, hides in ((weapon, "socket_hand_R", []), (offhand, "socket_hand_L", []),
                                   (helmet, "socket_head", ["Hood"])):
        if not item_id:
            continue
        ob = build_item(item_id)
        ob.parent = bpy.data.objects[socket]
        ob.matrix_parent_inverse.identity()
        ob.matrix_basis.identity()
        for part in hides:
            bpy.data.objects[part].hide_render = True
            bpy.data.objects[part].hide_set(True)
    rig.animation_data.action = bpy.data.actions[action]
    bpy.context.scene.frame_set(frame)
    return ns


def lineup(ids=None, spacing=0.45):
    """Every item side by side (weapons upright), for a quick look."""
    common.new_scene()
    common.preview_lights()
    for i, item_id in enumerate(ids or list(build_items.ITEMS)):
        ob = build_item(item_id)
        ob.location.x = i * spacing
        if build_items.ITEMS[item_id][1] == "helmet":
            ob.location.z = 0.6
