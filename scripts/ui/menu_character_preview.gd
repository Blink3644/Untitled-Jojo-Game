class_name MenuCharacterPreview
extends TextureRect
## The picked character standing in the menu's stage panel, swaying slowly side to side. "Default"
## (no pick, or a model that won't load) shows an inked "?" asking for a pick instead. Transparent, so the
## backdrop's speed lines show behind it.

@export var style: MenuStyle

var _viewport: SubViewport
var _turntable: Node3D
var _model: CharacterModel
var _animator: RigAnimator
var _shown_id: String = "-"
var _time: float = 0.0
var _ask: Label


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	stretch_mode = TextureRect.STRETCH_SCALE
	_viewport = SubViewport.new()
	_viewport.transparent_bg = true
	_viewport.own_world_3d = true
	_viewport.msaa_3d = Viewport.MSAA_4X
	add_child(_viewport)
	var camera := Camera3D.new()
	camera.fov = 30.0
	camera.position = Vector3(0, 1.05, 4.3)
	camera.rotation_degrees = Vector3(-3, 0, 0)
	_viewport.add_child(camera)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-35, 35, 0)
	key.light_energy = 2.0
	_viewport.add_child(key)
	# Pink rim from behind, to tie the model to the panel's colours.
	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-10, 200, 0)
	rim.light_color = style.pink if style != null else Color.HOT_PINK
	rim.light_energy = 3.0
	_viewport.add_child(rim)
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.55, 0.5, 0.65)
	env.ambient_light_energy = 0.6
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	_viewport.add_child(world_env)
	_turntable = Node3D.new()
	_viewport.add_child(_turntable)
	texture = _viewport.get_texture()
	# Render at screen pixels, not 720 p layout units, so the model stays sharp when the
	# menu scales up for a big window (see main_menu.gd _scale_to_window).
	resized.connect(_fit_viewport)
	get_window().size_changed.connect(_fit_viewport)
	_fit_viewport()
	_ask = Label.new()
	_ask.text = "?"
	_ask.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_ask.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_ask.set_anchors_preset(Control.PRESET_FULL_RECT)
	_ask.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if style != null:
		_ask.add_theme_font_override("font", style.display_font)
		_ask.add_theme_color_override("font_color", style.lilac)
		_ask.add_theme_color_override("font_outline_color", style.ink)
	_ask.add_theme_font_size_override("font_size", 220)
	_ask.add_theme_constant_override("outline_size", 24)
	_ask.hide()
	add_child(_ask)


func _fit_viewport() -> void:
	if not is_inside_tree() or _viewport == null:
		return
	var scale_by: float = maxf(get_window().content_scale_factor, 1.0)
	_viewport.size = Vector2i((size * scale_by).round()).max(Vector2i.ONE)


## Show the model `id` ("" = no pick: a silhouette). Same id again does nothing.
func show_character(id: String) -> void:
	if id == _shown_id or _turntable == null:
		return
	_shown_id = id
	if _model != null:
		_model.queue_free()
		_model = null
	if _animator != null:
		_animator.queue_free()
		_animator = null
	_model = CharacterModel.new()
	_model.model_id = id
	# Models face +X; turn them to face the camera to start.
	_model.yaw_offset_degrees = 135.0
	_turntable.add_child(_model)
	var missing: bool = id.is_empty() or _model.loaded_path.is_empty()
	_ask.visible = missing
	_model.visible = not missing
	if missing:
		return
	if not _model.parts.is_empty():
		_animator = RigAnimator.new()
		_animator.fight_stance = true
		_animator.treadmill = true
		_turntable.add_child(_animator)
		_animator.setup_from_model(_model)


func _process(delta: float) -> void:
	if _turntable == null:
		return
	_time += delta
	var seconds: float = style.preview_turn_seconds if style != null else 9.0
	var swing: float = style.preview_swing_degrees if style != null else 25.0
	_turntable.rotation.y = deg_to_rad(swing) * sin(TAU * _time / maxf(seconds, 1.0))
