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


func is_out_of_bounds(pos: Vector3) -> bool:
	return not playable_bounds.has_point(pos)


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
