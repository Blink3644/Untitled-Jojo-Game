class_name HitFx
extends RefCounted
## Hit impact effects: a bright flash and a burst of sparks where the blow lands, and a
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


## Flash, sparks and sound at `pos`, parented to `parent` (the arena).
static func impact(parent: Node3D, pos: Vector3, kind: Kind) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var heavy: bool = kind == Kind.HEAVY
	var color: Color = Color(0.55, 0.8, 1.0) if kind == Kind.BLOCK else Color(1.0, 0.92, 0.6)
	# The flash: an unshaded ball that pops out and fades in a few frames.
	var flash := MeshInstance3D.new()
	var ball := SphereMesh.new()
	ball.radius = 0.5
	ball.height = 1.0
	ball.radial_segments = 12
	ball.rings = 6
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.no_depth_test = true
	mat.albedo_color = Color(1, 1, 1, 0.95)
	ball.material = mat
	flash.mesh = ball
	flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	flash.position = pos
	flash.scale = Vector3.ONE * 0.15
	parent.add_child(flash)
	var size: float = 0.9 if heavy else 0.55
	var tween := flash.create_tween()
	tween.set_parallel()
	tween.tween_property(flash, "scale", Vector3.ONE * size, 0.09).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	tween.tween_property(mat, "albedo_color", Color(color.r, color.g, color.b, 0.0), 0.14)
	tween.chain().tween_callback(flash.queue_free)
	# Sparks flying out.
	var sparks := CPUParticles3D.new()
	var spark_mesh := BoxMesh.new()
	spark_mesh.size = Vector3(0.04, 0.04, 0.22)
	var spark_mat := StandardMaterial3D.new()
	spark_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	spark_mat.albedo_color = color
	spark_mesh.material = spark_mat
	sparks.mesh = spark_mesh
	sparks.one_shot = true
	sparks.explosiveness = 1.0
	sparks.amount = 16 if heavy else 9
	sparks.lifetime = 0.25
	sparks.direction = Vector3.UP
	sparks.spread = 180.0
	sparks.gravity = Vector3(0, -6, 0)
	sparks.initial_velocity_min = 4.0
	sparks.initial_velocity_max = 9.0 if heavy else 6.0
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
