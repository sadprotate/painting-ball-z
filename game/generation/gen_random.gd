class_name GenRandom
extends RefCounted
## PBZ-075 (PROCEDURAL_GENERATION.md §2.3, GEN-01; generation.md "Random streams and stable
## ordering"): one portable deterministic random stream. xoshiro128** (Blackman and Vigna, public
## domain) on 32-bit words kept in 64-bit integers, seeded from the first 16 bytes of a SHA-256 key
## (GenStreams derives the keys from the descriptor's request). Every operation is integer or
## exactly specified double arithmetic, so the same key gives the same values on every machine and
## in every process; Godot's global RNG, RandomNumberGenerator, hash() and Array.shuffle() are never
## used for authoritative content. `draws` counts the 32-bit values consumed (diagnostics).

const MASK := 0xFFFFFFFF
const TWO_32 := 0x100000000
## Bound on rejection sampling in range_int(): 64 rejections in a row have a probability below
## 2^-64; the bound keeps the loop finite without changing any reachable result in practice.
const MAX_REJECTIONS := 64

var key := PackedByteArray()
var draws := 0
var _s0 := 0
var _s1 := 0
var _s2 := 0
var _s3 := 0


## A stream seeded from the SHA-256 of `material` (its first 16 bytes, big-endian words).
static func from_material(material: PackedByteArray) -> GenRandom:
	var r := GenRandom.new()
	r.key = CanonicalWriter.digest(material, 32)
	r._seed_from_key()
	return r


## A stream with an explicit state (reference-vector tests only; an all-zero state becomes 1,0,0,0).
static func from_state(words: Array) -> GenRandom:
	var r := GenRandom.new()
	r._set_state(int(words[0]), int(words[1]), int(words[2]), int(words[3]))
	return r


## An independent child stream: its key is the SHA-256 of this key and the label. Forking never
## consumes this stream's values, so a subsystem may fork per item without shifting other draws.
func fork(label: String) -> GenRandom:
	var w := CanonicalWriter.new()
	w.put_raw("pbz-fork:".to_utf8_buffer())
	w.put_bytes(key)
	w.put_string(label)
	return GenRandom.from_material(w.bytes())


## The next 32-bit value (0 … 2^32−1).
func next_u32() -> int:
	var result := _rotl((_s1 * 5) & MASK, 7) * 9 & MASK
	var t := (_s1 << 9) & MASK
	_s2 ^= _s0
	_s3 ^= _s1
	_s1 ^= _s2
	_s0 ^= _s3
	_s2 ^= t
	_s3 = _rotl(_s3, 11)
	draws += 1
	return result


## A double in [0, 1) with 53 random bits (two 32-bit values).
func next_float() -> float:
	var a := next_u32() >> 5
	var b := next_u32() >> 6
	return float(a * 67108864 + b) / 9007199254740992.0


## An integer in [low, high], unbiased (rejection sampling). The span may be at most 2^32 values;
## an empty or larger span reports an error and returns `low`.
func range_int(low: int, high: int) -> int:
	var span := high - low + 1
	if high < low or span <= 0 or span > TWO_32:
		push_error("GenRandom.range_int: invalid range %d..%d" % [low, high])
		return low
	var limit := TWO_32 - TWO_32 % span
	var value := next_u32()
	var rejections := 0
	while value >= limit and rejections < MAX_REJECTIONS:
		value = next_u32()
		rejections += 1
	return low + value % span


## A double in [low, high).
func range_float(low: float, high: float) -> float:
	return low + (high - low) * next_float()


## True with probability `p` (always consumes one float, whatever `p` is).
func chance(p: float) -> bool:
	return next_float() < p


## A random index weighted by `weights` (non-positive and non-finite weights are never chosen);
## -1 when no weight is positive. Always consumes one float.
func weighted_index(weights: Array) -> int:
	var total := 0.0
	var last := -1
	for i in weights.size():
		var w := float(weights[i])
		if is_finite(w) and w > 0.0:
			total += w
			last = i
	var x := next_float() * total
	if last < 0:
		return -1
	for i in weights.size():
		var w := float(weights[i])
		if not is_finite(w) or w <= 0.0:
			continue
		if x < w:
			return i
		x -= w
	return last


## A random element (null for an empty array).
func pick(items: Array) -> Variant:
	if items.is_empty():
		return null
	return items[range_int(0, items.size() - 1)]


## Fisher–Yates shuffle in place (from the end; one range_int per position).
func shuffle(items: Array) -> void:
	for i in range(items.size() - 1, 0, -1):
		var j := range_int(0, i)
		var swap: Variant = items[i]
		items[i] = items[j]
		items[j] = swap


func _seed_from_key() -> void:
	_set_state(_word(0), _word(4), _word(8), _word(12))


func _word(at: int) -> int:
	return (key[at] << 24) | (key[at + 1] << 16) | (key[at + 2] << 8) | key[at + 3]


func _set_state(a: int, b: int, c: int, d: int) -> void:
	_s0 = a & MASK
	_s1 = b & MASK
	_s2 = c & MASK
	_s3 = d & MASK
	if _s0 == 0 and _s1 == 0 and _s2 == 0 and _s3 == 0:
		_s0 = 1


static func _rotl(x: int, k: int) -> int:
	return ((x << k) | (x >> (32 - k))) & MASK
