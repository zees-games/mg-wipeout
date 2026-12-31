extends RefCounted
## The stand-ins, run by gs-sim's `GSSimWipeoutRunners`: one call a tick reads everybody, decides and writes each
## stand-in's command. This file hands it the course, the rules and the draws; the numbers are [WoRacer]'s and gs-bot's.

const WoPlayer := preload("wo_player.gd")
const WoCourse := preload("wo_course.gd")

## The draws a stand-in makes, in the order gs-sim takes them.
const DRAWS: Array[StringName] = [&"bot_skill", &"bot_fumble", &"bot_rash", &"bot_timing", &"bot_hop", &"bot_risk"]

## What [method _on_due] hands over when it is another object.
const WATCHED: PackedStringArray = ["stage", "random"]

## The answers when there is nothing to run.
const NOBODY: Array[StringName] = []
const NO_WALKERS: Array[Variant] = []

## Ticks between two reads of the rules and the skill columns: a cvar an operator turns is followed within a quarter second.
const TUNE_EVERY := 16

var _native: RefCounted = null
var _stage: WoCourse = null
## The course was built again since gs-sim was given it.
var _rebuilt := true
## Asks once a call whether [method _on_due] has anything to hand over.
var _due: RefCounted = null
var _random_from: Object = null


func _init() -> void:
	if GSSim.has(&"wipeout_runners"):
		_native = ClassDB.instantiate(&"GSSimWipeoutRunners")
		_native.made_by(_make_mind)
		_due = ClassDB.instantiate(&"GSSimDueWatch")
		_due.watch(WATCHED)


## What gs-sim asks once for a new stand-in: the commands it writes in turn, and the key its aim draws from.
static func _make_mind(entity_id: int) -> Array[Variant]:
	return [GSFpsCommand.new(), GSFpsCommand.new(), GSRandomStream.new(entity_id).stream(&"gs_bot_aim")._key]


## Stage construction writes the static route and the random keys before the first tick.
func prepare(game: Node3D) -> void:
	if _native != null:
		_on_due(game)


## Brings the course, the rules and the draws up to date.
# native-twin: GSSimDueWatch.due
func _ready_for(game: Node3D) -> bool:
	if _native != null and _due.due(game, game.current_tick(), TUNE_EVERY):
		_on_due(game)
	return _native != null


## Another course, other draws, or a quarter second: gs-sim is given what changed.
func _on_due(game: Node3D) -> void:
	if game.stage != _stage:
		if _stage != null and is_instance_valid(_stage) and _stage.built.is_connected(_on_built):
			_stage.built.disconnect(_on_built)
		_stage = game.stage
		if _stage != null:
			_stage.built.connect(_on_built)
		_rebuilt = true

	if _rebuilt and _stage != null:
		_rebuilt = false
		_native.course(_stage.route(), _stage.build_high_hubs(), _stage.build_high_reach())

	if game.random != null and game.random != _random_from:
		_random_from = game.random
		var keys := PackedInt64Array()
		for name in DRAWS:
			keys.append(game.random.stream(name)._key)
		_native.drawn_from(keys)

	tune(game)


func _on_built() -> void:
	_rebuilt = true
	_due.again()


## Hands gs-sim the rules, the racing columns and the aim. Called by itself; a suite that turns one and looks at once calls it.
# native-twin: GSSimWipeoutRunners.tune_from
func tune(game: Node3D) -> void:
	if _native != null and game.racer != null and game.config != null:
		_native.tune_from(game.config, game.racer, GSBotSettings.of(game).profile)


## Every stand-in's command for this tick, applied. [param mode]: 0 nobody moves, 1 a course, 2 a final death.
## Returns the [WoPlayer]s on a course that gives no route, whom [WoIoBot] steers.
# native-twin: GSSimWipeoutRunners.run
func run(game: Node3D, mode: int) -> Array[Variant]:
	if not _ready_for(game) or _stage == null:
		return NO_WALKERS

	# Asked for every time: they are where the tick rate and the culling reach gs-sim.
	var deck := _stage.native_deck()
	return _native.run(game.players, _stage, deck.table if deck != null else null, _stage.hazards_native(),
		game.sides, game.pickups, game.props, game.current_tick(), game.tick_rate, game.round_number, mode)


## One tick of [param id]'s aim at [param target] from where [param command] looks, for the suites: whether it fired.
# native-twin: GSSimWipeoutRunners.aim_once
func aim_once(game: Node3D, id: StringName, target: StringName, command: GSFpsCommand) -> bool:
	return _ready_for(game) and bool(_native.aim_once(game.players, id, target, command,
		game.current_tick(), game.tick_rate, game.round_number))


## [param id] fell and stands at [param at] again: it carries on from the nearest route point after a moment.
# native-twin: GSSimWipeoutRunners.fell
func fell(game: Node3D, id: StringName, at: Vector3) -> void:
	if _ready_for(game):
		_native.fell(id, at, game.current_tick(), game.tick_rate)


## A teleport put [param id] at [param at]: it carries on from the nearest route point.
# native-twin: GSSimWipeoutRunners.sent
func sent(game: Node3D, id: StringName, at: Vector3) -> void:
	if _ready_for(game):
		_native.sent(id, at)


## A new round or course: [param player] starts the route again.
# native-twin: GSSimWipeoutRunners.restart
func restart(game: Node3D, player: WoPlayer) -> void:
	if _native != null:
		_native.restart(player.player_id, int(player.entity_id), game.round_number)


# native-twin: GSSimWipeoutRunners.forget
func forget(id: StringName) -> void:
	if _native != null:
		_native.forget(id)


## See [method WoGame.race_order].
# native-twin: GSSimWipeoutRunners.race_order
func race_order(game: Node3D) -> Array[StringName]:
	return _native.race_order(game.players) if _ready_for(game) else NOBODY


## The route point [param id] runs for, -1 for nobody. For the tools and the suites.
# native-twin: GSSimWipeoutRunners.route_of
func route_of(id: StringName) -> int:
	return int(_native.route_of(id)) if _native != null else -1


## The ticks [param id] has waited at its point.
# native-twin: GSSimWipeoutRunners.wait_of
func wait_of(id: StringName) -> int:
	return int(_native.wait_of(id)) if _native != null else 0


## [param id]'s own share of the racing mistakes ([method WoRacer.factor]).
# native-twin: GSSimWipeoutRunners.factor_of
func factor_of(id: StringName) -> float:
	return float(_native.factor_of(id)) if _native != null else 1.0
