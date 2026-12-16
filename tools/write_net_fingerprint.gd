extends SceneTree
## Bakes the network fingerprint (NetFingerprint) into res://net_fingerprint.txt so the
## exported build carries it: exported scripts are binary tokens and can't be hashed at
## run time. The build scripts run this right before exporting; the file is gitignored.
##
## godot --headless --path . --script res://tools/write_net_fingerprint.gd

const Fingerprint := preload("res://scripts/net/net_fingerprint.gd")


func _initialize() -> void:
	var value: String = Fingerprint.compute()
	var f := FileAccess.open(Fingerprint.BAKED_PATH, FileAccess.WRITE)
	if f == null:
		printerr("write_net_fingerprint: can't write %s" % Fingerprint.BAKED_PATH)
		quit(1)
		return
	f.store_string(value + "\n")
	f.close()
	print("Network fingerprint: %s" % value)
	quit(0)
