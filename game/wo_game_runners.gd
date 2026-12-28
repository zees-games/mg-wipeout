extends "wo_game_flashlight.gd"
## The stand-ins' layer: gs-sim runs them on a routed course and in a final death ([member runners]), [WoIoBot]
## steers them through a map's own world. No `class_name`.

const Runners := preload("wo_runners.gd")


## The node overrides these two, so this layer reads its exports without declaring them.
func _cfg() -> WoConfig:
	return null


func _rate() -> int:
	return 1


## How the stand-ins race: mistake rates by gs-bot's `bot_difficulty`. See [WoRacer].
var racer: WoRacer = null

## Everybody's place on the route, and the stand-ins' decisions.
var runners := Runners.new()

## Stand-ins' navigation of the current io course, baked on first use.
var _io_bot: WoIoBot = null


## The stand-ins [member runners] left to the course's own world: along the navigation mesh to the finish ([WoIoBot]).
func _drive_io(walkers: Array) -> void:
	if walkers.is_empty():
		return

	# without a world yet they stand: `run` still applies their commands
	var io: Object = stage.io if stage.io != null and stage.io.world != null else null
	if _io_bot == null or _io_bot.source != io:
		if _io_bot != null:
			_io_bot.clear()
		_io_bot = WoIoBot.new()
	if io != null and _io_bot.source == null:
		var tunables: GSFpsTunables = walkers[0].controller.tunables
		stage.io.touch_doors = true
		# Crouch height, not stand: a stand-height bake drops wo_lego_course's low first leg. Radius 0.35, not the hull's
		# 0.4064: GSBotNav rounds it up to whole 0.175 m cells (0.525 m, a 1.05 m door), which loses labo's buttons.
		_io_bot.setup(stage.io, stage.io.world, stage.finish_box(), {
			"radius": 0.35,
			"height": tunables.crouch_height if tunables != null else 1.372, "climb": 0.42}, stage.io.links(),
			stage.doc.get("io_route", []))

	_io_bot.run(walkers, _tick)


## Everybody still racing or home, in race order: the finished by place, then by checkpoint,
## then by how far along the route they are. What the HUD's place and the announcer's leader
## read; on a client from the positions it draws. Watchers and an arena give an empty list.
func race_order() -> Array[StringName]:
	if stage == null or not stage.is_course():
		return []

	return runners.race_order(self as Node as WoGame)
