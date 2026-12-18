class_name MenuSettings
extends RefCounted
## Remembers the menu's name and last join address between launches (user://menu.cfg).
## Versioned like every other saved format.

const PATH: String = "user://menu.cfg"
const FORMAT_VERSION: int = 1
const SECTION: String = "menu"

var player_name: String = ""
var last_address: String = ""
## Character model id picked on the menu ("" = the default for your side).
var character: String = ""
## Build version (version.txt) whose "What's new" the player has already seen.
var last_seen_version: String = ""
## Difficulty last picked for Vs CPU (CpuBrain.Difficulty).
var cpu_difficulty: int = 1
## False when there was no saved menu file yet (a brand new player).
var existed: bool = false


static func load_from(path: String = PATH) -> MenuSettings:
	var s := MenuSettings.new()
	var cfg := ConfigFile.new()
	if cfg.load(path) != OK:
		return s
	s.existed = true
	if int(cfg.get_value(SECTION, "version", 0)) != FORMAT_VERSION:
		return s
	s.player_name = str(cfg.get_value(SECTION, "name", ""))
	s.last_address = str(cfg.get_value(SECTION, "last_address", ""))
	s.character = NetCodec.sanitize_model_id(str(cfg.get_value(SECTION, "character", "")))
	s.last_seen_version = str(cfg.get_value(SECTION, "last_seen_version", ""))
	s.cpu_difficulty = int(cfg.get_value(SECTION, "cpu_difficulty", 1))
	return s


func save_to(path: String = PATH) -> Error:
	var cfg := ConfigFile.new()
	cfg.set_value(SECTION, "version", FORMAT_VERSION)
	cfg.set_value(SECTION, "name", player_name)
	cfg.set_value(SECTION, "last_address", last_address)
	cfg.set_value(SECTION, "character", character)
	cfg.set_value(SECTION, "last_seen_version", last_seen_version)
	cfg.set_value(SECTION, "cpu_difficulty", cpu_difficulty)
	return cfg.save(path)
