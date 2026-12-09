class_name MarkerSounds
extends Node
## PBZ-146 (GAME.md §7, §7.1, §7.2, §15; UI-08, UI-09; audio.md "Marker sounds"): the marker sounds
## of one character, made by tools/audio/make_sfx.py (group "marker"). Every peer plays them for
## every character it shows, from the same presentation events as the marker's kick and vapour, so
## there are no sound messages and nothing plays twice:
##   - a shot (PlayerCharacter.shot_drawn: the owner's predicted shot, another player's accepted
##     one): a CO2 pop with a vapour hiss or a tighter compressed-air tack, three variations each,
##     at the muzzle; each marker tier a little higher; one's own a few dB under others' so a burst
##     next to the ear stays comfortable;
##   - an empty marker (dry_fired, the owner only: the trigger fired with nothing to shoot): a dry
##     bolt click without paint, a sputtering valve without gas; at most every DRY_REPEAT_MSEC
##     while the trigger stays held;
##   - a reload (reload_shown: the owner's own, another player's replicated pod action): the pod
##     pops and paintballs pour into the hopper; when the drawn reload completes, the lid snaps
##     (not when a death or respawn cuts it short);
##   - the gas refill at the spawn (Markers.local_gas_refill, the owner only): a pressurized hiss
##     and a two-note chime.
## Presentation only: no gameplay state, nothing replicated or recovered.

const FIRE_CO2 := &"marker_fire_co2"
const FIRE_AIR := &"marker_fire_air"
const DRY := &"marker_dry"
const GAS_OUT := &"marker_gas_out"
const RELOAD_POUR := &"marker_reload_pour"
const RELOAD_DONE := &"marker_reload_done"
const GAS_REFILL := &"marker_gas_refill"
## Volumes (dB, before distance): one's own marker sits under others' (it is next to the ear).
const OWN_FIRE_DB := -5.0
const FIRE_DB := 0.0
const DRY_DB := -6.0
const RELOAD_DB := -5.0
const REFILL_DB := -3.0
## Each marker tier sounds this much higher (pitch scale per tier); the library's randomizer adds
## its own small variation of pitch and volume to the three takes.
const TIER_PITCH := 0.025
## Dry-fire sounds at most this often while the trigger stays held (ms).
const DRY_REPEAT_MSEC := 280
## A drawn reload this far along that ends has completed: the lid snaps.
const DONE_AT := 0.8

var player: PlayerCharacter
## The last sound played: {id, position, volume_db, pitch, profile} (diagnostics and tests).
var last := {}
var _dry_at := -100000
var _reload_seen := -1.0


func _ready() -> void:
	player.shot_drawn.connect(_on_shot)
	player.dry_fired.connect(_on_dry)
	player.reload_shown.connect(_on_reload)
	if player.is_local:
		Markers.local_gas_refill.connect(_on_gas_refill)


func _process(_delta: float) -> void:
	poll_reload()


## The shot sound of a loadout: its propellant's id and the pitch of its marker tier (before the
## randomizer's variation).
static func fire_sound(loadout: Loadout) -> Array:
	if loadout == null:
		return [FIRE_CO2, 1.0]
	return [FIRE_AIR if loadout.compressed_air else FIRE_CO2, 1.0 + TIER_PITCH * loadout.marker_tier]


## Where the marker's sounds come from: another character's muzzle (its held marker), else its head;
## one's own at the head (the listener: centred, as one hears one's own marker, and independent of
## where the first-person view model is drawn).
func muzzle() -> Vector3:
	if player.is_local:
		return player.head.global_position
	var at: Variant = player.rig.muzzle_position() if player.rig != null else null
	return at as Vector3 if at is Vector3 else player.head.global_position


func _on_shot() -> void:
	var sound := fire_sound(player.loadout)
	_play(sound[0], muzzle(), OWN_FIRE_DB if player.is_local else FIRE_DB, float(sound[1]))


func _on_dry(lack: int) -> void:
	var now := Time.get_ticks_msec()
	if lack == MarkerAmmo.Lack.NONE or now - _dry_at < DRY_REPEAT_MSEC:
		return
	_dry_at = now
	_play(GAS_OUT if lack == MarkerAmmo.Lack.GAS else DRY, muzzle(), DRY_DB, 1.0, &"quiet")


func _on_reload(_duration_sec: float) -> void:
	_reload_seen = 0.0
	_play(RELOAD_POUR, player.head.global_position, RELOAD_DB, 1.0, &"quiet")


func _on_gas_refill(_seq: int) -> void:
	_play(GAS_REFILL, player.head.global_position, REFILL_DB, 1.0, &"quiet")


## The lid snaps when a drawn reload completes: its progress ends after DONE_AT while the
## character is in play (a death or respawn cutting it short stays silent).
func poll_reload() -> void:
	var progress := player.reload_progress()
	if progress >= 0.0:
		_reload_seen = maxf(_reload_seen, progress)
		return
	if _reload_seen >= DONE_AT and not player.respawning and player.visible:
		_play(RELOAD_DONE, player.head.global_position, RELOAD_DB, 1.0, &"quiet")
	_reload_seen = -1.0


func _play(id: StringName, position: Vector3, volume_db: float, pitch: float, profile: StringName = &"effect") -> void:
	last = {id = id, position = position, volume_db = volume_db, pitch = pitch, profile = profile}
	Audio.play_at(id, position, volume_db, pitch, profile)
