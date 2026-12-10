class_name AutoDriver
extends Node
## Test fixture (PBZ-013, TESTING.md DEV-04): drives the LOCAL character of one real game instance
## (its own profile and identity, a real session client or host) through the ordinary scripted
## PlayerInput path, headless, so multi-client tests have moving players. It is not a bot: it never
## joins a lobby by itself, owns no character, makes no decisions from game state and does not
## exist in exported builds (tests/ is excluded by the export preset). docs/features/testing_diagnostics.md
## "Automated clients and targets".
##
## Patterns are pure functions of (pattern, seed, physics tick): two runs with the same seed issue
## exactly the same commands (command_at), so failures reproduce.

const PATTERNS: PackedStringArray = ["idle", "square", "strafe", "circle", "jumps", "random"]
const TICKS_PER_SECOND := 60  # pattern timing in ticks of the default physics rate

## Tests only: true behaves like a release build (no developer configuration).
static var force_release := false

var pattern := "idle"
var seed_value := 0
var tick := 0
## Horizontal distance the character covered while driven (metres), for test checks.
var distance := 0.0
var _player: PlayerCharacter
var _last := Vector3.ZERO


static func allowed() -> bool:
	return Product.developer_mode() and not force_release


## Drives `player` (a local character) with `pattern`; null (and a warning) when automation is not
## allowed, the pattern is unknown or the character is not local.
static func attach(player: PlayerCharacter, pattern_name: String, seed: int = 0) -> AutoDriver:
	if not allowed():
		AppLog.warn("test", "Automated driving needs the developer configuration; refused.")
		return null
	if player == null or not player.is_local or not PATTERNS.has(pattern_name):
		AppLog.warn("test", "Automated driving refused (pattern '%s', local %s)." % [pattern_name, player != null and player.is_local])
		return null
	var driver := AutoDriver.new()
	driver.name = "AutoDriver"
	driver.pattern = pattern_name
	driver.seed_value = seed
	driver._player = player
	player.input.scripted = true
	player.input.move = Vector2.ZERO
	player.add_child(driver)
	AppLog.info("test", "TEST FIXTURE: automated driving '%s' (seed %d) of the local character." % [pattern_name, seed])
	return driver


## The command for one physics tick: {move: Vector2 (length <= 1), jump: bool, crouch: bool,
## look: Vector2 (pixels of mouse motion)}. Pure: depends only on the arguments.
static func command_at(pattern_name: String, seed: int, at_tick: int) -> Dictionary:
	var c := {move = Vector2.ZERO, jump = false, crouch = false, look = Vector2.ZERO}
	var t := at_tick
	match pattern_name:
		"square":  # 1.5 s per side: forward, right, back, left
			var side := (t / 90) % 4
			c.move = [Vector2(0, 1), Vector2(1, 0), Vector2(0, -1), Vector2(-1, 0)][side]
		"strafe":  # 1 s left, 1 s right, facing forward
			c.move = Vector2(-1, 0) if (t / 60) % 2 == 0 else Vector2(1, 0)
		"circle":  # forward while turning steadily
			c.move = Vector2(0, 1)
			c.look = Vector2(3.0, 0.0)
		"jumps":  # forward with a jump every 0.8 s
			c.move = Vector2(0, 1)
			c.jump = t % 48 == 0
		"random":  # a new seeded direction every 0.5-1.5 s, occasional jumps and crouches
			var segment := _segment_of(seed, t)
			var h := _hash(seed, segment.index)
			if h % 7 != 0:  # one segment in seven stands still
				var angle := float(h % 3600) / 3600.0 * TAU
				var length := 0.5 + float((h / 3600) % 100) / 200.0
				c.move = Vector2(sin(angle), cos(angle)) * length
			c.jump = t == segment.start and h % 5 == 0
			c.crouch = h % 11 == 0
			c.look = Vector2(float(int(h / 7) % 9) - 4.0, 0.0)
	var m: Vector2 = c.move
	if m.length() > 1.0:
		c.move = m.normalized()
	return c


## Segments of the random pattern: lengths of 30..89 ticks derived from the seed (pure).
static func _segment_of(seed: int, at_tick: int) -> Dictionary:
	var start := 0
	var index := 0
	while true:
		var length := 30 + _hash(seed, index + 1000003) % 60
		if at_tick < start + length:
			return {index = index, start = start}
		start += length
		index += 1
	return {}


## Deterministic non-negative 31-bit hash of two integers (same on every PC and run).
static func _hash(a: int, b: int) -> int:
	var x := (a * 73856093) ^ (b * 19349663) ^ 0x5bd1e995
	x = (x ^ (x >> 13)) * 0x5bd1e995
	x = x ^ (x >> 15)
	return x & 0x7fffffff


func _ready() -> void:
	_last = _player.global_position if _player != null else Vector3.ZERO


func _physics_process(_delta: float) -> void:
	if _player == null or not is_instance_valid(_player):
		queue_free()
		return
	var c := command_at(pattern, seed_value, tick)
	_player.input.move = c.move
	_player.input.crouch = c.crouch
	_player.input.look_delta += c.look
	if c.jump:
		_player.input.press("jump")
	var now := _player.global_position
	distance += Vector2(now.x - _last.x, now.z - _last.z).length()
	_last = now
	tick += 1


## Stops driving: the character stands still (input stays scripted, so real devices stay ignored).
func stop() -> void:
	if _player != null and is_instance_valid(_player):
		_player.input.move = Vector2.ZERO
		_player.input.crouch = false
	queue_free()
