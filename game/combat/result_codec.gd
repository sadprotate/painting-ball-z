class_name ResultCodec
extends RefCounted
## PBZ-040 (combat.md "Shot results"): the compact terminal result of one shot that the host sends
## to the peers (reliable, batched per physics frame). 18 bytes, little endian:
##   0  u8   roster order of the shooter (`order & 0xFF`, like ShotCodec)
##   1  u8   kind (ProjectileFlight.Kind) in bits 0-3; FLAG_FORCED (ledger overflow), FLAG_MUZZLE
##           (started behind a wall)
##   2  u16  shot sequence number (low 16 bits)
##   4  u8   roster order of the player hit (NO_TARGET for world contacts and misses)
##   5  u8   hit volume index (StickmanHitboxes; NO_TARGET without a player)
##   6  3×f32 contact point (end point for misses)
## Presentation only on clients: the host applies results itself, in firing order (ShotLedger).

const RECORD_SIZE := 18
## 60 × 18 = 1080 bytes of records; with the RPC header below the 1170-byte EOS limit (unit test).
const MAX_PER_PACKET := 60
const NO_TARGET := 255
const KIND_MASK := 0x0F
const FLAG_FORCED := 0x10
const FLAG_MUZZLE := 0x20


static func encode(order: int, seq: int, kind: int, target_order: int, index: int, point: Vector3, forced: bool = false,
		muzzle: bool = false) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(RECORD_SIZE)
	b.encode_u8(0, order & 0xFF)
	b.encode_u8(1, (kind & KIND_MASK) | (FLAG_FORCED if forced else 0) | (FLAG_MUZZLE if muzzle else 0))
	b.encode_u16(2, seq & 0xFFFF)
	b.encode_u8(4, target_order & 0xFF if target_order >= 0 else NO_TARGET)
	b.encode_u8(5, clampi(index, 0, NO_TARGET) if index >= 0 else NO_TARGET)
	var p := point if point.is_finite() else Vector3.ZERO
	b.encode_float(6, p.x)
	b.encode_float(10, p.y)
	b.encode_float(14, p.z)
	return b


## One record at `at`: {order, kind, seq (16 bits), target_order (-1 without a player), index (-1),
## point, forced, muzzle}; {} when the bytes are short, the kind is unknown, a player hit names no
## player or the point is unusable.
static func decode(bytes: PackedByteArray, at: int = 0) -> Dictionary:
	if at < 0 or bytes.size() < at + RECORD_SIZE:
		return {}
	var flags := bytes.decode_u8(at + 1)
	var kind := flags & KIND_MASK
	var target := bytes.decode_u8(at + 4)
	var index := bytes.decode_u8(at + 5)
	var point := Vector3(bytes.decode_float(at + 6), bytes.decode_float(at + 10), bytes.decode_float(at + 14))
	if kind >= ProjectileFlight.KIND_NAMES.size() or not point.is_finite() or point.length() > 1.0e6:
		return {}
	var player_hit := kind == ProjectileFlight.Kind.BODY or kind == ProjectileFlight.Kind.HEAD
	if player_hit != (target != NO_TARGET) or (player_hit and index >= StickmanHitboxes.NAMES.size()):
		return {}
	return {order = bytes.decode_u8(at), kind = kind, seq = bytes.decode_u16(at + 2), target_order = target if player_hit else -1,
		index = index if player_hit else -1, point = point, forced = flags & FLAG_FORCED != 0, muzzle = flags & FLAG_MUZZLE != 0}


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
