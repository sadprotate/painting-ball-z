## PBZ-101 (GEN-10): headless physics checks of player portal traversal with a scripted local
## character on generated arenas (portals forced on), no session:
##   godot --headless --fixed-fps 60 --path . res://tests/probes/portal_probe.tscn -- --profile=dev7 --provider=none
## For arenas at gravity ×1, ×0.5 and ×2.5 (a ring among them when one is found), through the first
## portal of the arena:
##   - walk: walking into the opening passes it once: the character stands in front of the exit at
##     the same height over its sill, keeps its speed, moves and faces out of the exit, and walks on
##     without passing again;
##   - jump and dodge: a jump and a dodge through it keep the speed, a jump its vertical motion;
##   - host: every state of the walk, the jump and the dodge, sampled at the send rate and encoded,
##     passes the host's validation (WorldSync._validate: the portal counter explained by a chain
##     of portals), and a forged counter or a forged jump across the arena is refused;
##   - speed: at 60 m/s the body passes without touching the back of the pocket (its speed kept);
##   - one-sided: walking into the back of the frame passes nothing.
## Exit 0 = all checks passed.
extends Node3D

const SEARCH_SEEDS := 60
## Simulated send interval (physics frames per state: 20 Hz at 60 Hz).
const STATE_FRAMES := 3
const FRAME_MS := 1000.0 / 60.0

var arena: GeneratedArena
var player: PlayerCharacter
var _failures := PackedStringArray()
var _checks := 0
var _rings := 0
## States sampled for the host check: [time ms, encoded state].
var _states: Array = []
var _frame := 0


func _ready() -> void:
	player = (load("res://game/player/player.tscn") as PackedScene).instantiate() as PlayerCharacter
	player.setup("portal-probe", true, PlayerConfig.load_default())
	player.input.scripted = true
	var first := true
	# [family, gravity, ring share]: the first arena with every group a ring.
	for case: Array in [["open", 1.0, 1.0], ["islands", 0.5, 0.0], ["city", 2.5, 0.0]]:
		var m: float = case[1]
		var result := _generate(case[0], m, case[2])
		if result == null:
			for other: String in ["city", "donut", "islands", "open", "temple"]:
				result = _generate(other, m, case[2])
				if result != null:
					break
		if result == null:
			_check(false, "an arena with portals at gravity ×%s" % GenSelectionStage.gravity_text(m), "none in %d seeds" % SEARCH_SEEDS)
			continue
		await _enter(result)
		if first:
			add_child(player)
			first = false
		player.refresh_movement_stats({}, m)
		await _frames(3)
		await _run(GenSelectionStage.gravity_text(m))
		arena.queue_free()
		await _frames(2)
	_check(_rings > 0, "a ring of portals among the arenas tested", "%d rings" % _rings)
	print("PORTAL_PROBE %d checks, %d failures %s" % [_checks, _failures.size(), str(_failures)])
	player.queue_free()
	await Audio.shutdown()
	get_tree().quit(0 if _failures.is_empty() else 1)


func _run(gravity: String) -> void:
	var net := arena.portal_network()
	var entry := 0
	for i in net.size():
		if PortalKit.groups(net.records).any(func(g: PackedInt32Array) -> bool: return g.size() == 3 and i in g):
			entry = i  # prefer a ring member: its exit is the next of three
			break
	var e: Dictionary = net.records[entry]
	var x: Dictionary = net.records[net.exits[entry]]
	var ring := PortalKit.groups(net.records).any(func(g: PackedInt32Array) -> bool: return g.size() == 3 and entry in g)
	_rings += 1 if ring else 0
	var label := "×%s %s → %s%s" % [gravity, str(e["id"]), str(x["id"]), " (ring)" if ring else ""]
	var ef := net.frames[entry]
	var xf := net.frames[net.exits[entry]]
	# Walk.
	var walk := await _through(ef, 2.5, "")
	var after: Dictionary = walk.get("after", {})
	var local: Vector3 = xf.affine_inverse() * (after.get("pos", Vector3.INF) as Vector3)
	var out_dir := xf.basis.z
	var speed_before := Vector2((walk.get("before_vel", Vector3.ZERO) as Vector3).x, (walk.get("before_vel", Vector3.ZERO) as Vector3).z).length()
	var vel_after: Vector3 = after.get("vel", Vector3.ZERO)
	var facing := -player.global_basis.z
	_check(int(walk.get("hops", 0)) == 1 and local.z >= -0.01 and local.z < 1.5 and absf(local.x) <= 0.8 and absf(local.y) < 0.1,
		"%s: walking into the opening passes it once, in front of the exit at the sill's height" % label,
		"%d hops, at %s in the exit's frame" % [int(walk.get("hops", 0)), str(local)])
	_check(absf(Vector2(vel_after.x, vel_after.z).length() - speed_before) < 0.3 and vel_after.normalized().dot(out_dir) > 0.98 and facing.dot(out_dir) > 0.999,
		"%s: the walk keeps its speed and moves and faces out of the exit" % label,
		"speed %.2f → %.2f m/s, motion·out %.3f, facing·out %.4f" % [speed_before, Vector2(vel_after.x, vel_after.z).length(),
			vel_after.normalized().dot(out_dir), facing.dot(out_dir)])
	var walked_on := xf.affine_inverse() * player.global_position
	_check(int(walk.get("hops_later", 0)) == 1 and walked_on.z > local.z + 1.0,
		"%s: it walks on out of the exit without passing again" % label, "%d hops, %.2f m in front of the exit" % [int(walk.get("hops_later", 0)), walked_on.z])
	_host_check(label + ": walk", walk.get("states", []))
	# Jump.
	var jump := await _through(ef, 4.0, "jump")
	var jb: Vector3 = jump.get("before_vel", Vector3.ZERO)
	var ja: Vector3 = (jump.get("after", {}) as Dictionary).get("vel", Vector3.ZERO)
	_check(int(jump.get("hops", 0)) == 1 and not bool(jump.get("grounded_at", true)) and absf(Vector2(ja.x, ja.z).length() - Vector2(jb.x, jb.z).length()) < 0.3
		and absf(ja.y - (jb.y - player.stats.gravity / 60.0)) < 0.3,
		"%s: a jump through it keeps its speed and its vertical motion" % label,
		"%d hops, airborne %s, velocity %s → %s" % [int(jump.get("hops", 0)), not bool(jump.get("grounded_at", true)), str(jb), str(ja)])
	_host_check(label + ": jump", jump.get("states", []))
	# Dodge.
	var dodge := await _through(ef, 3.0, "dodge")
	var db: Vector3 = dodge.get("before_vel", Vector3.ZERO)
	var da: Vector3 = (dodge.get("after", {}) as Dictionary).get("vel", Vector3.ZERO)
	_check(int(dodge.get("hops", 0)) == 1 and Vector2(db.x, db.z).length() > player.stats.move_speed + 1.0 and absf(Vector2(da.x, da.z).length() - Vector2(db.x, db.z).length()) < 0.5,
		"%s: a dodge through it keeps the dodge's speed" % label,
		"%d hops, horizontal speed %.2f → %.2f m/s" % [int(dodge.get("hops", 0)), Vector2(db.x, db.z).length(), Vector2(da.x, da.z).length()])
	_host_check(label + ": dodge", dodge.get("states", []))
	_forgery_check(label, walk.get("states", []))
	# Speed: 60 m/s straight into the opening, slightly upward so the ground never brakes it.
	var fast := await _through(ef, 8.0, "fast")
	var fb: Vector3 = fast.get("before_vel", Vector3.ZERO)
	var fa: Vector3 = (fast.get("after", {}) as Dictionary).get("vel", Vector3.ZERO)
	_check(int(fast.get("hops", 0)) == 1 and fb.length() > 50.0 and fa.length() > fb.length() - 1.0 and fa.normalized().dot(out_dir) > 0.98,
		"%s: at %.0f m/s the body passes without touching the back of the pocket" % [label, fb.length()],
		"%d hops, speed %.2f → %.2f m/s, motion·out %.3f" % [int(fast.get("hops", 0)), fb.length(), fa.length(), fa.normalized().dot(out_dir)])
	# One-sided: from behind the frame.
	var back := PortalKit.POCKET + PortalKit.SLAB + 1.2
	var start := ef * Vector3(0.0, 0.05, -back)
	player.teleport(start, float(e["yaw"]) + PI)
	await _frames(3)
	var hops0 := player.portal_hops
	player.input.move = Vector2(0, 1)
	await _frames(90)
	player.input.move = Vector2.ZERO
	var behind := ef.affine_inverse() * player.global_position
	_check(player.portal_hops == hops0 and behind.z < -(PortalKit.POCKET + PortalKit.SLAB) - 0.25,
		"%s: walking into the back of the frame passes nothing" % label, "%d hops, stopped at %.2f m behind the opening" % [player.portal_hops - hops0, -behind.z])


## Places the character `distance` in front of the opening of the portal with frame `f`, facing it,
## and moves it in: "" walks, "jump" walks and jumps about 0.12 s before the opening (its feet
## then about a metre up, under the lintel), "dodge" walks and dodges forward 0.1 s before it (within
## the dodge's burst), "fast" launches it at 59 m/s. Returns the counts of hops (at the traversal and 30 frames
## later), the velocity in the frame before it and the state after it, whether it stood on the
## ground then, and the encoded states sampled every STATE_FRAMES frames.
func _through(f: Transform3D, distance: float, how: String) -> Dictionary:
	player.teleport(f * Vector3(0.0, 0.05, distance), f.basis.get_euler().y)
	for k in 20:
		await get_tree().physics_frame
		if player.grounded:
			break
	var hops0 := player.portal_hops
	_states = []
	_frame = 0
	_sample()
	if how == "fast":
		player.apply_impulse(-f.basis.z * 59.0 + Vector3.UP * 4.0)
	else:
		player.input.move = Vector2(0, 1)
	var before := player.velocity
	var out := {}
	var pressed := false
	for k in 240:
		var z := (f.affine_inverse() * player.global_position).z
		if how == "jump" and not pressed and z < player.stats.move_speed * 0.11:
			player.input.press("jump")
			pressed = true
		elif how == "dodge" and not pressed and z < 1.6:
			player.input.press("dodge")
			pressed = true
		before = player.velocity
		await get_tree().physics_frame
		_frame += 1
		if _frame % STATE_FRAMES == 0:
			_sample()
		if player.portal_hops != hops0:
			out = {hops = player.portal_hops - hops0, before_vel = before, grounded_at = player.grounded,
				after = {vel = player.velocity, pos = player.global_position}}
			break
	if out.is_empty():
		player.input.move = Vector2.ZERO
		return {hops = 0, states = _states}
	if how == "fast":
		player.input.move = Vector2(0, 1)
	for k in 30:
		await get_tree().physics_frame
		_frame += 1
		if _frame % STATE_FRAMES == 0:
			_sample()
	player.input.move = Vector2.ZERO
	out.hops_later = player.portal_hops - hops0
	out.states = _states
	return out


func _sample() -> void:
	var s := WorldSync._local_state(player)
	s.t = roundi(_frame * FRAME_MS)
	_states.append(PlayerStateCodec.encode(s))


## Runs `states` through the host's validation as if they arrived at the send rate: every one must
## be accepted.
func _host_check(label: String, states: Array) -> void:
	var refused := _validate_all(states)
	_check(states.size() >= 4 and refused.is_empty(), "%s: the host accepts every state (%d)" % [label, states.size()], ", ".join(refused))


## The host's verdicts on `states` in order (WorldSync._validate with a fresh record, the host clock
## advanced by each state's own interval): the refusals.
func _validate_all(states: Array) -> PackedStringArray:
	var refused := PackedStringArray()
	if states.is_empty():
		return refused
	var first := PlayerStateCodec.decode(states[0])
	var rec := WorldSync._new_record(player)
	rec.pos = first.pos
	for bytes: PackedByteArray in states:
		var s := PlayerStateCodec.decode(bytes)
		if rec.has_seq:
			rec.rt = Time.get_ticks_msec() - (int(s.t) - int(rec.t))
			rec.credit = 0.0
		var problem := WorldSync._validate(rec, s, player.stats, "")
		if problem != "":
			refused.append("t %d: %s" % [int(s.t), problem])
			continue
		rec.has_seq = true
		rec.seq = s.seq
		rec.t = s.t
		rec.pos = s.pos
	return refused


## Forged states: the walk's states with the portal counter advanced at the traversal removed (a
## jump across the arena claimed without a portal), and with an extra portal claimed on an ordinary
## step: the host refuses both.
func _forgery_check(label: String, states: Array) -> void:
	var hidden: Array = []
	var extra: Array = []
	var base := -1
	for k in states.size():
		var s := PlayerStateCodec.decode(states[k])
		if base < 0:
			base = int(s.hop)
		var plain := s.duplicate()
		plain.hop = base
		hidden.append(PlayerStateCodec.encode(plain))
		var more := s.duplicate()
		if k == 1:
			more.hop = (int(s.hop) + 1) & 0xFF
		extra.append(PlayerStateCodec.encode(more))
	var refused_hidden := _validate_all(hidden)
	var refused_extra := _validate_all(extra)
	_check(not refused_hidden.is_empty() and not refused_extra.is_empty(),
		"%s: the host refuses a jump across the arena without the portal counter and a portal claimed on an ordinary step" % label,
		"refused: %s / %s" % [", ".join(refused_hidden), ", ".join(refused_extra)])


## Builds `result` as the probe's arena (before the character in the tree order).
func _enter(result: GenResult) -> void:
	arena = (load(GeneratedArena.SCENE) as PackedScene).instantiate() as GeneratedArena
	var why := arena.setup(result.descriptor, result.definition, result.summary())
	_check(why == "", "the arena builds", why)
	add_child(arena)
	move_child(arena, 0)
	await _frames(2)
	print("  arena %s (%s, gravity ×%s): %d portals in %d groups" % [GenDescriptor.seed_text(result.descriptor.seed_value),
		str((result.definition["topology"] as Dictionary).get("family", "?")), GenSelectionStage.gravity_text(float(result.definition["gravity"])),
		arena.portal_network().size(), PortalKit.groups(arena.portal_network().records).size()])


## The first arena of `family` (4 players, gravity × `gravity`) with portals, portals forced on with
## `ring_share`.
func _generate(family: String, gravity: float, ring_share: float) -> GenResult:
	var cfg := Balance.active()
	var saved := {topology_weights = cfg.topology_weights, gravity_weights = cfg.gravity_weights, portal_chance = cfg.portal_chance,
		portal_ring_share = cfg.portal_ring_share}
	cfg.portal_chance = 1.0
	cfg.portal_ring_share = ring_share
	cfg.topology_weights = _one_hot(GenTopologyStage.FAMILY_IDS.size(), GenTopologyStage.FAMILY_IDS.find(family))
	cfg.gravity_weights = _one_hot(cfg.gravity_multipliers.size(), cfg.gravity_multipliers.find(gravity))
	var found: GenResult = null
	for s in SEARCH_SEEDS:
		var result := ArenaGenerator.standard().generate(GenDescriptor.create(9800 + s, 4))
		if result.ok() and not FeatureKit.of_kind(result.definition["features"], "portal").is_empty():
			found = result
			break
	for key: String in saved:
		cfg.set(key, saved[key])
	return found


static func _one_hot(n: int, index: int) -> PackedFloat64Array:
	var weights := PackedFloat64Array()
	weights.resize(n)
	weights.fill(0.0)
	weights[index] = 1.0
	return weights


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func _check(ok: bool, what: String, detail: String) -> void:
	_checks += 1
	print("  %s %s: %s" % ["ok" if ok else "FAILED", what, detail])
	if not ok:
		_failures.append("%s: %s" % [what, detail])
		push_error("PORTAL_PROBE CHECK FAILED: %s: %s" % [what, detail])
