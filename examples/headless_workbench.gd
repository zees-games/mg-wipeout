extends GSGameWorkbenchSuite

## mg-wipeout: the workbench over the config binder, one edit per profile set, the export and its cfg round trip.
## Run: godot --headless --path . res://examples/headless_workbench.tscn

const WoConfig := preload("../game/wo_config.gd")


func _make_config() -> GSConfig:
	return WoConfig.new()


func _make_binder(config: GSConfig) -> GSGameConfigBinder:
	return WoConfig.make_binder(config)


## One course with two start points, so the F9 section moves one.
func _make_spawn_model() -> GSGameMapEditSpawns:
	var points: Array = [{"id": "a", "pos": Vector3(0, 0, 0), "yaw": 0.0, "team": "1"}, {"id": "b", "pos": Vector3(4, 0, 2), "yaw": 90.0, "team": "1"}]
	return GSGameMapEditSpawns.make("mg-wipeout", func() -> String: return "box", func(_map_id: String) -> Array: return points)
