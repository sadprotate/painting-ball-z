class_name RecoveryState
extends RefCounted
## Recovery phases on top of Session.State (docs/features/recovery.md "Recovery state machine").
## Session.State keeps its coarse meaning (LOBBY, LOADING, ACTIVE...) so the world, voice and menus
## stay up; the phase says which recovery operation runs. Exactly one operation at a time: entering
## a phase the transition table does not allow is refused (and logged), every phase has a deadline,
## and `token()` changes on every entry so coroutines of an abandoned operation notice and stop.
## Reusable: nothing here depends on MFT's gameplay.

signal phase_changed(phase: Phase, previous: Phase)

enum Phase {
	NONE,            ## normal lobby participation or active gameplay
	LATE_JOIN,       ## joining a match already in progress (admitted, loading the world)
	SYNCING,         ## receiving and applying the authoritative state (late join, reconnect)
	INTERRUPTED,     ## the connection to the host was lost; finding out who the authority is
	RECONNECTING,    ## connecting again to the host (same host or a new one)
	HOST_TRANSFER,   ## the host hands authority to a chosen player (voluntary transfer or leave)
	HOST_MIGRATION,  ## a new host takes over after the old one left or was lost
	RESTORING,       ## the new host restores the world and waits for the players to return
	COMPLETE,        ## transient: recovery finished (then NONE)
	FAILED,          ## recovery is impossible; the session is being left with a message
	TERMINATED,      ## the session ends on purpose (End Session, leave, removal)
}

## Allowed transitions. NONE and COMPLETE share their targets.
const TRANSITIONS := {
	Phase.NONE: [Phase.LATE_JOIN, Phase.SYNCING, Phase.INTERRUPTED, Phase.HOST_TRANSFER, Phase.HOST_MIGRATION,
		Phase.RESTORING, Phase.FAILED, Phase.TERMINATED],
	Phase.LATE_JOIN: [Phase.SYNCING, Phase.INTERRUPTED, Phase.COMPLETE, Phase.FAILED, Phase.TERMINATED],
	Phase.SYNCING: [Phase.COMPLETE, Phase.INTERRUPTED, Phase.FAILED, Phase.TERMINATED],
	Phase.INTERRUPTED: [Phase.RECONNECTING, Phase.HOST_MIGRATION, Phase.FAILED, Phase.TERMINATED],
	Phase.RECONNECTING: [Phase.SYNCING, Phase.INTERRUPTED, Phase.HOST_MIGRATION, Phase.COMPLETE, Phase.FAILED, Phase.TERMINATED],
	Phase.HOST_TRANSFER: [Phase.RECONNECTING, Phase.INTERRUPTED, Phase.HOST_MIGRATION, Phase.COMPLETE, Phase.FAILED, Phase.TERMINATED],
	Phase.HOST_MIGRATION: [Phase.RESTORING, Phase.RECONNECTING, Phase.INTERRUPTED, Phase.FAILED, Phase.TERMINATED],
	Phase.RESTORING: [Phase.COMPLETE, Phase.INTERRUPTED, Phase.FAILED, Phase.TERMINATED],
	Phase.FAILED: [Phase.TERMINATED],
	Phase.TERMINATED: [],
}

## What ordinary players see (recovery overlay); details go to F3 and the log.
const MESSAGES := {
	Phase.LATE_JOIN: "Joining match...",
	Phase.SYNCING: "Synchronizing game state...",
	Phase.INTERRUPTED: "Reconnecting...",
	Phase.RECONNECTING: "Reconnecting...",
	Phase.HOST_TRANSFER: "Transferring host...",
	Phase.HOST_MIGRATION: "Recovering session...",
	Phase.RESTORING: "Recovering session...",
	Phase.FAILED: "Unable to recover session.",
}

## Phases during which local gameplay is frozen (movement, interactions, stamina).
const FREEZING := [Phase.LATE_JOIN, Phase.SYNCING, Phase.INTERRUPTED, Phase.RECONNECTING,
	Phase.HOST_TRANSFER, Phase.HOST_MIGRATION, Phase.RESTORING]

var phase: Phase = Phase.NONE
## Free text for F3 and the log (never shown as the main message).
var detail := ""
## Attempts of the current operation (reconnect attempts, migration candidates).
var attempts := 0
var last_error := ""
## Recent transitions for diagnostics: "PHASE (detail)" newest last.
var history: PackedStringArray = []

var _token := 0
var _deadline_msec := 0
var _entered_msec := 0


static func name_of(p: Phase) -> String:
	return str(Phase.keys()[p])


func token() -> int:
	return _token


func is_active() -> bool:
	return phase != Phase.NONE and phase != Phase.COMPLETE


func freezes_gameplay() -> bool:
	return phase in FREEZING


func can_enter(target: Phase) -> bool:
	var from := Phase.NONE if phase == Phase.COMPLETE else phase
	return target in TRANSITIONS.get(from, [])


## Enters a phase with a deadline (seconds; <= 0 = none). Returns false (and changes nothing) when
## the transition is not allowed, e.g. a second recovery while one is running.
func enter(target: Phase, timeout_sec: float = -1.0, info: String = "") -> bool:
	if not can_enter(target):
		AppLog.warn("recovery", "Refused %s -> %s%s." % [name_of(phase), name_of(target), " (%s)" % info if info != "" else ""])
		return false
	_switch(target, timeout_sec, info)
	return true


## Ends the current operation successfully: COMPLETE (signalled) then NONE.
func complete(info: String = "") -> void:
	if phase == Phase.NONE:
		return
	if can_enter(Phase.COMPLETE):
		_switch(Phase.COMPLETE, -1.0, info)
	_switch(Phase.NONE, -1.0, "")
	attempts = 0


## Back to NONE without checks (session reset, test setup).
func reset() -> void:
	attempts = 0
	last_error = ""
	if phase != Phase.NONE:
		_switch(Phase.NONE, -1.0, "reset")


## Extends or sets the deadline of the current phase.
func set_deadline(timeout_sec: float) -> void:
	_deadline_msec = Time.get_ticks_msec() + int(timeout_sec * 1000.0) if timeout_sec > 0.0 else 0


func expired() -> bool:
	return _deadline_msec > 0 and Time.get_ticks_msec() >= _deadline_msec


func remaining_sec() -> float:
	return maxf(0.0, (_deadline_msec - Time.get_ticks_msec()) / 1000.0) if _deadline_msec > 0 else -1.0


func elapsed_sec() -> float:
	return (Time.get_ticks_msec() - _entered_msec) / 1000.0


func message() -> String:
	return str(MESSAGES.get(phase, ""))


func summary() -> String:
	var text := name_of(phase)
	if detail != "":
		text += " (%s)" % detail
	if _deadline_msec > 0 and is_active():
		text += ", %d s left" % ceili(remaining_sec())
	if attempts > 0:
		text += ", attempt %d" % attempts
	return text


func _switch(target: Phase, timeout_sec: float, info: String) -> void:
	var previous := phase
	phase = target
	detail = info
	_token += 1
	_entered_msec = Time.get_ticks_msec()
	set_deadline(timeout_sec)
	history.append(name_of(target) + (" (%s)" % info if info != "" else ""))
	if history.size() > 8:
		history.remove_at(0)
	if target != Phase.NONE or previous != Phase.COMPLETE:
		AppLog.info("recovery", "%s -> %s%s" % [name_of(previous), name_of(target), " (%s)" % info if info != "" else ""])
	phase_changed.emit(target, previous)
