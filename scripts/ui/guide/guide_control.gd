class_name GuideControl
extends Resource
## One row of the Guide's Controls tab. The keys and buttons come from the Input Map, so
## a rebind shows up here without touching this file.

## Column the row sits in ("Move", "Fight", "Hamon & more"...).
@export var group: String = "Fight"
@export var label: String = ""
## Input actions this row shows. Several actions that share one stick (move_forward,
## move_left...) collapse into a single stick glyph on a controller.
@export var actions: PackedStringArray = PackedStringArray()
## "hold", "tap", "mash" or empty: a short word drawn before the glyph.
@export var verb: String = ""
## Shown for keyboard when the actions have no key or mouse binding (camera look = "Mouse").
@export var keyboard_fallback: String = ""
## Hover tip with the detail that the short label leaves out.
@export_multiline var hint: String = ""
## Empty for everyone, otherwise the move/Stand id that unlocks it (see GuideEntry.requires).
@export var requires: StringName = &""
