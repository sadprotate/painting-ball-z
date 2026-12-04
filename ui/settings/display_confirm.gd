class_name DisplayConfirm
extends Node
## "Keep these display settings?" (Batch 05 Task 18): shown after a display mode, monitor or
## resolution change, which VideoSettings applied as pending values. Keep Changes stores them;
## Revert, Escape/B or no answer within VideoSettings.CONFIRM_SECONDS restores the previous
## configuration, so an unusable display mode never sticks. A further display change while it is
## open restarts the countdown and keeps the original configuration to revert to. Works with mouse,
## keyboard and controller (Keep Changes has focus). Lives in the dialog layer, so gameplay input
## stays blocked while it is open.

const KEEP := "Keep Changes"
const REVERT := "Revert"

static var _current: DisplayConfirm

var _dialog: ModalDialog
var _left := VideoSettings.CONFIRM_SECONDS
var _done := false


static func open_or_restart() -> void:
	if is_open():
		_current._left = VideoSettings.CONFIRM_SECONDS
		_current._refresh()
		return
	var parent: Node = App.instance.dialog_layer() if App.instance else (Engine.get_main_loop() as SceneTree).root
	_current = DisplayConfirm.new()
	parent.add_child(_current)


static func is_open() -> bool:
	return is_instance_valid(_current) and not _current._done


## The open confirmation (tests), or null.
static func current() -> DisplayConfirm:
	return _current if is_open() else null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_dialog = ModalDialog.open(get_parent(), "Display settings", _text(), [KEEP, REVERT], REVERT, null, KEEP)
	_dialog.closed.connect(func(choice: String) -> void: finish(choice == KEEP))


func _process(delta: float) -> void:
	_left -= delta
	if _left <= 0.0:
		finish(false)
	else:
		_refresh()


func _refresh() -> void:
	if is_instance_valid(_dialog):
		_dialog.set_message(_text())


func _text() -> String:
	return "Keep these display settings?\nThe previous settings return in %d s." % ceili(maxf(_left, 0.0))


## Keep (store and save the pending display values) or revert (restore the saved ones).
func finish(keep: bool) -> void:
	if _done:
		return
	_done = true
	if keep:
		Settings.commit_pending()
		AppLog.info("video", "Display change kept.")
	else:
		Settings.discard_pending()
		AppLog.info("video", "Display change reverted.")
	if is_instance_valid(_dialog) and not _dialog.is_queued_for_deletion():
		_dialog.queue_free()
	if _current == self:
		_current = null
	queue_free()
