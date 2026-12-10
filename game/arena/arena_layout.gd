class_name ArenaLayout
extends RefCounted
## PBZ-089 (PROCEDURAL_GENERATION.md §15, GEN-17; generation.md "Descriptor replication and
## signature verification"): the wire form of a resolved arena definition, for the one
## authoritative layout transfer a client receives when its own generation does not reproduce the
## host's arena (a signature mismatch or a local generation failure).
##
## Form: u32 size of the encoded definition, then that encoding (var_to_bytes: plain values only)
## compressed with Zstandard. Measured PBZ-089: 1.4–18.4 KB compressed (3.9–166 KB encoded) over
## every topology family, far inside SnapshotTransfer.MAX_TOTAL. decode() trusts nothing: the
## sizes are bounded before anything is decompressed, objects are never decoded, the definition
## must pass GeneratedArena.definition_error and its canonical signature must equal the resolved
## descriptor's, so a client only ever builds the exact arena the host resolved.

## Largest encoded definition accepted (the measured largest is about 166 KB).
const MAX_ENCODED := 1 << 20
const HEADER := 4


## The transfer bytes of `definition` (empty when it cannot be encoded within the limits).
static func encode(definition: Dictionary) -> PackedByteArray:
	var raw := var_to_bytes(definition)
	if raw.is_empty() or raw.size() > MAX_ENCODED:
		return PackedByteArray()
	var out := PackedByteArray()
	out.resize(HEADER)
	out.encode_u32(0, raw.size())
	out.append_array(raw.compress(FileAccess.COMPRESSION_ZSTD))
	if out.size() > SnapshotTransfer.MAX_TOTAL:
		return PackedByteArray()
	return out


## {definition} when `bytes` hold a valid arena definition whose signature is `signature`, else
## {error}.
static func decode(bytes: PackedByteArray, signature: PackedByteArray) -> Dictionary:
	if bytes.size() <= HEADER or bytes.size() > SnapshotTransfer.MAX_TOTAL:
		return {error = "layout size %d out of range" % bytes.size()}
	var size := bytes.decode_u32(0)
	if size <= 0 or size > MAX_ENCODED:
		return {error = "layout declares %d bytes" % size}
	var raw := bytes.slice(HEADER).decompress(size, FileAccess.COMPRESSION_ZSTD)
	if raw.size() != size:
		return {error = "layout does not decompress to its declared size"}
	var value: Variant = bytes_to_var(raw)  # never objects
	if not value is Dictionary:
		return {error = "layout is not an arena definition"}
	var definition := value as Dictionary
	var problem := GeneratedArena.definition_error(definition)
	if problem != "":
		return {error = "layout rejected: " + problem}
	if signature.is_empty() or CanonicalWriter.signature_of(definition) != signature:
		return {error = "layout does not match the arena signature"}
	return {definition = definition}
