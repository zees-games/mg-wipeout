extends RefCounted

## How the stand-ins run a course that is a map's own world (see [WoCourseIo]): they walk gs-bot's navigation mesh, baked
## here from static colliders, to the finish; teleports are edges and kill volumes are cut out ([GSBotLinks]). The walking
## is gs-sim's (`GSSimWipeoutIoBot`, one [method run] a tick for all of them); this bakes the mesh and fires the map.
## Movers are left out of the bake, so where the way on needs one the path ends short; [method reaches_finish] says.

const CHANNEL := "wo.io_bot"

var nav: GSBotNav = GSBotNav.new()
## The io instance this was baked for: a new one means a new course.
var source: Object = null
## The map's teleports (joined once the mesh is ready) and kill volumes (cut out of it).
var links: GSBotLinks = null
var _wander_rng := GSRandomStream.new(900).stream(&"wo_io_bot_wander")
var _world: Node3D = null
var _agent := {}
var _goal := Vector3.ZERO
## `GSSimWipeoutIoBot`: the plan, the ladders, the platforms, the scripted steps and what hurts.
var _mind: RefCounted = null


func _init() -> void:
	if not GSSim.has(&"wipeout_io_bot"):
		push_error("WoIoBot: gs-sim has no wipeout_io_bot")
		return
	_mind = ClassDB.instantiate(GSSim.MODULES[&"wipeout_io_bot"])


## Bakes the static (never the moving) colliders of [param world] and aims at [param finish]. [param route] is the
## course's scripted steps (`io_route` in its document), see [method set_route].
func setup(p_source: Object, world: Node3D, finish: AABB, agent: Dictionary, p_links: GSBotLinks, route: Array = []) -> void:
	source = p_source
	links = p_links
	links.carve(nav)
	_goal = Vector3(finish.get_center().x, finish.position.y + 0.5, finish.get_center().z)
	_world = world
	_agent = agent
	_mind.setup(nav, links, source.get("world") if source != null else null, world, _goal, finish, _wander_rng)
	set_route(route)
	_bake()


## The steps walked before the mesh takes over: `{"to": [x, y, z]}` a point walked straight to (`"jump": true` hops on
## the way, `"speed": 0.5` walks slower so a hop lands short), `{"use": entity}` a button used, `{"wait": seconds}`.
## What the mesh cannot know (a door, a button chain, an arrival the map teleports to) is named here by a person.
# native-twin: GSSimWipeoutIoBot.set_route
func set_route(steps: Array[Variant]) -> void:
	_mind.set_route(steps)


func _bake() -> void:
	var bodies: Array = []
	_statics(_world, bodies)
	# doors baked open: shut they are walls on the mesh and nothing walks to them
	var undo := links.pose_open()
	bodies.append_array(links.swing_bodies())
	# rafts and lifts: a floor wherever one can lie, with legs between (ridden by waiting for it, see _on_platform)
	var copies := links.stop_bodies(_world, _world.get("io"))
	bodies.append_array(copies)
	var baked := nav.bake_in_background(_world, _agent, 0, bodies)
	links.free_stop_bodies(copies)
	links.restore(undo)
	if not baked.ok:
		GSLog.warn(CHANNEL, "no mesh baked", {"why": baked.error.message})


func is_ready() -> bool:
	return _mind.is_ready()


## Whether a path from [param from] ends in the finish: the floor alone gets there.
func reaches_finish(from: Vector3) -> bool:
	return _mind.reaches(nav.path(from, _goal))


## The metres still to walk to the nearest point the floor reaches toward the finish.
func path_to(from: Vector3) -> PackedVector3Array:
	return nav.path(from, _goal)


## Steers every one of [param walkers] (players) on [param tick] and applies its command.
# native-twin: GSSimWipeoutIoBot.run
func run(walkers: Array[Variant], tick: int) -> void:
	var asks: Array[Variant] = _mind.run(walkers, tick)
	if not asks.is_empty():
		_on_asks(asks)


## Sets [param command]'s heading, movement and jump for one stand-in that is no player, for the suites.
func steer(feet: Vector3, grounded: bool, tick: int, player_id: StringName, command: GSFpsCommand) -> void:
	_on_asks(_mind.steer(feet, grounded, tick, player_id, command))


## What the stand-ins asked of the map: a button used, one shot, or the mesh baked again after either.
func _on_asks(asks: Array[Variant]) -> void:
	for ask: Array[Variant] in asks:
		match ask[0]:
			"use": source.world.io.use(ask[1], null)
			"shoot": source.world.io.hurt(ask[1], 1000.0)
			"bake": _bake()


func describe() -> Dictionary[Variant, Variant]:
	var said: Dictionary[Variant, Variant] = _mind.report()
	said["later"] = links.later.size() if links != null else 0
	said["teleports"] = links.teleports.size() if links != null else 0
	return said


func clear() -> void:
	_mind.clear()
	nav.clear()
	links = null
	source = null
	_world = null


static func _statics(node: Node, into: Array) -> void:
	if node is StaticBody3D and not node is AnimatableBody3D:
		into.append(node)
	for child in node.get_children():
		_statics(child, into)
