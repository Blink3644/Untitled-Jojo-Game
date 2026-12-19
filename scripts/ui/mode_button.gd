class_name ModeButton
extends Button
## A big menu button with a small hint line under its label. Focused (keyboard or
## controller) it shows the theme's "selected" box, like hover does for the mouse;
## disabled it never does. The hint takes the button's text colour while selected.

@export var hint: String = "":
	set(value):
		hint = value
		if _hint != null:
			_hint.text = value

var _hint: Label
## Last state _restyle applied, so the overrides only change when it does.
var _was_hot: int = -1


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
	_restyle()


## Polled: Button has no signal for `disabled` changing, and the menu disables
## buttons while they keep focus (joining, update check).
func _process(_delta: float) -> void:
	_restyle()


func _restyle() -> void:
	if _hint == null:
		return
	var focused: bool = not disabled and has_focus()
	var hot: int = (1 if focused else 0) + (2 if not disabled and is_hovered() else 0)
	if hot == _was_hot:
		return
	_was_hot = hot
	if focused:
		var selected: StyleBox = get_theme_stylebox("selected")
		add_theme_stylebox_override("normal", selected)
		add_theme_stylebox_override("hover", selected)
		add_theme_color_override("font_color", get_theme_color("font_focus_color"))
	else:
		remove_theme_stylebox_override("normal")
		remove_theme_stylebox_override("hover")
		remove_theme_color_override("font_color")
	if hot != 0:
		_hint.add_theme_color_override("font_color", get_theme_color("font_focus_color"))
	else:
		_hint.remove_theme_color_override("font_color")
