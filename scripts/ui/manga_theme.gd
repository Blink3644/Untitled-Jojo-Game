class_name MangaTheme
extends RefCounted
## Builds the menu's Theme from a MenuStyle: slanted ink-outlined buttons that turn
## yellow with a pink offset block when focused or hovered (so mouse, keyboard and
## controller all show the same "selected" look).


static func build(style: MenuStyle) -> Theme:
	var theme := Theme.new()
	theme.default_font = style.body_font
	theme.default_font_size = style.body_size

	var idle: StyleBoxFlat = _box(Color(0, 0, 0, 0), style.paper, style)
	var hot: StyleBoxFlat = _box(style.yellow, style.ink, style)
	hot.shadow_color = style.pink
	hot.shadow_size = 1
	hot.shadow_offset = style.focus_shadow
	var down: StyleBoxFlat = hot.duplicate()
	down.bg_color = style.yellow.darkened(0.15)
	down.shadow_offset = style.focus_shadow * 0.4
	var off: StyleBoxFlat = _box(Color(0, 0, 0, 0), style.muted.darkened(0.5), style)
	# Godot draws the focus box on top of every other state (disabled and pressed too),
	# so it is only a yellow outline. ModeButton swaps in the full yellow box itself.
	var ring: StyleBoxFlat = _box(Color(0, 0, 0, 0), style.yellow, style)
	ring.expand_margin_left = 4
	ring.expand_margin_right = 4
	ring.expand_margin_top = 4
	ring.expand_margin_bottom = 4
	for kind: StringName in [&"Button", &"OptionButton"]:
		theme.set_stylebox("normal", kind, idle)
		theme.set_stylebox("hover", kind, hot)
		theme.set_stylebox("focus", kind, ring)
		theme.set_stylebox("pressed", kind, down)
		theme.set_stylebox("hover_pressed", kind, down)
		theme.set_stylebox("disabled", kind, off)
		theme.set_font("font", kind, style.body_bold_font)
		theme.set_font_size("font_size", kind, style.body_size)
		theme.set_color("font_color", kind, style.paper)
		theme.set_color("font_hover_color", kind, style.ink)
		theme.set_color("font_focus_color", kind, style.ink)
		theme.set_color("font_pressed_color", kind, style.ink)
		theme.set_color("font_hover_pressed_color", kind, style.ink)
		theme.set_color("font_disabled_color", kind, style.muted.darkened(0.4))
	theme.set_font("font", &"Button", style.body_font)
	# The focus box also draws on top of the hover/normal box; the yellow box is
	# already the focus look, so normal + focus stacking stays the same colour.

	# Big mode buttons: display font, label sits at the top-left, hint goes under it.
	theme.set_type_variation(&"ModeButton", &"Button")
	theme.set_font("font", &"ModeButton", style.display_font)
	theme.set_font_size("font_size", &"ModeButton", style.button_size)
	# Room under the label for the hint line.
	for state: String in ["normal", "hover", "focus", "pressed", "hover_pressed", "disabled"]:
		var lifted: StyleBoxFlat = theme.get_stylebox(state, &"Button").duplicate()
		lifted.content_margin_top = 4
		lifted.content_margin_bottom = 30
		theme.set_stylebox(state, &"ModeButton", lifted)
		theme.set_stylebox(state, &"PlayButton", lifted)
	var hot_lifted: StyleBoxFlat = theme.get_stylebox("hover", &"ModeButton")
	for kind: StringName in [&"ModeButton", &"PlayButton"]:
		theme.set_stylebox("focus", kind, StyleBoxEmpty.new())
		# What ModeButton shows while focused (see ModeButton._restyle).
		theme.set_stylebox("selected", kind, hot_lifted)
	theme.set_type_variation(&"PlayButton", &"Button")
	theme.set_font("font", &"PlayButton", style.display_font)
	theme.set_font_size("font_size", &"PlayButton", style.play_size)
	# Quiet text-only buttons (Back, Copy, Guide).
	theme.set_type_variation(&"GhostButton", &"Button")
	var ghost: StyleBoxFlat = _box(Color(0, 0, 0, 0), Color(0, 0, 0, 0), style)
	ghost.set_border_width_all(0)
	theme.set_stylebox("normal", &"GhostButton", ghost)
	theme.set_font("font", &"GhostButton", style.display_font)
	theme.set_color("font_color", &"GhostButton", style.muted)

	theme.set_type_variation(&"TitleLabel", &"Label")
	theme.set_font("font", &"TitleLabel", style.display_font)
	theme.set_font_size("font_size", &"TitleLabel", style.title_size)
	theme.set_color("font_color", &"TitleLabel", style.paper)
	theme.set_constant("line_spacing", &"TitleLabel", style.title_line_spacing)
	theme.set_type_variation(&"SubtitleLabel", &"Label")
	theme.set_font("font", &"SubtitleLabel", style.display_font)
	theme.set_font_size("font_size", &"SubtitleLabel", style.subtitle_size)
	theme.set_color("font_color", &"SubtitleLabel", style.yellow)
	theme.set_type_variation(&"HintLabel", &"Label")
	theme.set_font_size("font_size", &"HintLabel", style.hint_size)
	theme.set_color("font_color", &"HintLabel", style.muted)
	# Labels on the white info panel.
	theme.set_type_variation(&"InkLabel", &"Label")
	theme.set_color("font_color", &"InkLabel", style.ink)
	theme.set_type_variation(&"InkTitleLabel", &"Label")
	theme.set_font("font", &"InkTitleLabel", style.display_font)
	theme.set_font_size("font_size", &"InkTitleLabel", style.subtitle_size + 8)
	theme.set_color("font_color", &"InkTitleLabel", style.ink)

	# Drop-down on the white info panel: solid ink so it shows on white.
	theme.set_type_variation(&"InkOptionButton", &"OptionButton")
	var ink_box: StyleBoxFlat = _box(style.ink, style.ink, style)
	theme.set_stylebox("normal", &"InkOptionButton", ink_box)
	# A pink "sticker" for connection notes on the info panel.
	theme.set_type_variation(&"StickerPanel", &"PanelContainer")
	var sticker: StyleBoxFlat = _box(style.pink, style.pink, style)
	sticker.skew = Vector2.ZERO
	sticker.content_margin_left = 12
	sticker.content_margin_right = 12
	theme.set_stylebox("panel", &"StickerPanel", sticker)
	theme.set_type_variation(&"StatusLabel", &"Label")
	theme.set_color("font_color", &"StatusLabel", style.pink.lightened(0.35))

	# Text fields: black slanted box with a yellow edge when focused.
	var field: StyleBoxFlat = _box(style.ink, style.paper, style)
	field.set_border_width_all(2)
	var field_focus: StyleBoxFlat = field.duplicate()
	field_focus.border_color = style.yellow
	theme.set_stylebox("normal", &"LineEdit", field)
	theme.set_stylebox("focus", &"LineEdit", field_focus)
	theme.set_stylebox("read_only", &"LineEdit", field)
	theme.set_color("font_color", &"LineEdit", style.paper)
	theme.set_color("font_placeholder_color", &"LineEdit", style.muted.darkened(0.3))
	theme.set_color("caret_color", &"LineEdit", style.yellow)
	theme.set_color("selection_color", &"LineEdit", Color(style.pink, 0.6))

	# Drop-down lists.
	var popup: StyleBoxFlat = _box(style.panel, style.paper, style)
	popup.skew = Vector2.ZERO
	theme.set_stylebox("panel", &"PopupMenu", popup)
	var popup_hot: StyleBoxFlat = _box(style.yellow, style.yellow, style)
	popup_hot.skew = Vector2.ZERO
	theme.set_stylebox("hover", &"PopupMenu", popup_hot)
	theme.set_color("font_color", &"PopupMenu", style.paper)
	theme.set_color("font_hover_color", &"PopupMenu", style.ink)
	theme.set_font("font", &"PopupMenu", style.body_bold_font)
	theme.set_font_size("font_size", &"PopupMenu", style.body_size)

	var tip: StyleBoxFlat = _box(style.paper, style.ink, style)
	tip.skew = Vector2.ZERO
	theme.set_stylebox("panel", &"TooltipPanel", tip)
	theme.set_color("font_color", &"TooltipLabel", style.ink)
	return theme


static func _box(bg: Color, border: Color, style: MenuStyle) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = bg
	box.border_color = border
	box.set_border_width_all(style.border_width)
	box.skew = Vector2(style.skew, 0)
	box.content_margin_left = 22
	box.content_margin_right = 22
	box.content_margin_top = 8
	box.content_margin_bottom = 8
	box.anti_aliasing = true
	return box
