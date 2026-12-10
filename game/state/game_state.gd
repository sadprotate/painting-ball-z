extends GameSystem
## GameState (autoload): the session's authoritative identifiers (GameIds: cycle, round, round
## serial, player lives, event serial), owned by the host, replicated to clients and recovered
## through reconnection, host transfer and host migration (StateSync section "game_ids").
## docs/features/architecture.md "Authoritative identifiers". Later systems (match phases,
## combat, economy) take their ids from here: host_begin_round(), host_begin_life(), host_next_event().

const SECTION := "game_ids"
## Gap added to the event serial when this peer takes over as host: events the old host numbered
## after its last session envelope can never be numbered again.
const EVENT_GAP_AFTER_TAKEOVER := 1 << 20

var ids := GameIds.new()


func _section_key() -> String:
	return SECTION


func _capture_state() -> Variant:
	return ids.capture()


func _validate_state(data: Variant) -> String:
	return GameIds.validate(data)


func _restore_state(data: Variant, as_host: bool) -> void:
	if ids.restore(data) and as_host:
		ids.event_serial = mini(ids.event_serial + EVENT_GAP_AFTER_TAKEOVER, GameIds.MAX_SERIAL)


func _reset_state() -> void:
	ids.reset()


# --- Host operations ---------------------------------------------------------------------------

## Host: starts the next round (or the first map of the next cycle). Returns the round id, 0 when
## not the host.
func host_begin_round(new_cycle := false) -> int:
	if not Session.is_host:
		return 0
	var id := ids.begin_round(new_cycle)
	_changed()
	return id


## Host: a new life for a roster player (spawn/respawn). Returns the life number, 0 when refused.
func host_begin_life(user_id: String) -> int:
	if not Session.is_host or not Session.roster.has(user_id):
		return 0
	var life := ids.begin_life(user_id)
	_changed()
	return life


## Host: the next authoritative event id (score, reward and elimination records), 0 when not host.
## Events are numbered without replication per event; the serial travels with the next publish.
func host_next_event() -> int:
	if not Session.is_host:
		return 0
	var id := ids.next_event()
	Session.mark_session_dirty()
	return id


func _changed() -> void:
	state_changed.emit()
	publish()


# --- Queries (every peer) ----------------------------------------------------------------------

func round_id() -> int:
	return ids.round_serial


func life_of(user_id: String) -> int:
	return ids.life_of(user_id)


func is_current_life(user_id: String, life: int) -> bool:
	return ids.is_current_life(user_id, life)


## "c0 r2 s3 e17 [lives]" for F3 and logs.
func describe() -> String:
	return ids.signature()
