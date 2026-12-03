class_name Stamina
extends RefCounted
## Reusable stamina model (no relation to health or damage). The owning peer runs it for
## responsiveness; the host runs an identical copy per player to validate sprinting.
## Rules: sprinting drains stamina_sprint_cost/s; regeneration starts stamina_regen_delay seconds
## after the last use; reaching 0 exhausts the player, who can sprint again only once stamina is
## back to stamina_resume_threshold. Walking is never limited. Value stays within [0, max].

var max_value := 100.0
var sprint_cost := 15.0
var regen := 12.0
var regen_delay := 1.0
var resume_threshold := 25.0
var jump_cost := 0.0

var value := 100.0
var exhausted := false
var _since_use := 999.0


func _init(config: PlayerConfig = null) -> void:
	if config:
		max_value = config.stamina_max
		sprint_cost = config.stamina_sprint_cost
		regen = config.stamina_regen
		regen_delay = config.stamina_regen_delay
		resume_threshold = minf(config.stamina_resume_threshold, config.stamina_max)
		jump_cost = config.stamina_jump_cost
	value = max_value


func can_sprint() -> bool:
	return not exhausted and value > 0.0


## Advances the model. draining = sprinting while actually moving.
func tick(delta: float, draining: bool) -> void:
	if draining and can_sprint():
		_use(sprint_cost * delta)
	else:
		_since_use += delta
		if _since_use >= regen_delay:
			value = minf(max_value, value + regen * delta)
	if exhausted and value >= resume_threshold:
		exhausted = false


## Jump cost (never blocks the jump itself).
func on_jump() -> void:
	if jump_cost > 0.0:
		_use(jump_cost)


func ratio() -> float:
	return value / max_value if max_value > 0.0 else 0.0


func _use(amount: float) -> void:
	value = maxf(0.0, value - amount)
	_since_use = 0.0
	if value <= 0.0:
		exhausted = true


func to_dict() -> Dictionary:
	return {value = value, exhausted = exhausted}


func from_dict(data: Dictionary) -> void:
	value = clampf(float(data.get("value", max_value)), 0.0, max_value)
	exhausted = bool(data.get("exhausted", false))
