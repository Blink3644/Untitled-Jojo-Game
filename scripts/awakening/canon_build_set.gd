class_name CanonBuildSet
extends Resource
## Archetype builds of each Stand's original user (10 legal points), used by the
## coverage test's canon check. Stored in tests/canon_builds.tres.

## Stand id -> (trait id -> points).
@export var builds: Dictionary[StringName, Dictionary] = {}
