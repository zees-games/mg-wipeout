extends "headless_io_rig.gd"
## headless_io's deferred-draw section: the course world's meshes sliced behind a closed load gate.

const WoCourseIo := preload("../game/wo_course_io.gd")

var _expect_sections := 1
var _expect_checks := 7


## A drawing client behind a closed load gate builds the world's logic and collision at once and its meshes over the
## next frames (GSMapWorld option defer_draw, GSMapSlicedBuild.world_draw); the result is the one-frame world.
func _deferred_draw_section(doc: Dictionary) -> void:
	_expect_sections += 1
	_expect_checks += 4
	var game := await _fresh_world(doc)
	var one_frame := _world_meshes(game)

	_section("behind a closed load gate the meshes come after the world")
	var gate := GSLoadGate.new()
	gate.register_service = false
	gate.require_camera = false
	add_child(gate)
	gate.hold(&"test", "test")
	var built := game.build_stage(doc)
	var world: GSMapWorld = game.stage.io.world if game.stage.io != null else null
	_check(built.ok and world != null and world.draw_pending and _world_meshes(game) == 0,
		"the world is built and its meshes wait", "%d meshes" % _world_meshes(game))
	_check(world != null and world.visual.find_children("col_*", "CollisionObject3D", true, false).size() > 0,
		"its collision is there already")
	var frames := 0

	while world != null and is_instance_valid(world) and world.draw_pending and frames < 1200:
		await get_tree().process_frame
		frames += 1

	_check(one_frame > 0 and _world_meshes(game) == one_frame, "then the same meshes as a one-frame build",
		"%d vs %d after %d frames" % [_world_meshes(game), one_frame, frames])
	_check(gate.reasons().size() == 1 and gate.reasons()[0] == &"test", "and the gate is let go", str(gate.reasons()))
	gate.release(&"test")
	remove_child(gate)
	gate.free()
	_finished()


## The meshes of the map's models in [param game]'s io world.
func _world_meshes(game: WoGame) -> int:
	var io: WoCourseIo = game.stage.io if game.stage != null else null

	if io == null or io.world == null:
		return 0

	# The map's models only: props and dressing are not deferred.
	var n := 0

	for c: Node in io.world.visual.get_children():
		if c.has_meta(&"model"):
			n += c.find_children("*", "MeshInstance3D", true, false).size()

	return n
