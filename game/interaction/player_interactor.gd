class_name PlayerInteractor
extends RefCounted
## Local player's interaction (docs/features/interactions.md). Every physics frame it casts a ray
## from the eye along the aim, up to PlayerConfig.interact_distance, finds the interactable under
## the crosshair, publishes its prompt for the HUD and turns presses into requests:
##   interact (E): interactable.interact_locally(player) if it handles itself (signs), otherwise
##                 WorldSync.request_interact() — the host validates distance, line of sight and
##                 the object's own rules, then changes state for everyone;
##   throw (LMB) / drop (G): release the held prop (WorldSync.request_release()).
##
## Interactable contract (duck-typed, group "interactable"): interaction_prompt(player) -> String
## ("" = not usable now), host_interact(player) (host only, after validation), optional
## interact_locally(player) -> bool and interaction_bounds() -> AABB (global).

const RAY_MASK := 1 | 4 | 8  # world, prop, interactable

var player: PlayerCharacter
var target: Node = null
var target_point := Vector3.ZERO


func _init(p_player: PlayerCharacter) -> void:
	player = p_player


func update() -> void:
	var held := held_prop()
	var from := player.aim_transform().origin
	var to := from + player.aim_forward() * player.config.interact_distance
	var exclude: Array[RID] = [player.get_rid()]
	if held:
		exclude.append(held.get_rid())
	var query := PhysicsRayQueryParameters3D.create(from, to, RAY_MASK, exclude)
	query.collide_with_areas = false
	var hit := player.get_world_3d().direct_space_state.intersect_ray(query)
	target = null
	var prompt := ""
	if not hit.is_empty():
		var node := find_interactable(hit.collider)
		if node:
			prompt = node.interaction_prompt(player)
			if prompt != "":
				target = node
				target_point = hit.position
	player.interaction_prompt = prompt
	var input := player.input
	if input.consume("interact") and target:
		if not (target.has_method("interact_locally") and target.interact_locally(player)):
			player.start_action(&"reach", target_point)
			WorldSync.request_interact(target, target_point)
	if held:
		if input.consume("throw"):
			player.start_action(&"throw")
			WorldSync.request_release(held, true)
		elif input.consume("drop"):
			player.start_action(&"drop")
			WorldSync.request_release(held, false)
	else:
		input.consume("throw")
		input.consume("drop")


func held_prop() -> NetProp:
	return WorldSync.held_by(player.user_id)


## The interactable a collider belongs to (the collider or its nearest ancestor in the group).
static func find_interactable(collider: Object) -> Node:
	var node := collider as Node
	while node != null and not node.is_in_group(&"interactable"):
		if node is MatchWorld:
			return null
		node = node.get_parent()
	return node
