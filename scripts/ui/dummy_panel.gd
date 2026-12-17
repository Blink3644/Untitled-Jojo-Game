class_name DummyPanel
extends Control
## The "Dummy" page of the in-match menu: spawn or remove a training dummy and choose how
## it fights. Every change applies right away. Only the host can spawn one.

signal spawn_pressed
signal remove_pressed
signal back_pressed
## A setting row changed: `key` is a DummySettings field, `value` its new index.
signal setting_changed(key: StringName, value: int)
## The character row changed: the model id the dummy should wear.
signal character_picked(model_id: String)
## The CPU opponent column: spawn, remove, and its difficulty (CpuBrain.Difficulty).
signal cpu_spawn_pressed
signal cpu_remove_pressed
signal cpu_difficulty_changed(level: int)

const INK := PauseMenu.INK
const PINK := PauseMenu.PINK
const PAPER := PauseMenu.PAPER
const ROW_SIZE := Vector2(400, 42)

## Rows top to bottom: [key, caption, values, hover tip].
const ROWS: Array = [
	[&"defense", "DEFENSE", ["None", "Block", "Perfect block", "Dash", "Perfect dash", "Mix"],
		"How it answers your attacks. Mix picks a different answer each time."],
	[&"when", "DEFENDS", ["Always", "After 1st hit", "25%", "50%", "75%"],
		"After 1st hit: it takes the opener, then defends the rest of the string.\nA % defends that share of attacks at random."],
	[&"offense", "ATTACKS", ["Idle", "Jab string", "Heavy", "Barrage", "Dash attack", "Hamon strike", "Random"],
		"What it throws at you, on a loop, so you can practise blocking and dodging it."],
	[&"movement", "MOVEMENT", ["Stand still", "Strafe", "Chase"],
		"Strafe circles you at mid range. Chase walks into range before attacking."],
	[&"health", "HEALTH", ["Infinite", "Refill", "Respawn"],
		"Refill: takes damage, back to full a moment after a combo ends.\nRespawn: takes damage with no regen, gets back up at full health when knocked out."],
	[&"reaction", "REACTION", ["Instant", "Fast", "Human"],
		"How long it takes to see your attack and react.\nInstant: 0 ms, Fast: 120 ms, Human: 250 ms."],
]

var _spawn: PauseMenu.SlantButton
var _back: PauseMenu.SlantButton
var _rows: Array[DummyRow] = []
var _char_row: DummyRow
var _spots_row: DummyRow
## Model ids behind the character row's names.
var _char_ids: PackedStringArray = []
var _note: Label
var _spawned: bool = false
var _cpu_spawn: PauseMenu.SlantButton
var _cpu_row: DummyRow
var _cpu_spawned: bool = false


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build()


func _build() -> void:
	var title := Label.new()
	title.text = "DUMMY"
	title.add_theme_font_size_override(&"font_size", 64)
	title.add_theme_color_override(&"font_color", PINK)
	title.add_theme_color_override(&"font_outline_color", INK)
	title.add_theme_constant_override(&"outline_size", 16)
	title.position = Vector2(64, 46)
	title.rotation = deg_to_rad(-6.0)
	add_child(title)

	var box := VBoxContainer.new()
	box.position = Vector2(70, 150)
	box.add_theme_constant_override(&"separation", 8)
	add_child(box)
	_spawn = PauseMenu.SlantButton.new("SPAWN")
	_spawn.custom_minimum_size = Vector2(400, 54)
	_spawn.tooltip_text = "Puts a training dummy in front of you."
	_spawn.pressed.connect(func() -> void:
		if _spawned:
			remove_pressed.emit()
		else:
			spawn_pressed.emit())
	box.add_child(_spawn)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 8)
	box.add_child(gap)
	_char_row = DummyRow.new(&"character", "CHARACTER", ["Default"])
	_char_row.tooltip_text = "Who the dummy fights as. Changes right away.\nOnly animated models are listed."
	_char_row.changed.connect(func(_key: StringName, value: int) -> void:
		if value < _char_ids.size():
			character_picked.emit(_char_ids[value]))
	box.add_child(_char_row)
	for row: Array in ROWS:
		var r := DummyRow.new(row[0], row[1], row[2])
		r.tooltip_text = row[3]
		r.changed.connect(func(key: StringName, value: int) -> void: setting_changed.emit(key, value))
		box.add_child(r)
		_rows.append(r)
	# Not a dummy setting: a debug view for anyone, host or not.
	_spots_row = DummyRow.new(&"hit_spots", "HIT SPOTS", ["Off", "On"])
	_spots_row.tooltip_text = "Shows a dot where each hit lands, named head, chest or gut.\nThe zone picks how the one hit flinches."
	_spots_row.changed.connect(func(key: StringName, value: int) -> void: setting_changed.emit(key, value))
	box.add_child(_spots_row)
	var gap2 := Control.new()
	gap2.custom_minimum_size = Vector2(0, 4)
	box.add_child(gap2)
	_back = PauseMenu.SlantButton.new("BACK")
	_back.custom_minimum_size = Vector2(400, 50)
	_back.font_size = 26
	_back.pressed.connect(func() -> void: back_pressed.emit())
	box.add_child(_back)

	_note = Label.new()
	_note.add_theme_font_size_override(&"font_size", 17)
	_note.add_theme_color_override(&"font_outline_color", INK)
	_note.add_theme_constant_override(&"outline_size", 4)
	_note.modulate = Color(1, 1, 1, 0.7)
	# Under BACK in the same column, so a new row can't push them into each other.
	box.add_child(_note)
	_build_cpu()
	set_spawned(false)
	set_cpu_spawned(false)


## A second column: the CPU opponent, which fights for real instead of training you.
func _build_cpu() -> void:
	# It sits past the menu's slanted edge, over the game: a dark slab keeps it readable.
	var backing := Control.new()
	backing.mouse_filter = Control.MOUSE_FILTER_IGNORE
	backing.position = Vector2(515, 136)
	backing.draw.connect(func() -> void:
		backing.draw_colored_polygon(PackedVector2Array([Vector2(24, 0), Vector2(470, 0), Vector2(446, 150), Vector2(0, 150)]), Color(INK, 0.85)))
	add_child(backing)
	var box := VBoxContainer.new()
	box.position = Vector2(540, 150)
	box.add_theme_constant_override(&"separation", 8)
	add_child(box)
	_cpu_spawn = PauseMenu.SlantButton.new("SPAWN CPU")
	_cpu_spawn.custom_minimum_size = Vector2(400, 54)
	_cpu_spawn.pressed.connect(func() -> void:
		if _cpu_spawned:
			cpu_remove_pressed.emit()
		else:
			cpu_spawn_pressed.emit())
	box.add_child(_cpu_spawn)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 8)
	box.add_child(gap)
	_cpu_row = DummyRow.new(&"cpu_difficulty", "DIFFICULTY", Array(CpuBrain.DIFFICULTY_NAMES))
	_cpu_row.tooltip_text = "How well the CPU fights. Changes right away.\nEasy reacts slowly and rarely defends; Hard reads you, punishes and perfect blocks."
	_cpu_row.changed.connect(func(_key: StringName, value: int) -> void: cpu_difficulty_changed.emit(value))
	box.add_child(_cpu_row)
	var note := Label.new()
	note.text = "The CPU fights for real: its knockouts end rounds."
	note.add_theme_font_size_override(&"font_size", 17)
	note.add_theme_color_override(&"font_outline_color", INK)
	note.add_theme_constant_override(&"outline_size", 4)
	note.modulate = Color(1, 1, 1, 0.7)
	box.add_child(note)


func set_cpu_spawned(spawned: bool) -> void:
	_cpu_spawned = spawned
	_cpu_spawn.label_text = "REMOVE CPU" if spawned else "SPAWN CPU"
	_cpu_spawn.tooltip_text = "Takes the CPU out of the arena." if spawned else "Adds a CPU opponent that fights you for real."
	_cpu_spawn.queue_redraw()


func set_cpu_difficulty(level: int) -> void:
	_cpu_row.index = clampi(level, 0, _cpu_row.values.size() - 1)
	_cpu_row.queue_redraw()


## Shows the current values (indices into each row's list).
func set_values(values: Dictionary) -> void:
	for r: DummyRow in _rows:
		r.index = int(values.get(r.key, 0))
		r.queue_redraw()


## Shows whether the hit spot view is on.
func set_hit_spots(on: bool) -> void:
	_spots_row.index = 1 if on else 0
	_spots_row.queue_redraw()


## Fills the character row with `ids` (shown by display name) and selects `current`.
func set_characters(ids: PackedStringArray, current: String) -> void:
	_char_ids = ids
	var names := PackedStringArray()
	for id: String in ids:
		names.append(CharacterModel.display_name_of(id))
	_char_row.values = names if not names.is_empty() else PackedStringArray(["Default"])
	_char_row.index = maxi(0, ids.find(current))
	_char_row.queue_redraw()


func set_spawned(spawned: bool) -> void:
	_spawned = spawned
	_spawn.label_text = "REMOVE DUMMY" if spawned else "SPAWN DUMMY"
	_spawn.tooltip_text = "Takes the dummy out of the arena." if spawned else "Puts a training dummy in front of you."
	_spawn.queue_redraw()
	_note.text = "Changes apply right away." if spawned else "Settings apply as soon as it spawns."


## Only the host spawns dummies; a client sees the page greyed with a note.
func set_host(is_host: bool) -> void:
	_spawn.disabled = not is_host
	_cpu_spawn.disabled = not is_host
	for r: DummyRow in _rows + [_char_row, _cpu_row]:
		r.disabled = not is_host
		r.modulate.a = 1.0 if is_host else 0.5
	if not is_host:
		_note.text = "Only the host can spawn a dummy."


func focus_first() -> void:
	_spawn.grab_focus()


## A compact cycler row: caption on the left, ◀ value ▶ on the right.
class DummyRow extends Button:
	signal changed(key: StringName, value: int)

	var key: StringName
	var caption: String
	var values: PackedStringArray
	var index: int = 0

	func _init(key_: StringName, caption_: String, values_: Array) -> void:
		key = key_
		caption = caption_
		values = PackedStringArray(values_)
		custom_minimum_size = ROW_SIZE
		focus_mode = Control.FOCUS_ALL
		flat = true
		for s: StringName in [&"normal", &"hover", &"pressed", &"focus", &"hover_pressed"]:
			add_theme_stylebox_override(s, StyleBoxEmpty.new())
		mouse_entered.connect(grab_focus)
		focus_entered.connect(queue_redraw)
		focus_exited.connect(queue_redraw)
		pressed.connect(func() -> void: _step(1))

	func _gui_input(event: InputEvent) -> void:
		if event.is_action_pressed(&"ui_left"):
			_step(-1)
			accept_event()
		elif event.is_action_pressed(&"ui_right"):
			_step(1)
			accept_event()
		elif event is InputEventMouseButton and event.pressed \
				and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT \
				and (event as InputEventMouseButton).position.x < size.x * 0.55:
			_step(-1)
			accept_event()

	func _step(dir: int) -> void:
		index = posmod(index + dir, values.size())
		queue_redraw()
		changed.emit(key, index)

	func _draw() -> void:
		var on: bool = has_focus()
		var w: float = size.x
		var h: float = size.y
		var lean: float = h * 0.27
		var dx: float = 12.0 if on else 0.0
		var split: float = 150.0
		var shape := PackedVector2Array([Vector2(dx + lean, 0), Vector2(dx + w + lean, 0), Vector2(dx + w - lean, h), Vector2(dx - lean, h)])
		if on:
			var shadow := PackedVector2Array()
			for p: Vector2 in shape:
				shadow.append(p + Vector2(6, 6))
			draw_colored_polygon(shadow, Color(0, 0, 0, 0.55))
		draw_colored_polygon(shape, PINK if on else Color(INK, 0.95))
		# Caption tab: a darker slab on the left third.
		var tab := PackedVector2Array([Vector2(dx + lean, 0), Vector2(dx + split + lean, 0), Vector2(dx + split - lean, h), Vector2(dx - lean, h)])
		draw_colored_polygon(tab, Color(INK, 0.9) if on else Color(PAPER, 0.08))
		var outline := shape.duplicate()
		outline.append(shape[0])
		draw_polyline(outline, INK if on else Color(PAPER, 0.85), 2.5)
		var font: Font = get_theme_default_font()
		var fg: Color = INK if on else PAPER
		var base: float = h * 0.5 + 7
		draw_string(font, Vector2(dx + 8, base - 1), caption, HORIZONTAL_ALIGNMENT_CENTER, split - 8, 16, Color(PAPER, 0.95) if on else Color(PAPER, 0.6))
		draw_string(font, Vector2(dx + split + 10, base + 1), "◀", HORIZONTAL_ALIGNMENT_LEFT, -1, 20, fg)
		draw_string(font, Vector2(dx + w - 30, base + 1), "▶", HORIZONTAL_ALIGNMENT_LEFT, -1, 20, fg)
		draw_string(font, Vector2(dx + split + 34, base + 1), values[index], HORIZONTAL_ALIGNMENT_CENTER, w - split - 68, 22, fg)
