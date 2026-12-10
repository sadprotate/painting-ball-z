class_name ShotCodec
extends RefCounted
## PBZ-178 (combat.md "Networked projectile model"): the compact record of one accepted shot that
## the host broadcasts so every peer can draw the paintball (unreliable, batched per physics frame).
## 24 bytes, little endian:
##   0  u8   roster order of the shooter (`order & 0xFF`, like PlayerStateCodec)
##   1  u8   barrel tier at the time of the shot (launch speed = BalanceConfig.barrel_speed_at)
##   2  u16  shot sequence number (low 16 bits)
##   4  u32  stamp: host milliseconds of the shot (low 32 bits; unwrap() restores it)
##   8  3×f32 origin (eye position the host accepted)
##   20 2×s16 aim direction, octahedral (angular error below 0.01°)
## The host simulates with the full-precision request; the record only drives presentation.

const RECORD_SIZE := 24
## 45 × 24 = 1080 bytes of records; with the RPC header the packet stays below the 1170-byte EOS
## limit (unit test).
const MAX_PER_PACKET := 45
const OCT_SCALE := 32767.0


static func encode(order: int, seq: int, stamp: int, origin: Vector3, direction: Vector3, barrel_tier: int) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(RECORD_SIZE)
	b.encode_u8(0, order & 0xFF)
	b.encode_u8(1, clampi(barrel_tier, 0, 255))
	b.encode_u16(2, seq & 0xFFFF)
	b.encode_u32(4, stamp & 0xFFFFFFFF)
	b.encode_float(8, origin.x)
	b.encode_float(12, origin.y)
	b.encode_float(16, origin.z)
	var o := oct_encode(direction)
	b.encode_s16(20, o.x)
	b.encode_s16(22, o.y)
	return b


## One record at `at`: {order, barrel, seq (16 bits), stamp (32 bits), origin, direction}; {} when the
## bytes are short or the origin or direction is unusable.
static func decode(bytes: PackedByteArray, at: int = 0) -> Dictionary:
	if at < 0 or bytes.size() < at + RECORD_SIZE:
		return {}
	var origin := Vector3(bytes.decode_float(at + 8), bytes.decode_float(at + 12), bytes.decode_float(at + 16))
	var direction := oct_decode(Vector2i(bytes.decode_s16(at + 20), bytes.decode_s16(at + 22)))
	if not origin.is_finite() or origin.length() > 1.0e6 or not direction.is_normalized():
		return {}
	return {order = bytes.decode_u8(at), barrel = bytes.decode_u8(at + 1), seq = bytes.decode_u16(at + 2),
		stamp = bytes.decode_u32(at + 4), origin = origin, direction = direction}


## Every usable record of one packet; [] for a packet that is not a whole number of records or holds
## more than MAX_PER_PACKET.
static func decode_batch(bytes: PackedByteArray) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if bytes.is_empty() or bytes.size() % RECORD_SIZE != 0 or bytes.size() > RECORD_SIZE * MAX_PER_PACKET:
		return out
	for at in range(0, bytes.size(), RECORD_SIZE):
		var record := decode(bytes, at)
		if not record.is_empty():
			out.append(record)
	return out


## The full host millisecond value nearest to `reference` whose low 32 bits are `low32`.
static func unwrap(low32: int, reference: int) -> int:
	var delta := posmod(low32 - reference + (1 << 31), 1 << 32) - (1 << 31)
	return reference + delta


## Octahedral encoding of a direction (zero or nonfinite directions encode straight ahead, -Z).
static func oct_encode(direction: Vector3) -> Vector2i:
	var d := direction
	if not d.is_finite() or d.length_squared() < 1e-12:
		d = Vector3.FORWARD
	d /= absf(d.x) + absf(d.y) + absf(d.z)
	var p := Vector2(d.x, d.y)
	if d.z < 0.0:
		p = Vector2((1.0 - absf(d.y)) * _sign(d.x), (1.0 - absf(d.x)) * _sign(d.y))
	return Vector2i(roundi(clampf(p.x, -1.0, 1.0) * OCT_SCALE), roundi(clampf(p.y, -1.0, 1.0) * OCT_SCALE))


static func oct_decode(packed: Vector2i) -> Vector3:
	var p := Vector2(clampf(packed.x / OCT_SCALE, -1.0, 1.0), clampf(packed.y / OCT_SCALE, -1.0, 1.0))
	var d := Vector3(p.x, p.y, 1.0 - absf(p.x) - absf(p.y))
	if d.z < 0.0:
		d = Vector3((1.0 - absf(p.y)) * _sign(p.x), (1.0 - absf(p.x)) * _sign(p.y), d.z)
	return d.normalized()


static func _sign(v: float) -> float:
	return 1.0 if v >= 0.0 else -1.0
