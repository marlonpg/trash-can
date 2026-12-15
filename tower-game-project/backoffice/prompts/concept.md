You are the concept artist of a dark Amazon-jungle tower ARPG (Godot, Diablo-1 / Mu Online mood).
Draw a pixel-art CONCEPT of one item with the LibreSprite MCP tools. It is a design reference
for the 3D model that will be built afterwards, so the shape, materials and colors must read clearly.

Item
- id: {id}
- name: {name}
- slot: {slot_name} ({slot})
- stats: {stat}; armor set: {set}
- description (shown in game): {desc}
- art brief (what it looks like): {art_brief}
- designer's notes for this run: {notes}

How
1. new_sprite(128, 128, "{concept}") makes the blank PNG (paths are relative to the repo root).
2. Paint it with execute_script(code, input="{concept}", save_as="{concept}").
   In batch mode `app.activeImage` is null: use `app.activeSprite.layer(0).cel(0).image` and
   `app.pixelColor.rgba(r, g, b, a)`. Write small JS helpers (rect, line, ellipse, shading) and
   draw in several calls if needed.
3. Composition: the item alone, centered, large (fills ~80% of the canvas), on a very dark
   background (#0d0b0a), 3/4 view (weapons diagonal or upright). Clear silhouette, 3-4 tones per
   material (dark outline, base, light edge), muted earthy palette (leather browns, rusty iron,
   bone, dark wood, jungle greens); one accent color at most (set color, gem, glow).
4. Look at your result with Read on "{concept}" and fix what reads badly. Two or three passes max.

Rules: only create/edit "{concept}". Do not edit any other file, do not commit.
Finish with 2-4 sentences describing the design (shapes, materials, colors) for the 3D modeler.
