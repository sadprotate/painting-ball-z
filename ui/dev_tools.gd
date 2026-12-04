class_name DevTools
extends Node
## Development-only recovery test keys (docs/features/testing_diagnostics.md "Development test
## tools"). Present only when the game is started with `-- --dev-tools`; no menu, button or setting
## exposes them, and they are separate from the player administration interface.
##   F8  client: simulate a network interruption (drops the host link; the client reconnects)
##   F9  host:   simulate a host crash (stops hosting without notice; the lobby stays open so
##       another player takes over); this PC returns to the main menu
## A shorter reservation for testing: `-- --reservation-sec=N` (Session.reservation_sec()).

const FLAG := "--dev-tools"


static func requested() -> bool:
	return FLAG in OS.get_cmdline_user_args()


func _ready() -> void:
	AppLog.info("dev", "Development test tools enabled (F8 interruption, F9 host crash).")


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	match key.keycode:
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
	return "Dev tools: ON (F8 interruption, F9 host crash) · reservation %d s" % int(Session.reservation_sec())
