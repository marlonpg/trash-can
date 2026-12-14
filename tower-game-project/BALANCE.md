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
- **Damage blocked** = defense ÷ (defense + 20 + 4 × attacker level), capped at 75%.
  - Stronger monsters pierce more of your defense, so armor never makes you immune.
  - Example: 10 defense blocks 29% of a level 1 ant's bite, but only 15% of a level 9 hit.

## Monsters

**Base formulas:**

- HP = 25 + 12·L + 1.2·L²
- Damage = 4 + 2.2·L
- XP = (L + 25)·L ÷ 3

Each monster type multiplies these. Monsters have no defense of their own yet; their HP scaling covers that role.

| Monster | Level | HP | Damage | XP | Notes |
|---|---|---|---|---|---|
| Tocandira (bullet ant) | 1 / 2 / 3 | 13 / 19 / 25 | 3.7 / 5 / 6.4 | 5 / 11 / 17 | swarm: packs of 3–5, low drops |
| **Tityus obscurus** (elite) | 5 | 518 | 19.5 (sting ×1.7) | 400 | guards and drops the key of floor 1 |
| Onça Sombria (jaguar) | 5 / 7 | 115 / 168 | 15 / 19.4 | 50 / 75 | pounces |
| Jiboia Ancestral (boa) | 6 | 252 | 23 | 87 | slow, hits hard |
| Bugio Uivante (monkey) | 6 | 84 | 13 | 56 | ranged |
| **Curupira** (boss) | 9 | 691 | 19 | 2 040 | floor 3 |

**Rank multipliers:**

- XP: normal ×1, champion ×3, elite ×8, boss ×20.
- Champions also get ×2.5 HP and a modifier.

**XP penalty:** when a monster is more than 5 levels below you, its XP drops by 19% for each extra level, down to a minimum of 5% (the Diablo 2 rule). Farming floor 1 forever stops paying off.

| Levels below you | 6 | 7 | 8 | 9 | 10+ |
|---|---|---|---|---|---|
| XP kept | 81% | 62% | 43% | 24% | 5% |

**Floors:**

| Floor | Monster levels | Layout |
|---|---|---|
| 1 — Formigueiro das Tocandiras | ants level 1 near the start, up to 3 deep in the maze | 7×7 maze with few loops, ~36 ants, Tityus (level 5) in the farthest cell |
| 2 — Igapó Sombrio | 5–7 | 6×6, jaguars, boas and monkeys (to be redesigned) |
| 3 — Trono do Curupira | 9 (his summons are 8) | boss arena |

A full clear of floor 1 is about 750 XP (around 315 from the ants and 400 from the Tityus). That takes a new hero to level 3, almost 4. Floor 2 then starts making sense around level 4–5.

## Loot

Each kill rolls its loot table once per "roll". A roll gives one of: gold, a potion, a jewel, an item, or nothing.

| Table | Rolls | Gold | Potion | Jewel | Item | Extras |
|---|---|---|---|---|---|---|
| swarm (ants) | 1 | 25% | 4% | 3% | 5% | |
| normal | 1 | 50% | 10% | 10% | 12% | |
| elite | 4 | 45% | 15% | 15% | 20% | always 1 item and 1 good jewel; item level +1; +100% magic find |
| boss | 6 | 45% | 10% | 15% | 30% | always 1 item and 1 good jewel; item level +2; +100% magic find |

Champions add two "normal" rolls with +50% magic find, plus a 40% chance of a jewel.

**Gold per pile:** 0.6–1.4 × (3 + 2 × monster level).

- Level 1 gives 3–7 gold; level 5 gives 8–18; level 9 gives 13–29.
- A floor 1 clear gives about 60–100 gold, plus the elite's and the chest's drops.
- For comparison, a potion costs 25 gold.

**Jewels:** Lapis drops from any monster. Carnelian and Obsidian only drop from level 5+ monsters, elites and bosses.

**Items:** the item level equals the monster's level.

- **Weapon damage** = (5 + 1.6 × item level + 0–2) × the base's multiplier (Adaga 0.85 … Machado 1.25). Magic weapons get +10%, rare +20%.
- **Helmet armor** = base armor + 1.2 × item level + 0–1.5. Magic adds +1, rare +2.
- **Affix values** grow by their `per_floor` amount for every 2 item levels.
- **Bases with `min_level`** (Machado, Elmo Cornudo) only drop from level 4+ monsters.
- **Starting weapon:** the rusty Facão (6 damage).
- **River trader:** sells items at the highest monster level of your best floor.

## Hardcore death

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
