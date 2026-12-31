extends GSNetBehaviour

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

## Both halves of a tick, a peer's command and the step, in gs-sim. The server and the predictor call it directly; the two
## methods below are for a script that calls or extends them.
var _seat_wire: Object = WoSeatWire.seat
var _scale := GSFpsNetSync
var _work: RefCounted = WoSeatWire.player_work

## Retained, not cleared: a player whose packet was lost keeps moving in a straight line
## rather than stopping dead. The controller says the same of its own command.
var last_move: GSFpsCommand = GSFpsCommand.new()

## And the slot they last asked for, which is simulation state on the showdown's side of
## the round: the arsenal is edge-triggered against it.
var last_slot: int = 0

var last_grab: bool = false

var last_state_tick: int = -1
