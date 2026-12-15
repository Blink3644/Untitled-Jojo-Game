class_name HitFx
extends RefCounted
## Hit impact effects: a small spark burst where the blow lands, thrown along it, and a
## punch sound. Sounds come from assets/audio/ when Elijah adds them (hit_light.wav,
## hit_heavy.wav, block.wav); until then a placeholder thump is made in code.

enum Kind { LIGHT, HEAVY, BLOCK }

const AUDIO_FILES: Dictionary = {
	Kind.LIGHT: "res://assets/audio/hit_light.wav",
	Kind.HEAVY: "res://assets/audio/hit_heavy.wav",
	Kind.BLOCK: "res://assets/audio/block.wav",
}
const MIX_RATE: int = 22050

static var _sounds: Dictionary = {}


const TUNING_PATH: String = "res://data/fx/hit_fx_default.tres"
static var _tuning: HitFxTuning = null


static func tuning() -> HitFxTuning:
	if _tuning == null:
		_tuning = load(TUNING_PATH) as HitFxTuning
		if _tuning == null:
			_tuning = HitFxTuning.new()
	return _tuning


## A small spark and sound at `pos`, parented to `parent` (the arena). `dir` is the way
## the blow travels (attacker to target); sparks fly out along it, past the victim.
## Nothing here covers the fighters: the core is small and depth tested.
static func impact(parent: Node3D, pos: Vector3, kind: Kind, dir: Vector3 = Vector3.ZERO) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var t: HitFxTuning = tuning()
	var heavy: bool = kind == Kind.HEAVY
	var color: Color = Color(0.55, 0.8, 1.0) if kind == Kind.BLOCK else Color(1.0, 0.92, 0.6)
	# The core: a small unshaded ball that pops and fades in a few frames.
	var core := MeshInstance3D.new()
	var ball := SphereMesh.new()
	ball.radius = 0.5
	ball.height = 1.0
	ball.radial_segments = 10
	ball.rings = 5
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(1, 1, 1, 0.9)
	ball.material = mat
	core.mesh = ball
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	core.position = pos
	core.scale = Vector3.ONE * 0.05
	parent.add_child(core)
	var size: float = t.core_size_heavy if heavy else t.core_size
	var tween := core.create_tween()
	tween.set_parallel()
	tween.tween_property(core, "scale", Vector3.ONE * size, t.core_time * 0.5).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	tween.tween_property(mat, "albedo_color", Color(color.r, color.g, color.b, 0.0), t.core_time)
	tween.chain().tween_callback(core.queue_free)
	# Sparks thrown out along the blow.
	var flat := Vector3(dir.x, 0.0, dir.z)
	var forward: Vector3 = flat.normalized() if flat.length_squared() > 0.0001 else Vector3.UP
	var sparks := CPUParticles3D.new()
	var spark_mesh := BoxMesh.new()
	spark_mesh.size = Vector3(0.025, 0.025, t.spark_length)
	var spark_mat := StandardMaterial3D.new()
	spark_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	spark_mat.albedo_color = color
	spark_mesh.material = spark_mat
	sparks.mesh = spark_mesh
	sparks.one_shot = true
	sparks.explosiveness = 1.0
	sparks.amount = t.sparks_heavy if heavy else t.sparks
	sparks.lifetime = t.spark_life
	sparks.direction = (forward + Vector3.UP * 0.25).normalized()
	sparks.spread = t.spark_spread
	sparks.gravity = Vector3(0, -6, 0)
	sparks.initial_velocity_min = (t.spark_speed_heavy if heavy else t.spark_speed) * 0.5
	sparks.initial_velocity_max = t.spark_speed_heavy if heavy else t.spark_speed
	sparks.particle_flag_align_y = true
	sparks.position = pos
	parent.add_child(sparks)
	sparks.emitting = true
	parent.get_tree().create_timer(0.6).timeout.connect(sparks.queue_free)
	play_sound(parent, pos, kind)


static func play_sound(parent: Node3D, pos: Vector3, kind: Kind) -> void:
	var player := AudioStreamPlayer3D.new()
	player.stream = _sound(kind)
	player.position = pos
	player.unit_size = 8.0
	player.pitch_scale = randf_range(0.92, 1.08)
	parent.add_child(player)
	player.play()
	player.finished.connect(player.queue_free)


static func _sound(kind: Kind) -> AudioStream:
	if _sounds.has(kind):
		return _sounds[kind]
	var stream: AudioStream = null
	var path: String = AUDIO_FILES[kind]
	if ResourceLoader.exists(path):
		stream = load(path) as AudioStream
	if stream == null:
		stream = _thump(kind)
	_sounds[kind] = stream
	return stream


## Placeholder punch: a low sine thump under a short burst of filtered noise.
static func _thump(kind: Kind) -> AudioStreamWAV:
	var length: float = 0.22 if kind == Kind.HEAVY else 0.12
	var base_hz: float = 70.0 if kind == Kind.HEAVY else 120.0
	var noise_amount: float = 0.25 if kind == Kind.BLOCK else 0.6
	var n: int = int(length * MIX_RATE)
	var data := PackedByteArray()
	data.resize(n * 2)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7 + int(kind)
	var low: float = 0.0
	for i: int in n:
		var t: float = float(i) / MIX_RATE
		var env: float = exp(-t * (18.0 if kind == Kind.HEAVY else 30.0))
		var hz: float = base_hz * (1.0 + 2.0 * exp(-t * 40.0))
		var tone: float = sin(TAU * hz * t)
		low = lerpf(low, rng.randf_range(-1.0, 1.0), 0.35)
		var crack: float = low * exp(-t * 80.0)
		if kind == Kind.BLOCK:
			tone = sin(TAU * 900.0 * t) * 0.5 + tone * 0.3
		var v: float = clampf((tone * 0.8 + crack * noise_amount * 2.0) * env, -1.0, 1.0)
		data.encode_s16(i * 2, int(v * 30000.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = MIX_RATE
	wav.stereo = false
	wav.data = data
	return wav
