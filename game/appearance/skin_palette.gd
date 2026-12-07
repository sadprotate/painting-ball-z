class_name SkinPalette
extends Resource
## Player skin colours (docs/features/groups.md "Skin colours"). Index = colour identity on the
## network (Groups state, team colours); names are what the grayscale interface shows. The colour
## itself only ever appears on the character model (CharacterRig.set_skin_color), never in the UI.
##
## Configure: project setting appearance/palette (a .tres of this class). Every build of one game
## must use the same palette order, because indices travel over the network.

const MAX_COLORS := 10

## Display names, e.g. "Blue". Same order and length as colors.
@export var names: PackedStringArray = []
## Albedo colours applied to the character's skin-colour materials.
@export var colors: PackedColorArray = []

static var _configured: SkinPalette


## The palette named by appearance/palette (cached), or the built-in ten colours.
static func configured() -> SkinPalette:
	if _configured == null:
		var path := str(ProjectSettings.get_setting("appearance/palette", ""))
		var loaded: Resource = load(path) if path != "" and ResourceLoader.exists(path) else null
		_configured = loaded as SkinPalette if loaded is SkinPalette else SkinPalette.builtin()
		if _configured.size() == 0:
			_configured = SkinPalette.builtin()
	return _configured


## The ten default colours (also the content of game/appearance/default_skin_palette.tres).
static func builtin() -> SkinPalette:
	var p := SkinPalette.new()
	p.names = PackedStringArray(["Red", "Blue", "Green", "Yellow", "Orange", "Purple", "Pink", "Cyan", "White", "Black"])
	p.colors = PackedColorArray([Color(0.82, 0.12, 0.12), Color(0.13, 0.32, 0.86), Color(0.13, 0.62, 0.2),
		Color(0.92, 0.8, 0.12), Color(0.93, 0.47, 0.08), Color(0.5, 0.22, 0.76), Color(0.93, 0.45, 0.68),
		Color(0.1, 0.76, 0.82), Color(0.92, 0.92, 0.92), Color(0.06, 0.06, 0.06)])
	return p


## Number of usable colours (pairs of name and colour, at most MAX_COLORS).
func size() -> int:
	return mini(MAX_COLORS, mini(names.size(), colors.size()))


func is_valid_index(index: int) -> bool:
	return index >= 0 and index < size()


func color_name(index: int) -> String:
	return names[index] if is_valid_index(index) else "None"


func color_at(index: int) -> Color:
	return colors[index] if is_valid_index(index) else Color(0.5, 0.5, 0.5)


## Index of a colour name (case-insensitive), -1 when unknown.
func index_of(color_name_: String) -> int:
	for i in size():
		if names[i].to_lower() == color_name_.strip_edges().to_lower():
			return i
	return -1
