class_name GenOrder
extends RefCounted
## PBZ-075 (PROCEDURAL_GENERATION.md §2.3, GEN-01; generation.md "Random streams and stable
## ordering"): explicit, stable orderings for generation. Godot's sort_custom() is not stable and
## dictionary order is insertion order, so authoritative generation code orders collections with
## these helpers (explicit comparisons, ties broken by the original position) before it draws random
## values over them or writes them into an arena definition.


## The keys of `values` in canonical order (by their CanonicalWriter encoding), whatever the
## insertion order.
static func sorted_keys(values: Dictionary) -> Array:
	var entries: Array = []  # [encoded key, key]
	for key: Variant in values:
		var w := CanonicalWriter.new()
		w.put_value(key)
		entries.append([w.bytes(), key])
	entries.sort_custom(func(a: Array, b: Array) -> bool: return CanonicalWriter.less(a[0], b[0]))
	var keys: Array = []
	for entry: Array in entries:
		keys.append(entry[1])
	return keys


## A sorted copy of `items` by `less(a, b) -> bool`; equal items keep their original order.
static func stable_sorted(items: Array, less: Callable) -> Array:
	var order: Array[int] = []
	for i in items.size():
		order.append(i)
	order.sort_custom(func(a: int, b: int) -> bool:
		if less.call(items[a], items[b]):
			return true
		if less.call(items[b], items[a]):
			return false
		return a < b)
	var sorted: Array = []
	for i in order:
		sorted.append(items[i])
	return sorted


## Lexicographic order of positions (x, then y, then z) on their quantized (millimetre) values, so
## last-bit float noise never reorders them.
static func vector_less(a: Vector3, b: Vector3) -> bool:
	var qa := _quantized(a)
	var qb := _quantized(b)
	for i in 3:
		if qa[i] != qb[i]:
			return qa[i] < qb[i]
	return false


static func _quantized(v: Vector3) -> Array[int]:
	var s := CanonicalWriter.POSITION_SCALE
	return [roundi(v.x * s), roundi(v.y * s), roundi(v.z * s)]
