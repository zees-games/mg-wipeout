extends GSGameCheckSuite

const Roam := preload("../tools/map_roam.gd")

## tools/map_roam.gd (gs-game's shared GSGameMapRoam, docs/map-roam.md) builds every course and arena for the roam: a map that loads gives the
## roam its visible scene, a collision body and the spawns it starts a nav tour from. The roam itself needs a GPU box; this checks the hook.

const MAPS := 2
const CHECKS := 3 + 5 * MAPS

var _entered := 0
var _finished := 0


func _ready() -> void:
	GSLog.set_level(GSLog.Level.ERROR)
	_run.call_deferred()


func _run() -> void:
	print("mg-wipeout: map roam hook builds the courses")
	_entered += 1
	var roam = Roam.new()
	var ids: PackedStringArray = roam._default_maps()
	_check(not ids.is_empty(), "the roam has maps to walk", str(ids))
	var unused := Node3D.new()
	_check((roam._load_map("no-such-course", unused) as Dictionary).is_empty(), "an unknown id is no map")
	unused.free()
	var ran := 0
	for id in ids:
		if ran >= MAPS:
			break
		ran += 1
		var holder := Node3D.new()
		add_child(holder)
		var loaded: Dictionary = await roam._load_map(id, holder)
		_check(not loaded.is_empty(), "%s loads" % id)
		var spawns: Array = loaded.get("spawns", [])
		_check(not spawns.is_empty(), "%s names a spawn" % id, str(spawns.size()))
		_check(loaded.get("scene") is Node3D and loaded.get("body") is Node3D, "%s gives a scene and a collision body" % id)
		_check(_meshes(loaded.get("scene")) > 0, "%s has visible meshes to sweep" % id)
		_check(_bodies(loaded.get("body")) > 0, "%s has collision to walk on" % id)
		holder.queue_free()
	_check(ran == MAPS or ids.size() < MAPS, "%d maps were built" % MAPS)
	roam.free()
	_finished += 1
	_report_sections(_entered, _finished, 1, CHECKS - (MAPS - ran) * 5)


func _meshes(node: Node) -> int:
	var n := 1 if node is MeshInstance3D else 0
	for child in node.get_children():
		n += _meshes(child)
	return n


func _bodies(node: Node) -> int:
	var n := 1 if node is CollisionObject3D else 0
	for child in node.get_children():
		n += _bodies(child)
	return n
