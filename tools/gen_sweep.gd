extends SceneTree
## PBZ-087 development tool (PROCEDURAL_GENERATION.md §16 "Suggested initial large sweep",
## generation.md "Rejections, fallback and diagnostics"): generates many seeds through the standard
## pipeline, headless, and reports statuses, retries, rejection reasons by stage, fallbacks and
## failures with their seeds, time per arena (mean, 95th percentile, worst) and work per stage.
## Usage:
##   godot --headless --path . -s res://tools/gen_sweep.gd -- --provider=none --profile=dev9
##       [--seeds=1000] [--first-seed=1] [--families=all|open,city,…] [--players=2-8]
## Seeds are first-seed, first-seed + 1, …; players cycle through the range (2–8 by default);
## families listed are forced one at a time by topology weight (all: the profile's own weights,
## one mixed sweep). Exit code 1 when an arena failed (FAILED), 0 otherwise.
## PBZ-093: `--gravity=<multiplier>` forces one entry of the gravity table (gravity weights one-hot;
## the arenas then differ from the standard profile's); default: the profile's own gravity weights.
## PBZ-104: `--portals=on|heavy` forces portals into every arena (portal_chance 1; heavy: every
## arena with portals portal-heavy, portal_heavy_chance 1); default: the profile's own chances.
## PBZ-157 (PERF-07, GEN-01, GEN-04):
##   --order=reverse        seeds from the last to the first (each keeps its player count): an
##                          arena must not depend on what was generated before it;
##   --reproduce=on         every accepted arena is rebuilt from its resolved descriptor on a second
##                          generator, as a client does, and its signature compared;
##   --force-fallback=on    a first stage rejects every candidate (forced exhaustion): every arena
##                          must come from the deterministic fallback of its own seed;
##   --signatures=<file>    writes one identity line per arena ("family seed players status
##                          attempt signature", sorted);
##   --compare=<file>       compares this sweep's identity lines with a file written by another
##                          process (or order, or machine) and lists differences;
##   --stage-times=on       times every stage (wall time per arena; the arenas are unchanged);
##   --details=<n>          prints the full report (every candidate and its rejection) of the
##                          first n arenas with rejected candidates.
## Exit code 1 also when a reproduction failed or the comparison found a difference.

const SLOWEST := 5


func _init() -> void:
	var args := {}
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--") and arg.contains("="):
			args[arg.get_slice("=", 0).trim_prefix("--")] = arg.get_slice("=", 1)
	var seeds := maxi(int(args.get("seeds", "1000")), 1)
	var first := int(args.get("first-seed", "1"))
	var players_range := str(args.get("players", "2-8")).split("-")
	var low := clampi(int(players_range[0]), 2, 8)
	var high := clampi(int(players_range[-1]), low, 8)
	var families: PackedStringArray = ["all"] if str(args.get("families", "all")) == "all" else str(args["families"]).split(",")
	var cfg := Balance.active()
	var saved := cfg.topology_weights
	var saved_gravity := cfg.gravity_weights
	var saved_portals := [cfg.portal_chance, cfg.portal_heavy_chance]
	var portals := str(args.get("portals", ""))
	if portals != "":
		if portals not in ["on", "heavy"]:
			push_error("--portals must be on or heavy")
			quit(2)
			return
		cfg.portal_chance = 1.0
		cfg.portal_heavy_chance = 1.0 if portals == "heavy" else 0.0
	if args.has("gravity"):
		var band := cfg.gravity_multipliers.find(float(args["gravity"]))
		if band < 0:
			push_error("gravity %s is not in the table %s" % [args["gravity"], cfg.gravity_multipliers])
			quit(2)
			return
		var forced := PackedFloat64Array()
		forced.resize(cfg.gravity_multipliers.size())
		forced.fill(0.0)
		forced[band] = 1.0
		cfg.gravity_weights = forced
	var forced := str(args.get("force-fallback", "")) == "on"
	var options := {reverse = str(args.get("order", "")) == "reverse", signatures = args.has("signatures") or args.has("compare"),
		stage_times = str(args.get("stage-times", "")) == "on", details = maxi(int(args.get("details", "0")), 0)}
	var all_lines: PackedStringArray = []
	var failures := 0
	for family in families:
		if family != "all":
			var index := GenTopologyStage.FAMILY_IDS.find(family)
			if index < 0:
				push_error("unknown family %s" % family)
				continue
			var weights := PackedFloat64Array()
			weights.resize(GenTopologyStage.FAMILY_IDS.size())
			weights.fill(0.0)
			weights[index] = 1.0
			cfg.topology_weights = weights
		if str(args.get("reproduce", "")) == "on":
			options["reproducer"] = _generator(forced)
		var sweep := GenSweep.run(_generator(forced), first, seeds, low, high, options)
		failures += sweep.failed + sweep.reproduce_failed
		print(sweep.report(family + (" gravity ×%s" % args["gravity"] if args.has("gravity") else "") + (" portals %s" % portals if portals != "" else "")
			+ (" forced fallback" if forced else "") + (" reverse order" if options.reverse else ""), SLOWEST))
		print(sweep.play_report(cfg.generation_values(), cfg.move_speed))  # PBZ-162: what players get
		for detail in sweep.details:
			print("  rejected candidates of %s" % detail.replace("\n", "\n    "))
		for line in sweep.signature_lines:
			all_lines.append("%s %s" % [family, line])
		cfg.topology_weights = saved
	cfg.gravity_weights = saved_gravity
	cfg.portal_chance = saved_portals[0]
	cfg.portal_heavy_chance = saved_portals[1]
	all_lines.sort()
	if args.has("signatures"):
		var out := FileAccess.open(str(args["signatures"]), FileAccess.WRITE)
		if out == null:
			push_error("cannot write %s" % args["signatures"])
			failures += 1
		else:
			out.store_string("\n".join(all_lines) + "\n")
			out.close()
			print("identity lines: %d written to %s" % [all_lines.size(), args["signatures"]])
	if args.has("compare"):
		var text := FileAccess.get_file_as_string(str(args["compare"]))
		if text == "":
			push_error("cannot read %s" % args["compare"])
			failures += 1
		else:
			var reference := text.strip_edges().split("\n", false)
			var diff := GenSweep.compare_lines(all_lines, reference)
			print("compared with %s: %d same, %d different, %d only there, %d only here" % [args["compare"], diff.same, diff.different, diff.missing, diff.extra])
			for example: String in diff.examples:
				print("  differs: %s" % example)
			failures += int(diff.different) + int(diff.missing) + int(diff.extra)
	quit(1 if failures > 0 else 0)


## The standard pipeline; with `forced`, a first stage that rejects every candidate (not the fallback).
static func _generator(forced: bool) -> ArenaGenerator:
	var generator := ArenaGenerator.standard()
	if forced:
		generator.stages.push_front(GenStage.of("forced", func(ctx: GenContext) -> String:
			return "" if ctx.fallback else "candidate rejected (forced exhaustion)"))
	return generator
