class_name DevTools
extends Node
## Development tools (PBZ-153; TESTING.md DEV-02; CLAUDE.md §4.3; testing_diagnostics.md "Developer
## menu (F5) and inspection (F4)"). Present only in developer mode (enabled(): Product.developer_mode(),
## true for editor and debug runs or an exported build started with `-- --dev-tools`), never in an
## ordinary player's release build; no setting, button or binding exposes it. Two keys, no others:
##   F4  inspection (DevInspector): what the crosshair points at and this PC's player, read-only
##   F5  developer menu (DevMenu): every development action, by section
## The inherited keys became menu entries (PBZ-153): F8 "Simulate a Network Interruption" (a client),
## F9 "Simulate a Host Crash" (the host; confirmed first), F7 "Preview Voice Setup Dialogs" (only
## where voice chat is enabled, never in Painting Ball Z). Shared actions, the ones that change what
## every player sees, go through DevControl: the host validates and announces them.
## A shorter reservation for testing: `-- --reservation-sec=N` (Session.reservation_sec()).

const FLAG := "--dev-tools"
const INSPECT_KEY := KEY_F4
const MENU_KEY := KEY_F5
const SHARED_SECTION := "Shared (host-validated, announced to everyone)"

## Tests: -1 = Product.developer_mode() decides, 0 = off, 1 = on.
static var enabled_override := -1


## Stands in for the voice transport in the voice setup preview: the real dialog texts, no repair.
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


var inspector: DevInspector
var _preview := PreviewTransport.new()
var _inspect_layer: CanvasLayer


## The `--dev-tools` flag was given (an exported build's way into developer mode).
static func requested() -> bool:
	return FLAG in OS.get_cmdline_user_args()


## Developer tools on this PC: editor and debug runs, or an exported build with `-- --dev-tools`.
static func enabled() -> bool:
	return Product.developer_mode() if enabled_override < 0 else enabled_override == 1


## The DevTools node of the running app, or null (not in developer mode, or no app).
static func instance() -> DevTools:
	if App.instance == null:
		return null
	for child in App.instance.get_children():
		if child is DevTools:
			return child as DevTools
	return null


func _ready() -> void:
	_inspect_layer = CanvasLayer.new()
	_inspect_layer.layer = 19
	add_child(_inspect_layer)
	AppLog.info("dev", "Development tools enabled (F4 inspection, F5 developer menu)%s." % [" by --dev-tools" if requested() else ""])


func _notification(what: int) -> void:
	# The preview transport is never in the tree (Batch 06 Task 24: it leaked at exit).
	if what == NOTIFICATION_PREDELETE and is_instance_valid(_preview):
		_preview.free()


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo or (App.instance != null and App.instance.text_input_focused()):
		return
	match key.keycode:
		INSPECT_KEY:
			get_viewport().set_input_as_handled()
			toggle_inspector()
		MENU_KEY:
			get_viewport().set_input_as_handled()
			toggle_menu()


func toggle_inspector() -> void:
	if is_instance_valid(inspector):
		inspector.queue_free()
		inspector = null
		return
	inspector = DevInspector.new()
	_inspect_layer.add_child(inspector)


func toggle_menu() -> void:
	if DevMenu.is_open():
		DevMenu.current().close()
	elif App.instance != null:
		App.instance.overlay_layer().add_child(DevMenu.new(self))
		App.instance.refresh_input()


## The menu's entries, by section: {id, section, label, help, reason (Callable -> String, "" when
## available), confirm ("" = none; else the question), run (Callable -> String: "" or a message)}.
func entries() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	out.append({id = "inspect", section = "Inspection", label = "Inspection (F4)",
		help = "Shows what the crosshair points at and your player's movement state. Read-only.",
		reason = func() -> String: return "", confirm = "",
		run = func() -> String:
			toggle_inspector()
			return "Inspection %s." % ("shown" if is_instance_valid(inspector) else "hidden")})
	out.append({id = "interrupt", section = "Recovery", label = "Simulate a Network Interruption",
		help = "Drops this PC's link to the host without notice; it reconnects within the reservation.",
		reason = func() -> String:
			return "" if Session.is_in_session() and not Session.is_host and not Session.recovery.is_active() else "Needs a client in a session.",
		confirm = "",
		run = func() -> String:
			Session.recovery_node.dev_interrupt()
			return "Connection to the host dropped."})
	out.append({id = "host_crash", section = "Recovery", label = "Simulate a Host Crash",
		help = "Stops hosting without a handover; another player takes over. This PC returns to the main menu.",
		reason = func() -> String:
			return "" if Session.is_in_session() and Session.is_host and not Session.recovery.is_active() else "Needs the host in a session.",
		confirm = "This PC stops hosting without notice and returns to the main menu; another player takes over the session.",
		run = func() -> String:
			Session.recovery_node.dev_host_loss()
			return "Hosting stopped."})
	if Product.voice_enabled():
		out.append({id = "voice_preview", section = "Interface", label = "Preview Voice Setup Dialogs",
			help = "The voice chat setup dialogs with a scripted result (success, then failure). Nothing is repaired.",
			reason = func() -> String: return "" if not VoiceRepair.is_open() else "The voice setup is already open.",
			confirm = "",
			run = func() -> String:
				AppLog.info("dev", "DEV: voice chat setup preview (%s)." % ("success" if _preview.succeed else "failure"))
				VoiceRepair.run(App.instance.dialog_layer(), null, _preview)
				_preview.succeed = not _preview.succeed
				return ""})
	var shared_ids: Array = DevControl.actions.keys()
	shared_ids.sort()
	for id: String in shared_ids:
		out.append({id = id, section = SHARED_SECTION, label = DevControl.label_of(id),
			help = "Runs on the host after its checks; announced to every player.",
			reason = func() -> String: return shared_reason(),
			confirm = "",
			run = func() -> String:
				var sent := DevControl.request(id)
				if sent != "":
					return sent
				# The host answers its own request at once (the status already shows it).
				return "Sent to the host…" if DevControl.pending.has(id) else ""})
	return out


## Why shared actions are unavailable right now ("" = they may be sent).
static func shared_reason() -> String:
	if not Session.is_in_session():
		return "Needs a session."
	if not DevControl.host_accepts():
		return "The host is not in developer mode."
	return ""


static func diagnostics_text() -> String:
	return "Dev tools: ON%s (F4 inspection, F5 developer menu) · reservation %d s · shared actions: %s" % [
		" (--dev-tools)" if requested() else "", int(Session.reservation_sec()), DevControl.describe()]
