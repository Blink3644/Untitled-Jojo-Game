class_name StandCalibrator
extends RefCounted
## Auto-tunes calibration factors so every Stand in a pool wins a fair share of
## random builds (port of docs/reference/trait_sim/calib.py).


## Runs the tuning on the matcher's pool and returns the factors in roster order.
## Leaves them set on the matcher. Every factor starts at 1.0.
static func calibrate(matcher: StandMatcher, sample_count: int, iterations: int, seed_value: int,
		eras: PackedInt32Array = PackedInt32Array([3, 4])) -> PackedFloat64Array:
	var tuning: AwakeningTuning = matcher.tuning
	var n: int = matcher.size()
	matcher.calibration.fill(1.0)
	var rng := PyRandom.new(seed_value)
	var samples: Array[PackedInt32Array] = []
	for _i: int in sample_count:
		samples.append(TraitSim.legal_random(matcher.tree, rng))
	var target: float = 1.0 / float(n)
	for _it: int in iterations:
		var wins := PackedInt32Array()
		wins.resize(n)
		for era: int in eras:
			for points: PackedInt32Array in samples:
				wins[matcher.best_index(points, era)] += 1
		var total: int = eras.size() * samples.size()
		for s: int in n:
			var share: float = float(wins[s]) / float(total)
			var f: float = matcher.calibration[s]
			f *= pow(target / maxf(share, tuning.calibration_min_share), tuning.calibration_step_exponent)
			matcher.calibration[s] = minf(tuning.calibration_max, maxf(tuning.calibration_min, f))
	return matcher.calibration
