extends Control
## Host or join from a name and an IP.
## Play opens Host / Join / Test range / Vs CPU.
## Command line (after "--"): --host, --join=IP, --name=NAME, --sim-latency=MS, --bot, --range, --cpu=N

## Colours, fonts and sizes of the menu (data/ui/menu_style.tres).
@export var style: MenuStyle

@onready var _name_edit: LineEdit = %NameEdit
@onready var _address_edit: LineEdit = %AddressEdit
@onready var _host_button: Button = %HostButton
@onready var _cpu_button: Button = %CpuButton
@onready var _cpu_difficulty: OptionButton = %CpuDifficulty
@onready var _play_button: Button = %PlayButton
@onready var _play_box: VBoxContainer = %PlayBox
@onready var _range_button: Button = %RangeButton
@onready var _back_button: Button = %BackButton
@onready var _join_button: Button = %JoinButton
@onready var _status_label: Label = %StatusLabel
@onready var _host_ip_label: Label = %HostIpLabel
@onready var _copy_ip_button: Button = %CopyIpButton
@onready var _character_pick: OptionButton = %CharacterPick
@onready var _subtitle: Label = %Subtitle
@onready var _preview: MenuCharacterPreview = $Preview

var _settings: MenuSettings
## The address friends should type to join this machine, or "" if none was found.
var _share_ip: String = ""
## Command-line --host/--join runs (tests, bots) don't overwrite the remembered name and address.
var _auto_started: bool = false
## Player-facing changelog shipped next to the exe (newest first); empty in the editor.
var _changelog: Array[Dictionary] = []
var _corner: VersionPanel.CornerLinks
var _versions: VersionPanel.Overlay


func _ready() -> void:
	# A crash watcher or crash popup (see CrashReporter) has no menu, updates or auto-start.
	if not CrashReporter.helper_mode.is_empty():
		hide()
		return
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if style != null:
		theme = MangaTheme.build(style)
	_scale_to_window()
	get_window().size_changed.connect(_scale_to_window)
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
	_add_corner()
	if not Lobby.pending_mismatch.is_empty():
		_offer_switch_and_join.call_deferred(Lobby.pending_mismatch)
		Lobby.pending_mismatch = {}
	_host_button.pressed.connect(_on_host_pressed)
	for level_name: String in CpuBrain.DIFFICULTY_NAMES:
		_cpu_difficulty.add_item(level_name)
	_cpu_difficulty.select(clampi(_settings.cpu_difficulty, 0, CpuBrain.DIFFICULTY_NAMES.size() - 1))
	_cpu_button.pressed.connect(_on_cpu_pressed)
	_range_button.pressed.connect(_on_range_pressed)
	_play_button.pressed.connect(_show_play_box.bind(true))
	_back_button.pressed.connect(_show_play_box.bind(false))
	# Start on Play so a controller works straight away and the selected look shows.
	_play_button.grab_focus.call_deferred()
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
		_auto_started = args.has("host") or args.has("join") or args.has("range")
		if args.has("host") or args.has("range"):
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
	_preview.show_character(Lobby.local_character)


func _on_host_pressed() -> void:
	_remember()
	var err: Error = Lobby.host_game(_name_edit.text)
	if err != OK:
		_status_label.text = "Couldn't host on port %d (%s). Is another copy already hosting?" % [Lobby.DEFAULT_PORT, error_string(err)]


## Vs CPU: hosts as usual, and the arena starts with a CPU opponent in it.
func _on_cpu_pressed() -> void:
	_settings.cpu_difficulty = _cpu_difficulty.selected
	Lobby.start_cpu = _cpu_difficulty.selected
	_on_host_pressed()
	if not Lobby.is_online():
		Lobby.start_cpu = -1


## Test range: hosts as usual, and the arena starts with a training dummy in it.
func _on_range_pressed() -> void:
	Lobby.start_dummy = true
	_on_host_pressed()
	if not Lobby.is_online():
		Lobby.start_dummy = false


## Play opens the mode list (Host, Join, Test range, Vs CPU); Back returns to the main menu.
func _show_play_box(show_modes: bool) -> void:
	_play_box.visible = show_modes
	_play_button.visible = not show_modes
	_subtitle.visible = show_modes
	(_host_button if show_modes else _play_button).grab_focus()


## The menu is laid out at 720 p; bigger windows scale it up so text keeps its size
## on screen. The game's own scale comes back when the menu closes.
var _window_scale_before: float = 1.0


func _scale_to_window() -> void:
	var window: Window = get_window()
	if window == null or window.size.y <= 0:
		return
	if not window.has_meta(&"menu_scaled"):
		_window_scale_before = window.content_scale_factor
		window.set_meta(&"menu_scaled", true)
	window.content_scale_factor = maxf(float(window.size.y) / 720.0, 1.0)


func _exit_tree() -> void:
	var window: Window = get_window()
	if window != null and window.has_meta(&"menu_scaled"):
		window.content_scale_factor = _window_scale_before
		window.remove_meta(&"menu_scaled")


## Esc (or a controller's B) on the Play screen goes back, like the Back button.
func _unhandled_input(event: InputEvent) -> void:
	if _play_box.visible and event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_show_play_box(false)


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
	_cpu_button.disabled = not enabled
	_range_button.disabled = not enabled
	_play_button.disabled = not enabled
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


## "Update 8 · Guide · Versions · What's new" in the bottom-right corner, plus the amber tag on a test build.
func _add_corner() -> void:
	_changelog = Changelog.load_entries()
	var title: String = WhatsNewPanel.current_title(_changelog)
	var on_test: bool = not Updater.channel_of(CrashReporter.build_version()).is_empty()
	_corner = VersionPanel.CornerLinks.new(title, on_test, Updater.can_update(), not _changelog.is_empty(), true)
	if _corner.get_child_count() == 0:
		_corner.queue_free()
		_corner = null
	else:
		_corner.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 34)
		_corner.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		_corner.grow_vertical = Control.GROW_DIRECTION_END
		_corner.versions_pressed.connect(_open_versions)
		_corner.guide_pressed.connect(func() -> void: add_child(GuidePanel.Overlay.new()))
		_corner.whats_new_pressed.connect(func() -> void:
			_open_whats_new(_changelog, "You're on %s." % title))
		add_child(_corner)
	if on_test:
		var banner := VersionPanel.TestBanner.new(title)
		banner.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 18)
		banner.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		add_child(banner)


## The Versions card: lists the main release and test builds; Play switches and restarts.
func _open_versions() -> void:
	if _versions != null or Updater.busy:
		return
	_versions = VersionPanel.Overlay.new([], "Checking for versions...", "", _host_button)
	_versions.dismissed.connect(func() -> void: _versions = null)
	_versions.card.switch_requested.connect(_switch_from_card)
	add_child(_versions)
	# Show what we have at once, then always ask GitHub again: a game left open on the menu
	# would otherwise never see a test build published after it started.
	if not Updater.releases.is_empty():
		_fill_versions("")
	if not await Updater.fetch_releases() and Updater.releases.is_empty():
		if _versions != null:
			_versions.card.show_versions([], "Couldn't reach GitHub. Check your internet and try again.", "")
		return
	_fill_versions("")


func _fill_versions(footer: String) -> void:
	if _versions == null:
		return
	var title: String = WhatsNewPanel.current_title(_changelog)
	var entries: Array[Dictionary] = Updater.version_entries(Updater.releases, CrashReporter.build_version(), title)
	_versions.card.show_versions(entries, "You're on %s." % title if not title.is_empty() else "",
		footer if not footer.is_empty() else "Switching downloads that version and restarts the game.")


func _switch_from_card(tag: String) -> void:
	var on_progress := func(done: int, total: int) -> void:
		if _versions != null:
			_versions.card.set_progress(tag, done / 1_000_000.0, total / 1_000_000.0)
	Updater.progress.connect(on_progress)
	_versions.card.set_progress(tag, 0.0, 0.0, "Starting...")
	var err: String = await Updater.switch_to(tag)
	Updater.progress.disconnect(on_progress)
	_fill_versions(err)


## A host refused us for running another version: offer to switch to theirs and rejoin.
func _offer_switch_and_join(info: Dictionary) -> void:
	if not Updater.can_update():
		return
	var size_mb: int = 0
	for e: Dictionary in Updater.version_entries(Updater.releases, "", ""):
		if e.tag == info.tag:
			size_mb = int(e.size_mb)
	var prompt := VersionPanel.MismatchPrompt.new(str(info.player), str(info.title),
		WhatsNewPanel.current_title(_changelog), size_mb, not Updater.channel_of(str(info.tag)).is_empty())
	add_child(prompt)
	prompt.switch_pressed.connect(func() -> void:
		var on_progress := func(done: int, total: int) -> void:
			prompt.set_busy("Downloading %d / %d MB..." % [done / 1_000_000, total / 1_000_000])
		Updater.progress.connect(on_progress)
		prompt.set_busy("Starting...")
		var err: String = await Updater.switch_to(str(info.tag), PackedStringArray(["--join=" + str(info.address), "--name=" + _name_edit.text]))
		Updater.progress.disconnect(on_progress)
		prompt.show_error(err))


## The first launch of a new release shows what changed since the version the player last
## saw. Brand new players and local builds skip it (the link is still there).
func _show_whats_new_after_update() -> void:
	var version: String = CrashReporter.build_version()
	if _auto_started or _changelog.is_empty() or not Updater.is_release_tag(version) or _settings.last_seen_version == version:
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
