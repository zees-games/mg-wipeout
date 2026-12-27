extends RefCounted
## The after-move of the roster in one gs-sim call ([code]GSSimWipeoutAfter[/code]): ladders, the start pen, carry,
## bounce, wind, lightning and knocks. A rule a developer's script replaces on the course is asked of the course.

const WoCourse := preload("wo_course.gd")
const WoNative := preload("wo_native.gd")

## The course's rules a script may replace, in the order of the call's `overridden` bits.
const RULES: Array[Array] = [["confine_to_start", "is_course"], ["carry"], ["bounce"], ["wind"], ["strike"],
	["knock"]]

var _native: Object = null
var _stage: WoCourse = null
var _overridden := 0


func _init() -> void:
	if GSSim.has(&"wipeout_after"):
		_native = ClassDB.instantiate(&"GSSimWipeoutAfter")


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


## The world's walk: every player simulates, then the after-moves left due run in one call.
func step_roster(stage: WoCourse, movers: Array, walk: RefCounted, tick: int, delta: float) -> void:  # perf-lint: allow untyped_array Dictionary.values()
	var batched := _native != null and stage != null
	var airborne: PackedFloat64Array = _native.call(&"begin", movers) if batched else PackedFloat64Array()  # perf-lint: allow dynamic_call the library is optional

	for mover in movers:
		mover.walk = walk
		mover.controller.after_batched = batched and mover.after_stock
		mover.simulate(tick, delta)

	if batched and not movers.is_empty():
		run(movers, stage, tick, airborne)

	for mover in movers:
		mover.controller.after_batched = false
