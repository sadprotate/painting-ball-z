extends Node
## Autoload "Acoustics": positional sound propagation shared by every positional sound
## (docs/features/audio.md "Acoustics"). Hybrid model, no physical simulation:
## - Direct path: a ray from the (slightly raised) source to the listener on the acoustic layers.
##   Every surface hit multiplies its AcousticMaterial transmission (walls block by default,
##   partitions and low walls attenuate and muffle, doors follow their synchronized state).
## - Rooms: AcousticZones (boxes) and AcousticPortals (doorways, openings, bends). Between zones,
##   sound also travels through chains of portals (precomputed per zone pair, evaluated with the
##   live door states): path length, portal gain and cutoff per bend, door transmission. Inside
##   one zone an obstructed direct path goes "around" (diffraction, muffled).
## - The louder route wins (no duplicated playback). Its result: apparent position (direction of
##   the last opening, at the path distance from the listener, so 3D panning and Godot distance
##   attenuation follow the real route), obstruction gain, low-pass cutoff, path distance.
## Consumers: Audio.play_at one-shots (muffle buckets), registered continuous sources
## (register_source: emitters, device speakers, recorder playback) and Voice (evaluate_cached).

const CUTOFF_OPEN := 20500.0
const MIN_CUTOFF := 250.0

var config: AcousticConfig
## Incremented when zones or portals change (chains rebuilt lazily).
var revision := 0
var stats := {evaluations = 0, rays = 0, cache_hits = 0, one_shots = 0, blocked_one_shots = 0, culled = 0}

var _zones: Array[AcousticZone] = []
var _portals: Array[AcousticPortal] = []
var _chains: Dictionary = {}  # "a|b" -> Array of Array[AcousticPortal]
var _chains_revision := -1
var _cache: Dictionary = {}  # key -> {msec, source, listener, result}
var _sources: Array[Dictionary] = []
var _source_cursor := 0
# diagnostics_text() rate window
var _diag_msec := 0
var _diag_evaluations := 0
var _diag_hits := 0
var _diag_rate := 0.0
var _diag_cached := 0.0
var _diag_line := ""


func _ready() -> void:
	config = AcousticConfig.load_default()


func enabled() -> bool:
	return config.enabled


# --- Registration -----------------------------------------------------------------------------

func add_zone(zone: AcousticZone) -> void:
	if not _zones.has(zone):
		_zones.append(zone)
		_changed()


func remove_zone(zone: AcousticZone) -> void:
	_zones.erase(zone)
	_changed()


func add_portal(portal: AcousticPortal) -> void:
	if not _portals.has(portal):
		_portals.append(portal)
		_changed()


func remove_portal(portal: AcousticPortal) -> void:
	_portals.erase(portal)
	_changed()


func _changed() -> void:
	revision += 1
	_cache.clear()


## Passage through a door: lerp from the open transmission to the closed material by the door's
## current obstruction (0 open .. 1 closed; animated, so transitions are smooth).
func door_passage(door: Node, open_transmission: float = 1.0) -> Dictionary:
	var closed: AcousticMaterial = door.get("acoustic_material") if door.get("acoustic_material") != null else config.door_material
	var amount := clampf(float(door.call("get_obstruction")), 0.0, 1.0)
	var t_closed := closed.transmission if closed else 0.1
	var c_closed := closed.cutoff_hz if closed else 700.0
	return {gain = lerpf(open_transmission, t_closed, amount),
		cutoff = exp(lerpf(log(CUTOFF_OPEN), log(maxf(c_closed, MIN_CUTOFF)), amount))}


# --- Queries ----------------------------------------------------------------------------------

## Listener position (the local player's head AudioListener3D, else the camera); null if none.
func listener_position() -> Variant:
	var viewport := get_viewport()
	var listener := viewport.get_audio_listener_3d()
	if listener != null and listener.is_inside_tree():
		return listener.global_position
	var camera := viewport.get_camera_3d()
	return camera.global_position if camera != null and camera.is_inside_tree() else null


func zone_at(point: Vector3) -> AcousticZone:
	var best: AcousticZone = null
	for zone in _zones:
		if is_instance_valid(zone) and zone.contains(point) and (best == null or zone.volume() < best.volume()):
			best = zone
	return best


## How a sound at `source` reaches `listener`: {position, gain (obstruction 0..1), cutoff_hz,
## distance (path length), route ("direct" | "through" | "around" | "portals:N" | "blocked")}.
## Distance rolloff is the caller's job (Godot attenuation for one-shots, voice curves for voice).
func evaluate(source: Vector3, listener: Vector3, _hearing_range: float = 0.0) -> Dictionary:
	stats.evaluations += 1
	var straight := source.distance_to(listener)
	var open := {position = source, gain = 1.0, cutoff_hz = CUTOFF_OPEN, distance = straight, route = "direct"}
	if not config.enabled or straight < 0.05:
		return open
	var through := _through(source + Vector3.UP * config.source_lift, listener)
	if through.gain >= 0.999:
		return open
	var best := {position = source, gain = through.gain, cutoff_hz = through.cutoff, distance = straight,
		route = "through" if through.gain > 0.0 else "blocked"}
	var zs := zone_at(source)
	var zl := zone_at(listener)
	if zs == zl:
		var around := clampf(zs.around_gain if zs != null and zs.around_gain >= 0.0 else config.around_gain, 0.0, 1.0)
		var around_distance := straight * config.around_distance_factor
		if _score(around, around_distance) > _score(best.gain, straight):
			best = {position = source, gain = around, cutoff_hz = config.around_cutoff_hz, distance = around_distance, route = "around"}
		return best
	for chain: Array in _chains_for(zs, zl):
		var path := _chain_path(chain, source, listener)
		if _score(path.gain, path.distance) > _score(best.gain, best.distance):
			best = path
	return best


## evaluate() with a per-key cache (continuous sources and voices): recomputed every
## config.update_interval_sec, or sooner when source or listener moved config.update_distance.
func evaluate_cached(key: Variant, source: Vector3, listener: Vector3) -> Dictionary:
	var now := Time.get_ticks_msec()
	var entry: Dictionary = _cache.get(key, {})
	if not entry.is_empty() and now - int(entry.msec) < int(config.update_interval_sec * 1000.0) \
			and (entry.source as Vector3).distance_to(source) < config.update_distance \
			and (entry.listener as Vector3).distance_to(listener) < config.update_distance:
		stats.cache_hits += 1
		var cached: Dictionary = entry.result
		return _reproject(cached, source, listener)
	var result := evaluate(source, listener)
	_cache[key] = {msec = now, source = source, listener = listener, result = result}
	if _cache.size() > 512:
		_cache.clear()
	return result


func forget(key: Variant) -> void:
	_cache.erase(key)


## One-shot shaping for Audio.play_at: {} when acoustics do not apply (no 3D listener),
## else {position, gain, cutoff_hz}. Called once per sound start.
func shape_one_shot(source: Vector3) -> Dictionary:
	if not config.enabled:
		return {}
	var listener: Variant = listener_position()
	if listener == null:
		return {}
	stats.one_shots += 1
	var result := evaluate(source, listener)
	if result.gain < 0.003:
		stats.blocked_one_shots += 1
	return result


# --- Continuous sources -----------------------------------------------------------------------

## Registers a long-lived AudioStreamPlayer3D (looping emitter, device speaker, recorder
## playback). Its world position is its source; Acoustics moves the player itself to the apparent
## position (top_level), routes it through a pooled low-pass bus that sends to its current bus,
## and smooths volume, cutoff and position. Unregisters automatically when it leaves the tree.
func register_source(player: AudioStreamPlayer3D, source_node: Node3D = null) -> void:
	for s in _sources:
		if s.player == player:
			return
	var send := String(player.bus)
	var bus := Audio.acquire_bus(send)
	var anchor := source_node if source_node != null else _make_anchor(player)
	var entry := {player = player, anchor = anchor, own_anchor = source_node == null, bus = bus, send = send,
		base_db = player.volume_db, gain = 1.0, target = 1.0, cutoff = CUTOFF_OPEN, target_cutoff = CUTOFF_OPEN,
		position = player.global_position, target_position = player.global_position, due = 0.0}
	player.bus = bus
	player.top_level = true
	player.tree_exiting.connect(unregister_source.bind(player), CONNECT_ONE_SHOT)
	_sources.append(entry)


func unregister_source(player: AudioStreamPlayer3D) -> void:
	for i in _sources.size():
		var s: Dictionary = _sources[i]
		if s.player == player:
			Audio.release_bus(s.bus)
			if is_instance_valid(player):
				player.bus = s.send
				player.volume_db = s.base_db
			if s.own_anchor and is_instance_valid(s.anchor):
				if s.anchor.is_inside_tree():
					s.anchor.queue_free()
				else:
					s.anchor.set_meta(&"released", true)  # _attach_anchor frees it
			_sources.remove_at(i)
			_cache.erase(player.get_instance_id())
			return


## Base volume of a registered source (its own volume before obstruction).
func set_source_volume(player: AudioStreamPlayer3D, volume_db: float) -> void:
	for s in _sources:
		if s.player == player:
			s.base_db = volume_db


func source_count() -> int:
	return _sources.size()


## One F3 overlay line (docs/features/testing_diagnostics.md): listener zone, geometry, active
## sources and evaluation rate since the previous call (about once a second).
func diagnostics_text() -> String:
	if not enabled():
		return "Acoustics: off (distance only)"
	var now := Time.get_ticks_msec()
	var seconds := maxf(0.001, (now - _diag_msec) / 1000.0)
	var evaluations := int(stats.evaluations) - _diag_evaluations
	var hits := int(stats.cache_hits) - _diag_hits
	if now - _diag_msec >= 1000 or _diag_line == "":
		_diag_rate = evaluations / seconds
		_diag_cached = 100.0 * hits / maxf(1.0, evaluations + hits)
		_diag_msec = now
		_diag_evaluations = int(stats.evaluations)
		_diag_hits = int(stats.cache_hits)
	var where := "the open"
	var listener: Variant = listener_position()
	if listener is Vector3:
		var zone := zone_at(listener)
		if zone != null:
			where = str(zone.zone_id) if zone.zone_id != &"" else str(zone.name)
	_diag_line = "Acoustics: listener in %s · %d zones, %d openings · %d sources · %.0f evaluations/s, %.0f%% cached · one-shots %d (%d blocked)" % [
		where, _zones.size(), _portals.size(), _sources.size(), _diag_rate, _diag_cached,
		int(stats.one_shots), int(stats.blocked_one_shots)]
	return _diag_line


func _make_anchor(player: AudioStreamPlayer3D) -> Node3D:
	# Stays where the player was placed (same parent and transform) while the player moves to the
	# apparent position.
	var anchor := Node3D.new()
	anchor.name = "%sAcousticAnchor" % player.name
	anchor.transform = player.transform
	_attach_anchor.call_deferred(player.get_parent(), anchor)  # the parent may be busy in _ready
	return anchor


## Deferred anchor insertion. A source registered and freed within one frame marks its anchor
## "released" before it was ever added: free it here instead (queue_free on the not yet added
## anchor and adding it afterwards crashed the engine at exit; found by the Task 38 load test).
func _attach_anchor(parent: Node, anchor: Node3D) -> void:
	if not is_instance_valid(anchor):
		return
	if anchor.has_meta(&"released") or not is_instance_valid(parent) or parent.is_queued_for_deletion():
		anchor.free()
		return
	parent.add_child(anchor)


func _process(delta: float) -> void:
	if _sources.is_empty():
		return
	var listener: Variant = listener_position()
	var k := 1.0 - exp(-delta / maxf(config.smoothing_sec, 0.001))
	# Staggered re-evaluation: about update_interval per source, spread over frames.
	var budget := maxi(1, ceili(_sources.size() * delta / maxf(config.update_interval_sec, 0.01)))
	for n in mini(budget, _sources.size()):
		_source_cursor = (_source_cursor + 1) % _sources.size()
		_update_target(_sources[_source_cursor], listener)
	for s in _sources:
		# Check before the typed assignment: assigning a freed object to a typed variable is a
		# script error (Batch 03 round 5; the unit run hit it with a freed anchor).
		if not is_instance_valid(s.player):
			continue
		var player: AudioStreamPlayer3D = s.player
		s.gain = lerpf(s.gain, s.target, k)
		s.cutoff = exp(lerpf(log(s.cutoff), log(s.target_cutoff), k))
		s.position = (s.position as Vector3).lerp(s.target_position, k)
		player.global_position = s.position
		player.volume_db = s.base_db + linear_to_db(s.gain) if s.gain > 0.0005 else -80.0
		Audio.set_bus_cutoff(s.bus, s.cutoff)


func _update_target(s: Dictionary, listener: Variant) -> void:
	if not is_instance_valid(s.anchor):
		return  # the source node was freed before its player: keep the last target
	var anchor: Node3D = s.anchor
	if not anchor.is_inside_tree():
		return
	var source := anchor.global_position
	if listener == null or not config.enabled:
		s.target = 1.0
		s.target_cutoff = CUTOFF_OPEN
		s.target_position = source
		return
	# Distance culling: every route is at least the straight distance long, so beyond the player's
	# own audible distance nothing can be heard: no ray, no portal search (the player keeps its
	# last apparent position and fades out).
	var player := s.player as AudioStreamPlayer3D
	if player.max_distance > 0.0 and player.attenuation_model != AudioStreamPlayer3D.ATTENUATION_DISABLED \
			and source.distance_to(listener) > player.max_distance:
		s.target = 0.0
		stats.culled += 1
		return
	var result := evaluate_cached(player.get_instance_id(), source, listener)
	s.target = result.gain
	s.target_cutoff = result.cutoff_hz
	s.target_position = result.position


# --- Internals --------------------------------------------------------------------------------

## Comparable loudness of a route (generic inverse distance; only used to pick the louder route).
static func _score(gain: float, distance: float) -> float:
	return gain / maxf(distance, 1.0)


## Multi-hit ray on the acoustic layers: product of transmissions and lowest cutoff.
func _through(from: Vector3, to: Vector3) -> Dictionary:
	var world := get_viewport().find_world_3d()
	if world == null:
		return {gain = 1.0, cutoff = CUTOFF_OPEN}
	var space := world.direct_space_state
	var query := PhysicsRayQueryParameters3D.create(from, to, config.ray_mask)
	query.collide_with_areas = false
	var exclude: Array[RID] = []
	var gain := 1.0
	var cutoff := CUTOFF_OPEN
	for i in config.max_ray_hits:
		query.exclude = exclude
		stats.rays += 1
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			break
		exclude.append(hit.rid)
		var passage := _surface_passage(hit.collider)
		gain *= passage.gain
		cutoff = minf(cutoff, passage.cutoff)
		if gain < 0.001:
			return {gain = 0.0, cutoff = cutoff}
	return {gain = gain, cutoff = cutoff}


func _surface_passage(collider: Object) -> Dictionary:
	if collider == null:
		return {gain = 1.0, cutoff = CUTOFF_OPEN}
	var node := collider as Node
	if node != null and node.get_parent() != null and node.get_parent().has_method("get_obstruction"):
		return door_passage(node.get_parent())
	var tag: Variant = node.get_meta(&"acoustic_material") if node != null and node.has_meta(&"acoustic_material") else null
	var material: AcousticMaterial = null
	if tag is AcousticMaterial:
		material = tag
	elif tag != null:
		if StringName(tag) == &"none":
			return {gain = 1.0, cutoff = CUTOFF_OPEN}
		material = config.material(StringName(tag))
	if material == null:
		material = config.material(config.default_material)
	if material == null:
		return {gain = 0.0, cutoff = CUTOFF_OPEN}
	return {gain = material.transmission, cutoff = material.cutoff_hz}


func _chain_path(chain: Array, source: Vector3, listener: Vector3) -> Dictionary:
	var gain := 1.0
	var cutoff := CUTOFF_OPEN
	var length := 0.0
	var prev := source
	for portal: AcousticPortal in chain:
		var p := portal.passage()
		gain *= float(p.gain) * config.portal_gain
		cutoff = maxf(minf(cutoff, float(p.cutoff)) * config.portal_cutoff_factor, MIN_CUTOFF)
		length += prev.distance_to(portal.global_position)
		prev = portal.global_position
	length += prev.distance_to(listener)
	var direction := (prev - listener)
	var apparent := listener + (direction.normalized() if direction.length() > 0.01 else Vector3.FORWARD) * length
	return {position = apparent, gain = gain, cutoff_hz = cutoff, distance = length, route = "portals:%d" % chain.size()}


## Keeps a cached route's apparent position consistent when source/listener moved slightly.
func _reproject(result: Dictionary, source: Vector3, listener: Vector3) -> Dictionary:
	var route := str(result.get("route", ""))
	if not route.begins_with("portals"):
		var copy := result.duplicate()
		copy.position = source
		return copy
	return result


func _zone_key(zone: AcousticZone) -> String:
	return str(zone.zone_id) if zone != null else ""


## Portal chains (each an Array of AcousticPortal) from zone a to zone b, without revisiting a
## zone, up to config.max_portals; rebuilt when zones or portals change.
func _chains_for(a: AcousticZone, b: AcousticZone) -> Array:
	if _chains_revision != revision:
		_chains.clear()
		_chains_revision = revision
	var key := "%s|%s" % [_zone_key(a), _zone_key(b)]
	if not _chains.has(key):
		var found: Array = []
		_search(_zone_key(a), _zone_key(b), [], [_zone_key(a)], found)
		_chains[key] = found
	return _chains[key]


func _search(at: String, goal: String, chain: Array, visited: Array, found: Array) -> void:
	if chain.size() >= config.max_portals:
		return
	for portal in _portals:
		if not is_instance_valid(portal):
			continue
		var next := ""
		if str(portal.zone_a) == at:
			next = str(portal.zone_b)
		elif str(portal.zone_b) == at:
			next = str(portal.zone_a)
		else:
			continue
		if next in visited:
			continue
		var extended := chain.duplicate()
		extended.append(portal)
		if next == goal:
			found.append(extended)
		else:
			_search(next, goal, extended, visited + [next], found)
