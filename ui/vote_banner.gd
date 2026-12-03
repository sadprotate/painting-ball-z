class_name VoteBanner
extends PanelContainer
## The running vote kick (Admin.vote; administration.md "Vote kick"): target, initiator, Yes/No
## counts, the requirement and the time left, with Vote Yes / Vote No when the local player may
## vote. compact (in-match HUD): no buttons, a hint to open Player Management (Tab) instead.
## Hidden when no vote runs. Never shows the lobby code.

var compact := false
var _label: Label
var _yes: Button
var _no: Button


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE if compact else Control.MOUSE_FILTER_STOP
	var row := UIKit.hbox(10)
	add_child(row)
	_label = UIKit.label("", &"", true)
	_label.custom_minimum_size.x = 360
	UIKit.expand(_label)
	row.add_child(_label)
	_yes = UIKit.button("Vote Yes", func() -> void: Admin.cast_vote(true), &"confirm")
	_no = UIKit.button("Vote No", func() -> void: Admin.cast_vote(false), &"back")
	row.add_child(_yes)
	row.add_child(_no)
	Admin.vote_changed.connect(_refresh)
	_refresh()


func _process(_delta: float) -> void:
	if visible:
		_refresh()


func _refresh() -> void:
	var vote := Admin.vote
	visible = not vote.is_empty()
	if not visible:
		return
	var state := Admin.local_vote_state()
	var is_target := str(vote.target) == Session.local_user_id()
	var text := "Vote to remove %s (started by %s): %d Yes of %d needed · %d No · %d s left" % [
		vote.target_name, vote.initiator_name, int(vote.yes), int(vote.required), int(vote.no), ceili(Admin.vote_remaining_sec())]
	match state:
		"yes": text += " · you voted Yes"
		"no": text += " · you voted No"
		"voted": text += " · you voted"
		"ineligible": text += " · you joined after it started"
		"open":
			if compact:
				text += " · press %s to vote" % PlayerInput.action_label(&"player_management")
			elif is_target:
				text += " · you may vote No"
	_label.text = text
	_yes.visible = not compact and state == "open" and not is_target
	_no.visible = not compact and state == "open"
