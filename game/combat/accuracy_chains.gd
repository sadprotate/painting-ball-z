class_name AccuracyChains
extends RefCounted
## PBZ-041 (GAME.md §4.2, BALANCE.md §7, CMB-01, combat.md "Accuracy chains"), host: every
## attacker's consecutive-hit chain on one enemy target. Fed with resolved shots in firing order
## (Projectiles.shot_resolved through Combat), so arrival order never builds a chain. An enemy hit
## on the chain's target continues it; a hit on another enemy starts a new chain at one. The hit
## that reaches `hits_needed` (BalanceConfig.hits_to_eliminate) eliminates the target and closes
## the chain: a later shot starts from nothing. Plain data, no scene or network access.

var hits_needed := 5
var _chains: Dictionary = {}  # attacker user id -> {target, hits}


func _init(hits := 5) -> void:
	hits_needed = maxi(1, hits)


## An enemy hit (body or head) of `attacker` on `target`, in firing order.
## Returns {target, hits (this chain after the hit), eliminated}.
func enemy_hit(attacker: String, target: String) -> Dictionary:
	var chain: Dictionary = _chains.get(attacker, {})
	if str(chain.get("target", "")) != target:
		chain = {target = target, hits = 0}
	chain.hits = int(chain.hits) + 1
	var out := {target = target, hits = int(chain.hits), eliminated = int(chain.hits) >= hits_needed}
	if out.eliminated:
		_chains.erase(attacker)
	else:
		_chains[attacker] = chain
	return out


## The attacker's current chain {target, hits}, {} without one.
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


func size() -> int:
	return _chains.size()


func clear() -> void:
	_chains.clear()
