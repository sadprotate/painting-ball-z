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
## PBZ-043 (CMB-04, CMB-05): only an enemy hit continues a chain. Every other resolved shot
## interrupts the shooter's chain completely (`Outcome`): a miss (world, out of the arena, expired,
## forced or muzzle-blocked), a friendly hit, a self-hit (portals, later) or a hit on a player no
## longer in the match. A hit on another enemy starts a new chain on it (the previous target's
## chain ends). Interruptions never touch other shooters' chains.
## Every peer: `eliminated` announces each combat elimination (the host emits it directly, clients
## from `_rpc_eliminated`, reliable).
## Not yet: life binding and duplicate rejection (PBZ-044), knockback (PBZ-045), scoring events (PBZ-050).
## Chains are transient, like the projectiles they count: they reset with the match world, at any
## host change (shots in flight are voided there, so a chain could not continue consistently; a
## reset can only lose progress, never create an elimination) and when a session ends.

## Every peer: a combat elimination. cause: &"hits" (five consecutive hits) or &"headshots" (three
## consecutive headshots).
signal eliminated(victim: String, attacker: String, cause: StringName, event: int)
## Host: a shooter's chain changed: after an enemy hit {target, hits, heads, eliminated, cause}; when
## it was interrupted {target = "", hits = 0, heads = 0, eliminated = false, cause = &"", outcome}.
signal chain_changed(attacker: String, chain: Dictionary)

const CAUSES: Array[StringName] = [AccuracyChains.CAUSE_HITS, AccuracyChains.CAUSE_HEADSHOTS]

## PBZ-043: what a resolved shot means for its shooter's chain.
enum Outcome { ENEMY_HIT, MISS, FRIENDLY, SELF, GONE }
const OUTCOME_NAMES: Array[String] = ["enemy hit", "miss", "friendly hit", "self-hit", "hit on a departed player"]

## Tests and developer tools only (host): false ignores resolved shots, so targets stay put.
var enabled := true
var chains := AccuracyChains.new()
var stats := {enemy_hits = 0, misses = 0, friendly_hits = 0, self_hits = 0, gone_hits = 0, interrupted = 0, eliminations = 0,
	chains_ended = 0, announced = 0, received = 0, bad_announcements = 0}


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


## "chains 2 · enemy hits 14, misses 3, friendly 0, self 0 · 2 interrupted · eliminations 2 (...)" for F3 and tests.
func describe() -> String:
	return "chains %d · enemy hits %d, misses %d, friendly %d, self %d · %d interrupted · eliminations %d (announced %d, received %d, refused %d)" % [
		chains.size(), stats.enemy_hits, stats.misses, stats.friendly_hits, stats.self_hits, stats.interrupted, stats.eliminations,
		stats.announced, stats.received, stats.bad_announcements]


## Host: `target` is an opponent of `attacker` (neither itself nor a teammate; FFA: everyone else).
static func is_enemy(attacker: String, target: String) -> bool:
	return attacker != "" and target != "" and attacker != target and not Groups.are_teammates(attacker, target)


## PBZ-043: the outcome of a resolved shot (ProjectileFlight result) of `user`. `present`: the
## target is a player in the match world; `teammates`: shooter and target share a team.
static func outcome_of(user: String, result: Dictionary, present: bool, teammates: bool) -> Outcome:
	var kind := int(result.get("kind", -1))
	var target := str(result.get("target", ""))
	if (kind != ProjectileFlight.Kind.BODY and kind != ProjectileFlight.Kind.HEAD) or target == "" or bool(result.get("forced", false)):
		return Outcome.MISS
	if target == user:
		return Outcome.SELF
	if not present:
		return Outcome.GONE
	return Outcome.FRIENDLY if teammates else Outcome.ENEMY_HIT


func _on_shot_resolved(user: String, _seq: int, result: Dictionary) -> void:
	if not Session.is_host or not enabled or not Session.roster.has(user):
		return
	var target := str(result.get("target", ""))
	var outcome := outcome_of(user, result, WorldSync.players.has(target), Groups.are_teammates(user, target))
	apply(user, outcome, target, int(result.get("kind", -1)) == ProjectileFlight.Kind.HEAD)


## Host: applies one resolved shot of `user`, in firing order (tests drive it directly). An enemy
## hit continues or starts the chain and may eliminate; every other outcome interrupts it.
## Returns the chain after an enemy hit, {} otherwise.
func apply(user: String, outcome: Outcome, target: String, head: bool) -> Dictionary:
	if not Session.is_host:
		return {}
	match outcome:
		Outcome.MISS: stats.misses += 1
		Outcome.FRIENDLY: stats.friendly_hits += 1
		Outcome.SELF: stats.self_hits += 1
		Outcome.GONE: stats.gone_hits += 1
	if outcome != Outcome.ENEMY_HIT:
		if chains.interrupt(user):
			stats.interrupted += 1
			chain_changed.emit(user, {target = "", hits = 0, heads = 0, eliminated = false, cause = &"", outcome = outcome})
		return {}
	stats.enemy_hits += 1
	var chain := chains.enemy_hit(user, target, head)
	chain_changed.emit(user, chain)
	if chain.eliminated:
		_eliminate(target, user, chain.cause)
	return chain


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
