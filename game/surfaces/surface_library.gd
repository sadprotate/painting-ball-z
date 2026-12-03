class_name SurfaceLibrary
extends Resource
## Registry of surface types (game/surfaces/default_surface_library.tres, project setting
## game/surface_library). Lookup order for a collider: meta "surface" on the collider, then on
## its ancestors; unknown or missing tags use `fallback`. Ids on the wire are the list index.

@export var surfaces: Array[SurfaceDefinition] = []
@export var fallback: SurfaceDefinition

static var _default: SurfaceLibrary


static func get_default() -> SurfaceLibrary:
	if _default == null:
		var path := str(ProjectSettings.get_setting("game/surface_library", "res://game/surfaces/default_surface_library.tres"))
		_default = load(path) as SurfaceLibrary
		if _default == null:
			push_warning("Surface library missing at %s; using a built-in concrete fallback." % path)
			_default = SurfaceLibrary.new()
		if _default.fallback == null:
			_default.fallback = _default.surfaces[0] if not _default.surfaces.is_empty() else SurfaceDefinition.new()
	return _default


## Surface of a collider (CollisionObject3D or any node below one).
static func surface_of(collider: Object) -> SurfaceDefinition:
	var library := get_default()
	var node := collider as Node
	while node != null:
		if node.has_meta(&"surface"):
			return library.find(node.get_meta(&"surface"))
		if node is MatchWorld:
			break
		node = node.get_parent()
	return library.fallback


func find(surface_id: StringName) -> SurfaceDefinition:
	for surface in surfaces:
		if surface.id == surface_id:
			return surface
	return fallback


func index_of(surface: SurfaceDefinition) -> int:
	return maxi(0, surfaces.find(surface))


func by_index(index: int) -> SurfaceDefinition:
	return surfaces[index] if index >= 0 and index < surfaces.size() else fallback
