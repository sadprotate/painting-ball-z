class_name GenSweep
extends RefCounted
## PBZ-087 (PROCEDURAL_GENERATION.md §16, GEN-04; generation.md "Rejections, fallback and
## diagnostics"): runs a range of seeds through a generator and aggregates what happened, for the
## sweep tool (tools/gen_sweep.gd) and regression tests: statuses, retries, rejections per stage and
## per reason, fallback and failed seeds, time per arena and work per stage, and (PBZ-105) the
## objective modes of the accepted arenas with their zones, and (PBZ-109) their loot. Seeds are
## first … first + count − 1, generation player counts cycling through low … high. A diagnostic
## harness, not generation code: it times each call (GenResult.elapsed_usec) from outside
## game/generation, whose code reads no clock (PBZ-088).
## PBZ-157 (PERF-07, GEN-01, GEN-04): optionally in reverse order, keeping one identity line per arena
## (signature_line) for comparison with another process's sweep (compare_lines), and reproducing
## every accepted arena on a second generator as a client would (reproducer); the first seed of
## each rejection kind and the accepted candidate that needed the most retries are reported.
## PBZ-162 (BALANCE.md §12): what the accepted arenas offer players, per generation player band
## (play_report): size classes against their weights, families, gravity, features and hazards,
## spawn spacing, the run from a spawn to the main area and loot per player.

const MAX_LISTED := 12

static var _numbers: RegEx

var arenas := 0
var generated := 0
var fallback := 0
var failed := 0
var retries := 0
## Rejections per stage and per "stage: reason kind" (numbers replaced, so counts and coordinates
## do not split them), in first-seen order.
var stage_names: Array[String] = []
var stage_counts: Array[int] = []
var reason_names: Array[String] = []
var reason_counts: Array[int] = []
## Seeds that fell back or failed: "seed (players): reason" (at most MAX_LISTED each).
var fallback_seeds: PackedStringArray = []
var failed_seeds: PackedStringArray = []
## Wall time per arena (ms) with its seed, and work per stage over all accepted candidates.
var times := PackedFloat64Array()
var time_seeds := PackedInt64Array()
var work_names: Array[String] = []
var work_totals: Array[int] = []
## PBZ-105: accepted arenas per objective mode (ObjectiveKit.MODES order), those whose geometry fit
## fewer zones than drawn, and the zones placed (elevated; on skilled or upgrade routes).
var objective_modes: Array[int] = [0, 0, 0, 0]
var objectives_cut := 0
var zones := 0
var elevated_zones := 0
## PBZ-109: loot items per kind (LootKit.KINDS order), money placed and budgeted, arenas without
## loot and arenas where a planned special item found no site.
var loot_kinds: Array[int] = [0, 0, 0, 0, 0]
var loot_worth := 0
var loot_budget := 0
var loot_empty := 0
var loot_missed := 0
var hard_zones := 0
## PBZ-157: the first rejection of each reason kind (reason_names order): "seed (players),
## candidate n"; the generated arena (not a fallback) with the most rejected candidates.
var reason_examples: PackedStringArray = []
var most_rejected := 0
var most_rejected_text := ""
## PBZ-157: identity lines (signature_line) when kept; reproductions on `reproducer` (every
## accepted arena rebuilt from its resolved descriptor, signature compared) and their failures.
var keep_signatures := false
var signature_lines: PackedStringArray = []
var reproducer: ArenaGenerator
var reproduced := 0
var reproduce_failed := 0
var reproduce_seeds: PackedStringArray = []
## PBZ-157: wall time per stage over every candidate run (µs), in pipeline order, when timed.
var stage_time_names: Array[String] = []
var stage_time_usec: Array[int] = []
## PBZ-157: the full reports (GenResult.report) of the first `detail_limit` arenas with rejected
## candidates, for investigating them.
var detail_limit := 0
var details: PackedStringArray = []
## PBZ-162: per generation player band (GenSelectionStage.size_band: 2, 3–4, 5–6, 7–8): accepted
## arenas, size classes (GenSelectionStage.SIZE_IDS order) and diameters; for the slots a match of
## the generation player count uses (the first ones), each spawn's nearest other one and its
## straight distance to the nearest main area point (m); loot money per player. Over
## all bands: arenas per family, per gravity multiplier and with at least one feature or hazard of
## each kind. Plain arrays (passed by reference).
const BAND_NAMES := ["2", "3–4", "5–6", "7–8"]
var band_arenas: Array[int] = [0, 0, 0, 0]
var band_sizes: Array = [[0, 0, 0, 0], [0, 0, 0, 0], [0, 0, 0, 0], [0, 0, 0, 0]]
var band_diameters: Array = [[], [], [], []]
var band_spacing: Array = [[], [], [], []]
var band_run: Array = [[], [], [], []]
var band_loot: Array = [[], [], [], []]
var family_arenas := {}
var gravity_arenas := {}
var kind_arenas := {}


## Options (PBZ-157): `reverse` (bool: last seed first; each seed keeps its player count),
## `signatures` (bool: keep signature_lines), `reproducer` (an ArenaGenerator: reproduce every
## accepted arena on it), `stage_times` (bool: time every stage of `generator`, time_stages),
## `details` (int: keep the reports of that many arenas with rejected candidates).
static func run(generator: ArenaGenerator, first: int, count: int, low := 2, high := 8, options := {}) -> GenSweep:
	var sweep := GenSweep.new()
	sweep.detail_limit = int(options.get("details", 0))
	if bool(options.get("stage_times", false)):
		sweep.time_stages(generator)
	sweep.keep_signatures = bool(options.get("signatures", false))
	sweep.reproducer = options.get("reproducer") as ArenaGenerator
	var reverse := bool(options.get("reverse", false))
	for k in count:
		var i := count - 1 - k if reverse else k
		var seed_value := first + i
		var players := low + i % (high - low + 1)
		var started := Time.get_ticks_usec()
		var result := generator.generate(GenDescriptor.create(seed_value, players))
		result.elapsed_usec = Time.get_ticks_usec() - started
		sweep.add(seed_value, players, result)
	return sweep


func add(seed_value: int, players: int, result: GenResult) -> void:
	arenas += 1
	retries += result.rejections.size()
	for rejection: Dictionary in result.rejections:
		_count(stage_names, stage_counts, str(rejection["stage"]))
		var kind := "%s: %s" % [rejection["stage"], reason_kind(str(rejection["reason"]))]
		if not reason_names.has(kind):
			reason_examples.append("%d (%d players), %s" % [seed_value, players, "fallback" if rejection["fallback"] else "candidate %d" % int(rejection["attempt"])])
		_count(reason_names, reason_counts, kind)
	times.append(result.elapsed_usec / 1000.0)
	time_seeds.append(seed_value)
	match result.status:
		GenResult.Status.GENERATED:
			generated += 1
			if result.rejections.size() > most_rejected:
				most_rejected = result.rejections.size()
				most_rejected_text = "seed %d, %d players, candidate %d" % [seed_value, players, result.descriptor.attempt]
		GenResult.Status.FALLBACK:
			fallback += 1
			if fallback_seeds.size() < MAX_LISTED:
				fallback_seeds.append("%d (%d): %s" % [seed_value, players, " | ".join(result.rejection_lines().slice(-1))])
		GenResult.Status.FAILED:
			failed += 1
			if failed_seeds.size() < MAX_LISTED:
				failed_seeds.append("%d (%d): %s" % [seed_value, players, result.error.left(120)])
	if not result.rejections.is_empty() and details.size() < detail_limit:
		details.append("\n".join(result.report()))
	if keep_signatures:
		signature_lines.append(signature_line(seed_value, players, result))
	if reproducer != null and result.ok():
		reproduced += 1
		var again := reproducer.reproduce(result.descriptor)
		if not again.ok() or again.descriptor.signature != result.descriptor.signature:
			reproduce_failed += 1
			if reproduce_seeds.size() < MAX_LISTED:
				reproduce_seeds.append("%d (%d): %s" % [seed_value, players, again.error.left(120) if again.error != "" else "a different signature"])
	if result.ok():
		for stage: String in result.stage_work:
			var at := work_names.find(stage)
			if at < 0:
				work_names.append(stage)
				work_totals.append(0)
				at = work_names.size() - 1
			work_totals[at] += int(result.stage_work[stage])
		var record: Dictionary = result.definition.get("objectives", ObjectiveKit.none())
		var mode := ObjectiveKit.MODES.find(str(record.get("mode", "")))
		if mode >= 0:
			objective_modes[mode] += 1
		for zone: Dictionary in record.get("zones", []):
			zones += 1
			elevated_zones += 1 if zone["elevated"] else 0
			hard_zones += 1 if str(zone["tag"]) in ["skilled", "upgrade"] else 0
		for note in result.notes:
			if note.begins_with("objectives:") and note.contains("(drawn "):
				objectives_cut += 1
			if note.begins_with("loot:") and note.contains("(no site for "):
				loot_missed += 1
		var loot: Dictionary = result.definition.get("loot", LootKit.none())
		var kinds := LootKit.counts(loot)
		for k in kinds.size():
			loot_kinds[k] += kinds[k]
		loot_worth += LootKit.total(loot)
		loot_budget += int(loot.get("budget", 0))
		loot_empty += 1 if (loot.get("items", []) as Array).is_empty() else 0
		_add_play(result.definition, players)


## PBZ-162: the player-facing measures of one accepted arena (see band_arenas).
func _add_play(definition: Dictionary, players: int) -> void:
	var band := GenSelectionStage.size_band(players)
	band_arenas[band] += 1
	var size: Dictionary = definition.get("size", {})
	var size_class := GenSelectionStage.SIZE_IDS.find(str(size.get("class", "")))
	if size_class >= 0:
		band_sizes[band][size_class] += 1
	band_diameters[band].append(float(size.get("diameter", 0.0)))
	_tally(family_arenas, str((definition.get("topology", {}) as Dictionary).get("family", "?")))
	_tally(gravity_arenas, GenSelectionStage.gravity_text(float(definition.get("gravity", 1.0))))
	var kinds := {}
	for record: Dictionary in definition.get("features", []) + definition.get("hazards", []):
		kinds[str(record.get("kind", "?"))] = true
	for kind: String in kinds:
		_tally(kind_arenas, kind)
	# The first `players` slots are the ones a match of that size uses (the most spread ones).
	var spots: Array = []
	for spawn: Dictionary in definition.get("spawns", []):
		if int(spawn.get("slot", 0)) < players:
			spots.append(spawn["position"] as Vector3)
	var main: Array = (definition.get("main_area", {}) as Dictionary).get("points", [])
	for i in spots.size():
		var a: Vector3 = spots[i]
		var nearest := INF
		for j in spots.size():
			if j != i:
				nearest = minf(nearest, Vector2(a.x, a.z).distance_to(Vector2((spots[j] as Vector3).x, (spots[j] as Vector3).z)))
		if is_finite(nearest):
			band_spacing[band].append(nearest)
		var run := INF
		for p: Vector3 in main:
			run = minf(run, Vector2(a.x, a.z).distance_to(Vector2(p.x, p.z)))
		if is_finite(run):
			band_run[band].append(run)
	band_loot[band].append(float(LootKit.total(definition.get("loot", LootKit.none()))) / maxi(players, 1))


static func _tally(counts: Dictionary, key: String) -> void:
	counts[key] = int(counts.get(key, 0)) + 1


## PBZ-162: the lowest, median and highest of `values` ("—" when empty).
static func spread(values: Array, digits := 0) -> String:
	if values.is_empty():
		return "—"
	var sorted := values.duplicate()
	sorted.sort()
	var f := "%." + str(digits) + "f"
	return (f + " · " + f + " · " + f) % [float(sorted[0]), float(sorted[sorted.size() / 2]), float(sorted[-1])]


## PBZ-162 (BALANCE.md §12): the player-facing measures, one block per generation player band, then
## families, gravity and features over all bands. `values` (BalanceConfig.generation_values()) gives
## the configured size and gravity weights to compare with; `move_speed` turns distances into
## seconds at the base gait.
func play_report(values: Dictionary, move_speed: float) -> String:
	var lines: PackedStringArray = []
	var accepted := maxi(generated + fallback, 1)
	for band in BAND_NAMES.size():
		var n := band_arenas[band]
		if n == 0:
			continue
		var weights := GenSelectionStage.size_weights(values, [2, 3, 5, 7][band])
		var total := 0.0
		for w in weights:
			total += w
		var sizes: PackedStringArray = []
		for k in GenSelectionStage.SIZE_IDS.size():
			sizes.append("%s %.0f %% (weight %.0f %%)" % [GenSelectionStage.SIZE_IDS[k], 100.0 * band_sizes[band][k] / n,
				100.0 * weights[k] / total if total > 0.0 and k < weights.size() else 0.0])
		lines.append("  %s players (%d arenas): %s; diameter %s m" % [BAND_NAMES[band], n, ", ".join(sizes), spread(band_diameters[band])])
		var runs: Array = band_run[band]
		var gaps: Array = band_spacing[band]
		lines.append("    nearest other spawn %s m (meeting at the base gait %s s); spawn to the main area %s m (%s s); loot per player %s"
			% [spread(gaps), spread(gaps.map(func(d: float) -> float: return d / (2.0 * move_speed)), 1), spread(runs),
			spread(runs.map(func(d: float) -> float: return d / move_speed), 1), spread(band_loot[band])])
	var gravity_weights: PackedFloat64Array = values.get("gravity_weights", PackedFloat64Array())
	var multipliers: PackedFloat64Array = values.get("gravity_multipliers", PackedFloat64Array())
	var weight_total := 0.0
	for w in gravity_weights:
		weight_total += w
	var gravity: PackedStringArray = []
	for k in multipliers.size():
		var key := GenSelectionStage.gravity_text(multipliers[k])
		gravity.append("x%s %.1f %% (weight %.0f %%)" % [key, 100.0 * int(gravity_arenas.get(key, 0)) / accepted,
			100.0 * gravity_weights[k] / weight_total if weight_total > 0.0 and k < gravity_weights.size() else 0.0])
	lines.append("  gravity: %s" % ", ".join(gravity))
	lines.append("  families: %s" % ", ".join(_shares(family_arenas, accepted)))
	lines.append("  arenas with each feature or hazard: %s" % ", ".join(_shares(kind_arenas, accepted)))
	return "\n".join(lines)


static func _shares(counts: Dictionary, total: int) -> PackedStringArray:
	var keys := counts.keys()
	keys.sort()
	var out: PackedStringArray = []
	for key: String in keys:
		out.append("%s %.0f %%" % [key, 100.0 * int(counts[key]) / maxi(total, 1)])
	return out


## PBZ-157: replaces `generator`'s stages with wrappers of the same names that run them unchanged
## and add their wall time here (the generation code itself reads no clock).
func time_stages(generator: ArenaGenerator) -> void:
	var wrapped: Array[GenStage] = []
	for stage in generator.stages:
		var inner := stage
		var at := stage_time_names.size()
		stage_time_names.append(inner.stage_name)
		stage_time_usec.append(0)
		wrapped.append(GenStage.of(inner.stage_name, func(ctx: GenContext) -> String:
			var started := Time.get_ticks_usec()
			var reason := inner.run(ctx)
			stage_time_usec[at] += Time.get_ticks_usec() - started
			return reason))
	generator.stages = wrapped


## PBZ-157: "seed players status attempt signature" (status GENERATED, FALLBACK or FAILED; the
## accepted candidate, −1 when none; the signature in hex, "-" when none): one arena's resolved
## identity, compared between processes, orders and machines (compare_lines).
static func signature_line(seed_value: int, players: int, result: GenResult) -> String:
	var accepted := result.ok()
	return "%d %d %s %d %s" % [seed_value, players, GenResult.Status.keys()[result.status], result.descriptor.attempt if accepted else -1,
		result.descriptor.signature.hex_encode() if accepted else "-"]


## PBZ-157: compares identity lines with reference lines (another sweep's, in any order). A line's
## key is everything before its last three fields (status, attempt, signature): "seed players",
## with any prefix the caller added (the sweep tool adds the family). Returns {same, different,
## missing (only in the reference), extra (only in `lines`), examples (differing pairs, at most
## MAX_LISTED)}.
static func compare_lines(lines: PackedStringArray, reference: PackedStringArray) -> Dictionary:
	var by_key := {}
	for line in reference:
		by_key[_line_key(line)] = line.strip_edges()
	var same := 0
	var different := 0
	var extra := 0
	var examples: PackedStringArray = []
	for line in lines:
		var key := _line_key(line)
		if not by_key.has(key):
			extra += 1
			continue
		if str(by_key[key]) == line.strip_edges():
			same += 1
		else:
			different += 1
			if examples.size() < MAX_LISTED:
				examples.append("%s | reference %s" % [line.strip_edges(), by_key[key]])
		by_key.erase(key)
	return {same = same, different = different, missing = by_key.size(), extra = extra, examples = examples}


static func _line_key(line: String) -> String:
	var parts := line.strip_edges().split(" ", false)
	return " ".join(parts.slice(0, maxi(parts.size() - 3, 0)))


## Mean, 95th percentile and worst time per arena (ms).
func time_stats() -> Vector3:
	if times.is_empty():
		return Vector3.ZERO
	var sorted := times.duplicate()
	sorted.sort()
	var total := 0.0
	for t in sorted:
		total += t
	return Vector3(total / sorted.size(), sorted[mini(int(sorted.size() * 0.95), sorted.size() - 1)], sorted[-1])


## The `n` slowest seeds: "seed 1234 412 ms".
func slowest(n: int) -> PackedStringArray:
	var order: Array = range(times.size())
	order.sort_custom(func(a: int, b: int) -> bool: return times[a] > times[b] or (times[a] == times[b] and a < b))
	var out: PackedStringArray = []
	for k in mini(n, order.size()):
		out.append("seed %d %.0f ms" % [time_seeds[order[k]], times[order[k]]])
	return out


## A multi-line report.
func report(label: String, slow := 5) -> String:
	var t := time_stats()
	var lines: PackedStringArray = []
	lines.append("%s: %d arenas · generated %d · fallback %d · failed %d · %d rejected candidates (%.2f per arena)" % [label, arenas, generated, fallback, failed, retries, float(retries) / maxi(arenas, 1)])
	lines.append("  time per arena: mean %.0f ms · 95%% %.0f ms · worst %.0f ms (%s)" % [t.x, t.y, t.z, ", ".join(slowest(slow))])
	if not stage_names.is_empty():
		lines.append("  rejections by stage: %s" % ", ".join(_pairs(stage_names, stage_counts)))
		var reasons: PackedStringArray = []
		for k in reason_names.size():
			reasons.append("%s ×%d (first: %s)" % [reason_names[k], reason_counts[k], reason_examples[k] if k < reason_examples.size() else "?"])
		lines.append("  rejections by reason: %s" % ", ".join(reasons))
	if most_rejected_text != "":
		lines.append("  most rejected candidates before a generated arena: %d (%s)" % [most_rejected, most_rejected_text])
	if reproducer != null:
		lines.append("  reproduced on a second generator: %d, failed %d%s" % [reproduced, reproduce_failed,
			(" (%s)" % "; ".join(reproduce_seeds)) if not reproduce_seeds.is_empty() else ""])
	if not stage_time_names.is_empty():
		var spent: PackedStringArray = []
		for k in stage_time_names.size():
			spent.append("%s %.0f" % [stage_time_names[k], stage_time_usec[k] / 1000.0 / maxi(arenas, 1)])
		lines.append("  time per stage (ms per arena, rejected candidates included): %s" % ", ".join(spent))
	var work: PackedStringArray = []
	for k in work_names.size():
		work.append("%s %d" % [work_names[k], int(work_totals[k] / maxi(generated + fallback, 1))])
	lines.append("  work per accepted arena: %s" % ", ".join(work))
	var modes: PackedStringArray = []
	for k in ObjectiveKit.MODES.size():
		modes.append("%s %d" % [ObjectiveKit.MODES[k], objective_modes[k]])
	lines.append("  objectives: %s · fewer than drawn %d · zones %d (elevated %d, skilled or upgrade routes %d)" % [" · ".join(modes),
		objectives_cut, zones, elevated_zones, hard_zones])
	var kinds: PackedStringArray = []
	for k in LootKit.KINDS.size():
		kinds.append("%s %d" % [LootKit.KINDS[k], loot_kinds[k]])
	lines.append("  loot: %s · worth %d of budget %d (%.1f %%) · arenas without loot %d · a special item without a site %d" % [" · ".join(kinds),
		loot_worth, loot_budget, 100.0 * loot_worth / maxi(loot_budget, 1), loot_empty, loot_missed])
	if not fallback_seeds.is_empty():
		lines.append("  fallback seeds: %s" % "; ".join(fallback_seeds))
	if not failed_seeds.is_empty():
		lines.append("  FAILED seeds: %s" % "; ".join(failed_seeds))
	return "\n".join(lines)


## Arrays are passed by reference (packed arrays would be copied).
static func _count(names: Array[String], counts: Array[int], key: String) -> void:
	var at := names.find(key)
	if at < 0:
		names.append(key)
		counts.append(0)
		at = names.size() - 1
	counts[at] += 1


## The reason with its numbers replaced by "#" (counts and coordinates vary between seeds):
## "only # spawn sites for # players".
static func reason_kind(reason: String) -> String:
	if _numbers == null:
		_numbers = RegEx.create_from_string("-?[0-9]+([.][0-9]+)?")
	return _numbers.sub(reason, "#", true)


static func _pairs(names: Array[String], counts: Array[int]) -> PackedStringArray:
	var out: PackedStringArray = []
	for k in names.size():
		out.append("%s ×%d" % [names[k], counts[k]])
	return out
