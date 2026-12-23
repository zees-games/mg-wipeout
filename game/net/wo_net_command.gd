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


func _write(writer: GSNetWriter) -> void:
	move.write(writer)
	writer.write_uint(clampi(slot, 0, (1 << SLOT_BITS) - 1), SLOT_BITS)
	writer.write_bool(grab)


## [method _read] as rows of kind, bits, min and max ([code]GSNetReader.Field[/code] by number), so gs-sim reads a packet's commands in one call.
## Change it with [method _write]: a debug build says so when the two differ.
const _WIRE_ROWS: PackedFloat64Array = [
	0, SLOT_BITS, 0, 0,
	1, 0, 0, 0,
]
const _WIRE_NAMES: PackedStringArray = ["slot", "grab"]


func _wire_layout() -> PackedFloat64Array:
	# Empty with an older gs-player-controller: _read reads.
	return move.call(&"wire_layout", _WIRE_ROWS) if move.has_method(&"wire_layout") else PackedFloat64Array()  # perf-lint: allow dynamic_call once per script, an older addon lacks it


func _wire_names() -> PackedStringArray:
	return move.call(&"wire_names", "move", _WIRE_NAMES) if move.has_method(&"wire_names") else PackedStringArray()  # perf-lint: allow dynamic_call once per script, an older addon lacks it


func _read(reader: GSNetReader) -> void:
	move = GSFpsCommand.new()
	move.read(reader)
	slot = reader.read_uint(SLOT_BITS)
	grab = reader.read_bool()


## Not optional. Quantisation bounds each field; it cannot bound the relationship between
## them, and a move vector of (1, 1) is 41% more speed than anybody else — which in this
## game is 41% more load on the platform somebody else is standing on.
func _sanitise() -> void:
	move.sanitise()
	slot = clampi(slot, 0, (1 << SLOT_BITS) - 1)


## A silent player lets go: the default neutralises `move`, the plain `grab` is cleared here.
func _neutralise() -> void:
	super()
	grab = false


func _equals(other: GSNetInput) -> bool:
	# By script, not a self preload: a script whose constant holds itself is never freed, nor all it loaded.
	if other == null or other.get_script() != get_script():
		return false
	var them: Variant = other
	var their_move: GSFpsCommand = them.move
	return slot == int(them.slot) and grab == bool(them.grab) and move.equals(their_move)
