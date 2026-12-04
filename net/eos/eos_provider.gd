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
## Waits before sign-in attempts 2, 3, ... after a timeout (Task 39).
const SIGN_IN_RETRY_SEC: Array[float] = [2.0, 5.0]
## After the last sign-in attempt times out, how long a late EOS answer is still awaited.
const SIGN_IN_FINAL_GRACE_SEC := 5.0
## How long a new lobby search waits for the late answer of an abandoned one.
const STALE_SEARCH_WAIT_SEC := 5.0

var _shutting_down := false
## Provider-neutral lobby keys -> EOS attribute keys (EOS upper-cases keys in transit).
const ATTRIBUTE_KEYS := {
	name = "NAME", host_name = "HOSTNAME", code = "CODE", app_version = "APPVER",
	protocol = "PROTOCOL", status = "STATUS", late_join = "LATEJOIN", public = "PUBLIC",
	epoch = "EPOCH", players = "PLAYERS", reserved = "RESERVED",
}
const SEARCH_MAX_RESULTS := 50
const CODE_COLLISION_RETRIES := 5

var _sdk_initialized := false
var _platform_created := false
var _starting := false
var _searching := false
var _stale_search := false  # an abandoned lobby search may still answer (B06-E02)
var _pending: Array[AsyncOp] = []
## [signal, handler] pairs still listening for a late answer (_eos_call); disconnected at shutdown:
## a handler left on an EOSG signal past the provider crashed the engine at exit (B06-E09).
var _late_listeners: Array[Array] = []
var _lobby_id := ""
var _lobby_code := ""
var _lobby_is_owner := false
var _links := {}  # remote PUID -> "direct" | "relayed", for the current P2P peer
## EOS SDK log bridge (round 4): the SDK's own messages in MFT's log, redacted.
var sdk_log: EOSSdkLog
## Windows root certificates for Epic's voice service: checks and the player-started repair (round 5).
var certs: EOSCertificates
## Lobby voice (RTC) room evidence for the current lobby, logged and shown in F3 (round 4,
## BUG-001): EOS events arrive here even before the voice transport starts.
var rtc := {}
## This PC's clock minus Epic's sign-in time in seconds (from the Connect ID token), or NAN.
var clock_offset_sec := NAN
var _redact_base: PackedStringArray = []
var _before_join_id := -1


func _ready() -> void:
	IEOS.connect_interface_auth_expiration.connect(_on_auth_expiration)
	IEOS.lobby_interface_lobby_member_status_received_callback.connect(_on_lobby_member_status)
	IEOS.lobby_interface_rtc_room_connection_changed_callback.connect(_on_rtc_room_connection)
	IEOS.rtc_interface_room_before_join.connect(_on_rtc_before_join)
	sdk_log = EOSSdkLog.new()
	sdk_log.name = "EOSSdkLog"
	add_child(sdk_log)
	sdk_log.voice_failure_detected.connect(_on_voice_failure)
	certs = EOSCertificates.new()
	certs.name = "Certificates"
	add_child(certs)
	_reset_rtc()


func get_provider_name() -> String:
	return "EOS"


func start() -> void:
	if _starting or status == Status.READY:
		return
	_starting = true
	await _start()
	_starting = false


func shutdown() -> void:
	_shutting_down = true  # no late-answer listeners survive into the platform release
	cancel_pending()
	for entry in _late_listeners:
		var signal_ref: Signal = entry[0]
		if signal_ref.is_connected(entry[1]):
			signal_ref.disconnect(entry[1])
	_late_listeners.clear()
	_lobby_id = ""
	_reset_rtc()
	if _before_join_id > 0 and _platform_created:
		EOS.RTC.RTCInterface.remove_notify_room_before_join(_before_join_id)
	_before_join_id = -1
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
		AppLog.info("eos", "SDK initialized (%s %s); SDK log %s." % [Product.game_name(), Product.version(), EOSSdkLog.apply_levels()])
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
		_redact_base = PackedStringArray([str(values.product_id), str(values.sandbox_id), str(values.deployment_id),
			str(values.client_id), str(values.client_secret)])
		EOSSdkLog.lobby_prefix = LobbyCode.lobby_id_for("")
		_update_redaction()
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
	_log_clock_and_network()
	certs.check_store("at sign-in")
	_watch_rtc_joins()
	_set_status(Status.READY, "Online (EOS)")


## Batch 04 Task 39 (networking.md "Intermittent sign-in timeouts"): a sign-in that times out is
## retried automatically (online/sign_in_attempts, default 3; waits SIGN_IN_RETRY_SEC), and an EOS
## answer that arrives after an attempt's timeout is logged with its delay and, when it is a
## success, used instead of starting another attempt (after the last attempt: within
## SIGN_IN_FINAL_GRACE_SEC, Batch 06). quiet: no status changes (token refresh while online).
func _device_login(quiet := false) -> Dictionary:
	var attempts := clampi(int(Product.online("sign_in_attempts", 3)), 1, 5)
	var result := {}
	for attempt in attempts:
		var started := Time.get_ticks_msec()
		var late: Array = [null]
		result = await _device_login_once(func(data: Dictionary) -> void:
			late[0] = data
			AppLog.info("eos", "Sign-in answer (%s) arrived %.1f s after the attempt started, after its timeout." % [
				EOS.result_str(int(data.get("result_code", -1))), (Time.get_ticks_msec() - started) / 1000.0]))
		if not result.get("timed_out", false):
			break
		var last := attempt == attempts - 1
		var wait: float = SIGN_IN_FINAL_GRACE_SEC if last else SIGN_IN_RETRY_SEC[mini(attempt, SIGN_IN_RETRY_SEC.size() - 1)]
		if last:
			# B06-E04: a success that arrives shortly after the last timeout is still used.
			AppLog.warn("eos", "Sign-in attempt %d of %d timed out; waiting %.0f s for a late answer." % [attempt + 1, attempts, wait])
		else:
			AppLog.warn("eos", "Sign-in attempt %d of %d timed out after %.1f s; retrying in %.0f s." % [
				attempt + 1, attempts, (Time.get_ticks_msec() - started) / 1000.0, wait])
			if not quiet:
				_set_status(Status.AUTHENTICATING, "Signing in to Epic Online Services (attempt %d of %d)..." % [attempt + 2, attempts])
		var until := Time.get_ticks_msec() + int(wait * 1000.0)
		while late[0] == null and Time.get_ticks_msec() < until and not _shutting_down:
			await get_tree().create_timer(0.1, true, false, true).timeout
		if late[0] != null:
			var r: Dictionary = (late[0] as Dictionary).duplicate()
			r.ok = true
			r.error = ""
			AppLog.info("eos", "Using the late sign-in answer of attempt %d." % (attempt + 1))
			return r
	return result


func _device_login_once(on_late_success: Callable) -> Dictionary:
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
			EOS.Connect.ConnectInterface.login(opts), -1.0, on_late_success)


func _on_auth_expiration(_data: Dictionary) -> void:
	if status == Status.READY:
		AppLog.info("eos", "Connect authentication expiring; refreshing.")
		# quiet: a refresh never changes the provider status (B06-E01: a retried refresh left it
		# "Signing in..." for good, so menus treated the PC as offline).
		var login := await _device_login(true)
		if not login.ok:
			AppLog.error("eos", "Authentication refresh failed: %s" % login.error)


func _fail_start(message: String) -> void:
	AppLog.error("eos", message)
	_set_status(Status.FAILED, message)


func _fail_auth(result: Dictionary) -> void:
	if _shutting_down:
		# Closing during sign-in cancels it: not a sign-in failure (B06-E08).
		AppLog.info("eos", "Sign-in stopped: the application is closing.")
		return
	var message := describe_result(int(result.get("result_code", -1)), str(result.get("error", "")))
	AppLog.error("eos", "Sign-in failed: %s" % message)
	_set_status(Status.FAILED, message)


# --- Lobbies --------------------------------------------------------------------------------
# Public lobbies: PublicAdvertised, found by bucket (= Product.app_id()) search.
# Private lobbies: JoinViaPresence (never returned by searches) with join-by-ID enabled.
# Both use a lobby ID override derived from the lobby code (LobbyCode.lobby_id_for), so a code
# resolves to the real EOS lobby: search by ID, falling back to JoinLobbyById for private ones.
# Lobby presence is disabled (it requires Epic Account Services, which MFT does not use).
# EOS lobby host migration is enabled (Batch 04, recovery.md): when the owner leaves (without
# destroying the lobby) or is lost, EOS promotes another member; the owner is the gameplay host.
# Destroying the lobby (End Session, last player) still closes it for everyone.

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
				opts.bucket_id = Product.app_id()
				opts.max_lobby_members = capacity
				opts.permission_level = EOS.Lobby.LobbyPermissionLevel.PublicAdvertised if is_public \
						else EOS.Lobby.LobbyPermissionLevel.JoinViaPresence
				opts.presence_enabled = false
				opts.allow_invites = false
				opts.enable_join_by_id = true
				opts.disable_host_migration = false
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
	_update_redaction()
	AppLog.info("eos", "Lobby %s created (%s, capacity %d)." % [LobbyCode.log_tag(_lobby_id), "public" if is_public else "private", capacity])
	log_rtc_room("after creating the lobby")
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
	search.set_parameter(EOS.Lobby.SEARCH_BUCKET_ID, Product.app_id(), EOS.ComparisonOp.Equal)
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
	var on_late := func(late: Dictionary) -> void:
		var late_id := str(late.get("lobby_id", lobby_id))
		if late_id == _lobby_id:
			AppLog.info("eos", "A late join answer names the lobby this PC is in now; kept.")  # B06-E03
			return
		_release_lobby(late_id, false)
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
	_update_redaction()
	AppLog.info("eos", "Joined lobby %s (host %s)." % [LobbyCode.log_tag(_lobby_id), current.get("host_id", "?")])
	log_rtc_room("after joining the lobby")
	return AsyncOp.success({lobby = current})


func leave_lobby(keep_open: bool = false) -> void:
	if _lobby_id == "":
		return
	var lobby_id := _lobby_id
	var was_owner := _lobby_is_owner
	_lobby_id = ""
	_lobby_code = ""
	_lobby_is_owner = false
	_reset_rtc()
	_update_redaction()
	await _release_lobby(lobby_id, was_owner and not keep_open)


func has_lobby_service() -> bool:
	return true


## The owner EOS reports in the local copy of the lobby (updated by lobby notifications).
func lobby_owner_id() -> String:
	var details := _copy_current_details()
	if details == null:
		return ""
	var owner := str(details.get_lobby_owner()) if details.has_method("get_lobby_owner") else ""
	if owner == "":
		owner = str(details.copy_info().get("lobby_details", {}).get("lobby_owner_user_id", ""))
	return owner


func current_lobby() -> Dictionary:
	if _lobby_id == "":
		return {}
	var info := _read_current_lobby()
	if str(info.get("code", "")) == "":
		info.code = _lobby_code
	return info


## Owner: hands lobby ownership to another member (graceful host transfer, recovery.md).
func promote_member(user_id: String) -> Dictionary:
	if _lobby_id == "" or not _lobby_is_owner or user_id == "":
		return AsyncOp.failure("Only the lobby owner can transfer ownership.")
	var lobby_id := _lobby_id
	var result := await _eos_call("Lobby owner transfer", IEOS.lobby_interface_promote_member_callback,
		func(tag: int) -> void:
			var opts := EOS.Lobby.PromoteMemberOptions.new()
			opts.lobby_id = lobby_id
			opts.local_user_id = local_user_id
			opts.target_user_id = user_id
			opts.client_data = tag
			EOS.Lobby.LobbyInterface.promote_member(opts))
	if result.ok and _lobby_id == lobby_id:
		_lobby_is_owner = false
	AppLog.info("eos", "Lobby owner transfer to %s: %s." % [user_id, "done" if result.ok else result.error])
	return result


## Host: kicks a lobby member (lobbies are created with rejoin_after_kick_requires_invite, so
## the player cannot rejoin this lobby by code or browser). Result is logged only.
func kick_member(user_id: String) -> void:
	if _lobby_id == "" or not _lobby_is_owner or user_id == "":
		return
	var opts := EOS.Lobby.KickMemberOptions.new()
	opts.lobby_id = _lobby_id
	opts.local_user_id = local_user_id
	opts.target_user_id = user_id
	_log_call("Lobby kick", IEOS.lobby_interface_kick_member_callback, opts, EOS.Lobby.LobbyInterface.kick_member)


## Fire-and-forget EOS call whose result is only logged, matched to its own request (B06-E07:
## untagged one-shot handlers logged overlapping results against the wrong request).
func _log_call(label: String, callback: Signal, opts: Object, invoke: Callable) -> void:
	var result: Dictionary = await _eos_call(label, callback, func(tag: int) -> void:
		opts.set("client_data", tag)
		invoke.call(opts))
	AppLog.info("eos", "%s: %s." % [label, "done" if result.ok else result.error])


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
	AppLog.info("eos", "%s %s: %s." % [label, LobbyCode.log_tag(lobby_id), "done" if result.ok else result.error])


func _new_search() -> EOSGLobbySearch:
	var opts := EOS.Lobby.CreateLobbySearchOptions.new()
	opts.max_results = SEARCH_MAX_RESULTS
	var created: Dictionary = EOS.Lobby.LobbyInterface.create_lobby_search(opts)
	if created.get("result_code") != EOS.Result.Success:
		AppLog.error("eos", "create_lobby_search failed (%s)." % EOS.result_str(int(created.get("result_code", -1))))
		return null
	return created.lobby_search


## Runs one search at a time (EOSG search callbacks carry no request tag). B06-E02: after a search
## timed out or was cancelled, its late answer would complete the next search (with the old
## result and an unfinished handle), so the next search first waits briefly for that answer.
func _run_search(search: EOSGLobbySearch, label: String) -> Dictionary:
	if _searching:
		return AsyncOp.failure("A lobby search is already running.")
	_searching = true
	var until := Time.get_ticks_msec() + int(STALE_SEARCH_WAIT_SEC * 1000.0)
	while _stale_search and Time.get_ticks_msec() < until and not _shutting_down:
		await get_tree().create_timer(0.1, true, false, true).timeout
	_stale_search = false
	var found := await _eos_call(label, IEOS.lobby_search_find_callback,
		func(_tag: int) -> void: search.find(local_user_id), -1.0, Callable(), false)
	if found.get("timed_out", false) or found.get("cancelled", false):
		_stale_search = true
		IEOS.lobby_search_find_callback.connect(func(_data: Dictionary) -> void: _stale_search = false, CONNECT_ONE_SHOT)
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
		epoch = int(attrs.get(ATTRIBUTE_KEYS.epoch, 0)),
		players = int(attrs.get(ATTRIBUTE_KEYS.players, capacity - int(info.get("available_slots", 0)))),
		reserved = int(attrs.get(ATTRIBUTE_KEYS.reserved, 0)),
		_details = details,
	}


func _on_lobby_member_status(data: Dictionary) -> void:
	if _lobby_id == "" or str(data.get("lobby_id", "")) != _lobby_id:
		return
	var status_code := int(data.get("current_status", -1))
	var target := str(data.get("target_user_id", ""))
	if target != local_user_id:
		AppLog.info("eos", "Lobby member %s: %s." % [target, EOS.Lobby.LobbyMemberStatus.find_key(status_code)])
	if status_code == EOS.Lobby.LobbyMemberStatus.Promoted:
		_lobby_is_owner = target == local_user_id
		AppLog.info("eos", "Lobby owner is now %s%s." % [target, " (this PC)" if _lobby_is_owner else ""])
		lobby_owner_changed.emit(target)
	var lost_reason := ""
	if status_code == EOS.Lobby.LobbyMemberStatus.Closed:
		lost_reason = "The lobby was closed."
		lobby_lost_kind = "closed"
	elif target == local_user_id and status_code == EOS.Lobby.LobbyMemberStatus.Kicked:
		lost_reason = "You were removed from the lobby."
		lobby_lost_kind = "kicked"
	elif target == local_user_id and status_code == EOS.Lobby.LobbyMemberStatus.Disconnected:
		lost_reason = "Disconnected from the lobby service."
		lobby_lost_kind = "disconnected"
	if lost_reason != "":
		AppLog.warn("eos", "Lobby %s lost: %s" % [LobbyCode.log_tag(_lobby_id), lost_reason])
		_lobby_id = ""
		_lobby_is_owner = false
		_reset_rtc()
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


# --- Voice room and connection evidence (round 4, BUG-001) ----------------------------------
# A lobby's voice (RTC) room is joined by EOS itself as part of the lobby join (enable_rtc_room /
# local_rtc_options); EOSG 2.3.1 does not bind JoinRTCRoom/LeaveRTCRoom, so MFT can neither start
# a new attempt nor leave and rejoin the room (networking.md "Lobby voice room"). What MFT can do
# is record what EOS reports: the before-join notification (EOS is about to join a room), room
# connection changes with their reason, the room name and connected queries with result codes,
# and the SDK's own RTC log. Room names are logged only as a short fingerprint (#xxxxxxxx), the
# same on every PC in the same room.

## `forget_sdk`: also forget the SDK's voice problem of the previous lobby (leaving, lobby lost).
func _reset_rtc(forget_sdk := true) -> void:
	rtc = {lobby_id = "", before_join = 0, events = 0, connected = false, reason = "", changed_msec = 0,
		room_tag = "", name_result = "", connected_result = "", failure = ""}
	if forget_sdk and sdk_log != null:
		sdk_log.reset_voice()


func _update_redaction() -> void:
	var terms := _redact_base.duplicate()
	if _lobby_code != "":
		terms.append(_lobby_code)
	EOSSdkLog.redact_terms = terms


## Short fingerprint of an RTC room name: equal on every PC in the same room, reveals nothing.
static func room_tag(room_name: String) -> String:
	return "#%08x" % (room_name.hash() & 0xffffffff) if room_name != "" else "none"


func _watch_rtc_joins() -> void:
	if _before_join_id > 0:
		EOS.RTC.RTCInterface.remove_notify_room_before_join(_before_join_id)
	var opts := EOS.RTC.AddNotifyRoomBeforeJoinOptions.new()
	opts.local_user_id = local_user_id
	_before_join_id = EOS.RTC.RTCInterface.add_notify_room_before_join(opts)
	if _before_join_id <= 0:
		AppLog.warn("eos", "Voice room join notification refused (id %d)." % _before_join_id)


func _on_rtc_before_join(data: Dictionary) -> void:
	_apply_before_join.call_deferred(room_tag(str(data.get("room_name", ""))))


func _apply_before_join(tag: String) -> void:
	rtc.before_join += 1
	AppLog.info("eos", "EOS is joining a voice room (%s)." % tag)


func _on_rtc_room_connection(data: Dictionary) -> void:
	var lobby_id := str(data.get("lobby_id", ""))
	var connected := bool(data.get("is_connected", false))
	var reason := EOS.result_str(int(data.get("disconnect_reason", 0)))
	var ours := lobby_id == _lobby_id and _lobby_id != ""
	if ours or _lobby_id == "":
		rtc.lobby_id = lobby_id
		rtc.events += 1
		rtc.connected = connected
		rtc.reason = "" if connected else reason
		rtc.changed_msec = Time.get_ticks_msec()
		if connected and ours and str(rtc.get("failure", "")) != "":
			# B06-E06: the room connected, so an earlier failure no longer applies (a later normal
			# interruption must not be reported as the certificate problem).
			rtc.failure = ""
			if sdk_log != null:
				sdk_log.reset_voice()
	var line := "Lobby voice room %s%s%s." % ["connected" if connected else "disconnected",
		"" if connected else " (reason %s)" % reason, "" if ours else (" (during a lobby join or leave)" if _lobby_id == "" else " (another lobby)")]
	if connected or (not ours and int(data.get("disconnect_reason", 0)) == EOS.Result.Success):
		AppLog.info("eos", line)
	else:
		AppLog.warn("eos", line)


## The SDK log classified a voice connection failure for the current lobby (round 5): recorded for
## the voice transport and F3. A rejected certificate also triggers the read-only checks: which
## voice roots the Windows store holds, and whether those roots verify Epic's voice server.
func _on_voice_failure(kind: String, detail: String) -> void:
	rtc.failure = kind
	if kind == "certificate":
		certs.failure_seen = true
		AppLog.warn("eos", "Voice room: Epic's voice server certificate was rejected on this PC (%s). The EOS SDK trusts only the root certificates in the Windows store." % detail.left(160))
		certs.check_store("after the rejected certificate")
		certs.verify_and_log(sdk_log.voice_host)
	else:
		AppLog.warn("eos", "Voice room: EOS could not connect to Epic's voice server without a certificate error (firewall, proxy or network?); network %s." % network_status_text())


## Logs the lobby's voice room as EOS reports it right now (name and connected queries, each with
## its result code). Called after creating or joining a lobby and by the voice transport.
func log_rtc_room(context: String) -> void:
	if _lobby_id == "":
		return
	if rtc.lobby_id != _lobby_id:
		var before: int = rtc.before_join
		var failure: String = rtc.failure
		_reset_rtc(false)
		rtc.before_join = before
		rtc.failure = failure
		rtc.lobby_id = _lobby_id
	var q := query_rtc_room()
	AppLog.info("eos", "Lobby voice room %s: name %s (%s), connected %s (%s); EOS join notifications %d, connection events %d; network %s." % [
		context, q.tag, q.name_result, "yes" if q.connected else "no", q.connected_result, rtc.before_join, rtc.events, network_status_text()])


## Current room name and connected state with their result codes. A name is accepted only with
## Success (EOSG leaves the name buffer unset on failure).
func query_rtc_room() -> Dictionary:
	var out := {name = "", tag = "none", name_result = "no lobby", connected = false, connected_result = "no lobby"}
	if _lobby_id == "":
		return out
	var n: Dictionary = EOS.Lobby.LobbyInterface.get_rtc_room_name(_options(EOS.Lobby.GetRtcRoomNameOptions.new(),
		{lobby_id = _lobby_id, local_user_id = local_user_id}))
	var name_code := int(n.get("result_code", -1))
	out.name_result = EOS.result_str(name_code)
	if name_code == EOS.Result.Success:
		out.name = str(n.get("rtc_room_name", ""))
		out.tag = room_tag(out.name)
	var c: Dictionary = EOS.Lobby.LobbyInterface.is_rtc_room_connected(_options(EOS.Lobby.IsRtcRoomConnectedOptions.new(),
		{lobby_id = _lobby_id, local_user_id = local_user_id}))
	var connected_code := int(c.get("result_code", -1))
	out.connected_result = EOS.result_str(connected_code)
	out.connected = connected_code == EOS.Result.Success and bool(c.get("is_connected", false))
	rtc.room_tag = out.tag
	rtc.name_result = out.name_result
	rtc.connected_result = out.connected_result
	return out


## One line for F3 and the periodic voice log.
func rtc_summary() -> String:
	var age := ""
	if rtc.changed_msec > 0:
		age = ", %s %.0f s ago%s" % ["connected" if rtc.connected else "disconnected", (Time.get_ticks_msec() - rtc.changed_msec) / 1000.0,
			"" if rtc.reason == "" else " (%s)" % rtc.reason]
	return "EOS room %s · name %s · connected query %s · EOS join notifications %d · room events %d%s%s · network %s%s" % [
		rtc.room_tag if rtc.room_tag != "" else "none", rtc.name_result if rtc.name_result != "" else "-",
		rtc.connected_result if rtc.connected_result != "" else "-", rtc.before_join, rtc.events, age,
		"" if rtc.failure == "" else " · failure: %s" % rtc.failure, network_status_text(),
		"" if is_nan(clock_offset_sec) else " · clock %s Epic" % clock_text(clock_offset_sec)]


static func network_status_text() -> String:
	var key: Variant = EOS.Platform.NetworkStatus.find_key(int(EOS.Platform.PlatformInterface.get_network_status()))
	return str(key).to_lower() if key != null else "unknown"


## Clock check: compares this PC's clock with the issue time of the Connect ID token Epic just
## issued (the token itself is never logged), and logs the local time zone offset, so logs from
## PCs with different clocks can be lined up. Then the EOS network status.
func _log_clock_and_network() -> void:
	clock_offset_sec = NAN
	var opts := EOS.Connect.CopyIdTokenOptions.new()
	opts.local_user_id = local_user_id
	var copied: Dictionary = EOS.Connect.ConnectInterface.copy_id_token(opts)
	var issued := -1.0
	if int(copied.get("result_code", -1)) == EOS.Result.Success:
		var token: Variant = copied.get("id_token")
		var jwt := str((token as Dictionary).get("json_web_token", "")) if typeof(token) == TYPE_DICTIONARY else ""
		issued = jwt_issued_at(jwt)
	var zone: Dictionary = Time.get_time_zone_from_system()
	var bias := int(zone.get("bias", 0))
	var zone_text := "UTC%s%02d:%02d" % ["+" if bias >= 0 else "-", absi(bias) / 60, absi(bias) % 60]
	if issued > 0.0:
		clock_offset_sec = Time.get_unix_time_from_system() - issued
		var line := "Clock check: this PC's clock is %s Epic's sign-in time (local time zone %s)." % [clock_text(clock_offset_sec), zone_text]
		if absf(clock_offset_sec) > 120.0:
			AppLog.warn("eos", line + " Set Windows to set the time automatically if voice fails.")
		else:
			AppLog.info("eos", line)
	else:
		AppLog.info("eos", "Clock check unavailable (ID token %s); local time zone %s." % [
			EOS.result_str(int(copied.get("result_code", -1))), zone_text])
	AppLog.info("eos", "EOS network status: %s." % network_status_text())


static func clock_text(offset: float) -> String:
	if absf(offset) < 5.0:
		return "within 5 s of"
	var a := absf(offset)
	var amount := "%d s" % roundi(a) if a < 120.0 else ("%d min" % roundi(a / 60.0) if a < 7200.0 else "%.1f h" % (a / 3600.0))
	return "%s %s" % [amount, "ahead of" if offset > 0.0 else "behind"]


## The `iat` (issued at, Unix seconds) claim of a JSON web token, or -1. Only the payload's
## issue time is read; nothing from the token is logged.
static func jwt_issued_at(jwt: String) -> float:
	var parts := jwt.split(".")
	if parts.size() < 2:
		return -1.0
	var b64 := parts[1].replace("-", "+").replace("_", "/")
	while b64.length() % 4 != 0:
		b64 += "="
	var payload: Variant = JSON.parse_string(Marshalls.base64_to_utf8(b64))
	if typeof(payload) != TYPE_DICTIONARY or not (payload as Dictionary).has("iat"):
		return -1.0
	return float(payload.iat)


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


func create_host_peer(epoch: int = 0) -> MultiplayerPeer:
	var peer := EOSGMultiplayerPeer.new()
	var err := peer.create_server(_socket_name(epoch))
	if err != OK:
		AppLog.error("eos", "P2P host peer could not start (error %d)." % err)
		return null
	_watch_peer(peer)
	AppLog.info("eos", "P2P host listening on socket %s." % _socket_name(epoch))
	return peer


func create_client_peer(host_user_id: String, epoch: int = 0) -> MultiplayerPeer:
	var peer := EOSGMultiplayerPeer.new()
	var err := peer.create_client(_socket_name(epoch), host_user_id)
	if err != OK:
		AppLog.error("eos", "P2P client peer could not start (error %d)." % err)
		return null
	_watch_peer(peer)
	AppLog.info("eos", "P2P connecting to host %s on socket %s." % [host_user_id, _socket_name(epoch)])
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


## P2P socket per lobby and authority epoch ("S" + code; "-" + epoch after a host change).
## "S" + code, then "E" + epoch after a host change. Alphanumeric only: EOSG refuses other
## characters ("Socket id is not valid", found by eos_lobby_probe in Batch 04 with "-").
func _socket_name(epoch: int = 0) -> String:
	return ("S" + _lobby_code + ("" if epoch == 0 else "E%d" % epoch)).left(32)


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
	if on_late_success.is_valid() and not result.ok and not _shutting_down \
			and (result.get("timed_out", false) or result.get("cancelled", false)):
		var entry := [callback, handler]
		_late_listeners.append(entry)
		get_tree().create_timer(LATE_CALLBACK_WINDOW_SEC, true, false, true).timeout.connect(
			func() -> void:
				_late_listeners.erase(entry)
				if callback.is_connected(handler): callback.disconnect(handler))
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
			return "Epic Online Services rejected this game's client configuration (%s). Check config/eos_credentials.cfg and the client policy in the Developer Portal, then restart the game (Retry keeps the values it started with)." % EOS.result_str(code)
		EOS.Result.TooManyRequests:
			return "Epic Online Services is limiting requests. Wait a moment and retry."
	return fallback if fallback != "" else "Epic Online Services error (%s)." % EOS.result_str(code)
