extends "res://tests/test_case.gd"
## #263: the co-op vs bots queue. Humans fill one side, AI athletes the other, never ranked.

const MM := preload("res://src/net/matchmaker.gd")
const Lobby := preload("res://src/net/lobby.gd")
const Roster := preload("res://src/sim/roster.gd")
const World := preload("res://src/sim/world.gd")

func test_solo_waits_then_plays_alone() -> void:
	var mm := MM.new()
	assert_true(mm.enqueue(1, "coop", 5, 1000, 0.0, "Ann"), "coop is a queue mode")
	assert_eq(mm.tick(MM.COOP_WAIT - 0.1).size(), 0, "gathers friends for COOP_WAIT first")
	var ms := mm.tick(MM.COOP_WAIT + 0.1)
	assert_eq(ms.size(), 1, "one human is enough for a coop match")
	assert_eq(ms[0]["players"], [1])
	assert_eq(ms[0]["host"], 1, "the lone human hosts")
	assert_eq(ms[0]["teams"], {1: 0}, "the human plays team 0, bots take team 1")
	assert_eq(mm.queue.size(), 0)

func test_coop_waits_less_than_casual() -> void:
	assert_true(MM.COOP_WAIT < MM.CASUAL_WAIT, "nobody waits for opponents in coop")

func test_full_human_side_forms_at_once() -> void:
	var mm := MM.new()
	for i in 3:
		mm.enqueue(i + 1, "coop", 3, 1000 + 300 * i, 0.0)
	var ms := mm.tick(0.1)
	assert_eq(ms.size(), 1, "a full human side does not wait")
	assert_eq(ms[0]["players"].size(), 3, "never more humans than one side holds")
	for id in ms[0]["players"]:
		assert_eq(ms[0]["teams"][id], 0, "every human on the same side (player %d)" % id)

func test_more_humans_than_a_side_split_into_matches() -> void:
	var mm := MM.new()
	for i in 4:
		mm.enqueue(i + 1, "coop", 3, 1000, float(i))
	var ms := mm.tick(3.5)
	assert_eq(ms.size(), 1, "the first full side forms")
	assert_eq(ms[0]["players"], [1, 2, 3], "oldest first")
	assert_eq(mm.queue.size(), 1, "the fourth waits for the next coop match")
	ms = mm.tick(3.0 + MM.COOP_WAIT + 0.1)
	assert_eq(ms.size(), 1, "the fourth plays its own coop match")
	assert_eq(ms[0]["teams"], {4: 0})

func test_ratings_never_gate_coop() -> void:
	var mm := MM.new()
	mm.enqueue(1, "coop", 3, 200, 0.0)
	mm.enqueue(2, "coop", 3, 2400, 0.0)
	var ms := mm.tick(MM.COOP_WAIT + 0.1)
	assert_eq(ms.size(), 1, "no rating window in coop")
	assert_eq(ms[0]["players"].size(), 2)
	assert_true(not MM.is_ranked(ms[0]["mode"]), "the formed match stays unrated (#265)")

func test_party_stays_together_with_a_stranger() -> void:
	var mm := MM.new()
	mm.enqueue(1, "coop", 5, 1000, 0.0, "Ann", "PALS", 2)
	mm.enqueue(2, "coop", 5, 1000, 0.5, "Ben", "PALS", 2)
	mm.enqueue(3, "coop", 5, 1000, 1.0, "Cy")
	var ms := mm.tick(MM.COOP_WAIT + 0.1)
	assert_eq(ms.size(), 1)
	assert_eq(ms[0]["players"].size(), 3)
	assert_eq(ms[0]["teams"], {1: 0, 2: 0, 3: 0}, "party and stranger share the human side")
	assert_true(not mm.enqueue(4, "coop", 3, 1000, 0.0, "", "BIG", 4), "a party bigger than a side is refused")

func test_coop_never_mixes_with_other_queues() -> void:
	var mm := MM.new()
	mm.enqueue(1, "coop", 3, 1000, 0.0)
	mm.enqueue(2, "casual", 3, 1000, 0.0)
	mm.enqueue(3, "coop", 5, 1000, 0.0)
	mm.enqueue(4, "coop", 3, 1000, 0.0, "", "", 1, "chaosball")
	var ms := mm.tick(MM.COOP_WAIT + 0.1)
	assert_eq(ms.size(), 3, "three separate coop matches; casual still waiting")
	for m in ms:
		assert_eq(m["mode"], "coop")
		assert_eq(m["players"].size(), 1)
	assert_eq(mm.queue.size(), 1)
	assert_eq(mm.queue[0]["mode"], "casual")

func test_seat_tokens_route_every_human_to_team_0() -> void:
	var mm := MM.new()
	mm.enqueue(1, "coop", 3, 1000, 0.0, "Ann", "", 1, "classic", "seat-a")
	mm.enqueue(2, "coop", 3, 1000, 0.0, "Ann", "", 1, "classic", "seat-b")
	var m: Dictionary = mm.tick(MM.COOP_WAIT + 0.1)[0]
	assert_eq(MM.drafted_team("seat-a", "Ann", m["team_seats"], m["team_names"]), 0)
	assert_eq(MM.drafted_team("seat-b", "Ann", m["team_seats"], m["team_names"]), 0)

func test_failed_host_requeues_coop_players() -> void:
	var mm := MM.new()
	mm.enqueue(1, "coop", 3, 1000, 0.0)
	mm.enqueue(2, "coop", 3, 1000, 1.0)
	var m: Dictionary = mm.tick(MM.COOP_WAIT + 0.1)[0]
	mm.requeue(m["entries"].filter(func(e): return e["id"] != m["host"]))
	var again := mm.tick(1.0 + MM.COOP_WAIT + 0.1)
	assert_eq(again.size(), 1, "the survivor plays solo coop on its original queue time (#303), not a fresh wait")
	assert_eq(again[0]["players"], [2])

func test_only_competitive_is_ranked() -> void:
	assert_true(not MM.is_ranked("coop"), "coop vs bots can never submit ranked results")
	assert_true(not MM.is_ranked("casual"))
	assert_true(MM.is_ranked("competitive"))
	assert_true(not MM.is_ranked(""))

func test_solo_coop_lobby_starts_with_the_host_alone() -> void:
	var l := Lobby.new()
	l.host_id = 1
	l.add(1, "Ann")
	l.set_ready(1, true)
	assert_true(not l.all_ready(), "a plain lobby still needs 2 players")
	l.expected = 1
	assert_true(l.all_ready(), "a solo coop queue match starts with only the host")
	l.expected = 2
	assert_true(not l.all_ready(), "a 2-human coop match waits for the joiner")

func test_host_seating_leaves_the_other_side_to_bots() -> void:
	var w := World.new()
	var r := Roster.new()
	r.build(w, 3)
	r.auto_assign_team(0, 0)
	r.auto_assign_team(2, 0)
	r.auto_assign_team(3, 0)
	for s in r.slots:
		if s["team"] == 0:
			assert_true(s["owner"] >= 0, "every team-0 seat is a human (athlete %d)" % s["athlete_id"])
		else:
			assert_eq(s["owner"], -1, "team 1 is all AI (athlete %d)" % s["athlete_id"])
