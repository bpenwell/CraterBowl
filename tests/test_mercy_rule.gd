extends "res://tests/test_case.gd"
## #90: the private mercy rule waits for the scoring play and any conversion to resolve.

const Lobby := preload("res://src/net/lobby.gd")
const Match := preload("res://src/sim/match.gd")
const Protocol := preload("res://src/net/protocol.gd")
const Roster := preload("res://src/sim/roster.gd")
const SnapshotFlags := preload("res://src/net/snapshot_flags.gd")
const World := preload("res://src/sim/world.gd")

func _match_game(offense := 0) -> Match:
	var world := World.new()
	Roster.new().build(world, 5)
	var match_game := Match.new(world)
	match_game.start(offense, 65.0)
	return match_game

func _field_goal(match_game: Match) -> Dictionary:
	assert_true(match_game.call_kick("fg"))
	match_game.world.kicked = true
	match_game.last_result = {"type": "field_goal", "good": true}
	return match_game.next_play()

func test_mercy_rule_checks_the_lead_after_a_field_goal() -> void:
	var close_game := _match_game()
	close_game.mercy_enabled = true
	close_game.score = [24, 0]
	assert_eq(_field_goal(close_game).outcome, "kickoff")
	assert_eq(close_game.score, [27, 0])
	assert_true(not close_game.is_final(), "a 27-point margin continues")

	var early_final := _match_game(1)
	early_final.mercy_enabled = true
	early_final.score = [0, 25]
	var final_events: Array[Dictionary] = []
	early_final.match_event.connect(func(kind, data):
		if kind == "final":
			final_events.append(data))
	assert_eq(_field_goal(early_final).outcome, "final")
	assert_eq(early_final.score, [0, 28])
	assert_true(early_final.is_final() and early_final.mercy_ended)
	assert_true(early_final.clock.remaining > 0.0, "ends while time remains")
	assert_eq(early_final.world.phase, World.Phase.DEAD)
	assert_eq(final_events.size(), 1)
	assert_eq(final_events[0].winner, 1)
	assert_true(final_events[0].mercy)

	var regular_game := _match_game()
	regular_game.score = [25, 0]
	assert_eq(_field_goal(regular_game).outcome, "kickoff")
	assert_true(not regular_game.is_final() and not regular_game.mercy_ended, "mercy is off by default")

func test_mercy_rule_waits_for_the_try_even_if_it_misses() -> void:
	for try_scores in [true, false]:
		var match_game := _match_game()
		match_game.mercy_enabled = true
		match_game.score = [21 if try_scores else 22, 0]
		match_game.last_result = {"type": "touchdown", "team": 0}
		assert_eq(match_game.next_play().outcome, "try")
		assert_eq(match_game.state, Match.State.TRY)
		assert_true(not match_game.is_final(), "the touchdown earns a try even at the mercy margin")
		assert_true(match_game.choose_try(2))
		match_game.last_result = {"type": "touchdown", "team": 0} if try_scores else {"type": "incomplete"}
		assert_eq(match_game.next_play().outcome, "final")
		assert_eq(match_game.score, [29 if try_scores else 28, 0])
		assert_true(match_game.mercy_ended)

func test_mercy_can_end_a_scoring_play_without_a_try() -> void:
	var safety := _match_game()
	safety.mercy_enabled = true
	safety.score = [0, 26]
	safety.last_result = {"type": "tackle", "team": 0, "spot": -1.0}
	assert_eq(safety.next_play().outcome, "final")
	assert_eq(safety.score, [0, 28])
	assert_true(safety.mercy_ended)

	var world := World.new()
	world.set_ruleset("chaosball")
	Roster.new().build(world, 3)
	var chaos := Match.new(world)
	chaos.start()
	chaos.mercy_enabled = true
	chaos.score = [24, 0]
	chaos.last_result = {"type": "touchdown", "team": 0, "points": 4}
	assert_eq(chaos.next_play().outcome, "final")
	assert_eq(chaos.score, [28, 0])
	assert_true(chaos.mercy_ended)

func test_private_lobby_validates_the_mercy_setting() -> void:
	var host := Lobby.new()
	host.add(1)
	host.add(2)
	assert_true(not host.settings["mercy"])
	assert_true(not host.set_setting(2, "mercy", true))
	assert_true(not host.set_setting(1, "mercy", "true"))
	assert_true(host.set_setting(1, "mercy", true))
	var client := Lobby.new()
	client.from_dict(host.to_dict())
	assert_true(client.settings["mercy"])
	client.from_dict({"settings": {"mercy": 1}})
	assert_true(not client.settings["mercy"])
	client.from_dict({"settings": {}})
	assert_true(not client.settings["mercy"])
	host.set_ready(1, true)
	host.set_ready(2, true)
	assert_true(host.start())
	assert_true(not host.set_setting(1, "mercy", false))
	var queue_lobby := Lobby.new()
	queue_lobby.expected = 2
	assert_true(not queue_lobby.set_setting(1, "mercy", true), "queue rules remain fixed")
	var duel := Lobby.new()
	assert_true(duel.set_setting(1, "mode", "duel"))
	assert_true(not duel.set_setting(1, "mercy", true), "the catching race ends by its own scoring rule")

func test_snapshot_carries_the_setting_and_final_reason() -> void:
	var host := _match_game()
	var client := _match_game()
	host.mercy_enabled = true
	host.score = [25, 0]
	var live := Protocol.encode_snapshot(host, 1)
	assert_true(Protocol.valid_snapshot(live, client.world.athletes.size()))
	Protocol.apply_snapshot(client, live)
	assert_true(client.mercy_enabled and not client.mercy_ended)
	live["pf"] |= SnapshotFlags.MERCY_FINAL
	assert_true(not Protocol.valid_snapshot(live, client.world.athletes.size()), "a live snapshot cannot report a mercy ending")
	_field_goal(host)
	var final = bytes_to_var(var_to_bytes(Protocol.encode_snapshot(host, 2)))
	assert_true(Protocol.valid_snapshot(final, client.world.athletes.size()))
	Protocol.apply_snapshot(client, final)
	assert_true(client.is_final() and client.mercy_enabled and client.mercy_ended)
	Protocol.apply_snapshot(client, Protocol.encode_snapshot(_match_game(), 3))
	assert_true(not client.mercy_enabled and not client.mercy_ended, "a fresh match clears both flags")
