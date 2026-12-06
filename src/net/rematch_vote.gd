extends RefCounted
## Rematch vote tally (#26), kept by the host. The humans in the session at the final whistle
## vote; a strict majority of those still here passes it (a tie doesn't). A leaver drops out of
## both counts, so the rest can still go again without them. Pure: tests/test_rematch_vote.gd.

var voters := {}   # player id -> true: humans still in the session
var yes := {}      # player id -> true: voted rematch

func _init(ids: Array = []) -> void:
	for id in ids:
		voters[id] = true

## True when the vote counted: a voter's first one. Anyone else (a late joiner) is ignored.
func vote(id: int) -> bool:
	if not voters.has(id) or yes.has(id):
		return false
	yes[id] = true
	return true

func leave(id: int) -> void:
	voters.erase(id)
	yes.erase(id)

func passed() -> bool:
	return yes.size() * 2 > voters.size()

## What clients show (the `rematch_vote` event): votes in, voters left.
func to_dict() -> Dictionary:
	return {"yes": yes.size(), "of": voters.size()}
