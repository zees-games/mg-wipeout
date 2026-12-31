extends GSGameNetLink

const WoNetLink := preload("wo_net_link.gd")

## This game's link: the shared remote calls of [GSGameNetLink], whose packets gs-sim sends and hands to the bridge,
## plus the names that are its own. Godot routes an RPC by NODE PATH, so both ends name it alike under `Server`.

## The node name both ends must use. It is the routing, so it is a constant.
const NODE_NAME := &"Wipeout"


func _init() -> void:
	channel = "wo.link"


## Makes the link; the caller places it (see [GSGameLink]).
static func attached_to(_parent: Node, p_bridge: Node, server: bool) -> WoNetLink:
	var link := WoNetLink.new()
	link.bridge = p_bridge
	link.is_server = server
	return link
