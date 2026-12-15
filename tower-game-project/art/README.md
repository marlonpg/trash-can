# Art pipeline

Every model is **built by a Python script in Blender** (driven by Claude through the Blender MCP,
see `tools/blender_mcp/`). To change a model, edit its script and re-run it. Nothing is hand-made
in the `.blend` files, they are just saved for inspection.

```
art/scripts/common.py       shared helpers + the dark-medieval palette
art/scripts/build_hero.py   the hero mesh ("O Andarilho")
art/scripts/rig_hero.py     skeleton, skinning, sockets, animations (Idle, Run, Attack, Hit, Die)
art/scripts/build_items.py  one function per item model (weapons, helmets, ...) + the body gear below
art/scripts/hero_shape.py   the hero's joints (shared by the body and the armor that must fit it)
art/scripts/body_gear.py    armor, gloves, pants, boots, amulets, rings: pieces tagged with bones
art/scripts/icons.py        inventory icons: each item rendered to assets/icons/items/<id>.png
art/scripts/creatures.py    monsters: rigid-skinned bugs (ant, scorpion) with their actions + the Creature rig class
art/scripts/fauna.py        Amazon fauna of floors 2-4: armadeira, coral, jararaca, sucuri, poraque, piranha,
                            abelha, jacare, onca (serpent / spider / fish / bee / quadruped builders)
art/scripts/props.py        static jungle props (kapok, dead_tree, stump, log, rock, roots, fern, mushrooms,
                            reeds, skeleton) -> make_props() -> assets/models/props/; kept low for the camera.
                            Barrier props bush, thicket, boulders line the paths: scripts/forest.gd turns
                            every maze wall into a wobbly row of them (round colliders, no walls in a jungle)
                            and fades the tall ones (kapok, thicket, dead_tree) when they hide the hero
                            stairs_gate: the floor exit / Tower gate (scripts/stairs_gate.gd sets it into a wall).
                            Landmark set pieces for floors 2-4: tapper_hut, spider_web, stilt_ruin, canoe_wreck,
                            hive_tree, urns (main.gd LANDMARKS)
art/scripts/camp_art.py     the survivors' cave: blacksmith, trader, healer, survivor_a/b (posed skin-modifier
                            humanoids, no rig), vault_chest, tent, forge, cave_rock -> make_camp() ->
                            assets/models/camp/; camp.gd falls back to primitives when one is missing
art/scripts/curupira.py     the floor 5 boss after the concept art: hunched, burning hair, rags, bone staff,
                            FEET TURNED BACKWARDS (toes behind him); actions Idle Walk Attack Dash Whistle Summon Die
art/scripts/make_models.py  make_all() / make_hero() / make_items([...]) / make_monsters([...])
                            / build_monster(id, action, frame) / preview(...) / lineup()
```

In Blender (through the MCP):

```python
MM = r".../art/scripts/make_models.py"
mm = {"__file__": MM}
exec(open(MM).read(), mm)
mm["make_all"]()                                    # exports assets/models/hero.glb + items/*.glb
mm["preview"](weapon="machado", helmet="helm_horned")   # then render_preview
```

## Inventory icons

The inventory is Mu Online style: every item is one square showing its icon. `make_items()` also
renders each item's icon (`make_icon(id)`: 128 px, transparent, weapons diagonal or upright with
the widest side to the camera, helmets in 3/4 view). The smoke test fails if a base has no icon.

## Monsters

`creatures.py` and `fauna.py` build each monster from simple parts; every part follows exactly
one bone (rigid skinning, like an action figure; perfect for chitin). `make_monsters()` exports
`assets/models/monsters/<id>.glb` and saves `art/<id>.blend` (`make_models.MONSTERS` lists them all).

- Snakes and eels (`serpent()`): a chain of bones from a `root` in the middle (`f*` towards the head,
  `b*` towards the tail), so rotating one bone moves everything farther from the middle. Lunges move
  the `root`, never a neck bone, or the head tears away from the body.
- Joints of rigid parts get an overlapping ball so bends don't open gaps.
- Mood: dark, desaturated bodies; eyes glow (eyeshine / corrupted red) so monsters read in the dark.
  Warning colours (coral rings) are allowed to pop. Venom parts only where the real animal has them.

- In Godot a monster uses its model when its `ENEMIES` entry has `"model": "<id>"`
  (`scripts/enemy.gd`); otherwise it gets placeholder shapes.
- Size: 1 unit = 1 m at Godot `size` 1.0.
- Every monster needs the actions `Idle`, `Walk` (both looped in Godot) and `Die`, plus one per attack:
  `Attack` (bite/melee), `Pinch` and `Sting` (scorpion), `Tail` (jacaré), `Dash` (Curupira). See `enemy.gd` `ANIMS`.
  The Curupira also plays `Whistle` and `Summon` from `curupira.gd`; its fire is added in Godot on the `hair` bone.
  The attack action is stretched so its strike lands when the ground telegraph ends.
- Leg poses: use `fwd/lift/fold(side, degrees)`, which flip the sign for the right side.

## Conventions

- Blender +Z up, models face **-Y**, 1 unit = 1 m. In Godot that becomes +Y up, facing **+Z**.
- The hero is ~1.87 m tall.
- **Items** have their origin at the attachment point:
  - weapons: where the hand grips, blade/head along **+Z** (an axe's edge faces -Y);
  - helmets: the center of the head (the head is an ellipsoid of radii 0.085 × 0.1 × 0.11).
- **Sockets** on the hero (empties parented to bones → `BoneAttachment3D/socket_*` in Godot):
  `socket_hand_R`, `socket_hand_L`, `socket_head`, `socket_back`.
- **Parts** that equipment can hide are separate meshes in `hero.glb` (now: `Hood`).

## Equipment shows on the character (Mu Online style)

`scripts/character_rig.gd` puts each equipped item's model on its slot's socket and hides
the parts the slot covers. Upgraded items glow: +7 blue, +9 gold, +12 red.

**Add a new item** (e.g. a scimitar):
1. Write `def cimitarra(P): ...` in `build_items.py` and add it to `ITEMS`.
2. Run `make_items(["cimitarra"])` → `assets/models/items/cimitarra.glb`.
3. Add `"cimitarra": {"slot": "weapon", "name": "Cimitarra", "model": "cimitarra", "damage": 1.1}`
   to `ITEM_BASES` in `scripts/game_data.gd`. It now drops, sells and shows in the hand.

**Add a new slot** (e.g. a shield):
1. Add `"offhand": {"name": "Shield", "socket": "socket_hand_L", "hides": []}` to `SLOTS`
   in `game_data.gd` (add a socket in `rig_hero.py` if none fits).
2. Model the items and add bases with `"slot": "offhand"` (and `"armor"`).
   Equip/unequip, saving, the trader's bag, auto-equip and the visuals all follow `SLOTS`.

**Body gear** (armor, gloves, pants, boots, amulet, ring) has no socket (`"socket": ""` in `SLOTS`).
The hero starts as a plain survivor (tunic, cloth sleeves, wrapped hands and feet); gear replaces
those rags:
1. In `body_gear.py`, build the pieces around the body **in its rest pose** using `hero_shape.J`
   (world coordinates) and `tag(ob, "<bone>")` each one. Long shells are split at joints (the
   cuirass is a spine half and a chest half). Stay a few mm outside the survivor's clothes.
2. Add it to `GEAR` and run `make_items(["<id>"])`: the pieces of each bone are joined into one
   object `gear_<bone>` (dots become underscores: `gear_shin_L`).
3. In Godot, `character_rig.gd` moves each `gear_*` mesh onto a `BoneAttachment3D` of that bone,
   keeping its offset from the bone's rest pose. Slots hide the survivor parts `Sleeves`, `Hands`,
   `Feet` (separate meshes, `rig_hero.py PART_GROUPS`); a base can override with `"hides"`.
4. `preview(gear=("couraca", "grevas"))` shows the hero wearing them in Blender.
