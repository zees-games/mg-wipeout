extends Node3D
## Constants and plain state the simulation and its stand-ins share.

const WoConfig := preload("wo_config.gd")
const WoCourse := preload("wo_course.gd")
const WoIoBot := preload("wo_io_bot.gd")
const WoPlayer := preload("wo_player.gd")
const WoProgress := preload("wo_progress.gd")
const WoRacer := preload("wo_racer.gd")
const WoSpawnEdit := preload("wo_spawn_edit.gd")

## This tick's walkers against the toys, kept between ticks.
var _toy_push := preload("wo_toy_push.gd").new()

## The ragdoll reaction a knockout at low health gets: a flight, not a fall. This game's own
## entry on gs-player-char's stock set, on the server (which picks it) and on the client (which
## looks it up by this id). Weight 0 so a roll never picks it; only [method decide_death] names it.
const FLING := &"wipeout_fling"

## How far a prop may be from somebody's eyes to be picked up, in metres.
const GRAB_REACH := 3.5

# Team colours and names are gs-team's, for any number of teams: [method GSTeamSet.palette_colour] and
# [method GSTeamSet.palette_name] (index 0 is team id 1).

## Which part of the round it is.
enum Phase {
	## Between rounds, or waiting for enough people to start one.
	IDLE,
	## Everybody on the start pad behind the gate.
	COUNTDOWN,
	## The gate is down and the course is open.
	COURSE,
	## The finishers are in the arena, unhurtable, while the props land.
	HANDOVER,
	## The final death.
	FINALE,
}

## The course, or during a final death the arena. One node, rebuilt. See [method _begin_handover].
var stage: WoCourse = null
## F9 spawn editing over the stage ([WoSpawnEdit]), which the stage reaches through its parent; made when the first workbench wires it.
var spawn_model: GSGameMapEditSpawns = null

var props: GSPropSpawner = null

var random: GSRandomManager = null

var body_rules: GSPlayerBodyRules = GSPlayerBodyRules.new()

var progress: WoProgress = null

## player id -> WoPlayer.
var players: Dictionary = {}

## player id -> side. A team id with teams, a side of one's own (100+) without.
var sides: Dictionary = {}

var round_number: int = 0

var phase: int = Phase.IDLE

## The pickups lying in an arena: id -> {weapon, at}.
var pickups: Dictionary = {}

var _tick: int = 0

@export var config: WoConfig = null

## Whether this instance decides anything. A client sets this false.
@export var authoritative: bool = true

var combat: GSCombatManager = null

## `func(player_id: StringName) -> bool`: whether a player may be hurt now, assigned by the
## module from gs-game's `can_peer_be_harmed`. Unset offline, and a bot is never loading.
var harm_gate: Callable = Callable()

var physics: GSPhysicsLayout = null

@export_range(1, 240, 1) var tick_rate: int = 64
