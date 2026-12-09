extends GameSystem
## DevControl (autoload, PBZ-153; TESTING.md DEV-02; CLAUDE.md §4.3; testing_diagnostics.md
## "Developer menu (F5) and inspection (F4)"): the host-validated channel of the developer menu's
## shared actions, the ones that change what every player sees (later tasks register seeds, grants,
## upgrades, auras and phases here). Present on every peer, developer mode or not, so a request
## always reaches the host's node and a refusal is answered rather than lost.
##
## The host decides, whatever the requester claims: anyone may pass `--dev-tools` to a shipped
## build, so a request is accepted only when
##   - this peer is the host and is itself in developer mode (DevTools.enabled(): editor and debug
##     runs, or an exported build started with `-- --dev-tools`): a host in an ordinary build
##     refuses every developer action, for everyone;
##   - the requester is a connected roster player (identity from the transport, never the message),
##     within the rate budget, with a registered action id and small plain arguments;
##   - the action's own host check accepts the arguments (its `run` returns "" when done).
## Every accepted action is announced to every player as a system line ("DEV: Ann used Grant
## Money." with the action's detail, note()) and counted in this section's state, which is replicated and recovered through
## reconnection, host transfer and migration, so developer actions never change a match unnoticed.
## A request in flight when the host changes gets no answer; the menu says so after
## ANSWER_TIMEOUT_MS and the developer sends it again (the new host checks it anew).
## PBZ-154: the state also holds the seed a developer chose for the next generated arena
## (`next_seed`, MatchArena's "arena_seed" action; consumed by the next arena), so it survives a
## host change like the count.

signal answered(action_id: String, result: String)

const SECTION := "dev_control"
const MAX_ACTION_ID := 32
## Largest var_to_bytes size of a request's arguments.
const MAX_ARGS_BYTES := 512
const MAX_ANSWER_CHARS := 200
const MAX_LABEL_CHARS := 48
const REQUESTS_PER_SECOND := 2.0
const REQUEST_BURST := 6.0
## A client paces its own requests one below the host's burst (PBZ-155): a developer clicking too
## fast is told at once, and network jitter never makes the host drop a paced client's request.
const CLIENT_BURST := REQUEST_BURST - 1.0
const TOO_FAST := "Too many developer actions at once: wait a moment."
## Accepted actions kept in the replicated log (the count keeps growing). The whole state goes in
## one reliable message, so it stays far below the 1170-byte EOS packet (unit test_dev_tools).
const LOG_SIZE := 4
const MAX_USED := 1 << 30
const ANSWER_TIMEOUT_MS := 5000
## Menu sections of the shared actions (PBZ-154, PBZ-155).
const ARENA_SECTION := "Arena (shared)"
const PLAYER_SECTION := "Player (shared, for yourself)"
const MATCH_SECTION := "Match (shared)"
## PBZ-156: the hitbox and shot-path overlay (DevOverlay) is read-only but shows what a player would
## not otherwise see exactly (volumes, the aim's arc), so showing it is an announced shared action:
## nobody uses it in a match unnoticed. Not a menu button of its own (the overlay entries send it).
const OVERLAY_ACTION := "overlay"
const OVERLAY_HITBOXES := "hitboxes"
const OVERLAY_SHOTS := "shot paths"

## Registered shared actions: id -> {label, run: Callable(user_id: String, args: Dictionary) -> String}.
## The same code registers them on every peer; only the host's registry decides.
var actions: Dictionary = {}
## Replicated: whether the host accepts developer actions (its own developer mode), how many it
## accepted this session, and the latest ones: [{name, label}].
var host_allows := false
var used := 0
var history: Array[Dictionary] = []
## This peer's requests waiting for an answer: action id -> msec sent.
var pending: Dictionary = {}
var stats := {sent = 0, accepted = 0, refused = 0, dropped = 0, answers = 0, timeouts = 0}
## Tests: -1 = DevTools.enabled() decides this host's permission, 0 = refuse, 1 = allow.
var allow_override := -1
## PBZ-154: the seed of the next generated arena a developer chose (-1 = none: the normal rule).
var next_seed := -1
var _note := ""  # host: the running action's detail for its announcement (note())


func _section_key() -> String:
	return SECTION


func _ready() -> void:
	super()
	register(OVERLAY_ACTION, "Show Overlay", _run_overlay, {menu = false})


## Host: accepts a request to show the overlay `kind` (its detail in the announcement).
func _run_overlay(_user: String, args: Dictionary) -> String:
	var kind: Variant = text_arg(args)
	if kind not in [OVERLAY_HITBOXES, OVERLAY_SHOTS]:
		return "Unknown overlay."
	note(str(kind))
	return ""


# --- Registry (every peer) -----------------------------------------------------------------------

## Registers a shared developer action. `run(user_id, args) -> String` runs on the host only, after
## the checks above; it validates `args` itself and returns "" when done or why it refused.
## `options` (the menu's presentation, PBZ-154): `section` (default DevTools.SHARED_SECTION),
## `help`, `confirm` (asked first: a disruptive action), `input` (a text field's placeholder: the
## menu then sends `{text = <what was typed>}`) and `menu` (false: no button of its own, PBZ-156).
func register(id: String, label: String, run: Callable, options: Dictionary = {}) -> void:
	assert(valid_id(id) and label.length() <= MAX_LABEL_CHARS, "bad developer action %s" % id)
	actions[id] = {label = label, run = run, section = str(options.get("section", "")), help = str(options.get("help", "")),
		confirm = str(options.get("confirm", "")), input = str(options.get("input", "")), menu = bool(options.get("menu", true))}


## Host, inside an action's `run`: a short detail for its announcement ("DEV: Ann used Next Arena
## Seed (0000-0000-0001R).").
func note(text: String) -> void:
	_note = text.left(MAX_ANSWER_CHARS)


func unregister(id: String) -> void:
	actions.erase(id)


static func valid_id(value: Variant) -> bool:
	if typeof(value) != TYPE_STRING:
		return false
	var text := str(value)
	if text.is_empty() or text.length() > MAX_ACTION_ID:
		return false
	for c in text:
		if not (c == "_" or (c >= "a" and c <= "z") or (c >= "0" and c <= "9")):
			return false
	return true


## Plain, small arguments: a Dictionary with String or StringName keys (`{amount = 100}` makes
## StringName keys) whose encoding fits MAX_ARGS_BYTES.
static func valid_args(value: Variant) -> bool:
	if typeof(value) != TYPE_DICTIONARY:
		return false
	for key: Variant in (value as Dictionary).keys():
		if typeof(key) != TYPE_STRING and typeof(key) != TYPE_STRING_NAME:
			return false
	return var_to_bytes(value).size() <= MAX_ARGS_BYTES


## The text an action with an input received (`{text}`), stripped; null when absent or not text.
static func text_arg(args: Dictionary) -> Variant:
	var text: Variant = args.get("text", "")
	return str(text).strip_edges() if typeof(text) == TYPE_STRING else null


func label_of(id: String) -> String:
	return str((actions[id] as Dictionary).label) if actions.has(id) else id


## This peer, as host, accepts developer actions (its own developer mode; tests override).
func host_permits() -> bool:
	return DevTools.enabled() if allow_override < 0 else allow_override == 1


# --- Requests ------------------------------------------------------------------------------------

## Any peer: asks the host to run shared action `id`. Returns "" once sent (the answer arrives with
## `answered`) or why nothing was sent. The host answers its own requests at once.
func request(id: String, args: Dictionary = {}) -> String:
	if not Session.is_in_session():
		return "Not in a session."
	if not actions.has(id):
		return "Unknown developer action."
	if not valid_args(args):
		return "The action's arguments are too large."
	if not Session.is_host:
		if not Session.link_up():
			return "Not connected to the host."
		if not allow_request(Session.local_user_id(), "dev_send", REQUESTS_PER_SECOND, CLIENT_BURST):
			return TOO_FAST
	stats.sent += 1
	if Session.is_host:
		_answer(id, host_request(Session.local_user_id(), id, args))
		return ""
	pending[id] = Time.get_ticks_msec()
	_rpc_request.rpc_id(1, id, args)
	return ""


## Host: runs action `id` for roster player `user` after every check. "" = done (announced and
## counted), else the refusal.
func host_request(user: String, id: String, args: Dictionary) -> String:
	var result := _host_check(user, id, args)
	_note = ""
	if result == "":
		var action: Dictionary = actions[id]
		result = str((action.run as Callable).call(user, args))
	if result != "":
		stats.refused += 1
		AppLog.info("dev", "DEV: refused %s for %s: %s" % [id, user, result])
		return result.left(MAX_ANSWER_CHARS)
	stats.accepted += 1
	var name := str((Session.roster.get(user, {}) as Dictionary).get("name", "?"))
	used = mini(used + 1, MAX_USED)
	history.append({name = name.left(TextRules.NAME_MAX_LENGTH), label = label_of(id)})
	while history.size() > LOG_SIZE:
		history.pop_front()
	var detail := (" (%s)" % _note) if _note != "" else ""
	_note = ""
	AppLog.info("dev", "DEV: %s (%s) used %s%s." % [name, user, id, detail])
	Session.system_message("DEV: %s used %s%s." % [name, label_of(id), detail])
	state_changed.emit()
	publish()
	return ""


func _host_check(user: String, id: String, args: Dictionary) -> String:
	if not Session.is_host or not Session.is_in_session():
		return "Only the host runs developer actions."
	if not host_permits():
		return "The host is not in developer mode: developer actions are refused."
	if not Session.roster.has(user):
		return "Unknown player."
	if not actions.has(id):
		return "Unknown developer action."
	if not valid_args(args):
		return "The action's arguments are too large."
	return ""


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request(id: Variant, args: Variant) -> void:
	var user := request_user()
	if user == "":
		return
	if not allow_request(user, "dev", REQUESTS_PER_SECOND, REQUEST_BURST) or not valid_id(id) or not valid_args(args):
		stats.dropped += 1
		return
	var result := host_request(user, str(id), args as Dictionary)
	_rpc_answer.rpc_id(multiplayer.get_remote_sender_id(), str(id), result)


@rpc("authority", "call_remote", "reliable")
func _rpc_answer(id: Variant, result: Variant) -> void:
	if Session.is_host or not valid_id(id) or typeof(result) != TYPE_STRING or str(result).length() > MAX_ANSWER_CHARS:
		return
	_answer(str(id), str(result))


func _answer(id: String, result: String) -> void:
	pending.erase(id)
	stats.answers += 1
	answered.emit(id, result)


## Client: requests the host never answered (it changed or left) after ANSWER_TIMEOUT_MS.
func _process(_delta: float) -> void:
	if pending.is_empty():
		return
	var now := Time.get_ticks_msec()
	for id: String in pending.keys():
		if now - int(pending[id]) > ANSWER_TIMEOUT_MS:
			stats.timeouts += 1
			_answer(id, "No answer from the host (it may have changed): send it again.")


# --- State ---------------------------------------------------------------------------------------

## 2: PBZ-154 added the next arena's seed.
func _section_version() -> int:
	return 2


func _capture_state() -> Variant:
	if not Session.is_in_session():
		return null
	return {allows = host_permits(), used = used, log = history.duplicate(true), seed = next_seed}


func _validate_state(data: Variant) -> String:
	if typeof(data) != TYPE_DICTIONARY:
		return "developer state is not a dictionary"
	var d: Dictionary = data
	if typeof(d.get("allows")) != TYPE_BOOL or not Wire.is_int_in(d.get("used"), 0, MAX_USED) or typeof(d.get("log")) != TYPE_ARRAY \
			or not Wire.is_int_in(d.get("seed"), -1, GenDescriptor.SEED_MAX):
		return "developer state fields"
	var entries: Array = d.log
	if entries.size() > LOG_SIZE:
		return "developer log too long"
	for entry: Variant in entries:
		if typeof(entry) != TYPE_DICTIONARY or (entry as Dictionary).size() != 2 \
				or typeof((entry as Dictionary).get("name")) != TYPE_STRING or str((entry as Dictionary).name).length() > TextRules.NAME_MAX_LENGTH \
				or typeof((entry as Dictionary).get("label")) != TYPE_STRING or str((entry as Dictionary).label).length() > MAX_LABEL_CHARS:
			return "developer log entry"
	return ""


## The count and log carry over; a new host's permission is its own developer mode, never the
## previous host's.
func _restore_state(data: Variant, as_host: bool) -> void:
	var d: Dictionary = data
	used = int(d.used)
	next_seed = int(d.seed)
	history.clear()
	for entry: Dictionary in d.log:
		history.append({name = str(entry.name), label = str(entry.label)})
	host_allows = host_permits() if as_host else bool(d.allows)
	if as_host:
		AppLog.info("dev", "Developer actions: %d used this session (restored as the new host)." % used)
	state_changed.emit()


func _on_authority(as_host: bool) -> void:
	if as_host:
		host_allows = host_permits()
		publish()


func _reset_state() -> void:
	used = 0
	next_seed = -1
	_note = ""
	history.clear()
	pending.clear()
	host_allows = false


## Host (MatchArena, PBZ-154): the developer's seed for the arena being made now, once (-1 = none).
func take_next_seed() -> int:
	var value := next_seed
	if value >= 0 and Session.is_host:
		next_seed = -1
		AppLog.info("dev", "DEV: the next arena uses the developer's seed %s." % GenDescriptor.seed_text(value))
		state_changed.emit()
		publish()
		return value
	return -1


## The host's permission as this peer knows it (the host: its own; a client: the replicated one).
func host_accepts() -> bool:
	return host_permits() if Session.is_host else host_allows


## "host accepts · 3 used this session (last: Ann, Grant Money) · sent 2, accepted 1, refused 1,
## dropped 0" (F3 Systems page).
func describe() -> String:
	if not Session.is_in_session():
		return "not in a session"
	var last := ""
	if not history.is_empty():
		last = " (last: %s, %s)" % [history[-1].name, history[-1].label]
	return "host %s · %d used this session%s%s · sent %d, accepted %d, refused %d, dropped %d, unanswered %d" % [
		"accepts" if host_accepts() else "refuses (not in developer mode)", used, last,
		(" · next arena seed %s" % GenDescriptor.seed_text(next_seed)) if next_seed >= 0 else "", stats.sent, stats.accepted, stats.refused,
		stats.dropped, stats.timeouts]
