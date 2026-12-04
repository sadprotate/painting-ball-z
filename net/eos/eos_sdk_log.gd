class_name EOSSdkLog
extends Node
## EOS SDK log bridge (round 4, BUG-001): writes the SDK's own log messages into MFT's log
## (category "eos-sdk") so failures EOS explains only in its log, such as why a lobby voice room
## does not connect, reach the playtest logs. Before round 4 these messages were discarded.
## EOSG emits its logging signal from whichever EOS thread logs: messages are only queued under a
## mutex there and written from _process on the main thread (AppLog is not thread-safe).
## Every line is redacted before it is written (sanitize): tokens, secrets, IP addresses, URL
## query strings and the configured product values never reach the log. Levels per category are
## set after SDK initialization (apply_levels); `-- --eos-log=verbose` raises voice, lobby and
## P2P categories to Verbose for diagnosis. networking.md "EOS SDK log".

const MAX_QUEUE := 500
## Info lines: bursts up to BURST_LINES (a voice room join logs about 40 lines in one second), then
## LINES_PER_SEC; the rest are counted and summarized. Warnings and errors are always written.
const BURST_LINES := 200.0
const LINES_PER_SEC := 20.0
const MAX_LINE_CHARS := 400
## Categories that matter for voice and lobby problems: Info by default, Verbose on request.
const VOICE_CATEGORIES := [EOS.Logging.LogCategory.Rtc, EOS.Logging.LogCategory.RTCAdmin, EOS.Logging.LogCategory.Lobby]

## Values never written to the log (product/client identifiers, the current lobby code).
static var redact_terms: PackedStringArray = []
## Lobby IDs are this prefix plus the lobby code (LobbyCode.lobby_id_for): always masked.
static var lobby_prefix := ""

var lines := 0
var warnings := 0
var errors := 0
var suppressed := 0
## Last voice (RTC) or lobby warning/error, sanitized, for diagnostics.
var last_voice_problem := ""

var _mutex := Mutex.new()
var _queue: Array = []
var _dropped := 0
var _budget := BURST_LINES
var _budget_msec := 0
var _limited := 0
var _last_text := ""
var _repeats := 0


func _ready() -> void:
	IEOS.logging_interface_callback.connect(_on_log)


## Requested level: "off", "warning", "info" (default) or "verbose" (`-- --eos-log=<level>`).
static func requested_level() -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--eos-log="):
			var level := arg.get_slice("=", 1).to_lower()
			if level in ["off", "warning", "info", "verbose"]:
				return level
	return "info"


## Sets the SDK log levels; call after EOS_Initialize. Returns a short description for the log.
static func apply_levels() -> String:
	var requested := requested_level()
	var base := EOS.Logging.LogLevel.Warning
	var voice := EOS.Logging.LogLevel.Info
	match requested:
		"off":
			base = EOS.Logging.LogLevel.Off
			voice = EOS.Logging.LogLevel.Off
		"warning":
			voice = EOS.Logging.LogLevel.Warning
		"verbose":
			voice = EOS.Logging.LogLevel.Verbose
	var result: int = EOS.Logging.set_log_level(EOS.Logging.LogCategory.AllCategories, base)
	for category in VOICE_CATEGORIES:
		EOS.Logging.set_log_level(category, voice)
	if requested == "verbose":
		EOS.Logging.set_log_level(EOS.Logging.LogCategory.P2P, voice)
	return "%s (voice and lobby %s, others %s)%s" % [requested, EOS.Logging.LogLevel.find_key(voice),
		EOS.Logging.LogLevel.find_key(base), "" if result == EOS.Result.Success else "; set_log_level %s" % EOS.result_str(result)]


## Any EOS thread: queue only.
func _on_log(msg: Dictionary) -> void:
	_mutex.lock()
	if _queue.size() < MAX_QUEUE:
		_queue.append([str(msg.get("category", "")), int(msg.get("level", 0)), str(msg.get("message", ""))])
	else:
		_dropped += 1
	_mutex.unlock()


func _process(_delta: float) -> void:
	_mutex.lock()
	var pending := _queue
	_queue = []
	var dropped := _dropped
	_dropped = 0
	_mutex.unlock()
	suppressed += dropped
	_limited += dropped
	var now := Time.get_ticks_msec()
	_budget = minf(BURST_LINES, _budget + (now - _budget_msec) / 1000.0 * LINES_PER_SEC)
	_budget_msec = now
	for item: Array in pending:
		_write(item[0], item[1], item[2])
	if _limited > 0 and _budget >= 1.0:
		AppLog.info("eos-sdk", "(%d SDK log lines not written; rate limit)" % _limited)
		_limited = 0


func _write(category: String, level: int, message: String) -> void:
	var text := sanitize(message, redact_terms)
	if level <= EOS.Logging.LogLevel.Error:
		errors += 1
	elif level <= EOS.Logging.LogLevel.Warning:
		warnings += 1
	if level <= EOS.Logging.LogLevel.Warning and (category.contains("RTC") or category.contains("Rtc") or category.contains("Lobby")):
		last_voice_problem = "%s: %s" % [category, text.left(160)]
	if text == _last_text:
		_repeats += 1
		return
	if _repeats > 0:
		AppLog.info("eos-sdk", "(previous line repeated %d times)" % _repeats)
		_repeats = 0
	_last_text = text
	if level > EOS.Logging.LogLevel.Warning:
		if _budget < 1.0:
			suppressed += 1
			_limited += 1
			return
		_budget -= 1.0
	lines += 1
	var line := "%s %s: %s" % [category, _level_name(level), text]
	if level <= EOS.Logging.LogLevel.Error:
		AppLog.error("eos-sdk", line)
	elif level <= EOS.Logging.LogLevel.Warning:
		AppLog.warn("eos-sdk", line)
	else:
		AppLog.info("eos-sdk", line)


static func _level_name(level: int) -> String:
	var key: Variant = EOS.Logging.LogLevel.find_key(level)
	return str(key) if key != null else str(level)


## Removes anything sensitive from an SDK log message: JSON web tokens, bearer/basic values,
## key=value secrets (token, secret, password, auth, key, credential, signature), URL query
## strings, IPv4/IPv6 addresses and the given terms; lobby IDs become <lobby> and voice room names
## their fingerprint (EOSProvider.room_tag, as in MFT's own lines). Truncates to MAX_LINE_CHARS.
static func sanitize(text: String, terms: PackedStringArray = []) -> String:
	var out := text.replace("\n", " ").replace("\r", " ").strip_edges()
	if out.contains("RoomName=["):
		if not _regex_cache.has("room"):
			_regex_cache["room"] = RegEx.create_from_string("RoomName=\\[([^\\]]+)\\]")
		var room_re: RegEx = _regex_cache["room"]
		for m in room_re.search_all(out):
			if m.get_string(1) != "Unknown":
				out = out.replace(m.get_string(0), "RoomName=[%s]" % EOSProvider.room_tag(m.get_string(1)))
	if lobby_prefix != "":
		out = _sub(out, "\\b%s[A-Z0-9]{4,16}\\b" % lobby_prefix, "<lobby>")
	for term in terms:
		if term.length() >= 4:
			out = out.replace(term, "<redacted>")
	out = _sub(out, "eyJ[A-Za-z0-9_\\-]+\\.[A-Za-z0-9_\\-]+\\.?[A-Za-z0-9_\\-]*", "<token>")
	out = _sub(out, "(?i)\\b(bearer|basic)\\s+[^\\s,;]+", "$1 <redacted>")
	out = _sub(out, "(?i)([\\w\\-]*(?:token|secret|password|passwd|credential|signature|auth|apikey|api_key)[\\w\\-]*)(\"\\s*:\\s*\"?|\\s*=\\s*\"?)[^\\s,;&\"'}\\]]+", "$1$2<redacted>")
	out = _sub(out, "(?i)(https?|wss?|turns?|stuns?):(//)?([^\\s?/]+)([^\\s?]*)\\?[^\\s]*", "$1:$2$3$4?<redacted>")
	out = _sub(out, "\\b\\d{1,3}(?:\\.\\d{1,3}){3}(?::\\d+)?\\b", "<ip>")
	out = _sub(out, "(?i)\\b(?:[0-9a-f]{1,4}:){3,7}[0-9a-f]{1,4}\\b", "<ip>")
	out = _sub(out, "(?i)\\b[0-9a-f]{1,4}::(?:[0-9a-f]{1,4}:?)*[0-9a-f]{0,4}\\b", "<ip>")
	if out.length() > MAX_LINE_CHARS:
		out = out.left(MAX_LINE_CHARS) + "…"
	return out


static var _regex_cache := {}


static func _sub(text: String, pattern: String, replacement: String) -> String:
	if not _regex_cache.has(pattern):
		_regex_cache[pattern] = RegEx.create_from_string(pattern)
	var re: RegEx = _regex_cache[pattern]
	return re.sub(text, replacement, true) if re.is_valid() else text
