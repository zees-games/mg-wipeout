extends "headless_run_rig.gd"
const WoBreakFx := preload("res://game/wo_break_fx.gd")

## A real offline client, booted: its settings are built and read by its sampler and its
## camera, and Escape opens the screen rather than only freeing the mouse.
func _test_the_client_settings() -> void:
	_section("the client's settings are read, and Escape opens them")
	var client: Node = (load("res://game/wo_client.gd") as GDScript).new()
	client.set(&"force_offline", true)
	client.set(&"config_file", "user://cfg/headless-none.json")
	add_child(client)

	# The course must not be drawn or steered while it is built: the cover is up at the start,
	# blocks input, and lifts once the player is in.
	var platform: GSGameClient = client.get("platform")
	var covered := platform != null and platform.gate != null and not platform.is_shown() \
		and platform.is_input_blocked()
	for i in 400:
		await get_tree().physics_frame
		if platform != null and platform.is_shown():
			break
	for i in 2:
		await get_tree().process_frame
	_check(covered and platform.is_shown() and not platform.is_input_blocked() and platform.console != null,
		"the loading cover is up at the start and lifts once the player is in, with the console built",
		str(platform.describe()) if platform != null else "no platform")

	var settings: Variant = client.get("settings")
	var camera: Camera3D = client.get("camera")
	_check(
		settings != null and int(settings.describe().get("look_bound", 0)) > 0 \
			and camera != null and bool(settings.describe().get("camera_bound", false)) \
			and is_equal_approx(camera.fov, float(settings.settings.get_int(&"field_of_view", 0))),
		"the client's settings are read by its sampler and its camera",
		str(settings.describe()) if settings != null else "no settings"
	)
	var escape := InputEventAction.new()
	escape.action = &"ui_cancel"
	escape.pressed = true
	client.call("_unhandled_input", escape)
	_check(settings != null and settings.is_open(), "and Escape opens them")
	_check(not client.find_children("*", "GSMapImport", true, false).is_empty(), "a dropped map folder or zip is taken (GSMapImport is installed)")
	settings.close()

	# The Tab board, held: the menu's, drawn from the local world offline.
	var tab := InputEventKey.new()
	tab.physical_keycode = KEY_TAB
	tab.pressed = true
	settings.menu.handle_event(tab)
	var board: GSMenuScoreboard = client.get("board")
	_check(board != null and board.is_open() and board.rows().size() >= 1
		and board.rows().any(func(r: Dictionary) -> bool: return bool(r.get("you", false))),
		"Tab holds the scoreboard up, with this player on it and picked out",
		str(board.rows()) if board != null else "no board")
	tab.pressed = false
	settings.menu.handle_event(tab)
	_check(board != null and not board.is_open() and not settings.is_open(), "and letting go puts it away")

	var fx: WoBreakFx = client.get("break_fx")
	var world: WoGame = client.get("game")
	fx.break_fx.config.headless = true
	world.prop_shattered.emit(Vector3(0, 1, 0), WoBreakFx.material_of(WoContent.CRATE))
	_check(fx != null and fx.break_fx.spawned == 1, "a broken crate throws splinters on the client",
		(str(fx.break_fx.spawned) + " " + fx.break_fx.last_refusal) if fx != null else "no break fx")
	fx.break_fx.config.enabled = false
	world.prop_shattered.emit(Vector3(0, 1, 0), WoBreakFx.material_of(WoContent.BARREL))
	_check(fx.break_fx.spawned == 1, "fx_quality 0 draws nothing", fx.break_fx.last_refusal)

	remove_child(client)
	client.free()
	await get_tree().process_frame
	_finished()


## A watched player carrying a prop is drawn with both arms out under it (the person's
## held-gun arms); with the arms down the prop read as a crate following
## somebody about. A mirrored player (no gravity gun here) is told by the snapshot's bit.
func _test_a_carrier_is_drawn_carrying() -> void:
	_section("a carrier is drawn carrying")
	var game := await _world()
	var carrier := game.add_player(&"u1", "Ada")
	carrier.carrying = true
	var _shown := carrier.present_body(false, carrier.global_position, Color.WHITE)
	# The figure is one of the family's people: carrying is the held-gun arms, out in front.
	var person: GSHumanoidFigure = carrier.figure.person if carrier.figure != null else null
	_check(
		carrier.figure != null and carrier.figure.carrying and person != null
			and person.hold == GSHumanoidFigure.Hold.GUN,
		"both arms are out under the prop",
		str(carrier.figure.describe()) if carrier.figure != null else "no figure"
	)
	carrier.carrying = false
	_shown = carrier.present_body(false, carrier.global_position, Color.WHITE)
	_check(carrier.figure != null and not carrier.figure.carrying and person != null
			and person.hold == GSHumanoidFigure.Hold.NONE,
		"and down again when it is let go")
	# The figure steps its clip by game time (frame_delta), which stamps the frame it ran in.
	carrier.figure.pose(carrier.global_position, 0.0, 3.0)
	_check(int(carrier.figure.person.get("_posed_frame")) == Engine.get_process_frames(),
		"a posed figure animates by game time, not the wall clock")
	_finished()


## The HUD's health and clock are gs-ui's glance pieces, health only in a final death. A
## headless viewport is 64 x 64, so the layout is arithmetic on two bottom-anchored things;
## look at it with `tools/shot.sh --view=finale`.
func _test_the_hud() -> void:
	_section("the HUD draws health and the clock through gs-ui")
	var game := await _world(func(c: WoConfig) -> void: c.countdown_seconds = 0.2)
	var me := game.add_player(&"u1", "Ada")
	var _other := game.add_player(&"u2", "Bo")
	game.start()
	await _step(game, int(0.4 * TICK_RATE))

	var hud := WoHud.new()
	add_child(hud)
	hud.bind(game, me)
	hud._process(0.0)
	_check(
		game.phase == WoGame.Phase.COURSE and hud.strip.clock == GSScoreStrip.clock_text(game.seconds_left())
		and hud.strip.under_text() == hud._phase_line(),
		"on a course the strip shows the clock with the phase line under it",
		"%s / %s" % [hud.strip.clock, hud.strip.under_text()]
	)
	_check(hud.vitals.visible == game.config.health_enabled, "on a course the health bar shows while health is on")
	game.config.health_enabled = false
	hud._process(0.0)
	_check(not hud.vitals.visible, "and is hidden when health is off: nothing on a course can hurt you")
	game.config.health_enabled = true

	game.phase = WoGame.Phase.FINALE
	me.health.health = 17.4
	hud._process(0.0)
	_check(
		hud.vitals.visible and hud.vitals.number_text() == "18" and hud.vitals.is_low(),
		"in a final death GSVitals shows health, red at a quarter",
		"%s low=%s" % [hud.vitals.number_text(), str(hud.vitals.is_low())]
	)

	var chat := WoClient.new_chat()
	add_child(chat)
	var w: GSChatWindow = chat.window
	var log_top := w.margin_bottom + w.entry_height + float(w.max_lines) * (w.line_height + w.line_gap)
	var plate_bottom := -(hud.vitals.offset_top + hud.vitals.footprint().end.y)
	_check(
		plate_bottom >= log_top,
		"a full chat log stays under the health plate",
		"log reaches %.0f px off the bottom, the plate ends %.0f off it" % [log_top, plate_bottom]
	)
	chat.queue_free()

	# Christian's first play test: a darker HUD by default, restyled live by the menu's theme.
	var settings := WoSettings.new()
	add_child(settings)
	var _built: GSResult = settings.setup(GSSettingsStoreMemory.new())
	hud.follow_menu(settings.menu)
	var plate := hud.vitals.colour(&"plate")
	_check(plate.get_luminance() < 0.1 and plate.a >= 0.7, "the HUD is dark by default, in the menu's theme", str(plate))
	var _t := settings.settings.set_value(&"ui_theme", &"contrast")
	var contrast: GSMenuPalette = settings.menu.palette()
	_check(contrast.id == &"contrast" and hud.vitals.colour(&"plate") == contrast.hud_plate and hud.strip.colour(&"text") == contrast.hud_text,
		"a theme picked in the menu reaches every piece at once")
	_check(hud.vitals.colour(&"highlight") == WoHud.AMBER and hud._field.get_theme_color(&"font_color") == contrast.hud_text,
		"keeping this game's amber, and the HUD's own lines follow it too")
	_t = settings.settings.set_value(&"ui_theme", &"console")
	settings.queue_free()

	# A pack naming these classes does not parse on a shell whose gs-ui predates them, so
	# the requires.json gs-ci derives must ask for gs-ui 4, and nothing may lower it.
	var asks := GSAddonApi.derive()
	_check(
		int(asks.get("gs_ui", 0)) >= 13 and FileAccess.file_exists("res://" + GSAddonApi.FLOOR_FILE),
		"the pack asks a shell for gs-ui level 13, the weapon icons (requires.floor.json)",
		str(asks.get("gs_ui"))
	)
	hud.queue_free()
	_finished()


## The family's rule since the first play test: H opens help in every game, nothing else in
## the table is on H, and the Escape menu has Help & commands and Leave.
func _test_help_and_menu() -> void:
	_section("H opens help, and the Escape menu has Help and Leave")
	var settings := WoSettings.new()
	add_child(settings)
	var built: GSResult = settings.setup(GSSettingsStoreMemory.new())
	var keys: GSMenuBindings = settings.bindings
	_check(built.ok and keys != null and keys.key_for(GSMenuBindings.HELP_ACTION) == "H", "help is on H")
	_check(keys.defaults_on("H").size() == 1, "and nothing else in the table defaults to H",
		str(keys.defaults_on("H").map(func(r: Dictionary) -> String: return str(r["label"]))))
	_check(keys.key_for(&"gs_menu_weapon_next") == "Wheel down"
		and keys.key_for(&"gs_menu_weapon_previous") == "Wheel up",
		"the wheel is on the Controls page: up previous, down next",
		"%s / %s" % [keys.key_for(&"gs_menu_weapon_previous"), keys.key_for(&"gs_menu_weapon_next")])
	var h := InputEventKey.new()
	h.physical_keycode = KEY_H
	h.keycode = KEY_H
	h.pressed = true
	_check(settings.menu.handle_event(h) and settings.menu.help.is_open(), "H opens the help screen")
	_check(settings.menu.help.about != "" and settings.menu.help.heading() == "How to play Wipeout",
		"which says what the game is before the keys")
	settings.menu.help.close()
	settings.open()
	var help_button := settings.menu.screen.find_child("Action_help", true, false) as Button
	var leave_button := settings.menu.screen.find_child("Action_leave", true, false) as Button
	_check(help_button != null and leave_button != null and leave_button.visible,
		"the Escape menu has Help & commands and Leave")
	settings.close()
	settings.queue_free()
	await get_tree().process_frame
	_finished()


## M opens the course list and, solo, a choice changes the course now (the vote is gs-vote's
## suite). Offline the world samples movement itself, so the client's buttons must go onto
## that sample, not the controller's command, or no trigger reaches the gun.
func _test_offline_trigger() -> void:
	_section("offline, the client's trigger reaches the world's gun")
	var game := await _world()
	var me := game.add_player(&"local", "You", 0, true)
	await _step(game, 2)
	var client := WoClient.new()
	client.game = game
	client._adopt(me)
	client._firing = true
	me.simulate(game.current_tick() + 1, 1.0 / float(TICK_RATE))
	var pressed := game.weapon_command_for(me).is_pressed(GSWeaponCommand.BUTTON_ATTACK)
	_check(me.sampler != null and pressed, "the world's weapon command has the trigger the client holds")

	# A menu or another window eats the release: nothing held may stay down.
	var let_go := true
	for way in 2:
		for flag: StringName in [&"_firing", &"_alt", &"_reloading", &"_grab"]:
			client.set(flag, true)
		if way == 0:
			client.call(&"_suspend_input", true)
			client.call(&"_suspend_input", false)
		else:
			client.notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
		for flag: StringName in [&"_firing", &"_alt", &"_reloading", &"_grab"]:
			let_go = let_go and not bool(client.get(flag))
	_check(let_go, "a held fire, alt, reload and grab are let go when a menu or another window takes the input")
	client.free()
	_finished()


func _test_the_map_menu() -> void:
	_section("M opens the course list, and solo a choice changes the course")
	var game := await _world(func(c: WoConfig) -> void: c.course_ids = PackedStringArray())
	var _a := game.add_player(&"u1", "Ada")
	var _b := game.add_player(&"u2", "Bo")
	game.start()
	await _step(game, 2)
	var round_before := game.match_node.round_number
	var settings := WoSettings.new()
	add_child(settings)
	var _built: GSResult = settings.setup(GSSettingsStoreMemory.new())
	var keys: GSMenuBindings = settings.bindings
	_check(keys.key_for(GSMenuBindings.MAPS_ACTION) == "M" and keys.defaults_on("M").size() == 1,
		"the map menu is on M, and nothing else in the table defaults to M",
		str(keys.defaults_on("M").map(func(r: Dictionary) -> String: return str(r["label"]))))
	var rows := game.course_rows()
	_check(rows.size() > 1 and rows.filter(func(r: Dictionary) -> bool: return bool(r["current"])).size() == 1,
		"there is more than one course to choose, the one playing marked", "%d courses" % rows.size())
	var _maps := settings.use_maps(game.course_rows, game.change_course_now)
	var m := InputEventKey.new()
	m.physical_keycode = KEY_M
	m.keycode = KEY_M
	m.pressed = true
	_check(settings.menu.handle_event(m) and settings.menu.picker.is_open(), "M opens the picker")
	# The first row that is not the course being played, by its number on its page.
	var wanted: StringName = &""
	var key := KEY_NONE
	for row in range(1, GSMenuPicker.PAGE_SIZE + 1):
		var it: Variant = settings.menu.picker.at_row(row)
		if it is Dictionary and not bool((it as Dictionary)["current"]):
			wanted = StringName(str((it as Dictionary)["id"]))
			key = KEY_0 + row
			break
	var digit := InputEventKey.new()
	digit.physical_keycode = key
	digit.keycode = key
	digit.pressed = true
	var _k := settings.menu.handle_event(digit)
	await _step(game, 2)
	_check(wanted != &"" and game.stage.id() == wanted and game.match_node.round_number == round_before + 1,
		"choosing one builds it now and starts a round on it", "%s, playing %s, phase %s, match %s" % [wanted, game.stage.id(), WoGame.Phase.keys()[game.phase], GSMatch.State.keys()[game.match_node.state]])
	_check(not settings.menu.picker.is_open(), "and the picker is closed")
	settings.queue_free()
	await get_tree().process_frame
	_finished()


## The pack carries its art (a delivered game has only what is vendored in assets/), so every
## model the weapons table names must be here. Sync it with zee-gs-weapons' tools/sync-art.sh.
func _test_the_weapon_art_is_vendored() -> void:
	_section("every model the weapon art table names is vendored in this game")
	var models := ZeeWeaponArtTable.validate_models()
	_check(models.ok, "no weapon model is missing", "" if models.ok else models.error.message)
	_finished()


## Pickup weapons: the drawn slot holds the gun the server fired, counts the magazine, shows a hit.
## Walls stop shots and off-layer bodies do not, on the server and drawn rigs, which lower the
## held gun at what stops the player (`_apply_body_mask`'s motor mask).
func _test_shots_and_walls(world: WoGame, me: WoPlayer, drawn: ZeeWeaponRig) -> void:
	var motor := me.controller.tunables.collision_mask
	_check(motor != 0 and me.weapons.wall_extra_mask == motor,
		"the server rig's wall_extra_mask is the player's motor mask", "%d vs %d" % [me.weapons.wall_extra_mask, motor])
	_check(drawn.wall_extra_mask == motor and drawn.role == ZeeWeaponRig.Role.LOCAL,
		"and the drawn rig's too", "%d vs %d" % [drawn.wall_extra_mask, motor])
	var view: Variant = drawn.get(&"_view")
	var fx: Variant = drawn.get(&"_fx")
	_check(view != null and fx != null and (int(view.get(&"wall_mask")) & motor) == motor
		and (int(view.get(&"wall_mask")) & int(fx.get(&"collision_mask"))) == int(fx.get(&"collision_mask")),
		"the drawn view's wall probe stops on the motor mask and the shot mask both",
		"wall_mask %s" % str(view.get(&"wall_mask")) if view != null else "no view")

	var from := Vector3(500.0, 50.0, 500.0)
	var to := from + Vector3(0.0, 0.0, -10.0)
	var trace := world.combat.trace
	_check(trace.line_of_sight(from, to), "a clear line is clear")
	var bodies: Array[StaticBody3D] = []
	var layers := {&"world": false, &"bot": true, &"prop": true, &"footprint": true}
	for id in layers:
		var body := StaticBody3D.new()
		body.collision_layer = world.physics.layer_mask(id)
		body.collision_mask = 0
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(4.0, 4.0, 0.5)
		shape.shape = box
		body.add_child(shape)
		world.add_child(body)
		body.global_position = from + Vector3(0.0, 0.0, -5.0)
		bodies.append(body)
		await get_tree().physics_frame
		await get_tree().physics_frame
		var clear := trace.line_of_sight(from, to)
		_check(clear == bool(layers[id]), "a %s-layer body %s the shot" % [id, "passes" if layers[id] else "blocks"],
			"line_of_sight %s" % str(clear))
		body.collision_layer = 0
		world.remove_child(body)
		body.free()


func _test_the_drawn_gun() -> void:
	_section("an armed racer draws the server's gun, counted on the HUD, with a marker for a hit")
	var client: Node = (load("res://game/wo_client.gd") as GDScript).new()
	client.set(&"force_offline", true)
	client.set(&"config_file", "user://cfg/headless-none.json")
	add_child(client)
	for i in 8:
		await get_tree().process_frame
	var world: WoGame = client.get("game")
	var me: WoPlayer = client.get("player")
	var _armed := world.arm(me, ZeeWeaponIds.SMG)
	for i in 4:
		await get_tree().physics_frame

	var drawn: ZeeWeaponRig = client.get("weapons")
	var held: Array[String] = []
	var same := drawn != null and me.weapons != null and drawn != me.weapons
	for slot in range(1, 6):
		var mine := drawn.arsenal.slot_at(slot) if drawn != null else null
		var theirs := me.weapons.arsenal.slot_at(slot) if me.weapons != null else null
		var a := String(mine.def.id) if mine != null else "-"
		var b := String(theirs.def.id) if theirs != null else "-"
		held.append("%d:%s/%s" % [slot, a, b])
		same = same and a == b
	_check(same, "the drawn gun holds exactly the server's weapons, slot for slot", " ".join(held))

	_check(drawn != null and me.weapons != null and drawn.ads_rules == world.ads_rules and me.weapons.ads_rules == world.ads_rules and drawn.ads_move_scale() == 1.0,
		"both rigs take the game's zee_ads_rules and are not slowed unaimed")

	_test_shots_and_walls(world, me, drawn)

	var hud: Node = client.get("hud")
	var counter := _test_the_drawn_hud(hud, drawn)

	var world_count := me.weapons.arsenal.current().magazine
	drawn.arsenal.current().magazine = maxi(world_count - 5, 0)
	client.set("_drawn_quiet", 0.0)
	for i in 10:
		await get_tree().physics_frame
	var early := drawn.arsenal.current().magazine
	for i in 60:
		await get_tree().physics_frame
	_check(early == maxi(world_count - 5, 0) and drawn.arsenal.current().magazine == world_count,
		"the drawn gun takes the server's count once quiet, and not before",
		"after 10 ticks %d, after 70 %d, server %d" % [early, drawn.arsenal.current().magazine, world_count])

	var marker: GSHitMarker = hud.get("hit_marker")
	world.hit_landed.emit(&"local", Vector3(0.0, 1.0, -4.0), true, false)
	_check(marker != null and marker.alpha() > 0.9 and marker.kill, "a hit the world confirms flashes the marker, a kill's")

	_test_wheel(client, drawn)

	remove_child(client)
	client.free()
	await get_tree().process_frame
	_finished()


## The HUD counts the drawn gun and draws its sprite above the plate, bottom right. Returns the counter.
func _test_the_drawn_hud(hud: Node, drawn: ZeeWeaponRig) -> GSAmmoCounter:
	hud.call("_process", 0.0)
	var counter: GSAmmoCounter = hud.get("ammo")
	var def := drawn.current_def() if drawn != null else null
	var expected := "%d | %d" % [drawn.arsenal.current().magazine, drawn.arsenal.ammo().count(def.ammo_type)] if def != null else "?"
	_check(counter != null and counter.visible and def != null and counter.weapon_name == def.display_name
		and counter.count_text() == expected,
		"the HUD has GSAmmoCounter, counting the drawn gun",
		"%s %s, want %s" % [counter.weapon_name if counter else "-", counter.count_text() if counter else "-", expected])
	var icon_script: Script = load("res://game/wo_weapon_icons.gd")
	var icons: GSWeaponIconStyle = icon_script.get("shared")
	var icon_rect: GSWeaponIconPlate = hud.get("weapon_icon")
	var unmapped := PackedStringArray()
	for weapon in icon_script.get("TAGS"):
		if not icons.icon_set().has_icon(weapon):
			unmapped.append(String(weapon))
	_check(unmapped.is_empty() and icon_rect != null and icon_rect.texture != null and icon_rect.texture == icons.texture(def.id),
		"the HUD draws the held gun's sprite over the counter, and every mapped weapon has one", ", ".join(unmapped))
	var _silhouette := icons.set_style(&"silhouette")
	hud.call("_process", 0.0)
	_check(icon_rect != null and icon_rect.texture == null, "cl_weapon_icons silhouette hides the sprite")
	var _pixel := icons.set_style(&"pixel")
	hud.call("_process", 0.0)
	_check(icon_rect != null and icon_rect.texture != null and icon_rect.get_global_rect().end.y <= counter.get_global_rect().position.y + 4.0,
		"the sprite sits above the ammunition plate, not on it")

	_check(counter.anchor_left == 1.0 and counter.anchor_top == 1.0 and counter.offset_top >= -180.0
		and counter.offset_bottom <= -100.0,
		"it sits bottom right, above the field line and clear of the chat and the health plate")
	return counter


## The client's GSWeaponWheel steps a real slot on the weapon-next action, and not with the pointer free.
func _test_wheel(client: Node, drawn: ZeeWeaponRig) -> void:
	var step := InputEventAction.new()
	step.action = &"gs_menu_weapon_next"
	step.pressed = true
	var _given := drawn.arsenal.give(ZeeWeaponIds.PISTOL)
	var ring: Array = drawn.arsenal.slots()
	client.call("_wheel_pressed", InputEventAction.new())
	var wheel: GSWeaponWheel = client.get(&"_wheel")
	client.set(&"_slot", 0)
	var free_took: bool = client.call("_wheel_pressed", step)
	_check(wheel != null and not free_took and ring.size() >= 2 and int(client.get(&"_slot")) == 0,
		"the client's GSWeaponWheel leaves a wheel step alone with the pointer free", str(ring))
	# The pointer is never captured headless, so only that one clause of the block is lifted.
	wheel.blocked = func() -> bool: return false
	var took: bool = client.call("_wheel_pressed", step)
	var want: int = ring[(ring.find(drawn.arsenal.current_slot()) + 1) % ring.size()]
	_check(took and int(client.get(&"_slot")) == want,
		"a wheel step wants the next carried slot", "%s want %d" % [client.get(&"_slot"), want])
