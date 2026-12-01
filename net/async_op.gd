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


func _init(p_label: String, timeout_sec: float, tree: SceneTree) -> void:
	id = _next_id
	_next_id += 1
	label = p_label
	if timeout_sec > 0.0:
		tree.create_timer(timeout_sec, true, false, true).timeout.connect(_on_timeout.bind(timeout_sec))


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


func _on_timeout(timeout_sec: float) -> void:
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
