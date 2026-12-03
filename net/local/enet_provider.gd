class_name LocalENetProvider
extends NetworkProvider
## DEVELOPMENT ONLY: local ENet transport for testing session logic without EOS.
## Enabled per instance with `-- --provider=enet`; never selected by project settings.
## It is NOT EOS networking: no lobby service, browser or NAT traversal. A lobby code maps to
## a UDP port on 127.0.0.1 (or `--enet-address=<ip>`). Diagnostics label it as LOCAL.

const BASE_PORT := 24600
const PORT_RANGE := 200

var _lobby: Dictionary = {}
var _address := "127.0.0.1"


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
	var code := LobbyCode.generate(int(Product.online("lobby_code_length", 6)))
	_lobby = {
		id = LobbyCode.lobby_id_for(code), code = code, host_id = local_user_id,
		name = str(options.get("name", "Lobby")), host_name = str(options.get("host_name", "")),
		capacity = int(options.get("capacity", Product.max_players())), members = 1,
		status = "waiting", app_version = Product.version(), protocol = Product.protocol_version(),
		late_join = bool(options.get("late_join", false)), public = bool(options.get("public", true)),
	}
	return AsyncOp.success({lobby = _lobby.duplicate()})


func search_lobbies() -> Dictionary:
	return AsyncOp.failure("The local ENet development provider has no lobby browser. Join by code.")


func find_lobby_by_code(code: String) -> Dictionary:
	return AsyncOp.success({lobby = {id = LobbyCode.lobby_id_for(code), code = code, partial = true}})


func join_lobby(lobby: Dictionary) -> Dictionary:
	_lobby = lobby.duplicate()
	_lobby.host_id = "enet-host"
	return AsyncOp.success({lobby = _lobby.duplicate()})


func update_lobby(attributes: Dictionary) -> Dictionary:
	_lobby.merge(attributes, true)
	return AsyncOp.success()


func leave_lobby() -> void:
	_lobby = {}


func current_lobby_id() -> String:
	return str(_lobby.get("id", ""))


## Development voice over the session peer (never EOS evidence).
func create_voice_transport() -> VoiceTransport:
	return PeerVoiceTransport.new()


func create_host_peer() -> MultiplayerPeer:
	var peer := ENetMultiplayerPeer.new()
	if peer.create_server(_port(), Product.max_players()) != OK:
		AppLog.error("enet", "Could not listen on UDP port %d." % _port())
		return null
	AppLog.info("enet", "Listening on UDP port %d." % _port())
	return peer


func create_client_peer(_host_user_id: String) -> MultiplayerPeer:
	var peer := ENetMultiplayerPeer.new()
	if peer.create_client(_address, _port()) != OK:
		return null
	AppLog.info("enet", "Connecting to %s:%d." % [_address, _port()])
	return peer


func _port() -> int:
	return BASE_PORT + absi(hash(str(_lobby.get("code", "")))) % PORT_RANGE
