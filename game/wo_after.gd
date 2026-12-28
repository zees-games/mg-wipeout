extends RefCounted
## The after-move of the roster in one gs-sim call ([code]GSSimWipeoutAfter[/code]): ladders, the start pen, carry,
## bounce, wind, lightning and knocks. A rule a developer's script replaces on the course is asked of the course.

const WoCourse := preload("wo_course.gd")
const WoNative := preload("wo_native.gd")
const ROSTER_ROWS := "res://addons/gs_player_controller/fp/nodes/gs_fps_roster_rows.gd"

## The course's rules a script may replace, in the order of the call's `overridden` bits.
const RULES: Array[Array] = [["confine_to_start", "is_course"], ["carry"], ["bounce"], ["wind"], ["strike"],
	["knock"]]

var _native: Object = null
var _stage: WoCourse = null
var _overridden := 0
var _rows: RefCounted = null
## Who has a row, in the rows' order.
var _seated: Array = []  # perf-lint: allow untyped_array Dictionary.values()


func _init() -> void:
	if GSSim.has(&"wipeout_after"):
		_native = ClassDB.instantiate(&"GSSimWipeoutAfter")

	if ResourceLoader.exists(ROSTER_ROWS):
		_rows = (load(ROSTER_ROWS) as GDScript).new()


## The after-move of [param players] on [param stage]. [param airborne] is their air time before a walk that left the
## after-moves due, or empty from inside a player's own tick.
func run(players: Array, stage: WoCourse, tick: int, airborne: PackedFloat64Array) -> void:  # perf-lint: allow untyped_array Dictionary.values()
	if _native == null or stage == null or not is_instance_valid(stage):
		return

	if stage != _stage:
		_stage = stage
		_overridden = 0

		for i in RULES.size():
			if WoNative.overridden(stage, "wo_course.gd", PackedStringArray(RULES[i]), "course after-move"):
				_overridden |= 1 << i

	# Asked for every time: they are where the tick rate and the culling reach gs-sim.
	var hazards: Variant = stage.hazards_native()
	var deck := stage.native_deck()

	if hazards != null and deck != null:
		_native.call(&"run", players, stage, deck.table, hazards, stage.ladder_boxes(),  # perf-lint: allow dynamic_call the library is optional
			GSLoadGate.SETTLING_META, tick, airborne, _overridden)


## The world's walk: gs-sim gathers who moves ([code]GSSimWipeoutAfter.gather[/code]: keys read, after-moves left due),
## one call of gs-player-controller's roster rows walks them, and the after-moves run in one call. Nobody moves
## without the addon's rows or gs-sim.
func step_roster(stage: WoCourse, players: Dictionary, tick: int, delta: float) -> void:  # perf-lint: allow untyped_array the game's own table
	if _native == null or _rows == null or players.is_empty():
		return

	var movers := players.values()

	if movers != _seated:
		_seat(movers)

	if not _rows.call(&"ready"):  # perf-lint: allow dynamic_call an addon script older pins lack; once a tick
		return

	var batched := stage != null
	var gathered: Array = _native.call(&"gather", movers, batched, tick, delta)  # perf-lint: allow dynamic_call the library is optional
	_rows.on = gathered[0]
	_rows.call(&"tick", tick, delta)  # perf-lint: allow dynamic_call an addon script older pins lack; once a tick

	if batched:
		run(movers, stage, tick, gathered[1])

	_native.call(&"release", movers)  # perf-lint: allow dynamic_call the library is optional


# hot-script: runs once after a join or a leave, not per tick
func _seat(movers: Array) -> void:  # perf-lint: allow untyped_array Dictionary.values()
	_seated = movers
	var controllers: Array[GSFpsController] = []  # perf-lint: allow alloc once per join
	var nodes: Array[Node3D] = []  # perf-lint: allow alloc once per join

	for player: Node3D in movers:
		nodes.append(player)
		controllers.append(player.get(&"controller"))

	_rows.call(&"set_rows", controllers, nodes)  # perf-lint: allow dynamic_call an addon script older pins lack; once per join
