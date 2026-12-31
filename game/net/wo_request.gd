extends GSNetMessage

const WoEvents := preload("wo_events.gd")

## Anything a client asks the authority for. Reliable, rare, to the server only: three kinds, none a per-tick intent
## (firing is a BUTTON, ordered against its movement) but each happening once and not to be lost ("my world exists",
## "into that chopper", "the other side").

const NAME := &"wo.request"
const KIND_BITS := 4
const MAX_BODY := 256

var _kind_limit: int = WoEvents.Ask.size()
var kind: int = 0
var body: PackedByteArray = PackedByteArray()


## Built with `new(kind, body)`; this file does not preload itself. A script that `extends GSNetMessage` and preloads
## ITSELF, first loaded from a module a running [GSServer] loads at runtime, leaks the whole script graph at exit on
## Godot 4.7.2. The registry decodes with a bare `new()`, so both arguments default.
func _init(p_kind: int = 0, p_body: PackedByteArray = PackedByteArray()) -> void:
	kind = p_kind
	body = p_body


@warning_ignore("native_method_override")
func _type_name() -> StringName:
	return NAME

## Whether every [enum WoEvents.Ask] fits in [constant KIND_BITS]. What a check reads: the writer
## masks a value to its field, so a kind past it goes out as a smaller one and nothing errors.
static func fits() -> bool:
	return int(WoEvents.Ask.values().max()) < (1 << KIND_BITS)

func _to_string() -> String:
	return "WoRequest(%s, %d bytes)" % [WoEvents.ask_name(kind), body.size()]
