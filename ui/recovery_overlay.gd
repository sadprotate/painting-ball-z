class_name RecoveryOverlay
extends Control
## Recovery status (recovery.md "Recovery messages"): while the session recovers in the lobby or
## a running match it shows one short message ("Reconnecting...", "Transferring host...",
## "Recovering session..."), the elapsed time and Leave. No progress percentage: the duration is
## unknown, every phase has a deadline instead. The world keeps running behind it; local
## gameplay is frozen meanwhile. Joining a match in progress uses the progress screen.

var _title: Label
var _elapsed: Label
var _shown_msec := 0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var box := UIKit.centered_panel(self, Vector2(420, 0), 10)
	_title = UIKit.label("", &"HeaderLabel")
	box.add_child(_title)
	_elapsed = UIKit.label("", &"DimLabel")
	box.add_child(_elapsed)
	var row := UIKit.hbox()
	row.alignment = BoxContainer.ALIGNMENT_END
	row.add_child(UIKit.button("Leave", func() -> void: Session.leave(), &"back"))
	box.add_child(row)
	visible = false


func _process(_delta: float) -> void:
	var rs := Session.recovery
	var show := rs.message() != "" and rs.is_active() and Session.state in [Session.State.LOBBY, Session.State.ACTIVE]
	if show != visible:
		visible = show
		_shown_msec = Time.get_ticks_msec()
		if App.instance:
			App.instance.refresh_input()
	if show:
		_title.text = rs.message()
		_elapsed.text = "%d s" % ((Time.get_ticks_msec() - _shown_msec) / 1000)
