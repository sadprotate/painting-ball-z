class_name VoiceTransport
extends Node
## Voice transport contract (docs/features/communication.md "Voice architecture"). Carries audio
## only: 10 ms int16 mono frames out, per-participant int16 frames in. Identity is the provider's
## stable user id. Everything else (who may talk, routing, playback, metadata) lives in Voice.
## Implementations: EOSVoiceTransport (lobby RTC room, net/eos/), PeerVoiceTransport (development
## ENet only, net/local/). A future provider returns its own from create_voice_transport().
## Received frames are delivered on the main thread.

signal frames_received(user_id: String, frames: PackedInt32Array, sample_rate: int)
signal state_changed(state: State, message: String)

enum State { OFF, CONNECTING, CONNECTED, FAILED }

var state: State = State.OFF
var status_message := "Voice channel closed."
## Counters for diagnostics (per process): frames accepted by the provider, frames received from
## other participants, frames refused by the provider, own frames returned by an echo test,
## frames dropped because the channel was not connected, notification registrations.
var stats := {frames_sent = 0, frames_received = 0, send_errors = 0, echo_frames = 0,
	frames_not_connected = 0, registrations = 0}


func transport_name() -> String:
	return "none"


## Joins the voice channel of the current session (called on entering the lobby).
func start() -> void:
	_set_state(State.FAILED, "Voice is not available with this online provider.")


## Leaves the voice channel and drops queued audio.
func stop() -> void:
	_set_state(State.OFF, "Voice channel closed.")


func is_connected_to_channel() -> bool:
	return state == State.CONNECTED


func send_frames(_frames: PackedInt32Array, _sample_rate: int) -> void:
	pass


## True when the provider returns the local player's own audio (diagnostic echo test).
func echo_enabled() -> bool:
	return false


## Other participants the provider reports in the voice channel, or -1 when it cannot tell.
func participant_count() -> int:
	return -1


## Provider-specific diagnostic lines for the F3 overlay (counts and states only, never audio).
func diagnostics_lines() -> PackedStringArray:
	return PackedStringArray()


## A repair the player can start for the current failure (its action label, e.g. "Enable Voice
## Chat"), or "" when none (round 5: EOS offers its voice certificate repair). Shown in the lobby
## and after the self-test; VoiceRepair runs the dialogs.
func repair_action() -> String:
	return ""


## What the repair does, for its consent dialog (short, player-facing).
func repair_explanation() -> String:
	return ""


## Runs the repair (awaitable). Returns {ok, message, restart, detail}: `message` is short and
## player-facing, `detail` the optional technical explanation, `restart` asks the player to restart
## the game for the repair to take effect.
func run_repair() -> Dictionary:
	return {ok = false, message = "No repair is available.", restart = false, detail = ""}


## Optional check before joining (voice self-test): {ok, label, detail}, or {} when none.
func readiness_check() -> Dictionary:
	return {}


## What the provider reports about one participant ("" when it has nothing to say).
func participant_summary(_user_id: String) -> String:
	return ""


## Stops or resumes receiving one participant (local mute saves the download where supported).
func set_receiving(_user_id: String, _enabled: bool) -> void:
	pass


## Host only: transport-level enforcement of a global mute where the provider supports it.
func set_admin_mute(_user_id: String, _muted: bool) -> void:
	pass


func _set_state(new_state: State, message: String) -> void:
	if state == new_state and status_message == message:
		return
	state = new_state
	status_message = message
	AppLog.info("voice", "Voice channel (%s): %s" % [transport_name(), message])
	state_changed.emit(new_state, message)
