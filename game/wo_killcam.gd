extends Node

## The final killcam. Client side: every drawn frame goes into gs-replay's [GSKillcamBuffer]; when a round ends on
## a kill, [GSKillcam] replays it from the killer's eye before the reveal. No killer (a fall, a clock) goes straight
## to [signal over]. The length is `mp_killcam_time`.

const CHANNEL := "wo.killcam"
const WoPlayer := preload("wo_player.gd")
const WoWeaponIcons := preload("wo_weapon_icons.gd")
## Nobody in a Wipeout replay rides anything.
const NO_BUSES: Dictionary = {}

## Skip keys: the ones a runner's hands are on.
const SKIP_ACTIONS: PackedStringArray = ["gs_fps_jump", "ui_cancel", "ui_accept"]

## The killcam is over, or never began; the end-of-round flow goes on from here.
signal over(skipped: bool)

## `func() -> Dictionary` of id to WoPlayer.
var players_fn: Callable = Callable()

## Seconds of replay; 0 disables.
var seconds_fn: Callable = func() -> float: return 7.0

## Seconds, monotonic. Injected by a test.
var now_fn: Callable = func() -> float: return Time.get_ticks_usec() / 1000000.0  # hot-script: hook callback for events, setup or a script override, not on a traced tick path. Per-tick work here: WRITE IT IN RUST.

## Nodes hidden while the replay runs (the HUD): anything with `visible`.
var hide_while_playing: Array = []

var buffer := GSKillcamBuffer.new()
var killcam: GSKillcam = null
var camera: Camera3D = null

## Where the camera sits ([enum GSKillViewRules.Camera]): the server's `mp_killview_camera`.
var camera_mode_fn: Callable = func() -> int: return GSKillViewRules.Camera.EYE  # hot-script: hook callback for events, setup or a script override, not on a traced tick path. Per-tick work here: WRITE IT IN RUST.

## Layers the camera boom stops against.
var world_mask: int = 1

var _previous_camera: Camera3D = null
var _framing: GSKillcamFraming = null
var _base_fov: float = 75.0
var _hidden: Dictionary = {}
## How each figure stood before the replay; the next presented frame draws them again.
var _touched: Dictionary = {}
var _client: Node = null
var _figures: RefCounted = null
var _framing_class := GSKillcamFraming
var _camera_stage: RefCounted = GSKillcamHost.stage
var _view: Object = GSNativeHooks.make(&"GSSimWipeoutView", "the final killcam")
var _replay: Object = GSNativeHooks.make(&"GSSimRoundReplay", "the final killcam")


func _ready() -> void:
	killcam = GSKillcam.new()
	killcam.name = "Killcam"
	killcam.skip_actions = SKIP_ACTIONS
	killcam.icon_provider = func(id: String) -> Texture2D:
		return WoWeaponIcons.shared.menu_texture(StringName(id))
	add_child(killcam)
	killcam.started.connect(_on_started)
	if _view != null:
		killcam.frame_drawn.connect(_view.apply_replay.bind(self))
	killcam.finished.connect(_on_finished)
	camera = Camera3D.new()
	camera.name = "KillcamCamera"
	add_child(camera)


func is_playing() -> bool:
	return killcam != null and killcam.is_active()


## Records this frame, after every body is presented; while the replay runs it records only
## while the killcam waits for the frames after the kill.
# native-twin: GSSimWipeoutView.replay_frame
func frame() -> void:
	if _view != null:
		GSSimWipeoutView.replay_frame(self)


func note_kill(killer: String, victim: String, cause: String, weapon_id: String = "") -> void:
	if killer == "":
		return
	buffer.note_event(now_fn.call(), &"kill", {"killer": killer, "victim": victim, "cause": cause, "weapon_id": weapon_id})


## Forgets the last round's kills, so a round that ends on a fall replays nothing.
func new_round() -> void:
	buffer.clear()


## The round ended: replay its last kill if there is one. False means [signal over] has been
## emitted and nothing plays.
func round_ended() -> bool:
	if killcam == null or is_playing():
		return is_playing()
	killcam.max_seconds = maxf(float(seconds_fn.call()), 0.0)
	var kill := buffer.last_event(&"kill")
	var killer: WoPlayer = _player(String(kill["data"].get("killer", ""))) if not kill.is_empty() else null
	if not killcam.enabled() or killer == null:
		over.emit(false)
		return false
	var victim: WoPlayer = _player(String(kill["data"].get("victim", "")))
	var played := killcam.play(buffer, kill, {
		"killer": killer.display_name,
		"victim": victim.display_name if victim != null else "",
		"weapon": String(kill["data"].get("cause", "")).capitalize(),
		"weapon_id": String(kill["data"].get("weapon_id", "")),
		"hint": "Jump to skip",
	})
	if not played.ok:
		GSLog.debug(CHANNEL, "no final killcam", {"why": played.error.message})
		over.emit(false)
		return false
	return true


func skip() -> void:
	if killcam != null:
		killcam.skip()


func _player(key: String) -> WoPlayer:
	if key == "" or not players_fn.is_valid():
		return null
	var all: Dictionary = players_fn.call()
	var p: Variant = all.get(StringName(key))
	return p as WoPlayer if p is WoPlayer and is_instance_valid(p) else null


func _on_started(_kill: Dictionary) -> void:
	_previous_camera = get_viewport().get_camera_3d() if is_inside_tree() else null
	if _previous_camera != null and _previous_camera != camera:
		camera.fov = _previous_camera.fov
		camera.cull_mask = _previous_camera.cull_mask
	_base_fov = camera.fov
	if _framing != null:
		_framing.reset()
	camera.make_current()
	for n: Variant in hide_while_playing:
		if n is Object and is_instance_valid(n) and (n as Object).get(&"visible") != null:
			_hidden[n] = bool((n as Object).get(&"visible"))
			(n as Object).set(&"visible", false)
	GSLog.info(CHANNEL, "final killcam", killcam.describe())


func _on_finished(skipped: bool) -> void:
	for n: Variant in _hidden:
		if is_instance_valid(n):
			(n as Object).set(&"visible", _hidden[n])
	_hidden.clear()
	_touched.clear()
	if _previous_camera != null and is_instance_valid(_previous_camera):
		_previous_camera.make_current()
	_previous_camera = null
	over.emit(skipped)


func describe_lines() -> PackedStringArray:
	var out := buffer.describe_lines()
	if killcam != null:
		out.append_array(killcam.describe_lines())
	return out
