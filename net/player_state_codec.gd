class_name PlayerStateCodec
extends RefCounted
## Compact binary player state (38 bytes) for unreliable sync. Stays far below the 1170-byte EOS
## packet limit even when the host relays all eight players in one packet (304 bytes).
## Layout (little endian):
##   0 u8 order (roster order, stable for the session)   1 u16 seq   3 u8 teleport seq
##   4 u32 owner time (ms)   8 f32 x,y,z   20 f16 vx,vy,vz   26 u16 yaw   28 u16 pitch
##   30 u8 flags   31 u8 dodge count (PBZ-016; the inherited stamina byte until PBZ-010)
##   32 u8 jump count   33 u8 land count   34 u8 land strength (0..255)   35 u8 action seq
##   36 u8 action id   37 u8 impulse acknowledgement (PBZ-024: last host impulse sequence applied)
## Flags: 1 grounded, 2 sliding (PBZ-026; the inherited sprint bit until PBZ-010), 4 crouch,
## 8 flashlight (test fixtures only).
## Byte 37 (PBZ-024) acknowledges host impulses; PBZ-026 completes the Painting Ball Z movement state.

const SIZE := 38
const FLAG_GROUNDED := 1
const FLAG_SLIDE := 2
const FLAG_CROUCH := 4
const FLAG_FLASHLIGHT := 8
const ACTIONS: Array[StringName] = [&"", &"reach", &"throw", &"drop"]


static func encode(s: Dictionary) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(SIZE)
	b.encode_u8(0, int(s.get("order", 0)) & 0xFF)
	b.encode_u16(1, int(s.seq) & 0xFFFF)
	b.encode_u8(3, int(s.tp) & 0xFF)
	b.encode_u32(4, int(s.t) & 0xFFFFFFFF)
	var pos: Vector3 = s.pos
	b.encode_float(8, pos.x)
	b.encode_float(12, pos.y)
	b.encode_float(16, pos.z)
	var vel: Vector3 = s.vel
	b.encode_half(20, clampf(vel.x, -60000.0, 60000.0))
	b.encode_half(22, clampf(vel.y, -60000.0, 60000.0))
	b.encode_half(24, clampf(vel.z, -60000.0, 60000.0))
	b.encode_u16(26, int(roundf(wrapf(float(s.yaw), 0.0, TAU) / TAU * 65535.0)) & 0xFFFF)
	b.encode_u16(28, int(roundf((clampf(float(s.pitch), -PI * 0.5, PI * 0.5) + PI * 0.5) / PI * 65535.0)))
	b.encode_u8(30, int(s.flags) & 0xFF)
	b.encode_u8(31, int(s.get("dodge", 0)) & 0xFF)
	b.encode_u8(32, int(s.jump) & 0xFF)
	b.encode_u8(33, int(s.land) & 0xFF)
	b.encode_u8(34, int(roundf(clampf(float(s.land_strength), 0.0, 1.0) * 255.0)))
	b.encode_u8(35, int(s.action_seq) & 0xFF)
	b.encode_u8(36, maxi(0, ACTIONS.find(s.get("action", &""))))
	b.encode_u8(37, int(s.get("impulse", 0)) & 0xFF)
	return b


## Decodes one record at offset; {} when the data is short or not finite.
static func decode(b: PackedByteArray, offset: int = 0) -> Dictionary:
	if b.size() < offset + SIZE:
		return {}
	var pos := Vector3(b.decode_float(offset + 8), b.decode_float(offset + 12), b.decode_float(offset + 16))
	var vel := Vector3(b.decode_half(offset + 20), b.decode_half(offset + 22), b.decode_half(offset + 24))
	if not (pos.is_finite() and vel.is_finite()):
		return {}
	var action_index := b.decode_u8(offset + 36)
	return {
		order = b.decode_u8(offset), seq = b.decode_u16(offset + 1), tp = b.decode_u8(offset + 3),
		t = b.decode_u32(offset + 4), pos = pos, vel = vel,
		yaw = b.decode_u16(offset + 26) / 65535.0 * TAU,
		pitch = b.decode_u16(offset + 28) / 65535.0 * PI - PI * 0.5,
		flags = b.decode_u8(offset + 30), dodge = b.decode_u8(offset + 31),
		jump = b.decode_u8(offset + 32), land = b.decode_u8(offset + 33),
		land_strength = b.decode_u8(offset + 34) / 255.0, action_seq = b.decode_u8(offset + 35),
		action = ACTIONS[action_index] if action_index < ACTIONS.size() else &"",
		impulse = b.decode_u8(offset + 37),
	}


## True when sequence a is newer than b (16-bit wrap-around).
static func seq_newer(a: int, b: int) -> bool:
	var d := (a - b) & 0xFFFF
	return d != 0 and d < 0x8000
