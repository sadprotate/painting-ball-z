class_name VoteKick
extends RefCounted
## One vote kick and its rules (docs/features/administration.md "Vote kick"). Pure logic, run by
## the host only; Admin owns the network side.
##
## Rules (permanent template decisions):
## - required Yes = ceil(connected players at initiation × threshold), frozen for the vote
##   (players leaving never lower it); threshold 0.5 → ties pass (2 of 4).
## - Only players connected at initiation may vote, once each. The initiator's Yes is automatic.
##   The target may vote No but never Yes. Uncast votes are not Yes.
## - Passes as soon as Yes reaches the requirement; fails at the deadline, or earlier once the
##   requirement can no longer be reached. A voter who leaves loses their vote.
## - The host is never a valid target (checked by Admin before creating a vote).

enum Result { PENDING, PASSED, FAILED }

var id := 0
var target := ""
var target_name := ""
var initiator := ""
var initiator_name := ""
var required := 1
var ends_msec := 0
## user_id -> true: players allowed to vote (connected at initiation and still present).
var eligible: Dictionary = {}
## user_id -> bool (true = Yes).
var votes: Dictionary = {}


static func required_yes(connected: int, threshold: float) -> int:
	return clampi(ceili(float(connected) * clampf(threshold, 0.01, 1.0) - 0.000001), 1, maxi(1, connected))


## New vote. roster: user_id -> roster entry (Session.roster) at initiation.
static func create(vote_id: int, initiator_id: String, target_id: String, roster: Dictionary, threshold: float,
		duration_sec: float, now_msec: int) -> VoteKick:
	var vote := VoteKick.new()
	vote.id = vote_id
	vote.initiator = initiator_id
	vote.target = target_id
	vote.initiator_name = str(roster.get(initiator_id, {}).get("name", "?"))
	vote.target_name = str(roster.get(target_id, {}).get("name", "?"))
	for user_id: String in roster:
		vote.eligible[user_id] = true
	vote.required = required_yes(roster.size(), threshold)
	vote.ends_msec = now_msec + int(duration_sec * 1000.0)
	vote.votes[initiator_id] = true
	return vote


## Records a vote. Returns "" or the reason it was refused (sent back to that player only).
func cast(user_id: String, yes: bool) -> String:
	if not eligible.has(user_id):
		return "You cannot vote in this vote (you joined after it started)."
	if votes.has(user_id):
		return "You already voted."
	if yes and user_id == target:
		return "You cannot vote to remove yourself."
	votes[user_id] = yes
	return ""


## A player left: their eligibility and vote are dropped; the requirement stays frozen.
func forget(user_id: String) -> void:
	eligible.erase(user_id)
	votes.erase(user_id)


func yes_count() -> int:
	return votes.values().count(true)


func no_count() -> int:
	return votes.values().count(false)


## Yes votes still possible: present eligible players who have not voted, except the target.
func open_count() -> int:
	var open := 0
	for user_id: String in eligible:
		if not votes.has(user_id) and user_id != target:
			open += 1
	return open


func evaluate(now_msec: int) -> Result:
	if yes_count() >= required:
		return Result.PASSED
	if yes_count() + open_count() < required or now_msec >= ends_msec:
		return Result.FAILED
	return Result.PENDING


## Wire form for clients (Admin._rpc_vote_state): at most 8 ids per list.
func to_packet(now_msec: int) -> Dictionary:
	return {
		id = id, target = target, target_name = target_name, initiator = initiator, initiator_name = initiator_name,
		required = required, yes = yes_count(), no = no_count(), remaining_ms = maxi(0, ends_msec - now_msec),
		eligible = eligible.keys(), voted = votes.keys(),
	}
