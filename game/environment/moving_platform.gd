class_name MovingPlatform
extends AnimatableBody3D
## PBZ-097 (GAME.md §9.2 "Moving platforms", PROCEDURAL_GENERATION.md §6, GEN-09; generation.md
## "Moving platforms"): the body of one moving platform record (FeatureKit kind "platform"). Every
## physics frame it moves to FeatureKit.platform_top at the arena clock (MatchPhases.arena_ms), so
## it stands at the same place on every peer within the host clock estimate, holds while a recovery
## freezes the session and continues after a host change; nothing about it is replicated.
## As an AnimatableBody3D synchronised to physics it carries the characters standing on it (their
## platform velocity; jumping off keeps its motion, CharacterBody3D.PLATFORM_ON_LEAVE_ADD_VELOCITY)
## and pushes those in its way; paintballs hit it like any world surface and never damage it.
## Its origin is the slab's top centre (rider offsets are relative to it, PlayerStateCodec `ride`).

const GROUP := &"moving_platforms"

## The platform record (FeatureKit) this body follows.
var record: Dictionary = {}
## Index in the arena's platform list (GeneratedArena.platforms): the rider reference of states.
var index := 0
## Optional clock in seconds (tests); default the arena clock.
var clock: Callable
## The arena time (s) of the current position (a rider's state carries it, PlayerStateCodec `rt`).
var last_t := 0.0


## The body of `rec`, at its place for the current arena clock; `material` colours the slab.
static func build(rec: Dictionary, platform_index: int, material: Material) -> MovingPlatform:
	var body := MovingPlatform.new()
	body.name = "Platform_%s" % str(rec["id"])
	body.record = rec
	body.index = platform_index
	body.collision_layer = PlayerCharacter.WORLD_LAYER
	body.collision_mask = 0
	body.sync_to_physics = true
	body.set_meta(&"surface", StringName(GenPlatformStage.SURFACE))
	body.set_meta(&"acoustic_material", &"none")
	body.set_meta(&"feature_id", str(rec["id"]))
	var size: Vector3 = rec["size"]
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	shape.position = Vector3.DOWN * size.y * 0.5
	body.add_child(shape)
	var slab := MeshInstance3D.new()
	slab.name = "Slab"
	var mesh := BoxMesh.new()
	mesh.size = size
	slab.mesh = mesh
	slab.position = shape.position
	slab.material_override = material
	body.add_child(slab)
	body.last_t = body.arena_seconds()
	body.transform = Transform3D(Basis(Vector3.UP, float(rec["yaw"])), FeatureKit.platform_top(rec, body.last_t))
	body.add_to_group(GROUP)
	return body


## The arena clock in seconds (or the test clock).
func arena_seconds() -> float:
	return float(clock.call()) if clock.is_valid() else MatchPhases.arena_ms() / 1000.0


## The slab's top centre at arena time `t` (s).
func top_at(t: float) -> Vector3:
	return FeatureKit.platform_top(record, t)


## The slab's velocity at arena time `t` (s).
func velocity_at(t: float) -> Vector3:
	return FeatureKit.platform_velocity(record, t)


## True when feet at `feet` stand on the slab whose top centre is `top` (within `margin` metres
## beyond its edges and `rise` metres of its height).
func carries(top: Vector3, feet: Vector3, margin: float, rise: float) -> bool:
	var local := Basis(Vector3.UP, float(record["yaw"])).inverse() * (feet - top)
	var size: Vector3 = record["size"]
	return absf(local.x) <= size.x * 0.5 + margin and absf(local.z) <= size.z * 0.5 + margin and absf(local.y) <= rise


func _physics_process(_delta: float) -> void:
	var t := arena_seconds()
	var top := top_at(t)
	if top.is_finite():
		last_t = t
		global_position = top
