class_name Ballistics
extends RefCounted
## PBZ-037 (GAME.md §7, BALANCE.md §5.4, EQ-09): the paintball's flight, one closed-form model for
## the host's authoritative simulation and every peer's visible projectile (PBZ-178, PBZ-038):
##   - launch velocity = the aim direction (normalized, never perturbed: no spread, no recoil) times
##     the barrel's launch speed (`Loadout.launch_speed()`, `BalanceConfig.barrel_speeds` per tier);
##   - constant downward acceleration `projectile_gravity` × the arena's gravity multiplier, no drag;
##   - position(t) = origin + v·t + ½·g·t² exactly (independent of the frame rate);
##   - the flight ends after `projectile_lifetime` (a miss).
## A longer barrel is a deliberate game mechanic: faster, flatter and longer shots. At equal aim and
## gravity the range grows strictly with the tier (BALANCE.md: a level shot from 1.5 m lands 12 m away
## with the stock barrel, 30 m with the extreme-range one).


## Gravity acting on paintballs in an arena with this gravity multiplier (down, m/s²).
static func gravity(balance: BalanceConfig, arena_multiplier: float = 1.0) -> Vector3:
	var factor := arena_multiplier if is_finite(arena_multiplier) and arena_multiplier > 0.0 else 1.0
	return Vector3.DOWN * balance.projectile_gravity * factor


## Launch velocity: the normalized aim direction times `speed`; ZERO for a zero or nonfinite direction
## or speed (the host refuses such shots earlier: BAD_AIM).
static func launch_velocity(direction: Vector3, speed: float) -> Vector3:
	if not direction.is_finite() or direction.length_squared() < 1e-8 or not is_finite(speed) or speed <= 0.0:
		return Vector3.ZERO
	return direction.normalized() * speed


static func position_at(origin: Vector3, velocity: Vector3, gravity_v: Vector3, t: float) -> Vector3:
	return origin + velocity * t + gravity_v * (0.5 * t * t)


static func velocity_at(velocity: Vector3, gravity_v: Vector3, t: float) -> Vector3:
	return velocity + gravity_v * t


## Time until the paintball is `drop` metres (≥ 0) below its start on the way down: INF when it never
## gets there (no gravity and not moving down). Gravity is taken as pointing down.
static func time_to_drop(velocity: Vector3, gravity_v: Vector3, drop: float) -> float:
	var g := -gravity_v.y
	var up := velocity.y
	var h := maxf(0.0, drop)
	if g <= 1e-9:
		return h / -up if up < 0.0 else (0.0 if h == 0.0 and up <= 0.0 else INF)
	return (up + sqrt(up * up + 2.0 * g * h)) / g


## Horizontal distance flown before the paintball is `drop` metres below the muzzle (level ground),
## or before `lifetime` ends, whichever comes first.
static func ground_range(velocity: Vector3, gravity_v: Vector3, drop: float, lifetime: float) -> float:
	var t := minf(time_to_drop(velocity, gravity_v, drop), maxf(0.0, lifetime))
	return Vector2(velocity.x, velocity.z).length() * t
