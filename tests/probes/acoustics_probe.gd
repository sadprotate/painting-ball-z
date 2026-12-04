## Headless checks of acoustic propagation on the generated test map (Batch 03 Tasks 14–18):
##   godot --headless --fixed-fps 60 --path . res://tests/probes/acoustics_probe.tscn -- --profile=dev7 --provider=none
## Open space, solid walls, closed/open doors (direct and through an opening), the L-corridor
## bend, sound around an obstacle in the open, low walls, transparent props, a wall with no
## opening, one-shot shaping (blocked sounds are not played), the registered emitter, smooth door
## transitions, and the evaluation cost. Exit 0 = all checks passed.
extends Node3D

const HEAD := 1.6

var map: MatchWorld
var _failures := PackedStringArray()
var _camera: Camera3D


func _ready() -> void:
	map = (load("res://world/test_map/test_map.tscn") as PackedScene).instantiate() as MatchWorld
	add_child(map)
	_camera = Camera3D.new()
	add_child(_camera)
	_camera.current = true
	await _frames(10)
	await _run()
	print("ACOUSTICS_PROBE %d failures %s" % [_failures.size(), str(_failures)])
	map.queue_free()
	Audio.stop_all()
	await get_tree().process_frame
	await get_tree().process_frame
	get_tree().quit(0 if _failures.is_empty() else 1)


func _run() -> void:
	var r := Acoustics.evaluate(Vector3(5, HEAD, 0), Vector3(0, HEAD, 0))
	_check(r.route == "direct" and is_equal_approx(r.gain, 1.0), "open space: direct", r)

	# Hum room north door (closed): straight through the door panel vs. open door.
	var door := _door("HumRoomNorthDoor")
	var inside := Vector3(-8, HEAD, 24)
	var front := Vector3(-8, HEAD, 17)
	r = Acoustics.evaluate(inside, front)
	_check(r.gain > 0.05 and r.gain <= 0.12 and r.cutoff_hz <= 800.0, "closed door: strongly muffled (%.2f, %d Hz)" % [r.gain, r.cutoff_hz], r)
	var west := Vector3(-14, HEAD, 24)
	r = Acoustics.evaluate(inside, west)
	_check(str(r.route).begins_with("portals") and r.gain <= 0.1 and r.distance > inside.distance_to(west) * 1.5,
		"solid wall: no direct path; only the long route through the closed door", r)
	await _set_door(door, true)
	r = Acoustics.evaluate(inside, front)
	_check(r.route == "direct" and r.gain > 0.99 and r.cutoff_hz > 20000.0, "open door: clear direct path", r)
	r = Acoustics.evaluate(inside, west)
	_check(r.route == "portals:1" and r.gain > 0.7 and r.gain < 0.9 and absf(r.distance - 11.21) < 0.2,
		"open door: sound reaches around the building corner through the doorway", r)
	var apparent_dir: Vector3 = ((r.position as Vector3) - west).normalized()
	var doorway_dir := (Vector3(-8, 1.2, 20) - west).normalized()
	_check(apparent_dir.dot(doorway_dir) > 0.99, "indirect sound comes from the doorway direction", r)
	await _set_door(door, false)

	# L corridor: around the bend (no line of sight), longer than the straight line.
	var north_leg := Vector3(9, HEAD, 24)
	var west_leg := Vector3(0, HEAD, 33)
	r = Acoustics.evaluate(north_leg, west_leg)
	_check(r.route == "portals:1" and absf(r.gain - Acoustics.config.portal_gain) < 0.01 and r.distance > north_leg.distance_to(west_leg) * 1.2,
		"L corridor: propagates around the bend, weaker by path length", r)

	# Free-standing plaza wall in the open: sound goes around (muffled), not through.
	r = Acoustics.evaluate(Vector3(3, HEAD, -26), Vector3(3, HEAD, -21))
	_check(r.route == "around" and is_equal_approx(r.gain, Acoustics.config.around_gain) and r.cutoff_hz < 2000.0,
		"obstacle in the open: around (muffled)", r)

	# Low arena wall (1.2 m) between a footstep and a listener: attenuated, not blocked.
	r = Acoustics.evaluate(Vector3(8, 0.05, -16), Vector3(8, HEAD, -11))
	_check(r.route == "through" and absf(r.gain - 0.55) < 0.01, "low wall: attenuates footsteps", r)
	# Transparent pillar inside the hall.
	r = Acoustics.evaluate(Vector3(-26, HEAD, -6), Vector3(-26, HEAD, -2))
	_check(r.route == "direct", "pillar (acoustic_material none): direct", r)

	# A wall between two zones with no portal blocks completely.
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	(shape.shape as BoxShape3D).size = Vector3(0.3, 4, 10)
	wall.add_child(shape)
	wall.position = Vector3(40, 2, 40)
	add_child(wall)
	var za := _zone(&"probe_a", Vector3(38, 2, 40))
	var zb := _zone(&"probe_b", Vector3(42, 2, 40))
	await _frames(2)
	r = Acoustics.evaluate(Vector3(38, HEAD, 40), Vector3(42, HEAD, 40))
	_check(r.route == "blocked" and r.gain == 0.0, "wall without any opening: blocked", r)
	wall.queue_free()
	za.queue_free()
	zb.queue_free()
	await _frames(2)

	# One-shots: a blocked sound is not played; a muffled one plays on a low-pass bucket bus.
	_camera.global_position = Vector3(38, HEAD, 40)
	var hall_zone_listener := Vector3(-20, HEAD, 0)
	_camera.global_position = hall_zone_listener
	await _frames(1)
	var before: int = Acoustics.stats.one_shots
	Audio.play_at(&"door_open", Vector3(-8, 1.0, 24))  # hum room, two closed doors and far away
	var shaped := Acoustics.shape_one_shot(Vector3(-8, 1.0, 24))
	_check(Acoustics.stats.one_shots > before and shaped.gain < 0.05, "one-shot shaped by acoustics (%.3f)" % shaped.gain, shaped)
	_camera.global_position = front
	await _frames(1)
	Audio.play_at(&"door_close", inside)
	var muffled := Audio.muffle_bus("Effects", 700.0)
	_check(muffled.begins_with("Effects_LP") and AudioServer.get_bus_index(muffled) != -1 \
		and AudioServer.get_bus_send(AudioServer.get_bus_index(muffled)) == &"Effects", "muffle bucket bus %s sends to Effects" % muffled, {})

	# Registered emitter (hum room): quieter and muffled outside the closed room.
	var emitter := map.find_child("TestEmitter", true, false) as SoundEmitter
	_camera.global_position = Vector3(-8, HEAD, 22)  # inside the room
	await _wait(0.8)
	var inside_db := emitter.volume_db
	_camera.global_position = west
	await _wait(0.8)
	var outside_db := emitter.volume_db
	_check(Acoustics.source_count() >= 1 and emitter.playing and inside_db - outside_db > 15.0,
		"emitter obstructed by the closed room (%.1f dB inside, %.1f dB outside)" % [inside_db, outside_db], {})
	var bus_index := AudioServer.get_bus_index(emitter.bus)
	_check(bus_index != -1 and AudioServer.get_bus_send(bus_index) == &"Ambience", "emitter bus %s sends to Ambience" % emitter.bus, {})

	# Smooth door transition: the passage gain changes in small steps while the door opens.
	var portal := _portal("HumRoomPortal")
	var last: float = portal.passage().gain
	var max_step := 0.0
	door.apply_state({open = true})
	for i in 50:
		await get_tree().physics_frame
		var g: float = portal.passage().gain
		max_step = maxf(max_step, absf(g - last))
		last = g
	_check(last > 0.99 and max_step < 0.2, "door opening changes acoustics gradually (largest step %.3f)" % max_step, {})
	await _set_door(door, false)

	# Cost: average evaluation time over varied routes.
	var points := [Vector3(5, HEAD, 0), inside, west, north_leg, west_leg, Vector3(3, HEAD, -26), Vector3(-26, HEAD, -6)]
	var start := Time.get_ticks_usec()
	var n := 0
	for i in 200:
		for p: Vector3 in points:
			Acoustics.evaluate(p, Vector3(0, HEAD, 10))
			n += 1
	var per := float(Time.get_ticks_usec() - start) / n
	print("Acoustics.evaluate: %.1f us per call (%d calls)" % [per, n])
	_check(per < 500.0, "evaluation cost %.1f us" % per, {})

	# Load (Task 38): 16 more continuous sources (about seven talkers with device routes plus
	# emitters) spread over the map, registered and freed within one frame (regression: that used
	# to crash the engine at exit); per-frame cost of the staggered update with a walking listener,
	# and sources beyond their audible distance are culled without a ray.
	var base_sources := Acoustics.source_count()
	var extra: Array[AudioStreamPlayer3D] = []
	for i in 16:
		var p3 := AudioStreamPlayer3D.new()
		Audio.apply_profile(p3, &"ambience")
		p3.position = Vector3(-30.0 + i * 4.0, HEAD, -20.0 + (i % 4) * 14.0)
		map.add_child(p3)
		Acoustics.register_source(p3)
		extra.append(p3)
	_camera.global_position = Vector3(0, HEAD, 10)
	var rays_before: int = Acoustics.stats.rays
	var culled_before: int = Acoustics.stats.culled
	var frames := 600
	start = Time.get_ticks_usec()
	for i in frames:
		_camera.global_position = Vector3(-20.0 + i * 0.1, HEAD, 10.0)  # walking 6 m/s: caches expire
		Acoustics._process(1.0 / 60.0)
	var frame_us := float(Time.get_ticks_usec() - start) / frames
	var culled: int = Acoustics.stats.culled - culled_before
	print("Acoustics._process with %d sources: %.1f us per frame, %d rays, %d culled in %d frames" % [
		Acoustics.source_count(), frame_us, Acoustics.stats.rays - rays_before, culled, frames])
	_check(frame_us < 1000.0 and culled > 0, "%d continuous sources: %.0f us per frame, far sources culled" % [Acoustics.source_count(), frame_us], {})
	for p3 in extra:
		p3.queue_free()
	await get_tree().process_frame
	_check(Acoustics.source_count() == base_sources, "extra sources unregistered when freed", {count = Acoustics.source_count()})


func _door(door_name: String) -> Node:
	return map.find_child(door_name, true, false)


func _portal(portal_name: String) -> AcousticPortal:
	return map.find_child(portal_name, true, false) as AcousticPortal


func _zone(id: StringName, at: Vector3) -> AcousticZone:
	var zone := AcousticZone.new()
	zone.zone_id = id
	zone.size = Vector3(3.8, 4, 10)
	zone.position = at
	add_child(zone)
	return zone


func _set_door(door: Node, open: bool) -> void:
	door.apply_state({open = open})
	await _wait(0.9)


func _check(condition: bool, label: String, detail: Dictionary) -> void:
	print("%s %s%s" % ["PASS" if condition else "FAIL", label, "" if condition else "  %s" % str(detail)])
	if not condition:
		_failures.append(label)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout
