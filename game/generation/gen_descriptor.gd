class_name GenDescriptor
extends RefCounted
## PBZ-074 (PROCEDURAL_GENERATION.md §2.1–2.2, GAME.md §9.4, GEN-01, GEN-03; generation.md
## "Generation descriptor"): the host's authoritative generation request for one arena and, once
## generated, its resolved identity. Plain data, no scene or network access.
##
## Request (what the generator's output depends on, nothing else): the seed (63 bits), the
## generator version (CURRENT_VERSION: raise it with every change that alters the output for the
## same request), the generation player count (2–8: the size-weighting input chosen when the arena
## was first generated, not the current roster), the generation profile (id and digest of every
## generation-affecting configuration value, GenProfile) and validated overrides (none supported
## yet). Resolution: the candidate attempt that passed validation (or the fallback) and the arena
## signature (CanonicalWriter digest of the resolved arena definition).
##
## One canonical byte form (`to_bytes`, at most MAX_BYTES; replication and storage) and a portable
## text token for copying and importing ("PBZ-" + Crockford base32 of the bytes and a 4-byte SHA-256
## checksum: case-insensitive, hyphens and spaces ignored, typing mistakes detected). Decoding
## validates everything (`decode_error`, `token_error`); a token of another generator version
## decodes and reports itself through `compatibility()` instead of claiming to reproduce.
## Seeds for people: `seed_text` (13 base32 characters in groups) and `parse_seed` (a seed code,
## a decimal number or any short phrase, hashed).

enum Compat { EXACT, VERSION_DIFFERS, PARAMETERS_DIFFER, ROSTER_EXCEEDS }
const COMPAT_TEXT: Array[String] = ["exact reproduction", "made by another generator version: a new generation from the same seed, not a reproduction",
	"made with other generation settings: a new generation from the same seed, not a reproduction",
	"more players than the layout's spawns: a new generation from the same seed, not a reproduction"]

const SCHEMA := 1
## The generator's version: raise it with every change that alters what the same request builds.
const CURRENT_VERSION := 1
const SEED_MAX := 0x7FFFFFFFFFFFFFFF
## GAME.md: two to eight players (the generation input; Product caps the lobby separately).
const MIN_PLAYERS := 2
const MAX_PLAYERS := 8
const MAX_PROFILE_ID := 24
const MAX_ATTEMPT := 64
const MAX_BYTES := 128
const TOKEN_PREFIX := "PBZ-"
const MAX_TOKEN_LENGTH := 256
const CHECKSUM_BYTES := 4
const MAX_PHRASE := 64
## Supported request overrides: key -> [min, max] (integers). None are exposed yet.
const SUPPORTED_OVERRIDES := {}
const BASE32 := "0123456789ABCDEFGHJKMNPQRSTVWXYZ"

var seed_value := 0
var version := CURRENT_VERSION
var players := MIN_PLAYERS
var profile_id := GenProfile.STANDARD
var profile_digest := PackedByteArray()
var overrides: Dictionary = {}
## Resolution: the candidate that passed (-1 = not generated yet); `fallback` when the
## deterministic fallback was used; the arena signature (empty until resolved).
var attempt := -1
var fallback := false
var signature := PackedByteArray()


## A request for `seed_value` and `players` under the current version and profile.
static func create(seed_number: int, player_count: int, profile: GenProfile = null) -> GenDescriptor:
	var d := GenDescriptor.new()
	var p := profile if profile != null else GenProfile.current()
	d.seed_value = seed_number & SEED_MAX
	d.players = clampi(player_count, MIN_PLAYERS, MAX_PLAYERS)
	d.profile_id = p.id
	d.profile_digest = p.digest()
	return d


func is_resolved() -> bool:
	return attempt >= 0 and signature.size() == CanonicalWriter.SIGNATURE_BYTES


## A copy of this request resolved by candidate `candidate` (or the fallback) with `arena_signature`.
func resolved(candidate: int, used_fallback: bool, arena_signature: PackedByteArray) -> GenDescriptor:
	var d := copy()
	d.attempt = candidate
	d.fallback = used_fallback
	d.signature = arena_signature.duplicate()
	return d


func copy() -> GenDescriptor:
	return GenDescriptor.from_bytes(to_bytes())


## The request alone: the generator's only input (random streams derive from it, PBZ-075).
func request_bytes() -> PackedByteArray:
	var w := CanonicalWriter.new()
	w.put_u8(SCHEMA)
	w.put_uint(version)
	w.put_u64(seed_value)
	w.put_u8(players)
	w.put_string(profile_id)
	w.put_bytes(profile_digest)
	var keys: Array = overrides.keys()
	keys.sort()
	w.put_uint(keys.size())
	for key: String in keys:
		w.put_string(key)
		w.put_int(int(overrides[key]))
	return w.bytes()


func to_bytes() -> PackedByteArray:
	var w := CanonicalWriter.new()
	w.put_raw(request_bytes())
	w.put_uint(attempt + 1)
	w.put_bool(fallback)
	w.put_bytes(signature)
	return w.bytes()


## The descriptor in `data`, or null when it is malformed (decode_error tells why).
static func from_bytes(data: PackedByteArray) -> GenDescriptor:
	var out: Array = []
	return out[0] if _decode(data, out) == "" else null


static func decode_error(data: Variant) -> String:
	if not data is PackedByteArray:
		return "not bytes"
	return _decode(data, [])


static func _decode(data: PackedByteArray, out: Array) -> String:
	if data.size() > MAX_BYTES:
		return "descriptor too long"
	var r := CanonicalReader.new(data)
	var d := GenDescriptor.new()
	var schema := r.get_u8()
	if r.failed or schema != SCHEMA:
		return "unknown descriptor layout"
	d.version = r.get_uint()
	d.seed_value = r.get_u64()
	d.players = r.get_u8()
	d.profile_id = r.get_string(MAX_PROFILE_ID)
	d.profile_digest = r.get_bytes(GenProfile.DIGEST_BYTES)
	var count := r.get_uint()
	if r.failed or count > 16:
		return "descriptor malformed: %s" % (r.error if r.failed else "too many overrides")
	var previous := ""
	for i in count:
		var key := r.get_string(32)
		var value := r.get_int()
		if r.failed:
			return "descriptor malformed: %s" % r.error
		if i > 0 and key <= previous:
			return "overrides not in canonical order"
		if not SUPPORTED_OVERRIDES.has(key):
			return "unsupported override %s" % key
		var bounds: Array = SUPPORTED_OVERRIDES[key]
		if value < int(bounds[0]) or value > int(bounds[1]):
			return "override %s out of range" % key
		previous = key
		d.overrides[key] = value
	d.attempt = r.get_uint() - 1
	d.fallback = r.get_u8() == 1
	d.signature = r.get_bytes(CanonicalWriter.SIGNATURE_BYTES)
	if r.failed:
		return "descriptor malformed: %s" % r.error
	if not r.at_end():
		return "descriptor has trailing data"
	if d.version < 1 or d.version > 0xFFFF:
		return "generator version out of range"
	if d.seed_value < 0 or d.seed_value > SEED_MAX:
		return "seed out of range"
	if d.players < MIN_PLAYERS or d.players > MAX_PLAYERS:
		return "player count out of range"
	if d.profile_id == "" or not _is_profile_id(d.profile_id):
		return "profile id malformed"
	if d.profile_digest.size() != GenProfile.DIGEST_BYTES:
		return "profile digest malformed"
	if d.attempt < -1 or d.attempt > MAX_ATTEMPT:
		return "attempt out of range"
	if not (d.signature.is_empty() or d.signature.size() == CanonicalWriter.SIGNATURE_BYTES) or d.signature.is_empty() != (d.attempt < 0) \
			or (d.fallback and d.attempt < 0):
		return "resolution malformed"
	out.append(d)
	return ""


static func _is_profile_id(text: String) -> bool:
	for c in text:
		if not (c >= "a" and c <= "z") and not (c >= "0" and c <= "9") and c != "_" and c != "-":
			return false
	return true


# --- Portable token -------------------------------------------------------------------------------

func to_token() -> String:
	var body := to_bytes()
	body.append_array(CanonicalWriter.digest(body, CHECKSUM_BYTES))
	return TOKEN_PREFIX + base32_encode(body)


static func from_token(text: String) -> GenDescriptor:
	var out: Array = []
	return out[0] if _decode_token(text, out) == "" else null


static func token_error(text: String) -> String:
	return _decode_token(text, [])


static func _decode_token(text: String, out: Array) -> String:
	if text.length() > MAX_TOKEN_LENGTH:
		return "too long for a seed token"
	var compact := text.strip_edges().to_upper().replace(" ", "").replace("-", "")
	if not compact.begins_with("PBZ"):
		return "not a Painting Ball Z seed token"
	var body := base32_decode(compact.substr(3))
	if body.size() <= CHECKSUM_BYTES:
		return "not a valid seed token"
	var data := body.slice(0, body.size() - CHECKSUM_BYTES)
	if CanonicalWriter.digest(data, CHECKSUM_BYTES) != body.slice(body.size() - CHECKSUM_BYTES):
		return "the token is damaged or mistyped (checksum)"
	var problem := _decode(data, out)
	return "" if problem == "" else "invalid seed token: %s" % problem


# --- Seeds for people -----------------------------------------------------------------------------

## 13 base32 characters in groups of 4-4-5 ("0000-0000-000F0").
static func seed_text(seed_number: int) -> String:
	var b := PackedByteArray()
	for i in range(7, -1, -1):
		b.append((seed_number >> (i * 8)) & 0xFF)
	var t := base32_encode(b)
	return "%s-%s-%s" % [t.substr(0, 4), t.substr(4, 4), t.substr(8)]


## A seed from what a person typed (-1 = none): a seed code (13 base32 characters, hyphens and
## spaces ignored), a decimal number up to SEED_MAX, or any other phrase of at most MAX_PHRASE
## characters (case and surrounding spaces ignored; hashed with SHA-256).
static func parse_seed(text: String) -> int:
	var t := text.strip_edges()
	if t == "" or t.length() > MAX_PHRASE:
		return -1
	if _is_digits(t):
		var digits := t.lstrip("0")
		if digits.length() > 19 or (digits.length() == 19 and digits > "9223372036854775807"):
			return -1
		return digits.to_int() if digits != "" else 0
	var compact := t.to_upper().replace("-", "").replace(" ", "")
	if compact.length() == 13 and _is_base32(compact):
		var b := base32_decode(compact)
		if b.size() == 8 and b[0] < 0x80:
			var value := 0
			for i in 8:
				value = (value << 8) | b[i]
			return value
		return -1
	var h := CanonicalWriter.digest(("pbz-seed:" + t.to_lower()).to_utf8_buffer(), 8)
	var hashed := 0
	for i in 8:
		hashed = (hashed << 8) | h[i]
	return hashed & SEED_MAX


## A fresh random seed for the host (not reproducible by design: the descriptor records it).
static func random_seed() -> int:
	var b := Crypto.new().generate_random_bytes(8)
	var value := 0
	for i in 8:
		value = (value << 8) | b[i]
	return value & SEED_MAX


static func _is_digits(t: String) -> bool:
	for c in t:
		if c < "0" or c > "9":
			return false
	return true


static func _is_base32(t: String) -> bool:
	for c in t:
		if _base32_value(c) < 0:
			return false
	return true


# --- Compatibility and display -------------------------------------------------------------------

## How this saved or shared descriptor reproduces now (GAME.md §9.4): exactly only with the same
## generator version and profile, and when the roster fits the layout's spawns (`spawn_capacity`,
## -1 = not known yet).
func compatibility(roster_count: int, spawn_capacity := -1, profile: GenProfile = null) -> Compat:
	var p := profile if profile != null else GenProfile.current()
	if version != CURRENT_VERSION:
		return Compat.VERSION_DIFFERS
	if profile_id != p.id or profile_digest != p.digest():
		return Compat.PARAMETERS_DIFFER
	if spawn_capacity >= 0 and roster_count > spawn_capacity:
		return Compat.ROSTER_EXCEEDS
	return Compat.EXACT


func equals(other: GenDescriptor) -> bool:
	return other != null and to_bytes() == other.to_bytes()


## Short identity of the request (8 hex characters), for diagnostics and logs.
func request_id() -> String:
	return CanonicalWriter.digest(request_bytes(), 4).hex_encode()


## "seed 0000-0000-0001R · v1 · 4 players · standard · candidate 2 · 1a2b3c4d…" (F3).
func describe() -> String:
	var resolution := "not generated"
	if is_resolved():
		resolution = "%s · %s…" % ["fallback" if fallback else "candidate %d" % attempt, signature.slice(0, 4).hex_encode()]
	return "seed %s · v%d · %d players · %s%s · %s" % [seed_text(seed_value), version, players, profile_id,
		"" if overrides.is_empty() else " " + str(overrides), resolution]


# --- Crockford base32 ------------------------------------------------------------------------------

static func base32_encode(data: PackedByteArray) -> String:
	var out := ""
	var buffer := 0
	var bits := 0
	for b in data:
		buffer = ((buffer << 8) | b) & 0xFFFF
		bits += 8
		while bits >= 5:
			bits -= 5
			out += BASE32[(buffer >> bits) & 0x1F]
	if bits > 0:
		out += BASE32[(buffer << (5 - bits)) & 0x1F]
	return out


## Bytes of a base32 text (I and L read as 1, O as 0; case-insensitive); empty when a character is
## invalid or the padding bits are not zero.
static func base32_decode(text: String) -> PackedByteArray:
	var out := PackedByteArray()
	var buffer := 0
	var bits := 0
	for c in text.to_upper():
		var v := _base32_value(c)
		if v < 0:
			return PackedByteArray()
		buffer = ((buffer << 5) | v) & 0xFFFF
		bits += 5
		if bits >= 8:
			bits -= 8
			out.append((buffer >> bits) & 0xFF)
	if bits > 0 and (buffer & ((1 << bits) - 1)) != 0:
		return PackedByteArray()
	return out


static func _base32_value(c: String) -> int:
	match c:
		"I", "L":
			return 1
		"O":
			return 0
	return BASE32.find(c)
