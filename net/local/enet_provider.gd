class_name LocalENetProvider
extends NetworkProvider
## DEVELOPMENT ONLY: local ENet transport for testing session logic without EOS.
## Enabled per instance with `-- --provider=enet`; never selected by project settings.
## It is NOT EOS networking: no lobby service, browser or NAT traversal. A lobby code maps to
## a UDP port on 127.0.0.1 (or `--enet-address=<ip>`). Diagnostics label it as LOCAL.
## Instances on the same PC share a small lobby record (user://enet_lobbies/<code>.cfg: status,
## late join, epoch, player counts) so late-join checks and the epoch after a host change can be
## tested locally. It is not a lobby service (has_lobby_service() stays false, recovery.md), but
## it refuses a stale host's update: when the record names another host with a newer epoch, the
## update fails and lobby_owner_changed tells this PC to step down, as EOS ownership would (B06-S13).
## M07 checkpoint (PBZ-117 follow-up): while this PC hosts, the record is also read every
## OWNER_CHECK_SEC, so a host that froze and woke up learns of a newer host about as fast as EOS's
## lobby update notification would tell it, not only at its next lobby update or when its peers
## time out (about 9 s later).

const BASE_PORT := 24600
const PORT_RANGE := 200
const RECORD_DIR := "user://enet_lobbies/"
const OWNER_CHECK_SEC := 1.0

var _lobby: Dictionary = {}
var _address := "127.0.0.1"
var _owner_check_left := OWNER_CHECK_SEC
var _owner_reported := ""


## While hosting: a newer host named by the record is reported once (lobby_owner_changed).
func _process(delta: float) -> void:
	var code := str(_lobby.get("code", ""))
	if code == "" or str(_lobby.get("host_id", "")) != local_user_id:
		return
	_owner_check_left -= delta
	if _owner_check_left > 0.0:
		return
	_owner_check_left = OWNER_CHECK_SEC
	var record := _read_record(code)
	var owner := str(record.get("host_id", ""))
	if owner != "" and owner != local_user_id and owner != _owner_reported and int(record.get("epoch", 0)) > int(_lobby.get("epoch", 0)):
		_owner_reported = owner
		AppLog.warn("online", "Local lobby record: another player hosts epoch %d." % int(record.epoch))
		lobby_owner_changed.emit(owner)


func get_provider_name() -> String:
	return "LOCAL ENet (dev only, not EOS)"


func start() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--enet-address="):
			_address = arg.get_slice("=", 1)
	var id_file := Profile.data_dir.path_join("enet_identity.txt")
	if FileAccess.file_exists(id_file):
		local_user_id = FileAccess.get_file_as_string(id_file).strip_edges()
	if local_user_id == "":
		local_user_id = "local-%s-%08x" % [Profile.display_name(), randi()]
		var file := FileAccess.open(id_file, FileAccess.WRITE)
		if file:
			file.store_string(local_user_id)
	AppLog.info("enet", "Development provider ready (%s). Identity %s." % [_address, local_user_id])
	_set_status(Status.READY, "Online (LOCAL ENet, dev only)")


func create_lobby(options: Dictionary) -> Dictionary:
	_owner_reported = ""
	var code := LobbyCode.generate(Product.lobby_code_length())
	_lobby = {
		id = LobbyCode.lobby_id_for(code), code = code, host_id = local_user_id,
		name = str(options.get("name", "Lobby")), host_name = str(options.get("host_name", "")),
		capacity = clampi(int(options.get("capacity", Product.max_players())), 1, Product.max_players()), members = 1,
		status = "waiting", app_version = Product.version(), protocol = Product.protocol_version(),
		late_join = bool(options.get("late_join", false)), public = bool(options.get("public", true)),
	}
	_write_record()
	return AsyncOp.success({lobby = _lobby.duplicate()})


func search_lobbies() -> Dictionary:
	return AsyncOp.failure("The local ENet development provider has no lobby browser. Join by code.")


func find_lobby_by_code(code: String) -> Dictionary:
	var record := _read_record(code)
	if not record.is_empty():
		return AsyncOp.success({lobby = record})
	return AsyncOp.success({lobby = {id = LobbyCode.lobby_id_for(code), code = code, partial = true}})


func join_lobby(lobby: Dictionary) -> Dictionary:
	_owner_reported = ""
	_lobby = lobby.duplicate()
	_lobby.host_id = "enet-host"
	return AsyncOp.success({lobby = _lobby.duplicate()})


func update_lobby(attributes: Dictionary) -> Dictionary:
	var record := _read_record(str(_lobby.get("code", "")))
	var owner := str(record.get("host_id", ""))
	if owner != "" and owner != local_user_id and int(record.get("epoch", 0)) > int(attributes.get("epoch", _lobby.get("epoch", 0))):
		AppLog.warn("online", "Local lobby record: another player hosts epoch %d; not overwriting it." % int(record.epoch))
		lobby_owner_changed.emit.call_deferred(owner)
		return AsyncOp.failure("Another player hosts this lobby now.")
	_lobby.merge(attributes, true)
	_write_record()
	return AsyncOp.success()


func leave_lobby(keep_open: bool = false) -> void:
	var code := str(_lobby.get("code", ""))
	if code != "" and not keep_open and str(_lobby.get("host_id", "")) == local_user_id:
		DirAccess.remove_absolute(RECORD_DIR + code + ".cfg")
	_lobby = {}


func current_lobby() -> Dictionary:
	var record := _read_record(str(_lobby.get("code", "")))
	return record if not record.is_empty() else _lobby.duplicate()


func current_lobby_id() -> String:
	return str(_lobby.get("id", ""))


## Development voice over the session peer (never EOS evidence).
func create_voice_transport() -> VoiceTransport:
	return PeerVoiceTransport.new()


func create_host_peer(epoch: int = 0) -> MultiplayerPeer:
	var peer := ENetMultiplayerPeer.new()
	if peer.create_server(_port(epoch), Product.max_players()) != OK:
		AppLog.error("enet", "Could not listen on UDP port %d." % _port(epoch))
		return null
	AppLog.info("enet", "Listening on UDP port %d (epoch %d)." % [_port(epoch), epoch])
	return _metered(peer)


func create_client_peer(_host_user_id: String, epoch: int = 0) -> MultiplayerPeer:
	var peer := ENetMultiplayerPeer.new()
	if peer.create_client(_address, _port(epoch)) != OK:
		return null
	AppLog.info("enet", "Connecting to %s:%d (epoch %d)." % [_address, _port(epoch), epoch])
	return _metered(peer)


## PBZ-119: with `--net-meter` (developer mode), every packet's size is measured (MeteredPeer).
func _metered(peer: ENetMultiplayerPeer) -> MultiplayerPeer:
	return MeteredPeer.new(peer) if MeteredPeer.requested() else peer


## Shared local lobby record (written by whoever hosts; see the class comment).
func _write_record() -> void:
	var code := str(_lobby.get("code", ""))
	if code == "":
		return
	_lobby.host_id = local_user_id
	DirAccess.make_dir_recursive_absolute(RECORD_DIR)
	var cfg := ConfigFile.new()
	for key: String in ["name", "host_name", "capacity", "status", "app_version", "protocol", "late_join", "public",
			"epoch", "players", "reserved"]:
		if _lobby.has(key):
			cfg.set_value("lobby", key, _lobby[key])
	cfg.set_value("lobby", "host_id", local_user_id)
	cfg.save(RECORD_DIR + code + ".cfg")


func _read_record(code: String) -> Dictionary:
	var cfg := ConfigFile.new()
	if code == "" or cfg.load(RECORD_DIR + code + ".cfg") != OK:
		return {}
	var info := {id = LobbyCode.lobby_id_for(code), code = code}
	for key in cfg.get_section_keys("lobby"):
		info[key] = cfg.get_value("lobby", key)
	info.members = int(info.get("players", 1)) + int(info.get("reserved", 0))
	return info


## Port per lobby code and authority epoch (a new host after migration listens on a new port).
func _port(epoch: int = 0) -> int:
	var key := str(_lobby.get("code", "")) + ("" if epoch == 0 else "-%d" % epoch)
	return BASE_PORT + absi(hash(key)) % PORT_RANGE
