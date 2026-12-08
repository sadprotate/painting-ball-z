class_name GenStreams
extends RefCounted
## PBZ-075 (PROCEDURAL_GENERATION.md §2.3, GEN-01; generation.md "Random streams and stable
## ordering"): the named, independent random streams of one generation attempt. Each stream's key
## is the SHA-256 of the descriptor's request bytes (GenDescriptor.request_bytes(): seed, generator
## version, player count, profile and overrides; never the resolution), the candidate attempt, the
## fallback flag and the stream name. A new draw in one subsystem therefore never shifts another
## subsystem's values, and every retry (attempt) and the fallback get fresh, reproducible values.
## Streams are created on first use; the order of creation does not matter.

## The approved stream names (PROCEDURAL_GENERATION.md §2.3 plus gravity, terrain detail,
## environmental features, launch pads (PBZ-096), moving platforms (PBZ-097), collapse bridges
## (PBZ-098) and portals (PBZ-100); an unknown name is a programming error.
const NAMES: Array[String] = ["size", "biome", "gravity", "topology", "terrain", "structures",
	"hazards", "features", "spawns", "pads", "platforms", "collapses", "portals", "objectives", "loot", "decoration"]
const DOMAIN := "pbz-stream:"

var request := PackedByteArray()
var attempt := 0
var fallback := false
var _streams := {}  # name -> GenRandom


## The streams of candidate `attempt_index` (0-based) of a descriptor, or of its fallback.
static func for_attempt(descriptor: GenDescriptor, attempt_index: int, is_fallback := false) -> GenStreams:
	var s := GenStreams.new()
	s.request = descriptor.request_bytes()
	s.attempt = maxi(attempt_index, 0)
	s.fallback = is_fallback
	return s


## The bytes a stream's key is the SHA-256 of.
static func key_material(request_bytes: PackedByteArray, attempt_index: int, is_fallback: bool, stream_name: String) -> PackedByteArray:
	var w := CanonicalWriter.new()
	w.put_raw(DOMAIN.to_utf8_buffer())
	w.put_bytes(request_bytes)
	w.put_uint(attempt_index)
	w.put_bool(is_fallback)
	w.put_string(stream_name)
	return w.bytes()


func stream(stream_name: String) -> GenRandom:
	var existing: GenRandom = _streams.get(stream_name)
	if existing != null:
		return existing
	if stream_name not in NAMES:
		push_error("GenStreams: unknown stream '%s'" % stream_name)
	var created := GenRandom.from_material(key_material(request, attempt, fallback, stream_name))
	_streams[stream_name] = created
	return created


## Values consumed per stream, in NAMES order (only streams used so far): diagnostics.
func draw_counts() -> Dictionary:
	var counts := {}
	for stream_name in NAMES:
		var r: GenRandom = _streams.get(stream_name)
		if r != null:
			counts[stream_name] = r.draws
	return counts


func describe() -> String:
	var parts: PackedStringArray = []
	var counts := draw_counts()
	for stream_name: String in counts:
		parts.append("%s %d" % [stream_name, counts[stream_name]])
	return "%s · draws: %s" % ["fallback" if fallback else "candidate %d" % attempt, ", ".join(parts) if not parts.is_empty() else "none"]
