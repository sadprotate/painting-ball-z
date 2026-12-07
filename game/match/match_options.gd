class_name MatchOptions
extends RefCounted
## Host-chosen match configuration of one lobby (GAME.md §3 step 2; docs/features/match.md
## "Lobby match configuration"): team or free-for-all play, optional shared team income, map
## rotation and the development-only solo start. Owned by the host (MatchSetup), replicated to
## every client and locked once the match starts. Compact wire form below the EOS packet limit.

enum Mode { TEAMS = 0, FFA = 1 }
## Map rotation. RANDOM = a reproducible random seed per map; custom and mixed seed rotations are
## added with the seed library (PBZ-092).
enum Rotation { RANDOM = 0 }

const MODE_LABELS := {Mode.TEAMS: "Teams", Mode.FFA: "Free-for-all"}
const ROTATION_LABELS := {Rotation.RANDOM: "Random seeds"}

var mode: Mode = Mode.TEAMS
## Loot and fighter income split among current teammates (BALANCE.md §10.2); team play only.
var shared_income := false
var rotation: Rotation = Rotation.RANDOM
## Development only: the host may start with fewer than the minimum number of players. Has no
## effect unless Product.developer_mode() on the host; shown to everyone in the lobby.
var dev_solo := false


func duplicate_options() -> MatchOptions:
	return from_wire(to_wire())


## FFA has no teams, so no shared team income.
func normalized() -> MatchOptions:
	var o := duplicate_options()
	if o.mode == Mode.FFA:
		o.shared_income = false
	return o


func teams() -> bool:
	return mode == Mode.TEAMS


func to_wire() -> Dictionary:
	return {m = int(mode), si = shared_income, ro = int(rotation), ds = dev_solo}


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
	return o


func equals(other: MatchOptions) -> bool:
	return other != null and to_wire() == other.to_wire()


## "Teams · shared income · Random seeds" for the lobby and logs.
func describe() -> String:
	var parts := PackedStringArray([MODE_LABELS[mode]])
	if mode == Mode.TEAMS:
		parts.append("shared team income" if shared_income else "individual income")
	parts.append(ROTATION_LABELS[rotation])
	if dev_solo:
		parts.append("developer solo start")
	return " · ".join(parts)
