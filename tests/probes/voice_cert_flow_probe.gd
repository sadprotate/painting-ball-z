## Voice certificate failure flow with the real app and real EOS (one identity), windowed:
##   godot --path . res://tests/probes/voice_cert_flow_probe.tscn -- --profile=dev1 [--shot=<png>]
## This PC's voice connects, so the laptop's SDK error line (round 4 log) is injected into the SDK
## log bridge before hosting. Checks: the classification reaches the provider, the voice channel
## fails at once with the certificate message, the lobby shows it with the Enable Voice Chat
## button and offers the "Voice chat setup" dialog by itself (round 6; Escape = Not Now, nothing
## runs), F3 has the failure and certificate lines; then Epic's real room connection recovers the
## channel and the button disappears; leaving forgets the failure. Never runs the real repair.
## --shot=<png> saves the lobby with the setup dialog. Exit 0 = PASS.
extends Node

const SSL_LINE := "Lws(Error): SSL error: unable to get local issuer certificate (preverify_ok=0;err=20;depth=2)"

var _failures := PackedStringArray()


func _ready() -> void:
	Settings.set_value("voice", "consent", "granted")
	add_child(load("res://ui/app.tscn").instantiate())
	await _until(func() -> bool: return Online.is_ready() or Online.provider.status == NetworkProvider.Status.FAILED, 60.0)
	var provider := Online.provider as EOSProvider
	_check(provider != null and Online.is_ready(), "signed in with EOS")
	if provider == null or not Online.is_ready():
		return _finish()
	_check(not provider.certs.store.is_empty(), "store checked at sign-in: %s" % EOSCertificates.store_text(provider.certs.store))
	var ready := Voice.transport.readiness_check()
	_check(bool(ready.ok), "readiness check: %s" % ready.label)
	provider.sdk_log._track_voice("LogWebSockets", EOS.Logging.LogLevel.Warning, SSL_LINE)
	_check(provider.rtc.failure == "certificate" and provider.certs.failure_seen, "certificate failure reaches the provider")
	Session.host_lobby({name = "Certificate flow probe", public = false, capacity = 1, late_join = false})
	var failed := await _until(func() -> bool: return Voice.transport.status_message == EOSVoiceTransport.CERTIFICATE_MESSAGE, 30.0)
	_check(failed and Voice.transport.state == VoiceTransport.State.FAILED, "voice channel fails with the certificate message")
	var lobby: Node = App.instance._screen
	var button: Button = lobby.get("_voice_repair") if lobby else null
	var label: Label = lobby.get("_voice") if lobby else null
	_check(button != null and button.visible and button.text.begins_with("Enable Voice Chat"), "lobby shows the Enable Voice Chat button")
	_check(label != null and label.text.contains("Voice chat setup needed") and not label.text.contains("root"), "lobby shows the short certificate message")
	_check(Voice.transport.repair_explanation() == EOSVoiceTransport.SETUP_TEXT, "setup text available")
	var offered := await _until(func() -> bool: return _setup_dialog() != null, 5.0)
	_check(offered and _setup_dialog().get_child_count() > 0, "lobby offers the Voice chat setup dialog by itself")
	var f3 := "\n".join(Voice.transport.diagnostics_lines())
	_check(f3.contains("failure: certificate") and f3.contains("Voice certificates:") and f3.contains("most important voice/lobby problem): LogWebSockets"),
		"F3 lines: failure, certificates, preserved SDK problem")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shot="):
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png(arg.get_slice("=", 1))
	_escape()
	await get_tree().create_timer(0.5).timeout
	_check(_setup_dialog() == null and provider.certs.repair_state == "", "Escape = Not Now: nothing runs")
	Voice.changed.emit()  # the lobby refreshes: not offered a second time
	await get_tree().create_timer(0.5).timeout
	_check(_setup_dialog() == null, "not offered a second time (state %s)" % VoiceTransport.State.keys()[Voice.transport.state])
	var recovered := await _until(func() -> bool: return Voice.transport.state == VoiceTransport.State.CONNECTED, 30.0)
	_check(recovered, "Epic's real room connection recovers the channel")
	await get_tree().process_frame
	_check(button != null and not button.visible, "repair button hidden once connected")
	await Session.leave()
	await _until(func() -> bool: return Session.state == Session.State.MAIN_MENU, 20.0)
	_check(provider.rtc.failure == "" and provider.sdk_log.voice_failure == "" and provider.sdk_log.voice_problem == "", "leaving forgets the lobby's voice failure")
	# The repair needs the player's confirmation: Escape cancels and nothing runs.
	VoiceRepair.run(App.instance.dialog_layer())
	await get_tree().process_frame
	var dialogs := App.instance.dialog_layer().get_children().filter(func(n: Node) -> bool: return n is ModalDialog)
	_check(dialogs.size() == 1, "repair asks for confirmation first")
	_escape()
	await get_tree().create_timer(0.5).timeout
	_check(App.instance.dialog_layer().get_children().filter(func(n: Node) -> bool: return n is ModalDialog and not n.is_queued_for_deletion()).is_empty()
		and provider.certs.repair_state == "", "cancelling runs nothing")
	_finish()


func _setup_dialog() -> ModalDialog:
	for n in App.instance.dialog_layer().get_children():
		if n is ModalDialog and not n.is_queued_for_deletion() and VoiceRepair.is_open():
			return n
	return null


func _escape() -> void:
	var escape := InputEventAction.new()
	escape.action = &"ui_cancel"
	escape.pressed = true
	Input.parse_input_event(escape)


func _finish() -> void:
	print("CERT_FLOW %s %s" % ["PASS" if _failures.is_empty() else "FAIL", _failures])
	get_tree().quit(0 if _failures.is_empty() else 1)


func _check(ok: bool, label: String) -> void:
	if not ok:
		_failures.append(label)
	print("%s %s" % ["PASS" if ok else "FAIL", label])


func _until(condition: Callable, timeout_sec: float) -> bool:
	var deadline := Time.get_ticks_msec() + int(timeout_sec * 1000.0)
	while not condition.call():
		if Time.get_ticks_msec() > deadline:
			return false
		await get_tree().process_frame
	return true
