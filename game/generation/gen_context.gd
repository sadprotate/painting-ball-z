class_name GenContext
extends RefCounted
## PBZ-076 (PROCEDURAL_GENERATION.md §3, GEN-04; generation.md "Generation stages, retries and
## failure reporting"): the state of one candidate attempt (or of the fallback) while the stages run.
## Created fresh for every attempt, so nothing a rejected candidate built leaks into the next.
## `definition` is the arena definition being built: plain data only (no nodes, resources or
## callables), signed with CanonicalWriter when the candidate passes.

var descriptor: GenDescriptor
var attempt := 0
var fallback := false
var streams: GenStreams
var definition := {}
## The generation profile's values (BalanceConfig.generation_values()): stages read configuration
## only from here, so what they build always matches the profile digest the request was checked
## against.
var values := {}
var stage := ""
## Work units left (PBZ-076 bound): stages spend them in content-dependent loops.
var work_left := 0
var work_budget := 0
## Work spent per stage (diagnostics, deterministic).
var stage_work := {}
## Short deterministic notes stages leave for diagnostics (never part of the definition).
var notes: PackedStringArray = []
## PBZ-086: derived data of this candidate that later stages reuse (the walk grid, the route
## graph), never part of the definition; a fresh context per attempt, so nothing leaks.
var cache := {}


static func create(for_descriptor: GenDescriptor, attempt_index: int, is_fallback: bool, budget: int) -> GenContext:
	var ctx := GenContext.new()
	ctx.descriptor = for_descriptor
	ctx.attempt = attempt_index
	ctx.fallback = is_fallback
	ctx.streams = GenStreams.for_attempt(for_descriptor, attempt_index, is_fallback)
	ctx.work_budget = budget
	ctx.work_left = budget
	return ctx


## The named random stream (GenStreams.NAMES) of this attempt.
func rng(stream_name: String) -> GenRandom:
	return streams.stream(stream_name)


## Spends `units` of work; false once the budget is exhausted (the stage should then return a
## rejection; the pipeline rejects the candidate anyway).
func work(units := 1) -> bool:
	work_left -= units
	stage_work[stage] = int(stage_work.get(stage, 0)) + units
	return work_left >= 0


func exhausted() -> bool:
	return work_left < 0


func note(text: String) -> void:
	if notes.size() < ArenaGenerator.MAX_NOTES:
		notes.append(text.left(ArenaGenerator.MAX_REASON))
