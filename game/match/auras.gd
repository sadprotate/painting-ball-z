extends GameSystem
## Auras (autoload, PBZ-058; GAME.md §5, BALANCE.md §8, SCORE-02, SCORE-03, SCORE-04; match.md
## "Power aura and bounty"): every player's power aura, a cosmetic streak of the current life,
## owned by the host, replicated to every peer and recovered through reconnection, host transfer and
## host migration (StateSync section "auras").
##
## Host rules:
##   - aura units come only from the actor's own valid combat achievements, the score events
##     (Combat.scored; objective removals, PBZ-108): an enemy hit, its headshot bonus, double and triple
##     hit milestones, a direct or environmental elimination, an objective removal, double and triple
##     kill bonuses (BalanceConfig aura_*). Never from a shutdown bounty (no recursion), objective
##     occupancy, loot or friendly boosts, and nothing while the actor counts down to its respawn.
##     Each score event counts once (monotonic event ids);
##   - the tier is the highest threshold reached (BalanceConfig aura_thresholds: Normal, Impressive!,
##     Fantastic!, Majestic!, Unstoppable!, Super Strong Man!, Super Strong Man 3!, Super God Man!;
##     no Super Strong Man 2); beyond Super God Man nothing more happens;
##   - misses, being hit and leaving an objective change nothing; a gameplay death resets the
##     victim's aura, the round's end resets every aura, and so do a new arena, a return to the
##     lobby and a match launch (PBZ-072);
##   - shutdown: an opponent's credited elimination of a player with a tier above Normal earns the
##     victim's tier bounty (`bounty_of`, read by Combat before the death resets it; added to that one
##     kill as the SHUTDOWN part); uncredited deaths pay nothing.
## Cosmetic contract: nothing in movement, equipment, knockback, resistance, firing or accuracy reads
## the aura (unit test scans the sources); only Combat's bounty and the presentation do.
##
## Presentation (every peer): `tier_changed` when a tier changes; increases are announced to the
## player itself (any tier) and, from `aura_global_announcement_tier` (Super Strong Man!) up, to
## everyone; only the highest newly reached tier of one change is announced. Placeholder visuals:
## PlayerCharacter.set_aura (a glow around other players' characters) and the HUD (aura line, a
## subtle edge glow in first person), until the aura effects of PBZ-132.
##
## Replication (GameSystem, reliable): {n serial, e last applied event, a {user: units}} at every
## tier change at once, otherwise at most every PUBLISH_INTERVAL_MS. A new host keeps its own replica
## unless the capture is newer.

## Every peer: `user`'s tier changed (an increase, or a reset to Normal).
signal tier_changed(user_id: String, tier: int, previous: int)

const SECTION := "auras"
const MAX_UNITS := 1 << 20  # far beyond Super God Man; bounds hostile or corrupt snapshots
const MAX_SERIAL := 1 << 40
const MAX_TRACKED := Product.HARD_MAX_PLAYERS
const PUBLISH_INTERVAL_MS := 100

## Every peer: user -> aura units of its current life (absent = 0).
var units: Dictionary = {}
## Host: the last applied score event id.
var applied := 0
## Host publication serial (clients: the last one received).
var serial := 0
var stats := {gained = 0, events = 0, duplicates = 0, resets = 0, round_resets = 0, bounties = 0, bounty_points = 0, announced = 0,
	takeovers = 0}
var _dirty := false
var _urgent := false
var _published_msec := -100000
var _synced := false  # client: the first publication restores without announcing


func _ready() -> void:
	super._ready()
	Combat.scored.connect(_on_scored)
	Combat.eliminated.connect(_on_eliminated)
	MatchPhases.round_ended.connect(func(_round_id: int) -> void: host_reset_all())
	MatchArena.arena_replaced.connect(func(_arena: int) -> void: host_reset_all())
	Session.state_changed.connect(_on_match_state)
	Session.roster_changed.connect(_on_roster)
	Session.host_changed.connect(func(_user_id: String) -> void:
		if not Session.is_host:
			serial = 0  # follow the new host's publications from the first one
	)
	WorldSync.player_added.connect(func(player: PlayerCharacter) -> void: player.set_aura(tier_of(player.user_id)))
	DevControl.register("force_aura", "Force Aura Tier", _dev_force_aura, {section = DevControl.PLAYER_SECTION,
		help = "Sets your aura to a tier for this life (0 Normal to 7 Super God Man!, or its name). Its shutdown bounty applies; awards ignore it.",
		input = "tier number or name"})


func _section_key() -> String:
	return SECTION


func _section_depends() -> Array:
	return ["session", "game_ids", "match_phases"]


func _capture_state() -> Variant:
	return {n = serial, e = applied, a = units.duplicate()}


func _validate_state(data: Variant) -> String:
	return validate(data)


static func validate(data: Variant) -> String:
	if not data is Dictionary:
		return "aura state is not a dictionary"
	var d := data as Dictionary
	if not Wire.is_int_in(d.get("n"), 0, MAX_SERIAL) or not Wire.is_int_in(d.get("e"), 0, GameIds.MAX_SERIAL):
		return "aura header out of range"
	if not d.get("a") is Dictionary or (d.a as Dictionary).size() > MAX_TRACKED:
		return "aura list malformed"
	for user: Variant in d.a:
		if not Wire.is_user_id(user) or not Wire.is_int_in(d.a[user], 0, MAX_UNITS):
			return "aura entry malformed"
	return ""


func _restore_state(data: Variant, as_host: bool) -> void:
	var d := data as Dictionary
	if as_host:
		stats.takeovers += 1
		if int(d.n) > serial:
			_apply_units(d.a, false)
		serial = maxi(serial, int(d.n)) + 1
		applied = maxi(applied, int(d.e))
		publish()
		return
	if int(d.n) < serial and not adopting:  # PBZ-117: never the first replication of a new host connection (GameSystem.adopting)
		return  # a late message
	serial = int(d.n)
	applied = maxi(applied, int(d.e))
	_apply_units(d.a, _synced)
	_synced = true


func _reset_state() -> void:
	_apply_units({}, false)
	applied = 0
	serial = 0
	_synced = false
	_dirty = false


# --- Host --------------------------------------------------------------------------------------

## Host: the aura units of one score event's parts (BALANCE.md §8); a shutdown bounty adds none.
static func units_for(parts: Dictionary, b: BalanceConfig) -> int:
	var gain := 0
	for kind: Variant in parts:
		match int(kind):
			BalanceIds.ScoreEvent.HIT: gain += b.aura_hit
			BalanceIds.ScoreEvent.HEADSHOT_BONUS: gain += b.aura_headshot_bonus
			BalanceIds.ScoreEvent.DOUBLE_HIT: gain += b.aura_double_hit
			BalanceIds.ScoreEvent.TRIPLE_HIT: gain += b.aura_triple_hit
			BalanceIds.ScoreEvent.DIRECT_ELIMINATION, BalanceIds.ScoreEvent.ENVIRONMENTAL_ELIMINATION: gain += b.aura_elimination
			BalanceIds.ScoreEvent.OBJECTIVE_REMOVAL: gain += b.aura_objective_removal
			BalanceIds.ScoreEvent.DOUBLE_KILL: gain += b.aura_double_kill
			BalanceIds.ScoreEvent.TRIPLE_KILL: gain += b.aura_triple_kill
	return maxi(gain, 0)


func _on_scored(event: Dictionary) -> void:
	if not Session.is_host:
		return
	var id := int(event.get("id", 0))
	if id <= applied:
		stats.duplicates += 1
		return
	applied = id
	var actor := str(event.get("actor", ""))
	var parts: Dictionary = event.get("parts", {})
	var gain := units_for(parts, Balance.active())
	if actor == "" or gain <= 0 or not Session.roster.has(actor) or Respawns.is_respawning(actor):
		return
	stats.events += 1
	stats.gained += gain
	var next := units.duplicate()
	next[actor] = mini(int(units.get(actor, 0)) + gain, MAX_UNITS)
	_apply_units(next, true)
	ScoreLedger.host_note_aura(actor, tier_of(actor))


## Host: a gameplay death resets the victim's aura (after Combat read its bounty).
func _on_eliminated(victim: String, _attacker: String, _cause: StringName, _event: int) -> void:
	if not Session.is_host or not units.has(victim):
		return
	stats.resets += 1
	var next := units.duplicate()
	next.erase(victim)
	_apply_units(next, true)


## Host, developer action "force_aura" (PBZ-155, DEV-03; DevControl checked the host's developer
## mode and the requester): the requester's aura becomes tier `{text}` (a number or a tier name) for
## its current life, at that tier's threshold, during a live round only. It shows, announces and
## resets like an earned aura and an opponent's elimination pays its bounty (what it is for testing);
## the awards' highest-aura record (ScoreLedger) is not touched.
func _dev_force_aura(user: String, args: Dictionary) -> String:
	if not MatchPhases.controls_live():
		return "Needs a live round (combat or endless)."
	if Respawns.is_respawning(user) or not WorldSync.players.has(user):
		return "Your player is not in play (respawning)."
	var text: Variant = DevControl.text_arg(args)
	var tier := parse_tier(str(text) if text != null else "")
	var b := Balance.active()
	if tier < 0:
		return "Type a tier from 0 to %d or its name (\"Majestic\")." % (b.aura_thresholds.size() - 1)
	var next := units.duplicate()
	if tier == 0:
		next.erase(user)
	else:
		next[user] = int(b.aura_thresholds[tier])
	_apply_units(next, true)
	DevControl.note(b.aura_tier_name(tier))
	return ""


## A tier from a number ("3") or a name ("majestic", "Super God Man!"); -1 when neither.
static func parse_tier(text: String) -> int:
	var b := Balance.active()
	var t := text.strip_edges()
	if t.is_valid_int() and t.length() <= 3:
		return int(t) if int(t) >= 0 and int(t) < b.aura_thresholds.size() else -1
	var wanted := t.to_lower().replace("!", "").strip_edges()
	for tier in b.aura_thresholds.size():
		if wanted != "" and b.aura_tier_name(tier).to_lower().replace("!", "").strip_edges() == wanted:
			return tier
	return -1


## Host: every aura back to Normal (the round ended, a new arena).
func host_reset_all() -> void:
	if not Session.is_host or units.is_empty():
		return
	stats.round_resets += 1
	_apply_units({}, true)


## PBZ-072 (SES-11): a return to the lobby and a match launch leave no aura behind (a match's first
## arena is the match load, which emits no arena_replaced; an endless arena never ends a round).
## A client clears its copy at the lobby too, not waiting for the host's empty section.
func _on_match_state(state: Session.State) -> void:
	if state != Session.State.LOBBY and state != Session.State.STARTING:
		return
	if Session.is_host:
		host_reset_all()
	elif state == Session.State.LOBBY and not units.is_empty():
		_apply_units({}, false)


## Host, for Combat: the shutdown bounty of eliminating `victim` now (its tier's, 0 at Normal).
## Counted once per credited elimination by Combat (one death per life).
func bounty_of(victim: String) -> int:
	if not Session.is_host:
		return 0
	var bounty := Balance.active().bounty_for(tier_of(victim))
	if bounty > 0:
		stats.bounties += 1
		stats.bounty_points += bounty
	return bounty


func _on_roster() -> void:
	if not Session.is_host:
		return
	var next := units.duplicate()
	for user: String in units:
		if not Session.roster.has(user):
			next.erase(user)
	if next.size() != units.size():
		_apply_units(next, true)


## Every peer: takes new units, announces tier changes (`announce`) and updates the characters; the
## host then publishes (at once for a tier change, otherwise throttled).
func _apply_units(next: Dictionary, announce: bool) -> void:
	var before := units
	units = next
	var tiers_changed := false
	var users := {}
	for user: String in before:
		users[user] = true
	for user: String in next:
		users[user] = true
	var b := Balance.active()
	for user: String in users:
		var old_tier := int(b.aura_tier_for(int(before.get(user, 0))))
		var new_tier := int(b.aura_tier_for(int(next.get(user, 0))))
		if old_tier == new_tier:
			continue
		tiers_changed = true
		if WorldSync.players.has(user):
			(WorldSync.players[user] as PlayerCharacter).set_aura(new_tier)
		if announce and new_tier > old_tier:
			stats.announced += 1
		tier_changed.emit(user, new_tier, old_tier if announce else new_tier)
	state_changed.emit()
	if Session.is_host:
		_dirty = true
		_urgent = _urgent or tiers_changed


func _process(_delta: float) -> void:
	if not _dirty or not Session.is_host:
		return
	var now := Time.get_ticks_msec()
	if not _urgent and now - _published_msec < PUBLISH_INTERVAL_MS:
		return
	_dirty = false
	_urgent = false
	_published_msec = now
	serial = mini(serial + 1, MAX_SERIAL)
	publish()


# --- Queries (every peer) ----------------------------------------------------------------------

func units_of(user: String) -> int:
	return int(units.get(user, 0))


func tier_of(user: String) -> int:
	return int(Balance.active().aura_tier_for(units_of(user)))


func tier_name(tier: int) -> String:
	return Balance.active().aura_tier_name(tier)


## Whether a change to `tier` is announced to everyone (Super Strong Man! and above).
func is_global(tier: int) -> bool:
	return tier >= int(Balance.active().aura_global_announcement_tier)


## The local player's aura line ("Fantastic!  14/22", "Super God Man!  120"), "" at Normal or outside
## a match.
func hud_text() -> String:
	var me := Session.local_user_id()
	if me == "" or MatchPhases.phase() == PhaseMachine.Phase.NONE:
		return ""
	var tier := tier_of(me)
	if tier <= 0:
		return ""
	var b := Balance.active()
	if tier + 1 < b.aura_thresholds.size():
		return "%s  %d/%d" % [b.aura_tier_name(tier), units_of(me), b.aura_thresholds[tier + 1]]
	return "%s  %d" % [b.aura_tier_name(tier), units_of(me)]


## "Ann Fantastic! (14) · gained 120 in 40 events · resets 3 (round 1) · bounties 2 (+9)" for F3.
func describe() -> String:
	var parts := PackedStringArray()
	for user: String in units:
		parts.append("%s %s (%d)" % [str(Session.roster.get(user, {}).get("name", user)), tier_name(tier_of(user)), units_of(user)])
	return "%s · gained %d in %d events · resets %d (round %d) · bounties %d (+%d)" % [", ".join(parts) if not parts.is_empty() else "none",
		stats.gained, stats.events, stats.resets, stats.round_resets, stats.bounties, stats.bounty_points]
