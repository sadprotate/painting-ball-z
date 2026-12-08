class_name GenSweep
extends RefCounted
## PBZ-087 (PROCEDURAL_GENERATION.md §16, GEN-04; generation.md "Rejections, fallback and
## diagnostics"): runs a range of seeds through a generator and aggregates what happened, for the
## sweep tool (tools/gen_sweep.gd) and regression tests: statuses, retries, rejections per stage and
## per reason, fallback and failed seeds, time per arena and work per stage. Seeds are
## first … first + count − 1, generation player counts cycling through low … high. A diagnostic
## harness, not generation code: it times each call (GenResult.elapsed_usec) from outside
## game/generation, whose code reads no clock (PBZ-088).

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


static func run(generator: ArenaGenerator, first: int, count: int, low := 2, high := 8) -> GenSweep:
	var sweep := GenSweep.new()
	for i in count:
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
		_count(reason_names, reason_counts, "%s: %s" % [rejection["stage"], reason_kind(str(rejection["reason"]))])
	times.append(result.elapsed_usec / 1000.0)
	time_seeds.append(seed_value)
	match result.status:
		GenResult.Status.GENERATED:
			generated += 1
		GenResult.Status.FALLBACK:
			fallback += 1
			if fallback_seeds.size() < MAX_LISTED:
				fallback_seeds.append("%d (%d): %s" % [seed_value, players, " | ".join(result.rejection_lines().slice(-1))])
		GenResult.Status.FAILED:
			failed += 1
			if failed_seeds.size() < MAX_LISTED:
				failed_seeds.append("%d (%d): %s" % [seed_value, players, result.error.left(120)])
	if result.ok():
		for stage: String in result.stage_work:
			var at := work_names.find(stage)
			if at < 0:
				work_names.append(stage)
				work_totals.append(0)
				at = work_names.size() - 1
			work_totals[at] += int(result.stage_work[stage])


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
		lines.append("  rejections by reason: %s" % ", ".join(_pairs(reason_names, reason_counts)))
	var work: PackedStringArray = []
	for k in work_names.size():
		work.append("%s %d" % [work_names[k], int(work_totals[k] / maxi(generated + fallback, 1))])
	lines.append("  work per accepted arena: %s" % ", ".join(work))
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
