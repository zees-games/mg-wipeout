extends "wo_course_route.gd"
## The course's zones (kill boxes, teleport pads, checkpoints, the finish) asked once a tick for every runner through
## gs-sim's `GSSimZones`. The script's own [method in_kill], [method teleport_at], [method checkpoint_at] and
## [method in_finish] answer without the library, when a developer overrides one, or for a runner moved since the ask.

enum Zone { KILL, TELEPORT, CHECKPOINT, FINISH }

const ZONES: PackedInt32Array = [Zone.KILL, Zone.TELEPORT, Zone.CHECKPOINT, Zone.FINISH]
const ZONE_HOOKS: PackedStringArray = ["in_kill", "teleport_at", "checkpoint_at", "in_finish", "is_course", "_inside",
	"_yaw_basis"]
## A gate is asked about a runner's middle.
const GATE_LIFT := Vector3(0.0, 0.9, 0.0)

static var native_zones := true
## Whether every native answer is asked of the script too: a difference is an error and the script's answer wins.
static var zones_verify := false
static var zones_checked := 0
static var zones_differ := 0

var _zones: Variant = null
## The count of pieces the table was written from; -1 before the first ask.
var _zones_for := -1
## Where each teleport of the table sends a runner, as [method teleport_at] says it.
var _sent: Array[Array] = []
## This tick's runners, in the players' order, and the first zone of each kind holding them.
var _asked_feet := PackedVector3Array()
var _asked := PackedInt32Array()


func clear(keep_toys: bool = false) -> void:
	super(keep_toys)
	_zones = null
	_zones_for = -1
	_sent = []
	_asked_feet = PackedVector3Array()


## Asks where every one of [param players] is, for [method kills] and the rest to read by seat (its place in the order).
func ask_zones(players: Array[Variant]) -> void:
	var feet := PackedVector3Array()

	if zones_native() != null:
		# A plain Node: the player's own script preloads the course.
		for player: Node in players:
			feet.append(player.controller.state.position)

	ask_points(feet)


## [method ask_zones] for runners standing at [param feet].
func ask_points(feet: PackedVector3Array) -> void:
	var table: Variant = zones_native()
	_asked_feet = feet if table != null else PackedVector3Array()

	if not _asked_feet.is_empty():
		_asked = table.first_in(_asked_feet, ZONES)


## [method in_kill] for the runner in [param seat] of the last [method ask_zones].
func kills(seat: int, feet: Vector3) -> bool:
	if not _is_asked(seat, feet):
		return in_kill(feet)

	var inside := _asked[seat * ZONES.size() + Zone.KILL] >= 0
	return _verified(&"in_kill", feet, inside) if zones_verify else inside


## [method teleport_at] for that runner.
func sends(seat: int, feet: Vector3) -> Array[Variant]:
	if not _is_asked(seat, feet):
		return teleport_at(feet)

	var pad := _asked[seat * ZONES.size() + Zone.TELEPORT]
	var sent: Array[Variant] = _sent[pad] if pad >= 0 else []
	return _verified(&"teleport_at", feet, sent) if zones_verify else sent


## [method checkpoint_at] for that runner.
func crosses(seat: int, feet: Vector3) -> int:
	if not _is_asked(seat, feet):
		return checkpoint_at(feet)

	var gate := _asked[seat * ZONES.size() + Zone.CHECKPOINT]
	return _verified(&"checkpoint_at", feet, gate) if zones_verify else gate


## [method in_finish] for that runner.
func finishes(seat: int, feet: Vector3) -> bool:
	if not _is_asked(seat, feet):
		return in_finish(feet)

	var inside := _asked[seat * ZONES.size() + Zone.FINISH] >= 0
	return _verified(&"in_finish", feet, inside) if zones_verify else inside


## The zone table for the course as built, or null: no library, [member native_zones] off, or a script overrides a zone.
func zones_native() -> Variant:
	if not native_zones:
		return null

	if _zones_for != pieces.size():
		_zones_for = pieces.size()
		_zones = _make_zones()

	return _zones


## Whether the last ask had this runner at [param feet]: a throw, a kill or a restart since then moves it.
func _is_asked(seat: int, feet: Vector3) -> bool:
	return seat < _asked_feet.size() and _asked_feet[seat] == feet


func _verified(method: StringName, feet: Vector3, native: Variant) -> Variant:
	var script: Variant = call(method, feet) # perf-lint: allow dynamic_call zones_verify only
	zones_checked += 1

	if script != native:
		zones_differ += 1
		push_error("WoCourse.%s: native %s, script %s at %s" % [method, native, script, feet]) # perf-lint: allow string_build a failed check, zones_verify only

	return script


func _make_zones() -> Variant:
	if not GSSim.has(&"zones") or WoNative.overridden(self, "wo_course.gd", ZONE_HOOKS, "course zones"):
		return null

	var table: Variant = ClassDB.instantiate(&"GSSimZones")
	_sent = []

	for piece: Dictionary in pieces:
		var spec := piece["spec"] as Dictionary

		match str(piece["kind"]):
			"kill":
				var tall := (spec["size"] as Vector3).y * 0.5
				_add_zone(table, Zone.KILL, spec, -tall, tall)
			"teleport":
				var top := (spec["size"] as Vector3).y * 0.5
				_add_zone(table, Zone.TELEPORT, spec, top - 0.3, top + 1.0)
				_sent.append([spec["to"], float(spec.get("heading", 0.0))])

	for gate: Dictionary in doc.get("checkpoints", []):
		_add_zone(table, Zone.CHECKPOINT, gate, -0.5, (gate["size"] as Vector3).y)

	if is_course():
		var finish := doc["finish"] as Dictionary
		_add_zone(table, Zone.FINISH, finish, -0.5, (finish["size"] as Vector3).y)

	table.set_lift(Zone.CHECKPOINT, GATE_LIFT)
	table.set_lift(Zone.FINISH, GATE_LIFT)
	return table


## Writes [param spec]'s turned box into [param table], [param low] to [param high] over its own origin.
func _add_zone(table: Object, zone: Zone, spec: Dictionary, low: float, high: float) -> void: # perf-lint: allow untyped_array a document's own
	var size: Vector3 = spec["size"]
	var turn := _yaw_basis(float(spec["yaw"])).inverse()
	table.add_zone(zone, turn, spec["at"], PackedFloat64Array([ # perf-lint: allow alloc once per built course
		-size.x * 0.5, low, -size.z * 0.5, size.x * 0.5, high, size.z * 0.5]))
