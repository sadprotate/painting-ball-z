class_name PlayerInput
extends RefCounted
## Gameplay input of the local character, read from Input Map actions only (bindings: InputActions,
## docs/features/controls.md). Nothing is read while gameplay input is blocked
## (PlayerInput.gameplay_allowed(): cursor captured, window focused, no menu, dialog or focused text
## field), so menus and chat never move the character and keys held when a menu opens stop acting
## at once. Keyboard/mouse and controller drive the same actions:
## - move: left stick or keys through Input.get_vector (circular deadzone from the Controller
##   settings, analog magnitude kept, length never above 1, so diagonals are not faster);
## - look: mouse motion (look_delta, pixels) plus the right stick (look_stick(), radians);
##   look_inversion() is the one shared X/Y inversion (Controls settings) for both;
## - crouch: Hold or Toggle (Gameplay settings). The toggle resets whenever input is blocked,
##   the mode changes, the window loses focus, a controller disconnects or the character is
##   placed (spawn, restart, recovery). A crouch input still held when gameplay resumes (e.g. B
##   closing a menu) waits for a release, so closing a menu never crouches the character.
## - fire (PBZ-030): held, read every frame (automatic fire, MarkerTrigger). Like crouch, a fire
##   input still held when gameplay resumes (the click that captures the mouse, a trigger held
##   while a menu closes) waits for a release, so resuming never fires.
## - jump, dodge, interact, reload (PBZ-033): one activation per press (echoes ignored, consume()
##   once); a held key never repeats. dodge_direction() gives the dodge direction from the movement input.
## Tests replace it with a scripted instance (scripted = true) and set the fields directly; press()
## also drives the fixture-only actions throw, drop and flashlight, which have no binding in
## Painting Ball Z (PBZ-010 retired them with sprint and toggle_view).

var move := Vector2.ZERO  ## x = right, y = forward, length <= 1
var crouch := false
var fire := false  ## PBZ-030: fire held
var scripted := false
var look_delta := Vector2.ZERO  ## pixels since the last consume_look()

var _pressed: Dictionary = {}  # action -> true until consumed
var _crouch_latched := false
var _held_on_resume: Dictionary = {}  # hold action -> true until released
var _was_allowed := false
var _toggle_generation := 0
const EDGE_ACTIONS: PackedStringArray = ["jump", "dodge", "interact", "reload"]
## Movement input shorter than this counts as no direction for a dodge (forward is used).
const DODGE_DIRECTION_MIN := 0.1
const TOGGLE_ACTIONS: PackedStringArray = ["crouch"]
## Held actions that wait for a release when gameplay input resumes.
const RESUME_HELD_ACTIONS: PackedStringArray = ["crouch", "fire"]

## Incremented by reset_toggles(); every PlayerInput clears its toggles when it changes.
static var _toggle_reset_count := 0


## True when keyboard/mouse/controller input should drive the character.
static func gameplay_allowed() -> bool:
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return false
	var app := App.instance
	return app != null and app.gameplay_input_allowed() and app.window_focused()


## Clears the crouch toggle of every local character (mode change, focus loss, device loss).
static func reset_toggles() -> void:
	_toggle_reset_count += 1


static func toggle_mode(action: String) -> bool:
	var id := "gameplay/%s_mode" % action
	return Settings.has_setting(id) and Settings.get_setting(id) == "toggle"


## (-1 or 1, -1 or 1): the Controls inversion, applied once to mouse and stick look alike.
static func look_inversion() -> Vector2:
	return Vector2(-1.0 if Settings.get_setting("controls/invert_x") else 1.0,
		-1.0 if Settings.get_setting("controls/invert_y") else 1.0)


func poll() -> void:
	if scripted:
		return
	if _toggle_generation != _toggle_reset_count:
		_toggle_generation = _toggle_reset_count
		_crouch_latched = false
	if not gameplay_allowed():
		move = Vector2.ZERO
		crouch = false
		fire = false
		_crouch_latched = false
		_pressed.clear()
		look_delta = Vector2.ZERO
		_was_allowed = false
		return
	if not _was_allowed:
		_was_allowed = true
		_held_on_resume.clear()
		for action in RESUME_HELD_ACTIONS:
			if Input.is_action_pressed(action):
				_held_on_resume[action] = true
	for action: String in _held_on_resume.keys():
		if not Input.is_action_pressed(action):
			_held_on_resume.erase(action)
	move = Input.get_vector("move_left", "move_right", "move_back", "move_forward", InputActions.stick_deadzone("move"))
	if toggle_mode("crouch"):
		if _pressed.erase("crouch"):
			_crouch_latched = not _crouch_latched
		crouch = _crouch_latched
	else:
		crouch = _held("crouch")
	fire = _held("fire")


func _held(action: String) -> bool:
	return Input.is_action_pressed(action) and not _held_on_resume.has(action)


## Call from _unhandled_input: records action presses and mouse motion while allowed.
func handle_event(event: InputEvent) -> void:
	if scripted or not gameplay_allowed():
		return
	if event is InputEventMouseMotion:
		# screen_relative ignores the UI stretch factor: same sensitivity at every resolution.
		look_delta += (event as InputEventMouseMotion).screen_relative
		return
	if event.is_echo():
		return
	for action in EDGE_ACTIONS:
		if event.is_action_pressed(action):
			_pressed[action] = true
	for action in TOGGLE_ACTIONS:
		if event.is_action_pressed(action) and toggle_mode(action):
			_pressed[action] = true


## PBZ-015 (GAME.md §6.1): direction of a dodge in the character's frame (x = right, y = forward),
## always length 1: the current movement input (keyboard combinations give the eight directions, a
## stick its exact angle), forward when no direction is held (owner decision, 2026-12-07).
func dodge_direction() -> Vector2:
	return move.normalized() if move.length() >= DODGE_DIRECTION_MIN else Vector2(0, 1)


## Returns true once per press of the action (jump, dodge, interact; fixture-only throw, drop,
## flashlight).
func consume(action: String) -> bool:
	return _pressed.erase(action)


## Scripted input: simulates one press of an edge action (or of crouch in Toggle mode).
func press(action: String) -> void:
	_pressed[action] = true


func consume_look() -> Vector2:
	var value := look_delta
	look_delta = Vector2.ZERO
	return value


## Right-stick camera turn for this frame in radians (x = right, y = down; before inversion):
## circular deadzone with rescaling, a quadratic response for fine aiming, speed from
## PlayerConfig.stick_look_speed (degrees/s at full deflection) times the Controller sensitivity,
## multiplied by delta (frame-rate independent).
func look_stick(delta: float, base_speed: Vector2) -> Vector2:
	if scripted or not gameplay_allowed():
		return Vector2.ZERO
	var stick := Input.get_vector("look_left", "look_right", "look_up", "look_down", InputActions.stick_deadzone("look"))
	return stick_turn(stick, base_speed, delta)


## Pure stick processing (tests): stick vector after the deadzone -> radians this frame.
static func stick_turn(stick: Vector2, base_speed_deg: Vector2, delta: float) -> Vector2:
	var curved := stick * stick.length()
	var sensitivity := Vector2(float(Settings.get_setting("controller/look_sensitivity_x")),
		float(Settings.get_setting("controller/look_sensitivity_y")))
	return Vector2(deg_to_rad(base_speed_deg.x) * sensitivity.x * curved.x,
		deg_to_rad(base_speed_deg.y) * sensitivity.y * curved.y) * delta


func clear() -> void:
	move = Vector2.ZERO
	crouch = false
	fire = false
	_crouch_latched = false
	look_delta = Vector2.ZERO
	_pressed.clear()


## Short label of an action's binding on the active input device ("E", "Left Mouse", "X", "RT"),
## for prompts, hints and signs. Reads the live bindings, so rebinding and switching between
## keyboard/mouse and controller update every label.
static func action_label(action: StringName) -> String:
	if not InputMap.has_action(action):
		return "?"
	var controller := InputDevices.using_controller if InputDevices else false
	return InputActions.prompt_label(action, controller, InputDevices.controller_style() if controller else "xbox")
