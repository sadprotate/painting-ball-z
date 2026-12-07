class_name AsyncOp
extends RefCounted
## One pending asynchronous network operation with a finite timeout and cancellation.
## The first outcome wins (complete() is idempotent), so late provider callbacks cannot
## overwrite a timeout or cancellation. Results are dictionaries: {ok, error, ...}.

signal completed(result: Dictionary)

static var _next_id := 1

var id: int
var label: String
var finished := false
var result: Dictionary = {}
var _started_ms := 0
var _started_frame := 0
var _rearms := 0


func _init(p_label: String, timeout_sec: float, tree: SceneTree) -> void:
	id = _next_id
	_next_id += 1
	label = p_label
	_started_ms = Time.get_ticks_msec()
	_started_frame = Engine.get_process_frames()
	if timeout_sec > 0.0:
		_arm(tree, timeout_sec, timeout_sec)


func complete(p_result: Dictionary) -> void:
	if finished:
		return
	finished = true
	result = p_result
	completed.emit(result)


func cancel() -> void:
	complete(failure("%s was cancelled." % label, {cancelled = true}))


## Waits until the operation finishes (returns immediately if it already has).
func wait() -> Dictionary:
	if not finished:
		await completed
	return result


## Scaled process timer (Painting Ball Z never changes Engine.time_scale): in Godot 4.7.2 an
## ignore_time_scale SceneTreeTimer subtracts the raw frame step, which after a long frame can far
## exceed the real time since the timer was created (M01 checkpoint: a 20 s join timeout fired
## after 1-2 ms in headless e2e clients; a 0.5 s timer after 106 ms in the first frame).
func _arm(tree: SceneTree, wait_sec: float, timeout_sec: float) -> void:
	tree.create_timer(wait_sec, true, false, false).timeout.connect(_on_timeout.bind(tree, timeout_sec))


## The timeout is measured in real time: a timer firing early is re-armed on the next frame for the
## time left (logged once), so no operation fails before its real timeout.
func _on_timeout(tree: SceneTree, timeout_sec: float) -> void:
	if finished:
		return
	var elapsed_sec := (Time.get_ticks_msec() - _started_ms) / 1000.0
	var left := timeout_sec - elapsed_sec
	if left > 0.05 and is_instance_valid(tree):
		_rearms += 1
		if _rearms == 1:
			AppLog.warn("net", "%s: timer fired after %d ms of %d s (%d frames); waiting the remaining %.1f s." % [
				label, roundi(elapsed_sec * 1000.0), roundi(timeout_sec), Engine.get_process_frames() - _started_frame, left])
		# Armed on the next frame, never from inside the timer pass that fired early.
		tree.process_frame.connect(_arm.bind(tree, left, timeout_sec), CONNECT_ONE_SHOT)
		return
	complete(failure("%s timed out after %d seconds." % [label, roundi(timeout_sec)], {timed_out = true}))


static func success(extra: Dictionary = {}) -> Dictionary:
	var r := {ok = true, error = ""}
	r.merge(extra, true)
	return r


## extra never overrides ok/error, so a raw provider result can be attached to a friendly message.
static func failure(message: String, extra: Dictionary = {}) -> Dictionary:
	var r := {ok = false, error = message}
	r.merge(extra, false)
	return r
