class_name PlayerInteractor
extends RefCounted
## Local player's interaction (docs/features/interactions.md). Every physics frame it finds the
## interactable under the crosshair (pick()), publishes its prompt for the HUD and turns presses
## into requests:
##   interact (E): interactable.interact_locally(player) if it handles itself (signs), otherwise
##                 WorldSync.request_interact() — the host validates distance, line of sight and
##                 the object's own rules, then changes state for everyone;
##   throw / drop: release the held prop (WorldSync.request_release()); test fixtures only since
##                 PBZ-010 (scripted PlayerInput.press(), no binding: LMB fires in Painting Ball Z).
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
	var picked := pick(player, player.crosshair_transform(), held)
	target = null
	var prompt := ""
	if not picked.is_empty():
		var node: Node = picked.node
		prompt = node.interaction_prompt(player)
		if prompt != "":
			target = node
			target_point = picked.point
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


## The interactable under the crosshair: {node, point} or {} (playtest R01, reusable for every
## interactable, no per-object offsets). The ray follows the crosshair (view: the camera transform,
## whose -Z is the screen centre) instead of the eye: the first-person camera sits above and in
## front of the eye and bobs, the third-person camera is behind the shoulder, so an eye ray parallel
## to the view hit below the crosshair (first person: aiming ~5 cm high was needed) or somewhere
## else entirely (third person). The ray starts where it passes closest to the eye, so nothing
## between a third-person camera and the player can be picked, and is only as long as points stay
## within interact_distance of the eye. The hit must also be visible from the eye: the same rules
## the host checks (WorldSync.check_reach: eye distance, line of sight eye -> point).
static func pick(p: PlayerCharacter, view: Transform3D, held: NetProp = null) -> Dictionary:
	var eye := p.aim_transform().origin
	var reach := p.config.interact_distance
	var dir := -view.basis.z.normalized()
	var start := view.origin + dir * maxf(0.0, dir.dot(eye - view.origin))
	var off_axis := eye.distance_to(start)
	if off_axis >= reach:
		return {}
	var exclude: Array[RID] = [p.get_rid()]
	if held:
		exclude.append(held.get_rid())
	var space := p.get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(start, start + dir * sqrt(reach * reach - off_axis * off_axis), RAY_MASK, exclude)
	var hit := space.intersect_ray(query)
	if hit.is_empty():
		return {}
	var node := find_interactable(hit.collider)
	if node == null:
		return {}
	var sight := PhysicsRayQueryParameters3D.create(eye, hit.position, RAY_MASK, exclude)
	var blocker := space.intersect_ray(sight)
	if not blocker.is_empty() and find_interactable(blocker.collider) != node \
			and (blocker.position as Vector3).distance_to(hit.position) > 0.01:
		return {}  # visible to the camera but not reachable from the eye (corner, wall, door)
	return {node = node, point = hit.position}


## The interactable a collider belongs to (the collider or its nearest ancestor in the group).
static func find_interactable(collider: Object) -> Node:
	var node := collider as Node
	while node != null and not node.is_in_group(&"interactable"):
		if node is MatchWorld:
			return null
		node = node.get_parent()
	return node
