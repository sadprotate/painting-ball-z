class_name MovementEnvironment
extends RefCounted
## Environmental movement effects at one point (PBZ-022; GAME.md §9.2, MOV-10;
## docs/features/movement.md "Arena gravity and environment"). Arena content places
## WaterVolume, ForceVolume (wind, fans) and LaunchPad areas on the environment physics layer;
## surfaces (ice) are SurfaceDefinition tags on world colliders. The owner's simulation samples its
## own character once per physics frame, the host samples claimed positions with the same
## functions, so both agree. Everything here is static map content (seed-derived): no mutable
## authoritative state, nothing to replicate or recover.

## Physics layer 5 "environment" (project.godot): areas only, never collided with.
const LAYER := 16
## Height above the feet of the sampled point (a character is "in" a volume when it is).
const SAMPLE_HEIGHT := 0.5
const MAX_RESULTS := 16

## Inside at least one WaterVolume.
var water := false
## Sum of the ForceVolume accelerations at the point (m/s², world space).
var force := Vector3.ZERO
## A launch pad containing the point (the one with the lowest instance order), or null.
var pad: LaunchPad = null


## Effects at a character whose feet are at `feet`.
static func sample(space: PhysicsDirectSpaceState3D, feet: Vector3) -> MovementEnvironment:
	var env := MovementEnvironment.new()
	if space == null or not feet.is_finite():
		return env
	var query := PhysicsPointQueryParameters3D.new()
	query.position = feet + Vector3.UP * SAMPLE_HEIGHT
	query.collide_with_areas = true
	query.collide_with_bodies = false
	query.collision_mask = LAYER
	for hit: Dictionary in space.intersect_point(query, MAX_RESULTS):
		var area: Object = hit.collider
		if area is WaterVolume:
			env.water = true
		elif area is ForceVolume:
			env.force += (area as ForceVolume).acceleration()
		elif area is LaunchPad and (env.pad == null or (area as LaunchPad).get_index() < env.pad.get_index()):
			env.pad = area as LaunchPad
	return env


## Host: launch pads within `radius` metres of `feet` (state positions arrive a few frames apart,
## so the launch frame itself is rarely sampled).
static func pads_near(space: PhysicsDirectSpaceState3D, feet: Vector3, radius: float) -> Array[LaunchPad]:
	var pads: Array[LaunchPad] = []
	if space == null or not feet.is_finite():
		return pads
	var sphere := SphereShape3D.new()
	sphere.radius = radius
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = sphere
	query.transform = Transform3D(Basis.IDENTITY, feet + Vector3.UP * SAMPLE_HEIGHT)
	query.collide_with_areas = true
	query.collide_with_bodies = false
	query.collision_mask = LAYER
	for hit: Dictionary in space.intersect_shape(query, MAX_RESULTS):
		if hit.collider is LaunchPad:
			pads.append(hit.collider as LaunchPad)
	return pads


## Surface of the floor under `feet` (short ray on `mask`, excluding `exclude`), or the library
## fallback; the floor normal is returned through `out` (key "normal") when given.
static func surface_below(space: PhysicsDirectSpaceState3D, feet: Vector3, mask: int, exclude: Array[RID] = [],
		out: Dictionary = {}) -> SurfaceDefinition:
	out.normal = Vector3.UP
	if space == null or not feet.is_finite():
		return SurfaceLibrary.get_default().fallback
	var query := PhysicsRayQueryParameters3D.create(feet + Vector3.UP * 0.4, feet + Vector3.DOWN * 0.8, mask, exclude)
	var hit := space.intersect_ray(query)
	if hit.is_empty():
		return SurfaceLibrary.get_default().fallback
	out.normal = hit.normal
	out.collider = hit.collider  # PBZ-097: the body below (a MovingPlatform carries a rider)
	return SurfaceLibrary.surface_of(hit.collider)


## Shared setup of environment areas: on LAYER only, detected by queries (no monitoring).
static func configure_area(area: Area3D) -> void:
	area.collision_layer = LAYER
	area.collision_mask = 0
	area.monitoring = false
	area.monitorable = true
	area.add_to_group(&"movement_environment")
