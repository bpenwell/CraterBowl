extends "res://tests/test_case.gd"
## #26: the host's rematch tally (src/net/rematch_vote.gd). A strict majority of the humans still
## in the session passes; a tie doesn't; a leaver drops out of both counts; only voters count, once.

const RematchVote := preload("res://src/net/rematch_vote.gd")

func test_majority_passes() -> void:
	var v := RematchVote.new([1, 2, 3])
	assert_true(v.vote(1) and not v.passed(), "1 of 3 is no majority")
	assert_true(v.vote(3) and v.passed(), "2 of 3 passes")
	assert_eq(v.to_dict(), {"yes": 2, "of": 3}, "the tally clients show")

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
	assert_eq(w.to_dict(), {"yes": 1, "of": 2}, "a voter who leaves takes their vote along")
	assert_true(not w.passed(), "1 of 2 left is a tie")
	w.leave(3)
	assert_true(w.passed(), "the last one here who voted goes again")
	w.leave(1)
	assert_true(not w.passed(), "nobody left: nothing passes")

func test_only_voters_once() -> void:
	var v := RematchVote.new([1, 2, 3])
	assert_true(not v.vote(9), "a player who joined after the whistle has no vote")
	assert_true(v.vote(2) and not v.vote(2), "a second vote from the same player doesn't count")
	assert_eq(v.to_dict(), {"yes": 1, "of": 3}, "one vote counted")
	v.leave(2)
	assert_true(not v.vote(2), "a leaver can't vote")
