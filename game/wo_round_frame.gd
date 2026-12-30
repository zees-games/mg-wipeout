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
## What a developer's script may colour the sides by, and no such answers.
const COLOUR_HOOKS: PackedStringArray = ["side_colour", "team_of"]
const STOCK: Dictionary[StringName, Color] = {}

static var native: RefCounted = _make_native()
static var _alone := GSHumanoidFigureBatch.new()


## The pass, set [code]setup[/code] once with the weapon slots and the teams' colours.
static func _make_native() -> RefCounted:
	var pass_native: RefCounted = GSNativeHooks.make(&"GSSimRoundFrame", "nobody is drawn")

	if pass_native == null:
		return null

	var slots := {}

	for def in ZeeWeaponPack.weapons():
		slots[def.id] = def.slot

	var palette := PackedColorArray()

	for index in TEAMS:
		var _full := palette.push_back(GSTeamSet.palette_colour(index))

	pass_native.setup(FLAGS, Vector2.ZERO, GSHumanoidFigure.AIM_LIMIT, ZeeWeaponNet.FIRE_SEQ_WRAP, palette, Color.WHITE,
		slots)
	return pass_native


## Tells the pass how [param game] colours its sides. A developer's own `side_colour` or `team_of` is asked for everybody.
# native-twin: GSSimRoundFrame.paint
static func colours(game: Node) -> void:
	native.solo_hues(SOLO.x, SOLO.y, SOLO.z, game.config.team_count if game.config.teams() else 0)
	native.paint(_on_colours_asked(game) if WoNative.overridden(game, "wo_game.gd", COLOUR_HOOKS, "side colours") else STOCK)


## Everybody's colour as a developer's own hooks answer.
static func _on_colours_asked(game: Node) -> Dictionary[StringName, Color]:
	var painted: Dictionary[StringName, Color] = {}

	for key: StringName in game.players:
		painted[key] = game.side_colour(game.team_of(key))

	return painted


## Draws one player outside the frame loop: a tool, a suite.
# native-twin: GSSimRoundFrame.one
static func one(body: Node, hidden: bool, at: Vector3, colour: Color, batch: GSHumanoidFigureBatch) -> bool:
	return native != null and native.one(
		body, hidden, at, colour, body.get_process_delta_time(), batch if batch != null else _alone)
