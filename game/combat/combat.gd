extends Node
## PBZ-041 (GAME.md §4.2, CMB-01, combat.md "Accuracy chains"): the combat rules. Autoload "Combat".
##
## Host: consumes every resolved shot in firing order (Projectiles.shot_resolved) and keeps one
## AccuracyChains: an enemy hit (body or head on a player who is neither the shooter nor its
## teammate) continues the shooter's chain on that target or starts a new one; the
## `hits_to_eliminate`-th consecutive hit (BalanceConfig, 5) eliminates the target
## (WorldSync.eliminate, cause &"hits"; one GameState event id) and closes the chain. Any death or
## departure of a player ends the chains aimed at it and its own.
## PBZ-042 (CMB-02, CMB-03): chains also count consecutive headshots (a body hit resets that
## count); `headshots_to_eliminate` (3) eliminate with cause &"headshots".
## Every peer: `eliminated` announces each combat elimination (the host emits it directly, clients
## from `_rpc_eliminated`, reliable).
## Not yet: miss/friendly/self interruption (PBZ-043), life binding and
## duplicate rejection (PBZ-044), knockback (PBZ-045), scoring events (PBZ-050).
## Chains are transient, like the projectiles they count: they reset with the match world, at any
## host change (shots in flight are voided there, so a chain could not continue consistently; a
## reset can only lose progress, never create an elimination) and when a session ends.

## Every peer: a combat elimination. cause: &"hits" (five consecutive hits) or &"headshots" (three
## consecutive headshots).
signal eliminated(victim: String, attacker: String, cause: StringName, event: int)
## Host: a shooter's chain changed after an enemy hit {target, hits, heads, eliminated, cause}.
signal chain_changed(attacker: String, chain: Dictionary)

const CAUSES: Array[StringName] = [AccuracyChains.CAUSE_HITS, AccuracyChains.CAUSE_HEADSHOTS]

## Tests and developer tools only (host): false ignores resolved shots, so targets stay put.
var enabled := true
var chains := AccuracyChains.new()
var stats := {enemy_hits = 0, eliminations = 0, chains_ended = 0, announced = 0, received = 0, bad_announcements = 0}


func _ready() -> void:
	Projectiles.shot_resolved.connect(_on_shot_resolved)
	WorldSync.player_eliminated.connect(_on_player_eliminated)
	WorldSync.player_removed.connect(_end_player)
	Session.state_changed.connect(_on_state)
	Session.host_changed.connect(func(_user: String) -> void: _reset())
	_reset()


func _reset() -> void:
	chains = AccuracyChains.new(Balance.active().hits_to_eliminate, Balance.active().headshots_to_eliminate)


func _on_state(state: Session.State) -> void:
	if state != Session.State.ACTIVE:
		_reset()


## "chains 2 · enemy hits 14 · eliminations 2 (announced 2, received 0)" for F3 and tests.
func describe() -> String:
	return "chains %d · enemy hits %d · eliminations %d (announced %d, received %d, refused %d)" % [chains.size(),
		stats.enemy_hits, stats.eliminations, stats.announced, stats.received, stats.bad_announcements]


## Host: `target` is an opponent of `attacker` (neither itself nor a teammate; FFA: everyone else).
static func is_enemy(attacker: String, target: String) -> bool:
	return attacker != "" and target != "" and attacker != target and not Groups.are_teammates(attacker, target)


func _on_shot_resolved(user: String, _seq: int, result: Dictionary) -> void:
	if not Session.is_host or not enabled or not Session.roster.has(user):
		return
	var kind := int(result.get("kind", -1))
	if kind != ProjectileFlight.Kind.BODY and kind != ProjectileFlight.Kind.HEAD:
		return  # misses interrupt chains from PBZ-043
	var target := str(result.get("target", ""))
	if not WorldSync.players.has(target) or not is_enemy(user, target):
		return  # friendly and self-hits: PBZ-043
	stats.enemy_hits += 1
	var chain := chains.enemy_hit(user, target, kind == ProjectileFlight.Kind.HEAD)
	chain_changed.emit(user, chain)
	if chain.eliminated:
		_eliminate(target, user, chain.cause)


func _eliminate(victim: String, attacker: String, cause: StringName) -> void:
	var event := GameState.host_next_event()
	stats.eliminations += 1
	_end_player(victim)
	AppLog.info("combat", "%s eliminated %s (%s, event %d)." % [_name(attacker), _name(victim), cause, event])
	WorldSync.eliminate(victim, cause)
	for peer in multiplayer.get_peers():
		stats.announced += 1
		WorldSync.send_gameplay(func() -> void: _rpc_eliminated.rpc_id(peer, event, victim, attacker, String(cause)), true)
	eliminated.emit(victim, attacker, cause, event)


@rpc("authority", "call_remote", "reliable")
func _rpc_eliminated(event: int, victim: String, attacker: String, cause: String) -> void:
	if Session.is_host:
		return
	if event <= 0 or not Wire.is_user_id(victim) or not Wire.is_user_id(attacker) or not StringName(cause) in CAUSES:
		stats.bad_announcements += 1
		return
	stats.received += 1
	eliminated.emit(victim, attacker, StringName(cause), event)


func _on_player_eliminated(user_id: String, _cause: StringName) -> void:
	if Session.is_host:
		_end_player(user_id)


func _end_player(user_id: String) -> void:
	stats.chains_ended += chains.end_player(user_id)


func _name(user_id: String) -> String:
	return str(Session.roster.get(user_id, {}).get("name", user_id))
