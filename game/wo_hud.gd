extends GSGameHud

const WoGame := preload("wo_game.gd")
const WoWeaponIcons := preload("wo_weapon_icons.gd")
const WoPlayer := preload("wo_player.gd")

## The clock, where you are on the course, and in a final death how much you have left. The bar says whether a fall
## costs ten seconds or a minute. Health only in a final death: a number that never moves teaches a player to ignore it.

# No `const CHANNEL`: this draws numbers from state somebody else owns and has nothing an operator would act on;
# [WoGame] logs the decisions.

var _icons: GSWeaponIconStyle = WoWeaponIcons.shared
var _platform_class: Script = GSPlatform
var game: WoGame = null
var player: WoPlayer = null

## Bottom right while armed: the weapon in hand and `magazine | reserve`.
var ammo: GSAmmoCounter = null
## The held weapon's sprite over [member ammo]; hidden when it has none.
var weapon_icon: GSWeaponIconPlate = null

## The rig the counter reads: the gun this client draws (`WoClient.weapons`), which
## `WoClient.correct_drawn` brings to the server's count once quiet.
var weapons_fn: Callable = Callable()

## Four ticks round the crosshair for a hit the server confirmed. See [method confirm_hit].
var hit_fx: GSHitFeedback = null
var hit_marker: GSHitMarker = null

## The clock with the phase line under it: gs-ui's [GSScoreStrip], clock alone.
var strip: GSScoreStrip = null
## Health in a final death: gs-ui's [GSVitals], bar and number on one plate, red at a
## quarter. Hidden on a course; see the class note.
var vitals: GSVitals = null
var _field: Label = null
var _touch_room := false
var _touch_buttons: Control = null
var _buttons_left := -1.0
var _touch_vitals := Rect2()
var _tilt_left := -150.0
var _tilt_width := 300.0
const TOUCH_BLURB_WIDTH := 180.0
const TOUCH_BLURB_LINES := 4.0
const TOUCH_CHAT_WIDTH := 200.0
const TOUCH_CHAT_HEIGHT := 94.0
var _special: Label = null

## The announcer's line under the course name ([method announce]), and the runner's place in
## the race over the progress bar ("3rd of 9").
var _ticker: Label = null
var _place: Label = null
var _ticker_for: float = 0.0

var _tilt_back: ColorRect = null
var _tilt_fill: ColorRect = null

## Damage feedback: the last health seen, and a flash that fades (a red wash and a shake of the bar).
var _health_seen: float = -1.0
var _hurt_flash: float = 0.0
var _hurt_wash: ColorRect = null
var _course_seen: int = 1
const HURT_FLASH_SEC := 0.45

## Seconds left at which the clock turns red.
const LOW_CLOCK_SEC := 10.0

## The [method changed] slot of the field line, formatted only when its numbers move.
const FIELD_LINE := 0

## The course name's amber, which is also the glance pieces' highlight.
const AMBER := Color(0.98, 0.78, 0.33)


## This game's accent over whichever theme the player picked: the course name's amber as the glance pieces' highlight
## and plate edge. The rest is the theme's, so a light or high-contrast theme can change it. Static so a render tool
## can use it.
static func piece_theme() -> Theme:
	var t := Theme.new()
	var type := GSHudPiece.THEME_TYPE
	t.set_color(&"plate_edge", type, Color(AMBER, 0.3))
	t.set_color(&"highlight", type, AMBER)
	return t


func _hud_theme() -> Theme:
	return piece_theme()


## Where each HUD piece sits on a phone of [param view] pixels: touch buttons the right 290 px, Menu button the top left,
## chat box ([method WoClient.new_chat]) the bottom left, course name, announcer and spectator line the top right, ammo
## left of the buttons (no weapon icon: no room). A pure function of the view, so a suite can check nothing overlaps.
static func touch_rects(view: Vector2, buttons_left: float = -1.0) -> Dictionary:
	var w := view.x
	var h := view.y
	# The fitted buttons are scaled up to a thumb's size, so the cluster reaches far past 300 units: the caller passes the
	# real left edge of the cluster, the unscaled 300 is only the answer when no buttons exist yet.
	var cx := (buttons_left if buttons_left > 0.0 else w - 300.0) - 8.0
	return {
		"vitals": Rect2(16.0, 70.0, 300.0, 56.0),
		"blurb": Rect2(16.0, 132.0, TOUCH_BLURB_WIDTH, TOUCH_BLURB_LINES * 16.0),
		"shout": Rect2(TOUCH_BLURB_WIDTH + 20.0, 164.0, cx - TOUCH_BLURB_WIDTH - 20.0, 30.0),
		"special": Rect2(w - 216.0, 10.0, 204.0, 26.0),
		"ticker": Rect2(w - 216.0, 38.0, 204.0, 38.0),
		"watching": Rect2(w - 216.0, 78.0, 204.0, 24.0),
		"ammo": Rect2(220.0, h - 168.0, cx - 220.0 - 14.0, 70.0),
		"field": Rect2(220.0, h - 86.0, cx - 220.0 - 150.0, 28.0),
		"place": Rect2(cx - 140.0, h - 56.0, 140.0, 30.0),
		"tilt": Rect2(cx - 140.0, h - 22.0, 140.0, 16.0),
		"chat": Rect2(12.0, h - TOUCH_CHAT_HEIGHT, TOUCH_CHAT_WIDTH, TOUCH_CHAT_HEIGHT),
	}


## Moves the pieces clear of the phone's button cluster, the Menu button and the chat box.
func make_room_for_touch(buttons: Control = null) -> void:
	_touch_room = true
	if buttons != null:
		_touch_buttons = buttons
	_apply_touch_layout()
	if _root != null and not _root.resized.is_connected(_apply_touch_layout):
		_root.resized.connect(_apply_touch_layout)


func _place_rect(control: Control, r: Rect2) -> void:
	control.set_anchors_preset(Control.PRESET_TOP_LEFT)
	control.offset_left = r.position.x
	control.offset_top = r.position.y
	control.offset_right = r.end.x
	control.offset_bottom = r.end.y


## The left edge of the fitted button cluster, -1 before there is one.
func _cluster_left() -> float:
	if _touch_buttons == null or not is_instance_valid(_touch_buttons) or not _touch_buttons.has_method(&"footprint"):
		return -1.0
	var foot: Rect2 = _touch_buttons.call(&"footprint")
	if foot.size == Vector2.ZERO:
		return -1.0
	# A mirrored (left-handed) cluster sits on the left: nothing to clear on the right.
	if foot.position.x < _root.get_viewport_rect().size.x * 0.5:
		return -1.0
	return foot.position.x


func _apply_touch_layout() -> void:
	if not _touch_room or _root == null:
		return
	_buttons_left = _cluster_left()
	var rects := touch_rects(_root.get_viewport_rect().size, _buttons_left)
	var vitals_rect: Rect2 = rects["vitals"]
	_touch_vitals = vitals_rect
	_place_rect(vitals, vitals_rect)
	_place_rect(_shout, rects["shout"])
	_shout.add_theme_font_size_override("font_size", 16)
	_place_rect(_field, rects["field"])
	_field.add_theme_font_size_override("font_size", 18)
	for pair: Array in [[_special, "special", 16], [_ticker, "ticker", 14], [watching_label, "watching", 14]]:
		var piece := pair[0] as Label
		_place_rect(piece, rects[pair[1]])
		piece.add_theme_font_size_override("font_size", pair[2])
		piece.clip_text = true
	# A centred line wider than its box lost its first letter to the clip; wrap it onto a second line instead.
	_ticker.clip_text = false
	_ticker.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if ammo != null:
		_place_rect(ammo, rects["ammo"])
	if weapon_icon != null:
		weapon_icon.visible = false
	_place_rect(_place, rects["place"])
	_place_rect(_tilt_back, rects["tilt"])
	var tilt: Rect2 = rects["tilt"]
	_tilt_left = tilt.position.x
	_tilt_width = tilt.size.x
	_place_rect(_tilt_fill, tilt)
	_tilt_fill.offset_right = _tilt_left
	_place.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT


func bind(p_game: WoGame, p_player: WoPlayer) -> void:
	game = p_game
	player = p_player

	if _root == null:
		_build()
		# make_room_for_touch runs before the first bind, when there is no root to place anything on.
		if _touch_room:
			make_room_for_touch()


func _build() -> void:
	_build_screen()
	# First, so every widget added below draws over it. See [member blind_overlay].
	_build_blind()

	var size := 22

	# The glance pieces read their colours from the theme on the type GSHudPiece; set on
	# the root, every piece under it inherits them. See [method piece_theme].
	_root.theme = piece_theme()
	_follow()

	_build_top_lines(size)

	_build_vitals()

	_build_gun(size)

	# Bottom middle, above where the chat box's input line opens, and under nothing else:
	# the health number is bottom-left and the field bottom-right, and a player who is out
	# has no use for either.
	watching_label = _label(size)
	watching_label.name = "Watching"
	watching_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	watching_label.offset_left = -520.0
	watching_label.offset_right = 520.0
	watching_label.offset_top = -140.0
	watching_label.offset_bottom = -104.0
	watching_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	watching_label.add_theme_color_override("font_color", Color(0.80, 0.90, 1.0))

	_build_tilt()

	# Over the progress bar: where you are in the race, the number a runner glances for.
	_place = _label(size)
	_place.name = "Place"
	_place.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_place.offset_left = -150.0
	_place.offset_right = 150.0
	_place.offset_top = -82.0
	_place.offset_bottom = -50.0
	_place.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	# A dot rather than a cross. For the whole first half there is nothing to aim at, and in
	# the second half every weapon in the pack has its own spread — so what a player needs is
	# "the point I am looking at", which is one pixel.
	_root.add_child(dot_crosshair(func() -> bool: return player != null and is_instance_valid(player) and player.is_alive()))


func _build_top_lines(size: int) -> void:
	# The clock, and the phase line under it. Full width, because the strip centres itself
	# on its own middle; the course name sits under it.
	strip = GSScoreStrip.new()
	strip.name = "Clock"
	strip.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	strip.offset_top = 16.0
	strip.offset_bottom = 96.0
	_root.add_child(strip)

	_special = _label(size)
	_special.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	# Right under the strip's line, which ends about 90 pixels down.
	_special.offset_top = 94.0
	_special.offset_bottom = 128.0
	_special.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_special.add_theme_color_override("font_color", AMBER)

	# The announcer, an accent line like the course name over it: amber, so it reads as the
	# show talking and not as the rules.
	_ticker = _label(size - 2)
	_ticker.name = "Announcer"
	_ticker.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	_ticker.offset_top = 128.0
	_ticker.offset_bottom = 160.0
	_ticker.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_ticker.add_theme_color_override("font_color", AMBER)

	_shout = _label(size + 20)
	_shout.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_shout.offset_top = 190.0
	_shout.offset_bottom = 260.0
	_shout.offset_left = -520.0
	_shout.offset_right = 520.0
	_shout.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_shout.add_theme_color_override("font_color", Color(0.99, 0.86, 0.40))


func _build_vitals() -> void:
	# Above the chat box, which also draws bottom-left: the health number and the first chat line overlapped, which a
	# headless suite cannot see (its viewport is 64 x 64). The plate ends 206 pixels off the bottom, above the FULL
	# eight-row log, which reaches 202 (checked in headless_run).
	vitals = GSVitals.new()
	vitals.name = "Vitals"
	vitals.bar_end = 220.0
	vitals.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	vitals.offset_left = 24.0
	vitals.offset_right = 24.0 + 340.0
	vitals.offset_top = -262.0
	vitals.offset_bottom = -206.0
	vitals.visible = false
	_root.add_child(vitals)

	_hurt_wash = ColorRect.new()
	_hurt_wash.name = "HurtWash"
	_hurt_wash.color = Color(0.85, 0.05, 0.05, 0.0)
	_hurt_wash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hurt_wash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.add_child(_hurt_wash)
## The bottom-right widgets: ammo, weapon icon, hit marker and the field line.
func _build_gun(size: int) -> void:
	# Bottom right, above the field line: what is in hand and how much is in it. The play test
	# found a gun with no counter anywhere; gs-ui's GSAmmoCounter is the family's one.
	ammo = GSAmmoCounter.new()
	ammo.name = "Ammo"
	ammo.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	ammo.offset_left = -420.0
	ammo.offset_right = -24.0
	ammo.offset_top = -176.0
	ammo.offset_bottom = -100.0
	ammo.visible = false
	_root.add_child(ammo)

	weapon_icon = GSWeaponIconPlate.new()
	weapon_icon.name = "WeaponIcon"
	weapon_icon.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	weapon_icon.offset_left = -204.0
	# GSAmmoCounter draws its plate 14 px past its right edge and 4 above its top: line the sprite's plate up with it
	# and leave a gap rather than touching it.
	weapon_icon.offset_right = -10.0
	weapon_icon.offset_top = -252.0
	weapon_icon.offset_bottom = -188.0
	weapon_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(weapon_icon)

	hit_fx = GSHitFeedback.mount(_root)
	hit_marker = hit_fx.marker

	_field = _label(size)
	_field.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	_field.offset_left = -400.0
	_field.offset_right = -30.0
	_field.offset_top = -80.0
	_field.offset_bottom = -26.0
	_field.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT


## The progress bar: how much of the course is behind you.
func _build_tilt() -> void:
	_tilt_back = ColorRect.new()
	_tilt_back.name = "TiltBack"
	_tilt_back.color = Color(0.0, 0.0, 0.0, 0.42)
	_tilt_back.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_tilt_back.offset_left = -150.0
	_tilt_back.offset_right = 150.0
	_tilt_back.offset_top = -46.0
	_tilt_back.offset_bottom = -30.0
	_tilt_back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_tilt_back)

	_tilt_fill = ColorRect.new()
	_tilt_fill.name = "TiltFill"
	_tilt_fill.color = Color(0.45, 0.82, 0.48, 0.9)
	_tilt_fill.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_tilt_fill.offset_left = -150.0
	_tilt_fill.offset_right = -150.0
	_tilt_fill.offset_top = -46.0
	_tilt_fill.offset_bottom = -30.0
	_tilt_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_tilt_fill)


## The announcer's line, for a few seconds, under the course name. Newer replaces older.
func announce(text: String, seconds: float = 3.0) -> void:
	if _ticker == null:
		return

	_ticker.text = text
	_ticker_for = seconds


## "1st", "2nd", "3rd", "4th"...
static func ordinal(n: int) -> String:
	var tail := "th"
	if n % 100 < 11 or n % 100 > 13:
		match n % 10:
			1:
				tail = "st"
			2:
				tail = "nd"
			3:
				tail = "rd"
	return "%d%s" % [n, tail]


## Whether the player this HUD follows is blinded.
func is_blind() -> bool:
	return player != null and is_instance_valid(player) and player.blinded


## A hit the server confirmed for this player's shot: the marker, larger and red on a kill.
func confirm_hit(killed: bool, headshot: bool) -> void:
	if hit_marker != null:
		hit_marker.flash(killed, headshot)
