class_name RequestBudget
extends RefCounted
## Host: token buckets for client requests, one per player and operation (PBZ-118, NET-11).
## `allow(user, op, per_second, burst)`: at most `burst` requests at once, `per_second` sustained;
## false = drop the request. Used by the inherited lobby requests whose acceptance makes the host
## broadcast to every player (ready, teams and parties, votes); game requests use
## GameSystem.allow_request, world requests WorldSync._request_allowed, chat Session._chat_allowed.
## Bounded: one entry per player and operation; cleared when the session resets.

var _buckets: Dictionary = {}  # "user|op" -> [tokens: float, ticks msec]


func allow(user_id: String, op: String, per_second: float, burst: float) -> bool:
	var key := "%s|%s" % [user_id, op]
	var now := Time.get_ticks_msec()
	var bucket: Array = _buckets.get(key, [burst, now])
	var tokens := minf(burst, float(bucket[0]) + float(now - int(bucket[1])) * 0.001 * per_second)
	if tokens < 1.0:
		_buckets[key] = [tokens, now]
		return false
	_buckets[key] = [tokens - 1.0, now]
	return true


func clear() -> void:
	_buckets.clear()
