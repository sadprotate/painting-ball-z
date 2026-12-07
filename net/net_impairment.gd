class_name NetImpairment
extends RefCounted
## PBZ-026 (NET-12): development-only impairment of this peer's outgoing WorldSync gameplay
## messages, so latency, jitter, loss and reordering can be tested locally (ENet or EOS).
## Enabled only in developer mode by the user argument `--net-impair=<lag ms>,<jitter ms>,<loss>`
## (for example `-- --net-impair=80,30,0.05`). Unreliable messages are delayed by lag ± jitter (so
## they can arrive out of order) and dropped with probability `loss`; reliable messages are
## delayed by lag ± jitter but keep their order and are never dropped (the transport retransmits).
## Session, lobby and recovery messages are not impaired. Not a game feature: no setting, no UI.

const ARG := "--net-impair="
const MAX_LAG_MS := 2000
const MAX_QUEUE := 4096

var lag_ms := 0
var jitter_ms := 0
var loss := 0.0
var sent := 0
var dropped := 0
var _rng := RandomNumberGenerator.new()
var _queue: Array = []  # [due msec, Callable], appended in send order
var _last_reliable_due := 0


## The impairment requested on the command line, or null (none requested, malformed, or not in
## developer mode: a shipped build started without --dev-tools ignores the argument).
static func from_command_line() -> NetImpairment:
	if not Product.developer_mode():
		return null
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with(ARG):
			return parse(arg.substr(ARG.length()))
	return null


## "<lag>,<jitter>,<loss>" → an impairment, or null when malformed or all zero.
static func parse(text: String) -> NetImpairment:
	var parts := text.split(",")
	if parts.size() != 3 or not parts[0].is_valid_int() or not parts[1].is_valid_int() or not parts[2].is_valid_float():
		return null
	var n := NetImpairment.new()
	n.lag_ms = clampi(parts[0].to_int(), 0, MAX_LAG_MS)
	n.jitter_ms = clampi(parts[1].to_int(), 0, n.lag_ms)
	n.loss = clampf(parts[2].to_float(), 0.0, 0.9)
	if n.lag_ms == 0 and n.loss == 0.0:
		return null
	return n


func describe() -> String:
	return "lag %d ms ± %d ms, loss %.0f %%" % [lag_ms, jitter_ms, loss * 100.0]


## Queues `call` (a message send); `reliable` keeps the order and never drops.
func send(call: Callable, reliable: bool, now_msec: int) -> void:
	if not reliable and _rng.randf() < loss:
		dropped += 1
		return
	if _queue.size() >= MAX_QUEUE:
		dropped += 1  # bounded: a stalled flush never grows without limit
		return
	var due := now_msec + lag_ms + _rng.randi_range(-jitter_ms, jitter_ms)
	if reliable:
		due = maxi(due, _last_reliable_due)
		_last_reliable_due = due
	_queue.append([due, call])


## Sends every queued message whose time has come, earliest due first (so jitter reorders
## unreliable messages; reliable due times never decrease, so they keep their order).
func flush(now_msec: int) -> void:
	var ready: Array = []
	var waiting: Array = []
	for entry: Array in _queue:
		if int(entry[0]) <= now_msec:
			ready.append(entry)
		else:
			waiting.append(entry)
	if ready.is_empty():
		return
	_queue = waiting
	# Stable by due time: equal due times keep their send order.
	var indexed: Array = []
	for i in ready.size():
		indexed.append([int(ready[i][0]), i, ready[i][1]])
	indexed.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0] or (a[0] == b[0] and a[1] < b[1]))
	for entry: Array in indexed:
		sent += 1
		var call: Callable = entry[2]
		if call.is_valid():
			call.call()


## Drops everything queued (world detached, authority changed, session left).
func clear() -> void:
	_queue.clear()
	_last_reliable_due = 0


func pending() -> int:
	return _queue.size()
