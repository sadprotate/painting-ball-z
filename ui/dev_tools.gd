class_name DevTools
extends Node
## Development-only recovery test keys (docs/features/testing_diagnostics.md "Development test
## tools"). Present only when the game is started with `-- --dev-tools`; no menu, button or setting
## exposes them, and they are separate from the player administration interface.
##   F8  client: simulate a network interruption (drops the host link; the client reconnects)
##   F9  host:   simulate a host crash (stops hosting without notice; the lobby stays open so
##       another player takes over); this PC returns to the main menu
##   F7  anywhere: preview the "Voice chat setup" dialogs with a scripted result (success first,
##       then failure on the next press); the real certificate repair never runs
## A shorter reservation for testing: `-- --reservation-sec=N` (Session.reservation_sec()).

const FLAG := "--dev-tools"


## Stands in for the voice transport in the F7 preview: the real dialog texts, no repair.
class PreviewTransport extends VoiceTransport:
	var succeed := true

	func repair_action() -> String:
		return EOSVoiceTransport.SETUP_ACTION

	func repair_explanation() -> String:
		return EOSVoiceTransport.SETUP_TEXT

	func run_repair() -> Dictionary:
		await Engine.get_main_loop().create_timer(1.5).timeout
		return EOSVoiceTransport.repair_result({ok = succeed, message = "Preview only: nothing was changed.",
			detail = "DEV preview (exit %d): the certificate repair did not run." % (0 if succeed else 6)})


var _preview := PreviewTransport.new()


static func requested() -> bool:
	return FLAG in OS.get_cmdline_user_args()


func _ready() -> void:
	AppLog.info("dev", "Development test tools enabled (F7 voice setup preview, F8 interruption, F9 host crash).")


func _notification(what: int) -> void:
	# The preview transport is never in the tree (Batch 06 Task 24: it leaked at exit).
	if what == NOTIFICATION_PREDELETE and is_instance_valid(_preview):
		_preview.free()


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	match key.keycode:
		KEY_F7:
			if not Product.voice_enabled():
				return  # Painting Ball Z: no voice (PBZ-009); F7 is retired with PBZ-153
			get_viewport().set_input_as_handled()
			if App.instance and not VoiceRepair.is_open():
				AppLog.info("dev", "DEV: voice chat setup preview (%s)." % ("success" if _preview.succeed else "failure"))
				VoiceRepair.run(App.instance.dialog_layer(), null, _preview)
				_preview.succeed = not _preview.succeed
		KEY_F8:
			get_viewport().set_input_as_handled()
			if Session.is_host or not Session.is_in_session() or Session.recovery.is_active():
				Session.local_notice("DEV: interruption needs a client in a session.")
				return
			Session.recovery_node.dev_interrupt()
		KEY_F9:
			get_viewport().set_input_as_handled()
			if not Session.is_host or not Session.is_in_session() or Session.recovery.is_active():
				Session.local_notice("DEV: host crash needs the host in a session.")
				return
			Session.recovery_node.dev_host_loss()


static func diagnostics_text() -> String:
	return "Dev tools: ON (%sF8 interruption, F9 host crash) · reservation %d s" % ["F7 voice setup preview, " if Product.voice_enabled() else "", int(Session.reservation_sec())]
