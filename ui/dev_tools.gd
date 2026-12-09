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
## PBZ-154: the arena tools (DevArenaTools), local and read-only: the report of the arena this PC
## plays, its connectivity probe and the seed test, both run in the background; their lines show in
## the menu's output and the log. The next arena's seed is a shared action (MatchArena).
## A shorter reservation for testing: `-- --reservation-sec=N` (Session.reservation_sec()).

const FLAG := "--dev-tools"
const INSPECT_KEY := KEY_F4
const MENU_KEY := KEY_F5
const SHARED_SECTION := "Shared (host-validated, announced to everyone)"
const ARENA_SECTION := "Arena (this PC, read-only)"
const PHYSICS_SECTION := "Physics and projectiles (this PC)"

## The menu's output changed (PBZ-154: a report or a background check finished).
signal output_changed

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
## PBZ-154: the arena tools and the last output they produced (kept while the menu is closed).
var arena := DevArenaTools.new()
var output := PackedStringArray()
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


func _exit_tree() -> void:
	arena.finish()  # a background check must not outlive the tools


func _process(_delta: float) -> void:
	if WorldSync.world != null:
		DevOverlay.current(true)  # PBZ-156: records this PC's shots for the projectile report
	if arena.running():
		var lines := arena.poll()
		if not lines.is_empty():
			show_output(lines)


## Shows `lines` in the menu's output and writes them to the log.
func show_output(lines: PackedStringArray) -> void:
	output = lines
	for line in lines:
		AppLog.info("dev", line)
	output_changed.emit()


## The players a seed test generates for: those present in the session (2–8; 2 outside one).
static func generation_players() -> int:
	var players := 0
	for entry: Dictionary in Session.roster_list():
		if not bool(entry.get("away", false)):
			players += 1
	return clampi(players, GenDescriptor.MIN_PLAYERS, GenDescriptor.MAX_PLAYERS)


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
## available), confirm ("" = none; else the question), input ("" = none; else the placeholder of
## its text field), run (Callable -> String: "" or a message; with an input it receives the text)}.
## Entries without `input` get "" (entry()), so every entry has every key.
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
	out.append({id = "arena_report", section = ARENA_SECTION, label = "Arena Report",
		help = "Bounds, overview camera, spawns, reach, portals, hazards, objectives and loot (hidden loot included) of the arena this PC plays.",
		reason = func() -> String: return "" if WorldSync.world != null else "Needs a loaded match world.",
		confirm = "",
		run = func() -> String:
			show_output(DevArenaTools.report(WorldSync.world))
			return "Arena report below."})
	out.append({id = "arena_probe", section = ARENA_SECTION, label = "Validate This Arena",
		help = "Rebuilds the arena from its seed in the background: every validation again (spawn routes, reachability), signature compared.",
		reason = func() -> String:
			if arena.running():
				return "A generation check is running."
			var generated := WorldSync.world as GeneratedArena
			return "" if generated != null and generated.descriptor != null and generated.descriptor.is_resolved() else "Needs a generated arena.",
		confirm = "",
		run = func() -> String:
			var refused := arena.start_probe(WorldSync.world)
			return refused if refused != "" else "Validating the arena in the background…"})
	out.append({id = "seed_test", section = ARENA_SECTION, label = "Test a Seed", input = "seed (empty: random)",
		help = "Generates a seed for this session's player count in the background: the accepted arena, or each rejected candidate and why. Changes nothing.",
		reason = func() -> String: return "A generation check is running." if arena.running() else "",
		confirm = "",
		run = func(text: String) -> String:
			var refused := arena.start_test(text, generation_players())
			return refused if refused != "" else "Generating in the background…"})
	for kind: String in [DevControl.OVERLAY_HITBOXES, DevControl.OVERLAY_SHOTS]:
		out.append(_overlay_entry(kind))
	out.append({id = "physics_report", section = PHYSICS_SECTION, label = "Physics Report",
		help = "Your movement values, knockback, marker and paintball flight (ranges, drop, time) in this arena. Read-only.",
		reason = func() -> String: return "" if WorldSync.local_player() != null else "Needs your player in a match world.",
		confirm = "",
		run = func() -> String:
			show_output(DevPhysicsTools.physics_lines(WorldSync.local_player()))
			return "Physics report below."})
	out.append({id = "projectile_report", section = PHYSICS_SECTION, label = "Projectile Report",
		help = "Paintballs in flight, results, lag compensation, your accuracy chain, the aim's arc now and your last shots. Read-only.",
		reason = func() -> String: return "" if WorldSync.world != null else "Needs a loaded match world.",
		confirm = "",
		run = func() -> String:
			show_output(DevPhysicsTools.projectile_lines(WorldSync.local_player(), DevOverlay.current(true)))
			return "Projectile report below."})
	var shared_ids: Array = DevControl.actions.keys()
	shared_ids.sort()
	for id: String in shared_ids:
		var action: Dictionary = DevControl.actions[id]
		if not bool(action.get("menu", true)):
			continue
		var send := func(args: Dictionary) -> String:
			var sent := DevControl.request(id, args)
			if sent != "":
				return sent
			# The host answers its own request at once (the status already shows it).
			return "Sent to the host…" if DevControl.pending.has(id) else ""
		var shared := {id = id, section = str(action.section) if str(action.section) != "" else SHARED_SECTION, label = DevControl.label_of(id),
			help = str(action.help) if str(action.help) != "" else "Runs on the host after its checks; announced to every player.",
			reason = func() -> String: return shared_reason(),
			confirm = str(action.confirm), input = str(action.input)}
		shared.run = (func(text: String) -> String: return send.call({text = text})) if str(action.input) != "" \
				else (func() -> String: return send.call({}))
		out.append(shared)
	for entry in out:
		if not entry.has("input"):
			entry.input = ""
	return out


## PBZ-156: Show/Hide Hitboxes or Shot Paths. Showing asks the host (announced to every player);
## hiding is local and immediate.
func _overlay_entry(kind: String) -> Dictionary:
	var title := kind.capitalize() if kind != DevControl.OVERLAY_SHOTS else "Shot Paths"
	return {id = "overlay_" + kind.replace(" ", "_"), section = PHYSICS_SECTION, label = "Show or Hide " + title,
		help = ("Every character's hit volumes as this PC poses them (head red, body cyan), depth-tested." if kind == DevControl.OVERLAY_HITBOXES
			else "The arc your paintball would fly now to its first contact, and your last shots with the host's results.")
			+ " Showing is announced to every player.",
		reason = func() -> String:
			var overlay := DevOverlay.current()
			if overlay != null and overlay.shown(kind):
				return ""
			if WorldSync.world == null:
				return "Needs a loaded match world."
			return shared_reason(),
		confirm = "",
		run = func() -> String:
			var overlay := DevOverlay.current(true)
			if overlay == null:
				return "Needs a loaded match world."
			if overlay.shown(kind):
				overlay.set_shown(kind, false)
				return "%s hidden." % title
			var refused := overlay.ask(kind)
			if refused != "":
				return refused
			return "%s shown (announced to everyone)." % title if overlay.shown(kind) else "Asking the host to show %s…" % kind}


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
