class_name ShotClock
extends RefCounted
## PBZ-030 (GAME.md §7, EQ-02): the host's check of one player's shot timing. Every shot carries a
## sequence number and the host time at which the owner fired it (HostClock estimate). The host
## accepts it only when:
##   - its sequence number is newer than every earlier one (a repeated or replayed shot is refused);
##   - its time is no further ahead of the host's clock than the clock tolerance (`max_lead`) and no
##     older than `max_age` (network delay and retransmission stalls stay inside it);
##   - it comes at least one shot interval of the player's current loadout after the previous
##     accepted shot (1 ms tolerance for whole-millisecond stamps).
## The spacing is judged on the owner's stamps, not on arrival times, so network jitter or a burst
## of delayed messages never refuses legitimate automatic fire, and no sequence of stamps can beat
## the configured rate: over any stretch of accepted shots, count <= duration / interval + 1. A
## shot is placed at its stamp, so delaying shots to release them together gains nothing either
## (projectile simulation starts each from its own time, PBZ-178).

## Codes travel to the shooter: append only. EMPTY (PBZ-031): no paintball in the hopper; NO_GAS
## (PBZ-032): the gas tank is empty; BEFORE_REFILL (PBZ-034): stamped before the last refill;
## NOT_IN_ZONE (PBZ-035): a gas refill away from the player's spawn refill zone; OUT_OF_ROUND
## (PBZ-051): fired outside live play (before the start, after the round's end, between rounds).
enum Refusal { OK, REPEATED, TOO_FAST, TOO_OLD, AHEAD, NOT_PLAYING, BAD_AIM, BAD_ORIGIN, EMPTY, NO_GAS, BEFORE_REFILL, NOT_IN_ZONE,
	OUT_OF_ROUND, RESPAWNING }
const REFUSAL_TEXT: Array[String] = ["accepted", "repeated or out-of-order shot", "faster than the marker allows",
	"too old", "stamped ahead of the host's clock", "player not in play", "invalid aim direction", "fired from an implausible position",
	"hopper empty", "gas tank empty", "stamped before the last refill", "not in its refill zone", "outside live play",
	"counting down to a respawn"]
## Whole-millisecond stamps: spacing may be up to this much shorter than the exact interval.
const SPACING_TOLERANCE_MS := 1.0

var last_seq := 0
var last_stamp := -INF
var accepted := 0
var refused := 0


func check(seq: int, stamp_msec: float, now_msec: float, interval_msec: float, max_age_msec: float, max_lead_msec: float) -> Refusal:
	var reason := check_event(seq, stamp_msec, now_msec, max_age_msec, max_lead_msec)
	if reason == Refusal.OK and stamp_msec - last_stamp < interval_msec - SPACING_TOLERANCE_MS:
		return Refusal.TOO_FAST
	return reason


## PBZ-033: the sequence and clock-window checks alone, for an event of the same player that is
## not a shot (a reload): it shares the sequence numbers but not the spacing rule.
func check_event(seq: int, stamp_msec: float, now_msec: float, max_age_msec: float, max_lead_msec: float) -> Refusal:
	if seq <= last_seq:
		return Refusal.REPEATED
	if not is_finite(stamp_msec) or stamp_msec > now_msec + max_lead_msec:
		return Refusal.AHEAD
	if stamp_msec < now_msec - max_age_msec:
		return Refusal.TOO_OLD
	return Refusal.OK


## PBZ-033: a non-shot event, accepted or not, uses its sequence number.
func note_event(seq: int) -> void:
	last_seq = maxi(last_seq, seq)


func accept(seq: int, stamp_msec: float) -> void:
	last_seq = seq
	last_stamp = stamp_msec
	accepted += 1


## A refused shot still uses its sequence number (it can never be accepted later).
func refuse(seq: int) -> void:
	last_seq = maxi(last_seq, seq)
	refused += 1


static func refusal_text(reason: int) -> String:
	return REFUSAL_TEXT[reason] if reason >= 0 and reason < REFUSAL_TEXT.size() else "unknown"
