class_name MenuScene
extends SubViewportContainer
## PBZ-125 (ART_DIRECTION.md §8, GAME.md §15, UI-01; presentation.md "Main-menu scene"): the live
## main-menu scene (MenuWorld) drawn over the sky backdrop (MenuBackdrop) behind every screen outside
## a match, in its own world and SubViewport with a transparent background, so the backdrop's sky
## and rays show around the islands. It renders and plays only while visible (App hides the menu
## background during a match; the container then disables the viewport's drawing and the scene stops),
## at half resolution when the Effects graphics level is low, with the main view's 3D anti-aliasing.
## Takes no input.

## Viewport shrink per `graphics/effects` level (1: full resolution).
const SHRINK := {low = 2, medium = 1, high = 1}

var viewport: SubViewport
var world: MenuWorld


func _init() -> void:
	name = "MenuScene"
	stretch = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	focus_mode = Control.FOCUS_NONE
	viewport = SubViewport.new()
	viewport.name = "Viewport"
	viewport.own_world_3d = true
	viewport.transparent_bg = true
	viewport.handle_input_locally = false
	viewport.gui_disable_input = true
	add_child(viewport)
	world = MenuWorld.new()
	viewport.add_child(world)


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	stretch_shrink = int(SHRINK.get(str(GraphicsSettings.effects().get("level", "medium")), 1))
	viewport.msaa_3d = get_viewport().msaa_3d
	_process(0.0)


func _process(_delta: float) -> void:
	world.running = is_visible_in_tree()
