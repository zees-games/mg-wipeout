extends GSNetBehaviour

const WoSeatWire := preload("wo_seat_wire.gd")

## One of the stage's toys on the wire (gs-props' [GSPropBody]): its moving part, whether it is on, and a use count.
## The server's physics, never predicted; the client's toy is frozen and posed from these. Paired by index, and
## registered before the stage is built, as a snapshot is read no further than its first unknown entity.

var toy: GSPropBody = null

var net_position: Vector3 = Vector3.ZERO
var net_rotation: Quaternion = Quaternion.IDENTITY
var net_on: bool = false
var net_count: int = 0


var _body_mirror := GSSimBodyMirror.new()


func _register_net_vars() -> void:
	_body_mirror.bind(self, "wo_toy_net.gd", "toy")
	replicate(&"net_position", GSNetVar.Type.VECTOR3_POSITION).interpolated()
	# Nine bits an element, under a degree: nobody lines a ball up to a degree.
	replicate(&"net_rotation", GSNetVar.Type.QUATERNION).bits(9).interpolated()
	replicate(&"net_on", GSNetVar.Type.BOOL)
	replicate(&"net_count", GSNetVar.Type.UINT).bits(8)


## Authority only: where the body is, onto the replicated fields. Each tick the bridge does it for all of them.
func pull() -> void:
	WoSeatWire.on_body_registered(self)


func _net_state_applied(_tick: int) -> void:
	_seen = true
	_draw()


## Every frame between snapshots, or a ball steps at the snapshot rate.
func _net_interpolated(_tick: int) -> void:
	_draw()


## Whether a state has arrived: before one the fields are zero, and a toy posed from them would
## jump to the world's origin.
var _seen: bool = false


func _draw() -> void:
	if not _seen or toy == null or not is_instance_valid(toy) or (identity != null and identity.is_authoritative):
		return
	toy.show_state(net_position, net_rotation, net_on, net_count)
