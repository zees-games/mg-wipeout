extends GSGameRealMatch

## Wipeout's real-match capture on gs-game's shared GSGameRealMatch (docs/real-match.md there): the shipped client offline with bots, one stretch of play.
## The game has no map picker, so it plays the map it boots into.


## Stands still behind the start gate (pressing forward against it fills the first-person view with the gate wall), then walks the shared route instead of straight ahead into the first corner.
func _drive(me: Node, i: int) -> void:
	var game: Object = client.get("game")
	var stage: Object = game.get("stage") if game != null else null
	if stage != null and bool(stage.get("gate_closed")):
		_release_inputs()
		return
	_drive_inputs(i)
	_steer(me)
