class_name FallAttribution
extends RefCounted
## PBZ-049 (GAME.md §4.4, BALANCE.md §7.1, CMB-15 to CMB-17; combat.md "Environmental
## attribution"), host: the last opposing player whose impact pushed each victim during its current
## life, for crediting an environmental death (falling out of the arena, lethal hazards later).
## No short timeout: a fall of any length keeps it. It is replaced only by a later enemy impact and
## cleared when the victim dies or leaves, when the relationship becomes friendly (team change), or
## once the victim has stood continuously on stable, non-hazard ground for `clear_ms`.
## Pure bookkeeping on host milliseconds, so it is tested without a match.

var clear_ms := 3000.0
## victim -> {attacker, life, at (host ms of the impact), stable_since (host ms, -1 = not on stable ground)}
var _last: Dictionary = {}


func _init(clear_seconds := 3.0) -> void:
	clear_ms = maxf(0.0, clear_seconds) * 1000.0


## An enemy impact of `attacker` pushed life `life` of `victim` at host time `now`: it becomes the
## victim's attribution, and the stable-ground time starts again.
func hit(victim: String, attacker: String, life: int, now: float) -> void:
	_last[victim] = {attacker = attacker, life = life, at = now, stable_since = -1.0}


## Host, every physics frame for each attributed victim: whether it stands on stable, non-hazard
## ground at host time `now`. Returns true when this clears its attribution (continuously stable for
## clear_ms); any other frame restarts the stable time.
func ground(victim: String, stable: bool, now: float) -> bool:
	var entry: Dictionary = _last.get(victim, {})
	if entry.is_empty():
		return false
	if not stable:
		entry.stable_since = -1.0
		return false
	if float(entry.stable_since) < 0.0:
		entry.stable_since = now
	if now - float(entry.stable_since) >= clear_ms:
		_last.erase(victim)
		return true
	return false


## The attacker credited for a death of life `life` of `victim` ("" when none or another life).
func attacker_of(victim: String, life: int) -> String:
	var entry: Dictionary = _last.get(victim, {})
	return str(entry.attacker) if not entry.is_empty() and int(entry.life) == life else ""


func entry_of(victim: String) -> Dictionary:
	return _last.get(victim, {}).duplicate()


## Clears the victim's attribution (its death, departure or technical recovery).
func forget(victim: String) -> bool:
	return _last.erase(victim)


## Clears every attribution for which `rule.call(victim, attacker)` is true (a team change that made
## an attacker its victim's teammate); returns how many.
func forget_where(rule: Callable) -> int:
	var gone := 0
	for victim: String in _last.keys():
		if bool(rule.call(victim, str(_last[victim].attacker))):
			_last.erase(victim)
			gone += 1
	return gone


func victims() -> Array:
	return _last.keys()


func size() -> int:
	return _last.size()


func clear() -> void:
	_last.clear()
