class_name EOSProvider
extends NetworkProvider
## Epic Online Services implementation of NetworkProvider (EOSG 2.3.1, EOS SDK 1.19.1.2).
## The only MFT script that calls EOSG. See docs/features/networking.md.
##
## Identity: EOS Connect Device ID login. The device credential lives in this profile's EOS
## cache directory (Profile.eos_cache_dir()), so the Product User ID (PUID) persists across
## restarts and development profiles get distinct PUIDs.

## Keep listening this long for a late success after a timeout/cancel, to release resources.
const LATE_CALLBACK_WINDOW_SEC := 60.0
## Provider-neutral lobby keys -> EOS attribute keys (EOS upper-cases keys in transit).
const ATTRIBUTE_KEYS := {
	name = "NAME", host_name = "HOSTNAME", code = "CODE", app_version = "APPVER",
	protocol = "PROTOCOL", status = "STATUS", late_join = "LATEJOIN", public = "PUBLIC",
}
const SEARCH_MAX_RESULTS := 50
const CODE_COLLISION_RETRIES := 5

var _sdk_initialized := false
var _platform_created := false
var _starting := false
var _searching := false
var _pending: Array[AsyncOp] = []
var _lobby_id := ""
var _lobby_code := ""
var _lobby_is_owner := false
var _links := {}  # remote PUID -> "direct" | "relayed", for the current P2P peer


func _ready() -> void:
	IEOS.connect_interface_auth_expiration.connect(_on_auth_expiration)
	IEOS.lobby_interface_lobby_member_status_received_callback.connect(_on_lobby_member_status)


func get_provider_name() -> String:
	return "EOS"


func start() -> void:
	if _starting or status == Status.READY:
		return
	_starting = true
	await _start()
	_starting = false


func shutdown() -> void:
	cancel_pending()
	_lobby_id = ""
	if _platform_created:
		EOS.Platform.PlatformInterface.release()
		_platform_created = false
	if _sdk_initialized:
		EOS.Platform.PlatformInterface.shutdown()
		_sdk_initialized = false
	AppLog.info("eos", "Shut down.")


func cancel_pending() -> void:
	for op in _pending.duplicate():
		op.cancel()


# --- Initialization and authentication ------------------------------------------------------

func _start() -> void:
	_set_status(Status.INITIALIZING, "Starting Epic Online Services...")
	var config := EOSConfig.load_from(str(Product.online("eos_credentials_path", "res://config/eos_credentials.cfg")))
	if not config.ok:
		AppLog.error("eos", config.error)
		_set_status(Status.FAILED, config.error)
		return
	if not _sdk_initialized:
		var init_options := EOS.Platform.InitializeOptions.new()
		init_options.product_name = Product.game_name()
		init_options.product_version = Product.version()
		var init_result: int = EOS.Platform.PlatformInterface.initialize(init_options)
		if init_result != EOS.Result.Success and init_result != EOS.Result.AlreadyConfigured:
			_fail_start("EOS SDK initialization failed (%s)." % EOS.result_str(init_result))
			return
		_sdk_initialized = true
		AppLog.info("eos", "SDK initialized (%s %s)." % [Product.game_name(), Product.version()])
	if not _platform_created:
		var values: Dictionary = config.values
		var create := EOS.Platform.CreateOptions.new()
		create.product_id = values.product_id
		create.sandbox_id = values.sandbox_id
		create.deployment_id = values.deployment_id
		create.client_id = values.client_id
		create.client_secret = values.client_secret
		create.cache_directory = Profile.eos_cache_dir()
		create.flags = EOS.Platform.PlatformFlags.DisableOverlay | EOS.Platform.PlatformFlags.DisableSocialOverlay
		DirAccess.make_dir_recursive_absolute(create.cache_directory)
		if not EOS.Platform.PlatformInterface.create(create):
			_fail_start("EOS platform could not be created. Check config/eos_credentials.cfg.")
			return
		_platform_created = true
		AppLog.info("eos", "Platform created (profile '%s')." % Profile.display_name())
	await _authenticate()


func _authenticate() -> void:
	_set_status(Status.AUTHENTICATING, "Signing in to Epic Online Services...")
	var login := await _device_login()
	if login.get("result_code") == EOS.Result.NotFound:
		AppLog.info("eos", "No device credential in this profile yet; creating one.")
		var created := await _eos_call("Device ID creation", IEOS.connect_interface_create_device_id_callback,
			func(tag: int) -> void:
				var opts := EOS.Connect.CreateDeviceIdOptions.new()
				opts.device_model = ("%s %s" % [OS.get_name(), OS.get_model_name()]).left(60)
				opts.client_data = tag
				EOS.Connect.ConnectInterface.create_device_id(opts))
		if not created.ok and created.get("result_code") != EOS.Result.DuplicateNotAllowed:
			_fail_auth(created)
			return
		login = await _device_login()
	if login.get("result_code") == EOS.Result.InvalidUser and login.get("continuance_token") != null:
		AppLog.info("eos", "First sign-in for this device; creating the EOS product user.")
		var token: Variant = login.continuance_token
		var user := await _eos_call("Product user creation", IEOS.connect_interface_create_user_callback,
			func(tag: int) -> void:
				var opts := EOS.Connect.CreateUserOptions.new()
				opts.continuance_token = token
				opts.client_data = tag
				EOS.Connect.ConnectInterface.create_user(opts))
		if not user.ok:
			_fail_auth(user)
			return
		# Log in again: EOSG initializes its P2P mediator only on a successful login callback.
		login = await _device_login()
	if not login.ok:
		_fail_auth(login)
		return
	local_user_id = str(login.local_user_id)
	AppLog.info("eos", "Signed in. Product User ID %s." % local_user_id)
	_set_status(Status.READY, "Online (EOS)")


func _device_login() -> Dictionary:
	return await _eos_call("Sign-in", IEOS.connect_interface_login_callback,
		func(tag: int) -> void:
			var opts := EOS.Connect.LoginOptions.new()
			opts.credentials = EOS.Connect.Credentials.new()
			opts.credentials.type = EOS.ExternalCredentialType.DeviceidAccessToken
			opts.credentials.token = null
			# EOS requires a display name for Device ID logins; MFT identity is the PUID only.
			opts.user_login_info = EOS.Connect.UserLoginInfo.new()
			opts.user_login_info.display_name = Settings.get_player_name()
			opts.client_data = tag
			EOS.Connect.ConnectInterface.login(opts))


func _on_auth_expiration(_data: Dictionary) -> void:
	if status == Status.READY:
		AppLog.info("eos", "Connect authentication expiring; refreshing.")
		var login := await _device_login()
		if not login.ok:
			AppLog.error("eos", "Authentication refresh failed: %s" % login.error)


func _fail_start(message: String) -> void:
	AppLog.error("eos", message)
	_set_status(Status.FAILED, message)


func _fail_auth(result: Dictionary) -> void:
	var message := describe_result(int(result.get("result_code", -1)), str(result.get("error", "")))
	AppLog.error("eos", "Sign-in failed: %s" % message)
	_set_status(Status.FAILED, message)


# --- Lobbies --------------------------------------------------------------------------------
# Public lobbies: PublicAdvertised, found by bucket (= game name) search.
# Private lobbies: JoinViaPresence (never returned by searches) with join-by-ID enabled.
# Both use a lobby ID override derived from the lobby code (LobbyCode.lobby_id_for), so a code
# resolves to the real EOS lobby: search by ID, falling back to JoinLobbyById for private ones.
# Lobby presence is disabled (it requires Epic Account Services, which MFT does not use).
# EOS lobby host migration is disabled for Batch 01: the lobby closes when the host leaves.

func current_lobby_id() -> String:
	return _lobby_id


func create_lobby(options: Dictionary) -> Dictionary:
	if not is_ready():
		return AsyncOp.failure("Not signed in to Epic Online Services.")
	await leave_lobby()
	var is_public := bool(options.get("public", true))
	var capacity := clampi(int(options.get("capacity", Product.max_players())), 1, Product.max_players())
	var code_length := int(Product.online("lobby_code_length", 6))
	var created := {}
	var code := ""
	for attempt in CODE_COLLISION_RETRIES:
		code = LobbyCode.generate(code_length)
		var lobby_id := LobbyCode.lobby_id_for(code)
		created = await _eos_call("Lobby creation", IEOS.lobby_interface_create_lobby_callback,
			func(tag: int) -> void:
				var opts := EOS.Lobby.CreateLobbyOptions.new()
				opts.local_user_id = local_user_id
				opts.lobby_id = lobby_id
				opts.bucket_id = Product.game_name()
				opts.max_lobby_members = capacity
				opts.permission_level = EOS.Lobby.LobbyPermissionLevel.PublicAdvertised if is_public \
						else EOS.Lobby.LobbyPermissionLevel.JoinViaPresence
				opts.presence_enabled = false
				opts.allow_invites = false
				opts.enable_join_by_id = true
				opts.disable_host_migration = true
				opts.enable_rtc_room = Product.voice_enabled()
				if opts.enable_rtc_room:
					opts.local_rtc_options = rtc_options()
				opts.rejoin_after_kick_requires_invite = true
				opts.client_data = tag
				EOS.Lobby.LobbyInterface.create_lobby(opts),
			-1.0, func(late: Dictionary) -> void: _release_lobby(str(late.get("lobby_id", "")), true))
		var result_code: int = created.get("result_code", -1)
		if created.ok or (result_code != EOS.Result.LobbyLobbyAlreadyExists and result_code != EOS.Result.DuplicateNotAllowed):
			break
		AppLog.info("eos", "Lobby code collision (%s); generating another code." % EOS.result_str(result_code))
	if not created.ok:
		return AsyncOp.failure(_describe_lobby_error(created), created)
	_lobby_id = str(created.lobby_id)
	_lobby_code = code
	_lobby_is_owner = true
	AppLog.info("eos", "Lobby %s created (%s, capacity %d)." % [_lobby_id, "public" if is_public else "private", capacity])
	var updated := await update_lobby({
		name = str(options.get("name", "Lobby")),
		host_name = str(options.get("host_name", "")),
		code = code,
		app_version = Product.version(),
		protocol = Product.protocol_version(),
		status = "waiting",
		late_join = bool(options.get("late_join", false)),
		public = is_public,
	})
	if not updated.ok:
		await leave_lobby()
		return AsyncOp.failure("The lobby was created but its settings could not be stored. %s" % updated.error)
	return AsyncOp.success({lobby = _read_current_lobby()})


func update_lobby(attributes: Dictionary) -> Dictionary:
	if _lobby_id == "" or not _lobby_is_owner:
		return AsyncOp.failure("Only the lobby owner can change lobby settings.")
	var modification_result: Dictionary = EOS.Lobby.LobbyInterface.update_lobby_modification(
		_options(EOS.Lobby.UpdateLobbyModificationOptions.new(), {lobby_id = _lobby_id, local_user_id = local_user_id}))
	if modification_result.get("result_code") != EOS.Result.Success:
		return AsyncOp.failure("Lobby update could not start (%s)." % EOS.result_str(int(modification_result.get("result_code", -1))))
	var modification: EOSGLobbyModification = modification_result.lobby_modification
	for key: String in attributes:
		modification.add_attribute(ATTRIBUTE_KEYS.get(key, key.to_upper()), attributes[key],
			EOS.Lobby.LobbyAttributeVisibility.Public)
	var updated := await _eos_call("Lobby update", IEOS.lobby_interface_update_lobby_callback,
		func(tag: int) -> void:
			var opts := EOS.Lobby.UpdateLobbyOptions.new()
			opts.lobby_modification = modification
			opts.client_data = tag
			EOS.Lobby.LobbyInterface.update_lobby(opts))
	if not updated.ok:
		AppLog.warn("eos", "Lobby update failed: %s" % updated.error)
	return updated


func search_lobbies() -> Dictionary:
	if not is_ready():
		return AsyncOp.failure("Not signed in to Epic Online Services.")
	var search := _new_search()
	if search == null:
		return AsyncOp.failure("Lobby search could not start.")
	search.set_parameter(EOS.Lobby.SEARCH_BUCKET_ID, Product.game_name(), EOS.ComparisonOp.Equal)
	var found := await _run_search(search, "Lobby search")
	if not found.ok:
		return found
	var lobbies: Array[Dictionary] = []
	for lobby: Dictionary in found.lobbies:
		if lobby.public:
			lobbies.append(lobby)
	AppLog.info("eos", "Lobby search: %d public lobbies." % lobbies.size())
	return AsyncOp.success({lobbies = lobbies})


func find_lobby_by_code(code: String) -> Dictionary:
	if not is_ready():
		return AsyncOp.failure("Not signed in to Epic Online Services.")
	var search := _new_search()
	if search == null:
		return AsyncOp.failure("Lobby lookup could not start.")
	search.set_lobby_id(LobbyCode.lobby_id_for(code))
	var found := await _run_search(search, "Lobby lookup")
	if found.ok and not found.lobbies.is_empty():
		return AsyncOp.success({lobby = found.lobbies[0]})
	if found.get("cancelled", false) or found.get("timed_out", false):
		return found
	# Private lobbies are not returned by searches: join by ID directly.
	return AsyncOp.success({lobby = {id = LobbyCode.lobby_id_for(code), code = code, partial = true}})


func join_lobby(lobby: Dictionary) -> Dictionary:
	if not is_ready():
		return AsyncOp.failure("Not signed in to Epic Online Services.")
	await leave_lobby()
	var lobby_id := str(lobby.get("id", ""))
	var details: EOSGLobbyDetails = lobby.get("_details")
	var on_late := func(late: Dictionary) -> void: _release_lobby(str(late.get("lobby_id", lobby_id)), false)
	var joined: Dictionary
	if details != null:
		joined = await _eos_call("Joining the lobby", IEOS.lobby_interface_join_lobby_callback,
			func(tag: int) -> void:
				var opts := EOS.Lobby.JoinLobbyOptions.new()
				opts.local_user_id = local_user_id
				opts.lobby_details = details
				opts.presence_enabled = false
				if Product.voice_enabled():
					opts.local_rtc_options = rtc_options()
				opts.client_data = tag
				EOS.Lobby.LobbyInterface.join_lobby(opts), -1.0, on_late)
		# Private (JoinViaPresence) lobbies are found by ID search; if EOS refuses a details-based
		# join for them, fall back to JoinLobbyById (enabled on every MFT lobby).
		var refused: bool = joined.get("result_code") in [EOS.Result.LobbyNoPermission, EOS.Result.LobbyNotAllowed, EOS.Result.InvalidParameters]
		if refused and not bool(lobby.get("public", true)):
			AppLog.info("eos", "Details join refused (%s); retrying by lobby ID." % EOS.result_str(int(joined.result_code)))
			details = null
	if details == null:
		joined = await _eos_call("Joining the lobby", IEOS.lobby_interface_join_lobby_by_id_callback,
			func(tag: int) -> void:
				var opts := EOS.Lobby.JoinLobbyByIdOptions.new()
				opts.local_user_id = local_user_id
				opts.lobby_id = lobby_id
				opts.presence_enabled = false
				if Product.voice_enabled():
					opts.local_rtc_options = rtc_options()
				opts.client_data = tag
				EOS.Lobby.LobbyInterface.join_lobby_by_id(opts), -1.0, on_late)
	if not joined.ok:
		return AsyncOp.failure(_describe_lobby_error(joined), joined)
	_lobby_id = str(joined.get("lobby_id", lobby_id))
	_lobby_is_owner = false
	var current := _read_current_lobby()
	_lobby_code = str(current.get("code", "")) if str(current.get("code", "")) != "" else str(lobby.get("code", ""))
	current.code = _lobby_code
	AppLog.info("eos", "Joined lobby %s (host %s)." % [_lobby_id, current.get("host_id", "?")])
	return AsyncOp.success({lobby = current})


func leave_lobby() -> void:
	if _lobby_id == "":
		return
	var lobby_id := _lobby_id
	var was_owner := _lobby_is_owner
	_lobby_id = ""
	_lobby_code = ""
	_lobby_is_owner = false
	await _release_lobby(lobby_id, was_owner)


## Host: kicks a lobby member (lobbies are created with rejoin_after_kick_requires_invite, so
## the player cannot rejoin this lobby by code or browser). Result is logged only.
func kick_member(user_id: String) -> void:
	if _lobby_id == "" or not _lobby_is_owner or user_id == "":
		return
	var opts := EOS.Lobby.KickMemberOptions.new()
	opts.lobby_id = _lobby_id
	opts.local_user_id = local_user_id
	opts.target_user_id = user_id
	IEOS.lobby_interface_kick_member_callback.connect(func(data: Dictionary) -> void:
		AppLog.info("eos", "Lobby kick: %s." % EOS.result_str(int(data.get("result_code", -1)))), CONNECT_ONE_SHOT)
	EOS.Lobby.LobbyInterface.kick_member(opts)


## True if user_id is currently a member of our lobby (host-side join validation).
func is_lobby_member(user_id: String) -> bool:
	var details := _copy_current_details()
	if details == null:
		return false
	for i in details.get_member_count():
		if details.get_member_by_index(i) == user_id:
			return true
	return false


func _release_lobby(lobby_id: String, as_owner: bool) -> void:
	if lobby_id == "":
		return
	var label := "Closing the lobby" if as_owner else "Leaving the lobby"
	var result: Dictionary
	if as_owner:
		result = await _eos_call(label, IEOS.lobby_interface_destroy_lobby_callback,
			func(tag: int) -> void:
				EOS.Lobby.LobbyInterface.destroy_lobby(_options(EOS.Lobby.DestroyLobbyOptions.new(),
					{lobby_id = lobby_id, local_user_id = local_user_id, client_data = tag})))
	else:
		result = await _eos_call(label, IEOS.lobby_interface_leave_lobby_callback,
			func(tag: int) -> void:
				EOS.Lobby.LobbyInterface.leave_lobby(_options(EOS.Lobby.LeaveLobbyOptions.new(),
					{lobby_id = lobby_id, local_user_id = local_user_id, client_data = tag})))
	AppLog.info("eos", "%s %s: %s." % [label, lobby_id, "done" if result.ok else result.error])


func _new_search() -> EOSGLobbySearch:
	var opts := EOS.Lobby.CreateLobbySearchOptions.new()
	opts.max_results = SEARCH_MAX_RESULTS
	var created: Dictionary = EOS.Lobby.LobbyInterface.create_lobby_search(opts)
	if created.get("result_code") != EOS.Result.Success:
		AppLog.error("eos", "create_lobby_search failed (%s)." % EOS.result_str(int(created.get("result_code", -1))))
		return null
	return created.lobby_search


## Runs one search at a time (EOSG search callbacks carry no request tag).
func _run_search(search: EOSGLobbySearch, label: String) -> Dictionary:
	if _searching:
		return AsyncOp.failure("A lobby search is already running.")
	_searching = true
	var found := await _eos_call(label, IEOS.lobby_search_find_callback,
		func(_tag: int) -> void: search.find(local_user_id), -1.0, Callable(), false)
	_searching = false
	if not found.ok:
		if found.get("result_code") == EOS.Result.NotFound:
			return AsyncOp.success({lobbies = []})
		return AsyncOp.failure(describe_result(int(found.get("result_code", -1)), str(found.error)), found)
	var lobbies: Array[Dictionary] = []
	for i in search.get_search_result_count():
		var copied: Dictionary = search.copy_search_result_by_index(i)
		if copied.get("result_code") == EOS.Result.Success:
			lobbies.append(_lobby_from_details(copied.lobby_details))
	return AsyncOp.success({lobbies = lobbies})


func _copy_current_details() -> EOSGLobbyDetails:
	if _lobby_id == "":
		return null
	var copied: Dictionary = EOS.Lobby.LobbyInterface.copy_lobby_details(
		_options(EOS.Lobby.CopyLobbyDetailsOptions.new(), {lobby_id = _lobby_id, local_user_id = local_user_id}))
	if copied.get("result_code") != EOS.Result.Success:
		return null
	return copied.lobby_details


func _read_current_lobby() -> Dictionary:
	var details := _copy_current_details()
	return _lobby_from_details(details) if details != null else {id = _lobby_id, code = _lobby_code}


func _lobby_from_details(details: EOSGLobbyDetails) -> Dictionary:
	var info: Dictionary = details.copy_info().get("lobby_details", {})
	var attrs := {}
	for i in details.get_attribute_count():
		var copied: Dictionary = details.copy_attribute_by_index(i)
		if copied.get("result_code") == EOS.Result.Success:
			var data: Dictionary = copied.attribute.data
			attrs[str(data.key).to_upper()] = data.value
	var capacity := int(info.get("max_members", 0))
	return {
		id = str(info.get("lobby_id", "")),
		host_id = str(info.get("lobby_owner_user_id", "")),
		capacity = capacity,
		members = capacity - int(info.get("available_slots", 0)),
		code = str(attrs.get(ATTRIBUTE_KEYS.code, "")),
		name = str(attrs.get(ATTRIBUTE_KEYS.name, "Unnamed lobby")),
		host_name = str(attrs.get(ATTRIBUTE_KEYS.host_name, "")),
		status = str(attrs.get(ATTRIBUTE_KEYS.status, "unknown")),
		app_version = str(attrs.get(ATTRIBUTE_KEYS.app_version, "")),
		protocol = int(attrs.get(ATTRIBUTE_KEYS.protocol, -1)),
		late_join = bool(attrs.get(ATTRIBUTE_KEYS.late_join, false)),
		public = bool(attrs.get(ATTRIBUTE_KEYS.public, false)),
		_details = details,
	}


func _on_lobby_member_status(data: Dictionary) -> void:
	if _lobby_id == "" or str(data.get("lobby_id", "")) != _lobby_id:
		return
	var status_code := int(data.get("current_status", -1))
	var target := str(data.get("target_user_id", ""))
	if target != local_user_id:
		AppLog.info("eos", "Lobby member %s: %s." % [target, EOS.Lobby.LobbyMemberStatus.find_key(status_code)])
	var lost_reason := ""
	if status_code == EOS.Lobby.LobbyMemberStatus.Closed:
		lost_reason = "The lobby was closed."
	elif target == local_user_id and status_code == EOS.Lobby.LobbyMemberStatus.Kicked:
		lost_reason = "You were removed from the lobby."
	elif target == local_user_id and status_code == EOS.Lobby.LobbyMemberStatus.Disconnected:
		lost_reason = "Disconnected from the lobby service."
	if lost_reason != "":
		AppLog.warn("eos", "Lobby %s lost: %s" % [_lobby_id, lost_reason])
		_lobby_id = ""
		_lobby_is_owner = false
		lobby_lost.emit(lost_reason)


func _describe_lobby_error(result: Dictionary) -> String:
	match int(result.get("result_code", -1)):
		EOS.Result.LobbyTooManyPlayers:
			return "The lobby is full."
		EOS.Result.NotFound, EOS.Result.LobbyInvalidSession:
			return "That lobby no longer exists or the code is wrong."
		EOS.Result.LobbyNoPermission, EOS.Result.LobbyNotAllowed:
			return "This lobby cannot be joined."
		EOS.Result.LobbySessionInProgress:
			return "This lobby's match is already in progress."
		EOS.Result.LobbyHostAtCapacity, EOS.Result.LobbySandboxAtCapacity, EOS.Result.LobbyDeploymentAtCapacity:
			return "Epic Online Services lobby capacity reached. Try again later."
	if result.get("timed_out", false) or result.get("cancelled", false):
		return str(result.error)
	return describe_result(int(result.get("result_code", -1)), str(result.get("error", "")))


# --- Transport ------------------------------------------------------------------------------
# EOS P2P through EOSGMultiplayerPeer (NAT traversal; EOS relays are used automatically when a
# direct connection fails). Socket name derives from the lobby code so peers of different
# lobbies never mix. Godot reliable/unreliable transfer modes map to EOS packet reliability.

## Lobby RTC room options: MFT supplies and renders all audio itself (communication.md
## "Voice architecture"); EOS never opens audio devices.
static func rtc_options() -> Dictionary:
	return {flags = EOS.RTC.JoinRoomFlags.EnableEcho if voice_echo_requested() else 0,
		use_manual_audio_input = true, use_manual_audio_output = true,
		local_audio_device_input_starts_muted = false}


## Diagnostic voice echo test (`MFT.exe -- --voice-echo`, also used by `--voice-selftest`): this
## instance joins lobby voice rooms in EOS echo mode, so the EOS voice server sends the player's own
## voice back and MFT plays it. Affects only the instance started with the flag; never on by
## default (communication.md "Voice self-test").
static func voice_echo_requested() -> bool:
	var args := OS.get_cmdline_user_args()
	return args.has("--voice-echo") or args.has("--voice-selftest")


func create_voice_transport() -> VoiceTransport:
	return EOSVoiceTransport.new()


func create_host_peer() -> MultiplayerPeer:
	var peer := EOSGMultiplayerPeer.new()
	var err := peer.create_server(_socket_name())
	if err != OK:
		AppLog.error("eos", "P2P host peer could not start (error %d)." % err)
		return null
	_watch_peer(peer)
	AppLog.info("eos", "P2P host listening on socket %s." % _socket_name())
	return peer


func create_client_peer(host_user_id: String) -> MultiplayerPeer:
	var peer := EOSGMultiplayerPeer.new()
	var err := peer.create_client(_socket_name(), host_user_id)
	if err != OK:
		AppLog.error("eos", "P2P client peer could not start (error %d)." % err)
		return null
	_watch_peer(peer)
	AppLog.info("eos", "P2P connecting to host %s on socket %s." % [host_user_id, _socket_name()])
	return peer


func get_peer_user_id(peer: MultiplayerPeer, peer_id: int) -> String:
	var eos_peer := peer as EOSGMultiplayerPeer
	return eos_peer.get_peer_user_id(peer_id) if eos_peer else ""


func transport_links() -> String:
	return ", ".join(_links.values()) if not _links.is_empty() else ""


## P2P lifecycle evidence for the log and diagnostics (playtest C04): whether a connection request
## reached the host, whether the link is direct or relayed, interruptions and the close reason.
## EOS itself reports nothing while a host is unreachable (verified: no event within 30 s), so a
## missing "connection request" line on the host means the request never arrived.
func _watch_peer(peer: EOSGMultiplayerPeer) -> void:
	_links.clear()
	peer.incoming_connection_request.connect(func(data: Variant) -> void:
		AppLog.info("eos", "P2P connection request from %s." % _p2p_field(data, "remote_user_id")))
	peer.peer_connection_established.connect(func(data: Variant) -> void:
		var link := "relayed" if int(_p2p_field(data, "network_type", 0)) == EOS.P2P.NetworkType.RelayedConnection else "direct"
		_links[str(_p2p_field(data, "remote_user_id"))] = link
		AppLog.info("eos", "P2P %s with %s (%s)." % [
			"reconnected" if int(_p2p_field(data, "connection_type", 0)) == EOS.P2P.ConnectionEstablishedType.Reconnection else "connected",
			_p2p_field(data, "remote_user_id"), link]))
	peer.peer_connection_interrupted.connect(func(data: Variant) -> void:
		AppLog.warn("eos", "P2P connection with %s interrupted; EOS is trying to restore it." % _p2p_field(data, "remote_user_id")))
	peer.peer_connection_closed.connect(func(data: Variant) -> void:
		_links.erase(str(_p2p_field(data, "remote_user_id")))
		AppLog.info("eos", "P2P connection with %s closed (%s)." % [_p2p_field(data, "remote_user_id"),
			EOS.P2P.ConnectionClosedReason.find_key(int(_p2p_field(data, "reason", 0)))]))


static func _p2p_field(data: Variant, key: String, fallback: Variant = "?") -> Variant:
	return (data as Dictionary).get(key, fallback) if typeof(data) == TYPE_DICTIONARY else fallback


func _socket_name() -> String:
	return ("S" + _lobby_code).left(32)


# --- Helpers --------------------------------------------------------------------------------

## Starts an EOSG async call and waits for its callback (matched by client_data = op id unless
## match_tag is false), a timeout or cancellation. on_late_success(data) runs if a success
## arrives after the op ended, so resources created too late (e.g. a joined lobby) are released.
func _eos_call(label: String, callback: Signal, invoke: Callable, timeout_sec: float = -1.0,
		on_late_success: Callable = Callable(), match_tag: bool = true) -> Dictionary:
	if timeout_sec <= 0.0:
		timeout_sec = float(Product.online("operation_timeout_sec", 15.0))
	var op := AsyncOp.new(label, timeout_sec, get_tree())
	_pending.append(op)
	var handler := func(data: Dictionary) -> void:
		if (match_tag and data.get("client_data") != op.id) or data.get("result_code") == EOS.Result.OperationWillRetry:
			return
		var ok: bool = data.get("result_code") == EOS.Result.Success
		if op.finished:
			if ok and on_late_success.is_valid():
				on_late_success.call(data)
			return
		var r := data.duplicate()
		r.ok = ok
		r.error = "" if ok else "%s failed (%s)." % [label, EOS.result_str(int(data.result_code))]
		op.complete(r)
	callback.connect(handler)
	invoke.call(op.id)
	var result := await op.wait()
	_pending.erase(op)
	if on_late_success.is_valid() and not result.ok and (result.get("timed_out", false) or result.get("cancelled", false)):
		get_tree().create_timer(LATE_CALLBACK_WINDOW_SEC, true, false, true).timeout.connect(
			func() -> void: if callback.is_connected(handler): callback.disconnect(handler))
	else:
		callback.disconnect(handler)
	if result.get("timed_out", false):
		AppLog.warn("eos", result.error)
	return result


## Fills an EOSG options object from a dictionary (keeps call sites short).
func _options(opts: Object, values: Dictionary) -> Object:
	for key: String in values:
		opts.set(key, values[key])
	return opts


## User-facing explanation for an EOS result code.
static func describe_result(code: int, fallback: String) -> String:
	match code:
		EOS.Result.NoConnection, EOS.Result.TimedOut:
			return "Cannot reach Epic Online Services. Check the internet connection and retry."
		EOS.Result.InvalidCredentials, EOS.Result.InvalidAuth, EOS.Result.AccessDenied, \
		EOS.Result.ClientPolicyMissingAction, EOS.Result.InvalidParameters, EOS.Result.NotConfigured, \
		EOS.Result.MissingPermissions:
			return "Epic Online Services rejected this game's client configuration (%s). Check config/eos_credentials.cfg and the client policy in the Developer Portal." % EOS.result_str(code)
		EOS.Result.TooManyRequests:
			return "Epic Online Services is limiting requests. Wait a moment and retry."
	return fallback if fallback != "" else "Epic Online Services error (%s)." % EOS.result_str(code)
