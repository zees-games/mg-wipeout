extends RefCounted
## The after-move of the roster in one gs-sim call ([code]GSSimWipeoutAfter[/code]): ladders, the start pen, carry,
## bounce, wind, lightning and knocks. A rule a developer's script replaces on the course is asked of the course.

const WoCourse := preload("wo_course.gd")
const ROSTER_ROWS := "res://addons/gs_player_controller/fp/nodes/gs_fps_roster_rows.gd"

var _settling: StringName = GSLoadGate.SETTLING_META
var _native: RefCounted = GSNativeHooks.make(&"GSSimWipeoutAfter", "nobody moves, and no course carries, pushes or knocks") \
	if GSSim.has(&"wipeout_after") else null
var _rows: RefCounted = (load(ROSTER_ROWS) as GDScript).new() if ResourceLoader.exists(ROSTER_ROWS) else null
## Who has a row, in the rows' order.
var _seated: Array[Variant] = []


## The after-move of [param players] on [param stage] from inside a player's own tick.
# native-twin: GSSimWipeoutAfter.run
func run(players: Array[Variant], stage: WoCourse, tick: int) -> void:
	if _native == null or stage == null or not is_instance_valid(stage):
		return

	_native.single(players, stage, _settling, tick)


## The world's walk, whole: who moves, the keys, one walk by gs-player-controller's roster rows, and the after-moves.
## Nobody moves without the addon's rows or gs-sim.
# native-twin: GSSimWipeoutAfter.step
func step_roster(stage: WoCourse, players: Dictionary[Variant, Variant], tick: int, delta: float) -> void:
	if _native == null or _rows == null or players.is_empty():
		return

	_native.step_roster(self, stage, tick, delta)


## The keys of [param player], who plays at this machine, onto its controller.
# native-twin: GSSimWipeoutAfter.keys
func keys(player: Node3D, delta: float) -> void:
	if _native != null:
		_native.keys(player, delta)


## Somebody came or went: everybody's row again.
func roster_changed(movers: Array[Variant]) -> void:
	_seated = movers
	if _rows == null:
		return
	var controllers: Array[GSFpsController] = []
	var nodes: Array[Node3D] = []

	for player: Node3D in movers:
		nodes.append(player)
		controllers.append(player.get(&"controller"))

	_rows.set_rows(controllers, nodes)
