extends "wo_course_pose.gd"
## What a player's movement asks of the course: the ground carried, bounced on or teleported, and what knocks.

## How far whatever [param ground_id] is moves a point at [param at] between [param tick] and the
## next one; zero for a non-carrier. The exact displacement, not velocity times a step: a velocity
## moves a point along the tangent of a turntable and a player standing still spirals off it.
func carry(ground_id: int, at: Vector3, tick: int) -> Vector3:
	var found: Variant = _by_collider.get(ground_id)

	if found == null:
		return Vector3.ZERO

	var piece: Dictionary = pieces[int((found as Array)[0])]

	if not bool(piece["carrier"]):
		return Vector3.ZERO

	if io != null and str(piece["kind"]) == "world":
		return io.carry(ground_id, at, tick)

	var deck := native_deck()
	return deck.table.carry(int((found as Array)[0]), at, tick) if deck != null else Vector3.ZERO


## Whether whatever [param ground_id] is moves whoever stands on it.
func carries(ground_id: int) -> bool:
	var found: Variant = _by_collider.get(ground_id)
	return found != null and bool(pieces[int((found as Array)[0])]["carrier"]) \
		and (io == null or str(pieces[int((found as Array)[0])]["kind"]) != "world" or io.carries(ground_id))


## The kind of piece [param ground_id] belongs to (`turntable`, `seesaw`, `box`…), or "".
func ground_kind(ground_id: int) -> String:
	var found: Variant = _by_collider.get(ground_id)
	return str(pieces[int((found as Array)[0])]["kind"]) if found != null else ""


## The upward speed a bouncer under [param ground_id] gives, or 0.
func bounce(ground_id: int) -> float:
	var found: Variant = _by_collider.get(ground_id)

	if found == null:
		return 0.0

	var piece: Dictionary = pieces[int((found as Array)[0])]

	if str(piece["kind"]) != "bouncer":
		return 0.0

	return float((piece["spec"] as Dictionary)["power"])
