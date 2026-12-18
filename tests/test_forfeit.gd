extends "res://tests/test_case.gd"
## #844: halftime eligibility, winner and raw score, and a fixed-width client result.

const Match := preload("res://src/sim/match.gd")
const World := preload("res://src/sim/world.gd")
const Roster := preload("res://src/sim/roster.gd")
const Protocol := preload("res://src/net/protocol.gd")

func _match() -> Match:
	var world := World.new()
	Roster.new().build(world, 3)
	var series := Match.new(world)
	series.start(0, 30.0)
	return series

func test_forfeit_ends_only_after_halftime_and_keeps_score() -> void:
	var series := _match()
	var finals := []
	series.match_event.connect(func(event, data):
		if event == "final":
			finals.append(data))
	series.score = [21, 7]
	assert_true(not series.forfeit(0), "a first-quarter forfeit is refused")
	series.clock.advance_midhalf_quarter()
	assert_true(not series.forfeit(0) and not series.is_final(), "the second quarter is still before halftime")
	series.clock.start_next_half()
	assert_true(not series.forfeit(-1) and not series.forfeit(2), "an invalid team cannot end the match")
	assert_true(series.forfeit(0), "the third quarter is eligible")
	assert_true(series.is_final() and series.world.phase == World.Phase.DEAD, "the down and match end")
	assert_eq(series.winner(), 1, "the conceding team loses even while ahead")
	assert_eq(series.score, [21, 7], "the actual football score stays visible")
	assert_true(not series.forfeit(1), "a second forfeit cannot replace the result")
	assert_eq(finals, [{"outcome": "final", "score": [21, 7], "winner": 1, "forfeit": 0}])
	series.start()
	assert_eq(series.forfeited_team, -1, "a new match starts with a clean result")

func test_forfeit_snapshot_preserves_result_without_growing() -> void:
	for team in 2:
		var host := _match()
		var client := _match()
		host.clock.start_next_half()
		host.score = [21, 7]
		var before := Protocol.encode_snapshot(host, 1)
		host.forfeit(team)
		var after := Protocol.encode_snapshot(host, 2)
		assert_true(Protocol.valid_snapshot(after, 6), "a forfeit is a valid final snapshot")
		assert_eq(var_to_bytes(after).size(), var_to_bytes(before).size(), "the result uses an existing field")
		Protocol.apply_snapshot(client, after)
		assert_true(client.is_final(), "the client ends the match")
		assert_eq(client.forfeited_team, team)
		assert_eq(client.winner(), 1 - team)
		assert_eq(client.score, [21, 7])
		Protocol.apply_snapshot(client, before)
		assert_eq(client.forfeited_team, -1, "a normal live snapshot clears the forfeit outcome")
		var clock: PackedFloat32Array = after["c"].duplicate()
		clock[3] = 4.0
		after["c"] = clock
		assert_true(not Protocol.valid_snapshot(after, 6), "unknown final result code is rejected")

const Forfeit := preload("res://src/game/components/forfeit.gd")
const NetSession := preload("res://src/net/net_session.gd")

class HostNet extends NetSession:
	var sent := {}

	func send_event(id: int, event: String, data: Dictionary) -> void:
		if event == "forfeit_tally":
			sent[id] = data

class HostContext extends RefCounted:
	var world: World
	var series: Match
	var net: HostNet
	var my_id := 0
	var local_player := 1

	func is_server() -> bool:
		return true

	func is_client() -> bool:
		return false

	func in_lobby() -> bool:
		return false

	func in_drill() -> bool:
		return false

func test_host_vote_counts_only_connected_teammates_and_requires_fresh_votes() -> void:
	var ctx := HostContext.new()
	ctx.series = _match()
	ctx.world = ctx.series.world
	ctx.net = HostNet.new()
	ctx.net.mode = NetSession.Mode.SERVER
	ctx.net.peer_athlete = {9: 1, 10: 3, 11: 4}
	ctx.net.release_fn = func(_peer): pass
	var forfeit := Forfeit.new()
	forfeit.ctx = ctx
	forfeit._ready()
	forfeit.on_frame(0.0)
	var yes := var_to_bytes({"k": "act", "act": {"a": "forfeit", "yes": true}})
	ctx.net._on_packet(9, yes)
	assert_true(ctx.net.sent.is_empty() and not ctx.series.is_final(), "a first-half packet cannot start a vote")

	ctx.series.clock.start_next_half()
	ctx.net._on_packet(12, yes)
	ctx.net._on_packet(9, var_to_bytes({"k": "act", "act": {"a": "forfeit", "yes": 1}}))
	assert_true(ctx.net.sent.is_empty(), "unseated senders and non-boolean votes are ignored")
	forfeit.vote_local()
	assert_eq(ctx.net.sent, {9: {"yes": 1, "total": 2, "voted": false}}, "only the host's teammate receives the tally")
	ctx.net.sent.clear()
	ctx.net._on_packet(10, yes)
	ctx.net._on_packet(10, yes)
	assert_eq(ctx.net.sent, {10: {"yes": 1, "total": 2, "voted": true}, 11: {"yes": 1, "total": 2, "voted": false}})
	assert_true(not ctx.series.is_final(), "votes from different teams cannot be combined")
	ctx.net._on_peer_disconnected(9)
	assert_true(not ctx.series.is_final(), "disconnecting the last teammate cannot decide the match")
	assert_eq(forfeit.menu_action(), "Vote to forfeit", "the host's earlier vote was cleared")
	forfeit.vote_local()
	assert_eq(ctx.series.winner(), 1, "the connected host can concede with a fresh vote")
	forfeit.free()
	ctx.net.free()
