# Spec: Personality Traits and Stand Awakening

Every character has a personality made of trait points. You set them at character creation, your life changes them, and when the Arrow pierces you in Part 3 or Part 4, your personality decides your Stand. Stands are never rolled.

Status: the trait system is built in **M2** (creation, dialogue, NPC reactions, passives) and grows from there. Stand matching is built in **M11**, with a second awakening in **M13**. See `docs/game-design.md` for the overall structure.

## Design Decisions (locked)
- **Entangled tree:** 10 root traits. Branches sit *between* two roots and need points in both.
- **Set at creation, changed through life:** story choices and how you fight shift your trait points over time.
- **New generations start with an inherited lean:** a small echo of the parent's traits, the rest allocated freely.
- **Traits do more than pick Stands:** they unlock dialogue options, change how NPCs react to you, and give small passives.
- **Vague hints only:** players see where they lean ("Your spirit leans toward stillness and strength"), never the Stand name.
- Canon JoJo Stands only; the pool grows over time. Every copy of a Stand is identical.
- The tree has 10 roots and 21 branches (v1). Add deeper nodes only when a new Stand needs them.

## Root Traits (10)

| Root | Canon example |
| --- | --- |
| Resolve | Jonathan, Jotaro |
| Pride | Dio, Polnareff |
| Passion | Avdol, Josuke |
| Compassion | Jonathan, Josuke |
| Cunning | Joseph, Kakyoin |
| Composure | Jotaro, Kira |
| Curiosity | Joseph, Rohan |
| Ambition | Dio, Giorno |
| Fear | Koichi, Okuyasu |
| Desire | Kira, Yukako |

## Shared Branches v1 (21)

A branch unlocks when **both** of its roots have at least 2 points. Each branch holds 0 to 4 points. Every root connects to 4 or 5 branches, so no personality is a dead end.

| Branch | Roots | Flavor |
| --- | --- | --- |
| Protector | Resolve + Compassion | Shields others |
| Stoicism | Resolve + Composure | Unshakable calm |
| Courage | Resolve + Fear | Acts despite fear |
| Honor | Resolve + Pride | Fights fair, keeps oaths |
| Fury | Passion + Pride | Hot temper |
| Righteousness | Passion + Compassion | Justice burns bright |
| Obsession | Passion + Desire | Can't let go |
| Recklessness | Passion + Curiosity | Leaps first |
| Healer's Heart | Compassion + Composure | Mends what's broken |
| Loyalty | Compassion + Fear | Holds tight to friends |
| Dominance | Pride + Ambition | Rules over others |
| Manipulation | Pride + Cunning | Bends people to their will |
| Artistry | Pride + Curiosity | Creates and observes |
| Deception | Cunning + Fear | Lies to survive |
| Patience | Cunning + Composure | Waits for the moment |
| Ingenuity | Cunning + Curiosity | Tricks and improvisation |
| Detachment | Composure + Ambition | Cold and distant |
| Greed | Ambition + Desire | Always wants more |
| Restraint | Desire + Composure | Hides a hunger behind a quiet life |
| Paranoia | Desire + Fear | Guards what it wants at any cost |
| Vision | Ambition + Curiosity | Chases a dream others can't see |

## Points
- Each root holds 0 to 5 points.
- **Creation budget: 10 points.** Opening a branch costs at least 4 root points first (2 in each root), so a starting character has room for one or two branches. Every choice is a real tradeoff.
- **Inherited lean:** a new generation starts with 2 of the parent's points already placed, taken from the parent's two strongest roots (tunable in `data/`). The player allocates the other 8.
- **Changes through life** move points; the total stays 10:
  - **Story choices:** key decisions shift 1 point from one node to another.
  - **How you fight:** play style slowly nudges points toward matching nodes (see Play Style Signals).
  - Cap: at most 3 points move per era, so creation choices still matter. Tunable.
- The player always sees their current traits; changes show with a short message ("Your Patience grows").

## Trait Uses Outside Stands (from M2)
- **Dialogue options:** some lines require a trait level (a Pride boast, a Cunning lie, a Compassion plea).
- **NPC reactions:** NPCs greet, trust or fear you differently based on your strongest traits.
- **Small passives:** each root gives a minor bonus at 3+ points (e.g. Patience: slightly longer parry window; Fear: slightly faster dodge recovery). Keep them small; they must never decide fights. Values in `data/`.

## Stand Pool and Profiles

A profile is a set of weights (1 to 3) on roots and branches. Profile rules:
- Every profile includes at least one branch at weight 2 or more. Root-only profiles match too many builds.
- When matching, each branch weight also adds half its value to both of the branch's parent roots (a player with Manipulation always has Pride and Cunning too).

The full v1 roster (60 Stands: every playable Part 3 and Part 4 Stand plus six later-part Stands, with weights and calibration factors) is in `docs/reference/stand-roster.md`. Read it when adding or tuning a Stand. Only implemented Stands enter the pool. The first pool (M10) is Star Platinum, Magician's Red, Hierophant Green and Silver Chariot; The World joins once time stop works.

**Era weighting:** one shared pool; Stands from the current era get a ×1.10 score bonus (tunable). Later-part Stands (Part 5+) never get the bonus.

**Homeless traits:** with only the first pool, Fear- and Curiosity-centered builds have no close match and use the fallback. Hermit Purple (Part 3) and Echoes, Heaven's Door and Achtung Baby (Part 4) give them homes as the pool grows.

## Matching
1. Build the player's node vector from current trait points, each node divided by its cap (roots /5, branches /4).
2. Add hidden factor bonuses (below).
3. Expand each Stand's profile with implied root weights (half of each branch weight to both parent roots).
4. **Score = cosine similarity** between the player vector and the expanded profile. This rewards matching a Stand's overall shape, not just piling points on its nodes.
5. Multiply by the Stand's **calibration factor** (0.80 to 1.20) and the era bonus.
6. Highest score wins. **Fallback:** if the top two are within 2% of each other, decide by hidden factors; if still tied, pick the Stand whose highest-weighted root is the player's highest root.

Hidden factors may contribute at most 30% of the final score.

**Calibration factors** keep win rates even. They are produced by an auto-tune tool (`tools/calibrate_stands.gd`) that runs random builds, nudges each factor toward a fair share, and writes them to `data/stands/<stand_name>/profile.tres`. Re-run it every time the pool changes, then run the coverage test.

## Hidden Factors (ancestors)
A character's own life changes their visible traits directly. **Ancestors' lives** feed hidden factors instead:
- **A: Story choices** logged across each ancestor's playthrough; each adds +1 hidden point to one or two nodes, normalized so long playthroughs don't outweigh the cap.
- **B: Play style** across each ancestor's real fights (same "real fights only" rule as stat growth).
- **Generation weighting** (starting values for a Part 4 character): parent 35%, grandparent 28%, great-grandparent 22%, great-great-grandparent 15%. Tunable.
- **Vampire ancestor:** small tilt toward Stands favoring Dominance, Pride or Detachment.
- **Immortal Pillar Men** have no ancestors in this sense; their own long life feeds the hidden factors. Their Stand works at reduced power (a user-side penalty).
- **Adopted heirs** of a Pillar Man inherit no hidden factors.

## Play Style Signals
Used both for nudging the current character's traits and, after they pass, as hidden factor B for descendants.

| Signal | Nudges toward |
| --- | --- |
| Time spent attacking vs. total fight time | Fury, Dominance |
| Successful blocks | Stoicism, Courage |
| Dodges and repositioning | Patience, Cunning |
| Attacking enemies who are down vs. letting them get up | Dominance vs. Honor |
| Protecting an NPC ally when one exists | Protector |
| Using environment and tricks (thrown objects, traps) | Ingenuity |

## Respec (Rokakaka)
Open question: since traits now change through life, what eating a Rokakaka does is being redesigned. Ask before building it.
- Rokakaka sources stay: rare boss drops, a Rokakaka tree questline, trading.

## Growing the Tree (rules for adding a Stand)
1. Implement the Stand fully first.
2. Write its profile. Reuse existing nodes; add a new branch (between two roots) or deeper node only when the Stand's personality can't be expressed with current nodes.
3. Add the canon user's build, re-run calibration, then run the coverage test. Fix the profile until it passes.
4. Bump `tree_version`. Existing characters keep their Stand and get one free trait adjustment when the version changes.

## Coverage Test (`tests/test_stand_coverage.gd`)
Generate at least 30,000 random legal allocations (raise to 100 × N for a large pool) with random hidden factors, once per era with that era's bonus. With N Stands in the pool (fair share 1/N):
- Each current-era Stand wins at least 0.5/N; every cross-era Stand can win at least once; none wins more than 3/N or 35%, whichever is lower.
- Every Stand can be reached with some allocation and zero hidden factors.
- **Canon check:** an archetype build for each Stand's original user (10 points, legal) must land on that Stand **in the Stand's home era** (Jotaro on Star Platinum, Dio on The World, Kira on Killer Queen, and so on). Store these builds in `tests/canon_builds.tres` and add one for every new Stand.
- Print the distribution table in the test output.

## Data Layout
- `data/traits/trait_tree.tres`: roots, branches and their parent roots, caps, unlock thresholds, `tree_version`
- `data/traits/passives.tres`: root passives and thresholds
- `data/stands/<stand_name>/profile.tres`: trait weights
- `data/story/story_choices.tres`: story choices per era and the nodes they shift
- `scripts/awakening/stand_matcher.gd`: pure function, traits + hidden factors in, Stand ID out. No scene dependencies.
- `data/traits/awakening_tuning.tres`: era bonus, implied root share, calibration tool limits
- `data/stands/stand_roster.tres`: every profile in roster order (pools are picked from it)
- `scripts/awakening/`: GDScript port of the Python reference sim (`trait_sim.gd` build generators, `stand_calibrator.gd`, `archetype_search.gd`, `py_random.gd` for exact replay). Tools: `tools/calibrate_stands.gd`, `tools/find_archetype_builds.gd`.
- Parity tests against the Python sim: `tests/test_stand_matcher.gd` (fast) and `tests/test_stand_coverage.gd`; reference output in `tests/fixtures/trait_sim_reference.json` (regenerate with `docs/reference/trait_sim/make_fixtures.py`).
- Not ported yet (not in the reference sim): hidden factors and the 2% fallback. Story choices and passives data come with M2.

## Multiplayer
- Traits, their change history, hidden factors and the resulting Stand save with the character.
- The host validates trait totals (budget, caps, unlocks) and recomputes the match before accepting a Stand.
