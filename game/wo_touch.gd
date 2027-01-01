extends RefCounted

## The phone's controls: gs-mobile's stick, drag-look and buttons (fire, alt-fire (throw), jump, duck, grab, reload,
## the weapon arrows, the held board and the chat box) over the HUD, driving the client's own [GSFpsTouchSampler].
## Fire is read through [method is_held], so a thumb and auto-fire take one path. Built only where [method GSPlatform.has_touch] is true.

const WoPlayer := preload("wo_player.gd")

const CHANNEL := "wipeout.touch"
## The share of the screen height the button cluster may reach: leaves the top right to the course name and announcer.
const MAX_HEIGHT := 0.8

const FIRE := GSGameTouchLayout.FIRE
const ALT := GSGameTouchLayout.ALT
const JUMP := GSGameTouchLayout.JUMP
const CROUCH := GSGameTouchLayout.CROUCH
const GRAB := &"grab"
const RELOAD := GSGameTouchLayout.RELOAD
const PREV := GSGameTouchLayout.PREV
const NEXT := GSGameTouchLayout.NEXT
const BOARD := GSGameTouchLayout.BOARD
const CHAT := GSGameTouchLayout.CHAT

var controls: GSMobileControls = null
## gs-ui's buttons inside the overlay, for the shell's DPI fit and the HUD's clearance.
var buttons: GSTouchButtons:
	get:
		return controls.buttons if controls != null else null


## The fps preset with grab where use sits; a refused layout is a programmer error, so it logs and returns none.
static func touch_layout() -> GSGameTouchLayout:
	var res := GSGameTouchLayout.build(GSGameTouchLayout.FPS, {GSGameTouchLayout.USE: null, GRAB: &"inner"})
	if not res.ok:
		GSLog.error(CHANNEL, "touch layout refused", {"error": str(res.error)})
		return GSGameTouchLayout.custom()
	return res.value as GSGameTouchLayout


## The preset's rows, jump and duck carrying the sampler bit the overlay holds for them.
static func layout() -> Array[Dictionary]:
	var rows := touch_layout().buttons()
	for row: Dictionary in rows:
		if row["id"] == JUMP:
			row["hold"] = GSFpsCommand.BUTTON_JUMP
		elif row["id"] == CROUCH:
			row["hold"] = GSFpsCommand.BUTTON_CROUCH
	return rows


## Builds the overlay under [param parent] (the HUD), following [param rules] (the server's). [param handlers] maps a
## button id (not fire, jump or duck: the overlay's own) to a Callable taking `down: bool`. The sampler's own
## `ignore_fn` (a finger on the Menu button) moves to the overlay.
func build(client: Node, parent: Node, sampler: GSFpsSampler, rules: GSMobileRules, handlers: Dictionary) -> GSMobileControls:
	controls = GSMobileControls.new()
	controls.name = "TouchControls"
	controls.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if rules != null:
		controls.rules = rules
	controls.setup(sampler, layout())
	controls.live_fn = GSSimStatic.of(&"GSSimWipeoutView", &"touch_live").bind(client)
	controls.crosshair_fn = GSSimStatic.of(&"GSSimWipeoutView", &"touch_crosshair").bind(client)
	controls.button_pressed.connect(func(id: StringName) -> void: route(id, true, handlers))
	controls.button_released.connect(func(id: StringName) -> void: route(id, false, handlers))
	parent.add_child(controls)
	return controls


## One button's edge to its handler.
static func route(id: StringName, down: bool, handlers: Dictionary) -> void:
	if handlers.has(id):
		(handlers[id] as Callable).call(down)


## A declared button held by a thumb, or fire held by auto-fire.
func is_held(id: StringName) -> bool:
	return controls != null and controls.is_held(id)


## True when the overlay is up and forwards [param event] itself, or [param event] is the mouse Godot emulates from a
## touch, which would turn the view and click a second time.
func takes(event: InputEvent) -> bool:
	if controls == null or not controls.touch:
		return false
	return controls.takes(event) or (event is InputEventMouse and event.device == InputEvent.DEVICE_ID_EMULATION)


func active() -> bool:
	return controls != null and controls.touch


## Called every frame by the client: the overlay hides and lets go while [param busy] (a menu, the chat box, a cover),
## and auto-fire matches the gun in hand.
func sync(busy: bool, gun: GSWeaponDef) -> void:
	if controls == null:
		return
	controls.paused = busy
	controls.autofire.automatic = gun == null or gun.is_continuous()


## True over the platform's Menu button, which a finger there leaves to the menu.
static func over_menu_button(platform: Object, position: Vector2) -> bool:
	var menu: Object = platform.menu if platform != null else null
	var button: Control = menu.get(&"menu_button") if menu != null else null
	return button != null and button.is_visible_in_tree() and button.get_global_rect().has_point(position)


## On a dense phone the fit would grow the cluster up to 92% of the height, into the course name and announcer.
static func cap_button_height(platform: Object) -> void:
	var fit: Object = platform.get(&"screen_fit")
	if fit != null and &"button_max_height" in fit:
		fit.set(&"button_max_height", MAX_HEIGHT)


## The Menu button moves to the top left, clear of the buttons. By name: an older gs-menu has no such property.
static func menu_button_top_left(platform: Object) -> void:
	var menu: Object = platform.menu if platform != null else null
	var menu_config: Object = menu.get(&"config") if menu != null else null
	if menu_config != null and &"menu_button_corner" in menu_config:
		menu_config.set(&"menu_button_corner", &"top_left")


func contains_point(position: Vector2) -> bool:
	return buttons != null and buttons.contains_point(position)


func describe() -> Dictionary:
	return controls.describe() if controls != null else {"built": false}


## A touch sampler where a phone is, the keyboard one otherwise. [param ignore_fn] keeps a finger off the stick.
static func make_sampler(tunables: GSFpsTunables, ignore_fn: Callable) -> GSFpsSampler:
	var sampler: GSFpsSampler
	if GSPlatform.has_touch():
		var touch := GSFpsTouchSampler.new(tunables)
		touch.ignore_fn = ignore_fn
		sampler = touch
	else:
		sampler = GSFpsSampler.new(tunables)
	WoPlayer.register_actions(sampler)
	return sampler
