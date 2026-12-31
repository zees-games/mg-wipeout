extends GSNetBehaviour

## What a prop replicates: where it is and how it is turned. Server-authoritative and never predicted: Godot's rigid-
## body solver is not reproducible across machines, so a predicted sky of crates would disagree within a second. A
## crate drawn about a snapshot behind is the right trade against a wrong one that snaps back.

var prop: Node3D = null

var net_position: Vector3 = Vector3.ZERO
var net_rotation: Quaternion = Quaternion.IDENTITY


var _body_mirror := GSSimBodyMirror.new()


func _register_net_vars() -> void:
	_body_mirror.bind(self, "wo_prop_net.gd", "prop")
	replicate(&"net_position", GSNetVar.Type.VECTOR3_POSITION).interpolated()
	# Smallest-three, nine bits an element. A tumbling crate's orientation does not need
	# more: the error is under a degree, and nobody aligns a falling crate to a degree.
	replicate(&"net_rotation", GSNetVar.Type.QUATERNION).bits(9).interpolated()


## Whether this body can still be asked where it is. `is_inside_tree` as well as `is_instance_valid`: a round re-lays
## the field inside the netcode's loop, and `global_position` on a queued-for-free body logs an error with a backtrace
## per body per tick.
func _drawable() -> bool:
	return prop != null and is_instance_valid(prop) and prop.is_inside_tree()


## Where this body is, for anything that does not care what kind of body it is. A method, not a read of [member
## net_position], because [WoCopterNet] replicates through [GSVehicleNetSync] (three separate floats): reading it off
## a mirrored chopper gave zero, and a late joiner was told every machine was at the origin.
func replicated_position() -> Vector3:
	return net_position


