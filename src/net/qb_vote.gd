extends RefCounted
## Public-team quarterback election (#857), one round for one team, kept by the host
## (src/game/components/qb_election.gd runs it and moves the winner). The team's humans are both
## the candidates and the voters, keyed by athlete id; bots neither stand nor vote. Each voter has
## one vote, for any candidate, themselves included. The round closes once every voter is in or
## after SECONDS. The winner has the most votes; a tie goes to the current QB, then to the higher
## career QBR (none on record ranks below any rating), then to the lower athlete id. So a round
## nobody votes in keeps the current QB, or, when a bot holds the QB slot, picks the best passer.
## No randomness: the same votes always elect the same QB. Pure: tests/test_qb_vote.gd.

const SECONDS := 15.0   # a round's voting window
const ROUNDS := 2       # the opening vote and one re-vote at halftime
const NO_QBR := -1.0    # a candidate with no career passes

var team: int
var round_n: int
var candidates: Array   # athlete ids of the team's humans, in seat order
var qbr: Dictionary     # athlete id -> career QBR, NO_QBR when they have none
var incumbent: int      # the team's QB slot athlete (its holder is the current QB)
var votes := {}         # voter athlete id -> candidate athlete id
var left := SECONDS

func _init(t: int, r: int, ids: Array, ratings: Dictionary, qb: int) -> void:
	team = t
	round_n = r
	candidates = ids.duplicate()
	qbr = ratings
	incumbent = qb

## True when it counted: a candidate's first vote, for a candidate, while the round is open.
func vote(voter: int, pick) -> bool:
	if left <= 0.0 or not (pick is int) or not candidates.has(voter) or not candidates.has(pick) or votes.has(voter):
		return false
	votes[voter] = pick
	return true

## A candidate left the match: they stop standing and voting, and votes for them are void
## (those voters may vote again).
func leave(aid: int) -> void:
	candidates.erase(aid)
	votes.erase(aid)
	for v in votes.keys():
		if votes[v] == aid:
			votes.erase(v)

func tick(dt: float) -> void:
	left -= dt

func closed() -> bool:
	return left <= 0.0 or votes.size() >= candidates.size()

func count(aid: int) -> int:
	return votes.values().count(aid)

## The elected QB's athlete id (-1 when every candidate left).
func winner() -> int:
	var best := -1
	for c in candidates:
		if best < 0 or _beats(c, best):
			best = c
	return best

func _beats(a: int, b: int) -> bool:
	if count(a) != count(b):
		return count(a) > count(b)
	if (a == incumbent) != (b == incumbent):
		return a == incumbent
	if qbr.get(a, NO_QBR) != qbr.get(b, NO_QBR):
		return qbr.get(a, NO_QBR) > qbr.get(b, NO_QBR)
	return a < b

## The `qb_vote` event: [athlete id, name, career QBR, votes] per candidate, seconds left.
func to_dict(names: Dictionary) -> Dictionary:
	var c := []
	for aid in candidates:
		c.append([aid, str(names.get(aid, "")), float(qbr.get(aid, NO_QBR)), count(aid)])
	return {"team": team, "r": round_n, "t": maxf(left, 0.0), "c": c}
