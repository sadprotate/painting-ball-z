class_name MatchCleanup
extends RefCounted
## PBZ-072 (GAME.md §3 "Return to lobby", §16, SES-11, ECO-12; match.md "Return to the lobby and fresh
## matches"): what a match may leave behind, checked on any peer.
##   - In the lobby (after a return, a restart's way through, or before any match) nothing of a
##     match runs: no phase or timer, no endless flag or frozen economy, no shop ready set, no aura,
##     no respawn countdown or protection, no accuracy chain and no ball in flight.
##   - At the first overview of a match (a launch from the lobby or a restart) everything earned or
##     bought before is gone: no money, credit or purchase record, no upgrade, no finalized cycle or
##     session totals, no score in the new cycle, no aura, no endless flag; the round is the first
##     of a new cycle.
## Wallets, builds, scores and finalized results stay readable in the lobby until the next launch
## resets them (Economy, Builds, CycleResults at Session STARTING; ScoreLedger with the new cycle).
## An ended session resets every GameSystem (StateSync session scope). Used by the tests and F3.
##   - PBZ-122 (NET-14, SES-11): out of any session (the main menu after a leave, an abandon, a
##     cancel while loading, a kick or a failure) nothing of the session is held: the lobby residue,
##     and no money, upgrade, score, result, id, arena, ammunition, shot record, feedback, objective,
##     collapse, lobby option or world.

## Lobby residue: each entry names live match state left in the lobby (empty = clean).
static func lobby_residue() -> PackedStringArray:
	var out := PackedStringArray()
	if MatchPhases.phase() != PhaseMachine.Phase.NONE:
		out.append("phase %s" % PhaseMachine.name_of(MatchPhases.phase()))
	if MatchPhases.machine.endless:
		out.append("endless flag")
	if Economy.frozen():
		out.append("frozen economy")
	if not Shop.ready_users.is_empty() or Shop.ready_phase != 0 or Shop.is_open():
		out.append("shop ready set")
	if not Auras.units.is_empty():
		out.append("auras %d" % Auras.units.size())
	if not Respawns.counting.is_empty() or not Respawns.protected_until.is_empty():
		out.append("respawns %d/%d" % [Respawns.counting.size(), Respawns.protected_until.size()])
	if Combat.chains.size() > 0:
		out.append("accuracy chains %d" % Combat.chains.size())
	if not Projectiles._flights.is_empty():
		out.append("balls in flight %d" % Projectiles._flights.size())
	return out


## Fresh-match residue at a match's first round: each entry names state carried over from an earlier
## match (empty = fresh).
static func fresh_match_residue() -> PackedStringArray:
	var out := PackedStringArray()
	for user: String in Session.roster:
		if Economy.money(user) != 0:
			out.append("money %s" % user)
		if not Builds.levels_of(user).is_empty():
			out.append("upgrades %s" % user)
		if ScoreLedger.points(user, true) != 0 or ScoreLedger.stat(user, ScoreLedger.Stat.MAP_WINS, true) != 0:
			out.append("cycle score %s" % user)
	if Economy.credited != 0 or Economy.spent != 0 or not Economy.purchases.is_empty() or Economy.paid_round != 0:
		out.append("economy accounts")
	if CycleResults.has_result() or not CycleResults.totals.is_empty():
		out.append("cycle results")
	if not Auras.units.is_empty():
		out.append("auras %d" % Auras.units.size())
	if MatchPhases.machine.endless:
		out.append("endless flag")
	if GameState.ids.round_in_cycle != 0:
		out.append("round %d of the cycle" % (GameState.ids.round_in_cycle + 1))
	return out


## Session residue (PBZ-122): out of any session, each entry names state of the ended session still
## held on this peer (empty = clean). Meaningful in the main menu only.
static func session_residue() -> PackedStringArray:
	var out := lobby_residue()
	if (not Economy.wallets.is_empty() or not Economy.rewards.is_empty() or Economy.paid_round != 0 or Economy.credited != 0
			or Economy.spent != 0 or not Economy.purchases.is_empty() or not Economy.cursors.is_empty() or Economy.loot_arena != 0
			or not Economy.claimed.is_empty() or not Economy.fighter_points.is_empty() or Economy.serial != 0):
		out.append("economy")
	if not Builds.levels.is_empty():
		out.append("builds %d" % Builds.levels.size())
	if not ScoreLedger.rows.is_empty() or not ScoreLedger.teams.is_empty() or ScoreLedger.round_id != 0 or ScoreLedger.applied != 0:
		out.append("score ledger")
	if CycleResults.has_result() or not CycleResults.totals.is_empty() or CycleResults.finalized != 0:
		out.append("cycle results")
	if GameState.ids.signature() != GameIds.new().signature():
		out.append("game ids")
	if MatchArena.serial != 0 or MatchArena.local_serial != 0 or MatchArena.match_id != 0 or not MatchArena.progress.is_empty():
		out.append("arena %d" % MatchArena.serial)
	if not Markers.shots.is_empty() or not Markers._ammo.is_empty() or not Markers._pending.is_empty() or Markers.local_fired != 0:
		out.append("markers")
	if not Projectiles._ledgers.is_empty() or not Projectiles.histories.is_empty() or not Projectiles.fire_delays.is_empty():
		out.append("shot records")
	if not CombatFeedback.sent_log.is_empty() or not CombatFeedback._seen.is_empty():
		out.append("combat feedback")
	if not Combat._dead.is_empty() or not Combat._life_since.is_empty():
		out.append("lives")
	if Objectives.arena != 0 or Objectives.serial != 0:
		out.append("objectives")
	if Collapses.arena != 0 or not Collapses.triggers.is_empty():
		out.append("collapses")
	if MatchSetup.options.to_wire() != MatchOptions.new().to_wire():
		out.append("match options")
	if WorldSync.world != null or not WorldSync.players.is_empty():
		out.append("world")
	return out


## "clean" or the residue for F3: "lobby: clean", "lobby: auras 2, endless flag"; PBZ-122: "out of a
## session: clean" in the main menu; "in a match" otherwise.
static func describe() -> String:
	if Session.state == Session.State.LOBBY:
		var residue := lobby_residue()
		return "lobby: %s" % ("clean" if residue.is_empty() else ", ".join(residue))
	if Session.state == Session.State.MAIN_MENU:
		var left := session_residue()
		return "out of a session: %s" % ("clean" if left.is_empty() else ", ".join(left))
	return "in a match"
