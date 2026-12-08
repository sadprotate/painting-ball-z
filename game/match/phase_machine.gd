class_name PhaseMachine
extends RefCounted
## PBZ-051 (GAME.md §3, BALANCE.md §2, SES-01, SES-02; match.md "Match phases"): the match phase of
## one session as plain data, with its transitions and timer on host milliseconds, so it is tested
## without a match. MatchPhases (autoload) owns one on every peer: the host advances it, clients
## follow its replication.
##
## One round: LOADING (the arena is prepared and every peer loads it; PBZ-179) -> OVERVIEW (the
## 20 s cinematic) -> COUNTDOWN (3 s) -> COMBAT (180 s of play) -> RESULTS (the frozen round score)
## -> SHOP (up to 90 s) -> LOADING of the next round. After the cycle's last map, RESULTS leads to
## CYCLE_RESULTS, which waits for the host's choice (PBZ-068/069). An endless arena (PBZ-070) runs
## LOADING -> OVERVIEW -> COUNTDOWN -> ENDLESS without a timer. There is no initial shop: a match
## starts with LOADING. Players move, fire and score only in the LIVE phases.
##
## Timer: `ends_at` is a host-clock deadline; while a recovery freezes the session the timer is
## paused (`paused_left`) and resumes with the time it had left, so a host change neither restarts
## nor skips a phase.
## PBZ-097: a phase without a deadline (ENDLESS) has a stopwatch instead: `base_ms` run before
## `started_at`, held while a recovery freezes the session (`held_ms`) and continued, not restarted,
## by a new host (whose clock may be younger than the phase: stamps never go below 0). The arena
## clock of moving platforms (MatchPhases.arena_ms) is the live phase's elapsed time.

enum Phase { NONE, LOADING, OVERVIEW, COUNTDOWN, COMBAT, RESULTS, SHOP, CYCLE_RESULTS, ENDLESS }
const NAMES: Array[String] = ["none", "loading", "overview", "countdown", "combat", "results", "shop", "cycle results", "endless"]
## Phases in which players move, fire and score.
const LIVE: Array[Phase] = [Phase.COMBAT, Phase.ENDLESS]
const MAX_SERIAL := 1 << 40
## One day: far beyond any configured phase; bounds hostile or corrupt durations.
const MAX_DURATION_MS := 86400000
## Bound on replicated host-clock stamps (about 35 years of uptime).
const MAX_STAMP_MS := 1 << 40
const NO_DEADLINE := -1

var phase := Phase.NONE
## Phase entries in this session (monotonic, also across a return to the lobby): replication and
## recovery order.
var serial := 0
## GameState round serial of this phase (0 before the first round).
var round_id := 0
## Maps in the current cycle (the host's configuration, for every peer's display).
var maps := 10
## Endless arena (PBZ-070): its countdown leads to ENDLESS instead of COMBAT.
var endless := false
## Planned length (ms); NO_DEADLINE for phases that wait for an event or a decision.
var duration_ms := NO_DEADLINE
## Host ms at which the phase began and ends (`ends_at` counts while the timer runs).
var started_at := 0.0
var ends_at := 0.0
## ms left while the timer is paused (recovery freeze); -1 while it runs.
var paused_left := -1.0
## PBZ-097: ms elapsed while the stopwatch of a phase without a deadline is held (recovery freeze);
## -1 while it runs.
var held_ms := -1.0
## PBZ-097: ms the stopwatch had run when it (re)started at `started_at` (0 for deadline phases).
var base_ms := 0.0


## Host: enters `next` at host ms `now` for `duration` ms (NO_DEADLINE: no timer).
func enter(next: Phase, round_serial: int, duration: int, now: float) -> void:
	phase = next
	serial = mini(serial + 1, MAX_SERIAL)
	round_id = round_serial
	duration_ms = mini(duration, MAX_DURATION_MS) if duration >= 0 else NO_DEADLINE
	started_at = now
	ends_at = now + maxi(duration_ms, 0)
	paused_left = -1.0
	held_ms = -1.0
	base_ms = 0.0


func has_deadline() -> bool:
	return duration_ms >= 0


func is_live() -> bool:
	return phase in LIVE


func is_paused() -> bool:
	return paused_left >= 0.0


## ms left at host ms `now`: INF without a deadline, NAN when `now` is unknown (a client before
## the host clock is ready), never more than the phase's length.
func left_ms(now: float) -> float:
	if not has_deadline():
		return INF
	if is_paused():
		return paused_left
	if is_nan(now):
		return NAN
	return clampf(ends_at - now, 0.0, float(duration_ms))


## Host: the timer ran out.
func due(now: float) -> bool:
	return has_deadline() and not is_paused() and now >= ends_at


## Holds the timer with `left` ms remaining (default: what is left at `now`). False when already
## paused or without a deadline.
func pause(now: float, left := NAN) -> bool:
	if is_paused() or not has_deadline():
		return false
	var value := left if not is_nan(left) else (ends_at - now if not is_nan(now) else float(duration_ms))
	paused_left = clampf(value, 0.0, float(duration_ms))
	return true


## Restarts a paused timer at host ms `now` with the time it had left. False when it was running.
func resume(now: float) -> bool:
	if not is_paused():
		return false
	ends_at = now + paused_left
	started_at = ends_at - float(duration_ms)
	paused_left = -1.0
	return true


## PBZ-097: ms the phase has run at host ms `now`, without the time a recovery froze it: the length
## less the time left (deadline phases), else the held stopwatch or `base_ms` plus `now` less
## `started_at`; NAN when `now` is unknown.
func elapsed_ms(now: float) -> float:
	if has_deadline():
		var left := left_ms(now)
		return NAN if is_nan(left) else float(duration_ms) - left
	if held_ms >= 0.0:
		return held_ms
	if is_nan(now):
		return NAN
	return base_ms + maxf(0.0, now - started_at)


## PBZ-097: host ms at which the phase would have begun had no recovery frozen it (may lie before
## this host's clock began): live play's start for shot stamps (MatchPhases.fire_allowed).
func began_at() -> float:
	return started_at - base_ms


## PBZ-097: holds the stopwatch of a phase without a deadline at `elapsed` ms (default: what ran by
## host ms `now`), a recovery freeze (deadline phases pause()). False with a deadline or when held.
func hold(now: float, elapsed := NAN) -> bool:
	if has_deadline() or held_ms >= 0.0:
		return false
	var value := elapsed if not is_nan(elapsed) else (elapsed_ms(now) if not is_nan(now) else base_ms)
	held_ms = clampf(value, 0.0, float(MAX_STAMP_MS))
	return true


## PBZ-097: restarts a held stopwatch at host ms `now` with the time it had run (`base_ms`). False
## when it was running.
func release(now: float) -> bool:
	if held_ms < 0.0:
		return false
	started_at = maxf(0.0, now)
	ends_at = started_at
	base_ms = held_ms
	held_ms = -1.0
	return true


## The phase after `current` when its timer runs out (or LOADING's arena is ready). NONE: the
## phase waits for a decision (CYCLE_RESULTS, ENDLESS) or no match runs. RESULTS of map
## `round_in_cycle` (0-based) leads to the shop, or after the last map to CYCLE_RESULTS.
static func following(current: Phase, is_endless: bool, round_in_cycle: int, cycle_maps: int) -> Phase:
	match current:
		Phase.LOADING:
			return Phase.OVERVIEW
		Phase.OVERVIEW:
			return Phase.COUNTDOWN
		Phase.COUNTDOWN:
			return Phase.ENDLESS if is_endless else Phase.COMBAT
		Phase.COMBAT:
			return Phase.RESULTS
		Phase.RESULTS:
			return Phase.SHOP if round_in_cycle + 1 < cycle_maps else Phase.CYCLE_RESULTS
		Phase.SHOP:
			return Phase.LOADING
	return Phase.NONE


## Planned length (ms) of `p` from the configuration (BALANCE.md §2), or from `overrides` (seconds
## by name: overview, countdown, round, results, shop; developer test timings). NO_DEADLINE for
## phases without a timer: LOADING (the arena barrier and its timeout, PBZ-179), CYCLE_RESULTS and
## ENDLESS.
static func duration_of(p: Phase, b: BalanceConfig, overrides: Dictionary = {}) -> int:
	var seconds := -1.0
	match p:
		Phase.OVERVIEW:
			seconds = float(overrides.get("overview", b.overview_seconds))
		Phase.COUNTDOWN:
			seconds = float(overrides.get("countdown", b.start_countdown_seconds))
		Phase.COMBAT:
			seconds = float(overrides.get("round", b.round_seconds))
		Phase.RESULTS:
			seconds = float(overrides.get("results", b.results_seconds))
		Phase.SHOP:
			seconds = float(overrides.get("shop", b.shop_max_seconds))
	if seconds < 0.0 or is_nan(seconds):
		return NO_DEADLINE
	return mini(roundi(seconds * 1000.0), MAX_DURATION_MS)


## Wire form at host ms `now`: {p phase, n serial, r round, m maps, x endless, d duration ms,
## s start and e end (host ms), l ms left (-1 without a deadline), z paused; PBZ-097, the stopwatch
## of a phase without a deadline: a held ms (-1: running, or a deadline phase), b ms run before `s`
## (0 for a deadline phase)}.
func capture(now: float) -> Dictionary:
	var left := left_ms(now)
	return {p = int(phase), n = serial, r = round_id, m = maps, x = endless, d = duration_ms,
		s = clampi(roundi(started_at), 0, MAX_STAMP_MS), e = clampi(roundi(ends_at), 0, MAX_STAMP_MS),
		l = roundi(left) if is_finite(left) else (duration_ms if has_deadline() else NO_DEADLINE), z = is_paused(),
		a = clampi(roundi(held_ms), 0, MAX_STAMP_MS) if held_ms >= 0.0 and not has_deadline() else -1,
		b = clampi(roundi(base_ms), 0, MAX_STAMP_MS) if not has_deadline() else 0}


static func validate(data: Variant) -> String:
	if not data is Dictionary:
		return "phase state is not a dictionary"
	var d := data as Dictionary
	for key: String in ["p", "n", "r", "m", "d", "s", "e", "l"]:
		if typeof(d.get(key)) != TYPE_INT:
			return "phase field '%s' missing or not an integer" % key
	for key: String in ["x", "z"]:
		if typeof(d.get(key)) != TYPE_BOOL:
			return "phase field '%s' missing or not a boolean" % key
	if int(d.p) < 0 or int(d.p) >= NAMES.size():
		return "unknown phase"
	if int(d.n) < 0 or int(d.n) > MAX_SERIAL or int(d.r) < 0 or int(d.r) > MAX_SERIAL or int(d.m) < 1 or int(d.m) > 100:
		return "phase identity out of range"
	if int(d.d) < NO_DEADLINE or int(d.d) > MAX_DURATION_MS or int(d.s) < 0 or int(d.s) > MAX_STAMP_MS \
			or int(d.e) < 0 or int(d.e) > MAX_STAMP_MS:
		return "phase timer out of range"
	if int(d.d) == NO_DEADLINE and (int(d.l) != NO_DEADLINE or bool(d.z)):
		return "a phase without a deadline has no time left"
	if int(d.d) >= 0 and (int(d.l) < 0 or int(d.l) > int(d.d)):
		return "phase time left out of range"
	if d.has("a") and (typeof(d.a) != TYPE_INT or int(d.a) < -1 or int(d.a) > MAX_STAMP_MS or (int(d.d) >= 0 and int(d.a) != -1)):
		return "phase stopwatch out of range"
	if d.has("b") and (typeof(d.b) != TYPE_INT or int(d.b) < 0 or int(d.b) > MAX_STAMP_MS or (int(d.d) >= 0 and int(d.b) != 0)):
		return "phase stopwatch out of range"
	return ""


## Adopts validated wire data as sent (host clock); false (unchanged) when it is invalid.
func restore(data: Variant) -> bool:
	if validate(data) != "":
		return false
	phase = int(data.p) as Phase
	serial = int(data.n)
	round_id = int(data.r)
	maps = int(data.m)
	endless = bool(data.x)
	duration_ms = int(data.d)
	started_at = float(data.s)
	ends_at = float(data.e)
	paused_left = float(data.l) if bool(data.z) else -1.0
	held_ms = float(data.a) if int(data.get("a", -1)) >= 0 else -1.0
	base_ms = float(data.get("b", 0))
	return true


## Back to no match (session end). The serial restarts with the session.
func reset() -> void:
	phase = Phase.NONE
	serial = 0
	round_id = 0
	maps = 10
	endless = false
	duration_ms = NO_DEADLINE
	started_at = 0.0
	ends_at = 0.0
	paused_left = -1.0
	held_ms = -1.0
	base_ms = 0.0


static func name_of(p: int) -> String:
	return NAMES[p] if p >= 0 and p < NAMES.size() else "unknown"


## "combat #7 r3 · 141.2 s left" for F3 and logs.
func describe(now: float) -> String:
	var left := left_ms(now)
	var timer := "no timer" if not has_deadline() else ("%.1f s left%s" % [left / 1000.0, " (paused)" if is_paused() else ""] if is_finite(left) else "time unknown")
	return "%s #%d r%d · %s" % [name_of(phase), serial, round_id, timer]
