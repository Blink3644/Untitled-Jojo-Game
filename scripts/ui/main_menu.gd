extends Control
## Host or join from a name and an IP.
## Command line (after "--"): --host, --join=IP, --name=NAME, --sim-latency=MS, --bot

@onready var _name_edit: LineEdit = %NameEdit
@onready var _address_edit: LineEdit = %AddressEdit
@onready var _host_button: Button = %HostButton
@onready var _join_button: Button = %JoinButton
@onready var _status_label: Label = %StatusLabel


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_name_edit.text = Lobby.local_name
	_status_label.text = Lobby.last_message
	_host_button.pressed.connect(_on_host_pressed)
	_join_button.pressed.connect(_on_join_pressed)
	Lobby.join_failed.connect(_on_join_failed)
	if Lobby.auto_start_pending:
		Lobby.auto_start_pending = false
		var args: Dictionary[String, String] = NetCodec.parse_user_args(OS.get_cmdline_user_args())
		if args.has("host"):
			_on_host_pressed.call_deferred()
		elif args.has("join"):
			_address_edit.text = args["join"] if not args["join"].is_empty() else "127.0.0.1"
			_on_join_pressed.call_deferred()


func _on_host_pressed() -> void:
	var err: Error = Lobby.host_game(_name_edit.text)
	if err != OK:
		_status_label.text = "Couldn't host on port %d (%s). Is another copy already hosting?" % [Lobby.DEFAULT_PORT, error_string(err)]


func _on_join_pressed() -> void:
	var address: String = _address_edit.text.strip_edges()
	if address.is_empty():
		_status_label.text = "Enter the host's IP address."
		return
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
