class_name KeyTrack
extends Resource
## A key-pose track made from motion capture by tools/mocap/retarget.py (see
## tools/mocap/README.md). `keys` has the same format as front_kick_keys in
## RigAnimationTuning, so a move can play it as is. The rest is where it came from.

## [{"u": track time (0..1 startup, 1..2 active and hold, 2..3 recovery), "pose": {part:
## Euler degrees}, "hips": metres (x right, y up, z back), "heel": 0..1, "turn": degrees}].
@export var keys: Array = []
## punches, kicks, reactions, throws, knockdowns, getups.
@export var category: String = ""
@export var description: String = ""
## Mocap take (CMU "135_04") or file the track was made from.
@export var source: String = ""
@export var license: String = ""
## Credit line owed if this motion ends up in the game.
@export var credit: String = ""
## Mocap frames of start, contact, end of active, end (at the take's own frame rate).
@export var mocap_frames: PackedInt32Array = []
## The motion's own startup, active and recovery in game frames (60 fps), before the
## move's frame data squeezes or stretches it.
@export var native_frames: Vector3i = Vector3i.ZERO
## Rig parts the track drives; parts left out keep the stance.
@export var parts: PackedStringArray = []
