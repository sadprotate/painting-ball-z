class_name VoiceRepair
extends RefCounted
## "Voice chat setup": the player-started repair offered by the voice transport
## (VoiceTransport.repair_action; EOS: Windows retrieves the missing root certificate for Epic's
## voice service, communication.md "Voice certificate failure"). Round 6: short, non-technical
## dialogs; the technical explanation is behind Details, in F3 and in the log.
##   1. "Voice chat setup": what is missing and what Windows will do → Enable Voice Chat / Not Now
##      (explicit consent; Not Now is focused and is the Escape choice).
##   2. A notice while the repair runs.
##   3. Success → "Voice chat ready" → Restart Game / Later.
##      Failure → "Voice chat setup" → Retry / Details / Continue Without Voice.
## The lobby offers it once per game run when voice fails this way (offer) and keeps a button for
## it; the voice self-test offers it after a failed result. One flow at a time.

const SETUP_TITLE := "Voice chat setup"
const READY_TITLE := "Voice chat ready"
const DETAILS_TITLE := "Voice chat setup details"
const NOT_NOW := "Not Now"
const RESTART := "Restart Game"
const LATER := "Later"
const RETRY := "Retry"
const DETAILS := "Details"
const CONTINUE := "Continue Without Voice"
const BACK := "Back"
const WORKING_TEXT := "Windows is retrieving the certificate. This can take up to 30 seconds."

static var _running := false
static var _dialog: ModalDialog
static var _offered := false


## True while a setup dialog is shown or the repair runs.
static func is_open() -> bool:
	return _running or (is_instance_valid(_dialog) and not _dialog.is_queued_for_deletion())


## Shows the setup dialog unasked, once per game run (lobby, when voice fails for a reason the
## transport can repair). The lobby's button stays available after Not Now.
static func offer(parent: Node, owner_node: Node = null, transport: VoiceTransport = null) -> void:
	if _offered or is_open():
		return
	_offered = true
	AppLog.info("voice", "Voice chat setup offered to the player.")
	run(parent, owner_node, transport)


## `transport` replaces Voice.transport (tests only).
static func run(parent: Node, owner_node: Node = null, transport: VoiceTransport = null) -> void:
	if transport == null:
		transport = Voice.transport
	if is_open() or transport == null or transport.repair_action() == "":
		return
	var enable := transport.repair_action()
	if await _ask(parent, SETUP_TITLE, transport.repair_explanation(), [enable, NOT_NOW], owner_node, NOT_NOW) != enable:
		AppLog.info("voice", "Voice chat setup: the player chose Not Now.")
		return
	while true:
		_running = true
		_dialog = ModalDialog.open(parent, SETUP_TITLE, WORKING_TEXT, ["Hide"])
		var result: Dictionary = await transport.run_repair()
		_running = false
		if is_instance_valid(_dialog):
			_dialog.queue_free()
		if not is_instance_valid(parent):
			return
		if bool(result.get("restart", false)):
			if await _ask(parent, READY_TITLE, str(result.get("message", "")), [RESTART, LATER]) == RESTART:
				restart()
			return
		var choice: String = await _ask(parent, SETUP_TITLE, str(result.get("message", "")), [RETRY, DETAILS, CONTINUE])
		while choice == DETAILS:
			await _ask(parent, DETAILS_TITLE, str(result.get("detail", "")), [BACK])
			choice = await _ask(parent, SETUP_TITLE, str(result.get("message", "")), [RETRY, DETAILS, CONTINUE])
		if choice != RETRY:
			AppLog.info("voice", "Voice chat setup: the player continues without voice.")
			return
		AppLog.info("voice", "Voice chat setup: the player retries.")


static func _ask(parent: Node, title: String, message: String, choices: PackedStringArray, owner_node: Node = null,
		focus_choice := "") -> String:
	_dialog = ModalDialog.open(parent, title, message, choices, "", owner_node, focus_choice)
	return await _dialog.closed


## Quits through the normal exit path (leaves the session) and starts the game again with the
## same command line.
static func restart() -> void:
	var args := OS.get_cmdline_args()
	var user := OS.get_cmdline_user_args()
	if not user.is_empty():
		args.append("--")
		args.append_array(user)
	AppLog.info("app", "Restarting %s after the voice chat setup." % Product.game_name())
	OS.set_restart_on_exit(true, args)
	if App.instance != null:
		App.instance.quit_app()
	else:
		Engine.get_main_loop().quit()
