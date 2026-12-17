class_name GuideBook
extends RefCounted
## Loads the Guide's content from data/guide/ and fills in live numbers from CombatTuning.
##
## Content is data, not code: a mechanic is one GuideEntry .tres in MECHANICS_DIR, a control
## row is one GuideControl in CONTROLS_PATH. Entries with `requires` set only show when the
## caller says that id is unlocked (a future loadout passes the player's equipped moves).

const MECHANICS_DIR := "res://data/guide/mechanics"
const CONTROLS_PATH := "res://data/guide/controls.tres"
const TUNING: CombatTuning = preload("res://data/combat/combat_tuning.tres")
## Section order in the Mechanics list. Sections not named here follow, alphabetically.
const SECTIONS: PackedStringArray = ["Basics", "Defense", "Grabs", "Hamon"]
const FPS: float = 60.0

static var _token := RegEx.create_from_string("\\{([^}|]+)(?:\\|(s))?\\}")


## Every mechanic the player can see, sorted by section then order. `unlocked` holds the ids
## that satisfy GuideEntry.requires; entries that require nothing always show.
static func load_entries(unlocked: Array[StringName] = []) -> Array[GuideEntry]:
	var out: Array[GuideEntry] = []
	for listed: String in ResourceLoader.list_directory(MECHANICS_DIR):
		# Exported games may list converted resources under their remap name.
		var file: String = listed.trim_suffix(".remap")
		if not (file.ends_with(".tres") or file.ends_with(".res")):
			continue
		var entry := load(MECHANICS_DIR.path_join(file)) as GuideEntry
		if entry == null:
			push_warning("Guide: %s is not a GuideEntry" % file)
			continue
		if not passes(entry.requires, unlocked):
			continue
		out.append(entry)
	out.sort_custom(func(a: GuideEntry, b: GuideEntry) -> bool:
		var sa: int = section_rank(a.section)
		var sb: int = section_rank(b.section)
		if sa != sb:
			return sa < sb
		if a.section != b.section:
			return a.section < b.section
		if a.order != b.order:
			return a.order < b.order
		return a.title < b.title)
	return out


## True when an entry needing `requires` should show: it needs nothing, or it's unlocked.
static func passes(requires: StringName, unlocked: Array[StringName]) -> bool:
	return requires == &"" or unlocked.has(requires)


static func section_rank(section: String) -> int:
	var i: int = SECTIONS.find(section)
	return i if i >= 0 else SECTIONS.size()


## Controls rows grouped by column: [{"group": String, "rows": Array[GuideControl]}], left to right.
static func load_controls(unlocked: Array[StringName] = []) -> Array[Dictionary]:
	var data := load(CONTROLS_PATH) as GuideControls
	if data == null:
		push_warning("Guide: missing %s" % CONTROLS_PATH)
		return []
	var order: PackedStringArray = data.groups.duplicate()
	var by_group: Dictionary[String, Array] = {}
	for row: GuideControl in data.rows:
		if row == null or not passes(row.requires, unlocked):
			continue
		if not order.has(row.group):
			order.append(row.group)
		if not by_group.has(row.group):
			by_group[row.group] = []
		by_group[row.group].append(row)
	var out: Array[Dictionary] = []
	for g: String in order:
		if by_group.has(g):
			out.append({"group": g, "rows": by_group[g]})
	return out


## Replaces {expression} tokens with numbers from CombatTuning. "|s" shows frames as seconds.
## A token that fails to evaluate is left visible as "?" and warned about, so typos get noticed.
static func fill(text: String) -> String:
	var out: String = text
	for m: RegExMatch in _token.search_all(text):
		var value: Variant = evaluate(m.get_string(1))
		var shown: String = "?"
		if value != null:
			shown = seconds(float(value)) if m.get_string(2) == "s" else number(float(value))
		out = out.replace(m.get_string(0), shown)
	return out


## Evaluates an expression against CombatTuning ("heavy.damage", "dash_frames - 2"); null on error.
static func evaluate(expression: String) -> Variant:
	var e := Expression.new()
	if e.parse(expression.strip_edges()) != OK:
		push_warning("Guide: can't read {%s}: %s" % [expression, e.get_error_text()])
		return null
	var value: Variant = e.execute([], TUNING, false)
	if e.has_execute_failed() or not (value is int or value is float):
		push_warning("Guide: {%s} is not a number" % expression)
		return null
	return value


static func number(v: float) -> String:
	return str(int(round(v))) if is_equal_approx(v, round(v)) else String.num(v, 1)


static func seconds(frames: float) -> String:
	var s: float = frames / FPS
	return "%s s" % (String.num(s, 2) if s < 1.0 else String.num(s, 1))


## Parses GuideEntry.timeline into [{"label", "length", "style"}], lengths filled in.
static func timeline_spans(entry: GuideEntry) -> Array[Dictionary]:
	var spans: Array[Dictionary] = []
	for line: String in entry.timeline:
		var parts: PackedStringArray = line.split("|")
		if parts.size() < 2:
			continue
		var raw: String = parts[1].strip_edges()
		var length: float = 0.0
		if raw.is_valid_float():
			length = raw.to_float()
		else:
			var v: Variant = evaluate(raw.trim_prefix("{").trim_suffix("}"))
			length = float(v) if v != null else 0.0
		if length <= 0.0:
			continue
		spans.append({"label": fill(parts[0].strip_edges()), "length": length,
			"style": parts[2].strip_edges() if parts.size() > 2 else "plain"})
	return spans
