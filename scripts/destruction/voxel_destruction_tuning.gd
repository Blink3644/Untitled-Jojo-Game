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

@export_group("Strain")
## Strain cells are this big (metres, a whole number of voxels): 40 cm is 4 voxels of a
## 10 cm wall and 8 of a 5 cm column, so both grids share one lattice of cells.
@export var cell_size: float = 0.4
## What one voxel-to-voxel contact can carry, in voxel weights, per material.
@export var bond_strength: Dictionary = {&"stone": 3.2, &"stone_plain": 3.2, &"wood": 2.4}
## Load prefers to go straight down: a sideways step costs this many down steps when
## choosing where weight flows.
@export var sideways_factor: float = 2.5
## Load carried sideways stresses a link this much more than load carried down (bending).
@export var bend_factor: float = 1.6
## Bending grows with the lever arm: +this per metre walked sideways from the last
## support. A slab that loses its column suddenly spans much further and gives.
@export var lever_per_metre: float = 1.75
## Load hanging from a link above (tension) stresses it this much more: stone and
## mortar barely hold in tension, so a column cut through drops instead of dangling.
@export var tension_factor: float = 6.0
## Weight per voxel by material (stone 1).
@export var density: Dictionary = {&"stone": 1.0, &"stone_plain": 1.0, &"wood": 0.45}
## The structure as built carries at most this fraction of what each link can hold
## (weak spots are strengthened to it). Lower = sturdier; damage has to do more. Near
## 1, losing a column brings down the bay it held, as in The Finals.
@export var design_margin: float = 0.8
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

## Losing a support makes what it held bow instead of falling. Each later hit wears the
## bent links by how far past their strength they are; worn-through links snap, the load
## moves on, and it comes down when what is left can't hold it. This is the most hits on
## the sagging part before it comes down anyway. 0 = no sagging: a part falls the moment
## it loses its support.
@export var sag_hits_to_fall: int = 6
## Wear per hit on the sagging part, per unit of ln(load / capacity). A link 1.8x over its
## strength (ln 0.59) wears through in about two hits at 0.9.
@export var sag_wear_rate: float = 0.9
## Hits elsewhere on the structure shake it too, at this share of sag_wear_rate.
@export var sag_far_wear_share: float = 0.25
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
## How overloaded the yielded links must be (mean of ln(load / capacity)) for the full
## sag_depth. Less overloaded parts dip less, down to sag_depth_min_share of it.
@export var sag_overload_full: float = 0.75
@export var sag_depth_min_share: float = 0.35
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
@export var sag_spring_damp: float = 0.35
## How hard it gives at each stage: starting speed of the dip, in sag_depth per second.
@export var sag_jolt: float = 6.0

@export_group("Physics")
## Loose parts smaller than this many voxels turn into debris instead of bodies.
@export var min_body_voxels: int = 60
## Where a part breaks off (or breaks into sections), both sides lose up to this much
## material (metres) along the break, by noise: ragged edges and a burst of chips.
@export var seam_depth: float = 0.12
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

@export_group("Debris")
## Cosmetic cubes thrown per carve, at most.
@export var debris_per_carve: int = 70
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


## Strain cells per side for a grid of this voxel size.
func cells_for(voxel_size: float) -> int:
	return maxi(1, roundi(cell_size / voxel_size))
