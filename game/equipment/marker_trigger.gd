class_name MarkerTrigger
extends RefCounted
## PBZ-030 (GAME.md §7, EQ-02): the local player's automatic trigger. While fire is held, shots
## follow one another at exactly the loadout's shot interval; the first press fires at once when
## the previous shot is at least one interval old, otherwise as soon as it is. Releasing and
## pressing again (tapping) is never faster than holding. Times are host-clock milliseconds
## (Session.host_msec()), so the stamps the host checks are spaced exactly one interval apart
## whatever the frame rate: a frame may release several shots, each stamped at its own scheduled
## time. After a long hitch only `CATCH_UP_MS` of missed shots are fired (never a large burst),
## and a schedule left in the future by a clock change is pulled back to at most one interval
## after the later of now and the last shot (PBZ-165): a small backward step of the clock
## estimate never stamps a shot closer to the previous one than the interval the host enforces.

## Longest stretch of missed shots fired after a frame hitch (ms).
const CATCH_UP_MS := 100.0
## At most this many shots in one frame (safety; 20 shots/s at 60 frames/s needs 1).
const MAX_PER_FRAME := 8
## PBZ-165: a clock estimate this far (ms) below the last shot is another clock (a new host): the
## schedule starts again from it. Refinements of one host's estimate step by far less (jitter).
const CLOCK_CHANGE_MS := 1000.0

var _next := -INF  # host ms of the next allowed shot
var _last := -INF  # host ms of the last shot released: the host spaces shots from it (ShotClock)
var _holding := false


## Host-ms stamps of the shots due this frame (empty while not held or not yet due).
func update(now_msec: float, held: bool, interval_msec: float) -> Array[float]:
	var stamps: Array[float] = []
	if not held or not is_finite(now_msec) or interval_msec <= 0.0:
		_holding = false
		return stamps
	if now_msec < _last - CLOCK_CHANGE_MS:
		_last = -INF  # another clock (a new host): its shots are judged afresh
	# PBZ-165: pulled back no closer to the last shot than one interval. Before, a jittery link that
	# lowered the estimate by more than a frame made the next stamp early and the host refused it
	# (ShotClock TOO_FAST, about one shot in 600 at 20/s with 80 +/- 30 ms of simulated lag).
	_next = minf(_next, maxf(now_msec, _last) + interval_msec)
	if not _holding:
		_holding = true
		_next = maxf(_next, now_msec)
	_next = maxf(_next, now_msec - CATCH_UP_MS)
	while _next <= now_msec and stamps.size() < MAX_PER_FRAME:
		stamps.append(_next)
		_last = _next
		_next += interval_msec
	return stamps


## Forget the schedule (new life, new host): the next press fires at once.
func reset() -> void:
	_next = -INF
	_last = -INF
	_holding = false
