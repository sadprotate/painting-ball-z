extends Node
## Autoload "GameNoise": gameplay noise events (docs/features/audio.md "Gameplay noise").
## Infrastructure for future listeners (hearing, detection) — MFT ships no consumer and no AI.
## Events are created on the host only (authoritative, one per action, never duplicated by
## clients) and are independent of audio volume, mute and occlusion.
##
## Event dictionary: position (Vector3), source_id (user_id or object net_id), category
## (&"footstep", &"landing", &"impact", &"interaction", ...), intensity (0..1 loudness), radius (m),
## time_ms (host clock), surface (surface id or &"").

signal noise_emitted(event: Dictionary)

const RECENT_MAX := 32

var config: NoiseConfig
## Last events, newest last (diagnostics and tests).
var recent: Array[Dictionary] = []


func _ready() -> void:
	config = NoiseConfig.load_default()


func emit_noise(position: Vector3, source_id: String, category: StringName, intensity: float,
		surface: StringName = &"", surface_multiplier: float = 1.0) -> void:
	if not Session.is_host or Session.state != Session.State.ACTIVE or not position.is_finite():
		return
	var loudness := clampf(intensity * surface_multiplier, 0.0, 2.0)
	var event := {
		position = position, source_id = source_id, category = category, intensity = loudness,
		radius = loudness * config.full_radius, time_ms = Time.get_ticks_msec(), surface = surface,
	}
	recent.append(event)
	if recent.size() > RECENT_MAX:
		recent.remove_at(0)
	noise_emitted.emit(event)


## Event with an explicit radius (voice: the speaking-intensity hearing range) and extra keys
## (e.g. channel, device). Same host-only rules as emit_noise().
func emit_event(position: Vector3, source_id: String, category: StringName, intensity: float,
		radius: float, extra: Dictionary = {}) -> void:
	if not Session.is_host or Session.state != Session.State.ACTIVE or not position.is_finite():
		return
	var event := {
		position = position, source_id = source_id, category = category, intensity = clampf(intensity, 0.0, 2.0),
		radius = maxf(radius, 0.0), time_ms = Time.get_ticks_msec(), surface = &"",
	}
	event.merge(extra)
	recent.append(event)
	if recent.size() > RECENT_MAX:
		recent.remove_at(0)
	noise_emitted.emit(event)


## Events whose radius reaches a point (helper for future listeners).
func audible_at(point: Vector3, since_ms: int = 0) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for event in recent:
		if int(event.time_ms) >= since_ms and (event.position as Vector3).distance_to(point) <= float(event.radius):
			result.append(event)
	return result
