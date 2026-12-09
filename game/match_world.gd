class_name MatchWorld
extends Node3D
## Reusable base for match maps (docs/features/player.md "Spawns and recovery").
## A map scene extends this script and provides spawn points (Marker3D children of a node named
## "SpawnPoints", in order) and a playable-bounds box. MatchWorld registers with WorldSync,
## spawns one PlayerCharacter per roster entry at its assigned spawn (Session roster "spawn"),
## removes players that leave, and answers position-class (inside, void, invalid) and
## recovery-spawn queries for the host.
## Map-specific content stays in the map scene; nothing here is game-specific.

@export var player_scene: PackedScene = preload("res://game/player/player.tscn")
## Gameplay parameters for every player in this map; null uses game/player_config.
@export var player_config: PlayerConfig
## PBZ-025 (GAME.md §4.3, MOV-13): the arena. A player leaving it below or sideways falls into the
## void (a gameplay elimination); above it is open sky (gravity brings everyone back). Props leaving
## it in any direction return home (is_out_of_bounds).
@export var playable_bounds := AABB(Vector3(-60, -15, -60), Vector3(120, 60, 120))
## A recovery spawn counts as occupied when another player stands within this distance.
@export var spawn_clearance := 1.2
## PBZ-022 (GAME.md §9.1, BALANCE.md §3.2): this arena's gravity as a multiple of the balance base
## gravity, constant for the round; players (and paintballs, M03) use gravity_multiplier_value().
## Generated arenas set it from the seed (M05); every peer builds the same arena, so every peer
## derives the same value.
@export var gravity_multiplier := 1.0

var players_root: Node3D
var spawn_points: Array[Node3D] = []
## PBZ-148: the world's impact, elimination, removal and loot effects and sounds ("ImpactEffects").
var impact_effects: ImpactEffects
## PBZ-035 (GAME.md §7.2, EQ-07): gas refill zones by spawn index: [global Transform3D of the box,
## half extents]. Map content: Area3D nodes in group "refill_zone" below the map, meta `spawn_slot`
## = the spawn index, with a BoxShape3D child. Static for the round; nothing replicated (every peer
## builds the same map).
var _refill_boxes: Dictionary = {}

## PBZ-025: where a player's position is. VOID = below or beside the arena (gameplay elimination);
## INVALID = not a usable position at all (nonfinite or beyond TECHNICAL_LIMIT on any axis:
## technical recovery, never a death).
enum Zone { INSIDE, VOID, INVALID }
## Float-precision safety distance from the origin (metres per axis).
const TECHNICAL_LIMIT := 10000.0


func _ready() -> void:
	if player_config == null:
		player_config = PlayerConfig.load_default()
	# Graphics settings that live on the map's Environment (AO, bloom, brightness; settings_ui.md).
	for node in find_children("*", "WorldEnvironment", true, false):
		GraphicsSettings.apply_environment((node as WorldEnvironment).environment)
	var holder := get_node_or_null("SpawnPoints")
	if holder:
		for child in holder.get_children():
			if child is Node3D:
				spawn_points.append(child)
	if spawn_points.is_empty():
		AppLog.warn("world", "%s has no spawn points; using the map origin." % name)
	_collect_refill_zones()
	impact_effects = ImpactEffects.new()
	impact_effects.name = "ImpactEffects"
	add_child(impact_effects)
	players_root = Node3D.new()
	players_root.name = "Players"
	add_child(players_root)
	WorldSync.attach_world(self)
	WorldSync.register_entities(self)
	Session.roster_changed.connect(_sync_players)
	_sync_players()


func _exit_tree() -> void:
	WorldSync.detach_world(self)


## Transform of spawn point index (wrapped); the map origin when the map has none.
func spawn_transform(index: int) -> Transform3D:
	if spawn_points.is_empty():
		return Transform3D(Basis.IDENTITY, Vector3.UP * 0.1)
	return spawn_points[posmod(index, spawn_points.size())].global_transform


## PBZ-088: the respawn countdown camera of spawn `index` (GAME.md §11; shown by PBZ-139): behind
## and above the spawn, looking at the character's chest. Generated arenas use their own validated
## view (GeneratedArena).
func respawn_view(index: int) -> Transform3D:
	var at := spawn_transform(index)
	var back := at.basis.z
	back.y = 0.0
	back = back.normalized() if back.length() > 0.01 else Vector3.BACK
	var eye := at.origin + back * GenSpawnStage.VIEW_BACK + Vector3.UP * GenSpawnStage.VIEW_UP
	return _looking_at(eye, at.origin + Vector3.UP * (GenSpawnStage.VIEW_TARGET - GenSpawnStage.LIFT))


## A camera transform at `eye` looking at `target` (straight down when it is right below).
static func _looking_at(eye: Vector3, target: Vector3) -> Transform3D:
	var direction := target - eye
	if direction.length() < 0.01:
		return Transform3D(Basis.IDENTITY, eye)
	var up := Vector3.UP if absf(direction.normalized().y) < 0.99 else Vector3.FORWARD
	return Transform3D(Basis.looking_at(direction, up), eye)


## Assigned spawn of a player (from the roster, deterministic on every peer).
func assigned_spawn(user_id: String) -> int:
	var entry: Dictionary = Session.roster.get(user_id, {})
	var index := int(entry.get("spawn", -1))
	return index if index >= 0 else int(entry.get("order", 0))


## Host: where a recovered player goes. The assigned spawn when it is free, otherwise the free
## spawn nearest to it, otherwise the assigned spawn anyway (never blocks recovery).
func recovery_spawn(user_id: String) -> Transform3D:
	var assigned := assigned_spawn(user_id)
	if spawn_points.is_empty() or _spawn_free(spawn_transform(assigned).origin, user_id):
		return spawn_transform(assigned)
	var origin := spawn_transform(assigned).origin
	var best := -1
	var best_distance := INF
	for i in spawn_points.size():
		var point := spawn_transform(i).origin
		if _spawn_free(point, user_id) and point.distance_to(origin) < best_distance:
			best = i
			best_distance = point.distance_to(origin)
	return spawn_transform(best if best >= 0 else assigned)


## Host: spawn index for a player joining a running match (recovery.md "Late-join spawn"): the
## first free spawn point starting from the player's join order (free = no player within
## spawn_clearance), else that index anyway. Maps may override this rule.
func late_join_spawn_index(user_id: String) -> int:
	var count := maxi(1, spawn_points.size())
	var start := posmod(int(Session.roster.get(user_id, {}).get("order", 0)), count)
	for i in count:
		var index := (start + i) % count
		if _spawn_free(spawn_transform(index).origin, user_id):
			return index
	return start


## PBZ-022: the arena gravity multiplier, limited to the balance table's range (an invalid value
## counts as 1.0), so near-zero or extreme gravity outside the approved bands never reaches physics.
func gravity_multiplier_value() -> float:
	var table := Balance.active().gravity_multipliers
	if not is_finite(gravity_multiplier) or gravity_multiplier <= 0.0 or table.is_empty():
		return 1.0
	var low := table[0]
	var high := table[0]
	for m in table:
		low = minf(low, m)
		high = maxf(high, m)
	return clampf(gravity_multiplier, low, high)


## PBZ-097: the moving platform with rider reference `index` (GeneratedArena), or null.
func moving_platform(_index: int) -> MovingPlatform:
	return null


## PBZ-097: every moving platform of the map (GeneratedArena), in record order.
func moving_platforms() -> Array[MovingPlatform]:
	return []


## PBZ-098: every collapse bridge of the map (GeneratedArena), in record order.
func collapse_bridges() -> Array[CollapseBridge]:
	return []


## PBZ-106: the map's objective zones (ObjectiveKit; GeneratedArena): none on other maps.
func objective_record() -> Dictionary:
	return ObjectiveKit.none()


## PBZ-106: shows zone `index` of objective_record() while `on`, tinted `tint` (GeneratedArena);
## PBZ-107: faint as a `preview`.
func show_zone(_index: int, _on: bool, _tint: Color, _preview := false) -> void:
	pass


## PBZ-109: the map's loot (LootKit; GeneratedArena): none on other maps.
func loot_record() -> Dictionary:
	return LootKit.none()


## PBZ-109: shows loot item `index` of loot_record() while `on` (GeneratedArena).
func show_loot(_index: int, _on: bool) -> void:
	pass


## PBZ-136: how strongly spawn `index`'s refill pad glows (0 = its resting look, 1 = full), while its
## player stands in the zone (MovementEffects). Worlds without pads ignore it.
func set_refill_glow(_index: int, _strength: float) -> void:
	pass


## PBZ-035: whether spawn `index` has a gas refill zone.
func has_refill_zone(index: int) -> bool:
	return _refill_boxes.has(_spawn_key(index))


## PBZ-035: `point` (global) inside the refill zone of spawn `index`, grown by `margin` metres on
## every side (the host's tolerance for positions it sees late).
func in_refill_zone(index: int, point: Vector3, margin: float = 0.0) -> bool:
	var box: Variant = _refill_boxes.get(_spawn_key(index))
	if box == null or not point.is_finite():
		return false
	var local: Vector3 = ((box as Array)[0] as Transform3D).affine_inverse() * point
	var half: Vector3 = (box as Array)[1]
	return absf(local.x) <= half.x + margin and absf(local.y) <= half.y + margin and absf(local.z) <= half.z + margin


## PBZ-035: the point of a player that touches a refill zone (just above the feet).
static func refill_point(player: Node3D) -> Vector3:
	return player.global_position + Vector3.UP * 0.1


func _spawn_key(index: int) -> int:
	return posmod(index, spawn_points.size()) if not spawn_points.is_empty() else index


func _collect_refill_zones() -> void:
	_refill_boxes.clear()
	for node in find_children("*", "Area3D", true, false):
		if not node.is_in_group(&"refill_zone") or not node.has_meta(&"spawn_slot"):
			continue
		for child in node.get_children():
			if child is CollisionShape3D and (child as CollisionShape3D).shape is BoxShape3D:
				var shape := child as CollisionShape3D
				_refill_boxes[int(node.get_meta(&"spawn_slot"))] = [shape.global_transform, (shape.shape as BoxShape3D).size * 0.5]
				break


func is_out_of_bounds(pos: Vector3) -> bool:
	return not playable_bounds.has_point(pos)


## PBZ-099 (GAME.md §4.4 and §9.2): the lethal hazard record (HazardKit) whose volume holds the
## player position `pos` (its feet), or an empty dictionary. A hand-made map has none; a generated
## arena answers from its hazard records (GeneratedArena).
func lethal_hazard(_pos: Vector3) -> Dictionary:
	return {}


## PBZ-100 (PROCEDURAL_GENERATION.md §7): the portals of this world (PortalNetwork), or null: a
## hand-made map has none; a generated arena answers with its network (GeneratedArena).
func portal_network() -> PortalNetwork:
	return null


## PBZ-025: the zone of a player position (see Zone).
func classify(pos: Vector3) -> Zone:
	if not pos.is_finite() or absf(pos.x) > TECHNICAL_LIMIT or absf(pos.y) > TECHNICAL_LIMIT or absf(pos.z) > TECHNICAL_LIMIT:
		return Zone.INVALID
	var lo := playable_bounds.position
	var hi := playable_bounds.end
	if pos.y < lo.y or pos.x < lo.x or pos.x > hi.x or pos.z < lo.z or pos.z > hi.z:
		return Zone.VOID
	return Zone.INSIDE


func _spawn_free(point: Vector3, except_user: String) -> bool:
	for player: PlayerCharacter in WorldSync.players.values():
		if player.user_id != except_user and player.global_position.distance_to(point) < spawn_clearance:
			return false
	return true


## Spawns missing roster players and removes players no longer in the roster.
func _sync_players() -> void:
	if not is_inside_tree():
		return
	for entry: Dictionary in Session.roster.values():
		if not WorldSync.players.has(entry.user_id):
			_spawn_player(entry)
	for user_id: String in WorldSync.players.keys():
		if not Session.roster.has(user_id):
			var player: PlayerCharacter = WorldSync.players[user_id]
			WorldSync.unregister_player(user_id)
			player.queue_free()
			AppLog.info("world", "Removed the character of a player who left.")


func _spawn_player(entry: Dictionary) -> void:
	var player := player_scene.instantiate() as PlayerCharacter
	var is_local: bool = entry.user_id == Session.local_user_id()
	player.setup(entry.user_id, is_local, player_config)
	player.display_order = int(entry.order)
	player.name = "Player_%d" % int(entry.order)
	var at := spawn_transform(assigned_spawn(entry.user_id))
	var yaw := at.basis.get_euler().y
	player.transform = players_root.global_transform.affine_inverse() * Transform3D(Basis(Vector3.UP, yaw), at.origin)
	players_root.add_child(player)
	player.refresh_movement_stats(player.stats.levels, gravity_multiplier_value())
	WorldSync.register_player(player)
