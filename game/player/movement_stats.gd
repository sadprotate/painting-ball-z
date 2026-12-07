class_name MovementStats
extends RefCounted
## Resolved movement values of one character (PBZ-014; docs/features/movement.md): the
## BalanceConfig base values with this player's purchased levels and the arena's gravity multiplier
## applied. The one definition used by the owner's simulation, the host's plausibility check and the
## shop display, so they never disagree. Character-controller technicalities (capsule, step height,
## coyote time, floor angle) stay in PlayerConfig; every gameplay number comes from here.

var move_speed := 8.0
var crouch_speed := 5.0
var ground_acceleration := 55.0
var ground_braking := 65.0
var air_acceleration := 18.0
var gravity := 18.0
var jump_speed := 8.0
## Jumps before touching ground again (PBZ-017): 1 + purchased Extra Jump levels, at most 3.
var jump_charges := 1
## Dodge (PBZ-016): horizontal burst speed, purchased maximum charges, seconds per recovered charge
## (sequential), minimum seconds between dodges, seconds during which braking leaves the burst.
var dodge_impulse := 9.0
var dodge_charges := 1
var dodge_cooldown := 2.0
var dodge_min_interval := 0.12
var dodge_burst_seconds := 0.2
var gravity_multiplier := 1.0
## Purchased levels used (BalanceIds.Upgrade code -> level); absent = 0.
var levels: Dictionary = {}


## The values for `upgrade_levels` (Upgrade code -> level) under `gravity_mult` × base gravity.
## Invalid levels count as 0; an invalid multiplier counts as 1.0.
static func resolve(balance: BalanceConfig, upgrade_levels: Dictionary = {}, gravity_mult: float = 1.0) -> MovementStats:
	var s := MovementStats.new()
	for id: Variant in upgrade_levels:
		if typeof(id) == TYPE_INT and typeof(upgrade_levels[id]) == TYPE_INT and int(upgrade_levels[id]) > 0:
			s.levels[int(id)] = int(upgrade_levels[id])
	s.gravity_multiplier = gravity_mult if is_finite(gravity_mult) and gravity_mult > 0.0 else 1.0
	s.move_speed = balance.move_speed_at(s.level(BalanceIds.Upgrade.MOVE_SPEED))
	# Movement-speed upgrades scale the whole ground gait (crouch speed, acceleration, braking) so a
	# faster build reaches and stops at its speed as quickly as the base build (decision PBZ-014).
	var speed_factor := s.move_speed / balance.move_speed
	s.crouch_speed = balance.crouch_speed * speed_factor
	s.ground_acceleration = balance.ground_acceleration * speed_factor
	s.ground_braking = balance.ground_braking * speed_factor
	s.air_acceleration = balance.air_acceleration_at(s.level(BalanceIds.Upgrade.AIR_CONTROL))
	s.gravity = balance.gravity * s.gravity_multiplier
	s.jump_speed = balance.jump_speed_at(s.level(BalanceIds.Upgrade.JUMP_HEIGHT))
	s.jump_charges = balance.jump_charges_at(s.level(BalanceIds.Upgrade.JUMP_CHARGES))
	s.dodge_impulse = balance.dodge_impulse_at(s.level(BalanceIds.Upgrade.DODGE_DISTANCE))
	s.dodge_charges = balance.dodge_charges_at(s.level(BalanceIds.Upgrade.DODGE_CHARGES))
	s.dodge_cooldown = balance.dodge_cooldown_at(s.level(BalanceIds.Upgrade.DODGE_COOLDOWN))
	s.dodge_min_interval = balance.dodge_min_interval
	s.dodge_burst_seconds = balance.dodge_burst_seconds
	return s


func level(id: int) -> int:
	return int(levels.get(id, 0))


## Top ground speed of the current gait.
func gait_speed(crouched: bool) -> float:
	return crouch_speed if crouched else move_speed


## Extra horizontal distance one dodge can add beyond ordinary movement: the burst at full impulse,
## then the impulse braked away by the weaker of air and ground deceleration, plus a margin. The
## host's plausibility check grants it per validated dodge (WorldSync).
func dodge_extra_distance() -> float:
	var decel := maxf(1.0, minf(air_acceleration, ground_braking))
	return dodge_impulse * (dodge_burst_seconds + dodge_impulse / (2.0 * decel)) + 0.5


## Height of a standing jump without other forces (v² / 2g).
func jump_height() -> float:
	return jump_speed * jump_speed / (2.0 * gravity)


func describe() -> String:
	return "speed %.2f m/s (crouch %.2f), accel %.0f/%.0f, air %.1f, gravity %.1f (×%.2f), jump %.2f m/s ×%d, dodge %.1f m/s ×%d every %.2f s" % [
		move_speed, crouch_speed, ground_acceleration, ground_braking, air_acceleration, gravity, gravity_multiplier, jump_speed,
		jump_charges, dodge_impulse, dodge_charges, dodge_cooldown]
