class_name HitSpot
extends RefCounted
## Where a hit actually landed on the victim's body, so the flinch matches it.
##
## The host measures it when it confirms a hit: it takes the attacker's striking limb
## (MoveData.strike_parts: the fist nearest the victim, a knee, the head) and places it on
## the victim's body using the victim's own neck and waist heights at that moment, so a
## crouched, bent-over or shorter fighter is measured as they stand. The result travels
## with the hit message, so every machine plays the same flinch.
##
## `local` is in the victim's frame: metres from its feet, +x its right, +y up, -z the way
## it faces. Thresholds live in CombatTuning ("Hit spots").

## Zone names, in the order they travel over the network (index).
const ZONES: Array[StringName] = [&"head", &"chest", &"gut", &"legs"]

var zone: StringName = &"chest"
## -1 (the victim's left) .. 1 (its right); 0 is dead centre. Off-centre hits twist the
## body away from the side that was hit.
var side: float = 0.0
var local: Vector3 = Vector3.ZERO


static func make(zone_name: StringName, side_value: float, local_point: Vector3) -> HitSpot:
	var s := HitSpot.new()
	s.zone = zone_name
	s.side = clampf(side_value, -1.0, 1.0)
	s.local = local_point
	return s


## Zone for a contact `y` metres above the victim's feet, given its neck and waist heights.
static func zone_for(y: float, neck_y: float, waist_y: float, t: CombatTuning) -> StringName:
	if y >= neck_y - t.hit_head_margin:
		return &"head"
	if y >= lerpf(waist_y, neck_y, t.hit_chest_split):
		return &"chest"
	if y >= waist_y - t.hit_gut_below_waist:
		return &"gut"
	return &"legs"


## Side for a contact `x` metres to the victim's right (negative: its left).
static func side_for(x: float, t: CombatTuning) -> float:
	return clampf(x / maxf(t.hit_side_full, 0.01), -1.0, 1.0)


## The point `world` placed on a victim standing at `feet` facing `yaw`, measured against
## its neck and waist heights (metres above its feet).
static func locate(world: Vector3, feet: Vector3, yaw: float, neck_y: float, waist_y: float, t: CombatTuning) -> HitSpot:
	var local_point: Vector3 = Basis(Vector3.UP, yaw).inverse() * (world - feet)
	return make(zone_for(local_point.y, neck_y, waist_y, t), side_for(local_point.x, t), local_point)


## The striking limb's world position: of `parts` on `model`, the one nearest the victim's
## upright centre line through `target_feet`. Falls back to a point `m.reach` in front of
## the attacker at `m.aim_height` when the model has none of them (the placeholder capsule).
static func strike_point(model: CharacterModel, m: MoveData, attacker_pos: Vector3, attacker_yaw: float, target_feet: Vector3) -> Vector3:
	var best := Vector3.INF
	var best_d: float = INF
	if model != null:
		for part: String in m.strike_parts:
			var n: Node3D = model.get_part(part)
			if n == null or not n.is_inside_tree():
				continue
			var p: Vector3 = n.global_position
			var d: float = Vector2(p.x - target_feet.x, p.z - target_feet.z).length()
			if d < best_d:
				best_d = d
				best = p
	if best_d < INF:
		return best
	var forward: Vector3 = Basis(Vector3.UP, attacker_yaw) * Vector3.FORWARD
	return attacker_pos + forward * m.reach + Vector3.UP * m.aim_height


## The victim's neck and waist heights above its feet: from its posed head and torso joints
## when its model has them, else shares of CombatTuning.body_height.
static func body_heights(model: CharacterModel, feet_y: float, t: CombatTuning) -> Vector2:
	if model != null:
		var head: Node3D = model.get_part("head")
		var torso: Node3D = model.get_part("torso")
		if head != null and torso != null and head.is_inside_tree() and torso.is_inside_tree():
			var neck: float = head.global_position.y - feet_y
			var waist: float = torso.global_position.y - feet_y
			if neck > waist + 0.1:
				return Vector2(neck, waist)
	return Vector2(t.body_height * t.hit_neck_share, t.body_height * t.hit_waist_share)


## Everything above in one call: where `m`, thrown by `attacker_model` from `attacker_pos`
## (facing `attacker_yaw`), lands on a victim at `target_feet` facing `target_yaw`.
## `target_model` is measured where it stands now; `target_feet` may be rewound (lag
## compensation), so heights are taken relative to `target_model_feet`.
static func measure(attacker_model: CharacterModel, m: MoveData, attacker_pos: Vector3, attacker_yaw: float,
		target_model: CharacterModel, target_model_feet: Vector3, target_feet: Vector3, target_yaw: float, t: CombatTuning) -> HitSpot:
	var hit: Vector3 = strike_point(attacker_model, m, attacker_pos, attacker_yaw, target_feet)
	var heights: Vector2 = body_heights(target_model, target_model_feet.y, t)
	return locate(hit, target_feet, target_yaw, heights.x, heights.y, t)


## Short label for debug markers and logs: "CHEST L", "HEAD", "GUT R".
func label() -> String:
	var s: String = String(zone).to_upper()
	if side <= -0.5:
		s += " L"
	elif side >= 0.5:
		s += " R"
	return s


## For the hit message: [zone index, local point].
func pack() -> Array:
	return [maxi(0, ZONES.find(zone)), local]


## From a hit message (see pack); a centre chest hit if the values are malformed.
static func unpack(zone_index: Variant, local_point: Variant, t: CombatTuning) -> HitSpot:
	var i: int = int(zone_index) if (zone_index is int or zone_index is float) else 1
	var p: Vector3 = local_point if local_point is Vector3 else Vector3.ZERO
	if not p.is_finite():
		p = Vector3.ZERO
	return make(ZONES[clampi(i, 0, ZONES.size() - 1)], side_for(p.x, t), p)
