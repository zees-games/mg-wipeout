extends "wo_game_runners.gd"

## What a map's own logic does to people on a course: hurts, falls, teleports, pushes, uses and shots.

const DIED_FELL := &"fell"
const DIED_STRUCK := &"struck"

## How far a use key reaches on a course that runs its map's entities.
const IO_USE_REACH := 2.6

## Somebody fell in and was put back. Not a death: the course goes on.
signal player_fell(player_id: StringName, checkpoint: int)

## The last events an io world's map raised that nothing here plays (text, hints, scores), for
## `describe()` and the suites. Capped.
var io_events: Array[Variant] = []

## What the map's own logic did to people, for the suites: teleports, pushes, hurts.
var io_log: Dictionary[Variant, Variant] = {"teleports": 0, "pushes": 0, "hurts": 0, "uses": 0}

## Where the map teleported whom, in order: `{"body": WoPlayer, "to": Vector3}`. Capped.
var io_teleported: Array[Variant] = []

var _io_bodies: Array[Variant] = []

## player id -> `{GSMapHurt: true}`: the hurt volumes a respawned body stands in, which do not hurt it until it
## has left them. A map's anti-camp volume (switched on 30 s in around its spawn) would otherwise kill each
## respawn in the same place, forever.
var _hurt_grace: Dictionary[Variant, Variant] = {}
## player id -> the [method io_body] a tick's step reuses. The volumes keep the bodies in them, never writing one.
var _io_kept: Dictionary[Variant, Variant] = {}
## Where each protected body stood when its volumes were last tested: one that has not moved is in the same ones.
var _hurt_grace_at: Dictionary[Variant, Variant] = {}


## Whether [param player_id] may be damaged, eliminated or counted as across now: false while
## their client is behind its loading cover. True for anybody the gate does not know (bots,
## offline).
func can_be_harmed(player_id: StringName) -> bool:
	return not harm_gate.is_valid() or bool(harm_gate.call(player_id))


## Once a tick, after everybody moved: the map's entity logic and volumes see who is where.
func _step_io() -> void:
	if _hands != null:
		_hands.map_step(self)


## The body a map's volumes and filters see for [param player]. On no Source team (0): a map's team filter then
## passes only what it names the other way round (Pauls' knife-round teleports are for terrorists, and sit on its
## start line); headless_io reports which filters turn a runner away.
func io_body(player: WoPlayer) -> Dictionary:
	return _hands.body_of(player) if _hands != null else {}


## The grab key as "use" on a course that runs its map's entities: an edge, and the first mover
## the player's eyes meet within reach is pressed (a button, a door).
func _use_io() -> void:
	if _hands != null:
		_hands.map_use(self)


## Spawn protection from the hurt volumes round [param player]'s feet, for as long as it stays in them.
func _protect_from_hurts(player: WoPlayer) -> void:
	if _hands != null:
		_hands.protect(self, player)


func _io_damage(body: Variant, amount: float, _kind: String, attacker: Variant) -> void:
	if _hands != null and body is WoPlayer:
		_hands.map_damage(self, body, amount, attacker)


func _io_move(body: Variant, motion: Variant) -> void:
	if _hands != null and body is WoPlayer:
		_hands.map_motion(self, body, motion)


func _io_event(kind: String, data: Dictionary) -> void:
	if _hands != null:
		_hands.map_event(self, kind, data)


## Takes [param amount] of a player's health on the course once the shared checks pass: authority, a course in play,
## health on, alive, not yet across. The health they had BEFORE rides in the damage's context, because the death is
## decided from it ([method decide_death]). True when charged.
func _hurt_on_course(player: WoPlayer, amount: float, why: StringName, direction: Vector3) -> bool:
	return _hands != null and _hands.hurt_course(self, player, amount, why, direction)


func _fell(player: WoPlayer) -> void:
	if stage.is_arena():
		if player.watching:
			var spot := stage.gallery_spot(0)
			player.place_at(spot[0], spot[1])
			return

		if player.is_alive() and combat != null:
			var damage := GSDamage.make(0, player.entity_id, player.health.max_health * 4.0, null)
			damage.point = player.controller.state.position
			damage.direction = Vector3.DOWN
			damage.tick = _tick
			damage.context = {"why": DIED_FELL}
			var _applied := combat.apply_damage(damage)
		return

	# On a course a fall costs time only: back to the last checkpoint, the start, or (if finished) the lounge. A seat
	# behind its loading cover is put back but the fall is not counted and the checkpoint kept: it did not choose to
	# be there.
	if not can_be_harmed(player.player_id):
		var home := stage.respawn_point(player.checkpoint, 0)
		player.place_at(home[0], home[1])
		return

	# Instant death: the water is fatal and the round is over for them. Through the damage
	# path, so the body falls, the kill is counted and `_on_player_died` seats them in the lounge.
	if config.instant_death and authoritative and not player.finished and combat != null \
			and player.health != null and player.is_alive():
		player.air_peak = -INF
		var lethal := GSDamage.make(0, player.entity_id, player.health.max_health * 4.0, null)
		lethal.point = player.controller.state.position
		lethal.direction = Vector3.DOWN
		lethal.tick = _tick
		lethal.context = {"why": DIED_FELL}
		var _killed := combat.apply_damage(lethal)
		return

	player.falls += 1
	player.air_peak = -INF

	if player.finished:
		var spot := stage.lounge_spot(player.place)
		player.place_at(spot[0], spot[1])
	else:
		var spot := stage.respawn_point(player.checkpoint, player.falls % 5)
		player.place_at(spot[0], spot[1])
		_protect_from_hurts(player)

		# Back at the checkpoint healed, as crossing it heals: the knock that threw you in already cost the time, and
		# on long courses the health cost added up until stand-ins were knocked OUT of the round. Knocks along a deck
		# that do not end in the water still add up, so `course_deaths_eliminate` means something.
		if config.checkpoint_heals and authoritative and player.health != null and player.is_alive():
			var _healed := player.health.heal(player.health.max_health)

	if player.is_bot:
		runners.fell(self, player.player_id, player.controller.state.position)

	if progress != null:
		progress.on_fell(player.player_id)

	player_fell.emit(player.player_id, player.checkpoint)
