extends RefCounted

## Every key this game reads, as one gs-menu [GSMenuBindings] table that the client, the settings document, the
## Controls page and the help screen all read. Walk is Shift, gs-player-controller's own walk action; H is help in
## every game of the family, so nothing may default to it.

const GRAB := &"wo_grab"
const RELOAD := &"wo_reload"
const VIEW := &"wo_view"
## The spectator's free camera, on and off (`mp_freeroam`). Its flying keys are the movement keys.
const ROAM := &"wo_roam"
const DROP_WEAPON := &"wo_drop_weapon"
const SCOREBOARD := &"wo_scoreboard"
## The flashlight, on and off, for everybody still racing or fighting.
const FLASHLIGHT := &"wo_flashlight"
## gs-ui's chat window's actions, which gs-game's chat client leaves at their defaults.
const CHAT := &"chat_open"
const CHAT_TEAM := &"chat_open_team"
## Slots 1 to 5, the weapon pack's.
const SLOTS: Array[StringName] = [&"wo_slot_1", &"wo_slot_2", &"wo_slot_3", &"wo_slot_4", &"wo_slot_5"]


static func make() -> GSMenuBindings:
	var keys := GSMenuBindings.new()
	keys.add_movement("Movement", "Ctrl", "Crouch, under a high arm")
	# Ctrl+W closes a browser tab: forward with Ctrl held is the web build's most common chord.
	keys.add_extra(&"gs_fps_crouch", &"bind_duck_c", "Crouch, second key", "C", "Movement")
	keys.add(&"gs_fps_walk", &"bind_walk", "Walk, for beams and the tops of balls", "Shift", "Movement")
	keys.add(GRAB, &"bind_grab", "Pick up or put down a prop (hold)", "E", "Hands")
	keys.add(RELOAD, &"bind_reload", "Reload", "R", "Hands")
	for i in range(SLOTS.size()):
		keys.add(SLOTS[i], StringName("bind_slot_%d" % (i + 1)), "Weapon slot %d" % (i + 1), str(i + 1), "Hands")
	keys.add(DROP_WEAPON, &"bind_drop_weapon", "Throw the gun in hand", "Q", "Hands")
	keys.add(FLASHLIGHT, &"bind_flashlight", "Flashlight", "F", "Hands")
	keys.add_wheel_weapons()
	keys.add(CHAT, &"bind_chat", "Chat", "Y", "Communication")
	keys.add(CHAT_TEAM, &"bind_chat_team", "Chat to your side", "U", "Communication")
	keys.add(VIEW, &"bind_view", "First or third person", "F5", "General")
	keys.add(ROAM, &"bind_roam", "Free camera while out (move keys fly, Sprint fast, Walk slow)", "G", "General")
	keys.add(SCOREBOARD, &"bind_scoreboard", "Scoreboard (hold)", "Tab", "General")
	GSGameMapEditMode.add_binding(keys)
	return keys
