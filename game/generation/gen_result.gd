class_name GenResult
extends RefCounted
## PBZ-076 (PROCEDURAL_GENERATION.md §2.3, GEN-04; generation.md "Generation stages, retries and
## failure reporting"): the outcome of generating (or reproducing) one arena. A generated arena is
## either a validated candidate (GENERATED) or the deterministic fallback derived from the same seed
## (FALLBACK); FAILED means neither passed, or the request could not be honoured: the caller returns
## to a recoverable state and reports `error`. The seed is never silently substituted.

enum Status { GENERATED, FALLBACK, FAILED }

## Player-facing texts (announced by the arena flow to every player, PBZ-088/PBZ-089).
const FALLBACK_NOTICE := "This seed's arena failed its checks, so its simpler fallback layout is used."
const FAILURE_NOTICE := "The arena could not be generated from this seed."

var status := Status.FAILED
## The resolved descriptor (attempt, fallback flag, signature) when generated; the request otherwise.
var descriptor: GenDescriptor
var definition := {}
var error := ""
## Every rejected candidate: {attempt, fallback, stage, reason}, in the order they ran.
var rejections: Array[Dictionary] = []
## Stage runs over all attempts, total work spent, and the accepted attempt's diagnostics.
var stage_runs := 0
var work_spent := 0
var stage_work := {}
var stream_draws := {}
var notes: PackedStringArray = []
## PBZ-087 diagnostics: the wall time of the generate()/reproduce() call (µs), set by the caller
## that timed it (ArenaLoader, GenSweep; 0 = not timed): generation code reads no clock at all
## (test_gen_streams), so time can never influence an arena. Work units of each candidate run, in
## the order they ran (deterministic).
var elapsed_usec := 0
var candidate_work := PackedInt64Array()


func ok() -> bool:
	return status != Status.FAILED


func describe() -> String:
	match status:
		Status.GENERATED:
			return "generated: candidate %d after %d rejection(s)" % [descriptor.attempt, rejections.size()]
		Status.FALLBACK:
			return "fallback after %d rejected candidate(s)" % rejections.size()
	return "failed: %s" % error


## The player-facing notice for this result: FALLBACK_NOTICE, FAILURE_NOTICE or "" (generated).
func notice() -> String:
	match status:
		Status.FALLBACK:
			return FALLBACK_NOTICE
		Status.FAILED:
			return FAILURE_NOTICE
	return ""


## Rejections per stage, in the order stages first rejected: [[stage, count], …].
func rejections_by_stage() -> Array:
	var out: Array = []
	for r in rejections:
		var found := false
		for entry: Array in out:
			if entry[0] == r.stage:
				entry[1] = int(entry[1]) + 1
				found = true
				break
		if not found:
			out.append([r.stage, 1])
	return out


## One line for F3 and the log: "seed 0000-0000-0001R · 4 players · candidate 2 (2 rejected:
## spawns ×1, reach ×1) · work 412 k · 182 ms" (failed: the error instead of the candidate; the
## time only when the caller timed the call).
func summary() -> String:
	var outcome := ""
	match status:
		Status.GENERATED:
			outcome = "candidate %d" % descriptor.attempt
		Status.FALLBACK:
			outcome = "FALLBACK"
		Status.FAILED:
			outcome = "FAILED: %s" % error
	if not rejections.is_empty():
		var parts: PackedStringArray = []
		for entry: Array in rejections_by_stage():
			parts.append("%s ×%d" % [entry[0], entry[1]])
		outcome += " (%d rejected: %s)" % [rejections.size(), ", ".join(parts)]
	var seed_text := GenDescriptor.seed_text(descriptor.seed_value) if descriptor != null else "none"
	var players := descriptor.players if descriptor != null else 0
	var timed := (" · %.0f ms" % (elapsed_usec / 1000.0)) if elapsed_usec > 0 else ""
	return "seed %s · %d players · %s · work %d k%s" % [seed_text, players, outcome, roundi(work_spent / 1000.0), timed]


## The full diagnostic report (F5 and the log): the summary, every rejection with its candidate's
## work, the accepted candidate's stage notes and work per stage.
func report() -> PackedStringArray:
	var lines: PackedStringArray = [summary()]
	for k in rejections.size():
		var r: Dictionary = rejections[k]
		lines.append("  rejected %s · %s: %s (work %d)" % ["fallback" if r.fallback else "candidate %d" % r.attempt, r.stage, r.reason,
			candidate_work[k] if k < candidate_work.size() else 0])
	for note in notes:
		lines.append("  %s" % note)
	if not stage_work.is_empty():
		var work: PackedStringArray = []
		for stage: String in stage_work:
			work.append("%s %d" % [stage, int(stage_work[stage])])
		lines.append("  work: %s" % ", ".join(work))
	return lines


## One line per rejection, for diagnostics: "candidate 2 · spawns: no reachable exit".
func rejection_lines() -> PackedStringArray:
	var lines: PackedStringArray = []
	for r in rejections:
		lines.append("%s · %s: %s" % ["fallback" if r.fallback else "candidate %d" % r.attempt, r.stage, r.reason])
	return lines
