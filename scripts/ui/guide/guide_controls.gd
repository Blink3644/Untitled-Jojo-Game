class_name GuideControls
extends Resource
## The Controls tab: every row, in order. Lives in data/guide/controls.tres.

## Column order, left to right. Rows whose group isn't listed go in a column after these.
@export var groups: PackedStringArray = PackedStringArray(["Move", "Fight", "Hamon & more"])
@export var rows: Array[GuideControl] = []
