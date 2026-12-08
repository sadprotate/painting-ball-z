class_name MatchOptions
extends RefCounted
## Host-chosen match configuration of one lobby (GAME.md §3 step 2; docs/features/match.md
## "Lobby match configuration"): team or free-for-all play, optional shared team income, map
## rotation and the development-only solo start. Owned by the host (MatchSetup), replicated to
## every client and locked once the match starts. Compact wire form below the EOS packet limit.

enum Mode { TEAMS = 0, FFA = 1 }
## Map rotation (PBZ-092; generation.md "Rotations"). RANDOM = a reproducible random seed per
## map. CUSTOM = the host's ordered `slots` of saved arenas, where an empty slot is a random map (a
## custom rotation with random slots is a mixed rotation). Every cycle plays the slots from the
## first, repeating them when the cycle has more maps; the host decides at each map how a saved
## arena reproduces for the roster (MatchArena).
enum Rotation { RANDOM = 0, CUSTOM = 1 }

const MODE_LABELS := {Mode.TEAMS: "Teams", Mode.FFA: "Free-for-all"}
const ROTATION_LABELS := {Rotation.RANDOM: "Random seeds", Rotation.CUSTOM: "Custom rotation"}
## Rotation slots: one default cycle of maps, so the options stay within one packet (10 resolved
## descriptors: unit test_match_rotation).
const MAX_SLOTS := 10

var mode: Mode = Mode.TEAMS
## Loot and fighter income split among current teammates (BALANCE.md §10.2); team play only.
var shared_income := false
var rotation: Rotation = Rotation.RANDOM
## CUSTOM: the saved arenas' descriptor bytes in order (GenDescriptor.to_bytes, as saved: a
## resolved arena or a request); an empty entry is a random map. RANDOM: empty.
var slots: Array[PackedByteArray] = []
## Development only: the host may start with fewer than the minimum number of players. Has no
## effect unless Product.developer_mode() on the host; shown to everyone in the lobby.
var dev_solo := false


func duplicate_options() -> MatchOptions:
	return from_wire(to_wire())


## FFA has no teams, so no shared team income. A rotation without saved arenas is random.
func normalized() -> MatchOptions:
	var o := duplicate_options()
	if o.mode == Mode.FFA:
		o.shared_income = false
	if o.saved_slots() == 0:
		o.rotation = Rotation.RANDOM
		o.slots.clear()
	return o


## Sets the rotation from ordered slots (descriptor bytes; empty = a random map): CUSTOM when any
## slot is a saved arena, else RANDOM. "" or why not (too many slots, an invalid descriptor).
func set_rotation(list: Array[PackedByteArray]) -> String:
	if list.size() > MAX_SLOTS:
		return "A rotation holds at most %d maps." % MAX_SLOTS
	for slot in list:
		if not slot.is_empty() and (slot.size() > GenDescriptor.MAX_BYTES or GenDescriptor.from_bytes(slot) == null):
			return "That rotation contains an invalid seed."
	slots = list.duplicate()
	rotation = Rotation.CUSTOM if saved_slots() > 0 else Rotation.RANDOM
	if rotation == Rotation.RANDOM:
		slots.clear()
	return ""


func saved_slots() -> int:
	var n := 0
	for slot in slots:
		if not slot.is_empty():
			n += 1
	return n


## The slot of map `map_in_cycle` (0-based): a saved arena's descriptor bytes, or empty for a
## random map (always empty in a random rotation).
func slot_for(map_in_cycle: int) -> PackedByteArray:
	if rotation != Rotation.CUSTOM or slots.is_empty() or map_in_cycle < 0:
		return PackedByteArray()
	return slots[map_in_cycle % slots.size()]


## "Random seeds", "Custom rotation (3 saved arenas)" or "Mixed rotation (2 saved, 1 random)".
func rotation_text() -> String:
	if rotation != Rotation.CUSTOM:
		return ROTATION_LABELS[rotation]
	var saved := saved_slots()
	var random := slots.size() - saved
	if random == 0:
		return "Custom rotation (%d saved arena%s)" % [saved, "" if saved == 1 else "s"]
	return "Mixed rotation (%d saved, %d random)" % [saved, random]


func teams() -> bool:
	return mode == Mode.TEAMS


func to_wire() -> Dictionary:
	return {m = int(mode), si = shared_income, ro = int(rotation), ds = dev_solo, rs = slots.duplicate()}


static func validate(data: Variant) -> String:
	if not data is Dictionary:
		return "match options are not a dictionary"
	var d := data as Dictionary
	if not Wire.is_int_in(d.get("m"), 0, Mode.size() - 1):
		return "invalid mode"
	if not Wire.is_int_in(d.get("ro"), 0, Rotation.size() - 1):
		return "invalid rotation"
	if typeof(d.get("si")) != TYPE_BOOL or typeof(d.get("ds")) != TYPE_BOOL:
		return "invalid switches"
	var rs: Variant = d.get("rs")
	if not rs is Array or (rs as Array).size() > MAX_SLOTS:
		return "invalid rotation slots"
	var saved := 0
	for slot: Variant in rs:
		if not slot is PackedByteArray or (slot as PackedByteArray).size() > GenDescriptor.MAX_BYTES:
			return "invalid rotation slot"
		if not (slot as PackedByteArray).is_empty():
			if GenDescriptor.from_bytes(slot) == null:
				return "invalid rotation slot"
			saved += 1
	if (int(d.ro) == Rotation.RANDOM) != (saved == 0) or (int(d.ro) == Rotation.RANDOM and not (rs as Array).is_empty()):
		return "rotation and slots disagree"
	return ""


## Validated options from the wire, or null.
static func from_wire(data: Variant) -> MatchOptions:
	if validate(data) != "":
		return null
	var o := MatchOptions.new()
	o.mode = int(data.m) as Mode
	o.shared_income = bool(data.si)
	o.rotation = int(data.ro) as Rotation
	o.dev_solo = bool(data.ds)
	o.slots.assign(data.rs)
	return o


func equals(other: MatchOptions) -> bool:
	return other != null and to_wire() == other.to_wire()


## "Teams · shared income · Random seeds" for the lobby and logs.
func describe() -> String:
	var parts := PackedStringArray([MODE_LABELS[mode]])
	if mode == Mode.TEAMS:
		parts.append("shared team income" if shared_income else "individual income")
	parts.append(rotation_text())
	if dev_solo:
		parts.append("developer solo start")
	return " · ".join(parts)
