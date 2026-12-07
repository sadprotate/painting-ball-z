class_name HostClock
extends RefCounted
## PBZ-030: a client's estimate of the host's clock (the host's Time.get_ticks_msec()), from the
## session heartbeat (sessions.md): every ping carries the host's send time and the host shares
## each client's measured round trip. Estimate = the largest (host send time - local receive time)
## among recent pings (the least-delayed one) + half the smallest recent round trip; its error is
## about half the asymmetry between the two directions. Gameplay events are stamped in host time
## with it (shots, Markers), so the host can judge their timing without trusting a client clock.
## Session resets it whenever the connection to a host ends (a new host is another machine with
## another clock); it is ready again with the new host's first ping (at most one heartbeat).

## Pings (and round trips) remembered: the estimate follows slow clock drift.
const WINDOW := 16

var _samples: Array[float] = []  # host send time - local receive time (ms), oldest first
var _round_trips: Array[float] = []
var _offset := NAN


func reset() -> void:
	_samples.clear()
	_round_trips.clear()
	_offset = NAN


## One heartbeat ping from the host: its send time (host clock) and when it arrived here.
func add_ping(host_sent_msec: float, local_msec: float) -> void:
	if not is_finite(host_sent_msec) or not is_finite(local_msec):
		return
	_samples.append(host_sent_msec - local_msec)
	if _samples.size() > WINDOW:
		_samples.pop_front()
	_update()


## This client's round trip as measured by the host (ms).
func add_round_trip(rtt_msec: float) -> void:
	if not is_finite(rtt_msec) or rtt_msec < 0.0 or rtt_msec > 60000.0:
		return
	_round_trips.append(rtt_msec)
	if _round_trips.size() > WINDOW:
		_round_trips.pop_front()
	_update()


func _update() -> void:
	if _samples.is_empty():
		_offset = NAN
		return
	var one_way := 0.0 if _round_trips.is_empty() else (_round_trips.min() as float) * 0.5
	_offset = (_samples.max() as float) + one_way


func is_ready() -> bool:
	return not is_nan(_offset)


## host time = local time + offset (ms); NAN before the first ping.
func offset() -> float:
	return _offset


## The host's clock now (ms), NAN before the first ping.
func host_msec(local_msec: float) -> float:
	return local_msec + _offset
