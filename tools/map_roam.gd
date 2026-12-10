extends GSGameMapRoam

## Wipeout's map roam (docs/map-roam.md) on gs-game's shared GSGameMapRoam: this file only builds one course or arena the way a client draws it
## (WoCourse with its world and dressing) and names its spawns. tools/map_roam.sh drives it. A "map" here is a course or arena id.

const WoCatalogue := preload("../game/wo_catalogue.gd")
const WoCourse := preload("../game/wo_course.gd")

var _catalogue: WoCatalogue = null


func _default_maps() -> PackedStringArray:
	var ids := PackedStringArray()
	for id: StringName in _docs().keys():
		ids.append(str(id))
	ids.sort()
	return ids


func _docs() -> Dictionary:
	if _catalogue == null:
		_catalogue = WoCatalogue.new()
		var _loaded := _catalogue.load_from("courses")
	var all: Dictionary = _catalogue.courses.duplicate()
	all.merge(_catalogue.arenas)
	return all


func _load_map(id: String, holder: Node3D) -> Dictionary:
	var raw: Variant = _docs().get(StringName(id))
	if raw == null:
		return {}
	var course := WoCourse.new()
	course.draw_world = true
	holder.add_child(course)
	var built := course.build((raw as Dictionary).duplicate(true))
	if not built.ok:
		push_error("map_roam: %s: %s" % [id, built.error.message])
		return {}
	var spawns: Array[Vector3] = []
	if course.is_course():
		spawns.append(course.doc["start"]["at"])
	else:
		for spawn: Dictionary in course.doc.get("spawns", []):
			spawns.append(spawn["at"])
	return {"scene": course, "body": course, "spawns": spawns, "nav_source": null}
