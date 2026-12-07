class_name MarkerTrigger
extends RefCounted
## PBZ-030 (GAME.md §7, EQ-02): the local player's automatic trigger. While fire is held, shots
## follow one another at exactly the loadout's shot interval; the first press fires at once when
## the previous shot is at least one interval old, otherwise as soon as it is. Releasing and
## pressing again (tapping) is never faster than holding. Times are host-clock milliseconds
## (Session.host_msec()), so the stamps the host checks are spaced exactly one interval apart
## whatever the frame rate: a frame may release several shots, each stamped at its own scheduled
## time. After a long hitch only `CATCH_UP_MS` of missed shots are fired (never a large burst),
## and a schedule left in the future by a clock change is pulled back to at most one interval.

## Longest stretch of missed shots fired after a frame hitch (ms).
const CATCH_UP_MS := 100.0
## At most this many shots in one frame (safety; 20 shots/s at 60 frames/s needs 1).
const MAX_PER_FRAME := 8

var _next := -INF  # host ms of the next allowed shot
var _holding := false


## Host-ms stamps of the shots due this frame (empty while not held or not yet due).
func update(now_msec: float, held: bool, interval_msec: float) -> Array[float]:
	var stamps: Array[float] = []
	if not held or not is_finite(now_msec) or interval_msec <= 0.0:
		_holding = false
		return stamps
	_next = minf(_next, now_msec + interval_msec)
	if not _holding:
		_holding = true
		_next = maxf(_next, now_msec)
	_next = maxf(_next, now_msec - CATCH_UP_MS)
	while _next <= now_msec and stamps.size() < MAX_PER_FRAME:
		stamps.append(_next)
		_next += interval_msec
	return stamps


## Forget the schedule (new life, new host): the next press fires at once.
func reset() -> void:
	_next = -INF
	_holding = false
