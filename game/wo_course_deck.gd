extends RefCounted
## A course's decks in gs-sim: every piece written once per build into `GSSimCourseDeck`, which then answers what
## [WoCourse] works out in script — what is supported, how a carrier moves, the tile grids and their crossings — to the
## same bit. The script answers without the library, or while a developer's script overrides one of [constant HOOKS].

const WoNative := preload("wo_native.gd")
## What the table replaces: a developer's own of any keeps all of it in script.
const HOOKS: PackedStringArray = ["supported", "supported_script", "transform_of", "tile_down", "tile_cycle",
	"tile_warning", "tile_cell", "tile_cell_script", "tile_columns", "tile_columns_script", "tile_column_shift",
	"tile_column_shift_script", "tile_crossing_clear", "tile_crossing_clear_script", "tile_column_crossable",
	"tile_column_crossable_script", "tile_dropping", "tile_dropping_script", "_tile_up_over", "_tile_stand",
	"_tile_cross_rows", "_mix", "_yaw_basis", "_conveyor_basis", "mover_fraction", "seesaw_angle", "carry",
	"carry_script", "_pose_piece", "_place", "spinner_angle", "pendulum_angle", "pusher_extension", "pusher_transform"]
## kind -> the child that moves, for a piece whose own node stays put.
const MOVED_PART: Dictionary[String, NodePath] = {"spinner": ^"Arms", "pendulum": ^"Arm", "pusher": ^"Ram",
	"conveyor": ^"Slats"}
## The most columns a grid may have for the script's sort (an insertion sort up to here) to keep equal ones in order,
## as the native one does.
const STABLE_COLUMNS := 16

## Off: the script for everything.
static var on := true
## Whether every native answer is asked of the script too: a difference is an error and the script's answer wins.
static var verify := false
static var checked := 0
static var differ := 0

var table: Variant = null
## How many pieces the table was written from.
var count := 0
## Whether every grid is within [constant STABLE_COLUMNS].
var narrow := true
## The pieces [method pose] leaves to the script: grids and falls (they swap materials), or all of them with a gs-sim
## that has no `pose`.
var scripted: Array[Dictionary] = []
var _poses := false
var _rate := -1
## `[approach, tile, start delay, slack, margin seconds]`, filled per ask.
var _pace := PackedFloat64Array([0.0, 0.0, 0.0, 0.0, 0.0])
## A grid's tiles by the grid's index in the course's pieces.
var _tiles: Dictionary[int, Array] = {}


## The table for [param course], or null: no library, an override, or a piece gs-sim would not take.
static func make(course: Node3D, pieces: Array[Dictionary]) -> RefCounted:
	if not GSSim.has(&"course_deck") or WoNative.overridden(course, "wo_course.gd", HOOKS, "course deck"):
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


## The tiles of the grid [param piece] in the order they are numbered.
func tiles_of(piece: Dictionary) -> Array[Node3D]:  # perf-lint: allow all the course's own piece row, mixed keys
	var index := int(piece["index"])

	if not _tiles.has(index):
		var out: Array[Node3D] = []  # perf-lint: allow all once a grid, then kept

		for child in (piece["node"] as Node3D).get_children():
			if child is Node3D:
				out.append(child)

		_tiles[index] = out

	return _tiles[index]


## [param native], or the script's answer when [member verify] finds they differ.
static func same(what: String, native: Variant, script: Variant) -> Variant:
	checked += 1

	if native == script:
		return native

	differ += 1
	push_error("WoCourse.%s: native %s, script %s" % [what, native, script])  # perf-lint: allow all a failed check, verify only
	return script


func _write(pieces: Array[Dictionary]) -> bool:
	for piece in pieces:
		if not _add(piece):
			push_error("WoCourse: gs-sim refused piece %s %d; the script keeps the decks" % [piece["kind"], int(piece["index"])])  # perf-lint: allow all a refused piece, once a course
			return false

	count = pieces.size()
	_poses = (table as Object).has_method(&"pose")  # perf-lint: allow dynamic_call once, when the course is built

	for piece in pieces:
		if bool(piece["moving"]) and not (_poses and _drive(piece)):
			scripted.append(piece)

	return true


## Every moving piece gs-sim keeps the node of, placed at [param seconds] in one call.
func pose(seconds: float) -> void:
	if _poses:
		table.pose(seconds)


## Hands the node [param piece] moves to gs-sim. False leaves the piece to the script.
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
			narrow = narrow and int(spec["cols"]) <= STABLE_COLUMNS
			row = PackedFloat64Array([  # perf-lint: allow all once a piece, when the course is built
				float(int(spec["cols"])), float(int(spec["rows"])), float(spec["tile"]), float(spec.get("gap", 0.25)),
				float(spec["period"]), float(spec["down"]), float(int(spec.get("seed", 1))),
			])
		_:
			kind = "other"

	return bool(table.add(kind, frame, row))
