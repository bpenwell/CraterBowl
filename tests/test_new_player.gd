extends "res://tests/test_case.gd"
## #29 new-player protection: ranked unlocks at level 5 or 10 matches (the matchmaker enforces it),
## a season's first 5 ranked games are placements with K 64 and a `Placement n/5` label, and the
## casual matchmaker matches and drafts by rating plus games played. No clocks: every tick is given.

const NP := preload("res://src/sim/new_player.gd")
const Ranked := preload("res://src/sim/ranked.gd")
const MM := preload("res://src/net/matchmaker.gd")
const P := preload("res://src/net/protocol.gd")

## The real matchmaker server with the socket stubbed out (no ENet, no scene tree).
class FakeServer extends "res://src/net/mm_server.gd":
	var sent := []   # [peer id, message]
	func _now() -> float:
		return 0.0
	func _send(id: int, msg: Dictionary) -> void:
		sent.append([id, msg])

func _enq(s: FakeServer, id: int, mode: String, extra: Dictionary) -> Dictionary:
	var msg := {"k": "enq", "mode": mode, "size": 3, "rating": 1000.0, "name": "P%d" % id, "v": P.local_version()}
	msg.merge(extra, true)
	s.sent.clear()
	s._on_packet(id, var_to_bytes(msg))
	return s.sent[0][1] if s.sent.size() == 1 else {}

func test_gate_level_or_games() -> void:
	assert_true(not NP.ranked_unlocked(0, 0), "a new player is locked")
	assert_true(not NP.ranked_unlocked(NP.RANKED_LEVEL - 1, NP.RANKED_GAMES - 1), "level 4 with 9 matches is locked")
	assert_true(NP.ranked_unlocked(NP.RANKED_LEVEL, 0), "level 5 unlocks")
	assert_true(NP.ranked_unlocked(0, NP.RANKED_GAMES), "10 matches unlock below level 5")
	assert_eq([NP.RANKED_LEVEL, NP.RANKED_GAMES, NP.PLACEMENT_GAMES], [5, 10, 5], "the issue's numbers")

## The trust boundary: the server refuses a locked ranked enqueue, whatever the client's menu showed.
func test_server_refuses_locked_ranked() -> void:
	var s := FakeServer.new()
	var r := _enq(s, 1, "competitive", {"level": 4, "games": 3})
	assert_eq(r.get("k"), "refused", "level 4 / 3 matches: refused")
	assert_eq(r.get("why"), "Ranked unlocks at level 5 or after 10 matches. You: level 4, 3 matches.", "the reason names both ways in")
	assert_eq(_enq(s, 2, "competitive", {}).get("k"), "refused", "a client that sends no level or games is refused")
	assert_eq(_enq(s, 3, "competitive", {"level": "9", "games": 99.0}).get("k"), "refused", "mistyped fields count as 0")
	assert_eq(s.mm.queue.size(), 0, "nobody locked is queued")
	assert_eq(_enq(s, 4, "competitive", {"level": 5}), {"k": "queued", "ok": true, "n": 1}, "level 5 queues ranked")
	assert_eq(_enq(s, 5, "competitive", {"level": 1, "games": 10}).get("ok"), true, "10 matches queue ranked")
	assert_eq(_enq(s, 6, "casual", {}).get("ok"), true, "casual is never gated")
	assert_eq(_enq(s, 7, "coop", {}).get("ok"), true, "co-op vs bots is never gated")
	var games := {}
	for e in s.mm.queue:
		games[e["id"]] = e["games"]
	assert_eq(games, {4: 0, 5: 10, 6: 0, 7: 0}, "games played reaches the queue entry")
	s.free()

func test_placement_k_then_provisional_then_k() -> void:
	assert_eq([Ranked.k_for(0), Ranked.k_for(4), Ranked.k_for(5), Ranked.k_for(9), Ranked.k_for(10)],
		[64.0, 64.0, 48.0, 48.0, 32.0], "K by season games: 5 placements at 2x, provisional to 10, then 32")
	var r := Ranked.new()
	var d := r.record_match(["New"], ["Also"], 1.0)
	assert_near(d["New"], 32.0, 0.001, "a placement win between equals moves +K/2 = +32")
	assert_near(d["Also"], -32.0, 0.001, "and the loss -32")
	var vet := Ranked.new()
	vet.get_player("Vet")["games"] = NP.PLACEMENT_GAMES
	vet.get_player("Old")["games"] = 20
	var v := vet.record_match(["Vet"], ["Old"], 1.0)
	assert_near(v["Vet"], 24.0, 0.001, "placed, still provisional: +24")
	assert_near(v["Old"], -16.0, 0.001, "established: -16")

func test_placement_label() -> void:
	var r := Ranked.new()
	assert_eq(r.label("A"), "1000 Placement 0/5 (0-0)", "no games yet")
	r.record_match(["A"], ["B"], 1.0)
	r.record_match(["A"], ["B"], 0.0)
	r.record_match(["A"], ["B"], 1.0)
	assert_eq(r.label("A").get_slice(" ", 1) + " " + r.label("A").get_slice(" ", 2), "Placement 3/5", "after 3 placement games: " + r.label("A"))
	assert_true(r.label("A").ends_with("(2-1)"), "record still shown: " + r.label("A"))
	r.record_match(["A"], ["B"], 1.0)
	r.record_match(["A"], ["B"], 1.0)
	assert_eq(r.label("A").get_slice(" ", 1), Ranked.tier(r.rating("A")), "placed after 5: the tier shows (%s)" % r.label("A"))
	r.ensure_season(8100)
	r.ensure_season(8101)
	assert_true(r.label("A").find("Placement 0/5") > 0, "a new season places again: " + r.label("A"))

## Casual: a regular who never played ranked has the same 1000 rating as a newcomer; games played
## tells them apart, so an over-full queue fills the regular's match with other regulars first.
func test_casual_matches_by_games_played() -> void:
	var mm := MM.new()
	mm.enqueue(1, "casual", 3, 1000, 0.0, "", "", 1, "classic", "", 0, 200)   # oldest: a regular
	for id in range(2, 8):
		mm.enqueue(id, "casual", 3, 1000, 0.1 * id, "", "", 1, "classic", "", 0, 0)   # six newcomers
	for id in range(8, 13):
		mm.enqueue(id, "casual", 3, 1000, 1.0 + 0.01 * id, "", "", 1, "classic", "", 0, 150)   # five regulars
	var ms := mm.tick(2.0)
	assert_eq(ms.size(), 2, "two full matches")
	if ms.size() == 2:
		var a: Array = ms[0]["players"].duplicate()
		var b: Array = ms[1]["players"].duplicate()
		a.sort()
		b.sort()
		assert_eq(a, [1, 8, 9, 10, 11, 12], "the oldest regular hosts the regulars")
		assert_eq(ms[0]["host"], 1, "longest waiting still hosts")
		assert_eq(b, [2, 3, 4, 5, 6, 7], "the newcomers play each other")

func test_casual_draft_splits_regulars() -> void:
	var mm := MM.new()
	for id in range(1, 7):   # regulars 1 and 3 queue at odd places, so a rating-only draft (all 1000) stacks them
		mm.enqueue(id, "casual", 3, 1000, 0.1 * id, "", "", 1, "classic", "", 0, 120 if id in [1, 3] else 0)
	var teams := MM.unit_teams(mm._units("casual", 3), 3)
	assert_true(teams[1] != teams[3], "the two regulars are drafted onto opposite teams %s" % str(teams))
	var ms := mm.tick(1.0)
	assert_eq(ms.size(), 1, "one full match")
	if ms.size() == 1:
		assert_true(ms[0]["teams"][1] != ms[0]["teams"][3], "and the formed match splits them too %s" % str(ms[0]["teams"]))
	assert_near(NP.casual_skill(1000.0, 500), 1000.0 + NP.CASUAL_GAMES_WEIGHT * NP.CASUAL_GAMES_CAP, 0.001, "games count up to the cap")

func test_competitive_ignores_games_played() -> void:
	var mm := MM.new()
	mm.enqueue(1, "competitive", 3, 1000, 0.0, "", "", 1, "classic", "", 0, 200)
	mm.enqueue(2, "competitive", 3, 1000, 0.0, "", "", 1, "classic", "", 0, 0)
	var units := mm._units("competitive", 3)
	assert_eq(units.map(func(u): return u["skill"]), [1000.0, 1000.0], "ranked matches by rating alone")
