extends RefCounted
## gs-sim's round frame for this game: every player's body, held weapon, carried prop and beacon in one native call a
## frame. There is no script version: without the library nobody is drawn.

const WoNative := preload("wo_native.gd")

## gs-sim's RIGS, OWN_BEACON and CARRIERS.
const FLAGS := 8 | 32 | 64
## How many teams get their colour ahead of time.
const TEAMS := 64
## A solo side's colour: how far apart two sides' hues are, their saturation and their value. `WoGame.side_colour`.
const SOLO := Vector3(0.137, 0.55, 0.85)

static var _native: RefCounted = null
static var _asked := false
static var _alone := GSHumanoidFigureBatch.new()


## The shared native pass, or null (said once) without the gs-sim library.
static func native() -> RefCounted:
	if _native != null or _asked:
		return _native

	_asked = true
	_native = GSNativeHooks.make(&"GSSimRoundFrame", "nobody is drawn")

	if _native == null:
		return null

	var slots := {}

	for def in ZeeWeaponPack.weapons():
		slots[def.id] = def.slot

	var palette := PackedColorArray()

	for index in TEAMS:
		var _full := palette.push_back(GSTeamSet.palette_colour(index))

	_native.setup(FLAGS, Vector2.ZERO, GSHumanoidFigure.AIM_LIMIT, ZeeWeaponNet.FIRE_SEQ_WRAP, palette, Color.WHITE, slots)
	return _native


## Tells the pass how [param game] colours its sides. A developer's own `side_colour` or `team_of` is asked for everybody.
static func colours(game: Node) -> void:
	var teams: int = game.config.team_count if game.config.teams() else 0
	_native.solo_hues(SOLO.x, SOLO.y, SOLO.z, teams)
	var painted := {}

	if WoNative.overridden(game, "wo_game.gd", ["side_colour", "team_of"], "side colours"):
		for key: StringName in game.players:
			painted[key] = game.side_colour(game.team_of(key))

	_native.paint(painted)


## Draws one player outside the frame loop: a tool, a suite.
static func one(body: Node, hidden: bool, at: Vector3, colour: Color, batch: GSHumanoidFigureBatch) -> bool:
	var pass_native := native()

	if pass_native == null:
		return false

	return pass_native.one(body, hidden, at, colour, body.get_process_delta_time(), batch if batch != null else _alone)
