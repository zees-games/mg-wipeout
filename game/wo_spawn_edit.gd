extends RefCounted

## F9 spawn editing for mg-wipeout: gs-game's [GSGameMapEditSpawns] over the start pen (team 1). A course with the map's own `info_player_*` points offers each of them; one without offers the pen's centre, and an edit then carries every seat of the pen along with it ([method WoCourseBase.start_spot]). The handover arena's spawn areas are shuffled per round and are not edited here.

const GAME_ID := "mg-wipeout"
const TEAM := "1"


## The model over [param game]'s current course, whatever it is when asked.
static func make_model(game: Node) -> GSGameMapEditSpawns:
	var id_fn := func() -> String: return String(game.stage.id()) if game.stage != null else ""
	var base_fn := func(_map_id: String) -> Array: return make_points(game.stage) if game.stage != null else []
	return GSGameMapEditSpawns.make(GAME_ID, id_fn, base_fn)


## [param game]'s model, made on the first ask and kept across courses.
static func model_for(game: Node) -> GSGameMapEditSpawns:
	if game.spawn_model == null:
		game.spawn_model = make_model(game)
	return game.spawn_model


## The course's start points: its io spawns, else the pen's centre.
static func make_points(course: Node) -> Array[Variant]:
	var out: Array[Variant] = []
	var io: Array = course.io_spawns()
	for i in io.size():
		var spawn: Dictionary = io[i]
		out.append({"id": "spawn_%d" % i, "pos": spawn["origin"], "yaw": course._yaw_of_spawn(float(spawn["yaw"])), "team": TEAM})
	var start: Variant = course.doc.get("start")
	if out.is_empty() and start is Dictionary and (start as Dictionary).has("at"):
		out.append({"id": "start", "pos": (start as Dictionary)["at"], "yaw": float((start as Dictionary).get("yaw", 0.0)), "team": TEAM})
	return out


## Seat [param seat]'s start `[position, yaw]` given [param own], the course's own: carried to where an F9 edit put the points, or [param own] with no edit.
static func make_spot(course: Node, seat: int, own: Array[Variant]) -> Array[Variant]:
	var game: Node = course.get_parent()
	var model: GSGameMapEditSpawns = game.get("spawn_model") if game != null else null
	if model == null or course.doc.is_empty():
		return own
	var list: Array[Dictionary] = model.spawn_list(TEAM, String(course.id()))
	if list.is_empty():
		return own
	if not course.io_spawns().is_empty():
		var point: Dictionary = list[seat % list.size()]
		return [(point["pos"] as Vector3) + Vector3(0.0, 0.1, 0.0), float(point["yaw"])]
	var start: Variant = course.doc.get("start")
	if not start is Dictionary:
		return own
	var yaw := float((start as Dictionary)["yaw"])
	var to_yaw := float(list[0].get("yaw", yaw))
	var local := Basis(Vector3.UP, yaw).inverse() * ((own[0] as Vector3) - ((start as Dictionary)["at"] as Vector3))
	return [Basis(Vector3.UP, to_yaw) * local + (list[0]["pos"] as Vector3), float(own[1]) - yaw + to_yaw]


## Registers the model's profile set on [param wb] before it starts, adds [param wb] to [param host], and attaches F9 once its api exists (with_editor).
static func wire(game: Node, wb: GSGameWorkbench, host: Node, with_editor: bool) -> void:
	var model := model_for(game)
	model.register(wb)
	host.add_child(wb)
	if with_editor:
		model.attach_when_ready(host, wb, func() -> Camera3D: return host.get_viewport().get_camera_3d(), func() -> Node: return game.stage)
