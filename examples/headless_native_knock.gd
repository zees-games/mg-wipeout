extends GSGameCheckSuite

const WoCatalogue := preload("../game/wo_catalogue.gd")
const WoConfig := preload("../game/wo_config.gd")
const WoCourse := preload("../game/wo_course.gd")
const WoGame := preload("../game/wo_game.gd")
const WoNative := preload("../game/wo_native.gd")
const WoPlayer := preload("../game/wo_player.gd")

## What a stand-in asks of the course's hazards goes to gs-sim's `GSSimHazards` when the library is there, and it must
## answer as the script does, on every course, with the cull on and off, native_knock off, a rebuilt course and a field
## of stand-ins with knock_verify on. The same for the zones (`GSSimZones`), and for a script that overrides one; then the saving, timed native and script. [code]GS_SIM_REQUIRE_NATIVE=1[/code] (CI) fails without it.

const TICK_RATE := 64
const TICK := 1.0 / float(TICK_RATE)
const SEED := 4417
## Seeded knock asks per course, and path_clear runs.
const ASKS := 3000
const RUNS := 200
## The live round: stand-ins, the course, and its ticks; then the ticks timed each way.
const BOTS := 16
const LIVE_COURSE := "wo_first_splash"
const LIVE_TICKS := 1500
const BENCH_TICKS := 2000

var _entered := 0
var _done := 0
var _world: WoGame = null


func _ready() -> void:
	GSLog.set_level(GSLog.Level.ERROR)
	_run.call_deferred()


func _run() -> void:
	print("wipeout: native hazard knock")
	print("")

	var catalogue := WoCatalogue.new()
	var _loaded := catalogue.load_from("courses")
	var ids: Array = []
	for id: StringName in catalogue.courses:
		if not _runs_entities(catalogue.courses[id]):
			ids.append(id)
	for id: StringName in catalogue.arenas:
		ids.append(id)
	ids.sort()

	_entered += 1
	print("every course and arena, built one after another: the kept spinner and tile indexes answer as the walk")
	await _kinds_section(catalogue, ids)
	_done += 1

	_entered += 1
	print("the library has the hazards")
	if not GSSim.has(&"hazards"):
		print("  gs-sim's hazards module is not loaded: the native half is skipped")
		var required := OS.get_environment("GS_SIM_REQUIRE_NATIVE") == "1"
		_check(not required, "the library is loaded (GS_SIM_REQUIRE_NATIVE=1)")
		_done += 1
		_report_sections(_entered, _done, 2, 4)
		return
	_check(WoCourse.native_knock, "WoCourse.native_knock is on without the game turning it on")
	_check(not WoCourse.knock_verify, "and knock_verify off")
	_done += 1

	_entered += 1
	print("every course and arena: seeded knocks and runs, native against the script")
	await _seeded_section(catalogue, ids)
	_done += 1

	_entered += 1
	print("every course and arena: seeded points in and near its zones, native against the script")
	# An older pinned library has the hazards and not the zones: the script answers, and there is nothing to compare.
	var zones := GSSim.has(&"zones")
	if zones:
		await _zones_section(catalogue, ids)
	_done += 1

	_entered += 1
	print("a developer's own zone or hazard function is asked, not the library")
	_overrides_section()
	_done += 1

	_entered += 1
	print("native_knock off asks the script; a rebuilt course writes its table again")
	var doc: Dictionary = catalogue.courses[StringName(LIVE_COURSE)]
	var game := await _fresh_world(doc)
	var _built := game.build_stage(doc)
	var first: Variant = game.stage.hazards_native()
	WoCourse.native_knock = false
	_check(game.stage.hazards_native() == null, "off, there is no native table")
	WoCourse.native_knock = true
	var _rebuilt := game.build_stage(doc)
	var second: Variant = game.stage.hazards_native()
	_check(first != null and second != null and first != second, "a new build makes a new table")
	_done += 1

	_entered += 1
	print("a field racing with knock_verify and zones_verify: the script beside every live ask")
	await _live_section(doc)
	_done += 1

	_entered += 1
	print("the cost: a %d-bot round's ticks, native and script alternated" % BOTS)
	await _cost_section(doc)
	_done += 1

	if _world != null:
		remove_child(_world)
		_world.free()
		_world = null
	var after := await _after_checks(catalogue, ids)
	_report_sections(_entered, _done, 9 if after else 8, (21 if zones else 16) + (5 if after else 1))


## The after-move, where the library has it; whether it did.
func _after_checks(catalogue: WoCatalogue, ids: Array) -> bool:
	var after := GSSim.has(&"wipeout_after")
	_check(after or OS.get_environment("GS_SIM_REQUIRE_NATIVE") != "1", "the library has the after-move")
	if after:
		_entered += 1
		print("the after-move in one call: seeded states on every course and arena, native against the script")
		await _after_section(catalogue, ids)
		_done += 1
	return after


func _seeded_section(catalogue: WoCatalogue, ids: Array) -> void:
	var asked := 0
	var hits := 0
	var runs := 0
	var blocked := 0
	var hazards := 0
	var differ: Array[String] = []
	var tables: Array[String] = []
	for id: StringName in ids:
		var doc: Dictionary = catalogue.courses.get(id, catalogue.arenas.get(id, {}))
		var game := await _fresh_world(doc)
		var _built := game.build_stage(doc)
		var stage: WoCourse = game.stage
		var native: Variant = stage.hazards_native()
		var want := 0
		for piece: Dictionary in stage.pieces:
			want += 1 if bool(piece["hazard"]) else 0
		hazards += want
		if native == null or int(native.count()) != want:
			tables.append("%s: %s of %d" % [id, "none" if native == null else str(native.count()), want])
			continue
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(String(id)) ^ SEED
		var spots := _spots(stage)
		for ask in range(ASKS):
			var feet: Vector3 = spots[rng.randi_range(0, spots.size() - 1)] + Vector3(
				rng.randf_range(-6.0, 6.0), rng.randf_range(-1.5, 2.5), rng.randf_range(-6.0, 6.0))
			var tick := rng.randi_range(0, 64 * 120)
			var crouched := rng.randf() < 0.3
			var limits: Vector3 = [Vector3(1.0, 1.0, 1.0), Vector3(8.0, 22.0, 5.5),
				Vector3(rng.randf_range(0.0, 10.0), rng.randf_range(10.0, 40.0), rng.randf_range(0.0, 8.0))][ask % 3]
			for cull in [true, false]:
				stage.cull_hazards = cull
				var script := stage.knock(feet, crouched, tick, limits)
				var got: Vector3 = stage.hazards_native().knock(feet, crouched, tick, limits)
				asked += 1
				hits += 1 if script != Vector3.ZERO else 0
				if got != script and differ.size() < 8:
					differ.append("%s %s tick %d%s cull %s: native %s, script %s" % [
						id, feet, tick, " crouched" if crouched else "", cull, got, script])
		stage.cull_hazards = true
		var route: Array = stage.route() if stage.is_course() else []
		for _run_index in range(RUNS if route.size() >= 2 else 0):
			var a: int = rng.randi_range(0, route.size() - 2)
			var from: Vector3 = (route[a] as Dictionary)["at"]
			var to: Vector3 = (route[mini(a + rng.randi_range(1, 3), route.size() - 1)] as Dictionary)["at"]
			var tick := rng.randi_range(0, 64 * 120)
			var speed := rng.randf_range(3.0, 12.0)
			var margin: float = [0.5, 0.0, rng.randf_range(0.0, 2.0)][_run_index % 3]
			var script := stage.path_clear_script(from, to, tick, speed, margin)
			var got: bool = native.path_clear(from, to, tick, speed, margin)
			runs += 1
			blocked += 0 if script else 1
			if got != script and differ.size() < 8:
				differ.append("%s run %s to %s tick %d speed %.2f: native %s, script %s" % [id, from, to, tick, speed, got, script])
		_hop_asks(stage, native, spots, rng, id, differ)
	print("  %d courses, %d hazards; %d knocks asked (%d hit), %d runs (%d blocked)" % [ids.size(), hazards, asked, hits, runs, blocked])
	_check(tables.is_empty(), "every course's hazards are in its native table", "; ".join(tables))
	_check(asked > 0 and hits >= asked / 200, "the asks hit hazards often enough to mean something", "%d of %d" % [hits, asked])
	_check(runs > 0 and blocked > 0 and blocked < runs, "and the runs are both clear and blocked", "%d of %d blocked" % [blocked, runs])
	_check(differ.is_empty(), "the native knock, path_clear, hop and wait answer as the script does", "; ".join(differ))


## Seeded [method WoCourse.bot_hop] and [method WoCourse.bot_wait] asks, native against script. An older library has
## neither, and the script answers.
func _hop_asks(stage: WoCourse, native: Object, spots: Array, rng: RandomNumberGenerator, id: StringName,
		differ: Array[String]) -> void:
	if not native.has_method(&"hop"):
		return
	for ask in range(RUNS):
		var at: Vector3 = spots[rng.randi_range(0, spots.size() - 1)] + Vector3(
			rng.randf_range(-6.0, 6.0), rng.randf_range(-1.5, 2.5), rng.randf_range(-6.0, 6.0))
		var heading := Vector3.FORWARD.rotated(Vector3.UP, rng.randf_range(0.0, TAU))
		var speed := rng.randf_range(3.0, 12.0)
		var tick := rng.randi_range(0, 64 * 120)
		var high := ask % 2 == 0
		var limits := Vector3(8.0, 22.0, 5.5)
		var hop: int = native.call(&"hop", at, heading, speed, tick, TICK_RATE, high, limits)
		var wait: bool = native.call(&"wait", at, heading, speed, tick, TICK_RATE, limits)
		var script_hop := stage.bot_hop_script(at, heading, speed, tick, TICK_RATE, high, limits)
		var script_wait := stage.bot_wait_script(at, heading, speed, tick, TICK_RATE, limits)
		if (hop != script_hop or wait != script_wait) and differ.size() < 8:
			differ.append("%s hop at %s tick %d: native %d %s, script %d %s" % [
				id, at, tick, hop, wait, script_hop, script_wait])


func _live_section(doc: Dictionary) -> void:
	var game := await _round(doc)
	WoCourse.knock_checked = 0
	WoCourse.knock_differ = 0
	WoCourse.knock_verify = true
	WoCourse.zones_checked = 0
	WoCourse.zones_differ = 0
	WoCourse.zones_verify = true
	_count_calls(true)
	for i in range(LIVE_TICKS):
		game.simulate(TICK)
		if i % 512 == 0:
			await get_tree().process_frame
	WoCourse.knock_verify = false
	WoCourse.zones_verify = false
	var calls := _count_calls(false)
	print("  gs-sim calls in %d ticks: %s" % [LIVE_TICKS, calls])
	print("  %d zone asks checked, %d differ" % [WoCourse.zones_checked, WoCourse.zones_differ])
	if GSSim.has(&"zones"):
		_check(int(calls.get("GSSimZones.first_in", 0)) > 100, "the round asked gs-sim for its zones", str(calls))
		_check(WoCourse.zones_checked > 100 and WoCourse.zones_differ == 0, "and no zone differs", str(WoCourse.zones_differ))
	print("  %d asks checked, %d differ" % [WoCourse.knock_checked, WoCourse.knock_differ])
	_check(WoCourse.knock_checked > 100, "the stand-ins asked", str(WoCourse.knock_checked))
	_check(WoCourse.knock_differ == 0, "and no ask differs", str(WoCourse.knock_differ))


## `GSSimWipeoutAfter` against `_after_tick_script` from the same state: where a player ends up, how fast, in which
## mode and with what knock. Rows the call leaves to the script (a ladder to grab) are counted, not compared.
func _after_section(catalogue: WoCatalogue, ids: Array) -> void:
	var tally := {"asked": 0, "left": 0, "moved": 0, "knocked": 0, "late": 0, "late_wrong": 0, "differ": []}
	for id: StringName in ids:
		var doc: Dictionary = catalogue.courses.get(id, catalogue.arenas.get(id, {}))
		var game := await _fresh_world(doc)
		var player := game.add_player(&"u900200", "After")
		var _built := game.build_stage(doc)
		var stage: WoCourse = game.stage
		player.stage = stage
		if not player.after_stock or not player._after.ready(stage):
			tally["differ"].append("%s: the call is not available" % id)
			continue
		_after_course(id, player, stage, tally)
		await get_tree().process_frame
	var asked: int = tally["asked"]
	var left: int = tally["left"]
	var moved: int = tally["moved"]
	var knocked: int = tally["knocked"]
	var late: int = tally["late"]
	var late_wrong: int = tally["late_wrong"]
	var differ: Array = tally["differ"]
	print("  %d states compared (%d moved, %d knocked), %d left to the script" % [asked, moved, knocked, left])
	_check(asked > 1000 and left < asked / 4, "the call did the rows itself", "%d, %d left" % [asked, left])
	_check(moved > 100 and knocked > 50 and late > 20, "and they were carried, held, bounced and knocked", "%d %d %d" % [moved, knocked, late])
	_check(differ.is_empty(), "every row ends as the script's", "; ".join(differ))
	_check(late_wrong == 0, "after the walk only due rows are done, with their air time", str(late_wrong))


## Seeded states for one built stage, each done by the call and by the script.
func _after_course(id: StringName, player: WoPlayer, stage: WoCourse, tally: Dictionary) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(String(id)) ^ SEED
	var spots := _spots(stage)
	var colliders: Array = stage._by_collider.keys()
	for collider: int in colliders:
		spots.append((stage.pieces[int(stage._by_collider[collider][0])]["node"] as Node3D).global_position)
	var state := player.controller.state
	for ask in range(RUNS * 2):
		var tick := rng.randi_range(8, 64 * 120)
		var feet: Vector3 = spots[rng.randi_range(0, spots.size() - 1)] + Vector3(
			rng.randf_range(-3.0, 3.0), rng.randf_range(-1.0, 2.0), rng.randf_range(-3.0, 3.0))
		var velocity := Vector3(rng.randf_range(-6.0, 6.0), rng.randf_range(-6.0, 6.0), rng.randf_range(-6.0, 6.0))
		var mode := GSFpsState.Mode.GROUND if ask % 2 == 0 else GSFpsState.Mode.AIR
		var ground: int = colliders[rng.randi_range(0, colliders.size() - 1)] if not colliders.is_empty() else 0
		stage.gate_closed = ask % 5 == 0
		if stage.gate_closed and stage.is_course():
			feet = (stage.doc["start"]["at"] as Vector3) + Vector3(rng.randf_range(-4.0, 4.0), 0.5, rng.randf_range(-4.0, 4.0))
		stage.gusts.assign([{"from": tick - 10, "to": tick + 200, "dir": Vector2(1.0, 0.0), "strength": 5.0}] if ask % 3 == 0 else [])
		stage.strikes.assign([{"tick": tick, "at": feet + Vector3(0.5, 0.0, 0.0), "radius": 3.0}] if ask % 7 == 0 else [])
		player.knocks = 0
		var out := []
		var was_left := false
		for native in [false, true]:
			state.position = feet
			state.velocity = velocity
			state.mode = mode
			state.ground_id = ground
			player.global_position = feet
			player._knocked_tick = -100
			player.knocks = 0
			if native:
				was_left = not player._after.run([player], tick, PackedFloat64Array()).is_empty()
			else:
				player._after_tick_script(tick, state)
			out.append([state.position, state.velocity, state.mode, player.knocks, player.global_position])
		if was_left:
			tally["left"] += 1
			continue
		tally["asked"] += 1
		tally["moved"] += 1 if (out[0][0] as Vector3) != feet else 0
		tally["knocked"] += 1 if int(out[0][3]) > 0 else 0
		var same: bool = (out[0][0] as Vector3).is_equal_approx(out[1][0]) and (out[0][1] as Vector3).is_equal_approx(out[1][1]) \
			and out[0][2] == out[1][2] and out[0][3] == out[1][3] and (out[0][4] as Vector3).is_equal_approx(out[1][4])
		if not same and tally["differ"].size() < 8:
			tally["differ"].append("%s tick %d at %s: script %s, native %s" % [id, tick, feet, out[0], out[1]])
		_after_late(player, tick, [feet, velocity, mode, ground], tally)


## After the walk: a row not due is left alone, and a bounce or knock counts the air time the tick did not.
func _after_late(player: WoPlayer, tick: int, seeded: Array, tally: Dictionary) -> void:
	var state := player.controller.state
	state.position = seeded[0]
	state.velocity = seeded[1]
	state.mode = seeded[2]
	state.ground_id = seeded[3]
	state.airborne_time = 0.0
	player._knocked_tick = -100
	var before := PackedFloat64Array([0.5])
	player.controller.after_due = false
	var _none := player._after.run([player], tick, before)
	if state.position != seeded[0]:
		tally["late_wrong"] += 1
	player.controller.after_due = true
	var _rest := player._after.run([player], tick, before)
	if state.mode != seeded[2] and state.mode == GSFpsState.Mode.AIR:
		tally["late"] += 1
		tally["late_wrong"] += 0 if is_equal_approx(state.airborne_time, 0.5 + 1.0 / TICK_RATE) else 1
	tally["late_wrong"] += 1 if player.controller.after_due else 0


func _zones_section(catalogue: WoCatalogue, ids: Array) -> void:
	var points := 0
	var inside := 0
	WoCourse.zones_verify = true
	WoCourse.zones_checked = 0
	WoCourse.zones_differ = 0
	for id: StringName in ids:
		var doc: Dictionary = catalogue.courses.get(id, catalogue.arenas.get(id, {}))
		var game := await _fresh_world(doc)
		var _built := game.build_stage(doc)
		var stage: WoCourse = game.stage
		var zones: Array = doc.get("checkpoints", []).duplicate()
		if stage.is_course():
			zones.append(doc["finish"])
		for piece: Dictionary in stage.pieces:
			if str(piece["kind"]) in ["kill", "teleport"]:
				zones.append(piece["spec"])
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(String(id)) ^ SEED
		var feet := PackedVector3Array()
		for zone: Dictionary in zones:
			var reach: Vector3 = (zone["size"] as Vector3) * 0.7 + Vector3.ONE * 0.5
			for _i in range(40):
				feet.append((zone["at"] as Vector3) + Vector3(rng.randf_range(-reach.x, reach.x),
					rng.randf_range(-reach.y, reach.y), rng.randf_range(-reach.z, reach.z)))
		stage.ask_points(feet)
		points += feet.size()
		for seat in range(feet.size()):
			var held := stage.kills(seat, feet[seat])
			held = not stage.sends(seat, feet[seat]).is_empty() or held
			held = stage.crosses(seat, feet[seat]) >= 0 or held
			held = stage.finishes(seat, feet[seat]) or held
			inside += 1 if held else 0
	WoCourse.zones_verify = false
	print("  %d points, %d in a zone; %d answers checked, %d differ" % [
		points, inside, WoCourse.zones_checked, WoCourse.zones_differ])
	_check(WoCourse.zones_checked == points * 4, "gs-sim answered every point", "%d of %d" % [WoCourse.zones_checked, points * 4])
	_check(inside > points / 20 and inside < points, "points fall both in and out of the zones", "%d of %d" % [inside, points])
	_check(WoCourse.zones_differ == 0, "and every answer is the script's", str(WoCourse.zones_differ))


func _overrides_section() -> void:
	var stock := WoCourse.new()
	_check(not WoNative.overridden(stock, "wo_course.gd", WoCourse.ZONE_HOOKS, "zones")
		and not WoNative.overridden(stock, "wo_course.gd", WoCourse.KNOCK_HOOKS, "hazards"), "the stock course keeps the library")
	stock.free()
	for case: Array in [["func in_kill(_feet: Vector3) -> bool:\n\treturn true\n", WoCourse.ZONE_HOOKS],
			["func _hazard_reach(_piece: Dictionary) -> float:\n\treturn 1.0\n", WoCourse.KNOCK_HOOKS]]:
		var script := GDScript.new()
		script.source_code = "extends \"%s\"\n\n%s" % [(WoCourse as Script).resource_path, case[0]]
		var parsed := script.reload()
		var course: Node = script.new() if parsed == OK else null
		_check(course != null and WoNative.overridden(course, "wo_course.gd", case[1], "test"), "an override of it turns the library off")
		if course != null:
			course.free()


## Starts or stops gs-sim's count of its own calls, and hands back what it counted since the last time.
func _count_calls(on: bool) -> Dictionary:
	if not ClassDB.class_exists(&"GSSimCalls"):
		return {}
	ClassDB.class_call_static(&"GSSimCalls", &"set_enabled", on)
	return ClassDB.class_call_static(&"GSSimCalls", &"take")


## [method WoCourse.high_arm_near], [method WoCourse.tile_cell] and [method WoCourse.tile_columns] walk the kept spinners
## and tile grids, not every piece: on every course built in one world, seeded points answer as the walk over every
## piece does. Then the cost of each, kept and walked, alternated.
func _kinds_section(catalogue: WoCatalogue, ids: Array) -> void:
	var game := await _fresh_world(catalogue.courses[StringName(LIVE_COURSE)])
	var asked := 0
	var near := 0
	var on_tiles := 0
	var differ: Array[String] = []
	var spent := {"kept": 0, "walk": 0}
	var timed := {"kept": 0, "walk": 0}
	for id: StringName in ids:
		var doc: Dictionary = catalogue.courses.get(id, catalogue.arenas.get(id, {}))
		var _built := game.build_stage(doc)
		var stage: WoCourse = game.stage
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(String(id)) ^ SEED
		var spots := _spots(stage)
		for piece: Dictionary in stage.pieces:
			var kind := str(piece["kind"])
			if kind == "spinner":
				spots.append((piece["spec"] as Dictionary)["at"])
			elif kind == "tiles":
				spots.append((piece["node"] as Node3D).transform.origin)
		for ask in range(ASKS):
			var at: Vector3 = spots[rng.randi_range(0, spots.size() - 1)] + Vector3(
				rng.randf_range(-8.0, 8.0), rng.randf_range(-3.5, 3.5), rng.randf_range(-8.0, 8.0))
			var radius := rng.randf_range(0.0, 2.0)
			var kept_high := stage.high_arm_near(at, radius)
			var kept_cell := stage.tile_cell(at)
			var kept_columns := stage.tile_columns(at)
			var walk_high := _high_arm_walk(stage, at, radius)
			var walk_cell := _tile_cell_walk(stage, at)
			var walk_columns := _tile_columns_walk(stage, at)
			asked += 1
			near += 1 if walk_high else 0
			on_tiles += 0 if walk_cell.is_empty() else 1
			if (kept_high != walk_high or kept_cell != walk_cell or kept_columns != walk_columns) and differ.size() < 8:
				differ.append("%s %s r %.2f: kept %s %s %s, walk %s %s %s" % [id, at, radius,
					kept_high, kept_cell, kept_columns, walk_high, walk_cell, walk_columns])
			var arm: String = "kept" if ask % 2 == 0 else "walk"
			var started := Time.get_ticks_usec()
			if arm == "kept":
				var _a := stage.high_arm_near(at, radius)
				var _b := stage.tile_cell(at)
			else:
				var _a := _high_arm_walk(stage, at, radius)
				var _b := _tile_cell_walk(stage, at)
			spent[arm] += Time.get_ticks_usec() - started
			timed[arm] += 1
		await get_tree().process_frame
	print("  %d courses; %d points asked (%d by a high arm, %d on tiles)" % [ids.size(), asked, near, on_tiles])
	print("  high_arm_near + tile_cell: kept %.3f us, walk %.3f us a pair" % [
		float(spent["kept"]) / maxi(1, timed["kept"]), float(spent["walk"]) / maxi(1, timed["walk"])])
	_check(near > 0 and on_tiles > 0, "the points are near high arms and on tiles", "%d near, %d on tiles" % [near, on_tiles])
	_check(near < asked and on_tiles < asked, "and off them", "%d near, %d on tiles of %d" % [near, on_tiles, asked])
	_check(differ.is_empty(), "the kept indexes answer as the walk over every piece", "; ".join(differ))


## [method WoCourse.high_arm_near] as it was, over every piece.
func _high_arm_walk(stage: WoCourse, at: Vector3, radius: float) -> bool:
	for piece: Dictionary in stage.pieces:
		if str(piece["kind"]) != "spinner":
			continue
		var spec: Dictionary = piece["spec"]
		if float(spec.get("arm_height", 1.0)) < 1.1:
			continue
		var hub: Vector3 = spec["at"]
		if Vector2(at.x - hub.x, at.z - hub.z).length() <= float(spec["arm_length"]) + radius:
			return true
	return false


## [method WoCourse.tile_cell] as it was, over every piece.
func _tile_cell_walk(stage: WoCourse, point: Vector3) -> Dictionary:
	for index in range(stage.pieces.size()):
		var piece: Dictionary = stage.pieces[index]
		if str(piece["kind"]) != "tiles":
			continue
		var spec: Dictionary = piece["spec"]
		var local := (piece["node"] as Node3D).transform.affine_inverse() * point
		var cols := int(spec["cols"])
		var rows := int(spec["rows"])
		var pitch := float(spec["tile"]) + float(spec.get("gap", 0.25))
		var col := int(roundf(local.x / pitch + float(cols - 1) * 0.5))
		var row := int(roundf(local.z / pitch + float(rows - 1) * 0.5))
		if col >= 0 and col < cols and row >= 0 and row < rows and absf(local.y) < 3.0:
			return {"piece": index, "row": row, "col": col}
	return {}


## [method WoCourse.tile_columns] as it was, over every piece.
func _tile_columns_walk(stage: WoCourse, point: Vector3) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for piece: Dictionary in stage.pieces:
		if str(piece["kind"]) != "tiles":
			continue
		var spec: Dictionary = piece["spec"]
		var root: Node3D = piece["node"]
		var local := root.transform.affine_inverse() * point
		var cols := int(spec["cols"])
		var rows := int(spec["rows"])
		var pitch := float(spec["tile"]) + float(spec.get("gap", 0.25))
		var row := int(roundf(local.z / pitch + float(rows - 1) * 0.5))
		if row < 0 or row >= rows or absf(local.y) > 3.0 \
				or absf(local.x) > float(cols) * pitch * 0.5 + 0.5:
			continue
		for col in range(cols):
			var x := (float(col) - float(cols - 1) * 0.5) * pitch
			out.append(root.transform.basis * Vector3(x - local.x, 0.0, 0.0))
		out.sort_custom(func(a: Vector3, b: Vector3) -> bool: return a.length() < b.length())
		return out
	return out


func _cost_section(doc: Dictionary) -> void:
	var game := await _round(doc)
	var spent := {"native": [], "script": []}
	for i in range(BENCH_TICKS):
		var mode: String = "native" if (i / 2) % 2 == 0 else "script"
		WoCourse.native_knock = mode == "native"
		var started := Time.get_ticks_usec()
		game.simulate(TICK)
		(spent[mode] as Array).append(Time.get_ticks_usec() - started)
		if i % 512 == 0:
			await get_tree().process_frame
	WoCourse.native_knock = true
	var lines: Array[String] = []
	for mode: String in ["native", "script"]:
		var times: Array = spent[mode]
		times.sort()
		var total := 0
		for t: int in times:
			total += t
		lines.append("%s mean %.3f ms median %.3f ms p95 %.3f ms" % [mode, total / 1000.0 / times.size(),
			times[times.size() / 2] / 1000.0, times[int(times.size() * 0.95)] / 1000.0])
	print("  " + "; ".join(lines))


## Where to ask from: every route point and every hazard's centre.
func _spots(stage: WoCourse) -> Array:
	var out: Array = []
	if stage.is_course():
		for point: Dictionary in stage.route():
			out.append(point["at"])
	for piece: Dictionary in stage.pieces:
		if bool(piece["hazard"]):
			out.append(stage._hazard_centre(piece))
	if out.is_empty():
		out.append(Vector3.ZERO)
	return out


func _runs_entities(doc: Dictionary) -> bool:
	for piece: Dictionary in doc.get("pieces", []):
		if bool(piece.get("io", false)):
			return true
	return false


func _round(doc: Dictionary) -> WoGame:
	var game := await _fresh_world(doc)
	for i in range(BOTS):
		var bot := game.add_player(StringName("u%d" % (900100 + i)), "Bot %d" % (i + 1))
		bot.is_bot = true
	game.start()
	return game


func _fresh_world(doc: Dictionary) -> WoGame:
	if _world != null:
		remove_child(_world)
		_world.free()
		await get_tree().process_frame

	var config := WoConfig.new()
	config.knock_damage_per_speed = 0.0
	config.fall_damage_per_metre = 0.0
	config.courses_per_round = 1
	config.wind_chance = 0.0
	config.storm_chance = 0.0
	config.warmup_seconds = 0.0
	config.intermission_seconds = 0.0
	config.countdown_seconds = 0.5
	config.minimum_players = 0
	config.keep_progress = false
	config.course_ids = PackedStringArray([str(doc["id"])]) if str(doc["kind"]) == "course" \
		else PackedStringArray(["wo_practice"])

	var game := WoGame.new()
	game.name = "World"
	game.config = config
	game.tick_rate = TICK_RATE
	game.register_service = false
	game.draw_world = false
	add_child(game)
	game.set_physics_process(false)
	_world = game
	await get_tree().physics_frame
	return game
