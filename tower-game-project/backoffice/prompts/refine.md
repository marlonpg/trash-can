The designer looked at the result in the Tower Studio (the 3D model and the renders on the hero) and
asks for a change to "{name}" (model {model}, slot {slot_name}):

{notes}

{restored}Do it the same way as before:
1. Change its builder in tower-game-project/{where} (the function registered as "{model}"). Keep the
   style of the game: low-poly, few materials from the common palette, dark and worn, readable from a
   high camera. Change only what was asked; keep what the designer did not mention.
2. Export again in Blender: mm["make_items"](["{model}"]) (as before), which rewrites
   tower-game-project/assets/models/items/{model}.glb and its icon.
3. Check it on the hero: `{preview_call}`, then render_preview(view="game") and render_preview(view="front").
   Fix size, position or clipping, and export again if you changed anything.

Rules: only edit files in tower-game-project/art/scripts/ and the exported .glb/.png; do not edit
scripts/*.gd, data/*.json or the backoffice; do not commit.
Finish with a short summary of what you changed (2-4 sentences, plain words), then one last line:
CARD: <a line of flavour text for the in-game item card, dark and evocative, under 140 characters>
