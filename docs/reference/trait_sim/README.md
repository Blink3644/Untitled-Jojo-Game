# Trait matching reference simulation

Python reference for the Stand Awakening matcher. Port the logic to GDScript; don't ship this.

- `stands_all.py`: the 60 Stand profiles (era, weights)
- `v2.json`: the 21 shared branches (name, root A, root B)
- `allsim.py`: random legal builds and canon-build generator
- `allsim3.py`: cosine matching with implied root weights
- `calib.py`: auto-tunes per-Stand calibration factors (slow: ~3 min)
- `evalc.py`: checks canon matches and win-rate rules using `calib.json`

Run: `python3 evalc.py` checks win rates and that every archetype build in best_builds_th2.json lands on its Stand. `python3 reach.py calib.json 2` re-searches archetype builds. Budget is BUDGET at the top of allsim.py.
- `reach.py`: searches the best legal build per Stand; writes best_builds_th2.json
