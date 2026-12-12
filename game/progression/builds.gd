extends Node
## PBZ-029 (GAME.md §7–§8, EQ-01): every player's build: the upgrade levels they own, keyed by the
## stable user id. Host-authoritative and replicated to every peer; MovementStats and Loadout are
## derived from it on each peer (an empty build is the starting loadout). Purchases (PBZ-063 onwards)
## and developer grants change it through set_levels on the host only; clients never send builds.
## Autoload "Builds". Replication is per player (one reliable message of at most ~300 bytes per
## build), not the whole table, so eight full builds never approach the 1170-byte EOS packet limit.
## Recovery: the "builds" session section; after a transfer or migration the new host keeps its own
## replica, never older than any snapshot (PBZ-113, _restore_section), and resends every build;
## clients rely on that replication. A reserved player's build is kept; a player who leaves the
## roster loses it; leaving the session clears everything.
## PBZ-052 (GAME.md §3, SES-01, EQ-01): every match launch (start from the lobby or host restart:
## a new cycle) returns every player to the starting build first, so a match always begins from
## equal conditions with no initial upgrades. Continuing another ten maps (PBZ-069) keeps builds: it
## never relaunches the match.

signal changed(user_id: String)

const SECTION_VERSION := 1
## Highest level stored for an uncapped statistic (int32 on the wire; BalanceConfig keeps every
## derived value finite and inside the safety envelope at any level, PBZ-024).
const MAX_STORED_LEVEL := 2147483647
## At most this many entries per build (every catalogue entry once).
const MAX_ENTRIES := 32

## user_id -> {upgrade id (int) -> level (int)}; absent or empty = starting build.
var levels: Dictionary = {}
var _sent_peers: Dictionary = {}  # host: peer -> true once every build was sent


func _ready() -> void:
	StateSync.registry.register("builds", SECTION_VERSION, _capture_section, _restore_section,
		{scope = StateRegistry.Scope.SESSION, depends_on = ["session"], validate = validate_section})
	Session.roster_changed.connect(_on_roster)
	Session.player_sync_requested.connect(_on_player_sync_requested)
	Session.state_changed.connect(_on_state)
	Session.host_changed.connect(_on_host_changed)
	DevControl.register("set_upgrade", "Set Upgrade Level", _dev_set_upgrade, {section = DevControl.PLAYER_SECTION,
		help = "Sets one of your upgrades to a level, prerequisites and prices ignored (a shop name or key, then the level: \"Gas Tank 2\", \"move_speed 5\", 0 removes).",
		input = "upgrade and level"})


# --- Queries (every peer) -----------------------------------------------------------------------

func levels_of(user_id: String) -> Dictionary:
	return levels.get(user_id, {})


func level_of(user_id: String, id: BalanceIds.Upgrade) -> int:
	return int(levels_of(user_id).get(int(id), 0))


func loadout(user_id: String) -> Loadout:
	return Loadout.from_levels(levels_of(user_id))


# --- Host changes ---------------------------------------------------------------------------------

## Host only: replaces a player's levels (sanitized) and replicates them. Returns false elsewhere.
func set_levels(user_id: String, new_levels: Dictionary) -> bool:
	if not Session.is_host or user_id == "":
		return false
	var clean := sanitize(new_levels)
	if clean == levels_of(user_id):
		return true
	if clean.is_empty():
		levels.erase(user_id)
	else:
		levels[user_id] = clean
	changed.emit(user_id)
	Session.mark_session_dirty()
	if Session.is_in_session() and Session.link_up():
		_send_to_clients(user_id, encode(clean))
	return true


## Host, PBZ-052: everyone back to the starting build, replicated like any build change (a match
## launch). Returns the number of builds cleared.
func host_reset_all() -> int:
	if not Session.is_host:
		return 0
	var cleared := 0
	for user: String in levels.keys():
		if set_levels(user, {}):
			cleared += 1
	if cleared > 0:
		AppLog.info("match", "Every player starts from the starting build (%d build%s cleared)." % [cleared, "" if cleared == 1 else "s"])
	return cleared


## Clears every build (end of the session; PBZ-072 also resets on return to the lobby).
func reset() -> void:
	var users := levels.keys()
	levels.clear()
	_sent_peers.clear()
	for user: String in users:
		changed.emit(user)


# --- Developer action (PBZ-155) --------------------------------------------------------------------

## Host, developer action "set_upgrade" (DEV-03; DevControl checked the host's developer mode and the
## requester): `{text}` = an upgrade's shop name or key and a level. The requester's own build gets
## that level (capped entries up to their maximum; uncapped ones up to MAX_STORED_LEVEL, BalanceConfig
## keeping every derived value inside the safety envelope), replicated like a purchase; no money
## changes and no purchase is recorded. Prerequisites the shop enforces (tiers in order) are not.
func _dev_set_upgrade(user: String, args: Dictionary) -> String:
	var text: Variant = DevControl.text_arg(args)
	var parsed := parse_upgrade(str(text) if text != null else "")
	if parsed.has("error"):
		return str(parsed.error)
	var spec: UpgradeSpec = parsed.spec
	var next := levels_of(user).duplicate()
	next[int(spec.id)] = int(parsed.level)
	if not set_levels(user, next):
		return "The build could not be changed."
	DevControl.note("%s level %d" % [spec.label, level_of(user, spec.id)])
	return ""


## "Gas Tank 2", "gas_capacity 2", "move speed 10" -> {spec, level}; else {error}.
static func parse_upgrade(text: String) -> Dictionary:
	var words := text.strip_edges().split(" ", false)
	if words.size() < 2 or not words[-1].is_valid_int() or words[-1].length() > 10:
		return {error = "Type an upgrade's shop name or key, then a level (\"Gas Tank 2\")."}
	var wanted := " ".join(words.slice(0, words.size() - 1)).to_lower().replace("_", " ")
	var level := int(words[-1])
	var found: UpgradeSpec = null
	for spec: UpgradeSpec in Balance.active().upgrades:
		if spec != null and (str(spec.key).replace("_", " ") == wanted or spec.label.to_lower() == wanted):
			found = spec
	if found == null:
		return {error = "Unknown upgrade \"%s\": use its shop name or key (\"Gas Tank\", \"move_speed\")." % wanted.left(32)}
	var top := MAX_STORED_LEVEL if found.uncapped() else found.max_level
	if level < 0 or level > top:
		return {error = "%s takes levels 0 to %d." % [found.label, top]}
	return {spec = found, level = level}


# --- Encoding and validation --------------------------------------------------------------------

## Known upgrade ids only, levels at least 0 and at most the entry's cap (uncapped: MAX_STORED_LEVEL);
## zero levels are dropped, so equal builds compare equal.
static func sanitize(raw: Dictionary) -> Dictionary:
	var out := {}
	var balance := Balance.active()
	for key: Variant in raw:
		if not (key is int or key is float) or out.size() >= MAX_ENTRIES:
			continue
		var id := int(key)
		var spec := balance.spec(id as BalanceIds.Upgrade) if BalanceIds.Upgrade.values().has(id) else null
		var value: Variant = raw[key]
		if spec == null or not (value is int or value is float) or not is_finite(float(value)):
			continue
		var top := MAX_STORED_LEVEL if spec.uncapped() else spec.max_level
		var level := int(clampf(float(value), 0.0, float(top)))
		if level > 0:
			out[id] = level
	return out


## [id, level, id, level, …] (8 bytes per entry; at most MAX_ENTRIES entries).
static func encode(build: Dictionary) -> PackedInt32Array:
	var out := PackedInt32Array()
	var ids := build.keys()
	ids.sort()
	for id: Variant in ids:
		out.append(int(id))
		out.append(int(build[id]))
	return out


static func decode(data: Variant) -> Dictionary:
	if not data is PackedInt32Array or (data as PackedInt32Array).size() % 2 != 0 or (data as PackedInt32Array).size() > MAX_ENTRIES * 2:
		return {}
	var packed := data as PackedInt32Array
	var raw := {}
	for i in range(0, packed.size(), 2):
		raw[packed[i]] = packed[i + 1]
	return sanitize(raw)


# --- Replication ---------------------------------------------------------------------------------

## Host: one build to every connected client (skips ENet peers already torn down, like
## Session._rpc_clients).
func _send_to_clients(user_id: String, data: PackedInt32Array) -> void:
	var enet := MeteredPeer.unwrap(multiplayer.multiplayer_peer) as ENetMultiplayerPeer
	for peer in multiplayer.get_peers():
		if enet != null:
			var link := enet.get_peer(peer)
			if link == null or link.get_state() != ENetPacketPeer.STATE_CONNECTED:
				continue
		_rpc_build.rpc_id(peer, user_id, data)


@rpc("authority", "call_remote", "reliable")
func _rpc_build(user_id: String, data: PackedInt32Array) -> void:
	if Session.is_host or user_id == "" or user_id.length() > 128:
		return
	var clean := decode(data)
	if clean == levels_of(user_id):
		return
	if clean.is_empty():
		levels.erase(user_id)
	else:
		levels[user_id] = clean
	changed.emit(user_id)


## Host: builds of players who left the roster are dropped (everywhere), and every peer that
## connected since the last roster change gets every build once.
func _on_roster() -> void:
	if not (Session.is_host and Session.is_in_session()):
		return
	for user: String in levels.keys():
		if not Session.roster.has(user):
			set_levels(user, {})
	_send_to_new_peers()


func _on_player_sync_requested(peer_id: int) -> void:
	if Session.is_host:
		_sent_peers.erase(peer_id)
		_send_to_new_peers()


func _send_to_new_peers() -> void:
	if not Session.link_up():
		return
	var peers := multiplayer.get_peers()
	for peer: int in _sent_peers.keys():
		if not peers.has(peer):
			_sent_peers.erase(peer)
	for entry: Dictionary in Session.roster.values():
		var peer := int(entry.get("peer_id", 0))
		if peer <= 1 or not peers.has(peer) or _sent_peers.has(peer):
			continue
		_sent_peers[peer] = true
		for user: String in levels:
			_rpc_build.rpc_id(peer, user, encode(levels[user]))


## A new host (transfer or migration) resends every build, so every client matches its table.
func _on_host_changed(_user_id: String) -> void:
	_sent_peers.clear()
	if Session.is_host:
		_on_roster()


func _on_state(state: Session.State) -> void:
	if not Session.is_in_session():
		reset()
	elif state == Session.State.STARTING and Session.is_host:
		host_reset_all()  # PBZ-052: a match launch starts everyone from the starting build


# --- Recovery section -----------------------------------------------------------------------------

func _capture_section(_ctx: Dictionary) -> Variant:
	var out := {}
	for user: String in levels:
		out[user] = encode(levels[user])
	return out


## New host only (transfer, migration): keeps its own replica and resends every build. Clients ignore
## snapshot copies. PBZ-113: every build change is sent at once (reliable, ordered), while a snapshot
## is captured first and its chunks may be paced over later frames on the same channel, so a
## completed snapshot is never newer than this peer's replica and can be older: adopting it dropped
## a purchase made while the snapshot was in transit (money charged, level lost; Economy keeps only
## each player's last purchase to complete). The successor is always a synchronized client, whose
## replica holds every build (an empty build is the starting build, so the capture cannot fill gaps).
func _restore_section(data: Variant, ctx: Dictionary) -> void:
	if not ctx.get("as_host", false) or validate_section(data) != "":
		return
	var differs := 0
	for user: Variant in (data as Dictionary):
		if decode((data as Dictionary)[user]) != levels_of(str(user)):
			differs += 1
	if differs > 0:
		AppLog.info("builds", "Kept this replica's builds over an older snapshot (%d build(s) differed)." % differs)
	_sent_peers.clear()
	Session.mark_session_dirty()
	_send_to_new_peers()


static func validate_section(data: Variant) -> String:
	if not data is Dictionary:
		return "builds: not a dictionary"
	if (data as Dictionary).size() > Product.HARD_MAX_PLAYERS * 4:
		return "builds: too many players"
	for user: Variant in (data as Dictionary):
		if not user is String:
			return "builds: invalid user id"
		var entry: Variant = (data as Dictionary)[user]
		if not entry is PackedInt32Array or (entry as PackedInt32Array).size() % 2 != 0 or (entry as PackedInt32Array).size() > MAX_ENTRIES * 2:
			return "builds: invalid build"
	return ""
