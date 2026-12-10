class_name ShootingRange
extends RefCounted
## Test fixture (PBZ-156, TESTING.md DEV-03, DEV-04): fires paintballs at a TestTarget's stickman hit
## volumes the way the host's flights test players (Ballistics closed form in ProjectileFlight
## steps, the target posed at each step's midpoint like PoseHistory.sweep, StickmanHitboxes.intersect
## with the paintball radius) while the target follows its pattern, and solves the aim that leads a
## moving target and compensates the drop. Volumes only, no physics world; never player-facing
## (tests/ is not exported). docs/features/testing_diagnostics.md "Automated clients and targets".

const AIM_ITERATIONS := 16


## The first contact of a ball launched from `origin` at `velocity` when the target's clock reads
## `start` (seconds): the StickmanHitboxes hit plus `time` (seconds of flight), or {} for a miss
## within `lifetime` seconds.
static func fire(target: TestTarget, config: PlayerConfig, origin: Vector3, velocity: Vector3, gravity_v: Vector3, start: float,
		lifetime: float, radius: float) -> Dictionary:
	var step := ProjectileFlight.MAX_STEP_MS * 0.001
	var t := 0.0
	while t < lifetime:
		var t1 := minf(lifetime, t + step)
		var a := Ballistics.position_at(origin, velocity, gravity_v, t)
		var b := Ballistics.position_at(origin, velocity, gravity_v, t1)
		var hit := StickmanHitboxes.intersect(target.hit_pose_at(start + (t + t1) * 0.5, config), a, b, radius)
		if not hit.is_empty():
			hit.time = t + (t1 - t) * float(hit.t)
			return hit
		t = t1
	return {}


## The launch direction from `origin` at `speed` whose closed-form flight meets the point `height`
## metres above the target's feet: leads the target along its pattern and compensates the drop
## (fixed-point iteration on the flight time t: speed · t = |goal(start + t) − origin − ½ g t²|).
## `lead` false aims where that point is at `start` (drop compensated, no lead). Vector3.ZERO when
## `speed` is not positive.
static func aim(target: TestTarget, origin: Vector3, speed: float, gravity_v: Vector3, start: float, height: float, lead := true) -> Vector3:
	if not speed > 0.0:
		return Vector3.ZERO
	var t := 0.0
	var need := Vector3.ZERO
	for _i in AIM_ITERATIONS:
		var goal := target.position_at(start + (t if lead else 0.0)) + Vector3.UP * height
		need = goal - origin - 0.5 * gravity_v * t * t
		t = need.length() / speed
	return need.normalized()


## Height above the feet of a volume's middle in the upright pose (0 = the head, 1 = the torso).
static func volume_height(config: PlayerConfig, index: int) -> float:
	var pose := StickmanHitboxes.pose(config.stickman(), Transform3D.IDENTITY, config.standing_height, config.crouch_height, 0.0, 0.0)
	return (pose.a[index] + pose.b[index]).y * 0.5
