class_name ArenaSeedStrip
extends HBoxContainer
## PBZ-141 (GAME.md §9.4: copy and save the arena's seed during the cinematic and after the round;
## convenient access from the in-game menu and the endless configuration): one line naming the
## arena being played and its seed, with Copy Seed and Save Seed. Used by the round results, the
## seed library (in a match) and the endless configuration. Hidden while no generated arena is
## loaded; follows the arena when a new one loads. `feedback` carries each action's answer; with
## `inline` the line itself shows it for a few seconds (where no other feedback line exists).
## The copy is the arena's token alone (SeedLibrary.copy_text: it reproduces this exact arena, never
## anything else); Save Seed adds it to this profile's library under the arena's name.

signal feedback(text: String, error: bool)

const INLINE_SECONDS := 4.0

## The library Save Seed writes to (tests set their own; default: this profile's).
var library: SeedLibrary
## Shows each answer in the line itself.
var inline := false
var copy_button: Button
var save_button: Button
var _label: Label
var _world: Node
var _inline_left := 0.0


func _ready() -> void:
	add_theme_constant_override(&"separation", 10)
	_label = UIKit.expand(UIKit.label("", &"DimLabel")) as Label
	_label.clip_text = true
	_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	add_child(_label)
	copy_button = UIKit.button("Copy Seed", copy_seed)
	copy_button.tooltip_text = "Copy this arena's seed token: pasted into a seed library it reproduces this exact arena."
	add_child(copy_button)
	save_button = UIKit.button("Save Seed", save_seed)
	save_button.tooltip_text = "Save this arena to your seed library."
	add_child(save_button)
	feedback.connect(_show_inline)
	refresh()


func _process(delta: float) -> void:
	if _inline_left > 0.0:
		_inline_left -= delta
		if _inline_left <= 0.0:
			refresh()
	if WorldSync.world != _world:
		refresh()


func refresh() -> void:
	_world = WorldSync.world
	_inline_left = 0.0
	var d := descriptor()
	visible = d != null
	_label.remove_theme_color_override(&"font_color")
	if d != null:
		_label.text = "%s · SEED %s" % [arena_name().to_upper(), GenDescriptor.seed_text(d.seed_value)]


func _show_inline(text: String, error: bool) -> void:
	if not inline:
		return
	_label.text = text
	_label.add_theme_color_override(&"font_color", UIPalette.AWAY if error else UIPalette.READY)
	_inline_left = INLINE_SECONDS


## The descriptor of the arena this PC built (null for a hand-made scene or outside a match).
static func descriptor() -> GenDescriptor:
	var generated := WorldSync.world as GeneratedArena
	return generated.descriptor if generated != null and is_instance_valid(generated) else null


static func definition() -> Dictionary:
	var generated := WorldSync.world as GeneratedArena
	return generated.definition if generated != null and is_instance_valid(generated) else {}


static func arena_name() -> String:
	var d := descriptor()
	return ArenaFacts.map_name(definition(), d.seed_value if d != null else 0, MatchArena.scene)


func copy_seed() -> void:
	var why := SeedLibrary.copy_to_clipboard(descriptor())
	feedback.emit(why if why != "" else "Seed copied. Paste it in a seed library to play this arena again.", why != "")


func save_seed() -> void:
	var lib := library if library != null else SeedLibrary.shared()
	var name := arena_name()
	var why := lib.save_descriptor(descriptor(), name, definition())
	feedback.emit(why if why != "" else "Saved to your seed library as “%s”." % name, why != "")


## The label's text (tests).
func text() -> String:
	return _label.text
