class_name AccuracyChains
extends RefCounted
## PBZ-041 (GAME.md §4.2, BALANCE.md §7, CMB-01, combat.md "Accuracy chains"), host: every
## attacker's consecutive-hit chain on one enemy target. Fed with resolved shots in firing order
## (Projectiles.shot_resolved through Combat), so arrival order never builds a chain. An enemy hit
## on the chain's target continues it; a hit on another enemy starts a new chain at one. The hit
## that reaches `hits_needed` (BalanceConfig.hits_to_eliminate) eliminates the target and closes
## the chain: a later shot starts from nothing. Plain data, no scene or network access.
## PBZ-042 (CMB-02, CMB-03): a chain also counts consecutive headshots. A head hit advances both
## counters, a body hit advances the hit counter and resets the headshot counter; `heads_needed`
## (BalanceConfig.headshots_to_eliminate) consecutive headshots eliminate too. When both limits are
## reached by the same hit the cause is the headshots. A headshot never counts as two hits.
## PBZ-043 (CMB-04, CMB-05): `interrupt` ends the attacker's chain (a miss, friendly or self-hit).
## PBZ-044 (CMB-07): a chain is bound to one life of its target (GameState life number): a hit on
## another life of the same player starts a new chain.

const CAUSE_HITS := &"hits"
const CAUSE_HEADSHOTS := &"headshots"

var hits_needed := 5
var heads_needed := 3
var _chains: Dictionary = {}  # attacker user id -> {target, life, hits, heads}


func _init(hits := 5, heads := 3) -> void:
	hits_needed = maxi(1, hits)
	heads_needed = maxi(1, heads)


## An enemy hit (`head` = the head volume) of `attacker` on life `life` of `target`, in firing order.
## Returns {target, life, hits, heads (this chain after the hit), eliminated, cause (CAUSE_* or &"")}.
func enemy_hit(attacker: String, target: String, head := false, life := 0) -> Dictionary:
	var chain: Dictionary = _chains.get(attacker, {})
	if str(chain.get("target", "")) != target or int(chain.get("life", 0)) != life:
		chain = {target = target, life = life, hits = 0, heads = 0}
	chain.hits = int(chain.hits) + 1
	chain.heads = int(chain.heads) + 1 if head else 0
	var cause := &""
	if int(chain.heads) >= heads_needed:
		cause = CAUSE_HEADSHOTS
	elif int(chain.hits) >= hits_needed:
		cause = CAUSE_HITS
	var out := {target = target, life = life, hits = int(chain.hits), heads = int(chain.heads), eliminated = cause != &"", cause = cause}
	if out.eliminated:
		_chains.erase(attacker)
	else:
		_chains[attacker] = chain
	return out


## PBZ-043: the attacker's chain ends (both counters back to nothing). True when there was one.
func interrupt(attacker: String) -> bool:
	return _chains.erase(attacker)


## The attacker's current chain {target, life, hits, heads}, {} without one.
func chain_of(attacker: String) -> Dictionary:
	return (_chains.get(attacker, {}) as Dictionary).duplicate()


## `user` died or left: every chain aimed at it ends, and its own. Returns how many ended.
func end_player(user: String) -> int:
	var ended := 0
	for attacker: String in _chains.keys():
		if attacker == user or str(_chains[attacker].target) == user:
			_chains.erase(attacker)
			ended += 1
	return ended


## PBZ-073: every chain whose (attacker, target) `invalid` returns true for ends (a team switch made
## them teammates). Returns the attackers whose chain ended.
func forget_where(invalid: Callable) -> PackedStringArray:
	var ended := PackedStringArray()
	for attacker: String in _chains.keys():
		if bool(invalid.call(attacker, str(_chains[attacker].target))):
			_chains.erase(attacker)
			ended.append(attacker)
	return ended


func size() -> int:
	return _chains.size()


func clear() -> void:
	_chains.clear()
