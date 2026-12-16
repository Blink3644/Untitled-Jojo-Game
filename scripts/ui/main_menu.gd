extends Control
## Host or join from a name and an IP.
## Command line (after "--"): --host, --join=IP, --name=NAME, --sim-latency=MS, --bot

@onready var _name_edit: LineEdit = %NameEdit
@onready var _address_edit: LineEdit = %AddressEdit
@onready var _host_button: Button = %HostButton
@onready var _join_button: Button = %JoinButton
@onready var _status_label: Label = %StatusLabel
@onready var _host_ip_label: Label = %HostIpLabel
@onready var _copy_ip_button: Button = %CopyIpButton
@onready var _character_pick: OptionButton = %CharacterPick

var _settings: MenuSettings
## The address friends should type to join this machine, or "" if none was found.
var _share_ip: String = ""
## Command-line --host/--join runs (tests, bots) don't overwrite the remembered name and address.
var _auto_started: bool = false
## Player-facing changelog shipped next to the exe (newest first); empty in the editor.
var _changelog: Array[Dictionary] = []
var _whats_new_link: WhatsNewPanel.Link


func _ready() -> void:
	# A crash watcher or crash popup (see CrashReporter) has no menu, updates or auto-start.
	if not CrashReporter.helper_mode.is_empty():
		hide()
		return
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_settings = MenuSettings.load_from()
	# A --name on the command line wins over the remembered name.
	var named_on_cmdline: bool = NetCodec.parse_user_args(OS.get_cmdline_user_args()).has("name")
	_name_edit.text = _settings.player_name if not _settings.player_name.is_empty() and not named_on_cmdline else Lobby.local_name
	_address_edit.text = _settings.last_address
	_fill_characters()
	_show_share_ip()
	_copy_ip_button.pressed.connect(_on_copy_ip_pressed)
	_address_edit.text_submitted.connect(func(_t: String) -> void:
		if not _join_button.disabled:
			_on_join_pressed())
	_status_label.text = Lobby.last_message
	_add_whats_new_link()
	_host_button.pressed.connect(_on_host_pressed)
	_join_button.pressed.connect(_on_join_pressed)
	Lobby.join_failed.connect(_on_join_failed)
	CrashReporter.report_sent.connect(_on_crash_report_sent)
	if not Lobby.auto_start_pending_has_args():
		# The crash question comes first: updating restarts the game, which would lose the report.
		if CrashReporter.has_pending_report():
			_ask_to_send_crash_report.call_deferred()
		else:
			_start_update_check()
	if Lobby.auto_start_pending:
		Lobby.auto_start_pending = false
		var args: Dictionary[String, String] = NetCodec.parse_user_args(OS.get_cmdline_user_args())
		_auto_started = args.has("host") or args.has("join")
		if args.has("host"):
			_on_host_pressed.call_deferred()
		elif args.has("join"):
			_address_edit.text = args["join"] if not args["join"].is_empty() else "127.0.0.1"
			_on_join_pressed.call_deferred()


## Lists every model this PC has, by display name. The first entry keeps the default
## model for your side. A --character on the command line wins over the remembered pick.
func _fill_characters() -> void:
	_character_pick.clear()
	_character_pick.add_item("Default")
	_character_pick.set_item_metadata(0, "")
	var wanted: String = _settings.character
	if NetCodec.parse_user_args(OS.get_cmdline_user_args()).has("character"):
		wanted = Lobby.local_character
	var ids: PackedStringArray = CharacterModel.list_models()
	# A pick this PC doesn't have still goes to the host: the other side may have it.
	if not wanted.is_empty() and not ids.has(wanted):
		ids.append(wanted)
	ids.sort()
	for id: String in ids:
		_character_pick.add_item(CharacterModel.display_name_of(id))
		var index: int = _character_pick.item_count - 1
		_character_pick.set_item_metadata(index, id)
		if id == wanted:
			_character_pick.select(index)
	_apply_character()
	_character_pick.item_selected.connect(func(_i: int) -> void: _apply_character())


func _apply_character() -> void:
	Lobby.local_character = str(_character_pick.get_selected_metadata())


func _on_host_pressed() -> void:
	_remember()
	var err: Error = Lobby.host_game(_name_edit.text)
	if err != OK:
		_status_label.text = "Couldn't host on port %d (%s). Is another copy already hosting?" % [Lobby.DEFAULT_PORT, error_string(err)]


func _on_join_pressed() -> void:
	var address: String = _address_edit.text.strip_edges()
	if address.is_empty():
		_status_label.text = "Enter your friend's IP address (they see it on their menu)."
		return
	_remember()
	var err: Error = Lobby.join_game(_name_edit.text, address)
	if err != OK:
		_status_label.text = "Couldn't start joining (%s)." % error_string(err)
		return
	_set_buttons_enabled(false)
	_status_label.text = "Connecting to %s..." % address


func _on_join_failed(reason: String) -> void:
	_set_buttons_enabled(true)
	_status_label.text = reason


func _set_buttons_enabled(enabled: bool) -> void:
	_host_button.disabled = not enabled
	_join_button.disabled = not enabled


func _notification(what: int) -> void:
	# Tailscale may be started after the game: re-check when the window regains focus.
	if what == NOTIFICATION_APPLICATION_FOCUS_IN and is_node_ready():
		_show_share_ip()


func _show_share_ip() -> void:
	var addresses: PackedStringArray = IP.get_local_addresses()
	var tailscale: String = LocalAddresses.tailscale_ip(addresses)
	var lan: String = LocalAddresses.lan_ip(addresses)
	if not tailscale.is_empty():
		_share_ip = tailscale
		_host_ip_label.text = "Hosting? Friends join you at: %s" % tailscale
	elif not lan.is_empty():
		_share_ip = lan
		_host_ip_label.text = "Tailscale isn't running. Friends on your Wi-Fi can join at: %s" % lan
	else:
		_share_ip = ""
		_host_ip_label.text = "Tailscale isn't running, so friends can't reach you yet."
	_copy_ip_button.visible = not _share_ip.is_empty()


func _on_copy_ip_pressed() -> void:
	DisplayServer.clipboard_set(_share_ip)
	_status_label.text = "Copied %s. Send it to your friend, then press Host." % _share_ip


func _remember() -> void:
	if _auto_started:
		return
	_settings.player_name = NetCodec.sanitize_name(_name_edit.text)
	_settings.last_address = _address_edit.text.strip_edges()
	_settings.character = Lobby.local_character
	_settings.save_to()


func _ask_to_send_crash_report() -> void:
	var dialog := ConfirmationDialog.new()
	dialog.title = "The game crashed last time"
	dialog.dialog_text = "Send the crash report so it can be fixed?\nIt includes the game's log file, which can show folder names from this PC."
	dialog.ok_button_text = "Send"
	dialog.cancel_button_text = "Don't send"
	dialog.dialog_autowrap = true
	dialog.min_size = Vector2i(420, 0)
	add_child(dialog)
	dialog.confirmed.connect(func() -> void:
		_status_label.text = "Sending crash report..."
		CrashReporter.send_report(NetCodec.sanitize_name(_name_edit.text)))
	dialog.canceled.connect(func() -> void:
		CrashReporter.dismiss_report()
		_start_update_check())
	dialog.popup_centered()


func _on_crash_report_sent(_ok: bool, message: String) -> void:
	_status_label.text = message
	_start_update_check()


func _start_update_check() -> void:
	if Updater.is_done() or Updater.busy:
		return
	if not Updater.status_changed.is_connected(_on_update_status):
		Updater.status_changed.connect(_on_update_status)
		Updater.finished.connect(_on_update_finished)
	_set_buttons_enabled(false)
	Updater.check_and_update()


func _on_update_status(text: String) -> void:
	_status_label.text = text


func _on_update_finished() -> void:
	_set_buttons_enabled(true)
	# Deferred: with no update to install this fires inside _ready, before --host/--join is known.
	_show_whats_new_after_update.call_deferred()


## "Update 8 · What's new" in the bottom-right corner, when this build has a changelog.
func _add_whats_new_link() -> void:
	_changelog = Changelog.load_entries()
	if _changelog.is_empty():
		return
	_whats_new_link = WhatsNewPanel.Link.new(WhatsNewPanel.current_title(_changelog))
	_whats_new_link.tooltip_text = CrashReporter.build_version()
	_whats_new_link.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_MINSIZE, 18)
	_whats_new_link.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_whats_new_link.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_whats_new_link.pressed.connect(func() -> void:
		_open_whats_new(_changelog, "You're on %s." % WhatsNewPanel.current_title(_changelog)))
	add_child(_whats_new_link)


## The first launch of a new release shows what changed since the version the player last
## saw. Brand new players and local builds skip it (the link is still there).
func _show_whats_new_after_update() -> void:
	var version: String = CrashReporter.build_version()
	if _auto_started or _changelog.is_empty() or not version.begins_with(Updater.TAG_PREFIX) or _settings.last_seen_version == version:
		return
	var last_seen: String = _settings.last_seen_version
	var first_run: bool = not _settings.existed
	_settings.last_seen_version = version
	_settings.save_to()
	if first_run:
		return
	var unseen: Array[Dictionary] = Changelog.unseen(_changelog, last_seen)
	if unseen.is_empty():
		return
	var subtitle: String = "You're on %s." % WhatsNewPanel.current_title(_changelog)
	if unseen.size() > 1:
		subtitle = "You're on %s. Here's everything since %s." % [WhatsNewPanel.current_title(_changelog), _title_of(last_seen)]
	_open_whats_new(unseen, subtitle)


func _title_of(version: String) -> String:
	for e: Dictionary in _changelog:
		if str(e.get("version", "")) == version:
			return str(e.get("title", ""))
	return "your last version"


func _open_whats_new(entries: Array[Dictionary], subtitle: String) -> void:
	add_child(WhatsNewPanel.Overlay.new(entries, subtitle, _host_button))
