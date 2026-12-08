extends GameSystem
## MatchArena (autoload, PBZ-179; GAME.md §3, PROCEDURAL_GENERATION.md pre-round loading policy,
## SES-02, GEN-15, GEN-17, NET-06; match.md "Arena lifecycle"): the arena each round is played in,
## replaced between rounds without leaving the match, with a load barrier and its timeout.
##
## Host: every round's LOADING phase (MatchPhases) gets a new arena (`serial`, monotonic for the
## session) with its scene and, for generated arenas (PBZ-088: the match scene is
## GeneratedArena.SCENE), its generation descriptor: a new random seed per arena (developer
## `--arena-seed=<seed>`: that seed, then the next ones) for the number of connected players. The
## first round of a match is loaded by the match load itself (Session LOADING and its all-loaded
## barrier: `initial`). Later rounds: every peer drops its match world and builds the new arena
## (`arena_requested`, handled by the world loader: App or the test harness), then reports it
## (`report_loaded`). LOADING ends when every connected player has loaded it, or after
## `arena_load_timeout_seconds`; the host itself is always waited for (it simulates the round).
## After the timeout the round starts and a late player joins it when its arena is ready, like a
## returning participant (never a new join). A player still loading is not in play: the host
## ignores its movement states and Combat ignores it as a target.
##
## Each new arena resets what belonged to the old world on every peer (`arena_replaced`):
## projectiles in flight, hoppers and gas (full again), accuracy chains and fall attribution, and
## every player begins a new life. WorldSync re-registers the new world's entities and players as
## it attaches. The host puts each player who loaded the arena at its fixed spawn with a new
## teleport sequence (carried over from the previous world): states sent from the old arena carry
## an older sequence and are ignored, so nothing of the old arena moves anyone in the new one.
##
## PBZ-088: the record also carries the match it belongs to (Session.match_id), so a world loader
## starting a match load can tell the current match's arena from the previous match's
## (current_arena(), match_arena()); ArenaLoader builds a generated arena from the descriptor on
## every peer (PBZ-089 replicates the host's resolved result and handles mismatches).
##
## Recovery (section "match_arena", after "match_phases"): a new host continues with the same
## arena (a migration during loading resumes the same descriptor), restarts the timeout window,
## and loads it itself if its own world is older; clients report their loaded arena again to a new
## host. Snapshot envelopes carry the arena identity (WorldSync.map_identity()): world state of
## another arena is never applied.

## Every peer: replace the match world with this arena now (current_arena(): {serial, round,
## scene, descriptor, match}); the loader calls report_loaded(serial) once it is in place.
signal arena_requested(arena: Dictionary)
## Every peer: a new arena replaces the previous one for a round change (not the match load);
## what belonged to the old world resets.
signal arena_replaced(arena_serial: int)
## Every peer: the arena or its loading status changed (HUD, diagnostics).
signal arena_changed

const SECTION := "match_arena"
const MAX_SERIAL := 1 << 40
const MAX_SCENE_PATH := 256
const MAX_TRACKED := 64
const MAX_MATCH_ID := 1 << 31

## PBZ-088 developer and test aid: the seed of the session's first generated arena (each later
## arena takes the next seed), from `--arena-seed=<seed code, number or phrase>` in developer mode;
## -1 = a random seed per arena (the normal rule).
static var test_seed := _cli_seed()

## Arena instances in this session (0 = none yet); the current arena's id.
var serial := 0
## GameState round serial the arena belongs to.
var round_id := 0
## The arena's scene (GeneratedArena.SCENE for generated arenas).
var scene := ""
## PBZ-088: the generation descriptor (GenDescriptor bytes; empty for a hand-made scene).
var descriptor := PackedByteArray()
## PBZ-088: the match (Session.match_id) this arena belongs to.
var match_id := 0
## Loaded by the match load (Session LOADING and its barrier) instead of a round change.
var initial := false
## Users whose world holds the current arena (the host's view, replicated for the status display).
var loaded: Array[String] = []
## Host decision: the barrier passed (everyone loaded, or the timeout).
var released := false
## Users still loading when the timeout released the round.
var late: Array[String] = []
## The arena this peer's own world holds (0 = none).
var local_serial := 0
var stats := {arenas = 0, reloads = 0, timeouts = 0, late_loads = 0, re_reports = 0, stale_reports = 0, placed = 0}
var _began_at := 0.0  # host: this PC's ms at which loading of the current arena began
var _pending := 0  # the arena this peer's world loader is building (0 = none)
var _placed: Dictionary = {}  # host: users put at their spawn in the current arena


func _ready() -> void:
	super._ready()
	MatchPhases.arena_ready = barrier_passed
	MatchPhases.phase_changed.connect(_on_phase)
	Session.state_changed.connect(_on_match_state)
	Session.host_changed.connect(func(_user: String) -> void: _report_again.call_deferred())
	WorldSync.world_changed.connect(_on_world)


func _section_key() -> String:
	return SECTION


func _section_depends() -> Array:
	return ["session", "game_ids", "match_phases"]


## 2: PBZ-088 added the descriptor and the match.
func _section_version() -> int:
	return 2


func _capture_state() -> Variant:
	return {a = serial, r = round_id, s = scene, i = initial, l = loaded.duplicate(), d = released, t = late.duplicate(),
		g = descriptor, m = match_id}


func _validate_state(data: Variant) -> String:
	return validate(data)


static func validate(data: Variant) -> String:
	if not data is Dictionary:
		return "arena state is not a dictionary"
	var d := data as Dictionary
	if not Wire.is_int_in(d.get("a"), 0, MAX_SERIAL) or not Wire.is_int_in(d.get("r"), 0, MAX_SERIAL):
		return "arena identity out of range"
	if not d.get("s") is String or str(d.s).length() > MAX_SCENE_PATH \
			or (str(d.s) != "" and not (str(d.s).begins_with("res://") and str(d.s).ends_with(".tscn"))):
		return "arena scene malformed"
	if typeof(d.get("i")) != TYPE_BOOL or typeof(d.get("d")) != TYPE_BOOL:
		return "arena flags malformed"
	if not Wire.is_int_in(d.get("m"), 0, MAX_MATCH_ID):
		return "arena match malformed"
	if not d.get("g") is PackedByteArray or (d.g as PackedByteArray).size() > GenDescriptor.MAX_BYTES \
			or (not (d.g as PackedByteArray).is_empty() and GenDescriptor.decode_error(d.g) != ""):
		return "arena descriptor malformed"
	for key: String in ["l", "t"]:
		if not d.get(key) is Array or (d[key] as Array).size() > MAX_TRACKED:
			return "arena player list malformed"
		for user: Variant in d[key]:
			if not Wire.is_user_id(user):
				return "arena player list malformed"
	return ""


func _restore_state(data: Variant, as_host: bool) -> void:
	var d := data as Dictionary
	if int(d.a) < serial:
		return  # older than what this peer already has (a late message, or an older capture)
	var newer := int(d.a) > serial
	serial = int(d.a)
	round_id = int(d.r)
	scene = str(d.s)
	descriptor = (d.g as PackedByteArray).duplicate()
	match_id = int(d.m)
	initial = bool(d.i)
	loaded.assign((d.l as Array).map(func(u: Variant) -> String: return str(u)))
	released = bool(d.d)
	late.assign((d.t as Array).map(func(u: Variant) -> String: return str(u)))
	if as_host:
		# A new host: its own timeout window; the players the previous host had placed keep their
		# places (the recovery restores them); this PC counts as loaded if its world holds the arena.
		_began_at = Time.get_ticks_msec()
		_placed.clear()
		for user: String in loaded:
			_placed[user] = true
		if local_serial == serial and serial > 0 and not loaded.has(Session.local_user_id()):
			loaded.append(Session.local_user_id())
	if newer:
		_on_new_arena()
	elif as_host and serial > 0 and not initial and local_serial != serial and _pending != serial \
			and Session.state == Session.State.ACTIVE:
		_request_local()  # a new host whose own world is older than the arena it continues
	arena_changed.emit()


func _reset_state() -> void:
	serial = 0
	round_id = 0
	scene = ""
	descriptor = PackedByteArray()
	match_id = 0
	initial = false
	loaded.clear()
	released = false
	late.clear()
	local_serial = 0
	_began_at = 0.0
	_pending = 0
	_placed.clear()
	WorldSync.arena_tag = ""
	WorldSync.clear_teleport_carry()


# --- Queries (every peer) ----------------------------------------------------------------------

## The player's world holds the current arena (always true outside a match, before arenas and for
## the match load, whose own barrier waits for everyone).
func in_play(user: String) -> bool:
	return not Session.is_in_session() or serial == 0 or initial or loaded.has(user)


## This peer's own world holds the current arena (true outside arenas and for the match load).
func world_current() -> bool:
	return serial == 0 or initial or local_serial == serial


## Connected players (not away) who have not loaded the current arena yet.
func waiting_for() -> Array[String]:
	var out: Array[String] = []
	if serial == 0 or initial:
		return out
	for entry: Dictionary in Session.roster_list():
		var user := str(entry.user_id)
		if not loaded.has(user) and not bool(entry.get("away", false)):
			out.append(user)
	return out


## The configured loading timeout (ms; developer test timings may shorten it: "arena").
func timeout_ms() -> int:
	return roundi(MatchPhases.timing("arena", Balance.active().arena_load_timeout_seconds) * 1000.0)


## The current arena for a world loader: {serial, round, scene, descriptor, match} ({} = none).
func current_arena() -> Dictionary:
	if serial == 0:
		return {}
	return {serial = serial, round = round_id, scene = scene, descriptor = descriptor, match = match_id}


## The current arena when it belongs to the match this PC is in (Session.match_id), else {}: a
## match load waits for it instead of building the previous match's arena.
func match_arena() -> Dictionary:
	if serial == 0 or match_id == 0 or match_id != Session.match_id:
		return {}
	return current_arena()


## "seed 0000-0007-BF6HA" for a generated arena, else the scene's file name.
func arena_name() -> String:
	if descriptor.is_empty():
		return scene.get_file()
	var d := GenDescriptor.from_bytes(descriptor)
	return "seed %s" % GenDescriptor.seed_text(d.seed_value) if d != null else "seed ?"


## "arena 3 (round 3, graybox_arena.tscn) · this PC ready · loaded 2 · waiting for Bob" (F3).
func describe() -> String:
	if serial == 0:
		return "none"
	var names := waiting_text()
	return "arena %d (round %d, %s%s) · this PC %s · loaded %d%s%s%s" % [serial, round_id, arena_name(),
		", match load" if initial else "", "ready" if local_serial == serial else "loading", loaded.size(),
		(" · waiting for " + names) if names != "" else "", " · released" if released else "",
		(" · %d late" % late.size()) if not late.is_empty() else ""]


## Players still loading, by name ("" when nobody), for the HUD's loading line.
func waiting_text() -> String:
	var names := PackedStringArray()
	for user: String in waiting_for():
		names.append(_name(user))
	return ", ".join(names)


# --- Loading (every peer) ----------------------------------------------------------------------

## The world loader finished building arena `arena_serial` and it is in place.
func report_loaded(arena_serial: int) -> void:
	if arena_serial == _pending:
		_pending = 0
	if arena_serial != serial:
		stats.stale_reports += 1
		if arena_serial < serial and not initial and _pending != serial and Session.state == Session.State.ACTIVE:
			_request_local()  # a newer arena was requested meanwhile
		return
	_set_local(arena_serial)
	if Session.is_host:
		WorldSync.clear_teleport_carry()  # every character of the new world is registered
		_host_mark(Session.local_user_id())
	elif Session.link_up():
		_rpc_loaded.rpc_id(1, arena_serial)
	arena_changed.emit()


func _set_local(arena_serial: int) -> void:
	local_serial = arena_serial
	WorldSync.arena_tag = "#a%d" % arena_serial


func _request_local() -> void:
	stats.reloads += 1
	_pending = serial
	if Session.is_host:
		WorldSync.carry_teleports()
	AppLog.info("match", "Loading arena %d (round serial %d, %s)." % [serial, round_id, arena_name()])
	arena_requested.emit(current_arena())


## Every peer: a newer arena than this peer had. A round change (not the match load) resets what
## belonged to the old world and replaces the world now; the match load is the Session loader's.
func _on_new_arena() -> void:
	if not initial:
		arena_replaced.emit(serial)
		if Session.state == Session.State.ACTIVE and local_serial != serial and _pending != serial:
			_request_local()
			return
	if Session.state != Session.State.ACTIVE and _pending == 0 and WorldSync.world != null:
		# A reconnection (or the match load) whose world attached before this PC learnt the arena:
		# that world holds it, so the recovery snapshot's world sections apply.
		_set_local(serial)


## A world attached that no arena reload of this peer built (the match load, a late join or a
## reconnection): it holds the current arena.
func _on_world(world: Node) -> void:
	if world == null or _pending != 0 or serial == 0:
		return
	_set_local(serial)
	if not Session.is_host and not initial and Session.link_up():
		_rpc_loaded.rpc_id(1, serial)
	arena_changed.emit()


func _on_match_state(state: Session.State) -> void:
	if state == Session.State.ACTIVE:
		if initial and serial > 0:
			# The match load's barrier: every peer loaded the first arena.
			_set_local(serial)
			if Session.is_host:
				for entry: Dictionary in Session.roster_list():
					if not bool(entry.get("away", false)) and not loaded.has(str(entry.user_id)):
						loaded.append(str(entry.user_id))
				publish()
			arena_changed.emit()
		elif not Session.is_host and serial > 0 and local_serial == serial and Session.link_up():
			_rpc_loaded.rpc_id(1, serial)  # a late joiner or returning player, now synchronized
		return
	_pending = 0
	WorldSync.clear_teleport_carry()
	if not Session.is_in_session() or state == Session.State.LOBBY:
		local_serial = 0
		WorldSync.arena_tag = ""
		arena_changed.emit()


## Client: a new host does not know what this PC reported to the previous one.
func _report_again() -> void:
	if Session.is_host or serial == 0 or local_serial != serial or initial or not Session.link_up():
		return
	stats.re_reports += 1
	_rpc_loaded.rpc_id(1, serial)


# --- Host --------------------------------------------------------------------------------------

func _on_phase(phase: PhaseMachine.Phase, _previous: PhaseMachine.Phase) -> void:
	if Session.is_host and phase == PhaseMachine.Phase.LOADING:
		_host_new_arena(Session.state != Session.State.ACTIVE)


## Host: the arena of the round that is beginning. `is_initial`: loaded by the match load.
func _host_new_arena(is_initial: bool) -> void:
	serial = mini(serial + 1, MAX_SERIAL)
	round_id = GameState.round_id()
	scene = Session.world_scene()
	match_id = Session.match_id
	descriptor = _next_descriptor() if ArenaLoader.is_generated(scene) else PackedByteArray()
	initial = is_initial
	loaded.clear()
	late.clear()
	_placed.clear()
	released = false
	_began_at = Time.get_ticks_msec()
	stats.arenas += 1
	AppLog.info("match", "Arena %d for round serial %d: %s%s." % [serial, round_id, scene if descriptor.is_empty() else arena_name(),
		" (match load)" if initial else ""])
	publish()
	if not initial:
		arena_replaced.emit(serial)
		_request_local()
	arena_changed.emit()


## Host (MatchPhases.arena_ready): LOADING may end. The match load passes with the Session barrier;
## a round change when every connected player loaded the arena, or after the timeout (the late
## players are logged and join when ready). The host's own world is always waited for.
func barrier_passed() -> bool:
	if not Session.is_host:
		return false
	if released:
		return true
	if initial:
		released = Session.state == Session.State.ACTIVE
	elif loaded.has(Session.local_user_id()):
		var waiting := waiting_for()
		if waiting.is_empty():
			released = true
		elif Time.get_ticks_msec() - _began_at >= timeout_ms():
			released = true
			late = waiting
			stats.timeouts += 1
			var names := PackedStringArray()
			for user: String in waiting:
				names.append(_name(user))
			AppLog.warn("match", "Arena %d: %s did not load within %.0f s; the round starts and they join when ready." % [serial,
				", ".join(names), timeout_ms() / 1000.0])
	if released:
		publish()
		arena_changed.emit()
	return released


func _host_mark(user: String) -> void:
	if loaded.has(user):
		return
	loaded.append(user)
	if late.has(user):
		late.erase(user)
		stats.late_loads += 1
		AppLog.info("match", "%s loaded arena %d late and joins the round." % [_name(user), serial])
	_place_loaded()
	publish()
	arena_changed.emit()


## Host: every player who holds the current arena (once this host's own world holds it too) is put
## at its fixed spawn with a new teleport sequence: states its PC sent from the previous arena carry
## an older sequence and are ignored (WorldSync), and the match hold anchors there.
func _place_loaded() -> void:
	var world := WorldSync.world
	if initial or local_serial != serial or world == null:
		return
	for user: String in loaded:
		if _placed.has(user) or user == Session.local_user_id() or not WorldSync.players.has(user):
			continue
		var at := world.spawn_transform(world.assigned_spawn(user))
		WorldSync.teleport_player(user, at.origin, at.basis.get_euler().y)
		_placed[user] = true
		stats.placed += 1


## Client -> host: this PC's world holds arena `arena_serial`.
@rpc("any_peer", "call_remote", "reliable")
func _rpc_loaded(arena_serial: Variant) -> void:
	var user := request_user()
	if user == "" or not allow_request(user, "arena", 4.0, 4.0) or not Wire.is_int_in(arena_serial, 1, MAX_SERIAL):
		return
	if int(arena_serial) == serial:
		_host_mark(user)


func _name(user: String) -> String:
	return str(Session.roster.get(user, {}).get("name", "a player"))


## Host, PBZ-088: the generation request of a new arena: a random seed (or the developer seed
## sequence) for the connected players (2–8; the size weighting input, GenDescriptor.players).
func _next_descriptor() -> PackedByteArray:
	var players := 0
	for entry: Dictionary in Session.roster_list():
		if not bool(entry.get("away", false)):
			players += 1
	var seed_value := GenDescriptor.random_seed()
	if test_seed >= 0:
		seed_value = (test_seed + maxi(serial - 1, 0)) & GenDescriptor.SEED_MAX
	return GenDescriptor.create(seed_value, clampi(players, GenDescriptor.MIN_PLAYERS, GenDescriptor.MAX_PLAYERS)).to_bytes()


static func _cli_seed() -> int:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--arena-seed=") and Product.developer_mode():
			return GenDescriptor.parse_seed(arg.get_slice("=", 1))
	return -1
