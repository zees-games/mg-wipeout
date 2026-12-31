extends ZeeHeldFigure

## What somebody ELSE looks like: the family's default other player ([GSPlayerFigure]) at its stock side tint, the held weapon
## drawn in the right hand ([ZeeHeldFigure]). Client side only; top level, placed by the client every frame.
## Somebody else's shot sounds from the counter (gs-sim's `wire_shot`); the hand draws the flash and the tracer.


## Whether this figure is drawn carrying something in both hands: a prop on the gravity gun.
## Read by the suite. Drawn as the person's held-gun arms, out in front: with the arms at
## their sides a carried prop read as a crate following somebody about.
var carrying: bool = false:
	set(value):
		carrying = value
		_set_hold_kind()


func _init() -> void:
	channel = "wo.figure"


func describe() -> Dictionary:
	var out := super()
	out["carrying"] = carrying
	return out
