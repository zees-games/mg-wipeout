extends RefCounted
## gs-sim's round frame for this game: every player's body, held weapon, carried prop and beacon in one native call a
## frame. There is no script version: without the library nobody is drawn.

## gs-sim's RIGS, OWN_BEACON and CARRIERS.
const FLAGS := 8 | 32 | 64
## How many teams get their colour ahead of time.
const TEAMS := 64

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


## Draws one player outside the frame loop: a tool, a suite.
# native-twin: GSSimRoundFrame.one
static func one(body: Node, hidden: bool, at: Vector3, colour: Color, batch: GSHumanoidFigureBatch) -> bool:
	return native != null and native.one(
		body, hidden, at, colour, body.get_process_delta_time(), batch if batch != null else _alone)
