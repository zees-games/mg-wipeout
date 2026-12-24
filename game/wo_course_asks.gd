extends "wo_course_move.gd"
## What a stand-in asks of the course: hazards on a path, what is supported, the tile grids.

const WoNative := preload("wo_native.gd")
## What `GSSimHazards` replaces: a developer's own of any keeps every knock in script.
const KNOCK_HOOKS: PackedStringArray = ["knock", "path_clear_script", "_hazard_centre", "_hazard_reach",
	"_knock_spinner", "_knock_pendulum", "_knock_pusher", "_knock_fall", "_yaw_basis"]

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


## The spinners [method high_arm_near] ducks, their hubs and arm lengths in [member pieces] order, and the tile
## grids' indexes in [member pieces]: what a stand-in's asks walk instead of every piece. Taken for a count of
## pieces; [method forget_kinds] drops them when the course is cleared.
var _high_hubs := PackedVector3Array()
var _high_reach := PackedFloat64Array()
var _tile_pieces := PackedInt32Array()
var _kinds_for := -1


## Builds [member _high_hubs], [member _high_reach] and [member _tile_pieces] if the pieces changed since.
func _index_kinds() -> void:
	if _kinds_for == pieces.size():
		return

	_high_hubs = PackedVector3Array()
	_high_reach = PackedFloat64Array()
	_tile_pieces = PackedInt32Array()

	for index in range(pieces.size()):
		var piece: Dictionary = pieces[index]
		var kind := str(piece["kind"])

		if kind == "tiles":
			_tile_pieces.append(index)
			continue

		if kind != "spinner":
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

	if native == null:
		return path_clear_script(from, to, tick, speed, margin_seconds)

	var clear: bool = native.path_clear(from, to, tick, speed, margin_seconds)

	if knock_verify:
		var script := path_clear_script(from, to, tick, speed, margin_seconds)
		knock_checked += 1

		if script != clear:
			knock_differ += 1
			push_error("WoCourse.path_clear: native %s, script %s from %s to %s at tick %d" % [clear, script, from, to, tick])
			return script

	return clear


## [method path_clear] in script: the fallback with no library, and the twin [member knock_verify] holds it to.
func path_clear_script(from: Vector3, to: Vector3, tick: int, speed: float, margin_seconds: float = 0.5) -> bool:
	# Four fifths of the run speed: whoever asks is standing still, and the first few metres
	# are spent getting up to speed.
	speed *= 0.8
	var distance := Vector2(to.x - from.x, to.z - from.z).length()
	var seconds := distance / maxf(speed, 0.5) + margin_seconds
	var steps := maxi(int(seconds * 16.0), 1)
	var ticks_per_step := float(tick_rate) / 16.0
	var limits := Vector3(1.0, 1.0, 1.0)

	for step in range(steps + 1):
		var along := clampf(float(step) / 16.0 * speed / maxf(distance, 0.01), 0.0, 1.0)
		var at := from.lerp(to, along)

		if knock(at, false, tick + int(float(step) * ticks_per_step), limits) != Vector3.ZERO:
			return false

	return true


## What [method bot_hop] answers, as bits: duck a high arm, jump a low one.
const HOP_DUCK := 1
const HOP_JUMP := 2
## What a stand-in's `GSSimHazards` look ahead replaces on top of [constant KNOCK_HOOKS].
const HOP_HOOKS: PackedStringArray = ["bot_knock", "bot_hop_script", "bot_wait_script"]


## What a stand-in at [param at] running along [param heading] at [param speed] should do about the next half
## second: [constant HOP_DUCK] and [constant HOP_JUMP]. [param high_arm]: a high arm is near ([method high_arm_near]).
func bot_hop(at: Vector3, heading: Vector3, speed: float, tick: int, rate: int, high_arm: bool, limits: Vector3) -> int:
	var native: Variant = hazards_native()

	if native == null or not _native_hop:
		return bot_hop_script(at, heading, speed, tick, rate, high_arm, limits)

	var asked: int = native.hop(at, heading, speed, tick, rate, high_arm, limits)

	if knock_verify and not _hop_agrees(asked, bot_hop_script(at, heading, speed, tick, rate, high_arm, limits)):
		return bot_hop_script(at, heading, speed, tick, rate, high_arm, limits)

	return asked


## [method bot_hop] in script: the fallback with no library, and the twin [member knock_verify] holds it to.
func bot_hop_script(at: Vector3, heading: Vector3, speed: float, tick: int, rate: int, high_arm: bool,
		limits: Vector3) -> int:
	var out := 0

	# The same three moments the hop always asked about (a fifth to two fifths of a second:
	# when a jump's feet are over a low arm), plus the two either side for the duck, which
	# has to start earlier and last longer.
	for ahead: float in HOP_AHEAD:
		var standing := at + heading * speed * ahead
		var then := tick + int(ahead * rate)

		if bot_knock(standing, false, then, limits) == Vector3.ZERO:
			continue

		# [b]A high arm is ducked, never jumped.[/b] If crouching (at the crouch speed) clears what standing does
		# not, the arm is high; jumping into it is the one wrong answer.
		if high_arm and bot_knock(at + heading * speed * 0.4 * ahead, true, then, limits) == Vector3.ZERO:
			out |= HOP_DUCK
		elif ahead >= 0.2 and ahead <= 0.4 \
				and bot_knock(standing + Vector3(0.0, 1.0, 0.0), false, then, limits) == Vector3.ZERO:
			# Only what a jump clears: a metre up a low arm has passed under, a ram or a hammer has not.
			# Hopping a ram put the runner in it in the air (Punch Alley).
			out |= HOP_JUMP

	return out


## Whether a jump that sets off now lands (about 0.7 s on) in a hazard's way while standing still for half a second
## meets none.
func bot_wait(at: Vector3, heading: Vector3, speed: float, tick: int, rate: int, limits: Vector3) -> bool:
	var native: Variant = hazards_native()

	if native == null or not _native_hop:
		return bot_wait_script(at, heading, speed, tick, rate, limits)

	var asked: bool = native.wait(at, heading, speed, tick, rate, limits)

	if knock_verify and not _hop_agrees(int(asked), int(bot_wait_script(at, heading, speed, tick, rate, limits))):
		return not asked

	return asked


## [method bot_wait] in script: the fallback with no library, and the twin [member knock_verify] holds it to.
func bot_wait_script(at: Vector3, heading: Vector3, speed: float, tick: int, rate: int, limits: Vector3) -> bool:
	var lands := false

	for ahead: float in LAND_AHEAD:
		if bot_knock(at + heading * speed * ahead, false, tick + int(ahead * rate), limits) != Vector3.ZERO:
			lands = true
			break

	if not lands:
		return false

	for ahead: float in STAND_AHEAD:
		if bot_knock(at, false, tick + int(ahead * rate), limits) != Vector3.ZERO:
			return false

	return true


## Counts a [member knock_verify] check of a hop ask. False, and an error, when the two differ.
func _hop_agrees(native: int, script: int) -> bool:
	knock_checked += 1

	if native == script:
		return true

	knock_differ += 1
	push_error("WoCourse hop ask: native %d, script %d" % [native, script])  # perf-lint: allow string_build a failed check, knock_verify only
	return false


## Seconds ahead a stand-in looks: for an arm, at a jump's landing, and at standing still.
const HOP_AHEAD: PackedFloat64Array = [0.0, 0.2, 0.3, 0.4, 0.6]
const LAND_AHEAD: PackedFloat64Array = [0.72, 0.85]
const STAND_AHEAD: PackedFloat64Array = [0.0, 0.15, 0.3, 0.45]

## Whether [method bot_knock] and [method path_clear] go to gs-sim's `GSSimHazards` when the library has it: the
## course's hazards written once per build, each ask one call. Off: the script for everything.
static var native_knock := true
## Whether every native ask is asked of the script too: any difference is an error and the script's answer wins.
static var knock_verify := false
## Asks checked and asks that differed under [member knock_verify].
static var knock_checked := 0
static var knock_differ := 0

## The native table for this build: null before the first ask, without the module, or for a hazard it could not take.
var _native_hazards: Variant = null
var _native_built := false
## Whether the table answers [method bot_hop] and [method bot_wait]: a gs-sim with them, and no developer's own knock.
var _native_hop := false
var _native_rate := -1
var _native_cull := true


## [method knock] for a stand-in, and for every player's own tick: gs-sim's answer when the library has the hazards module, the script's otherwise.
## The same throw to the bit (`headless_native_knock`).
func bot_knock(feet: Vector3, crouched: bool, tick: int, limits: Vector3) -> Vector3:
	var native: Variant = hazards_native()

	if native == null:
		return knock(feet, crouched, tick, limits)

	var thrown: Vector3 = native.knock(feet, crouched, tick, limits)

	if knock_verify:
		var script := knock(feet, crouched, tick, limits)
		knock_checked += 1

		if script != thrown:
			knock_differ += 1
			push_error("WoCourse.bot_knock: native %s, script %s at %s tick %d" % [thrown, script, feet, tick])
			return script

	return thrown


## The native hazard table for the course as built, made on the first ask after [method build]; null when
## [member native_knock] is off or the library has no hazards module.
func hazards_native() -> Variant:
	if not native_knock:
		return null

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
	if not GSSim.has(&"hazards") or WoNative.overridden(self, "wo_course.gd", KNOCK_HOOKS, "course hazards"):
		return null

	var table: Variant = ClassDB.instantiate(&"GSSimHazards")

	if table == null:
		return null

	_native_hop = (table as Object).has_method(&"hop") \
		and not WoNative.overridden(self, "wo_course.gd", HOP_HOOKS, "stand-in hops")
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
			push_error("WoCourse: gs-sim refused hazard %s %d; stand-ins ask the script" % [kind, int(piece["index"])])
			return null

	return table

## Whether something solid is under [param point] on [param tick]: what a stand-in asks
## before jumping for a mover or a tile.
func supported(point: Vector3, tick: int) -> bool:
	var deck := native_deck()

	if deck == null:
		return supported_script(point, tick)

	var native: bool = deck.table.supported(point, tick)
	return WoCourseDeck.same("supported", native, supported_script(point, tick)) if WoCourseDeck.verify else native


## [method supported] in script: the fallback, and the twin the checks hold the native one to.
func supported_script(point: Vector3, tick: int) -> bool:
	var t := float(tick) / float(maxi(tick_rate, 1))

	for piece in pieces:
		var spec: Dictionary = piece["spec"]  # perf-lint: allow untyped_array the script answer, asked without gs-sim

		match str(piece["kind"]):  # perf-lint: allow string_build the script answer, asked without gs-sim
			"box", "ramp", "bouncer", "teleport", "conveyor", "mover", "seesaw":
				var frame: Transform3D = transform_of(piece, t) if bool(piece["moving"]) else (piece["node"] as Node3D).transform
				var local := frame.affine_inverse() * point
				var half := (spec["size"] as Vector3) * 0.5

				if absf(local.x) <= half.x - 0.3 and absf(local.z) <= half.z - 0.3 and local.y > -1.0 and local.y < 3.0:
					return true
			"turntable", "cylinder":
				var at: Vector3 = spec["at"]

				if Vector2(point.x - at.x, point.z - at.z).length() <= float(spec["radius"]) - 0.4 \
						and point.y > at.y - 1.0 and point.y < at.y + 3.0:
					return true
			"ball":
				var at: Vector3 = spec["at"]

				if Vector2(point.x - at.x, point.z - at.z).length() <= float(spec["radius"]) * 0.45:
					return true
			"tiles":
				var root: Node3D = piece["node"]
				var local := root.transform.affine_inverse() * point
				var cols := int(spec["cols"])
				var rows := int(spec["rows"])
				var pitch := float(spec["tile"]) + float(spec.get("gap", 0.25))
				var col := int(roundf(local.x / pitch + float(cols - 1) * 0.5))
				var row := int(roundf(local.z / pitch + float(rows - 1) * 0.5))

				if col >= 0 and col < cols and row >= 0 and row < rows and absf(local.y) < 3.0:
					if not tile_down(piece, row * cols + col, t):
						return true

	return false


## The offsets, across the course, from [param point] to the middle of every column of the
## tiles under it (nearest first), or empty when no tiles are under it. What a stand-in asks
## to step to a column whose tile is up, rather than only ever running down the middle.
func tile_columns(point: Vector3) -> Array[Vector3]:
	var deck := native_deck()

	if deck == null or not deck.narrow:
		return tile_columns_script(point)

	var native: Array[Vector3] = []  # perf-lint: allow alloc one list a question, as the caller reads it
	native.assign(Array(deck.table.tile_columns(point)))  # perf-lint: allow alloc one list a question, as the caller reads it
	return WoCourseDeck.same("tile_columns", native, tile_columns_script(point)) if WoCourseDeck.verify else native


## [method tile_columns] in script: the fallback, and the twin the checks hold the native one to.
func tile_columns_script(point: Vector3) -> Array[Vector3]:
	var out: Array[Vector3] = []  # perf-lint: allow alloc the script answer, asked without gs-sim
	_index_kinds()

	for index in _tile_pieces:
		var piece: Dictionary = pieces[index]  # perf-lint: allow untyped_array the script answer, asked without gs-sim
		var spec: Dictionary = piece["spec"]  # perf-lint: allow untyped_array the script answer, asked without gs-sim
		var root: Node3D = piece["node"]
		var local := root.transform.affine_inverse() * point
		var cols := int(spec["cols"])
		var rows := int(spec["rows"])
		var pitch := float(spec["tile"]) + float(spec.get("gap", 0.25))
		var row := int(roundf(local.z / pitch + float(rows - 1) * 0.5))

		if row < 0 or row >= rows or absf(local.y) > 3.0 \
				or absf(local.x) > float(cols) * pitch * 0.5 + 0.5:
			continue

		for col in range(cols):
			var x := (float(col) - float(cols - 1) * 0.5) * pitch
			out.append(root.transform.basis * Vector3(x - local.x, 0.0, 0.0))

		out.sort_custom(func(a: Vector3, b: Vector3) -> bool: return a.length() < b.length())
		return out

	return out


## The grid of tiles under [param point] and the cell there, as `{piece, row, col}` (`piece` an
## index into [member pieces]), or empty off every grid. A point in the gap between two rows
## counts as the nearer one, as [method supported] counts it.
func tile_cell(point: Vector3) -> Dictionary:
	var deck := native_deck()

	if deck == null:
		return tile_cell_script(point)

	var cell: Vector3i = deck.table.tile_cell(point)
	var native := {"piece": cell.x, "row": cell.y, "col": cell.z} if cell.x >= 0 else {}
	return WoCourseDeck.same("tile_cell", native, tile_cell_script(point)) if WoCourseDeck.verify else native


## [method tile_cell] in script: the fallback, and the twin the checks hold the native one to.
func tile_cell_script(point: Vector3) -> Dictionary:  # perf-lint: allow untyped_array the script answer, asked without gs-sim
	_index_kinds()

	for index in _tile_pieces:
		var piece: Dictionary = pieces[index]  # perf-lint: allow untyped_array the script answer, asked without gs-sim
		var spec: Dictionary = piece["spec"]  # perf-lint: allow untyped_array the script answer, asked without gs-sim
		var local := (piece["node"] as Node3D).transform.affine_inverse() * point
		var cols := int(spec["cols"])
		var rows := int(spec["rows"])
		var pitch := float(spec["tile"]) + float(spec.get("gap", 0.25))
		var col := int(roundf(local.x / pitch + float(cols - 1) * 0.5))
		var row := int(roundf(local.z / pitch + float(rows - 1) * 0.5))

		if col >= 0 and col < cols and row >= 0 and row < rows and absf(local.y) < 3.0:
			return {"piece": index, "row": row, "col": col}  # perf-lint: allow alloc the script answer, asked without gs-sim

	return {}  # perf-lint: allow alloc the script answer, asked without gs-sim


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

	if deck == null:
		return tile_column_shift_script(piece_index, point, col)

	var native: Vector3 = deck.table.tile_shift(piece_index, point, col)
	return WoCourseDeck.same("tile_column_shift", native, tile_column_shift_script(piece_index, point, col)) if WoCourseDeck.verify else native


## [method tile_column_shift] in script: the fallback, and the twin the checks hold the native one to.
func tile_column_shift_script(piece_index: int, point: Vector3, col: int) -> Vector3:
	var piece: Dictionary = pieces[piece_index]  # perf-lint: allow untyped_array the script answer, asked without gs-sim
	var spec: Dictionary = piece["spec"]  # perf-lint: allow untyped_array the script answer, asked without gs-sim
	var root: Node3D = piece["node"]
	var local := root.transform.affine_inverse() * point
	var pitch := float(spec["tile"]) + float(spec.get("gap", 0.25))
	var x := (float(col) - float(int(spec["cols"]) - 1) * 0.5) * pitch
	return root.transform.basis * Vector3(x - local.x, 0.0, 0.0)


## Whether a runner at [param from], setting off on [param tick] for [param to] (a tile), can cross every
## row to the far side without standing on a tile that is down, waiting mid-tile where it must.
## The whole crossing, not the next tile (Trapdoor Run); [param slack] (0..1) scales slow speed and margin.
func tile_crossing_clear(from: Vector3, to: Vector3, tick: int, approach_speed: float,
		tile_speed: float, start_delay: float, line: Vector3 = Vector3.ZERO, slack: float = 1.0) -> bool:
	var deck := native_deck()

	if deck == null:
		return tile_crossing_clear_script(from, to, tick, approach_speed, tile_speed, start_delay, line, slack)

	var native: bool = deck.table.crossing_clear(from, to, tick, line,
		deck.pace(approach_speed, tile_speed, start_delay, slack, tile_margin_seconds))
	return WoCourseDeck.same("tile_crossing_clear", native, tile_crossing_clear_script(from, to, tick, approach_speed, tile_speed, start_delay, line, slack)) if WoCourseDeck.verify else native


## [method tile_crossing_clear] in script: the fallback, and the twin the checks hold the native one to.
func tile_crossing_clear_script(from: Vector3, to: Vector3, tick: int, approach_speed: float,
		tile_speed: float, start_delay: float, line: Vector3 = Vector3.ZERO, slack: float = 1.0) -> bool:
	# All of the slow speed and margin before setting off, less once on a crossing that was clear.
	var slow := lerpf(1.0, TILE_SLOW, slack)
	var margin := tile_margin_seconds * slack
	var target := tile_cell(to)

	if target.is_empty():
		return supported(to, tick)

	var piece: Dictionary = pieces[int(target["piece"])]  # perf-lint: allow untyped_array the script answer, asked without gs-sim
	var spec: Dictionary = piece["spec"]  # perf-lint: allow untyped_array the script answer, asked without gs-sim
	var local_from := (piece["node"] as Node3D).transform.affine_inverse() * from
	var cols := int(spec["cols"])
	var rows := int(spec["rows"])
	var tile := float(spec["tile"])
	var pitch := tile + float(spec.get("gap", 0.25))
	var col := int(target["col"])
	var target_row := int(target["row"])
	var target_z := (float(target_row) - float(rows - 1) * 0.5) * pitch

	# Rows are crossed along [param line], else from the runner toward the target row; distances
	# below are along that way, `along` the runner's own.
	var local_line := (piece["node"] as Node3D).transform.basis.inverse() * line
	var step := 1 if target_z > local_from.z else -1
	if absf(local_line.z) > 0.01:
		step = 1 if local_line.z > 0.0 else -1
	var along := local_from.z * float(step)
	var here := int(roundf(local_from.z / pitch + float(rows - 1) * 0.5))
	var on_tile := here >= 0 and here < rows \
		and absf(along - (float(here) - float(rows - 1) * 0.5) * pitch * float(step)) <= pitch * 0.5

	# The rows still to cross from the target row on, nearest first, and where each one's
	# middle is along the way.
	var order: Array[int] = []  # perf-lint: allow alloc the script answer, asked without gs-sim
	var middles: Array[float] = []  # perf-lint: allow alloc the script answer, asked without gs-sim
	for row in range(target_row, rows if step > 0 else -1, step):
		order.append(row * cols + col)
		middles.append((float(row) - float(rows - 1) * 0.5) * pitch * float(step))

	var now := float(tick) / float(maxi(tick_rate, 1))
	var slots := TILE_PLAN_SLOTS
	var dt := 1.0 / float(TILE_PLAN_RATE)
	var half := tile * 0.5

	# The first leg is the question asked: setting off NOW for the middle of the target row, at
	# the approach speed off a deck (maybe slantwise, to a column beside) or off the tile underfoot.
	var near := middles[0] - half
	var across := absf(local_from.x - (float(col) - float(cols - 1) * 0.5) * pitch) if not on_tile else 0.0
	var walked := Vector2(maxf(near - along, 0.0), across).length() if not on_tile else 0.0
	var speed_on := approach_speed if not on_tile else tile_speed
	var fast_on := now + Vector2(maxf(near - PLAYER_RADIUS - along, 0.0), across).length() / speed_on
	var slow_mid := now + start_delay + walked / (approach_speed * slow) \
		+ maxf(middles[0] - maxf(near, along), 0.0) / (tile_speed * slow)

	if on_tile and here != target_row:
		var here_index := here * cols + col
		var leaves := (float(here) - float(rows - 1) * 0.5) * pitch * float(step) + half + PLAYER_RADIUS
		var off := now + start_delay + maxf(leaves - along, 0.0) / (tile_speed * slow)
		if not _tile_up_over(piece, here_index, now, off + margin):
			return false
	elif on_tile:
		fast_on = now

	if not _tile_up_over(piece, order[0], fast_on - margin, slow_mid + margin):
		return false

	# Where the runner can be standing mid-row, by slot from now: 1 where it can be, 2 where it
	# gets there (and runs on without stopping).
	var standing := PackedByteArray()
	standing.resize(slots)
	_tile_stand(piece, order[0], standing, slow_mid - now, now, dt)

	return _tile_cross_rows(piece, order, standing, now, pitch, half, tile_speed, slow, start_delay, margin)

## Walks the rows of a crossing from the first, carrying the slots a runner can be standing in.
## Leaving a middle: onto the next row once its edge can be over it at full speed, off this one
## once past at the slow speed. Getting going counts only after a stop (Trapdoor Run).
func _tile_cross_rows(piece: Dictionary, order: Array[int], standing: PackedByteArray, now: float,
		pitch: float, half: float, tile_speed: float, slow: float, start_delay: float, margin: float) -> bool:
	var slots := standing.size()
	var dt := 1.0 / float(TILE_PLAN_RATE)
	var to_next_fast := maxf(pitch - half - PLAYER_RADIUS - 0.6, 0.0) / tile_speed

	for i in range(order.size()):
		var last := i == order.size() - 1
		var next_standing := PackedByteArray()
		next_standing.resize(slots)
		var any := false

		for k in range(slots):
			if standing[k] == 0:
				continue
			var t := now + float(k) * dt
			var delay := 0.0 if standing[k] == 2 else start_delay
			var off_slow := delay + (half + PLAYER_RADIUS) / (tile_speed * slow)
			var to_mid_slow := delay + pitch / (tile_speed * slow)

			if not _tile_up_over(piece, order[i], t, t + off_slow + margin):
				continue

			if last:
				return true

			if not _tile_up_over(piece, order[i + 1], t + to_next_fast - margin,
					t + to_mid_slow + margin):
				continue

			any = true
			_tile_stand(piece, order[i + 1], next_standing, float(k) * dt + to_mid_slow, now, dt)

		if not any:
			return false
		standing = next_standing

	return false


## Whether column [param col] of the grid of tiles [param piece_index] can be crossed at all, from a
## deck at [param from] to [param to], at any moment of the cycle: [method tile_crossing_clear] at
## every sixteenth of a second of a period, kept. Some columns never are (Trapdoor Run's last grid).
func tile_column_crossable(piece_index: int, col: int, from: Vector3, to: Vector3, approach_speed: float,
		tile_speed: float, start_delay: float, line: Vector3) -> bool:
	var key := "%d/%d" % [piece_index, col]

	if _crossable.has(key):
		return bool(_crossable[key])

	var deck := native_deck()
	var found := false

	if deck == null:
		found = tile_column_crossable_script(piece_index, col, from, to, approach_speed, tile_speed, start_delay, line)
	else:
		found = deck.table.column_crossable(piece_index, col, from, to, line,
			deck.pace(approach_speed, tile_speed, start_delay, 1.0, tile_margin_seconds))
		if WoCourseDeck.verify:
			found = WoCourseDeck.same("tile_column_crossable", found, tile_column_crossable_script(
				piece_index, col, from, to, approach_speed, tile_speed, start_delay, line))

	_crossable[key] = found
	return found


## [method tile_column_crossable] in script, not kept.
func tile_column_crossable_script(piece_index: int, col: int, from: Vector3, to: Vector3, approach_speed: float,
		tile_speed: float, start_delay: float, line: Vector3) -> bool:
	var piece: Dictionary = pieces[piece_index]  # perf-lint: allow untyped_array the script answer, asked without gs-sim
	var lined := from + tile_column_shift(piece_index, from, col)
	var there := to + tile_column_shift(piece_index, to, col)
	var steps := maxi(int(float((piece["spec"] as Dictionary)["period"]) * float(TILE_PLAN_RATE)), 1)

	for step in range(steps):
		var tick := int(float(step) / float(TILE_PLAN_RATE) * float(tick_rate))
		if tile_crossing_clear(lined, there, tick, approach_speed, tile_speed, start_delay, line):
			return true

	return false


## How many slots ahead, and how many a second, [method tile_crossing_clear] looks.
const TILE_PLAN_RATE := 16
const TILE_PLAN_SLOTS := 128


## Whether tile [param index] of [param piece] is up for the whole of [param from]..[param until].
func _tile_up_over(piece: Dictionary, index: int, from: float, until: float) -> bool:
	var spec: Dictionary = piece["spec"]
	var cycle := tile_cycle(spec, index, from)

	if cycle < float(spec["down"]):
		return false

	return (1.0 - cycle) * float(spec["period"]) > until - from


## Marks in [param standing] every slot from [param arrive] seconds after [param now] for as
## long as tile [param index] stays up after it.
func _tile_stand(piece: Dictionary, index: int, standing: PackedByteArray, arrive: float, now: float, dt: float) -> void:
	var spec: Dictionary = piece["spec"]
	var from := maxi(int(ceilf(arrive / dt)), 0)

	if from >= standing.size():
		return

	var at := now + float(from) * dt
	var cycle := tile_cycle(spec, index, at)

	if cycle < float(spec["down"]):
		return

	var up_for := (1.0 - cycle) * float(spec["period"])
	var until := mini(from + int(up_for / dt), standing.size())

	for k in range(from, until):
		standing[k] = maxi(standing[k], 1)

	if until > from:
		standing[from] = 2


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

	if deck == null:
		return tile_dropping_script(piece, sub, tick)

	var native: bool = deck.table.tile_dropping(int((found as Array)[0]), sub, tick)
	return WoCourseDeck.same("tile_dropping", native, tile_dropping_script(piece, sub, tick)) if WoCourseDeck.verify else native


## [method tile_dropping] for tile [param sub] of the grid [param piece], in script.
func tile_dropping_script(piece: Dictionary, sub: int, tick: int) -> bool:  # perf-lint: allow untyped_array the script answer, asked without gs-sim
	var t := float(tick) / float(maxi(tick_rate, 1))
	return tile_warning(piece["spec"], sub, t) > 0.0 or tile_down(piece, sub, t + 0.3)
