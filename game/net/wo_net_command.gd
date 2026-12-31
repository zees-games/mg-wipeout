extends GSNetInput

## One tick of a player's intent on the wire: a movement command and a weapon slot. The same command walks a player
## and flies a chopper. The game buttons ride in [member GSFpsCommand.buttons], ordered against the movement they
## were aimed with; the slot is its own field ([member WoPlayer.wanted_slot]).

## Fire, and the chopper's drop. `BUTTON_USER_0`, which gs-player-controller reserves.
const BUTTON_FIRE := GSFpsCommand.BUTTON_USER_0

## The alt-fire, which on every blaster in the pack is a bash.
const BUTTON_ALT := GSFpsCommand.BUTTON_USER_1

const BUTTON_RELOAD := GSFpsCommand.BUTTON_USER_2

## How many bits the slot takes. Eight slots is one more than the pack uses.
const SLOT_BITS := 3

var move: GSFpsCommand = GSFpsCommand.new()

## Which weapon the player has asked for, or zero for "leave it alone".
var slot: int = 0

## Whether the grab key is held: pick up, or put down, what the player is looking at. In this game's own message, not
## [GSFpsCommand], whose spare buttons are taken and whose widening would break every game for a key only this one
## has. The server turns the held state into an edge (`WoGame._advance_grabs`).
var grab: bool = false


func _equals(other: GSNetInput) -> bool:
	# By script, not a self preload: a script whose constant holds itself is never freed, nor all it loaded.
	if other == null or other.get_script() != get_script():
		return false
	var them: Variant = other
	var their_move: GSFpsCommand = them.move
	return slot == int(them.slot) and grab == bool(them.grab) and move.equals(their_move)
