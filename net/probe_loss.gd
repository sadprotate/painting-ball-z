class_name ProbeLoss
extends RefCounted
## Packet loss measured with Session's unreliable heartbeat probes (the existing ping, about one
## per second; no extra traffic or message). testing_diagnostics.md "Diagnostics overlay".
##   Host: round trip per client peer: a ping whose pong did not return within
##         ANSWER_TIMEOUT_MSEC counts as lost (either direction).
##   Client: one way, host → this PC: the host's pings that never arrived, counted from gaps in the
##         host's send times, so a frame hitch on either PC is not loss (the host sends late pings
##         in a burst; this PC reads the buffered ones after its hitch). Pings not yet received are
##         not counted: a total outage shows as the connection status and the host silence timeout.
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


## Client: a ping sent by the host at `host_msec` (host clock) arrived.
func received(host_msec: int) -> void:
	if _received.has(host_msec):
		return
	_received.append(host_msec)
	_received.sort()
	while _received.size() > WINDOW:
		_received.pop_front()


## Client: share of the host's pings that did not arrive between the first and the last one
## received (0..1), or -1 when not measured yet.
func host_loss() -> float:
	if _received.is_empty():
		return -1.0
	var total := maxi(roundi(float(_received[-1] - _received[0]) / INTERVAL_MSEC) + 1, _received.size())
	if total < MIN_PROBES:
		return -1.0
	return float(total - _received.size()) / total
