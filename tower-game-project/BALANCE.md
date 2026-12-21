# Balance

All numbers live in code (`scripts/game_data.gd`, section "balance"); this file explains them.
Every monster has a **level**, and HP, damage, XP, gold and the items it drops all come from it.
The smoke test checks the key rules, so if you change a formula, update this file too.

## Character progression (Mu Online style)

**XP to reach level L:** `10 × (L + 8) × (L − 1)²` (a cubic curve: the first levels go fast, then it slows down).

| Level | XP to the next level | Total XP |
|---|---|---|
| 1 | 100 | 0 |
| 2 | 340 | 100 |
| 3 | 640 | 440 |
| 4 | 1 000 | 1 080 |
| 5 | 1 420 | 2 080 |
| 10 | 4 420 | 14 580 |
| 20 | 14 920 | 101 080 |
| 50 | 82 420 | 1 392 580 |

Maximum level: 100.

**Attributes:** you start with Força 20, Agilidade 20 and Vitalidade 20. You get **5 points per level** and spend them in the character panel (`I` key or the CHARACTER / BAG button).

| Attribute | Effect |
|---|---|
| Força | +2% damage per point (20 Força = ×1.4) |
| Agilidade | +0.5% attack speed and +0.2 defense per point |
| Vitalidade | +3 life per point |

**Derived stats:**

- **Life** = 40 + 3 × Vitalidade + 3 × (level − 1). That is 100 at level 1. "+life" affixes add on top.
- **Damage** = weapon damage × Força multiplier × damage affixes × altar buff.
- **Attack time** = 0.5 s ÷ (1 + Agilidade bonus + attack-speed affixes), never below 0.2 s.
- **Critical hit:** 5% base plus crit affixes. A crit does double damage.
- **Defense** = Agilidade ÷ 5 + armor of everything worn.
- **Damage blocked** = defense ÷ (defense + 20 + 4 × attacker level), capped at 85% (`MAX_REDUCTION`): you always take at least 15% of a hit.
  - Stronger monsters pierce more of your defense, so armor never makes you immune.
  - Example: 10 defense blocks 29% of a level 1 ant's bite, but only 15% of a level 9 hit.

## Monsters

**Base formulas:**

- HP = 25 + 12·L + 1.2·L²
- Damage = 4 + 2.2·L
- XP = (L + 25)·L ÷ 3

Each monster type multiplies these. Monsters have no defense of their own yet; their HP scaling covers that role.

Stats at the levels each monster appears (HP / damage / XP per kill):

| Monster | Level | HP | Damage | XP | Mechanic |
|---|---|---|---|---|---|
| Formiga-bala (bullet ant) | 1 / 2 / 3 | 13 / 19 / 25 | 3.7 / 5 / 6.4 | 5 / 11 / 17 | swarm of 3–5; painful sting = short poison; alarm (hit one, the nest comes) |
| **Escorpião-preto (Tityus obscurus)** — boss F1 | 5 | 518 | 19.5 (sting ×1.7) | 600 | pincers + telegraphed sting with strong poison; counter-stings when hit up close |
| Aranha-armadeira | 5 / 8 | 80 / 138 | 13.5 / 19.4 | 45 / 79 | very fast, leaps at you (marked path), venomous bite |
| Coral-verdadeira | 5 / 8 | 92 / 158 | 16.5 / 23.8 | 55 / 97 | hidden in the leaves until you step close; neurotoxic bite slows + poisons; bites back when hit |
| **Jararaca-da-Amazônia** — boss F2 | 12 | 1538 | 39.5 | 1776 | camouflage + ambush: lightning strike along a line (bleeding), then retreats and hides again |
| Piranha-vermelha | 11 / 13 | 121 / 154 | 14.1 / 16.3 | 79 / 99 | schools of 3–5 that never leave their pool; rapid successive bites |
| Poraquê | 12 / 14 | 444 / 557 | 33.4 / 38.3 | 192 / 237 | alone in a pool; electric discharge around it (stun) + two weaker pulses |
| **Sucuri-verde** — boss F3 | 16 | 2621 | 47 | 2624 | lunges along a line and constricts: you can't move and take squeeze damage; deal 6% of her HP to break free |
| Abelha-africanizada | 15 / 17 | 104 / 127 | 12.9 / 14.5 | 80 / 95 | flying swarms of 5–8 (cross walls); stings stack poison; alarm pheromones |
| **Jacaré-açu** — elite F4 | 19 | 2402 | 64.1 | 1672 | waits in the water mid-maze; heavy bite in front, tail sweep if you get behind it, short charges |
| **Onça-pintada** — boss F4 | 22 | 4349 | 73.4 | 4136 | circles you, leaps, claw swipes + crushing bite; enraged (faster) below 50% |
| **Curupira** — floor 5 | 28 | 7811 | 52.5 | 5936 | calls armadeiras, corais and bees (level 27) at 70% and 40% |

Biology rule (from the fauna design doc): venom only where the real animal has it. The sucuri,
piranha, jacaré and onça never poison; the poraquê stuns with electricity, not a bite.

**Status effects on the hero** (shown under the XP bar):

- Poison / bleeding: damage over time (monster damage × the effect's dps), ignores defense. Bee poison stacks up to ×5.
- Slow (numbness): movement × 0.55. Water: movement × 0.65.
- Stun: no moving, attacking or skills. Constricted: no moving until she lets go or you break free.

**Rank multipliers:**

- XP: normal ×1, champion ×3, elite ×6, boss ×12.
- Champions also get ×2.5 HP and a modifier. Elites and bosses don't get knocked back.

**XP penalty:** when a monster is more than 5 levels below you, its XP drops by 19% for each extra level, down to a minimum of 5% (the Diablo 2 rule). Farming floor 1 forever stops paying off.

| Levels below you | 6 | 7 | 8 | 9 | 10+ |
|---|---|---|---|---|---|
| XP kept | 81% | 62% | 43% | 24% | 5% |

**Floors** (the fauna of the Brazilian Amazon, from the forest floor up). Every floor's boss guards
the KEY in the farthest cell / clearing; monsters get stronger deeper in. The stairs up are in a
cell at least 60% of the deepest walk from the start (`FloorGenerator.DOOR_DEPTH`), the one of
those farthest from the key. The hero arrives in front of the stairs down, in the start cell.

| Floor | Monster levels | Layout |
|---|---|---|
| 1 — Chão da Floresta | 1–3 | 7×7 maze with few loops, ~54 bullet ants (packs of 3–5), Tityus (level 5); leaf litter, roots, logs |
| 2 — Floresta Fechada | 5–8 | 64 m open jungle, 16 small clearings + tight trails; ~40 armadeiras and corais (2:1, packs of 2–3), Jararaca (level 12) |
| 3 — Floresta Alagada | 11–14 (piranhas 11–13, poraquês 12–14) | 66 m open jungle, 15 clearings, ~45% flooded (slow); ~42 piranhas and poraquês in the water; Sucuri (level 16) |
| 4 — Domínio dos Gigantes | 15–17 | 76 m open jungle, 16 big glades, ~25% water; ~62 (bee swarms of 5–8); Jacaré-açu elite (19) mid-way; Onça (level 22) |
| 5 — Trono do Curupira | 28 (summons 27) | boss arena (to be redesigned) |

A floor's levels go from the start to the far end (by depth). A monster of the pool can have its own range
(`spawns.levels`, e.g. `{"piranha": [11, 13]}`; the map editor's "Random monsters" box); bosses and elites have one level.

The Tower Gate lets you start on any floor you have reached.

Expected progress for a full clear of each floor: floor 1 ≈ 950 XP (level ~4); floor 2 ≈ 2 650 XP
(level ~6); floor 3 ≈ 4 500 XP (level ~8); floor 4 ≈ 7 100 XP (level ~10). Floors 3 and 4 are meant
to be harder than your level: clear the earlier floors again, or find better gear, before pushing.

## Loot

All of this is data: `data/loot.json`, tuned in the Tower Studio's Loot tab (with a drop simulator); the numbers
below are the shipped ones. Each kill rolls its loot table once per "roll". A roll gives one of: gold, a potion, a jewel, an item, or nothing.
On top of that, a monster may have **named drops** (`drops` in `data/monsters.json`, set in the Tower Studio): an item
of one base with its own chance per kill, at the monster's level, of a set rarity or rolled with magic find
(`GameData.named_drops`, `Items.namedDrops`). The shipped monsters have none yet.

| Table | Rolls | Gold | Potion | Jewel | Item | Extras |
|---|---|---|---|---|---|---|
| swarm (ants) | 1 | 25% | 4% | 3% | 5% | |
| normal | 1 | 50% | 10% | 10% | 12% | |
| elite | 4 | 45% | 15% | 15% | 20% | always 1 item and 1 good jewel; item level +1; +100% magic find |
| boss | 6 | 45% | 10% | 5% | 30% | always 1 item and 1 good jewel; item level +2; +100% magic find |

Champions add two "normal" rolls one level higher with +50% magic find, plus a 40% chance of a jewel.
Chests (the `chest` table): 3 rolls like "normal", one level above the floor, and always a jewel.

**Gold per pile:** 0.6–1.4 × (3 + 2 × monster level).

- Level 1 gives 3–7 gold; level 5 gives 8–18; level 9 gives 13–29.
- A floor 1 clear gives about 60–100 gold, plus the boss's and the chest's drops.
- For comparison, a potion costs 25 gold.

**Landmark clearings (floors 2–4):** two per floor, picked from the floor's set (`main.gd` `LANDMARKS`).

- Each has a chest (3 loot rolls at item level +1, plus a jewel) guarded by a small pack at the floor's top monster level. One guard is always a champion.
- Floor 2: rubber tappers' camp (2 corais) or armadeira nest (4 armadeiras).
- Floor 3: sunken stilt house (4 piranhas) or wrecked canoe (1 poraquê); both in flooded clearings.
- Floor 4: hive tree (6 bees) or Marajoara urns (4 bees).
- Guards are extra monsters on top of the floor's count.

**Jewels** (`GameData.JEWELS`): each jewel drop picks one by weight among those the monster's level allows.

| Jewel | Kind | Weight | Min level | Effect |
|---|---|---|---|---|
| Lapis of Dawn | upgrade | 40 | 1 | +0 → +6 (100%) |
| Carnelian of Fate | upgrade | 20 | 5 | +6 → +9 (50%, failure drops a level) |
| Obsidian of the Abyss | upgrade | 3 | 5 | +9 → +15 (40%..15%, failure destroys) |
| Jade of Awakening | craft | 22 | 1 | adds an affix: plain → magic, magic up to 2 (1 prefix + 1 suffix), rare up to 4 |
| Amber of Change | craft | 14 | 1 | rerolls every affix of a magic / rare item, same number |
| Pearl of the River | craft | 9 | 2 | rerolls the values of the affixes (and washes out Garnets) |
| Emerald of Ascension | craft | 5 | 3 | magic → rare, adds an affix |
| Garnet of Life | craft | 4 | 3 | one random affix + (half its range, rounded up, + its per_floor); max 3 per item |

At level 1–2 that is Lapis 53%, Jade 29%, Amber 18%; at level 5+ Lapis 34%, Carnelian 17%, Obsidian 2.6%.

**Good jewels (bosses and elites, `precious`):** from monster level `precious_min_level` (13, the Jararaca) up, their
jewels use `precious_jewels`: Lapis 45%, Carnelian 25%, Emerald 12%, Garnet 10%, Obsidian 8%. Weaker bosses (the
Tityus, level 6) drop from the normal list above. A boss drops about 1.3 jewels (1 sure + 6 rolls × 5%): about 0.1
Obsidian a kill, one every ~10 bosses; an elite (Jacaré) ~1.6 jewels, ~0.13 Obsidian.
Items remember their item level (`ilvl`), which sets the affix ranges of crafting.

**Items:** the item level equals the monster's level.

- **Names and rarity:** every item keeps the plain name of its base ("Foice"); the colour tells the
  rarity, and the card's second line names it ("Unique Weapon · 44 damage").

  | Rarity | Colour | Chance per item | Affixes | Damage / armor | Durability | Sell value |
  |---|---|---|---|---|---|---|
  | Common | white | the rest | 0 | ×1 / +0 | 40 | ×1 |
  | Magic | blue | 30% | 1-2 | ×1.1 / +1 | 50 | ×1.6 |
  | Rare | yellow | 7% | 3-4 | ×1.2 / +2 | 60 | ×2.8 |
  | Unique | orange | 1% | 5 (2 prefixes + 3 suffixes) | ×1.35 / +3.5 | 80 | ×4.5 |

  Magic find multiplies the three chances (elites and bosses +100%). Rares and uniques get a soft
  light beam on the ground and the rare chime. Crafting can't make a unique (Emerald: magic → rare).

- **Weapon damage** = (5 + 1.6 × item level + 0–2) × the base's multiplier (Adaga 0.85 … Machado 1.25). Magic weapons get +10%, rare +20%, unique +35%.
- **Armor pieces** (Mu Online style) = the piece's own defense (`armor` in `items.json`) + magic +1, rare +2,
  unique +3.5. It doesn't grow with the item level: better sets and upgrades do that. Each piece drops
  only from monsters of its drop level (`min_level`) up; below every piece of a slot, a weapon drops instead.

  | Set (aura colour) | Helm | Armor | Pants | Gloves | Boots | Total | Drop levels |
  |---|---|---|---|---|---|---|---|
  | Couro (orange) | 5 | 10 | 7 | 2 | 2 | 26 | 4–10 |
  | Bronze (bronze) | 12 | 19 | 15 | 9 | 9 | 64 | 12–18 |
  | Escamas (green) | 24 | 34 | 28 | 20 | 21 | 127 | 22–28 |
  | Ferro = the Metal set (gray) | 50 | 60 | 52 | 42 | 42 | 246 | 42–48 |

  Drop level per piece: Couro helm 6, armor 10, pants 8, gloves 4, boots 5; Bronze 16 / 18 / 15 / 13 / 12;
  Escamas 26 / 28 / 25 / 22 / 22; Ferro 46 / 48 / 45 / 42 / 42. Planned: Latão (white, 35 / 42 / 38 / 29 / 30,
  drop 32–38). Elmo Cornudo and Peitoral da Onça are retired (no longer drop; the ones players hold stay).
- **Jewelry** (amulet, ring): no armor, always magic or better (only affixes).
- **Which slot drops:** weapon 34%, helmet 12%, armor 12%, gloves / pants / boots 10% each, amulet / ring 6% each.
- **Affix values** grow by their `per_floor` amount for every 2 item levels.
- **Bases with `min_level`** only drop from monsters of that level up: the armor sets above; Muiraquitã,
  Anel de Ouro 3; Machado 4.
- **Starting weapon:** a plain Facão (6 damage), marked `starter` (it stays out of corpses and the vault).
- **River trader:** sells items at the highest monster level of your best floor.

**Upgrades (+1 … +15, `GameState.upgrade`, `GameData.upgrade_rule`):** drop the jewel on any weapon
or armor piece, worn or in the bag (not amulets or rings), one jewel per drop.
Each + adds (to a weapon's damage, `damage_pct` / `damage_flat`, or an armor piece's armor) a share of the armor the piece has so far, then a flat amount (`upgrades` `armor_pct`,
`armor_flat` in `loot.json`, `GameData.upgraded_armor` / `upgraded_damage`): Lapis levels +3; Carnelian levels +5% then +3; Obsidian levels
+10% then +5. The % counts what earlier levels gave, so later levels give more. Example, leather boots with 6.6 armor:
+6 = 24.6, +9 = 38.0, +15 = 105.9 (the old +10% per level gave 10.6 / 12.6 / 16.6). A 20-damage weapon: +6 = 38, +9 = 53.4, +15 = 133.3.
The jewel and the chance depend only on the current +; the jewel is the whole price (no gold):
Lapis to +6 (safe), Carnelian +6 → +9 (50%, failure drops one level), Obsidian +9 → +15
(40% down to 15%, failure destroys the item; a destroyed weapon leaves the rusty facão).

**Upgrade looks (`GameData.glow_tier`, Mu Online style):** +0…+6 dull and matte (no shine); +7 a faint shine; +11 polished and reflective
with a soft rim of light; +15 blazing, with a strong rim and glints.

**Sets and auras (`GameData.SETS`, `set_aura`):** Couro (Capuz, Gibão, Luvas, Calça, Botas de
Couro), Bronze (Elmo, Couraça, Perneiras, Manoplas, Grevas de Bronze), Escamas (Elmo, Armadura,
Perneiras, Luvas, Botas de Escamas) and Ferro, the Metal set (Elmo, Couraça, Manoplas, Perneiras, Grevas). Wearing all five pieces of one
set with every piece at +11 or more gives a faint, see-through aura (a soft glow behind the body
and a few motes in the set's color); every piece at +15 gives the strong aura, a bright glow with
licks of light and drifting motes around the body. Nothing is drawn on the ground.
The weapon doesn't count. Elmo Cornudo and Peitoral da Onça belong to no set yet.

## Hardcore death

**Bag:** 24 squares. An item takes one; each jewel kind you carry is one stack (one square,
any count). Jewels are never refused when the bag is full; items are (they sell for gold).
The vault (40 squares) works the same way.

When you die, **everything you carry stays on that floor**: worn gear (except the free rusty facão), the bag, gold, jewels and potions. You wake up in the camp with only a rusty facão.

**Recovering your remains:**

- Your remains appear the next time you enter that floor, at about the same depth of the maze where you fell. Look for a pale blue light.
- Walk over them to take everything back. Gear goes back on if the slot is empty or only holds the rusty facão; everything else goes to the bag.
- Whatever doesn't fit stays in the remains.

**Dying again before recovering them loses the old remains forever.** The vault is the only safe place.

## Vault

The **Baú dos Sobreviventes** stands in the camp, away from the trader.

- It holds 40 items, plus any amount of gold and jewels.
- Everything in it is safe from death.
- To move items, open the chest itself. Anywhere else, the character panel's VAULT tab shows its contents (look only).

## Sources

- Diablo 2 experience rules and the level-difference penalty: [classic.battle.net](https://classic.battle.net/diablo2exp/basics/experience.shtml), [Diablo Wiki](https://diablo2.diablowiki.net/Experience), [D2R calculator](https://d2r-experience-calculator.pages.dev/calculations), [level table](https://classic.battle.net/Diablo2exp/basics/levels.shtml).
- The XP curve is "Mu-like": a cubic curve with fast early levels and slow late ones, plus 5 points per level for Mu's Str/Agi/Vit. It is not a copy of Mu Online's exact numbers.
