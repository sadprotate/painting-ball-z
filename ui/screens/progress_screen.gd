extends Control
## Progress screen for creating, joining, loading and leaving. Always offers Cancel while a
## network operation can be abandoned; every operation behind it has a finite timeout.
## While a recovery phase runs (joining a match in progress), its message is the title.
## PBZ-126: a paint stroke sweeps under the title while the operation runs.

var title := ""
var cancel_text := "Cancel"
var show_loading_roster := false

var _title: Label
var _detail: Label
var _elapsed: Label
var _started_msec := 0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_started_msec = Time.get_ticks_msec()
	var box := UIKit.centered_panel(self, Vector2(520, 0), 12)
	_title = UIKit.label(title, &"HeaderLabel")
	box.add_child(_title)
	var busy := PaintStripe.new()
	busy.loop = true
	box.add_child(busy)
	_detail = UIKit.label("", &"", true)
	box.add_child(_detail)
	_elapsed = UIKit.label("", &"DimLabel")
	box.add_child(_elapsed)
	if cancel_text != "":
		var row := UIKit.hbox()
		row.alignment = BoxContainer.ALIGNMENT_END
		var cancel := UIKit.button(cancel_text, func() -> void: Session.leave(), &"back")
		row.add_child(cancel)
		box.add_child(row)
		cancel.grab_focus.call_deferred()


func _process(_delta: float) -> void:
	_elapsed.text = "%d s" % ((Time.get_ticks_msec() - _started_msec) / 1000)
	if Session.recovery.is_active() and Session.recovery.message() != "":
		_title.text = Session.recovery.message()
		_detail.text = ""
	elif show_loading_roster:
		var loaded := 0
		var names := PackedStringArray()
		for entry in Session.roster_list():
			if entry.loaded:
				loaded += 1
			names.append("%s: %s" % [entry.name, "loaded" if entry.loaded else "loading..."])
		_detail.text = "Players loaded %d/%d\n%s" % [loaded, Session.roster.size(), "\n".join(names)]


func set_detail(text: String) -> void:
	if _detail:
		_detail.text = text


func _unhandled_input(event: InputEvent) -> void:
	if cancel_text != "" and (event.is_action_pressed("pause_menu") or event.is_action_pressed("ui_cancel")):
		get_viewport().set_input_as_handled()
		Audio.play_ui(&"back")
		Session.leave()
