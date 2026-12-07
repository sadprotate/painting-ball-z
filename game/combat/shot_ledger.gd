class_name ShotLedger
extends RefCounted
## PBZ-040 (GAME.md §4.2, CMB-06, CMB-20, combat.md "Shot results"), host: one shooter's accepted
## shots in firing order until each has its terminal result, released strictly in that order, so
## accuracy chains see shots in the order they were fired: a later close hit waits for an earlier
## long shot. Bounded: at most CAPACITY shots held (20 shots/s × 8 s lifetime = 160 in flight at
## most); `add` beyond it names the oldest shot, which the caller must resolve at once (a forced
## miss; its flight is voided). A result for an unknown or already resolved sequence number is
## ignored (a duplicate never releases anything twice). Transient: cleared with the round.

const CAPACITY := 192

var _seqs := PackedInt64Array()  # firing order
var _results: Array[Dictionary] = []  # {} while pending


func size() -> int:
	return _seqs.size()


func has(seq: int) -> bool:
	return _seqs.has(seq)


## Adds an accepted shot, in firing order (a repeated number is ignored). Returns the sequence
## number of the oldest shot when the ledger is now over CAPACITY (the caller resolves it at once),
## else -1. The oldest shot is always unresolved: resolved shots at the front are released at once.
func add(seq: int) -> int:
	if _seqs.has(seq):
		return -1
	_seqs.append(seq)
	_results.append({})
	return _seqs[0] if _seqs.size() > CAPACITY else -1


## Records the terminal result of `seq` and returns the shots now released in firing order:
## [[seq, result], ...]. Unknown or already resolved sequence numbers release nothing.
func resolve(seq: int, result: Dictionary) -> Array:
	var i := _seqs.find(seq)
	if i < 0 or not _results[i].is_empty():
		return []
	_results[i] = result if not result.is_empty() else {forced = true}
	var out := []
	while not _seqs.is_empty() and not _results[0].is_empty():
		out.append([_seqs[0], _results[0]])
		_seqs.remove_at(0)
		_results.remove_at(0)
	return out


func clear() -> void:
	_seqs.clear()
	_results.clear()
