extends RefCounted

## gs-map's photographic surfaces (the addon's own free textures) as the course's materials. Built once per role by [WoTextures], which caches the result.

const CHANNEL := "wo.photo"

static var _surfaces: GSMapSurfaces = null


## The material for a surface [param kind] tinted [param tint], or null when its textures are not in this build. A moving surface maps to its body (a duplicate: the shared one is world-space).
static func build_material(kind: StringName, tint: Color, moving: bool) -> StandardMaterial3D:
	if _surfaces == null:
		_surfaces = GSMapSurfaces.new()

	var got := _surfaces.try_material(kind, tint)

	if not got.ok:
		GSLog.debug(CHANNEL, "no photographic surface", {"kind": String(kind)})
		return null

	var out: StandardMaterial3D = got.value

	if moving:
		out = out.duplicate()
		out.uv1_world_triplanar = false

	return out
