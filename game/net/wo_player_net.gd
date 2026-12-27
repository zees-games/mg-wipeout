extends GSNetBehaviour

const WoNetCommand := preload("wo_net_command.gd")
const WoPlayer := preload("../wo_player.gd")
const WoSeatWire := preload("wo_seat_wire.gd")

## What a networked player replicates: movement state (from [GSFpsNetSync.state_specs], never listed twice), health,
## and course progress. Side is NOT here: it changes once a round and arrives in a JOIN and a TEAM.

## Somebody this client is watching used their weapon, [param times] times since the last
## snapshot. What a game draws a muzzle flash from.
signal weapon_used(times: int, kind: int)

var player: WoPlayer = null
var bridge: Node = null

var net_position: Vector3 = Vector3.ZERO
var net_velocity: Vector3 = Vector3.ZERO
var net_yaw: float = 0.0
var net_pitch: float = 0.0
var net_crouch: float = 0.0
var net_flags: int = 0
var net_modifiers: int = 0

## The jump timers (coyote, jump buffer, cooldown), owner only, for the owner's rewind. Opt-in on gs-player-controller API 10; see its docs/networking.md.
var net_timers: int = 0

## Hit points, the one field with a hard cap on the wire. Sent against 0..1000, not the player's maximum: raising
## `player_health` mid-round would change what every earlier number MEANT.
var net_health: float = 100.0

## Where they are on the course, which the HUD of everybody watching reads: the checkpoint
## (offset by one, so "none" is zero on the wire) and whether they are across.
var net_checkpoint: int = 0
var net_finished: bool = false

## Points this match and the server's last ping for the player, for everybody's Tab board.
var net_points: int = 0
var net_ping: int = 0

## In the gallery, watching a final death they did not reach.
var net_watching: bool = false

## Carrying a prop on the gravity gun, which only the server runs. One bit, so a watcher
## draws both arms out under the prop instead of a crate following somebody about.
var net_carrying: bool = false

# Seven fields, and the pack's `ZeeWeaponNet.all_specs()` names all of them: GDScript has no dynamic properties, and
# forgetting gs-weapon's half presents as weapons silent for everybody but the holder. The magazine and reserve are
# `owner_only`: exact ammunition is information an opponent should not have.

var net_slot: int = 0
var net_magazine: int = 0
var net_reserve: int = 0
var net_fire_seq: int = 0
var net_fire_kind: int = 0
var net_reloading: bool = false
var net_switching: bool = false

## `WoPlayer.blinded`. Owner only: see [method _register_net_vars].
var net_blind: bool = false

## `WoPlayer.beacon`. Everybody's.
var net_beacon: bool = false

## `WoPlayer.flashlight`. Everybody's: the beam is drawn for the others.
var net_flashlight: bool = false

## `WoPlayer.warps`, four bits of it: how many times the server has put this player
## somewhere rather than moved them there. A mirror that sees it change drops the
## interpolator's track, so a teleport is never drawn as a movement (gs-sim's seat wire).
var net_warp: int = 0

## The last [member net_warp] this mirror acted on.
var _seen_warp: int = -1

## What this watcher last saw of that counter, so a wrap is read as uses rather than as a
## negative. One integer per watched player, which is what lets `ZeeWeaponNet` keep none.
var _seen_fire_seq: int = 0

## Retained, not cleared: a player whose packet was lost keeps moving in a straight line
## rather than stopping dead. The controller says the same of its own command.
var last_move: GSFpsCommand = GSFpsCommand.new()

## And the slot they last asked for, which is simulation state on the showdown's side of
## the round: the arsenal is edge-triggered against it.
var last_slot: int = 0

var last_grab: bool = false

var last_state_tick: int = -1


func _register_net_vars() -> void:
	for spec in GSFpsNetSync.state_specs():
		var declaration := replicate(spec["property"], GSNetVar.Type[spec["type"]])

		if int(spec["bits"]) > 0:
			declaration.bits(int(spec["bits"]))

		if bool(spec["interpolated"]):
			declaration.interpolated()

		if spec["property"] == &"net_crouch":
			declaration.range_of(0.0, 1.0)

	# Owner-only jump timers, appended after the movement specs (declaration order is wire order).
	# Guarded: a shell without API 10 has no GSFpsNetSync.rewind_specs().
	if GSAddonApi.build_level("gs_player_controller") >= 10:
		for spec in GSFpsNetSync.rewind_specs():
			var _timers := replicate(spec["property"], GSNetVar.Type[spec["type"]]).bits(int(spec["bits"])).to_owner_only()

	replicate(&"net_health", GSNetVar.Type.FLOAT_RANGE).range_of(0.0, 1000.0).bits(12)
	replicate(&"net_checkpoint", GSNetVar.Type.UINT).bits(6)
	replicate(&"net_finished", GSNetVar.Type.BOOL)
	replicate(&"net_points", GSNetVar.Type.UINT).bits(16)
	replicate(&"net_ping", GSNetVar.Type.UINT).bits(10).server_driven()
	replicate(&"net_watching", GSNetVar.Type.BOOL)
	replicate(&"net_carrying", GSNetVar.Type.BOOL)

	for spec in ZeeWeaponNet.all_specs():
		var declaration := replicate(spec["property"], GSNetVar.Type[spec["type"]])

		if int(spec["bits"]) > 0:
			declaration.bits(int(spec["bits"]))

		if bool(spec["interpolated"]):
			declaration.interpolated()

		if bool(spec["owner_only"]):
			var _owner := declaration.to_owner_only()

	# State rather than an event, so a late joiner or a lost snapshot is corrected by the next baseline. The blind goes
	# to its owner alone, or an opponent would know the moment somebody could not see. No relevance change for a beacon:
	# turning `always_relevant` off would drop the player from everybody's snapshot.
	var _blind := replicate(&"net_blind", GSNetVar.Type.BOOL).to_owner_only()
	replicate(&"net_beacon", GSNetVar.Type.BOOL)
	replicate(&"net_flashlight", GSNetVar.Type.BOOL)
	replicate(&"net_warp", GSNetVar.Type.UINT).bits(4)


func _net_apply_input(input: GSNetInput, _tick: int) -> void:
	var command := input as WoNetCommand

	if command != null:
		last_move = command.move
		last_slot = command.slot
		last_grab = command.grab

		if player != null:
			player.wanted_slot = command.slot
			player.wants_grab = command.grab


## On the authority the whole game ticks as one (players move, then platforms are stepped, then what landed on what is
## decided), so the first behaviour through drives the world. A predicting client simulates its one predicted player;
## everything else is somebody else's answer.
func _net_simulate(tick: int, delta: float) -> void:
	if player == null:
		return

	if identity != null and identity.is_authoritative:
		# The bridge pulls every behaviour itself, once the world has ticked.
		if bridge != null:
			bridge.ensure_game_ticked(tick)
	else:
		# The prediction: the controller's own tick, which poses the course at this tick
		# first and lets it act on the player after (see [WoController]) — the same three
		# steps the server takes, so a knock predicted here is the knock the server decides.
		player.controller.apply_command(last_move.duplicate_command())
		player.controller.simulate_tick(tick, delta)
		pull()


## What the simulation left this player as, onto the replicated fields (see [WoSeatWire]).
func pull() -> void:
	WoSeatWire.pull(self)


## The server's answer, adopted wholesale. On the owner it is the rewind half of
## reconciliation and the predictor replays every unacknowledged command on top.
func _net_state_applied(tick: int) -> void:
	WoSeatWire.applied(self, tick)


## Every frame on a remote player. Without this the interpolator's work sits in a property
## nothing reads and a remote player moves in snapshot-sized steps.
func _net_interpolated(_tick: int) -> void:
	WoSeatWire.interpolated(self)
