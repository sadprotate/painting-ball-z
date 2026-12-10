class_name Wire
extends RefCounted
## Validation helpers for data received from the network (requests, replicated state, snapshot
## sections). Every Painting Ball Z handler checks types and ranges with these before use
## (CLAUDE.md §4.2; NET-11): a Variant from a peer is never trusted, never assumed to have a type.

const MAX_USER_ID_LENGTH := 64


## An integer (not a float, bool or string) within [lo, hi].
static func is_int_in(value: Variant, lo: int, hi: int) -> bool:
	return typeof(value) == TYPE_INT and int(value) >= lo and int(value) <= hi


## A finite float or integer within [lo, hi].
static func is_number_in(value: Variant, lo: float, hi: float) -> bool:
	if typeof(value) != TYPE_FLOAT and typeof(value) != TYPE_INT:
		return false
	var f := float(value)
	return is_finite(f) and f >= lo and f <= hi


## A finite Vector3 no longer than max_length.
static func is_vector3(value: Variant, max_length: float) -> bool:
	return typeof(value) == TYPE_VECTOR3 and (value as Vector3).is_finite() and (value as Vector3).length() <= max_length


## A plausible stable provider identity: non-empty printable ASCII without spaces, bounded length
## (String or StringName; callers store it as String).
static func is_user_id(value: Variant) -> bool:
	if typeof(value) != TYPE_STRING and typeof(value) != TYPE_STRING_NAME:
		return false
	var s := str(value)
	if s.is_empty() or s.length() > MAX_USER_ID_LENGTH:
		return false
	for i in s.length():
		var c := s.unicode_at(i)
		if c <= 32 or c >= 127:
			return false
	return true


## The integer, or `fallback` when the value is not an integer within [lo, hi].
static func int_or(value: Variant, lo: int, hi: int, fallback: int) -> int:
	return int(value) if is_int_in(value, lo, hi) else fallback
