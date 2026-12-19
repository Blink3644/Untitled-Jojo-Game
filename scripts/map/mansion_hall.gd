class_name MansionHall
extends Node3D
## The first real map: the grand hall of a vampire lord's mansion in an old desert city,
## at night. An original layout: a two-storey hall with a split staircase rising to side
## galleries, stone columns holding the galleries up, tall arched windows letting in
## moonlight, candles everywhere, a chandelier over the middle.
##
## Everything is built from code with MapKit, so the layout is the constants and
## functions below. Interior: x -12..12, z -11..11 (entrance doors at +z, stairs at -z),
## floor at y 0, galleries at y 5, ceiling at y 11.
##
## Preview: `preview_state("collapsed")` swaps the breakable column for its broken
## version (mockup only until the destruction prototype exists).

const HALF_X: float = 12.0
const HALF_Z: float = 11.0
const CEILING: float = 11.0
const WALL_T: float = 0.6
const GALLERY_Y: float = 5.0
const GALLERY_SLAB_T: float = 0.25    # timber gallery floor thickness (m)
const SLAB_BOTTOM: float = GALLERY_Y - GALLERY_SLAB_T
const BEAM_TOP: float = SLAB_BOTTOM + 0.05        # the stone beam under the slab's front edge
const BEAM_BOTTOM: float = BEAM_TOP - 0.45        # columns stop here
const GALLERY_EDGE: float = 9.0        # galleries run from |x| = 9 to the side walls
const COLUMN_X: float = 9.4
const COLUMN_Z: Array[float] = [-6.5, -2.0, 2.5, 7.0]
const COLUMN_W: float = 0.7
const BREAK_COLUMN: Vector2 = Vector2(9.4, 2.5)   # x, z of the one collapsible column
const SIDE_WINDOWS_Z: Array[float] = [-5.0, 0.0, 5.0]
const WINDOW_SILL: float = 6.0       # side window bottoms; the east wall below is breakable stone
const GARDEN_X: float = 19.0         # the east garden runs from the wall out to here
const GARDEN_HALF_Z: float = 9.0

const MOON_DIR: Vector3 = Vector3(-0.035, -0.259, 0.965)  # a low moon in the north, seen through the great window

var _static: MapKit
var _intact: Node3D
var _broken: Node3D
var _intact_kit: MapKit
var _broken_kit: MapKit
var _rng := RandomNumberGenerator.new()
## Set before adding the hall to the tree: map parts inside these boxes are built as
## breakable voxels by make_voxel_structure() instead of static geometry.
var voxel_regions: Array[AABB] = []


func _ready() -> void:
	_rng.seed = 1888
	_static = MapKit.new(self)
	_static.exclude = voxel_regions
	_define_materials(_static)
	_intact = Node3D.new()
	_intact.name = "BreakableIntact"
	add_child(_intact)
	_intact_kit = MapKit.new(_intact)
	_intact_kit.exclude = voxel_regions
	_define_materials(_intact_kit)
	_broken = Node3D.new()
	_broken.name = "BreakableBroken"
	add_child(_broken)
	_broken_kit = MapKit.new(_broken)
	_define_materials(_broken_kit)

	_build_shell()
	_build_galleries()
	_build_staircase()
	_build_windows()
	_build_ceiling()
	_build_decor()
	_build_breakable()
	_build_outside()
	_static.commit()
	_intact_kit.commit()
	_broken_kit.commit()
	_set_glass_shadows(self)
	_build_lights()
	preview_state("intact")


## Every solid box of the hall itself (not the city outside), for voxel destruction:
## [key, Transform3D, size]. Includes the intact breakable bay.
func hall_boxes() -> Array:
	var out: Array = []
	var bounds := AABB(Vector3(-HALF_X - 1.0, -1.0, -HALF_Z - 1.0), Vector3(HALF_X * 2.0 + 2.0, CEILING + 2.0, HALF_Z * 2.0 + 2.0))
	for b: Array in _static.boxes + _intact_kit.boxes:
		var key: StringName = b[0]
		if key == &"flame" or key == &"glass" or key == &"sand" or key == &"city":
			continue
		if bounds.has_point((b[1] as Transform3D).origin):
			out.append(b)
	return out


func kit_material(key: StringName) -> Material:
	return _static.get_material(key)


## Where fighters spawn: two transforms facing each other across the middle of the hall.
func spawn_points() -> Array[Transform3D]:
	var a := Transform3D(Basis(Vector3.UP, 0.0), Vector3(0, 0, 5.5))
	var b := Transform3D(Basis(Vector3.UP, PI), Vector3(0, 0, -1.5))
	return [a, b]


## Mockup states: "intact" or "collapsed".
func preview_state(state: String) -> void:
	var broken := state == "collapsed"
	_intact.visible = not broken
	_broken.visible = broken
	_intact_kit.body.process_mode = Node.PROCESS_MODE_DISABLED if broken else Node.PROCESS_MODE_INHERIT
	_broken_kit.body.process_mode = Node.PROCESS_MODE_INHERIT if broken else Node.PROCESS_MODE_DISABLED


## Camera shots for the preview tool: name -> {pos, look, fov, [ortho], [fighters], [state]}.
func shots() -> Dictionary:
	return {
		"wide": {"pos": Vector3(0.0, 2.2, 10.3), "look": Vector3(0.0, 4.6, -8.0), "fov": 64.0},
		# The in-game chase camera (4.5 m back, 1.6 m up, -15 deg, 0.7 m lock-on side offset).
		"fight": {
			"pos": Vector3(3.0, 2.75, 6.6), "look": Vector3(-0.5, 1.3, -0.2), "fov": 58.0,
			"fighters": [["josuke", Vector3(1.3, 0, 2.6), Vector3(-0.3, 0, 0.3)],
				["dio", Vector3(-0.3, 0, 0.3), Vector3(1.3, 0, 2.6)]],
		},
		"stairs": {"pos": Vector3(8.2, 7.0, 8.0), "look": Vector3(-1.5, 3.2, -8.5), "fov": 60.0},
		"collapse": {"pos": Vector3(3.4, 1.8, 9.4), "look": Vector3(8.6, 1.9, 2.4), "fov": 56.0, "state": "collapsed",
			"fighters": [["dio", Vector3(5.2, 0, 6.9), Vector3(3.4, 0, 9.4)]]},
		"rug": {"pos": Vector3(0.8, 1.6, 6.0), "look": Vector3(0.0, 0.3, -2.0), "fov": 60.0},
		"moon": {"pos": Vector3(0.6, 1.7, 3.0), "look": Vector3(0.0, 6.4, -11.5), "fov": 60.0},
		"plan": {"pos": Vector3(0, 40, 0), "look": Vector3(0, 0, 0), "ortho": 25.5, "hide": ["Ceiling"], "no_fog": true, "exposure": 2.2},
	}


# ---------------------------------------------------------------- materials

func _define_materials(kit: MapKit) -> void:
	kit.material(&"marble", {"pattern": 1, "color_a": Color(0.66, 0.62, 0.55), "color_b": Color(0.085, 0.09, 0.1),
		"mortar_color": Color(0.05, 0.045, 0.045), "block": Vector2(1.0, 1.0), "mortar_cells": 1.0,
		"roughness_value": 0.22, "specular_value": 0.6, "block_jitter": 0.07, "voxel_jitter": 0.035, "groove": 0.12})
	# Aged lime plaster over ashlar: big faint courses, blotchy per voxel, grimy low down.
	kit.material(&"plaster", {"pattern": 2, "color_a": Color(0.42, 0.28, 0.21), "color_b": Color(0.37, 0.24, 0.18),
		"mortar_color": Color(0.36, 0.235, 0.18), "block": Vector2(2.4, 1.2), "grime_height": 3.5,
		"grime_strength": 0.3, "voxel_jitter": 0.09, "block_jitter": 0.05, "groove": 0.1})
	kit.material(&"stone", {"pattern": 2, "color_a": Color(0.60, 0.54, 0.45), "color_b": Color(0.50, 0.45, 0.37),
		"mortar_color": Color(0.30, 0.27, 0.23), "block": Vector2(0.7, 0.35), "grime_height": 1.2, "grime_strength": 0.25})
	kit.material(&"stone_plain", {"color_a": Color(0.58, 0.52, 0.43), "voxel_jitter": 0.07})
	kit.material(&"wood", {"pattern": 3, "color_a": Color(0.17, 0.085, 0.06), "color_b": Color(0.12, 0.06, 0.045),
		"mortar_color": Color(0.05, 0.03, 0.025), "block": Vector2(0.25, 0.0), "roughness_value": 0.55, "specular_value": 0.45})
	kit.material(&"wood_dark", {"color_a": Color(0.09, 0.05, 0.04), "voxel_jitter": 0.04, "roughness_value": 0.6})
	kit.material(&"rug", {"color_a": Color(0.36, 0.025, 0.045), "voxel_jitter": 0.08, "groove": 0.1, "roughness_value": 1.0, "specular_value": 0.1})
	kit.material(&"rug_gold", {"color_a": Color(0.52, 0.36, 0.12), "voxel_jitter": 0.08, "roughness_value": 0.9})
	kit.material(&"velvet", {"pattern": 3, "color_a": Color(0.30, 0.02, 0.05), "color_b": Color(0.20, 0.012, 0.035),
		"mortar_color": Color(0.09, 0.0, 0.02), "block": Vector2(0.15, 0.0), "roughness_value": 0.95, "specular_value": 0.15})
	kit.material(&"iron", {"color_a": Color(0.07, 0.07, 0.08), "metallic_value": 0.6, "roughness_value": 0.45, "groove": 0.1})
	kit.material(&"gold", {"color_a": Color(0.62, 0.45, 0.17), "metallic_value": 0.85, "roughness_value": 0.32, "groove": 0.15})
	kit.material(&"wax", {"color_a": Color(0.86, 0.80, 0.66), "roughness_value": 0.7, "groove": 0.05})
	kit.material(&"canvas", {"pattern": 2, "color_a": Color(0.14, 0.06, 0.06), "color_b": Color(0.09, 0.05, 0.07),
		"mortar_color": Color(0.11, 0.055, 0.06), "block": Vector2(0.15, 0.15), "block_jitter": 0.25, "groove": 0.05})
	kit.material(&"canvas_light", {"color_a": Color(0.55, 0.45, 0.36), "voxel_jitter": 0.12, "groove": 0.05})
	var glass := StandardMaterial3D.new()
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.albedo_color = Color(0.32, 0.38, 0.55, 0.16)
	glass.roughness = 0.04
	glass.metallic_specular = 0.9
	glass.cull_mode = BaseMaterial3D.CULL_DISABLED
	kit.custom_material(&"glass", glass)
	kit.material(&"city", {"pattern": 2, "color_a": Color(0.26, 0.20, 0.17), "color_b": Color(0.20, 0.16, 0.14),
		"mortar_color": Color(0.16, 0.12, 0.10), "block": Vector2(2.0, 1.0), "voxel_jitter": 0.04, "groove": 0.0})
	kit.material(&"sand", {"color_a": Color(0.20, 0.16, 0.12), "voxel_jitter": 0.05, "groove": 0.0})
	kit.material(&"palm", {"pattern": 3, "color_a": Color(0.05, 0.08, 0.05), "color_b": Color(0.03, 0.05, 0.035),
		"block": Vector2(0.2, 0.0), "groove": 0.0})
	kit.material(&"trunk", {"pattern": 2, "color_a": Color(0.16, 0.11, 0.07), "color_b": Color(0.12, 0.08, 0.05),
		"mortar_color": Color(0.07, 0.05, 0.03), "block": Vector2(0.5, 0.25), "groove": 0.0})
	kit.material(&"lit_window", {"color_a": Color(0.9, 0.55, 0.2), "emission_color": Color(1.0, 0.55, 0.2),
		"emission_energy": 2.5, "groove": 0.0})
	var flame := StandardMaterial3D.new()
	flame.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flame.albedo_color = Color(1.0, 0.72, 0.36)
	flame.emission_enabled = true
	flame.emission = Color(1.0, 0.55, 0.2)
	flame.emission_energy_multiplier = 6.0
	kit.custom_material(&"flame", flame)


func _set_glass_shadows(node: Node) -> void:
	for c: Node in node.get_children():
		if c is MeshInstance3D and (c.name == "Mesh_glass" or c.name == "Mesh_flame"):
			(c as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_set_glass_shadows(c)


# ---------------------------------------------------------------- shell

func _build_shell() -> void:
	var k := _static
	k.span(&"marble", Vector3(-HALF_X, -0.5, -HALF_Z), Vector3(HALF_X, 0.0, HALF_Z))
	# Side walls (x = +-12) with three tall arched window openings above the gallery.
	for sx: float in [-1.0, 1.0]:
		var openings: Array = []
		for z: float in SIDE_WINDOWS_Z:
			openings.append([z, 2.2, WINDOW_SILL, 9.0])
		if sx > 0.0:
			# East wall: solid stone up to the window sills (it can be broken through into
			# the garden), plaster with the windows above.
			k.span(&"stone", Vector3(HALF_X, 0, -HALF_Z), Vector3(HALF_X + WALL_T, WINDOW_SILL, HALF_Z))
			for sz: float in [-1.0, 1.0]:   # the corners, where it meets the end walls
				k.span(&"stone", Vector3(HALF_X, 0, sz * HALF_Z), Vector3(HALF_X + WALL_T, WINDOW_SILL, sz * (HALF_Z + WALL_T)))
			_wall_along_z(HALF_X, 1.0, openings, WINDOW_SILL)
		else:
			_wall_along_z(-HALF_X, -1.0, openings)
	# North wall: one great window behind the stair landing.
	_wall_along_x(-HALF_Z, -1.0, [[0.0, 3.6, 4.2, 8.0]])
	# South wall: entrance doors (closed, so solid) and two upper windows.
	_wall_along_x(HALF_Z, 1.0, [[-6.5, 2.0, 6.2, 8.8], [6.5, 2.0, 6.2, 8.8]])
	# Wainscot and its rail along the ground floor.
	for sx: float in [-1.0, 1.0]:
		k.span(&"wood", Vector3(sx * (HALF_X - 0.06), 0.0, -HALF_Z), Vector3(sx * HALF_X, 1.3, HALF_Z), false)
		k.span(&"wood_dark", Vector3(sx * (HALF_X - 0.1), 1.3, -HALF_Z), Vector3(sx * HALF_X, 1.42, HALF_Z), false)
	for sz: float in [-1.0, 1.0]:
		k.span(&"wood", Vector3(-HALF_X, 0.0, sz * (HALF_Z - 0.06)), Vector3(HALF_X, 1.3, sz * HALF_Z), false)
		k.span(&"wood_dark", Vector3(-HALF_X, 1.3, sz * (HALF_Z - 0.1)), Vector3(HALF_X, 1.42, sz * HALF_Z), false)
	# Cornice under the ceiling.
	for sx: float in [-1.0, 1.0]:
		k.span(&"stone_plain", Vector3(sx * (HALF_X - 0.35), CEILING - 0.5, -HALF_Z), Vector3(sx * HALF_X, CEILING, HALF_Z), false)
	for sz: float in [-1.0, 1.0]:
		k.span(&"stone_plain", Vector3(-HALF_X, CEILING - 0.5, sz * (HALF_Z - 0.35)), Vector3(HALF_X, CEILING, sz * HALF_Z), false)
	# Entrance doors: a stone surround with tall double doors.
	var dz: float = HALF_Z - 0.08
	k.span(&"stone", Vector3(-2.3, 0.0, dz - 0.2), Vector3(-1.6, 4.6, HALF_Z), false)
	k.span(&"stone", Vector3(1.6, 0.0, dz - 0.2), Vector3(2.3, 4.6, HALF_Z), false)
	k.span(&"stone", Vector3(-2.5, 4.6, dz - 0.25), Vector3(2.5, 5.2, HALF_Z), false)
	k.span(&"gold", Vector3(-0.9, 5.2, dz - 0.15), Vector3(0.9, 5.6, HALF_Z), false)
	for sx: float in [-1.0, 1.0]:
		k.span(&"wood", Vector3(sx * 0.02, 0.0, dz - 0.1), Vector3(sx * 1.6, 4.6, dz + 0.05), false)
		for py: float in [0.5, 2.6]:
			k.span(&"wood_dark", Vector3(sx * 0.3, py, dz - 0.16), Vector3(sx * 1.3, py + 1.7, dz - 0.1), false)
		k.box(&"gold", Vector3(sx * 0.22, 2.3, dz - 0.18), Vector3(0.08, 0.5, 0.08), false)


## A wall on the plane x = x_face (interior face), running along z. sign = outward side.
## openings: [centre_z, width, bottom_y, spring_y] of each arched window.
## from_y: the wall starts this high (something else fills it below).
func _wall_along_z(x_face: float, sign: float, openings: Array, from_y: float = 0.0) -> void:
	var x0 := x_face
	var x1 := x_face + sign * WALL_T
	var z := -HALF_Z - WALL_T
	for o: Array in openings:
		var c: float = o[0]
		var w: float = o[1]
		var bottom: float = o[2]
		var spring: float = o[3]
		_static.span(&"plaster", Vector3(x0, from_y, z), Vector3(x1, CEILING, c - w * 0.5))
		if bottom > from_y:
			_static.span(&"plaster", Vector3(x0, from_y, c - w * 0.5), Vector3(x1, bottom, c + w * 0.5))
		_static.span(&"plaster", Vector3(x0, spring + w * 0.5, c - w * 0.5), Vector3(x1, CEILING, c + w * 0.5))
		_static.arch_fill(&"plaster", Vector3((x0 + x1) * 0.5, spring, c), w * 0.5, WALL_T, Vector3(sign, 0, 0))
		z = c + w * 0.5
	_static.span(&"plaster", Vector3(x0, from_y, z), Vector3(x1, CEILING, HALF_Z + WALL_T))


func _wall_along_x(z_face: float, sign: float, openings: Array) -> void:
	var z0 := z_face
	var z1 := z_face + sign * WALL_T
	var x := -HALF_X
	for o: Array in openings:
		var c: float = o[0]
		var w: float = o[1]
		var bottom: float = o[2]
		var spring: float = o[3]
		_static.span(&"plaster", Vector3(x, 0, z0), Vector3(c - w * 0.5, CEILING, z1))
		_static.span(&"plaster", Vector3(c - w * 0.5, 0, z0), Vector3(c + w * 0.5, bottom, z1))
		_static.span(&"plaster", Vector3(c - w * 0.5, spring + w * 0.5, z0), Vector3(c + w * 0.5, CEILING, z1))
		_static.arch_fill(&"plaster", Vector3(c, spring, (z0 + z1) * 0.5), w * 0.5, WALL_T, Vector3(0, 0, sign))
		x = c + w * 0.5
	_static.span(&"plaster", Vector3(x, 0, z0), Vector3(HALF_X, CEILING, z1))


# ---------------------------------------------------------------- galleries

func _build_galleries() -> void:
	var k := _static
	for sx: float in [-1.0, 1.0]:
		var inner := sx * GALLERY_EDGE
		var outer := sx * HALF_X
		# Slab, split around the breakable bay on the east side.
		var bay := _break_bay()
		if sx > 0.0:
			k.span(&"wood", Vector3(inner, SLAB_BOTTOM, -HALF_Z), Vector3(outer, GALLERY_Y, bay.x))
			k.span(&"wood", Vector3(inner, SLAB_BOTTOM, bay.y), Vector3(outer, GALLERY_Y, HALF_Z))
		else:
			k.span(&"wood", Vector3(inner, SLAB_BOTTOM, -HALF_Z), Vector3(outer, GALLERY_Y, HALF_Z))
		# Stone beam along the front edge, resting on the columns.
		if sx > 0.0:
			k.span(&"stone_plain", Vector3(inner - 0.05, BEAM_BOTTOM, -HALF_Z), Vector3(inner + 0.85, BEAM_TOP, bay.x))
			k.span(&"stone_plain", Vector3(inner - 0.05, BEAM_BOTTOM, bay.y), Vector3(inner + 0.85, BEAM_TOP, HALF_Z))
		else:
			k.span(&"stone_plain", Vector3(inner + 0.05, BEAM_BOTTOM, -HALF_Z), Vector3(inner - 0.85, BEAM_TOP, HALF_Z))
		# Gold trim on the gallery fascia.
		k.span(&"gold", Vector3(inner - sx * 0.08, BEAM_TOP, -HALF_Z), Vector3(inner, BEAM_TOP + 0.07, HALF_Z), false)
		# Columns (the breakable one is built separately).
		for z: float in COLUMN_Z:
			if sx > 0.0 and is_equal_approx(z, BREAK_COLUMN.y):
				continue
			k.column(&"stone", &"stone_plain", Vector3(sx * COLUMN_X, 0, z), BEAM_BOTTOM, COLUMN_W)
		# Balustrade along the gallery edge, open where the side stair arrives.
		if sx > 0.0:
			k.balustrade(&"stone_plain", Vector3(inner + 0.12, GALLERY_Y, -8.3), Vector3(inner + 0.12, GALLERY_Y, bay.x))
			k.balustrade(&"stone_plain", Vector3(inner + 0.12, GALLERY_Y, bay.y), Vector3(inner + 0.12, GALLERY_Y, HALF_Z - 0.1))
		else:
			k.balustrade(&"stone_plain", Vector3(inner - 0.12, GALLERY_Y, -8.3), Vector3(inner - 0.12, GALLERY_Y, HALF_Z - 0.1))


## z range of the gallery bay held up by the breakable column.
func _break_bay() -> Vector2:
	return Vector2(BREAK_COLUMN.y - 2.1, BREAK_COLUMN.y + 2.1)


# ---------------------------------------------------------------- staircase

func _build_staircase() -> void:
	var k := _static
	# Central flight: 10 steps from the hall floor up to the landing (y 2.5).
	k.stairs(&"stone", Vector3(0, 0, -3.0), Vector3(0, 0, -1), 6.0, 10, 0.25, 0.5, &"stone_plain")
	# Crimson runner up the central flight.
	for i: int in 10:
		var top: float = 0.25 * (i + 1)
		var zc: float = -3.0 - 0.5 * (i + 0.5)
		# Tread on top of the step, riser in front of its face: neither shares a face
		# with the stone (shared faces z-fight and flicker).
		var front: float = -3.0 - 0.5 * i
		k.span(&"rug", Vector3(-1.3, top, front - 0.5), Vector3(1.3, top + 0.05, front + 0.05), false)
		k.span(&"rug", Vector3(-1.3, top - 0.25, front), Vector3(1.3, top, front + 0.05), false)
	# Landing.
	k.span(&"stone", Vector3(-3.5, 0, -HALF_Z), Vector3(3.5, 2.5, -8.0))
	k.span(&"rug", Vector3(-1.3, 2.5, -HALF_Z + 0.3), Vector3(1.3, 2.55, -8.0), false)
	k.span(&"stone_plain", Vector3(-3.6, 2.35, -8.05), Vector3(3.6, 2.5, -7.95), false)
	# Side flights: from the landing out to the galleries (y 5), each with solid stone under it.
	for sx: float in [-1.0, 1.0]:
		k.stairs(&"stone", Vector3(sx * 3.5, 2.5, -9.75), Vector3(sx, 0, 0), 2.5, 10, 0.25, 0.55, &"stone_plain")
		k.span(&"stone", Vector3(sx * 3.5, 0, -HALF_Z), Vector3(sx * GALLERY_EDGE, 2.5, -8.5))
		# Rails: central flight edges and the side flights' open edge.
		k.balustrade(&"stone_plain", Vector3(sx * 3.05, 0.25, -3.25), Vector3(sx * 3.05, 2.5, -7.95))
		k.balustrade(&"stone_plain", Vector3(sx * 3.5, 2.5, -8.0), Vector3(sx * 3.5, 2.5, -8.45))
		k.balustrade(&"stone_plain", Vector3(sx * 3.6, 2.75, -8.42), Vector3(sx * 8.9, 5.0, -8.42))
		# Newel posts at the foot of the stairs, each with a candelabrum.
		k.box(&"stone_plain", Vector3(sx * 3.05, 0.7, -2.95), Vector3(0.45, 1.4, 0.45))
		k.box(&"stone_plain", Vector3(sx * 3.05, 1.45, -2.95), Vector3(0.6, 0.15, 0.6), false)
		_candelabrum(k, Vector3(sx * 3.05, 1.5, -2.95), 0.9, 5)


# ---------------------------------------------------------------- windows

func _build_windows() -> void:
	for sx: float in [-1.0, 1.0]:
		for z: float in SIDE_WINDOWS_Z:
			_window(Vector3(sx * (HALF_X + WALL_T * 0.5), 6.0, z), 2.2, 3.0, Vector3(sx, 0, 0))
			# Torn velvet drapes either side.
			for side: float in [-1.0, 1.0]:
				_drape(Vector3(sx * (HALF_X - 0.12), 10.3, z + side * 1.45), Vector3(0, 0, 1), 0.7, 4.6)
	_window(Vector3(0, 4.2, -HALF_Z - WALL_T * 0.5), 3.6, 3.8, Vector3(0, 0, -1))
	for side: float in [-1.0, 1.0]:
		_drape(Vector3(side * 2.35, 10.4, -HALF_Z + 0.12), Vector3(1, 0, 0), 0.9, 7.0)
	for x: float in [-6.5, 6.5]:
		_window(Vector3(x, 6.2, HALF_Z + WALL_T * 0.5), 2.0, 2.6, Vector3(0, 0, 1))


## Glass, iron mullions and a stone surround in an arched opening. bottom = centre of the
## opening's sill in the middle of the wall; rect_h = height up to the springing line.
func _window(bottom: Vector3, width: float, rect_h: float, normal: Vector3) -> void:
	var k := _static
	var along := Vector3(normal.z, 0, normal.x).abs()
	var r: float = width * 0.5
	var thick := normal.abs() * 0.06
	k.box(&"glass", bottom + Vector3(0, rect_h * 0.5, 0), along * width + Vector3(0, rect_h, 0) + thick, false)
	var step: float = 0.1
	for i: int in int(ceil(r / step)):
		var y_mid: float = (i + 0.5) * step
		var half: float = sqrt(maxf(r * r - y_mid * y_mid, 0.0))
		k.box(&"glass", bottom + Vector3(0, rect_h + y_mid, 0), along * half * 2.0 + Vector3(0, step, 0) + thick, false)
	# Mullions: one upright, transoms at thirds and at the springing.
	k.box(&"iron", bottom + Vector3(0, (rect_h + r) * 0.5, 0), along * 0.08 + Vector3(0, rect_h + r, 0) + normal.abs() * 0.1, false)
	for t: float in [rect_h / 3.0, rect_h * 2.0 / 3.0, rect_h]:
		k.box(&"iron", bottom + Vector3(0, t, 0), along * width + Vector3(0, 0.07, 0) + normal.abs() * 0.1, false)
	# Stone surround on the inside face: jambs, sill and keystone.
	var inside := -normal * (WALL_T * 0.5 + 0.06)
	for s: float in [-1.0, 1.0]:
		k.box(&"stone_plain", bottom + inside + along * s * (r + 0.12) + Vector3(0, rect_h * 0.5, 0), along * 0.25 + Vector3(0, rect_h, 0) + normal.abs() * 0.14, false)
	k.box(&"stone_plain", bottom + inside + Vector3(0, -0.08, 0), along * (width + 0.6) + Vector3(0, 0.16, 0) + normal.abs() * 0.3, false)
	k.box(&"stone_plain", bottom + inside + Vector3(0, rect_h + r + 0.12, 0), along * 0.35 + Vector3(0, 0.45, 0) + normal.abs() * 0.16, false)


## Velvet drape hanging from top, a column of folds along `along`, ragged at the bottom.
func _drape(top: Vector3, along: Vector3, width: float, length: float) -> void:
	var strips: int = int(width / 0.1)
	var out := Vector3(along.z, 0, along.x)  # perpendicular to the wall plane
	for i: int in strips:
		var offset: float = (i - strips * 0.5 + 0.5) * 0.1
		var l: float = length * _rng.randf_range(0.78, 1.0)
		var depth: float = 0.12 if i % 2 == 0 else 0.06
		var c := top + along * offset + Vector3(0, -l * 0.5, 0) - out.abs() * signf(top.dot(out)) * depth * 0.5
		_static.box(&"velvet", c, along.abs() * 0.1 + Vector3(0, l, 0) + out.abs() * depth, false)
	_static.box(&"gold", top + Vector3(0, 0.08, 0), along.abs() * (width + 0.3) + Vector3(0, 0.08, 0) + out.abs() * 0.1, false)


# ---------------------------------------------------------------- ceiling

func _build_ceiling() -> void:
	var ceiling := Node3D.new()
	ceiling.name = "Ceiling"
	add_child(ceiling)
	var k := MapKit.new(ceiling)
	_define_materials(k)
	k.span(&"wood_dark", Vector3(-HALF_X - WALL_T, CEILING, -HALF_Z - WALL_T), Vector3(HALF_X + WALL_T, CEILING + 0.6, HALF_Z + WALL_T))
	# Coffer grid.
	var x := -HALF_X + 3.0
	while x < HALF_X - 0.1:
		k.span(&"wood", Vector3(x - 0.18, CEILING - 0.35, -HALF_Z), Vector3(x + 0.18, CEILING, HALF_Z), false)
		x += 3.0
	var z := -HALF_Z + 2.75
	while z < HALF_Z - 0.1:
		k.span(&"wood", Vector3(-HALF_X, CEILING - 0.35, z - 0.18), Vector3(HALF_X, CEILING, z + 0.18), false)
		z += 2.75
	k.span(&"gold", Vector3(-1.0, CEILING - 0.12, -1.0), Vector3(1.0, CEILING, 1.0), false)
	# Chandelier on an iron chain over the middle of the hall.
	var c := Vector3(0, 7.4, 0.5)
	k.box(&"iron", Vector3(c.x, (CEILING + c.y + 1.2) * 0.5, c.z), Vector3(0.06, CEILING - c.y - 1.2, 0.06), false)
	k.box(&"iron", c + Vector3(0, 1.2, 0), Vector3(0.3, 0.4, 0.3), false)
	k.box(&"gold", c + Vector3(0, 0.2, 0), Vector3(0.35, 1.6, 0.35), false)
	for ring: Array in [[1.5, 0.0, 12], [0.85, 0.75, 8]]:
		var rad: float = ring[0]
		var y: float = ring[1]
		var n: int = ring[2]
		for i: int in n:
			var a: float = TAU * i / n
			var p := c + Vector3(cos(a) * rad, y, sin(a) * rad)
			var tangent := Vector3(-sin(a), 0, cos(a))
			k.box(&"gold", p, Vector3(0.12, 0.08, TAU * rad / n + 0.05), false, Basis.looking_at(tangent, Vector3.UP))
			k.box(&"gold", p + Vector3(0, 0.05, 0), Vector3(0.12, 0.06, 0.12), false)
			k.box(&"wax", p + Vector3(0, 0.2, 0), Vector3(0.06, 0.25, 0.06), false)
			k.box(&"flame", p + Vector3(0, 0.37, 0), Vector3(0.04, 0.09, 0.04), false)
		# Spokes to the hub.
		for i: int in 4:
			var a2: float = TAU * i / 4.0 + 0.3
			var dirv := Vector3(cos(a2), 0, sin(a2))
			k.box(&"gold", c + Vector3(0, y, 0) + dirv * rad * 0.5, Vector3(0.06, 0.06, rad), false, Basis.looking_at(dirv, Vector3.UP))
	k.commit()
	_set_glass_shadows(ceiling)
	var light := OmniLight3D.new()
	light.position = c + Vector3(0, -0.75, 0)  # below the hub, or the hub shadows everything
	light.light_color = Color(1.0, 0.66, 0.38)
	light.light_energy = 5.0
	light.omni_range = 16.0
	light.omni_attenuation = 1.4
	light.shadow_enabled = true
	light.light_volumetric_fog_energy = 0.6
	ceiling.add_child(light)


# ---------------------------------------------------------------- decor

func _build_decor() -> void:
	var k := _static
	# Crimson runner from the doors to the stairs, with a gold border.
	# Border strips beside the runner, not under it: boxes snap to the 5 cm grid, so a
	# border 4 cm thick under the runner ended up level with it and flickered.
	k.span(&"rug", Vector3(-1.55, 0.0, -3.0), Vector3(1.55, 0.05, HALF_Z - 0.5), false)
	for sx: float in [-1.0, 1.0]:
		k.span(&"rug_gold", Vector3(sx * 1.55, 0.0, -3.0), Vector3(sx * 1.75, 0.05, HALF_Z - 0.3), false)
	k.span(&"rug_gold", Vector3(-1.55, 0.0, HALF_Z - 0.5), Vector3(1.55, 0.05, HALF_Z - 0.3), false)
	# Under the galleries: portraits and wall sconces on the side walls.
	for sx: float in [-1.0, 1.0]:
		var wx := sx * (HALF_X - 0.05)
		for z: float in [-4.25, 0.25, 4.75]:
			_portrait(Vector3(wx, 2.65, z), Vector3(-sx, 0, 0), 1.3, 1.7)
		for z: float in [-6.5, -2.0, 2.5, 7.0]:
			_sconce(Vector3(wx - sx * 0.1, 2.5, z), Vector3(-sx, 0, 0))
		# Gallery level: portraits between the windows.
		for z: float in [-8.0, 2.5, 8.0]:
			_portrait(Vector3(wx, 7.4, z), Vector3(-sx, 0, 0), 1.5, 2.0)
		# Free-standing candelabra along the hall floor.
		for z: float in [-4.25, 4.75]:
			_floor_candelabrum(Vector3(sx * 7.6, 0, z))
	# Lanterns flanking the doors: they also light fighters' backs from the camera side.
	for x: float in [-2.9, 2.9]:
		_lantern(Vector3(x, 3.4, HALF_Z - 0.05))
	# Two large portraits flanking the doors, gallery height.
	for x: float in [-3.6, 3.6]:
		_portrait(Vector3(x, 7.2, HALF_Z - 0.05), Vector3(0, 0, -1), 1.8, 2.4)
	# Neglect: a toppled chair, fallen plaster.
	k.box(&"wood", Vector3(-6.2, 0.25, 8.6), Vector3(0.5, 0.5, 0.08), true, Basis(Vector3.UP, 0.5) * Basis(Vector3.RIGHT, -1.4))
	k.box(&"wood", Vector3(-6.4, 0.08, 8.2), Vector3(0.5, 0.08, 0.5), false, Basis(Vector3.UP, 0.5))
	for i: int in 14:
		var p := Vector3(_rng.randf_range(-11.0, -9.5), 0.0, _rng.randf_range(8.5, 10.6))
		var s: float = _rng.randf_range(0.08, 0.3)
		k.box(&"plaster", p + Vector3(0, s * 0.4, 0), Vector3(s, s * 0.8, s), false, Basis(Vector3.UP, _rng.randf() * TAU))


func _portrait(centre: Vector3, facing: Vector3, w: float, h: float) -> void:
	var k := _static
	var along := Vector3(facing.z, 0, facing.x).abs()
	var out := facing * 0.06
	k.box(&"gold", centre + out, along * (w + 0.24) + Vector3(0, h + 0.24, 0) + facing.abs() * 0.1, false)
	k.box(&"canvas", centre + out * 2.0, along * w + Vector3(0, h, 0) + facing.abs() * 0.04, false)
	# A pale, faceless sitter: an original placeholder painting.
	k.box(&"canvas_light", centre + out * 2.2 + Vector3(0, h * 0.18, 0), along * w * 0.28 + Vector3(0, h * 0.2, 0) + facing.abs() * 0.04, false)
	k.box(&"canvas_light", centre + out * 2.2 + Vector3(0, -h * 0.18, 0), along * w * 0.55 + Vector3(0, h * 0.42, 0) + facing.abs() * 0.04, false)


func _lantern(at: Vector3) -> void:
	var k := _static
	k.box(&"iron", at + Vector3(0, 0.55, -0.25), Vector3(0.08, 0.08, 0.5), false)
	k.box(&"iron", at + Vector3(0, 0, -0.45), Vector3(0.36, 0.06, 0.36), false)
	k.box(&"iron", at + Vector3(0, 0.5, -0.45), Vector3(0.4, 0.08, 0.4), false)
	for c: Vector2 in [Vector2(-0.16, -0.16), Vector2(0.16, -0.16), Vector2(-0.16, 0.16), Vector2(0.16, 0.16)]:
		k.box(&"iron", at + Vector3(c.x, 0.25, -0.45 + c.y), Vector3(0.04, 0.5, 0.04), false)
	k.box(&"wax", at + Vector3(0, 0.15, -0.45), Vector3(0.08, 0.22, 0.08), false)
	k.box(&"flame", at + Vector3(0, 0.33, -0.45), Vector3(0.05, 0.12, 0.05), false)
	_candle_light(at + Vector3(0, 0.3, -0.7), 3.0, 11.0)


func _sconce(at: Vector3, facing: Vector3) -> void:
	var k := _static
	k.box(&"gold", at, Vector3(0.18, 0.35, 0.18), false)
	k.box(&"gold", at + facing * 0.15 + Vector3(0, 0.12, 0), Vector3(0.12, 0.06, 0.12) + facing.abs() * 0.2, false)
	k.box(&"wax", at + facing * 0.25 + Vector3(0, 0.3, 0), Vector3(0.06, 0.3, 0.06), false)
	k.box(&"flame", at + facing * 0.25 + Vector3(0, 0.5, 0), Vector3(0.04, 0.1, 0.04), false)
	_candle_light(at + facing * 0.35 + Vector3(0, 0.55, 0), 1.2, 4.0)


func _floor_candelabrum(base: Vector3) -> void:
	var k := _static
	k.box(&"iron", base + Vector3(0, 0.05, 0), Vector3(0.5, 0.1, 0.5))
	k.box(&"iron", base + Vector3(0, 0.95, 0), Vector3(0.09, 1.8, 0.09), false)
	_candelabrum(k, base + Vector3(0, 1.85, 0), 0.7, 5)


func _candelabrum(k: MapKit, top: Vector3, span_w: float, candles: int) -> void:
	k.box(&"gold", top, Vector3(span_w, 0.06, 0.08), false)
	for i: int in candles:
		var x: float = (float(i) / (candles - 1) - 0.5) * span_w
		var lift: float = 0.12 * (1.0 - absf(x) / span_w * 2.0)
		k.box(&"gold", top + Vector3(x, 0.05 + lift * 0.5, 0), Vector3(0.1, 0.06 + lift, 0.1), false)
		k.box(&"wax", top + Vector3(x, 0.2 + lift, 0), Vector3(0.05, 0.22, 0.05), false)
		k.box(&"flame", top + Vector3(x, 0.36 + lift, 0), Vector3(0.035, 0.08, 0.035), false)
	_candle_light(top + Vector3(0, 0.45, 0), 1.6, 5.0)


func _candle_light(at: Vector3, energy: float, reach: float) -> void:
	var l := OmniLight3D.new()
	l.position = at
	l.light_color = Color(1.0, 0.6, 0.3)
	l.light_energy = energy
	l.omni_range = reach
	l.omni_attenuation = 1.6
	l.light_volumetric_fog_energy = 0.3
	add_child(l)


# ---------------------------------------------------------------- the breakable column

func _build_breakable() -> void:
	var bay := _break_bay()
	var base := Vector3(BREAK_COLUMN.x, 0, BREAK_COLUMN.y)
	var inner := GALLERY_EDGE
	# Intact: the column, its bay of gallery slab, beam and railing.
	var ki := _intact_kit
	ki.column(&"stone", &"stone_plain", base, BEAM_BOTTOM, COLUMN_W)
	ki.span(&"wood", Vector3(inner, SLAB_BOTTOM, bay.x), Vector3(HALF_X, GALLERY_Y, bay.y))
	ki.span(&"stone_plain", Vector3(inner - 0.05, BEAM_BOTTOM, bay.x), Vector3(inner + 0.85, BEAM_TOP, bay.y))
	ki.balustrade(&"stone_plain", Vector3(inner + 0.12, GALLERY_Y, bay.x), Vector3(inner + 0.12, GALLERY_Y, bay.y))

	# Broken: a jagged stump, the bay's slab cracked and sagging onto the hall floor,
	# the railing hanging, and rubble spread toward the middle of the hall.
	var kb := _broken_kit
	kb.box(&"stone_plain", base + Vector3(0, 0.22, 0), Vector3(COLUMN_W + 0.3, 0.45, COLUMN_W + 0.3))
	var cells: int = int(COLUMN_W / 0.1)
	for ix: int in cells:
		for iz: int in cells:
			var h: float = 1.1 + _rng.randf() * 0.9 - absf(ix - cells * 0.5) * 0.05
			if _rng.randf() < 0.12:
				h -= 0.5
			var p := base + Vector3((ix - cells * 0.5 + 0.5) * 0.1, 0.45 + h * 0.5, (iz - cells * 0.5 + 0.5) * 0.1)
			kb.box(&"stone", p, Vector3(0.1, h, 0.1), ix == 0 and iz == 0)
	kb.box(&"stone", base + Vector3(0, 0.95, 0), Vector3(COLUMN_W - 0.15, 1.0, COLUMN_W - 0.15))
	# Sagging slab: two halves hinged at the neighbouring supports, meeting low in the middle.
	var mid_z: float = BREAK_COLUMN.y
	var drop: float = 2.4
	for s: float in [-1.0, 1.0]:
		var hinge_z: float = bay.x if s < 0.0 else bay.y
		var length: float = absf(mid_z - hinge_z) - 0.15
		var angle: float = atan2(drop, length)
		var centre := Vector3((inner + HALF_X) * 0.5 - 0.2, GALLERY_Y - GALLERY_SLAB_T * 0.5 - drop * 0.5, (hinge_z + mid_z) * 0.5)
		var basis := Basis(Vector3.RIGHT, angle * -s)
		kb.box(&"wood", centre, Vector3(HALF_X - inner - 0.4, GALLERY_SLAB_T, length / cos(angle)), true, basis)
		# The beam snapped with it.
		kb.box(&"stone_plain", centre + Vector3(inner + 0.4 - (inner + HALF_X) * 0.5 + 0.2, -(GALLERY_SLAB_T + 0.45) * 0.5, 0), Vector3(0.9, 0.45, length / cos(angle)), false, basis)
		# Bent railing on top.
		var rail_c := Vector3(inner + 0.12, centre.y + 0.75, centre.z)
		kb.box(&"stone_plain", rail_c + Vector3(0, 0.45, 0), Vector3(0.22, 0.12, length / cos(angle)), false, basis * Basis(Vector3.FORWARD, 0.25 * s))
		for i: int in 5:
			if _rng.randf() < 0.3:
				continue
			var t: float = (i + 0.5) / 5.0 - 0.5
			var off := basis * Vector3(0, 0, t * length)
			kb.box(&"stone_plain", rail_c + off, Vector3(0.1, 0.9, 0.1), false, Basis(Vector3.FORWARD, _rng.randf_range(-0.3, 0.3)) * basis)
	# Rubble: chunks of column drum and slab, bigger near the column, spreading inward.
	var top_drum := base + Vector3(-1.4, 0.35, 0.6)
	kb.box(&"stone", top_drum, Vector3(COLUMN_W, 0.7, COLUMN_W), true, Basis(Vector3.FORWARD, 1.45) * Basis(Vector3.UP, 0.4))
	kb.box(&"stone", base + Vector3(-2.6, 0.33, -0.7), Vector3(COLUMN_W, 0.66, COLUMN_W), true, Basis(Vector3.FORWARD, 1.2) * Basis(Vector3.UP, -0.7))
	kb.box(&"stone_plain", base + Vector3(-0.9, 0.22, -1.1), Vector3(1.1, 0.25, 1.0), false, Basis(Vector3.UP, 0.8) * Basis(Vector3.RIGHT, 0.3))
	for i: int in 90:
		var dist: float = pow(_rng.randf(), 1.6) * 4.2
		var ang: float = PI + _rng.randf_range(-1.1, 1.1)
		var p := base + Vector3(cos(ang) * dist, 0, sin(ang) * dist * 0.8)
		var sz: float = lerpf(0.4, 0.06, dist / 4.2) * _rng.randf_range(0.6, 1.2)
		var key: StringName = [&"stone", &"stone_plain", &"plaster", &"wood"][_rng.randi() % 4]
		var basis := Basis(Vector3.UP, _rng.randf() * TAU) * Basis(Vector3.RIGHT, _rng.randf_range(-0.5, 0.5))
		kb.box(key, p + Vector3(0, sz * 0.4, 0), Vector3(sz, sz * 0.8, sz * _rng.randf_range(0.7, 1.4)), false, basis)
	# Dust haze over the rubble.
	var dust := FogVolume.new()
	dust.size = Vector3(5, 2.5, 5)
	dust.position = base + Vector3(-1.5, 1.0, 0)
	var fm := FogMaterial.new()
	fm.density = 0.6
	fm.albedo = Color(0.55, 0.48, 0.4)
	fm.edge_fade = 0.5
	dust.material = fm
	_broken.add_child(dust)


## The east gallery (its four columns, beam, slab, railing, and the stair foot) as one
## breakable region, for the destruction lab and the first in-game test.
## The east gallery and the stone east wall under the windows.
const EAST_GALLERY := AABB(Vector3(GALLERY_EDGE - 0.2, 0.0, -HALF_Z), Vector3(HALF_X + WALL_T - GALLERY_EDGE + 0.2, GALLERY_Y + 1.3, HALF_Z * 2.0))


## Builds the map parts excluded by voxel_regions[index] as real voxels that can be
## carved and collapse (scripts/destruction/). Anything touching the floor, the outer
## walls or the region's ends is held by the world. Returns the structure.
func make_voxel_structure(index: int, tuning: VoxelDestructionTuning, simulate: bool = true) -> VoxelStructure:
	var region: AABB = voxel_regions[index]
	var vs: float = MapKit.CELL
	var lo: Vector3 = (region.position / vs).round() * vs
	var hi: Vector3 = (region.end / vs).round() * vs
	var g := VoxelGrid.new(Vector3i(((hi - lo) / vs).round()), vs, lo)
	var inv := 0
	for b: Array in _static.excluded + _intact_kit.excluded:
		var xf: Transform3D = b[1]
		var size: Vector3 = b[2]
		if not region.has_point(xf.origin):
			continue
		if not xf.basis.is_equal_approx(Basis()):
			inv += 1
			continue
		g.fill_box(AABB(xf.origin - size * 0.5, size), b[0])
	if inv > 0:
		push_warning("make_voxel_structure: %d rotated boxes skipped" % inv)
	var t: float = vs * 0.5
	var sz: Vector3 = hi - lo
	g.anchor_box(AABB(lo, Vector3(sz.x, t, sz.z)))                      # floor
	if hi.x > HALF_X + 0.01:
		# The wall is in it: it stands on the floor and holds up the wall above the sills.
		g.anchor_box(AABB(Vector3(HALF_X, WINDOW_SILL - t, lo.z), Vector3(hi.x - HALF_X, t, sz.z)))
	else:
		g.anchor_box(AABB(Vector3(hi.x - t, lo.y, lo.z), Vector3(t, sz.y, sz.z)))   # outer wall
	g.anchor_box(AABB(lo, Vector3(sz.x, sz.y, t)))                       # north end wall
	g.anchor_box(AABB(Vector3(lo.x, lo.y, hi.z - t), Vector3(sz.x, sz.y, t)))   # south end wall
	var mats: Dictionary = {}
	for m: StringName in g.materials:
		mats[m] = _static.get_material(m)
	var st := VoxelStructure.new()
	st.name = "Voxels%d" % index
	st.simulate = simulate
	add_child(st)
	st.build(g, mats, tuning)
	_broken.visible = false
	_broken_kit.body.process_mode = Node.PROCESS_MODE_DISABLED
	return st


# ---------------------------------------------------------------- outside

## What the windows look out on: a walled garden with palms, then an old desert city of
## flat roofs, domes and minarets, low enough that the moon stays clear above it.
func _build_outside() -> void:
	var k := _static
	k.span(&"sand", Vector3(-160, -0.6, -160), Vector3(160, -0.5, 160), false)
	_build_east_garden()
	# Garden wall around the grounds.
	var g := 26.0
	for sz: float in [-1.0, 1.0]:
		k.span(&"city", Vector3(-g, -0.5, sz * g), Vector3(g, 3.0, sz * (g + 0.6)), false)
	for sx: float in [-1.0, 1.0]:
		k.span(&"city", Vector3(sx * g, -0.5, -g), Vector3(sx * (g + 0.6), 3.0, g), false)
	# Palms in the garden.
	for p: Vector3 in [Vector3(-8, 0, -19), Vector3(6, 0, -21), Vector3(14, 0, -16), Vector3(19, 0, -6),
			Vector3(20, 0, 7), Vector3(-19, 0, -4), Vector3(-20, 0, 9), Vector3(-15, 0, -17), Vector3(17, 0, 18)]:
		_palm(p, _rng.randf_range(7.0, 11.0))
	# The city: a scatter of blocks in a ring, skipping the moon's bearing (north, x ~ 0).
	var moon_bearing := Vector2(MOON_DIR.x, MOON_DIR.z).normalized() * -1.0
	for i: int in 170:
		var ang: float = _rng.randf() * TAU
		var dirv := Vector2(cos(ang), sin(ang))
		var dist: float = _rng.randf_range(34.0, 120.0)
		var c := dirv * dist
		var w: float = _rng.randf_range(4.0, 11.0)
		var dpt: float = _rng.randf_range(4.0, 11.0)
		var h: float = _rng.randf_range(4.0, 12.0)
		var near_moon := dirv.dot(moon_bearing) > 0.97
		if near_moon:
			h = minf(h, 5.0)
		k.span(&"city", Vector3(c.x - w * 0.5, -0.5, c.y - dpt * 0.5), Vector3(c.x + w * 0.5, h, c.y + dpt * 0.5), false)
		# Parapet and a few warm windows.
		k.span(&"city", Vector3(c.x - w * 0.5, h, c.y - dpt * 0.5), Vector3(c.x + w * 0.5, h + 0.5, c.y - dpt * 0.5 + 0.3), false)
		if _rng.randf() < 0.45:
			for j: int in _rng.randi_range(1, 3):
				var wy: float = _rng.randf_range(1.5, h - 1.0)
				var wx: float = _rng.randf_range(-w * 0.35, w * 0.35)
				var face := -dirv
				var fpos := Vector3(c.x + wx * absf(face.y), wy, c.y + wx * absf(face.x)) + Vector3(face.x * (w * 0.5 + 0.05) * absf(face.x), 0, face.y * (dpt * 0.5 + 0.05) * absf(face.y))
				k.box(&"lit_window", fpos, Vector3(0.6, 0.9, 0.6), false)
		if not near_moon and _rng.randf() < 0.12:
			_dome(Vector3(c.x, h + 0.5, c.y), minf(w, dpt) * 0.45)
		if not near_moon and _rng.randf() < 0.06:
			_minaret(Vector3(c.x + w * 0.3, -0.5, c.y), _rng.randf_range(18.0, 26.0))


## A small walled garden outside the east wall, level with the hall floor: break
## through the wall and the fight can carry on out here.
func _build_east_garden() -> void:
	var k := _static
	var x0: float = HALF_X + WALL_T
	var z: float = GARDEN_HALF_Z
	# Flagstone terrace, in two tones laid as a checker of 1.5 m slabs.
	k.span(&"stone_plain", Vector3(x0, -0.5, -z), Vector3(GARDEN_X, -0.02, z))
	var n_x: int = int((GARDEN_X - x0) / 1.5)
	var n_z: int = int(z * 2.0 / 1.5)
	for ix: int in n_x:
		for iz: int in n_z:
			if (ix + iz) % 2 == 0:
				continue
			var c := Vector3(x0 + (ix + 0.5) * 1.5, -0.01, -z + (iz + 0.5) * 1.5)
			k.box(&"marble", c, Vector3(1.45, 0.02, 1.45), false)
	# Low garden wall on the three open sides, with a stone cap.
	for e: Array in [[Vector3(x0, -0.5, -z - 0.4), Vector3(GARDEN_X + 0.4, 1.1, -z)],
			[Vector3(x0, -0.5, z), Vector3(GARDEN_X + 0.4, 1.1, z + 0.4)],
			[Vector3(GARDEN_X, -0.5, -z), Vector3(GARDEN_X + 0.4, 1.1, z)]]:
		k.span(&"city", e[0], e[1])
		k.span(&"stone_plain", Vector3(e[0].x - 0.05, 1.1, e[0].z - 0.05), Vector3(e[1].x + 0.05, 1.25, e[1].z + 0.05), false)
	# Two palms in planters and lanterns on the far wall.
	for pz: float in [-5.5, 5.5]:
		var base := Vector3(GARDEN_X - 2.5, 0.0, pz)
		k.span(&"stone_plain", base + Vector3(-0.6, -0.5, -0.6), base + Vector3(0.6, 0.5, 0.6))
		_palm(base + Vector3(0, 0.5, 0), _rng.randf_range(6.0, 7.5))
	# Lamps on the far wall's cap.
	for lz: float in [-3.0, 3.0]:
		var top := Vector3(GARDEN_X + 0.2, 1.25, lz)
		k.box(&"iron", top + Vector3(0, 0.3, 0), Vector3(0.08, 0.6, 0.08), false)
		k.box(&"iron", top + Vector3(0, 0.65, 0), Vector3(0.3, 0.06, 0.3), false)
		k.box(&"flame", top + Vector3(0, 0.75, 0), Vector3(0.06, 0.14, 0.06), false)
		_candle_light(top + Vector3(-0.3, 0.8, 0), 3.0, 10.0)


func _palm(base: Vector3, height: float) -> void:
	var k := _static
	var lean := Vector3(_rng.randf_range(-0.6, 0.6), 0, _rng.randf_range(-0.6, 0.6))
	var segs: int = int(height / 0.5)
	for i: int in segs:
		var t: float = float(i) / segs
		var p := base + lean * t * t * 2.0 + Vector3(0, i * 0.5 + 0.25, 0)
		k.box(&"trunk", p, Vector3(0.4, 0.5, 0.4) * (1.0 - t * 0.3), false)
	var top := base + lean * 2.0 + Vector3(0, height, 0)
	for f: int in 9:
		var a: float = TAU * f / 9.0 + _rng.randf() * 0.3
		var out := Vector3(cos(a), 0, sin(a))
		for s: int in 6:
			var r: float = 0.4 + s * 0.55
			var droop: float = -0.05 * s * s
			k.box(&"palm", top + out * r + Vector3(0, droop, 0), Vector3(0.7 - s * 0.08, 0.1, 0.7 - s * 0.08), false, Basis(Vector3.UP, a))


func _dome(base: Vector3, radius: float) -> void:
	var rows: int = 8
	for i: int in rows:
		var y0: float = radius * float(i) / rows
		var r: float = sqrt(maxf(radius * radius - y0 * y0, 0.0))
		_static.box(&"city", base + Vector3(0, y0 + radius / rows * 0.5, 0), Vector3(r * 2.0, radius / rows, r * 2.0), false)
	_static.box(&"gold", base + Vector3(0, radius + 0.6, 0), Vector3(0.15, 1.2, 0.15), false)


func _minaret(base: Vector3, height: float) -> void:
	var k := _static
	k.box(&"city", base + Vector3(0, height * 0.35, 0), Vector3(2.4, height * 0.7, 2.4), false)
	k.box(&"city", base + Vector3(0, height * 0.7 + height * 0.12, 0), Vector3(1.6, height * 0.24, 1.6), false)
	k.box(&"city", base + Vector3(0, height * 0.7, 0), Vector3(3.2, 0.5, 3.2), false)
	k.box(&"lit_window", base + Vector3(0, height * 0.7 + 0.8, 0), Vector3(1.65, 0.5, 1.65), false)
	k.box(&"city", base + Vector3(0, height * 0.94 + 0.8, 0), Vector3(2.0, 0.4, 2.0), false)
	_dome(base + Vector3(0, height * 0.94 + 1.0, 0), 0.9)


# ---------------------------------------------------------------- lighting

func _build_lights() -> void:
	var env_node := WorldEnvironment.new()
	env_node.name = "Mood"
	var e := Environment.new()
	e.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_mat := ShaderMaterial.new()
	sky_mat.shader = preload("res://scripts/map/night_sky.gdshader")
	sky.sky_material = sky_mat
	e.sky = sky
	e.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.20, 0.16, 0.30)
	e.ambient_light_energy = 0.5
	e.tonemap_mode = Environment.TONE_MAPPER_ACES
	e.tonemap_exposure = 1.35
	e.glow_enabled = true
	e.glow_intensity = 0.7
	e.glow_bloom = 0.08
	e.glow_hdr_threshold = 1.1
	e.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	e.ssao_enabled = true
	e.ssao_radius = 1.2
	e.ssao_intensity = 2.5
	e.ssr_enabled = true
	e.ssr_max_steps = 48
	e.volumetric_fog_enabled = true
	e.volumetric_fog_density = 0.0  # only the interior FogVolume has fog, so the sky stays clear
	e.volumetric_fog_albedo = Color(0.75, 0.75, 0.9)
	e.volumetric_fog_emission = Color(0.02, 0.015, 0.03)
	e.volumetric_fog_anisotropy = 0.15
	e.volumetric_fog_length = 40.0
	e.adjustment_enabled = true
	e.adjustment_contrast = 1.08
	e.adjustment_saturation = 1.05
	env_node.environment = e
	add_child(env_node)
	var haze := FogVolume.new()
	haze.name = "InteriorHaze"
	haze.size = Vector3(HALF_X * 2.0, CEILING, HALF_Z * 2.0)
	haze.position = Vector3(0, CEILING * 0.5, 0)
	var hm := FogMaterial.new()
	hm.density = 0.022
	hm.albedo = Color(0.8, 0.8, 0.92)
	hm.edge_fade = 0.05
	haze.material = hm
	add_child(haze)

	var moon := DirectionalLight3D.new()
	moon.name = "Moon"
	moon.light_color = Color(0.5, 0.6, 1.0)
	moon.light_energy = 1.4
	moon.shadow_enabled = true
	moon.directional_shadow_max_distance = 60.0
	moon.light_volumetric_fog_energy = 1.0
	moon.transform = Transform3D(Basis.looking_at(MOON_DIR.normalized(), Vector3.UP), Vector3.ZERO)
	add_child(moon)

	# Violet rim from the north window side: the scene's mood colour (vampire violet).
	var rim := SpotLight3D.new()
	rim.light_color = Color(0.55, 0.3, 0.95)
	rim.light_energy = 1.4
	rim.light_specular = 0.0  # a glossy-floor hotspot otherwise
	rim.spot_range = 20.0
	rim.spot_angle = 62.0
	rim.spot_attenuation = 0.6
	rim.position = Vector3(0, 9.0, -10.0)
	rim.look_at_from_position(rim.position, Vector3(0, 0.0, 6.0), Vector3.UP)
	rim.light_volumetric_fog_energy = 0.8
	add_child(rim)
