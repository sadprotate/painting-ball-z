extends Node
## LootPickups (autoload, PBZ-109; GAME.md §10, §11, PROCEDURAL_GENERATION.md §11, BALANCE.md §10.1,
## GEN-11, ECO-02; objectives.md "Loot"): walking over a generated loot item (LootKit, the arena's
## `loot`) collects it; no interaction button.
##
## Host, every physics frame of live combat (MatchPhases combat, not paused by a recovery freeze;
## no loot in the endless arena, BALANCE.md §10.1) in the current arena, once Economy's claims
## belong to it: each uncollected item goes to the first player, by stable id, whose feet are in
## its pickup volume (LootKit.contains) and who may collect: a connected roster player in play,
## alive (a protected player may collect, GAME.md §11). The claim is Economy.host_claim_loot: the
## claim and the money (the item's own value, divided with the collector's team when shared income
## is on) apply together and once; simultaneous contact, a repeated frame or a new host replaying it
## is refused there (the claims bitset in the economy section: replicated, recovered with the
## wallets). Every peer: an item shows until its claim bit is set (Economy.is_claimed); in the
## endless arena no item shows (its terrain and seed stay). The collector hears of its pickup by a
## reliable message (`collected`: the HUD's notice); the claim itself never depends on it.

## Every peer: `user` collected loot item `index` (worth `value`) in arena `arena` (the host
## directly, clients from _rpc_collected).
signal collected(arena: int, index: int, user: String, value: int)

var stats := {claims = 0, refused = 0, announced = 0, received = 0, bad = 0}
var _shown: Array = []  # every peer: [world, claims bitset, endless] last shown


func _physics_process(_delta: float) -> void:
	if not (Session.is_host and Session.is_in_session()) or not can_collect():
		return
	var world := WorldSync.world
	if world == null or not MatchArena.world_current() or Economy.loot_arena != MatchArena.serial:
		return
	var items: Array = world.loot_record().get("items", [])
	if items.is_empty():
		return
	var users := WorldSync.players.keys()
	users.sort()
	for i in mini(items.size(), Economy.MAX_LOOT):
		if Economy.is_claimed(i):
			continue
		var item: Dictionary = items[i]
		for user: String in users:
			var body := WorldSync.players[user] as PlayerCharacter
			if not eligible(user, body) or not LootKit.contains(item, body.global_position):
				continue
			if Economy.host_claim_loot(user, MatchArena.serial, i, int(item["value"])):
				stats.claims += 1
				_announce(i, user, int(item["value"]))
			else:
				stats.refused += 1
			break


## Host: whether loot can be collected now: live combat, not the endless arena, not paused.
static func can_collect() -> bool:
	return (MatchPhases.phase() == PhaseMachine.Phase.COMBAT and MatchPhases.machine.is_live() and not MatchPhases.machine.is_paused()
		and not MatchPhases.machine.endless)


## Host: whether `user` (body `body`) may collect: connected roster player in play, alive.
static func eligible(user: String, body: PlayerCharacter) -> bool:
	if body == null or not is_instance_valid(body) or not body.is_inside_tree():
		return false
	if Session.is_in_session() and (not Session.roster.has(user) or Session.is_away(user)):
		return false
	return MatchArena.in_play(user) and Respawns.alive(user)


func _announce(index: int, user: String, value: int) -> void:
	var arena := MatchArena.serial
	for peer in multiplayer.get_peers():
		stats.announced += 1
		WorldSync.send_gameplay(func() -> void: _rpc_collected.rpc_id(peer, arena, index, user, value), true)
	collected.emit(arena, index, user, value)


@rpc("authority", "call_remote", "reliable")
func _rpc_collected(arena: int, index: int, user: String, value: int) -> void:
	if Session.is_host:
		return
	if arena <= 0 or index < 0 or index >= Economy.MAX_LOOT or not Wire.is_user_id(user) or value < 0 or value > LootKit.MAX_VALUE:
		stats.bad += 1
		return
	stats.received += 1
	collected.emit(arena, index, user, value)


## Every peer: shows the current arena's uncollected items (none in the endless arena).
func _process(_delta: float) -> void:
	var world := WorldSync.world
	if world == null or not Session.is_in_session():
		_shown = []
		return
	var items: Array = world.loot_record().get("items", [])
	if items.is_empty():
		return
	var current := Economy.loot_arena == MatchArena.serial
	var claims := Economy.claimed if current else PackedByteArray()
	var endless := MatchPhases.machine.endless
	if not _shown.is_empty() and _shown[0] == world and _shown[1] == claims and _shown[2] == endless:
		return
	_shown = [world, claims.duplicate(), endless]
	for i in items.size():
		world.show_loot(i, not endless and not (current and Economy.is_claimed(i)))


## "3/8 collected (95 of 150) · host: 3 claims, 0 refused" (F3).
func describe() -> String:
	var world := WorldSync.world
	var items: Array = world.loot_record().get("items", []) if world != null else []
	var taken := 0
	var worth := 0
	var current := Economy.loot_arena == MatchArena.serial
	for i in items.size():
		if current and Economy.is_claimed(i):
			taken += 1
			worth += int(items[i]["value"])
	return "%d/%d collected (%d of %d)%s · host: %d claims, %d refused · %d announced, %d received" % [taken, items.size(), worth,
		LootKit.total({"items": items}), " · endless: none" if MatchPhases.machine.endless else "", stats.claims, stats.refused, stats.announced,
		stats.received]
