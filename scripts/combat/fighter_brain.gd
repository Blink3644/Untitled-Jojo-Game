class_name FighterBrain
extends RefCounted
## A computer-controlled fighter's mind (host only). Player calls think() once per
## physics tick for the input it would have pressed, then used() with what the sim
## consumed. The training dummy (DummyBrain) and the CPU opponent (CpuBrain) extend it.


## What a brain sees of one fighter: its sim state, where it stands and which way it
## faces. Plain data, so brains never depend on the Player node (which needs the Lobby
## autoload and so can't compile in the headless test runner).
class Body:
	var fight: FighterState
	var position: Vector3
	var yaw: float

	func _init(p_fight: FighterState, p_position: Vector3, p_yaw: float) -> void:
		fight = p_fight
		position = p_position
		yaw = p_yaw


## The input for this tick. `me` is the fighter it drives, `target` its opponent (or null).
func think(_me: Body, _target: Body, _t: CombatTuning) -> NetCodec.InputFrame:
	return NetCodec.InputFrame.new()


## The sim used a press this tick: stop holding it.
func used(_r: FighterSim.StepResult) -> void:
	pass


## Whether the fighter it drives should ignore the training dummy when picking a target.
func ignores_dummy() -> bool:
	return false
