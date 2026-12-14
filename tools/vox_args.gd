extends RefCounted
## Command-line options shared by glb_to_vox.gd and compare_vox.gd.
## Returns {"input", "out", "id", "opts", "verbose", "help", "error"}.

static func parse(args: PackedStringArray) -> Dictionary:
	var r: Dictionary = {"input": "", "out": "", "id": "", "opts": {}, "verbose": false, "help": false, "error": ""}
	var opts: Dictionary = r["opts"]
	var i: int = 0
	while i < args.size():
		var a: String = args[i]
		var v: String = args[i + 1] if i + 1 < args.size() else ""
		var takes_value: bool = true
		match a:
			"--id": r["id"] = v
			"--out": r["out"] = v.replace("\\", "/")
			"--height": opts["height"] = int(v)
			"--palette": opts["palette"] = v
			"--colors", "--colours": opts["colors"] = int(v)
			"--arms-down": opts["arms_down"] = float(v)
			"--flatten": opts["flatten"] = int(v)
			"--smooth": opts["smooth"] = int(v)
			"--yaw": opts["yaw"] = float(v)
			"--detail": opts["detail"] = float(v)
			"--only": opts["only"] = v
			"--despeckle": opts["despeckle"] = int(v)
			"--metres", "--meters": opts["metres"] = float(v)
			_:
				takes_value = false
				match a:
					"--verbose": r["verbose"] = true
					"--hollow": opts["fill"] = false
					"--trim": opts["trim"] = true
					"--no-project": opts["project"] = false
					"--keep-shading": opts["shades"] = false
					"--no-fine-head": opts["fine_head"] = false
					"--prop": opts["prop"] = true
					"--no-parts": opts["parts"] = false
					"--allow-glow": opts["allow_glow"] = true
					"-h", "--help": r["help"] = true
					_:
						if a.begins_with("--"):
							r["error"] = "Unknown option %s" % a
							return r
						r["input"] = a.replace("\\", "/")
		if takes_value:
			if v == "":
				r["error"] = "%s needs a value" % a
				return r
			i += 1
		i += 1
	return r
