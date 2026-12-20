# Writing model.py

```python
import math
from isokit import Mat, flat, fire, mix, lerp, key, TAU

NAME = 'curupira'          # same as the folder
SIZE = 'small'             # small | medium | large
LAYERS = ['shadow', 'body', 'limbs', 'head', 'face']   # bottom to top, become Aseprite layers

def pose(sc, action, i, n):
    """Draw frame i (0-based) of n into scene sc."""
```

## Space

Units are sprite pixels: `f` forward, `s` side, `u` up. (0, 0, 0) is the ground point under the creature. Model it facing +f; the engine turns it.

On screen, 1 unit of `f` or `s` moves 0.71 px sideways and 0.35 px vertically; 1 unit of `u` is 0.87 px up. So a small creature has room for about 50 units of height and 40 of reach from the origin, medium about 70 and 60, large about 100 and 80. Leave room in idle for the attack.

## Drawing

- `sc.tube(layer, mat, group, [(f, s, u, r), ...])`: a tapered limb through the points; one point is a ball. Depth is automatic.
- `group`: parts in one group merge without a line; different groups get an ink line where they overlap. Give each arm, leg, ear and the jaw its own group. Put eyes, nostrils and fangs in the group of the part they sit on.
- `Mat([outline, darkest, dark, mid, light, lightest])`: shaded by the fixed light. Shift hue along the ramp (cool darks, warm lights), don't just darken.
- `flat(color)`: unshaded, for eyes, mouth and particles. `rim=None` removes the outline, for sparks, smoke and drops.
- `fire(color)` and `sc.flame(layer, [4 mats, hottest first], group, (f, s, u), height, lean, sway, width)`: emissive, with a soft red rim.
- `sc.decal(layer, group, rows, colors, pos, normal)`: hand-drawn pixels on a surface, shown only when facing the camera. Use it for body details of 4-7 px; balls that small turn into blobs.
- `sc.ellipse(layer, '#0c0f1866', radius)`: ground shadow or glow. `sc.blobs` for long bodies.
- `mix(a, b, t)` blends materials (burning out, poison). `lerp` blends numbers. `key([...], i)` picks a per-frame value.

Shared helpers in `art/_shared` (import them directly):

- `rig.Rig(sc, pivot, pitch, roll, offset)`: `tube` and `ring` like the scene's, after tilting the whole body. Use it to lean, recoil and fall. `rig.at(p)` gives a point's final position.
- `rig.step(phase, reach, lift)`: a foot that does not slide; it covers `4 * reach` units per loop.
- `quadruped`: `legs`, `walk_feet`, and the cursed look (`EYE`, `EYE_HOT`, `SOCKET`, `ribs`, `wisps`).

Sizes that read well: eyes r 1.4-2.3 with a dark socket about 0.5 larger; fangs from r 0.9 to 0.45, 3-5 long; claws at least 3 apart or they turn into lace; limbs r 2 or more. Hats and hair must leave the eyes visible from SE and SW.

Fallen bodies are the usual cause of `EDGE`: at SIZE small, keep anything on the ground within about 22 units of the origin in `f + s`.

## Animating

Write one function per body part that takes parameters (lean, gape, heat...), and let `pose` set them per action with `key`. Use `ph = TAU * i / n` for loops so frame 8 meets frame 0.

- **idle**: breathing of 1-2 px, with one secondary motion (tail, flames, blink).
- **walk**: in place. With legs, a foot on the ground must move back in equal steps while it is down, then lift and return; opposite legs are half a cycle apart, arms swing against them, and the body bobs twice per loop. Snakes: a wave travelling backwards along the body, as in boitata.
- **attack**: frame 0 idle, 1-2 wind up away from the target, 3 strike, 4-5 impact held, 6-7 recover.
- **hurt**: frame 0 idle, 1 the biggest recoil, 2-3 recover. Hit flashes belong in a shader, not here.
- **death**: frame 0 idle, 1-2 reaction, 3-5 fall, 6-7 settled. The last frame stays on screen, so make it a good corpse and remove anything still floating that would look frozen.

Frame 0 of attack, hurt and death must be exactly idle's frame 0: make every parameter neutral at `i == 0`. `check` warns when it is not.

**Ground speed for walk**: if the planted foot (or wave) travels `D` units per loop, then D / 0.72 is units per second. On screen that is 0.71 of it horizontally and 0.35 vertically. Boitata: D = 38, so 37 px/s and 19 px/s.
