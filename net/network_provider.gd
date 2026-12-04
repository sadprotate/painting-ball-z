class_name NetworkProvider
extends Node
## Provider-independent online services contract (EOS now, Steamworks later).
## Online owns one provider; Session uses it for lobbies and to create MultiplayerPeers.
## Gameplay/session messages travel over Godot's high-level multiplayer API on those peers,
## so session logic never depends on the provider.
##
## Async methods are coroutines returning {ok: bool, error: String (user-facing), ...}.
## Every one of them must finish on success, failure, timeout (online/*_timeout_sec) or
## cancel_pending(); results arriving later are ignored and their resources released.
##
## Lobby dictionaries (search/find results) use provider-neutral keys:
##   id, code, name, host_id, host_name, members, capacity, status, app_version,
##   protocol, late_join, public, joinable, epoch, players (roster incl. reserved), reserved

signal status_changed(status: Status, message: String)
## The backend removed us from the current lobby (closed, kicked, connection lost).
signal lobby_lost(reason: String)
## The lobby service named a new lobby owner (recovery.md: the owner is the gameplay host).
signal lobby_owner_changed(owner_id: String)

enum Status { OFFLINE, INITIALIZING, AUTHENTICATING, READY, FAILED }

var status: Status = Status.OFFLINE
var status_message := "Offline"
## Why the last lobby_lost happened: "closed", "kicked" or "disconnected" (recovery decides
## whether to rejoin: only a lost connection is recoverable).
var lobby_lost_kind := ""
## Stable authenticated identity of the local player ("" until READY).
var local_user_id := ""
## Name shown for the base (non-functional) provider, e.g. "EOS (library not loaded)".
var label := "none"


func get_provider_name() -> String:
	return label


func is_ready() -> bool:
	return status == Status.READY


## Initializes the provider and signs in. Safe to call again after FAILED (retry).
func start() -> void:
	_set_status(Status.FAILED, "No network provider is configured.")


## Releases provider resources. Called once on application exit.
func shutdown() -> void:
	pass


## Cancels every pending async operation (they return {ok=false, cancelled=true}).
func cancel_pending() -> void:
	pass


# --- Lobbies -------------------------------------------------------------------------------

## options: name, public, capacity, late_join, host_name. Returns {ok, error, lobby}.
func create_lobby(_options: Dictionary) -> Dictionary:
	return AsyncOp.failure("Lobbies are not supported by %s." % get_provider_name())


## Public lobbies of this game. Returns {ok, error, lobbies: Array[Dictionary]}.
func search_lobbies() -> Dictionary:
	return AsyncOp.failure("Lobby search is not supported by %s." % get_provider_name())


## Resolves a lobby code (public or private). Returns {ok, error, lobby} (lobby may be partial).
func find_lobby_by_code(_code: String) -> Dictionary:
	return AsyncOp.failure("Lobby codes are not supported by %s." % get_provider_name())


## Joins a lobby from search/find. Returns {ok, error, lobby} with an up-to-date host_id.
func join_lobby(_lobby: Dictionary) -> Dictionary:
	return AsyncOp.failure("Joining is not supported by %s." % get_provider_name())


## Host only: updates public lobby metadata using the neutral keys above (e.g. {status = "in_match"}).
## Returns {ok, error}.
func update_lobby(_attributes: Dictionary) -> Dictionary:
	return AsyncOp.failure("Lobby updates are not supported by %s." % get_provider_name())


## Leaves (or, as owner, closes) the current lobby. keep_open: the owner leaves without closing
## it, so the lobby service hands ownership to another member (graceful host departure).
## Always completes.
func leave_lobby(_keep_open: bool = false) -> void:
	pass


## True when a lobby service arbitrates ownership (EOS). Without one (local ENet), host recovery
## falls back to the deterministic HostSelector rule over the last shared roster.
func has_lobby_service() -> bool:
	return false


## Current lobby owner's user ID as the lobby service reports it ("" = unknown / no service).
func lobby_owner_id() -> String:
	return ""


## Fresh lobby information of the current lobby (neutral keys, see above), {} when unknown.
func current_lobby() -> Dictionary:
	return {}


## Owner only: makes another member the lobby owner. Returns {ok, error}.
func promote_member(_user_id: String) -> Dictionary:
	return AsyncOp.success()


func current_lobby_id() -> String:
	return ""


## Host-side check that a connecting user really joined our lobby. Providers without a
## membership service treat the transport connection as membership.
func is_lobby_member(_user_id: String) -> bool:
	return true


## Host only: removes a member from the current lobby (administration.md). Providers without
## lobby membership rely on the session's own exclusion. Never blocks.
func kick_member(_user_id: String) -> void:
	pass


## Voice channel of the current lobby (communication.md), or null when the provider has none.
## Created once by the Voice autoload; started when a lobby is entered.
func create_voice_transport() -> VoiceTransport:
	return null


# --- Transport -----------------------------------------------------------------------------

## Peer that accepts client connections for the current lobby (host = peer ID 1). epoch: the
## authority epoch (recovery.md); every host change uses a new transport address, so clients of
## a new host never exchange packets with a stale one.
func create_host_peer(_epoch: int = 0) -> MultiplayerPeer:
	return null


## Peer connecting to the host identified by its stable user ID at the given authority epoch.
func create_client_peer(_host_user_id: String, _epoch: int = 0) -> MultiplayerPeer:
	return null


## Stable user ID behind a transient multiplayer peer ID ("" if unknown).
func get_peer_user_id(_peer: MultiplayerPeer, _peer_id: int) -> String:
	return ""


## Diagnostics: how the current transport connections run (e.g. "direct", "relayed"), "" if the
## provider cannot tell.
func transport_links() -> String:
	return ""


func _set_status(new_status: Status, message: String) -> void:
	status = new_status
	status_message = message
	status_changed.emit(status, message)
