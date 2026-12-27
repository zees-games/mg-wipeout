extends Node3D
## Where each piece is at a tick, as a pure function of it, and the state those functions read.

const WoCourseIo := preload("wo_course_io.gd")

const WoTextures := preload("wo_textures.gd")

const WoCourseDeck := preload("wo_course_deck.gd")

## The capsule a player is measured as, in metres. Matches [WoPlayer]'s tunables.
const PLAYER_RADIUS := 0.35

const PLAYER_HEIGHT := 1.8

const PLAYER_CROUCHED := 0.9

## Seconds either side of a stand-in's time on a tile that the tile must be up too
## ([method tile_crossing_clear]): a run is not quite the model's.
const TILE_MARGIN_SECONDS := 0.08

## The margin in force; [member WoConfig.bot_tile_margin_seconds] on the server.
var tile_margin_seconds: float = TILE_MARGIN_SECONDS

## The map's own entity logic when a `world` piece says `"io": true`; else null.
var io: WoCourseIo = null

## Ticks a second, for turning a tick into the time every formula is written in.
var tick_rate: int = 64

## One per piece, in document order. See [method _make_piece].
var pieces: Array[Dictionary] = []

## Collider instance id -> [code][piece index, sub-index][/code], for the carry and the bounce.
var _by_collider: Dictionary = {}

## "piece/col" to whether that column of tiles can be crossed at all. See [method tile_column_crossable].
var _crossable: Dictionary = {}

## The tick the moving pieces were last posed at, so a second call for the same tick is free.
var _posed_tick: int = -2147483648

var _posed_time: float = -1.0


## The course as built in gs-sim (see [WoCourseDeck]), which places every moving piece; null before the first ask.
var _deck: WoCourseDeck = null
var _deck_built := false


## The decks of the course as built, written on the first ask. Null without gs-sim, and then nothing moves.
func native_deck() -> WoCourseDeck:
	if not _deck_built or (_deck != null and _deck.count != pieces.size()):
		_deck_built = true
		_deck = WoCourseDeck.make(pieces) as WoCourseDeck

	if _deck != null:
		_deck.set_rate(tick_rate)

	return _deck


## Forgets the native decks: the next ask writes the course again. `clear()` calls it.
func drop_native_deck() -> void:
	_deck = null
	_deck_built = false


static func _yaw_basis(yaw_degrees: float) -> Basis:
	return Basis(Vector3.UP, deg_to_rad(yaw_degrees))


## Puts [param body] at [param at] in the node AND in the physics server, now. The node alone
## is a tick late (transforms flush at the next frame), so a client replaying past ticks would
## sweep them against obstacles where they were a frame ago.
static func _place(body: Node3D, at: Transform3D) -> void:
	body.transform = at

	if body is CollisionObject3D and body.is_inside_tree():
		PhysicsServer3D.body_set_state(
			(body as CollisionObject3D).get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM,
			body.global_transform
		)


static func _conveyor_basis(spec: Dictionary) -> Basis:
	return _yaw_basis(float(spec.get("yaw", 0.0))) * Basis(Vector3.RIGHT, deg_to_rad(float(spec.get("pitch", 0.0))))


## Poses every moving piece at [param tick]. Idempotent per tick.
func pose_at(tick: int) -> void:
	if io != null:
		io.pose_at(tick)

	if tick == _posed_tick:
		return

	pose_at_time(float(tick) / float(maxi(tick_rate, 1)))
	_posed_tick = tick


## Poses every moving piece at [param seconds]. What a client draws between two ticks. Forgets
## the tick it was posed at: colliders have moved off it, so the next [method pose_at] must not
## take the shortcut.
func pose_at_time(seconds: float) -> void:
	_posed_time = seconds
	_posed_tick = -2147483648
	var deck := native_deck()

	if deck != null:
		deck.pose(seconds)


## Where [param piece] is at [param t] seconds, in the course's frame.
func transform_of(piece: Dictionary, t: float) -> Transform3D:
	var deck := native_deck()

	if deck == null or not bool(piece["moving"]):
		return (piece["node"] as Node3D).transform

	return deck.table.transform_at(int(piece["index"]), t)
