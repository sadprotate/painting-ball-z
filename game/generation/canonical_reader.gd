class_name CanonicalReader
extends RefCounted
## PBZ-074: reads what CanonicalWriter's put_u8/put_uint/put_int/put_u64/put_string/put_bytes wrote,
## for decoding untrusted descriptors and tokens. Every read is bounds-checked: past the end, an
## over-long integer or a length beyond `limit` marks the reader failed (`failed`, `error`) and
## returns 0 or an empty value, so a malformed input can never loop or allocate without bound.

var failed := false
var error := ""
var _data := PackedByteArray()
var _at := 0


func _init(data: PackedByteArray) -> void:
	_data = data


func at_end() -> bool:
	return _at >= _data.size()


func remaining() -> int:
	return _data.size() - _at


func get_u8() -> int:
	if _at >= _data.size():
		_fail("unexpected end")
		return 0
	_at += 1
	return _data[_at - 1]


func get_uint() -> int:
	var value := 0
	for i in 10:
		var b := get_u8()
		if failed:
			return 0
		value |= (b & 0x7F) << (7 * i)
		if b & 0x80 == 0:
			return value
	_fail("integer too long")
	return 0


func get_int() -> int:
	var z := get_uint()
	return ((z >> 1) & 0x7FFFFFFFFFFFFFFF) ^ -(z & 1)


func get_u64() -> int:
	var value := 0
	for i in 8:
		value = (value << 8) | get_u8()
	return 0 if failed else value


func get_bytes(limit: int) -> PackedByteArray:
	var n := get_uint()
	if failed or n < 0 or n > limit or n > remaining():
		_fail("length out of range")
		return PackedByteArray()
	_at += n
	return _data.slice(_at - n, _at)


func get_string(limit: int) -> String:
	var b := get_bytes(limit)
	return "" if failed else b.get_string_from_utf8()


func _fail(reason: String) -> void:
	if not failed:
		failed = true
		error = reason
