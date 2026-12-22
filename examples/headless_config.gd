extends GSGameCheckSuite

## Run: `godot --headless --path . res://examples/headless_config.tscn`.

const WoConfig := preload("../game/wo_config.gd")
const WoGame := preload("../game/wo_game.gd")
const WoAvatars := preload("../game/wo_avatars.gd")
const WoFigure := preload("../game/wo_figure.gd")
const WoBlurb := preload("../game/wo_blurb.gd")
const WoWorld := preload("../game/wo_world.gd")
## One directory per suite process (the probe child is handed its parent's): user:// is shared by
## every copy of this project on a box, and two suites at once wrote and deleted each other's cfg files.
const ROOT_ARG := "--cfgroot="
var ROOT := _root()
const GAME := "mg-wipeout"
const CHECKS := 41
const SECTIONS := 5

var _entered := 0
var _finished := 0


func _ready() -> void:
	GSLog.set_level(GSLog.Level.FATAL)
	_run.call_deferred()


func _root() -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with(ROOT_ARG):
			return a.substr(ROOT_ARG.length())
	return "user://wo_cfgtest_%d" % OS.get_process_id()


## Every site skin (all eighteen) becomes a document the server accepts and is drawn by its own atlas; anything else is refused.
func _every_site_skin_is_worn() -> void:
	var wrong := PackedStringArray()
	for letter in "abcdefghijklmnopqr":
		var site := GSAvatar.make(&"builtin")
		site.set_part(&"top", StringName("top.skin-" + letter))
		var ours := WoAvatars.from_site(site)
		var index := WoAvatars.skin_index(ours)
		if index < 0 or not WoAvatars.schema().validate(ours).ok or not WoAvatars.SKIN_ATLASES[index].ends_with("texture-%s.png" % letter):
			wrong.append(letter)
	var unknown := GSAvatar.make(&"builtin")
	unknown.set_part(&"top", &"top.skin-z")
	_check(wrong.is_empty() and WoAvatars.from_site(unknown) == null
		and WoAvatars.SKIN_ATLASES.slice(0, WoAvatars.STOCK_COUNT) == WoFigure.ATLASES, "every site skin a member can own is worn as itself", ", ".join(wrong))


func _run() -> void:
	if OS.get_cmdline_user_args().has("--probe"):
		_probe()
		return
	print("mg-wipeout: config binder")
	_entered += 1
	var config := WoConfig.new()
	var binder := WoConfig.make_binder(config)
	binder.strict = true
	_art_root()
	_check(binder.load_layers().ok, "defaults load")
	_every_site_skin_is_worn()
	_check(binder.diff().is_empty(), "no diff at the code defaults")
	var keys := PackedStringArray()
	for e: Dictionary in binder.schema():
		keys.append(e["key"])
	for k in ["course_seconds", "finale_seconds", "knock_damage_per_speed", "thrown_seconds", "friendly_fire", "bot_hop_speed", "bot_ground_brake", "bot_tile_start_seconds", "bot_tile_margin_seconds", "gravity", "map_rotation_file"]:
		_check(keys.has(k), "%s is exposed" % k)

	var console := GSConsole.new()
	add_child(console)
	binder.bind_cvars(console.cvar, GSConVar.FLAG_ARCHIVE, console.has_name)
	console.set_cvar("wo_courses_per_round", "7")
	_check(config.courses_per_round == 7 and binder.source_of("courses_per_round") == "cvar", "a cvar writes the field")
	_check(binder.diff_yaml().contains("courses_per_round: 7"), "the diff names the edit")
	var schema_path := ROOT + "_config_schema.json"
	_check(binder.write_schema(schema_path).ok and FileAccess.file_exists(schema_path), "write_schema writes the schema")
	DirAccess.remove_absolute(schema_path)

	var bad := FileAccess.open(ROOT + "_config_bad.json", FileAccess.WRITE)
	bad.store_string('{"no_such_field": 1}')
	bad.close()
	var strict := WoConfig.make_binder(WoConfig.new(), ROOT + "_config_bad.json")
	strict.strict = true
	_check(not strict.load_layers().ok, "strict: an unknown key is refused")
	DirAccess.remove_absolute(ROOT + "_config_bad.json")

	_finished += 1
	_entered += 1
	_layers()
	_finished += 1
	_entered += 1
	_templates(binder)
	_finished += 1

	_entered += 1
	var wb := GSGameWorkbench.new()
	wb.panel_mode = 1
	wb.config = {"enabled": false}
	for set: GSProfileSet in binder.profile_sets():
		wb.add_set(set, set.rel_path)
	add_child(wb)
	_check(wb.start().ok, "the workbench starts")
	binder.attach(wb.api.runtime)
	var listed := PackedStringArray()
	for kind: String in wb.api.kinds():
		var got: GSResult = wb.api.handle(GSGameWorkbench.LOCAL_ACTOR, {"op": "get", "kind": kind, "id": binder.profile_id})
		if got.ok:
			listed.append_array(PackedStringArray((got.value as Dictionary).get("values", {}).keys()))
	var missing := PackedStringArray()
	for k in keys:
		if not listed.has(k):
			missing.append(k)
	_check(missing.is_empty() and binder.profile_sets().size() == 3, "the workbench lists all %d keys over %d files" % [keys.size(), binder.profile_sets().size()], ",".join(missing))
	var res: GSResult = wb.api.handle(GSGameWorkbench.LOCAL_ACTOR, {"op": "set", "kind": "config_round", "id": binder.profile_id, "key": "course_seconds", "value": 90.0})
	_check(res.ok and config.course_seconds == 90.0, "a workbench edit reaches the live config")
	var files: Dictionary = wb.exporter.call("collect")
	var text: String = files.get("cfg/game/mg-wipeout/config_round/game.yml", "")
	_check(text.contains("course_seconds: 90"), "the export holds the edit in the cfg layout")

	wb.free()
	console.free()
	_finished += 1
	_entered += 1
	_check_look()
	_finished += 1
	_report_sections(_entered, _finished, SECTIONS, CHECKS)


## The course blurb stays off the middle of every window shape, and an imported bake's cast is bounded.
func _check_look() -> void:
	for view: Vector2 in [Vector2(1920, 1080), Vector2(1280, 720), Vector2(2560, 1080), Vector2(1024, 768)]:
		var rect := WoBlurb.rect_for(view)
		var centre := Rect2(view * Vector2(0.3, 0.2), view * Vector2(0.4, 0.7))
		_check(not rect.intersects(centre) and rect.end.x <= view.x * 0.3 and rect.position.y < view.y * 0.2 + 100.0, "the blurb clears the middle at %dx%d" % [view.x, view.y], str(rect))
	var blue := GSMapSurfaces.limit_chroma(Vector3(0.192, 0.206, 0.877), WoWorld.MAX_CHROMA_RATIO)
	var ratio := maxf(blue.x, maxf(blue.y, blue.z)) / minf(blue.x, minf(blue.y, blue.z))
	_check(ratio <= WoWorld.MAX_CHROMA_RATIO + 0.01, "a saturated blue bake (Destiny Course) is brought within the ratio", "%s %.2f" % [blue, ratio])
	_check(GSMapSurfaces.limit_chroma(Vector3(0.2, 0.21, 0.19), WoWorld.MAX_CHROMA_RATIO) == Vector3(0.2, 0.21, 0.19), "a neutral bake is left alone")
	_check(GSMapSurfaces.limit_chroma(Vector3.ZERO, WoWorld.MAX_CHROMA_RATIO) == Vector3.ZERO, "a black page is left alone")


## Child process: loads the layers strictly over the test root and prints what the live config holds.
func _probe() -> void:
	var config := WoConfig.new()
	var binder := WoConfig.make_binder(config)
	binder.strict = true
	binder.roots = PackedStringArray([ProjectSettings.globalize_path(ROOT)])
	var loaded := binder.load_layers()
	var console := GSConsole.new()
	add_child(console)
	binder.bind_cvars(console.cvar, GSConVar.FLAG_ARCHIVE, console.has_name)
	print("PROBE ok=%s round=%s round_src=%s wind=%s wind_src=%s cvar=%s speed=%s speed_src=%s grav=%s grav_src=%s" % [
		loaded.ok, config.course_seconds, binder.source_of("course_seconds"), config.wind_strength, binder.source_of("wind_strength"),
		console.find_cvar("wo_wind_strength").get_string(), config.run_speed, binder.source_of("run_speed"),
		config.gravity, binder.source_of("gravity")])
	get_tree().quit(0)


func _write(rel: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(ROOT.path_join(rel).get_base_dir())
	var f := FileAccess.open(ROOT.path_join(rel), FileAccess.WRITE)
	f.store_string(text)
	f.close()


func _child() -> String:
	var out: Array = []
	OS.execute(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"),
		"res://examples/headless_config.tscn", "--", "--probe", ROOT_ARG + ROOT, "--wo-run-speed=7.5", "--wo-gravity=15.0"], out, true)
	return "".join(PackedStringArray(out))


## A value set in a cfg file, the environment and argv each reaches the live config, and later layers win.
func _layers() -> void:
	_write("game/%s/config_round/game.yml" % GAME, "course_seconds: 222.0\n")
	_write("game/%s/config_courses/game.yml" % GAME, "wind_strength: 9.0\n")
	OS.set_environment("WO_WIND_STRENGTH", "4.0")
	var text := _child()
	_check(text.contains("PROBE ok=true"), "the layers load strictly in a fresh process", text.right(300))
	_check(text.contains("round=222") and text.contains("round_src=yml"), "a cfg file reaches the live config")
	_check(text.contains("wind=4") and text.contains("wind_src=env") and text.contains("cvar=4"), "the environment beats a second file and reaches the cvar")
	_check(text.contains("speed=7.5") and text.contains("speed_src=argv"), "argv alone reaches the config")
	_check(text.contains("grav=15") and text.contains("grav_src=argv"), "a second argv flag reaches it too")
	OS.unset_environment("WO_WIND_STRENGTH")
	_write("game/%s/config_round/game.yml" % GAME, "wind_strength: 9.0\n")
	_check(_child().contains("PROBE ok=false"), "strict: a key in the wrong file is refused")
	var removed := GSPaths.remove_tree(ProjectSettings.globalize_path(ROOT))
	_check(removed.ok and not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(ROOT)), "the per-process cfg fixture directory is removed", ROOT if removed.ok else str(removed.error))


## The shipped cfg files hold every key, in step with WoConfig, and change nothing as they are.
func _templates(binder: GSGameConfigBinder) -> void:
	var files := binder.template_files()
	_check(files.size() == 3, "three shipped cfg files", str(files.size()))
	var stale := PackedStringArray()
	for path: String in files:
		if not FileAccess.file_exists("res://" + path) or FileAccess.get_file_as_string("res://" + path) != files[path]:
			stale.append(path)
	_check(stale.is_empty(), "the shipped files match the config (run addons/gs_game/qa/gs_game_cfg_templates.gd)", ",".join(stale))


## A build without its own copy of zee's guns (the published pack) draws them from the zee pack's newest mount that holds them.
func _art_root() -> void:
	var paths := preload("../game/wo_paths.gd")
	var pck := ROOT.path_join("zee.pck")
	DirAccess.make_dir_recursive_absolute(ROOT)
	var packer := PCKPacker.new()
	packer.pck_start(pck)
	# What ResourceLoader.exists looks for beside an imported model; 0.1.90 is a mount without the guns.
	for version: String in ["0.1.9", "0.1.78"]:
		packer.add_file_from_buffer("res://zee_mounts/%s/%s.import" % [version, paths.ZEE_PROBE], "[remap]\n".to_utf8_buffer())
	packer.add_file_from_buffer("res://zee_mounts/0.1.90/pack.json", "{}".to_utf8_buffer())
	packer.flush()
	ProjectSettings.load_resource_pack(pck, false)
	var found: String = paths.art_root_in("res://nowhere", "res://zee_mounts")
	_check(found == "res://zee_mounts/0.1.78", "a pack without zee's guns takes them from the newest mount that has them (%s)" % found)
	_check(paths.art_root_in("res://nowhere", "res://no_mounts") == "res://nowhere", "with no such mount the root stays the game's own")
	DirAccess.remove_absolute(pck)
	var world := WoGame.new()
	world.config = WoConfig.new()
	var early: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://web_early_groups.json"))
	var pool: Array[StringName] = world.weapon_pool()
	var want := pool.map(func(id: StringName) -> String: return "zee-" + String(id))
	var held: Array = early["zee_weapons"] if early is Dictionary else []
	want.sort()
	held.sort()
	_check(held == want, "web_early_groups.json names the guns of every weapon this game hands out, no more: %s" % str(want))
	world.free()
