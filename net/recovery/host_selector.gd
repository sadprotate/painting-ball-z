class_name HostSelector
extends RefCounted
## Host candidate eligibility and deterministic successor selection (docs/features/recovery.md
## "Host selection"). Pure functions over roster dictionaries, so every peer computes the same
## answer from the same roster and the rules are unit-tested.
##
## Eligible: in the roster, connected (not away/reserved), not excluded, synchronized (loaded,
## except in the lobby where nobody has a world), not the departing host. Everyone in a session
## passed the protocol check of the handshake, so protocol compatibility is implied.
## Ranking: when every candidate has a latency measurement to every other remaining player, the
## lowest average wins; otherwise (the normal case in MFT's star topology, where only host↔client
## round trips exist) the documented fallback is join order (roster "order", lowest first), then
## user ID. The fallback never uses latency to the departing host.


## Roster entries that may become host. exclude: user IDs that cannot (departing host, excluded).
static func candidates(roster: Dictionary, exclude: Array = [], require_loaded: bool = false) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for entry: Dictionary in roster.values():
		if exclude.has(str(entry.get("user_id", ""))):
			continue
		if bool(entry.get("away", false)) or str(entry.get("user_id", "")) == "":
			continue
		if require_loaded and not bool(entry.get("loaded", false)):
			continue
		out.append(entry)
	return out


## Candidates best first. latency: user_id -> {other_user_id: round-trip ms} (optional).
static func rank(cands: Array[Dictionary], latency: Dictionary = {}) -> Array[String]:
	var ids: Array[String] = []
	for entry in cands:
		ids.append(str(entry.user_id))
	var averages := average_latencies(ids, latency)
	var by_order := {}
	for entry in cands:
		by_order[str(entry.user_id)] = int(entry.get("order", 0))
	ids.sort_custom(func(a: String, b: String) -> bool:
		if not averages.is_empty() and not is_equal_approx(float(averages[a]), float(averages[b])):
			return float(averages[a]) < float(averages[b])
		if int(by_order[a]) != int(by_order[b]):
			return int(by_order[a]) < int(by_order[b])
		return a < b)
	return ids


static func select(cands: Array[Dictionary], latency: Dictionary = {}) -> String:
	var ranked := rank(cands, latency)
	return ranked[0] if not ranked.is_empty() else ""


## Average measured latency of each candidate to the other candidates, or {} when any pair is
## unmeasured (then the fallback applies to everyone: never mix measured and unmeasured players).
static func average_latencies(ids: Array[String], latency: Dictionary) -> Dictionary:
	if ids.size() < 2 or latency.is_empty():
		return {}
	var out := {}
	for a in ids:
		var row: Variant = latency.get(a)
		if not row is Dictionary:
			return {}
		var total := 0.0
		for b in ids:
			if a == b:
				continue
			var value: Variant = (row as Dictionary).get(b)
			if value == null or float(value) < 0.0:
				return {}
			total += float(value)
		out[a] = total / float(ids.size() - 1)
	return out


## Human-readable reason for the choice (F3 and log).
static func explain(cands: Array[Dictionary], latency: Dictionary = {}) -> String:
	var ids: Array[String] = []
	for entry in cands:
		ids.append(str(entry.user_id))
	if ids.is_empty():
		return "no eligible candidate"
	if ids.size() == 1:
		return "only eligible candidate"
	return "lowest average latency" if not average_latencies(ids, latency).is_empty() else "join order (latency between players not measured)"
