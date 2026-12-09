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
## PBZ-044 (CMB-07): every death is bound to one life (GameState lives). The host begins a
## player's first life when it first enters the match world and a new one at every elimination
## (void or combat; PBZ-053: when its respawn countdown ends, Respawns). Chains belong to
## one life of their target; an enemy hit from a shot fired before the target's current life began
## is STALE (it interrupts, never counts), so shots in flight at a death cannot touch the next life;
## a life dies at most once (`_dead`), so simultaneous final hits of several attackers give one
## death and one credit. Duplicated results cannot reach Combat: ShotClock refuses repeated fire
## requests and ShotLedger releases each accepted shot once. Projectiles forgets a player's pose
## history at every teleport, so no hit lands on a pose from before a death or a spawn.
## PBZ-045 (GAME.md §4.3, CMB-10, CMB-11): every enemy impact pushes the target at once, in arrival
## order (Projectiles.flight_ended), not after the firing-order release: the velocity change is the
## ball's normalized velocity at the contact (3D, including its arc) × the base impact
## (BalanceConfig.impact_velocity), through WorldSync.apply_impulse. Constant: never more for later
## hits of a chain, headshots or aura. Stale impacts (fired at an earlier life) push too: the ball
## physically hit the player; they still never count for chains.
## PBZ-046 (BALANCE.md §4, CMB-12): the push scales with the attacker's purchased Knockback level and
## shrinks with the target's Resistance level (Builds, BalanceConfig.impact_velocity: base ×
## (1 + 0.25 A) / (1 + 0.25 R); diminishing, never immune; equal levels cancel), inside the safety
## envelope: a formula value beyond `max_impact_delta_v` is clamped and counted (`knockback_clamps`).
## PBZ-047 (GAME.md §4.3, CMB-13): a teammate's impact pushes with the same formula (the shooter's
## Knockback, the struck teammate's Resistance): friendly boosting, upwards included, is allowed.
## It is physical only: a friendly hit never counts for a chain (FRIENDLY interrupts the shooter's
## chain), so teammates can never eliminate each other however many hits or headshots land, and it
## earns no score, money or aura (scoring events, PBZ-050, come only from enemy outcomes). The
## relationship is the one at the impact (a team switch in between counts as of the impact).
## PBZ-048 (GAME.md §4.3, BALANCE.md §4, CMB-14): a ball that comes back to its shooter (falling
## back, through portals later; ProjectileFlight arms it once clear of its shooter) pushes the shooter
## with the same formula (its own Knockback and Resistance levels) and is a SELF outcome like a
## friendly hit: it interrupts the chain, never eliminates, earns nothing. One terminal result per
## ball, so one impact. A self-push into a fall or hazard is credited only under the last-opponent
## policy (PBZ-049).
## PBZ-049 (GAME.md §4.4, BALANCE.md §7.1, CMB-15 to CMB-17): environmental deaths (falling out of
## the arena; lethal hazards later) are gameplay deaths of one life, credited to the last opposing
## player whose impact pushed that life (FallAttribution): no short timeout, however long the fall.
## Only enemy impacts from shots fired during the victim's current life attribute; friendly and self
## impacts never replace the last opponent, so a friendly or self push alone gives no credit. The
## attribution clears when the victim dies, leaves or is technically recovered, when a team change
## makes the attacker its teammate, and once the victim has stood continuously for
## `stable_ground_seconds` on stable ground (grounded on a SurfaceDefinition.stable surface; a fall
## never clears it). At the death the attacker must still be an opponent in the session; otherwise
## the death is uncredited. Every environmental death is announced like a combat elimination
## (`eliminated`, attacker "" when uncredited) with its own event id, at most once per life.
## Attribution is transient like the chains (reset at a host change: a fall in progress then
## becomes uncredited, never wrongly credited).
## PBZ-050 (BALANCE.md §7, CMB-19, SCORE-01): the host records one score event per authoritative
## outcome (`scored`): each enemy hit (HIT with its bonus parts, in firing order) and each credited
## elimination (DIRECT_ELIMINATION or ENVIRONMENTAL_ELIMINATION with multi-kill parts; CombatScoring).
## Every event has a unique GameState event id (an elimination's score event shares the id announced
## for that death, so one death gives one score event), the round, the actor's stable id, the
## victim's life and the shot. Friendly, self, stale and missed shots and uncredited deaths record
## nothing. The ledgers (PBZ-056) and feedback (PBZ-057) consume `scored`; money and aura are separate.
## PBZ-051: only live play counts (MatchPhases.controls_live: COMBAT, ENDLESS). Balls that resolve
## after the round's authoritative end (or before the start) neither push, score nor eliminate
## (`after_round`); the round's end (MatchPhases.round_ended) ends every chain, attribution and
## multi-kill run, so nothing carries into the next round.
## PBZ-055 (GAME.md §11, BALANCE.md §4, SES-06): spawn protection (Respawns.is_protected) blocks
## only other players' effects. Their hits on a protected player are PROTECTED: never counted (no
## chain, score or elimination); like every other non-enemy outcome they interrupt the shooter's
## chain (as switching to that target would). Their impacts never push it (friendly boosts
## included); its own still do. An environmental death while protected is uncredited.
## Every peer: `eliminated` announces each combat elimination (the host emits it directly, clients
## from `_rpc_eliminated`, reliable).
## Chains are transient, like the projectiles they count: they reset with the match world, at any
## host change (shots in flight are voided there, so a chain could not continue consistently; a
## reset can only lose progress, never create an elimination) and when a session ends.

## Every peer: a gameplay elimination. cause: &"hits" (five consecutive hits) or &"headshots" (three
## consecutive headshots) with the attacker; PBZ-049: an environmental cause (&"void"; PBZ-099:
## &"lava") with the credited attacker or "" (uncredited).
signal eliminated(victim: String, attacker: String, cause: StringName, event: int)
## Host, PBZ-050: one score event per authoritative outcome: {id (unique GameState event id), round,
## kind (BalanceIds.ScoreEvent: HIT, DIRECT_ELIMINATION or ENVIRONMENTAL_ELIMINATION), actor, victim,
## life (the victim's), shot (the actor's shot sequence, 0 for an environmental death), cause,
## parts (BalanceIds.ScoreEvent -> points), points (their sum), at (host ms)}.
signal scored(event: Dictionary)
## Host, PBZ-045: a player impact pushed `target` by `delta_v` (as sent, after the safety limit);
## PBZ-047/048: teammates' and the shooter's own impacts too (Combat.is_enemy tells them apart).
signal knocked(attacker: String, target: String, delta_v: Vector3)
## Host: a shooter's chain changed: after an enemy hit {target, hits, heads, eliminated, cause}; when
## it was interrupted {target = "", hits = 0, heads = 0, eliminated = false, cause = &"", outcome}.
signal chain_changed(attacker: String, chain: Dictionary)

## PBZ-049: environmental causes (WorldSync.ELIMINATION_REASONS other than combat); PBZ-099: the
## lethal hazards' kinds (WorldSync.HAZARD_REASONS).
const ENVIRONMENTAL_CAUSES: Array[StringName] = [&"void", &"lava"]
const CAUSES: Array[StringName] = [AccuracyChains.CAUSE_HITS, AccuracyChains.CAUSE_HEADSHOTS, &"void", &"lava"]

## PBZ-043: what a resolved shot means for its shooter's chain (PBZ-044: STALE, a shot fired at an
## earlier life of its target).
## PBZ-055: PROTECTED, another player's hit on a spawn-protected player.
enum Outcome { ENEMY_HIT, MISS, FRIENDLY, SELF, GONE, STALE, PROTECTED }
const OUTCOME_NAMES: Array[String] = ["enemy hit", "miss", "friendly hit", "self-hit", "hit on a departed player", "hit on an earlier life",
	"hit on a protected player"]
## PBZ-044: eliminated lives remembered (oldest forgotten first).
const MAX_DEAD_LIVES := 1024

## Tests and developer tools only (host): false ignores resolved shots, so targets stay put.
var enabled := true
## Tests and developer tools only (host): false keeps impacts from pushing (chain duels).
var knockback_enabled := true
var chains := AccuracyChains.new()
var stats := {enemy_hits = 0, misses = 0, friendly_hits = 0, self_hits = 0, gone_hits = 0, stale_hits = 0, interrupted = 0,
	eliminations = 0, duplicate_deaths = 0, lives_begun = 0, chains_ended = 0, announced = 0, received = 0, bad_announcements = 0,
	knockbacks = 0, friendly_knockbacks = 0, self_knockbacks = 0, knockback_clamps = 0,
	attributed = 0, attributions_cleared = 0, environmental = 0, environmental_credited = 0, score_events = 0, points = 0,
	after_round = 0, rounds_ended = 0, arenas = 0, protected_hits = 0, protected_impacts = 0, chains_invalidated = 0}
## PBZ-050, host: points of combat outcomes and multi-kill runs.
var scoring := CombatScoring.new()
## PBZ-049, host: the last opposing hitter of each victim's current life.
var attribution := FallAttribution.new()
var _clamp_logged_msec := -100000
var _life_since: Dictionary = {}  # host: user -> host ms at which this host began its current life
var _dead: Dictionary = {}  # host: GameIds.life_key of eliminated lives -> true, oldest first


func _ready() -> void:
	Projectiles.shot_resolved.connect(_on_shot_resolved)
	Projectiles.flight_ended.connect(_on_impact)
	WorldSync.player_eliminated.connect(_on_player_eliminated)
	WorldSync.player_removed.connect(_end_player)
	WorldSync.player_removed.connect(func(user: String) -> void: attribution.forget(user))
	WorldSync.player_recovered.connect(func(user: String, _reason: String) -> void: attribution.forget(user))
	WorldSync.player_added.connect(_on_player_added)
	Groups.changed.connect(_on_relationships)
	Session.state_changed.connect(_on_state)
	Session.host_changed.connect(func(_user: String) -> void: _reset())
	(func() -> void: MatchPhases.round_ended.connect(_on_round_ended)).call_deferred()  # PBZ-051 (a later autoload)
	(func() -> void: MatchArena.arena_replaced.connect(_on_arena_replaced)).call_deferred()  # PBZ-179
	_reset()


func _reset() -> void:
	chains = AccuracyChains.new(Balance.active().hits_to_eliminate, Balance.active().headshots_to_eliminate)
	attribution = FallAttribution.new(Balance.active().stable_ground_seconds)
	scoring = CombatScoring.new(Balance.active().multi_kill_window)
	_life_since.clear()
	_dead.clear()


func _on_state(state: Session.State) -> void:
	if state != Session.State.ACTIVE:
		_reset()


## PBZ-179: a new arena replaces the round's world. Chains, attribution and multi-kill runs end;
## on the host every player begins a new life at its fixed spawn, so balls of the old world count
## nothing (they also resolve outside live play).
func _on_arena_replaced(_arena_serial: int) -> void:
	stats.arenas += 1
	_reset()
	if Session.is_host:
		for user: String in Session.roster:
			begin_life(user)


## Host, PBZ-051: the round's authoritative end. Chains, fall attributions and multi-kill runs end;
## lives and their deaths stay recorded (a late announcement is still a duplicate).
func _on_round_ended(_round_id: int) -> void:
	stats.rounds_ended += 1
	chains = AccuracyChains.new(Balance.active().hits_to_eliminate, Balance.active().headshots_to_eliminate)
	attribution.clear()
	scoring.clear()


## "chains 2 · enemy hits 14, misses 3, friendly 0, self 0 · 2 interrupted · eliminations 2 (...)" for F3 and tests.
func describe() -> String:
	return "chains %d · enemy hits %d, misses %d, friendly %d, self %d, stale %d, protected %d (impacts %d) · %d interrupted · eliminations %d, environmental %d (credited %d), duplicates %d (announced %d, received %d, refused %d) · knockbacks %d (friendly %d, self %d, clamped %d) · attributions %d (cleared %d) · score events %d, points %d · after round %d" % [
		chains.size(), stats.enemy_hits, stats.misses, stats.friendly_hits, stats.self_hits, stats.stale_hits, stats.protected_hits,
		stats.protected_impacts, stats.interrupted,
		stats.eliminations, stats.environmental, stats.environmental_credited, stats.duplicate_deaths, stats.announced, stats.received,
		stats.bad_announcements, stats.knockbacks, stats.friendly_knockbacks, stats.self_knockbacks, stats.knockback_clamps,
		attribution.size(), stats.attributions_cleared, stats.score_events, stats.points, stats.after_round]


## Host: `target` is an opponent of `attacker` (neither itself nor a teammate; FFA: everyone else).
static func is_enemy(attacker: String, target: String) -> bool:
	return attacker != "" and target != "" and attacker != target and not Groups.are_teammates(attacker, target)


## PBZ-043: the outcome of a resolved shot (ProjectileFlight result) of `user`. `present`: the
## target is a player in the match world; `teammates`: shooter and target share a team. PBZ-044:
## `life_since`: host ms at which the target's current life began; a shot fired (`result.fired`)
## before it is STALE. PBZ-055: `protected`: the target is spawn-protected (PROTECTED, before the
## friendly and stale rules: another player's hit never counts).
static func outcome_of(user: String, result: Dictionary, present: bool, teammates: bool, life_since := -INF, protected := false) -> Outcome:
	var kind := int(result.get("kind", -1))
	var target := str(result.get("target", ""))
	if (kind != ProjectileFlight.Kind.BODY and kind != ProjectileFlight.Kind.HEAD) or target == "" or bool(result.get("forced", false)):
		return Outcome.MISS
	if target == user:
		return Outcome.SELF
	if not present:
		return Outcome.GONE
	if protected:
		return Outcome.PROTECTED
	if teammates:
		return Outcome.FRIENDLY
	return Outcome.STALE if float(result.get("fired", INF)) < life_since else Outcome.ENEMY_HIT


func _on_shot_resolved(user: String, seq: int, result: Dictionary) -> void:
	if not Session.is_host or not enabled or not Session.roster.has(user):
		return
	if not MatchPhases.controls_live():
		stats.after_round += 1  # PBZ-051: resolved after the round's end (or before the start)
		return
	var target := str(result.get("target", ""))
	# PBZ-179: a player still loading the arena is not in play: like a departed target (GONE).
	var present := target_present(target)
	var outcome := outcome_of(user, result, present, Groups.are_teammates(user, target),
		float(_life_since.get(target, -INF)), Respawns.is_protected(target))  # PBZ-055
	apply(user, outcome, target, int(result.get("kind", -1)) == ProjectileFlight.Kind.HEAD, seq)


## Host: applies one resolved shot of `user`, in firing order (tests drive it directly). An enemy
## hit continues or starts the chain and may eliminate; every other outcome interrupts it.
## Returns the chain after an enemy hit, {} otherwise.
func apply(user: String, outcome: Outcome, target: String, head: bool, shot := 0) -> Dictionary:
	if not Session.is_host:
		return {}
	match outcome:
		Outcome.MISS: stats.misses += 1
		Outcome.FRIENDLY: stats.friendly_hits += 1
		Outcome.SELF: stats.self_hits += 1
		Outcome.GONE: stats.gone_hits += 1
		Outcome.STALE: stats.stale_hits += 1
		Outcome.PROTECTED: stats.protected_hits += 1
	if outcome != Outcome.ENEMY_HIT:
		if chains.interrupt(user):
			stats.interrupted += 1
			chain_changed.emit(user, {target = "", hits = 0, heads = 0, eliminated = false, cause = &"", outcome = outcome})
		return {}
	stats.enemy_hits += 1
	var chain := chains.enemy_hit(user, target, head, GameState.life_of(target))
	chain_changed.emit(user, chain)
	_score(BalanceIds.ScoreEvent.HIT, user, target, int(chain.life), shot, &"", CombatScoring.hit_parts(chain, head, Balance.active()))
	if chain.eliminated:
		_eliminate(target, user, chain.cause, int(chain.life), shot)
	return chain


## Host, PBZ-050: records and emits one score event (`scored`); `id` 0 takes a new GameState event id.
## PBZ-106: an objective event also carries its zone's id (`zone`).
func _score(kind: BalanceIds.ScoreEvent, actor: String, victim: String, life: int, shot: int, cause: StringName, parts: Dictionary,
		id := 0, zone := "") -> Dictionary:
	var points := CombatScoring.total(parts)
	var event := {id = id if id > 0 else GameState.host_next_event(), round = GameState.round_id(), kind = kind, actor = actor,
		victim = victim, life = life, shot = shot, cause = cause, parts = parts, points = points, at = Session.host_msec()}
	if zone != "":
		event.zone = zone
	stats.score_events += 1
	stats.points += points
	scored.emit(event)
	return event


## Host, PBZ-106: one objective score event (Objectives: OBJECTIVE_SECOND for a held zone; PBZ-108:
## OBJECTIVE_REMOVAL) in the same stream as combat outcomes (`scored`, cause &"zone"), with a new
## GameState event id and the zone's id. Only in live play (PBZ-051); {} when refused.
func host_objective_event(kind: BalanceIds.ScoreEvent, actor: String, victim: String, life: int, parts: Dictionary,
		zone: String) -> Dictionary:
	if not Session.is_host or not MatchPhases.controls_live() or actor == "":
		return {}
	return _score(kind, actor, victim, life, 0, &"zone", parts, 0, zone)


## Host, PBZ-050, PBZ-058: the parts of `attacker`'s credited elimination of `victim`: its kind, the
## multi-kill bonus it reaches and the victim's shutdown bounty (its aura tier before the death resets
## it; nothing at Normal). Called once per credited elimination.
func _kill_parts(attacker: String, victim: String, kind: BalanceIds.ScoreEvent) -> Dictionary:
	var parts := scoring.kill_parts(attacker, kind, Session.host_msec(), Balance.active())
	var bounty := Auras.bounty_of(victim)
	if bounty > 0:
		parts[BalanceIds.ScoreEvent.SHUTDOWN] = bounty
	return parts


## Host, PBZ-045: a player impact as it happens (arrival order): an enemy hit pushes the target
## along the ball's velocity at the contact. Friendly and self impacts: PBZ-047, PBZ-048.
func _on_impact(user: String, _seq: int, result: Dictionary) -> void:
	if not Session.is_host or not enabled or not knockback_enabled or not MatchPhases.controls_live() or not Session.roster.has(user):
		return  # PBZ-051: no pushes outside live play; PBZ-116: nor by a departed shooter
	var target := str(result.get("target", ""))
	if not pushes(user, result, target_present(target)):
		return
	if target != user and Respawns.is_protected(target):
		stats.protected_impacts += 1  # PBZ-055: other players' impacts never push a protected player
		return
	var friendly := Groups.are_teammates(user, target)
	if knock(user, target, result.get("velocity", Vector3.ZERO)) != Vector3.ZERO:
		if target == user:
			stats.self_knockbacks += 1
		elif friendly:
			stats.friendly_knockbacks += 1
		record_impact(user, target, float(result.get("fired", INF)))


## Host, PBZ-049: an impact of `attacker`'s ball (fired at host ms `fired`) pushed `victim`. An enemy
## impact on the victim's current life becomes its attribution; friendly, self and stale impacts
## never replace the last opponent. Returns whether it attributed.
func record_impact(attacker: String, victim: String, fired: float) -> bool:
	if not Session.is_host or not is_enemy(attacker, victim) or fired < float(_life_since.get(victim, -INF)):
		return false
	attribution.hit(victim, attacker, GameState.life_of(victim), Session.host_msec())
	stats.attributed += 1
	return true


## Host, PBZ-049: attributed victims standing on stable ground for `stable_ground_seconds` are
## cleared; any other frame (airborne, unstable or hazard surface) restarts their stable time.
func _physics_process(_delta: float) -> void:
	if not Session.is_host or attribution.size() == 0:
		return
	var now := Session.host_msec()
	for victim: String in attribution.victims():
		var player := WorldSync.players.get(victim) as PlayerCharacter
		if player != null and attribution.ground(victim, on_stable_ground(player), now):
			stats.attributions_cleared += 1


## PBZ-049: the player stands on stable, non-hazard ground (the host's view: its own simulation, or
## a remote player's reported grounded flag; the surface under its feet).
static func on_stable_ground(player: PlayerCharacter) -> bool:
	if player == null or not player.grounded or not player.is_inside_tree():
		return false
	return MovementEnvironment.surface_below(player.get_world_3d().direct_space_state, player.global_position,
		PlayerCharacter.WORLD_LAYER, [player.get_rid()]).stable


## Host, PBZ-049: a team change clears attributions whose attacker is no longer an opponent.
## Host: relationships changed (PBZ-073 team switch, a lobby change): attribution to a player who is
## no longer an enemy is forgotten, and so is every accuracy chain on a player who became a teammate;
## chains on players who stay opponents are kept. A ball already in flight keeps its shooter and is
## judged by the relationship at its impact.
func _on_relationships() -> void:
	if Session.is_host:
		stats.attributions_cleared += attribution.forget_where(func(victim: String, attacker: String) -> bool:
			return not is_enemy(attacker, victim))
		for attacker: String in chains.forget_where(func(holder: String, target: String) -> bool: return not is_enemy(holder, target)):
			stats.chains_invalidated += 1
			chain_changed.emit(attacker, {target = "", hits = 0, heads = 0, eliminated = false, cause = &"", outcome = Outcome.FRIENDLY})


## PBZ-045/047/048: whether the impact `result` of a ball of `user` pushes its target: a body or
## head hit on a player in the match world (`present`): an enemy, a teammate (friendly boosting,
## CMB-13) or the shooter itself (CMB-14) alike.
static func pushes(_user: String, result: Dictionary, present: bool) -> bool:
	var kind := int(result.get("kind", -1))
	var target := str(result.get("target", ""))
	return (kind == ProjectileFlight.Kind.BODY or kind == ProjectileFlight.Kind.HEAD) and present and target != ""


## PBZ-046: the velocity change of one impact of `attacker` on `target` along `incoming`: the
## attacker's Knockback and the target's Resistance levels (Builds) through the BALANCE.md §4 formula,
## inside the safety envelope.
func impact_for(attacker: String, target: String, incoming: Vector3) -> Vector3:
	return Balance.active().impact_velocity(incoming, Builds.level_of(attacker, BalanceIds.Upgrade.KNOCKBACK),
		Builds.level_of(target, BalanceIds.Upgrade.RESISTANCE))


## Host, PBZ-045/046: pushes `target` along `incoming` (the ball's velocity at the contact) by the
## impact for both players' levels; returns the velocity change sent (zero when refused: invalid
## direction, reserved player). A formula value beyond the envelope is clamped with a diagnostic.
func knock(attacker: String, target: String, incoming: Vector3) -> Vector3:
	if not Session.is_host:
		return Vector3.ZERO
	var b := Balance.active()
	var a_level := Builds.level_of(attacker, BalanceIds.Upgrade.KNOCKBACK)
	var r_level := Builds.level_of(target, BalanceIds.Upgrade.RESISTANCE)
	var raw := b.impact_delta_v(a_level, r_level)
	if not (is_finite(raw) and raw <= b.max_impact_delta_v):
		stats.knockback_clamps += 1
		if Time.get_ticks_msec() - _clamp_logged_msec > 1000:
			_clamp_logged_msec = Time.get_ticks_msec()
			AppLog.warn("combat", "Knockback of %s on %s limited to %.1f m/s (Knockback %d, Resistance %d: %s m/s)." % [_name(attacker),
				_name(target), b.max_impact_delta_v, a_level, r_level, str(raw)])
	var sent := WorldSync.apply_impulse(target, impact_for(attacker, target, incoming))
	if sent != Vector3.ZERO:
		stats.knockbacks += 1
		knocked.emit(attacker, target, sent)
	return sent


## Host, PBZ-044: `user` begins a new life now (its first in the match world, or after a death).
func begin_life(user: String) -> void:
	if not Session.is_host:
		return
	if GameState.host_begin_life(user) > 0:
		stats.lives_begun += 1
	_life_since[user] = Session.host_msec()


## Host, PBZ-044: whether life `life` of `user` was already eliminated (life 0: before lives exist).
func is_dead(user: String, life: int) -> bool:
	return _dead.has(GameIds.life_key(user, life))


func _mark_dead(user: String, life: int) -> void:
	_dead[GameIds.life_key(user, life)] = true
	while _dead.size() > MAX_DEAD_LIVES:
		_dead.erase(_dead.keys()[0])


func _eliminate(victim: String, attacker: String, cause: StringName, life: int, shot := 0) -> void:
	if is_dead(victim, life) or (life > 0 and not GameState.is_current_life(victim, life)):
		stats.duplicate_deaths += 1  # this life already died: one death, one credit
		return
	_mark_dead(victim, life)
	var event := GameState.host_next_event()
	stats.eliminations += 1
	_end_player(victim)
	AppLog.info("combat", "%s eliminated %s (%s, life %d, event %d)." % [_name(attacker), _name(victim), cause, life, event])
	_score(BalanceIds.ScoreEvent.DIRECT_ELIMINATION, attacker, victim, life, shot, cause,
		_kill_parts(attacker, victim, BalanceIds.ScoreEvent.DIRECT_ELIMINATION), event)
	WorldSync.eliminate(victim, cause)
	for peer in multiplayer.get_peers():
		stats.announced += 1
		WorldSync.send_gameplay(func() -> void: _rpc_eliminated.rpc_id(peer, event, victim, attacker, String(cause)), true)
	eliminated.emit(victim, attacker, cause, event)


@rpc("authority", "call_remote", "reliable")
func _rpc_eliminated(event: int, victim: String, attacker: String, cause: String) -> void:
	if Session.is_host:
		return
	var uncredited := attacker == "" and StringName(cause) in ENVIRONMENTAL_CAUSES
	if event <= 0 or not Wire.is_user_id(victim) or not (Wire.is_user_id(attacker) or uncredited) or not StringName(cause) in CAUSES:
		stats.bad_announcements += 1
		return
	stats.received += 1
	eliminated.emit(victim, attacker, StringName(cause), event)


## Host: every death (combat, void or hazard) ends the player's chains, attribution and life; the next life
## begins at the respawn after the countdown (PBZ-053, Respawns). PBZ-049: an environmental death is
## credited and announced first.
func _on_player_eliminated(user_id: String, cause: StringName) -> void:
	if not Session.is_host:
		return
	if cause in ENVIRONMENTAL_CAUSES:
		_environmental_death(user_id, cause)
	attribution.forget(user_id)
	scoring.end_actor(user_id)  # PBZ-050: a death ends the player's own multi-kill run
	_end_player(user_id)
	_mark_dead(user_id, GameState.life_of(user_id))
	Respawns.host_begin(user_id)


## Host, PBZ-049: the environmental death of `victim`'s current life (cause in
## ENVIRONMENTAL_CAUSES): credited to its attribution when the attacker is still an opponent in the
## session, otherwise uncredited; one event, announced to every peer. A life that already died is
## refused (one death per life). Returns the credited attacker ("" when uncredited or refused).
func _environmental_death(victim: String, cause: StringName) -> String:
	var life := GameState.life_of(victim)
	if is_dead(victim, life):
		stats.duplicate_deaths += 1
		return ""
	var attacker := attribution.attacker_of(victim, life)
	if attacker != "" and not (is_enemy(attacker, victim) and Session.roster.has(attacker)):
		attacker = ""
	if Respawns.is_protected(victim):
		attacker = ""  # PBZ-055: a death while protected is uncredited (GAME.md §11)
	var event := GameState.host_next_event()
	stats.environmental += 1
	if attacker != "":
		stats.environmental_credited += 1
		AppLog.info("combat", "%s knocked %s out (%s, life %d, event %d)." % [_name(attacker), _name(victim), cause, life, event])
		_score(BalanceIds.ScoreEvent.ENVIRONMENTAL_ELIMINATION, attacker, victim, life, 0, cause,
			_kill_parts(attacker, victim, BalanceIds.ScoreEvent.ENVIRONMENTAL_ELIMINATION), event)
	else:
		AppLog.info("combat", "%s died without an opponent's credit (%s, life %d, event %d)." % [_name(victim), cause, life, event])
	for peer in multiplayer.get_peers():
		stats.announced += 1
		WorldSync.send_gameplay(func() -> void: _rpc_eliminated.rpc_id(peer, event, victim, attacker, String(cause)), true)
	eliminated.emit(victim, attacker, cause, event)
	return attacker


## Host: a player entering the match world without a life yet begins its first one (a returning
## player keeps its life).
func _on_player_added(player: PlayerCharacter) -> void:
	if Session.is_host and GameState.life_of(player.user_id) == 0:
		begin_life(player.user_id)


## Host: `target`'s character takes part in the arena now: it exists, has loaded the arena (PBZ-179),
## is alive (PBZ-053) and is not away (PBZ-116: a reserved player's frozen body is no target).
func target_present(target: String) -> bool:
	return WorldSync.players.has(target) and MatchArena.in_play(target) and Respawns.alive(target) and not Session.is_away(target)


func _end_player(user_id: String) -> void:
	stats.chains_ended += chains.end_player(user_id)


func _name(user_id: String) -> String:
	return str(Session.roster.get(user_id, {}).get("name", user_id))
