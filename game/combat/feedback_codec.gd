class_name FeedbackCodec
extends RefCounted
## PBZ-057 (combat.md "Feedback stream"): one feedback record that the host sends to the player it
## concerns (reliable, batched per frame). 10 bytes, little endian:
##   0  u8   type (Type: HIT, KILL, RING_OUT, REMOVAL, CHAIN_END)
##   1  u8   flags (FLAG_*)
##   2  u8   roster order of the other player (target or victim; NO_OTHER without one)
##   3  u8   HIT: chain hits (bits 0-3) and headshots (bits 4-7); REMOVAL: successive removals
##   4  u16  points of the score event (saturating)
##   6  u32  score event id (low 32 bits; 0 for CHAIN_END), the client's duplicate filter

enum Type { NONE, HIT, KILL, RING_OUT, REMOVAL, CHAIN_END }
const TYPE_NAMES: Array[String] = ["none", "hit", "kill", "ring-out", "removal", "chain end"]
const FLAG_HEAD := 1  # HIT: a headshot; KILL: by consecutive headshots
const FLAG_DOUBLE_HIT := 2
const FLAG_TRIPLE_HIT := 4
const FLAG_DOUBLE_HEADSHOT := 8
const FLAG_DOUBLE_KILL := 16
const FLAG_TRIPLE_KILL := 32
const FLAG_SHUTDOWN := 64
const FLAG_REVENGE := 128
const RECORD_SIZE := 10
## 100 × 10 = 1000 bytes; with the RPC header below the 1170-byte EOS limit (unit test).
const MAX_PER_PACKET := 100
const NO_OTHER := 255
const MAX_POINTS := 0xFFFF


## A record as plain data: {type, flags, other (roster order or -1), count, points, event}.
static func encode(record: Dictionary) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(RECORD_SIZE)
	b.encode_u8(0, int(record.get("type", Type.NONE)) & 0xFF)
	b.encode_u8(1, int(record.get("flags", 0)) & 0xFF)
	var other := int(record.get("other", -1))
	b.encode_u8(2, other & 0xFF if other >= 0 else NO_OTHER)
	b.encode_u8(3, clampi(int(record.get("count", 0)), 0, 0xFF))
	b.encode_u16(4, clampi(int(record.get("points", 0)), 0, MAX_POINTS))
	b.encode_u32(6, int(record.get("event", 0)) & 0xFFFFFFFF)
	return b


## Every record of a batch, or [] when malformed (empty, not whole records, too many, unknown type).
static func decode_batch(packet: PackedByteArray) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if packet.is_empty() or packet.size() % RECORD_SIZE != 0 or packet.size() > RECORD_SIZE * MAX_PER_PACKET:
		return out
	for at in range(0, packet.size(), RECORD_SIZE):
		var type := packet.decode_u8(at)
		if type <= Type.NONE or type > Type.CHAIN_END:
			out.clear()
			return out
		var other := packet.decode_u8(at + 2)
		out.append({type = type, flags = packet.decode_u8(at + 1), other = -1 if other == NO_OTHER else other,
			count = packet.decode_u8(at + 3), points = packet.decode_u16(at + 4), event = packet.decode_u32(at + 6)})
	return out


## HIT: the chain counters packed into `count` (each saturates at 15).
static func pack_chain(hits: int, heads: int) -> int:
	return clampi(hits, 0, 15) | (clampi(heads, 0, 15) << 4)


static func chain_hits(count: int) -> int:
	return count & 0x0F


static func chain_heads(count: int) -> int:
	return (count >> 4) & 0x0F
