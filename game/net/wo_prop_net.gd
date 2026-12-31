extends GSNetBehaviour

## What a prop replicates: where it is and how it is turned. Server-authoritative and never predicted: Godot's rigid-
## body solver is not reproducible across machines, so a predicted sky of crates would disagree within a second. A
## crate drawn about a snapshot behind is the right trade against a wrong one that snaps back.

var prop: Node3D = null

var net_position: Vector3 = Vector3.ZERO
var net_rotation: Quaternion = Quaternion.IDENTITY
