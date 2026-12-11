# Game Design (by milestone)

The source of truth for design decisions, organized by the milestone where each system is first built. Before starting a milestone, read **Global Rules** plus that milestone's section. Ask me about anything under **Open Questions**.

## The Big Picture
One bloodline through four eras, one generation per era. When a character dies, or retires after finishing their era's story, you continue as their descendant.

| Era | Setting | Powers |
| --- | --- | --- |
| Part 1 | 1880s England | Hand-to-hand, Zeppeli Hamon, vampire path |
| Part 2 | 1930s | Caesar and Lisa Lisa Hamon, Pillar Men raids, Pillar Man path |
| Part 3 | Journey to Cairo | Stands arrive; first Stand Awakening |
| Part 4 | Morioh | New descendant, second Stand Awakening |

Each era retells its part's canon story. Long-term goal: every canon Stand is added at some point.

## Global Rules (apply in every milestone)

**Multiplayer**
- Personal worlds: each player owns a world on their PC and hosts it. Friends visit while the owner is online.
- The host is authoritative for hits, damage, health, cooldowns, stat growth and world destruction.
- See CLAUDE.md "Netcode Rules" for how combat stays fair for non-host players.

**Controls and presentation**
- Mouse + keyboard and controller, both fully supported. Hard lock-on targeting.
- JoJo flair everywhere: menacing ゴゴゴ text, color-shift impact frames on big hits, barrage shouts. Voice clips are files I supply in `assets/audio/`; the game only plays files from there.

**Death**
- Open world: lose 50% of XP gained since your last rest. Never lose a level.
- Any death caused by another player (duels, arenas, open-world PvP): no penalty.

**PvP**
- Formats: 1v1 duels (challenge anyone in the world), arena free-for-all brawls, open-world PvP for players who turn on a PvP flag.
- Win/loss stats only, no ranks. Minions never attack players, in any mode.

---

## M1: Hand-to-hand + Hamon duel
**Goal:** two players fight in a small arena and it feels great.
- Hand-to-hand: light combo, heavy attack, block, guard break, dash, hard lock-on.
- **Hamon:** a breathing meter you charge by holding a key; taking a hit or running out of breath interrupts it. One Hamon-charged strike and one Hamon special.
- **Done when:** a host and a client on two machines can fight with no visible desync, and I've signed off on feel.

## M1b: Voxel tech test
**Goal:** find out if the target look is possible before any content depends on it.
- **Target look:** fine, Teardown-level voxels. A fully destructible world; damage stays until the world owner rests, then the world repairs.
- **Test:** one small destructible room, two players fighting in it, then 50 and 200 simple voxel zombies. Measure frame rate on host and client, and network traffic. Compare approaches (Godot add-ons vs. a custom mesher).
- Also test: one voxel character animated with a pose and a barrage, to see if fine-voxel characters can move well.
- **If voxels don't work, bail and try another approach.** Reference for destruction: The Finals, where the server simulates destruction and players receive the results. Our host plays the server's role, so destruction cost lands on the host's PC; measure that.
- **If performance is tight, cut horde size first** (dozens instead of hundreds). Keep the look and destruction.
- **Done when:** a written report in `docs/tech-test.md` with numbers, a recommendation, and my decision.

## M2: Saves, character creation and grades
**Two separate saves**
- **Character save** (stats, powers, traits, inventory, bloodline) stays on the player's PC and travels with them.
- **World save** (story state, world changes) belongs to the world owner.
- The host validates visiting characters for impossible values (catches bugs and corrupted saves).

**Character grades**
- Six grades: **Power, Speed, Durability, Precision, Range, Potential.** Shown as E- to A+, each backed by a hidden 0 to 100 number.
- **Grow by doing** in real fights only (no dummies, no idle). PvP growth counts only when both players deal real damage, with diminishing returns against the same opponent.
- **Levels** come from XP. They unlock content and raise grade caps.
- **Cap per grade = the lower of the level cap and the Potential ceiling.**
- **Potential** comes from the bloodline at birth; special mentor training can raise it once or twice.
- UI separates the user's grades from a Stand's chart (different label and color).

**Character creation**
- Choose **Main Character** (replaces that part's JoJo in the story) or **Original Character**. Each generation picks again. The story effects of this choice arrive in M4.
- Allocate personality traits (below).

**Personality traits** (full spec in `docs/stand-awakening.md`)
- 10 root traits with shared branches between pairs of roots. Set at character creation (10 points), shifted through life by story choices and how you fight.
- Traits unlock dialogue options, change NPC reactions and give small passives, starting now. In Part 3 and 4 they also decide your Stand.
- **Start logging now:** story choices and play-style signals, for trait shifts and for descendants' hidden factors.
- **Trait screen: parked.** Direction is manga panels (panels ink in as points are added, a splash panel when a branch opens, no numbers or Stand names on screen, only the vague "your spirit leans toward…" hint), but the layout gets designed later, once the game exists. Until then, use a plain placeholder screen. The Stand awakening lab page is a tuning tool, not the game UI.

## M3: Part 1 open area
- Joestar Mansion and grounds, Ogre Street, and the countryside roads between them. Zombie enemies.
- **Day/night cycle:** the world owner sets the cycle length (default 40 minutes).
- **Rest points:** resting saves death-penalty progress and triggers world repair.
- **Money:** each era has its own currency (pounds in Part 1; each later era uses its setting's currency).
- **Shops** sell consumables (food, healing items, Hamon breathing aids), gear (weapons and clothing with stats), cosmetics (era outfits, pose unlocks, emotes) and property.
- **Property:** houses or bases that store items and count as rest points. Property is an asset that carries over at a time skip (M7).
- **Trading:** almost everything can be traded except story and quest items. Trade face to face with a trade window, or by mailbox to a friend's character.
- **Mailbox (technical):** there is no central server, so a mailed item waits in the sender's character save and is delivered the next time both players are online in the same world or session. Explain this in the UI so nothing looks lost.
- **Era-locked gear applies to owners too:** gear only works for a character in its own era or later, however it was obtained (trading, mailbox, helping).

## M4: Part 1 story
- Missions: Dio's betrayal and the Stone Mask, Ogre Street (meeting Speedwagon), training with Zeppeli, Windknight's Lot finale.
- One main per world. Original characters play the same missions as allies beside Jonathan, and have their own side questlines.
- **Helpers** (friends in your world) earn XP and loot from their own era and level band, and a mission counts for their own story if they're at the same point.
- **Zeppeli Hamon kit:** balanced, Sendo Overdrive strikes. Hamon utility: walk on water, stick to walls, small heals.
- **Hamon vs. vampires:** Hamon kills NPC vampires outright, as in canon. Against vampire players it deals bonus damage only. Vampire bosses like Dio die to Hamon only at scripted story moments.
- **Poses:** holding a pose charges meter faster; posing after a knockdown gives a short damage buff; poses unlock from story moments; posing at the same time as an opponent triggers a pose-off stare-down.

## M5: Vampire path
- Put on the Stone Mask. A character is on one path at a time: Human (Hamon), Vampire or Pillar Man.
- **Raw power:** stronger, regenerates, freezing touch.
- **Sunlight is instant death.** Warn before dawn. Deep shade protects (indoors, under roofs, shadows of tall buildings and trees). A rare cloak lets a vampire cross short sunlit gaps.
- **Sunlight as a weapon:** humans can open shutters or knock vampires into sunlight, in PvE and PvP.
- **Feeding:** a hunger meter drains over time; low hunger weakens you; feeding refills it and heals.
- **Zombie minions:** turn defeated NPCs into followers, controlled as squads. Small squads in this milestone.
- **Cure:** a hard quest returns you to human; Hamon restarts from zero.

## M6: Horde system
- Minion cap scales with grades, up to the hundreds if M1b and this milestone's stress test show it runs.
- Minions are not full networked characters: the host runs squads as lightweight crowd logic, syncs squad states and positions in batches, and uses cheap animation for distant zombies.
- Squad controls: split into groups and give each group orders.

## M7: Bloodline time skip
- Triggered by death, or by retiring after finishing the era's story.
- **Inherited:** an inherited lean (2 trait points pre-placed at creation, from the parent's two strongest roots), hidden factors (weighted by generation), reputation (NPCs remember the family name), small grade bonuses from the parent's strongest grades, and Potential.
- **Hamon** passes down only if the ancestor completed the "Train an Heir" quest while human.
- **Vampires** can have a descendant only through a costly ritual (hard quest or rare item), with strong legacy effects (e.g. star birthmark, Stand tilt).
- **Money at the skip:** loose cash converts to the next era's currency at a **50% loss**. Assets carry over at full value, and their value can rise:
  - **Property:** houses and bases
  - **Businesses:** fund or buy a shop or company that pays out over time
  - **Speedwagon Foundation donations:** later generations get perks and funding
  - **Bank savings:** interest grows across the skip
  - **Heirlooms:** valuables that keep or gain value across eras
- **Tuning guards (all values in `data/`):** cap how much assets can appreciate per skip, so the bloodline doesn't snowball into endless wealth by Part 4. Assets sell back for less than they cost (e.g. 70%), and purchases made shortly before a death or retirement count at reduced value, so buying a house right before a skip isn't a free way to dodge the cash loss.
- **Cross-era visits:** a visitor plays by the world's era rules. Two rules apply together: **level sync** (grades and gear scale to the world owner's level band; abilities stay) and **era-locked gear** (only gear from that era or earlier works; later gear is disabled). Stands are dormant in worlds set before Part 3.

## M8: Part 2 era
- Area: New York, Mexico, Rome, Air Supplena Island. Swiss Alps (St. Moritz, final battleground) added for the finale.
- Hamon kits: Caesar (bubbles, ranged traps), Lisa Lisa (scarf, defense, counters).
- Pillar Men as raid bosses.

## M9: Pillar Man path
- Unlocked by an endgame quest around the Part 2 finale, including a trial by combat against a Pillar Man raid boss.
- **Sacrifice:** becoming a Pillar Man permanently gives up Hamon or vampire powers.
- Powers: absorb on contact to heal and grow; one mode (Wind, Heat or Light); body shaping (blades, flexible limbs, disguises); Ultimate form via the Red Stone of Aja (obtained right before or after the finale).
- **Sunlight turns them to stone** until night or a teammate frees them. While stone: spectate and command squads, or take a personal skip (revive at the nearest shelter at nightfall, world time unchanged). Waiting it out earns an XP bonus and a revival damage/regen buff.
- **Immortal:** can live on into later eras with no time skip. The line can also pass to an adopted heir: no traits or hidden factors, but they inherit reputation and family wealth, get extra starting Potential if the Pillar Man trained them, and the immortal parent appears as an NPC ally and quest giver. At each skip, the player picks one to play; the other becomes an NPC.
- A Pillar Man can awaken a Stand in Part 3 and 4 at reduced power (user-side penalty; the Stand itself is unchanged).

## M10: Part 3 era and Stand combat
- Route of connected regions: Japan → Hong Kong / Singapore → Egyptian desert → Cairo and DIO's mansion.
- DIO's assassins are story bosses in their canon locations.
- First playable Stands: Star Platinum, Magician's Red, Hierophant Green, Silver Chariot.
- **Stand rules:** damage to the Stand hurts the user; only Stand users see Stands; close-range Stands hit harder but stay near the user; long-range Stands are weaker.
- Every copy of a Stand is identical (the Pillar Man user penalty in M9 is the only exception, and it applies to the user).

## M11: Stand Awakening
- See `docs/stand-awakening.md`. Weighted shared pool: any Stand can appear in any era, current-era Stands favored. Until a fitting Stand exists for a trait, players get the nearest match.
- **Rokakaka** (respec fruit) sources: rare boss drops, a quest reward from a Rokakaka tree questline, and trading between players.

## M12: Stand evolutions
- Defined per Stand, each through one route: a story moment, a special item (Requiem Arrow, Saint's Corpse parts), mastery, or a boss.

## M13: Part 4 era
- Area: downtown Morioh (Cafe Deux Magots), Budogaoka High School, the residential area, the port and outskirts (Angelo Rock, Tomb of the Boom).
- New descendant, new Stand Awakening.

---

## Technical Risks (watch these)
1. **Fine voxels in Godot.** No built-in voxel rendering or destruction. M1b decides; fall back if needed.
2. **Animating fine-voxel characters** (poses, barrages, Stands). Tested in M1b.
3. **Destruction + hordes + online multiplayer on a player's PC.** The host simulates everything. Cut horde size first.
4. **Combat netcode.** Fast melee over a listen server can feel unfair for non-hosts. Follow CLAUDE.md Netcode Rules and test with simulated latency.
5. **Save complexity:** two save types, cross-era visits, bloodline data across generations. Version every save format from M2 on.

## Open Questions
- What eating a Rokakaka does now that traits change through life (circle back)
