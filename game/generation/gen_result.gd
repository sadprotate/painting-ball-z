class_name GenResult
extends RefCounted
## PBZ-076 (PROCEDURAL_GENERATION.md §2.3, GEN-04; generation.md "Generation stages, retries and
## failure reporting"): the outcome of generating (or reproducing) one arena. A generated arena is
## either a validated candidate (GENERATED) or the deterministic fallback derived from the same seed
## (FALLBACK); FAILED means neither passed, or the request could not be honoured: the caller returns
## to a recoverable state and reports `error`. The seed is never silently substituted.

enum Status { GENERATED, FALLBACK, FAILED }

## Player-facing texts (announced by the arena flow, PBZ-087/PBZ-089).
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


func ok() -> bool:
	return status != Status.FAILED


func describe() -> String:
	match status:
		Status.GENERATED:
			return "generated: candidate %d after %d rejection(s)" % [descriptor.attempt, rejections.size()]
		Status.FALLBACK:
			return "fallback after %d rejected candidate(s)" % rejections.size()
	return "failed: %s" % error


## One line per rejection, for diagnostics: "candidate 2 · spawns: no reachable exit".
func rejection_lines() -> PackedStringArray:
	var lines: PackedStringArray = []
	for r in rejections:
		lines.append("%s · %s: %s" % ["fallback" if r.fallback else "candidate %d" % r.attempt, r.stage, r.reason])
	return lines
