class_name DevPhysicsTools
extends RefCounted
## PBZ-156 (DEV-03): the F5 menu's physics and projectile reports of this PC: text built from the
## same functions the simulation uses (MovementStats, BalanceConfig, Ballistics, Projectiles,
## DevOverlay.trace), so a report shows what the game computes, not a second copy of its rules.
## Read-only. docs/features/testing_diagnostics.md "Physics, hitbox and projectile diagnostics".

## Distances of the level-shot table (metres).
const DROP_DISTANCES: Array[float] = [10.0, 25.0, 50.0]
## Own shots listed in the projectile report, newest first.
const SHOTS_LISTED := 6


static func physics_lines(me: PlayerCharacter) -> PackedStringArray:
	var out := PackedStringArray(["Physics report · this PC · read-only"])
	if me == null:
		out.append("No player of yours in this world.")
		return out
	var b := Balance.active()
	var multiplier := me.stats.gravity_multiplier
	out.append("Engine: %s at %d ticks/s · technical speed limit %.0f m/s · arena gravity ×%s: players %.1f m/s², paintballs %.1f m/s²" % [
		str(ProjectSettings.get_setting("physics/3d/physics_engine", "?")), Engine.physics_ticks_per_second, b.max_safe_speed,
		GenSelectionStage.gravity_text(multiplier), me.stats.gravity, DevOverlay.gravity_now().length()])
	out.append("Movement (your upgrades, this arena): %s" % me.stats.describe())
	out.append("Jump %.2f m high, %d of %d charges ready · dodge %.1f m/s for %.2f s, %d of %d ready (recovery %.2f s, at most one every %.2f s)" % [
		me.stats.jump_height(), me.jump_charges_left(), me.stats.jump_charges, me.stats.dodge_impulse, me.stats.dodge_burst_seconds,
		me.dodge_charges, me.stats.dodge_charges, me.stats.dodge_cooldown, me.stats.dodge_min_interval])
	var flags := PackedStringArray()
	for pair: Array in [[me.sliding, "sliding"], [me.on_ice, "on ice"], [me.in_water, "in water"], [me.on_platform != null, "on a platform"],
			[me.riding != null, "on a player's head"], [me.crouched, "crouched"]]:
		if pair[0]:
			flags.append(pair[1])
	out.append("Now: %s · %.1f m/s horizontal, %.1f m/s vertical · crouch %.2f · bunny hop window %.2f s · portal passes %d%s" % [
		"on the floor" if me.is_on_floor() else "in the air", Vector2(me.velocity.x, me.velocity.z).length(), me.velocity.y,
		me.crouch_amount, me.bunny_hop_left, me.portal_hops, (" · " + ", ".join(flags)) if not flags.is_empty() else ""])
	var knock := Builds.level_of(me.user_id, BalanceIds.Upgrade.KNOCKBACK)
	var resist := Builds.level_of(me.user_id, BalanceIds.Upgrade.RESISTANCE)
	out.append("Knockback %d: a hit of yours changes a level-0 target's velocity by %.2f m/s · Resistance %d: a level-0 hit changes yours by %.2f m/s · limit %.0f m/s per impact" % [
		knock, b.impact_delta_v(knock, 0), resist, b.impact_delta_v(0, resist), b.max_impact_delta_v])
	if me.loadout == null:
		out.append("No marker.")
		return out
	var speed := me.loadout.launch_speed()
	var gravity := DevOverlay.gravity_now()
	out.append("Marker: %s · launch %.1f m/s, paintball %.1f mm, lifetime %.0f s · rated range %.1f m in this arena" % [me.loadout.describe(), speed,
		b.projectile_radius * 1000.0, b.projectile_lifetime, me.loadout.effective_range(multiplier)])
	var eye := me.crosshair_transform().origin.y - me.global_position.y
	out.append_array(level_shot_lines(speed, gravity, eye, b.projectile_lifetime))
	return out


## Level shots of `speed` under `gravity_v` from `eye` metres above flat ground: where they land and
## how far they have dropped at DROP_DISTANCES (closed form, Ballistics).
static func level_shot_lines(speed: float, gravity_v: Vector3, eye: float, lifetime: float) -> PackedStringArray:
	var out := PackedStringArray()
	var velocity := Ballistics.launch_velocity(Vector3.FORWARD, speed)
	if velocity == Vector3.ZERO:
		out.append("Level shot: no launch speed.")
		return out
	var land := Ballistics.time_to_drop(velocity, gravity_v, eye)
	out.append("Level shot from the eye (%.2f m above flat ground): lands %.1f m away after %.2f s" % [eye,
		Ballistics.ground_range(velocity, gravity_v, eye, lifetime), minf(land, lifetime)] if is_finite(land) else
		"Level shot from the eye (%.2f m): never comes down within its %.0f s (%.1f m flown)" % [eye, lifetime,
		Ballistics.ground_range(velocity, gravity_v, eye, lifetime)])
	var parts := PackedStringArray()
	for distance in DROP_DISTANCES:
		var t := distance / speed
		if t > lifetime:
			parts.append("%d m: beyond the lifetime" % int(distance))
			continue
		parts.append("%d m: %.2f m in %.0f ms" % [int(distance), eye - Ballistics.position_at(Vector3(0, eye, 0), velocity, gravity_v, t).y,
			t * 1000.0])
	out.append("Drop of a level shot · " + " · ".join(parts))
	return out


static func projectile_lines(me: PlayerCharacter, overlay: DevOverlay) -> PackedStringArray:
	var out := PackedStringArray(["Projectile report · this PC · read-only"])
	out.append("Paintballs: %s" % Projectiles.describe())
	var user := Session.local_user_id()
	if Session.is_host:
		var pending := PackedStringArray()
		for other: String in WorldSync.players:
			var n := Projectiles.pending_shots(other)
			if n > 0:
				pending.append("%s %d" % [Groups.display_name(other), n])
		out.append("Host: %d in the air · results waiting for an earlier shot: %s · your shots test targets %.0f ms back (lag compensation)" % [
			Projectiles.flights_in_air(), ", ".join(pending) if not pending.is_empty() else "none", Projectiles.rewind_ms(user)])
		var chain := Combat.chains.chain_of(user)
		out.append("Your accuracy chain: %s" % ("%d hits, %d headshots on %s" % [int(chain.hits), int(chain.heads),
			Groups.display_name(str(chain.target))] if str(chain.get("target", "")) != "" else "none"))
	else:
		out.append("Flights, the order of results, lag compensation and accuracy chains live on the host (this PC draws and predicts).")
	if me != null and overlay != null:
		out.append("Aim now: %s" % trace_text(overlay.aim_now()))
	var listed := 0
	var shots: Array[Dictionary] = []
	if overlay != null:
		shots = overlay.shots
	for i in range(shots.size() - 1, -1, -1):
		if listed >= SHOTS_LISTED:
			break
		listed += 1
		var shot := shots[i]
		var result := shot.result as Dictionary
		var line := "Shot #%d: %s" % [int(shot.seq), "in flight" if result.is_empty() else result_text(result, shot.origin as Vector3)]
		if not (shot.predicted as Dictionary).is_empty():
			line += " · this PC predicted %s" % trace_text(shot.predicted as Dictionary)
		out.append(line)
	if listed == 0:
		out.append("No shots of yours recorded in this world yet.")
	return out


## One traced flight (DevOverlay.trace) as text.
static func trace_text(traced: Dictionary) -> String:
	if traced.is_empty():
		return "nothing to trace"
	var kind := int(traced.kind)
	var what := ProjectileFlight.KIND_NAMES[kind] if kind >= 0 and kind < ProjectileFlight.KIND_NAMES.size() else "?"
	if str(traced.target) != "":
		what += " of %s (%s)" % [_target_name(str(traced.target)), str(traced.part)]
	return "%s at %.1f m after %.2f s" % [what, float(traced.distance), float(traced.time)]


## A host result of this PC's shot as text.
static func result_text(result: Dictionary, origin: Vector3) -> String:
	var kind := int(result.kind)
	var what := ProjectileFlight.KIND_NAMES[kind] if kind >= 0 and kind < ProjectileFlight.KIND_NAMES.size() else "?"
	if str(result.target) != "":
		what += " of %s (%s)" % [_target_name(str(result.target)), str(result.part)]
	return "%s at %.1f m (host)" % [what, origin.distance_to(result.point as Vector3)]


static func _target_name(key: String) -> String:
	return "a test target" if key.begins_with("fixture:") else Groups.display_name(key)
