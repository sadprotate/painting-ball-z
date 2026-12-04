class_name ProbeLoss
extends RefCounted
## Packet loss measured with Session's unreliable heartbeat probes (the existing ping, about one
## per second; no extra traffic or message). testing_diagnostics.md "Diagnostics overlay".
##   Host: round trip per client peer: a ping whose pong did not return within
##         ANSWER_TIMEOUT_MSEC counts as lost (either direction).
##   Client: one way, host → this PC: the host's pings that never arrived, counted from the host's
##         send times (gaps), so a host frame hitch (pings sent late, then in a burst) is not loss.
## Over the last WINDOW probes; -1 = not measured yet (fewer than MIN_PROBES due). Coarse by design:
## one probe per second gives steps of about 3 % over 30 s.

const WINDOW := 30
const MIN_PROBES := 5
const ANSWER_TIMEOUT_MSEC := 3000
## Session's heartbeat interval (Session._heartbeat.wait_time).
const INTERVAL_MSEC := 1000

var _sent := {}  # host: peer_id -> Array of send times (oldest first)
var _answered := {}  # host: peer_id -> {send time: true}
var _received: Array[int] = []  # client: host send times of the pings received (sorted)
var _last_receipt := 0  # client: local time of the last ping


## Host: a ping was sent to `peer_id` at `msec` (the value it carries).
func sent(peer_id: int, msec: int) -> void:
	var list: Array = _sent.get_or_add(peer_id, [])
	list.append(msec)
	if list.size() > WINDOW + ANSWER_TIMEOUT_MSEC / INTERVAL_MSEC + 1:
		var old: int = list.pop_front()
		(_answered.get(peer_id, {}) as Dictionary).erase(old)


## Host: `peer_id` answered the ping sent at `msec`.
func answered(peer_id: int, msec: int) -> void:
	if (_sent.get(peer_id, []) as Array).has(msec):
		(_answered.get_or_add(peer_id, {}) as Dictionary)[msec] = true


## Host: round-trip loss to `peer_id` (0..1), or -1 when not measured yet.
func peer_loss(peer_id: int, now: int) -> float:
	var list: Array = _sent.get(peer_id, [])
	var answered_set: Dictionary = _answered.get(peer_id, {})
	var due := 0
	var lost := 0
	for i in range(list.size() - 1, -1, -1):  # newest first
		var t: int = list[i]
		if now - t < ANSWER_TIMEOUT_MSEC:
			continue
		if due >= WINDOW:
			break
		due += 1
		if not answered_set.has(t):
			lost += 1
	return float(lost) / due if due >= MIN_PROBES else -1.0


## Host: a peer left.
func forget(peer_id: int) -> void:
	_sent.erase(peer_id)
	_answered.erase(peer_id)


## Client: a ping sent by the host at `host_msec` (host clock) arrived at local time `now`.
func received(host_msec: int, now: int) -> void:
	_last_receipt = maxi(_last_receipt, now)
	if _received.has(host_msec):
		return
	_received.append(host_msec)
	_received.sort()
	while _received.size() > WINDOW:
		_received.pop_front()


## Client: share of the host's pings that did not arrive (0..1), or -1 when not measured yet.
## Pings overdue since the last one received count as lost too.
func host_loss(now: int) -> float:
	if _received.is_empty():
		return -1.0
	var expected := roundi(float(_received[-1] - _received[0]) / INTERVAL_MSEC) + 1
	var overdue := maxi(0, (now - _last_receipt - INTERVAL_MSEC / 2) / INTERVAL_MSEC)
	var total := maxi(expected, _received.size()) + overdue
	if total < MIN_PROBES:
		return -1.0
	return float(total - _received.size()) / total
