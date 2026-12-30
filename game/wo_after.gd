extends RefCounted
## The after-move of the roster in one gs-sim call ([code]GSSimWipeoutAfter[/code]): ladders, the start pen, carry,
## bounce, wind, lightning and knocks. A rule a developer's script replaces on the course is asked of the course.

const WoCourse := preload("wo_course.gd")
const WoNative := preload("wo_native.gd")
const ROSTER_ROWS := "res://addons/gs_player_controller/fp/nodes/gs_fps_roster_rows.gd"

## The course's rules a script may replace, in the order of the call's `overridden` bits.
const RULES: Array[Array] = [["confine_to_start", "is_course"], ["carry"], ["bounce"], ["wind"], ["strike"],
	["knock"]]

const NO_BOXES: Array[AABB] = []
## No air times kept: the after-move runs inside the tick.
const NOT_WALKED: PackedFloat64Array = []

## The course and the bits of [constant RULES] its own script replaces.
var _stage: WoCourse = null
var _overridden := 0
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

	if stage != _stage:
		_on_stage_changed(stage)

	# Asked for every time: they are where the tick rate and the culling reach gs-sim.
	var hazards: Variant = stage.hazards_native()
	var deck := stage.native_deck()

	if hazards != null and deck != null:
		_native.run(players, stage, deck.table, hazards, stage.ladder_boxes(),
			GSLoadGate.SETTLING_META, tick, NOT_WALKED, _overridden)


## The world's walk, whole: who moves, the keys, one walk by gs-player-controller's roster rows, and the after-moves.
## Nobody moves without the addon's rows or gs-sim.
# native-twin: GSSimWipeoutAfter.step
func step_roster(stage: WoCourse, players: Dictionary[Variant, Variant], tick: int, delta: float) -> void:
	if _native == null or _rows == null or players.is_empty():
		return

	var movers := players.values()

	if movers != _seated:
		_on_roster_changed(movers)

	if stage == null:
		_native.step(_rows, movers, null, null, null, NO_BOXES, GSLoadGate.SETTLING_META, tick, delta, 0)
		return

	if stage != _stage:
		_on_stage_changed(stage)

	var deck := stage.native_deck()
	_native.step(_rows, movers, stage, deck.table if deck != null else null, stage.hazards_native(), stage.ladder_boxes(),
		GSLoadGate.SETTLING_META, tick, delta, _overridden)


## The keys of [param player], who plays at this machine, onto its controller.
# native-twin: GSSimWipeoutAfter.keys
func keys(player: Node3D, delta: float) -> void:
	if _native != null:
		_native.keys(player, delta)


## Another course: which of its rules a developer's script replaces.
func _on_stage_changed(stage: WoCourse) -> void:
	_stage = stage
	_overridden = 0

	for i in RULES.size():
		if WoNative.overridden(stage, "wo_course.gd", PackedStringArray(RULES[i]), "course after-move"):
			_overridden |= 1 << i


## Somebody came or went: everybody's row again.
func _on_roster_changed(movers: Array[Variant]) -> void:
	_seated = movers
	var controllers: Array[GSFpsController] = []
	var nodes: Array[Node3D] = []

	for player: Node3D in movers:
		nodes.append(player)
		controllers.append(player.get(&"controller"))

	_rows.set_rows(controllers, nodes)
