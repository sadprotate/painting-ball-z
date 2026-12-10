class_name TestTarget
extends AnimatableBody3D
## Test fixture (PBZ-013, TESTING.md DEV-04): a passive, player-sized target with separate body and
## head collision shapes on the `player` physics layer, for combat, projectile and knockback tests.
## It never moves on its own initiative beyond a fixed, deterministic pattern of its local clock,
## never shoots, scores or appears in the roster, exists only on the instance that spawned it (not
## networked) and is not in exported builds (tests/ is excluded). Hit queries read each shape's
## `hit_part` metadata ("body" / "head"). PBZ-156: it also carries the stickman hit volumes the
## host tests paintballs against (hit_pose_sample, hit_pose_at; ShootingRange fires at them, the
## developer overlay draws and aims at them through DevOverlay.HIT_POSE_GROUP). The host's own
## projectiles never see it: it is not a player. docs/features/testing_diagnostics.md
## "Automated clients and targets".

signal hit_recorded(hit: Dictionary)

enum Pattern { STATIC, STRAFE, ORBIT, BOB }

const SCENE := "res://tests/fixtures/automation/test_target.tscn"
const PART_META := &"hit_part"
## Same proportions as the inherited character (PlayerConfig radius 0.3, standing height 1.8).
const BODY_RADIUS := 0.3
const BODY_HEIGHT := 1.45
const HEAD_RADIUS := 0.2
const HEAD_CENTER := 1.6

@export var pattern: Pattern = Pattern.STATIC
## Strafe: half the travel along local X; orbit: radius; bob: height (metres).
@export var amplitude := 2.0
## Seconds for one full cycle of the pattern.
@export var period := 4.0

var origin := Vector3.ZERO
var time := 0.0
var hits: Array[Dictionary] = []


## Development only: a target at `at` below `parent`, or null outside the developer configuration.
static func spawn(parent: Node, at: Vector3, with_pattern: Pattern = Pattern.STATIC, with_amplitude := 2.0, with_period := 4.0) -> TestTarget:
	if not AutoDriver.allowed():
		AppLog.warn("test", "Test targets need the developer configuration; refused.")
		return null
	if parent == null or not Wire.is_vector3(at, 100000.0):
		return null
	var target := (load(SCENE) as PackedScene).instantiate() as TestTarget
	target.pattern = with_pattern
	target.amplitude = with_amplitude
	target.period = maxf(with_period, 0.1)
	target.origin = at
	target.position = at
	parent.add_child(target)
	AppLog.info("test", "TEST FIXTURE: target (%s) at %s." % [Pattern.keys()[with_pattern], at])
	return target


func _ready() -> void:
	# Exact placement: with sync_to_physics the node would report the previous tick's physics
	# transform (measured in the PBZ-013 e2e run), and a target carries no riders.
	sync_to_physics = false
	origin = position if origin == Vector3.ZERO else origin
	add_to_group(DevOverlay.HIT_POSE_GROUP)


func _physics_process(delta: float) -> void:
	time += delta
	position = position_at(time)


## Position of the target's feet `at_time` seconds after spawning (pure; tests and lead checks).
func position_at(at_time: float) -> Vector3:
	var phase := TAU * at_time / period
	match pattern:
		Pattern.STRAFE:
			return origin + Vector3(sin(phase) * amplitude, 0.0, 0.0)
		Pattern.ORBIT:
			return origin + Vector3(sin(phase) * amplitude, 0.0, cos(phase) * amplitude - amplitude)
		Pattern.BOB:
			return origin + Vector3(0.0, (1.0 - cos(phase)) * 0.5 * amplitude, 0.0)
	return origin


## Velocity of the pattern `at_time` (analytic derivative of position_at).
func velocity_at(at_time: float) -> Vector3:
	var w := TAU / period
	var phase := w * at_time
	match pattern:
		Pattern.STRAFE:
			return Vector3(cos(phase) * amplitude * w, 0.0, 0.0)
		Pattern.ORBIT:
			return Vector3(cos(phase) * amplitude * w, 0.0, -sin(phase) * amplitude * w)
		Pattern.BOB:
			return Vector3(0.0, sin(phase) * 0.5 * amplitude * w, 0.0)
	return Vector3.ZERO


## PBZ-156: the target as the stickman hit volumes pose a player: its feet, body yaw, upright, level
## aim (DevOverlay draws and aims at it like a character).
func hit_pose_sample() -> Dictionary:
	return {pos = global_position if is_inside_tree() else position, yaw = rotation.y, crouch = 0.0, pitch = 0.0}


## PBZ-156: the stickman hit volumes at `at_time` of its pattern (in its parent's space), posed with
## `config` like PoseHistory poses a player.
func hit_pose_at(at_time: float, config: PlayerConfig) -> StickmanHitboxes.Pose:
	return StickmanHitboxes.pose(config.stickman(), Transform3D(Basis(Vector3.UP, rotation.y), position_at(at_time)), config.standing_height,
		config.crouch_height, 0.0, 0.0)


## The part ("body", "head") of one of this target's collision shapes, "" for anything else.
func part_of_shape(shape_index: int) -> String:
	var owner_id := shape_find_owner(shape_index)
	if owner_id < 0:
		return ""
	var node := shape_owner_get_owner(owner_id) as Node
	return str(node.get_meta(PART_META, "")) if node != null else ""


## Records one hit (combat tests call this from their hit handling).
func record_hit(part: String, point: Vector3, impulse: Vector3 = Vector3.ZERO, attacker: String = "") -> void:
	var hit := {part = part, point = point, impulse = impulse, attacker = attacker, time = time}
	hits.append(hit)
	hit_recorded.emit(hit)


func hit_count(part: String = "") -> int:
	return hits.size() if part == "" else hits.filter(func(h: Dictionary) -> bool: return h.part == part).size()


func reset_hits() -> void:
	hits.clear()
