extends "res://tests/test_case.gd"
## #26: the host's rematch tally (src/net/rematch_vote.gd). A strict majority of the humans still
## in the session passes; a tie doesn't; a leaver drops out of both counts; only voters count, once.
## #695: Shuffle votes count toward the same majority and win only by outnumbering Rematch ones;
## a passed Shuffle re-drafts the humans by rating (RematchVote.shuffle_moves).

const RematchVote := preload("res://src/net/rematch_vote.gd")
const Roster := preload("res://src/sim/roster.gd")
const World := preload("res://src/sim/world.gd")

func test_majority_passes() -> void:
	var v := RematchVote.new([1, 2, 3])
	assert_true(v.vote(1) and not v.passed(), "1 of 3 is no majority")
	assert_true(v.vote(3) and v.passed(), "2 of 3 passes")
	assert_eq(v.to_dict(), {"yes": 2, "of": 3, "shuffle": 0}, "the tally clients show")

func test_tie_does_not_pass() -> void:
	var v := RematchVote.new([1, 2])
	v.vote(1)
	assert_true(not v.passed(), "1 of 2 is a tie, not a majority")
	v.vote(2)
	assert_true(v.passed(), "2 of 2 passes")
	var four := RematchVote.new([1, 2, 3, 4])
	four.vote(1)
	four.vote(2)
	assert_true(not four.passed(), "2 of 4 is a tie")

func test_leavers_drop_out() -> void:
	var v := RematchVote.new([1, 2, 3, 4])
	v.vote(1)
	v.vote(2)
	assert_true(not v.passed(), "2 of 4 is a tie")
	v.leave(4)
	assert_true(v.passed(), "a non-voter leaving: 2 of the 3 still here pass it")
	var w := RematchVote.new([1, 2, 3])
	w.vote(1)
	w.vote(2)
	w.leave(2)
	assert_eq(w.to_dict(), {"yes": 1, "of": 2, "shuffle": 0}, "a voter who leaves takes their vote along")
	assert_true(not w.passed(), "1 of 2 left is a tie")
	w.leave(3)
	assert_true(w.passed(), "the last one here who voted goes again")
	w.leave(1)
	assert_true(not w.passed(), "nobody left: nothing passes")

func test_only_voters_once() -> void:
	var v := RematchVote.new([1, 2, 3])
	assert_true(not v.vote(9), "a player who joined after the whistle has no vote")
	assert_true(v.vote(2) and not v.vote(2), "a second vote from the same player doesn't count")
	assert_eq(v.to_dict(), {"yes": 1, "of": 3, "shuffle": 0}, "one vote counted")
	v.leave(2)
	assert_true(not v.vote(2), "a leaver can't vote")

func test_shuffle_needs_more_shuffle_than_rematch_votes() -> void:
	var v := RematchVote.new([1, 2, 3, 4, 5])
	v.vote(1, true)
	v.vote(2)
	assert_true(not v.passed() and not v.shuffles(), "1 Shuffle, 1 Rematch: a tie keeps the teams")
	v.vote(3, true)
	assert_true(v.passed() and v.shuffles(), "Shuffle and Rematch votes make one majority; 2 to 1 shuffles")
	assert_eq(v.to_dict(), {"yes": 3, "of": 5, "shuffle": 2}, "clients see how many votes are Shuffle")
	var tie := RematchVote.new([1, 2])
	tie.vote(1, true)
	tie.vote(2)
	assert_true(tie.passed() and not tie.shuffles(), "2 of 2 pass; 1 Shuffle to 1 Rematch keeps the teams")
	var leave := RematchVote.new([1, 2, 3])
	leave.vote(1, true)
	leave.vote(2)
	leave.vote(3, true)
	leave.leave(3)
	assert_true(leave.passed() and not leave.shuffles(), "a Shuffle voter who leaves takes their Shuffle along")
	assert_true(not leave.vote(1, false), "no switching sides: a voter's first vote stands")

## A 5v5 roster (World + Roster, as main builds it) with `owners` seated: player id -> athlete id.
func _roster(owners: Dictionary) -> Roster:
	var r := Roster.new()
	r.build(World.new(), 5)
	for p in owners:
		assert_true(r.claim(p, r.slot_of_athlete(owners[p])), "seat player %d on athlete %d" % [p, owners[p]])
	return r

## Every human's team after `moves` (old athlete -> new), and checks nobody shares an athlete.
func _teams_after(r: Roster, moves: Dictionary) -> Dictionary:
	var teams := {}
	var aids := {}
	for s in r.slots:
		if s["owner"] >= 0:
			var to: int = moves.get(s["athlete_id"], s["athlete_id"])
			assert_true(not aids.has(to), "athlete %d seats one human" % to)
			aids[to] = true
			teams[s["owner"]] = r.slots[r.slot_of_athlete(to)]["team"]
	return teams

func test_shuffle_drafts_by_rating_like_the_matchmaker() -> void:
	# Team 0 slots are athletes 0-4, team 1 slots 5-9. Ann (1) and Bo (2) on team 0, Cy (3) and Di (4) on team 1.
	var r := _roster({1: 0, 2: 1, 3: 5, 4: 6})
	var ratings := {1: 1400.0, 2: 1300.0, 3: 1100.0, 4: 1000.0}
	var moves := RematchVote.shuffle_moves(r.slots, ratings)
	var teams := _teams_after(r, moves)
	assert_eq(teams, {1: 0, 2: 1, 3: 1, 4: 0}, "snake draft: 1400 + 1000 against 1300 + 1100 (%s)" % str(moves))
	assert_eq(moves.size(), 2, "only the two who changed team move (%s)" % str(moves))
	assert_true(not moves.has(0) and not moves.has(5), "Ann and Cy keep their athletes")
	assert_eq(r.slots[r.slot_of_athlete(moves[1])]["off_role"], r.slots[1]["off_role"],
		"a mover takes their offensive role on the new team when it's free")
	assert_eq(RematchVote.shuffle_moves(r.slots, ratings), moves, "distinct ratings draft the same every time")

func test_shuffle_splits_a_stacked_team() -> void:
	var r := _roster({1: 0, 2: 1, 3: 2, 4: 3})   # four humans on team 0, bots on team 1
	for i in 10:
		var teams := _teams_after(r, RematchVote.shuffle_moves(r.slots, {}))
		var on0 := teams.values().count(0)
		assert_eq(on0, 2, "unrated humans (Ranked.START each) split 2 and 2 (%s)" % str(teams))

func test_shuffle_of_balanced_teams_moves_nobody() -> void:
	var r := _roster({1: 0, 2: 5})
	assert_eq(RematchVote.shuffle_moves(r.slots, {1: 1200.0, 2: 1000.0}), {}, "the higher rating already on team 0: no moves")
	assert_eq(RematchVote.shuffle_moves(r.slots, {1: 1000.0, 2: 1200.0}), {0: 5, 5: 0}, "1v1 the other way round: they swap sides")
