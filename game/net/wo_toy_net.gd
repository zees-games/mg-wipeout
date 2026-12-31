extends GSNetBehaviour

## One of the stage's toys on the wire (gs-props' [GSPropBody]): its moving part, whether it is on, and a use count.
## The server's physics, never predicted; the client's toy is frozen and posed from these. Paired by index, and
## registered before the stage is built, as a snapshot is read no further than its first unknown entity.

var toy: GSPropBody = null

var net_position: Vector3 = Vector3.ZERO
var net_rotation: Quaternion = Quaternion.IDENTITY
var net_on: bool = false
var net_count: int = 0


## Whether a state has arrived: before one the fields are zero, and a toy posed from them would
## jump to the world's origin.
var _seen: bool = false


