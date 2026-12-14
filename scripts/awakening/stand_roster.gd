class_name StandRoster
extends Resource
## Every Stand profile, in roster order (data/stands/stand_roster.tres). Only
## implemented Stands enter a match pool: pick them with profiles_for().

@export var profiles: Array[StandProfile] = []


func ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for p: StandProfile in profiles:
		out.append(p.stand_id)
	return out


func get_profile(stand_id: StringName) -> StandProfile:
	for p: StandProfile in profiles:
		if p.stand_id == stand_id:
			return p
	return null


## Profiles for the given ids, kept in roster order. Unknown ids are skipped.
func profiles_for(stand_ids: Array[StringName]) -> Array[StandProfile]:
	var out: Array[StandProfile] = []
	for p: StandProfile in profiles:
		if stand_ids.has(p.stand_id):
			out.append(p)
	return out
