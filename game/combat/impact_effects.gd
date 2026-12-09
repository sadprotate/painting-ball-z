class_name ImpactEffects
extends Node3D
## PBZ-148 (GAME.md §13.1, §14, §15, ART_DIRECTION.md §9, §10, UI-05, UI-09; presentation.md "Impact,
## elimination and loot effects", audio.md "Impact and feedback sounds"): the world's effects and
## sounds for paintball impacts, eliminations, ring-outs, objective removals and loot pickups, on
## every peer. One per match world ("ImpactEffects", MatchWorld._ready), freed with it. Every input
## is an event the peer already receives, so nothing is sent, replicated or recovered:
##   - a ball bursting on the scenery (Projectiles: the drawn ball landing, or the host's world result
##     ending it first): paint droplets springing off the surface in the shooter's colour and a wet
##     splat;
##   - a ball bursting on a character (Projectiles: every peer gets every hit): paint spraying off the
##     body, a thicker splat with a thud; an enemy headshot adds gold stars and a hollow mask 'bonk';
##   - an elimination (Combat.eliminated): the stickman's pop (MovementEffects.elimination draws it on
##     the other peers) with its sound; a void ring-out a bright star flash where the player fell; lava
##     steam and embers with a sizzle. The victim's own peer hears its stinger instead (a sagging
##     'wah-wah', or a long falling whistle for the void);
##   - an objective removal (CombatFeedback: the remover's own feedback): a cyan ring of sparks around
##     the removed enemy's feet and a rising 'shwing', on the remover's peer;
##   - a loot pickup (LootPickups.collected, every peer): gold glints tossed up from the item and its
##     sound (coins, a chest or locker, the treasure).
## Rapid impacts reuse pooled one-shot emitters (SPLASH_POOL, HIT_POOL, STAR_POOL, sized by the Effects
## graphics setting) and their sounds are spaced (SPLAT_SOUND_GAP_MSEC, HIT_SOUND_GAP_MSEC), so eight
## markers at full rate stay bounded; rarer events use MovementEffects.burst (its MAX_BURSTS budget).

const SPLAT := &"paint_splat"
const HIT := &"paint_hit"
const HEADSHOT := &"paint_headshot"
const POP := &"elim_pop"
const RINGOUT := &"ringout_star"
const LAVA := &"lava_sizzle"
const REMOVAL := &"removal_burst"
const DEATH_SELF := &"death_self"
const RINGOUT_SELF := &"ringout_self"
## Loot kind (LootKit.KINDS) -> [sound, volume dB, glint strength 0..1].
const LOOT := {
	loose = [&"loot_coins", -3.0, 0.6],
	chest = [&"loot_chest", -2.0, 0.8],
	locker = [&"loot_chest", -2.0, 0.8],
	stash = [&"loot_coins", -4.0, 0.6],
	treasure = [&"loot_treasure", 0.0, 1.0],
}
## Shortest gap (ms) between two scenery splat sounds, and between two character hit sounds, on this
## peer: at most about 33 and 50 a second (the 24-voice pool takes the rest of the mix).
const SPLAT_SOUND_GAP_MSEC := 30
const HIT_SOUND_GAP_MSEC := 20
## Pooled emitters per kind (reused in turn) and their particles at full Effects budget.
const SPLASH_POOL := 10
const HIT_POOL := 8
const STAR_POOL := 6
const POOLS := {
	splash = {size = SPLASH_POOL, amount = 8, life = 0.45},
	hit_spray = {size = HIT_POOL, amount = 14, life = 0.55},
	head_star = {size = STAR_POOL, amount = 8, life = 0.6},
}
const STAR_COLOR := Color(1.0, 0.84, 0.25)
const RINGOUT_COLOR := Color(1.0, 0.62, 0.25)
const STEAM_COLOR := Color(0.95, 0.95, 0.93, 0.7)
const EMBER_COLOR := Color(1.0, 0.45, 0.1)
const LOOT_GOLD := Color(1.0, 0.82, 0.3)
## Kept in `played` and `effects` (diagnostics, tests).
const KEEP := 24

## The last sounds: {id, position (null for the 2D stingers), volume_db, profile}.
var played: Array[Dictionary] = []
## The last effects: {kind, position}.
var effects: Array[Dictionary] = []
var stats := {splashes = 0, hits = 0, headshots = 0, sounds_spaced = 0, eliminations = 0, removals = 0, loot = 0}
## Optional loot items (tests): func() -> Array; default the parent match world's loot record.
var loot_source: Callable
var _pools := {}  # kind -> {emitters: Array[GPUParticles3D], next: int}
var _splat_msec := -100000
var _hit_msec := -100000


func _ready() -> void:
	var share := float(GraphicsSettings.effects().get("particles", 1.0))
	for kind: String in POOLS:
		var spec: Dictionary = POOLS[kind]
		var amount := roundi(float(spec.amount) * share)
		if amount < 1:
			continue
		var emitters: Array[GPUParticles3D] = []
		for i in int(spec.size):
			var emitter := MovementEffects.pooled_emitter(kind, amount, float(spec.life))
			emitter.name = "%s%d" % [kind.to_pascal_case(), i]
			add_child(emitter)
			emitters.append(emitter)
		_pools[kind] = {emitters = emitters, next = 0}
	Combat.eliminated.connect(_on_eliminated)
	LootPickups.collected.connect(_on_collected)
	CombatFeedback.feedback.connect(_on_feedback)


## The impact effects of the current match world (null without one).
static func current() -> ImpactEffects:
	var world := WorldSync.world
	return world.impact_effects if world != null and is_instance_valid(world.impact_effects) else null


## A ball burst on the scenery at `point` (surface `normal`) in `color`.
func splash(point: Vector3, normal: Vector3, color: Color) -> void:
	if not point.is_finite():
		return
	stats.splashes += 1
	_fire(&"splash", Transform3D(up_basis(normal), point + normal.normalized() * 0.02), color)
	var now := Time.get_ticks_msec()
	if now - _splat_msec < SPLAT_SOUND_GAP_MSEC:
		stats.sounds_spaced += 1
		return
	_splat_msec = now
	_play(SPLAT, point, -8.0, &"footstep")


## A ball burst on `target` at `point` in `color`; `head` a headshot, `enemy` from an opponent (only
## an enemy headshot gets the gold stars and the mask's bonk: it is the one that counts).
func character_hit(target: PlayerCharacter, point: Vector3, color: Color, head: bool, enemy: bool) -> void:
	if target == null or not point.is_finite():
		return
	stats.hits += 1
	var centre := target.head.global_position if head and target.head != null else target.global_position + Vector3.UP
	var away := point - centre
	_fire(&"hit_spray", Transform3D(up_basis(away if away.length() > 0.01 else Vector3.UP), point), color)
	var starred := head and enemy
	if starred:
		stats.headshots += 1
		_fire(&"head_star", Transform3D(Basis.IDENTITY, point), STAR_COLOR)
	var now := Time.get_ticks_msec()
	if now - _hit_msec < HIT_SOUND_GAP_MSEC and not starred:
		stats.sounds_spaced += 1
		return
	_hit_msec = now
	_play(HEADSHOT if starred else HIT, point, -2.0 if starred else -4.0, &"effect")


## A basis whose +Y is `up` (normalized; world up when degenerate).
static func up_basis(up: Vector3) -> Basis:
	var y := up.normalized() if up.length() > 0.0001 else Vector3.UP
	var x := y.cross(Vector3.FORWARD if absf(y.z) < 0.9 else Vector3.RIGHT).normalized()
	return Basis(x, y, x.cross(y))


func _on_eliminated(victim: String, _attacker: String, cause: StringName, _event: int) -> void:
	stats.eliminations += 1
	if victim == Session.local_user_id():
		# The victim's own peer: its stinger (its view moves to its spawn; the world effect is for others).
		_play(RINGOUT_SELF if cause == &"void" else DEATH_SELF, null, 0.0, &"")
		return
	var body := WorldSync.players.get(victim) as PlayerCharacter
	if body == null or not is_instance_valid(body):
		return
	var at := body.death_position()
	match cause:
		&"void":
			_burst(&"star", at + Vector3.UP, RINGOUT_COLOR, 1.0)
			_play(RINGOUT, at + Vector3.UP, 0.0, &"effect")
		&"lava":
			_burst(&"steam", at + Vector3.UP * 0.3, STEAM_COLOR, 1.0)
			_burst(&"ember", at + Vector3.UP * 0.3, EMBER_COLOR, 1.0)
			_play(LAVA, at + Vector3.UP * 0.3, 0.0, &"effect")
			_play(POP, at + Vector3.UP, -6.0, &"effect")
		_:
			_play(POP, at + Vector3.UP, 0.0, &"effect")


func _on_feedback(entry: Dictionary) -> void:
	if int(entry.get("type", 0)) != FeedbackCodec.Type.REMOVAL:
		return
	var body := WorldSync.players.get(str(entry.get("other", ""))) as PlayerCharacter
	if body == null or not is_instance_valid(body) or not body.is_inside_tree():
		return
	stats.removals += 1
	_burst(&"ring", body.global_position + Vector3.UP * 0.15, UIPalette.HIT_REMOVAL, 1.0)
	_play(REMOVAL, body.global_position + Vector3.UP, -2.0, &"effect")


func _on_collected(arena: int, index: int, _user: String, _value: int) -> void:
	if arena != MatchArena.serial:
		return
	var world := get_parent() as MatchWorld
	var items: Array = loot_source.call() if loot_source.is_valid() else (world.loot_record().get("items", []) if world != null else [])
	if index < 0 or index >= items.size():
		return
	var item: Dictionary = items[index]
	var spec: Array = LOOT.get(str(item.get("kind", "")), LOOT.loose)
	var at: Vector3 = (item.get("point", Vector3.ZERO) as Vector3) + Vector3.UP * 0.5
	stats.loot += 1
	_burst(&"coins", at, LOOT_GOLD, float(spec[2]))
	_play(spec[0], at, float(spec[1]), &"effect")


func _fire(kind: StringName, xform: Transform3D, color: Color) -> void:
	var pool: Dictionary = _pools.get(String(kind), {})
	_note_effect(kind, xform.origin)
	if pool.is_empty() or not is_inside_tree():
		return
	var emitters: Array = pool.emitters
	var emitter := emitters[int(pool.next)] as GPUParticles3D
	pool.next = (int(pool.next) + 1) % emitters.size()
	emitter.global_transform = xform
	(emitter.process_material as ParticleProcessMaterial).color = color
	emitter.restart()


func _burst(kind: StringName, at: Vector3, color: Color, strength: float) -> void:
	_note_effect(kind, at)
	MovementEffects.burst(get_parent() if get_parent() != null else self, at, kind, color, strength)


func _note_effect(kind: StringName, at: Vector3) -> void:
	effects.append({kind = kind, position = at})
	if effects.size() > KEEP:
		effects.pop_front()


## `position` null: a 2D sound on the Effects bus (the victim's own stinger).
func _play(id: StringName, position: Variant, volume_db: float, profile: StringName) -> void:
	played.append({id = id, position = position, volume_db = volume_db, profile = profile})
	if played.size() > KEEP:
		played.pop_front()
	if position is Vector3:
		Audio.play_at(id, position, volume_db, 1.0, profile)
	else:
		Audio.play(id, "Effects")
