extends GameSystem
## MatchSetup (autoload): the lobby's match configuration (MatchOptions), owned by the host,
## replicated to clients, carried through host transfer and migration ("match_setup" section) and
## locked while a match runs (editable again after Return to Lobby). docs/features/match.md
## "Lobby match configuration".
##
## Team/FFA drives Groups: FFA turns teams off for this session (GroupConfig.session_teams_enabled),
## so team selection, team chat and team columns disappear and nobody needs a team to be ready.
## The match needs at least BalanceConfig.min_players connected players; a development-only solo
## override (developer mode plus the dev_solo option, or --solo-start) lets one player test alone.

const SECTION := "match_setup"
const LOCKED := "Match options cannot change while a match is running."

var options := MatchOptions.new()
## Development: start alone without the lobby option (user argument --solo-start, or set by probes).
var solo_cli := "--solo-start" in OS.get_cmdline_user_args()
## Tests only: -1 = Product.developer_mode(), 0 = release behaviour, 1 = developer behaviour.
var developer_mode_override := -1


func _ready() -> void:
	super._ready()
	Session.start_checks.append(start_problem)


func _section_key() -> String:
	return SECTION


## After the groups section: a new host first restores the teams, then reapplies Team/FFA to them.
func _section_depends() -> Array:
	return ["session", "groups"]


## 2 (PBZ-092): the options carry the rotation's slots.
func _section_version() -> int:
	return 2


func _capture_state() -> Variant:
	return options.to_wire()


func _validate_state(data: Variant) -> String:
	return MatchOptions.validate(data)


func _restore_state(data: Variant, as_host: bool) -> void:
	var received := MatchOptions.from_wire(data)
	if received == null:
		return
	options = received.normalized()
	_apply_to_groups(as_host)


func _reset_state() -> void:
	options = MatchOptions.new()
	GroupConfig.session_teams_enabled = -1


# --- Host --------------------------------------------------------------------------------------

## Host, lobby only: replaces the options. Everyone becomes unready when the rules change, so a
## match never starts with players who readied under other rules. Returns "" or the refusal.
func host_set_options(new_options: MatchOptions) -> String:
	if not Session.is_host:
		return "Only the host can change the match options."
	if Session.state != Session.State.LOBBY:
		return LOCKED
	if new_options == null or MatchOptions.validate(new_options.to_wire()) != "":
		return "Invalid match options."
	var normalized := new_options.normalized()
	if normalized.equals(options):
		return ""
	options = normalized
	AppLog.info("match", "Match options: %s." % options.describe())
	for user_id: String in Session.roster:
		Session.clear_ready(user_id)
	_apply_to_groups(true)
	state_changed.emit()
	publish()
	return ""


func _apply_to_groups(as_host: bool) -> void:
	GroupConfig.session_teams_enabled = 1 if options.teams() else 0
	if as_host and Session.is_host:
		Groups.host_reapply_config()


# --- Rules (every peer; the host's answer counts) -----------------------------------------------

func developer_mode() -> bool:
	return Product.developer_mode() if developer_mode_override < 0 else developer_mode_override == 1


## The development-only solo start is in effect (never in a release build without --dev-tools).
func solo_allowed() -> bool:
	return developer_mode() and (options.dev_solo or solo_cli)


func min_players() -> int:
	return Balance.active().min_players


## Session.start_checks entry: "" when the match may start.
func start_problem() -> String:
	if Session.connected_count() < min_players() and not solo_allowed():
		return "At least %d players are needed to start the match." % min_players()
	return ""


func locked() -> bool:
	return Session.state != Session.State.LOBBY


func describe() -> String:
	return options.describe()
