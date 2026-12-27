extends RefCounted
## A course's decks in gs-sim: every piece written once per build into `GSSimCourseDeck`, which then moves the pieces and
## answers what [WoCourse] asks of them: what is supported, how a carrier moves, the tile grids and their crossings.

const WoTextures := preload("wo_textures.gd")
## kind -> the child that moves, for a piece whose own node stays put.
const MOVED_PART: Dictionary[String, NodePath] = {"spinner": ^"Arms", "pendulum": ^"Arm", "pusher": ^"Ram",
	"conveyor": ^"Slats"}

var table: Variant = null
## How many pieces the table was written from.
var count := 0
var _rate := -1
## `[approach, tile, start delay, slack, margin seconds]`, filled per ask.
var _pace := PackedFloat64Array([0.0, 0.0, 0.0, 0.0, 0.0])


## The table of [param pieces], or null: no library, or a piece gs-sim would not take.
static func make(pieces: Array[Dictionary]) -> RefCounted:
	if not GSSim.has(&"course_deck"):
		return null

	var deck := new()
	deck.table = ClassDB.instantiate(&"GSSimCourseDeck")
	return deck if deck.table != null and deck._write(pieces) else null


static func _yaw(degrees: float) -> Basis:
	return Basis(Vector3.UP, deg_to_rad(degrees))


func set_rate(rate: int) -> void:
	if _rate != rate:
		_rate = rate
		table.set_tick_rate(rate)


func pace(approach: float, tile: float, start_delay: float, slack: float, margin: float) -> PackedFloat64Array:
	_pace[0] = approach
	_pace[1] = tile
	_pace[2] = start_delay
	_pace[3] = slack
	_pace[4] = margin
	return _pace


func _write(pieces: Array[Dictionary]) -> bool:
	for piece in pieces:
		if not _add(piece):
			push_error("WoCourse: gs-sim refused piece %s %d; this course has no decks" % [piece["kind"], int(piece["index"])])  # perf-lint: allow all a refused piece, once a course
			return false

	count = pieces.size()

	for piece in pieces:
		if bool(piece["moving"]) and not _drive(piece):
			push_error("WoCourse: gs-sim cannot move piece %s %d" % [piece["kind"], int(piece["index"])])  # perf-lint: allow all a refused piece, once a course

	return true


## Every moving piece placed at [param seconds] in one call.
func pose(seconds: float) -> void:
	table.pose(seconds)


## Hands the node [param piece] moves to gs-sim. False for a piece it cannot move.
func _drive(piece: Dictionary) -> bool:  # perf-lint: allow untyped_array once a piece, when the course is built
	var spec: Dictionary = piece["spec"]  # perf-lint: allow untyped_array once a piece, when the course is built
	var kind: String = piece["kind"]
	var node: Node3D = piece["node"]

	if node != null and MOVED_PART.has(kind):
		node = node.get_node_or_null(MOVED_PART[kind]) as Node3D  # perf-lint: allow node_lookup once a piece, when the course is built

	if node == null:
		return false

	var phase := float(spec.get("phase", 0.0))
	var row := PackedFloat64Array()

	match kind:
		"mover", "turntable", "roller", "seesaw":
			kind = "piece"
		"conveyor":
			var size: Vector3 = spec["size"]
			kind = "slats"
			row = [size.y, size.z, float(spec["speed"])]  # perf-lint: allow alloc once a piece, when the course is built
		"spinner":
			row = [float(spec["speed"]), phase]  # perf-lint: allow alloc once a piece, when the course is built
		"pendulum":
			row = [float(spec["swing"]), float(spec["period"]), phase]  # perf-lint: allow alloc once a piece, when the course is built
		"pusher":
			var at: Vector3 = spec["at"]
			row = [at.x, at.y, at.z, float(spec.get("yaw", 0.0)),  # perf-lint: allow alloc once a piece, when the course is built
				float(spec["reach"]), float(spec["period"]), phase, float(spec.get("duty", 0.35))]
		"fall":
			var size: Vector3 = spec["size"]
			row = [size.y, float(spec["period"]), phase, float(spec.get("duty", 0.4))]  # perf-lint: allow alloc once a piece, when the course is built
		"tiles":
			return table.drive_tiles(int(piece["index"]), node, WoTextures.surface(WoTextures.Role.HAZARD, true))
		_:
			return false

	return table.drive(int(piece["index"]), node, kind, row)


func _add(piece: Dictionary) -> bool:  # perf-lint: allow all once a piece, when the course is built
	var spec: Dictionary = piece["spec"]  # perf-lint: allow all once a piece, when the course is built
	var kind := str(piece["kind"])  # perf-lint: allow all once a piece, when the course is built
	var node: Node3D = piece["node"]
	var own := node.transform if node != null else Transform3D.IDENTITY
	var phase := float(spec.get("phase", 0.0))
	var yaw := float(spec.get("yaw", 0.0))
	var frame := Transform3D.IDENTITY
	var row := PackedFloat64Array()  # perf-lint: allow all once a piece, when the course is built

	match kind:
		"box", "ramp", "bouncer", "teleport":
			var size: Vector3 = spec["size"]
			kind = "box"
			frame = own
			row = PackedFloat64Array([size.x, size.y, size.z])  # perf-lint: allow all once a piece, when the course is built
		"conveyor":
			var size: Vector3 = spec["size"]
			frame = own
			row = PackedFloat64Array([size.x, size.y, size.z, float(spec["speed"]), yaw, float(spec.get("pitch", 0.0))])  # perf-lint: allow all once a piece, when the course is built
		"mover":
			var size: Vector3 = spec["size"]
			var to: Vector3 = spec["to"]
			frame = Transform3D(_yaw(yaw), spec["from"])
			row = PackedFloat64Array([size.x, size.y, size.z, to.x, to.y, to.z, float(spec["period"]), phase])  # perf-lint: allow all once a piece, when the course is built
		"turntable":
			frame = Transform3D(_yaw(yaw), spec["at"])
			row = PackedFloat64Array([float(spec["radius"]), float(spec["speed"]), phase])  # perf-lint: allow all once a piece, when the course is built
		"roller":
			frame = Transform3D(_yaw(yaw), spec["at"])
			row = PackedFloat64Array([float(spec["speed"]), phase])  # perf-lint: allow all once a piece, when the course is built
		"seesaw":
			var size: Vector3 = spec["size"]
			frame = Transform3D(_yaw(yaw), spec["at"])
			row = PackedFloat64Array([size.x, size.y, size.z, float(spec["amplitude"]), float(spec["period"]), phase])  # perf-lint: allow all once a piece, when the course is built
		"cylinder", "ball":
			frame = Transform3D(Basis.IDENTITY, spec["at"])
			row = PackedFloat64Array([float(spec["radius"])])  # perf-lint: allow all once a piece, when the course is built
		"tiles":
			frame = own
			row = PackedFloat64Array([  # perf-lint: allow all once a piece, when the course is built
				float(int(spec["cols"])), float(int(spec["rows"])), float(spec["tile"]), float(spec.get("gap", 0.25)),
				float(spec["period"]), float(spec["down"]), float(int(spec.get("seed", 1))),
			])
		_:
			kind = "other"

	return bool(table.add(kind, frame, row))
