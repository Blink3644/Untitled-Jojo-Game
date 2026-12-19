# Art Direction (draft v0.1, needs Elijah's sign-off)

Working name for the look: **Inked Voxel**. Fine voxels, lit like a manga page: flat 3-tone shading, black ink outlines, screentone in the shadows, and colour that is allowed to go wild when the moment calls for it.

Status: direction only. Nothing here changes code. The M1 duel still uses capsules. The voxel scale and import path are decided by the M1b tech test; this doc is written so the look survives either outcome (see "If voxels fail").

Concept art: `docs/art/concepts/`. Character models live only in the local character pack (never committed); arena model: `docs/art/vox/` (MagicaVoxel, open and edit them freely).

## 1. Pillars
1. **Silhouette first.** Every character must read in solid black at a glance. Each one gets one oversized feature that nobody else has.
2. **Shading is drawn, not simulated.** Three tones per material (light, mid, dark), hard steps, no soft gradients on characters. Shadows get screentone dots. Outlines are ink.
3. **Colour is an emotion, not a fact.** The base palette is grounded (brick, iron, leather), then the sky, rim lights and impact frames swing as hard as the scene needs. This is the most JoJo thing we can borrow without copying anyone.
4. **Readable under fire.** In a fight you must always know who is who, what is about to hit you, and whether it landed. Style never wins over that.

## 2. Rendering rules
- **3-tone ramps.** Every material in the palette is a light / mid / dark triple. In Godot this is a toon shader that quantises N·L into three bands and picks from the ramp. No specular on cloth or skin; a single hard specular band on brass and iron only.
- **Ink outlines.** A full-screen post-process that draws ink where depth, normal or material ID changes. Silhouette lines thicker (3 px at 1080p) than inner lines (1 px). Ink colour `#1a1220`, never pure black.
- **Screentone.** Dots on the darkest band only, screen-space, about 5 px cells at 1080p. Emissive materials (Hamon, gaslight) never get dots. This one is a taste call: it can be turned off if it gets noisy in motion.
- **Lighting.** One strong key light plus a coloured rim light per scene. The rim colour comes from the scene's mood, not from the real light sources.
- **Emissive materials** (Hamon, lamps, later Stand auras) skip the dark band entirely and bloom slightly.

## 3. Scale and proportions
- **Characters:** about 64 voxels tall (roughly 3 cm voxels for a 1.9 m figure). That is enough for a face with brows, eyes, nose and mouth, and for sculpted hair.
- **World:** 5 cm voxels for structures and props, so characters stay crisper than the walls they smash. M1b (`docs/tech-test.md`) measured 5 cm world + 3 cm characters at about 300 FPS with 200 zombies on Elijah's PC using only GDScript meshing. Destruction hitches appeared only on weak machines; the Voxel Tools add-on's C++ mesher or 10 cm world voxels are the fallbacks there. Characters are cheap: about 6k voxels and 1.7k triangles per hero.
- **Proportions:** 8 to 9 heads tall. Broad shoulders, narrow waist, long legs. Hands and fists slightly oversized so attacks read.
- **Hair is a sculpted shape,** not strands: crests, sweeps, braids, each one a solid block of colour. Hair colours can be non-natural (ink blue, magenta, teal).
- **Faces:** minimal. One-voxel eyes, heavy two-voxel brows, a nose bump and a mouth line. Expression lives in the brows and the pose.

## 4. Part 1 palette: "Gaslight"
![Palette](art/concepts/palette_part1.png)

- **Player colours (M1):** the host is warm (crimson + brass), the client is cool (violet + silver). In a duel you can always tell who is who from colour alone, even mid-impact-frame.
- **Reserved colours:** Hamon owns gold and orange (`#fff6b8` / `#ffd34a` / `#ff9a1a`). Nothing else glows gold. Vampires own blood red and violet (the red glows). Keep it off the Hamon side.
- **World:** brick, cobble, cast iron, timber, canvas, bottle green. Grounded and desaturated next to the characters, so the fighters pop.

## 5. M1 fighters
The built-in Claude-made duelists were removed (2026-12-19). Host and client use the pack models `josuke` and `dio` (`Player.HOST_MODEL_ID` / `CLIENT_MODEL_ID`). Without the pack the game shows a placeholder capsule and the clip tools refuse to film.

## 5b. Swapping character models (no code changes)
Characters are plain MagicaVoxel files, loaded at runtime by `scripts/art/vox_loader.gd` and shown by the `CharacterModel` node (`scripts/art/character_model.gd`). You never import or convert anything.

- **Pack models:** `<name>.vox` in the character pack. There are no built-in characters.
- **Per-PC overrides:** put `<name>.vox` in `user://characters/` (on Windows: `%APPDATA%\Godot\app_userdata\<project name>\characters\`). It works with no rebuild, so each friend can use their own model.
- **New models:** any `.vox` in either folder is listed by `CharacterModel.list_models()`, ready for a character picker later.
- **Rules for a model:** face +X in MagicaVoxel, feet on z = 0, about 64 voxels tall (0.03 m per voxel, set on the node). Only the first model in a file is used. A missing or broken file falls back to the placeholder capsule, so a bad file can't break a match.
- **Export note:** exported builds only include `.vox` files from `res://` if the export preset lists `*.vox` under "Filters to export non-resource files". The `user://` folder works either way.
- **Tests:** `godot --headless --script res://tests/test_vox_loader.gd`.

### Converting a downloaded .glb into a voxel character
`tools/glb_to_vox.gd` turns any glTF model (.glb or .gltf) into a `.vox` in this style and saves it to `user://characters/`, so it never touches the repo:

```
godot --headless --path <project folder> --script res://tools/glb_to_vox.gd -- "<full path to model.glb>" --id dio
```

- Scales the model to 128 voxels tall by default (`--height 64` for crowd enemies), faces it the right way, and lowers T-pose arms (found from the skeleton's shape, so bone names don't matter).
- Colour: each voxel is coloured by what you'd see from outside (rays into the original), small contrasting details such as straps and emblems are kept, baked texture shading is flattened, colours are grouped into flat tones, and the result keeps the model's own colours by default. `--palette gaslight` snaps each tone to a Gaslight material instead (`scripts/art/art_palette.gd`, same indices as the concept tools; glowing materials stay reserved).
- Detail: `--height 128 --flatten 2 --colors 40` keeps much more (green trim, belts, boot details) and still comes out the same height in game: the tool writes `<id>.json` next to the `.vox` with the finer voxel size, and `CharacterModel` reads it. Copy both files.
- Shading painted into the texture is folded away: a tone that is only a darker (or near-twin) version of a more common tone with the same hue is drawn as that tone, since the game's toon shader does the shading. Much darker tones stay, so printed patterns like checks survive. `--keep-shading` turns this off. Tiny stray patches (2 voxels or fewer) take the colour around them (`--despeckle 0` turns this off).
- Fine head: by default the head (top 14% of the model) is also voxelized at twice the detail and saved as `<id>_head.vox`, using the same colours as the body. The body file stops at the chin, and `<id>.json` says where the head goes; `CharacterModel` adds it as a child named Head. Copy all three files. `--no-fine-head` makes one file as before. Conversion takes about 4x longer (around 12 s).
- Faces: in the top 13% of the model, darker marks (eyes, brows, mouth) are kept even when they cover only part of a voxel, and are never despeckled, since a face reads through a few bold dark marks.
- Spare pieces lying on the floor beside the character (extra hands, props) are left out, and the tool says so in a note.
- Cleanup: models come out solid even where they are open underneath (a coat or skirt is filled inside, because a cell boxed in on four sides and from above counts as inside; gaps open to the front, back or sides stay open, so the gap between the legs survives). Pinholes are filled with the colour around them, specks under 8 voxels that touch nothing are dropped, and collar tips the head cut catches go back to the body.
- **Animation parts:** by default the body is also split into 15 rigid parts, saved as `<id>_parts/<part>.vox` (the head part is the fine head), each in the body's grid: hips, torso (the chest), head, and per side arm (upper arm), forearm, hand, leg (thigh), shin and foot. `<id>.json` gets a `"parts"` entry with each part's joint (pivot) in metres. `CharacterModel` builds a nested rig like bones: Hips carries Torso and the legs, Torso carries Head and the arms, each arm its forearm and hand, each leg its shin and foot. Each node sits at its joint, so rotating `get_part("forearm_r")` bends the elbow and carries the hand. At rest it looks exactly like the whole model. Left and right are the character's own. Models converted with the older six parts still load (a missing part's children hang off the nearest part above it).
  - Joints along the limbs come from average human proportions: elbow 42% and wrist 76% of the way from the shoulder joint to the fingertips, knee at 54% of the hip joint's height, ankle at 5.5% of the height, and the waist (chest bend) 8% of the height above the hips.
  - How it splits (`scripts/art/voxel_parts.gd`, no skeleton needed): an arm is the piece that comes loose beside the torso (the armpit), plus what lies outside its inner edge above that (the shoulder), followed down to the hand; where a hand touches the hip or a coat it carries on as a round limb along the arm's slant. An arm held against the body on one side borrows the other side's armpit. Legs are everything below the crotch, split down the middle (the crotch is where the legs come apart, kept to 42 to 52% of the height, so touching thighs or a long coat don't pull it down). A long coat's skirt below the crotch splits with the legs, like a coat in a stride.
  - Joints: each part also carries a copy of its parent's hidden inside voxels in a ball around its joint (only copies that join up with the part, so nothing floats). A ball turned about its centre stays where it was, so the shoulder and hip stay filled when a limb swings (the gaps the tech test found). The copies can't be seen at rest.
  - After touching a model up in MagicaVoxel, re-make its parts: `godot --headless --path <project folder> --script res://tools/vox_parts.gd -- "<model.vox>"`. `--no-parts` skips them when converting.
  - Copy the `<id>_parts` folder along with the `.vox`, `_head.vox` and `.json`.
- **Props:** `--prop` converts an object (weapon, furniture, scenery) instead of a character: it keeps its real size (glTF files are in metres) at the same voxel size as a 128-tall character (0.015 m), skips arm posing, the fine head, face marks and parts, keeps every loose piece, and saves to `user://props/`. `--metres <m>` sets the length of the longest side when the file's units are off.
- Useful options: `--height`, `--colors`, `--arms-down 0` (keep the pose), `--yaw 180` (if it faces backwards), `--only` (pick mesh parts), `--verbose` (also lists the mesh parts). Run with `--help` for all of them.
- See the result without starting a match: `godot --path <project folder> res://tools/model_viewer.tscn`.
- Tests: `godot --headless --script res://tests/test_glb_to_vox.gd` and `res://tests/test_voxel_parts.gd` (they build their own models, no files needed).
- Credits: if the .glb carries them (Sketchfab downloads do), the tool copies title, author, license and link into `<name>.json` next to the `.vox`, and the model viewer shows them. CC-BY models need that credit wherever they're shown.
- Compare a conversion with the original: `godot --path <project folder> --script res://tools/compare_vox.gd -- "<model.glb>" --out compare.png` (same options as the converter; needs a window, not `--headless`).
- Converted models of other people's characters stay in your own `user://characters/` folder. Don't commit them: a CC-BY license from a fan modeller covers their mesh, not the character.

### Animating the parts (RigAnimator)
- `scripts/art/rig_animator.gd` poses a converted character's 15 parts from code, so one
  script works on every model: idle breathing, guard, walk and run (stride from move
  speed), jab and heavy punches (60 fps frame data: anticipation, snap, active, recovery),
  barrage (alternating fists that land in different spots, with fading afterimages), hit
  recoil and hitstop. Attacks and hits snap with no blending so they read.
- Every number is in `data/animation/rig_animation_default.tres`: open it in the
  inspector to tune poses, gait curves and frame data.
- Try it in `tools/model_viewer.tscn`: 1 stand, 2 guard, 3 walk, 4 run, F jab, H heavy,
  hold B barrage, X take a hit.
- Art-side only: the player still uses its own placeholder until M1 asks for this.
  Feet slide while walking in place (no foot planting yet).

## 6. The M1 arena: the Foundry Yard
A gaslit boxing ring in a disused brick foundry yard, 1880s England, at dusk.
- Raised ring with crimson ropes and iron corner posts. Fights happen on the canvas, but the ropes are low enough to knock someone out of the ring into the yard.
- Brick walls with glowing arched windows on two sides only, so the third-person camera never has to fight a wall. An iron gantry and a chimney stack give it a skyline.
- Crates and barrels around the yard are the first destructible props once M1b lands.
- Sky is a hard violet-to-orange gradient, the scene's mood colour. Night version: deep teal sky, gaslight rim.

![Arena](art/concepts/concept_arena.png)

## 7. Combat effects (the JoJo flair layer)
- **Hit flash:** the victim flashes to a single light tone for 1 frame, then ink for 1 frame.
- **Impact frames:** on heavy hits, guard breaks and Hamon strikes, the whole screen swaps for 2 to 4 frames to a 3-tone ramp (ink, hot pink, yellow). The ramp can change per move. Example: `concept_impact_frame.png`.
- **ゴゴゴ text:** world-space sprites that drift up near a character who is charging, posing or taunting. Hand-drawn shapes, not a font, so they can be thick and slanted.
- **Hamon:** gold ripple rings around the charged limb, diamond sparks, orange inner glow. The breathing meter shows as rings expanding from the chest while charging; a hit breaks the rings into sparks.
- **Speed lines** behind a dashing character and on lock-on, as a screen overlay, used sparingly.

## 8. How Stands look (for M10 onward)
Stands follow every rule above, plus four of their own, so any Stand, canon or not, looks like it belongs:
1. **Signature colour outline.** A Stand's outline is drawn in its signature colour instead of ink. That alone separates it from its user mid-fight.
2. **Summon by assembly.** A Stand forms from voxels peeling off the user's back and snapping into shape over about 0.2 s, and dissolves back the same way. It is semi-transparent (dithered) only during those frames, solid otherwise.
3. **Position and scale.** Close-range humanoid Stands are 1.1 to 1.3 times the user's height, float about 20 cm off the ground and hover behind the user's shoulder until they attack. Long-range Stands can be any size but carry a thin signature-colour aura so they read at a distance.
4. **Only users see Stands.** Non-users see the effects (hits, destruction, the user's aura) but not the Stand. Non-user clients render nothing for the Stand mesh, only its effects.

The user's grade chart and the Stand's chart already use different colours (game-design M2); the Stand chart uses the Stand's signature colour.

## 9. Originality rules
- Borrow the *language*: posing, ゴゴゴ, colour-shift impact frames, sculpted hair, fashion-forward outfits, extreme palettes.
- Original characters and places never copy a specific JoJo character's face, outfit, colour scheme or silhouette. When a concept starts to look like someone, change the oversized feature first.
- Canon characters and Stands for later milestones are a separate decision for Elijah; this doc only sets the rules they would be drawn under.

## 10. Pipeline
- **Authoring:** MagicaVoxel (free). For animation, characters are animated as rigid parts, so each final model needs separate parts: head, torso, upper and lower arms, hands, upper and lower legs, feet. Give each part a small overlapping block at its joint (an extra voxel or two of the same material past the pivot), so no gaps open up when a limb swings far.
- **Into Godot:** decided by M1b. Options: a voxel add-on that loads `.vox`, or meshing to `.glb` (as CLAUDE.md expects). Either way the palette indices stay the same, so the toon ramps map 1:1.

## 11. If voxels fail
Keep everything except the voxels: same palettes and 3-tone ramps, same ink and screentone post-process, same silhouettes, rebuilt as chunky low-poly models with flat-shaded faces. The concept art would still be valid.

## Open questions for Elijah
1. Do The Heir and The Usurper hit the JoJo feel you want?
2. Foundry Yard as the arena: yes, or another setting?
3. How hard should colour swing: full JoJo (sky and lighting change per fight beat) or mostly in impact frames only?
4. Screentone in the shadows: keep it, or too busy?
