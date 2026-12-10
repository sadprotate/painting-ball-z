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
## every peer.
##
## PBZ-089 (GEN-01, GEN-04, GEN-14, GEN-17; generation.md "Descriptor replication and signature
## verification"): the host's own generation decides each arena. Its ArenaLoader hands the result
## to host_resolved(): the record's request becomes the resolved descriptor (candidate, fallback
## flag, signature), replicated to everyone, with a fallback announced to every player. Until
## then nobody can have built the arena, so a seed the host cannot generate is replaced in place
## by a new random seed (at most MAX_REGENERATIONS times, announced; then everyone returns to the
## lobby with the error). Clients generate the same request meanwhile and build their own result
## only when it equals the resolved descriptor; otherwise they receive the host's layout once
## (ArenaLayout, SnapshotTransfer chunks, paced). A load that still fails is explicit: a notice
## and a reconnection that keeps the player's place (the recovery loop; the arena is then
## reproduced from the resolved record), or, the second time for the same arena or when no
## reconnection is possible, leaving with the error (load_failed). Each player's loading stage
## (generating, checking, receiving the layout, failed) is reported to the host and replicated
## for the loading line and F3.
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
## PBZ-089: new seeds the host tries for one arena after failed generations before it gives up.
const MAX_REGENERATIONS := 3
## PBZ-089: layout chunks the host sends per frame (a layout is at most about 21 chunks).
const LAYOUT_CHUNKS_PER_FRAME := 4

## PBZ-088 developer and test aid: the seed of the session's first generated arena (each later
## arena takes the next seed), from `--arena-seed=<seed code, number or phrase>` in developer mode;
## -1 = a random seed per arena (the normal rule).
static var test_seed := _cli_seed()
## PBZ-089 test aid (e2e; never set by the game): the host refuses every layout request.
static var test_refuse_layout := false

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
## PBZ-089: each loading player's stage (ArenaLoader.Stage: generating, checking, receiving the
## layout, failed; the host's view, replicated; players who loaded the arena have none).
var progress: Dictionary = {}
## Host, PBZ-089: failed generations of the current arena replaced by a new seed.
var regenerations := 0
## The arena this peer's own world holds (0 = none).
var local_serial := 0
var stats := {arenas = 0, reloads = 0, timeouts = 0, late_loads = 0, re_reports = 0, stale_reports = 0, placed = 0,
	resolved = 0, regenerations = 0, layouts_sent = 0, layouts_refused = 0, layout_requests = 0, layouts_received = 0,
	layout_errors = 0, load_failures = 0, reconnects = 0, rotation_saved = 0, rotation_new = 0}
## Host (PBZ-071): the next endless arena's descriptor bytes (MatchPhases.host_endless and
## host_endless_arena; empty = a random seed), consumed by the next arena; then `_endless_saved`.
var endless_choice := PackedByteArray()
var _endless_saved: GenDescriptor = null
var _began_at := 0.0  # host: this PC's ms at which loading of the current arena began
var _pending := 0  # the arena this peer's world loader is building (0 = none)
var _placed: Dictionary = {}  # host: users put at their spawn in the current arena
var _layout_serial := 0  # host: the arena whose resolved definition is kept for transfers
var _layout_definition: Dictionary = {}
var _layout_bytes := PackedByteArray()  # host: its ArenaLayout form (encoded on the first request)
var _layout_id := 0  # host: transfer ids
var _layout_queue: Array = []  # host: [peer, chunk] still to send (paced)
var _layout_wanted := 0  # client: the arena whose layout this PC requested
var _layout_result: Dictionary = {}  # client: {serial, definition, bytes} or {serial, error}
var _layout_receiver := SnapshotTransfer.Receiver.new()
var _failed_key := ""  # client: "match:arena" whose load already failed once (kept across the reconnection)


func _ready() -> void:
	super._ready()
	MatchPhases.arena_ready = barrier_passed
	MatchPhases.phase_changed.connect(_on_phase)
	Session.state_changed.connect(_on_match_state)
	Session.host_changed.connect(func(_user: String) -> void:
			_report_again.call_deferred()
			_request_layout_again.call_deferred())
	WorldSync.world_changed.connect(_on_world)
	DevControl.register("arena_seed", "Next Arena Seed", _dev_arena_seed, {section = DevControl.ARENA_SECTION,
		help = "The next generated arena uses this seed (empty: a new random seed, shown in the announcement). Applies when the next arena is made.",
		input = "seed code, number or phrase"})


func _section_key() -> String:
	return SECTION


func _section_depends() -> Array:
	return ["session", "game_ids", "match_phases"]


## 2: PBZ-088 added the descriptor and the match; 3: PBZ-089 the loading stages.
func _section_version() -> int:
	return 3


func _capture_state() -> Variant:
	return {a = serial, r = round_id, s = scene, i = initial, l = loaded.duplicate(), d = released, t = late.duplicate(),
		g = descriptor, m = match_id, p = progress.duplicate()}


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
	if not d.get("p") is Dictionary or (d.p as Dictionary).size() > MAX_TRACKED:
		return "arena loading status malformed"
	for user: Variant in d.p:
		if not Wire.is_user_id(user) or not Wire.is_int_in((d.p as Dictionary)[user], ArenaLoader.Stage.GENERATING, ArenaLoader.Stage.FAILED):
			return "arena loading status malformed"
	return ""


func _restore_state(data: Variant, as_host: bool) -> void:
	var d := data as Dictionary
	if int(d.a) < serial and not adopting:
		return  # older than what this peer already has (a late message, or an older capture)
	# PBZ-117: the first replication of a new host connection is adopted whatever its serial (a former
	# host may have begun an arena the new host never did): any other arena is a new one here.
	var newer := int(d.a) > serial or (adopting and int(d.a) != serial)
	serial = int(d.a)
	round_id = int(d.r)
	scene = str(d.s)
	descriptor = (d.g as PackedByteArray).duplicate()
	match_id = int(d.m)
	initial = bool(d.i)
	loaded.assign((d.l as Array).map(func(u: Variant) -> String: return str(u)))
	released = bool(d.d)
	late.assign((d.t as Array).map(func(u: Variant) -> String: return str(u)))
	progress = (d.p as Dictionary).duplicate()
	if as_host:
		# A new host: its own timeout window; the players the previous host had placed keep their
		# places (the recovery restores them); this PC counts as loaded if its world holds the arena.
		# Its layout for transfers comes from its own world or loader (_host_layout).
		_began_at = Time.get_ticks_msec()
		_placed.clear()
		_layout_serial = 0
		_layout_definition = {}
		_layout_bytes = PackedByteArray()
		_layout_queue.clear()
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
	progress.clear()
	regenerations = 0
	local_serial = 0
	_began_at = 0.0
	_pending = 0
	_placed.clear()
	_layout_serial = 0
	_layout_definition = {}
	_layout_bytes = PackedByteArray()
	_layout_queue.clear()
	_layout_wanted = 0
	_layout_result = {}
	_layout_receiver = SnapshotTransfer.Receiver.new()
	endless_choice = PackedByteArray()
	_endless_saved = null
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


## PBZ-089: the host's resolved descriptor bytes of arena `arena_serial` (empty while the host is
## still generating it, for a hand-made scene and for another arena).
func resolution(arena_serial: int) -> PackedByteArray:
	if arena_serial != serial or arena_serial == 0 or descriptor.is_empty():
		return PackedByteArray()
	var d := GenDescriptor.from_bytes(descriptor)
	return descriptor if d != null and d.is_resolved() else PackedByteArray()


## "seed 0000-0007-BF6HA" for a generated arena, else the scene's file name.
func arena_name() -> String:
	if descriptor.is_empty():
		return scene.get_file()
	var d := GenDescriptor.from_bytes(descriptor)
	return "seed %s" % GenDescriptor.seed_text(d.seed_value) if d != null else "seed ?"


## "arena 3 (round 3, graybox_arena.tscn) · this PC ready · loaded 2 · waiting for Bob · gravity ×1" (F3;
## the gravity is this PC's world's once it plays the current arena, PBZ-093).
func describe() -> String:
	if serial == 0:
		return "none"
	var names := waiting_text()
	var world := WorldSync.world as GeneratedArena
	var extra := ""
	var current := WorldSync.world
	if local_serial == serial and current != null:
		extra += " · gravity ×%s" % GenSelectionStage.gravity_text(current.gravity_multiplier_value())
	if local_serial == serial and world != null and world.from_layout:
		extra += " · built from the host's layout"
	if stats.layouts_sent > 0 or stats.regenerations > 0:
		extra += " · layouts sent %d · new seeds %d" % [stats.layouts_sent, stats.regenerations]
	if stats.rotation_saved > 0 or stats.rotation_new > 0:
		extra += " · saved arenas %d · new generations %d" % [stats.rotation_saved, stats.rotation_new]
	return "arena %d (round %d, %s%s%s) · this PC %s · loaded %d%s%s%s%s" % [serial, round_id, arena_name(),
		", match load" if initial else "", ", resolved" if not resolution(serial).is_empty() else "",
		"ready" if local_serial == serial else "loading", loaded.size(), (" · waiting for " + names) if names != "" else "",
		" · released" if released else "", (" · %d late" % late.size()) if not late.is_empty() else "", extra]


## Players still loading, by name with their stage ("" when nobody), for the HUD's loading line:
## "Bob (receiving the layout), Ann (generating)".
func waiting_text() -> String:
	var names := PackedStringArray()
	for user: String in waiting_for():
		var at := int(progress.get(user, 0))
		names.append(_name(user) + ((" (%s)" % ArenaLoader.stage_text(at)) if at > 0 else ""))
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


## PBZ-089, every peer: this PC's loading stage of arena `arena_serial` (ArenaLoader.Stage), for
## the host's per-player status.
func report_progress(arena_serial: int, loading_stage: int) -> void:
	if arena_serial != serial or arena_serial == 0:
		return
	if Session.is_host:
		_host_progress(Session.local_user_id(), loading_stage)
	elif Session.link_up():
		_rpc_progress.rpc_id(1, arena_serial, loading_stage)


## PBZ-089, client: asks the host for its layout of arena `arena_serial` (ArenaLoader, once per
## load); layout() then delivers it or the error.
func request_layout(arena_serial: int) -> void:
	_layout_wanted = arena_serial
	_layout_result = {}
	_layout_receiver = SnapshotTransfer.Receiver.new()
	stats.layout_requests += 1
	if Session.is_host or not Session.link_up():
		_layout_result = {serial = arena_serial, error = "no connection to the host"}
		return
	AppLog.info("match", "Requesting the host's layout of arena %d." % arena_serial)
	_rpc_layout_request.rpc_id(1, arena_serial)


## Client: {} while the layout of arena `arena_serial` is on its way, then {serial, definition,
## bytes} or {serial, error}.
func layout(arena_serial: int) -> Dictionary:
	return _layout_result if int(_layout_result.get("serial", 0)) == arena_serial and arena_serial > 0 else {}


## Client: one chunk of the requested layout; once complete it must decode to the resolved arena.
func receive_layout_chunk(chunk: Variant) -> void:
	if Session.is_host or _layout_wanted == 0 or _layout_wanted != serial or not _layout_result.is_empty() \
			or not chunk is PackedByteArray or (chunk as PackedByteArray).size() > SnapshotTransfer.HEADER_SIZE + SnapshotTransfer.CHUNK_PAYLOAD:
		return
	var status := _layout_receiver.push(chunk, Time.get_ticks_msec())
	if status == SnapshotTransfer.Status.REJECTED:
		_layout_result = {serial = _layout_wanted, error = _layout_receiver.last_error}
	elif status == SnapshotTransfer.Status.COMPLETE:
		var bytes := _layout_receiver.result()
		var host_view := GenDescriptor.from_bytes(resolution(_layout_wanted))
		var got := ArenaLayout.decode(bytes, host_view.signature if host_view != null else PackedByteArray())
		got.serial = _layout_wanted
		got.bytes = bytes.size()
		_layout_result = got
	else:
		return
	if _layout_result.has("error"):
		stats.layout_errors += 1
		AppLog.warn("match", "The host's layout of arena %d was rejected: %s." % [_layout_wanted, _layout_result.error])
	else:
		stats.layouts_received += 1
		AppLog.info("match", "Received the host's layout of arena %d (%d bytes)." % [_layout_wanted, int(_layout_result.bytes)])


## PBZ-089, every peer: the world loader could not build arena `arena_serial` (ArenaLoader, after
## the load finished). The host returns everyone to the lobby with the error (it cannot run the
## round). A client says so and reconnects, keeping its place; the second failure of the same
## arena, or a failure no reconnection can follow (the match load), leaves with the error.
func load_failed(arena_serial: int, error: String) -> void:
	stats.load_failures += 1
	if arena_serial != serial or arena_serial == 0 or not Session.is_in_session():
		return  # another arena meanwhile, or the session ended
	if _pending == arena_serial:
		_pending = 0
	if Session.is_host:
		var text := "The host could not build the arena (%s)." % error.trim_suffix(".")
		AppLog.error("match", text)
		if Session.state in [Session.State.STARTING, Session.State.LOADING, Session.State.ACTIVE]:
			Session.system_message(text + " Everyone returns to the lobby.")
			Session.return_to_lobby()
		return
	report_progress(arena_serial, ArenaLoader.Stage.FAILED)
	var action := failure_action(arena_serial)
	AppLog.error("match", "Arena %d could not be loaded on this PC: %s (%s)." % [arena_serial, error, action])
	if action == "reconnect":
		stats.reconnects += 1
		Session.local_notice("This PC could not load the arena (%s). Reconnecting to the host." % error.trim_suffix("."))
		await get_tree().create_timer(0.25, true, false, true).timeout  # the failed status reaches the host first
		if Session.is_in_session() and not Session.is_host and serial == arena_serial:
			Session.recovery_node.host_link_lost("the arena could not be loaded")
	else:
		Session.leave("This PC could not load the session's arena: %s." % error.trim_suffix("."), "Arena not loaded")


## Client: "reconnect" the first time an arena of this match fails on this PC while a reconnection
## can restore its place, else "leave" (never a reconnection loop).
func failure_action(arena_serial: int) -> String:
	var key := "%d:%d" % [match_id, arena_serial]
	var first := _failed_key != key
	_failed_key = key
	var can_reconnect := Session.state == Session.State.ACTIVE and Session.reconnect_enabled() \
			and Session.recovery.can_enter(RecoveryState.Phase.INTERRUPTED)
	return "reconnect" if first and can_reconnect else "leave"


## Client: a layout request still unanswered when the host changed goes to the new host.
func _request_layout_again() -> void:
	if Session.is_host or _layout_wanted == 0 or _layout_wanted != serial or not _layout_result.is_empty() or not Session.link_up():
		return
	_layout_receiver = SnapshotTransfer.Receiver.new()
	_rpc_layout_request.rpc_id(1, _layout_wanted)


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
## `replacement` (PBZ-089): replaces a resolved arena this host cannot build (same round; its
## regeneration count continues).
func _host_new_arena(is_initial: bool, replacement := false) -> void:
	serial = mini(serial + 1, MAX_SERIAL)
	round_id = GameState.round_id()
	scene = Session.world_scene()
	match_id = Session.match_id
	descriptor = _next_descriptor(replacement) if ArenaLoader.is_generated(scene) else PackedByteArray()
	initial = is_initial
	loaded.clear()
	late.clear()
	progress.clear()
	_placed.clear()
	if not replacement:
		regenerations = 0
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
	progress.erase(user)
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
## `replacement` (PBZ-089): always a random seed (the replaced seed failed).
func _next_descriptor(replacement := false) -> PackedByteArray:
	var players := _players_now()
	if not replacement:
		if MatchPhases.machine.endless:  # PBZ-071: the host's endless choice (consumed once), never the rotation
			_endless_saved = GenDescriptor.from_bytes(endless_choice) if not endless_choice.is_empty() else null
			endless_choice = PackedByteArray()
		var forced := DevControl.take_next_seed()  # PBZ-154: a developer's seed comes first, once
		if forced >= 0:
			return GenDescriptor.create(forced, players).to_bytes()
		var planned := _saved_request(_planned_saved(), players)
		if not planned.is_empty():
			return planned
	var seed_value := GenDescriptor.random_seed()
	if test_seed >= 0 and not replacement:
		seed_value = (test_seed + maxi(serial - 1, 0)) & GenDescriptor.SEED_MAX
	return GenDescriptor.create(seed_value, players).to_bytes()


## Host, developer action "arena_seed" (PBZ-154; DevControl checked the host's developer mode and
## the requester): `{text}` is a seed code, a number or a phrase; empty picks a random seed, which
## the announcement shows so the arena can be reproduced.
func _dev_arena_seed(_user: String, args: Dictionary) -> String:
	var text: Variant = args.get("text", "")
	if typeof(text) != TYPE_STRING:
		return "The seed must be text."
	var value := GenDescriptor.random_seed() if str(text).strip_edges() == "" else GenDescriptor.parse_seed(str(text))
	if value < 0:
		return "Not a seed: a seed code, a number or a phrase of at most %d characters." % GenDescriptor.MAX_PHRASE
	DevControl.next_seed = value
	DevControl.note("seed %s for the next arena" % GenDescriptor.seed_text(value))
	return ""


## The generation player count of a new arena: the players present (not away), 2–8.
func _players_now() -> int:
	var players := 0
	for entry: Dictionary in Session.roster_list():
		if not bool(entry.get("away", false)):
			players += 1
	return clampi(players, GenDescriptor.MIN_PLAYERS, GenDescriptor.MAX_PLAYERS)


# --- Rotations (PBZ-092) ---------------------------------------------------------------------------

## The saved arena this map was planned from, or null for a random map: in endless play the
## host's choice for it (PBZ-071; host memory), otherwise this round's rotation slot (MatchSetup
## options, the map's index in its cycle).
func _planned_saved() -> GenDescriptor:
	if MatchPhases.machine.endless:
		return _endless_saved
	var slot := MatchSetup.options.slot_for(GameState.ids.round_in_cycle)
	return GenDescriptor.from_bytes(slot) if not slot.is_empty() else null


## The request for a saved arena (`saved`), or empty for a random map (null). Exactly the saved
## request (its original player count: the terrain never follows the roster) when the generator
## version and profile match; otherwise a new generation from the same seed with this version's
## settings for at least the roster, announced as not a reproduction (GAME.md §9.4, owner decision
## 2026-12-07). Too few spawns for the roster is known after generation (host_resolved).
func _saved_request(saved: GenDescriptor, players: int) -> PackedByteArray:
	if saved == null:
		return PackedByteArray()
	var compat := saved.compatibility(players)
	if compat != GenDescriptor.Compat.EXACT:
		stats.rotation_new += 1
		var text := "Saved arena %s: %s." % [GenDescriptor.seed_text(saved.seed_value), GenDescriptor.COMPAT_TEXT[compat]]
		AppLog.info("match", text)
		Session.system_message(text)
		return GenDescriptor.create(saved.seed_value, maxi(saved.players, players)).to_bytes()
	stats.rotation_saved += 1
	return request_of(saved).to_bytes()


## The request part of a descriptor (its resolution removed).
static func request_of(d: GenDescriptor) -> GenDescriptor:
	var r := d.copy()
	r.attempt = -1
	r.fallback = false
	r.signature = PackedByteArray()
	return r


## Host, after its own generation of an unresolved request (host_resolved): {retry} when the arena
## has fewer spawns than the roster and was generated for fewer players (a saved arena): a new
## generation from the same seed for the roster, in place (nobody holds the arena yet), announced.
## A saved resolved arena that generated differently here is announced as not a reproduction.
func _host_check_rotation(current: GenDescriptor, made: GenResult) -> Dictionary:
	var players := _players_now()
	var spawns: Variant = made.definition.get("spawns")
	var count := (spawns as Array).size() if spawns is Array else 0
	var label := GenDescriptor.seed_text(current.seed_value)
	if count < players and current.players < players:
		stats.rotation_new += 1
		var text := "Saved arena %s has %d spawns for %d players: a new generation from the same seed, not a reproduction." % [label, count, players]
		AppLog.info("match", text)
		Session.system_message(text)
		descriptor = GenDescriptor.create(current.seed_value, players).to_bytes()
		progress.clear()
		publish()
		arena_changed.emit()
		return {retry = descriptor}
	var saved := _planned_saved()
	if saved != null and saved.is_resolved() and request_of(saved).request_bytes() == current.request_bytes() \
			and made.descriptor.to_bytes() != saved.to_bytes():
		stats.rotation_new += 1
		var text := "Saved arena %s did not reproduce exactly here: a new generation from the same seed, not a reproduction." % label
		AppLog.warn("match", text)
		Session.system_message(text)
	return {}


# --- Descriptor resolution and layout transfer (PBZ-089) ------------------------------------------

## Host: its ArenaLoader generated `made` for arena `arena_serial`. {} = build it (the arena is
## now resolved: replicated, a fallback announced); {retry = descriptor bytes} = generate that
## request (this one failed and got a new seed, or the loader had an older request); {error} =
## no playable arena (the loader fails and load_failed returns everyone to the lobby).
func host_resolved(arena_serial: int, made: GenResult) -> Dictionary:
	if not Session.is_host or arena_serial != serial or arena_serial == 0 or descriptor.is_empty():
		return {}  # another arena meanwhile: its report is stale and the current one is loaded
	var current := GenDescriptor.from_bytes(descriptor)
	var usable := made != null and made.ok() and made.descriptor != null
	var reason := "no result" if made == null else made.error
	if made != null and made.descriptor != null and made.descriptor.request_bytes() != current.request_bytes():
		return {retry = descriptor}  # the loader had another request: the current one (resolved: reproduced)
	if current.is_resolved():
		# Continued from a previous host (migration during loading) or loaded again: the recorded arena.
		if usable and made.descriptor.to_bytes() == descriptor:
			_keep_layout(made.definition)
			return {}
		return _host_replace(reason if not usable else "this PC's arena does not match the recorded signature", true)
	if not usable:
		return _host_replace(reason, false)
	var checked := _host_check_rotation(current, made)
	if not checked.is_empty():
		return checked
	descriptor = made.descriptor.to_bytes()
	_keep_layout(made.definition)
	stats.resolved += 1
	AppLog.info("match", "Arena %d resolved by the host: %s." % [serial, made.summary()])
	if made.status == GenResult.Status.FALLBACK:
		Session.system_message("%s (seed %s)" % [GenResult.FALLBACK_NOTICE.trim_suffix("."), GenDescriptor.seed_text(made.descriptor.seed_value)])
	publish()
	arena_changed.emit()
	return {}


## Host: the current arena's seed cannot be used: a new random seed, in place while nobody can
## hold the arena yet (`was_resolved` false), else a new arena for everyone. After
## MAX_REGENERATIONS new seeds: {error}.
func _host_replace(reason: String, was_resolved: bool) -> Dictionary:
	var old := GenDescriptor.from_bytes(descriptor)
	var label := GenDescriptor.seed_text(old.seed_value) if old != null else "?"
	regenerations += 1
	if regenerations > MAX_REGENERATIONS or (was_resolved and Session.state != Session.State.ACTIVE):
		var text := "No playable arena could be generated (seed %s: %s)" % [label, reason.trim_suffix(".")]
		AppLog.error("match", text + ".")
		return {error = text}
	stats.regenerations += 1
	AppLog.warn("match", "Arena %d: seed %s cannot be used (%s); a new seed replaces it (%d of %d)." % [serial, label, reason,
		regenerations, MAX_REGENERATIONS])
	Session.system_message("The arena of seed %s could not be generated, so a new seed is used." % label)
	if was_resolved:
		_host_new_arena(false, true)  # players may hold the recorded arena: everyone loads the new one
		return {error = "the arena was replaced"}
	descriptor = _next_descriptor(true)
	progress.clear()
	publish()
	arena_changed.emit()
	return {retry = descriptor}


func _keep_layout(definition: Dictionary) -> void:
	_layout_serial = serial
	_layout_definition = definition
	_layout_bytes = PackedByteArray()


## Host: the current arena's layout bytes (ArenaLayout), from its loader's result or else from its
## own world when that holds the resolved arena (a new host). Empty when it has none.
func _host_layout() -> PackedByteArray:
	if _layout_serial != serial:
		var world := WorldSync.world as GeneratedArena
		if resolution(serial).is_empty() or local_serial != serial or world == null or world.descriptor == null \
				or world.descriptor.to_bytes() != descriptor:
			return PackedByteArray()
		_keep_layout(world.definition)
	if _layout_bytes.is_empty():
		_layout_bytes = ArenaLayout.encode(_layout_definition)
	return _layout_bytes


## Host: the chunks of the layout of arena `arena_serial` for one transfer, or why it is refused.
func host_layout_chunks(arena_serial: int) -> Variant:
	if test_refuse_layout:
		return "the host refuses layout transfers (test)"
	if arena_serial != serial or resolution(serial).is_empty():
		return "that arena is not the host's current resolved arena"
	var bytes := _host_layout()
	if bytes.is_empty():
		return "the host has no layout of this arena"
	_layout_id += 1
	var chunks := SnapshotTransfer.split(bytes, _layout_id)
	if chunks.is_empty():
		return "the layout is too large"
	return chunks


func _host_progress(user: String, loading_stage: int) -> void:
	if loaded.has(user) or int(progress.get(user, 0)) == loading_stage:
		return
	progress[user] = loading_stage
	if loading_stage == ArenaLoader.Stage.FAILED:
		AppLog.warn("match", "%s could not load arena %d." % [_name(user), serial])
	publish()
	arena_changed.emit()


## Host: layout chunks go out a few per frame, so a transfer never starves movement.
func _process(_delta: float) -> void:
	var sent := 0
	while not _layout_queue.is_empty() and sent < LAYOUT_CHUNKS_PER_FRAME:
		var item: Array = _layout_queue.pop_front()
		sent += 1
		if Session.is_host and multiplayer.has_multiplayer_peer() and multiplayer.get_peers().has(int(item[0])):
			_rpc_layout_chunk.rpc_id(int(item[0]), item[1])


## Client -> host: this PC's loading stage of arena `arena_serial`.
@rpc("any_peer", "call_remote", "reliable")
func _rpc_progress(arena_serial: Variant, loading_stage: Variant) -> void:
	var user := request_user()
	if user == "" or not allow_request(user, "arena_progress", 2.0, 8.0) or not Wire.is_int_in(arena_serial, 1, MAX_SERIAL) \
			or not Wire.is_int_in(loading_stage, ArenaLoader.Stage.GENERATING, ArenaLoader.Stage.FAILED):
		return
	if int(arena_serial) == serial:
		_host_progress(user, int(loading_stage))


## Client -> host: send me your layout of arena `arena_serial` (my own generation did not match).
@rpc("any_peer", "call_remote", "reliable")
func _rpc_layout_request(arena_serial: Variant) -> void:
	var user := request_user()
	if user == "" or not Wire.is_int_in(arena_serial, 1, MAX_SERIAL):
		return
	var peer := multiplayer.get_remote_sender_id()
	var answer: Variant = host_layout_chunks(int(arena_serial)) if allow_request(user, "arena_layout", 0.1, 3.0) else "too many layout requests"
	if answer is String:
		stats.layouts_refused += 1
		AppLog.warn("match", "Layout of arena %d refused to %s: %s." % [int(arena_serial), _name(user), answer])
		_rpc_layout_refused.rpc_id(peer, arena_serial, answer)
		return
	stats.layouts_sent += 1
	var chunks: Array = answer
	AppLog.info("match", "Sending the layout of arena %d to %s (%d bytes, %d chunks)." % [serial, _name(user), _layout_bytes.size(), chunks.size()])
	for chunk: Variant in chunks:
		_layout_queue.append([peer, chunk])


@rpc("authority", "call_remote", "reliable")
func _rpc_layout_chunk(chunk: Variant) -> void:
	receive_layout_chunk(chunk)


@rpc("authority", "call_remote", "reliable")
func _rpc_layout_refused(arena_serial: Variant, reason: Variant) -> void:
	if Session.is_host or not Wire.is_int_in(arena_serial, 1, MAX_SERIAL) or int(arena_serial) != _layout_wanted or not _layout_result.is_empty():
		return
	stats.layout_errors += 1
	_layout_result = {serial = _layout_wanted, error = "refused: %s" % str(reason).left(160)}
	AppLog.warn("match", "The host refused the layout of arena %d: %s." % [_layout_wanted, str(reason).left(160)])


static func _cli_seed() -> int:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--arena-seed=") and Product.developer_mode():
			return GenDescriptor.parse_seed(arg.get_slice("=", 1))
	return -1
