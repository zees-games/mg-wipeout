extends CharacterBody3D

const WoConfig := preload("wo_config.gd")
const WoController := preload("wo_controller.gd")
const WoCourse := preload("wo_course.gd")
const WoFigure := preload("wo_figure.gd")
const WoAvatars := preload("wo_avatars.gd")
const WoAfter := preload("wo_after.gd")
const WoNative := preload("wo_native.gd")

## One person: how they move, what the course does to them, how far along it they are, and what they hold. What the
## course does happens inside their own tick (see [WoController]), so a predicting client gets the same carry, bounce
## and knock; falls, checkpoints, the finish and pickups are the server's alone.

const CHANNEL := "wo.player"

## Metres above a player's feet that their eyes are. Here, not on the client, because it is where a shot leaves from
## as well as the camera: one number stops a player hitting what they are not looking at.
const EYE_HEIGHT := 1.63

## Somebody shot them, threw something at them, or they fell out of the arena.
signal died(by: StringName)

@export var player_id: StringName = &"local"
@export var display_name: String = "Player"

## What this player looks like, as a gs-user-avatar document; null is the stock person.
var avatar: GSAvatar = null

## Whether a command is sampled from the input devices each tick. The person at the keyboard.
@export var samples_input: bool = false

## Whether this player is driven by the game rather than by a person. Separate from [member samples_input]: every
## remote player samples nothing too, and what makes a bot a bot is that something here decides for them.
@export var is_bot: bool = false:
	set(value):
		if is_bot == value:
			return
		is_bot = value
		bot_changed.emit()

## Emitted when [member is_bot] changes: the world puts a stand-in on its own collision layer.
signal bot_changed

var config: WoConfig = null

var controller: WoController = null
var sampler: GSFpsSampler = null
const ROSTER_WALK := "res://addons/gs_player_controller/fp/nodes/gs_fps_roster_walk.gd"
## gs-player-controller's roster walk while the game lends it (`wo_native_walk`); null ticks the controller itself.
var walk: RefCounted = null
var health: GSHealth = null

## The weapons, once the final death has handed some out or this player picked one up.
var weapons: ZeeWeaponRig = null

## What they are carrying in the final death, if anything. See [WoGame._advance_grabs].
var grab: GSGravGun = null

## Whether a watcher sees them carrying a prop: written from the snapshot on a mirror
## (`WoPlayerNet.net_carrying`); a player this process simulates is asked of [member grab].
var carrying: bool = false

## The course (or the arena) they are on. Set by [WoGame]; read inside the tick.
var stage: WoCourse = null

## Which side they are on: a team id, or with no teams a side of their own. See [WoGame].
var team: int = 0

## The entity id gs-combat and gs-entity know them by.
var entity_id: int = 0

## How many times [method place_at] has put them somewhere. Replicated, so a watcher's
## interpolator draws a teleport as one instead of as a flight across the course.
var warps: int = 0

## The last checkpoint they crossed, or -1 for none. Server side; replicated.
var checkpoint: int = -1

## Whether they have crossed the finish this round. Server side; replicated.
var finished: bool = false

## Where they finished, 1 for first. 0 until they do.
var place: int = 0

## Seconds into the course they crossed the finish.
var finish_seconds: float = 0.0

## How many times they have fallen in this round.
var falls: int = 0

## Whether they are watching rather than playing: in the gallery during a final death they
## did not reach. Not dead — nothing can hurt them — and not counted on any side.
var watching: bool = false

## Out until the round is over ([member WoConfig.instant_death]): [method reset_progress] for the
## next course of the round leaves them watching. Cleared when a round begins.
var out_for_round: bool = false

## Which weapon slot they have asked for, from this game's own input message.
var wanted_slot: int = 0

## Whether they are asking to pick up (or put down) a prop, from the same message.
var wants_grab: bool = false

## The knock limits, `[minimum, maximum, lift]` in m/s, from the configuration.
var knock_limits := Vector3(8.0, 22.0, 5.5)

## How many times an obstacle has thrown them this round. Counted on both ends; a client's
## copy is its own prediction and only feeds what it draws.
var knocks: int = 0

## The last tick an obstacle threw them on, so one contact is one knock and not one per
## tick for as long as the capsule is inside the arm.
var _knocked_tick: int = -1000

## How hard the last knock threw this player, in m/s, and whether it was lightning: what
## the server charges in health when it notices the knock. See [member WoConfig.knock_damage_per_speed].
## Points this match: finishes and round wins. Not reset by a round. See [member WoConfig.finish_points].
var points: int = 0

## Round trip to the server in ms, as the server last heard it; -1 unknown. For the Tab board.
var ping_ms: int = -1

var last_knock_speed: float = 0.0
var last_knock_struck: bool = false
## Which way the last knock threw them, flat and unit length: where a knockout's body flies.
var last_knock_direction: Vector3 = Vector3.ZERO

## An administrator's `blind`: this player's own screen is blacked out. Owner-only on the wire.
var blinded: bool = false

## An administrator's `beacon`: a ring, a column and a ping every client draws.
var beacon: bool = false

var beacon_marker: GSFxBeacon = null

## The flashlight is on (server-owned, replicated); `flashlight_ready` is cleared on a new course so the next tick sets its start state.
var flashlight: bool = false
var flashlight_ready: bool = false

## What other people see this player as. Client side.
var figure: WoFigure = null

## How this player's body falls on their death: the server's pick ([method WoGame.decide_death]),
## carried on DEATH and set here before anybody hears of it. Null before a first death.
var death: GSPlayerDeath = null

# A player this process SIMULATES is read off their own rig. One it only MIRRORS has no rig, so it is drawn from the
# weapons the server ANNOUNCED (`WoEvents.Kind.ARMED`) and the slot the snapshot says is in hand: a slot alone names
# no weapon, because the pack puts several in each slot.

## Whether [member mirror_slot] and the rest are written from a snapshot (`WoPlayerNet`).
var mirrored: bool = false

## The weapons the server said it dealt them, in the order it dealt them.
var dealt: Array[StringName] = []

## The round [member dealt] belongs to: a deal for a new round starts a new list.
var dealt_round: int = -1

var mirror_slot: int = 0
var mirror_switching: bool = false

## Uses the snapshot reported since the figure last drew them, and their kind.
var mirror_fired: int = 0
var mirror_fire_kind: int = 0

## [WoGame]'s notes on this player from tick to tick: the knocks it has counted, the tick it last charged one, the
## highest the feet have been since they left the ground (-INF on it), and whether the use key was down.
var knocks_seen: int = 0
var knock_hurt_tick: int = -100000
var air_peak: float = -INF
var use_held: bool = false

## The rig's own counter as the figure last saw it, for a simulated player.
var _seen_fire_seq: int = -1

static var _weapon_catalogue: GSWeaponCatalogue = null


## The weapon table, built once; every rig shares it so its behaviour scripts load once.
static func weapon_catalogue() -> GSWeaponCatalogue:
	if _weapon_catalogue == null:
		_weapon_catalogue = ZeeWeaponPack.catalogue()
		# Built under the loading cover; the first spawn then loads no script.
		_weapon_catalogue.warm_scripts()
	return _weapon_catalogue


## Every pack weapon's slot, by id. Built once per process; a slot does not depend on the
## damage table a game passes the pack.
static var _slots: Dictionary = {}

var tick_rate: int = 64:
	set(value):
		tick_rate = value
		if controller != null:
			controller.tick_rate = value


## The key [GSWeaponPlayerBridge] identifies this carrier by. Duck-typed: see mg-smash-
## copter's note, where a misspelling made every shot come from entity zero.
var player_key: String:
	get:
		return String(player_id)


## Climbing, on the course's `ladder` pieces.
var ladder := GSFpsLadderMode.new()

## Whether nothing of a developer's changes the after-move, so gs-sim may do this player's.
var after_stock := false
## One for every player: the call for a tick run outside the world's walk (a client's prediction).
static var _after := WoAfter.new()
## This player alone, for that call.
var _solo := []


func _ready() -> void:
	_solo = [self]
	controller = WoController.new()
	controller.name = "Controller"
	controller.tick_rate = tick_rate
	# EXTERNAL even offline: the world owns the tick, so "pose the course, move, then let the
	# course act on the player" is explicit, and it is the shape a dedicated server needs.
	controller.drive = GSFpsController.Drive.EXTERNAL
	controller.tunables = tunables_for(config)
	controller.admin_abilities = true
	controller.before_fn = _before_tick
	controller.after_fn = _after_tick
	controller.batch_fn = _after_tick
	after_stock = controller.get_script() == WoController and ladder.get_script() == GSFpsLadderMode \
		and not WoNative.overridden(self, "wo_player.gd", ["_after_tick", "_after_tick_script", "delta_for_tick"],
			"player after-move")
	controller.extra_modes = [ladder]
	add_child(controller)

	if config != null:
		knock_limits = Vector3(config.knock_min_speed, config.knock_max_speed, config.knock_lift)

	if samples_input:
		sampler = GSFpsSampler.new(controller.tunables)
		register_actions(sampler)


## How a player moves. Static, and it takes the config: a connected client builds a sampler before it has a player,
## and one built from different tunables than its controller would clamp input differently from the simulation
## consuming it.
static func tunables_for(config: WoConfig) -> GSFpsTunables:
	var t := GSFpsTunables.with_profile("legacy")    # the courses are tuned against it
	t.max_speed = config.run_speed if config != null else 7.0
	t.gravity = config.gravity if config != null else 20.0
	t.jump_height = config.jump_height if config != null else 1.25

	# No bunny hopping: every jump on a course is measured against a running jump at the run speed
	# (`tools/check_reach` in mg-wipeout-maps), and chained hops would clear gaps a mapper meant to be hard.
	t.auto_hop = false

	# Shift is the walk here, as in mg-smash-copter, and for a reason of this game's own:
	# the narrow beams and the balls are crossed slowly, and a walk on the key everybody
	# already reaches for is the control a beam asks for.
	t.walk_speed_scale = config.walk_speed_scale if config != null else 0.45
	t.can_walk = true
	t.can_sprint = false
	t.can_crouch = true
	t.crouch_speed_scale = 0.4

	t.accelerate = 10.0
	t.friction = 6.5
	t.stop_speed = 3.0

	# More air control than the round-based shooters give, less than a surf map. A course is
	# a series of jumps a player commits to, and enough air control to correct a jump that
	# was slightly off is what separates "I mistimed that" from "the game threw me".
	t.air_accelerate = 30.0
	t.max_air_wish_speed = 1.4

	t.coyote_time = 0.1
	t.jump_buffer_time = 0.12

	# The big balls are spheres, and a player stands on one only near its top. Thirty-five
	# degrees is about a third of the way down a ball, which is the target a jump onto one
	# has to hit.
	t.max_slope_angle = 35.0
	t.step_height = 0.4

	return t


## Registers the movement actions, and binds the slow walk to shift. See mg-smash-copter.
static func register_actions(p_sampler: GSFpsSampler = null) -> void:
	var _added := GSFpsSampler.register_default_actions(p_sampler)
	var walk := &"gs_fps_walk"

	if not InputMap.has_action(walk):
		return

	for event in InputMap.action_get_events(walk):
		var key := event as InputEventKey

		if key != null and key.physical_keycode == KEY_SHIFT:
			return

	var shift := InputEventKey.new()
	shift.physical_keycode = KEY_SHIFT
	InputMap.action_add_event(walk, shift)


## The clear air a running player crosses in one jump, landing [param rise] metres higher: gs-player-controller's
## arithmetic over this game's tunables, so a cvar that shortens the jump shortens every check that reads this.
static func jump_reach(config: WoConfig, rise: float = 0.0) -> float:
	return tunables_for(config).jump_reach(rise)


## Called once per simulated tick by the world, on the server and offline. Offline only: puts the client's buttons
## (fire, reload...) on the command [member sampler] just made, stamped AFTER sampling: a fresh sample applied over
## `controller.current_command` meant no trigger ever reached the world's rig.
var command_stamp: Callable = Callable()


func simulate(tick: int, delta: float) -> void:
	# A body the load gate froze is not moved by the game's tick either: the gate switches the
	# node's processing off, which this direct call would walk straight past.
	if not can_process():
		return

	if sampler != null:
		# While the gate settles the body under its cover the keys are off but the body still
		# falls and lands (a neutral command), and the sampler is left unread so a mouse turn
		# does not pile up behind the cover.
		if has_meta(GSLoadGate.SETTLING_META):
			controller.apply_command(GSFpsCommand.new())
			controller.simulate_tick(tick, delta)
			return

		var sampled := sampler.sample(delta)

		if command_stamp.is_valid():
			command_stamp.call(sampled)

		controller.apply_command(sampled)

	if walk != null:
		var _walked: bool = walk.call(&"tick", controller, tick, delta)  # perf-lint: allow dynamic_call an addon script older pins lack
	else:
		controller.simulate_tick(tick, delta)


## A new roster walk, or null on an addon below its API 79.
static func new_walk() -> RefCounted:
	return (load(ROSTER_WALK) as GDScript).new() if ResourceLoader.exists(ROSTER_WALK) else null


## Before the motor: the course where it is on this tick.
func _before_tick(tick: int) -> void:
	if stage != null and is_instance_valid(stage):
		stage.pose_at(tick)


## After the motor: what the course does to whoever is on it or in its way, in this order: carry, bounce (a bouncer is
## ground), knock last (measured where they ended up). Each writes the STATE and the node together: the next tick
## starts from `state.position`, so a node-only displacement is undone.
func _after_tick(tick: int, state: GSFpsState) -> void:  # native-twin: GSSimWipeoutAfter.run
	if after_stock and _after.ready(stage) and _after.run(_solo, tick, PackedFloat64Array()).is_empty():
		return

	_after_tick_script(tick, state)


## [method _after_tick] in script, one player at a time.
func _after_tick_script(tick: int, state: GSFpsState) -> void:  # native-twin: GSSimWipeoutAfter.run
	global_position = state.position

	if stage == null or not is_instance_valid(stage) or watching:
		return

	# Settling under the load cover: the body lands, nothing on the course acts on it. Connected
	# the server did not wait for our cover, so the next snapshot corrects whatever it did.
	if has_meta(GSLoadGate.SETTLING_META):
		return

	ladder.volumes = stage.ladder_boxes()
	if not ladder.volumes.is_empty():
		var cmd := controller.current_command
		if cmd != null:
			var view := GSFpsMotor._view_basis(state.yaw, 0.0)
			var intent: Vector3 = view.right * cmd.move.x + view.forward * cmd.move.y
			ladder.wish = Vector3(intent.x, 0.0, intent.z).normalized()
		ladder.update(controller.motor, state)

	# The countdown is spent in the pen: a jump over its wall is put back.
	var held := stage.confine_to_start(state.position)
	if not held.is_equal_approx(state.position):
		state.position = held
		state.velocity.x = 0.0
		state.velocity.z = 0.0

	if state.mode == GSFpsState.Mode.GROUND and state.ground_id != 0:
		var moved := stage.carry(state.ground_id, state.position, tick)

		if moved != Vector3.ZERO:
			state.position += moved

		var up := stage.bounce(state.ground_id)

		if up > 0.0:
			state.velocity.y = up
			state.mode = GSFpsState.Mode.AIR

	# The wind, a push every tick it blows; half as hard on somebody standing, because the
	# ground holds them. In the state, so it is predicted like everything else here.
	var gust := stage.wind(tick)
	if gust != Vector3.ZERO:
		var hold := 0.5 if state.mode == GSFpsState.Mode.GROUND else 1.0
		state.velocity += gust * hold * delta_for_tick()

	var bolt := stage.strike(state.position, tick)
	if bolt != Vector3.ZERO:
		_knocked_tick = tick
		knocks += 1
		last_knock_speed = Vector2(bolt.x, bolt.z).length()
		last_knock_struck = true
		last_knock_direction = Vector3(bolt.x, 0.0, bolt.z).normalized()
		state.velocity = bolt
		state.mode = GSFpsState.Mode.AIR
		state.position.y += 0.05

	if tick - _knocked_tick > 6:
		var thrown := stage.bot_knock(state.position, state.is_crouched(), tick, knock_limits)

		if thrown != Vector3.ZERO:
			_knocked_tick = tick
			knocks += 1
			last_knock_speed = Vector2(thrown.x, thrown.z).length()
			last_knock_struck = false
			last_knock_direction = Vector3(thrown.x, 0.0, thrown.z).normalized()
			state.velocity = thrown
			state.mode = GSFpsState.Mode.AIR
			# Lifted clear of the ground this tick, or the motor's ground snap takes the throw
			# straight back on the next one and the knock reads as a stumble.
			state.position.y += 0.05

	global_position = state.position


func delta_for_tick() -> float:
	return 1.0 / float(maxi(tick_rate, 1))


## Where this player's eyes are, from the simulated state rather than the drawn node.
func eye_position() -> Vector3:
	return controller.state.position + Vector3(0.0, EYE_HEIGHT, 0.0)


## The duck-typed lookup gs-weapon's player bridge asks a carrier for. Without it every shot
## leaves the player's feet pointing north; see mg-smash-copter.
func component(type_name: StringName) -> Object:
	match String(type_name):
		"GSPlayerController", "GSFpsController":
			return controller
		"GSHealth":
			return health
		"ZeeWeaponRig":
			return weapons
		_:
			return null


## Which way they are looking, as a unit vector. From yaw and pitch, never a camera.
func aim_direction() -> Vector3:
	var view := Basis.from_euler(Vector3(
		deg_to_rad(controller.state.pitch), deg_to_rad(controller.state.yaw), 0.0
	))
	return -view.z


## Puts a player somewhere, facing somewhere, with nothing carried over: the state, the node and the pending command
## together. Each was a separate bug: velocity (arriving still carrying a fall), `teleport` (the drawn view sweeping
## the map) and the command (the motor taking the yaw back from one that still said north).
func place_at(at: Vector3, yaw_degrees: float) -> void:
	warps += 1
	GSLog.debug(CHANNEL, "placed", {"player": String(player_id), "at": at, "warps": warps})
	global_position = at
	# Put somewhere new, the next knock is a new one: [WoGame] charges a knock at most once a
	# second, which is about a ram pinning somebody, not about the next obstacle.
	knock_hurt_tick = -100000
	# Nor is a placement a fall from wherever they last were: [WoGame] charges a hard landing.
	air_peak = -INF
	controller.teleport(at, yaw_degrees, 0.0)

	if sampler != null:
		sampler.look_at_angles(yaw_degrees, 0.0)

	var facing := GSFpsCommand.new()
	facing.yaw = yaw_degrees
	facing.pitch = 0.0
	controller.apply_command(facing)


## Back to the start of a round: nothing crossed, nothing finished, nothing held.
func reset_progress() -> void:
	checkpoint = -1
	finished = false
	place = 0
	finish_seconds = 0.0
	falls = 0
	knocks = 0
	watching = out_for_round
	_knocked_tick = -1000


func retune() -> void:
	if controller == null:
		return

	controller.tunables = tunables_for(config)

	if sampler != null:
		sampler.tunables = controller.tunables


func is_alive() -> bool:
	return health == null or health.alive


## Draws [member beacon] at [param at]. Client side; see mg-smash-copter's `present_beacon`.
func present_beacon(delta: float, at: Vector3, local_view: bool) -> bool:
	if not beacon or not is_alive():
		if beacon_marker != null:
			beacon_marker.queue_free()
			beacon_marker = null
		return false

	if beacon_marker == null:
		beacon_marker = GSFxBeacon.new()
		beacon_marker.name = "Beacon"
		add_child(beacon_marker)

	beacon_marker.local_view = local_view
	beacon_marker.global_position = at
	return beacon_marker.advance(delta)


## What the figure is told of its movement, kept so a frame builds no dictionary.
var _motion: Dictionary = {}  # perf-lint: allow untyped_array the native figure takes it untyped


## Draws this player's body for one frame at [param at]. Client side. Returns whether shown.
##
## Shown for everybody but the one the camera belongs to in first person, and anybody dead.
func present_body(own_view: bool, at: Vector3, team_colour: Color, batch: GSHumanoidFigureBatch = null) -> bool:
	var shown := not own_view and is_alive()

	if figure == null:
		if not shown:
			return false

		figure = WoFigure.new()
		figure.name = "Figure"
		add_child(figure)

	var atlas := _atlas()

	if figure.atlas != atlas or not figure.team_colour.is_equal_approx(team_colour):
		var height := controller.tunables.stand_height \
			if controller != null and controller.tunables != null else 1.8
		figure.build(height, atlas, team_colour)

	figure.visible = shown

	if shown:
		_present_held()

	if shown and controller != null:
		var velocity := controller.state.velocity
		# In the air, rising or falling, ducked: the people jump and duck as the runner does.
		_motion["on_floor"] = controller.state.mode == GSFpsState.Mode.GROUND
		_motion["vertical"] = velocity.y
		# Ducked past halfway, as the view model and every other game read it:
		# `is_crouched()` is any crouch at all, which drew the first frame of a duck as one.
		_motion["crouched"] = controller.state.crouch_fraction > 0.5
		# The view's pitch: the upper body, the head and anything held follow it.
		_motion["aim"] = deg_to_rad(controller.state.pitch)
		figure.set_motion(_motion)
		figure.pose(at, deg_to_rad(controller.state.yaw), Vector2(velocity.x, velocity.z).length(), batch)

	return shown


## Records a weapon the server dealt them. [param round_number] is the client's round.
func note_dealt(weapon_id: StringName, round_number: int) -> void:
	if round_number != dealt_round:
		dealt.clear()
		dealt_round = round_number

	if not dealt.has(weapon_id):
		dealt.append(weapon_id)


## Tells the figure what is in this player's hand this frame, and whether it went off.
func _present_held() -> void:
	var rig := _rig()
	var id := &""
	var switching := false
	var fired := 0
	var kind := 0

	if rig != null and rig.arsenal != null:
		var def := rig.arsenal.current_def()
		id = def.id if def != null else &""
		switching = rig.arsenal.is_switching()
		var seq := rig.fire_seq % ZeeWeaponNet.FIRE_SEQ_WRAP
		fired = ZeeWeaponNet.uses_between(_seen_fire_seq, seq) if _seen_fire_seq >= 0 else 0
		_seen_fire_seq = seq
		kind = rig.fire_kind
	elif mirrored:
		id = held_by_slot(dealt, mirror_slot)
		switching = mirror_switching
		fired = mirror_fired
		kind = mirror_fire_kind

	mirror_fired = 0
	figure.hold(id, switching)
	figure.fired(fired, kind)
	figure.carrying = is_carrying()


## Whether they are carrying a prop, wherever that is known: the gravity gun where this
## process runs it, the snapshot's bit where it only mirrors them.
func is_carrying() -> bool:
	if grab != null:
		return grab.is_carrying()

	return carrying


## Which of [param ids] is in [param slot], or nothing. The first dealt wins a shared slot,
## which is the one the server selects at the handover.
static func held_by_slot(ids: Array[StringName], slot: int) -> StringName:
	if slot <= 0 or ids.is_empty():
		return &""

	if _slots.is_empty():
		for def in ZeeWeaponPack.weapons():
			_slots[def.id] = def.slot

	for id in ids:
		if int(_slots.get(id, -1)) == slot:
			return id

	return &""


## The rig this process simulates them with: the server's, an offline stand-in's, or the one a networked client builds
## for its own player's hands (`WoClient._arm_locally`, which does not set [member weapons], so the simulation's
## lookups never see it).
func _rig() -> ZeeWeaponRig:
	if weapons != null:
		return weapons

	return get_node_or_null(^"Weapons") as ZeeWeaponRig


func _atlas() -> String:
	var index := WoAvatars.skin_index(avatar)

	if index < 0:
		index = WoAvatars.stock_index(player_id)

	return WoAvatars.SKIN_ATLASES[index]


func describe() -> Dictionary:
	return {
		"id": String(player_id),
		"side": team,
		"alive": is_alive(),
		"health": health.health if health != null else 0.0,
		"checkpoint": checkpoint,
		"finished": "#%d in %.1f s" % [place, finish_seconds] if finished else "no",
		"falls": falls,
		"knocks": knocks,
		"watching": watching,
		"armed": weapons != null,
		"carrying": grab != null and grab.is_carrying(),
		"blinded": blinded,
		"beacon": beacon,
		"flashlight": flashlight,
		"avatar": avatar.digest() if avatar != null else "stock",
	}


## Drops the shared weapon catalogue, for a suite that quits.
static func forget_cache() -> void:
	_weapon_catalogue = null


## The id of the weapon in this player's hand now, or &"".
func held_id() -> StringName:  # hot-script: asked once per audible step
	var rig := _rig()
	if rig != null and rig.arsenal != null:
		var def := rig.arsenal.current_def()
		return def.id if def != null else &""
	return held_by_slot(dealt, mirror_slot) if mirrored else &""
