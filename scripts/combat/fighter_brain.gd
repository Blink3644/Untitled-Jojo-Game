class_name FighterBrain
extends RefCounted
## A computer-controlled fighter's mind (host only). Player calls think() once per
## physics tick for the input it would have pressed, then used() with what the sim
## consumed. The training dummy (DummyBrain) and the CPU opponent (CpuBrain) extend it.


## The input for this tick. `me` is the fighter it drives, `target` its opponent (or null).
func think(_me: Player, _target: Player, _t: CombatTuning) -> NetCodec.InputFrame:
	return NetCodec.InputFrame.new()


## The sim used a press this tick: stop holding it.
func used(_r: FighterSim.StepResult) -> void:
	pass


## Whether the fighter it drives should ignore the training dummy when picking a target.
func ignores_dummy() -> bool:
	return false
