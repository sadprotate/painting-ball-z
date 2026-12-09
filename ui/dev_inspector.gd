class_name DevInspector
extends PanelContainer
## F4 inspection (PBZ-153; TESTING.md DEV-02; testing_diagnostics.md "Developer menu (F5) and
## inspection (F4)"): a read-only panel, top right, while developer tools are enabled (DevTools).
## It shows what this PC knows, never more:
##   - Aim: the solid body at the centre of the screen within AIM_RANGE (areas such as pickups and
##     hidden loot volumes are never probed): its node, distance, point, surface, the arena feature,
##     hazard, collapse tile or spawn slot it belongs to; a player: name, team, protection, aura tier,
##     upgrade levels of Knockback and Resistance, speed and, on the host, this PC's accuracy chain on
##     them (chains live on the host only);
##   - You: this PC's player: position, velocity and speed, floor, jumps and dodges left, the gravity
##     its movement uses (MovementStats, with the arena's multiplier).
## Refreshed REFRESH_SEC; the ray runs in the physics step. No gameplay effect, no network traffic.

const AIM_RANGE := 250.0
const REFRESH_SEC := 0.2
const WIDTH := 460.0
const SCREEN_MARGIN := 12.0

## The latest probe ({} = nothing within range or no camera), and its text.
var aim: Dictionary = {}
var _label: Label
var _timer := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	modulate.a = 0.92
	_label = Label.new()
	_label.theme_type_variation = &"DimLabel"
	_label.add_theme_font_size_override("font_size", 13)
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label.custom_minimum_size.x = WIDTH
	add_child(_label)
	refresh()


func _physics_process(_delta: float) -> void:
	if visible:
		aim = probe()


func _process(delta: float) -> void:
	_timer -= delta
	if _timer > 0.0:
		return
	_timer = REFRESH_SEC
	refresh()


func refresh() -> void:
	_label.text = "\n".join(lines())
	var view := get_viewport_rect().size
	_label.custom_minimum_size.x = minf(WIDTH, view.x * 0.4)
	_label.size.x = _label.custom_minimum_size.x
	_label.update_minimum_size()
	reset_size()
	position = Vector2(view.x - size.x - SCREEN_MARGIN, SCREEN_MARGIN)


func lines() -> PackedStringArray:
	var out := PackedStringArray(["Inspection (F4) · development only · read-only"])
	out.append("Aim: %s" % aim_text(aim))
	out.append("You: %s" % self_text(WorldSync.local_player()))
	return out


## The solid body at the centre of the screen: {collider, point, normal, distance}, {} when nothing
## is within range, or {no_camera = true} on a screen without a 3D camera.
func probe() -> Dictionary:
	var camera := get_viewport().get_camera_3d()
	if camera == null or not camera.is_inside_tree():
		return {no_camera = true}
	var from := camera.global_position
	var to := from - camera.global_basis.z * AIM_RANGE
	var query := PhysicsRayQueryParameters3D.create(from, to)
	query.collide_with_areas = false
	query.collide_with_bodies = true
	var me := WorldSync.local_player()
	if me != null:
		query.exclude = [me.get_rid()]
	var hit := camera.get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return {}
	return {collider = hit.collider, point = hit.position, normal = hit.normal, distance = from.distance_to(hit.position)}


static func aim_text(hit: Dictionary) -> String:
	if hit.get("no_camera", false):
		return "no 3D camera on this screen"
	if hit.is_empty() or not is_instance_valid(hit.get("collider")):
		return "nothing solid within %d m" % int(AIM_RANGE)
	var collider := hit.collider as Node
	var player := _player_of(collider)
	var head := "%.1f m · %s at (%.1f, %.1f, %.1f)" % [float(hit.distance), _short_path(collider), hit.point.x, hit.point.y, hit.point.z]
	if player != null:
		return head + " · " + player_text(player)
	var facts := PackedStringArray(["surface %s" % SurfaceLibrary.surface_of(collider).display_name])
	for key: StringName in [&"feature_id", &"hazard_id", &"collapse_tile", &"spawn_slot", &"kind"]:
		var holder := _meta_holder(collider, key)
		if holder != null:
			facts.append("%s %s" % [String(key).replace("_", " "), str(holder.get_meta(key))])
	return head + " · " + " · ".join(facts)


## A player as this PC knows it; the accuracy chain only on the host (where chains live).
static func player_text(player: PlayerCharacter) -> String:
	var user := player.user_id
	var name := str((Session.roster.get(user, {}) as Dictionary).get("name", user.left(8)))
	var parts := PackedStringArray(["player %s" % name, Groups.team_name(Groups.team_of(user))])
	if Respawns.is_protected(user):
		parts.append("protected")
	parts.append("aura %s" % Auras.tier_name(Auras.tier_of(user)))
	parts.append("Knockback %d, Resistance %d" % [Builds.level_of(user, BalanceIds.Upgrade.KNOCKBACK), Builds.level_of(user, BalanceIds.Upgrade.RESISTANCE)])
	parts.append("speed %.1f m/s" % player.velocity.length())
	if Session.is_host:
		var chain := Combat.chains.chain_of(Session.local_user_id())
		parts.append("your chain on them %s" % ("%d hits, %d heads" % [int(chain.hits), int(chain.heads)] if chain.get("target", "") == user else "none"))
	else:
		parts.append("chains: host only")
	return " · ".join(parts)


static func self_text(me: PlayerCharacter) -> String:
	if me == null:
		return "no player in this world"
	var p := me.global_position
	var v := me.velocity
	var horizontal := Vector2(v.x, v.z).length()
	return "(%.1f, %.1f, %.1f) · velocity (%.1f, %.1f, %.1f), %.1f m/s horizontal · %s · jumps %d, dodges %d · gravity %.1f m/s² (×%s)" % [
		p.x, p.y, p.z, v.x, v.y, v.z, horizontal, "on the floor" if me.is_on_floor() else "in the air", me.jump_charges_left(),
		me.dodge_charges, me.stats.gravity, GenSelectionStage.gravity_text(me.stats.gravity_multiplier)]


static func _player_of(node: Node) -> PlayerCharacter:
	while node != null:
		if node is PlayerCharacter:
			return node as PlayerCharacter
		if node is MatchWorld:
			return null
		node = node.get_parent()
	return null


static func _meta_holder(node: Node, key: StringName) -> Node:
	while node != null:
		if node.has_meta(key):
			return node
		if node is MatchWorld:
			return null
		node = node.get_parent()
	return null


## "Arena/Terrain/Tile_3_4" (below the match world; the node name alone elsewhere).
static func _short_path(node: Node) -> String:
	var names := PackedStringArray()
	var at := node
	while at != null and names.size() < 4:
		if at is MatchWorld:
			break
		names.insert(0, at.name)
		at = at.get_parent()
	return "/".join(names)
