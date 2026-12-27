extends "wo_course_move.gd"
## What a stand-in asks of the course: hazards on a path, what is supported, the tile grids.

const WoNative := preload("wo_native.gd")
## Whether an arm at head height — one to duck, not jump — turns within [param radius] of
## [param at]. Only a spinner is ducked: a pendulum's ball sweeps up through crouching height
## at the ends of its swing, so a duck under one is a slow crawl into it.
func high_arm_near(at: Vector3, radius: float) -> bool:
	_index_kinds()

	for i in range(_high_hubs.size()):
		var hub := _high_hubs[i]

		if Vector2(at.x - hub.x, at.z - hub.z).length() <= _high_reach[i] + radius:
			return true

	return false


## The spinners [method high_arm_near] ducks, their hubs and arm lengths in [member pieces] order. Taken for a count of pieces; [method forget_kinds] drops them when the course is cleared.
var _high_hubs := PackedVector3Array()
var _high_reach := PackedFloat64Array()
var _kinds_for := -1


## Builds [member _high_hubs] and [member _high_reach] if the pieces changed since.
func _index_kinds() -> void:
	if _kinds_for == pieces.size():
		return

	_high_hubs = PackedVector3Array()
	_high_reach = PackedFloat64Array()

	for index in range(pieces.size()):
		var piece: Dictionary = pieces[index]

		if str(piece["kind"]) != "spinner":
			continue

		var spec: Dictionary = piece["spec"]

		if float(spec.get("arm_height", 1.0)) < 1.1:
			continue

		_high_hubs.append(spec["at"])
		_high_reach.append(float(spec["arm_length"]))

	_kinds_for = pieces.size()


## Drops what [method _index_kinds] kept: the course was cleared, and a new one of the same size is not the same one.
func forget_kinds() -> void:
	_kinds_for = -1


## Whether running straight from [param from] to [param to] at [param speed], starting on
## [param tick], meets no hazard. Exact: it asks [method knock] about every point at the tick it
## will be there, so a course no stand-in can cross has really no timing window.
func path_clear(from: Vector3, to: Vector3, tick: int, speed: float, margin_seconds: float = 0.5) -> bool:
	var native: Variant = hazards_native()
	return native == null or native.path_clear(from, to, tick, speed, margin_seconds)


## What [method bot_hop] answers, as bits: duck a high arm, jump a low one.
const HOP_DUCK := 1
const HOP_JUMP := 2


## What a stand-in at [param at] running along [param heading] at [param speed] should do about the next half
## second: [constant HOP_DUCK] and [constant HOP_JUMP]. [param high_arm]: a high arm is near ([method high_arm_near]).
func bot_hop(at: Vector3, heading: Vector3, speed: float, tick: int, rate: int, high_arm: bool, limits: Vector3) -> int:
	var native: Variant = hazards_native()
	return native.hop(at, heading, speed, tick, rate, high_arm, limits) if native != null else 0


## Whether a jump that sets off now lands (about 0.7 s on) in a hazard's way while standing still for half a second
## meets none.
func bot_wait(at: Vector3, heading: Vector3, speed: float, tick: int, rate: int, limits: Vector3) -> bool:
	var native: Variant = hazards_native()
	return native != null and native.wait(at, heading, speed, tick, rate, limits)


## The native table for this build: null before the first ask, without the library, or for a hazard it could not take.
var _native_hazards: Variant = null
var _native_built := false
var _native_rate := -1
var _native_cull := true


## Whether [method knock] skips a hazard too far from the feet to touch them; off only for the check
## that the shortcut answers the same.
var cull_hazards := true


## The middle of the sphere that holds everything [param piece] can reach, for [method knock]'s cull.
func _hazard_centre(piece: Dictionary) -> Vector3:
	var spec: Dictionary = piece["spec"]

	if str(piece["kind"]) == "pendulum":
		return spec["pivot"]

	var root: Node3D = piece["node"]

	if str(piece["kind"]) == "pusher":
		return root.transform * (spec["at"] as Vector3)

	return root.transform.origin


## The radius of that sphere, worked out once per piece: a bound with a margin, never the exact reach.
func _hazard_reach(piece: Dictionary) -> float:
	if piece.has("cull_reach"):
		return piece["cull_reach"]

	var spec: Dictionary = piece["spec"]
	var reach := 0.0

	match str(piece["kind"]):
		"spinner":
			reach = float(spec.get("arm_height", 1.0)) + float(spec["arm_length"]) + float(spec.get("arm_thickness", 0.35))
		"pendulum":
			reach = float(spec["length"]) + float(spec["radius"])
		"pusher":
			reach = (spec["size"] as Vector3).length() + absf(float(spec["reach"]))
		"fall":
			reach = (spec["size"] as Vector3).length()

	piece["cull_reach"] = reach * 1.25 + 1.0
	return piece["cull_reach"]


## The velocity an obstacle throws a player standing at [param feet] with, on [param tick], or
## zero. [param crouched] shortens the capsule (ducking a high arm); [param limits] is
## `[minimum speed, maximum speed, lift]`, from the configuration.
func knock(feet: Vector3, crouched: bool, tick: int, limits: Vector3) -> Vector3:
	var native: Variant = hazards_native()
	return native.knock(feet, crouched, tick, limits) if native != null else Vector3.ZERO


## The native hazard table for the course as built, made on the first ask after [method build]; null without the library.
func hazards_native() -> Variant:
	if not _native_built:
		_native_built = true
		_native_hazards = _make_native_hazards()
		_native_rate = -1

	if _native_hazards == null:
		return null

	if _native_rate != tick_rate:
		_native_rate = tick_rate
		_native_hazards.set_tick_rate(tick_rate)

	if _native_cull != cull_hazards:
		_native_cull = cull_hazards
		_native_hazards.set_cull(cull_hazards)

	return _native_hazards


## Forgets the native table: the next ask writes the course again. [method clear] calls it.
func drop_native_hazards() -> void:
	_native_hazards = null
	_native_built = false


func _make_native_hazards() -> Variant:
	if not GSSim.has(&"hazards"):
		return null

	var table: Variant = ClassDB.instantiate(&"GSSimHazards")

	table.set_tick_rate(tick_rate)
	table.set_cull(cull_hazards)
	_native_rate = tick_rate
	_native_cull = cull_hazards

	for piece: Dictionary in pieces:
		if not bool(piece["hazard"]):
			continue

		var spec: Dictionary = piece["spec"]
		var kind := str(piece["kind"])
		var root: Node3D = piece["node"]
		var frame := Transform3D.IDENTITY
		var aux := Transform3D.IDENTITY
		var numbers := PackedFloat64Array()

		match kind:
			"spinner":
				frame = root.transform
				numbers = PackedFloat64Array([
					float(spec.get("arm_height", 1.0)), float(spec["arm_length"]), float(spec.get("hub_radius", 0.6)),
					float(spec.get("arm_thickness", 0.35)), float(int(spec.get("arms", 1))), float(spec.get("phase", 0.0)),
					float(spec["speed"]),
				])
			"pendulum":
				frame = Transform3D(_yaw_basis(float(spec.get("yaw", 0.0))), spec["pivot"])
				numbers = PackedFloat64Array([
					float(spec["length"]), float(spec["radius"]), float(spec["swing"]), float(spec["period"]),
					float(spec.get("phase", 0.0)),
				])
			"pusher":
				var size: Vector3 = spec["size"]
				frame = root.transform
				aux = Transform3D(_yaw_basis(float(spec.get("yaw", 0.0))), spec["at"])
				numbers = PackedFloat64Array([
					size.x, size.y, size.z, float(spec["reach"]), float(spec["period"]), float(spec.get("phase", 0.0)),
					float(spec.get("duty", 0.35)),
				])
			"fall":
				var size: Vector3 = spec["size"]
				frame = root.transform
				aux = root.transform.affine_inverse()
				numbers = PackedFloat64Array([
					size.x, size.y, size.z, float(spec.get("push", 9.0)), float(spec["period"]),
					float(spec.get("phase", 0.0)), float(spec.get("duty", 0.4)),
				])

		if not bool(table.add(kind, frame, aux, numbers, _hazard_centre(piece), _hazard_reach(piece))):
			push_error("WoCourse: gs-sim refused hazard %s %d; nothing on this course knocks" % [kind, int(piece["index"])])
			return null

	return table


## Whether something solid is under [param point] on [param tick]: what a stand-in asks
## before jumping for a mover or a tile.
func supported(point: Vector3, tick: int) -> bool:
	var deck := native_deck()
	return deck != null and deck.table.supported(point, tick)


## The offsets, across the course, from [param point] to the middle of every column of the
## tiles under it (nearest first), or empty when no tiles are under it. What a stand-in asks
## to step to a column whose tile is up, rather than only ever running down the middle.
func tile_columns(point: Vector3) -> Array[Vector3]:
	var deck := native_deck()
	var out: Array[Vector3] = []

	if deck != null:
		out.assign(Array(deck.table.tile_columns(point)))

	return out


## The grid of tiles under [param point] and the cell there, as `{piece, row, col}` (`piece` an
## index into [member pieces]), or empty off every grid. A point in the gap between two rows
## counts as the nearer one, as [method supported] counts it.
func tile_cell(point: Vector3) -> Dictionary:
	var deck := native_deck()
	var cell: Vector3i = deck.table.tile_cell(point) if deck != null else Vector3i(-1, -1, -1)
	return {"piece": cell.x, "row": cell.y, "col": cell.z} if cell.x >= 0 else {}


## The cell of the tile [param ground_id] is, as [method tile_cell] gives it, or empty when it
## is not a tile. Where a runner actually landed, which is not always the column it aimed at.
func tile_under(ground_id: int) -> Dictionary:
	var found: Variant = _by_collider.get(ground_id)

	if found == null:
		return {}

	var index := int((found as Array)[0])
	var piece: Dictionary = pieces[index]

	if str(piece["kind"]) != "tiles":
		return {}

	var cols := int((piece["spec"] as Dictionary)["cols"])
	var sub := int((found as Array)[1])
	return {"piece": index, "row": sub / cols, "col": sub % cols}


## The offset, across the grid of tiles [param piece_index], from [param point] to the middle
## of column [param col]: what moves a route point down the middle onto that column.
func tile_column_shift(piece_index: int, point: Vector3, col: int) -> Vector3:
	var deck := native_deck()
	return deck.table.tile_shift(piece_index, point, col) if deck != null else Vector3.ZERO


## Whether a runner at [param from], setting off on [param tick] for [param to] (a tile), can cross every
## row to the far side without standing on a tile that is down, waiting mid-tile where it must.
## The whole crossing, not the next tile (Trapdoor Run); [param slack] (0..1) scales slow speed and margin.
func tile_crossing_clear(from: Vector3, to: Vector3, tick: int, approach_speed: float,
		tile_speed: float, start_delay: float, line: Vector3 = Vector3.ZERO, slack: float = 1.0) -> bool:
	var deck := native_deck()
	return deck != null and deck.table.crossing_clear(from, to, tick, line,
		deck.pace(approach_speed, tile_speed, start_delay, slack, tile_margin_seconds))


## Whether column [param col] of the grid of tiles [param piece_index] can be crossed at all, from a
## deck at [param from] to [param to], at any moment of the cycle: [method tile_crossing_clear] at
## every sixteenth of a second of a period, kept. Some columns never are (Trapdoor Run's last grid).
func tile_column_crossable(piece_index: int, col: int, from: Vector3, to: Vector3, approach_speed: float,
		tile_speed: float, start_delay: float, line: Vector3) -> bool:
	var key := "%d/%d" % [piece_index, col]

	if _crossable.has(key):
		return bool(_crossable[key])

	var deck := native_deck()
	var found: bool = deck != null and deck.table.column_crossable(piece_index, col, from, to, line,
		deck.pace(approach_speed, tile_speed, start_delay, 1.0, tile_margin_seconds))
	_crossable[key] = found
	return found


## Whether the tile [param ground_id] is, if it is one, is about to drop (its warning is on).
func tile_dropping(ground_id: int, at: Vector3, tick: int) -> bool:
	var found: Variant = _by_collider.get(ground_id)

	if found == null:
		return false

	var piece: Dictionary = pieces[int((found as Array)[0])]

	if str(piece["kind"]) != "tiles":
		return false

	var sub := int((found as Array)[1])
	var deck := native_deck()
	return deck != null and deck.table.tile_dropping(int((found as Array)[0]), sub, tick)
