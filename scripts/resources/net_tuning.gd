class_name NetTuning
extends Resource
## Netcode smoothing values. Tune in data/net_tuning.tres.

## Remote players are drawn this many seconds in the past so they can be interpolated smoothly.
@export var interpolation_delay: float = 0.1
## How fast a prediction correction fades out of the visual (higher hides it faster but shows more).
@export var correction_decay: float = 12.0
## The client only rewinds and replays when its prediction is further than this (meters) from the host.
@export var reconcile_tolerance: float = 0.02
## Corrections larger than this (meters) are teleports, e.g. respawns, and snap instead of blending.
@export var snap_distance: float = 2.0
## Each input packet repeats this many recent inputs so one lost packet costs nothing.
@export var input_redundancy: int = 3
## If the host has more than this many queued inputs from a client, it catches up by running extra.
@export var max_input_backlog: int = 4
## The client keeps at most this many unacknowledged inputs for replay (2 seconds at 60 Hz).
@export var max_pending_inputs: int = 120
