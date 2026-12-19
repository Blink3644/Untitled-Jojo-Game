class_name ModeButton
extends Button
## A big menu button with a small hint line under its label. The hint takes the
## button's text colour when it is focused or hovered, so it stays readable on yellow.

@export var hint: String = "":
	set(value):
		hint = value
		if _hint != null:
			_hint.text = value

var _hint: Label


func _ready() -> void:
	if theme_type_variation == &"":
		theme_type_variation = &"ModeButton"
	alignment = HORIZONTAL_ALIGNMENT_LEFT
	_hint = Label.new()
	_hint.name = "Hint"
	_hint.theme_type_variation = &"HintLabel"
	_hint.text = hint
	_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	_hint.offset_left = 24
	_hint.offset_top = -30
	_hint.offset_bottom = -6
	_hint.grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_child(_hint)
	for sig: Signal in [focus_entered, focus_exited, mouse_entered, mouse_exited]:
		sig.connect(_recolour)
	_recolour()


func _recolour() -> void:
	if _hint == null:
		return
	var hot: bool = not disabled and (has_focus() or is_hovered())
	if hot:
		_hint.add_theme_color_override("font_color", get_theme_color("font_focus_color"))
	else:
		_hint.remove_theme_color_override("font_color")
