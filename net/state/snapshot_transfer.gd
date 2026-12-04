class_name SnapshotTransfer
extends RefCounted
## Snapshot envelope and multi-part transfer (docs/features/recovery.md "Snapshots").
##
## Envelope: {format, game, protocol, epoch, seq, match_id, map, reason, created_unix, sections}
## encoded with var_to_bytes (plain values only; objects are never decoded on receipt).
## Transfer: EOS P2P packets are limited to 1170 bytes and EOSG does not fragment, so the encoded
## envelope is split into chunks of at most CHUNK_PAYLOAD bytes, each with a 21-byte header:
##   u8 magic, u32 transfer id, u16 index, u16 count, u32 total size, 8 bytes SHA-256 prefix.
## The Receiver accepts one transfer at a time (a newer id replaces an older one, older ids are
## stale), checks limits and consistency, and verifies the digest once complete.

const FORMAT := 1
const MAGIC := 0x5A
const HEADER_SIZE := 21
## Payload per chunk: header + payload + SceneMultiplayer RPC overhead stay below 1170 bytes.
const CHUNK_PAYLOAD := 900
const MAX_TOTAL := 262144
const MAX_CHUNKS := 300

enum Status { PROGRESS, COMPLETE, STALE, REJECTED }


# --- Envelope -----------------------------------------------------------------------------------

static func make_envelope(sections: Dictionary, meta: Dictionary) -> Dictionary:
	return {
		format = FORMAT, game = Product.game_name(), protocol = Product.protocol_version(),
		epoch = int(meta.get("epoch", 0)), seq = int(meta.get("seq", 0)), match_id = int(meta.get("match_id", 0)),
		map = str(meta.get("map", "")), reason = str(meta.get("reason", "")),
		created_unix = int(Time.get_unix_time_from_system()), sections = sections,
	}


## "" when the envelope can be applied. expect: optional epoch (exact), min_seq (newer than), map.
static func envelope_problem(env: Variant, expect: Dictionary = {}) -> String:
	if not env is Dictionary:
		return "not a snapshot"
	var e := env as Dictionary
	if int(e.get("format", 0)) != FORMAT:
		return "snapshot format %s, expected %d" % [e.get("format"), FORMAT]
	if str(e.get("game", "")) != Product.game_name():
		return "snapshot of another game"
	if int(e.get("protocol", -1)) != Product.protocol_version():
		return "snapshot protocol %s, expected %d" % [e.get("protocol"), Product.protocol_version()]
	if not e.get("sections") is Dictionary:
		return "snapshot without sections"
	if expect.has("epoch") and int(e.get("epoch", -1)) != int(expect.epoch):
		return "snapshot from authority epoch %s, expected %d" % [e.get("epoch"), int(expect.epoch)]
	if expect.has("min_seq") and int(e.get("seq", 0)) <= int(expect.min_seq):
		return "stale snapshot %s (already have %d)" % [e.get("seq"), int(expect.min_seq)]
	if expect.has("map") and str(expect.map) != "" and str(e.get("map", "")) != "" and str(e.map) != str(expect.map):
		return "snapshot of another map"
	return ""


static func encode(env: Dictionary) -> PackedByteArray:
	return var_to_bytes(env)


static func decode(bytes: PackedByteArray) -> Dictionary:
	if bytes.size() < 4:
		return {}
	var value: Variant = bytes_to_var(bytes)
	return value if value is Dictionary else {}


static func digest(bytes: PackedByteArray) -> PackedByteArray:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(bytes)
	return ctx.finish().slice(0, 8)


# --- Chunks -------------------------------------------------------------------------------------

## Splits encoded bytes into chunks (always at least one). Empty when too large.
static func split(bytes: PackedByteArray, transfer_id: int) -> Array[PackedByteArray]:
	var out: Array[PackedByteArray] = []
	var count := maxi(1, ceili(bytes.size() / float(CHUNK_PAYLOAD)))
	if bytes.size() > MAX_TOTAL or count > MAX_CHUNKS:
		AppLog.error("state", "Snapshot too large to send (%d bytes)." % bytes.size())
		return out
	var hash_prefix := digest(bytes)
	for i in count:
		var payload := bytes.slice(i * CHUNK_PAYLOAD, mini((i + 1) * CHUNK_PAYLOAD, bytes.size()))
		var chunk := PackedByteArray()
		chunk.resize(HEADER_SIZE)
		chunk.encode_u8(0, MAGIC)
		chunk.encode_u32(1, transfer_id & 0xFFFFFFFF)
		chunk.encode_u16(5, i)
		chunk.encode_u16(7, count)
		chunk.encode_u32(9, bytes.size())
		for b in 8:
			chunk[13 + b] = hash_prefix[b]
		chunk.append_array(payload)
		out.append(chunk)
	return out


## Header fields of a chunk, or {} when malformed.
static func read_header(chunk: PackedByteArray) -> Dictionary:
	if chunk.size() < HEADER_SIZE or chunk.decode_u8(0) != MAGIC:
		return {}
	var count := chunk.decode_u16(7)
	var total := chunk.decode_u32(9)
	var index := chunk.decode_u16(5)
	if count < 1 or count > MAX_CHUNKS or total > MAX_TOTAL or index >= count:
		return {}
	return {id = chunk.decode_u32(1), index = index, count = count, total = total, digest = chunk.slice(13, 21)}


## Reassembles one transfer at a time.
class Receiver:
	extends RefCounted
	var transfer_id := -1
	var count := 0
	var total := 0
	var received := 0
	var started_msec := 0
	var last_error := ""
	var _digest := PackedByteArray()
	var _parts: Array = []
	var _result := PackedByteArray()

	func push(chunk: PackedByteArray, now_msec: int) -> Status:
		var h := SnapshotTransfer.read_header(chunk)
		if h.is_empty():
			last_error = "malformed chunk"
			return Status.REJECTED
		var id := int(h.id)
		if transfer_id >= 0 and id < transfer_id:
			return Status.STALE
		if id != transfer_id:
			_begin(h, now_msec)
		elif int(h.count) != count or int(h.total) != total or h.digest != _digest:
			last_error = "chunk does not match its transfer"
			_reset()
			return Status.REJECTED
		var index := int(h.index)
		if _parts[index] == null:
			_parts[index] = chunk.slice(SnapshotTransfer.HEADER_SIZE)
			received += 1
		if received < count:
			return Status.PROGRESS
		var bytes := PackedByteArray()
		for part: PackedByteArray in _parts:
			bytes.append_array(part)
		if bytes.size() != total or SnapshotTransfer.digest(bytes) != _digest:
			last_error = "snapshot failed its integrity check"
			_reset()
			return Status.REJECTED
		_result = bytes
		return Status.COMPLETE

	func result() -> PackedByteArray:
		return _result

	func in_progress() -> bool:
		return transfer_id >= 0 and received < count

	func timed_out(now_msec: int, limit_msec: int) -> bool:
		return in_progress() and now_msec - started_msec > limit_msec

	## Forgets a transfer; later chunks of it (and older ones) count as stale.
	func abandon() -> void:
		_parts = []
		count = 0
		received = 0

	func _begin(h: Dictionary, now_msec: int) -> void:
		transfer_id = int(h.id)
		count = int(h.count)
		total = int(h.total)
		_digest = h.digest
		received = 0
		started_msec = now_msec
		_result = PackedByteArray()
		_parts = []
		_parts.resize(count)

	func _reset() -> void:
		_parts = []
		count = 0
		received = 0
		total = 0
