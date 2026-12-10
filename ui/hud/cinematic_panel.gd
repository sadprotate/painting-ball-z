class_name CinematicPanel
extends Control
## PBZ-138 (GAME.md §3 step 5 and §9.5, GEN-13, UI-01): the round's overview. Opens by itself when
## the overview phase begins on a PC whose world holds the round's arena (CinematicPanel.sync,
## called by the match HUD) and closes when the phase ends. Shows:
##   - letterbox bars, and the arena seen by ArenaCinematic: one full circle around it in the
##     overview's length, gliding into this player's view in its last moments;
##   - the round and "STARTS IN 14" in the top bar, what unlocks at GO in the bottom bar;
##   - a card on the right between the bars (the chat stays readable at the bottom left) with the
##     arena's name, its facts (ArenaFacts: biome, layout, size, gravity, objective, hazards,
##     movement features, loot without hidden locations) and its seed with Copy seed and Save seed
##     (SeedLibrary: the token on the clipboard; saved to this profile's library under the arena's
##     name; feedback below).
## The camera's place comes from the overview's time left on the host clock, so every player sees
## the same shot; a host change pauses it with the phase. While open the panel frees the cursor
## for the seed buttons (App.push_modal_panel: gameplay input is off, and nothing moves or fires
## before the round anyway); the menus open over it, Tab opens the scoreboard, a controller
## focuses the buttons. The panel fades out during the glide. Reads replicated state only
## (MatchPhases, MatchArena, the built arena): nothing to recover. A hand-made scene has no seed
## controls.

const LETTERBOX := 52.0
const CARD_MARGIN := 32.0
const CARD_WIDTH := 480.0
## Facts shown side by side in pairs at the top of the card (short values).
const SHORT_FACTS: Array[String] = ["BIOME", "LAYOUT", "SIZE", "GRAVITY"]
## The facts' values (the caption is HudCaption).
const VALUE_FONT := 16
const BARS_IN_SEC := 0.5

static var _current: CinematicPanel

## The library Save seed writes to (tests set their own; default: this profile's).
var library: SeedLibrary
var camera: ArenaCinematic
var _top: ColorRect
var _bottom: ColorRect
var _card: PanelContainer
var _round: Label
var _name: Label
var _facts_top: GridContainer
var _facts: GridContainer
var _seed_box: VBoxContainer
var _seed: Label
var _copy: Button
var _save: Button
var _feedback: Label
var _clock: Label
var _hint: Label
var _arena: MatchWorld
var _map_name := ""
var _holds_input := false


## True while this PC should show the overview: the match is live in the overview phase with time
## left (a zero-length overview of developer test timings shows nothing) and this PC's world holds
## the round's arena.
static func wanted() -> bool:
	return Session.state == Session.State.ACTIVE and MatchPhases.phase() == PhaseMachine.Phase.OVERVIEW and MatchPhases.left_ms() > 0.0 \
		and MatchArena.serial > 0 and MatchArena.local_serial == MatchArena.serial and WorldSync.world != null and WorldSync.world.is_inside_tree()


static func is_open() -> bool:
	return is_instance_valid(_current) and not _current.is_queued_for_deletion()


static func current() -> CinematicPanel:
	return _current if is_open() else null


## Opens the overview under any menu already open when it is wanted, closes it when it is not.
static func sync() -> void:
	if is_open():
		if not wanted():
			_current.close()
		return
	if App.instance == null or not wanted():
		return
	var panel := CinematicPanel.new()
	var layer := App.instance.overlay_layer()
	layer.add_child(panel)
	layer.move_child(panel, 0)
	_current = panel


## The overview's progress: [t (0–1), seconds left].
static func progress() -> Array[float]:
	var left := MatchPhases.left_ms()
	var total := float(MatchPhases.machine.duration_ms)
	if not is_finite(left) or total <= 0.0:
		return [1.0, 0.0]
	return [clampf(1.0 - left / total, 0.0, 1.0), maxf(0.0, left / 1000.0)]


func _enter_tree() -> void:
	if App.instance and not _holds_input:
		_holds_input = true
		App.instance.push_modal_panel()


func _exit_tree() -> void:
	_release_camera()
	_release_input()
	if _current == self:
		_current = null


## Gives the input back at once (closing), not only when the node leaves the tree.
func _release_input() -> void:
	if _holds_input and App.instance:
		App.instance.pop_modal_panel()
	_holds_input = false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top = _bar(Control.PRESET_TOP_WIDE)
	_bottom = _bar(Control.PRESET_BOTTOM_WIDE)
	# The round and the time left in the top bar, the hint in the bottom bar.
	var head := UIKit.hbox(18)
	head.set_anchors_preset(Control.PRESET_CENTER_TOP)
	head.grow_horizontal = Control.GROW_DIRECTION_BOTH
	head.offset_top = 6.0
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top.add_child(head)
	_round = UIKit.label("", &"SectionLabel")
	_round.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(_round)
	_clock = UIKit.label("", &"HudTimer")
	head.add_child(_clock)
	_hint = UIKit.label("", &"DimLabel")
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.set_anchors_preset(Control.PRESET_CENTER)
	_hint.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_hint.grow_vertical = Control.GROW_DIRECTION_BOTH
	_bottom.add_child(_hint)
	# The card on the right, between the bars: the chat lies at the bottom left and stays readable
	# (the status plates on the right are hidden while the overview shows).
	_card = UIKit.strip_panel()
	_card.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	_card.offset_left = -CARD_MARGIN
	_card.offset_right = -CARD_MARGIN
	_card.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_card.grow_vertical = Control.GROW_DIRECTION_BOTH
	_card.custom_minimum_size.x = CARD_WIDTH
	add_child(_card)
	var box := UIKit.vbox(5)
	_card.add_child(box)
	_name = UIKit.label("", &"HeaderLabel", true)
	_name.custom_minimum_size.x = CARD_WIDTH - 40.0
	box.add_child(_name)
	box.add_child(PaintStripe.new())
	_facts_top = GridContainer.new()
	_facts_top.columns = 4
	_facts_top.add_theme_constant_override(&"h_separation", 12)
	_facts_top.add_theme_constant_override(&"v_separation", 2)
	box.add_child(_facts_top)
	_facts = GridContainer.new()
	_facts.columns = 2
	_facts.add_theme_constant_override(&"h_separation", 12)
	_facts.add_theme_constant_override(&"v_separation", 2)
	box.add_child(_facts)
	_seed_box = UIKit.vbox(6)
	box.add_child(_seed_box)
	_seed = UIKit.label("", &"HudValue")
	_seed_box.add_child(_seed)
	var buttons := UIKit.hbox(8)
	_copy = UIKit.button("Copy seed", copy_seed)
	_save = UIKit.button("Save seed", save_seed)
	buttons.add_child(_copy)
	buttons.add_child(_save)
	_seed_box.add_child(buttons)
	_feedback = UIKit.label("", &"FeedbackLabel", true)
	_feedback.custom_minimum_size.x = CARD_WIDTH - 40.0
	_feedback.visible = false
	_seed_box.add_child(_feedback)
	_fill()
	_process(0.0)
	var tween := create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_top.position.y = -LETTERBOX
	tween.tween_property(_top, "position:y", 0.0, BARS_IN_SEC)
	UIKit.reveal(self, [_card, head, _hint], 0.08)


func _bar(preset: Control.LayoutPreset) -> ColorRect:
	var bar := ColorRect.new()
	bar.color = Color(UIPalette.INK, 0.9)
	bar.set_anchors_and_offsets_preset(preset)
	bar.custom_minimum_size.y = LETTERBOX
	if preset == Control.PRESET_BOTTOM_WIDE:
		bar.offset_top = -LETTERBOX
	else:
		bar.offset_bottom = LETTERBOX
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bar)
	return bar


## The card's text from the arena this PC built.
func _fill() -> void:
	_arena = WorldSync.world
	var generated := _arena as GeneratedArena
	var definition: Dictionary = generated.definition if generated != null else {}
	var seed_value := generated.descriptor.seed_value if generated != null and generated.descriptor != null else 0
	_map_name = ArenaFacts.map_name(definition, seed_value, MatchArena.scene)
	_round.text = HudStatus.round_text()
	show_facts(_map_name, ArenaFacts.facts(definition, generated != null and generated.descriptor != null and generated.descriptor.fallback))
	var descriptor := _descriptor()
	_seed_box.visible = descriptor != null
	_seed.text = "SEED %s" % GenDescriptor.seed_text(descriptor.seed_value) if descriptor != null else ""
	show_feedback("")


## The card's name and facts (ArenaFacts.facts; the layout probe also shows its longest case): the
## short ones side by side in pairs, the others one per row.
func show_facts(title: String, facts: Array[Dictionary]) -> void:
	_name.text = title.to_upper()
	for grid: GridContainer in [_facts_top, _facts]:
		for child in grid.get_children():
			grid.remove_child(child)
			child.queue_free()
	for fact: Dictionary in facts:
		var short := SHORT_FACTS.has(str(fact.label))
		var grid := _facts_top if short else _facts
		grid.add_child(UIKit.label(str(fact.label), &"HudCaption"))
		var value := UIKit.label(str(fact.value), &"", not short)
		value.add_theme_font_size_override(&"font_size", VALUE_FONT)
		if not short:
			value.custom_minimum_size.x = CARD_WIDTH - 130.0
		grid.add_child(value)


## How many facts the card shows.
func fact_count() -> int:
	return (_facts_top.get_child_count() + _facts.get_child_count()) / 2


## The seed buttons' answer under them ("" hides the line).
func show_feedback(text: String) -> void:
	_feedback.text = text
	_feedback.visible = text != ""


func _process(_delta: float) -> void:
	if not wanted():
		close()
		return
	if WorldSync.world != _arena:
		_fill()
	var at := progress()
	_update_camera(at[0], at[1])
	var seconds := int(ceilf(at[1]))
	_clock.text = "STARTS IN %d" % seconds if seconds > 0 else "GET READY"
	_hint.text = "Movement and firing unlock at GO · %s: scoreboard" % PlayerInput.action_label(&"player_management")
	# Everything fades as the camera glides into the player's view.
	modulate.a = 1.0 - ArenaCinematic.blend_weight(at[1])


func _input(event: InputEvent) -> void:
	if not _on_top():
		return
	if UIKit.menu_key(event, &"player_management"):
		get_viewport().set_input_as_handled()
		App.instance.open_player_panel()


## True while no menu, settings window or dialog lies over the overview.
func _on_top() -> bool:
	if App.instance == null or App.instance.dialog_layer().get_child_count() > 0:
		return false
	return get_parent() != null and get_index() == get_parent().get_child_count() - 1


func close() -> void:
	if not is_queued_for_deletion():
		_release_camera()
		_release_input()
		queue_free()


## The descriptor of the arena this PC built (null for a hand-made scene).
func _descriptor() -> GenDescriptor:
	var generated := WorldSync.world as GeneratedArena
	return generated.descriptor if generated != null else null


## Copy seed: the arena's token on the clipboard (it reproduces this exact arena).
func copy_seed() -> void:
	var why := SeedLibrary.copy_to_clipboard(_descriptor())
	show_feedback(why if why != "" else "Seed copied. Paste it in the seed library to play this arena again.")


## Save seed: the arena into this profile's seed library under its name.
func save_seed() -> void:
	var generated := WorldSync.world as GeneratedArena
	var lib := library if library != null else SeedLibrary.shared()
	var why := lib.save_descriptor(_descriptor(), _map_name, generated.definition if generated != null else {})
	show_feedback(why if why != "" else "Saved to your seed library as “%s”." % _map_name)


# --- Camera ---------------------------------------------------------------------------------------

## The player's own camera (the glide's end), or null.
static func player_camera() -> Camera3D:
	var player := WorldSync.local_player()
	if player == null or player.camera_rig == null or not is_instance_valid(player.camera_rig.camera) or not player.camera_rig.camera.is_inside_tree():
		return null
	return player.camera_rig.camera


func _update_camera(t: float, left_sec: float) -> void:
	var world := WorldSync.world
	if world == null or not world.is_inside_tree():
		return
	if not is_instance_valid(camera) or camera.get_parent() != world:
		_release_camera()
		camera = ArenaCinematic.new()
		camera.frame = ArenaCinematic.frame_of(world)
		world.add_child(camera)
		camera.make_current()
	var own := player_camera()
	camera.place(t, left_sec, own.global_transform if own != null else null, own.fov if own != null else ArenaCinematic.ORBIT_FOV)


## Hands the view back to the player's camera and frees the cinematic one.
func _release_camera() -> void:
	if not is_instance_valid(camera):
		return
	var own := player_camera()
	if own != null and camera.current:
		own.make_current()
	camera.queue_free()
	camera = null
