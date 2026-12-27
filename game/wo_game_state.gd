extends Node3D
## Constants and plain state the simulation and its stand-ins share.

const WoCatalogue := preload("wo_catalogue.gd")
const WoConfig := preload("wo_config.gd")
const WoCourse := preload("wo_course.gd")
const WoIoBot := preload("wo_io_bot.gd")
const WoPlayer := preload("wo_player.gd")
const WoProgress := preload("wo_progress.gd")
const WoRacer := preload("wo_racer.gd")
const WoSpawnEdit := preload("wo_spawn_edit.gd")

## The tick's questions about every player at once (`GSSimWipeoutWatch`); null without gs-sim, and nothing is seen.
var _watch: Object = ClassDB.instantiate(&"GSSimWipeoutWatch") if GSSim.has(&"wipeout_watch") else null

## Everybody's hands at once (`GSSimWipeoutHands`): the use key, the trigger, what is carried; null without gs-sim.
var _hands: Object = ClassDB.instantiate(&"GSSimWipeoutHands") if GSSim.has(&"wipeout_hands") else null

## What a row of the hands' tick asks for: a first gravity gun, a prop let go, reached for, thrown, or gone.
enum Hand { EMPTY, DROP, PULL, THROW, LOST }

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
var catalogue: WoCatalogue = null

## The course the start menu asked for, kept until it can be laid out (its pack may still be arriving).
var start_map_id: StringName = asked_start_map()

## What the start menu's player set by hand, over what a map asks for.
var start_changes: Dictionary[String, bool] = asked_changes()

## The course the next round plays, set by the players' vote ([code]game/wo_vote.gd[/code]) or
## an operator, and used once. Empty lets the rotation choose.
var next_course_id: StringName = &""


## Whether this instance decides anything. A client sets this false.
@export var authoritative: bool = true

var combat: GSCombatManager = null

## `func(player_id: StringName) -> bool`: whether a player may be hurt now, assigned by the
## module from gs-game's `can_peer_be_harmed`. Unset offline, and a bot is never loading.
var harm_gate: Callable = Callable()

var physics: GSPhysicsLayout = null

@export_range(1, 240, 1) var tick_rate: int = 64


## True while the start menu's choice waits to be laid out and can be.
# hot-script: runs when a map is laid out, not per tick
func _start_map_ready() -> bool:
	return start_map_id != &"" and catalogue != null and catalogue.holds(start_map_id)


## What the start menu asked for becomes the next course as soon as this session has it; a vote since then outranks it.
# hot-script: runs when a map is laid out, not per tick
func _take_start_map() -> void:
	if next_course_id == &"" and _start_map_ready():
		next_course_id = start_map_id
	if next_course_id != &"":
		start_map_id = &""


## The course this session was asked to open on (the start menu, a "Play map" link), or empty. By path:
## a GameSpice Game without the reader asks for none.
# hot-script: read when a session opens, never per tick
static func asked_start_map() -> StringName:
	var path := "res://addons/gs_game/runtime/gs_game_start_options.gd"
	return load(path).start_map() if ResourceLoader.exists(path) else &""


## The options the player changed in the start menu (a set of cvar names): a map's own value gives way to these.
# hot-script: read when a session opens, never per tick
static func asked_changes() -> Dictionary[String, bool]:
	var path := "res://addons/gs_game/runtime/gs_game_start_options.gd"
	var out: Dictionary[String, bool]
	if ResourceLoader.exists(path):
		out.assign(load(path).changed_keys())
	return out
