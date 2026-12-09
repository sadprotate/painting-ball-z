extends GameSystem
## MatchPhases (autoload, PBZ-051; GAME.md §3, BALANCE.md §2, SES-01, SES-02; match.md "Match
## phases"): the host-owned phase machine of a match (PhaseMachine) with its round and cycle
## identities (GameState) and timers, replicated to every client and carried through reconnection,
## host transfer and host migration (StateSync section "match_phases").
##
## Host: a match load (Session LOADING: start or restart) begins a round (GameState.host_begin_round;
## a restart begins a new cycle) in LOADING; the arena ready (MatchArena, PBZ-179: the match load's
## all-loaded barrier, then each round's arena barrier or its timeout) leads to OVERVIEW, COUNTDOWN and COMBAT; each
## timer from BalanceConfig ends its phase at the host's clock: COMBAT -> RESULTS (`round_ended`:
## the authoritative end, scoring stops) -> SHOP -> LOADING of the next round, and after the
## cycle's last map RESULTS -> CYCLE_RESULTS, which waits for the host's choice (PBZ-068 to 070).
## Return to the lobby ends the match (NONE). No initial shop: the first round starts at once.
##
## Gates (every peer): players move and fire only while `controls_live()` (COMBAT, ENDLESS; always
## outside a session); the host refuses shots outside it (`fire_allowed`, ShotClock OUT_OF_ROUND),
## holds remote players in place (WorldSync) and Combat ignores outcomes that resolve after the
## round's end.
##
## Timers are host-clock deadlines; clients show them through their host clock estimate. While a
## recovery freezes the session (host change) the timer pauses: each client keeps its own estimate
## of the time left, and a client taking over as host continues from it, so a host change neither
## restarts a phase nor skips it (the detection delay before the freeze still counts).
## PBZ-097: the endless arena's stopwatch holds and continues the same way (PhaseMachine.hold), and
## `arena_ms()` is the arena clock moving platforms follow on every peer.

## Every peer: a new phase began (`serial` changed).
signal phase_changed(phase: PhaseMachine.Phase, previous: PhaseMachine.Phase)
## Host: the live round `round_id` ended at its authoritative end (COMBAT timer); later outcomes do
## not count.
signal round_ended(round_id: int)

const SECTION := "match_phases"
## Bounded catch-up per frame (zero-length phases advance together; never an endless loop).
const MAX_STEPS_PER_FRAME := 16
const TIMING_NAMES: Array[String] = ["overview", "countdown", "round", "results", "shop"]

var machine := PhaseMachine.new()
## Development only (effective in developer mode on the host): phase lengths in seconds by name
## (overview, countdown, round, results, shop) and `maps` per cycle, for automated tests. User
## arguments --phase-seconds=<overview>,<countdown>,<round>,<results>,<shop> (empty = configured)
## and --cycle-maps=N, or set directly by probes and the e2e runner.
var test_timings: Dictionary = timings_from_args(OS.get_cmdline_user_args())
## Host: the arena of the current round is ready (MatchArena.barrier_passed since PBZ-179; this
## default, the session's all-loaded barrier, holds only before MatchArena is ready); LOADING waits for it.
var arena_ready: Callable = func() -> bool: return Session.state == Session.State.ACTIVE
var stats := {transitions = 0, rounds = 0, rounds_ended = 0, pauses = 0, holds = 0, takeovers = 0, shops_ended = 0, continuations = 0, endless = 0, endless_arenas = 0, replays = 0}
## PBZ-097: the arena clock outside a session (offline tools and probes): physics time in ms,
## advanced every physics frame; probes may set it.
var offline_arena_ms := 0.0
var _local_end := NAN  # client: the phase's end in this PC's clock (ms), for a takeover
var _local_pause := false  # client: paused here by its own freeze (display), not by the host
var _local_start := NAN  # PBZ-097, client: a phase without a deadline began here (this PC's clock, ms)
var _local_hold := false  # PBZ-097, client: its stopwatch held here by its own freeze
var _times_local := false  # the machine's times are in this peer's own clock (host)
var _arena_ms := 0.0  # PBZ-097: the arena clock's last known value


func _ready() -> void:
	super._ready()
	Session.state_changed.connect(_on_match_state)
	DevControl.register("end_phase", "End This Phase", _dev_end_phase, {section = DevControl.MATCH_SECTION,
		help = "Ends the current timed phase now (overview, countdown, round, results or shop); the next one follows as usual.",
		confirm = "Every player moves to the next phase now. Ending a round settles it with the scores so far."})
	DevControl.register("replay_round", "Replay Round on a New Arena", _dev_replay_round, {section = DevControl.MATCH_SECTION,
		help = "Before the round's combat (overview or countdown): loads a new arena for this round (the next arena's seed if one is set).",
		confirm = "Every player loads a new arena for this round now."})


func _section_key() -> String:
	return SECTION


## After the identifiers: the phase belongs to the restored round.
func _section_depends() -> Array:
	return ["session", "game_ids"]


func _capture_state() -> Variant:
	return machine.capture(Session.host_msec())


func _validate_state(data: Variant) -> String:
	return PhaseMachine.validate(data)


func _restore_state(data: Variant, as_host: bool) -> void:
	if as_host:
		_take_over(data)
	else:
		_follow(data)


func _reset_state() -> void:
	machine.reset()
	_local_end = NAN
	_local_pause = false
	_local_start = NAN
	_local_hold = false
	_arena_ms = 0.0
	_times_local = Session.is_host


func _on_authority(as_host: bool) -> void:
	if as_host and not _times_local:
		_adopt_clock(_local_left(), machine.duration_ms, _local_elapsed())
	_times_local = as_host


# --- Queries (every peer) ----------------------------------------------------------------------

func phase() -> PhaseMachine.Phase:
	return machine.phase


## Players move and fire now: COMBAT or ENDLESS, and always outside a session (offline tools).
func controls_live() -> bool:
	return not Session.is_in_session() or machine.is_live()


## Host: a shot stamped at host ms `stamp` belongs to live play (stamped after the live phase began).
func fire_allowed(stamp: float) -> bool:
	if not Session.is_in_session():
		return true
	return machine.is_live() and not machine.is_paused() and stamp >= machine.began_at()


## ms left in the current phase on this peer: INF without a timer, NAN while unknown. A client
## whose host clock is not known yet (the first heartbeat) counts from the time left the host sent
## with the phase, from its arrival (late by the message's one-way delay).
func left_ms() -> float:
	if Session.is_host or not Session.is_in_session() or Session.host_clock.is_ready() or not machine.has_deadline():
		return machine.left_ms(Session.host_msec())
	return _local_left()


## PBZ-097: ms the current phase has run on this peer (held while frozen; NAN while unknown).
func elapsed_ms() -> float:
	if Session.is_host or not Session.is_in_session() or Session.host_clock.is_ready():
		return machine.elapsed_ms(Session.host_msec())
	return _local_elapsed()


## PBZ-097 (GEN-09; generation.md "Moving platforms"): the arena clock in ms that moving platforms
## follow, the same on every peer within its host clock estimate. Live phases: the time the phase
## has run (the round's elapsed time, the endless arena's stopwatch), so it holds while a recovery
## freezes the session and a new host continues it. Countdown and overview count up to 0 at the
## live start (the overview also less the countdown's length: continuous unless a phase is cut
## short); other phases keep the last value (nobody moves then). Outside a session:
## `offline_arena_ms`.
func arena_ms() -> float:
	if not Session.is_in_session():
		return offline_arena_ms
	var value := NAN
	match machine.phase:
		PhaseMachine.Phase.COMBAT, PhaseMachine.Phase.ENDLESS:
			value = elapsed_ms()
		PhaseMachine.Phase.COUNTDOWN:
			value = -left_ms()
		PhaseMachine.Phase.OVERVIEW:
			value = -(left_ms() + float(maxi(PhaseMachine.duration_of(PhaseMachine.Phase.COUNTDOWN, Balance.active(), _timings()), 0)))
	if is_finite(value):
		_arena_ms = value
	return _arena_ms


func _physics_process(delta: float) -> void:
	if not Session.is_in_session():
		offline_arena_ms += delta * 1000.0


## Maps per cycle in effect (the host's configuration).
func maps_per_cycle() -> int:
	return int(_timings().get("maps", Balance.active().maps_per_cycle))


## Placeholder HUD line (until PBZ-148): "Round 3 of 10 · 2:41", "" outside a match.
func hud_text() -> String:
	var left := left_ms()
	var seconds := int(ceilf(left / 1000.0)) if is_finite(left) else 0
	var clock := "%d:%02d" % [floori(seconds / 60.0), seconds % 60] if is_finite(left) else ""
	var round_label := "Round %d of %d" % [GameState.ids.round_in_cycle + 1, machine.maps]
	match machine.phase:
		PhaseMachine.Phase.LOADING:
			var waiting := MatchArena.waiting_text()  # PBZ-179: per-player loading status
			return "%s · preparing the arena%s" % [round_label, (" · waiting for " + waiting) if waiting != "" else ""]
		PhaseMachine.Phase.OVERVIEW:
			return "%s · starts in %s" % [round_label, clock]
		PhaseMachine.Phase.COUNTDOWN:
			return "%s · %d" % [round_label, maxi(1, int(ceilf(left / 1000.0)))] if is_finite(left) else round_label
		PhaseMachine.Phase.COMBAT:
			return "%s · %s" % [round_label, clock]
		PhaseMachine.Phase.RESULTS:
			return "%s · round over" % round_label
		PhaseMachine.Phase.SHOP:
			return "Shop · next %s in %s" % ["cycle" if continues_cycle() else "round", clock]
		PhaseMachine.Phase.CYCLE_RESULTS:  # PBZ-069: the host's choice (placeholder until the results screen, PBZ-140)
			return "Cycle complete · %s" % ("choose what follows in the player panel (%s)" % PlayerInput.action_label(&"player_management")
				if Session.is_host else "waiting for the host")
		PhaseMachine.Phase.ENDLESS:
			return "Endless arena · no timer · money and upgrades frozen"
	return ""


## "combat #7 r3 · 141.2 s left · 10 maps" for F3 and logs.
func describe() -> String:
	return "%s · %d maps%s" % [machine.describe(Session.host_msec()), machine.maps, " · test timings" if not _timings().is_empty() else ""]


# --- Host --------------------------------------------------------------------------------------

func _on_match_state(state: Session.State) -> void:
	if state == Session.State.LOBBY:
		machine.endless = false  # PBZ-070: the endless arena ends with the match
		if machine.phase == PhaseMachine.Phase.NONE:
			return
		if Session.is_host:
			_host_enter(PhaseMachine.Phase.NONE, Session.host_msec())
		else:
			var previous := machine.phase
			machine.phase = PhaseMachine.Phase.NONE
			phase_changed.emit(machine.phase, previous)
	elif state == Session.State.LOADING and Session.is_host:
		# A match load (start or restart): the first round of a match; a restart begins a new cycle,
		# never in endless play (PBZ-070).
		machine.endless = false
		_host_begin_round(GameState.ids.round_serial > 0)


func _process(_delta: float) -> void:
	if not Session.is_in_session() or machine.phase == PhaseMachine.Phase.NONE:
		return
	if not Session.is_host:
		_track_local_end()
		return
	var now := Session.host_msec()
	if Session.is_frozen():
		if machine.pause(now):  # a host change in progress: the timer holds
			stats.pauses += 1
			publish()
		elif machine.hold(now):  # PBZ-097: so does the endless arena's stopwatch
			stats.holds += 1
			publish()
		return
	if machine.resume(now) or machine.release(now):
		publish()
	for _step in MAX_STEPS_PER_FRAME:
		if not _host_step(now):
			break


## Host: advances one phase when its timer ran out (LOADING: when the arena is ready). False when
## the phase continues or waits for a decision. A timed phase's successor starts at its exact
## deadline, so frame timing never stretches a round (and a hitch catches up).
func _host_step(now: float) -> bool:
	var start := now
	if machine.phase == PhaseMachine.Phase.LOADING:
		if not arena_ready.call():
			return false
	elif not machine.due(now):
		return false
	else:
		start = machine.ends_at
	return _host_advance(start)


## Host, developer action "end_phase" (PBZ-155, DEV-03; DevControl checked the host's developer
## mode and the requester; the menu asks first): a timed phase ends now and its successor begins as
## if its timer had run out (a round ending settles with its scores so far). Not while loading (the
## arena barrier), at the cycle results or in the endless arena (the host's decisions), nor during a
## host change.
func _dev_end_phase(_user: String, _args: Dictionary) -> String:
	var current := machine.phase
	if current not in [PhaseMachine.Phase.OVERVIEW, PhaseMachine.Phase.COUNTDOWN, PhaseMachine.Phase.COMBAT,
			PhaseMachine.Phase.RESULTS, PhaseMachine.Phase.SHOP]:
		return "Only a timed phase can end early (now: %s)." % PhaseMachine.NAMES[current]
	if Session.is_frozen() or machine.is_paused():
		return "A host change is in progress."
	if not _host_advance(Session.host_msec()):
		return "The phase could not end."
	DevControl.note("%s ended, now %s" % [PhaseMachine.NAMES[current], PhaseMachine.NAMES[machine.phase]])
	return ""


## Host, developer action "replay_round" (PBZ-155, DEV-03, PROCEDURAL_GENERATION.md §15 "regenerate in
## an authorized test context"): during the overview or the countdown (nothing of the round has been
## played or scored), the round returns to LOADING with a new arena (MatchArena: the developer's next
## arena seed when one is set, else a new random seed; the old arena resets like any replacement).
func _dev_replay_round(_user: String, _args: Dictionary) -> String:
	if machine.phase not in [PhaseMachine.Phase.OVERVIEW, PhaseMachine.Phase.COUNTDOWN]:
		return "Only before the round's combat (overview or countdown; now: %s)." % PhaseMachine.NAMES[machine.phase]
	if Session.is_frozen() or machine.is_paused():
		return "A host change is in progress."
	stats.replays += 1
	_host_enter(PhaseMachine.Phase.LOADING, Session.host_msec())
	DevControl.note("arena %d" % MatchArena.serial)
	return ""


## Host, PBZ-067 (ECO-08): the shop ends before its timer because every eligible player is ready
## (Shop decides): the next phase begins now. False outside an unpaused shop phase (a host change in
## progress holds it; the decision is made again once it ends).
func host_end_shop() -> bool:
	if not Session.is_host or machine.phase != PhaseMachine.Phase.SHOP or Session.is_frozen() or machine.is_paused():
		return false
	stats.shops_ended += 1
	AppLog.info("match", "Shop ended early with %.1f s left: every player is ready." % (machine.left_ms(Session.host_msec()) / 1000.0))
	return _host_advance(Session.host_msec())


## Host, PBZ-069 (GAME.md §3 step 10, §3 "Continuation", SES-08): the host's choice at the cycle
## results: another cycle with the same players. An ordinary shop comes first (the tenth map's
## reward is usable in the next round), then the next cycle's first map; builds and wallets stay,
## the finalized cycle stays (CycleResults) and the new cycle's scores start at 0 (ScoreLedger).
## Returns "" or why not.
func host_continue() -> String:
	if not Session.is_host:
		return "Only the host can choose what follows."
	if machine.phase != PhaseMachine.Phase.CYCLE_RESULTS or machine.endless or Session.is_frozen():
		return "The cycle is not over."
	stats.continuations += 1
	AppLog.info("match", "The host continues with another cycle of %d maps (cycle %d)." % [maps_per_cycle(), GameState.ids.cycle + 2])
	_host_enter(PhaseMachine.Phase.SHOP, Session.host_msec())
	return ""


## Host, PBZ-070 (GAME.md §3 step 10 and "Endless", SES-09, ECO-12): the host's choice at the cycle
## results: the endless arena with every build as it is. A new arena (LOADING, OVERVIEW, COUNTDOWN)
## leads to ENDLESS, which has no timer and never ends a round: nothing is settled, paid, finalized
## or bought (Economy.frozen; no shop), the finalized results stay; combat and respawns go on and
## scores count informally (a new cycle index, so the finalized cycle's rows are untouched). Only a
## return to the lobby ends it. Returns "" or why not.
func host_endless(arena: GenDescriptor = null) -> String:
	if not Session.is_host:
		return "Only the host can choose what follows."
	if machine.phase != PhaseMachine.Phase.CYCLE_RESULTS or machine.endless or Session.is_frozen():
		return "The cycle is not over."
	stats.endless += 1
	machine.endless = true
	MatchArena.endless_choice = arena.to_bytes() if arena != null else PackedByteArray()
	AppLog.info("match", "The host starts the endless arena (%s)." % _arena_choice_text(arena))
	_host_begin_round(true, Session.host_msec())
	return ""


## PBZ-071 (GAME.md §3 "Endless", SES-10): host only, while the endless arena is being played: a
## new arena (`arena`: a saved or entered seed's descriptor; null = a random seed) for everyone.
## A new round of the endless cycle begins (loading, overview, countdown, endless play): builds and
## money stay frozen exactly as they are, the finalized results are untouched, the old arena is
## freed like any round's. "" or why not.
func host_endless_arena(arena: GenDescriptor = null) -> String:
	if not Session.is_host:
		return "Only the host can change the endless arena."
	if not machine.endless or machine.phase != PhaseMachine.Phase.ENDLESS or Session.is_frozen():
		return "The endless arena can change only while it is being played."
	stats.endless_arenas += 1
	MatchArena.endless_choice = arena.to_bytes() if arena != null else PackedByteArray()
	AppLog.info("match", "The host changes the endless arena (%s)." % _arena_choice_text(arena))
	Session.system_message("The host is loading a new endless arena (%s)." % _arena_choice_text(arena))
	_host_begin_round(false, Session.host_msec())
	return ""


static func _arena_choice_text(arena: GenDescriptor) -> String:
	return "seed %s" % GenDescriptor.seed_text(arena.seed_value) if arena != null else "a random seed"


## The current shop follows the cycle's last map (the continuation shop, PBZ-069): the next round
## begins a new cycle.
func continues_cycle() -> bool:
	return machine.phase == PhaseMachine.Phase.SHOP and GameState.ids.round_in_cycle >= machine.maps - 1


## Host: the phase after the current one, from host ms `start`.
func _host_advance(start: float) -> bool:
	var next := PhaseMachine.following(machine.phase, machine.endless, GameState.ids.round_in_cycle, machine.maps)
	if next == PhaseMachine.Phase.NONE:
		return false
	if machine.phase == PhaseMachine.Phase.COMBAT:
		stats.rounds_ended += 1
		AppLog.info("match", "Round %d ended (round serial %d)." % [GameState.ids.round_in_cycle + 1, machine.round_id])
		round_ended.emit(machine.round_id)
	if next == PhaseMachine.Phase.LOADING:
		_host_begin_round(continues_cycle(), start)  # after the continuation shop: the next cycle's first map
	else:
		_host_enter(next, start)
	return true


## Host: the next round (GameState ids; `new_cycle` starts the next cycle at its first map), in
## LOADING from host ms `start` (default now).
func _host_begin_round(new_cycle: bool, start := NAN) -> void:
	var serial := GameState.host_begin_round(new_cycle)
	if serial <= 0:
		return
	stats.rounds += 1
	machine.maps = maps_per_cycle()
	AppLog.info("match", "Round %d of %d begins (cycle %d, round serial %d)." % [GameState.ids.round_in_cycle + 1, machine.maps,
		GameState.ids.cycle, serial])
	_host_enter(PhaseMachine.Phase.LOADING, start if not is_nan(start) else Session.host_msec())


func _host_enter(next: PhaseMachine.Phase, now: float) -> void:
	var previous := machine.phase
	machine.enter(next, GameState.round_id(), PhaseMachine.duration_of(next, Balance.active(), _timings()), now)
	_times_local = true
	stats.transitions += 1
	AppLog.info("match", "Phase -> %s" % machine.describe(now))
	phase_changed.emit(next, previous)
	publish()


## Test timings in effect (developer mode only, so a release build always runs the configured ones).
func _timings() -> Dictionary:
	return test_timings if not test_timings.is_empty() and MatchSetup.developer_mode() else {}


## A developer test timing in seconds by name (PBZ-179: "arena", the arena load timeout), else
## `default` (always outside developer mode).
func timing(timing_name: String, default: float) -> float:
	return float(_timings().get(timing_name, default))


## {overview, countdown, round, results, shop (seconds), maps, arena, respawn, protection (seconds)}
## from --phase-seconds=..., --cycle-maps=N, --arena-timeout=S, --respawn-seconds=S and
## --protection-seconds=S; malformed values are ignored.
static func timings_from_args(args: PackedStringArray) -> Dictionary:
	var out := {}
	for arg: String in args:
		if arg.begins_with("--phase-seconds="):
			var parts := arg.get_slice("=", 1).split(",")
			for i in mini(parts.size(), TIMING_NAMES.size()):
				var value := parts[i].strip_edges()
				if value.is_valid_float() and value.to_float() >= 0.0:
					out[TIMING_NAMES[i]] = value.to_float()
		elif arg.begins_with("--respawn-seconds="):  # PBZ-053
			var respawn := arg.get_slice("=", 1).strip_edges()
			if respawn.is_valid_float() and respawn.to_float() >= 0.0:
				out["respawn"] = respawn.to_float()
		elif arg.begins_with("--protection-seconds="):  # PBZ-055
			var protection := arg.get_slice("=", 1).strip_edges()
			if protection.is_valid_float() and protection.to_float() >= 0.0:
				out["protection"] = protection.to_float()
		elif arg.begins_with("--arena-timeout="):  # PBZ-179
			var timeout := arg.get_slice("=", 1).strip_edges()
			if timeout.is_valid_float() and timeout.to_float() >= 0.0:
				out["arena"] = timeout.to_float()
		elif arg.begins_with("--cycle-maps="):
			var maps := arg.get_slice("=", 1).strip_edges()
			if maps.is_valid_int():
				out["maps"] = clampi(maps.to_int(), 1, 100)
	return out


# --- Replication and recovery -------------------------------------------------------------------

## Client: the host's phase. Older serials (a late message) are ignored.
func _follow(data: Variant) -> void:
	if int(data.n) < machine.serial and not adopting:  # PBZ-117: never the first replication of a new host connection (GameSystem.adopting)
		return
	var previous := machine.phase
	var new_phase := int(data.n) != machine.serial
	machine.restore(data)
	_local_pause = false
	_local_end = NAN
	_local_hold = false
	_local_start = NAN
	if machine.has_deadline() and not machine.is_paused():
		_local_end = Time.get_ticks_msec() + float(data.l)  # until the host clock is known
	_track_local_end()
	if new_phase:
		phase_changed.emit(machine.phase, previous)


## Client: keeps the phase's end in this PC's clock while the host clock is known; during its own
## freeze (host lost or changing) the time left holds here, and it is what this peer continues
## from if it takes over.
func _track_local_end() -> void:
	if not machine.has_deadline():
		_track_local_start()
		return
	if Session.is_frozen():
		if not machine.is_paused() and not is_nan(_local_end):
			machine.paused_left = clampf(_local_end - Time.get_ticks_msec(), 0.0, float(machine.duration_ms))
			_local_pause = true
		return
	if _local_pause:
		_local_pause = false  # the host's own deadline again (it kept running, or a new host sends its own)
		machine.paused_left = -1.0
	if not machine.is_paused() and Session.host_clock.is_ready():
		_local_end = machine.ends_at - Session.host_clock.offset()


## PBZ-097, client: the start of a phase without a deadline in this PC's clock while the host clock
## is known and the host's stopwatch runs; during this peer's own freeze the stopwatch holds here,
## and it is what this peer continues from if it takes over.
func _track_local_start() -> void:
	if Session.is_frozen():
		if machine.held_ms < 0.0 and not is_nan(_local_start):
			machine.held_ms = machine.base_ms + maxf(0.0, Time.get_ticks_msec() - _local_start)
			_local_hold = true
		return
	if _local_hold:
		_local_hold = false  # the host's own stopwatch again (it kept running, or a new host sends its own)
		machine.held_ms = -1.0
	if machine.held_ms < 0.0 and Session.host_clock.is_ready():
		_local_start = machine.started_at - Session.host_clock.offset()


## PBZ-097: ms the phase has run by this peer's own estimate (a held stopwatch or paused timer, or
## the start or end in its clock), NAN when unknown.
func _local_elapsed() -> float:
	if machine.has_deadline():
		var left := _local_left()
		return NAN if is_nan(left) else float(machine.duration_ms) - left
	if machine.held_ms >= 0.0:
		return machine.held_ms
	return machine.base_ms + maxf(0.0, Time.get_ticks_msec() - _local_start) if not is_nan(_local_start) else NAN


## ms left by this peer's own estimate (a paused timer, or the end in its clock), NAN when unknown.
func _local_left() -> float:
	if not machine.has_deadline():
		return NAN
	if machine.is_paused():
		return machine.paused_left
	return maxf(0.0, _local_end - Time.get_ticks_msec()) if not is_nan(_local_end) else NAN


## The new host (transfer or migration): `data` is the previous host's captured phase. The phase
## continues with the time this peer knew was left when the session froze (its replica, if as new
## or newer); otherwise with the captured time left. The timer stays paused until the freeze ends.
func _take_over(data: Variant) -> void:
	var left := NAN
	var elapsed := NAN
	if machine.serial >= int(data.n) and machine.phase != PhaseMachine.Phase.NONE:
		left = _local_left()
		elapsed = _local_elapsed()
		if machine.serial == int(data.n):
			var kept := machine.paused_left
			var kept_held := machine.held_ms
			machine.restore(data)
			machine.paused_left = kept
			machine.held_ms = kept_held
		if is_nan(left) and machine.serial == int(data.n):
			left = float(data.l)
	else:
		machine.restore(data)
		left = float(data.l)
	if is_nan(elapsed) and machine.held_ms >= 0.0:
		elapsed = machine.held_ms
	stats.takeovers += 1
	_adopt_clock(left, machine.duration_ms, elapsed)
	AppLog.info("match", "Phase continues after the host change: %s" % machine.describe(Session.host_msec()))


## Host: the machine's times in this peer's clock, `left` ms remaining (NAN: the whole phase),
## paused until the session's freeze ends. PBZ-097: a phase without a deadline continues its
## stopwatch from `elapsed` ms (NAN: from 0), held until the freeze ends.
func _adopt_clock(left: float, duration: int, elapsed := NAN) -> void:
	_times_local = true
	_local_end = NAN
	_local_pause = false
	_local_start = NAN
	_local_hold = false
	var now := float(Time.get_ticks_msec())
	if duration < 0:
		machine.started_at = now
		machine.ends_at = now
		machine.paused_left = -1.0
		machine.base_ms = maxf(0.0, elapsed) if is_finite(elapsed) else 0.0
		machine.held_ms = machine.base_ms
		return
	machine.held_ms = -1.0
	var value := clampf(left if not is_nan(left) else float(duration), 0.0, float(duration))
	machine.paused_left = value
	machine.ends_at = now + value
	machine.started_at = machine.ends_at - float(duration)
