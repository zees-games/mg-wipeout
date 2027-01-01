extends "wo_course_route.gd"
## The course's zones (kill boxes, teleport pads, checkpoints, the finish), all in gs-sim's `GSSimZones`. The tick's
## scan of the runners reads that table itself (`GSSimWipeoutWatch`); a developer's [method in_kill],
## [method teleport_at], [method checkpoint_at] or [method in_finish] is asked instead.

enum Zone { KILL, TELEPORT, CHECKPOINT, FINISH }

const ZONES: PackedInt32Array = [Zone.KILL, Zone.TELEPORT, Zone.CHECKPOINT, Zone.FINISH]
const ZONE_HOOKS: PackedStringArray = ["in_kill", "teleport_at", "checkpoint_at", "in_finish"]
## A gate is asked about a runner's middle.
const GATE_LIFT := Vector3(0.0, 0.9, 0.0)

var _zones: Variant = null
## The count of pieces the table was written from; -1 before the first ask.
var _zones_for := -1
## Whether a developer's script answers for a zone: every runner is then asked one at a time.
## Whether a developer's script answers for one of the zones: gs-sim then asks the course itself. Said by [method
## zones_native].
var zones_own := false
## Where each teleport of the table sends a runner, as [method teleport_at] says it; the last is nowhere, which -1 reads.
var _sent: Array[Array] = [[]]


func build(p_doc: Dictionary) -> GSResult:
	var built := super.build(p_doc)
	if built.ok:
		var _initial_zones: Variant = zones_native()
	return built


func clear(keep_toys: bool = false) -> void:
	super(keep_toys)
	_zones = null
	_zones_for = -1
	_sent = [[]]


## Whether [param feet] are in a `kill` piece: a drowning as the water's, for a pit with a floor.
# hot-script: hook the native tick asks it only where a game overrides it. Per-tick work here: WRITE IT IN RUST.
func in_kill(feet: Vector3) -> bool:
	return _zone_at(Zone.KILL, feet) >= 0


## Where a teleport pad under [param feet] sends a runner: `[position, heading]`, or empty.
# hot-script: hook the native tick asks it only where a game overrides it. Per-tick work here: WRITE IT IN RUST.
func teleport_at(feet: Vector3) -> Array[Variant]:
	return _sent[_zone_at(Zone.TELEPORT, feet)]


## Which checkpoint volume [param feet] is inside, or -1.
# hot-script: hook the native tick asks it only where a game overrides it. Per-tick work here: WRITE IT IN RUST.
func checkpoint_at(feet: Vector3) -> int:
	return _zone_at(Zone.CHECKPOINT, feet)


# hot-script: hook the native tick asks it only where a game overrides it. Per-tick work here: WRITE IT IN RUST.
func in_finish(feet: Vector3) -> bool:
	return _zone_at(Zone.FINISH, feet) >= 0


## The zone table for the course as built, or null without the library.
func zones_native() -> Variant:
	if _zones_for != pieces.size():
		_zones_for = pieces.size()
		_zones = _make_zones()

	return _zones


## [method teleport_at] for a runner gs-sim found on [param pad].
func on_pad(pad: int, feet: Vector3) -> Array[Variant]:
	return teleport_at(feet) if zones_own else _sent[pad]


# native-twin: GSSimZones.first_at
func _zone_at(zone: Zone, feet: Vector3) -> int:
	var table: Variant = zones_native()
	return table.first_at(zone, feet) if table != null else -1


func _make_zones() -> Variant:
	if not GSSim.has(&"zones"):
		return null

	zones_own = WoNative.overridden(self, "wo_course.gd", ZONE_HOOKS, "course zones")

	var table: Variant = ClassDB.instantiate(&"GSSimZones")
	_sent = [[]]

	for piece: Dictionary in pieces:
		var spec := piece["spec"] as Dictionary

		match str(piece["kind"]):
			"kill":
				var tall := (spec["size"] as Vector3).y * 0.5
				_add_zone(table, Zone.KILL, spec, -tall, tall)
			"teleport":
				var top := (spec["size"] as Vector3).y * 0.5
				_add_zone(table, Zone.TELEPORT, spec, top - 0.3, top + 1.0)
				_sent.insert(_sent.size() - 1, [spec["to"], float(spec.get("heading", 0.0))])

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
