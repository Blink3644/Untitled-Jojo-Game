class_name GuideEntry
extends Resource
## One page of the in-game Guide's Mechanics tab. Add a mechanic by dropping a new
## .tres in data/guide/mechanics/; GuideBook finds it on its own.
##
## Text fields understand two kinds of token:
##  [action]       an input action from the Input Map, drawn as the key or button bound to it
##                 for the device the player is using ("Hold [guard]").
##  {expression}   a value read from CombatTuning, so the guide never goes stale when numbers
##                 are tuned: {perfect_block_frames}, {heavy.damage}, {max_hamon - hamon_special_cost}.
##                 Add |s to show frames as seconds: {perfect_block_frames|s} -> "0.15 s".

## Unique id. Other systems (a future move list or loadout) point at entries by it.
@export var id: StringName
## Heading in the list the entry sits under, e.g. "Basics", "Defense", "Hamon", later a Stand's name.
@export var section: String = "Basics"
## Sort order inside the section (lower first). Sections keep the order of GuideBook.SECTIONS.
@export var order: int = 0
@export var title: String = ""
## One line under the title: what it is and why you'd use it.
@export_multiline var summary: String = ""
## How to do it, one line per step. Use [action] tokens for inputs.
@export var steps: PackedStringArray = PackedStringArray()
## Optional timing strip: one span per line as "Label|length|style". Length is a number or
## a {tuning} expression in frames (or meter points). Styles: plain, window, gold, risk, hit.
@export var timeline: PackedStringArray = PackedStringArray()
## Caption under the strip.
@export var timeline_caption: String = ""
## True when timeline lengths are frames, so each span also shows its length in seconds.
@export var timeline_in_frames: bool = true
## Short extra advice, one per line.
@export var tips: PackedStringArray = PackedStringArray()
## Empty: everyone sees it. Otherwise the id of the move, Stand or style that unlocks it,
## so a loadout can show only what the player has equipped (GuideBook.load_entries).
@export var requires: StringName = &""
