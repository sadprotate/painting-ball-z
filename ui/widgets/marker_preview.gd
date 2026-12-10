class_name MarkerPreview
extends SubViewportContainer
## PBZ-133 (ART_DIRECTION.md §5: "the shop and results screens use the same models or renders"):
## a small 3D render of a marker (MarkerModel) turning slowly in its own world, in the player's
## colour, with the cel lighting of the arenas. The shop's detail card shows the marker after the
## selected equipment purchase (or the current one). Updates only when it is visible.

## Upgrades that change the marker's look (BalanceIds.Upgrade).
const EQUIPMENT: Array[int] = [BalanceIds.Upgrade.MARKER_TIER, BalanceIds.Upgrade.HOPPER_CAPACITY, BalanceIds.Upgrade.ELECTRIC_FEED,
	BalanceIds.Upgrade.GAS_CAPACITY, BalanceIds.Upgrade.COMPRESSED_AIR, BalanceIds.Upgrade.BARREL_TIER]
const SIZE := Vector2i(368, 132)
const TURN_SPEED := 0.45  # rad/s
const SWING := 0.55  # turns back and forth about the side view (rad)
const NEUTRAL := Color(0.78, 0.8, 0.86)

var model: MarkerModel
var viewport: SubViewport
var _pivot: Node3D
var _team: ShaderMaterial
var _phase := 0.0


func _init() -> void:
	stretch = true
	custom_minimum_size = Vector2(SIZE)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	viewport = SubViewport.new()
	viewport.own_world_3d = true
	viewport.transparent_bg = true
	viewport.size = SIZE
	viewport.msaa_3d = Viewport.MSAA_2X
	viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	add_child(viewport)
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.62, 0.66, 0.8)
	env.ambient_light_energy = 0.85
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	var world := WorldEnvironment.new()
	world.environment = env
	viewport.add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-50.0), deg_to_rad(35.0), 0.0)
	sun.light_energy = 0.8
	viewport.add_child(sun)
	# The marker turns about the middle of its length (tank to longest barrel), seen from its right.
	var centre := Vector3(0.0, 0.13, -0.24)
	var camera := Camera3D.new()
	camera.fov = 26.0
	var eye := Vector3(1.25, 0.22, centre.z)
	camera.transform = Transform3D(Basis.looking_at(centre - eye, Vector3.UP), eye)
	camera.current = true
	viewport.add_child(camera)
	_pivot = Node3D.new()
	_pivot.position = Vector3(0.0, 0.0, centre.z)
	viewport.add_child(_pivot)
	model = MarkerModel.new()
	model.name = "Marker"
	model.position = Vector3(0.0, 0.0, -centre.z)
	_pivot.add_child(model)
	_team = CharacterLook.team(NEUTRAL)


## Shows the marker of `loadout` in `color` (null: a neutral grey).
func show_loadout(loadout: Loadout, color: Variant) -> void:
	CharacterRig.tint_material(_team, color if color is Color else NEUTRAL)
	model.build(loadout, _team)


## The levels to preview for the upgrade `id`: one level more when it changes the marker and a next
## level exists, else the levels as they are.
static func preview_levels(id: int, levels: Dictionary, has_next: bool) -> Dictionary:
	if not has_next or not EQUIPMENT.has(id):
		return levels
	var next := levels.duplicate()
	next[id] = int(levels.get(id, 0)) + 1
	return next


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	_phase += delta * TURN_SPEED
	_pivot.rotation.y = sin(_phase) * SWING
