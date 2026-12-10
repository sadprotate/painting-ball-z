class_name CombatScoring
extends RefCounted
## PBZ-050 (BALANCE.md §7, CMB-19, SCORE-01; combat.md "Score events"), host: the configured points
## of combat outcomes, as parts (BalanceIds.ScoreEvent -> points, BalanceConfig.score_for):
## - an enemy hit: HIT, plus HEADSHOT_BONUS for a head hit, DOUBLE_HIT when its chain reaches 2 hits,
##   TRIPLE_HIT at 3, DOUBLE_HEADSHOT when its consecutive headshots reach 2;
## - a credited elimination: DIRECT_ELIMINATION (five hits or three headshots) or
##   ENVIRONMENTAL_ELIMINATION (ring-out), never both for one life, plus DOUBLE_KILL for the actor's
##   second credited elimination within `multi_kill_window` of the previous one and TRIPLE_KILL for
##   the third; later ones earn no further multi-kill bonus. The multi-kill run ends after the window
##   without a credited elimination, at the actor's death and at the round's end.
## Friendly, self, stale and missed shots and uncredited deaths have no parts. Money and aura are
## separate (PBZ-058 onwards). Pure: times in host milliseconds, so it is tested without a match.

var window_ms := 5000.0
var _multi: Dictionary = {}  # actor -> {last (host ms of its last credited elimination), count}


func _init(window_seconds := 5.0) -> void:
	window_ms = maxf(0.0, window_seconds) * 1000.0


## The parts of one enemy hit, from its chain after the hit (AccuracyChains: hits, heads).
static func hit_parts(chain: Dictionary, head: bool, b: BalanceConfig) -> Dictionary:
	var parts := {BalanceIds.ScoreEvent.HIT: b.score_for(BalanceIds.ScoreEvent.HIT)}
	if head:
		parts[BalanceIds.ScoreEvent.HEADSHOT_BONUS] = b.score_for(BalanceIds.ScoreEvent.HEADSHOT_BONUS)
	match int(chain.get("hits", 0)):
		2: parts[BalanceIds.ScoreEvent.DOUBLE_HIT] = b.score_for(BalanceIds.ScoreEvent.DOUBLE_HIT)
		3: parts[BalanceIds.ScoreEvent.TRIPLE_HIT] = b.score_for(BalanceIds.ScoreEvent.TRIPLE_HIT)
	if head and int(chain.get("heads", 0)) == 2:
		parts[BalanceIds.ScoreEvent.DOUBLE_HEADSHOT] = b.score_for(BalanceIds.ScoreEvent.DOUBLE_HEADSHOT)
	return parts


## The parts of a credited elimination by `actor` at host time `now`: `kind` (DIRECT_ELIMINATION or
## ENVIRONMENTAL_ELIMINATION) and the multi-kill bonus it reaches. Advances the actor's run.
func kill_parts(actor: String, kind: BalanceIds.ScoreEvent, now: float, b: BalanceConfig) -> Dictionary:
	var parts := {kind: b.score_for(kind)}
	var run: Dictionary = _multi.get(actor, {})
	var count := 1
	if not run.is_empty() and now - float(run.last) <= window_ms:
		count = int(run.count) + 1
	_multi[actor] = {last = now, count = count}
	match count:
		2: parts[BalanceIds.ScoreEvent.DOUBLE_KILL] = b.score_for(BalanceIds.ScoreEvent.DOUBLE_KILL)
		3: parts[BalanceIds.ScoreEvent.TRIPLE_KILL] = b.score_for(BalanceIds.ScoreEvent.TRIPLE_KILL)
	return parts


## The actor's credited eliminations in its current multi-kill run (0 when none).
func run_of(actor: String) -> int:
	return int(_multi.get(actor, {}).get("count", 0))


## The actor died: its multi-kill run ends.
func end_actor(actor: String) -> void:
	_multi.erase(actor)


## Round end or reset: every run ends.
func clear() -> void:
	_multi.clear()


static func total(parts: Dictionary) -> int:
	var sum := 0
	for kind: Variant in parts:
		sum += int(parts[kind])
	return sum
