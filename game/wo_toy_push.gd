extends RefCounted
## Everybody walking against the toys, gathered as a row each and pushed in one call a tick.

const WoPlayer := preload("wo_player.gd")

var _feet := PackedVector3Array()
var _velocities := PackedVector3Array()
var _radii := PackedFloat64Array()
var _heights := PackedFloat64Array()


## One player's row for this tick; nobody dead or watching pushes a toy.
func add(player: WoPlayer) -> void:
	if not player.is_alive() or player.watching:
		return
	var state := player.controller.state
	var tunables := player.controller.tunables
	var _f := _feet.push_back(state.position)
	var _v := _velocities.push_back(state.velocity)
	var _r := _radii.push_back(tunables.radius if tunables != null else 0.35)
	var _h := _heights.push_back(lerpf(tunables.stand_height, tunables.crouch_height, state.crouch_fraction) if tunables != null else 1.8)


## Everybody added since the last push, against [param box]. Server side.
func push(box: GSPropBodyBox) -> void:
	_push_rows(box)
	_feet.clear()
	_velocities.clear()
	_radii.clear()
	_heights.clear()


## The rows in one native call; one by one with a gs-props that has no `push_all`.
func _push_rows(box: GSPropBodyBox) -> void:
	if box.has_method(&"push_all"): # perf-lint: allow dynamic_call one a tick; gs-props before API 15 has no push_all
		var _pushed: int = box.call(&"push_all", _feet, _velocities, _radii, _heights) # perf-lint: allow dynamic_call one a tick
		return
	for i in _feet.size():
		var _pushed := box.push_from(_feet[i], _velocities[i], _radii[i], _heights[i])
