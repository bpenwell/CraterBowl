extends RefCounted
## Rematch vote tally (#26), kept by the host. The humans in the session at the final whistle
## vote; a strict majority of those still here passes it (a tie doesn't). A leaver drops out of
## both counts, so the rest can still go again without them. Each vote is Rematch (same teams)
## or Shuffle (#695: re-draft by rating); both count toward the majority, and a passed vote
## shuffles only when Shuffle votes outnumber Rematch ones (a tie keeps the teams).
## Pure: tests/test_rematch_vote.gd.

const Matchmaker := preload("res://src/net/matchmaker.gd")
const Ranked := preload("res://src/sim/ranked.gd")

var voters := {}   # player id -> true: humans still in the session
var yes := {}      # player id -> true: voted Shuffle, false: voted Rematch

func _init(ids: Array = []) -> void:
	for id in ids:
		voters[id] = true

## True when the vote counted: a voter's first one. Anyone else (a late joiner) is ignored.
func vote(id: int, shuffle := false) -> bool:
	if not voters.has(id) or yes.has(id):
		return false
	yes[id] = shuffle
	return true

func leave(id: int) -> void:
	voters.erase(id)
	yes.erase(id)

func passed() -> bool:
	return yes.size() * 2 > voters.size()

## #695: the votes in want new teams: more Shuffle than Rematch (a tie keeps the teams).
func shuffles() -> bool:
	return yes.values().count(true) * 2 > yes.size()

## What clients show (the `rematch_vote` event): votes in, voters left, and how many of the votes are Shuffle.
func to_dict() -> Dictionary:
	return {"yes": yes.size(), "of": voters.size(), "shuffle": yes.values().count(true)}

## #695 Shuffle: re-draft the humans in `slots` (Roster.slots) by `ratings` (player id -> rating)
## the way the matchmaker splits a queue match (Matchmaker.unit_teams: highest rated first, each
## onto the team with fewer humans, a tie to the lower rating total). A human whose team holds
## keeps their athlete; a mover takes a free slot on the new team, their offensive role's when it's
## free. Returns the moves: old athlete id -> new ({} = nobody changes team).
static func shuffle_moves(slots: Array, ratings: Dictionary) -> Dictionary:
	var slot_of := {}   # player id -> slot index now
	var units := []
	for i in slots.size():
		var p: int = slots[i]["owner"]
		if p >= 0:
			slot_of[p] = i
			units.append({"members": [{"id": p}], "rating": float(ratings.get(p, Ranked.START))})
	units.shuffle()   # ponytail: only equal ratings land in a random order, so a re-vote can mix them again
	var team := Matchmaker.unit_teams(units, slots.size() / 2)
	var taken := {}   # slot index -> true: a human stays or moved in
	var movers := []
	for p in slot_of:
		if slots[slot_of[p]]["team"] == team[p]:
			taken[slot_of[p]] = true
		else:
			movers.append(p)
	var moves := {}
	for p in movers:
		var role = slots[slot_of[p]]["off_role"]
		var to := -1
		for i in slots.size():
			if slots[i]["team"] == team[p] and not taken.has(i) and (to < 0 or (slots[i]["off_role"] == role and slots[to]["off_role"] != role)):
				to = i
		taken[to] = true
		moves[slots[slot_of[p]]["athlete_id"]] = slots[to]["athlete_id"]
	return moves
