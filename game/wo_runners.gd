extends RefCounted
## The stand-ins, run by gs-sim's `GSSimWipeoutRunners`: one call a tick reads everybody, decides and writes each
## stand-in's command. This file hands it the course, the rules and the draws; the numbers are [WoRacer]'s and gs-bot's.

const WoPlayer := preload("wo_player.gd")
const WoCourse := preload("wo_course.gd")

## The draws a stand-in makes, in the order gs-sim takes them.
const DRAWS: Array[StringName] = [&"bot_skill", &"bot_fumble", &"bot_rash", &"bot_timing", &"bot_hop", &"bot_risk"]

const SKILLS: PackedStringArray = ["fumble", "rash", "timing", "landing", "hop_miss", "risk", "variety", "recover"]

## Ticks between two reads of the rules and the skill columns: a cvar an operator turns is followed within a quarter second.
const TUNE_EVERY := 16

var _native: RefCounted = null
var _stage: WoCourse = null
## The course was built again since gs-sim was given it.
var _rebuilt := true
var _tuned_at := -1
var _random_from: Object = null


func _init() -> void:
	if GSSim.has(&"wipeout_runners"):
		_native = ClassDB.instantiate(&"GSSimWipeoutRunners")
		_native.call(&"made_by", _made)  # perf-lint: allow dynamic_call the library is optional


## What gs-sim asks once for a new stand-in: the commands it writes in turn, and the key its aim draws from.
static func _made(entity_id: int) -> Array:  # perf-lint: allow untyped_array two commands and a key, once a stand-in
	return [GSFpsCommand.new(), GSFpsCommand.new(), GSRandomStream.new(entity_id).stream(&"gs_bot_aim")._key]


## Brings the course, the rules and the draws up to date.
func _ready_for(game: Node3D) -> bool:
	if _native == null:
		return false

	if game.stage != _stage:
		if _stage != null and is_instance_valid(_stage) and _stage.built.is_connected(_on_built):
			_stage.built.disconnect(_on_built)
		_stage = game.stage
		if _stage != null:
			_stage.built.connect(_on_built)
		_rebuilt = true

	if _rebuilt and _stage != null:
		_rebuilt = false
		_tuned_at = -1
		_native.call(&"course", _stage.route(), _stage.high_hubs(), _stage.high_reach())  # perf-lint: allow dynamic_call the library is optional

	if game.random != null and game.random != _random_from:
		_random_from = game.random
		var keys := PackedInt64Array()
		for name in DRAWS:
			keys.append(game.random.stream(name)._key)
		_native.call(&"drawn_from", keys)  # perf-lint: allow dynamic_call the library is optional

	var now: int = game.current_tick()
	if _tuned_at < 0 or now < _tuned_at or now - _tuned_at >= TUNE_EVERY:
		_tuned_at = now
		tune(game)
	return true


func _on_built() -> void:
	_rebuilt = true


## Hands gs-sim the rules, the racing columns and the aim. Called by itself; a suite that turns one and looks at once calls it.
func tune(game: Node3D) -> void:
	if _native == null or game.racer == null or game.config == null:
		return

	var config: Variant = game.config
	var racer: Variant = game.racer
	var skill := PackedFloat64Array()
	for field in SKILLS:
		skill.append(racer.value(field))
	skill.append(racer.reaction())
	var aim := GSBotSettings.of(game).profile
	_native.call(&"tune",  # perf-lint: allow dynamic_call the library is optional
		PackedFloat64Array([config.run_speed, config.walk_speed_scale, config.gravity, config.jump_height,
			config.bot_hop_speed, config.bot_ground_brake, config.bot_tile_start_seconds, config.bot_tile_margin_seconds]),
		skill,
		PackedFloat64Array([aim.prediction, aim.track_lag, aim.overshoot, aim.aim_floor, aim.aim_settle, aim.fire_cone,
			aim.turn_smooth, aim.turn_rate, aim.max_range, aim.burst_range, aim.burst, aim.burst_pause, aim.reaction,
			aim.react_jitter, aim.notice, aim.aim_error, aim.memory]))


## Every stand-in's command for this tick, applied. [param mode]: 0 nobody moves, 1 a course, 2 a final death.
## Returns the [WoPlayer]s on a course that gives no route, whom [WoIoBot] steers.
func run(game: Node3D, mode: int) -> Array:  # perf-lint: allow untyped_array players the script steers, empty on a routed course
	if not _ready_for(game) or _stage == null:
		return []

	# Asked for every time: they are where the tick rate and the culling reach gs-sim.
	var deck := _stage.native_deck()
	return _native.call(&"run", game.players, _stage, deck.table if deck != null else null, _stage.hazards_native(),  # perf-lint: allow dynamic_call the library is optional
		game.sides, game.pickups, game.props, game.current_tick(), game.tick_rate, game.round_number, mode)


## One tick of [param id]'s aim at [param target] from where [param command] looks, for the suites: whether it fired.
func aim_once(game: Node3D, id: StringName, target: StringName, command: GSFpsCommand) -> bool:
	return _ready_for(game) and bool(_native.call(&"aim_once", game.players, id, target, command,  # perf-lint: allow dynamic_call the library is optional
		game.current_tick(), game.tick_rate, game.round_number))


## [param id] fell and stands at [param at] again: it carries on from the nearest route point after a moment.
func fell(game: Node3D, id: StringName, at: Vector3) -> void:
	if _ready_for(game):
		_native.call(&"fell", id, at, game.current_tick(), game.tick_rate)  # perf-lint: allow dynamic_call the library is optional


## A teleport put [param id] at [param at]: it carries on from the nearest route point.
func sent(game: Node3D, id: StringName, at: Vector3) -> void:
	if _ready_for(game):
		_native.call(&"sent", id, at)  # perf-lint: allow dynamic_call the library is optional


## A new round or course: [param player] starts the route again.
func restart(game: Node3D, player: WoPlayer) -> void:
	if _native != null:
		_native.call(&"restart", player.player_id, int(player.entity_id), game.round_number)  # perf-lint: allow dynamic_call the library is optional


func forget(id: StringName) -> void:
	if _native != null:
		_native.call(&"forget", id)  # perf-lint: allow dynamic_call the library is optional


## See [method WoGame.race_order].
func race_order(game: Node3D) -> Array[StringName]:
	var order: Array[StringName] = []
	if _ready_for(game):
		order.assign(_native.call(&"race_order", game.players))  # perf-lint: allow dynamic_call the library is optional
	return order


## The route point [param id] runs for, -1 for nobody. For the tools and the suites.
func route_of(id: StringName) -> int:
	return int(_native.call(&"route_of", id)) if _native != null else -1  # perf-lint: allow dynamic_call the library is optional


## The ticks [param id] has waited at its point.
func wait_of(id: StringName) -> int:
	return int(_native.call(&"wait_of", id)) if _native != null else 0  # perf-lint: allow dynamic_call the library is optional


## [param id]'s own share of the racing mistakes ([method WoRacer.factor]).
func factor_of(id: StringName) -> float:
	return float(_native.call(&"factor_of", id)) if _native != null else 1.0  # perf-lint: allow dynamic_call the library is optional
