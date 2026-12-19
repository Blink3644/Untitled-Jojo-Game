class_name VoxelDestructionTuning
extends Resource
## Numbers for voxel destruction (scripts/destruction/). Tune in the inspector; code
## never hardcodes these. Three layers, after The Finals: strain (what gives way),
## gradual (hinges that sag before letting go) and physics (falling, crumbling, chains).

@export_group("Damage")
## Move damage -> carve radius in metres: radius = base + damage * per_damage, capped.
@export var carve_base: float = 0.06
@export var carve_per_damage: float = 0.006
@export var carve_max: float = 0.42
## How ragged a hole's edge is (0 = perfect sphere, 0.5 = very jagged).
@export var carve_jag: float = 0.35
## Voxels within this many metres of a hole get the cracked (darker) look.
@export var crack_band: float = 0.1
## Material toughness: carve radius is divided by this (stone 1, wood softer).
@export var toughness: Dictionary = {&"stone": 1.0, &"stone_plain": 1.0, &"wood": 0.75}
## The same attacker carves at most once per this many physics frames.
@export var hit_cooldown_frames: int = 5

@export_group("Cracks")
## A hit crushes only a small core: this share of the old carve radius. The rest of the
## damage goes into stress and cracks, and chunks of the wall's own stone break out.
@export var crush_fraction: float = 0.33
## How far a hit's stress reaches (m); it falls off linearly to nothing there.
@export var stress_reach: float = 1.6
## Stress per damage point at the hit (crack_open = 1 opens the weakest border).
@export var stress_per_damage: float = 0.36
## Stress cap per spot, so piled-up hits never crack past stress_reach.
@export var stress_cap: float = 6.0
## Stress at which the weakest crack border opens (borders are 1 .. 1 + crack_spread).
@export var crack_open: float = 1.0
## How much stronger the strongest border is than the weakest (random per border).
@export var crack_spread: float = 0.6
## Size of the stone's crack pattern cells (m): roughly the size of chunks that break out.
@export var crack_cell: float = 0.35
## How far crack borders wander off straight lines (share of a cell).
@export var crack_warp: float = 0.35

## Load-bearing stone is this much tougher against cracks (a mild split: 1 = none). It
## applies to stone carrying more than load_toughness_from times the stone stacked above.
@export var load_toughness: float = 3.0
@export var load_toughness_from: float = 0.1
## Biggest piece a hit cracks free by itself (voxels); bigger cut-off parts are left to
## the strain layer (a doorway panel of 0.7 x 1.9 x 0.6 m is about 6400).
@export var chunk_max_voxels: int = 9000
## A falling piece striking stone cracks it this much compared with a fighter's hit of
## the same size (chain carves), so breakouts never set off runaway chains.
@export var chain_stress: float = 0.15
## How hard chunks that crack free are thrown along the hit (share of the hit's push).
@export var chunk_push: float = 0.6

@export_group("Strain")
## Stone a hit cracked adds this share of its strength to its cell (not of its weight).
@export var cracked_strength: float = 0.75
## Strain cells are this big (metres, a whole number of voxels): 40 cm is 4 voxels of a
## 10 cm wall and 8 of a 5 cm column, so both grids share one lattice of cells.
@export var cell_size: float = 0.4
## What one voxel-to-voxel contact can carry, in voxel weights, per material.
@export var bond_strength: Dictionary = {&"stone": 3.2, &"stone_plain": 3.2, &"wood": 2.4}
## Load prefers to go straight down: a sideways step costs this many down steps when
## choosing where weight flows.
@export var sideways_factor: float = 2.5
## A link that has lost part of its contact (a hole at its edge) costs weight up to this
## many times more to go through, so the load arches around the hole to the solid
## material beside it, like a real wall over a gap, instead of crushing the sliver left.
@export var detour_cap: int = 6
## Hanging weight from the link above costs this many sideways steps when choosing where
## it flows: above 1, the wall over a hole carries itself across to the solid wall beside
## it (an arch) instead of hanging from what is above it.
@export var hang_factor: float = 1.5
## Load carried sideways stresses a link this much more than load carried down (bending).
@export var bend_factor: float = 1.6
## Bending grows with the lever arm: +this per metre walked sideways from the last
## support. A slab that loses its column suddenly spans much further and gives.
@export var lever_per_metre: float = 1.75
## A bent link hanging out further than this (m, sideways from the support carrying it)
## cracks faster under its load, by (distance / hang_reach)^2: a floor cut free of its
## columns hangs off a wall only briefly, a short overhang hangs on. 0 = off.
@export var hang_reach: float = 1.5
## Sideways links in a deep solid section (a wall over a doorway, a thick beam) hold
## this power of the section's depth in cells more (a beam's strength grows with its
## depth squared), counting at most section_cap cells of mostly full (section_fill)
## cells straight up and down. A thin slab is one cell deep and gets nothing extra.
@export var section_power: float = 2.0
@export var section_cap: int = 8
@export var section_fill: float = 0.4
## Load hanging from a link above (tension) stresses it this much more: stone and
## mortar barely hold in tension, so a column cut through drops instead of dangling.
@export var tension_factor: float = 6.0
## Weight per voxel by material (stone 1).
@export var density: Dictionary = {&"stone": 1.0, &"stone_plain": 1.0, &"wood": 0.45}
## The structure as built carries at most this fraction of what each link can hold
## (weak spots are strengthened to it). Lower = sturdier; damage has to do more. Near
## 1, losing a column brings down the bay it held, as in The Finals.
@export var design_margin: float = 0.8
## The same for links carrying weight straight down (compression): stone holds far more
## squeezed than bent, so these get this margin instead. A wall or column then carries
## the weight of a hole next to it, and only goes once most of its section is gone.
@export var compression_margin: float = 0.2
## Sideways links in a deep section are at least this share as strong as the links
## carrying weight down through the same cells (calibrate), per material: stone carries
## itself across a hole as an arch; wood (0) does not arch, it bends, so a wooden floor
## that loses a support bows.
@export var arch_share: Dictionary = {&"stone": 0.15, &"stone_plain": 0.15, &"wood": 0.0}
## The share applies in full in sections this many cells deep (walls, piers), less in
## shallower ones and none in a one-cell slab or beam (it has to bend).
@export var arch_depth: int = 4
## How many times more than design_margin a material keeps in reserve when bent, as
## built: timber floors carry a fair extra load before they bow; stone has none.
@export var bend_reserve: Dictionary = {&"stone": 1.0, &"stone_plain": 1.0, &"wood": 2.5}
## Each round only the links loaded at least this share of the round's worst snap; the
## others wait to see if the load moves off them. 0 snaps every overloaded link at once.
@export var snap_worst_share: float = 0.5
## Rounds of "snap the overloaded links, re-trace the load" per hit.
@export var max_strain_rounds: int = 200

@export_group("Gradual")
## A link loaded up to this many times its strength bends instead of snapping at once:
## the loose part hangs from it and swings.
@export var hinge_ratio: float = 2.2
## Hinged parts let go after swinging this far (degrees) or after this long (s).
@export var hinge_release_deg: float = 38.0
@export var hinge_release_time: float = 2.2
## Hinge friction (0 swings freely).
@export var hinge_damp: float = 0.35

## Losing a support makes what it held bow instead of falling. Off: a part falls the
## moment it loses its support.
@export var sag_enabled: bool = true
## The load decides when a sag comes down: while its bending links are loaded past
## creep_floor of their strength they keep cracking, creep_rate per second per unit of
## load past creep_floor. Cracked links are weaker, so it speeds up until links go
## through, snap, and what is left can't hold it. Below creep_floor it holds for good.
@export var creep_floor: float = 0.6
@export var creep_rate: float = 0.25
## How often the host sends a creep step while something sags (seconds).
@export var creep_interval: float = 0.5
## When the bend line cracks through somewhere, it tears along the line wherever the
## line is cracked at least this much (0..1 wear); sound parts of the line hold.
@export var tear_wear: float = 0.5
## Safety limit: the most hits on the sagging part before it comes down anyway.
## 0 = no limit, only the load decides.
@export var sag_hit_cap: int = 0
## Hits crack it too: wear per hit on the sagging part, per unit of load past bow_floor of a bending link's
## strength. A link loaded to its strength wears through in about three hits at 0.9.
@export var sag_wear_rate: float = 0.5
## Hits elsewhere on the structure shake it too, at this share of sag_wear_rate.
@export var sag_far_wear_share: float = 0.25
## A link worn through keeps 1 - this of its strength (cracked stone holds little).
@export var wear_weakens: float = 0.75
## Links this close to where a hit carved (m) tear like before; only links further away
## yield. Keeps a support being chewed through giving way near the hole.
@export var sag_tear_radius: float = 0.8
## A hit only starts a sag when at least this many links yield (the weight of a whole
## part moved); fewer, and they snap the old way (load shifting around a hole).
@export var sag_min_links: int = 24
## How far the sagging part dips (m) when it is fully overloaded and about to go,
## deepest where the load is worst. When it gives way it breaks in half there and each
## half folds down from the nearest support still standing.
@export var sag_depth: float = 0.3
## How loaded the bending links must be on average (load / capacity) for the full
## sag_depth. Less loaded parts dip less, down to sag_depth_min_share of it.
@export var sag_overload_full: float = 1.5
@export var sag_depth_min_share: float = 0.35
## A sideways link bends visibly (counts toward a sag) once weight that moved onto it
## loads it at least bow_floor of its strength and bow_rise times what it carried as
## built, even before it yields. bow_min_links such links (away from the hit) start a sag.
@export var bow_rise: float = 2.0
@export var bow_floor: float = 0.3
@export var bow_min_links: int = 8
## The dip reaches this far (m) past the furthest yielded link from the lost support;
## hits inside the dip, above the stump, count toward bringing it down.
@export var sag_zone_margin: float = 0.6
## Share of the voxels on a yielded link's face that crack, at the last stage.
@export var sag_crack_fraction: float = 0.5
## When a sag breaks in half, the halves keep hanging from their supports (leaning into
## a V) until they come to rest, instead of letting go after hinge_release_deg.
@export var sag_halves_hang: bool = true
## The dip springs to each stage's depth: frequency (Hz) and damping (0..1; low bounces).
@export var sag_spring_hz: float = 2.2
@export var sag_spring_damp: float = 0.8
## How hard it gives at each stage: starting speed of the dip, in sag_depth per second.
@export var sag_jolt: float = 6.0

@export_group("Physics")
## Loose parts smaller than this many voxels turn into debris instead of bodies.
@export var min_body_voxels: int = 60
## Where a part breaks off (or breaks into sections), both sides lose up to this much
## material (metres) along the break, by noise: ragged edges and a burst of chips.
@export var seam_depth: float = 0.12
## Where a part breaks off, the crack wanders up to this far (m) either side of the cell
## grid's face, so pieces come out as irregular chunks, not blocks. 0 = straight faces.
@export var crack_wander: float = 0.4
## Size (m) of the crack's wiggles across the face.
@export var crack_scale: float = 0.4
## A shattered bit smaller than this many voxels (about a fist) joins the chunk it
## touches most instead of flying off on its own.
@export var sliver_voxels: int = 16
## New loose pieces added per frame; the rest wait a frame, so a big break doesn't hitch.
@export var spawn_per_frame: int = 6
## A part that comes loose bigger than this (voxels) breaks into slab-sized pieces
## along its length as it goes, like a floor giving way in sections.
@export var max_piece_voxels: int = 12000
## At most this many moving bodies. Past it, parts of a landed piece stay as resting
## rubble (kept, no physics cost) and parts breaking off in mid-air turn to debris.
@export var max_bodies: int = 24
## kg per voxel weight (5 cm stone ~ 0.3 kg).
@export var mass_per_voxel: float = 0.3
## Landing harder than this (m/s change in one step) breaks a body apart.
@export var crumble_speed: float = 4.0
## A crumbling body splits into about one piece per this many voxels (2..8 pieces).
@export var crumble_voxels_per_piece: int = 900
## A falling body hitting standing structure faster than this carves it.
@export var chain_speed: float = 3.0
## Carve radius per (m/s * sqrt(voxels)) of a chain hit, capped at carve_max.
@export var chain_carve_scale: float = 0.0016
## Bodies that rest this long freeze in place as rubble.
@export var sleep_freeze_time: float = 3.0
## A piece turns its fast-motion (tunnel) check on while one tick moves it more than
## this fraction of its thinnest side. Lower is safer, higher is cheaper.
@export var ccd_fraction: float = 0.25
## Physics step time (ms) past which slow loose pieces settle into rubble early. 0 = off.
@export var physics_budget_ms: float = 12.0
## Only pieces slower than this (m/s) may be settled early.
@export var throttle_speed: float = 0.8
## At most this many pieces settle early per frame.
@export var throttle_per_frame: int = 2

@export_group("Debris")
## Cosmetic cubes thrown per carve, at most. A garnish: what breaks off is real chunks
## of the wall, so a handful of chips is enough.
@export var debris_per_carve: int = 8
@export var debris_size_min: float = 0.04
@export var debris_size_max: float = 0.11
@export var debris_life: float = 4.5
@export var debris_speed: float = 3.6
@export var dust_per_carve: float = 1.0
## Dust cloud size per voxel that comes loose or lands (billowing puffs, GPU particles):
## puffs = clamp(voxels * dust_per_voxel, 6, dust_max_puffs).
@export var dust_per_voxel: float = 0.02
@export var dust_max_puffs: int = 90
## How long a dust cloud hangs in the air (s).
@export var dust_life: float = 4.0
## Dust colour (lit by the scene).
@export var dust_color: Color = Color(0.62, 0.55, 0.47, 0.55)

@export_group("Look")
## Loose pieces get a soft rim glow this strong so they read against a dark room.
@export var piece_rim: float = 0.35
## Fresh break faces (where a part snapped off) are lighter, dusty stone.
@export var fresh_break_light: float = 0.45


## The crack settings VoxelGrid.crack() reads.
func crack_params() -> Dictionary:
	return {"reach": stress_reach, "per_damage": stress_per_damage, "cap": stress_cap,
		"open": crack_open, "spread": crack_spread, "cell": crack_cell, "warp": crack_warp}


## The damage a carve radius came from (inverse of VoxelStructure.radius_for_damage).
func damage_for_radius(radius: float) -> float:
	return maxf(radius - carve_base, 0.0) / maxf(carve_per_damage, 0.0001)


## Strain cells per side for a grid of this voxel size.
func cells_for(voxel_size: float) -> int:
	return maxi(1, roundi(cell_size / voxel_size))
