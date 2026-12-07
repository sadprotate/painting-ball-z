class_name VaporCloud
extends RefCounted
## PBZ-036 (GAME.md §7, BALANCE.md §5.3, EQ-08): the CO2 vapour of one marker, the effect hook the
## presentation reads (first-person obstruction now, the 3D cloud of PBZ-136 later).
##   - Every CO2 shot emits a puff lasting `co2_puff_seconds` (0.35 s) whose weight
##     (`co2_puff_intensity`) falls linearly to zero; overlapping puffs pool and the pooled
##     intensity never exceeds `co2_cloud_max`, so rapid fire obscures the view more, up to a bound.
##   - Compressed air emits nothing (Loadout.makes_vapor()); the caller decides.
##   - Presentation only: aiming, projectiles and every authoritative value ignore it; nothing is
##     replicated (each peer feeds the clouds of the shots it knows about).
##   - Bounded: at most MAX_PUFFS live puffs (older ones are dropped first).

const MAX_PUFFS := 32

var duration := 0.35
var puff_weight := 0.3
var max_intensity := 1.0
var _times := PackedFloat64Array()


static func from_balance(balance: BalanceConfig) -> VaporCloud:
	var cloud := VaporCloud.new()
	cloud.duration = maxf(0.001, balance.co2_puff_seconds)
	cloud.puff_weight = balance.co2_puff_intensity
	cloud.max_intensity = balance.co2_cloud_max
	return cloud


## One puff at `now_sec` (any monotonic clock in seconds).
func emit(now_sec: float) -> void:
	_prune(now_sec)
	if _times.size() >= MAX_PUFFS:
		_times.remove_at(0)
	_times.append(now_sec)


## Pooled intensity at `now_sec`: 0 (clear) to max_intensity.
func intensity(now_sec: float) -> float:
	var total := 0.0
	for t: float in _times:
		var age := now_sec - t
		if age >= 0.0 and age < duration:
			total += puff_weight * (1.0 - age / duration)
	return clampf(total, 0.0, max_intensity)


func live_puffs(now_sec: float) -> int:
	_prune(now_sec)
	return _times.size()


func clear() -> void:
	_times.clear()


func _prune(now_sec: float) -> void:
	while not _times.is_empty() and now_sec - _times[0] >= duration:
		_times.remove_at(0)
