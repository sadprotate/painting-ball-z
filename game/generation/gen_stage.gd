class_name GenStage
extends RefCounted
## PBZ-076 (PROCEDURAL_GENERATION.md §3, GEN-04; generation.md "Generation stages, retries and
## failure reporting"): one step of the arena generation pipeline (selection, terrain, structures,
## features, spawns, objectives, loot, validation). A stage reads the context's descriptor and named
## random streams, adds plain data to `ctx.definition` and returns "" to continue or a short
## rejection reason, which rejects the whole candidate. A stage spends `ctx.work()` in every loop
## whose length depends on generated content, so the pipeline's work budget bounds it.
## Stages hold no state between runs: every candidate attempt gets a fresh context.

var stage_name := ""
var _body: Callable


## A stage from a callable `func(ctx: GenContext) -> String` (tests and small stages).
static func of(name: String, body: Callable) -> GenStage:
	var stage := GenStage.new()
	stage.stage_name = name
	stage._body = body
	return stage


## Override in a stage class, or supply a body with of().
func run(ctx: GenContext) -> String:
	if _body.is_valid():
		return str(_body.call(ctx))
	return "stage %s has no body" % stage_name
