class_name MatchHud
extends Control
## In-match HUD (docs/features/settings_ui.md "Match HUD"): crosshair, interaction prompt,
## stamina bar, short notices and a fading controls hint. Bland grayscale, theme label styles.
## It never shows health, damage, ammunition, inventory, score, objectives or nameplates.
## Crosshair and prompt hide while a menu, dialog or text field owns the input.

const HINT_SECONDS := 20.0
const STAMINA_FADE_DELAY := 1.5
const NOTICE_SECONDS := 4.0

var _crosshair: _Crosshair
var _prompt: Label
var _stamina_root: Control
var _stamina_fill: ColorRect
var _notice: Label
var _hint: Label
var chat: ChatPanel
var _voice: Label
var _full_for := 0.0
var _notice_left := 0.0
var _hint_left := HINT_SECONDS


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_crosshair = _Crosshair.new()
	_crosshair.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	add_child(_crosshair)

	_prompt = _centered_label(&"", Vector2(0, 26))
	_notice = _centered_label(&"", Vector2(0, 0))
	_notice.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_notice.position.y = 48
	_notice.grow_horizontal = Control.GROW_DIRECTION_BOTH

	_stamina_root = Control.new()
	_stamina_root.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_stamina_root.custom_minimum_size = Vector2(220, 6)
	_stamina_root.size = Vector2(220, 6)
	_stamina_root.position = Vector2(-110, -110)  # above the two-line controls hint
	_stamina_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_stamina_root)
	var back := ColorRect.new()
	back.color = Color(0, 0, 0, 0.45)
	back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stamina_root.add_child(back)
	_stamina_fill = ColorRect.new()
	_stamina_fill.size = Vector2(220, 6)
	_stamina_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stamina_root.add_child(_stamina_fill)
	_stamina_root.modulate.a = 0.0

	_hint = UIKit.label(_controls_hint(), &"DimLabel")
	_hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	_hint.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_hint.position += Vector2(16, -16)
	add_child(_hint)
	if Product.text_chat_enabled():
		chat = ChatPanel.new()
		add_child(chat)
	_voice = UIKit.label("", &"DimLabel")
	_voice.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_voice.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_voice.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_voice.position += Vector2(-16, 12)
	add_child(_voice)
	var vote := VoteBanner.new()
	vote.compact = true
	vote.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	vote.grow_horizontal = Control.GROW_DIRECTION_BOTH
	vote.position.y = 84
	add_child(vote)
	WorldSync.player_recovered.connect(_on_player_recovered)


func _process(delta: float) -> void:
	var player := WorldSync.local_player()
	var input_active := App.instance != null and App.instance.gameplay_input_allowed()
	_crosshair.visible = input_active and player != null
	var prompt := player.interaction_prompt if player and input_active else ""
	_crosshair.active = prompt != ""
	_crosshair.queue_redraw()
	_prompt.text = "[%s]  %s" % [PlayerInput.action_label(&"interact"), prompt] if prompt != "" else ""
	_update_stamina(player, delta)
	_voice.text = _voice_text()
	if _notice_left > 0.0:
		_notice_left -= delta
		_notice.modulate.a = clampf(_notice_left / 0.6, 0.0, 1.0)
	if _hint_left > 0.0:
		_hint_left -= delta
		_hint.modulate.a = clampf(_hint_left / 2.0, 0.0, 1.0)


## Short message at the top of the screen (e.g. out-of-bounds recovery).
func show_notice(text: String) -> void:
	_notice.text = text
	_notice.modulate.a = 1.0
	_notice_left = NOTICE_SECONDS


func _update_stamina(player: PlayerCharacter, delta: float) -> void:
	if player == null:
		_stamina_root.modulate.a = 0.0
		return
	var ratio := player.stamina.ratio()
	_stamina_fill.size.x = 220.0 * ratio
	_stamina_fill.color = Color(0.45, 0.45, 0.45) if player.stamina.exhausted else Color(0.9, 0.9, 0.9)
	_full_for = _full_for + delta if ratio >= 0.999 else 0.0
	var target := 0.0 if _full_for > STAMINA_FADE_DELAY else 1.0
	_stamina_root.modulate.a = move_toward(_stamina_root.modulate.a, target, delta * 3.0)


func _on_player_recovered(user_id: String, reason: String) -> void:
	if user_id == Session.local_user_id():
		show_notice("Returned to a spawn point (%s)." % reason)


func _centered_label(variation: StringName, offset: Vector2) -> Label:
	var label := UIKit.label("", variation)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	label.position += offset
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(label)
	return label


static func _controls_hint() -> String:
	var parts := PackedStringArray()
	for item in [["move_forward", "Move"], ["sprint", "Sprint"], ["crouch", "Crouch"], ["jump", "Jump"],
			["interact", "Interact"], ["throw", "Throw"], ["drop", "Drop"], ["flashlight", "Flashlight"],
			["toggle_view", "View"], ["chat_open", "Chat"], ["player_management", "Players"], ["pause_menu", "Menu"], ["toggle_diagnostics", "Diagnostics"]]:
		var label := PlayerInput.action_label(item[0])
		if item[0] == "move_forward":
			label = "%s%s%s%s" % [label, PlayerInput.action_label(&"move_left"), PlayerInput.action_label(&"move_back"), PlayerInput.action_label(&"move_right")]
		parts.append("%s %s" % [label, item[1]])
	return "  ·  ".join(parts.slice(0, 6)) + "
" + "  ·  ".join(parts.slice(6))


## Dot; ring when an interactable is targeted. Dark outline keeps it visible on bright walls.
class _Crosshair extends Control:
	var active := false

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		if active:
			draw_arc(Vector2.ZERO, 8.0, 0.0, TAU, 24, Color(0, 0, 0, 0.5), 4.0, true)
			draw_arc(Vector2.ZERO, 8.0, 0.0, TAU, 24, Color(0.95, 0.95, 0.95, 0.9), 2.0, true)
		else:
			draw_circle(Vector2.ZERO, 3.0, Color(0, 0, 0, 0.5))
			draw_circle(Vector2.ZERO, 2.0, Color(0.95, 0.95, 0.95, 0.9))


## Local voice state (top right): shown only while transmitting or when something blocks voice.
func _voice_text() -> String:
	if not Voice.available():
		return ""
	if Voice.transmitting:
		return "Transmitting%s" % (" (device)" if Voice.tx_route != "" else "")
	var status := Voice.local_status()
	return status if status in ["Muted by the host", "Microphone problem"] else ""

