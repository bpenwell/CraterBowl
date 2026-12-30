extends "res://tests/test_case.gd"
## #857: the public QB election. QbVote (src/net/qb_vote.gd): one vote per human on the team, for
## a teammate; the most votes win; a tie goes to the current QB, then the higher career QBR, then
## the lower athlete id; a round closes when everyone voted or at the timeout, and nobody voting
## keeps the current QB. The host's component (src/game/components/qb_election.gd), on a fake
## context: rounds open after the toss and at halftime (never a third), only on public classic
## teams with two or more humans, and the winner swaps into the QB slot at a dead ball.

const QbVote := preload("res://src/net/qb_vote.gd")
const Election := preload("res://src/game/components/qb_election.gd")
const Roster := preload("res://src/sim/roster.gd")
const World := preload("res://src/sim/world.gd")
const Match := preload("res://src/sim/match.gd")
const LB_PATH := "user://test_qb_vote_lb.json"

func _round(qbr := {}) -> QbVote:
	return QbVote.new(0, 1, [0, 1, 2], qbr if not qbr.is_empty() else {0: -1.0, 1: -1.0, 2: -1.0}, 0)

func test_most_votes_win() -> void:
	var v := _round()
	assert_true(v.vote(0, 1) and v.vote(1, 1), "two votes for athlete 1")
	assert_true(not v.closed(), "one voter still out")
	assert_true(v.vote(2, 0), "the third votes for the current QB")
	assert_true(v.closed(), "everyone is in: the round closes early")
	assert_eq(v.winner(), 1, "2 votes beat 1")
	assert_eq(v.to_dict({0: "Ann", 1: "Ben", 2: "Cid"}), {"team": 0, "r": 1, "t": QbVote.SECONDS,
		"c": [[0, "Ann", -1.0, 1], [1, "Ben", -1.0, 2], [2, "Cid", -1.0, 0]]}, "what teammates are shown")

func test_one_vote_each_for_a_teammate() -> void:
	var v := _round()
	assert_true(v.vote(1, 1), "voting for yourself counts")
	assert_true(not v.vote(1, 2), "a second vote doesn't")
	assert_true(not v.vote(7, 2), "a bot or another team's player has no vote")
	assert_true(not v.vote(2, 7), "nor can anyone vote for a non-candidate")
	assert_true(not v.vote(2, "1"), "a mistyped pick is dropped")
	assert_eq(v.votes, {1: 1})

func test_ties_break_deterministically() -> void:
	var v := _round({0: 50.0, 1: 90.0, 2: 70.0})
	v.vote(1, 1)
	v.vote(2, 0)
	assert_eq(v.winner(), 0, "1 to 1: the current QB keeps it, whatever the QBR")
	var w := _round({0: 50.0, 1: 90.0, 2: 70.0})
	w.vote(0, 2)
	w.vote(2, 1)
	assert_eq(w.winner(), 1, "1 to 1 between two challengers: the higher career QBR")
	var x := _round({0: -1.0, 1: -1.0, 2: -1.0})
	x.vote(0, 2)
	x.vote(2, 1)
	assert_eq(x.winner(), 1, "no QBR either: the lower athlete id")
	var y := _round({0: -1.0, 1: -1.0, 2: 10.0})
	y.vote(0, 1)
	y.vote(1, 2)
	assert_eq(y.winner(), 2, "any rating beats no passes on record")
	assert_eq(w.winner(), w.winner(), "the same votes elect the same QB every time")

func test_timeout_closes_and_no_votes_keep_the_qb() -> void:
	var v := _round({0: -1.0, 1: 120.0, 2: 70.0})
	v.tick(QbVote.SECONDS - 0.1)
	assert_true(not v.closed(), "still open just before the timeout")
	v.tick(0.2)
	assert_true(v.closed(), "closed at the timeout")
	assert_true(not v.vote(1, 1), "no votes after the timeout")
	assert_eq(v.winner(), 0, "nobody voted: the current QB stays, even with no QBR")
	var bot_qb := QbVote.new(1, 2, [8, 9], {8: 40.0, 9: 80.0}, 7)
	bot_qb.tick(QbVote.SECONDS)
	assert_eq(bot_qb.winner(), 9, "a bot holds the QB slot (its human left): the best passer takes it")

func test_leavers() -> void:
	var v := _round()
	v.vote(0, 2)
	v.vote(1, 2)
	v.leave(2)
	assert_eq(v.candidates, [0, 1], "a leaver stops standing")
	assert_eq(v.votes, {}, "votes for them are void")
	assert_true(v.vote(0, 1) and not v.closed(), "their voters vote again")
	assert_true(v.vote(1, 1) and v.closed(), "everyone still here is in")
	assert_eq(v.winner(), 1)
	v.leave(0)
	v.leave(1)
	assert_eq(v.winner(), -1, "nobody left to elect")

func test_career_qbr_from_the_leaderboard() -> void:
	var careers := {"Ben|QB": {"games": 3, "att": 40.0, "comp": 28.0, "pass_yds": 350.0, "pass_td": 4.0, "int_thrown": 1.0},
		"Cid|QB": {"games": 1, "att": 0.0}, "Ann|WR": {"games": 2, "rec": 5.0}}
	assert_near(Election.career_qbr(careers, "Ben"), 119.79, 0.01, "NFL passer rating on the career QB line")
	assert_eq(Election.career_qbr(careers, "Cid"), QbVote.NO_QBR, "a QB line with no passes has no rating")
	assert_eq(Election.career_qbr(careers, "Ann"), QbVote.NO_QBR, "no QB line: no rating")

# --- the host's component, on a fake context -------------------------------------------------

class Clock:
	var half := 1

class Series:
	var clock := Clock.new()
	var state := Match.State.SCRIMMAGE
	func is_final() -> bool:
		return false

class Net:
	signal peer_left(peer: int, aid: int)
	var events := []
	var moved := []
	var my_athlete := -1
	func broadcast_event(n: String, d: Dictionary) -> void:
		events.append([n, d])
	func move_athletes(moves: Dictionary) -> void:
		moved.append(moves)
	func last(n: String) -> Dictionary:
		for i in range(events.size() - 1, -1, -1):
			if events[i][0] == n:
				return events[i][1]
		return {}

class Ctx:
	var world := World.new()
	var roster := Roster.new()
	var series := Series.new()
	var net := Net.new()
	var my_id := 0
	var match_mode := "classic"
	var queue := true
	var leaderboard_path := LB_PATH
	var names := {}
	var reseated := []
	func is_server() -> bool:
		return true
	func is_client() -> bool:
		return false
	func in_drill() -> bool:
		return false
	func in_lobby() -> bool:
		return false
	func queue_match() -> bool:
		return queue
	func owner_name(aid: int) -> String:
		var s := roster.slot_of_athlete(aid)
		var o: int = roster.slots[s]["owner"] if s >= 0 else -1
		return names.get(o, "Bot")
	func reseat(aid: int) -> void:
		reseated.append(aid)
		if aid >= 0:
			my_id = aid

## A 3v3 with the host (player 1) seated first on team 0 (so at QB), then players 2 and 3.
func _host(humans_on_0 := 3) -> Array:
	var ctx := Ctx.new()
	ctx.roster.build(ctx.world, 3)
	ctx.names = {1: "Ann", 2: "Ben", 3: "Cid"}
	for p in humans_on_0:
		ctx.roster.auto_assign_team(p + 1, 0)
	ctx.my_id = ctx.roster.athlete_of(1)
	var lb := FileAccess.open(LB_PATH, FileAccess.WRITE)
	lb.store_string(JSON.stringify({"version": 1, "careers": {"Ben|QB": {"games": 2, "att": 40.0, "comp": 28.0,
		"pass_yds": 350.0, "pass_td": 4.0, "int_thrown": 1.0}}}))
	lb.close()
	var el := Election.new()
	el.ctx = ctx
	return [ctx, el]

func test_rounds_open_after_the_toss_and_at_halftime_only() -> void:
	var h := _host()
	var ctx: Ctx = h[0]
	var el = h[1]
	ctx.series.state = Match.State.TOSS
	el.on_frame(0.1)
	assert_true(el.tallies.is_empty(), "no vote while the coin toss owns the 1 / 2 keys")
	ctx.series.state = Match.State.KICKOFF
	el.on_frame(0.1)
	assert_eq(el.tallies.keys(), [0], "round 1 opens for the team with humans once the toss is done")
	var d: Dictionary = ctx.net.last("qb_vote")
	assert_eq([d["team"], d["r"], d["c"].size()], [0, 1, 3], "every human on the team is a candidate")
	assert_eq(d["c"][1][1], "Ben", "names go out")
	assert_near(d["c"][1][2], 119.79, 0.01, "with the career QBR from the host's leaderboard")
	assert_eq(d["c"][0][2], QbVote.NO_QBR, "a candidate with no passes shows none")
	assert_true(el.layer.visible and el.shown["r"] == 1, "the host's own panel opens too")
	el.vote_from(0, 1)
	el.vote_from(1, 1)
	el.vote_from(2, 2)
	ctx.world.phase = World.Phase.LIVE
	el.on_frame(0.1)
	assert_true(ctx.net.last("qb_elect").is_empty(), "closed mid-play: the swap waits for the whistle")
	ctx.world.phase = World.Phase.DEAD
	el.on_frame(0.1)
	var e: Dictionary = ctx.net.last("qb_elect")
	assert_eq([e["qb"], e["n"], e["votes"], e["of"], e["moves"]], [0, "Ben", 2, 3, {1: 0, 0: 1}],
		"Ben takes the QB slot, Ann takes Ben's athlete")
	assert_eq(ctx.net.moved, [{1: 0, 0: 1}], "the peers move without a welcome")
	assert_eq([ctx.roster.slots[0]["owner"], ctx.roster.slots[1]["owner"]], [2, 1], "the roster follows")
	assert_eq(ctx.reseated, [1], "the host's own player moves to Ben's old athlete")
	el.on_frame(QbVote.SECONDS)
	assert_true(el.tallies.is_empty(), "one vote per half")
	ctx.series.clock.half = 2
	el.on_frame(0.1)
	assert_eq([el.tallies.keys(), ctx.net.last("qb_vote")["r"]], [[0], 2], "the halftime re-vote opens")
	assert_eq(el.tallies[0].incumbent, 0, "the incumbent is the QB slot, now held by Ben")
	el.on_frame(QbVote.SECONDS)
	assert_eq(ctx.net.last("qb_elect")["n"], "Ben", "nobody re-voted: the elected QB stays")
	assert_eq(ctx.net.moved.size(), 1, "and nobody moves")
	ctx.series.clock.half = 3   # past regulation: no third round
	el.on_frame(0.1)
	assert_true(el.tallies.is_empty() and el.held == 2, "only one re-vote")
	ctx.series.clock.half = 1
	el.on_configure()
	el.on_frame(0.1)
	assert_eq([el.held, ctx.net.last("qb_vote")["r"]], [1, 1], "a new match (a rematch) votes again from round 1")
	el.free()

func test_leaver_drops_out_of_the_open_round() -> void:
	var h := _host()
	var ctx: Ctx = h[0]
	var el = h[1]
	el.on_frame(0.1)
	el.vote_from(0, 2)
	ctx.net.peer_left.emit(3, 2)
	assert_eq(ctx.net.last("qb_vote")["c"].map(func(c): return c[0]), [0, 1], "the leaver is no longer a candidate")
	el.free()

func test_no_vote_for_private_lone_or_chaosball_teams() -> void:
	for setup in ["private", "lone", "chaosball"]:
		var h := _host(1 if setup == "lone" else 3)
		var ctx: Ctx = h[0]
		var el = h[1]
		ctx.queue = setup != "private"
		if setup == "chaosball":
			ctx.match_mode = "chaosball"
		el.on_frame(0.1)
		assert_true(el.tallies.is_empty() and ctx.net.events.is_empty(), "no vote: %s" % setup)
		el.free()
