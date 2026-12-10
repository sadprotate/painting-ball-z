class_name RespawnCamera
extends Camera3D
## PBZ-139 (GAME.md §11, SES-04): the owner's view during its respawn countdown. It shows the
## player's fixed spawn from the spawn's respawn view (MatchWorld.respawn_view: behind and above the
## spawn; a generated arena's validated line of sight, PBZ-085), looking at the player's own
## character blinking there (Respawns), easing a little closer (DOLLY) as the countdown runs, and
## glides into the player's own eyes over the last GLIDE_MS, so control returns in first person
## without a cut. Not a killcam and no third-person play: the player holds still meanwhile. It shows
## the world-view character (head included), never the first-person view model
## (PlayerCamera.VIEW_MODEL_LAYER). Presentation only: driven by the match HUD, nothing networked.

## The last milliseconds of the countdown, gliding into the player's eyes.
const GLIDE_MS := 350.0
## Share of the way to the character covered over the countdown.
const DOLLY := 0.18
const VIEW_FOV := 60.0


func _init() -> void:
	name = "RespawnView"
	fov = VIEW_FOV
	cull_mask = (cull_mask & ~PlayerCamera.VIEW_MODEL_LAYER) | PlayerCamera.SELF_LAYER


## The point the view looks at: the character's chest above spawn `index` of `world`.
static func target_of(world: MatchWorld, index: int) -> Vector3:
	return world.spawn_transform(index).origin + Vector3.UP * (GenSpawnStage.VIEW_TARGET - GenSpawnStage.LIFT)


## The camera at `left_ms` of a `total_ms` countdown: the respawn `view` moving toward `target`,
## gliding into `eye` (the player's camera; null for none) at the end.
static func pose(view: Transform3D, target: Vector3, eye: Variant, left_ms: float, total_ms: float) -> Transform3D:
	var run := clampf(1.0 - left_ms / maxf(1.0, total_ms), 0.0, 1.0)
	var eased := run * run * (3.0 - 2.0 * run)
	var shot := Transform3D(view.basis, view.origin.lerp(target, DOLLY * eased))
	if not eye is Transform3D or left_ms >= GLIDE_MS:
		return shot
	var w := glide_weight(left_ms)
	var end: Transform3D = eye
	return Transform3D(shot.basis.orthonormalized().slerp(end.basis.orthonormalized(), w), shot.origin.lerp(end.origin, w))


## 0 before the glide, 1 when the countdown ends (smooth).
static func glide_weight(left_ms: float) -> float:
	var x := clampf(1.0 - left_ms / GLIDE_MS, 0.0, 1.0)
	return x * x * (3.0 - 2.0 * x)


func place(view: Transform3D, target: Vector3, eye: Variant, eye_fov: float, left_ms: float, total_ms: float) -> void:
	global_transform = pose(view, target, eye, left_ms, total_ms)
	fov = lerpf(VIEW_FOV, eye_fov, glide_weight(left_ms) if eye is Transform3D else 0.0)
