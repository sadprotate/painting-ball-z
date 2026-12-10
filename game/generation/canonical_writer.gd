class_name CanonicalWriter
extends RefCounted
## PBZ-074 (PROCEDURAL_GENERATION.md §2.2, GEN-01; generation.md "Canonical encoding and
## signatures"): one byte encoding for everything the generator's identity and signatures depend
## on, the same on every machine and in every process.
##   - integers: unsigned LEB128, signed values zigzag first; fixed 64-bit values big-endian;
##   - floats: quantized to integers (positions in millimetres by default) before encoding, so
##     float printing and last-bit noise never reach a signature; non-finite values are refused;
##   - strings: UTF-8 with a length; arrays in their given order (callers order them stably);
##   - dictionaries: entries sorted by the encoded bytes of their keys (never by insertion or
##     hash order);
##   - put_value() writes a type tag before each value, so equal bytes mean equal values.
## Objects, callables and other runtime references cannot be encoded: put_value() marks the writer
## failed (`failed`, `error`) and signature_of() refuses it. A signature is the first
## SIGNATURE_BYTES of the SHA-256 of the encoding (HashingContext: not a platform hash).

## Quantization: metres -> millimetres (positions, sizes); radians -> 1/10000 rad.
const POSITION_SCALE := 1000.0
const ANGLE_SCALE := 10000.0
const SIGNATURE_BYTES := 16
const MAX_DEPTH := 32

enum Tag { NIL, FALSE, TRUE, INT, FLOAT, STRING, VECTOR2, VECTOR3, ARRAY, DICTIONARY, BYTES, INTS, FLOATS, VECTOR3S }

var failed := false
var error := ""
var _out := PackedByteArray()


func bytes() -> PackedByteArray:
	return _out


## Bytes as they are (no length): for concatenating canonical parts.
func put_raw(b: PackedByteArray) -> void:
	_out.append_array(b)


func put_u8(value: int) -> void:
	_out.append(value & 0xFF)


## Unsigned LEB128 of the 64 bits of `value` (a negative value encodes as its two's complement).
func put_uint(value: int) -> void:
	var v := value
	for i in 10:
		var low := v & 0x7F
		v = (v >> 7) & 0x01FFFFFFFFFFFFFF  # a logical shift: no sign bits carried in
		if v == 0:
			_out.append(low)
			return
		_out.append(low | 0x80)


## Signed integer: zigzag, then LEB128.
func put_int(value: int) -> void:
	put_uint((value << 1) ^ (value >> 63))


## The 64 bits of `value`, big-endian.
func put_u64(value: int) -> void:
	for i in range(7, -1, -1):
		_out.append((value >> (i * 8)) & 0xFF)


func put_bool(value: bool) -> void:
	put_u8(1 if value else 0)


func put_string(text: String) -> void:
	var b := text.to_utf8_buffer()
	put_uint(b.size())
	_out.append_array(b)


func put_bytes(b: PackedByteArray) -> void:
	put_uint(b.size())
	_out.append_array(b)


## `value` × `scale`, rounded to the nearest integer.
func put_quantized(value: float, scale := POSITION_SCALE) -> void:
	if not is_finite(value):
		_fail("a non-finite number cannot be encoded")
		put_int(0)
		return
	put_int(roundi(value * scale))


func put_vector3(v: Vector3, scale := POSITION_SCALE) -> void:
	put_quantized(v.x, scale)
	put_quantized(v.y, scale)
	put_quantized(v.z, scale)


## Any plain value, tagged: null, bool, int, float (quantized with `scale`), String/StringName,
## Vector2/3 (quantized), Array, Dictionary (sorted keys), PackedByteArray, packed int arrays,
## packed float arrays (quantized), PackedVector3Array (quantized).
func put_value(value: Variant, scale := POSITION_SCALE, depth := 0) -> void:
	if depth > MAX_DEPTH:
		_fail("nesting deeper than %d" % MAX_DEPTH)
		return
	match typeof(value):
		TYPE_NIL:
			put_u8(Tag.NIL)
		TYPE_BOOL:
			put_u8(Tag.TRUE if value else Tag.FALSE)
		TYPE_INT:
			put_u8(Tag.INT)
			put_int(value)
		TYPE_FLOAT:
			put_u8(Tag.FLOAT)
			put_quantized(value, scale)
		TYPE_STRING, TYPE_STRING_NAME:
			put_u8(Tag.STRING)
			put_string(str(value))
		TYPE_VECTOR2:
			put_u8(Tag.VECTOR2)
			put_quantized((value as Vector2).x, scale)
			put_quantized((value as Vector2).y, scale)
		TYPE_VECTOR3:
			put_u8(Tag.VECTOR3)
			put_vector3(value, scale)
		TYPE_ARRAY:
			put_u8(Tag.ARRAY)
			put_uint((value as Array).size())
			for item: Variant in value:
				put_value(item, scale, depth + 1)
		TYPE_DICTIONARY:
			put_u8(Tag.DICTIONARY)
			var entries: Array = []  # [key bytes, value]
			for key: Variant in value:
				var k := CanonicalWriter.new()
				k.put_value(key, scale, depth + 1)
				if k.failed:
					_fail(k.error)
				entries.append([k.bytes(), (value as Dictionary)[key]])
			entries.sort_custom(func(a: Array, b: Array) -> bool: return less(a[0], b[0]))
			put_uint(entries.size())
			for entry: Array in entries:
				_out.append_array(entry[0])
				put_value(entry[1], scale, depth + 1)
		TYPE_PACKED_BYTE_ARRAY:
			put_u8(Tag.BYTES)
			put_bytes(value)
		TYPE_PACKED_INT32_ARRAY, TYPE_PACKED_INT64_ARRAY:
			put_u8(Tag.INTS)
			put_uint(value.size())
			for item: int in value:
				put_int(item)
		TYPE_PACKED_FLOAT32_ARRAY, TYPE_PACKED_FLOAT64_ARRAY:
			put_u8(Tag.FLOATS)
			put_uint(value.size())
			for item: float in value:
				put_quantized(item, scale)
		TYPE_PACKED_VECTOR3_ARRAY:
			put_u8(Tag.VECTOR3S)
			put_uint((value as PackedVector3Array).size())
			for item: Vector3 in value:
				put_vector3(item, scale)
		_:
			_fail("type %s cannot be encoded" % type_string(typeof(value)))
			put_u8(Tag.NIL)


func _fail(reason: String) -> void:
	if not failed:
		failed = true
		error = reason


## Byte-wise lexicographic order (a shorter prefix first).
static func less(a: PackedByteArray, b: PackedByteArray) -> bool:
	for i in mini(a.size(), b.size()):
		if a[i] != b[i]:
			return a[i] < b[i]
	return a.size() < b.size()


## The first `length` bytes of the SHA-256 of `data`.
static func digest(data: PackedByteArray, length := SIGNATURE_BYTES) -> PackedByteArray:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(data)
	return ctx.finish().slice(0, length)


## The signature of a plain value (a resolved arena definition): empty when it cannot be encoded.
static func signature_of(value: Variant, length := SIGNATURE_BYTES) -> PackedByteArray:
	var w := CanonicalWriter.new()
	w.put_value(value)
	return PackedByteArray() if w.failed else digest(w.bytes(), length)
