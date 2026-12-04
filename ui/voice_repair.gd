class_name VoiceRepair
extends RefCounted
## Player-started repair of the voice connection offered by the voice transport
## (VoiceTransport.repair_action; EOS: the Windows root certificate for Epic's voice service,
## communication.md "Voice certificate failure"). Explains what will happen, asks for
## confirmation, shows a notice while it runs and the result; offers a restart when the repair
## only takes effect after one. Used by the lobby and the voice self-test result.

static var _running := false


static func run(parent: Node, owner_node: Node = null) -> void:
	var transport := Voice.transport
	if _running or transport == null or transport.repair_action() == "":
		return
	var title := transport.repair_action()
	if await ModalDialog.ask(parent, title, transport.repair_explanation(), ["Repair", "Cancel"], "Cancel", owner_node) != "Repair":
		return
	_running = true
	var notice := ModalDialog.open(parent, title, "Asking Windows to check the certificate…", ["Hide"])
	var result: Dictionary = await transport.run_repair()
	_running = false
	if is_instance_valid(notice):
		notice.queue_free()
	if not is_instance_valid(parent):
		return
	if bool(result.get("restart", false)):
		if await ModalDialog.ask(parent, title, str(result.get("message", "")), ["Restart MFT", "Later"]) == "Restart MFT":
			restart()
	else:
		await ModalDialog.ask(parent, title, str(result.get("message", "")), ["OK"])


## Quits through the normal exit path (leaves the session) and starts the game again with the
## same command line.
static func restart() -> void:
	var args := OS.get_cmdline_args()
	var user := OS.get_cmdline_user_args()
	if not user.is_empty():
		args.append("--")
		args.append_array(user)
	AppLog.info("app", "Restarting MFT after a voice repair.")
	OS.set_restart_on_exit(true, args)
	if App.instance != null:
		App.instance.quit_app()
	else:
		Engine.get_main_loop().quit()
