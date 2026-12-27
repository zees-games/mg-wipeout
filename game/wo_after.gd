extends RefCounted
## The after-move of the roster in one gs-sim call ([code]GSSimWipeoutAfter[/code]): ladders, the start pen, carry,
## bounce, wind, lightning and knocks. [code]wo_player._after_tick_script[/code] is the specification, and runs for
## every row when the library is older or a developer's script changes what the call replaces.

const WoCourse := preload("wo_course.gd")
const WoCourseDeck := preload("wo_course_deck.gd")
const WoNative := preload("wo_native.gd")

## What of [code]wo_course.gd[/code] the call does itself.
const COURSE_HOOKS: PackedStringArray = ["ladder_boxes", "confine_to_start", "is_course", "_yaw_basis", "carry",
	"carry_script", "bounce", "wind", "strike", "bot_knock", "knock", "hazards_native", "native_deck"]

var _native: Object = null
var _stage: WoCourse = null
var _stock := false


func _init() -> void:
	if GSSim.has(&"wipeout_after"):
		_native = ClassDB.instantiate(&"GSSimWipeoutAfter")


# hot-script: asks once per stage whether the native call may run
## Whether a run on [param stage] can be asked for now: the library has it, the course's rules are the stock ones and
## nobody is comparing native with script.
func ready(stage: WoCourse) -> bool:
	if _native == null or stage == null or not is_instance_valid(stage):
		return false

	if stage != _stage:
		_stage = stage
		_stock = not WoNative.overridden(stage, "wo_course.gd", COURSE_HOOKS, "course after-move")

	return _stock and not WoCourse.knock_verify and not WoCourseDeck.verify


## Each player's air time, asked before the walk that defers their after-moves.
# native-twin: GSSimWipeoutAfter.begin
func begin(players: Array) -> PackedFloat64Array:  # perf-lint: allow untyped_array Dictionary.values()
	return _native.call(&"begin", players)  # perf-lint: allow dynamic_call the library is optional


## The after-move of [param players] on the stage [method ready] was last asked about. [param airborne] is
## [method begin]'s answer, or empty from inside a player's own tick. The numbers of the rows left to the script come
## back: all of them when the course has no native tables.
# native-twin: GSSimWipeoutAfter.run
func run(players: Array, tick: int, airborne: PackedFloat64Array) -> PackedInt32Array:  # perf-lint: allow untyped_array Dictionary.values()
	# Asked for every time: they are where the tick rate and the culling reach gs-sim.
	var hazards: Variant = _stage.hazards_native()
	var deck := _stage.native_deck()

	if hazards != null and deck != null:
		return _native.call(&"run", players, _stage, deck.table, hazards, _stage.ladder_boxes(),  # perf-lint: allow dynamic_call the library is optional
			GSLoadGate.SETTLING_META, tick, airborne)

	var left := PackedInt32Array()

	for i in players.size():
		if airborne.is_empty() or players[i].controller.after_due:
			players[i].controller.after_due = false
			left.append(i)

	return left


# hot-script: the roster walk itself; moving it is gs-player-controller's roster lanes
## The world's walk: every player simulates, then the after-moves left due run in one call, and the rows that call
## names back run in script.
func step_roster(stage: WoCourse, movers: Array, walk: RefCounted, tick: int, delta: float) -> void:  # perf-lint: allow untyped_array Dictionary.values()
	var batched := ready(stage)
	var airborne := begin(movers) if batched else PackedFloat64Array()

	for mover in movers:
		mover.walk = walk
		mover.controller.after_batched = batched and mover.after_stock
		mover.simulate(tick, delta)

	if not batched:
		return

	for i in run(movers, tick, airborne):
		var mover: Node3D = movers[i]
		var state: GSFpsState = mover.controller.state
		var mode := state.mode
		mover._after_tick_script(tick, state)
		# The tick counted its air time on the mode the motor left, before the course changed it.
		if state.mode != mode:
			state.airborne_time = airborne[i] + mover.delta_for_tick() if state.mode == GSFpsState.Mode.AIR else 0.0

	for mover in movers:
		mover.controller.after_batched = false
